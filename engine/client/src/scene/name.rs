//! Окошко имени: миру, наброску в альбоме (SketchNameBox) и своей схеме в тетради. С клавиатурой буквы приходят с неё, а
//! пальцу и геймпаду клавиши рисуем. «Как есть» оставляет прежнее имя.
use super::{
    editor::{inside, Area},
    Device, Frame, Scene,
};
use crate::{
    render::Canvas,
    text,
    title::{self, name::ROWS},
    tr::Lang,
    worlds::{self, history::Named},
    App, Button,
};
use mur_glitch_core::legacy_save::{clean_title, TITLE_MAX};

const LIMIT: usize = 40;
const FOOT: usize = 4;

pub(super) struct Name {
    pub text: String,
    /// О чём окошко спрашивает и как это назвать на узком экране.
    ask: [&'static str; 2],
    world: bool,
    replace: Option<Box<Named>>,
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
    pub fn new(title: &str, ask: [&'static str; 2], lang: Lang) -> Self {
        let text: String = title.chars().take(LIMIT).collect();
        let latin = lang.is_latin();
        Self {
            cursor: text.len(),
            text,
            ask,
            world: false,
            replace: None,
            selected: true,
            latin,
            // Рамка геймпада встаёт на первую букву азбуки: «А» или «A».
            focus: (2, if latin { 0 } else { 3 }),
        }
    }

    pub fn world(title: &str, lang: Lang) -> Self {
        let ask = ["Название мира (до 24 букв)", "Название мира"];
        let mut name = Self::new(&clean_title(title), ask, lang);
        name.world = true;
        name
    }

    pub fn text(&mut self, ch: char) {
        if ch.is_control() {
            return;
        }
        if self.selected {
            self.erase();
        }
        let limit = if self.world { TITLE_MAX } else { LIMIT };
        if self.text.chars().count() < limit {
            self.replace = None;
            self.text.insert(self.cursor, ch);
            self.cursor += ch.len_utf8();
        }
    }

    pub fn erase(&mut self) {
        self.replace = None;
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
        let [heading, short] = if self.replace.is_some() {
            ["Заменить мир с этим именем?", "Заменить мир?"]
        } else if self.world && Named::reserved(&clean_title(&self.text)) {
            ["Имя занято мастерской", "Выбери другое имя"]
        } else if self.world
            && !self.text.is_empty()
            && !self.text.chars().any(worlds::title_letter)
        {
            ["В названии нужны буквы или цифры", "Введи название"]
        } else {
            self.ask
        }
        .map(|words| scene.lang.shown(words));
        let [u, v, wide, tall] = layout.field;
        if wide < 10 || tall < 6 {
            return;
        }
        let heading = if text::width(&heading, 1) <= wide {
            &heading
        } else {
            &short
        };
        let big = if v - y >= 20 { 2 } else { 1 };
        let (n, heading) = text::squeeze(heading, big, wide);
        let ink = if self.replace.is_some() {
            title::GOLD
        } else {
            title::MINT
        };
        canvas.label(u, y + (v - y - 7 * n) / 2, n, &heading, ink);
        title::panel(canvas, (u, v, wide, tall), title::BORDER, title::INK);
        let (size, left, cursor) = self.line(layout.field);
        let mut line = canvas.part((u + 1, v + 1), (wide - 2, tall - 2));
        let top = (tall - 7 * size) / 2 - 1;
        if self.selected && !self.text.is_empty() {
            line.rect(
                left - 3,
                top - 2,
                cursor - left + 4,
                7 * size + 4,
                title::shade(true, false),
            );
        } else {
            line.rect(cursor - 1, top - 2, 2, 7 * size + 4, title::MINT);
        }
        if self.text.is_empty() {
            line.label(9, top, size, &short, title::LIGHT);
        } else {
            line.label(left - 1, top, size, &self.text, title::TEXT);
        }
        let switch = if self.latin { "АБВ" } else { "ABC" };
        let compact = layout.keyboard && wide < 260;
        let mut labels = if compact {
            ["Назад", switch, "_", "Del", "Да"]
        } else {
            ["Как есть", switch, "Пробел", "Стереть", "Готово"]
        };
        if self.world && !compact {
            labels[0] = "Назад";
            labels[4] = if self.replace.is_some() {
                "Заменить"
            } else {
                "Сохранить"
            };
        }
        let labels = labels.map(|label| match label {
            // Буквы на клавише — не слово.
            "АБВ" => label,
            _ => scene.lang.text(label),
        });
        for (row, col, area @ [x, y, w, h]) in self.keys(layout) {
            let hot = match scene.device {
                Device::Gamepad => self.focus == (row, col),
                Device::Keys => inside(area, scene.pointer),
                Device::Touch => false,
            };
            if self.replace.is_some() && (row, col) == (FOOT, 4) {
                let edge = if hot { title::MINT } else { title::BORDER };
                title::panel(canvas, (x, y, w, h), edge, title::CONFIRM);
            } else {
                title::control(canvas, (x, y, w, h), hot);
            }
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
                    &text::cut(labels[col], text::fit(w / size + 1)),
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

impl Scene {
    /// Одно и то же окошко у паузы, тетради схем и редактора карты.
    fn name(&self) -> Option<&Name> {
        if let Some(name) = self.pause.as_ref().and_then(|pause| pause.save_as.as_ref()) {
            return Some(name);
        }
        match &self.schemes {
            Some(book) => book.name.as_ref(),
            None => self.sketch_name(),
        }
    }

    fn name_mut(&mut self) -> Option<&mut Name> {
        if self.pause.is_some() {
            return self.pause.as_mut()?.save_as.as_mut();
        }
        if self.schemes.is_none() {
            return self.sketch_name_mut();
        }
        self.schemes.as_mut()?.name.as_mut()
    }

    /// Пишут ли сейчас имя: буквы идут ему, а не котику.
    pub(crate) fn is_naming(&self) -> bool {
        self.name().is_some()
    }

    pub(super) fn draw_name(&self, canvas: &mut Canvas) {
        if let Some(name) = self.name() {
            name.draw(self, canvas);
            self.draw_pressed(canvas);
        }
    }

    /// Клавиша окошка под мышью или пальцем: где она в кадре и какая.
    pub(super) fn name_under(&self) -> Option<(Area, String)> {
        let mut keys = self.name()?.keys(Layout::new(self.shape, self.device));
        let (row, col, area) = keys.find(|&(_, _, area)| inside(area, self.pointer))?;
        Some((area, format!("{row} {col}")))
    }
}

impl App {
    /// В игровом окне Enter и его отпускание нужно передать как клавиши.
    pub fn has_name_box(&self) -> bool {
        self.scene.as_ref().is_some_and(|scene| scene.is_naming())
    }

    /// Знак с клавиатуры. Enter — «Готово», Esc — «Как есть».
    pub(crate) fn name_char(&mut self, ch: char) {
        match ch {
            '\r' | '\n' if self.controller.confirming() || !self.touches.is_empty() => return,
            '\r' | '\n' => return self.close_name_box(true),
            '\u{1b}' => return self.close_name_box(false),
            _ => (),
        }
        let scene = self.scene.as_mut();
        let Some(name) = scene.and_then(|scene| scene.name_mut()) else {
            return;
        };
        if ch == '\u{8}' {
            name.erase();
        } else {
            name.text(ch);
        }
    }

    pub(crate) fn name_press(&mut self, at: (i32, i32)) {
        let Some(scene) = &mut self.scene else { return };
        let (shape, device) = (scene.shape, scene.device);
        scene.pointer = at;
        let done = scene.light(|scene| scene.name_mut()?.press(shape, device, at));
        if let Some(save) = done {
            scene.pressed = None;
            self.close_name_box(save);
        }
    }

    pub(crate) fn name_pad(&mut self, button: Button) {
        let scene = self.scene.as_mut();
        if let Some(save) = scene.and_then(|scene| scene.name_mut()?.pad(button)) {
            self.close_name_box(save);
        }
    }

    /// Не менять чужую карту двумя пальцами или одновременным
    /// подтверждением с клавиатуры и геймпада.
    fn save_named(&mut self, mut name: Name) {
        self.settle();
        let overlap = self.overlapping_confirmations();
        let Some(scene) = &mut self.scene else { return };
        let Some(pause) = &mut scene.pause else {
            return;
        };
        let title = clean_title(&name.text);
        if overlap || !title.chars().any(worlds::title_letter) || Named::reserved(&title) {
            pause.save_as = Some(name);
            return;
        }
        let target = if let Some(target) = name.replace.take() {
            *target
        } else {
            let Ok(target) = Named::pick(&self.worlds, &title, self.version.as_ref()) else {
                scene.warn("Не удалось открыть сохранение");
                return;
            };
            if target.occupied() {
                name.replace = Some(Box::new(target));
                pause.save_as = Some(name);
                return;
            }
            target
        };
        let saved = self.write_world(Some(&target));
        if let Some(scene) = &mut self.scene {
            if saved.is_ok() {
                scene.saved();
            } else {
                scene.warn("Мир изменился или не записался. Попробуй ещё раз");
            }
        }
    }

    pub(crate) fn close_name_box(&mut self, save: bool) {
        if let Some(pause) = self.scene.as_mut().and_then(|scene| scene.pause.as_mut()) {
            if let Some(name) = pause.save_as.take() {
                if save {
                    self.save_named(name);
                }
                return;
            }
        }
        match &mut self.scene {
            Some(scene) if scene.schemes.is_some() => scene.finish_scheme_name(save),
            _ => self.finish_sketch_name(save),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::screen::STAGE;

    #[test]
    fn typing_replaces_the_selection_and_counts_letters() {
        let mut name = Name::new("Набросок 7", ["Имя наброска"; 2], Lang::default());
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
        let mut name = Name::new("Дом", ["Имя наброска"; 2], Lang::default());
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

    /// Русские буквы на клавишах — русскому игроку, латинские — всем остальным, и рамка сразу стоит на «А».
    #[test]
    fn the_keys_start_with_the_letters_of_the_player() {
        for (code, first) in [("ru", "А"), ("en", "A"), ("tr", "A"), ("id", "A")] {
            let mut name = Name::world("Дом", Lang::from_code(code));
            assert_eq!(name.pad(Button::A), None);
            assert_eq!(name.text, first, "{code}");
        }
    }

    /// Окошко имени на языке игрока: что спрашивают, чем имя не годится и какие кнопки. Само имя остаётся как есть.
    #[test]
    fn the_box_speaks_every_language() {
        use crate::scene::tests::{
            proof::{proofread, Proof},
            terrace,
        };
        let asks = [
            ["Название мира (до 24 букв)", "Название мира"],
            ["Набросок в альбоме. Как его назвать?", "Имя наброска"],
            ["Новое имя наброска", "Имя наброска"],
            ["Как назвать схему?", "Имя схемы"],
        ];
        let typed = &["дом у речки", "мастерская 1"];
        proofread(Proof::typed("name", typed), terrace, |scene, look| {
            scene.open_pause();
            let mut show = |scene: &mut Scene, name: Name, step: &str| {
                scene.pause.as_mut().unwrap().save_as = Some(name);
                look(scene, step);
            };
            for (i, ask) in asks.into_iter().enumerate() {
                for title in ["", "Дом у речки"] {
                    let mut name = Name::new(title, ask, scene.lang);
                    name.world = i == 0;
                    name.latin ^= title.is_empty();
                    show(scene, name, &format!("ask{i}-{}", title.len()));
                }
            }
            for (step, title) in [("letters", ".."), ("reserved", "Мастерская 1")] {
                let mut name = Name::world("", scene.lang);
                name.text = title.into();
                show(scene, name, step);
            }
            let folder = std::env::temp_dir().join("mur-name-nowhere");
            let mut name = Name::world("Дом у речки", scene.lang);
            let target = Named::pick(&folder, "Дом у речки", None);
            name.replace = Some(Box::new(target.ok().unwrap()));
            show(scene, name, "replace");
        });
    }
}
