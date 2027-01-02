//! Что держит сосед и что в мире не так (scripts/world/keeper_rules.gd). Эталон — клетка и чем она должна быть. Его
//! складывают рисунки построек файла, области, какими он их застал, порт и постройки, которые он придумал сам. Клеток
//! вне эталона, машин игроков и жидкостей он не трогает, а трава, земля и мох для него — одно и то же.

use super::{Counts, Keeper, Post};
use crate::{
    catalog::{Catalog, Item, ItemSet, Machine as Kind, Place, Tile},
    clockwork::Why,
    godot::Variant,
    math::Vec2,
    terrain::{HEIGHT, WIDTH},
    world::{
        voyage::{SKY, TALL},
        Console, GameWorld, Phase, Plant, Work,
    },
    worldgen::{
        town::{Build, Dot},
        Area, Cell,
    },
};
use alloc::{
    collections::{BTreeMap, BTreeSet},
    string::String,
    sync::Arc,
    vec::Vec,
};

/// Шахта под табличкой: столько столбцов и рядов, а над ней потолок. Кончилась порода — рядом открывается такая же.
pub(super) const WIDE: i32 = 7;
pub(super) const DEEP: i32 = 40;
const ROOF: i32 = 1;
pub(super) const MINES: i32 = 5;
/// За деревом он ходит не дальше стольких клеток.
const WOODS: i32 = 60;
/// Блоки, которых в природе нет: их кто-то поставил (`KeeperHead.MADE`).
const MADE: [Tile; 19] = [
    Tile::LOG,
    Tile::STEEL,
    Tile::GLASS,
    Tile::COPPER_BLOCK,
    Tile::IRON_BLOCK,
    Tile::CRYSTAL_BLOCK,
    Tile::STEEL_WALL,
    Tile::AIRLOCK,
    Tile::AIRLOCK_OPEN,
    Tile::VENT_GRATE,
    Tile::ROOM_PANEL,
    Tile::DOOR,
    Tile::DOOR_OPEN,
    Tile::LIGHT_DOOR,
    Tile::LIGHT_DOOR_OPEN,
    Tile::SNOW_RAMP_R,
    Tile::SNOW_RAMP_L,
    Tile::SNOW_HALF,
    Tile::RUBBER,
];
pub(super) fn is_made(tile: Tile) -> bool {
    MADE.contains(&tile)
}

/// Настройка, которую меняют игрой: на экране рисуют поверх. Её он не возвращает (`World.PACK_PLAY_KEYS`).
const PLAYED: &str = "dots";
const SIDES: [(i32, i32); 4] = [(-1, 0), (1, 0), (0, -1), (0, 1)];

/// Поворот и настройки машины — поля её записи.
pub(super) type Settings = Vec<(String, Variant)>;

/// Чем должна быть клетка.
#[derive(Clone, Copy, Debug, PartialEq)]
pub(super) enum Want {
    Tile(Tile),
    /// Машиной с этим номером в [`Print::machines`].
    Machine(usize),
}

/// Эталон.
#[derive(Clone, Debug, Default)]
pub(in crate::world) struct Print {
    pub(super) cells: BTreeMap<Cell, Want>,
    pub(super) machines: Vec<(Kind, Settings)>,
    /// Что ему пригодится: чем ставят всё это, уголь в огоньки, мячи и блоки для своих построек.
    pub(super) wanted: ItemSet,
    /// Из чего ставят каждый тайл.
    costs: Vec<Item>,
}

/// Что сделать с клеткой.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub(super) enum Fix {
    /// Поставить блок или убрать чужой.
    Block,
    /// Поставить машину, вернуть ей поворот и настройки, подкинуть в огонёк угля.
    Put,
    Tune,
    Fuel,
}

/// Поломка.
#[derive(Clone, Copy, Debug, PartialEq)]
pub(super) struct Fault {
    pub cell: Cell,
    /// Каким блоком клетка станет. У машины — воздухом.
    pub want: Tile,
    pub have: Tile,
    pub fix: Fix,
    /// Номер машины эталона.
    pub machine: usize,
    /// Что для этого взять из сундука и что даст снятый чужой блок.
    pub item: Item,
    pub find: Item,
}

/// Земля: одна другую заменяет без починки.
fn is_soil(tile: Tile) -> bool {
    matches!(tile, Tile::GRASS | Tile::DIRT | Tile::MOSS)
}

/// Чем он ставит тайл: своим блоком, а нет такого — тем, что с тайла падает. Даром — только то, с чего ничего не падает
/// (`KeeperRules.item_for`, `cost_item`).
fn costs(catalog: &Catalog) -> Vec<Item> {
    let mut costs: Vec<Item> = (0..Tile::COUNT as u8)
        .map(|tile| catalog.drop(Tile(tile)))
        .collect();
    costs[usize::from(Tile::AIR.0)] = Item::NONE;
    let mut known = [false; Tile::COUNT];
    for item in (0..Item::COUNT as u16).map(Item) {
        let def = catalog.item(item);
        if let Place::Tile(tile) = def.place {
            // Землю ставят и глиной, но сама она не товар.
            let is_new = !def.legacy && !is_soil(tile) && tile != Tile::AIR;
            if is_new && !core::mem::replace(&mut known[usize::from(tile.0)], true) {
                costs[usize::from(tile.0)] = item;
            }
        }
    }
    costs
}

fn is_same(one: Tile, other: Tile) -> bool {
    one == other || is_soil(one) && is_soil(other)
}

impl Print {
    pub(super) fn cost(&self, tile: Tile) -> Item {
        let cost = self.costs.get(usize::from(tile.0));
        cost.copied().unwrap_or(Item::NONE)
    }

    pub(super) fn holds(&self, cell: Cell) -> bool {
        self.cells.contains_key(&cell)
    }

    /// Чем ставят тайлы, если рисовать ещё нечего.
    pub(super) fn blank(catalog: &Catalog) -> Self {
        Self {
            costs: costs(catalog),
            ..Self::default()
        }
    }

    /// Постройка файла мира на своём месте.
    pub(super) fn put_build(&mut self, build: &Build, area: Area) {
        for (row, y) in build.rows.iter().zip(area.y..) {
            for (dot, x) in row.iter().zip(area.x..) {
                self.put_dot(Cell { x, y }, dot);
            }
        }
    }

    /// Клетка рисунка.
    fn put_dot(&mut self, cell: Cell, dot: &Dot) {
        let want = match dot {
            Dot::Keep | Dot::Chest => return,
            Dot::Tile(tile) => Want::Tile(Tile(*tile)),
            Dot::Machine(kind, settings) => {
                self.machines.push((*kind, settings.clone()));
                Want::Machine(self.machines.len() - 1)
            }
        };
        self.cells.insert(cell, want);
    }

    fn put_area(&mut self, area: Area, tiles: &[u8]) {
        for (&tile, cell) in tiles.iter().zip(cells_of(area)) {
            // Жидкость — не блок: такую клетку он не держит.
            if !Tile(tile).is_liquid() {
                self.cells.insert(cell, Want::Tile(Tile(tile)));
            }
        }
    }
}

pub(super) fn cells_of(Area { x, y, w, h }: Area) -> impl Iterator<Item = Cell> {
    (y..y + h).flat_map(move |y| (x..x + w).map(move |x| Cell { x, y }))
}

/// Та ли это настройка (`World._same_setting`).
fn same(have: Option<&Variant>, want: &Variant) -> bool {
    let numbers = |list: &Variant| -> Option<Vec<i64>> {
        match list {
            Variant::PackedByteArray(bytes) => Some(bytes.iter().map(|&n| n.into()).collect()),
            Variant::PackedInt32Array(list) => Some(list.iter().map(|&n| n.into()).collect()),
            _ => {
                let list = list.as_array()?.iter();
                Some(list.map(|n| n.as_int().unwrap_or(0)).collect())
            }
        }
    };
    let Some(have) = have else {
        return false;
    };
    match want {
        Variant::Array(_) => numbers(have) == numbers(want),
        Variant::Bool(_) | Variant::String(_) => have == want,
        _ => {
            let number = |n: &Variant| n.as_float().filter(|_| !matches!(n, Variant::Bool(_)));
            number(have).zip(number(want)).is_some_and(|(a, b)| {
                let slack = (1e-5 * a.abs()).max(1e-5);
                a == b || (a - b).abs() < slack
            })
        }
    }
}

impl GameWorld {
    fn tile_at(&self, Cell { x, y }: Cell) -> Tile {
        Tile(self.cells.tile(x, y))
    }

    fn is_solid_at(&self, Cell { x, y }: Cell) -> bool {
        self.cells.solid(self.cells.tile(x, y))
    }

    /// Стоит ли в клетке кто-то из котиков. В пустом мире там разве что сторож, а он не мешает.
    pub(super) fn is_someone_in(&self, Cell { x, y }: Cell) -> bool {
        let corner = Vec2::new(f64::from(x * 16), f64::from(y * 16));
        !self.on_paper && self.cats().any(|cat| cat.touches(corner, 16.0))
    }

    /// Доска порта и место его котолёта: она его помнит.
    fn harbour_board(&self) -> Option<(Cell, Cell)> {
        let boards = self.buildings.iter();
        let mut boards = boards.filter(|board| board.kind == Kind::Storage);
        boards.find_map(|board| match board.record.get("port") {
            Some(&Variant::Vector2i([x, y])) if x >= 0 => Some((board.cell, Cell { x, y })),
            _ => None,
        })
    }

    /// Доска порта. `None` — порта нет или ей негде было встать.
    pub(in crate::world) fn port_board(&self) -> Option<Cell> {
        self.harbour_board().map(|(board, _)| board)
    }

    /// Где стоит котолёт порта. Место помнит доска его склада, а ей негде было встать — сам мир.
    pub(in crate::world) fn port(&self) -> Option<Cell> {
        let known = self.harbour_board().map(|(_, port)| port);
        known.or_else(|| self.land.town.as_ref()?.port)
    }

    /// Три столбца под котолётом порта, от неба над его носом до площадки. Порта нет — `None`.
    pub(super) fn port_area(&self) -> Option<Area> {
        let port = self.port()?;
        let top = (port.y - TALL - SKY + 1).max(0);
        Some(Area {
            x: port.x - 1,
            y: top,
            w: 3,
            h: port.y + 2 - top,
        })
    }

    fn shot(&self, area: Area) -> Vec<u8> {
        cells_of(area).map(|cell| self.tile_at(cell).0).collect()
    }

    /// Эталон (`KeeperPost.blueprint`). Области и порт, которых он ещё не видел, он запоминает сейчас.
    pub(super) fn keeper_print(&mut self, keeper: &mut Keeper, post: &Post) -> Arc<Print> {
        if let Some(print) = &self.print {
            return print.clone();
        }
        let mut print = Print::blank(&self.catalog);
        let charter = post.charter;
        let builds = post.town.builds.list.iter().zip(&post.town.stood);
        for (build, stood) in builds {
            let Some(area) = stood.filter(|_| charter.holds(&build.name)) else {
                continue;
            };
            // До постройки «на вырост» очередь ещё не дошла: на её месте пустая площадка.
            let shelf = charter.library.iter().position(|name| *name == build.name);
            if shelf.is_some_and(|number| number >= keeper.library.begun) {
                continue;
            }
            print.put_build(build, area);
        }
        let areas: Vec<Area> = charter.areas.iter().map(|&area| within(area)).collect();
        if keeper.area_shots.len() != areas.len() {
            keeper.area_shots.clear();
        }
        for (i, &area) in areas.iter().enumerate() {
            if i >= keeper.area_shots.len() {
                keeper.area_shots.push(self.shot(area));
            }
            if keeper.area_shots[i].len() == (area.w * area.h) as usize {
                print.put_area(area, &keeper.area_shots[i]);
            }
        }
        if let Some(area) = self.port_area().map(within) {
            if keeper.port_shot.len() != (area.w * area.h) as usize {
                keeper.port_shot = self.shot(area);
            }
            print.put_area(area, &keeper.port_shot);
        }
        // Площадки в файле больше нет — постройка остаётся в мире как есть.
        keeper.works.retain(|own| own.site < charter.yards.count);
        for own in &keeper.works {
            print.cells.extend(self.own_cells(own));
        }
        // Табличка и сундук — его самого.
        print.cells.remove(&post.cell);
        if let Some(chest) = self.keeper_chest(post.cell) {
            print.cells.remove(&self.buildings[chest].cell);
        }
        self.count_wanted(&mut print, post);
        let print = Arc::new(print);
        self.print = Some(print.clone());
        print
    }

    fn count_wanted(&self, print: &mut Print, post: &Post) {
        let mut wanted = Vec::new();
        for &want in print.cells.values() {
            match want {
                Want::Tile(tile) => wanted.push(print.cost(tile)),
                Want::Machine(number) => {
                    let kind = print.machines[number].0;
                    wanted.extend(kind.item());
                    wanted.extend((kind == Kind::Ember).then_some(Item::COAL));
                }
            }
        }
        wanted.extend(post.town.builds.list.iter().filter_map(|build| build.ball));
        let palette = post.charter.palette.iter();
        wanted.extend(palette.map(|&tile| print.cost(tile)));
        wanted.retain(|&item| item != Item::NONE);
        print.wanted = wanted.into_iter().collect();
    }

    // ------------------------------------------------------------------ ПОЛОМКИ

    /// Как поставили ли машину. Заводной котик у пустого сундука ждёт груза, и это не поломка, а уехал и встал — его
    /// надо вернуть (`KeeperRules.machine_ok`).
    fn is_tuned(&self, i: usize, settings: &Settings) -> bool {
        let building = &self.buildings[i];
        let placed = &self.beams.placed()[i];
        let steps = match building.positions() {
            1 => 4,
            count => i64::from(count),
        };
        let mut saved = None;
        let is_same = settings.iter().all(|(key, want)| match key.as_str() {
            "dir" => {
                let want = want.as_int().unwrap_or(0);
                i64::from(placed.dir).rem_euclid(steps) == want.rem_euclid(steps)
            }
            PLAYED => true,
            key => {
                let saved = saved.get_or_insert_with(|| building.save(placed, self.clock.day));
                same(saved.get(key), want)
            }
        });
        let Work::Console(console) = &building.work else {
            return is_same;
        };
        is_same && self.is_console_settled(i, console)
    }

    fn is_console_settled(&self, i: usize, console: &Console) -> bool {
        let is_home = self.is_cat_home(i, console);
        match console.phase {
            Phase::Runs => true,
            Phase::Stuck(why) => is_home && matches!(why, Why::Empty | Why::NoSuch),
            Phase::Idle | Phase::Done => is_home,
        }
    }

    /// Что не так в этой клетке. Чужую машину и жидкость он не трогает (`fault_at`).
    pub(super) fn fault_at(&self, print: &Print, cell: Cell, want: Want) -> Option<Fault> {
        let have = self.tile_at(cell);
        let standing = self.building_at(cell);
        let machine = Fault {
            cell,
            want: Tile::AIR,
            have: Tile::AIR,
            fix: Fix::Tune,
            machine: 0,
            item: Item::NONE,
            find: Item::NONE,
        };
        // Что даст чужой блок, когда его снимут.
        let find = || match self.catalog.drop(have) {
            _ if have == Tile::AIR => Item::NONE,
            Item::NONE => print.cost(have),
            drop => drop,
        };
        let (number, i) = match (want, standing) {
            _ if have.is_liquid() && standing.is_none() => return None,
            (Want::Tile(tile), None) => {
                return (!is_same(tile, have)).then(|| Fault {
                    want: tile,
                    have,
                    fix: Fix::Block,
                    item: print.cost(tile),
                    find: find(),
                    ..machine
                });
            }
            (Want::Tile(_), Some(_)) => return None,
            (Want::Machine(number), None) => {
                let item = print.machines[number].0.item();
                return Some(Fault {
                    have,
                    fix: Fix::Put,
                    machine: number,
                    item: item.unwrap_or(Item::NONE),
                    find: find(),
                    ..machine
                });
            }
            (Want::Machine(number), Some(i)) => (number, i),
        };
        let (kind, settings) = &print.machines[number];
        let building = &self.buildings[i];
        let is_out = || matches!(&building.work, Work::Ember(ember) if ember.coal <= 0);
        let machine = Fault {
            machine: number,
            ..machine
        };
        if building.kind != *kind {
            None
        } else if !self.is_tuned(i, settings) {
            Some(machine)
        } else {
            is_out().then_some(Fault {
                fix: Fix::Fuel,
                item: Item::COAL,
                ..machine
            })
        }
    }

    /// Стоит ли в клетке этот блок. Чужую машину и жидкость он не трогает.
    pub(super) fn is_in_place(&self, cell: Cell, tile: Tile) -> bool {
        let have = self.tile_at(cell);
        is_same(tile, have) || have.is_liquid() || self.building_at(cell).is_some()
    }

    /// Поломки, ближние к табличке первыми, не больше `most`.
    pub(super) fn faults(&self, print: &Print, from: Cell, most: usize) -> Vec<Fault> {
        let cells = print.cells.iter();
        let mut faults: Vec<Fault> = cells
            .filter_map(|(&cell, &want)| self.fault_at(print, cell, want))
            .collect();
        faults.sort_by_key(|Fault { cell, .. }| {
            let (dx, dy) = (cell.x - from.x, cell.y - from.y);
            (dx * dx + dy * dy, cell.y, cell.x)
        });
        faults.truncate(most);
        faults
    }

    /// Всё ли на месте.
    pub(super) fn is_whole(&self, print: &Print) -> bool {
        let mut cells = print.cells.iter();
        cells.all(|(&cell, &want)| self.fault_at(print, cell, want).is_none())
    }

    // ------------------------------------------------------------------ ШАХТА

    /// Клетка, из которой выйдет эта вещь, и какая это шахта. Сначала старые шахты, в каждой — сверху вниз.
    pub(super) fn mine_cell(&self, print: &Print, post: Cell, item: Item) -> Option<(Cell, i32)> {
        self.mine_cells(print, post, item, 1).first().copied()
    }

    /// Сколько такого лежит в его шахтах. Дальше `most` не считаем.
    pub(super) fn mine_count(&self, print: &Print, post: Cell, item: Item, most: usize) -> usize {
        self.mine_cells(print, post, item, most).len()
    }

    /// Что и сколько лежит в его шахтах (`mine_stock`).
    pub(super) fn mine_stock(&self, print: &Print, post: Cell) -> Counts {
        let tiles = (0..Tile::COUNT as u8).map(Tile);
        let drops: BTreeSet<Item> = tiles.map(|tile| self.catalog.drop(tile)).collect();
        let count = |item| self.mine_count(print, post, item, usize::MAX) as u32;
        let stock = drops.into_iter().map(|item| (item, count(item)));
        stock.filter(|&(_, count)| count > 0).collect()
    }

    fn mine_cells(&self, print: &Print, post: Cell, item: Item, most: usize) -> Vec<(Cell, i32)> {
        let gives = |tile: Tile| {
            let is_rock = tile != Tile::AIR && self.cells.solid(tile.0) && !is_made(tile);
            is_rock && self.catalog.drop(tile) == item
        };
        let gives: Vec<bool> = (0..Tile::COUNT as u8)
            .map(|tile| gives(Tile(tile)))
            .collect();
        let mut found = Vec::new();
        if item == Item::NONE || !gives.contains(&true) {
            return found;
        }
        for (mine, area) in (0..MINES).filter_map(|mine| Some((mine, mine_area(post, mine)?))) {
            let tops: Vec<i32> = (area.x..area.x + area.w)
                .map(|x| self.mine_top(area, mine, x))
                .collect();
            let first = tops.iter().copied().min().unwrap_or(area.y);
            for y in first..area.y + area.h {
                for (x, _) in (area.x..).zip(&tops).filter(|(_, &top)| y >= top) {
                    let cell = Cell { x, y };
                    if found.len() < most
                        && gives[usize::from(self.tile_at(cell).0)]
                        && self.is_minable(print, cell)
                    {
                        found.push((cell, mine));
                    }
                }
            }
            if found.len() >= most {
                break;
            }
        }
        found
    }

    /// С какого ряда он копает этот столбец. Выше — потолок: первый твёрдый блок, его он не трогает. Новые шахты под
    /// лагерь и деревню не заходят.
    fn mine_top(&self, area: Area, mine: i32, x: i32) -> i32 {
        let bottom = area.y + area.h;
        let mut closed = self.land.closed().into_iter();
        if mine > 0 && closed.any(|(from, to)| (from..to).contains(&x)) {
            return bottom;
        }
        let roof = (area.y - 1..bottom).find(|&y| self.is_solid_at(Cell { x, y }));
        roof.map_or(bottom, |y| y + 1)
    }

    /// Порода ли это, а не чьё-то: не его постройка, не машина и не пол под ней, и рядом нет ни воды, ни лавы.
    fn is_minable(&self, print: &Print, cell @ Cell { x, y }: Cell) -> bool {
        let above = Cell { x, y: y - 1 };
        let is_wet = |(dx, dy)| {
            let near = Cell {
                x: x + dx,
                y: y + dy,
            };
            self.tile_at(near).is_liquid()
        };
        !print.holds(cell)
            && self.building_at(cell).is_none()
            && self.building_at(above).is_none()
            && !SIDES.into_iter().any(is_wet)
    }

    // ------------------------------------------------------------------ ДЕРЕВЬЯ

    /// Ближнее взрослое дерево, дикое или его собственное, из которого выйдет эта вещь. В лагере и в деревне деревья не
    /// его (`KeeperRules.tree_for`).
    pub(super) fn tree_for(&self, post: Cell, name: &str, item: Item) -> Option<usize> {
        let closed = self.land.closed();
        let mut best: Option<(i32, usize)> = None;
        for (number, plant) in self.plants.iter().enumerate() {
            let gives = |plant: &Plant| {
                let mut wood = plant.kind.breed().wood.iter();
                wood.any(|&(known, _)| known == item)
            };
            let is_his = plant.by.is_empty() || plant.by == name;
            if !is_his
                || !gives(plant)
                || !self.can_fell(plant)
                || !plant.is_grown(self.clock.seconds)
            {
                continue;
            }
            let (x, y) = plant.stands();
            let far = (x - post.x).abs();
            let is_closed = closed.iter().any(|&(from, to)| (from..to).contains(&x));
            let is_near = far <= WOODS && best.is_none_or(|(near, _)| far < near);
            if is_near && !is_closed && (y - post.y).abs() <= WOODS {
                best = Some((far, number));
            }
        }
        best.map(|(_, number)| number)
    }

    /// Добудет ли он такое сам: выкопает или срубит.
    pub(super) fn can_gather(&self, print: &Print, post: &Post, item: Item) -> bool {
        self.mine_cell(print, post.cell, item).is_some()
            || self.tree_for(post.cell, &post.charter.name, item).is_some()
    }

    /// Встанет ли такой блок: решётка — только на вентиляцию (`World.tile_place_ok`).
    pub(super) fn takes_tile(&self, cell: Cell, tile: Tile) -> bool {
        tile != Tile::VENT_GRATE || self.land.vents.contains(&cell)
    }

    /// Сундук соседа — справа от его таблички. В старом мире его там может не быть, тогда ближний
    /// (`KeeperPost.chest`).
    pub(super) fn keeper_chest(&self, post: Cell) -> Option<usize> {
        let beside = Cell {
            x: post.x + 1,
            ..post
        };
        let own = self.building_at(beside).filter(|&i| {
            let building = &self.buildings[i];
            building.kind == Kind::Chest && building.permanent
        });
        own.or_else(|| self.chests_near(post).first().copied())
    }

    /// Что лежит в его сундуке.
    pub(super) fn keeper_stock(&self, post: Cell) -> Counts {
        let mut stock = Counts::new();
        let chest = self.keeper_chest(post);
        let chest = chest.and_then(|i| self.buildings[i].chest.as_ref());
        for slot in chest.iter().flat_map(|chest| &chest.slots) {
            if !slot.is_empty() {
                super::add(&mut stock, slot.item, slot.count);
            }
        }
        stock
    }
}

/// Часть области внутри мира.
pub(super) fn within(Area { x, y, w, h }: Area) -> Area {
    let (right, bottom) = ((x + w).min(WIDTH as i32), (y + h).min(HEIGHT as i32));
    let (x, y) = (x.max(0), y.max(0));
    Area {
        x,
        y,
        w: (right - x).max(0),
        h: (bottom - y).max(0),
    }
}

/// Шахта с этим номером: первая под табличкой, дальше по очереди справа и слева от неё.
fn mine_area(post: Cell, mine: i32) -> Option<Area> {
    let (wide, high) = (WIDTH as i32, HEIGHT as i32);
    let top = post.y + 1 + ROOF;
    let rows = DEEP.min(high - 4 - top);
    let side = (mine + 1) / 2 * if mine % 2 == 1 { 1 } else { -1 };
    let left = post.x - WIDE / 2 + side * WIDE;
    let (from, to) = (left.max(3), (left + WIDE).min(wide - 3));
    (rows > 0 && from < to).then_some(Area {
        x: from,
        y: top,
        w: to - from,
        h: rows,
    })
}
