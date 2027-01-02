//! Файл мира версии на Rust (ADR-037, «Что сохраняем при переходе»).
//!
//! Внутри то же дерево разделов, что пишет игра на Godot (`Save.gather`). Раздел, чья система ещё
//! не перенесена, проходит через файл нетронутым, а сверка сравнивает дерево с настоящей игрой.
//! Снаружи своя метка, версии формата и генератора и контрольная сумма.

use super::{
    fountain::Days, mates::Warden, potion, refit, rental::Rentals, work::Household, GameWorld,
    Gifts, Grave, Loot,
};
use crate::{
    clockwork::cards::Card,
    drops::Drop,
    godot::{zstd, Dictionary, Variant},
    hero::Hero,
    inventory::{Inventory, Stack},
    legacy_save::{Error, LegacySave, VERSION as TREE},
    math::Vec2,
    scheme::Scheme,
    terrain::{HEIGHT, WIDTH},
    worldgen::{self, Cell, Place},
};
use alloc::vec::Vec;

const MAGIC: &[u8] = b"MGRW";
/// Поднимаем, когда прежний файл уже не прочитать как есть.
const VERSION: u32 = 1;
/// Слои карты и разделы занимают около мегабайта.
const SIZE_MAX: u32 = 64 * 1024 * 1024;

/// Метка, пять чисел по четыре байта — версия формата, версия генератора, длина дерева и его
/// контрольная сумма, — дальше дерево, упакованное ZSTD.
pub fn encode(tree: &Variant) -> Vec<u8> {
    let raw = tree.encode();
    let mut file = MAGIC.to_vec();
    for number in [VERSION, worldgen::VERSION, raw.len() as u32, checksum(&raw)] {
        file.extend(number.to_le_bytes());
    }
    file.extend(zstd::compress(&raw));
    file
}

pub fn decode(file: &[u8]) -> Result<LegacySave, Error> {
    let body = file.strip_prefix(MAGIC).ok_or(Error::Foreign)?;
    let (header, packed) = body.split_first_chunk::<16>().ok_or(Error::Damaged)?;
    let (header, _) = header.as_chunks();
    let number = |i: usize| u32::from_le_bytes(header[i]);
    let [version, generator, size, sum] = [0, 1, 2, 3].map(number);
    if version > VERSION || generator > worldgen::VERSION {
        return Err(Error::Newer);
    } else if size > SIZE_MAX {
        return Err(Error::TooBig);
    }
    let raw = zstd::decompress(packed, size as usize).ok_or(Error::Damaged)?;
    match Variant::decode(&raw) {
        Some(data @ Variant::Dictionary(_)) if checksum(&raw) == sum => Ok(LegacySave { data }),
        _ => Err(Error::Damaged),
    }
}

/// Файл мира из любой версии: из этой или из игры на Godot.
pub fn read(file: &[u8]) -> Result<LegacySave, Error> {
    match decode(file) {
        Err(Error::Foreign) => LegacySave::read(file),
        save => save,
    }
}

/// FNV-1a: меняется от любого испорченного байта.
fn checksum(data: &[u8]) -> u32 {
    data.iter().fold(0x811C_9DC5, |sum, &byte| {
        (sum ^ u32::from(byte)).wrapping_mul(0x0100_0193)
    })
}

/// Котик из полей мира или с места друга.
macro_rules! packed {
    ($cat:expr) => {
        Packed {
            hero: &$cat.hero,
            bag: &$cat.bag,
            gifts: &$cat.gifts,
            rentals: &$cat.rentals,
            life_day: $cat.doze.life_day,
            fountain_days: $cat.fountain_days,
            chopped: $cat.chopped,
        }
    };
}

impl GameWorld {
    /// Дерево разделов. Его читает [`GameWorld::open`].
    pub fn save(&self) -> Variant {
        let mut tree = self.rest.clone();
        tree.set("version", TREE);
        tree.set("seed", self.land.seed);
        tree.set("biome", self.land.biome.id());
        let title = self.title.as_str();
        tree.set_or_drop("title", Some(title).filter(|title| !title.is_empty()));
        let buildings = self.buildings.iter().zip(self.beams.placed());
        tree.set(
            "machines",
            list(buildings.map(|(building, placed)| {
                let mut file = building.save(placed, self.clock.day);
                file.set_or_drop("bird_splash", self.save_splash(building.cell));
                file
            })),
        );
        // Влившаяся в соседнюю кучку вещь ещё шаг числится в списке пустой.
        let items = self.drops.list.iter();
        let items = items.filter(|drop| !drop.stack.is_empty());
        let items = items.map(|drop| (drop, save_drop(drop)));
        let sacks = self.loot.iter().map(|loot| (&loot.drop, loot.save()));
        let items = items.chain(sacks).map(|(drop, mut file)| {
            file.set_or_drop("bird_splash", self.save_splash_on(drop.number()));
            file
        });
        // Мячик ложится вещью туда же, где скакал: подобрал — и бросай снова.
        let balls = self.balls.list.iter().map(|ball| {
            let mut drop = Drop::new(Stack::new(ball.item(), 1), ball.position);
            (drop.keeps, drop.delay) = (true, 0.0);
            let mut file = save_drop(&drop);
            file.set_or_drop("bird_splash", self.save_splash_on_ball(ball.number));
            file
        });
        let items = items.chain(balls);
        tree.set("items", list(items));
        let section = |key| self.rest.get(key).cloned().unwrap_or(Variant::Nil);
        tree.set("world", self.save_land(section("world")));
        let mut game = self.save_game(section("game"));
        let mut night = self.save_night(section("threat"));
        self.save_raid(&mut game, &mut night);
        tree.set("game", game);
        tree.set("player", self.save_hero(section("player")));
        tree.set_or_drop("players", self.save_players());
        tree.set("threat", night);
        let mut voyage = section("voyage");
        self.voyage.save(&mut voyage, self.land.biome, self.home);
        tree.set("voyage", voyage);
        tree.set("tech", self.diary.save());
        tree.set_or_drop("lapse", self.save_owners());
        if let Some(mission) = self.mission.as_ref().filter(|mission| mission.is_running()) {
            mission.save(&mut tree, self.clock.seconds, self.deaths);
        }
        tree
    }

    fn save_land(&self, mut file: Variant) -> Variant {
        let land = &self.land;
        let place = land
            .village
            .as_ref()
            .map_or(Place::Surface, |village| village.place);
        let city = land.city.as_ref().map_or(0, |_| refit::CITY_LAYOUT);
        let queue = self.cells.water_queue().iter().map(|&i| i as i32);
        let surface = land.surface.iter().map(|&row| row.into());
        // Срез неба: столбцы, где стена начинается ниже земли.
        let cut = self.walls.iter().zip(&land.surface).enumerate();
        let cut = cut.filter(|(_, (wall, surface))| wall > surface);
        let cut = cut.flat_map(|(x, (&wall, _))| [x as i32, wall.into()]);
        let chapters = land.chapters.iter();
        let chapters = chapters.map(|&(cell, chapter)| (cell.into(), chapter.into()));
        let chapters = chapters.collect();
        file.set("w", WIDTH as i64);
        file.set("h", HEIGHT as i64);
        file.set("village_mode", super::village_mode(place));
        file.set("village_way", refit::VILLAGE_WAY);
        file.set("ski_arches", refit::SKI_ARCHES);
        file.set("city", city);
        file.set("tiles", self.cells.tiles());
        file.set("fluid", self.cells.water());
        file.set("fluid_queue", queue.collect::<Vec<i32>>());
        file.set("fluid_timer", self.cells.water_timer());
        file.set("explored", &*self.explored);
        file.set("sheath", self.save_backs());
        file.set("surface", surface.collect::<Vec<i32>>());
        file.set("sky_cut", cut.collect::<Vec<i32>>());
        file.set("terminals", list(land.terminals.iter().map(|t| t.cell)));
        file.set(
            "terminal_chapters",
            Variant::Dictionary(Dictionary(chapters)),
        );
        file.set("vents", list(land.vents.iter().copied()));
        file.set("beacon_cell", land.camp);
        let mut cable = file.take("cable");
        self.cable.save(&mut cable);
        self.records.save(&mut cable, self.clock.seconds);
        file.set("cable", cable);
        if land.sky_cache.is_none() {
            // Обломок в небе исчез вместе с сундуком, рассказывать о нём нечего.
            file.set("sky", Variant::Dictionary(Dictionary::default()));
        }
        file.set("spawn_point", self.spawn);
        let grates = self.grates.iter();
        let grates = grates.map(|&(cell, hp)| (cell.into(), hp.into()));
        file.set(
            "vents_sealed",
            Variant::Dictionary(Dictionary(grates.collect())),
        );
        file.set("graves", list(self.graves.iter().map(Grave::save)));
        file.set("fountain_flowers", i64::from(self.fountain_flowers));
        self.ores.save(&mut file);
        file
    }

    /// Фон пишется только там, где он есть: x и y по два байта, код и пустой байт.
    fn save_backs(&self) -> Vec<u8> {
        let known = self.backs.iter().enumerate().filter(|(_, &code)| code != 0);
        let known = known.flat_map(|(i, &code)| {
            let [x0, x1] = ((i % WIDTH) as u16).to_le_bytes();
            let [y0, y1] = ((i / WIDTH) as u16).to_le_bytes();
            [x0, x1, y0, y1, code, 0]
        });
        known.collect()
    }

    fn save_game(&self, mut file: Variant) -> Variant {
        file.set("day_number", self.clock.day);
        file.set("time_of_day", self.clock.time);
        file.set("game_time", self.clock.seconds);
        file.set("creative", self.is_workshop());
        file.set("clock_mode", self.clock.pace.clock_mode());
        file.set("plants", list(self.plants.iter().map(|plant| plant.save())));
        file.set("flora", list(self.plants.iter().map(|plant| plant.fruit)));
        file.set("light_blooms", self.blooms);
        self.rainbow.save(&mut file);
        file.set("world_cards", list(self.cards.iter().map(Card::save)));
        file.set("world_schemes", list(self.schemes.iter().map(Scheme::save)));
        self.city.save(&mut file);
        file.set("chronicle", self.chronicle.save());
        file.set("brew_state", self.secret.bits());
        file.set("workers_waiting", self.crew.save());
        file.set("farm", Household::save_all(&self.farms));
        file.set_or_drop("fair_sites", self.save_lots());
        file.set_or_drop("neighbor_fair", self.fair.save());
        self.waters.save(&mut file);
        let favors = self.favors.iter();
        let favors = favors.map(|favor| Variant::from_iter([favor.level, favor.brought]));
        file.set("village", list(favors));
        file.set("lock_quest", self.lock_quest);
        file.set("signal_told", self.cheered);
        self.knock.save(&mut file);
        self.aerial.save(&mut file);
        self.lodge.save(&mut file);
        self.afar.save(&mut file);
        self.skybook.save(&mut file);
        self.save_pal(&mut file);
        self.save_cradle(&mut file);
        let song = &self.echo.song;
        file.set_or_drop("star_echo", song.save(self.singer.dream, self.blooms > 0));
        self.save_kitten_day(&mut file);
        file
    }

    /// Котик, чей это мир. На сервере — сторож, даже пока играют гости.
    fn save_hero(&self, file: Variant) -> Variant {
        if let Warden::Aside(warden) = &self.warden {
            return packed!(warden).save(file, warden.hero.position);
        }
        // Комната домика лежит поверх улицы: там, где в ней стоит котик, бывает и стена соседей.
        let porch = self.visited().and_then(|_| self.porch());
        let porch = porch.or_else(|| self.under_the_roof(&self.hero));
        let at = porch.unwrap_or(self.hero.position);
        packed!(self).save(file, at)
    }

    /// Запись друга на этом месте (`Save.hero_entry`). Из гостей и из котолёта он выходит к двери.
    pub(super) fn save_guest(&self, who: usize) -> Variant {
        let porch = self.visit_of(who).and_then(|visit| self.porch_of(visit));
        let porch = porch.or_else(|| self.under_the_roof(self.cat(who)));
        let at = porch.unwrap_or(self.cat(who).position);
        let (cat, look, entry, deaths) = if who == self.seated() {
            (packed!(self), self.statue_look, &self.entry, self.deaths)
        } else {
            let mate = &self.mates[who];
            (packed!(mate), mate.statue_look, &mate.entry, mate.deaths)
        };
        let mut entry = entry.clone();
        let state = cat.save(entry.take("state"), at);
        // Окно может быть открыто в момент автозаписи. Рука не входит в рюкзак: не терять её и не
        // перекладывать в живой игре, иначе мир разойдётся с клиентами.
        let hand = if who == self.seated() {
            self.hand
        } else {
            self.mates[who].hand
        };
        entry.set_or_drop("held_stack", (!hand.is_empty()).then(|| save_stack(&hand)));
        let mut stats = entry.take("stats");
        stats.set("deaths", deaths);
        entry.set("nick", self.nick_of(who));
        entry.set("look", look.unwrap_or(0));
        entry.set("state", state);
        entry.set("stats", stats);
        entry.set("dead", self.cat(who).is_dead());
        self.brought(who).save(&mut entry);
        self.mark_leaving(self.uid_of(who), &mut entry);
        entry
    }
}

/// Всё, что файл мира помнит о котике.
struct Packed<'a> {
    hero: &'a Hero,
    bag: &'a Inventory,
    gifts: &'a Gifts,
    rentals: &'a Rentals,
    life_day: i64,
    fountain_days: Days,
    chopped: i64,
}

impl Packed<'_> {
    /// `at` — где котик встанет, когда мир откроют.
    fn save(&self, mut file: Variant, at: Vec2) -> Variant {
        let Self {
            hero,
            bag,
            gifts,
            rentals,
            life_day,
            fountain_days,
            chopped,
        } = *self;
        file.set("pos", at);
        file.set("vel", hero.velocity);
        file.set("on_ground", hero.on_ground);
        file.set("facing", hero.facing);
        file.set("hp", hero.hp);
        file.set("invuln", hero.invuln);
        file.set("regen", hero.regen);
        file.set("slash_cd", hero.claws);
        file.set("emp_cd", hero.pulse);
        file.set("noise", hero.noise);
        file.set("fatigue", hero.fatigue);
        file.set("bird", hero.bird);
        file.set("feather_fall", hero.floats);
        file.set_or_drop(
            "quiet",
            Some(hero.quiet).filter(|&nights| nights > 0).map(i64::from),
        );
        potion::save(&hero.shape, &mut file);
        file.set("life_day", life_day);
        fountain_days.save(&mut file);
        gifts.save(&mut file);
        file.set("rent", rentals.save());
        file.set("inv", list(bag.slots.iter().map(save_stack)));
        file.set("selected", bag.selected as i64);
        file.set("seen", list(bag.seen.iter().map(|item| item.0)));
        file.set("chopped", chopped);
        // В вентиляции котик больше не прячется.
        file.set_or_drop("hiding", None::<bool>);
        file
    }
}

impl Loot {
    fn save(&self) -> Variant {
        let mut file = save_drop(&self.drop);
        file.set("bag", list(self.bag.iter().map(save_stack)));
        file.set_or_drop("bag_owner", self.bag_owner.filter(|&owner| owner != 0));
        file
    }
}

fn save_drop(drop: &Drop) -> Variant {
    let Stack {
        item, count, dna, ..
    } = drop.stack;
    let mut file = Variant::Nil;
    file.set("id", item.0);
    file.set("count", count);
    file.set("pos", drop.rest());
    file.set("vel", drop.velocity);
    file.set("grounded", drop.grounded);
    file.set("age", drop.age);
    file.set("despawn", !drop.keeps);
    file.set("pickup_delay", drop.delay);
    file.set("bag", Variant::Array(Vec::new()));
    file.set_or_drop("dna", Some(dna).filter(|&dna| dna != 0));
    file.set_or_drop("dropped", drop.thrown.then_some(true));
    file.set_or_drop("kept_for", Some(drop.kept_for).filter(|&uid| uid != 0));
    file
}

/// Ячейка: номер вещи, сколько и ДНК, если семечко его помнит.
pub(super) fn save_stack(stack: &Stack) -> Variant {
    let numbers = [stack.item.0.into(), stack.count.into(), stack.dna];
    let known = if stack.dna == 0 { 2 } else { 3 };
    list(numbers[..known].iter().copied())
}

fn list<T: Into<Variant>>(items: impl Iterator<Item = T>) -> Variant {
    items.collect()
}

impl From<Cell> for Variant {
    fn from(Cell { x, y }: Cell) -> Self {
        Self::Vector2i([x, y])
    }
}

impl From<Vec2> for Variant {
    fn from(Vec2 { x, y }: Vec2) -> Self {
        Self::Vector2([x, y])
    }
}
