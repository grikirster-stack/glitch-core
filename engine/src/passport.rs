//! Паспорт котика (scripts/core/passport.gd, docs/adr/0009-living-universe.md, § 23): штампы миров, куда он прилетал,
//! звёздочки за помощь их соседям, нотки тех миров, которые поют его имя (docs/adr/0039-answer-me.md, пятьдесят второй
//! проход), и сердечки там, где сосед получил от него [привет](crate::world::Greets). И какие [новости](Bulletin) этих соседей
//! котик уже знает (семьдесят девятый проход). Живёт в профиле, как рыбки и ателье, и ездит с котиком из мира в мир. Когда ставить
//! штамп, решает клиент: сами миры о паспорте не знают.

use crate::{
    godot::{ConfigFile, Dictionary, Variant},
    world::{Bulletin, Greets, WorldId},
};
use alloc::{borrow::ToOwned, collections::BTreeMap, format, string::String, vec::Vec};

/// Больше штампов в паспорт не влезет. Миров в меню не больше двенадцати.
const PAGES: usize = 32;
/// Раздел профиля.
pub const SECTION: &str = "passport";
const STAMPS: &str = "stamps";
const HELPED: &str = "helped";
const SUNG: &str = "sung";
const GREETED: &str = "greeted";
/// Из какого мира котик везёт привет и когда приветы облетели все миры.
const CARRIES: &str = "carries";
const ROUND: &str = "round";
/// Какие новости соседа котик прочёл в открытке и какие увидел сам.
const TOLD: &str = "told";
const SEEN: &str = "seen";
/// Столько последних новостей каждого соседа он помнит.
const NEWS: usize = 6;

/// `id` мира из его файла и когда это случилось, в секундах с 1970 года.
type Marks = BTreeMap<String, i64>;
/// `id` мира и его новости, свежие в конце.
type Heard = BTreeMap<String, Vec<String>>;

#[derive(Clone, Debug, Default, PartialEq)]
pub struct Passport {
    /// Первый прилёт в каждый мир.
    stamps: Marks,
    /// Первая помощь его соседу.
    helped: Marks,
    /// Мир запомнил имя котика и поёт его в своей песне.
    sung: Marks,
    /// Сосед этого мира получил привет, который котик привёз.
    greeted: Marks,
    /// Мир, из которого он везёт привет сейчас. Пусто — не везёт ничего.
    carries: String,
    /// Когда привет обошёл все миры. Ноль — ещё нет.
    round: i64,
    told: Heard,
    seen: Heard,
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

fn read_heard(file: Option<&Variant>) -> Heard {
    let file = file.and_then(Variant::as_dictionary);
    let lines = file.map_or(&[][..], |file| &file.0).iter();
    let heard = lines.filter_map(|(world, news)| {
        let news = news.as_array()?.iter().filter_map(Variant::as_str);
        Some((world.as_str()?.into(), news.map(Into::into).collect()))
    });
    heard.collect()
}

fn save_heard(heard: &Heard) -> Variant {
    let lines = heard.iter().map(|(world, news)| {
        let news = news.iter().map(String::as_str).collect::<Variant>();
        (world.as_str().into(), news)
    });
    Variant::Dictionary(Dictionary(lines.collect()))
}

/// Как новость записана в паспорте. Не хватает блоков и построил — новости разные. `None` — рассказать соседу нечего.
fn name_of(news: &Bulletin) -> Option<String> {
    let Bulletin { thing, lacks } = news;
    (!thing.is_empty()).then(|| match lacks {
        Some(_) => format!("?{thing}"),
        None => thing.clone(),
    })
}

/// Запомнить новость соседа. `false` — её уже помнят.
fn hear(heard: &mut Heard, world: &str, news: String) -> bool {
    let known = heard.entry(world.to_owned()).or_default();
    let is_new = !known.contains(&news);
    if is_new {
        known.push(news);
        let extra = known.len().saturating_sub(NEWS);
        known.drain(..extra);
    }
    is_new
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
            greeted: read(config.get(SECTION, GREETED)),
            carries: config
                .get(SECTION, CARRIES)
                .and_then(Variant::as_str)
                .unwrap_or_default()
                .into(),
            round: config
                .get(SECTION, ROUND)
                .and_then(Variant::as_int)
                .unwrap_or(0)
                .max(0),
            told: read_heard(config.get(SECTION, TOLD)),
            seen: read_heard(config.get(SECTION, SEEN)),
        };
        // Звёздочку, нотку и сердечко ставят на штамп: без него им негде быть.
        let stamps = &passport.stamps;
        for marks in [
            &mut passport.helped,
            &mut passport.sung,
            &mut passport.greeted,
        ] {
            marks.retain(|world, _| stamps.contains_key(world));
        }
        for heard in [&mut passport.told, &mut passport.seen] {
            heard.retain(|world, _| stamps.contains_key(world));
        }
        if !stamps.contains_key(&passport.carries) {
            passport.carries.clear();
        }
        passport
    }

    /// Поля раздела [`SECTION`].
    pub fn fields(&self) -> [(&'static str, Variant); 8] {
        [
            (STAMPS, save(&self.stamps)),
            (HELPED, save(&self.helped)),
            (SUNG, save(&self.sung)),
            (GREETED, save(&self.greeted)),
            (CARRIES, self.carries.as_str().into()),
            (ROUND, self.round.into()),
            (TOLD, save_heard(&self.told)),
            (SEEN, save_heard(&self.seen)),
        ]
    }

    /// Паспорт этого же котика из другой версии игры. О первом прилёте помнит та запись, что старше.
    pub fn join(&mut self, other: Self) {
        let pairs = [
            (&mut self.stamps, other.stamps),
            (&mut self.helped, other.helped),
            (&mut self.sung, other.sung),
            (&mut self.greeted, other.greeted),
        ];
        for (own, other) in pairs {
            for (world, at) in other {
                let known = own.entry(world).or_insert(at);
                *known = at.min(*known);
            }
        }
        for (own, other) in [(&mut self.told, other.told), (&mut self.seen, other.seen)] {
            for (world, news) in other {
                news.into_iter()
                    .for_each(|news| _ = hear(own, &world, news));
            }
        }
        if self.carries.is_empty() {
            self.carries = other.carries;
        }
        self.round = match (self.round, other.round) {
            (0, at) | (at, 0) => at,
            (own, other) => own.min(other),
        };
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

    /// С каким приветом котик приходит в мир и где такие уже получили.
    pub fn greets(&self) -> Greets {
        Greets {
            from: WorldId::named(&self.carries),
            given: self
                .greeted
                .keys()
                .filter_map(|id| WorldId::named(id))
                .collect(),
            is_sung: self.round > 0,
            has_treat: false,
        }
    }

    /// Что стало с приветами в мире, где котик играет. Ответ — какие миры получили привет только что и надо ли записать паспорт.
    /// Миров без штампа он не помнит.
    pub fn follow(&mut self, greets: &Greets, at: i64) -> (Vec<String>, bool) {
        let given = greets.given.iter().map(WorldId::as_str);
        let given = given
            .filter(|&world| self.stamps.contains_key(world) && note(&mut self.greeted, world, at));
        let fresh: Vec<String> = given.map(Into::into).collect();
        let carries = greets.from.as_ref().map_or("", WorldId::as_str);
        let is_handed = self.stamps.contains_key(carries) && self.carries != carries;
        if is_handed {
            self.carries = carries.into();
        }
        let is_round = greets.is_sung && self.round == 0;
        if is_round {
            self.round = at;
        }
        let is_changed = !fresh.is_empty() || is_handed || is_round;
        (fresh, is_changed)
    }

    /// Котик в мире этого соседа, и его новость он видит сам. `false` — уже видел, или штампа тут нет.
    pub fn see(&mut self, world: &str, news: &Bulletin) -> bool {
        let news = name_of(news).filter(|_| self.stamps.contains_key(world));
        news.is_some_and(|news| hear(&mut self.seen, world, news))
    }

    /// Открытка с этой новостью пришла, и второй такой не будет.
    pub fn tell(&mut self, world: &str, news: &Bulletin) -> bool {
        let news = name_of(news).filter(|_| self.stamps.contains_key(world));
        news.is_some_and(|news| hear(&mut self.told, world, news))
    }

    /// Новость ли это для котика: у соседа он уже гостил, а этого ещё не видел.
    pub fn is_news(&self, world: &str, news: &Bulletin) -> bool {
        let knows = |news: &String| self.seen.get(world).is_some_and(|seen| seen.contains(news));
        let news = name_of(news).filter(|_| self.stamps.contains_key(world));
        news.is_some_and(|news| !knows(&news))
    }

    /// Писать ли об этом открытку: новость, о которой ещё не писали.
    pub fn awaits_card(&self, world: &str, news: &Bulletin) -> bool {
        let told = |news: &String| self.told.get(world).is_some_and(|told| told.contains(news));
        self.is_news(world, news) && !name_of(news).is_some_and(|news| told(&news))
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

    /// Получил ли сосед этого мира привет.
    pub fn has_heart(&self, world: &str) -> bool {
        self.greeted.contains_key(world)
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

/// Лента: на штампе мира `title` сердечко — привет там получили уже в `have` мирах из `all`.
pub fn delivered(title: &str, have: usize, all: usize) -> String {
    let heart = format!("Сердечко в паспорт: сосед мира «{title}» получил привет!");
    if have >= all {
        format!("{heart} Он облетел все миры: {have} из {all}.")
    } else {
        format!("{heart} Приветов: {have} из {all}.")
    }
}

/// Строка над карточками «Наших миров»: сколько штампов, собраны все — сколько миров поют имя котика, а поют все — сколько соседей
/// получили привет.
pub fn line(have: usize, sung: usize, greeted: usize, all: usize) -> String {
    if have == 0 {
        "Паспорт пуст: прилетай в мир — и в паспорте появится его штамп.".into()
    } else if have < all {
        format!("Паспорт: штампов {have} из {all}. Облети все миры!")
    } else if sung < all {
        format!("Паспорт полон! Твоё имя поют миры: {sung} из {all}. Постучи вечером у соседа!")
    } else if greeted < all {
        format!(
            "Твоё имя поют все миры! Приветы соседям: {greeted} из {all}. Сядь рядом с соседом!"
        )
    } else {
        format!("Паспорт полон, и твой привет облетел все миры: {greeted} из {all}!")
    }
}
