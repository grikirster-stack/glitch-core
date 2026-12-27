//! Колокольчик хозяйства (`HUD._draw_bell_btn` и `TouchControls`): сколько построек зовёт хозяина. На мониторе
//! он стоит слева от часов, а на телефоне счёт — на кнопке журнала. Нажмёшь — откроется доска.
use super::{
    bag::ASKS,
    hud::{LINE, VEIL},
    now::{holds, Area},
    Scene, Shelf,
};
use crate::{
    pad::{Key, Round},
    render::Canvas,
    screen::Device,
    text,
};
use mur_glitch_core::canvas::Rect;

/// Ширина плашки и просвет до часов.
const WIDE: i32 = 25;
const GAP: i32 = 3;
/// Цифра на кнопке журнала и ободок её кружка.
const DIGIT: u32 = 0x33200a;
const RIM: u32 = 0x4d2e0d;

impl Scene {
    /// Больше девяти не пишем: места под одну цифру.
    fn calls(&self) -> Option<String> {
        let calls = self.world.calls.count();
        let is_shown = calls > 0 && !self.world.is_workshop();
        is_shown.then(|| calls.min(9).to_string())
    }

    pub(super) fn bell_area(&self) -> Option<Area> {
        let [x, y, _, tall] = self.clock_area();
        let is_shown = !self.by_touch() && self.calls().is_some();
        is_shown.then_some([x - GAP - WIDE, y, WIDE, tall])
    }

    /// Нажали на колокольчик. `false` — мимо него.
    pub fn press_bell(&mut self, at: (i32, i32)) -> bool {
        let hit = self.bell_area().is_some_and(|area| holds(area, at));
        if hit {
            self.open_farm();
        }
        hit
    }

    /// Журнал на доске хозяйства.
    pub(super) fn open_farm(&mut self) {
        self.shelf = Shelf::Farm;
        self.open_journal();
    }

    /// Кнопка журнала на экране: если кто-то зовёт, он открывается сразу на доске.
    pub(super) fn press_diary(&mut self) {
        if self.journal.is_none() && self.calls().is_some() {
            self.open_farm();
        } else {
            self.toggle_journal();
        }
    }

    pub(super) fn draw_bell(&self, canvas: &mut Canvas) {
        let (Some([x, y, wide, tall]), Some(calls)) = (self.bell_area(), self.calls()) else {
            return;
        };
        let area = Rect::new(x as f32, y as f32, wide as f32, tall as f32);
        canvas.fill(area, VEIL, (0, 0));
        let swing = self.now.swing;
        let lean = ((swing * 18.).sin() * 2. * swing).round() as i32;
        let (u, v) = (x + 9 + lean, y + tall / 2);
        // Ушко, купол, юбка, язычок и блик.
        for (dx, dy, w, h) in [
            (-1, -7, 2, 1),
            (-2, -6, 4, 1),
            (-3, -5, 6, 6),
            (-4, 1, 8, 2),
            (-5, 3, 10, 1),
            (-1, 5, 2, 1),
        ] {
            canvas.rect(u + dx, v + dy, w, h, ASKS);
        }
        canvas.rect(u - 2, v - 4, 1, 4, LINE);
        canvas.label(x + wide - 8, y + tall - 10, 1, &calls, LINE);
    }

    /// Сколько зовут — на кнопке журнала (`TouchControls`).
    pub(super) fn draw_calls(&self, canvas: &mut Canvas) {
        let Some(calls) = self.calls().filter(|_| self.device == Device::Touch) else {
            return;
        };
        let Round { x, y, r } = self.pad.key(Key::Diary);
        let away = r * 68 / 100;
        let badge = Round {
            x: x + away,
            y: y - away,
            r: 7,
        };
        canvas.circle(badge, (ASKS, 1.), (RIM, 1.));
        let left = badge.x - text::width(&calls, 1) / 2 + 1;
        canvas.label(left, badge.y - 3, 1, &calls, DIGIT);
    }
}
