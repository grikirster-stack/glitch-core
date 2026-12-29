//! Растения мира: деревья у деревни и в городе, дикие, пальмы, каучук, колоски, гнёзда,
//! коровки, боровики и частокол елей. Клеток мира они не занимают.
//! Номер растения — его место в списке, по нему живут плоды и сохранения, поэтому
//! новые виды в World._place_plants встают после прежних.

use super::{Cell, World, CAMP, SEA, W};
use crate::rng::Rng;
use crate::sort::sort_custom;
use crate::state::State;
use crate::terrain::{tile::*, Biome};
use alloc::vec::Vec;

const SALT: i64 = 0x504c_4e54;
const SPOT_SALT: i64 = 0x5452_5350;
const RUBBER_SALT: i64 = 0x5255_4252;
const FOREST_SALT: i64 = 0x4652_5354;
const FILL_SALT: i64 = 0x5452_4d4e;
/// Столбцов между дикими растениями. Деревья, которые отрастают сами, встают теснее.
const GAP: i32 = 9;
const TIGHT_GAP: i32 = 6;
/// Насколько за полосой у лагеря ищем место, если в ней его нет.
const FAR: i32 = 60;

#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub enum PlantKind {
    Sakura,
    Apple,
    Bush,
    Palm,
    Spruce,
    Mushroom,
    Rubber,
    Wheat,
    Nest,
    Cow,
    Boletus,
}
use PlantKind::*;

#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub struct Plant {
    pub kind: PlantKind,
    /// Клетка земли под стволом.
    pub ground: Cell,
    /// Держит лиану, поэтому не рубится.
    pub anchor: bool,
    /// Досажено поверх прежнего списка. В старый мир встаёт, только если место свободно.
    pub late: bool,
}

/// Сколько низких растений и где первые два — по одному с каждой стороны лагеря.
struct Small {
    kind: PlantKind,
    salt: i64,
    count: usize,
    near: (i32, i32),
    /// Если с одной стороны места нет вовсе, второе встаёт с другой.
    swap: bool,
}

const WHEAT: Small = Small {
    kind: Wheat,
    salt: 0x5748_4554,
    count: 8,
    near: (27, 75),
    swap: false,
};
const NEST: Small = Small {
    kind: Nest,
    salt: 0x4e45_5354,
    count: 5,
    near: (30, 105),
    swap: false,
};
const COW: Small = Small {
    kind: Cow,
    salt: 0x434f_5753,
    count: 3,
    near: (32, 110),
    swap: false,
};
const BOLETUS: Small = Small {
    kind: Boletus,
    salt: 0x424f_4c45,
    count: 14,
    near: (27, 60),
    swap: true,
};

/// Своё дерево края. На лугу и в городе растут сакуры, яблони и пальмы.
fn own_tree(biome: Biome) -> Option<PlantKind> {
    match biome {
        Biome::Snow | Biome::Mountains | Biome::Forest => Some(Spruce),
        Biome::Mushroom | Biome::Hell => Some(Mushroom),
        Biome::Bones => Some(Palm),
        Biome::Meadow | Biome::City => None,
    }
}

/// Дикие растения края. Повтор в списке означает «чаще».
fn wild_kinds(biome: Biome) -> &'static [PlantKind] {
    match biome {
        Biome::Meadow => &[Bush, Bush, Apple, Apple, Sakura],
        Biome::Snow => &[Spruce, Spruce, Spruce, Bush],
        Biome::Mushroom => &[Mushroom, Mushroom, Mushroom, Bush],
        Biome::City => &[Sakura, Apple, Bush, Bush],
        Biome::Mountains => &[Spruce, Spruce, Bush, Apple],
        Biome::Hell => &[Mushroom, Bush],
        Biome::Forest => &[Spruce, Spruce, Boletus, Bush],
        Biome::Bones => &[Bush, Bush, Bush, Palm],
    }
}

/// Занятые столбцы. Растения островка звездочёта сюда не входят, они высоко.
struct Taken(Vec<i32>);

impl Taken {
    fn nearest(&self, x: i32) -> i32 {
        let gaps = self.0.iter().map(|other| (other - x).abs());
        gaps.min().unwrap_or(W)
    }
}

impl PlantKind {
    /// Что вырастет в этом крае: где есть своё дерево, сакур, яблонь и пальм не бывает.
    fn native(self, biome: Biome) -> Self {
        match (self, own_tree(biome)) {
            (Sakura | Apple | Palm, Some(own)) => own,
            _ => self,
        }
    }
}

impl World {
    /// Что вырастет в этом мире: растения, которые назвал его файл, остаются собой.
    pub(crate) fn native(&self, kind: PlantKind) -> PlantKind {
        if self.wild.contains(&kind) {
            kind
        } else {
            kind.native(self.biome)
        }
    }

    /// Растёт ли здесь каучуковое дерево: по нему сок и резину просят и у прилавка (`Biomes.rubber_grows`).
    pub(crate) fn grows_rubber(&self) -> bool {
        own_tree(self.biome).is_none() && self.grows(Rubber)
    }

    /// Не назвал ли файл мира свои растения без этого.
    fn grows(&self, kind: PlantKind) -> bool {
        self.wild.is_empty() || self.wild.contains(&kind)
    }

    fn plant(&mut self, kind: PlantKind, x: i32, y: i32) -> &mut Plant {
        self.plants.push(Plant {
            kind: self.native(kind),
            ground: Cell { x, y },
            anchor: false,
            late: false,
        });
        self.plants.last_mut().unwrap()
    }

    /// Растение на траве столбца x.
    fn sow(&mut self, taken: &mut Taken, kind: PlantKind, x: i32) -> &mut Plant {
        taken.0.push(x);
        self.plant(kind, x, self.top(x))
    }

    /// `density` — во сколько раз диких растений больше обычного, `trees` — насколько край лесной. На ровной площадке
    /// обе — ноль.
    pub(super) fn place_plants(&mut self, density: f64, trees: f64) {
        let mut rng = Rng::new(self.seed ^ SALT);
        let mut taken = Taken(Vec::new());
        self.plant_village(&mut taken);
        // Четыре места деревни входят в общий счёт даже там, где сама деревня не встала.
        let wild = (24. * density + 0.5) as usize;
        self.plant_wild(&mut rng, &mut taken, wild + 4);
        // Файл мира назвал свои растения — остальных в нём нет.
        let is_usual = self.wild.is_empty();
        if own_tree(self.biome).is_none() && is_usual {
            self.plant_palms(&mut rng, &mut taken);
            self.plant_old_spots(&mut taken);
        }
        // С крон этих сакур свисают лианы дороги в спрятанный Мурград.
        for i in 0..self.way.trees.len() {
            let Cell { x, y } = self.way.trees[i];
            self.way.plants.push(self.plants.len());
            self.plant(Sakura, x, y).anchor = true;
            taken.0.push(x);
        }
        if self.grows_rubber() {
            self.plant_rubber(&mut taken);
        }
        for small in [WHEAT, NEST, COW] {
            if self.grows(small.kind) {
                self.plant_small(small, &mut taken);
            }
        }
        // Грибные места раньше елей: потом между стволами места уже не останется.
        let is_forest = is_usual && self.biome == Biome::Forest;
        if is_forest || self.wild.contains(&Boletus) {
            self.plant_small(BOLETUS, &mut taken);
        }
        if is_forest {
            self.plant_forest(&mut taken);
        }
        if is_usual {
            self.fill_trees(&mut taken, trees.min(1.) * density.min(1.));
        }
        if self.has_yard {
            let Cell { x, y } = self.camp;
            self.plant(Apple, x - 14, y + 1).late = true;
        }
    }

    fn plant_village(&mut self, taken: &mut Taken) {
        if let Some(village) = &self.village {
            let (cell, star) = (village.cell, village.star);
            for (kind, dx) in [(Sakura, 46), (Apple, -44), (Bush, -41)] {
                self.plant(kind, cell.x + dx, cell.y);
                taken.0.push(cell.x + dx);
            }
            // Сакура у таблички держит лиану в нору, сакура на островке — к звездочёту.
            self.plants[0].anchor = true;
            self.plant(Sakura, star.x + 11, star.y).anchor = true;
        }
        for i in 0..self.houses.len() {
            let cell = self.houses[i].cell;
            for (kind, col) in self.houses[i].house.plants() {
                self.plant(kind, cell.x + col, cell.y);
                taken.0.push(cell.x + col);
            }
        }
        let trees = self
            .city
            .as_ref()
            .map_or(Vec::new(), |city| city.trees.clone());
        for (k, Cell { x, y }) in trees.into_iter().enumerate() {
            self.plant(if k % 2 == 0 { Sakura } else { Apple }, x, y);
            taken.0.push(x);
        }
    }

    fn plant_wild(&mut self, rng: &mut Rng, taken: &mut Taken, limit: usize) {
        let own = self.wild.clone();
        let kinds = if own.is_empty() {
            wild_kinds(self.biome)
        } else {
            &own
        };
        for _ in 0..400 {
            if self.plants.len() >= limit {
                break;
            }
            let x = rng.int(6, W - 7);
            if !self.is_meadow(x, 26) || taken.nearest(x) < GAP || !self.is_level(x, 2) {
                continue;
            }
            let kind = kinds[rng.int(0, kinds.len() as i32 - 1) as usize];
            // Кочка мха накрыла бы низкие боровики целиком.
            if kind != Boletus || self.tile(x, self.top(x) - 1) == AIR {
                self.sow(taken, kind, x);
            }
        }
    }

    /// Трава под открытым небом не у лагеря, не в деревне, не на мостовой и не ниже моря.
    fn is_meadow(&self, x: i32, camp: i32) -> bool {
        (x - CAMP).abs() > camp
            && !self.beside_village(x, 5)
            && !self.is_paved(x)
            && self.top(x) <= SEA
            && self.tile(x, self.top(x)) == GRASS
    }

    pub(crate) fn is_paved(&self, x: i32) -> bool {
        self.city
            .as_ref()
            .is_some_and(|city| (city.span.0..=city.span.1).contains(&x))
    }

    /// Соседние столбцы не круче клетки.
    fn is_level(&self, x: i32, reach: i32) -> bool {
        (x - reach..=x + reach).all(|c| (self.top(c) - self.top(x)).abs() <= 1)
    }

    /// Над травой столбцов x ± reach пусто, и над самим x свободно height клеток.
    fn is_open(&self, x: i32, reach: i32, height: i32) -> bool {
        let y = self.top(x);
        (x - reach..=x + reach).all(|c| self.tile(c, self.top(c) - 1) == AIR)
            && (1..=height).all(|dy| {
                let cell = Cell { x, y: y - dy };
                self.tile(x, cell.y) == AIR && self.machine(cell).is_none()
            })
    }

    /// Пальмы на песке у воды.
    fn plant_palms(&mut self, rng: &mut Rng, taken: &mut Taken) {
        let mut palms = 0;
        for x in 8..W - 9 {
            if palms == 6 {
                break;
            }
            let y = self.top(x);
            let shore = |c: i32| {
                (0..W).contains(&c)
                    && [0, 1]
                        .iter()
                        .any(|dy| self.tile(c, self.top(c) - dy) == WATER)
            };
            if self.tile(x, y) == SAND
                && y <= SEA
                && (x - CAMP).abs() > 26
                && !self.beside_village(x, 5)
                && (x - 10..=x + 10).any(shore)
                && taken.nearest(x) >= GAP
                && self.is_level(x, 1)
                && (x - 1..=x + 1).all(|c| self.tile(c, y - 1) == AIR)
                && rng.randf() <= 0.75
            {
                self.sow(taken, Palm, x);
                palms += 1;
            }
        }
    }

    /// Сакуры и яблони там, где раньше росли свечники из клеток.
    fn plant_old_spots(&mut self, taken: &mut Taken) {
        let mut rng = Rng::new(self.seed ^ SPOT_SALT);
        let mut count = 0;
        for i in 0..self.tree_spots.len() {
            if count == 22 {
                break;
            }
            let x = i32::from(self.tree_spots[i]);
            if self.is_meadow(x, 26)
                && taken.nearest(x) >= GAP
                && self.is_level(x, 2)
                && self.is_open(x, 2, 0)
            {
                let kind = if rng.chance(0.55) { Sakura } else { Apple };
                self.sow(taken, kind, x);
                count += 1;
            }
        }
    }

    /// Ровное место под дикое дерево, над землёй помещается ствол.
    fn tree_fits(&self, taken: &Taken, x: i32, gap: i32) -> bool {
        (6..=W - 7).contains(&x)
            && self.is_meadow(x, 26)
            && taken.nearest(x) >= gap
            && self.is_level(x, 2)
            && self.is_open(x, 2, 4)
    }

    fn plant_rubber(&mut self, taken: &mut Taken) {
        const NEAR: (i32, i32) = (30, 95);
        let mut rng = Rng::new(self.seed ^ RUBBER_SALT);
        let gardens = self.plant_gardens(Rubber, taken);
        let mut count = gardens;
        if gardens == 0 {
            for side in [-1, 1] {
                let at = |d: i32| CAMP + side * d;
                let place = (0..80)
                    .map(|_| at(rng.int(NEAR.0, NEAR.1)))
                    .find(|&x| self.tree_fits(taken, x, GAP))
                    .or_else(|| {
                        (NEAR.1 + 1..=NEAR.1 + FAR)
                            .map(at)
                            .find(|&x| self.tree_fits(taken, x, GAP))
                    });
                if let Some(x) = place {
                    self.sow(taken, Rubber, x);
                    count += 1;
                }
            }
            // У лагеря тесно с обеих сторон, тогда одно дерево встаёт вплотную к другим.
            if count == 0 {
                let place = (NEAR.0..=NEAR.1 + FAR)
                    .flat_map(|d| [CAMP - d, CAMP + d])
                    .find(|&x| self.tree_fits(taken, x, TIGHT_GAP));
                if let Some(x) = place {
                    self.sow(taken, Rubber, x);
                    count += 1;
                }
            }
        }
        for _ in 0..400 {
            if count >= 6 {
                break;
            }
            let x = rng.int(6, W - 7);
            if self.tree_fits(taken, x, GAP) {
                self.sow(taken, Rubber, x);
                count += 1;
            }
        }
    }

    /// Первые растения города стоят в скверах у площади.
    fn plant_gardens(&mut self, kind: PlantKind, taken: &mut Taken) -> usize {
        let cells = match (&self.city, kind) {
            (Some(city), Rubber) => city.rubber.clone(),
            (Some(city), Wheat) => city.wheat.clone(),
            (Some(city), Nest) => city.nests.clone(),
            _ => Vec::new(),
        };
        for &Cell { x, y } in &cells {
            self.plant(kind, x, y);
            taken.0.push(x);
        }
        cells.len()
    }

    /// Низким растениям хватает двух клеток над травой. snug — под боком у других:
    /// дереву там всё равно не вырасти.
    fn small_fits(&self, taken: &Taken, x: i32, snug: bool) -> bool {
        let gap = taken.nearest(x);
        (6..=W - 7).contains(&x)
            && self.is_meadow(x, 26)
            && gap >= 3
            && (!snug || gap <= 5)
            && self.is_level(x, 1)
            && self.is_open(x, 1, 2)
    }

    fn plant_small(&mut self, small: Small, taken: &mut Taken) {
        let mut rng = Rng::new(self.seed ^ small.salt);
        let (from, to) = small.near;
        let gardens = self.plant_gardens(small.kind, taken);
        let mut count = gardens;
        let mut lost = 0;
        for side in [-1, 1] {
            if gardens > 0 {
                break;
            }
            let at = |d: i32| CAMP + side * d;
            let place = [true, false]
                .into_iter()
                .find_map(|snug| {
                    (0..80)
                        .map(|_| at(rng.int(from, to)))
                        .find(|&x| self.small_fits(taken, x, snug))
                })
                .or_else(|| {
                    (to + 1..=to + FAR)
                        .map(at)
                        .find(|&x| self.small_fits(taken, x, false))
                });
            match place {
                Some(x) => {
                    self.sow(taken, small.kind, x);
                    count += 1;
                }
                None => lost = side,
            }
        }
        if lost != 0 && small.swap {
            let place = (from..=to + FAR)
                .map(|d| CAMP - lost * d)
                .find(|&x| self.small_fits(taken, x, false));
            if let Some(x) = place {
                self.sow(taken, small.kind, x);
                count += 1;
            }
        }
        for snug in [true, false] {
            for _ in 0..400 {
                if count >= small.count {
                    break;
                }
                let x = rng.int(6, W - 7);
                if self.small_fits(taken, x, snug) {
                    self.sow(taken, small.kind, x);
                    count += 1;
                }
            }
        }
    }

    /// Ели через 4–6 столбцов по всему Ёлочному лесу, от самой площадки лагеря.
    fn plant_forest(&mut self, taken: &mut Taken) {
        let mut rng = Rng::new(self.seed ^ FOREST_SALT);
        let mut x = 6 + rng.int(0, 6);
        while x < W - 7 {
            if self.is_meadow(x, 15)
                && taken.nearest(x) >= 3
                && self.is_level(x, 1)
                && self.is_open(x, 1, 4)
            {
                self.sow(taken, Spruce, x).late = true;
                x += rng.int(4, 6);
            } else {
                x += 1;
            }
        }
    }

    /// Досаживаем деревья, если рельеф оставил для них мало места. Меньше 22 — где деревьев мало по замыслу края.
    fn fill_trees(&mut self, taken: &mut Taken, share: f64) {
        let want = (22. * share + 0.5) as usize;
        let own = own_tree(self.biome);
        let number = |world: &Self, kind| world.plants.iter().filter(|p| p.kind == kind).count();
        let mut count = match own {
            Some(own) => {
                let trees = self.plants.iter().filter(|p| p.kind == own && !p.anchor);
                trees.count()
            }
            None => [Sakura, Apple, Palm]
                .map(|kind| number(self, kind))
                .iter()
                .sum(),
        };
        if count >= want {
            return;
        }
        let mut rng = Rng::new(self.seed ^ FILL_SALT);
        let mut columns: Vec<i32> = (6..W - 6).collect();
        rng.shuffle(&mut columns);
        if own.is_some() {
            sort_custom(&mut columns, |a, b| (a - CAMP).abs() < (b - CAMP).abs());
        }
        for gap in [GAP, TIGHT_GAP] {
            for &x in &columns {
                if count >= want {
                    return;
                }
                if !self.tree_fits(taken, x, gap) {
                    continue;
                }
                // Сажаем то, чего меньше.
                let kind = own.unwrap_or(if number(self, Apple) <= number(self, Sakura) {
                    Apple
                } else {
                    Sakura
                });
                self.sow(taken, kind, x).late = true;
                count += 1;
            }
        }
    }
}
