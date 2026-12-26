//! Пауза: мир стоит, поверх него меню (scripts/ui/pause_menu.gd). Отсюда смотрят, что нажимать,
//! переставляют клавиши, меняют настройки и уходят к мирам.
mod help;
#[cfg(test)]
mod tests;

use super::{
    draw::{DIM, EDGE, GOOD, PAPER, TEXT, TITLE, WARN},
    steer::nearest,
    Area, Scene,
};
use crate::{
    keys,
    render::{blend, Canvas},
    screen::{Device, STAGE},
    text::{self, wrap},
};
use mur_glitch_core::{
    godot::Variant,
    keymap::{is_free, Keymap, SHIFT},
    profile::Profile,
};

/// О чём меню просит игру: до файлов и других экранов оно само не достаёт.
#[must_use]
#[derive(Debug, PartialEq)]
pub(crate) enum Wish {
    /// Записать мир и вернуться к карте.
    Leave,
    /// Закрыть программу.
    Quit,
    /// Запомнить настройку, поле раздела `access`.
    Set(&'static str, Variant),
}

/// Действия, которые переставляют: обычная клавиша и название (`KeyMap.NAMES`). У остальных ещё
/// нет своих систем.
const ACTIONS: [(u8, &str); 11] = [
    (b'A', "Идти влево"),
    (b'D', "Идти вправо"),
    (b'W', "Вверх: прыжок, лиана"),
    (b'S', "Вниз: слезть, сесть"),
    (b' ', "Прыжок"),
    (SHIFT, "Бежать"),
    (b'E', "Действие рядом"),
    (b'X', "Забрать постройку"),
    (b'Q', "Импульс"),
    (b'I', "Рюкзак"),
    (b'T', "Часы мастерской"),
];
const LEAD: &str = "Нажми на клавишу действия, потом — новую. Esc — передумать.";
const LOUDNESS: [&str; 4] = ["выключен", "тихо", "средне", "громко"];

#[derive(Clone, Copy, Debug, Default, PartialEq)]
enum Page {
    #[default]
    Menu,
    Settings,
    /// Справка. На телефоне она в два листа.
    Help(usize),
    Keys,
}

#[derive(Clone, Copy, Debug, PartialEq)]
enum Button {
    Resume,
    Turn(Page),
    Leave,
    Quit,
    Sound,
    Fatigue,
    Marks,
    Steps,
    /// Клавиша действия из [`ACTIONS`].
    Key(usize),
    /// Все клавиши — как было.
    Usual,
}

#[derive(Default)]
pub(in crate::scene) struct Pause {
    page: Page,
    /// Действие, для которого ждём новую клавишу.
    waits: Option<usize>,
    /// Ответ на последнее нажатие и хорош ли он. Он встаёт на место строки под названием.
    told: (String, bool),
}

/// Размеры под мышь и под палец.
struct Sizes {
    big: i32,
    /// Кнопка и просвет между ними.
    wide: i32,
    tall: i32,
    gap: i32,
    /// Букв в столбцах справки, просвет между ними и между строками.
    letters: [usize; 2],
    space: (i32, i32),
}

static DESK: Sizes = Sizes {
    big: 1,
    wide: 220,
    tall: 26,
    gap: 6,
    letters: [20, 45],
    space: (14, 0),
};

static THUMBS: Sizes = Sizes {
    big: 2,
    wide: 340,
    tall: 46,
    gap: 12,
    letters: [18, 34],
    space: (8, 5),
};

/// Что нажимать, в справке.
const CAP: u32 = 0x8fd8ff;
/// Поля окна: сбоку и снизу, а сверху ещё и название.
const SIDE: i32 = 14;
/// Строка экрана «Клавиши» и сама клавиша.
const KEY_ROW: i32 = 25;
const KEY: (i32, i32) = (64, 20);

/// Страница, разложенная по кадру.
#[derive(Default)]
struct Sheet {
    frame: Option<Area>,
    title: &'static str,
    /// Строка под названием.
    lead: String,
    buttons: Vec<(Button, Area, String)>,
    /// Надписи: где, что и клавиша ли это.
    words: Vec<((i32, i32), String, bool)>,
}

impl Sizes {
    fn line(&self) -> i32 {
        7 * self.big + 4
    }

    /// Начало содержимого от верха окна: над ним название и строка под ним.
    fn head(&self) -> i32 {
        12 + 7 * (self.big + 1) + 8 + self.line() + 6
    }
}

impl Scene {
    pub fn is_paused(&self) -> bool {
        self.pause.is_some()
    }

    /// Поставить мир на паузу. Другие окна закрываются.
    pub fn open_pause(&mut self) {
        if self.is_paused() {
            return;
        }
        self.end_touch();
        self.close_window();
        self.pause = Some(Pause::default());
        self.chirp(1.1);
        if self.device == Device::Gamepad {
            self.lead_pause();
        }
    }

    /// «Назад»: со страницы — в меню, из меню — играть дальше.
    pub(super) fn turn_back(&mut self) {
        let Some(pause) = &mut self.pause else {
            return;
        };
        if pause.waits.take().is_some() {
            pause.told = Default::default();
            return;
        }
        match pause.page {
            Page::Menu => self.resume(),
            Page::Keys => self.turn_pause(Page::Help(0)),
            Page::Settings | Page::Help(_) => self.turn_pause(Page::Menu),
        }
    }

    /// Играть дальше, что бы ни было открыто.
    pub fn resume(&mut self) {
        self.pause = None;
        self.close_window();
    }

    fn turn_pause(&mut self, page: Page) {
        self.pause = Some(Pause {
            page,
            ..Pause::default()
        });
        if self.window.steered {
            self.lead_pause();
        }
    }

    /// Поставить рамку на первую кнопку страницы.
    fn lead_pause(&mut self) {
        let first = self.pause_sheet().buttons.first().map(|button| button.1);
        if let Some(area) = first {
            self.point_to(area);
        }
    }

    /// Рамка на шаг. Из меню она никуда не уходит.
    pub(super) fn steer_pause(&mut self, way: (i32, i32)) {
        let at = self.cursor();
        let places = self.pause_sheet().buttons;
        let places = places.into_iter().map(|(_, area, _)| (area, area));
        let places: Vec<_> = places.collect();
        let now = places.iter().find(|(area, _)| area.holds(at));
        match now.filter(|_| self.window.steered) {
            None => self.lead_pause(),
            Some(&(from, _)) => {
                if let Some((area, _)) = nearest(from, way, places) {
                    self.point_to(area);
                }
            }
        }
    }

    /// Нажали мышью, пальцем или рамкой.
    pub(super) fn press_pause(&mut self) -> Option<Wish> {
        let at = self.cursor();
        let buttons = self.pause_sheet().buttons;
        let button = buttons.into_iter().find(|(_, area, _)| area.holds(at))?.0;
        self.chirp(1.2);
        let pause = self.pause.as_mut()?;
        pause.waits = match button {
            Button::Key(i) if pause.waits != Some(i) => Some(i),
            _ => None,
        };
        pause.told = match button {
            Button::Key(i) if pause.waits.is_some() => {
                let words = format!(
                    "Нажми новую клавишу для «{}». Esc — передумать.",
                    ACTIONS[i].1
                );
                (words, true)
            }
            Button::Usual => ("Все клавиши — как было.".into(), true),
            _ => (String::new(), true),
        };
        match button {
            Button::Resume => self.resume(),
            Button::Turn(page) => self.turn_pause(page),
            Button::Leave => return Some(Wish::Leave),
            Button::Quit => return Some(Wish::Quit),
            Button::Sound => {
                let next = self.sound.checked_sub(1).unwrap_or(3);
                return Some(Wish::Set("sound", Variant::Int(next.into())));
            }
            Button::Fatigue => {
                let tires = !self.world.tires;
                return Some(Wish::Set("fatigue", Variant::Bool(tires)));
            }
            Button::Marks => {
                let marks = !self.color_marks;
                return Some(Wish::Set("color_marks", Variant::Bool(marks)));
            }
            Button::Steps => {
                let steps = !self.world.traits.auto_step;
                return Some(Wish::Set("auto_step", Variant::Bool(steps)));
            }
            Button::Usual => return Some(Wish::Set("keys", Keymap::default().save())),
            Button::Key(_) => (),
        }
        None
    }

    /// Ждёт ли экран «Клавиши» новую клавишу.
    pub fn waits_key(&self) -> bool {
        let pause = self.pause.as_ref();
        pause.is_some_and(|pause| pause.waits.is_some())
    }

    /// Новая клавиша для действия, которое ждёт (`PauseMenu.take_key`).
    pub fn take_key(&mut self, key: u8) -> Option<Wish> {
        const ESC: u8 = 0x1b;
        let pause = self.pause.as_mut()?;
        let (usual, name) = ACTIONS[pause.waits.take()?];
        pause.told = Default::default();
        if key == ESC {
            return None;
        }
        if !is_free(key) {
            let words = "Эту клавишу занять нельзя: на ней пауза, окна или хотбар";
            pause.told = (words.into(), false);
            return None;
        }
        let mut keys = self.keys;
        let other = keys.assign(usual, key);
        let place = |usual: u8| keys::name(keys.physical(usual));
        let other = ACTIONS.iter().find(|(usual, _)| Some(*usual) == other);
        let words = match other {
            Some(&(moved, whose)) => {
                let (now, then) = (place(usual), place(moved));
                format!("«{name}» — {now}, а «{whose}» теперь — {then}.")
            }
            None => format!("«{name}» — {}.", place(usual)),
        };
        pause.told = (words, true);
        Some(Wish::Set("keys", keys.save()))
    }

    /// Сказать то, что нельзя пропустить: ленту за меню не видно.
    pub fn warn(&mut self, words: &str) {
        match &mut self.pause {
            Some(pause) => pause.told = (words.into(), false),
            None => self.say(words),
        }
    }

    /// Слушаться настроек игрока.
    pub fn obey(&mut self, profile: &Profile) {
        self.keys = profile.keys;
        self.sound = profile.sound;
        self.color_marks = profile.color_marks;
        self.world.tires = profile.fatigue;
        self.world.traits.auto_step = self.phone && profile.auto_step;
    }

    // ---------------------------------------------------------------- РАСКЛАДКА

    fn pause_sheet(&self) -> Sheet {
        let Some(pause) = &self.pause else {
            return Sheet::default();
        };
        match pause.page {
            Page::Menu => self.lay_menu(),
            Page::Settings => self.lay_settings(),
            Page::Help(sheet) => self.lay_help(sheet),
            Page::Keys => self.lay_keys(pause),
        }
    }

    fn sizes(&self) -> &'static Sizes {
        if self.phone {
            &THUMBS
        } else {
            &DESK
        }
    }

    /// Окно под содержимое посередине кадра, а на телефоне — весь кадр. Ответ — ещё и верх
    /// содержимого.
    fn lay(&self, (wide, tall): (i32, i32)) -> (Area, i32) {
        let head = self.sizes().head();
        let (full, high) = STAGE.size;
        if self.phone {
            let spare = high - head - SIDE - tall;
            return (Area(0, 0, full, high), head + spare.max(0) / 2);
        }
        let (wide, tall) = (wide + 2 * SIDE, head + tall + SIDE);
        let (x, y) = ((full - wide) / 2, (high - tall) / 2);
        (Area(x, y, wide, tall), y + head)
    }

    /// Кнопки столбиком.
    fn stack(&self, title: &'static str, lead: &str, list: Vec<(Button, String)>) -> Sheet {
        let sizes = self.sizes();
        let step = sizes.tall + sizes.gap;
        let (frame, top) = self.lay((sizes.wide, step * list.len() as i32 - sizes.gap));
        let x = (STAGE.size.0 - sizes.wide) / 2;
        let place = |i: i32| Area(x, top + i * step, sizes.wide, sizes.tall);
        let buttons = (0..).zip(list);
        let buttons = buttons.map(|(i, (button, words))| (button, place(i), words));
        Sheet {
            frame: Some(frame),
            title,
            lead: lead.into(),
            buttons: buttons.collect(),
            ..Sheet::default()
        }
    }

    fn lay_menu(&self) -> Sheet {
        let mut list = vec![
            (Button::Resume, "Продолжить".into()),
            (Button::Turn(Page::Help(0)), "Управление".into()),
            (Button::Turn(Page::Settings), "Настройки".into()),
            (Button::Leave, "К мирам".into()),
        ];
        if !self.phone {
            list.push((Button::Quit, "Выход из игры".into()));
        }
        self.stack("Пауза", "Мир ждёт тебя", list)
    }

    fn lay_settings(&self) -> Sheet {
        let yes = |on: bool| if on { "да" } else { "нет" };
        let sound = LOUDNESS[usize::from(self.sound.min(3))];
        let mut list = vec![
            (Button::Sound, format!("Звук: {sound}")),
            (
                Button::Fatigue,
                format!("Усталость и сон: {}", yes(self.world.tires)),
            ),
            (
                Button::Marks,
                format!("Знаки цвета на лучах: {}", yes(self.color_marks)),
            ),
        ];
        if self.phone {
            let steps = self.world.traits.auto_step;
            let how = if steps { "сам" } else { "кнопкой" };
            list.push((Button::Steps, format!("Ступеньки: {how}")));
        }
        list.push((Button::Turn(Page::Menu), "Назад".into()));
        self.stack("Настройки", "Запоминается сразу", list)
    }

    /// Ряд кнопок внизу окна.
    fn foot(&self, frame: Area, list: Vec<(Button, &str)>) -> Vec<(Button, Area, String)> {
        let sizes = self.sizes();
        let count = list.len() as i32;
        let room = frame.2 - 2 * SIDE + sizes.gap;
        let wide = (room / count - sizes.gap).min(sizes.wide);
        let left = frame.0 + (frame.2 - count * (wide + sizes.gap) + sizes.gap) / 2;
        let y = frame.1 + frame.3 - SIDE - sizes.tall;
        let place = |i: i32| Area(left + i * (wide + sizes.gap), y, wide, sizes.tall);
        let list = (0..).zip(list);
        let list = list.map(|(i, (button, words))| (button, place(i), words.into()));
        list.collect()
    }

    fn lay_help(&self, sheet: usize) -> Sheet {
        let sizes = self.sizes();
        let line = sizes.line();
        let labels = self.labels();
        // Таблица геймпада уже называет его кнопки.
        let label = |words: &str| match self.device {
            Device::Keys => labels.line(words),
            _ => words.to_owned(),
        };
        let rows = help::rows(
            self.device,
            self.world.traits.auto_step,
            self.world.is_workshop(),
        );
        let rows = rows.map(|(key, what)| {
            let [left, right] = sizes.letters;
            [wrap(&label(key), left), wrap(&label(what), right)]
        });
        let rows: Vec<_> = rows.collect();
        let tall = |row: &[Vec<String>; 2]| row[0].len().max(row[1].len()) as i32 * line;
        // Сколько строк помещается на лист.
        let (aside, gap) = sizes.space;
        let room = STAGE.size.1 - sizes.head() - sizes.gap - sizes.tall - SIDE;
        let mut sheets: Vec<Vec<_>> = vec![Vec::new()];
        let mut used = 0;
        for row in rows {
            let need = tall(&row) + gap;
            if used + need > room {
                sheets.push(Vec::new());
                used = 0;
            }
            used += need;
            sheets.last_mut().unwrap().push(row);
        }
        let count = sheets.len();
        let rows = sheets.swap_remove(sheet % count);

        let width = |letters: usize| letters as i32 * text::width("О", sizes.big);
        let columns = sizes.letters.map(width);
        let lead = help::lead(self.device);
        let table = columns[0] + aside + columns[1];
        let wide = table.max(text::width(lead, sizes.big));
        let high: i32 = rows.iter().map(|row| tall(row) + gap).sum();
        let (frame, mut y) = self.lay((wide, high + sizes.gap + sizes.tall));
        if self.phone {
            y = sizes.head();
        }
        let left = frame.0 + (frame.2 - table) / 2;
        let mut words = Vec::new();
        for row in rows {
            let step = tall(&row) + gap;
            let places = [(left, true), (left + columns[0] + aside, false)];
            for ((x, bright), lines) in places.into_iter().zip(row) {
                let lines = (0..).zip(lines);
                words.extend(lines.map(|(i, line_words)| ((x, y + i * line), line_words, bright)));
            }
            y += step;
        }
        let mut list = Vec::new();
        if count > 1 {
            let next = (sheet + 1) % count;
            let words = if next == 0 {
                "К началу"
            } else {
                "Дальше"
            };
            list.push((Button::Turn(Page::Help(next)), words));
        }
        if self.device == Device::Keys {
            list.push((Button::Turn(Page::Keys), "Клавиши"));
        }
        list.push((Button::Turn(Page::Menu), "Назад"));
        Sheet {
            frame: Some(frame),
            title: "Управление",
            lead: lead.into(),
            buttons: self.foot(frame, list),
            words,
        }
    }

    /// Экран «Клавиши»: действия в два столбца, у каждого — его клавиша.
    fn lay_keys(&self, pause: &Pause) -> Sheet {
        let sizes = self.sizes();
        // Последняя клавиша управляет временем только в мастерской.
        let actions = &ACTIONS[..ACTIONS.len() - usize::from(!self.world.is_workshop())];
        let half = actions.len().div_ceil(2);
        let column = 220;
        let high = half as i32 * KEY_ROW + sizes.gap + sizes.tall;
        let (frame, top) = self.lay((2 * column + SIDE, high));
        let mut buttons = Vec::new();
        let mut words = Vec::new();
        for (i, &(usual, name)) in actions.iter().enumerate() {
            let x = frame.0 + SIDE + (i / half) as i32 * (column + SIDE);
            let y = top + (i % half) as i32 * KEY_ROW;
            words.push(((x, y + (KEY.1 - 7) / 2), name.into(), false));
            let key = if pause.waits == Some(i) {
                "…"
            } else {
                keys::name(self.keys.physical(usual))
            };
            let area = Area(x + column - KEY.0, y, KEY.0, KEY.1);
            buttons.push((Button::Key(i), area, key.into()));
        }
        let list = vec![
            (Button::Usual, "Как было"),
            (Button::Turn(Page::Help(0)), "Назад"),
        ];
        buttons.extend(self.foot(frame, list));
        Sheet {
            frame: Some(frame),
            title: "Клавиши",
            lead: LEAD.into(),
            buttons,
            words,
        }
    }

    // ---------------------------------------------------------------- РИСУНОК

    pub(super) fn draw_pause(&self, canvas: &mut Canvas) {
        let Some(pause) = &self.pause else {
            return;
        };
        let (sheet, sizes) = (self.pause_sheet(), self.sizes());
        let Some(Area(x, y, wide, tall)) = sheet.frame else {
            return;
        };
        canvas.rect(x, y, wide, tall, PAPER);
        canvas.border(x, y, wide, tall, EDGE);
        let size = sizes.big + 1;
        let title = Area(x, y + 12, wide, 7 * size);
        canvas.centred(title, size, sheet.title, TITLE);
        let (told, good) = &pause.told;
        let (words, color) = match (told.is_empty(), good) {
            (true, _) => (&sheet.lead, DIM),
            (_, true) => (told, GOOD),
            (_, false) => (told, WARN),
        };
        let under = Area(x, y + 12 + 7 * size + 8, wide, 7 * sizes.big);
        canvas.centred(under, sizes.big, words, color);
        for ((x, y), words, bright) in &sheet.words {
            canvas.label(*x, *y, sizes.big, words, if *bright { CAP } else { TEXT });
        }
        for (button, area, words) in &sheet.buttons {
            let waits = matches!(button, Button::Key(i) if pause.waits == Some(*i));
            self.draw_pause_button(canvas, *area, words, waits);
        }
    }

    fn draw_pause_button(&self, canvas: &mut Canvas, area: Area, words: &str, waits: bool) {
        let Area(x, y, wide, tall) = area;
        let hot = self.is_hot() && area.holds(self.cursor());
        let paper = if waits { 0x5c4419 } else { 0x1c2e3d };
        let paper = blend(paper, 0xffffff, if hot { 24 } else { 0 });
        canvas.rect(x, y, wide, tall, paper);
        canvas.border(x, y, wide, tall, blend(paper, EDGE, 160));
        canvas.centred(area, self.sizes().big, words, TEXT);
        if hot && self.window.steered {
            canvas.steered(area);
        }
    }
}
