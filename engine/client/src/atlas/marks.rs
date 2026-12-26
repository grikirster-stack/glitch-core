//! «Знаки цвета на лучах» из настроек игры (ADR-030). В атласе можно
//! рассмотреть все семь знаков до входа в мир, даже если они выключены.
use super::{ink, text, Canvas, GOLD, INK, IVORY, MINT};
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
        let accent = if on { MINT } else { IVORY };
        panel(
            c,
            OPEN,
            if on { MINT } else { 0x735985 },
            if on { 0x22525b } else { INK },
        );
        centered(c, 359, 43, 2, "Знаки", accent);
        let state = if on { "Да" } else { "Нет" };
        let status = if key.is_empty() {
            state.into()
        } else {
            format!("{key} / {state}")
        };
        centered(c, 359, 66, 1, &status, accent);
        if !self.marks.open() {
            return;
        }

        for y in 0..c.size.1 {
            for dot in c.row(y) {
                *dot = 0xff000000 | super::blend(*dot, 0x110e21, 182);
            }
        }
        panel(c, [48, 31, 544, 298], 0x9675a3, INK);
        centered(c, 320, 51, 3, "Знаки цвета на лучах", IVORY);
        for (x, mask) in (110..).step_by(70).zip([1, 2, 4, 3, 6, 5, 7]) {
            let color = ink(BEAM[usize::from(mask)]);
            c.rect(x - 29, 112, 58, 4, color);
            bead(c, x, 114, 5, mask);
            centered(c, x, 144, 1, scene::color(mask), IVORY);
        }
        centered(c, 320, 168, 2, "Как смешиваются цвета", GOLD);
        for (x, a, b) in [(154, 1, 2), (320, 2, 4), (486, 1, 4)] {
            bead(c, x - 50, 212, 3, a);
            centered(c, x - 25, 205, 2, "+", IVORY);
            bead(c, x, 212, 3, b);
            for y in [208, 214] {
                c.rect(x + 20, y, 11, 2, IVORY);
            }
            bead(c, x + 50, 212, 3, a | b);
        }
        let (back, toggle) = match self.device {
            Device::Keys => ("Esc", "Enter"),
            Device::Gamepad => ("B", "A"),
            Device::Touch => ("", ""),
        };
        panel(c, BACK, 0x92799e, 0x352843);
        panel(c, SWITCH, MINT, if on { 0x22525b } else { INK });
        let name = |key: &str, text: &str| {
            if key.is_empty() {
                text.to_owned()
            } else {
                format!("{key}  {text}")
            }
        };
        centered(c, 198, 263, 2, &name(back, "Назад"), IVORY);
        centered(
            c,
            410,
            263,
            2,
            &name(toggle, &format!("Знаки: {state}")),
            MINT,
        );
        if self.marks == Card::Failed {
            centered(c, 320, 306, 1, "Не удалось сохранить настройку", GOLD);
        }
    }
}

pub(super) fn panel(c: &mut Canvas, [x, y, w, h]: [i32; 4], rim: u32, fill: u32) {
    c.panel(x, y, w, h, rim);
    c.panel(x + 2, y + 2, w - 4, h - 4, fill);
}

pub(super) fn centered(c: &mut Canvas, x: i32, y: i32, size: i32, line: &str, color: u32) {
    c.label(x - text::width(line, size) / 2, y, size, line, color);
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
