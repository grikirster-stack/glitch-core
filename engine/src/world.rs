//! Мир целиком: клетки, постройки, растения, вещи на земле, герой и время в одном месте (ADR-037).
//!
//! [`GameWorld::open`] собирает его из файла, который записала последняя сборка на Godot, как
//! `Save.apply` и `World.load_state`. Генератор по сиду строит то, чего в файле нет: дома,
//! таблички, озёра, лианы. Поверх ложится всё записанное.

mod building;
mod clock;
mod plant;
mod power;

pub use building::{Building, Chest};
pub use clock::{Clock, Pace, STEP};
pub use plant::{Plant, GROWN, WILD};
pub use power::{Burner, Ember, Pharos, Sky, Work};

use crate::{
    beams::{Beams, Doors, WHITE},
    catalog::{
        balance::{BEAM_LIGHT, BEAM_LIGHT_RADIUS, BEAM_LIGHT_WHITE},
        Catalog, Item,
    },
    cells::{Cells, WATER_FULL},
    godot::Variant,
    inventory::{Inventory, Stack},
    legacy_save::{Error, LegacySave},
    light::{Light, LightId, Lights},
    terrain::{Biome, HEIGHT, WIDTH},
    worldgen::{Cell, Place, Terminal, World},
};
use alloc::{boxed::Box, collections::BTreeSet, string::String, vec, vec::Vec};

/// Кто-то стоит в проёме двери — пробуем закрыть её через столько секунд.
const DOOR_RETRY: f64 = 0.25;

/// Последние перестройки мира, которые игра доделывает в старых файлах: дорога в спрятанный
/// Мурград, проходы под курортом и кварталы города (`World.VILLAGE_WAY`, `SKI_ARCHES`,
/// `CITY_LAYOUT`).
const VILLAGE_WAY: i64 = 1;
const SKI_ARCHES: i64 = 1;
const CITY_LAYOUT: i64 = 3;

/// Вещь на земле. Положение и скорость — в пикселях мира.
#[derive(Clone, Debug, PartialEq)]
pub struct Loot {
    pub stack: Stack,
    pub position: [f32; 2],
    pub velocity: [f32; 2],
    /// Лежит, а не падает.
    pub grounded: bool,
    /// Сколько секунд лежит.
    pub age: f64,
    /// Рассыпается, когда выйдет срок. Мешок и добыча, которая ждёт хозяина, остаются.
    pub fades: bool,
    /// Столько секунд ещё не идёт в лапы.
    pub delay: f64,
    /// Мешок погибшего героя: что внутри и чей он.
    pub bag: Vec<Stack>,
    pub bag_owner: i64,
    /// Выброшена и ждёт, пока все отойдут.
    pub dropped: bool,
    /// Ждёт этого игрока. 0 — берёт любой.
    pub kept_for: i64,
}

impl Loot {
    fn read(saved: &Variant) -> Self {
        let number = |key| saved.int(key, 0);
        Self {
            stack: stack_of(number("id"), saved.int("count", 1), number("dna")),
            position: point(saved, "pos").unwrap_or_default(),
            velocity: point(saved, "vel").unwrap_or_default(),
            grounded: saved.flag("grounded", false),
            age: saved.float("age", 0.0),
            fades: saved.flag("despawn", true),
            delay: saved.float("pickup_delay", 0.0),
            bag: saved.list("bag").iter().map(stack).collect(),
            bag_owner: number("bag_owner"),
            dropped: saved.flag("dropped", false),
            kept_for: number("kept_for").max(0),
        }
    }
}

/// Герой: где стоит, как себя чувствует и что у него с собой.
#[derive(Clone, Debug, PartialEq)]
pub struct Hero {
    pub position: [f32; 2],
    pub velocity: [f32; 2],
    pub on_ground: bool,
    pub facing: i32,
    pub hp: f64,
    pub invuln: f64,
    pub regen: f64,
    pub inventory: Inventory,
}

impl Hero {
    fn read(saved: &Variant, hotbar: usize) -> Option<Self> {
        let position = point(saved, "pos")?;
        let mut inventory = Inventory::new(hotbar);
        for (slot, saved) in inventory.slots.iter_mut().zip(saved.list("inv")) {
            *slot = stack(saved);
        }
        let last = inventory.hotbar() as i64 - 1;
        inventory.selected = saved.int("selected", 0).clamp(0, last) as usize;
        let seen = saved.list("seen").iter().filter_map(Variant::as_int);
        inventory.seen = seen.map(item).collect();
        Some(Self {
            position,
            velocity: point(saved, "vel").unwrap_or_default(),
            on_ground: saved.flag("on_ground", false),
            facing: if saved.int("facing", 1) < 0 { -1 } else { 1 },
            hp: saved.float("hp", 100.0),
            invuln: saved.float("invuln", 0.0),
            regen: saved.float("regen", 0.0),
            inventory,
        })
    }

    /// Задевает ли тело квадрат со стороной `side`. `corner` — его левый верхний угол.
    fn touches(&self, corner: [f32; 2], side: f32) -> bool {
        let half = [6.0, 11.0];
        (0..2).all(|i| {
            let from = self.position[i] - half[i];
            from < corner[i] + side && corner[i] < from + 2.0 * half[i]
        })
    }
}

pub struct GameWorld {
    /// Название игры. Пусто — без названия.
    pub title: String,
    pub catalog: Catalog,
    /// Сид, край и всё, что генератор поставил раз и навсегда: дома, таблички, озёра, лианы.
    /// Высоты, лагерь, терминалы и вентиляция здесь уже из файла. Клетки, постройки и растения
    /// переехали в поля ниже.
    pub land: World,
    pub cells: Cells,
    /// Фон клеток: обшивка, доски, дупло. Коды — `World.SHEATH_*`.
    pub backs: Box<[u8]>,
    /// Верх задней стены по столбцам: рельеф или срез горы, если он глубже.
    pub walls: [u8; WIDTH],
    /// Единица — клетка разведана.
    pub explored: Box<[u8]>,
    /// В порядке стройки. Записи в `beams` идут под теми же номерами.
    pub buildings: Vec<Building>,
    pub beams: Beams,
    doors: Doors,
    /// Через сколько секунд снова закрыть дверь, в которой кто-то стоит.
    door_wait: f64,
    /// Свет клеток, вентиляции, терминалов, лучей, сигнальных ламп и маяков.
    pub lights: Lights,
    beam_lights: Vec<LightId>,
    pub plants: Vec<Plant>,
    pub loot: Vec<Loot>,
    pub hero: Option<Hero>,
    pub clock: Clock,
    /// Где герой встаёт после гибели, пиксели мира.
    pub spawn: [f32; 2],
    /// Файл без того, что переехало в поля выше. Отсюда возьмут своё деревня, хозяйство, угроза
    /// и другие системы, когда до них дойдёт перенос.
    pub rest: Variant,
}

impl GameWorld {
    /// Открыть мир. `hotbar` — сколько ячеек в быстром ряду на этом устройстве.
    pub fn open(save: LegacySave, hotbar: usize) -> Result<Self, Error> {
        save.grid()?;
        let summary = save.summary();
        let mut rest = save.data;
        if !rest.text("world_pack", "").is_empty() {
            return Err(Error::Pack);
        }
        let biome = Biome::ALL.into_iter().find(|b| summary.biome == b.id());
        // Края, которого здесь нет, добавила игра новее.
        let biome = biome.ok_or(Error::Newer)?;
        let mut file = rest.take("world");
        let mut land = World::generate_at(summary.seed, biome, refuge(&file)?);
        if land.city.is_some() && file.int("city", 1) < CITY_LAYOUT {
            return Err(Error::Old);
        }
        let catalog = Catalog::new(biome);
        let cells = restore_cells(&catalog, &mut file);
        // После загрузки игра не переносит лампы вентиляции и терминалов: они светят там,
        // где их ставит генератор, даже если в старом мире стояли иначе.
        let terminals = land.terminals.iter().map(|terminal| terminal.cell);
        let lights = Lights::new(&catalog, cells.tiles(), &land.vents, terminals);
        let walls = restore_land(&mut land, &file);

        let game = rest.take("game");
        let clock = Clock {
            time: game.float("time_of_day", 0.0),
            day: summary.day,
            seconds: game.float("game_time", 0.0),
            pace: match (summary.creative, game.int("clock_mode", 0)) {
                (false, _) => Pace::Game,
                (true, 0) => Pace::Workshop,
                (true, _) => Pace::Stopped,
            },
        };
        let records = match rest.take("machines") {
            Variant::Array(records) => records,
            _ => Vec::new(),
        };
        let (buildings, mut beams) = restore_buildings(records, &cells, &clock);
        // Сундука в небе больше нет — обломку висеть не над чем.
        let chest = |cell| {
            buildings
                .iter()
                .any(|b: &Building| b.cell == cell && b.chest.is_some())
        };
        land.sky_cache = land.sky_cache.filter(|cache| chest(cache.chest));
        let wild = core::mem::take(&mut land.plants);
        // Открытые двери на луче ищут заново, даже если светить нечему.
        beams.mark_dirty();
        let mut world = Self {
            title: summary.title,
            catalog,
            backs: restore_backs(&file),
            walls,
            explored: layer(&mut file, "explored"),
            plants: plant::restore(&wild, game.list("plants"), game.list("flora")),
            loot: rest.list("items").iter().map(Loot::read).collect(),
            hero: rest.get("player").and_then(|hero| Hero::read(hero, hotbar)),
            spawn: point(&file, "spawn_point").unwrap_or_default(),
            land,
            cells,
            buildings,
            beams,
            doors: Doors::default(),
            door_wait: 0.0,
            lights,
            beam_lights: Vec::new(),
            clock,
            rest,
        };
        // Из этих разделов взято не всё.
        for (key, section) in [("world", file), ("game", game)] {
            if let Some(place) = world.rest.get_mut(key) {
                *place = section;
            }
        }
        world.receive_light();
        world.settle_beams();
        Ok(world)
    }

    /// Один шаг игры, 1/60 секунды. Порядок — как в кадре Godot: лучи, лава, вода, часы,
    /// постройки. Героя ведёт тот, кто читает ввод.
    pub fn step(&mut self) {
        if self.door_wait > 0.0 {
            self.door_wait -= STEP;
            if self.door_wait <= 0.0 {
                self.move_doors();
            }
        }
        self.beams.clock(self.clock.seconds);
        self.settle_beams();
        self.cells.step();
        self.notice();
        self.clock.step();
        self.work();
    }

    /// Сменить клетку. Жидкости, свет, лучи и постройки под открытым небом узнают об этом сами.
    pub fn set_tile(&mut self, x: i32, y: i32, tile: u8) {
        self.cells.set_tile(x, y, tile);
        self.notice();
    }

    /// Вылить воду (`World.pour_fluid`). Возвращает, сколько порций ушло из ведра.
    pub fn pour(&mut self, x: i32, y: i32, amount: i32) -> i32 {
        let poured = self.cells.pour(x, y, amount);
        self.notice();
        poured
    }

    /// Рассказать о сменившихся клетках тем, кто от них зависит.
    fn notice(&mut self) {
        for i in self.cells.take_changed() {
            let Cell { x, y } = place(i as usize);
            self.lights.set_tile(x, y, self.cells.tile(x, y));
            self.beams.mark_dirty();
            self.look_up(x);
        }
    }

    /// Перестроить лучи, если рядом что-то изменилось: их свет ложится в клетки, двери
    /// на луче открываются и закрываются (`World._beams_tick`).
    pub fn settle_beams(&mut self) {
        if !self.beams.is_dirty() {
            return;
        }
        let before = self.beams.changed();
        self.beams.rebuild(self.cells.tiles(), self.cells.solids());
        if self.beams.changed() != before {
            self.light_beams();
        }
        self.receive_light();
        self.move_doors();
    }

    /// Открыть двери, в которые бьёт луч, и закрыть остальные (`World.update_light_doors`).
    fn move_doors(&mut self) {
        let hero = self.hero.as_ref();
        let busy = |cell| {
            let Cell { x, y } = place(cell);
            hero.is_some_and(|hero| hero.touches([x, y].map(|n| (n * 16 + 1) as f32), 14.0))
        };
        let lit = self.beams.lit_doors();
        let changes = self.doors.update(lit, self.cells.tiles(), busy);
        self.door_wait = if self.doors.is_waiting() {
            DOOR_RETRY
        } else {
            0.0
        };
        for (cell, tile) in changes {
            let Cell { x, y } = place(cell);
            self.set_tile(x, y, tile);
        }
    }

    /// Каждая клетка сильного луча светит сама (`World._apply_beam_lights`).
    fn light_beams(&mut self) {
        for light in self.beam_lights.drain(..) {
            self.lights.remove(light);
        }
        for (&cell, light) in self.beams.light() {
            let power = match light.strong {
                0 => continue,
                WHITE => BEAM_LIGHT_WHITE,
                _ => BEAM_LIGHT,
            };
            let Cell { x, y } = place(cell);
            let light = Light::in_cell(x, y, BEAM_LIGHT_RADIUS, power);
            self.beam_lights.push(self.lights.add(light));
        }
    }
}

/// Где стоит деревня. Файлу, записанному до последних перестроек мира, нужны починки из игры.
fn refuge(file: &Variant) -> Result<Place, Error> {
    if file.int("village_way", 0) < VILLAGE_WAY || file.int("ski_arches", 0) < SKI_ARCHES {
        return Err(Error::Old);
    }
    match file.int("village_mode", -1) {
        0 => Ok(Place::Surface),
        1 => Ok(Place::Sky),
        2 => Ok(Place::Deep),
        _ => Err(Error::Old),
    }
}

/// Положить в готовый мир то, что в файле могло остаться от прежнего генератора.
/// Возвращает верх задней стены.
fn restore_land(land: &mut World, file: &Variant) -> [u8; WIDTH] {
    if let Some(Variant::PackedInt32Array(rows)) = file.get("surface") {
        for (row, &saved) in land.surface.iter_mut().zip(rows) {
            *row = saved.clamp(0, HEIGHT as i32 - 1) as u8;
        }
    }
    land.camp = file.get("beacon_cell").and_then(cell).unwrap_or(land.camp);
    land.vents = file.list("vents").iter().filter_map(cell).collect();
    let chapters = file
        .get("terminal_chapters")
        .and_then(Variant::as_dictionary);
    let terminals = file.list("terminals").iter().filter_map(|place| {
        let (_, chapter) = chapters?.0.iter().find(|(key, _)| key == place)?;
        Some(Terminal {
            cell: cell(place)?,
            chapter: u8::try_from(chapter.as_int()?).ok()?,
        })
    });
    land.terminals = terminals.collect();
    land.machines.clear();
    land.tiles = Box::default();

    let mut walls = land.surface;
    if let Some(Variant::PackedInt32Array(cut)) = file.get("sky_cut") {
        for &[x, y] in cut.as_chunks().0 {
            let wall = usize::try_from(x).ok().and_then(|x| walls.get_mut(x));
            if let (Some(wall), 0..180) = (wall, y) {
                *wall = y.max((*wall).into()) as u8;
            }
        }
    }
    walls
}

fn restore_cells(catalog: &Catalog, file: &mut Variant) -> Cells {
    let queue: Vec<_> = match file.take("fluid_queue") {
        Variant::PackedInt32Array(queue) => queue.into_iter().map(|i| i as u32).collect(),
        _ => Vec::new(),
    };
    let timer = file.float("fluid_timer", 0.0);
    let mut water = layer(file, "fluid");
    water
        .iter_mut()
        .for_each(|level| *level = (*level).min(WATER_FULL));
    Cells::restore(catalog, layer(file, "tiles"), water, &queue, timer)
}

/// Фон записан только там, где он есть: x и y по два байта, код и пустой байт.
fn restore_backs(file: &Variant) -> Box<[u8]> {
    let mut backs = vec![0; WIDTH * HEIGHT].into_boxed_slice();
    let saved = file.get("sheath").and_then(Variant::as_bytes);
    for &[x0, x1, y0, y1, code, _] in saved.unwrap_or_default().as_chunks().0 {
        let [x, y] = [[x0, x1], [y0, y1]].map(|n| usize::from(u16::from_le_bytes(n)));
        if x < WIDTH && y < HEIGHT {
            backs[y * WIDTH + x] = code;
        }
    }
    backs
}

/// Поставить постройки (`Save._place_machines`). Снятых с производства видов здесь нет.
fn restore_buildings(
    records: Vec<Variant>,
    cells: &Cells,
    clock: &Clock,
) -> (Vec<Building>, Beams) {
    let open = |Cell { x, y }| (0..y).all(|y| !cells.solid(cells.tile(x, y)));
    let mut taken = BTreeSet::new();
    let mut buildings = Vec::new();
    let mut beams = Beams::default();
    for record in records {
        let building = Building::read(record, open);
        let Some(building) = building.filter(|b| taken.insert(b.cell)) else {
            continue;
        };
        let Cell { x, y } = building.cell;
        let sunny = clock.is_sunny() && open(building.cell);
        let index = y as usize * WIDTH + x as usize;
        beams.place(index, building.dir(), building.device(sunny));
        buildings.push(building);
    }
    (buildings, beams)
}

/// Забрать слой карты. Его размер уже проверил [`LegacySave::grid`].
fn layer(file: &mut Variant, key: &str) -> Box<[u8]> {
    match file.take(key) {
        Variant::PackedByteArray(cells) => cells.into(),
        _ => Box::default(),
    }
}

/// Клетка по её месту в слоях карты.
fn place(index: usize) -> Cell {
    Cell {
        x: (index % WIDTH) as i32,
        y: (index / WIDTH) as i32,
    }
}

/// Клетка внутри мира.
fn cell(saved: &Variant) -> Option<Cell> {
    match *saved {
        Variant::Vector2i([x, y]) => inside(x.into(), y.into()),
        _ => None,
    }
}

fn inside(x: i64, y: i64) -> Option<Cell> {
    let fits = (0..WIDTH as i64).contains(&x) && (0..HEIGHT as i64).contains(&y);
    fits.then_some(Cell {
        x: x as i32,
        y: y as i32,
    })
}

fn point(saved: &Variant, key: &str) -> Option<[f32; 2]> {
    match saved.get(key) {
        Some(&Variant::Vector2(point)) => Some(point),
        _ => None,
    }
}

fn item(id: i64) -> Item {
    let known = u16::try_from(id).ok().map(Item);
    known
        .filter(|item| usize::from(item.0) < Item::COUNT)
        .unwrap_or(Item::NONE)
}

fn stack_of(id: i64, count: i64, dna: i64) -> Stack {
    let item = item(id);
    let count = u32::try_from(count).unwrap_or(0);
    Stack::with_dna(item, count, plant::seed_memory(item, dna))
}

/// Ячейка рюкзака, сундука или мешка: номер, сколько и, если это семечко с памятью, ДНК.
fn stack(saved: &Variant) -> Stack {
    let number = |i| {
        let numbers = saved.as_array()?;
        Variant::as_int(numbers.get(i)?)
    };
    match (number(0), number(1)) {
        (Some(id), Some(count)) => stack_of(id, count, number(2).unwrap_or(0)),
        _ => Stack::EMPTY,
    }
}
