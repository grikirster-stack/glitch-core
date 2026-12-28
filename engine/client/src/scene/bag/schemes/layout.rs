//! Где что стоит в тетради. Мышке список и страница рядом, а пальцу страница одна: список открывается вместо неё.
//! Чертежу достаётся всё, что осталось от шагов и кнопок.
use super::super::{
    draw::{DIM, GOOD},
    Area,
};
use crate::{
    screen::Frame,
    text::{self, wrap},
};
use mur_glitch_core::catalog::Item;

/// Номер шага, звезда задания и чего ещё не хватает.
pub(super) const STAR: u32 = 0xffdb73;
pub(super) const LACK: u32 = 0xffb880;

/// Просвет между блоками страницы и между шагами.
const GAP: i32 = 6;
const STEP_GAP: i32 = 3;
/// Место под номер шага, в буквах.
const NUMBER: usize = 3;
/// Чертёж не ниже стольких точек, даже если ради этого шаги станут мелкими, и не выше стольких. Строке «где взять»
/// он место уступает, только пока просторно ему самому.
const LEAST: i32 = 82;
const ROOMY: i32 = 110;
const MOST: i32 = 240;
/// Больше строк «что делает» крупными буквами не помещается: останется мелко.
const LINES: usize = 3;
/// Кнопка под палец и ряд списка под палец и под мышь.
const THUMB: i32 = 34;
const ROW: i32 = 15;
/// Значок под палец, а с числом сбоку — столько на вещь.
const ICON: i32 = 32;
const COUNTED: i32 = 60;

/// Что нажимают в тетради.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub(super) enum Key {
    Close,
    Journal,
    /// Список страниц на телефоне: открыть его или вернуться на страницу.
    List,
    Back,
    Next,
    Page(usize),
    Build,
    Drop,
}

/// Что написано на странице.
pub(super) struct Leaf {
    pub title: String,
    /// Что схема делает.
    pub line: String,
    pub steps: Vec<String>,
    /// Блок, сколько их нужно и хватает ли.
    pub needs: Vec<(Item, u32, bool)>,
    /// Где взять первый блок, которого не хватает.
    pub tip: String,
    /// Кнопки под страницей.
    pub deeds: Vec<(Key, &'static str)>,
}

/// Строки одного размера и цвета.
#[derive(Debug)]
pub(super) struct Words {
    pub at: (i32, i32),
    pub big: i32,
    pub rows: Vec<String>,
    pub ink: u32,
}

/// Нужный блок: что это, сколько, хватает ли, где значок и куда писать число.
pub(super) struct Need {
    pub item: Item,
    pub count: u32,
    pub is_enough: bool,
    pub icon: Area,
    pub label: Label,
}

/// Число у значка: сбоку такими буквами или поверх него, если сбоку тесно.
#[derive(Clone, Copy, Debug, PartialEq)]
pub(super) enum Label {
    Beside(i32),
    Over,
}

/// Список страниц: где стоит, сколько в нём столбцов, рядов на виду и всего.
#[derive(Clone, Copy, Debug)]
pub(super) struct List {
    pub area: Area,
    pub columns: usize,
    pub shown: usize,
    pub all: usize,
}

pub(super) struct Sheet {
    pub frame: Area,
    pub words: Vec<Words>,
    pub keys: Vec<(Key, Area)>,
    pub list: Option<List>,
    /// Место под чертёж.
    pub plan: Option<Area>,
    pub needs: Vec<Need>,
}

/// Высота стольких строк с просветом под последней.
fn tall(rows: usize, big: i32) -> i32 {
    rows as i32 * (7 * big + 4)
}

fn letters(wide: i32, big: i32) -> usize {
    text::fit(wide / big)
}

impl Words {
    fn new(at: (i32, i32), big: i32, rows: Vec<String>, ink: u32) -> Self {
        Self { at, big, rows, ink }
    }

    /// Поставить нижний край сюда.
    fn above(self, low: i32) -> Self {
        let at = (self.at.0, low - self.tall() + 2);
        Self { at, ..self }
    }

    /// Крупно, если влезает в столько строк, а нет — мелко.
    fn fitted(at: (i32, i32), wide: i32, most: usize, words: &str, ink: u32) -> Self {
        let big = wrap(words, letters(wide, 2));
        if big.len() <= most {
            return Self::new(at, 2, big, ink);
        }
        Self::new(at, 1, wrap(words, letters(wide, 1)), ink)
    }

    pub fn tall(&self) -> i32 {
        tall(self.rows.len(), self.big)
    }
}

/// Шаги строками такого размера и их высота.
fn steps(steps: &[String], wide: i32, big: i32) -> (Vec<Vec<String>>, i32) {
    let room = letters(wide, big) - NUMBER;
    let steps: Vec<_> = steps.iter().map(|step| wrap(step, room)).collect();
    let rows = steps.iter().map(Vec::len).sum();
    let gaps = steps.len().saturating_sub(1) as i32 * STEP_GAP;
    (steps, tall(rows, big) + gaps)
}

impl Sheet {
    fn new(frame: Area) -> Self {
        Self {
            frame,
            words: Vec::new(),
            keys: Vec::new(),
            list: None,
            plan: None,
            needs: Vec::new(),
        }
    }

    /// Где стоит эта кнопка.
    pub fn area(&self, key: Key) -> Option<Area> {
        let found = self.keys.iter().find(|(known, _)| *known == key);
        found.map(|&(_, area)| area)
    }

    fn say(&mut self, at: (i32, i32), big: i32, words: &str, ink: u32) {
        let words = Words::new(at, big, vec![words.into()], ink);
        self.words.push(words);
    }

    /// Шаги с номерами, сверху вниз.
    fn lay_steps(&mut self, (x, mut y): (i32, i32), big: i32, steps: Vec<Vec<String>>) {
        for (number, rows) in (1..).zip(steps) {
            self.say((x, y), big, &format!("{number}."), STAR);
            let left = x + text::width("О", big) * NUMBER as i32;
            let words = Words::new((left, y), big, rows, crate::title::MINT);
            y += words.tall() + STEP_GAP;
            self.words.push(words);
        }
    }

    /// Блоки в ряд: значки со стороной `side` через `step`.
    fn lay_needs(&mut self, (x, y): (i32, i32), side: i32, step: i32, label: Label, leaf: &Leaf) {
        for (i, &(item, count, is_enough)) in (0..).zip(&leaf.needs) {
            self.needs.push(Need {
                item,
                count,
                is_enough,
                icon: Area(x + i * step, y, side, side),
                label,
            });
        }
    }

    /// Ряды списка на виду, начиная с `first`.
    fn lay_list(&mut self, area: Area, columns: usize, step: i32, first: usize, pages: usize) {
        let Area(x, y, wide, high) = area;
        let (shown, all) = ((high / step) as usize, pages.div_ceil(columns));
        let area = Area(x, y, wide, shown as i32 * step);
        let across = (wide - GAP * (columns as i32 - 1)) / columns as i32;
        for page in (first * columns..pages).take(shown * columns) {
            let (column, row) = (page % columns, page / columns - first);
            let left = x + column as i32 * (across + GAP);
            let area = Area(left, y + row as i32 * step, across, step - step / ROW);
            self.keys.push((Key::Page(page), area));
        }
        self.list = Some(List {
            area,
            columns,
            shown,
            all,
        });
    }

    /// Под мышь: слева список, справа страница.
    pub fn desk(shape: Frame, leaf: &Leaf, first: usize, pages: usize) -> Self {
        let (left, top) = shape.stage();
        let frame @ Area(x, y, wide, high) = Area(left + 54, top + 8, 532, 344);
        let mut sheet = Self::new(frame);
        let journal = text::width("← Журнал", 1) + 12;
        sheet.keys = vec![
            (Key::Close, Area(x + 509, y + 6, 15, 15)),
            (Key::Journal, Area(x + 503 - journal, y + 6, journal, 15)),
        ];
        sheet.lay_list(Area(x + 8, y + 28, 184, 19 * ROW), 1, ROW, first, pages);

        let (x, wide) = (x + 208, wide - 216);
        let mut y = y + 28;
        let title = Words::fitted((x, y), wide, 1, &leaf.title, crate::title::MINT);
        y += 20;
        let line = Words::new((x, y), 1, wrap(&leaf.line, letters(wide, 1)), DIM);
        y += line.tall() + 2;
        sheet.words.extend([title, line]);

        // Снизу вверх: кнопки, «Нужно», где взять недостающее и шаги.
        let mut low = frame.1 + high - 35;
        let mut right = x;
        for &(key, words) in &leaf.deeds {
            let across = text::width(words, 1) + 16;
            sheet.keys.push((key, Area(right, low, across, 16)));
            right += across + 8;
        }
        low -= 21;
        sheet.say((x, low + 5), 1, "Нужно:", DIM);
        let step = (wide - 44) / leaf.needs.len().max(1) as i32;
        sheet.lay_needs((x + 44, low), 16, step.min(38), Label::Beside(1), leaf);
        low -= GAP;
        let (steps, high) = steps(&leaf.steps, wide, 1);
        let mut room = low - y - high - GAP;
        let tip = Words::new((x, 0), 1, wrap(&leaf.tip, letters(wide, 1)), LACK);
        if !tip.rows.is_empty() && room - tip.tall() - STEP_GAP >= LEAST {
            room -= tip.tall() + STEP_GAP;
            sheet.words.push(tip.above(low));
        }
        let room = room.min(MOST);
        sheet.plan = Some(Area(x, y, wide, room));
        sheet.lay_steps((x, y + room + GAP), 1, steps);
        sheet
    }

    /// Весь экран телефона, кроме выреза. Кнопки сверху общие у страницы и у списка.
    fn phone(shape: Frame, title: &str) -> (Self, Area) {
        let [left, top, right, bottom] = shape.insets;
        let (wide, high) = shape.size;
        let mut sheet = Self::new(Area(0, 0, wide, high));
        let area @ Area(x, y, wide, _) = Area(
            left + 8,
            top + 4,
            wide - left - right - 16,
            high - top - bottom - 12,
        );
        let list = text::width("Список", 2) + 16;
        sheet.keys = vec![
            (Key::Close, Area(x + wide - 44, y, 44, THUMB)),
            (Key::List, Area(x, y, list, THUMB)),
        ];
        let is_page = title != LIST;
        if is_page {
            let at = |i| Area(x + list + 6 + 46 * i, y, 40, THUMB);
            sheet.keys.extend([(Key::Back, at(0)), (Key::Next, at(1))]);
        }
        let start = x + list + 10 + if is_page { 92 } else { 0 };
        let room = x + wide - 52 - start;
        let title = text::cut(title, letters(room, 2));
        sheet.say((start, y + 10), 2, &title, crate::title::MINT);
        (sheet, area)
    }

    /// Список страниц под палец.
    pub fn listed(shape: Frame, first: usize, pages: usize) -> Self {
        let (mut sheet, Area(x, y, wide, high)) = Self::phone(shape, LIST);
        let top = THUMB + GAP;
        let area = Area(x, y + top, wide - GAP, high - top);
        sheet.lay_list(area, 2, THUMB + 3, first, pages);
        sheet
    }

    /// Страница под палец: чертёж, справа от него — что схема делает и что для неё нужно, ниже — шаги.
    pub fn page(shape: Frame, leaf: &Leaf) -> Self {
        let (mut sheet, Area(x, y, wide, high)) = Self::phone(shape, &leaf.title);
        let mut low = y + high - THUMB;
        let mut right = x;
        let size = |words| text::width(words, 2) + 14;
        for &(key, words) in &leaf.deeds {
            sheet.keys.push((key, Area(right, low, size(words), THUMB)));
            right += size(words) + 8;
        }
        let journal = size("Журнал");
        let area = Area(x + wide - journal, low, journal, THUMB);
        sheet.keys.push((Key::Journal, area));

        let top = y + THUMB + GAP;
        low -= GAP;
        let half = (wide - 2 * GAP) / 2;
        let left = x + wide - half;
        let large = steps(&leaf.steps, wide, 2);
        let room = low - top - GAP - large.1;
        let line = Words::fitted((left, top + 2), half, LINES, &leaf.line, DIM);
        let mut side = line.tall() + STEP_GAP;
        sheet.words.push(line);
        // Тесно — значки говорят за себя сами.
        if side + tall(1, 2) + ICON <= room {
            sheet.say((left, top + side), 2, "Нужно:", DIM);
            side += tall(1, 2);
        }
        let step = half / leaf.needs.len().max(1) as i32;
        let label = if step >= COUNTED {
            Label::Beside(2)
        } else {
            Label::Over
        };
        let step = step.min(COUNTED + 4);
        sheet.lay_needs((left, top + side), ICON, step, label, leaf);

        let least = (side + ICON).max(LEAST);
        let (big, (steps, high)) = if least <= room {
            (2, large)
        } else {
            (1, steps(&leaf.steps, wide, 1))
        };
        let mut room = low - top - high - GAP;
        let tip = Words::fitted((x, 0), wide, 2, &leaf.tip, LACK);
        if !tip.rows.is_empty() && room - tip.tall() - STEP_GAP >= least.max(ROOMY) {
            room -= tip.tall() + STEP_GAP;
            sheet.words.push(tip.above(low));
        }
        let room = room.clamp(least, MOST.max(least));
        sheet.plan = Some(Area(x, top, half, room));
        sheet.lay_steps((x, top + room + GAP), big, steps);
        sheet
    }
}

/// Название открытого списка.
pub(super) const LIST: &str = "Тетрадь схем";
/// Хватает ли блоков: числа у значков.
pub(super) const fn ink(is_enough: bool) -> u32 {
    if is_enough {
        GOOD
    } else {
        LACK
    }
}
