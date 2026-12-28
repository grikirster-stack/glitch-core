//! Экран 8×8. Соседи по стороне составляют одно табло, буква занимает целую клетку.

mod print;
mod tame;

pub(crate) use tame::is_decent;

use super::GameWorld;
use crate::{
    beams::{STEPS, WHITE},
    catalog::Machine,
    godot::Variant,
    scheme::unpack_screen,
    state::State,
    worldgen::Cell,
};
use alloc::{collections::BTreeMap, vec, vec::Vec};

const GROUP_MAX: usize = 128;
const NO_TEXT: &str = "Здесь в чате только готовые фразы — букв на экране нет. Рисуй точками!";

/// Шрифт LightScreen: семь строк по пять точек, записанных цифрами от 0 до V.
const FONT: &str = concat!(
    "EHHVHHHVGGUHHUUHHUHHUVGGGGGG6AAAAVHVGGUGGVA0VGUGVLLE4ELLEH161HEHHJLPHHE0HJLPHHIKOKIH799999HHRLLHHH",
    "HHHVHHHEHHHHHEVHHHHHHUHHUGGGEHGGGHEV444444HHHF1HE4ELLLE4HHA4AHHIIIIIV1HHHF111LLLLLLVLLLLLV1O88E99E",
    "HHHPLLPGGGUHHUEH171HEILLTLLIFHHF59HEHJLPHE4C4444EEH1248VV2421HE26AIV22VGU11HE68GUHHEV124444EHHEHHE",
    "EHHF12C000000000000CC4444404EH12404000V0000CC0CC0EHHVHHHUHHUHHUEHGGGHEUHHHHHUVGGUGGVVGGUGGGEHGNHHE",
    "HHHVHHHE44444E72222ICHIKOKIHGGGGGGVHRLLHHHHPLJHHHEHHHHHEUHHUGGGEHHHLIDUHHUKIHFGGE11UV444444HHHHHHE",
    "HHHHHA4HHHLLRHHHA4AHHHHA4444V1248GV0000CC8044V44000V0V0011248GG248G84284212480AVVVE424888428422248",
    "04LEL40OP248J3",
);

const COUNT: usize = FONT.len() / 7;
static GLYPHS: [[u8; 8]; COUNT] = {
    let mut font = [[0; 8]; COUNT];
    let mut i = 0;
    while i < FONT.len() {
        let c = FONT.as_bytes()[i];
        let row = if c <= b'9' { c - b'0' } else { c - b'A' + 10 };
        font[i / 7][i % 7] = row << 2;
        i += 1;
    }
    font
};

/// Команды окна. Буква и курсор адресованы выбранному экрану, алфавит — всему табло.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub enum ScreenOp {
    Character(usize),
    Color {
        color: u8,
        all: bool,
    },
    Dot {
        dot: usize,
        on: bool,
    },
    /// true — стереть всё табло и вернуть курсор в начало.
    Clear(bool),
    Alphabet(u8),
    Cursor,
    Row(usize, u8),
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Display {
    pub cell: Cell,
    /// Байт на строку, слева старший бит.
    pub dots: [u8; 8],
    pub color: u8,
    pub abc: u8,
    /// Для печати нужен курсор первого экрана. У остальных он остаётся на случай разрыва табло.
    pub cursor: usize,
}

impl Display {
    pub const CHARS: &str =
        "АБВГДЕЁЖЗИЙКЛМНОПРСТУФХЦЧШЩЪЫЬЭЮЯ0123456789 .!?-:ABCDEFGHIJKLMNOPQRSTUVWXYZ,+=/<>♥()*%";
    pub const TABLES: [&'static str; 2] = [
        "АБВГДЕЁЖЗИЙКЛМНОПРСТУФХЦЧШЩЪЫЬЭЮЯ0123456789 .!?-:",
        "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789 .!?-:,+=/<>♥",
    ];

    pub fn index_of(ch: char) -> Option<usize> {
        let mut upper = ch.to_uppercase();
        let ch = upper.next()?;
        if upper.next().is_some() {
            return None;
        }
        let ch = match ch {
            'Á' | 'À' | 'Â' | 'Ã' | 'Ä' | 'Å' => 'A',
            'Ç' | 'Ć' => 'C',
            'É' | 'È' | 'Ê' | 'Ë' => 'E',
            'Í' | 'Ì' | 'Î' | 'Ï' | 'İ' => 'I',
            'Ñ' | 'Ń' => 'N',
            'Ó' | 'Ò' | 'Ô' | 'Õ' | 'Ö' => 'O',
            'Ú' | 'Ù' | 'Û' | 'Ü' => 'U',
            'Ğ' | 'Ģ' => 'G',
            'Ş' | 'Ś' => 'S',
            'Ý' => 'Y',
            '¡' => '!',
            '¿' => '?',
            '—' | '–' | '−' | '_' => '-',
            ';' => ':',
            '’' | '\'' | '"' | '`' => ' ',
            _ => ch,
        };
        Self::CHARS.chars().position(|c| c == ch)
    }

    pub fn glyph(i: usize) -> [u8; 8] {
        GLYPHS[i.min(COUNT - 1)]
    }

    pub fn letter(&self) -> Option<char> {
        Self::letter_of(self.dots)
    }

    /// Какой знак нарисован. Подчёркивание не мешает чтению. У одинаковых рисунков побеждает первый знак шрифта.
    pub fn letter_of(mut dots: [u8; 8]) -> Option<char> {
        dots[7] = 0;
        let i = GLYPHS.iter().position(|glyph| *glyph == dots)?;
        Self::CHARS.chars().nth(i)
    }

    pub fn has_dot(&self, i: usize) -> bool {
        self.dots[(i >> 3) & 7] & (0x80 >> (i & 7)) != 0
    }

    pub fn read(cell: Cell, record: &Variant) -> Self {
        let rows = record.list("dots");
        let mut dots = [0; 8];
        if rows.len() == dots.len() {
            for (row, value) in dots.iter_mut().zip(rows) {
                *row = value.as_int().unwrap_or(0) as u8;
            }
        }
        Self {
            cell,
            dots,
            color: record.int("color", WHITE.into()).clamp(1, 7) as u8,
            abc: (record.int("abc", 0) & 1) as u8,
            cursor: record.int("cursor", 0).clamp(0, GROUP_MAX as i64) as usize,
        }
    }

    pub fn write(&self, record: &mut Variant) {
        record.set("dots", Variant::from_iter(self.dots));
        record.set("color", self.color.clamp(1, 7));
        record.set("abc", self.abc & 1);
        record.set("cursor", self.cursor.min(GROUP_MAX) as i64);
    }
}

/// Соседи экранов на один такт или кадр. Подчёркивание ищем один раз на табло,
/// даже когда в кадр вошли все 128 матриц. При перестройке стены индекс не хранится.
#[derive(Default)]
pub struct ScreenWall {
    at: BTreeMap<(i32, i32), usize>,
    active: bool,
    bars: BTreeMap<usize, u8>,
}

impl ScreenWall {
    pub(crate) fn joined(&self, cell: Cell) -> [bool; 4] {
        [0, 1, 2, 3].map(|d: usize| {
            let (dx, dy) = STEPS[d];
            self.at.contains_key(&(cell.x + dx, cell.y + dy))
        })
    }

    /// Обход от выбранной клетки в порядке Beams.DIR, затем чтение по строкам.
    /// На стене длиннее 128 клеток состав группы зависит от места старта.
    fn group(&self, world: &GameWorld, start: usize) -> (Vec<usize>, bool) {
        let mut group = vec![start];
        let mut next = 0;
        let mut whole = true;
        'search: while next < group.len() {
            let Cell { x, y } = world.buildings[group[next]].cell;
            next += 1;
            for &(dx, dy) in &STEPS[..4] {
                let Some(&i) = self.at.get(&(x + dx, y + dy)) else {
                    continue;
                };
                if !group.contains(&i) {
                    if group.len() == GROUP_MAX {
                        whole = false;
                        break 'search;
                    }
                    group.push(i);
                }
            }
        }
        group.sort_unstable_by_key(|&i| {
            let Cell { x, y } = world.buildings[i].cell;
            (y, x)
        });
        (group, whole)
    }

    pub(crate) fn bar(&mut self, world: &GameWorld, i: usize) -> u8 {
        if !self.active {
            return 0;
        }
        if let Some(&color) = self.bars.get(&i) {
            return color;
        }
        let (group, whole) = self.group(world, i);
        let head = world.display_at_index(group[0]);
        let cursor = group[head.cursor.min(group.len() - 1)];
        let color = world.screen_first(head.cell);
        if whole {
            for n in group {
                self.bars.insert(n, if n == cursor { color } else { 0 });
            }
        }
        if i == cursor {
            color
        } else {
            0
        }
    }
}

impl GameWorld {
    pub(crate) fn screen_wall(&self) -> ScreenWall {
        let mut wall = ScreenWall::default();
        for (i, b) in self.beams.placed().iter().enumerate() {
            if let crate::beams::Device::Screen(p) = &b.device {
                let Cell { x, y } = self.buildings[i].cell;
                wall.at.insert((x, y), i);
                wall.active |= p.first != 0;
            }
        }
        wall
    }

    fn screen_index(&self, cell: Cell) -> Option<usize> {
        self.building_at(cell)
            .filter(|&i| self.buildings[i].kind == Machine::Screen)
    }

    fn display_at_index(&self, i: usize) -> Display {
        let b = &self.buildings[i];
        Display::read(b.cell, &b.record)
    }

    /// Что на экране видно. Там, где говорят только готовыми фразами, букв на нём нет, а рисунки остаются.
    pub(crate) fn shown_display(&self, i: usize) -> Display {
        let mut display = self.display_at_index(i);
        let is_word = display.letter().is_some_and(char::is_alphabetic);
        if is_word && !self.has_free_text() {
            display.dots = [0; 8];
        }
        display
    }

    pub fn display(&self, cell: Cell) -> Option<Display> {
        self.screen_index(cell).map(|i| self.shown_display(i))
    }

    fn screen_group(&self, start: usize) -> Vec<usize> {
        self.screen_wall().group(self, start).0
    }

    pub fn displays(&self, cell: Cell) -> Vec<Display> {
        let Some(i) = self.screen_index(cell) else {
            return Vec::new();
        };
        self.screen_group(i)
            .into_iter()
            .map(|n| self.shown_display(n))
            .collect()
    }

    fn change_screen(&mut self, i: usize, edit: impl FnOnce(&mut Display)) {
        let before = self.display_at_index(i);
        let mut after = before;
        edit(&mut after);
        if after != before {
            after.write(&mut self.buildings[i].record);
        }
    }

    /// Показать то, что записано в схеме: точки, цвет и алфавит.
    pub(super) fn fill_screen(&mut self, i: usize, dir: i64, mode: i64) {
        if let Some((dots, color, abc)) = unpack_screen(dir, mode) {
            self.change_screen(i, |screen| {
                (screen.dots, screen.color, screen.abc) = (dots, color, abc);
            });
            self.tame_screen(i);
        }
    }

    /// Команда для одного места или всего табло. Само нажатие успешно и без перемены рисунка.
    pub fn edit_screen(&mut self, cell: Cell, op: ScreenOp) -> bool {
        use ScreenOp::*;
        let Some(i) = self.screen_index(cell) else {
            return false;
        };
        match op {
            Character(ch) if ch >= COUNT => return false,
            Character(ch) if !self.has_free_text() && is_letter(ch) => {
                self.said.push(NO_TEXT.into());
                return false;
            }
            Row(y, _) if y >= 8 => return false,
            Character(_) | Cursor => {
                let group = self.screen_group(i);
                let mut cursor = group.iter().position(|&n| n == i).unwrap();
                if let Character(ch) = op {
                    self.change_screen(i, |s| s.dots = Display::glyph(ch));
                    // За последним знаком курсор стоит на одно место дальше края.
                    cursor += 1;
                }
                self.change_screen(group[0], |s| s.cursor = cursor);
            }
            Dot { dot, on } => self.change_screen(i, |s| {
                let row = &mut s.dots[(dot >> 3) & 7];
                let bit = 0x80 >> (dot & 7);
                if on {
                    *row |= bit;
                } else {
                    *row &= !bit;
                }
            }),
            Row(y, bits) => self.change_screen(i, |s| s.dots[y] = bits),
            Color { color, all } => {
                let paint = |s: &mut Display| s.color = (color & 7).max(1);
                if all {
                    for n in self.screen_group(i) {
                        self.change_screen(n, paint);
                    }
                } else {
                    self.change_screen(i, paint);
                }
            }
            Alphabet(abc) => {
                for n in self.screen_group(i) {
                    self.change_screen(n, |s| s.abc = abc & 1);
                }
            }
            Clear(false) => self.change_screen(i, |s| s.dots = [0; 8]),
            Clear(true) => {
                let group = self.screen_group(i);
                self.beams.tune(group[0], |device| {
                    if let crate::beams::Device::Screen(p) = device {
                        p.first = 0;
                    }
                    false
                });
                for &n in &group {
                    self.change_screen(n, |s| {
                        s.dots = [0; 8];
                        if n == group[0] {
                            s.cursor = 0;
                        }
                    });
                }
            }
        }
        if matches!(op, Character(_) | Dot { .. } | Row(..)) {
            self.tame_screen(i);
        }
        true
    }
}

/// Буква ли этот знак шрифта: цифры и знаки — не слова.
fn is_letter(ch: usize) -> bool {
    let ch = Display::CHARS.chars().nth(ch);
    ch.is_some_and(char::is_alphabetic)
}
