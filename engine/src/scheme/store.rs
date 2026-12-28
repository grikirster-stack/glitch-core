//! Схема в профиле и в файле мира (`SchemeBook.clean`): название, что она делает, клетки, лучи и шаги. Чужое и битое
//! пропускаем, длинное обрезаем.

use super::{Part, Ray, Scheme};
use crate::{catalog::Item, godot::Variant};
use alloc::{string::String, vec::Vec};

/// Схема без своего названия.
pub(super) const UNTITLED: &str = "Схема";
/// Клеток, лучей и шагов в ней не больше стольких, а чертёж не шире и не выше.
pub(crate) const CELLS: usize = 64;
pub(crate) const RAYS: usize = 24;
const STEPS: usize = 4;
const WIDE: i32 = 24;
const TALL: i32 = 16;
/// Букв в названии, в строке и шаге, в подписи клетки и в имени котика.
pub const TITLE: usize = 40;
pub(super) const LINE: usize = 120;
pub(super) const NICK: usize = 24;
const TAG: usize = 6;

/// Число, каким бы его ни записали.
fn number(value: &Variant) -> i64 {
    let whole = value.as_int();
    whole
        .or_else(|| Some(value.as_float()? as i64))
        .unwrap_or(0)
}

pub(super) fn cut(text: &str, most: usize) -> String {
    text.chars().take(most).collect()
}

fn words(value: &Variant) -> String {
    value.as_str().unwrap_or_default().into()
}

impl Part {
    /// Клетка чертежа: столбец, ряд, блок, подпись, положение и режим.
    pub(super) fn read(row: &Variant, item: impl Fn(&Variant) -> Option<Item>) -> Option<Self> {
        let row = row.as_array()?;
        let [x, y, block, rest @ ..] = row else {
            return None;
        };
        let setting = |i: usize| rest.get(i).map_or(-1, number);
        Some(Self {
            x: number(x) as i32,
            y: number(y) as i32,
            item: item(block)?,
            tag: rest.first().map(words).unwrap_or_default(),
            dir: setting(1),
            mode: setting(2),
        })
    }
}

impl Ray {
    pub(super) fn read(row: &Variant) -> Option<Self> {
        let [x, y, to_x, to_y, color, ..] = row.as_array()? else {
            return None;
        };
        let cell = |x: &Variant, y: &Variant| {
            let [x, y] = [(x, WIDE), (y, TALL)].map(|(n, most)| number(n).clamp(0, most.into()));
            (x as i32, y as i32)
        };
        Some(Self {
            from: cell(x, y),
            to: cell(to_x, to_y),
            color: number(color) as u8 & 7,
        })
    }
}

impl Scheme {
    /// Схема из файла. `None` — ни одной клетки в ней не прочесть.
    pub fn read(saved: &Variant) -> Option<Self> {
        let item = |value: &Variant| {
            let id = u16::try_from(number(value)).ok()?;
            Some(Item(id))
        };
        let cells = saved.list("cells").iter();
        // Без подписи клетку игра не читает.
        let cells = cells.filter(|row| row.as_array().is_some_and(|row| row.len() > 3));
        let scheme = Self {
            title: saved.text("title", UNTITLED).into(),
            line: saved.text("line", "").into(),
            parts: cells.filter_map(|row| Part::read(row, item)).collect(),
            beams: saved.list("beams").iter().filter_map(Ray::read).collect(),
            steps: saved.list("steps").iter().map(words).collect(),
            by: saved.text("by", "").into(),
        };
        scheme.within()
    }

    /// Та же схема в пределах тетради. Из сети и кода друга приходит любая.
    pub(crate) fn within(mut self) -> Option<Self> {
        let is_known = |item: Item| item != Item::NONE && usize::from(item.0) < Item::COUNT;
        self.parts.retain(|part| {
            is_known(part.item) && (0..=WIDE).contains(&part.x) && (0..=TALL).contains(&part.y)
        });
        self.parts.truncate(CELLS);
        for part in &mut self.parts {
            part.tag = cut(&part.tag, TAG);
        }
        self.beams.truncate(RAYS);
        for ray in &mut self.beams {
            for (x, y) in [&mut ray.from, &mut ray.to] {
                (*x, *y) = ((*x).clamp(0, WIDE), (*y).clamp(0, TALL));
            }
            ray.color &= 7;
        }
        self.steps.truncate(STEPS);
        for step in &mut self.steps {
            *step = cut(step, LINE);
        }
        self.title = cut(&self.title, TITLE);
        self.line = cut(&self.line, LINE);
        self.by = cut(&self.by, NICK);
        (!self.parts.is_empty()).then_some(self)
    }

    pub fn save(&self) -> Variant {
        let cell = |part: &Part| {
            Variant::Array(Vec::from([
                part.x.into(),
                part.y.into(),
                part.item.0.into(),
                part.tag.as_str().into(),
                part.dir.into(),
                part.mode.into(),
            ]))
        };
        let ray = |ray: &Ray| {
            let [(x, y), (to_x, to_y)] = [ray.from, ray.to];
            Variant::from_iter([x, y, to_x, to_y, ray.color.into()])
        };
        let mut file = Variant::Dictionary(Default::default());
        file.set("title", self.title.as_str());
        file.set("line", self.line.as_str());
        file.set("cells", self.parts.iter().map(cell).collect::<Variant>());
        file.set("beams", self.beams.iter().map(ray).collect::<Variant>());
        let steps = self.steps.iter().map(|step| Variant::from(step.as_str()));
        file.set("steps", steps.collect::<Variant>());
        file.set("by", self.by.as_str());
        file
    }
}
