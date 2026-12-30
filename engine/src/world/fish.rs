//! Рыба в водоёмах (scripts/world/fishery.gd): живой запас, который размножается сам. Быстрее всего
//! он растёт в наполовину полном озере, а в пустом расти некому: выловил всё — ждёшь долго, оставил
//! расти — ловишь каждый день. Озеро мира держит двенадцать рыб, свой пруд — по рыбе на две клетки
//! воды. Запас лежит в файле мира.

mod hand;
mod life;

pub use life::{Critter, Critters, Label};

use super::{building::is_fair_neighbor, GameWorld, Pace, STEP};
use crate::{
    catalog::{
        balance::{
            DAY_LENGTH, FISH_CELLS_PER, FISH_COME, FISH_GROWTH, FISH_LAKE_CAP, FISH_LAKE_START,
            FISH_MIN, FISH_POND_CAP, NIGHT_END, NIGHT_START, PLAY_CYCLE, POND_FEED_K,
            POND_MIN_CELLS, ROD_BITE, ROD_BITE_K, ROD_SHARE, ROD_TRIP, WORKER_PAY,
        },
        Tile,
    },
    cells::{Cells, WATER_FULL},
    godot::Variant,
    math::floor,
    state::State,
    worldgen::{Area, Cell, Lake},
};
use alloc::{format, string::String, vec, vec::Vec};
use core::mem::take;

/// Столько клеток воды просматриваем, когда узнаём водоём. Больше — это «море», оно делится на участки
/// такой ширины.
const SPREAD: usize = 160;
const SEA: i32 = 64;
const SIDES: [(i32, i32); 4] = [(1, 0), (-1, 0), (0, 1), (0, -1)];
/// Рыба подрастает раз в столько секунд.
const GROWS: f64 = 2.;
/// Пока котика не было, она растёт шагами не длиннее стольких секунд.
const LEAP: f64 = 30.;
/// Больше водоёмов файл не помнит.
const MOST: usize = 256;
/// На столько рядов ниже дна ещё ищем осевшую воду озера.
const BELOW: i32 = 3;

/// Водоём и рыба в нём (запись `Game.waters`).
#[derive(Clone, Copy, Debug, PartialEq, State)]
pub struct Water {
    /// Клетка воды, по которой его узнают.
    pub cell: Cell,
    /// Номер озера мира. `None` — свой пруд.
    pub lake: Option<usize>,
    /// Сколько рыбы. Дробная часть подрастает.
    pub fish: f64,
    /// Сколько её тут живёт самое большее. Ноль — мелко.
    pub cap: i32,
    /// Сколько клеток воды, но не больше [`SPREAD`].
    pub cells: i32,
    /// Сколько секунд рыба ещё сыта: сытая растёт вдвое быстрее.
    pub fed: f64,
    /// Кто оживил пруд. Озёра ничьи.
    pub owner: Option<i64>,
    /// Куда воду озера сбросил атомный взрыв.
    pool: Option<Area>,
}

/// Все водоёмы, о которых помнит мир.
#[derive(Clone, Debug, Default, PartialEq, State)]
pub struct Waters {
    pub list: Vec<Water>,
    /// Для какого мира озёра заселены: сид и край.
    key: String,
    is_settled: bool,
    /// Сколько секунд рыба не росла.
    wait: f64,
}

fn key(seed: i64, biome: &str) -> String {
    format!("{seed}:{biome}")
}

fn capacity(cells: i32, is_wild: bool) -> i32 {
    if cells < POND_MIN_CELLS {
        0
    } else if is_wild {
        FISH_LAKE_CAP
    } else {
        FISH_POND_CAP.min(cells / FISH_CELLS_PER)
    }
}

/// Сколько рыбы держит озеро с этим номером. У лужи двора предел свой.
fn lake_cap(lakes: &[Lake], number: usize) -> i32 {
    let lake = lakes.get(number);
    lake.map_or(0, |lake| lake.fish.unwrap_or(FISH_LAKE_CAP))
}

/// Сколько рыбы прибавится за столько секунд.
fn growth(fish: f64, cap: i32, seconds: f64) -> f64 {
    if cap <= 0 || fish <= 0. {
        return 0.;
    }
    FISH_GROWTH * fish * (1. - fish / f64::from(cap)) * seconds / DAY_LENGTH
}

/// Сколько секунд рыбак ловит одну рыбу: за световой день — половину того, что есть.
pub fn worker_trip(fish: f64) -> f64 {
    let day = DAY_LENGTH * (NIGHT_START - NIGHT_END);
    (day / (ROD_SHARE * fish).max(0.01)).clamp(ROD_TRIP[0], ROD_TRIP[1])
}

/// Через сколько секунд клюнет у героя: чем больше рыбы, тем скорее. `luck` — случай от нуля до
/// единицы.
pub fn bite_time(fish: f64, luck: f64) -> f64 {
    let base = (ROD_BITE_K / fish.max(1.)).clamp(ROD_BITE[0], ROD_BITE[1]);
    base * (0.7 + (1.3 - 0.7) * luck.clamp(0., 1.))
}

/// Сколько рыбок за смену ловят столько рыбаков, когда запас уже установился. Меньше двух не клюёт —
/// тогда ловится ровно прирост у этого порога.
fn shift_catch(cap: i32, fishers: i32) -> f64 {
    if cap <= 0 || fishers <= 0 {
        return 0.;
    }
    let (cap, fishers) = (f64::from(cap), f64::from(fishers));
    let stock = (cap * (1. - ROD_SHARE * fishers / FISH_GROWTH)).max(0.);
    if stock < FISH_MIN {
        (FISH_GROWTH * FISH_MIN * (1. - FISH_MIN / cap)).max(0.)
    } else {
        ROD_SHARE * fishers * stock
    }
}

/// Сколько вёдер воды долить в пруд, чтобы рыбак приносил рыбку сверх зарплаты. Ноль — хватает.
pub fn buckets_short(cap: i32) -> i32 {
    let feeds = |&cap: &i32| shift_catch(cap, 1) >= f64::from(WORKER_PAY) + 0.999;
    let need = (cap..FISH_POND_CAP).find(feeds);
    (need.unwrap_or(FISH_POND_CAP.max(cap)) - cap) * FISH_CELLS_PER
}

/// Клетки воды, которые сходятся с этой, в порядке обхода.
fn flood(cells: &Cells, from: Cell) -> Vec<Cell> {
    let mut pool = vec![from];
    let mut next = 0;
    while next < pool.len() {
        let Cell { x, y } = pool[next];
        next += 1;
        for (dx, dy) in SIDES {
            if pool.len() >= SPREAD {
                return pool;
            }
            let near = Cell {
                x: x + dx,
                y: y + dy,
            };
            if is_water(cells, near) && !pool.contains(&near) {
                pool.push(near);
            }
        }
    }
    pool
}

fn is_water(cells: &Cells, Cell { x, y }: Cell) -> bool {
    cells.tile(x, y) == Tile::WATER.0
}

/// Клетка, по которой узнают участок «моря».
fn sea_mark(from: Cell) -> Cell {
    Cell {
        x: from.x / SEA * SEA,
        y: 0,
    }
}

/// Лишний ли в воде последний рыбак: без него ловят почти столько же.
pub(super) fn is_crowded(cap: i32, fishers: i32) -> bool {
    let gain = shift_catch(cap, fishers) - shift_catch(cap, fishers - 1);
    fishers > 1 && gain < f64::from(WORKER_PAY)
}

/// «рыбы 8 из 12».
pub(super) fn stock(fish: i32, cap: i32) -> String {
    format!("рыбы {fish} из {cap}")
}

impl Water {
    /// Пруд, в котором ещё никого нет.
    fn empty(cell: Cell) -> Self {
        Self {
            cell,
            lake: None,
            fish: 0.,
            cap: 0,
            cells: 0,
            fed: 0.,
            owner: None,
            pool: None,
        }
    }

    fn read(saved: &Variant) -> Option<Self> {
        let Variant::Vector2i([x, y]) = *saved.get("cell")? else {
            return None;
        };
        let lake = usize::try_from(saved.int("wild", -1)).ok();
        let most = f64::from(FISH_POND_CAP);
        let pool = match saved.get("pool") {
            Some(&Variant::Rect2i([x, y, w, h])) if w > 0 && h > 0 => Some(Area { x, y, w, h }),
            _ => None,
        };
        Some(Self {
            cell: Cell { x, y },
            lake,
            // Рыбы бывает и больше предела: пруд обмелел, а лишняя ещё не ушла.
            fish: saved.float("fish", 0.).clamp(0., most),
            cap: saved.int("cap", 0).clamp(0, FISH_POND_CAP.into()) as i32,
            cells: saved.int("cells", 0).clamp(0, SPREAD as i64) as i32,
            fed: saved.float("fed", 0.).max(0.),
            owner: Some(saved.int("owner", -1)).filter(|&owner| owner >= 0),
            pool: pool.filter(|_| lake.is_some()),
        })
    }

    fn save(&self) -> Variant {
        let mut file = Variant::Nil;
        file.set("cell", self.cell);
        file.set("wild", self.lake.map_or(-1, |lake| lake as i64));
        file.set("fish", self.fish);
        file.set("cap", self.cap);
        file.set("cells", self.cells);
        file.set("fed", self.fed);
        file.set("owner", self.owner.unwrap_or(-1));
        let pool = |Area { x, y, w, h }| Variant::Rect2i([x, y, w, h]);
        file.set_or_drop("pool", self.pool.map(pool));
        file
    }

    /// Сколько целых рыб тут видно. Те, кому стало тесно, вот-вот уйдут и в счёт уже не идут.
    pub fn count(&self) -> i32 {
        floor(self.fish + 0.001).min(self.cap)
    }

    /// Клюёт ли. Последних не поймать: им надо размножиться.
    pub fn bites(&self) -> bool {
        self.cap > 0 && self.fish >= FISH_MIN
    }

    /// Выловить рыбу. `false` — не клюёт.
    pub(super) fn catch(&mut self) -> bool {
        let caught = self.bites();
        if caught {
            self.fish -= 1.;
        }
        caught
    }

    /// Выпустить столько мальков. `false` — ни одному нет места.
    pub(super) fn release(&mut self, count: i32) -> bool {
        let room = floor(f64::from(self.cap) - self.fish).max(0);
        let count = count.min(room);
        self.fish += f64::from(count);
        count > 0
    }

    /// Кто оживил пустой пруд, тот ему и хозяин (`Fishery.claim`). Мальки в живой — подарок, а озёра ничьи.
    fn claim(&mut self, uid: i64) {
        if self.lake.is_none() && self.owner.is_none() {
            self.owner = Some(uid);
        }
    }

    /// Рыба прожила столько секунд. `false` — пруд опустел, и запись ему больше не нужна.
    fn grow(&mut self, lakes: &[Lake], seconds: f64) -> bool {
        match self.lake {
            None if self.fish <= 0. => return false,
            None => {}
            Some(lake) => {
                // В старых файлах озеру записан предел отколовшейся лужицы.
                if self.cap <= 0 {
                    self.cap = lake_cap(lakes, lake);
                }
                // Озеро не умирает: выловили всех — приплывут новые.
                if self.cap > 0 && self.fish < 1. {
                    self.fish += FISH_COME * seconds / DAY_LENGTH;
                }
            }
        }
        let cap = f64::from(self.cap);
        if self.fish > cap {
            // Обмелело — лишняя рыба уходит не разом: воды ещё можно долить.
            self.fish = cap.max(self.fish - f64::from(FISH_POND_CAP) * seconds / DAY_LENGTH);
        } else if self.cap > 0 {
            let speed = if self.fed > 0. { POND_FEED_K } else { 1. };
            self.fed = (self.fed - seconds).max(0.);
            self.fish = cap.min(self.fish + growth(self.fish, self.cap, seconds) * speed);
        }
        true
    }
}

impl Waters {
    /// Запас из раздела игры. Файл старше рыбалки его не помнит, и озёра заселятся заново.
    pub(super) fn read(game: &Variant, seed: i64, biome: &str) -> Self {
        let known = match game.get("waters") {
            Some(_) => game.text("waters_key", "").into(),
            None => String::new(),
        };
        let list = game.list("waters").iter().filter_map(Water::read);
        Self {
            list: list.take(MOST).collect(),
            is_settled: known == key(seed, biome),
            key: known,
            wait: 0.,
        }
    }

    /// Рыба подрастает по часам всей игры: перелёт отсчёт не сбивает.
    pub(super) fn keep_pace(&mut self, old: &Self) {
        self.wait = old.wait;
    }

    pub(super) fn save(&self, game: &mut Variant) {
        game.set(
            "waters",
            self.list.iter().map(Water::save).collect::<Variant>(),
        );
        game.set("waters_key", self.key.as_str());
    }
}

impl Waters {
    /// Где сейчас вода этого озера: его чаша или воронка, куда её сбросил взрыв (`Fishery.place`).
    fn lake_place(&self, lakes: &[Lake], number: usize) -> Option<Area> {
        let lake = lakes.get(number)?;
        let mut waters = self.list.iter().filter(|_| self.is_settled);
        let moved = waters.find_map(|water| water.pool.filter(|_| water.lake == Some(number)));
        Some(moved.unwrap_or(lake.area()))
    }

    /// Какая вода считается этим озером: его чаша с запасом в клетку по краям и ко дну и место, где
    /// вода теперь.
    fn lake_zones(&self, lakes: &[Lake], number: usize) -> Option<[Area; 2]> {
        let Area { x, y, w, h } = lakes.get(number)?.area();
        let bowl = Area {
            x: x - 1,
            y: y - 1,
            w: w + 2,
            h: h + 4,
        };
        Some([bowl, self.lake_place(lakes, number)?])
    }

    /// Место в списке у озера, в котором лежат эти клетки.
    fn lake(&self, lakes: &[Lake], cells: &Cells, pool: &[Cell]) -> Option<usize> {
        let is_its = |water: &Water| {
            let zones = water.lake.and_then(|number| self.lake_zones(lakes, number));
            let Some(zones) = zones else { return false };
            // Воду озера перенёс взрыв: озеро там, где его якорь, а лужица рядом в воронке — не озеро.
            if water.pool.is_some() && is_water(cells, water.cell) {
                return pool.contains(&water.cell);
            }
            let inside = |cell: &Cell| zones.iter().any(|zone| zone.contains(cell.x, cell.y));
            pool.iter().any(inside)
        };
        self.list.iter().position(is_its)
    }

    /// Место в списке у своего пруда с этими клетками. `from` — одна из них.
    fn pond(&self, cells: &Cells, pool: &[Cell], from: Cell) -> Option<usize> {
        let is_sea = pool.len() >= SPREAD;
        let known = |water: &Water| {
            let anchored = if is_sea {
                water.cell == sea_mark(from)
            } else {
                pool.contains(&water.cell)
            };
            water.lake.is_none() && anchored
        };
        // Клетку, по которой пруд узнавали, вычерпали — это всё тот же пруд.
        let drained = |water: &Water| {
            let Cell { x, y } = water.cell;
            let near = |(dx, dy): (i32, i32)| {
                [1, 2].into_iter().any(|far| {
                    pool.contains(&Cell {
                        x: x + dx * far,
                        y: y + dy * far,
                    })
                })
            };
            !is_sea
                && water.lake.is_none()
                && !is_water(cells, water.cell)
                && SIDES.into_iter().any(near)
        };
        let found = self.list.iter().position(known);
        found.or_else(|| self.list.iter().position(drained))
    }

    /// Чей пруд в этой клетке — из закрытых `shut`, где записаны их места в списке и хозяева.
    pub(super) fn keeper(
        &self,
        shut: &[(usize, i64)],
        lakes: &[Lake],
        cells: &Cells,
        at: Cell,
    ) -> Option<i64> {
        if shut.is_empty() || !is_water(cells, at) {
            return None;
        }
        let pool = flood(cells, at);
        if self.lake(lakes, cells, &pool).is_some() {
            return None;
        }
        let pond = self.pond(cells, &pool, at)?;
        let mut shut = shut.iter().filter(|(place, _)| *place == pond);
        shut.next().map(|&(_, owner)| owner)
    }
}

impl GameWorld {
    /// Заселить озёра нового мира на две трети. Лужа двора полна: первую рыбку ловят в первую минуту.
    pub(super) fn settle_waters(&mut self) {
        if self.waters.is_settled {
            return;
        }
        let lakes = &self.land.lakes;
        let settle = |(number, lake): (usize, &Lake)| {
            let cap = lake_cap(lakes, number);
            let is_puddle = lake.fish.is_some();
            Water {
                lake: Some(number),
                fish: f64::from(cap) * if is_puddle { 1. } else { FISH_LAKE_START },
                cap,
                cells: if is_puddle {
                    lake.w * lake.depth
                } else {
                    SPREAD as i32
                },
                ..Water::empty(Cell {
                    x: lake.x + lake.w / 2,
                    y: lake.y,
                })
            }
        };
        self.waters.list = lakes.iter().enumerate().map(settle).collect();
        self.waters.key = key(self.land.seed, self.land.biome.id());
        self.waters.is_settled = true;
    }

    /// Рыба во всех водоёмах растёт раз в две секунды. Смена бывает и длиннее суток игры, а
    /// вырастает за неё столько же.
    pub(super) fn grow_fish(&mut self) {
        self.waters.wait += STEP;
        if self.waters.wait < GROWS {
            return;
        }
        let mut seconds = take(&mut self.waters.wait);
        if self.clock.pace == Pace::Game {
            seconds = seconds * DAY_LENGTH / PLAY_CYCLE;
        }
        self.settle_waters();
        let lakes = &self.land.lakes;
        self.waters
            .list
            .retain_mut(|water| water.grow(lakes, seconds));
    }

    /// Котика не было столько секунд, а рыба росла. Прирост тем меньше, чем её больше, поэтому шаги тут
    /// короткие (`Away._pass`).
    pub(super) fn pass_waters(&mut self, seconds: f64) {
        let steps = -floor(-seconds / LEAP).min(-1);
        let lakes = &self.land.lakes;
        for _ in 0..steps {
            let grows = |water: &mut Water| water.grow(lakes, seconds / f64::from(steps));
            self.waters.list.retain_mut(grows);
        }
    }

    /// Взрыв перелил воду из одних клеток в другие, и рыба ушла с ней (`Fishery.moved`).
    pub(super) fn move_fish(&mut self, from: &[(Cell, u8)], to: &[Cell]) {
        self.settle_waters();
        let Some(&first) = to.first() else {
            return;
        };
        let columns = to.iter().map(|cell| cell.x);
        let rows = to.iter().map(|cell| cell.y);
        let (left, top) = (
            columns.clone().fold(first.x, i32::min),
            rows.clone().fold(first.y, i32::min),
        );
        let pool = Area {
            x: left,
            y: top,
            w: columns.fold(first.x, i32::max) - left + 1,
            h: rows.fold(first.y, i32::max) - top + 1,
        };
        for i in 0..self.waters.list.len() {
            let water = self.waters.list[i];
            let Some(lake) = water.lake else {
                if from.iter().any(|&(cell, _)| cell == water.cell) {
                    self.waters.list[i].cell = first;
                }
                continue;
            };
            let zones = self.lake_zones(lake);
            let was_there = zones.is_some_and(|zones| {
                let holds =
                    |&(Cell { x, y }, _): &(Cell, u8)| zones.iter().any(|z| z.contains(x, y));
                from.iter().any(holds)
            });
            if was_there {
                let water = &mut self.waters.list[i];
                (water.pool, water.cell) = (Some(pool), first);
                self.critters.follow(lake, to);
            }
        }
    }

    /// Сколько рыбы во всех водоёмах.
    pub(super) fn count_fish(&self) -> f64 {
        self.waters.list.iter().map(|water| water.fish).sum()
    }

    pub(super) fn is_water(&self, cell: Cell) -> bool {
        is_water(&self.cells, cell)
    }

    /// Где сейчас вода этого озера: его чаша или воронка, куда её сбросил взрыв (`Fishery.place`).
    pub(super) fn lake_place(&self, number: usize) -> Option<Area> {
        self.waters.lake_place(&self.land.lakes, number)
    }

    /// Верхний ряд воды этого озера сейчас. Он ниже, чем на карте, если вода ушла в подкоп или осела в
    /// воронке. Плёнка в пару клеток и вода под сводом — не он: в нём от `wide` клеток, с одной стороны
    /// берег, а сверху воздух.
    pub(super) fn lake_surface(&self, number: usize, wide: i32) -> Option<Area> {
        let Area { x, y, w, h } = self.lake_place(number)?;
        let tile = |x, y| Tile(self.cells.tile(x, y));
        let is_wet = |x, y| matches!(tile(x, y), Tile::WATER | Tile::ICE);
        let is_ground = |x, y| !is_wet(x, y) && self.cells.solid(tile(x, y).0);
        let row = |(x, y): (i32, i32)| {
            let edge = |side: i32| {
                let mut way = (1..SEA).map(|step| x + side * step);
                way.find(|&x| !is_wet(x, y)).unwrap_or(x + side * SEA)
            };
            let (left, right) = (edge(-1), edge(1));
            let has_bank = is_ground(left, y) || is_ground(right, y);
            let is_open = |x: i32| !is_wet(x, y - 1) && !is_ground(x, y - 1);
            let w = right - left - 1;
            let fits = w >= wide && has_bank && (left + 1..right).any(is_open);
            fits.then_some(Area {
                x: left + 1,
                y,
                w,
                h: 1,
            })
        };
        let cells = (y..y + h + BELOW).flat_map(|y| (x - 1..=x + w).map(move |x| (x, y)));
        cells.filter(|&(x, y)| is_wet(x, y)).find_map(row)
    }

    fn lake_zones(&self, number: usize) -> Option<[Area; 2]> {
        self.waters.lake_zones(&self.land.lakes, number)
    }

    /// Озеро, в котором стоит клетка или до которого от неё не дальше `margin` клеток.
    pub(super) fn lake_at(&self, Cell { x, y }: Cell, margin: i32) -> Option<usize> {
        let mut lakes = 0..self.land.lakes.len();
        lakes.find(|&number| {
            let near = |zone: &Area| {
                let zone = Area {
                    x: zone.x - margin,
                    y: zone.y - margin,
                    w: zone.w + margin * 2,
                    h: zone.h + margin * 2,
                };
                zone.contains(x, y)
            };
            self.lake_zones(number)
                .is_some_and(|zones| zones.iter().any(near))
        })
    }

    fn lake_water(&mut self, number: usize) -> Option<&mut Water> {
        self.settle_waters();
        let mut waters = self.waters.list.iter_mut();
        waters.find(|water| water.lake == Some(number))
    }

    /// Водоём этой клетки в [`Waters::list`]: сколько в нём теперь воды и рыбы (`Fishery.body_at`).
    /// `None` — тут не вода или лужица, которая откололась от озера: рыба осталась в нём.
    pub(super) fn water_body(&mut self, cell: Cell) -> Option<usize> {
        self.settle_waters();
        if !self.is_water(cell) {
            return None;
        }
        let pool = flood(&self.cells, cell);
        let is_sea = pool.len() >= SPREAD;
        // Клетки считаем по объёму: тонкая плёнка на широком дне — не пруд.
        let level = |&Cell { x, y }: &Cell| i32::from(self.cells.water_at(x, y));
        let volume: i32 = pool.iter().map(level).sum();
        let cells = if is_sea {
            SPREAD as i32
        } else {
            volume / i32::from(WATER_FULL)
        };
        let lake = self.waters.lake(&self.land.lakes, &self.cells, &pool);
        let i = lake.unwrap_or_else(|| self.pond_of(cell, &pool, is_sea));
        let number = self.waters.list[i].lake;
        let puddle = number.and_then(|number| self.land.lakes.get(number)?.fish);
        let cap = match puddle {
            Some(own) => own * i32::from(cells > 0),
            None => capacity(cells, number.is_some() || is_sea),
        };
        if number.is_some() && cap <= 0 {
            return None;
        }
        let water = &mut self.waters.list[i];
        (water.cells, water.cap) = (cells, cap);
        Some(i)
    }

    /// Свой пруд, в котором кто-то развёл рыбу: ей нужна вода (`MixSneeze._fish_pond`).
    pub(super) fn is_fish_pond(&mut self, cell: Cell) -> bool {
        let water = self.water_body(cell).map(|i| self.waters.list[i]);
        water.is_some_and(|water| water.lake.is_none() && water.owner.is_some())
    }

    /// Запись своего пруда. Нет её — завести: в новом пруду пусто.
    fn pond_of(&mut self, cell: Cell, pool: &[Cell], is_sea: bool) -> usize {
        let found = self.waters.pond(&self.cells, pool, cell);
        let i = found.unwrap_or(self.waters.list.len());
        if i == self.waters.list.len() {
            let anchor = if is_sea { sea_mark(cell) } else { cell };
            self.waters.list.push(Water::empty(anchor));
        }
        let water = &mut self.waters.list[i];
        if !is_sea && !pool.contains(&water.cell) {
            water.cell = cell;
        }
        i
    }

    // ------------------------------------------------------------------ ХОЗЯИН ПРУДА

    /// Чей это пруд, если рыбаку он закрыт (`NetLapse.pond_locked`): ловит в нём тот, кто его оживил, и друзья его
    /// хозяйства. В своей игре с друзьями — тоже, а когда котик один, хозяев у прудов нет. У соседей по ярмарке пруд
    /// свой всегда.
    pub(super) fn pond_keeper(&self, water: &Water, fisher: Option<i64>) -> Option<i64> {
        let owner = water.owner.filter(|_| water.lake.is_none())?;
        // Ноль — это хозяин мира, а на сервере хозяина нет.
        let is_kept = if self.is_served() {
            owner > 0
        } else {
            self.is_open_to_friends()
        };
        let is_friend = fisher.is_some_and(|uid| self.may_take(owner, uid));
        let is_shut = is_fair_neighbor(owner) || is_kept && !is_friend;
        (fisher != Some(owner) && is_shut).then_some(owner)
    }

    /// Пруды, которые закрыты котику, чей ход: места в [`Waters::list`] и хозяева. Он один — закрытых нет, а двор
    /// соседа по ярмарке лапы и так не трогают.
    pub(super) fn shut_ponds(&self) -> Vec<(usize, i64)> {
        if !self.is_served() && !self.is_open_to_friends() {
            return Vec::new();
        }
        let ponds = self.waters.list.iter().enumerate();
        let shut = ponds.filter_map(|(i, water)| {
            let owner = self.pond_keeper(water, Some(self.uid))?;
            Some((i, owner))
        });
        shut.collect()
    }

    /// Чей это пруд (`NetLapse.pond_pack`).
    pub(super) fn pond_words(&self, owner: Option<i64>) -> String {
        match owner.map_or("", |owner| self.nick_by(owner)) {
            "" => "Этот пруд доступен только хозяину и его друзьям.".into(),
            name => format!("Пруд котика {name} доступен только хозяину и его друзьям."),
        }
    }

    /// Чем ответить лапам, которые взялись за чужой пруд. В клетке — его вода.
    pub fn foreign_pond_words(&self, water: Cell) -> String {
        let shut = self.shut_ponds();
        let owner = self
            .waters
            .keeper(&shut, &self.land.lakes, &self.cells, water);
        self.pond_words(owner)
    }

    /// Котик, чей ход, выпустил рыбу в пустой пруд. Хозяева у прудов бывают, только когда играют вместе.
    pub(super) fn claim_pond(&mut self, i: usize) {
        if self.is_served() || self.is_open_to_friends() {
            self.waters.list[i].claim(self.uid);
        }
    }
}
