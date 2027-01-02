//! Готовый мир: рельеф, руины, лагерь, деревня с городом, чудеса краёв и растения (ADR-037).
//! Порядок шагов и расход случайных чисел — как в World.generate.

mod camp;
mod city;
pub(crate) mod cradle;
mod hidden;
pub mod house;
mod lakes;
pub(crate) mod letters;
mod lianas;
mod nature;
mod plants;
mod road;
mod ruins;
mod ski;
mod sky;
mod spread;
pub(crate) mod star;
pub(crate) mod town;
mod vents;
mod village;
pub(crate) mod volcano;
mod way;
pub(crate) mod yard;

pub(crate) use city::HEADROOM;
pub use city::{Cable, City, Stroll};
pub use cradle::Isle;
pub use hidden::Place;
pub use lakes::Lake;
pub use nature::Murosaur;
pub use plants::{Plant, PlantKind};
pub(crate) use road::walled;
pub use ruins::Ruin;
pub use ski::Resort;
pub use sky::SkyCache;
pub use star::Den;
pub use village::{Lamp, Liana, Lot, Village};
pub(crate) use village::{LANTERN, STREET};
pub use volcano::Volcano;
pub use way::{Way, Well};

use crate::afar::{Name, Temper};
use crate::catalog::{Catalog, Machine as Kind, PackBlock};
use crate::cradle::Site;
use crate::godot::Variant;
use crate::inventory::Stack;
use crate::lore::Lore;
use crate::rng::Rng;
use crate::sky::Dome;
use crate::state::State;
use crate::terrain::{tile::*, Biome, Relief, Terrain, HEIGHT, WIDTH};
use crate::weather::Mode;
use alloc::{borrow::Cow, boxed::Box, string::String, sync::Arc, vec::Vec};

/// Версия генератора. Поднимаем, когда тот же сид начинает давать другой мир: файл мира помнит,
/// с каким генератором его строили.
pub const VERSION: u32 = 1;

const W: i32 = WIDTH as i32;
const H: i32 = HEIGHT as i32;
/// Столбец лагеря, середина карты.
pub(crate) const CAMP: i32 = W / 2;
/// Ряд уровня моря.
pub(crate) const SEA: i32 = 52;

#[derive(Clone, Copy, Debug, Eq, Ord, PartialEq, PartialOrd, State)]
pub struct Cell {
    pub x: i32,
    pub y: i32,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub struct Area {
    pub x: i32,
    pub y: i32,
    pub w: i32,
    pub h: i32,
}

impl Area {
    pub fn contains(&self, x: i32, y: i32) -> bool {
        (self.x..self.x + self.w).contains(&x) && (self.y..self.y + self.h).contains(&y)
    }

    pub fn intersects(&self, other: &Self) -> bool {
        self.x < other.x + other.w
            && other.x < self.x + self.w
            && self.y < other.y + other.h
            && other.y < self.y + self.h
    }
}

/// Постройки, которые ставит генератор.
#[derive(Clone, Debug, PartialEq, State)]
pub enum Machine {
    Chest {
        items: Vec<Stack>,
        /// Разобрать нельзя. Такие все, кроме сундука у Большого дерева.
        permanent: bool,
    },
    /// Опора канатки.
    Pylon,
    SkiRental,
    Scoreboard,
    Lever {
        on: bool,
    },
    /// Огонёк светит в сторону dir: 0 вправо, 2 влево.
    Ember {
        dir: u8,
        coal: u8,
    },
    /// Постройка из файла мира: её вид и поля записи.
    Drawn(Kind, Vec<(String, Variant)>),
}

/// Земля, озёра и растения мира. Мир сервера называет их сам, в разделе `world` файла мира (docs/world-packs.md), и чего
/// там нет, то как на лугу, а не как в его крае ([`Shape::default`]).
#[derive(Clone, Debug, PartialEq)]
pub(crate) struct Shape {
    pub relief: Relief,
    /// Во сколько раз больше озёр и диких растений.
    pub lakes: f64,
    pub density: f64,
    /// Что растёт само, повтор — «чаще». Пусто — растения края.
    pub wild: Vec<PlantKind>,
    /// `None` — погода края.
    pub weather: Option<Mode>,
    /// `None` — небо края.
    pub dome: Option<Dome>,
    pub blocks: Vec<PackBlock>,
    pub builds: town::Builds,
}

impl Shape {
    /// Та же ли это карта. Постройки не в счёт: в живом мире их ставит сосед, а не генератор. Блоки сверяют отдельно.
    pub(crate) fn is_same_land(&self, other: &Self) -> bool {
        let bare = |shape: &Self| Self {
            blocks: Vec::new(),
            builds: town::Builds::default(),
            ..shape.clone()
        };
        bare(self) == bare(other)
    }
}

impl Default for Shape {
    fn default() -> Self {
        Self::of(Biome::Meadow)
    }
}

impl Shape {
    fn of(biome: Biome) -> Self {
        Self {
            relief: biome.relief(),
            lakes: 1.,
            density: 1.,
            wild: Vec::new(),
            weather: None,
            dome: None,
            blocks: Vec::new(),
            builds: town::Builds::default(),
        }
    }
}

/// Для чего мир: от этого зависит, что в нём построено.
#[derive(Clone, Debug, PartialEq)]
pub(crate) enum Plan {
    /// Обычная игра.
    Full,
    /// Ровная площадка мастерской.
    Flat,
    /// Глава кампании: Большого дерева у лагеря нет, там встаёт её база.
    Story,
    /// Звезда с этим именем, а живёт на ней котёнок такого нрава.
    Star(Name, Temper),
    /// Новый мир котёнка: что стоит на его островках и как зовётся, а ещё — где висят те, на которых рисует он сам.
    Cradle(Vec<Site>, Vec<Cell>),
    /// Мир сервера со своим файлом: без двора у лагеря, курорта, вулкана и мурозавра.
    Town(Box<Shape>),
    /// Письмо Первой семёрки, в которое вошли: ровная сцена и пологий край вокруг.
    Letter,
}

/// Табличка: название видно издалека, подсказка приходит при первом подходе.
/// Тексты русские, они же ключи перевода.
#[derive(Clone, Debug, Eq, PartialEq, State)]
pub struct Sign {
    pub cell: Cell,
    pub title: String,
    pub notice: String,
}

/// Терминал открывает главу журнала: две в лагере, дальше по одной на руину.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub struct Terminal {
    pub cell: Cell,
    /// Нет её только у терминала, который поставили в редакторе карты.
    pub chapter: Option<u8>,
}

#[derive(State)]
pub struct World {
    pub seed: i64,
    pub biome: Biome,
    /// Идентификаторы IDs.T, индекс y * WIDTH + x.
    pub tiles: Box<[u8]>,
    pub surface: [u8; WIDTH],
    pub tree_spots: Vec<u16>,
    pub lore: Lore,
    pub ruins: Vec<Ruin>,
    /// Терминалы, которых ещё не читали.
    pub terminals: Vec<Terminal>,
    /// Где какая глава. Прочитанные терминалы отсюда не уходят.
    pub chapters: Vec<(Cell, u8)>,
    /// В порядке постройки, в клетке не больше одной.
    pub machines: Vec<(Cell, Machine)>,
    /// Канаты между опорами и опоры, у которых ждут гондолы.
    pub cables: Vec<(Cell, Cell)>,
    pub cabins: Vec<Cell>,
    pub vents: Vec<Cell>,
    /// Середина площадки лагеря, сюда игрок обычно ставит ядро.
    pub camp: Cell,
    /// Общая последовательность мира кончается на вентиляции. Дальше у каждого
    /// шага своя, от сида.
    pub rng_state: i64,
    /// Где спрятать деревню. Не нашлось там места — она встанет проще. `None` — мир без деревни:
    /// с ним сравнивают обычный, когда узнают её клетки.
    refuge: Option<Place>,
    /// Места нет, если деревне помешали все кандидаты.
    pub village: Option<Village>,
    pub city: Option<City>,
    pub houses: Vec<Lot>,
    pub lamps: Vec<Lamp>,
    /// Сначала дикие, за ними деревенские, последняя — у Большого дерева.
    pub lianas: Vec<Liana>,
    village_lianas: Vec<Liana>,
    pub way: Way,
    /// Фундаменты: эти клетки нельзя выкопать.
    pub protected: Vec<Area>,
    pub signs: Vec<Sign>,
    /// Номер таблички к вулкану, если для неё нашлось место на дороге.
    pub volcano_sign: Option<usize>,
    /// Последней идёт лужа двора, если он есть.
    pub lakes: Vec<Lake>,
    pub resort: Option<Resort>,
    /// Большое дерево встало над лагерем.
    pub has_yard: bool,
    /// Фон клеток (стенка домика, дупло), коды World.SHEATH_*.
    pub backs: Vec<(Cell, u8)>,
    pub murosaur: Option<Murosaur>,
    pub volcano: Option<Volcano>,
    /// Вершины с друзами, у них живут козы.
    pub peaks: Vec<Cell>,
    pub added_sand: Vec<Cell>,
    pub plants: Vec<Plant>,
    /// Что в этом мире растёт само, если это решил файл мира. Пусто — как всегда в этом крае.
    pub wild: Vec<PlantKind>,
    pub weather: Mode,
    /// Цвета неба, если их назвал файл мира.
    pub dome: Option<Dome>,
    /// Свои блоки этого мира. В игре они переезжают в его каталог.
    pub(crate) blocks: Vec<PackBlock>,
    /// Что построено по файлу мира и устав того, кто за этим смотрит.
    pub(crate) town: Option<Arc<town::Town>>,
    pub sky_cache: Option<SkyCache>,
    pub has_city_cable: bool,
    /// Где на звезде живёт тот, кто стучит. В краях Мурры его дома нет.
    pub den: Option<Den>,
    /// Парящие островки нового мира.
    pub isles: Vec<Isle>,
    /// Клетки двора, какими их поставил генератор: по ним видно, что построил котик. По сети их не посылают — гость посадит
    /// такую же землю сам.
    #[state(skip)]
    untouched: Box<[u8]>,
}

impl World {
    /// Каталог этого мира: его край и свои блоки.
    pub fn catalog(&self) -> Catalog {
        Catalog::with_pack(self.biome, &self.blocks, &[])
    }

    /// Мир, с которого началась игра. Он сам себе дом.
    pub fn generate(seed: i64, biome: Biome) -> Self {
        Self::visit(seed, seed, biome)
    }

    /// Ровная площадка мастерской. На этом холсте Мурград всегда на поверхности.
    pub fn flat(seed: i64, biome: Biome) -> Self {
        Self::planned(Plan::Flat, seed, seed, biome, Some(Place::Surface))
    }

    /// Край, в котором начинается глава кампании.
    pub fn story(seed: i64, biome: Biome) -> Self {
        Self::planned(
            Plan::Story,
            seed,
            seed,
            biome,
            Some(Self::refuge(seed, biome)),
        )
    }

    /// Край, куда прилетели из дома с этим сидом. От дома здесь только Первая семёрка.
    pub fn visit(home_seed: i64, seed: i64, biome: Biome) -> Self {
        Self::visit_at(home_seed, seed, biome, Self::refuge(seed, biome))
    }

    /// Где генератор прячет деревню в мире с этим сидом.
    pub(crate) fn refuge(seed: i64, biome: Biome) -> Place {
        hidden::place(seed, biome)
    }

    /// Мир сам себе дом, а деревня стоит, где велели.
    pub fn generate_at(seed: i64, biome: Biome, refuge: Place) -> Self {
        Self::visit_at(seed, seed, biome, refuge)
    }

    /// Мир из сохранения: где стоит деревня, помнит файл. По сиду это место решает генератор,
    /// а он от версии к версии меняется.
    pub fn visit_at(home_seed: i64, seed: i64, biome: Biome, refuge: Place) -> Self {
        Self::planned(Plan::Full, home_seed, seed, biome, Some(refuge))
    }

    /// Край мира со своим файлом: `shape` — раздел `world`. Деревня в таком мире никогда не прячется.
    pub(crate) fn visit_town(shape: Shape, seed: i64, biome: Biome) -> Self {
        let refuge = Some(Place::Surface);
        Self::planned(Plan::Town(shape.into()), seed, seed, biome, refuge)
    }

    pub(crate) fn planned(
        plan: Plan,
        home_seed: i64,
        seed: i64,
        biome: Biome,
        refuge: Option<Place>,
    ) -> Self {
        let shape = match &plan {
            Plan::Town(shape) => Shape::clone(shape),
            Plan::Cradle(..) => cradle::land(),
            Plan::Letter => letters::land(biome),
            _ => Shape::of(biome),
        };
        let is_flat = plan == Plan::Flat;
        let Terrain {
            seed,
            biome,
            tiles,
            surface,
            tree_spots,
            rng_state,
        } = if is_flat {
            Terrain::flat(seed, biome)
        } else {
            Terrain::shaped(seed, biome, shape.relief)
        };
        // Мурград — всегда дом, и каждый край мира сервера — тоже сам себе дом. Новый мир похож на луг, но семёрка там
        // та же, что дома.
        let is_home = match plan {
            Plan::Cradle(..) => false,
            Plan::Town(_) => true,
            _ => biome == Biome::Meadow,
        };
        let home_seed = if is_home { seed } else { home_seed };
        let mut world = Self {
            seed,
            biome,
            tiles,
            surface,
            tree_spots,
            lore: Lore::generate(home_seed, seed),
            ruins: Vec::new(),
            terminals: Vec::new(),
            chapters: Vec::new(),
            machines: Vec::new(),
            cables: Vec::new(),
            cabins: Vec::new(),
            vents: Vec::new(),
            camp: Cell { x: CAMP, y: 0 },
            rng_state: 0,
            refuge,
            village: None,
            city: None,
            houses: Vec::new(),
            lamps: Vec::new(),
            lianas: Vec::new(),
            village_lianas: Vec::new(),
            way: Way::default(),
            protected: Vec::new(),
            signs: Vec::new(),
            volcano_sign: None,
            lakes: Vec::new(),
            resort: None,
            has_yard: false,
            backs: Vec::new(),
            murosaur: None,
            volcano: None,
            peaks: Vec::new(),
            added_sand: Vec::new(),
            plants: Vec::new(),
            wild: shape.wild.clone(),
            weather: shape.weather.unwrap_or(Mode::of(biome, "")),
            dome: shape.dome,
            blocks: shape.blocks.clone(),
            town: None,
            sky_cache: None,
            has_city_cable: false,
            den: None,
            isles: Vec::new(),
            untouched: Box::default(),
        };
        match &plan {
            Plan::Star(name, temper) => {
                world.place_star(*name, *temper);
                return world;
            }
            Plan::Cradle(places, own) => {
                world.place_cradle(places, own);
                return world;
            }
            Plan::Letter => {
                world.place_letter();
                return world;
            }
            _ => {}
        }
        let mut rng = Rng::resume(rng_state);
        world.place_ruins(&mut rng);
        world.place_camp();
        let terminals = world.terminals.iter();
        let chapters = terminals.filter_map(|terminal| Some((terminal.cell, terminal.chapter?)));
        world.chapters = chapters.collect();
        world.place_vents(&mut rng);
        world.rng_state = rng.state();
        world.place_village();
        world.place_city();
        world.place_landscape(plan, shape.lakes);
        if is_flat {
            world.place_plants(0., 0.);
        } else {
            world.place_plants(shape.density, shape.relief.trees);
        }
        world.place_lianas();
        world.place_way_signs();
        world.place_volcano_sign();
        world.settle_vents();
        world.place_sky_cache();
        world.build_city_cable();
        world
    }

    /// Шаги 10a' — 10a''. Порядок важен: каждый обходит то, что уже стоит.
    fn place_landscape(&mut self, plan: Plan, lakes: f64) {
        // Ровная площадка — встроенный файл мира. У неё нет озёр и крупных
        // построек края, но снег замораживает воду, а в Аду остаётся обсидиан.
        if plan == Plan::Flat {
            if self.biome == Biome::Snow {
                self.freeze_water();
            }
            self.place_obsidian_flows();
            return;
        }
        self.place_lakes(lakes);
        if self.biome == Biome::Snow {
            self.freeze_water();
        }
        if let Plan::Town(shape) = &plan {
            self.spread_blocks();
            let town = self.place_town(shape.builds.clone());
            self.town = Some(Arc::new(town));
            self.place_way();
            return self.place_obsidian_flows();
        }
        if self.biome == Biome::Snow {
            self.place_resort();
        }
        if plan == Plan::Full {
            self.place_yard();
        }
        self.place_way();
        self.place_murosaur();
        self.place_volcano();
        self.place_obsidian_flows();
        self.place_peak_crystals();
        self.top_up_sand();
    }

    /// Земля только что построена и сейчас станет живым миром. Каким двор был до котика, она запомнит.
    pub(crate) fn remember_untouched(&mut self) {
        if self.has_yard {
            self.untouched = self.tiles.clone();
        }
    }

    /// Клетки, какими их поставил генератор. Не запомнили — строим землю ещё раз: это сотня миллисекунд, а на телефоне и
    /// больше. `home` — сид дома.
    pub(crate) fn untouched_tiles(&self, home: i64) -> Cow<'_, [u8]> {
        if !self.untouched.is_empty() {
            return Cow::Borrowed(&self.untouched);
        }
        let land = Self::planned(Plan::Full, home, self.seed, self.biome, self.refuge);
        Cow::Owned(land.tiles.into_vec())
    }

    pub fn is_protected(&self, x: i32, y: i32) -> bool {
        self.protected.iter().any(|area| area.contains(x, y))
    }

    fn protect(&mut self, x: i32, y: i32, w: i32, h: i32) {
        self.protected.push(Area { x, y, w, h });
    }

    /// За боковыми и нижним краями карты — коренная порода, выше неба пусто.
    pub fn tile(&self, x: i32, y: i32) -> u8 {
        if !(0..W).contains(&x) || y >= H {
            BEDROCK
        } else if y < 0 {
            AIR
        } else {
            self.tiles[index(x, y)]
        }
    }

    fn set(&mut self, x: i32, y: i32, id: u8) {
        if (0..W).contains(&x) && (0..H).contains(&y) {
            self.tiles[index(x, y)] = id;
        }
    }

    /// Ряд травы в столбце.
    fn top(&self, x: i32) -> i32 {
        i32::from(self.surface[x as usize])
    }

    pub fn machine(&self, cell: Cell) -> Option<&Machine> {
        let (_, machine) = self.machines.iter().find(|(at, _)| *at == cell)?;
        Some(machine)
    }

    /// Как MachineBase.place_machine: постройка встаёт только в пустую клетку.
    fn place_machine(&mut self, cell: Cell, machine: Machine) -> bool {
        let free = self.tile(cell.x, cell.y) == AIR && self.machine(cell).is_none();
        if free {
            self.machines.push((cell, machine));
        }
        free
    }
}

fn index(x: i32, y: i32) -> usize {
    (y * W + x) as usize
}

// clampi из Godot. При lo > hi побеждает нижняя граница, если число меньше неё.
fn clamp(n: i32, lo: i32, hi: i32) -> i32 {
    if n < lo {
        lo
    } else {
        n.min(hi)
    }
}
