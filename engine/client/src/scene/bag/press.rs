//! Живые кнопки. Нажатую видно сразу, и светится она ещё миг после того, как палец убрали: пока он на ней, её под ним
//! не разглядеть. Вид один на все окна, поэтому рисуется он поверх готового окна.
#[cfg(test)]
mod tests;

use super::{Area, Scene, SWIPE};
use crate::render::Canvas;
use std::fmt::Debug;

/// За столько секунд отпущенная кнопка гаснет.
const FADES: f64 = 0.35;

/// Где кнопка стоит и какая она. По второму видно, та ли она ещё после нажатия: на новой странице на том же месте
/// бывает другая, а её никто не нажимал.
pub(super) type Button = (Area, String);

/// Кнопка под этой точкой.
pub(super) fn button_at<K: Debug>(
    at: (i32, i32),
    buttons: impl IntoIterator<Item = (K, Area)>,
) -> Option<Button> {
    let mut buttons = buttons.into_iter();
    let (which, area) = buttons.find(|(_, area)| area.holds(at))?;
    Some((area, format!("{which:?}")))
}

/// Кнопка, которую нажали последней.
pub(in crate::scene) struct Pressed {
    /// Где она в кадре и где её коснулись.
    area: Area,
    from: (i32, i32),
    is_held: bool,
    /// Сколько секунд назад её отпустили.
    age: f64,
}

/// Окошко имени и редактор меряют кадр своими прямоугольниками.
fn on_frame(button: Option<([i32; 4], String)>) -> Option<Button> {
    let ([x, y, wide, tall], which) = button?;
    Some((Area(x, y, wide, tall), which))
}

impl Scene {
    /// Кнопка открытого окна под мышью, пальцем или рамкой, в точках кадра. Порядок окон тот же, что у нажатия.
    fn button_under(&self) -> Option<Button> {
        // Одни окна стоят на обычном кадре посередине, другие занимают весь.
        let (left, top) = self.shape.stage();
        let on_stage = |button: Option<Button>| {
            let (Area(x, y, wide, tall), which) = button?;
            Some((Area(left + x, top + y, wide, tall), which))
        };
        match () {
            () if self.is_naming() => on_frame(self.name_under()),
            () if self.is_paused() => on_stage(self.pause_under()),
            () if self.is_chatting() => on_stage(self.chat_under()),
            () if self.has_finale() => on_stage(on_frame(self.finale_under())),
            () if self.station.is_some() => on_stage(self.station_under()),
            () if self.logbook.is_some() => on_stage(self.logbook_under()),
            () if self.sample.is_some() => on_stage(self.sample_under()),
            () if self.neuron.is_some() => self.neuron_under(),
            () if self.clockwork.is_some() => self.clockwork_under(),
            () if self.display.is_some() => self.display_under(),
            () if self.board.is_some() => on_stage(self.board_under()),
            () if self.clues.is_some() => on_stage(self.clues_under()),
            () if self.score.is_some() => on_stage(self.score_under()),
            () if self.postcard.is_some() => on_stage(self.postcard_under()),
            () if self.storybook.is_some() => on_stage(self.storybook_under()),
            () if self.chant.is_some() => self.chant_under(),
            () if self.at_meeting() => self.meeting_under(),
            () if self.lookout.as_ref().is_some_and(|l| l.is_answering()) => self.answers_under(),
            () if self.lookout.is_some() => on_stage(self.telescope_under()),
            () if self.journal.is_some() => on_stage(self.journal_under()),
            () if self.schemes.is_some() => self.scheme_under(),
            () if self.window.open => on_stage(button_at(self.cursor(), self.spots())),
            () => on_frame(self.editor_under()),
        }
    }

    /// Есть ли в этой точке кадра кнопка, на которую телефон отвечает толчком. На пульте это те, что открывают окно
    /// или переключают: от прыжка и лапы он бы не умолкал.
    pub fn on_button(&mut self, at: (i32, i32)) -> bool {
        if self.has_window() || self.is_naming() || self.editor.is_some() {
            let before = std::mem::replace(&mut self.pointer, at);
            let button = self.button_under();
            self.pointer = before;
            return button.is_some();
        }
        self.by_touch() && !self.world.hero.is_dead() && self.switch_at(at)
    }

    /// Сделать то, что делает нажатие, и зажечь кнопку. Сменилась страница — светиться нечему: ответ — она сама.
    pub(in crate::scene) fn light<T>(&mut self, act: impl FnOnce(&mut Self) -> T) -> T {
        let (from, button) = (self.pointer, self.button_under());
        let answer = act(self);
        let button = button.filter(|button| self.button_under().as_ref() == Some(button));
        self.pressed = button.map(|(area, _)| Pressed {
            area,
            from,
            is_held: true,
            age: 0.,
        });
        answer
    }

    /// Палец или мышь едут по окну: список под ними листается.
    pub(super) fn slip(&mut self) {
        let (x, y) = self.pointer;
        self.pressed.take_if(|pressed| {
            let (u, v) = pressed.from;
            (x - u).abs().max((y - v).abs()) >= SWIPE
        });
    }

    /// Кнопку отпустили. Дело, которое ждало этого, могло сменить страницу.
    pub(super) fn dim<T>(&mut self, act: impl FnOnce(&mut Self) -> T) -> T {
        let button = self.button_under();
        let answer = act(self);
        if self.button_under() != button {
            self.pressed = None;
        }
        self.let_go();
        answer
    }

    /// Палец убрали или касание отменила сама система: дальше кнопка гаснет.
    pub fn let_go(&mut self) {
        if let Some(pressed) = &mut self.pressed {
            pressed.is_held = false;
        }
    }

    pub(in crate::scene) fn step_pressed(&mut self, seconds: f64) {
        let is_open = self.has_window() || self.is_naming() || self.editor.is_some();
        self.pressed.take_if(|pressed| {
            if !pressed.is_held {
                pressed.age += seconds;
            }
            pressed.age >= FADES || !is_open
        });
    }

    pub(in crate::scene) fn draw_pressed(&self, canvas: &mut Canvas) {
        if let Some(Pressed { area, age, .. }) = &self.pressed {
            let Area(x, y, wide, tall) = *area;
            canvas.shine((x, y, wide, tall), (1. - age / FADES) as f32);
        }
    }
}
