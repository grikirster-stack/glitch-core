//! SketchNameBox. Набросок уже сохранён, «Как есть» оставляет его имя.
use crate::{
    scene::editor::{inside, Area, Canvas, Device, Frame, Scene},
    text,
    title::{self, name::ROWS},
    Button,
};

const LIMIT: usize = 40;
const FOOT: usize = 4;

pub(in crate::scene) struct Name {
    pub id: i64,
    pub text: String,
    pub fresh: bool,
    selected: bool,
    cursor: usize,
    latin: bool,
    focus: (usize, usize),
}

#[derive(Clone, Copy)]
struct Layout {
    plate: Area,
    field: Area,
    keyboard: bool,
    step: i32,
}

impl Layout {
    fn new(shape: Frame, device: Device) -> Self {
        let [l, t, r, b] = shape.insets;
        let (wide, tall) = (shape.size.0 - l - r, shape.size.1 - t - b);
        let keyboard = device != Device::Keys;
        let step = ((48. * shape.thumb).round() as i32)
            .min((tall - 16) / 7)
            .max(1);
        let (w, h) = if keyboard {
            ((wide - 12).min(13 * step.max(44) + 20), 7 * step + 8)
        } else {
            ((wide - 24).min(440), (tall - 12).min(168))
        };
        let x = l + (wide - w) / 2;
        let y = t + (tall - h) * 22 / 100;
        let field = if keyboard {
            [x + 10, y + step, w - 20, step - 4]
        } else {
            [x + 16, y + h * 52 / 168, w - 32, h * 34 / 168]
        };
        Self {
            plate: [x, y, w, h],
            field,
            keyboard,
            step,
        }
    }

    fn key(self, row: usize, col: usize, count: usize) -> Option<Area> {
        let [x, y, w, h] = self.field;
        if !self.keyboard {
            let width = 128.min((w - 10) / 2);
            let u = match col {
                0 => x + w - 2 * width - 10,
                4 => x + w - width,
                _ => return None,
            };
            return Some([u, self.plate[1] + self.plate[3] - h - 16, width, h]);
        }
        let pitch = w / if row == FOOT { 5 } else { 13 };
        let left = x + (w - pitch * count as i32) / 2;
        let top = y + self.step * (row as i32 + 1);
        Some([left + col as i32 * pitch + 1, top, pitch - 2, h])
    }
}

impl Name {
    pub fn new(id: i64, title: &str) -> Self {
        let text: String = title.chars().take(LIMIT).collect();
        Self {
            id,
            cursor: text.len(),
            text,
            fresh: true,
            selected: true,
            latin: false,
            focus: (2, 3), // А
        }
    }

    pub fn text(&mut self, ch: char) {
        if ch.is_control() {
            return;
        }
        if self.selected {
            self.erase();
        }
        if self.text.chars().count() < LIMIT {
            self.text.insert(self.cursor, ch);
            self.cursor += ch.len_utf8();
        }
    }

    pub fn erase(&mut self) {
        if self.selected {
            self.selected = false;
            self.text.clear();
            self.cursor = 0;
        } else if let Some((i, _)) = self.text[..self.cursor].char_indices().next_back() {
            self.text.remove(i);
            self.cursor = i;
        }
    }

    fn count(&self, row: usize) -> usize {
        if row == FOOT {
            5
        } else {
            ROWS[self.latin as usize][row].chars().count()
        }
    }

    fn keys(&self, layout: Layout) -> impl Iterator<Item = (usize, usize, Area)> + '_ {
        let first = if layout.keyboard { 0 } else { FOOT };
        (first..=FOOT).flat_map(move |row| {
            let count = self.count(row);
            (0..count).filter_map(move |col| Some((row, col, layout.key(row, col, count)?)))
        })
    }

    fn switch(&mut self) {
        self.latin = !self.latin;
        self.focus.1 = self.focus.1.min(self.count(self.focus.0) - 1);
    }

    fn activate(&mut self) -> Option<bool> {
        let (row, col) = self.focus;
        if row == FOOT {
            match col {
                0 => return Some(false),
                1 => self.switch(),
                2 => self.text(' '),
                3 => self.erase(),
                _ => return Some(true),
            }
        } else {
            let mut ch = ROWS[self.latin as usize][row].chars().nth(col)?;
            if !self.selected && self.text[..self.cursor].ends_with(char::is_alphabetic) {
                ch = ch.to_lowercase().next()?;
            }
            self.text(ch);
        }
        None
    }

    pub fn pad(&mut self, button: Button) -> Option<bool> {
        let (row, col) = self.focus;
        let n = self.count(row);
        match button {
            Button::A => return self.activate(),
            Button::B | Button::Back => return Some(false),
            Button::Start => return Some(true),
            Button::X => self.erase(),
            Button::Y => self.switch(),
            Button::Left => self.focus.1 = (col + n - 1) % n,
            Button::Right => self.focus.1 = (col + 1) % n,
            Button::Up | Button::Down => {
                let dy = if button == Button::Up { FOOT } else { 1 };
                let next = (row + dy) % (FOOT + 1);
                self.focus = (next, (2 * col + 1) * self.count(next) / (2 * n));
            }
            _ => {}
        }
        None
    }

    // На узком экране двигаем строку вместе с курсором.
    fn line(&self, [_, _, w, h]: Area) -> (i32, i32, i32) {
        let size = if h >= 22 && text::width(&self.text, 2) <= w - 18 {
            2
        } else {
            1
        };
        let offset = text::width(&self.text[..self.cursor], size);
        let left = 8.min(w - 8 - offset);
        (size, left, left + offset)
    }

    /// None — продолжить ввод, Some(true) — «Готово», Some(false) — «Как есть».
    pub fn press(&mut self, shape: Frame, device: Device, at: (i32, i32)) -> Option<bool> {
        let layout = Layout::new(shape, device);
        if inside(layout.field, at) {
            let (size, left, _) = self.line(layout.field);
            let mut x = layout.field[0] + left;
            self.selected = false;
            self.cursor = self.text.len();
            for (i, ch) in self.text.char_indices() {
                let width = text::width(ch.encode_utf8(&mut [0; 4]), size);
                if at.0 < x + width / 2 {
                    self.cursor = i;
                    break;
                }
                x += width;
            }
            return None;
        }
        let (row, col, _) = self.keys(layout).find(|&(_, _, area)| inside(area, at))?;
        self.focus = (row, col);
        self.activate()
    }

    pub fn draw(&self, scene: &Scene, canvas: &mut Canvas) {
        let layout = Layout::new(scene.shape, scene.device);
        let [x, y, w, h] = layout.plate;
        canvas.veil([0, 0, 0, 89]);
        title::panel(canvas, (x, y, w, h), title::BORDER, title::BACKGROUND);
        let heading = if self.fresh {
            "Набросок в альбоме. Как его назвать?"
        } else {
            "Новое имя наброска"
        };
        let [u, v, wide, tall] = layout.field;
        if wide < 10 || tall < 6 {
            return;
        }
        let heading = if text::width(heading, 1) <= wide {
            heading
        } else {
            "Имя наброска"
        };
        let n = if text::width(heading, 2) <= wide && v - y >= 20 {
            2
        } else {
            1
        };
        canvas.label(u, y + (v - y - 7 * n) / 2, n, heading, title::MINT);
        title::panel(canvas, (u, v, wide, tall), title::BORDER, title::INK);
        let (size, left, cursor) = self.line(layout.field);
        let mut line = canvas.part((u + 1, v + 1), (wide - 2, tall - 2));
        let top = (tall - 7 * size) / 2 - 1;
        if self.selected && !self.text.is_empty() {
            line.rect(left - 3, top - 2, cursor - left + 4, 7 * size + 4, 0x31516a);
        } else {
            line.rect(cursor - 1, top - 2, 2, 7 * size + 4, title::MINT);
        }
        if self.text.is_empty() {
            line.label(9, top, size, "Имя наброска", title::LIGHT);
        } else {
            line.label(left - 1, top, size, &self.text, title::TEXT);
        }
        let switch = if self.latin { "АБВ" } else { "ABC" };
        let labels = if layout.keyboard && wide < 260 {
            ["Назад", switch, "_", "Del", "Да"]
        } else {
            ["Как есть", switch, "Пробел", "Стереть", "Готово"]
        };
        for (row, col, area @ [x, y, w, h]) in self.keys(layout) {
            let hot = match scene.device {
                Device::Gamepad => self.focus == (row, col),
                Device::Keys => inside(area, scene.pointer),
                Device::Touch => false,
            };
            title::control(canvas, (x, y, w, h), hot);
            if row == FOOT {
                let size = if h >= 24 && text::width(labels[col], 2) <= w - 6 {
                    2
                } else {
                    1
                };
                title::centered(
                    canvas,
                    x + w / 2,
                    y + (h - 7 * size) / 2,
                    size,
                    labels[col],
                    title::TEXT,
                );
            } else {
                let ch = ROWS[self.latin as usize][row].chars().nth(col).unwrap();
                let n = (w.min(h) / 10).clamp(1, 3);
                title::centered(
                    canvas,
                    x + w / 2,
                    y + (h - 7 * n) / 2,
                    n,
                    ch.encode_utf8(&mut [0; 4]),
                    title::TEXT,
                );
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::screen::STAGE;

    #[test]
    fn typing_replaces_the_selection_and_counts_letters() {
        let mut name = Name::new(7, "Набросок 7");
        assert_eq!(name.pad(Button::A), None);
        assert_eq!(name.text, "А");
        for _ in 0..50 {
            name.text('ё');
        }
        name.erase();
        assert_eq!(name.text.chars().count(), LIMIT - 1);
        assert_eq!(name.pad(Button::B), Some(false));
        assert_eq!(name.pad(Button::Start), Some(true));
    }

    #[test]
    fn touch_uses_the_same_keys_inside_the_cutouts() {
        let shape = Frame {
            size: (320, 180),
            insets: [24, 8, 12, 14],
            ..STAGE
        };
        let mut name = Name::new(3, "Дом");
        let layout = Layout::new(shape, Device::Touch);
        let mut tap = |row, col| {
            let [x, y, w, h] = layout.key(row, col, name.count(row)).unwrap();
            assert!(x >= 24 && x + w <= 308 && y >= 8 && y + h <= 166);
            name.press(shape, Device::Touch, (x + w / 2, y + h / 2))
        };
        assert_eq!(tap(2, 3), None);
        assert_eq!(tap(FOOT, 4), Some(true));
        assert_eq!(name.text, "А");
    }
}
