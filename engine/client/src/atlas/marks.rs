//! «Знаки цвета на лучах» из настроек игры (ADR-030). В атласе можно
//! рассмотреть все семь знаков до входа в мир, даже если они выключены.
use super::{ink, Canvas};
use crate::title::{centered, page, shade, wide_button, GOLD, LIGHT, MINT, TEXT};
use crate::{keys::Labels, scene, screen::Device, worlds, Action, App, Touch};
use mur_glitch_core::{art::pal::BEAM, godot::Variant, machines::marks};

pub(super) const LEFT: i32 = 317;
const OPEN: [i32; 4] = [LEFT, 36, 84, 46];
const BACK: [i32; 4] = [117, 245, 162, 50];
const SWITCH: [i32; 4] = [295, 245, 230, 50];

#[derive(Clone, Copy, PartialEq, Eq)]
pub(crate) enum Card {
    Hidden,
    Guide,
    Failed,
}

impl Card {
    pub fn open(self) -> bool {
        self != Self::Hidden
    }

    pub fn button(self, x: i32, y: i32) -> Option<Action> {
        let inside = |[u, v, w, h]: [i32; 4]| (u..u + w).contains(&x) && (v..v + h).contains(&y);
        if !self.open() {
            return inside(OPEN).then_some(Action::Bag);
        }
        if inside(BACK) {
            Some(Action::Close)
        } else {
            inside(SWITCH).then_some(Action::Enter)
        }
    }
}

impl App {
    pub(crate) fn choose_marks(&mut self, action: Action) {
        if !self.marks.open() {
            self.marks = Card::Guide;
            self.refusal = None;
            // Забираем у карты и второй палец, который мог вести по ней туман.
            self.touches
                .values_mut()
                .for_each(|touch| *touch = Touch::Blocked);
            return;
        }
        match action {
            Action::Close | Action::Atlas | Action::Jump | Action::Bag => self.marks = Card::Hidden,
            Action::Enter => {
                let on = !self.profile.color_marks;
                if worlds::set(&self.worlds, "access", "color_marks", Variant::Bool(on)).is_ok() {
                    self.profile.color_marks = on;
                    self.marks = Card::Guide;
                } else {
                    self.marks = Card::Failed;
                }
            }
            _ => {}
        }
    }

    pub(crate) fn draw_marks(&self, c: &mut Canvas) {
        let on = self.profile.color_marks;
        let labels = Labels {
            device: self.device,
            keys: self.profile.keys,
        };
        let key = match self.device {
            Device::Keys => labels.key("I"),
            Device::Gamepad => "R3",
            Device::Touch => "",
        };
        let accent = if on { MINT } else { TEXT };
        let pointer = self.atlas_pointer();
        let lang = c.lang;
        crate::title::toggle(c, OPEN.into(), on, pointer.over(OPEN));
        centered(c, 359, 43, 2, lang.text("Знаки"), accent);
        let state = lang.text(if on { "Да" } else { "Нет" });
        let status = if key.is_empty() {
            state.into()
        } else {
            format!("{key} / {state}")
        };
        centered(c, 359, 66, 1, &status, LIGHT);
        if !self.marks.open() {
            return;
        }

        page(c, lang.text("Знаки цвета на лучах"), 3);
        pointer.cover();
        for (x, mask) in (110..).step_by(70).zip([1, 2, 4, 3, 6, 5, 7]) {
            let color = ink(BEAM[usize::from(mask)]);
            c.rect(x - 29, 112, 58, 4, color);
            bead(c, x, 114, 5, mask);
            centered(c, x, 144, 1, lang.text(scene::color(mask)), TEXT);
        }
        centered(c, 320, 168, 2, lang.text("Как смешиваются цвета"), GOLD);
        for (x, a, b) in [(154, 1, 2), (320, 2, 4), (486, 1, 4)] {
            bead(c, x - 50, 212, 3, a);
            centered(c, x - 25, 205, 2, "+", TEXT);
            bead(c, x, 212, 3, b);
            for y in [208, 214] {
                c.rect(x + 20, y, 11, 2, TEXT);
            }
            bead(c, x + 50, 212, 3, a | b);
        }
        let (back, toggle) = match self.device {
            Device::Keys => ("Esc", "Enter"),
            Device::Gamepad => ("B", "A"),
            Device::Touch => ("", ""),
        };
        let name = |key: &str, text: &str| {
            if key.is_empty() {
                text.to_owned()
            } else {
                format!("{key}  {text}")
            }
        };
        wide_button(
            c,
            BACK.into(),
            &name(back, lang.text("Назад")),
            pointer.over(BACK),
            shade(pointer.over(BACK), false),
        );
        crate::title::toggle(c, SWITCH.into(), on, pointer.over(SWITCH));
        let switch = lang.fill("Знаки: {state}", &[("state", state)]);
        crate::title::wide_label(c, SWITCH.into(), &name(toggle, &switch));
        if self.marks == Card::Failed {
            let failed = lang.text("Не удалось сохранить настройку");
            centered(c, 320, 306, 1, failed, GOLD);
        }
    }
}

fn bead(c: &mut Canvas, x: i32, y: i32, n: i32, mask: u8) {
    let tint = BEAM[usize::from(mask)];
    c.rect(
        x - 4 * n,
        y - 4 * n,
        8 * n,
        8 * n,
        ink(marks::background(tint)),
    );
    for (dy, row) in [-3, -1, 1].into_iter().zip(marks::glyph(mask)) {
        for (dx, on) in [-3, -1, 1].into_iter().zip(row) {
            if on {
                c.rect(x + dx * n, y + dy * n, 2 * n, 2 * n, ink(tint));
            }
        }
    }
}
