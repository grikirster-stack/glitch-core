//! Где что стоит в тетради. Мышке список и страница рядом, а пальцу страница одна: список открывается вместо неё.
//! Чертежу достаётся всё, что осталось от шагов и кнопок.
use super::{
    super::{
        draw::{DIM, GOOD, HEAD, TITLE},
        Area,
    },
    Page,
};
use crate::{
    screen::Frame,
    text::{self, wrap},
    tr::Lang,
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
/// Значок под палец.
const ICON: i32 = 32;
/// Просвет между кнопками под страницей.
const APART: i32 = 8;
/// Место под карандаш у своего названия, буквами в одну точку.
const PENCIL: i32 = 14;

/// Что нажимают в тетради.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub(super) enum Key {
    Close,
    Journal,
    /// Список страниц на телефоне: открыть его или вернуться на страницу.
    List,
    Back,
    Next,
    Page(Page),
    /// Страница из «Сейчас пригодится»: совет двору (`SchemeAdvice`).
    Advice(usize),
    /// Запомнить схему, которая стоит вокруг котика, и вставить схему друга.
    Capture,
    Paste,
    /// Название своей схемы: нажми и напиши другое.
    Rename,
    Build,
    /// Детали за рыбки у Рыжика-кузнеца.
    Kit,
    Drop,
    Code,
    Share,
    Delete,
}

/// Кнопка под страницей и её надпись, целиком и покороче.
pub(super) type Deed = (Key, [String; 2]);

/// Ряд списка: название раздела или страницы.
#[derive(Clone, Debug)]
pub(super) enum Row {
    Head(&'static str),
    Keys(Vec<Key>),
}

impl Row {
    /// Что в этом ряду нажимают.
    pub fn keys(&self) -> Option<&Vec<Key>> {
        match self {
            Self::Head(_) => None,
            Self::Keys(keys) => Some(keys),
        }
    }
}

/// Что написано на странице.
pub(super) struct Leaf {
    pub title: String,
    /// Название можно поменять.
    pub is_own: bool,
    /// Что схема делает.
    pub line: String,
    /// Чем она поможет двору сейчас: совет тетради. Пусто — её не советуют.
    pub why: String,
    pub steps: Vec<String>,
    /// Блок, сколько их нужно и хватает ли.
    pub needs: Vec<(Item, u32, bool)>,
    /// Где взять первый блок, которого не хватает.
    pub tip: String,
    /// Кнопки под страницей.
    pub deeds: Vec<Deed>,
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

/// Список страниц: где стоит, сколько в нём рядов на виду и всего.
#[derive(Clone, Copy, Debug)]
pub(super) struct List {
    pub area: Area,
    pub shown: usize,
    pub all: usize,
}

/// Где стоят ряды списка и какой у них шаг.
struct Grid {
    area: Area,
    phone: bool,
    step: i32,
}

pub(super) struct Sheet {
    pub frame: Area,
    pub words: Vec<Words>,
    pub keys: Vec<(Key, Area)>,
    /// Что написано на кнопках под страницей.
    pub captions: Vec<(Key, String)>,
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
            captions: Vec::new(),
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
    fn lay_list(&mut self, grid: Grid, first: usize, rows: &[Row]) {
        let Grid {
            area: Area(x, y, wide, high),
            phone,
            step,
        } = grid;
        let big = if phone { 2 } else { 1 };
        let shown = (high / step) as usize;
        let columns = columns(phone) as i32;
        let across = (wide - GAP * (columns - 1)) / columns;
        let seen = rows.iter().skip(first).take(shown);
        for (y, row) in (y..).step_by(step as usize).zip(seen) {
            match row {
                Row::Head(words) => self.say((x + 6, y + (step - 7 * big) / 2), big, words, HEAD),
                Row::Keys(keys) => {
                    for (x, &key) in (x..).step_by((across + GAP) as usize).zip(keys) {
                        self.keys.push((key, Area(x, y, across, step - step / ROW)));
                    }
                }
            }
        }
        self.list = Some(List {
            area: Area(x, y, wide, shown as i32 * step),
            shown,
            all: rows.len(),
        });
    }

    /// Кнопки под страницей в ряд. Тесно — надписи короче, а не влезли и короткие — лишние встают рядом выше. `area` —
    /// место нижнего ряда. Возвращает, где верх верхнего.
    fn lay_deeds(&mut self, area: Area, big: i32, pad: i32, deeds: &[Deed]) -> i32 {
        let Area(left, low, room, tall) = area;
        let size = |words: &str| text::width(words, big) + pad;
        let whole = deeds.iter().map(|(_, [words, _])| size(words) + APART);
        let is_tight = whole.sum::<i32>() - APART > room;
        let mut rows: Vec<Vec<(Key, &String)>> = vec![Vec::new()];
        let mut x = left;
        for (key, words) in deeds {
            let words = &words[usize::from(is_tight)];
            let row = rows.last_mut().unwrap();
            if !row.is_empty() && x + size(words) > left + room {
                rows.push(Vec::new());
                x = left;
            }
            rows.last_mut().unwrap().push((*key, words));
            x += size(words) + APART;
        }
        let top = low - (rows.len() as i32 - 1) * (tall + APART);
        for (y, row) in (top..).step_by((tall + APART) as usize).zip(rows) {
            let mut x = left;
            for (key, words) in row {
                self.keys.push((key, Area(x, y, size(words), tall)));
                self.captions.push((key, words.clone()));
                x += size(words) + APART;
            }
        }
        top
    }

    /// Название страницы. У своего — карандаш, и нажать можно на всю строку.
    fn lay_title(&mut self, title: Words, is_own: bool, high: Option<i32>) {
        let ((x, y), big) = (title.at, title.big);
        let wide = title.rows.iter().map(|row| text::width(row, big)).max();
        self.words.push(title);
        if is_own {
            let wide = wide.unwrap_or(0) + PENCIL * big + 4;
            let high = high.unwrap_or(7 * big + 8);
            let top = y - (high - 7 * big) / 2;
            self.keys.push((Key::Rename, Area(x - 4, top, wide, high)));
        }
    }

    /// Под мышь: слева список, справа страница.
    pub fn desk(shape: Frame, leaf: &Leaf, first: usize, rows: &[Row], lang: Lang) -> Self {
        let (left, top) = shape.stage();
        let frame @ Area(x, y, wide, high) = Area(left + 54, top + 8, 532, 344);
        let mut sheet = Self::new(frame);
        let journal = text::width(lang.text("← Журнал"), 1) + 12;
        sheet.keys = vec![
            (Key::Close, Area(x + 509, y + 6, 15, 15)),
            (Key::Journal, Area(x + 503 - journal, y + 6, journal, 15)),
        ];
        let grid = Grid {
            area: Area(x + 8, y + 28, 184, 19 * ROW),
            phone: false,
            step: ROW,
        };
        sheet.lay_list(grid, first, rows);

        let (x, wide) = (x + 208, wide - 216);
        let mut y = y + 28;
        let room = wide - if leaf.is_own { 2 * PENCIL } else { 0 };
        let title = Words::fitted((x, y), room, 1, &leaf.title, TITLE);
        sheet.lay_title(title, leaf.is_own, None);
        y += 20;
        let line = Words::new((x, y), 1, wrap(&leaf.line, letters(wide, 1)), DIM);
        y += line.tall() + 2;
        sheet.words.push(line);
        if !leaf.why.is_empty() {
            let why = Words::new((x, y), 1, wrap(&leaf.why, letters(wide, 1)), STAR);
            y += why.tall() + 2;
            sheet.words.push(why);
        }

        // Снизу вверх: кнопки, «Нужно», где взять недостающее и шаги.
        let low = frame.1 + high - 35;
        let mut low = sheet.lay_deeds(Area(x, low, wide, 16), 1, 16, &leaf.deeds);
        low -= 21;
        sheet.say((x, low + 5), 1, lang.text("Нужно:"), DIM);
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

    /// Весь экран телефона, кроме выреза. Кнопки сверху общие у страницы и у списка, а у списка страницы нет.
    fn phone(shape: Frame, leaf: Option<&Leaf>, lang: Lang) -> (Self, Area) {
        let [left, top, right, bottom] = shape.insets;
        let (wide, high) = shape.size;
        let mut sheet = Self::new(Area(0, 0, wide, high));
        let area @ Area(x, y, wide, _) = Area(
            left + 8,
            top + 4,
            wide - left - right - 16,
            high - top - bottom - 12,
        );
        // На кнопке то «Список», то «Назад»: место под длинное из двух.
        let list = ["Список", "Назад"].map(|words| text::width(lang.text(words), 2));
        let list = list[0].max(list[1]) + 16;
        sheet.keys = vec![
            (Key::Close, Area(x + wide - 44, y, 44, THUMB)),
            (Key::List, Area(x, y, list, THUMB)),
        ];
        if leaf.is_some() {
            let at = |i| Area(x + list + 6 + 46 * i, y, 40, THUMB);
            sheet.keys.extend([(Key::Back, at(0)), (Key::Next, at(1))]);
        }
        let start = x + list + 10 + if leaf.is_some() { 92 } else { 0 };
        let is_own = leaf.is_some_and(|leaf| leaf.is_own);
        let pencil = if is_own { 2 * PENCIL } else { 0 };
        let room = x + wide - 52 - start - pencil;
        let title = leaf.map_or(lang.text(LIST), |leaf| &leaf.title);
        let title = text::cut(title, letters(room, 2));
        let title = Words::new((start, y + 10), 2, vec![title], TITLE);
        sheet.lay_title(title, is_own, Some(THUMB));
        (sheet, area)
    }

    /// Список страниц под палец.
    pub fn listed(shape: Frame, first: usize, rows: &[Row], lang: Lang) -> Self {
        let (mut sheet, Area(x, y, wide, high)) = Self::phone(shape, None, lang);
        let top = THUMB + GAP;
        let grid = Grid {
            area: Area(x, y + top, wide - GAP, high - top),
            phone: true,
            step: THUMB + 3,
        };
        sheet.lay_list(grid, first, rows);
        sheet
    }

    /// Страница под палец: чертёж, справа от него — что схема делает и что для неё нужно, ниже — шаги.
    pub fn page(shape: Frame, leaf: &Leaf, lang: Lang) -> Self {
        let (mut sheet, Area(x, y, wide, high)) = Self::phone(shape, Some(leaf), lang);
        let mut low = y + high - THUMB;
        let journal = text::width(lang.text("Журнал"), 2) + 14;
        let area = Area(x + wide - journal, low, journal, THUMB);
        sheet.keys.push((Key::Journal, area));
        let area = Area(x, low, wide - journal - APART, THUMB);
        low = sheet.lay_deeds(area, 2, 14, &leaf.deeds);

        let top = y + THUMB + GAP;
        low -= GAP;
        let half = (wide - 2 * GAP) / 2;
        let left = x + wide - half;
        let large = steps(&leaf.steps, wide, 2);
        let room = low - top - GAP - large.1;
        // Схему советуют — вместо того, что она делает, сказано, чем она поможет двору сейчас: для обоих места нет.
        let line = match leaf.why.as_str() {
            "" => Words::fitted((left, top + 2), half, LINES, &leaf.line, DIM),
            why => Words::fitted((left, top + 2), half, LINES, why, STAR),
        };
        let mut side = line.tall() + STEP_GAP;
        sheet.words.push(line);
        // Тесно — значки говорят за себя сами.
        if side + tall(1, 2) + ICON <= room {
            sheet.say((left, top + side), 2, lang.text("Нужно:"), DIM);
            side += tall(1, 2);
        }
        let step = half / leaf.needs.len().max(1) as i32;
        let counts = leaf.needs.iter().map(|&(_, count, _)| format!("×{count}"));
        let widest = counts.map(|count| text::width(&count, 2)).max();
        // Число стоит сбоку, если влезает и самое длинное.
        let counted = ICON + 4 + widest.unwrap_or(0);
        let label = if step >= counted {
            Label::Beside(2)
        } else {
            Label::Over
        };
        let step = step.min(counted + 4);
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

/// Плашка с ответом тетради внизу экрана телефона, над кнопками.
pub(super) fn toast(shape: Frame, told: &str, lang: Lang) -> (Area, Words) {
    let (_, Area(x, y, wide, high)) = Sheet::phone(shape, None, lang);
    let rows = wrap(told, letters(wide - 16, 2));
    let words = Words::new((0, 0), 2, rows, STAR);
    let tall = words.tall() + 10;
    let area = Area(x, y + high - THUMB - GAP - tall, wide, tall);
    let at = (x + 8, area.1 + 7);
    (area, Words { at, ..words })
}

/// Сколько в списке столбцов: пальцу хватает места на два.
pub(super) const fn columns(phone: bool) -> usize {
    if phone {
        2
    } else {
        1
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
