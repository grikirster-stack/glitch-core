//! Где встанет призрак (`GhostPlan.anchor_for`, `spot_for`): перед котиком на свободном месте, на начатой такой
//! же схеме или у своей постройки, повернувшись к ней нужным боком.

use super::super::GameWorld;
use crate::{
    body::cell_of,
    catalog::{Item, Machine as Kind, Tile},
    hero::SIZE,
    paws::inside,
    scheme::{Block, Part, Pose, Scheme},
    worldgen::Cell,
};
use alloc::{
    collections::{BTreeMap, BTreeSet},
    vec::Vec,
};

/// Свободное место ищем не дальше стольких клеток по ходу котика и стольких рядов вверх.
const AHEAD: i32 = 8;
const UP: i32 = 3;
/// К начатой схеме призрак встаёт сам, если в ней уже столько блоков.
const BEGUN: i32 = 4;
/// Рабочие места, к которым схема пристраивается: они уже стоят, и вторая удочка у того же пруда ни к чему.
/// Сундуков много, и нужного среди них не угадать.
pub(super) const JOIN: [Item; 7] = [
    Item::WORK_ROD,
    Item::ORDER_BOX,
    Item::WORKBENCH,
    Item::FISH_PAIL,
    Item::STALL,
    Item::WORM_FEEDER,
    Item::OVEN,
];
/// Своя постройка дальше стольких клеток от котика — уже не «здесь».
const JOIN_REACH: i32 = 40;
/// Столько клеток под блоки котик ещё расчистит, а больше — схема встаёт на свободное место.
const JOIN_BUSY: i32 = 1;
/// Выше стольких клеток над рабочим местом блок с земли не поставить.
const JOIN_HIGH: i32 = 5;
/// Во что встаёт каждый поворот: чертёж лучше узнать таким, какой он в тетради.
const TURNED: [i32; 4] = [0, 1, 20, 40];
/// Настолько дешевле встать к постройке, о которой совет тетради.
const PREFER: i32 = 500;

/// Место призрака.
pub(super) struct Berth {
    /// Схема, как она повёрнута.
    pub scheme: Scheme,
    /// Где её левый нижний угол.
    pub corner: Cell,
    /// Своя постройка, к которой она пристроилась.
    pub station: Option<Cell>,
}

/// Как схема ляжет: сколько клеток заняты чужим и сколько её блоков уже стоят на местах.
#[derive(Clone, Copy, Debug, Default)]
struct Fit {
    busy: i32,
    same: i32,
}

/// Встанет ли схема к постройке.
enum Joint {
    /// За краем мира или с рабочим местом в воздухе.
    Never,
    /// Здесь она уже собрана.
    Ready,
    Cost(i32),
}

/// Мир под схемой: постройки по клеткам, потому что мест перебирают сотни.
struct Site<'a> {
    world: &'a GameWorld,
    built: BTreeMap<Cell, usize>,
}

fn apart(a: Cell, b: Cell) -> i32 {
    (a.x - b.x).abs().max((a.y - b.y).abs())
}

/// Угол схемы, при котором её блок `part` окажется в клетке `at`.
fn corner(scheme: &Scheme, part: &Part, at: Cell) -> Cell {
    let (_, rows) = scheme.size();
    Cell {
        x: at.x - part.x,
        y: at.y - part.y + rows - 1,
    }
}

impl GameWorld {
    /// `prefer` — постройка из совета тетради: к ней схема встаёт охотнее (`spot_for`).
    pub(super) fn berth(&self, scheme: &Scheme, prefer: Option<Cell>) -> Berth {
        let built = self.buildings.iter().enumerate();
        let built = built.map(|(i, building)| (building.cell, i)).collect();
        let site = Site { world: self, built };
        site.berth(scheme, prefer)
    }

    /// Своя ли это постройка (`GhostPlan.own`). Кормушка — того, чья нора из неё ест, а горелку и печку помнит
    /// тот, кто их поставил.
    pub(super) fn is_own_station(&self, i: usize) -> bool {
        let building = &self.buildings[i];
        match building.kind {
            Kind::WormFeeder => (0..self.buildings.len()).any(|home| {
                self.buildings[home].kind == Kind::WormBurrow
                    && self.owner(home) == Some(self.uid)
                    && self.worm_feeder(home) == Some(i)
            }),
            Kind::Burner | Kind::Oven => {
                let is_nobodys = building.builder <= 0 && !self.is_open_to_friends();
                !building.kept && (building.builder == self.uid || is_nobodys)
            }
            _ => self.owner(i) == Some(self.uid),
        }
    }
}

impl Site<'_> {
    fn kind_at(&self, at: Cell) -> Option<Kind> {
        let building = self.built.get(&at);
        building.map(|&i| self.world.buildings[i].kind)
    }

    fn block(&self, part: &Part) -> Option<Block> {
        Block::of(&self.world.catalog, part.item)
    }

    fn tile(&self, Cell { x, y }: Cell) -> Tile {
        self.world.space().tile(x, y)
    }

    fn is_solid(&self, Cell { x, y }: Cell) -> bool {
        self.world.space().def(x, y).solid
    }

    fn fit(&self, scheme: &Scheme, corner: Cell) -> Fit {
        let mut fit = Fit::default();
        for (cell, part) in scheme.laid(corner) {
            let Some(block) = self.block(part) else {
                continue;
            };
            let (kind, tile) = (self.kind_at(cell), self.tile(cell));
            let is_same = match kind {
                Some(kind) => block == Block::Machine(kind),
                None => block == Block::Door && tile.is_beam_door(),
            };
            let is_busy = kind.is_some() || tile != Tile::AIR && !tile.is_liquid();
            if !inside((cell.x, cell.y)) {
                fit.busy += 1;
            } else if is_same {
                fit.same += 1;
            } else if is_busy {
                fit.busy += 1;
            }
        }
        fit
    }

    /// Свободное место перед котиком на его полу: дальше по ходу, выше, а потом с другой стороны. Совсем тесно —
    /// там, где мешает меньше всего. Начатая рядом такая же схема тянет призрак к себе.
    fn clearing(&self, scheme: &Scheme) -> Cell {
        let hero = &self.world.hero;
        let (x, y) = cell_of(hero.position.offset(0.0, SIZE.y() * 0.5 - 2.0));
        let feet = Cell { x, y };
        if let Some(begun) = self.begun(scheme, feet) {
            return begun;
        }
        let (columns, _) = scheme.size();
        let sides = [hero.facing, -hero.facing].into_iter();
        let places = sides.flat_map(|side| {
            let rows = (0..=UP).flat_map(|up| (0..=AHEAD).map(move |ahead| (up, ahead)));
            rows.map(move |(up, ahead)| (side, up, ahead))
        });
        let place = |(side, up, ahead)| {
            let ahead: i32 = ahead;
            let x = if side >= 0 {
                x + 2 + ahead
            } else {
                x - 1 - ahead - columns
            };
            Cell { x, y: y - up }
        };
        let cost = |&(side, up, ahead): &(i32, i32, i32)| {
            let Fit { busy, same } = self.fit(scheme, place((side, up, ahead)));
            let behind = if side == hero.facing { 0 } else { 7 };
            let begun = if same >= 2 { same * 100 } else { 0 };
            busy * 1000 + ahead * 2 + up * 5 + behind - begun
        };
        places.min_by_key(cost).map_or(feet, place)
    }

    /// Угол такой же схемы, собранной рядом больше чем наполовину: её достраивают, где бы котик ни стоял. Чужих
    /// построек на её клетках нет, а породу выкопают.
    fn begun(&self, scheme: &Scheme, feet: Cell) -> Option<Cell> {
        let blocks = scheme.parts.iter();
        let total = blocks.filter(|part| self.block(part).is_some()).count() as i32;
        let mut tried = BTreeSet::new();
        let (mut most, mut best) = (BEGUN - 1, None);
        for building in &self.world.buildings {
            if apart(building.cell, feet) > AHEAD {
                continue;
            }
            for part in &scheme.parts {
                if self.block(part) != Some(Block::Machine(building.kind)) {
                    continue;
                }
                let corner = corner(scheme, part, building.cell);
                if !tried.insert(corner) {
                    continue;
                }
                let Fit { same, .. } = self.fit(scheme, corner);
                let is_begun = same > most && same * 2 > total && same < total;
                if is_begun && !self.is_overbuilt(scheme, corner) {
                    (most, best) = (same, Some(corner));
                }
            }
        }
        best
    }

    /// Стоит ли на клетках схемы чужая ей постройка.
    fn is_overbuilt(&self, scheme: &Scheme, corner: Cell) -> bool {
        scheme.laid(corner).any(|(cell, part)| {
            let kind = self.kind_at(cell);
            kind.is_some_and(|kind| self.block(part) != Some(Block::Machine(kind)))
        })
    }

    /// Есть своя удочка, верстак, ящик заказа, копилка или прилавок — схема пристраивается к ним, повернувшись
    /// так, чтобы ничего не ломать: пруд справа — огонёк слева, соседи с обеих сторон — луч сверху.
    fn berth(&self, scheme: &Scheme, prefer: Option<Cell>) -> Berth {
        let clearing = self.clearing(scheme);
        let stations = self.stations(scheme);
        // Начатая такая же схема рядом важнее: её достраивают, а не начинают вторую.
        let begun = match self.fit(scheme, clearing).same {
            same @ 2.. => same * 1000,
            _ => 0,
        };
        let me = self.me();
        let mut ready = BTreeSet::new();
        let mut found = Vec::new();
        for (pose, price) in Pose::ALL.into_iter().zip(TURNED) {
            let Some(scheme) = scheme.posed(&self.world.catalog, pose) else {
                continue;
            };
            for part in &scheme.parts {
                for &station in stations.get(&part.item).into_iter().flatten() {
                    let corner = corner(&scheme, part, station);
                    match self.join(&scheme, corner) {
                        Joint::Never => {}
                        Joint::Ready => drop(ready.insert(station)),
                        Joint::Cost(cost) => {
                            let liked = if prefer == Some(station) { PREFER } else { 0 };
                            let cost = cost + apart(station, me) * 3 + price - liked;
                            found.push((cost, pose, corner, station));
                        }
                    }
                }
            }
        }
        // Схема у постройки уже собрана, пусть и другим боком, — вторая ей ни к чему.
        let limit = (JOIN_BUSY + 1) * 1000 - begun;
        let found = found.into_iter();
        let found = found.filter(|(cost, .., station)| *cost < limit && !ready.contains(station));
        let best = found.min_by_key(|&(cost, ..)| cost);
        let joined = best.and_then(|(_, pose, corner, station)| {
            let scheme = scheme.posed(&self.world.catalog, pose)?;
            let station = Some(station);
            Some(Berth {
                scheme,
                corner,
                station,
            })
        });
        joined.unwrap_or_else(|| Berth {
            scheme: scheme.clone(),
            corner: clearing,
            station: None,
        })
    }

    fn me(&self) -> Cell {
        let (x, y) = cell_of(self.world.hero.position);
        Cell { x, y }
    }

    /// Свои рабочие места рядом, к которым может пристроиться схема, по их вещи. Горелка — только та, которой
    /// схема приказывает: источнику луча годится любая новая.
    fn stations(&self, scheme: &Scheme) -> BTreeMap<Item, Vec<Cell>> {
        let takes_order = |part: &Part| scheme.beams.iter().any(|ray| ray.to == (part.x, part.y));
        let joins = |part: &&Part| {
            JOIN.contains(&part.item) || part.item == Item::BURNER && takes_order(part)
        };
        let parts = scheme.parts.iter().filter(joins);
        let wanted: BTreeSet<Item> = parts.map(|part| part.item).collect();
        let me = self.me();
        let mut stations: BTreeMap<Item, Vec<Cell>> = BTreeMap::new();
        for (i, building) in self.world.buildings.iter().enumerate() {
            let item = building.kind.item().filter(|item| wanted.contains(item));
            let Some(item) = item else {
                continue;
            };
            if apart(building.cell, me) <= JOIN_REACH && self.world.is_own_station(i) {
                stations.entry(item).or_default().push(building.cell);
            }
        }
        stations
    }

    /// Чего стоит пристроить схему сюда. Дороже всего занятые клетки и перекрытый луч, потом чужая настройка
    /// блока, вода и высота.
    fn join(&self, scheme: &Scheme, corner: Cell) -> Joint {
        let own: Vec<Cell> = scheme.laid(corner).map(|(cell, _)| cell).collect();
        let (mut cost, mut left) = (0, 0);
        for (cell, part) in scheme.laid(corner) {
            if !inside((cell.x, cell.y)) {
                return Joint::Never;
            }
            let Some(block) = self.block(part) else {
                continue;
            };
            if let Some(&i) = self.built.get(&cell) {
                let price = if block != Block::Machine(self.world.buildings[i].kind) {
                    1000
                } else if part.dir >= 0 && self.world.dir_of(i) != part.dir {
                    400
                } else {
                    0
                };
                cost += price;
                left += i32::from(price > 0);
                continue;
            }
            left += 1;
            cost += 30;
            if cell.y < corner.y - JOIN_HIGH {
                cost += 300;
            }
            let tile = self.tile(cell);
            if block == Block::Door && tile.is_beam_door() {
                continue;
            }
            if tile.is_liquid() {
                cost += 150;
            } else if tile != Tile::AIR {
                cost += 1000;
            }
            let below = Cell {
                y: cell.y + 1,
                ..cell
            };
            // Новому рабочему месту нужен пол: к месту в воздухе работник не придёт.
            if JOIN.contains(&part.item) && !own.contains(&below) && !self.is_solid(below) {
                return Joint::Never;
            }
            // Над водой блок поставить можно, но с берега удобнее.
            if self.tile(below).is_liquid() {
                cost += 15;
            }
        }
        if left == 0 {
            return Joint::Ready;
        }
        for ray in &scheme.beams {
            let (from, to) = (scheme.cell(corner, ray.from), scheme.cell(corner, ray.to));
            let (dx, dy) = ((to.x - from.x).signum(), (to.y - from.y).signum());
            if (dx, dy) == (0, 0) {
                continue;
            }
            let way = (1..).map(|step| Cell {
                x: from.x + dx * step,
                y: from.y + dy * step,
            });
            let way = way.take_while(|&cell| cell != to && inside((cell.x, cell.y)));
            let shut = |cell: &Cell| {
                !own.contains(cell) && (self.built.contains_key(cell) || self.is_solid(*cell))
            };
            cost += 1000 * way.filter(shut).count() as i32;
        }
        Joint::Cost(cost)
    }
}
