//! Котолёт: склад у доски, груз на рейс, куда летим и сам корабль на площадке. Правила —
//! scripts/world/voyage.gd и `_check_ground` из scripts/entities/rocket.gd. Заправка и последняя
//! ночь — в [`siege`], отсчёт и перелёт — в [`flight`], вид в телескоп — в [`sights`].

mod cargo;
pub(super) mod flight;
mod hold;
pub(super) mod post;
mod shop;
pub(super) mod siege;
pub(super) mod sights;
mod universe;
mod visit;
pub(super) mod words;
mod worlds;

pub use flight::{Hitch, FLIGHT};
pub use post::{lot, Barter, Letter, Load, Pay, Trade, ASKS, GIVES};
pub use siege::{Siege, Watch};
pub use sights::{Guide, Offer as SightOffer, Sighting, Spot};
pub(super) use universe::PARKS;
pub use universe::{Common, FarFriend, Park, Traveler};
pub use worlds::{Arrival, Bulletin, Departure, Shut, Sister, WorldId};

use super::{cell, Building, GameWorld, Memo, STEP};
use crate::{
    afar::Name,
    body::{center, TILE},
    catalog::{Item, Machine as Kind, Tile},
    godot::Variant,
    inventory::{stow, Stack},
    legacy_save::LegacySave,
    math::Vec2,
    sound::Sound,
    state::State,
    terrain::{Biome, HEIGHT, WIDTH},
    worldgen::Cell,
};
use alloc::{format, string::String, vec::Vec};
use siege::SHIELD;

/// Склад — сундуки не дальше стольких клеток от доски.
pub const STORE: i32 = 8;
/// Следующий край открывают столько выполненных заданий деревни.
pub const TASKS: i64 = 5;
/// Ростом котолёт в столько клеток, и столько неба нужно ему над носом.
pub const TALL: i32 = 7;
pub(super) const SKY: i32 = 12;
/// Собирается он столько секунд, а площадку ему ищут не дальше стольких клеток от доски.
const BUILD: f64 = 4.0;
const NEAR: i32 = 18;
/// Сдать груз можно не дальше стольких пикселей от доски.
const REACH: f64 = 130.0;
/// Склад пересчитывают, рюкзак и землю под котолётом смотрят раз в столько секунд.
const COUNT: f64 = 0.25;
const LOOK: f64 = 0.5;
const GROUND: f64 = 0.5;

/// Куда летает котолёт: в край Мурры, в новый мир котёнка, к звезде, которой дали имя, или в соседний мир.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub enum Port {
    Land(Biome),
    Cradle,
    Star(Name),
    World(WorldId),
    /// Из мира на сервере — каждый к себе домой. Где этот дом, знает только его игра.
    Home,
}

impl From<Biome> for Port {
    fn from(land: Biome) -> Self {
        Self::Land(land)
    }
}

impl From<WorldId> for Port {
    fn from(id: WorldId) -> Self {
        Self::World(id)
    }
}

impl Port {
    /// Край Мурры. `None` — это новый мир, звезда, мир соседей или свой дом.
    pub fn land(self) -> Option<Biome> {
        match self {
            Self::Land(land) => Some(land),
            Self::Cradle | Self::Star(_) | Self::World(_) | Self::Home => None,
        }
    }

    /// Как место называет файл.
    pub fn id(self) -> String {
        match self {
            Self::Land(land) => land.id().into(),
            Self::Cradle => CRADLE.into(),
            Self::Star(name) => format!("{STAR}{}", name.number()),
            Self::World(id) => format!("{WORLD}{}", id.as_str()),
            Self::Home => HOME.into(),
        }
    }

    /// Место, которое лежит в этой записи. Звезду выдаёт её котёнок, а новый мир — его островки: землю они взяли у краёв.
    pub fn of(save: &LegacySave) -> Option<Self> {
        let game = save.data.get("game");
        if game.is_some_and(|game| game.get("cradle").is_some()) {
            return Some(Self::Cradle);
        }
        let pal = game.and_then(|game| game.get("pal"));
        let star = pal.and_then(|pal| Name::numbered(pal.int("name", -1)));
        let here = || land(save.data.text("biome", Biome::Meadow.id()));
        star.map(Self::Star).or_else(|| here().map(Self::Land))
    }

    pub(super) fn read(id: &str) -> Option<Self> {
        if let Some(number) = id.strip_prefix(STAR) {
            Name::numbered(number.parse().ok()?).map(Self::Star)
        } else if let Some(id) = id.strip_prefix(WORLD) {
            WorldId::named(id).map(Self::World)
        } else if id == CRADLE {
            Some(Self::Cradle)
        } else if id == HOME {
            Some(Self::Home)
        } else {
            land(id).map(Self::Land)
        }
    }
}

/// Так в файле зовутся новый мир и рейс домой.
const CRADLE: &str = "cradle";
const HOME: &str = "home";
/// С этого в файле начинается звезда, а с этого — соседний мир.
const STAR: &str = "star/";
const WORLD: &str = "@";

/// Строка списка груза.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub struct Line {
    pub item: Item,
    pub need: u32,
    /// Сколько уже лежит на складе.
    pub have: u32,
}

impl Line {
    pub(super) fn short(&self) -> u32 {
        self.need.saturating_sub(self.have)
    }
}

/// Что случилось со складом и котолётом.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub enum VoyageEvent {
    /// Груз собран: пора к доске. `true` — котолёт уже стоит, его только загрузить.
    Ready(bool),
    /// Котолёт встал на площадку.
    Built,
    /// Груз ушёл в трюм, летим туда.
    Loaded(Port),
    /// Заправка началась, и сразу наступила ночь.
    LastNight,
    /// К звезде провожают без ночи и без врагов.
    SendOff,
    /// То же в главе кампании.
    FirstNight,
    /// Заправка встала: враги сточили щит, а без `true` — у ядра погасли дуги.
    Paused(bool),
    Resumed,
    /// Пришла следующая волна врагов.
    Raid {
        last: bool,
    },
    /// Бак полон.
    Full,
    /// Красную кнопку нажали: до старта туда десять секунд.
    Count(Port),
    /// Отсчёт остановили кнопкой.
    Stopped,
    /// Отсчёт прервался: котик выскочил из кабины.
    Bailed,
    /// Котолёт сел.
    Landed,
    /// Мир соседей уснул или заполнился, и котолёт вернулся с полпути.
    Turned(Port, Shut),
    /// В этом краю своя одёжка.
    Dressed,
    /// Здесь ждёт письмо Первой семёрки, считая от Снега.
    Letter(u8),
}

/// Что ответила доска. Словами это скажет [`Answer::words`].
#[derive(Clone, Debug, Eq, PartialEq)]
pub enum Answer {
    NoBoard,
    /// Рядом с доской нет сундуков.
    NoChests,
    /// Рядом с котиком нет своего сундука, из которого можно отправить груз.
    NoSource,
    Far,
    /// Сундуки склада полны, и ничего не легло.
    Crammed,
    /// В рюкзаке нет ничего из списка.
    Nothing,
    /// Сложили на склад. `full` — остальное не влезло.
    Stored {
        parts: Vec<(Item, u32)>,
        full: bool,
    },
    /// Котолёт уже загружен.
    Packed,
    /// Лететь пока некуда.
    NoRoute,
    /// Отсчёт уже идёт, и курс не сменить.
    Counting,
    /// Груза не хватает.
    Short,
    /// Рядом с доской нет ровного места под небом.
    NoPad,
    /// Туда пока нельзя.
    Shut(Port),
    Course(Port),
    /// Посылка сегодня уже была.
    Spent,
    /// Не хватает рыбок.
    Poor {
        price: u32,
        have: i64,
    },
    /// Груз успели донести, и посылка не понадобилась.
    Unsold,
    /// Пришла посылка. `spilled` — на склад влезло не всё.
    Parcel {
        item: Item,
        count: u32,
        spilled: bool,
    },
}

/// Котолёт на площадке.
#[derive(Clone, Debug, PartialEq, State)]
pub struct Rocket {
    /// Клетка над серединой площадки, на ней стоит низ корпуса.
    pub cell: Cell,
    /// Доля сборки: ступени встают снизу вверх.
    pub build: f64,
    /// Доля бака и щит.
    pub fuel: f64,
    pub hp: f64,
    /// Груз в трюме — для этого места.
    pub hold: Option<Port>,
    /// Через сколько секунд снова посмотреть, есть ли под ним земля.
    wait: f64,
}

impl Rocket {
    fn at(cell: Cell, build: f64) -> Self {
        Self {
            cell,
            build,
            fuel: 0.0,
            hp: SHIELD,
            hold: None,
            wait: 0.0,
        }
    }

    /// Середина проёма дверцы, пиксели мира.
    pub(super) fn hatch(&self) -> Vec2 {
        center((self.cell.x, self.cell.y)).offset(0.0, -TILE * 0.5)
    }

    /// Где встаёт тот, кто вышел.
    pub(super) fn porch(&self) -> Vec2 {
        self.hatch().offset(0.0, 4.0)
    }
}

/// Перелёты этой игры и склад этого мира.
#[derive(Clone, Debug, State)]
pub struct Voyage {
    /// Где котики уже были: туда маршрут открыт.
    pub visited: Vec<Biome>,
    pub flights: i64,
    /// В какой день пришла посылка за рыбок: больше одной в день не присылают.
    pub bought: Option<i64>,
    /// Куда выбрали лететь сами. Без этого летят в следующий край по цепочке.
    pub(super) target: Option<Port>,
    /// Доска, которая считает склад. Остальные — запасные.
    pub board: Option<Cell>,
    pub cargo: Vec<Line>,
    /// На складе лежит всё из списка.
    pub ready: bool,
    pub rocket: Option<Rocket>,
    pub siege: Siege,
    /// Сколько секунд до старта и сколько котолёт уже летит.
    pub countdown: Option<f64>,
    pub flight: Option<f64>,
    /// Мир посреди этого полёта уже сменился.
    swapped: bool,
    /// В трюме обратный билет: рейс к соседям оплатили туда и обратно. Нового «обратно» он не даёт.
    is_return: bool,
    /// В кабине гостинец соседу одного из «Наших миров», и у кого котик [гостит](visit) с прошлого рейса.
    has_treat: bool,
    guest_of: Option<WorldId>,
    /// На какой секунде отсчёт пищал в последний раз.
    beeped: i32,
    /// Сколько заданий выполнила деревня, когда склад считали в последний раз.
    pub(super) helped: i64,
    count: f64,
    look: f64,
    pub events: Vec<VoyageEvent>,
    /// Груз, который котики везут в соседние миры или оттуда.
    holds: hold::Holds,
}

/// Для какого списка и о каких вещах котику уже сказали, что их хватит.
#[derive(Clone, Debug, Default, State)]
pub(super) struct Covered {
    list: Vec<(Item, u32)>,
    told: Vec<Item>,
}

/// Следующий край по цепочке перелётов.
pub(super) fn next(land: Biome) -> Option<Biome> {
    Biome::ALL.get(place(land) + 1).copied()
}

fn place(land: Biome) -> usize {
    land as usize
}

fn land(name: &str) -> Option<Biome> {
    Biome::ALL.into_iter().find(|land| land.id() == name)
}

impl Voyage {
    /// Игра началась в этом краю.
    pub(super) fn new(here: Biome) -> Self {
        Self {
            visited: Vec::from([here]),
            flights: 0,
            bought: None,
            target: None,
            board: None,
            cargo: Vec::new(),
            ready: false,
            rocket: None,
            siege: Siege::default(),
            countdown: None,
            flight: None,
            swapped: false,
            is_return: false,
            has_treat: false,
            guest_of: None,
            beeped: 0,
            helped: 0,
            count: 0.0,
            look: 0.0,
            events: Vec::new(),
            holds: Default::default(),
        }
    }

    /// Из раздела `voyage`. В старых файлах его нет: тогда никто никуда не летал.
    pub(super) fn read(file: Option<&Variant>, here: Biome) -> Self {
        let Some(file) = file else {
            return Self::new(here);
        };
        let rocket = file.get("rocket_cell").and_then(cell).map(|cell| Rocket {
            fuel: file.float("fuel", 0.0),
            hp: file.float("rocket_hp", SHIELD),
            hold: Port::read(file.text("loaded_for", "")),
            ..Rocket::at(cell, file.float("rocket_build", 1.0))
        });
        let mut visited: Vec<Biome> = file
            .list("visited")
            .iter()
            .filter_map(|name| land(name.as_str()?))
            .collect();
        if !visited.contains(&here) {
            visited.push(here);
        }
        Self {
            visited,
            flights: file.int("flights", 0),
            bought: Some(file.int("bought_day", -1)).filter(|&day| day >= 0),
            target: Port::read(file.text("target", "")),
            is_return: file.flag("free_leg", false),
            has_treat: file.flag("treat", false),
            guest_of: WorldId::named(file.text("guest_of", "")),
            holds: hold::Holds::read(file.list("holds")),
            rocket,
            ..Self::new(here)
        }
    }

    pub(super) fn save(&self, file: &mut Variant, here: Biome, home: i64) {
        const NOWHERE: Cell = Cell { x: -1, y: -1 };
        let name =
            |port: Option<Port>| Variant::from(port.map(Port::id).unwrap_or_default().as_str());
        let visited = self.visited.iter().map(|land| Variant::from(land.id()));
        let rocket = self.rocket.as_ref();
        file.set("biome", here.id());
        file.set("visited", visited.collect::<Variant>());
        file.set("home_seed", home);
        file.set("flights", self.flights);
        file.set("intro_done", file.flag("intro_done", false));
        file.set("target", name(self.target));
        file.set("rocket_cell", rocket.map_or(NOWHERE, |rocket| rocket.cell));
        file.set("rocket_build", rocket.map_or(0.0, |rocket| rocket.build));
        file.set("fuel", rocket.map_or(0.0, |rocket| rocket.fuel));
        file.set("rocket_hp", rocket.map_or(SHIELD, |rocket| rocket.hp));
        file.set("loaded_for", name(rocket.and_then(|rocket| rocket.hold)));
        if let Some(day) = self.bought {
            file.set("bought_day", day);
        }
        file.set_or_drop("free_leg", self.is_return.then_some(true));
        file.set_or_drop("treat", self.has_treat.then_some(true));
        let guest_of = self.guest_of.as_ref().map(WorldId::as_str);
        file.set_or_drop("guest_of", guest_of);
        file.set_or_drop("holds", self.holds.save());
    }

    /// Доля бака.
    pub(super) fn fuel(&self) -> f64 {
        self.rocket.as_ref().map_or(0.0, |rocket| rocket.fuel)
    }

    /// Самый дальний край, где уже были.
    pub(super) fn frontier(&self) -> Biome {
        let far = self.visited.iter().copied().max_by_key(|&land| place(land));
        far.unwrap_or(Biome::Meadow)
    }
}

impl GameWorld {
    /// Шаг склада и котолёта: сразу после часов, как у `Game.voyage`.
    pub(super) fn tend_voyage(&mut self) {
        if let Some(rocket) = &mut self.voyage.rocket {
            if rocket.build < 1.0 {
                rocket.build = (rocket.build + STEP / BUILD).min(1.0);
            }
        }
        self.voyage.look -= STEP;
        if self.voyage.look <= 0.0 {
            self.voyage.look = LOOK;
            self.each_cat(Self::cheer_cargo);
        }
        self.voyage.count -= STEP;
        if self.voyage.count <= 0.0 {
            self.voyage.count = COUNT;
            self.count_cargo();
        }
        if self.voyage.flight.is_none() {
            self.tend_siege();
        }
        self.tend_flight();
    }

    /// Подкопали — котолёт съезжает вниз до земли, а не висит в воздухе.
    pub(super) fn drop_rocket(&mut self) {
        // Площадку порта вернёт сосед, а съехавший котолёт он обратно не поднимет.
        let grounded = self.voyage.flight.is_none() && !self.is_docked();
        let Some(rocket) = self.voyage.rocket.as_mut().filter(|_| grounded) else {
            return;
        };
        rocket.wait -= STEP;
        if rocket.wait > 0.0 {
            return;
        }
        rocket.wait = GROUND;
        let Cell { x, y } = rocket.cell;
        let under = y + 1;
        let stands = |x: i32| self.catalog.tile(Tile(self.cells.tile(x, under))).solid;
        if under < HEIGHT as i32 - 1 && !(x - 1..=x + 1).any(stands) {
            rocket.cell.y += 1;
            self.drop_cabin();
        }
    }

    // ------------------------------------------------------------------ СКЛАД

    /// Сундуки склада.
    pub fn store_chests(&self) -> Vec<usize> {
        let Some(board) = self.voyage.board else {
            return Vec::new();
        };
        // Запас соседа в груз не идёт, даже если его сундук стоит у самой доски.
        let his = self.keeper_store();
        let near = |building: &Building| {
            let (dx, dy) = (building.cell.x - board.x, building.cell.y - board.y);
            building.chest.is_some() && dx.abs() <= STORE && dy.abs() <= STORE
        };
        let all = self.buildings.iter().enumerate();
        all.filter(|&(i, building)| near(building) && his != Some(i))
            .map(|(i, _)| i)
            .collect()
    }

    /// Куда класть груз: в обычные сундуки, а с замочком — только если других нет.
    fn cargo_chests(&self) -> Vec<usize> {
        let mut chests = self.store_chests();
        chests.retain(|&i| self.buildings[i].kind == Kind::Chest);
        let locked = |i: &usize| {
            let chest = self.buildings[*i].chest.as_ref();
            chest.is_some_and(|chest| chest.locked)
        };
        if chests.iter().any(|i| !locked(i)) {
            chests.retain(|i| !locked(i));
        }
        chests
    }

    /// На площадке порта котолёт стоит всегда: в новом мире, после гибели прежнего, и когда порт дописали в файл мира
    /// позже (`Voyage.ensure_port`). Когда есть куда летать, туда же возвращается и тот, что стоял в стороне.
    fn keep_port(&mut self) {
        let voyage = &self.voyage;
        let is_busy = voyage.flight.is_some() || voyage.countdown.is_some();
        if is_busy || voyage.rocket.is_some() && !self.flies_out() {
            return;
        }
        let Some(port) = self.port() else { return };
        match &mut self.voyage.rocket {
            Some(rocket) if rocket.cell == port => {}
            Some(rocket) => (rocket.cell, rocket.build) = (port, 1.0),
            None => self.park_rocket(port, None),
        }
    }

    /// Пересчитать склад: доска, список и сколько лежит.
    pub fn count_cargo(&mut self) {
        self.keep_port();
        let boards = self.buildings.iter();
        let boards = boards.filter(|building| building.kind == Kind::Storage);
        let boards: Vec<Cell> = boards.map(|building| building.cell).collect();
        // Билет кладут в сундук порта, а не на склад игроков.
        let harbour = self.port_board().filter(|_| self.is_port());
        let known = self.voyage.board.filter(|board| boards.contains(board));
        let first = || boards.iter().min_by_key(|cell| (cell.y, cell.x)).copied();
        self.voyage.board = harbour.or(known).or_else(first);
        self.voyage.helped = self.favors.iter().map(|favor| favor.level).sum();
        if let Some(target) = self.voyage.target {
            if !self.can_fly(target) {
                self.voyage.target = None;
            }
        }
        let list = self.course().map_or_else(Vec::new, |to| self.cargo_for(to));
        let store = self.store_chests();
        let chests = store
            .iter()
            .filter_map(|&i| self.buildings[i].chest.as_ref());
        let slots: Vec<Stack> = chests.flat_map(|chest| chest.slots).collect();
        let have = |item| {
            let same = slots.iter().filter(|slot| slot.item == item);
            same.map(|slot| slot.count).sum()
        };
        let lines = list.into_iter().map(|(item, need)| Line {
            item,
            need,
            have: have(item),
        });
        let cargo: Vec<Line> = lines.collect();
        let whole = cargo.iter().all(|line| line.short() == 0);
        let ready = self.voyage.board.is_some() && !cargo.is_empty() && whole;
        self.voyage.cargo = cargo;
        if ready && !self.voyage.ready && !self.is_loaded() {
            let stands = self.voyage.rocket.is_some();
            self.voyage.events.push(VoyageEvent::Ready(stands));
        }
        self.voyage.ready = ready;
    }

    /// Какая доля груза собрана, считая штуками.
    pub fn cargo_share(&self) -> f64 {
        let lines = self.voyage.cargo.iter();
        let (have, need) = lines.fold((0, 0), |(have, need), line| {
            (have + line.have.min(line.need), need + line.need)
        });
        if need == 0 {
            0.0
        } else {
            f64::from(have) / f64::from(need)
        }
    }

    /// Собрали строку списка — сказать сразу, где бы котик ни был. О том, что уже было, когда он
    /// вошёл в мир, молчим.
    fn cheer_cargo(&mut self) {
        let idle = self.voyage.board.is_none() || self.voyage.cargo.is_empty();
        if idle || self.is_workshop() || self.is_loaded() {
            return;
        }
        let list = self.voyage.cargo.iter().map(|line| (line.item, line.need));
        let list: Vec<_> = list.collect();
        let fresh = list != self.covered.list;
        if fresh {
            self.covered.list = list;
            self.covered.told.clear();
        }
        let covered = |line: &&Line| line.have + self.bag.count_of(line.item) >= line.need;
        let lines: Vec<Line> = self.voyage.cargo.iter().filter(covered).copied().collect();
        for line in &lines {
            if self.covered.told.contains(&line.item) {
                continue;
            }
            self.covered.told.push(line.item);
            if fresh || line.short() == 0 {
                continue;
            }
            let (name, done) = (self.catalog.item_name(line.item), lines.len());
            let words = format!(
                "{name} — на груз хватит! Собрано {done} из {}",
                self.voyage.cargo.len()
            );
            self.said.push(words);
            self.hear(Sound::Pickup, -10.0, 1.3);
        }
    }

    /// Склад стоит и ещё ждёт груз.
    fn wants_cargo(&self) -> bool {
        self.voyage.board.is_some() && !self.voyage.ready && !self.is_loaded()
    }

    /// Уедет ли груз на склад прямо из этого сундука: он свой, без замочка и стоит не на складе.
    /// Ничейный — не в счёт, его запас общий.
    pub(super) fn sends_cargo(&self, i: usize) -> bool {
        let Building {
            kind,
            cell,
            ref chest,
            ..
        } = self.buildings[i];
        let own = chest.as_ref();
        let own = own.is_some_and(|chest| chest.owner == Some(self.uid) && !chest.locked);
        let far = |board: Cell| (cell.x - board.x).abs().max((cell.y - board.y).abs()) > STORE;
        kind == Kind::Chest
            && own
            && !self.is_workshop()
            && !self.is_treasure(cell)
            && self.voyage.board.is_some_and(far)
            && self.wants_cargo()
    }

    /// Свои сундуки рядом с котиком, из которых груз уедет на склад.
    fn cargo_sources(&self) -> Vec<usize> {
        let near = |i: &usize| {
            let Cell { x, y } = self.buildings[*i].cell;
            center((x, y)).distance_to(self.hero.position) <= REACH
        };
        let all = (0..self.buildings.len()).filter(near);
        all.filter(|&i| self.sends_cargo(i)).collect()
    }

    /// Что уехало бы на склад из рюкзака и этого сундука, сколько и закроется ли вся строка:
    /// такие идут первыми. Пусто — нечего.
    fn packed_cargo(&self, chest: Option<usize>) -> Vec<(Item, u32, bool)> {
        if !self.wants_cargo() || chest.is_some_and(|i| !self.sends_cargo(i)) {
            return Vec::new();
        }
        let slots = chest.and_then(|i| self.buildings[i].chest.as_ref());
        let slots = slots.map_or(&[][..], |chest| &chest.slots);
        let lines = self.voyage.cargo.iter().map(|line| {
            let same = slots.iter().filter(|slot| slot.item == line.item);
            let stored: u32 = same.map(|slot| slot.count).sum();
            let count = line.short().min(self.bag.count_of(line.item) + stored);
            (line.item, count, count == line.short())
        });
        let lines = lines.filter(|&(_, count, _)| count > 0);
        let (mut whole, part): (Vec<_>, Vec<_>) = lines.partition(|&(.., whole)| whole);
        whole.extend(part);
        whole
    }

    /// Закроет ли этот сундук вместе с рюкзаком хоть одну строку списка.
    pub fn closes_cargo(&self, chest: usize) -> bool {
        let packed = self.packed_cargo(Some(chest));
        packed.first().is_some_and(|&(.., whole)| whole)
    }

    /// «Сложить груз»: недостающее уходит из рюкзака в сундуки склада. С `sent` его отправляют из
    /// своего сундука, и берут из сундуков рядом тоже. `None` — складывать незачем.
    pub fn store_cargo(&mut self, sent: bool) -> Option<Answer> {
        if self.hero.is_dead() {
            return None;
        }
        self.count_cargo();
        let Some(board) = self.voyage.board else {
            return Some(Answer::NoBoard);
        };
        if !self.wants_cargo() {
            return None;
        }
        let sources = if sent {
            self.cargo_sources()
        } else {
            Vec::new()
        };
        let far = center((board.x, board.y)).distance_to(self.hero.position) > REACH;
        if sent && sources.is_empty() {
            return Some(Answer::NoSource);
        } else if !sent && far {
            return Some(Answer::Far);
        }
        let chests = self.cargo_chests();
        if chests.is_empty() {
            return Some(Answer::NoChests);
        }
        let (mut parts, mut full) = (Vec::new(), false);
        for line in self.voyage.cargo.clone() {
            let mut left = line.short();
            let mut moved = 0;
            for source in sources.iter().copied().map(Some).chain([None]) {
                let parcel = self.pack_off(source, line.item, left, &chests);
                moved += parcel;
                left -= parcel;
            }
            // Что-то осталось не потому, что кончилось, а потому, что некуда класть.
            full |= left > 0 && self.has_cargo(&sources, line.item);
            if moved > 0 {
                parts.push((line.item, moved));
            }
        }
        if parts.is_empty() {
            let answer = if full {
                Answer::Crammed
            } else {
                Answer::Nothing
            };
            return Some(answer);
        }
        self.hear(Sound::Place, -8.0, 1.1);
        self.count_cargo();
        for &(item, count) in &parts {
            self.jot(Memo::Stored(item, count));
        }
        Some(Answer::Stored { parts, full })
    }

    fn has_cargo(&self, sources: &[usize], item: Item) -> bool {
        let chests = sources
            .iter()
            .filter_map(|&i| self.buildings[i].chest.as_ref());
        let mut slots = chests.flat_map(|chest| &chest.slots);
        self.bag.count_of(item) > 0 || slots.any(|slot| slot.item == item)
    }

    /// Переложить столько штук из сундука, а без него — из рюкзака, по сундукам склада. Берут
    /// с последней ячейки, поэтому быстрый ряд пустеет последним. Возвращает, сколько легло.
    fn pack_off(&mut self, from: Option<usize>, item: Item, count: u32, chests: &[usize]) -> u32 {
        let mut left = count;
        let cells = match from {
            Some(_) => super::Chest::SIZE,
            None => self.bag.slots.len(),
        };
        for cell in (0..cells).rev() {
            let stack = *self.slot_of(from, cell);
            if left == 0 {
                break;
            } else if stack.item != item {
                continue;
            }
            let part = stack.count.min(left);
            let mut parcel = Stack::with_dna(item, part, stack.dna);
            for &chest in chests {
                parcel = stow(&self.catalog, self.buildings[chest].slots(), parcel);
            }
            let moved = part - parcel.count;
            left -= moved;
            self.slot_of(from, cell).take(moved);
            if moved < part {
                break;
            }
        }
        count - left
    }

    /// Ячейка сундука, а без него — рюкзака.
    fn slot_of(&mut self, chest: Option<usize>, cell: usize) -> &mut Stack {
        match chest {
            Some(i) => &mut self.buildings[i].slots()[cell],
            None => &mut self.bag.slots[cell],
        }
    }

    /// Груз на рейс, пока его не погрузили: сколько такой вещи придержано в каждом сундуке склада. Ни покупателю, ни
    /// другому краю двор его не отдаёт, продаёт только лишнее. В Godot отдавал: утром почта увозила камень и фонари,
    /// которые котик собрал для котолёта, и карточка звала собирать их заново.
    pub(super) fn held_cargo(&self, item: Item) -> Vec<(usize, u32)> {
        let line = self.voyage.cargo.iter().find(|line| line.item == item);
        let Some(line) = line.filter(|_| !self.bell_only && !self.is_loaded()) else {
            return Vec::new();
        };
        let mut left = line.need;
        let held = self.store_chests().into_iter().map(|n| {
            let held = left.min(self.buildings[n].count_of(item));
            left -= held;
            (n, held)
        });
        held.collect()
    }

    /// Груз уходит из сундуков склада по списку.
    fn take_cargo(&mut self) {
        let mut left = self.voyage.cargo.clone();
        for chest in self.store_chests() {
            for slot in self.buildings[chest].slots() {
                let line = left.iter_mut().find(|line| line.item == slot.item);
                if let Some(line) = line.filter(|_| !slot.is_empty()) {
                    line.need -= slot.take(line.need).count;
                }
            }
        }
    }

    // ------------------------------------------------------------------ КУДА ЛЕТИМ

    /// Мир на сервере никуда не улетает: на земле остаются другие котики и их дома. Соседних миров у него нет, поэтому
    /// котолёт облетает планету с теми, кто сел в кабину, и садится на ту же площадку.
    pub fn laps(&self) -> bool {
        self.is_alone() && !self.flies_out()
    }

    /// Этот край у сервера один: в другие отсюда не попасть. У вселенной они есть.
    pub fn is_alone(&self) -> bool {
        self.takes_riders() && !self.is_universe
    }

    /// Летит ли котик, чей ход. На сервере полёт видят только те, кто в кабине.
    pub fn is_in_flight(&self) -> bool {
        let rides = self.is_aboard(self.seated()) || self.flown.is_some();
        self.voyage.flight.is_some() && (!self.takes_riders() || rides)
    }

    /// Груз для рейса туда. Котёнку звезды и семёрке в новый мир везут гостинцы, и список у них один.
    fn cargo_for(&self, to: Port) -> Vec<(Item, u32)> {
        let here = self.fruits();
        match to {
            Port::Land(to) => cargo::list(to, self.voyage.visited.contains(&to), here),
            Port::Cradle | Port::Star(_) => cargo::treats(to, here),
            Port::World(_) if self.visits_worlds() => visit::treat(here),
            Port::World(to) => self.ticket(to),
            Port::Home => Vec::new(),
        }
    }

    /// Открыт ли маршрут туда. В край, где уже были, — всегда, а дальше по цепочке пускают задания
    /// деревни. Первый перелёт открыт сразу. К звёздам и в новый мир летают из Мурграда, а оттуда — только домой. А где
    /// есть соседние миры, летают туда и каждый к себе домой. Из дома в [эти миры](visit) тоже летают, в гости.
    pub fn can_fly(&self, to: impl Into<Port>) -> bool {
        let to = match to.into() {
            Port::World(id) => {
                let has_way = self.flies_out() || self.visits_worlds();
                return has_way && self.sister(id).is_some();
            }
            Port::Home => return self.flies_out(),
            _ if self.flies_out() => return false,
            to if self.is_beyond() => return to == Port::Land(Biome::Meadow),
            Port::Cradle => return self.knows_cradle(),
            Port::Star(name) => return self.knows_way(name),
            Port::Land(to) => to,
        };
        if self.laps() {
            return to == self.land.biome;
        }
        let voyage = &self.voyage;
        let known = voyage.visited.contains(&to);
        let opened = || place(to) <= 1 || voyage.helped >= TASKS;
        to != self.land.biome && (known || self.further() == Some(to) && opened())
    }

    /// Край, дорога в который откроется следующей: первый по порядку, где ещё не были. Игру начали не в Мурграде —
    /// значит, туда и летят, там живёт история. В Godot это край за самым дальним из посещённых, и из мира, который
    /// начали в последнем, лететь некуда.
    pub(super) fn further(&self) -> Option<Biome> {
        let voyage = &self.voyage;
        if self.bell_only {
            return next(voyage.frontier());
        }
        let mut lands = Biome::ALL.into_iter();
        lands.find(|land| !voyage.visited.contains(land))
    }

    /// Игру начали в другом краю, и в Мурграде котик ещё не был.
    pub(super) fn longs_home(&self) -> bool {
        !self.bell_only && !self.voyage.visited.contains(&Biome::Meadow)
    }

    /// Куда сейчас собирают груз. `None` — лететь некуда. В главе кампании один рейс — в Снег.
    pub fn course(&self) -> Option<Port> {
        if self.is_story() {
            let snow = Port::Land(Biome::Snow);
            return Some(snow).filter(|_| self.land.biome == Biome::Meadow);
        } else if self.laps() {
            return Some(self.land.biome.into());
        }
        let open = |port: &Port| self.can_fly(*port);
        let voyage = &self.voyage;
        let own = voyage.target.filter(open);
        if self.flies_out() {
            return own.or_else(|| self.sisters.first().map(|sister| sister.id.into()));
        }
        let further = || self.further().map(Port::Land).filter(open);
        own.or_else(further)
            .or_else(|| self.round().map(Port::Land).find(open))
    }

    /// Края по кругу, начиная со следующего. Котик уже везде побывал — котолёт зовут вокруг планеты ещё раз. В Godot он
    /// тогда сновал между Мурградом и Снегом.
    fn round(&self) -> impl Iterator<Item = Biome> {
        let first = if self.bell_only {
            0
        } else {
            place(self.land.biome) + 1
        };
        let lands = Biome::ALL.into_iter().cycle();
        lands.skip(first).take(Biome::ALL.len())
    }

    /// Край, куда сейчас собирают груз. `None` — летят не в край.
    pub fn destination(&self) -> Option<Biome> {
        self.course()?.land()
    }

    /// Соседнее открытое место по кругу: `step` 1 — следующее, −1 — предыдущее. За краями идут новый мир, звёзды и «Наши миры»,
    /// а у сервера с соседями — только миры и дорога домой.
    pub fn turn_course(&self, step: i32) -> Option<Port> {
        let lands = Biome::ALL.into_iter().map(Port::Land);
        let worlds = self.sisters.iter().map(|sister| sister.id.into());
        let stars = self.star_names().map(Port::Star);
        let ports = lands.chain([Port::Cradle]).chain(stars).chain(worlds);
        let ports = ports.chain([Port::Home]);
        let open: Vec<Port> = ports.filter(|&port| self.can_fly(port)).collect();
        let now = open.iter().position(|&port| Some(port) == self.course());
        let now = now.map_or(-1, |i| i as i32);
        let next = (now + step).checked_rem_euclid(open.len() as i32)?;
        Some(open[next as usize])
    }

    /// Выбрать, куда летим.
    pub fn set_course(&mut self, to: impl Into<Port>) -> Answer {
        let to = to.into();
        if !self.can_fly(to) {
            return Answer::Shut(to);
        } else if self.voyage.countdown.is_some() || self.voyage.flight.is_some() {
            return Answer::Counting;
        }
        self.voyage.target = Some(to);
        self.count_cargo();
        Answer::Course(to)
    }

    // ------------------------------------------------------------------ КОТОЛЁТ

    /// Поставить готовый котолёт на эту площадку. `hold` — для какого места в нём груз.
    pub(super) fn park_rocket(&mut self, cell: Cell, hold: Option<Port>) {
        self.voyage.rocket = Some(Rocket {
            hold,
            ..Rocket::at(cell, 1.0)
        });
    }

    /// Котолёт стоит, и в трюме груз для выбранного края. Где рейсы даром, грузить нечего, и домой — тоже. А гостинец едет в
    /// кабине: груз для края ждёт в трюме дальше.
    pub fn is_loaded(&self) -> bool {
        let rocket = self.voyage.rocket.as_ref();
        if self.is_calling() {
            return rocket.is_some() && self.voyage.has_treat;
        }
        let (hold, to) = (rocket.and_then(|rocket| rocket.hold), self.course());
        hold.is_some() && hold == to || to == Some(Port::Home) || self.is_ticket_free()
    }

    /// «Построить котолёт», а если он уже стоит — загрузить. `None` — вышло.
    pub fn build_rocket(&mut self) -> Option<Answer> {
        self.count_cargo();
        if self.is_loaded() {
            return Some(Answer::Packed);
        }
        let Some(board) = self.voyage.board else {
            return Some(Answer::NoBoard);
        };
        let Some(to) = self.course() else {
            return Some(Answer::NoRoute);
        };
        if !self.voyage.ready {
            return Some(Answer::Short);
        }
        if self.voyage.rocket.is_none() {
            let Some(pad) = self.find_pad(board) else {
                return Some(Answer::NoPad);
            };
            self.voyage.rocket = Some(Rocket::at(pad, 0.0));
            self.voyage.events.push(VoyageEvent::Built);
            self.hear(Sound::Power, -4.0, 0.9);
        } else {
            self.voyage.events.push(VoyageEvent::Loaded(to));
            self.hear(Sound::Power, -6.0, 1.1);
        }
        self.take_cargo();
        if self.is_calling() {
            self.voyage.has_treat = true;
        } else if let Some(rocket) = &mut self.voyage.rocket {
            rocket.hold = Some(to);
        }
        (self.voyage.ready, self.voyage.is_return) = (false, false);
        self.count_cargo();
        None
    }

    /// Ровная площадка рядом: три клетки земли и небо над ними.
    pub(super) fn find_pad(&self, from: Cell) -> Option<Cell> {
        let around = (2..=NEAR).flat_map(|r| [from.x + r, from.x - r]);
        around.into_iter().find_map(|x| self.pad_at(x, from.y))
    }

    fn pad_at(&self, x: i32, near: i32) -> Option<Cell> {
        if !(3..=WIDTH as i32 - 4).contains(&x) {
            return None;
        }
        let bottom = HEIGHT as i32;
        let tile = |x: i32, y: i32| Tile(self.cells.tile(x, y));
        let solid = |x: i32, y: i32| self.space().def(x, y).solid;
        let top = (near - 10).clamp(2, bottom - 3);
        let mut ground = top..(near + 12).min(bottom - 2);
        let ground = ground.find(|&y| solid(x, y) && !solid(x, y - 1))?;
        let fits = (x - 1..=x + 1).all(|x| {
            let above =
                (1..=TALL + SKY).map_while(|up| (up <= ground).then_some((up, ground - up)));
            let mut above = above;
            solid(x, ground)
                && above.all(|(up, y)| {
                    let tile = tile(x, y);
                    let clear = tile == Tile::AIR || up > TALL && is_sky(tile);
                    clear && self.building_at(Cell { x, y }).is_none()
                })
        });
        fits.then_some(Cell { x, y: ground - 1 })
    }
}

/// Сквозь это котолёт взлетает. Лагерь стоит под кроной Большого дерева, и без листвы тут неба
/// у лагеря не нашлось бы.
fn is_sky(tile: Tile) -> bool {
    matches!(
        tile,
        Tile::AIR | Tile::WATER | Tile::FOLIAGE | Tile::GARLAND
    )
}
