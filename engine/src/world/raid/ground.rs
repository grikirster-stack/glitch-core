//! Откуда приходит тень налёта и какой дорогой идёт (scripts/world/raid_ground.gd). Вход стоит
//! снаружи, и от него есть пешая дорога к постройке. Закрыто всё — место у наружной стены: тень дойдёт
//! до дома и уйдёт ни с чем.

use super::Side;
use crate::{
    catalog::{
        balance::{SPY_HERO_GAP, SPY_STEPS, SPY_STEPS_MAX, SPY_STEPS_MIN},
        Tile,
    },
    path::Paths,
    terrain::{HEIGHT, WIDTH},
    worldgen::Cell,
};
use alloc::{
    collections::{BTreeMap, BTreeSet},
    vec,
    vec::Vec,
};

/// Обход — не дальше стольких клеток от постройки: вбок, вверх и вниз.
const SPAN_X: i32 = 30;
const SPAN_UP: i32 = 40;
const SPAN_DOWN: i32 = 20;
/// На столько клеток вверх тень запрыгивает. Вниз спрыгивает с любой высоты.
pub(in crate::world) const LEAP: i32 = 2;
/// Комната больше этого — уже пещера, клеток.
const ROOM_MAX: usize = 1200;
/// Перепад выше этого — уже шахта, дальше ищем просто ближний вход.
const STEEP: i32 = 8;
/// Под крышей тень не появляется ближе стольких шагов от постройки.
const ROOFED_STEPS: i32 = 8;
/// Толщина стены, за которой ещё ищем место снаружи, и сколько от неё вниз до земли, клеток.
const WALL_MAX: usize = 3;
const DROP_MAX: i32 = 8;
/// Не нашли входа к постройке — не ищем и к соседним: до стольких клеток от неё.
const SAME_ROOM: i32 = 12;
const DOORS: [Tile; 6] = [
    Tile::DOOR,
    Tile::DOOR_OPEN,
    Tile::LIGHT_DOOR,
    Tile::LIGHT_DOOR_OPEN,
    Tile::AIRLOCK,
    Tile::AIRLOCK_OPEN,
];

/// Где клетка под крышей: в комнате, у выхода под небо или в пещере.
#[derive(Clone, Copy, Eq, PartialEq)]
enum Place {
    Room,
    Yard,
    Cave,
}

/// Земля вокруг базы, какой её видит тень. Живёт один выбор: что здесь узнали, то запомнили, а стены и
/// двери игрок меняет.
pub struct Ground<'a> {
    paths: &'a Paths,
    tiles: &'a [u8],
    /// Первая стена столбца сверху.
    roofs: BTreeMap<i32, i32>,
    places: BTreeMap<Cell, Place>,
    /// Клетки, до которых снаружи дороги нет.
    shut: BTreeSet<Cell>,
}

/// Клетка обхода.
struct Step {
    cell: Cell,
    /// Сколько от неё шагов до постройки и куда шагнуть: номер клетки в обходе.
    count: i32,
    next: usize,
    /// Верх просвета над ней.
    lid: i32,
}

/// Клетки, от которых тень дойдёт до постройки: обход назад, от неё наружу. Сама она в нём первая.
struct Walk {
    target: Cell,
    steps: Vec<Step>,
    /// Где в обходе клетка окна, считая с единицы. Окно начинается с ряда `top`.
    known: Vec<u32>,
    top: i32,
    /// Обход ушёл за окно: вокруг не комната.
    far: bool,
    /// Ствол уходит выше окна.
    tall: bool,
}

impl Walk {
    const WIDE: i32 = SPAN_X * 2 + 1;

    fn new(target: Cell, top: i32, bottom: i32) -> Self {
        Self {
            target,
            steps: Vec::new(),
            known: vec![0; ((bottom - top + 1) * Self::WIDE) as usize],
            top,
            far: false,
            tall: false,
        }
    }

    fn place(&self, Cell { x, y }: Cell) -> Option<usize> {
        let aside = x - self.target.x + SPAN_X;
        let is_known = (0..Self::WIDE).contains(&aside) && y >= self.top;
        is_known.then(|| ((y - self.top) * Self::WIDE + aside) as usize)
    }

    fn find(&self, cell: Cell) -> Option<usize> {
        let number = *self.known.get(self.place(cell)?)?;
        number.checked_sub(1).map(|i| i as usize)
    }

    fn has(&self, cell: Cell) -> bool {
        self.find(cell).is_some()
    }

    fn add(&mut self, step: Step) {
        let place = self.place(step.cell).expect("клетка обхода в окне");
        self.steps.push(step);
        self.known[place] = self.steps.len() as u32;
    }

    fn cells(&self) -> impl Iterator<Item = Cell> + '_ {
        self.steps.iter().map(|step| step.cell)
    }
}

/// Близко ли к постройке: дальше [`Ground::route`] дороги не знает. Сверху — с любой высоты.
pub(in crate::world) fn is_near(from: Cell, target: Cell) -> bool {
    (from.x - target.x).abs() <= SPAN_X && from.y - target.y <= SPAN_DOWN
}

/// Сколько клеток между ними вбок и по высоте.
fn gap(a: Cell, b: Cell) -> (i32, i32) {
    ((a.x - b.x).abs(), (a.y - b.y).abs())
}

/// Докуда вверх смотреть, чтобы увидеть клетку: выше окна — уже до самого неба.
fn height(cell: Cell, target: Cell) -> i32 {
    if target.y - cell.y <= SPAN_UP {
        SPAN_UP
    } else {
        target.y
    }
}

/// Прошлый вход или та же сторона.
fn is_same_way(cell: Cell, checked: Option<Cell>, target: Cell) -> bool {
    checked.is_some_and(|checked| {
        let (aside, above) = gap(cell, checked);
        aside + above <= 2 || Side::of(cell, target) == Side::of(checked, target)
    })
}

impl<'a> Ground<'a> {
    pub fn new(paths: &'a Paths, tiles: &'a [u8]) -> Self {
        Self {
            paths,
            tiles,
            roofs: BTreeMap::new(),
            places: BTreeMap::new(),
            shut: BTreeSet::new(),
        }
    }

    /// Вход: клетка снаружи, от которой тень дойдёт до постройки. Под небом лучше, чем под крышей,
    /// ближе лучше, но не вплотную. Прошлый вход не повторяется, если есть другая сторона.
    pub fn entrance(&mut self, target: Cell, checked: Option<Cell>) -> Option<Cell> {
        if self.shut.contains(&target) {
            return None;
        }
        let mut walk = self.walk_back(target, None, SPAN_UP);
        let mut best = self.nearest(&walk, checked);
        if best.is_none() && walk.tall {
            // На дне узкого ствола встать негде: ищем его край, на какой бы высоте он ни был.
            walk = self.walk_back(target, None, target.y);
            best = self.nearest(&walk, checked);
        }
        if best.is_none() {
            let is_beside = |cell: &Cell| {
                let (aside, above) = gap(*cell, target);
                aside.max(above) <= SAME_ROOM
            };
            self.shut.extend(walk.cells().filter(is_beside));
        }
        best
    }

    /// Откуда крадётся лазутчик соседа: под небом, в стольких шагах от копилки, лучше со стороны его двора (`toward`:
    /// −1 — запад, 1 — восток) и не рядом с котиками. Дороги с улицы нет — `None`.
    pub fn outpost(&mut self, target: Cell, toward: i32, busy: &[Cell]) -> Option<Cell> {
        let walk = self.walk_back(target, None, SPAN_UP);
        let mut best = None;
        for step in &walk.steps {
            let Step { cell, count, .. } = *step;
            // Обход помнит и клетки, с которых тень падает: лазутчик выходит с земли, а не с неба.
            let floor = Cell {
                y: cell.y + 1,
                ..cell
            };
            let is_far = (SPY_STEPS_MIN..=SPY_STEPS_MAX).contains(&count);
            if !is_far || !self.is_under_sky(cell) || !self.is_wall(floor) {
                continue;
            }
            let (_, above) = gap(cell, target);
            let is_other = toward != 0 && (cell.x - target.x).signum() != toward;
            // С крыши и с настила соседа он тоже дойдёт, но прыгать с высоты ему незачем: земля лучше.
            let drop = (above - DROP_MAX / 2).max(0);
            let key = (is_other, (count - SPY_STEPS).abs() + drop, cell.y, cell.x);
            let is_close = |&at: &Cell| {
                let (aside, above) = gap(at, cell);
                aside.max(above) < SPY_HERO_GAP
            };
            let is_better = best.is_none_or(|(known, _)| key < known);
            if is_better && !busy.iter().any(is_close) && self.fits(&walk, step) {
                best = Some((key, cell));
            }
        }
        best.map(|(_, cell)| cell)
    }

    /// Вход к началу налёта. За время предупреждения двери и стены меняются: прежний, если дорога
    /// осталась, иначе другой к той же постройке. Закрылись совсем — тень остаётся снаружи, где была.
    pub fn again(
        &mut self,
        was: Option<Cell>,
        target: Cell,
        checked: Option<Cell>,
    ) -> Option<Cell> {
        let open = was.filter(|&cell| self.leads(cell, target));
        if let Some(cell) = open.or_else(|| self.entrance(target, checked)) {
            return Some(cell);
        }
        let outside = was.filter(|&cell| self.is_floor(cell) && self.is_outside(cell));
        outside.or_else(|| self.at_wall(target, checked))
    }

    /// Всё закрыто: место у наружной стены, лучше у двери. Над норой — на земле над ней.
    pub fn at_wall(&mut self, target: Cell, checked: Option<Cell>) -> Option<Cell> {
        let walk = self.walk_back(target, None, SPAN_UP);
        let mut best = None;
        for cell in walk.cells() {
            for side in [-1, 1] {
                let mut beyond = Cell {
                    x: cell.x + side,
                    y: cell.y,
                };
                let mut door = false;
                for _ in 0..WALL_MAX {
                    if !self.is_wall(beyond) {
                        break;
                    }
                    door |= self.is_door(beyond);
                    beyond.x += side;
                }
                let spot = self.below(beyond, DROP_MAX);
                let Some(spot) = spot.filter(|&spot| !walk.has(spot) && !self.is_door(spot)) else {
                    continue;
                };
                let (aside, above) = gap(spot, target);
                let worse = i32::from(is_same_way(spot, checked, target)) * 4
                    + i32::from(!self.is_under_sky(spot)) * 2
                    + i32::from(!door);
                let key = (worse, aside + above, spot.y, spot.x);
                if best.is_none_or(|(known, _)| key < known) && self.is_outside(spot) {
                    best = Some((key, spot));
                }
            }
        }
        best.map(|(_, spot)| spot).or_else(|| self.above(&walk))
    }

    /// Дорога тени от `from` до постройки — та, по которой выбран вход. Пусто — дороги нет. Обрыв
    /// записан клетка за клеткой: к далёкому полу внизу тень подходила бы к краю ползком.
    pub fn route(&mut self, from: Cell, target: Cell) -> Vec<Cell> {
        let walk = self.walk_back(target, Some(from), height(from, target));
        // Тень в воздухе: дорога начнётся там, куда она упадёт.
        let start = walk.find(from);
        let start = start.or_else(|| walk.find(self.below(from, SPAN_DOWN)?));
        let Some(mut at) = start else {
            return Vec::new();
        };
        let mut route = Vec::new();
        while at != 0 {
            let Step { cell, next, .. } = walk.steps[at];
            let Cell { x, y } = walk.steps[next].cell;
            route.push(cell);
            route.extend((cell.y..y).map(|y| Cell { x, y }));
            at = next;
        }
        route.push(target);
        route
    }

    /// Доходит ли тень снаружи отсюда до постройки.
    fn leads(&mut self, cell: Cell, target: Cell) -> bool {
        let walk = self.walk_back(target, None, height(cell, target));
        let place = walk.find(cell);
        place.is_some_and(|i| self.fits(&walk, &walk.steps[i]))
    }

    /// Лучшая клетка обхода, где тень может выйти.
    fn nearest(&mut self, walk: &Walk, checked: Option<Cell>) -> Option<Cell> {
        let target = walk.target;
        let mut best = None;
        for step in &walk.steps {
            let cell = step.cell;
            let (aside, above) = gap(cell, target);
            // На той же высоте вход лучше: по ступенькам и обрывам тень доходит не всегда.
            let rank = (aside + above).max(step.count) + above.min(STEEP) * 8;
            let worse = i32::from(is_same_way(cell, checked, target)) * 2
                + i32::from(!self.is_under_sky(cell));
            let key = (worse, rank, cell.y, cell.x);
            // Годится ли клетка, узнаём последним: обойти пещеру вокруг неё дороже всего остального.
            if best.is_none_or(|(known, _)| key < known) && self.fits(walk, step) {
                best = Some((key, cell));
            }
        }
        best.map(|(_, cell)| cell)
    }

    fn fits(&mut self, walk: &Walk, &Step { cell, count, .. }: &Step) -> bool {
        let (aside, above) = gap(cell, walk.target);
        if self.is_door(cell) || !self.is_floor(cell) || aside + above < 2 {
            return false;
        }
        if self.is_under_sky(cell) {
            return true;
        }
        // Пешая дорога из пещеры выходит не всегда: двор на уступе снизу не достать. Тень появляется на
        // том же уступе.
        count >= ROOFED_STEPS
            && match self.place(cell) {
                Place::Room => false,
                Place::Yard => walk.far,
                Place::Cave => true,
            }
    }

    /// Ходит тень по полу, запрыгивает на [`LEAP`] клеток, спрыгивает с любой высоты. Дошли до `upto` —
    /// хватит. `high` — на сколько клеток вверх смотреть.
    fn walk_back(&mut self, target: Cell, upto: Option<Cell>, high: i32) -> Walk {
        let (top, bottom) = (target.y - high, target.y + SPAN_DOWN);
        let mut lid = target.y;
        while lid > top
            && !self.is_wall(Cell {
                y: lid - 1,
                ..target
            })
        {
            lid -= 1;
        }
        let mut walk = Walk::new(target, top, bottom);
        walk.add(Step {
            cell: target,
            count: 0,
            next: 0,
            lid,
        });
        // Постройка висит: до неё допрыгивают с пола под ней.
        if let Some(cell) = self.below(target, LEAP).filter(|&low| low != target) {
            walk.add(Step {
                cell,
                count: 1,
                next: 0,
                lid,
            });
        }
        let mut columns = BTreeMap::new();
        let mut at = 0;
        while at < walk.steps.len() && !upto.is_some_and(|cell| walk.has(cell)) {
            let Step {
                cell, count, lid, ..
            } = walk.steps[at];
            // Ствол выше окна — ход наверх, до которого обход не достал.
            if lid == top && top > 0 {
                walk.tall = true;
                walk.far |= !self.is_under_sky(cell);
            }
            for x in [cell.x - 1, cell.x + 1] {
                let gaps = columns
                    .entry(x)
                    .or_insert_with(|| self.gaps(x, top, bottom));
                for &(high, y) in gaps.iter() {
                    // Сверху спрыгивает, если свободно над этой клеткой, снизу запрыгивает, если
                    // свободно над той.
                    let is_open = if y < cell.y {
                        y >= lid
                    } else {
                        y - cell.y <= LEAP && high <= cell.y
                    };
                    let from = Cell { x, y };
                    if !is_open || walk.has(from) {
                        continue;
                    }
                    if (x - target.x).abs() > SPAN_X {
                        walk.far = true;
                        continue;
                    }
                    walk.add(Step {
                        cell: from,
                        count: count + 1,
                        next: at,
                        lid: high,
                    });
                }
            }
            at += 1;
        }
        walk
    }

    /// Просветы столбца сверху вниз, только с полом: верхняя клетка и клетка над полом.
    fn gaps(&mut self, x: i32, top: i32, bottom: i32) -> Vec<(i32, i32)> {
        // Выше крыши — небо. Ноль — край мира, там не стоят.
        let roof = self.roof(x);
        let mut high = (roof > top.max(0)).then_some(top);
        let mut gaps = Vec::new();
        for y in top.max(roof)..=bottom + 1 {
            if !self.is_wall(Cell { x, y }) {
                high = high.or(Some(y));
            } else if let Some(high) = high.take().filter(|&high| high < y) {
                gaps.push((high, y - 1));
            }
        }
        gaps
    }

    /// Ближайшее место снаружи, до которого от постройки не достать и сквозь стену: земля над норой.
    /// Туда, откуда дорога есть, тень не ставим: вход там уже не подошёл, он слишком близко.
    fn above(&mut self, walk: &Walk) -> Option<Cell> {
        let target = walk.target;
        for aside in 0..=SPAN_X {
            for x in [target.x + aside, target.x - aside] {
                let mut best: Option<Cell> = None;
                for (_, y) in self.gaps(x, 0, target.y + SPAN_DOWN) {
                    let spot = Cell { x, y };
                    let far = |cell: Cell| gap(cell, target).1;
                    let is_nearer = best.is_none_or(|known| far(spot) < far(known));
                    let is_free = !walk.has(spot) && !self.is_door(spot);
                    if is_nearer && is_free && self.is_outside(spot) {
                        best = Some(spot);
                    }
                }
                if best.is_some() {
                    return best;
                }
            }
        }
        None
    }

    /// Клетка над полом не ниже чем на `limit` клеток под этой. `None` — она в стене или пола нет.
    fn below(&self, Cell { x, y }: Cell, limit: i32) -> Option<Cell> {
        let mut rows = y..=y + limit;
        let low = rows.find(|&y| self.is_wall(Cell { x, y }) || self.is_wall(Cell { x, y: y + 1 }));
        let low = low.map(|y| Cell { x, y });
        low.filter(|&cell| !self.is_wall(cell))
    }

    fn roof(&mut self, x: i32) -> i32 {
        if let Some(&roof) = self.roofs.get(&x) {
            return roof;
        }
        let mut rows = 0..HEIGHT as i32;
        let roof = rows.find(|&y| self.is_wall(Cell { x, y }));
        let roof = roof.unwrap_or(HEIGHT as i32);
        self.roofs.insert(x, roof);
        roof
    }

    /// Нет крыши: выше в этом столбце ни одной стены.
    fn is_under_sky(&mut self, cell: Cell) -> bool {
        cell.y < self.roof(cell.x)
    }

    fn is_outside(&mut self, cell: Cell) -> bool {
        self.is_under_sky(cell) || self.place(cell) != Place::Room
    }

    /// Под небом заливка не идёт, иначе дом с дыркой в крыше считался бы пещерой.
    fn place(&mut self, cell: Cell) -> Place {
        let mut place = Place::Room;
        let mut seen = BTreeSet::from([cell]);
        let mut queue = vec![cell];
        let mut at = 0;
        while let Some(&here) = queue.get(at) {
            at += 1;
            if let Some(&known) = self.places.get(&here) {
                place = known;
                break;
            }
            if at > ROOM_MAX {
                place = Place::Cave;
                break;
            }
            for (dx, dy) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
                let next = Cell {
                    x: here.x + dx,
                    y: here.y + dy,
                };
                // Дверь делит комнату и двор и открытой.
                if !seen.insert(next) || self.is_wall(next) || self.is_door(next) {
                    continue;
                }
                if self.is_under_sky(next) {
                    place = Place::Yard;
                } else {
                    queue.push(next);
                }
            }
        }
        self.places
            .extend(queue.into_iter().map(|here| (here, place)));
        place
    }

    fn is_floor(&self, cell: Cell) -> bool {
        let Cell { x, y } = cell;
        !self.is_wall(cell) && self.is_wall(Cell { x, y: y + 1 })
    }

    /// Стена для тени — и закрытая дверь, и шлюз, и край мира. Открыт он только сверху.
    fn is_wall(&self, cell: Cell) -> bool {
        let is_inside = (0..WIDTH as i32).contains(&cell.x) && cell.y < HEIGHT as i32;
        !is_inside || self.paths.is_solid(cell)
    }

    fn is_door(&self, Cell { x, y }: Cell) -> bool {
        let is_inside = (0..WIDTH as i32).contains(&x) && (0..HEIGHT as i32).contains(&y);
        is_inside && DOORS.contains(&Tile(self.tiles[y as usize * WIDTH + x as usize]))
    }
}
