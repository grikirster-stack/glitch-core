//! Рассвет: на лугах всходят деревья и колоски, в глубине отрастает руда
//! (`World.start_dawn_regrow`, `tick_dawn_regrow`). На глазах у котика ничего не прорастает. Рассветы,
//! которых он не видел, возвращают руду разом (`World.queue_rest_regrow`).

use super::{place, GameWorld};
use crate::{
    body::cell_of,
    catalog::balance::{
        ORE_REGROW_DEFICIT, ORE_REGROW_HERO_GAP, ORE_REGROW_MIN_DEPTH, ORE_REGROW_RATE,
        ORE_REGROW_SEEDS, TREE_REGROW_HERO_GAP, TREE_REGROW_PER_DAWN,
    },
    godot::{Dictionary, Variant},
    hero::Hero,
    rng::Rng,
    state::State,
    terrain::{
        tile::{AIR, COAL_ORE, COPPER_ORE, CRYSTAL_ORE, GRASS, IRON_ORE, STONE, SULFUR_ORE},
        HEIGHT, WIDTH,
    },
    worldgen::{Cell, PlantKind, SEA},
};
use alloc::{string::ToString, vec::Vec};

const W: i32 = WIDTH as i32;
const H: i32 = HEIGHT as i32;
/// Руда по очереди и с какой доли глубины она встречается.
const ORES: [(u8, f64); 5] = [
    (COAL_ORE, 0.03),
    (COPPER_ORE, 0.06),
    (IRON_ORE, 0.22),
    (CRYSTAL_ORE, 0.45),
    (SULFUR_ORE, 0.55),
];
/// Рядов карты за шаг: просмотр всего мира разом задержал бы кадр.
const ROWS: i32 = 6;
/// Столько мест пробует новая жила.
const TRIES: usize = 60;
const TREES: i64 = 0x5452_4545;
const WHEAT: i64 = 0x5748_4554;
/// Ближе стольких столбцов дерево к дереву не всходит.
const TREE_GAP: i32 = 6;
/// Меньше стольких кустиков колосков — рассвет добавляет один.
const WHEAT_KEPT: usize = 4;

/// Сколько клеток каждой руды положил в мир генератор и сколько рассветов её возвращали.
#[derive(Clone, Copy, Debug, Default, State)]
pub(super) struct Ores {
    initial: [i64; ORES.len()],
    dawns: i64,
}

impl Ores {
    /// Перепись только что созданного мира (`World._census_ores`).
    pub fn count(tiles: &[u8]) -> Self {
        Self {
            initial: ORES.map(|(ore, _)| amount(tiles, ore)),
            dawns: 0,
        }
    }

    /// То же из файла. Руды, которой в нём ещё нет, ждём столько, сколько её кладёт нынешний
    /// генератор. `self` — его перепись.
    pub fn restore(mut self, file: &Variant) -> Self {
        let saved = file.get("ore_initial").and_then(Variant::as_dictionary);
        for (initial, (ore, _)) in self.initial.iter_mut().zip(ORES) {
            let name = ore.to_string();
            let mut known = saved.into_iter().flat_map(|saved| &saved.0);
            let known = known.find(|(key, _)| key.as_str() == Some(&name));
            *initial = known.and_then(|(_, n)| n.as_int()).unwrap_or(*initial);
        }
        self.dawns = file.int("ore_regrow_dawns", 0);
        self
    }

    pub fn save(&self, file: &mut Variant) {
        let known = ORES.iter().zip(self.initial);
        let known = known.map(|(&(ore, _), n)| (ore.to_string().as_str().into(), n.into()));
        file.set(
            "ore_initial",
            Variant::Dictionary(Dictionary(known.collect())),
        );
        file.set("ore_regrow_dawns", self.dawns);
    }
}

/// С какой доли глубины встречается эта руда.
pub(super) fn vein_depth(tile: u8) -> f64 {
    let known = ORES.iter().find(|(ore, _)| *ore == tile);
    known.map_or(0.0, |&(_, depth)| depth)
}

fn amount(tiles: &[u8], ore: u8) -> i64 {
    tiles.iter().filter(|&&tile| tile == ore).count() as i64
}

/// Работа рассвета: какую руду возвращаем и до какого ряда досмотрели.
#[derive(State)]
pub(super) struct Regrowth {
    rng: Rng,
    ore: usize,
    row: i32,
    /// Камень у жил этой руды, который никто не видит.
    pool: Vec<usize>,
    /// Где котики были на рассвете.
    cats: Vec<(i32, i32)>,
    /// Рассветы, которых он не видел.
    missed: Option<Missed>,
}

/// Столько рассветов прошло без котика и столько клеток каждой руды за них вернулось.
#[derive(State)]
struct Missed {
    dawns: i64,
    grown: [i64; ORES.len()],
}

impl GameWorld {
    /// Начать возвращать руду. `key` — номер рассвета, от него случай.
    fn regrow(&mut self, key: i64, missed: Option<Missed>) {
        self.regrowth = Some(Regrowth {
            rng: Rng::new(self.land.seed.wrapping_add(key.wrapping_mul(100_003))),
            ore: 0,
            row: 0,
            pool: Vec::new(),
            cats: self.cats().map(|hero| cell_of(hero.position)).collect(),
            missed,
        });
    }

    /// Котика не было столько рассветов: руда возвращается за все сразу. `false` — возвращать нечего.
    pub(super) fn regrow_missed(&mut self, dawns: i32, key: i64) -> bool {
        let is_due = dawns > 0 && self.lacks_ore();
        if is_due {
            let missed = Missed {
                dawns: dawns.into(),
                grown: [0; ORES.len()],
            };
            self.regrow(key, Some(missed));
        }
        is_due
    }

    /// Какой-нибудь руды в мире меньше, чем положил генератор.
    pub(super) fn lacks_ore(&self) -> bool {
        let mut ores = ORES.iter().zip(self.ores.initial);
        ores.any(|(&(ore, _), initial)| amount(self.cells.tiles(), ore) < initial)
    }

    /// Рассвет. `met` — его встретили на лапах, а не проспали остаток ночи после гибели.
    pub(super) fn dawn(&mut self, met: bool) {
        self.rainbow.rest();
        let day = self.clock.day;
        self.regrow(day, None);
        self.sow_meadow(day);
        let is_met = met && self.cats().any(|hero| !hero.is_dead());
        if is_met {
            self.count("nights_survived", 1);
            self.each_cat(|world| {
                if !world.hero.is_dead() {
                    world.pay_dawn();
                    world.dawn_gift();
                }
            });
        }
        self.each_cat(|world| world.hero.quiet = world.hero.quiet.saturating_sub(1));
        // Итог хозяйства считают сразу за ярмаркой: двор входит в неё на том же рассвете. Говорят о нём последним.
        self.close_fair_shift(is_met);
        let mut farms = Vec::new();
        self.each_cat(|world| farms.push(world.close_farm_day()));
        if is_met && self.has_guests() {
            let mut farms = farms.iter_mut();
            self.each_cat(|world| {
                let guest = world.meet_worker();
                farms
                    .next()
                    .into_iter()
                    .for_each(|farm| farm.extend(guest.clone()));
            });
        }
        self.close_chronicle(day - 1);
        self.meet_guests();
        let mut farms = farms.into_iter();
        self.each_cat(|world| {
            world.said.extend(world.shop_news());
            world.said.extend(farms.next().into_iter().flatten());
        });
        self.sweep_farms();
        self.close_shift();
    }

    /// Всходы на лугах. `day` — номер рассвета.
    pub(super) fn sow_meadow(&mut self, day: i64) {
        self.sprout_trees(day);
        self.sprout_wheat(day);
    }

    /// Не на глазах ли у котиков этот столбец.
    fn is_far(&self, x: i32) -> bool {
        let far = |hero: &Hero| (cell_of(hero.position).0 - x).abs() >= TREE_REGROW_HERO_GAP;
        self.cats().all(far)
    }

    fn top(&self, x: i32) -> i32 {
        self.land.surface[x as usize].into()
    }

    /// До четырёх новых деревьев на траве в стороне от лагеря, деревни и других деревьев.
    fn sprout_trees(&mut self, day: i64) {
        let mut rng = Rng::new(self.land.seed ^ TREES ^ day.wrapping_mul(7919));
        let mut sown = 0;
        for _ in 0..80 {
            if sown == TREE_REGROW_PER_DAWN {
                break;
            }
            let x = rng.int(3, W - 4);
            let ground = self.top(x);
            let crowded = |world: &Self| {
                let mut tall = world
                    .plants
                    .iter()
                    .filter(|p| p.alive && p.kind.takes_dna());
                tall.any(|plant| (plant.stands().0 - x).abs() < TREE_GAP)
            };
            if self.cells.tile(x, ground) != GRASS
                || (x - W / 2).abs() <= 20
                || self.land.beside_village(x, 3)
                || !self.is_far(x)
                || crowded(self)
            {
                continue;
            }
            let kind = self.land.native(PlantKind::Sakura);
            let kind = if kind == PlantKind::Sakura {
                match f64::from(rng.randf()) {
                    roll if roll < 0.45 => PlantKind::Sakura,
                    roll if roll < 0.9 => PlantKind::Apple,
                    _ => PlantKind::Rubber,
                }
            } else {
                kind
            };
            let cell = Cell { x, y: ground - 1 };
            if self.check_meadow(kind, cell).is_ok() {
                self.sprout(kind, cell, 0, "");
                sown += 1;
            }
        }
    }

    /// Колоски можно срезать под корень все до одного, поэтому рассвет возвращает их сам.
    fn sprout_wheat(&mut self, day: i64) {
        let wild = &self.land.wild;
        if !wild.is_empty() && !wild.contains(&PlantKind::Wheat) {
            return;
        }
        let alive = self.plants.iter().filter(|plant| plant.alive);
        let taken: Vec<i32> = alive.clone().map(|plant| plant.stands().0).collect();
        if alive.filter(|p| p.kind == PlantKind::Wheat).count() >= WHEAT_KEPT {
            return;
        }
        let mut rng = Rng::new(self.land.seed ^ WHEAT ^ day.wrapping_mul(7919));
        for _ in 0..80 {
            let x = rng.int(6, W - 7);
            if !self.is_patch(x, &taken) || !self.is_far(x) {
                continue;
            }
            let cell = Cell {
                x,
                y: self.top(x) - 1,
            };
            if self.check_meadow(PlantKind::Wheat, cell).is_ok() {
                self.sprout(PlantKind::Wheat, cell, 0, "");
                return;
            }
        }
    }

    /// Ровная трава под открытым небом не у лагеря, не в деревне и не на мостовой
    /// (`World._pie_plant_spot`). `taken` — столбцы других растений.
    fn is_patch(&self, x: i32, taken: &[i32]) -> bool {
        let ground = self.top(x);
        let level = |c: i32| {
            let y = self.top(c);
            (y - ground).abs() <= 1 && self.cells.tile(c, y - 1) == AIR
        };
        (x - W / 2).abs() > 26
            && !self.land.beside_village(x, 5)
            && !self.land.is_paved(x)
            && ground <= SEA
            && self.cells.tile(x, ground) == GRASS
            && taken.iter().all(|other| (other - x).abs() >= 3)
            && (x - 1..=x + 1).all(level)
            && self.has_room(Cell { x, y: ground }, 2)
    }

    /// Следующие ряды карты, а когда они кончились — сама руда.
    pub(super) fn regrow_ores(&mut self) {
        let Some(mut work) = self.regrowth.take() else {
            return;
        };
        let (ore, _) = ORES[work.ore];
        let rows = work.row..(work.row + ROWS).min(H - 3);
        work.row = rows.end;
        for y in rows {
            for x in 0..W {
                let beside = [(x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)];
                let mut beside = beside.into_iter();
                if self.cells.tile(x, y) == STONE
                    && y - self.top(x) > ORE_REGROW_MIN_DEPTH
                    && beside.any(|(x, y)| self.cells.tile(x, y) == ore)
                    && self.is_unseen(x, y, &work.cats)
                {
                    work.pool.push(super::index(Cell { x, y }));
                }
            }
        }
        if work.row == H - 3 {
            let grown = self.return_ore(&mut work);
            if let Some(missed) = &mut work.missed {
                missed.grown[work.ore] = grown;
            }
            work.pool.clear();
            work.row = 0;
            work.ore += 1;
        }
        if work.ore < ORES.len() {
            self.regrowth = Some(work);
            return;
        }
        self.ores.dawns += work.missed.as_ref().map_or(1, |missed| missed.dawns);
        if let Some(missed) = work.missed {
            let grown = ORES.iter().zip(missed.grown);
            let grown = grown.map(|(&(ore, _), count)| (ore, count));
            let words = self.grown_ore(grown.filter(|&(_, count)| count > 0));
            if let Some(words) = words {
                self.tell_all(&words);
            }
        }
    }

    /// Туман, или все котики на рассвете были далеко.
    fn is_unseen(&self, x: i32, y: i32, cats: &[(i32, i32)]) -> bool {
        let far = |a: i32, b: i32| (a - b).abs() >= ORE_REGROW_HERO_GAP;
        let is_away = |&(column, row): &(i32, i32)| far(column, x) || far(row, y);
        self.explored[super::index(Cell { x, y })] == 0 || cats.iter().all(is_away)
    }

    /// Часть нехватки ложится рядом с жилами. Где жилу выбрали целиком, закладываются новые. Возвращает,
    /// сколько клеток стало рудой.
    fn return_ore(&mut self, work: &mut Regrowth) -> i64 {
        let (ore, depth) = ORES[work.ore];
        let initial = self.ores.initial[work.ore];
        let dawns = work.missed.as_ref().map_or(1, |missed| missed.dawns);
        // Каждый рассвет считает от того, что уже выросло.
        let mut lack = (initial - amount(self.cells.tiles(), ore)).max(0);
        let mut want = 0;
        for _ in 0..dawns {
            let share = (ORE_REGROW_RATE * initial as f64).max(ORE_REGROW_DEFICIT * lack as f64);
            let more = ceil(share).min(lack);
            (lack, want) = (lack - more, want + more);
        }
        if want == 0 {
            return 0;
        }
        work.rng.shuffle(&mut work.pool);
        let beside = work.pool.len().min(want as usize);
        for &i in &work.pool[..beside] {
            let Cell { x, y } = place(i);
            self.set_tile(x, y, ore);
        }
        let mut grown = beside as i64;
        for _ in 0..(want - grown).min(i64::from(ORE_REGROW_SEEDS) * dawns) {
            let Some(Cell { x, y }) = self.find_vein(depth, work) else {
                break;
            };
            self.set_tile(x, y, ore);
            grown += 1;
        }
        grown
    }

    /// Случайный камень на глубине этой руды.
    fn find_vein(&self, depth: f64, work: &mut Regrowth) -> Option<Cell> {
        for _ in 0..TRIES {
            let x = work.rng.int(2, W - 3);
            let top = self.top(x);
            let deep = top + ceil(depth * f64::from(H - top)) as i32;
            let from = deep.max(top + ORE_REGROW_MIN_DEPTH + 1);
            if from >= H - 4 {
                continue;
            }
            let y = work.rng.int(from, H - 4);
            if self.cells.tile(x, y) == STONE && self.is_unseen(x, y, &work.cats) {
                return Some(Cell { x, y });
            }
        }
        None
    }
}

/// Наименьшее целое не меньше `x`, для чисел от нуля.
fn ceil(x: f64) -> i64 {
    let whole = x as i64;
    whole + i64::from(whole as f64 != x)
}
