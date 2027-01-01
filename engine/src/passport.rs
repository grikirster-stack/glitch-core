//! Паспорт котика (scripts/core/passport.gd, docs/adr/0009-living-universe.md, § 23): штампы миров, куда он прилетал,
//! звёздочки за помощь их соседям и нотки тех миров, которые поют его имя (docs/adr/0039-answer-me.md, пятьдесят второй
//! проход). Живёт в профиле, как рыбки и ателье, и ездит с котиком из мира в мир. Когда ставить штамп, решает клиент: сами
//! миры о паспорте не знают.

use crate::godot::{ConfigFile, Dictionary, Variant};
use alloc::{collections::BTreeMap, format, string::String};

/// Больше штампов в паспорт не влезет. Миров в меню не больше двенадцати.
const PAGES: usize = 32;
/// Раздел профиля.
pub const SECTION: &str = "passport";
const STAMPS: &str = "stamps";
const HELPED: &str = "helped";
const SUNG: &str = "sung";

/// `id` мира из его файла и когда это случилось, в секундах с 1970 года.
type Marks = BTreeMap<String, i64>;

#[derive(Clone, Debug, Default, PartialEq)]
pub struct Passport {
    /// Первый прилёт в каждый мир.
    stamps: Marks,
    /// Первая помощь его соседу.
    helped: Marks,
    /// Мир запомнил имя котика и поёт его в своей песне.
    sung: Marks,
}

/// Кривую запись пропускаем, остальные берём.
fn read(file: Option<&Variant>) -> Marks {
    let file = file.and_then(Variant::as_dictionary);
    let lines = file.map_or(&[][..], |file| &file.0).iter();
    let marks = lines.filter_map(|(world, at)| {
        let world = world.as_str().filter(|world| !world.is_empty())?;
        let at = match at {
            Variant::Int(at) => *at,
            Variant::Float(at) => *at as i64,
            _ => return None,
        };
        (at > 0).then(|| (world.into(), at))
    });
    marks.collect()
}

fn save(marks: &Marks) -> Variant {
    let lines = marks
        .iter()
        .map(|(world, &at)| (world.as_str().into(), at.into()));
    Variant::Dictionary(Dictionary(lines.collect()))
}

/// Записать впервые. `false` — это уже было или в паспорте нет места.
fn note(marks: &mut Marks, world: &str, at: i64) -> bool {
    let is_new = !marks.contains_key(world) && marks.len() < PAGES;
    let is_new = is_new && !world.is_empty() && at > 0;
    if is_new {
        marks.insert(world.into(), at);
    }
    is_new
}

impl Passport {
    pub fn read(config: &ConfigFile) -> Self {
        let mut passport = Self {
            stamps: read(config.get(SECTION, STAMPS)),
            helped: read(config.get(SECTION, HELPED)),
            sung: read(config.get(SECTION, SUNG)),
        };
        // Звёздочку и нотку ставят на штамп: без него им негде быть.
        let stamps = &passport.stamps;
        for marks in [&mut passport.helped, &mut passport.sung] {
            marks.retain(|world, _| stamps.contains_key(world));
        }
        passport
    }

    /// Поля раздела [`SECTION`].
    pub fn fields(&self) -> [(&'static str, Variant); 3] {
        [
            (STAMPS, save(&self.stamps)),
            (HELPED, save(&self.helped)),
            (SUNG, save(&self.sung)),
        ]
    }

    /// Паспорт этого же котика из другой версии игры. О первом прилёте помнит та запись, что старше.
    pub fn join(&mut self, other: Self) {
        let pairs = [
            (&mut self.stamps, other.stamps),
            (&mut self.helped, other.helped),
            (&mut self.sung, other.sung),
        ];
        for (own, other) in pairs {
            for (world, at) in other {
                let known = own.entry(world).or_insert(at);
                *known = at.min(*known);
            }
        }
    }

    /// Котик прилетел в этот мир. `false` — штамп уже стоит.
    pub fn stamp(&mut self, world: &str, at: i64) -> bool {
        note(&mut self.stamps, world, at)
    }

    /// Котик помог соседу этого мира. `false` — звёздочка уже есть, а штампа под неё нет.
    pub fn help(&mut self, world: &str, at: i64) -> bool {
        self.stamps.contains_key(world) && note(&mut self.helped, world, at)
    }

    /// Мир запомнил его имя. `false` — нотка уже есть, а штампа под неё нет.
    pub fn sing(&mut self, world: &str, at: i64) -> bool {
        self.stamps.contains_key(world) && note(&mut self.sung, world, at)
    }

    /// Когда котик прилетел в этот мир впервые.
    pub fn stamp_of(&self, world: &str) -> Option<i64> {
        self.stamps.get(world).copied()
    }

    pub fn has_star(&self, world: &str) -> bool {
        self.helped.contains_key(world)
    }

    /// Поёт ли этот мир имя котика.
    pub fn has_note(&self, world: &str) -> bool {
        self.sung.contains_key(world)
    }

    /// Сколько из этих миров уже в паспорте.
    pub fn count<'a>(&self, worlds: impl IntoIterator<Item = &'a str>) -> usize {
        let worlds = worlds.into_iter();
        worlds.filter(|&id| self.stamps.contains_key(id)).count()
    }
}

/// Лента: в паспорте штамп мира `title`, и теперь их `have` из `all`.
pub fn arrival(title: &str, have: usize, all: usize) -> String {
    let stamp = format!("Штамп мира «{title}» — в паспорте!");
    if have >= all {
        format!("{stamp} Паспорт полон: штампы всех миров — {have} из {all}.")
    } else {
        format!("{stamp} Штампов: {have} из {all}. Облети все миры!")
    }
}

/// Лента: на штампе мира `title` звёздочка.
pub fn thanks(title: &str) -> String {
    format!("Звёздочка в паспорт: помощь соседу мира «{title}»")
}

/// Лента: на штампе мира `title` нотка.
pub fn remembered(title: &str) -> String {
    format!("Нотка в паспорт: мир «{title}» теперь поёт и твоё имя!")
}

/// Строка над карточками «Наших миров»: сколько штампов, а когда собраны все — сколько миров поют имя котика.
pub fn line(have: usize, sung: usize, all: usize) -> String {
    if have == 0 {
        "Паспорт пуст: прилетай в мир — и в паспорте появится его штамп.".into()
    } else if have < all {
        format!("Паспорт: штампов {have} из {all}. Облети все миры!")
    } else if sung < all {
        format!("Паспорт полон! Твоё имя поют миры: {sung} из {all}. Постучи вечером у соседа!")
    } else {
        format!("Паспорт полон, и твоё имя поют все миры: {sung} из {all}!")
    }
}
