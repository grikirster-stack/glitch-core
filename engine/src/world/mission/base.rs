//! База главы: лестницы к станциям, площадки, двор световой почты, размытая дорога, ангар и стартовая
//! площадка. Она встаёт на рельеф мира [`campaign::SEED`](crate::campaign::SEED), поэтому в другом мире главы
//! не начинают.

use super::{mine, Mission};
use crate::{
    body::{cell_of, center, TILE},
    campaign::{props::WINDOW, Chapter, Spot, Station, Station::*},
    catalog::{Item, Machine as Kind, Tile},
    godot::Variant,
    inventory::Stack,
    math::round,
    terrain::{Biome, HEIGHT, WIDTH},
    world::{building, index, rainbow, Building, GameWorld},
    worldgen::{Area, Cell, World},
};
use alloc::{vec, vec::Vec};

const W: i32 = WIDTH as i32;
const H: i32 = HEIGHT as i32;
/// Ближе стольких клеток к краю мира глава не начинается: ей нужна дорога в обе стороны.
const EDGE: i32 = 82;
/// На столько клеток от середины деревни стоит ангар.
const HANGAR: i32 = 82;

/// Ступени — брёвна: мостки деревни, а не плиты руин.
const LOG: Tile = Tile::LOG;
/// Лестница не длиннее стольких ступеней. Под ступенью проходят в полный рост, а если места меньше, она
/// становится крыльцом, и её подпирают брёвна не ниже стольких клеток.
const STEPS: i32 = 30;
const HEADROOM: i32 = 2;
const PORCH: i32 = 8;
/// Котика, на месте которого выросла лестница, поднимают не выше стольких клеток.
const LIFT: usize = 12;
/// На столько клеток вверх он запрыгивает сам.
const LEAP: i32 = 3;

/// К этим станциям последней главы лестница вырастает, когда до них дошло дело. Вставай они все разом,
/// между базой и котельной стоял бы лес ступеней.
const LATE: [Station; 4] = [Stair, Ridge, Beacon, Reply];
/// Что осталось на месте с прошлой главы: почта с печкой, труба и маяк. Дел у них в шестой уже нет.
const LANDMARKS: [Station; 4] = [Home, Stove, Pipe, Beacon];
/// Дворы световой почты: горелка, два зеркала и лампа.
const YARDS: [Station; 3] = [Eaves, Workshop, Receive];

/// Запас почты и стартовой площадки.
const SPARES: [(Item, u32); 3] = [(Item::COPPER_ORE, 24), (Item::GLASS, 6), (Item::COAL, 30)];
const STORES: [(Item, u32); 6] = [
    (Item::COAL, 45),
    (Item::COPPER_ORE, 45),
    (Item::CRYSTAL, 45),
    (Item::STEEL_WALL, 8),
    (Item::MIRROR, 4),
    (Item::BURNER, 2),
];

/// Клетка в стороне от этой.
pub(super) fn beside(Cell { x, y }: Cell, (right, down): (i32, i32)) -> Cell {
    Cell {
        x: x + right,
        y: y + down,
    }
}

/// Лампа двора, до которой должен дойти луч.
pub(super) fn lamp(yard: Cell) -> Cell {
    beside(yard, (4, -2))
}

/// Горелка двора.
pub(super) fn burner(yard: Cell) -> Cell {
    beside(yard, (-3, 0))
}

/// Где в этом мире стоят станции главы и от какого столбца их считают.
pub(super) fn survey(land: &World, chapter: Chapter) -> (i32, Vec<(Station, Cell)>) {
    let within = |x: i32| x.clamp(EDGE, W - 1 - EDGE);
    let village = land.village.as_ref();
    let middle = within(village.map_or(land.camp.x, |village| village.cell.x));
    let hangar = within(middle + if middle < W / 2 { HANGAR } else { -HANGAR });
    let start = match chapter {
        Chapter::Launch => hangar,
        Chapter::Snow | Chapter::Mine => within(land.camp.x - 4),
        letter if letter.letter().is_some() => land.camp.x,
        _ => middle,
    };
    let on_ground = |x: i32| Cell {
        x,
        y: i32::from(land.surface[x as usize]) - 1,
    };
    let place = |spot: &Spot| {
        let place = beside(on_ground(start + spot.x), (0, -spot.height));
        (spot.station, place)
    };
    let mut places: Vec<(Station, Cell)> = chapter.book().spots.iter().map(place).collect();
    let arcs = places.iter().find(|(station, _)| *station == Arcs);
    let moved = match chapter {
        Chapter::Postcard => village.map_or(Vec::new(), |village| {
            let island = beside(village.star, (0, -1));
            let mut moved = vec![
                (Vine, beside(island, (10, 0))),
                (Card, beside(island, (7, 0))),
                (Scope, beside(island, (2, 0))),
            ];
            for lot in &land.houses {
                let (station, aside) = match lot.house.kind.owner() {
                    Some(0) => (Table, 3),
                    // Окно висит на стене кузницы, у самой двери. В Godot метка стояла на Рыжике, и стрелка звала закрыть
                    // ставню на нём.
                    Some(1) => (Shutter, 3 - WINDOW),
                    _ => continue,
                };
                moved.push((station, on_ground(cell_of(lot.door()).0 + aside)));
            }
            moved
        }),
        Chapter::Radio => Vec::new(),
        Chapter::Cargo => {
            let pad = Cell {
                x: hangar - 8,
                y: on_ground(hangar + 2).y,
            };
            vec![
                (Unload, beside(pad, (-3, 0))),
                (Hull, pad),
                (Kit, beside(pad, (6, 0))),
            ]
        }
        Chapter::Launch => {
            let rocket = arcs.map(|&(_, arcs)| beside(arcs, (-10, 0)));
            let both = rocket.map(|rocket| [(Fuel, rocket), (Land, rocket)]);
            both.into_iter().flatten().collect()
        }
        Chapter::Snow => vec![
            (Cross1, on_ground(start - 35)),
            (Cross2, on_ground(start - 43)),
        ],
        Chapter::Mine => {
            let old = LANDMARKS.into_iter();
            let old = old.filter_map(|station| Chapter::Snow.book().spot(station));
            places.extend(old.map(place));
            let mouth = places.iter().find(|(station, _)| *station == Drift);
            mouth.map_or(Vec::new(), |&(_, mouth)| mine::places(mouth))
        }
        // Сцена письма ровная, и все стоят там, где сказано в книге.
        _ => Vec::new(),
    };
    for (station, cell) in moved {
        if let Some(place) = places.iter_mut().find(|(other, _)| *other == station) {
            place.1 = cell;
        }
    }
    (start, places)
}

impl Mission {
    /// В какую сторону спускается лестница: к началу главы, откуда идёт котик.
    fn homeward(&self, cell: Cell) -> i32 {
        if cell.x < self.start {
            1
        } else {
            -1
        }
    }

    /// Столбцы двух ям на дороге.
    pub fn pits(&self) -> [i32; 2] {
        let pits = match self.chapter {
            // Западнее деревни, чтобы яма не прошла под фонтаном.
            Chapter::Cargo => [-54, -61],
            _ => [-38, -46],
        };
        pits.map(|x| self.start + x)
    }
}

impl GameWorld {
    /// Построить базу главы и поставить котика у первой станции.
    pub(super) fn found_base(&mut self) {
        let Some(mission) = self.mission.clone() else {
            return;
        };
        if mission.chapter.letter().is_some() {
            // Землю и всё, что на ней, поставил генератор.
            self.spawn = center((self.land.camp.x, self.land.camp.y)).offset(0.0, -3.0);
            self.hero.position = self.spawn;
            return;
        }
        let has_village = self.land.village.is_some();
        // Сначала лестницы, потом площадки на земле: площадка под чужой лестницей остаётся проходимой, а
        // лестница не замурует станцию.
        let mut grounded = Vec::new();
        for spot in mission.chapter.book().spots {
            let Some(cell) = mission.cell_of(spot.station) else {
                continue;
            };
            let is_built = matches!(spot.station, Vine | Card | Scope) && has_village;
            if is_built || YARDS.contains(&spot.station) {
                continue;
            } else if spot.station == Shutter {
                // Площадка осталась под Рыжиком.
                grounded.push(beside(cell, (WINDOW, 0)));
            } else if spot.height == 0 {
                grounded.push(cell);
            } else if !LATE.contains(&spot.station) {
                self.raise_stairs(cell, mission.homeward(cell), true);
            }
        }
        for cell in grounded {
            self.clear_floor(cell);
        }
        match mission.chapter {
            Chapter::Postcard => {}
            Chapter::Radio => self.found_radio(&mission),
            Chapter::Cargo => {
                self.found_hangar(&mission);
                self.dig_pits(&mission);
                if let (Some(here), Some(sled)) = (&mut self.mission, mission.place(Sled)) {
                    here.party.push(sled);
                }
            }
            Chapter::Launch => self.found_pad(&mission),
            Chapter::Snow => {
                self.dig_pits(&mission);
                // Котолёт, на котором прилетели: к нему же и возвращаться.
                self.land_rocket();
                self.clear_fins();
            }
            Chapter::Mine => {
                if let Some(beacon) = mission.cell_of(Beacon) {
                    self.raise_stairs(beacon, mission.homeward(beacon), true);
                }
                self.land_rocket();
                self.clear_fins();
                self.dig_mine(&mission);
            }
            _ => {}
        }
        let first = mission.chapter.book().spots[0].station;
        if let Some(at) = mission.place(first) {
            self.spawn = at.offset(-22.0, -9.0);
            self.hero.position = self.spawn;
        }
    }

    /// Лестницы к станциям, до которых только что дошло дело.
    pub(super) fn grow_stairs(&mut self) {
        let Some(mission) = &self.mission else {
            return;
        };
        let due =
            |station: &Station| mission.is_open(*station) && !mission.stairs.contains(station);
        let due: Vec<Station> = LATE.into_iter().filter(due).collect();
        for station in due {
            let Some(mission) = &mut self.mission else {
                return;
            };
            mission.stairs.push(station);
            let Some(cell) = mission.cell_of(station) else {
                continue;
            };
            let side = mission.homeward(cell);
            self.raise_stairs(cell, side, true);
            self.each_cat(Self::climb_out);
        }
    }

    /// Лестница выросла там, где стоял котик, — он стоит на ней, а не в брёвнах.
    fn climb_out(&mut self) {
        if self.hero.is_dead() {
            return;
        }
        for _ in 0..LIFT {
            let (x, y) = cell_of(self.hero.position);
            if !self.is_solid(x, y) && !self.is_solid(x, y - 1) {
                break;
            }
            self.hero.position = self.hero.position.offset(0.0, -TILE);
        }
    }

    // ------------------------------------------------------------------ КЛЕТКИ

    pub(super) fn is_solid(&self, x: i32, y: i32) -> bool {
        self.space().def(x, y).solid
    }

    pub(super) fn put(&mut self, x: i32, y: i32, tile: Tile) {
        if self.space().tile(x, y) != tile {
            self.set_tile(x, y, tile.0);
        }
    }

    /// Залить клетки от левой верхней до правой нижней.
    pub(super) fn pave(
        &mut self,
        (left, top): (i32, i32),
        (right, bottom): (i32, i32),
        tile: Tile,
    ) {
        for y in top..=bottom {
            for x in left..=right {
                self.put(x, y, tile);
            }
        }
    }

    /// Первая твёрдая клетка под рядом. Край мира тоже считается землёй.
    fn ground_below(&self, x: i32, row: i32) -> i32 {
        (row + 1..H - 1)
            .find(|&y| self.is_solid(x, y))
            .unwrap_or((row + 1).max(H - 1))
    }

    /// Площадка станции на земле: три клетки пола и два ряда воздуха. Чужие ступени остаются на месте.
    fn clear_floor(&mut self, Cell { x, y }: Cell) {
        for x in x - 1..=x + 1 {
            for (y, tile) in [(y - 1, Tile::AIR), (y, Tile::AIR), (y + 1, Tile::STONE)] {
                if self.space().tile(x, y) != LOG {
                    self.put(x, y, tile);
                }
            }
        }
    }

    // ------------------------------------------------------------------ ЛЕСТНИЦЫ

    /// Лестница от станции до самой земли: `side` — 1 вправо, −1 влево. Ступень — две клетки, шаг — три вбок
    /// и две вниз, под лестницей проходят в полный рост. Длину задаёт рельеф. Без `deck` площадка станции
    /// своя, её не трогают.
    fn raise_stairs(&mut self, Cell { x, y }: Cell, side: i32, deck: bool) {
        if deck {
            self.pave((x - 1, y - 1), (x + 1, y), Tile::AIR);
            self.pave((x - 1, y + 1), (x + 1, y + 1), LOG);
            // Бортик на дальнем краю, чтобы не свалиться.
            let edge = x - side * 2;
            if edge > 2 && edge < W - 3 {
                self.put(edge, y - 1, Tile::AIR);
                self.pave((edge, y), (edge, y + 1), LOG);
            }
        }
        for k in 1..STEPS {
            let near = x + side * 3 * k;
            let far = near + side;
            let row = y + 1 + 2 * k;
            let is_out = near.min(far) < 2 || near.max(far) > W - 3 || row > H - 4;
            // Дальше ступень легла бы в грунт: с предыдущей на него просто сходят.
            if is_out || self.is_solid(near, row) || self.is_solid(far, row) {
                break;
            }
            self.lay_step(near, far, row, side);
        }
        self.open_porches(Cell { x, y }, side);
    }

    /// Куда идти к станции на лестнице. Котик под ней или с другой стороны — к подножию, у подножия — на нижнюю ступень, а
    /// на крыльцо запрыгивают отовсюду. `None` — он уже на лестнице, или её нет. В Godot стрелка сразу смотрела на
    /// станцию: придёшь от маяка — она зовёт сквозь площадку вверх, а ступени с другой стороны.
    pub(in crate::world) fn way_upstairs(&self, station: Cell) -> Option<Cell> {
        let mission = self.mission.as_ref().filter(|_| !self.bell_only)?;
        let side = mission.homeward(station);
        let is_log = |x: i32, y: i32| self.space().tile(x, y) == LOG;
        let step = |k: i32| (station.x + side * 3 * k, station.y + 1 + 2 * k);
        let steps = (1..STEPS).map(step);
        let (last, row) = steps.take_while(|&(x, y)| is_log(x, y)).last()?;
        let (x, y) = cell_of(self.hero.position);
        // Сколько клеток до нижней ступени: положительные — снаружи.
        let away = (x - last) * side;
        let is_climbing = away <= 1 && (x - station.x) * side >= -1 && y < row;
        if is_climbing || y <= station.y + 1 {
            return None;
        }
        let foot = last + side * 2;
        let is_porch = self.is_solid(last, row + 1);
        Some(if away >= 0 || is_porch {
            Cell {
                x: last,
                y: row - 1,
            }
        } else {
            let ground = self.ground_below(foot, row - HEADROOM - 1);
            Cell {
                x: foot,
                y: ground - 1,
            }
        })
    }

    /// Одна ступень вместе с зазором до следующей: оступился — упал на две клетки, а не до земли.
    fn lay_step(&mut self, near: i32, far: i32, row: i32, side: i32) {
        let gap = near - side;
        let (left, right) = (gap.min(far), gap.max(far));
        self.pave((left, row - 4), (right, row - 1), Tile::AIR);
        self.pave((left, row), (right, row), LOG);
        let tops = (left - 1..=right + 1).map(|x| self.ground_below(x, row));
        let top = tops.fold(H, i32::min);
        if top - row > HEADROOM {
            return;
        }
        // Под низкой ступенью не подпрыгнуть, голова упёрлась бы в бревно. Она становится крыльцом.
        for x in [gap, near, far] {
            let floor = self.ground_below(x, row).min(row + PORCH);
            self.pave((x, row + 1), (x, floor - 1), LOG);
        }
    }

    /// Подход к крыльцу со стороны станции: снять бревно, которое нависает над ним, а если с земли на
    /// крыльцо не запрыгнуть — подставить ступеньку.
    fn open_porches(&mut self, Cell { x, y }: Cell, side: i32) {
        let tile = |world: &Self, x: i32, y: i32| world.space().tile(x, y);
        for k in 1..STEPS {
            let row = y + 1 + 2 * k;
            let gap = x + side * (3 * k - 1);
            let inner = gap - side;
            if !(2..=W - 3).contains(&inner) || tile(self, gap, row) != LOG {
                return;
            }
            // Под висящей ступенью проходят, а лежит она и на крыльце, и прямо на земле.
            let hangs = !self.is_solid(gap, row + 1);
            if hangs || self.is_solid(inner, row - 1) {
                continue;
            }
            if tile(self, inner, row - 2) == LOG {
                self.put(inner, row - 2, Tile::AIR);
            }
            let ground = self.ground_below(inner, row);
            if ground - row > 2 {
                self.pave((inner, (row + 1).max(ground - 2)), (inner, ground - 1), LOG);
            }
        }
    }

    // ------------------------------------------------------------------ ПОСТРОЙКИ ГЛАВЫ

    /// Поставить постройку базы: разобрать её нельзя.
    pub(super) fn rig(&mut self, kind: Kind, cell: Cell, own: Vec<(&str, Variant)>) {
        if self.building_at(cell).is_some() {
            return;
        }
        self.put(cell.x, cell.y, Tile::AIR);
        let mut record = match kind {
            Kind::RainbowCore => rainbow::record(cell),
            _ => building::record(kind, cell, own),
        };
        record.set("permanent", true);
        let Some(building) = Building::read(record, &self.catalog, |cell| self.is_open(cell))
        else {
            return;
        };
        let sunny = self.clock.is_sunny() && self.is_open(cell);
        let device = building.device(sunny);
        self.beams.place(index(cell), building.dir(), device);
        self.buildings.push(building);
        if kind == Kind::RainbowCore {
            self.rainbow.cell = Some(cell);
        }
    }

    pub(super) fn install_chest(&mut self, cell: Cell, stock: &[(Item, u32)]) {
        self.rig(Kind::Chest, cell, Vec::new());
        let Some(chest) = self.building_at(cell) else {
            return;
        };
        for &(item, count) in stock {
            self.buildings[chest].stow(&self.catalog, Stack::new(item, count));
        }
    }

    /// Дворы световой почты. На линии «туда» стоят оба зеркала, на линии «обратно» одного не хватает.
    fn found_radio(&mut self, mission: &Mission) {
        let turned = |dir: i64| vec![("dir", Variant::Int(dir))];
        for station in YARDS {
            let Some(yard @ Cell { x, y }) = mission.cell_of(station) else {
                continue;
            };
            self.pave((x - 3, y - 4), (x + 5, y), Tile::AIR);
            self.pave((x - 3, y + 1), (x + 5, y + 1), Tile::PANEL);
            let is_high = mission.chapter.book().spot(station);
            if is_high.is_some_and(|spot| spot.height > 0) {
                // Двор над крышей: лестница идёт от края его пола.
                let side = mission.homeward(yard);
                let edge = if side > 0 { 4 } else { -2 };
                self.raise_stairs(beside(yard, (edge, 0)), side, false);
            }
            self.rig(Kind::Burner, burner(yard), turned(0));
            let upper = beside(yard, (0, -2));
            let own = (station != Receive).then_some(yard);
            for mirror in own.into_iter().chain([upper]) {
                // Снять зеркала двора нельзя, а повернуть их — задача главы.
                let mut fields = turned(1);
                fields.push(("turn_free", Variant::Bool(true)));
                self.rig(Kind::Mirror, mirror, fields);
            }
            self.rig(Kind::Pharos, beside(upper, (5, 0)), Vec::new());
        }
        if let Some(forge) = mission.cell_of(Forge) {
            self.install_chest(beside(forge, (2, 0)), &SPARES);
        }
    }

    /// Ангар: ровный пол и небо над котолётом.
    fn found_hangar(&mut self, mission: &Mission) {
        let Some(Cell { x, y }) = mission.cell_of(Hull) else {
            return;
        };
        let (left, right) = (x - 5, x + 8);
        self.pave((left, y - 12), (right, y), Tile::AIR);
        self.pave((left, y + 1), (right, y + 1), Tile::STONE);
        // Ангар накрыл лагерь, а с ним и вентиляцию. Теням отсюда выходить незачем.
        let hangar = Area {
            x: left,
            y: y - 12,
            w: 14,
            h: 13,
        };
        self.land
            .vents
            .retain(|vent| !hangar.contains(vent.x, vent.y));
    }

    /// Стартовая площадка: котолёт с грузом, ядро, три горелки и смеситель.
    fn found_pad(&mut self, mission: &Mission) {
        let (Some(core @ Cell { x, y }), Some(rocket)) =
            (mission.cell_of(Arcs), mission.cell_of(Fuel))
        else {
            return;
        };
        self.pave((x - 16, y - 10), (x + 11, y), Tile::AIR);
        self.pave((x - 16, y + 1), (x + 11, y + 1), Tile::STONE);
        self.park_rocket(rocket, Some(Biome::Snow.into()));
        let turned = |dir: i64| vec![("dir", Variant::Int(dir))];
        self.rig(Kind::RainbowCore, core, Vec::new());
        self.rig(Kind::Mixer, beside(core, (3, 0)), turned(2));
        self.rig(Kind::Burner, beside(core, (-4, 0)), turned(0));
        self.rig(Kind::Burner, beside(core, (3, -2)), turned(1));
        self.rig(Kind::Burner, beside(core, (6, 0)), turned(2));
        self.install_chest(beside(core, (8, 0)), &STORES);
    }

    /// Котолёт сел посреди лагеря, и стенки за его стабилизаторами не видно: котик упёрся бы в пустоту.
    fn clear_fins(&mut self) {
        let Some(Cell { x, y }) = self.voyage.rocket.as_ref().map(|rocket| rocket.cell) else {
            return;
        };
        for x in [x - 2, x + 2] {
            for y in [y - 1, y] {
                if self.is_solid(x, y) {
                    self.put(x, y, Tile::AIR);
                }
            }
        }
    }

    // ------------------------------------------------------------------ ПЕРЕХОДЫ

    /// Две ямы на дороге. Стенки у них выше прыжка, и тому, кто оступился, у каждой лежат камни: по ним он
    /// выпрыгнет сам.
    fn dig_pits(&mut self, mission: &Mission) {
        let bottom = |world: &Self, x: i32| i32::from(world.land.surface[x as usize]) + 4;
        for x in mission.pits() {
            let floor = bottom(self, x);
            self.pave((x - 2, floor - 6), (x + 2, floor - 1), Tile::AIR);
            self.pave((x - 2, floor), (x + 2, floor), Tile::STONE);
        }
        for x in mission.pits() {
            let floor = bottom(self, x);
            for side in [-1, 1] {
                let bank = self.ground_below(x + 3 * side, floor - 12);
                let mut top = bank;
                for x in (0..=2).map(|inner| x + side * (2 - inner)) {
                    // Площадка станции бывает шире берега и нависает над ямой. Под ней камни лежат до самого
                    // верха: прыгают от её края, а в нише под ней упёрлись бы головой.
                    if self.is_solid(x, bank) {
                        self.pave((x, bank + 1), (x, floor - 1), Tile::STONE);
                    } else {
                        top += LEAP;
                        self.pave((x, top), (x, floor - 1), Tile::STONE);
                    }
                }
            }
        }
    }

    /// Дорога через ямы: сверху — мост, снизу — освещённый ход. `pits` — какие ямы перекрыть.
    pub(super) fn span(&mut self, pits: core::ops::Range<usize>, below: bool) {
        let Some(mission) = &self.mission else {
            return;
        };
        for x in mission.pits()[pits].to_vec() {
            self.span_pit(x, below);
            self.each_cat(|world| world.climb_onto(x));
        }
    }

    /// Дорогу построили, а котик сидел в яме: он стоит на ней, а не под досками.
    fn climb_onto(&mut self, pit: i32) {
        let (x, y) = cell_of(self.hero.position);
        let sky = i32::from(self.land.surface[pit as usize]) - 5;
        let road = self.ground_below(x, sky);
        if (x - pit).abs() <= 3 && y >= road && !self.hero.is_dead() {
            let above = center((x, road - 1)).offset(0.0, -3.0);
            self.hero.teleport(above);
        }
    }

    fn span_pit(&mut self, x: i32, below: bool) {
        let top = |world: &Self, x: i32| i32::from(world.land.surface[x as usize]);
        let bank = |world: &Self, x: i32| world.ground_below(x, top(world, x) - 5);
        let (west, east) = (bank(self, x - 4), bank(self, x + 4));
        if (west - east).abs() > 1 {
            // Берега на разной высоте: мост идёт ступеньками, и над каждой — место для котика.
            for i in -3..=3i32 {
                let rise = f64::from(east - west) * f64::from(i + 3) / 6.0;
                let row = round(f64::from(west) + rise);
                let is_lamp = below && i.abs() == 3;
                let tile = if is_lamp {
                    Tile::LIGHT_CRYSTAL
                } else {
                    Tile::PANEL
                };
                self.pave((x + i, row - 3), (x + i, row - 1), Tile::AIR);
                self.put(x + i, row, tile);
            }
            return;
        }
        let y = top(self, x) + if below { 2 } else { 0 };
        self.pave((x - 3, y - 2), (x + 3, y - 1), Tile::AIR);
        self.pave((x - 3, y), (x + 3, y), Tile::PANEL);
        if below {
            self.put(x - 3, y, Tile::LIGHT_CRYSTAL);
            self.put(x + 3, y, Tile::LIGHT_CRYSTAL);
        }
    }
}
