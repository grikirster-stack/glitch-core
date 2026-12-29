//! Файл мира в сохранении (scripts/world/world_pack.gd). Их два вида.
//!
//! Ровная площадка мастерской — один конкретный текст Creative.canvas_text. Файл хранит JSON.stringify с сортировкой
//! ключей. Могут отличаться три переводные строки и край, в котором начинали.
//!
//! Мир сервера (docs/world-packs.md) — край со своей землёй, правилами, небом и блоками, а в файле ещё рассказ о нём,
//! постройки и сосед. Постройки уже стоят в сохранении, сосед в Rust пока не живёт. Мир со своими рецептами или жителями
//! не открываем: без них он был бы другим.
use super::{Biome, Error, GameWorld, Player, Variant, World};
use crate::{
    catalog::{Item, Names, PackBlock},
    clockwork::{cards::Card, Tape},
    inventory::Stack,
    sky::Dome,
    state::State,
    weather::Mode,
    worldgen::{
        town::{stacks, Builds},
        PlantKind, Shape,
    },
};
use alloc::{boxed::Box, format, string::String, vec::Vec};

/// Имя соседа не длиннее (`Net.NICK_MAX`).
const NICK: usize = 16;

/// Что за файл мира лежит в сохранении.
#[derive(Clone, Debug, PartialEq)]
pub(super) enum Pack {
    /// Ровная площадка и край, в котором её начинали.
    Canvas(Biome),
    /// Мир сервера.
    Town(Box<Town>),
}

/// Мир сервера: какая в нём земля, какие правила и какие перфокарты оставил хозяин.
#[derive(Clone, Debug, PartialEq)]
pub(super) struct Town {
    pub shape: Shape,
    pub rules: Rules,
    pub cards: Vec<Card>,
}

/// Чего бояться в этом мире и как в нём идёт время. Обычный мир — [`Rules::default`].
#[derive(Clone, Copy, Debug, PartialEq, State)]
pub struct Rules {
    /// Во сколько раз сутки длиннее обычных.
    pub day: f64,
    /// Во сколько раз опаснее ночь. Ноль — теней нет.
    pub danger: f64,
    /// Во сколько раз больнее падать.
    pub fall: f64,
    pub ninjas: bool,
    pub worms: bool,
    pub birds: bool,
    pub giant: bool,
}

impl Default for Rules {
    fn default() -> Self {
        Self {
            day: 1.,
            danger: 1.,
            fall: 1.,
            ninjas: true,
            worms: true,
            birds: true,
            giant: true,
        }
    }
}

/// Что хозяин мира даёт новичку: вещи и сколько их.
#[derive(Clone, Debug, Default, PartialEq)]
pub(super) struct HostKit {
    /// Свой набор вместо обычного (`rules.starter_kit`).
    pub own: Option<Vec<(Item, i32)>>,
    /// Добавка (`rules.starter_extra`).
    pub extra: Vec<(Item, i32)>,
}

impl HostKit {
    /// `None` — такого предмета нет.
    fn read(laws: &Variant, names: Names) -> Option<Self> {
        let lines = |key, most| -> Option<Vec<(Item, i32)>> {
            let stacks = stacks(laws.list(key), most, names)?;
            let line = |stack: Stack| (stack.item, stack.count as i32);
            Some(stacks.into_iter().map(line).collect())
        };
        let own = match laws.get("starter_kit") {
            Some(_) => Some(lines("starter_kit", KIT)?),
            None => None,
        };
        Some(Self {
            own,
            extra: lines("starter_extra", EXTRA)?,
        })
    }
}

/// Разделы файла мира, которых здесь ещё нет.
const FOREIGN: [&str; 2] = ["recipes", "npcs"];
/// Числа, которые здесь ещё всегда обычные.
const LAND: [(&str, f64); 4] = [
    ("height", 44.),
    ("tunnels", 4.),
    ("lava", 1.),
    ("trees", 1.),
];
const LAWS: [(&str, f64); 5] = [
    ("gravity", 1.),
    ("jump", 1.),
    ("regrow", 1.),
    ("fatigue", 1.),
    ("gifts", 1.),
];
/// Вещей в своём стартовом наборе и в добавке к нему — не больше.
const KIT: usize = 12;
const EXTRA: usize = 8;

const AUTHOR: &str = r#"{"author":"#;
const DESCRIPTION: &str = r#","description":"#;
const TITLE: &str = r#","format":"glitch-world/1","id":"canvas_flat","title":"#;
const BIOME: &str = r#","world":{"biome":""#;
const RULES: &str = concat!(
    r#"","caves":0.0,"height":44,"hills":0.0,"lakes":0.0,"lava":0.0,"#,
    r#""ores":{"coal":0.0,"copper":0.0,"crystal":0.0,"iron":0.0,"scrap":0.0,"sulfur":0.0},"#,
    r#""plants":{"density":0.0},"trees":0.0,"tunnels":0}}"#,
);

/// Пропустить ровно одну строку JSON. Кавычки внутри перевода не заканчивают поле.
fn after_string(text: &str) -> Option<&str> {
    let mut chars = text.strip_prefix('"')?.chars();
    loop {
        match chars.next()? {
            '"' => return Some(chars.as_str()),
            '\\' => match chars.next()? {
                '"' | '\\' | '/' | 'b' | 'f' | 'n' | 'r' | 't' => (),
                'u' if (0..4).all(|_| chars.next().is_some_and(|c| c.is_ascii_hexdigit())) => (),
                _ => return None,
            },
            '\0'..='\u{1f}' => return None,
            _ => (),
        }
    }
}

fn origin(text: &str) -> Option<Biome> {
    let text = after_string(text.strip_prefix(AUTHOR)?)?;
    let text = after_string(text.strip_prefix(DESCRIPTION)?)?;
    let text = after_string(text.strip_prefix(TITLE)?)?;
    let name = text.strip_prefix(BIOME)?.strip_suffix(RULES)?;
    Biome::ALL.into_iter().find(|biome| biome.id() == name)
}

/// Во сколько раз больше обычного. Не названо — столько же, лишнее Godot обрезает (`WorldPack._clamp`).
fn times(part: &Variant, key: &str, most: f64) -> f64 {
    let named = part.get(key).and_then(Variant::as_float);
    named.map_or(1., |times| times.clamp(0., most))
}

fn is_usual(part: &Variant, numbers: &[(&str, f64)]) -> bool {
    let mut numbers = numbers.iter();
    numbers.all(|&(key, usual)| part.float(key, usual) == usual)
}

impl Town {
    /// `None` — в этом мире есть то, чего здесь ещё нет.
    fn read(file: &Variant) -> Option<Self> {
        let part = |key| file.get(key).unwrap_or(&Variant::Nil);
        let (land, laws) = (part("world"), part("rules"));
        let is_known = FOREIGN.iter().all(|key| file.list(key).is_empty())
            && is_usual(land, &LAND)
            && is_usual(laws, &LAWS);
        (is_known && file.text("format", "") == "glitch-world/1").then_some(())?;
        let blocks = PackBlock::read_all(file)?;
        let names = Names(&blocks);
        HostKit::read(laws, names)?;
        let ores = land.get("ores").and_then(Variant::as_dictionary);
        let mut ores = ores.into_iter().flat_map(|ores| &ores.0);
        ores.all(|(_, share)| share.as_float() == Some(1.))
            .then_some(())?;
        let usual = Shape::default();
        let plants = land.get("plants").unwrap_or(&Variant::Nil);
        let kinds = plants.list("kinds").iter().filter_map(Variant::as_str);
        let wild: Vec<PlantKind> = kinds.filter_map(PlantKind::from_name).collect();
        // Своя сакура, яблоня или пальма меняет ещё и просьбы о плодах, а они здесь смотрят только на край.
        let fruit = [PlantKind::Sakura, PlantKind::Apple, PlantKind::Palm];
        if wild.iter().any(|kind| fruit.contains(kind)) {
            return None;
        }
        let shape = Shape {
            relief: crate::terrain::Relief {
                hills: times(land, "hills", 3.),
                caves: times(land, "caves", 2.),
                ..usual.relief
            },
            lakes: times(land, "lakes", 3.),
            density: times(plants, "density", 3.),
            wild,
            weather: Mode::named(land.text("weather", "")),
            dome: Dome::read(land),
            builds: Builds::read(file, names)?,
            blocks,
        };
        let mobs = laws.get("mobs").unwrap_or(&Variant::Nil);
        let danger = if laws.flag("phantoms", true) {
            times(laws, "night_danger", 3.)
        } else {
            0.
        };
        let rules = Rules {
            day: laws.float("day_length", 1.).clamp(0.25, 4.),
            danger,
            fall: times(laws, "fall_damage", 3.),
            ninjas: mobs.flag("ninja", true),
            worms: mobs.flag("worm", true),
            birds: mobs.flag("birds", true),
            giant: mobs.flag("giant", true),
        };
        // Карту хозяин подписывает своим именем, а где соседа нет — автор мира.
        let author = keeper(file).unwrap_or_else(|| file.text("author", "").into());
        let cards = file.list("cards").iter().map(|card| {
            let tape = Tape::from_words(card.text("tape", ""))?;
            Card::new(&tape, &author)?.named(card.text("name", ""))
        });
        let cards = cards.collect::<Option<Vec<Card>>>()?;
        Some(Self {
            shape,
            rules,
            cards,
        })
    }
}

/// Как зовут соседа этого мира.
fn keeper(file: &Variant) -> Option<String> {
    let name = file.get("keeper")?.text("name", "").trim();
    (!name.is_empty()).then(|| name.chars().take(NICK).collect())
}

/// Признак холста не зависит от режима игры. При перелёте исходный текст
/// остаётся прежним, а текущий край приходит из корня сохранения.
pub(super) fn profile(data: &Variant) -> Result<Option<Pack>, Error> {
    match data.get("world_pack") {
        None => Ok(None),
        Some(Variant::String(text)) if text.is_empty() => Ok(None),
        Some(Variant::String(text)) => match origin(text) {
            Some(biome) => Ok(Some(Pack::Canvas(biome))),
            None => {
                let file = Variant::from_json(text).ok_or(Error::Pack)?;
                let town = Town::read(&file).ok_or(Error::Pack)?;
                Ok(Some(Pack::Town(town.into())))
            }
        },
        _ => Err(Error::Pack),
    }
}

impl World {
    /// Край мира сервера по его файлу. `None` — такого мира здесь ещё нет.
    pub fn of_pack(file: &str, seed: i64, biome: Biome) -> Option<Self> {
        let town = Town::read(&Variant::from_json(file)?)?;
        Some(Self::visit_town(town.shape, seed, biome))
    }
}

impl GameWorld {
    /// У мира свой файл (`WorldPack.active`): писем, котят на крышах и событий края в нём нет.
    pub(super) fn has_pack(&self) -> bool {
        !self.rest.text("world_pack", "").is_empty()
    }

    /// Ровная площадка, а не настоящий край.
    pub(super) fn is_flat(&self) -> bool {
        origin(self.rest.text("world_pack", "")).is_some()
    }

    fn pack_file(&self) -> Option<Variant> {
        Variant::from_json(self.rest.text("world_pack", ""))
    }

    /// Чего бояться в этом мире. В мастерской (`WorldPack.peaceful`) и на звезде — некого.
    pub fn rules(&self) -> Rules {
        if self.is_workshop() || self.is_star() {
            Rules {
                danger: 0.,
                ninjas: false,
                worms: false,
                birds: false,
                giant: false,
                ..self.rules
            }
        } else {
            self.rules
        }
    }

    /// Ночью здесь не ходит и не летает никто, кого стоит бояться (`WorldPack.calm_nights`).
    pub fn is_night_calm(&self) -> bool {
        let rules = self.rules();
        rules.danger <= 0. && !rules.ninjas && !rules.birds
    }

    /// Мир только что поднят: правила в нём такие.
    pub(super) fn set_rules(&mut self, rules: Rules) {
        self.rules = rules;
        self.clock.length = rules.day;
        self.traits.world_fall_damage = rules.fall;
        self.catalog.has_guests = self.has_guests();
    }

    /// Что в этом мире дают новичку.
    pub(super) fn host_kit(&self) -> HostKit {
        let kit = self.pack_file().and_then(|file| {
            let blocks = PackBlock::read_all(&file)?;
            HostKit::read(file.get("rules")?, Names(&blocks))
        });
        kit.unwrap_or_default()
    }

    /// Как зовут соседа, который держит этот мир. Сам он в Rust ещё не переехал: стоят его табличка и сундук.
    pub fn keeper(&self) -> Option<String> {
        keeper(&self.pack_file()?)
    }

    /// Что сказать у его таблички.
    pub(super) fn keeper_words(&self) -> String {
        match self.keeper() {
            Some(name) => format!("Тут живёт сосед {name}. Сейчас он в отъезде — загляни позже"),
            None => "Тут живёт сосед. Сейчас он в отъезде — загляни позже".into(),
        }
    }

    /// Припаркованный край должен быть с того же холста. Язык надписей не важен.
    pub(super) fn same_canvas(&self, data: &Variant) -> bool {
        matches!((profile(&self.rest), profile(data)), (Ok(a), Ok(b)) if a == b)
    }

    /// Текст встроенного холста в сохранении. Его же сверяем с Godot.
    pub fn flat_text(biome: Biome) -> String {
        let about = "Холст мастерской: ровная земля без холмов, пещер и руды.";
        let biome = biome.id();
        format!(
            r#"{AUTHOR}"Мастерская"{DESCRIPTION}"{about}"{TITLE}"Ровная площадка"{BIOME}{biome}{RULES}"#
        )
    }

    pub fn new_flat_workshop(seed: i64, biome: Biome, player: Player, number: usize) -> Self {
        let mut world = Self::start(World::flat(seed, biome), player);
        world
            .rest
            .set("world_pack", Variant::String(Self::flat_text(biome)));
        world.settle_beams();
        world.workshop(number)
    }
}
