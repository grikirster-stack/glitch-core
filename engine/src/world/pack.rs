//! Файл мира в сохранении (scripts/world/world_pack.gd). Их два вида.
//!
//! Ровная площадка мастерской — один конкретный текст Creative.canvas_text. Файл хранит JSON.stringify с сортировкой
//! ключей. Могут отличаться три переводные строки и край, в котором начинали.
//!
//! Мир сервера (docs/world-packs.md) — край со своей землёй, правилами, небом, блоками и рецептами, а в файле ещё рассказ
//! о нём и жители ([`tale`]), постройки и сосед ([`super::keeper`]). С файлом сервер и поднимают ([`WorldFile`]): новый мир
//! строится по нему, а живому он заменяет прежнюю копию.
mod tale;

pub(super) use tale::Tale;

use super::{building, cell, Biome, Error, GameWorld, Player, Variant, World};
use crate::{
    catalog::{Item, Machine as Kind, Names, PackBlock, Recipe, Reveal},
    cells::Cells,
    clockwork::{cards::Card, Tape},
    hero::Traits,
    inventory::Stack,
    legacy_save::LegacySave,
    sky::Dome,
    state::State,
    terrain::{Relief, ORES},
    weather::Mode,
    worldgen::{
        town::{cut, stacks, Builds},
        Cell, Machine, PlantKind, Shape,
    },
};
use alloc::{boxed::Box, format, string::String, vec::Vec};

/// Имя соседа не длиннее (`Net.NICK_MAX`).
const NICK: usize = 16;
/// Метка в записи обычного края, куда прилетели из мира с файлом.
const BEYOND: &str = "beyond_pack";

/// Что за файл мира лежит в сохранении.
#[derive(Clone, Debug, PartialEq)]
pub(super) enum Pack {
    /// Ровная площадка и край, в котором её начинали.
    Canvas(Biome),
    /// Мир сервера.
    Town(Box<Town>),
}

/// Мир сервера: какая в нём земля, какие правила, что хозяин о нём рассказал и какие оставил перфокарты и рецепты.
#[derive(Clone, Debug, PartialEq)]
pub(super) struct Town {
    pub shape: Shape,
    rules: Rules,
    cards: Vec<Card>,
    recipes: Vec<Recipe>,
    tale: Tale,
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
    /// Во сколько раз всё тяжелее, выше прыжок, быстрее зреют плоды и копится усталость. Ноль — не устают вовсе.
    pub gravity: f64,
    pub jump: f64,
    pub regrow: f64,
    pub weariness: f64,
    /// Дарит ли рассвет подарки.
    pub gifts: bool,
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
            gravity: 1.,
            jump: 1.,
            regrow: 1.,
            weariness: 1.,
            gifts: true,
            ninjas: true,
            worms: true,
            birds: true,
            giant: true,
        }
    }
}

impl Rules {
    fn read(laws: &Variant) -> Self {
        let mobs = laws.get("mobs").unwrap_or(&Variant::Nil);
        let within = |key, least, most| laws.float(key, 1.).clamp(least, most);
        Self {
            day: within("day_length", 0.25, 4.),
            danger: if laws.flag("phantoms", true) {
                times(laws, "night_danger", 3.)
            } else {
                0.
            },
            fall: times(laws, "fall_damage", 3.),
            gravity: within("gravity", 0.3, 2.),
            jump: within("jump", 0.5, 2.),
            regrow: within("regrow", 0.25, 4.),
            weariness: times(laws, "fatigue", 3.),
            gifts: laws.flag("gifts", true),
            ninjas: mobs.flag("ninja", true),
            worms: mobs.flag("worm", true),
            birds: mobs.flag("birds", true),
            giant: mobs.flag("giant", true),
        }
    }

    /// Навыки и подарки котика вместе с правилами мира.
    pub(super) fn change(self, traits: Traits) -> Traits {
        Traits {
            world_fall_damage: self.fall,
            world_gravity: self.gravity,
            world_jump: self.jump,
            ..traits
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

/// Вещей в своём стартовом наборе и в добавке к нему — не больше.
const KIT: usize = 12;
const EXTRA: usize = 8;
/// И своих рецептов.
const RECIPES: usize = 16;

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

/// Рельеф из раздела `world`. Чего там нет, то как на лугу, какой бы ни был край.
fn relief(land: &Variant) -> Relief {
    let ores = land.get("ores").unwrap_or(&Variant::Nil);
    let whole = |key, usual, (least, most)| land.float(key, usual).clamp(least, most) as i32;
    Relief {
        height: whole("height", 44., (24., 90.)).into(),
        hills: times(land, "hills", 3.),
        caves: times(land, "caves", 2.),
        trees: times(land, "trees", 3.),
        lava: times(land, "lava", 2.),
        tunnels: whole("tunnels", 4., (0., 8.)),
        ores: ORES.map(|(key, _)| times(ores, key, 3.)),
    }
}

/// Край, который построил автор файла. Не назван — луг.
fn ground(file: &Variant) -> Biome {
    let land = file.get("world").unwrap_or(&Variant::Nil);
    let name = land.text("biome", "");
    let land = Biome::ALL.into_iter().find(|land| land.id() == name);
    land.unwrap_or(Biome::Meadow)
}

/// Рецепт хозяина мира: он открыт сразу. `None` — такой вещи нет.
fn recipe(saved: &Variant, names: Names) -> Option<Recipe> {
    let out = names.item(saved.text("out", ""))?;
    let mut parts: Vec<(Item, u16)> = Vec::new();
    for Stack { item, count, .. } in stacks(saved.list("in"), Recipe::MAX_INPUTS, names)? {
        match parts.iter_mut().find(|(known, _)| *known == item) {
            Some((_, total)) => *total += count as u16,
            None => parts.push((item, count as u16)),
        }
    }
    let amount = saved.int("count", 1).clamp(1, 99) as u16;
    (!parts.is_empty()).then(|| Recipe::new(out, amount, &parts, Reveal::Always))
}

impl Town {
    /// `None` — в файле ошибка или то, чего здесь ещё нет.
    fn read(file: &Variant) -> Option<Self> {
        let part = |key| file.get(key).unwrap_or(&Variant::Nil);
        let (land, laws) = (part("world"), part("rules"));
        (file.text("format", "") == "glitch-world/1").then_some(())?;
        let blocks = PackBlock::read_all(file)?;
        let names = Names(&blocks);
        HostKit::read(laws, names)?;
        let recipes = file.list("recipes").iter().take(RECIPES);
        let recipes = recipes.map(|saved| recipe(saved, names));
        let recipes = recipes.collect::<Option<Vec<Recipe>>>()?;
        let tale = Tale::read(file, names)?;
        let plants = land.get("plants").unwrap_or(&Variant::Nil);
        let kinds = plants.list("kinds").iter().filter_map(Variant::as_str);
        let wild: Vec<PlantKind> = kinds.filter_map(PlantKind::from_name).collect();
        // Где растут ёлки и грибы, своя сакура, яблоня или пальма меняет ещё и просьбы о плодах, а они здесь смотрят
        // только на край.
        let is_home = matches!(land.text("biome", "meadow"), "meadow" | "city");
        let fruit = [PlantKind::Sakura, PlantKind::Apple, PlantKind::Palm];
        if !is_home && wild.iter().any(|kind| fruit.contains(kind)) {
            return None;
        }
        let shape = Shape {
            relief: relief(land),
            lakes: times(land, "lakes", 3.),
            density: times(plants, "density", 3.),
            wild,
            weather: Mode::named(land.text("weather", "")),
            dome: Dome::read(land),
            builds: Builds::read(file, names)?,
            blocks,
        };
        // Карту хозяин подписывает своим именем, а где соседа нет — автор мира.
        let keeper = shape.builds.charter.as_ref();
        let keeper = keeper.map(|keeper| keeper.name.chars().take(NICK).collect());
        let author: String = keeper.unwrap_or_else(|| file.text("author", "").into());
        let cards = file.list("cards").iter().map(|card| {
            let tape = Tape::from_words(card.text("tape", ""))?;
            Card::new(&tape, &author)?.named(card.text("name", ""))
        });
        let cards = cards.collect::<Option<Vec<Card>>>()?;
        Some(Self {
            shape,
            rules: Rules::read(laws),
            cards,
            recipes,
            tale,
        })
    }
}

/// Файл мира, с которым поднимают сервер (`--world=`, docs/world-packs.md).
#[derive(Clone, Debug)]
pub struct WorldFile {
    text: String,
    /// Как мир назвал автор.
    pub title: String,
    /// Сид, который автор подобрал под свои постройки.
    pub seed: Option<i64>,
    biome: Biome,
    town: Town,
}

impl WorldFile {
    /// `None` — файл не читается или в нём есть то, чего здесь ещё нет.
    pub fn read(text: &str) -> Option<Self> {
        let file = Variant::from_json(text)?;
        let land = file.get("world").unwrap_or(&Variant::Nil);
        Some(Self {
            text: text.into(),
            title: cut(file.text("title", ""), 80),
            seed: Some(land.int("seed", -1)).filter(|&seed| seed >= 0),
            biome: ground(&file),
            town: Town::read(&file)?,
        })
    }

    /// Земля и постройки этого мира, ещё без вещей и жителей.
    pub fn land(&self, seed: i64) -> World {
        World::visit_town(self.town.shape.clone(), seed, self.biome)
    }

    /// Новый мир по этому файлу.
    pub fn found(&self, seed: i64, player: Player) -> GameWorld {
        let mut world = GameWorld::start(self.land(seed), player);
        world.rest.set("world_pack", self.text.as_str());
        world.adopt(&self.town, false);
        world.count_cargo();
        world.settle_beams();
        world
    }

    /// Дать файл миру из сохранения вместо прежней копии: сосед, постройки и правила станут новыми, а клетки, вещи и
    /// котики останутся. `Ok(false)` — копия та же. `Err` — почему нельзя (`WorldPack.upgrade_blocker`), и тогда мир идёт
    /// по своей копии.
    pub fn refresh(&self, save: &mut LegacySave) -> Result<bool, &'static str> {
        let own = save.data.text("world_pack", "");
        if own == self.text {
            return Ok(false);
        }
        let (biome, shape) = if own.is_empty() {
            // Мир строили без файла. Файлу без своего рельефа он подходит.
            (Biome::Meadow, Shape::default())
        } else {
            let own = Self::read(own).ok_or("копия файла мира в сохранении не читается")?;
            (own.biome, own.town.shape)
        };
        let fresh = &self.town.shape;
        if biome != self.biome || !shape.is_same_land(fresh) {
            return Err("край или рельеф другие (раздел world)");
        } else if shape.blocks != fresh.blocks {
            return Err("свои блоки другие (раздел blocks)");
        }
        save.data.set("world_pack", self.text.as_str());
        Ok(true)
    }
}

/// Соседа и порт дописали в файл мира, когда в нём уже жили: они встают сейчас, на обжитой земле. Ответ — записи их
/// построек.
pub(super) fn settle_late(
    land: &mut World,
    cells: &mut Cells,
    records: &[Variant],
) -> Vec<Variant> {
    let taken = records.iter().filter_map(|record| {
        let kind = Kind::from_key(record.text("kind", ""))?;
        let port = record.get("port").filter(|port| cell(port).is_some());
        let port = port.map(|port| ("port".into(), port.clone()));
        let machine = Machine::Drawn(kind, port.into_iter().collect());
        Some((cell(record.get("cell")?)?, machine))
    });
    let late = land.place_late(cells.tiles(), taken.collect());
    for (Cell { x, y }, tile) in late.cells {
        cells.set_tile(x, y, tile);
    }
    building::records(late.machines)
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

/// Файл мира рассказывает не об этом крае: из «Звёздного сада» котолёт возит в обычные края Мурры.
pub(super) fn is_beyond(data: &Variant) -> bool {
    data.flag(BEYOND, false)
}

impl World {
    /// Край мира сервера по его файлу. `None` — такого мира здесь ещё нет.
    pub fn of_pack(file: &str, seed: i64, biome: Biome) -> Option<Self> {
        let town = Town::read(&Variant::from_json(file)?)?;
        Some(Self::visit_town(town.shape, seed, biome))
    }
}

impl GameWorld {
    /// У мира свой файл (`WorldPack.active`): писем в нём нет.
    pub(super) fn has_pack(&self) -> bool {
        !self.rest.text("world_pack", "").is_empty()
    }

    /// И этот край построен по файлу: ни котят на крышах, ни событий края тут нет.
    pub(super) fn is_hosted(&self) -> bool {
        self.has_pack() && !is_beyond(&self.rest)
    }

    /// Ровная площадка, а не настоящий край.
    pub(super) fn is_flat(&self) -> bool {
        origin(self.rest.text("world_pack", "")).is_some()
    }

    fn pack_file(&self) -> Option<Variant> {
        Variant::from_json(self.rest.text("world_pack", ""))
    }

    /// Как этот мир на сервере зовётся в своём файле: по этому имени [паспорт](crate::passport) узнаёт, куда прилетел
    /// котик. У своих миров, у миров друзей и у сервера без файла его нет.
    pub fn pack_id(&self) -> Option<String> {
        let file = self.is_served().then(|| self.pack_file())??;
        let id = file.text("id", "");
        (!id.is_empty()).then(|| id.into())
    }

    /// Такой же мир, но с самого начала: то же название, номер и край, а у мира с файлом — тот же файл.
    pub fn again(&self, land: Biome, player: Player) -> Self {
        let mut world = match WorldFile::read(self.rest.text("world_pack", "")) {
            Some(file) => file.found(self.home, player),
            None => Self::new(self.home, land, player),
        };
        world.title.clone_from(&self.title);
        world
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

    /// Мир только что поднят: правила, рецепты, перфокарты и жители в нём такие. В обычном крае за его пределами от
    /// файла — только то, что котик везёт с собой: рецепты, карты и журнал.
    pub(super) fn adopt(&mut self, town: &Town, is_beyond: bool) {
        self.host_cards.clone_from(&town.cards);
        self.catalog.add_recipes(&town.recipes);
        if is_beyond {
            self.tale = town.tale.abroad();
            return;
        }
        self.set_rules(town.rules);
        self.tale.clone_from(&town.tale);
        self.dress_villagers();
    }

    /// Край, куда ещё не прилетали из мира с этим файлом. Файл — об одном крае, и остальные обычные: другая земля,
    /// погода, жители и правила. Свои блоки мира котик привозит в рюкзаке, поэтому каталог их знает везде.
    pub(super) fn discover_from(&self, town: &Town, biome: Biome, player: Player) -> Self {
        let seed = biome.seed(self.home);
        let is_beyond = !town.tale.is_about(biome);
        let mut land = if is_beyond {
            World::visit(self.home, seed, biome)
        } else {
            World::visit_town(town.shape.clone(), seed, biome)
        };
        land.blocks.clone_from(&town.shape.blocks);
        let mut next = Self::start(land, player);
        next.rest.set_or_drop(BEYOND, is_beyond.then_some(true));
        next.adopt(town, is_beyond);
        next
    }

    fn set_rules(&mut self, rules: Rules) {
        self.rules = rules;
        self.clock.length = rules.day;
        self.traits = rules.change(self.traits);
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
