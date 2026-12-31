//! Растения в лапах: рубить, трясти, собирать и сажать (`Player._chop_plant`,
//! `Game.chop_plant`, `plant_pick`, `plant_seed`). Плоды зреют сами (`Game._tick_flora`).

use super::{
    plant::{self, Plant, Stage},
    touch::BOX,
    Denial, GameWorld, Memo, STEP,
};
use crate::{
    body::center,
    catalog::{
        balance::{CREATIVE_CHOP, SQUIRREL_GIFT, SQUIRREL_REST},
        Item,
    },
    daily::Goal,
    dna, hash,
    inventory::Stack,
    math::Vec2,
    paws::{Hands, REACH},
    sound::Sound,
    state::State,
    terrain::{
        tile::{AIR, DIRT, GRASS, MOSS, SAND},
        Biome,
    },
    worldgen::{Cell, PlantKind},
};
use alloc::{borrow::ToOwned, string::String};

/// До ствола лапа достаёт отсюда, когда рубит и когда собирает.
pub(super) const CHOP_REACH: f64 = REACH + 8.0;
const PICK_REACH: f64 = 34.0;
/// Растение вздрагивает от удара раз в столько секунд.
const STRIKE: f64 = 0.3;
/// Столько секунд качается крона.
const SWAY: f64 = 0.6;
const CHOP_NOISE: f64 = 30.0;
/// Столько плодов падает с дерева за раз.
const SHAKEN: u8 = 2;
/// Белка живёт на каждой такой ели леса.
const SQUIRRELS: usize = 4;
/// На столько рядов выше или ниже — уже другой ярус грядок, там соседи не мешают.
const TIER: i32 = 3;
/// Чаша фонтана от середины улицы, столбцов, и сколько точек вокруг неё не сажают.
const FOUNTAIN: i32 = -48;
const POOL: (f64, f64) = (40.0, 48.0);

/// Что запомнят о котике дерево, которое он посадил, и его могилка.
#[derive(Clone, Debug, Default, PartialEq, State)]
pub struct Sower {
    /// ДНК с нашивки и окраса, [`dna::of`]. Без нашивки 0.
    pub dna: i64,
    /// Окрас, номер из вида котика.
    pub coat: u8,
    /// Ник без пробелов по краям. Пусто — его нет.
    pub nick: String,
}

/// Почему семечко здесь не посадить. Слова для игрока подбирает клиент.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub enum Barren {
    /// Сажают в пустую клетку над землёй.
    Filled,
    /// Пальма растёт только на песке, остальные — на траве и земле.
    NoSand,
    NoSoil,
    /// Над ростком занято.
    Covered,
    /// Тут уже растёт другое.
    Taken,
    /// Рядом гнездо, коровка или грибница, а рассвет сажает ещё просторнее.
    Close,
    /// До соседнего дерева нужна пустая клетка.
    Crowded,
    Fountain,
}

/// Что на последнем шаге случилось с растением под этим номером.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub enum Tended {
    /// Срублено, рядом лежит столько семечек.
    Felled { plant: usize, seeds: u32 },
    /// Посажено семечко `seed`, а растёт `plant`: край со своим деревом мог вырастить его вместо яблони.
    Sown { plant: usize, seed: PlantKind },
}

/// Чем растение ответило на клавишу E.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub enum Picked {
    /// Плоды ещё зреют.
    Unripe,
    /// Упали с дерева или уже в рюкзаке.
    Fruit(Stack),
    /// Белка взяла шишку и сбросила это.
    Treat(Stack),
    /// Белка ещё грызёт прошлую.
    Busy,
    /// Сад соседей по ярмарке: плоды там не общие.
    Foreign,
}

impl GameWorld {
    /// Растение под точкой мира. Кроны соседей заходят друг на друга, поэтому берём то, чей
    /// ствол ближе.
    pub fn plant_at(&self, at: Vec2) -> Option<usize> {
        let (biome, seconds) = (self.land.biome, self.clock.seconds);
        let away = |number: &usize| (self.plants[*number].root.x() - at.x()).abs();
        let here = (0..self.plants.len()).filter(|&number| {
            let plant = &self.plants[number];
            plant.alive && plant.covers(number, biome, seconds, at)
        });
        here.min_by(|a, b| away(a).total_cmp(&away(b)))
    }

    /// Растение, которому достанется клавиша E (`Player.plant_for_e`): сначала то, с которого есть
    /// что взять, из таких — то, на которое показывает `aim`, и только потом ближнее к лапе.
    pub fn plant_for(&self, aim: Cell) -> Option<usize> {
        let shown = (aim.x >= 0).then(|| center((aim.x, aim.y)));
        let cone = self.offers_cone();
        let rank = |(number, plant): (usize, &Plant)| {
            let trunk = plant.root.offset(0.0, -10.0);
            let away = trunk.distance_to(self.hero.position);
            if !plant.alive || away >= PICK_REACH {
                return None;
            }
            let pointed = shown.filter(|&at| {
                let spot = at - plant.root;
                BOX.contains(spot.x, spot.y)
            });
            let ripe = plant.fruit > 0 && self.orchard_of(plant).is_none();
            let empty = !ripe && !(cone && self.has_squirrel(number));
            let away = pointed.map_or(away, |at| trunk.distance_to(at));
            Some((number, (empty, pointed.is_none()), away))
        };
        let ranked = self.plants.iter().enumerate().filter_map(rank);
        let best = ranked.min_by(|a, b| a.1.cmp(&b.1).then(a.2.total_cmp(&b.2)));
        best.map(|(number, ..)| number)
    }

    /// Ближайшее к котику растение, до которого дотянется лапа.
    pub fn plant_near(&self) -> Option<usize> {
        let alive = self.plants.iter().enumerate();
        let alive = alive.filter(|(_, plant)| plant.alive);
        let away = alive.map(|(number, plant)| {
            let trunk = plant.root.offset(0.0, -10.0);
            (number, trunk.distance_to(self.hero.position))
        });
        let near = away.filter(|&(_, away)| away < PICK_REACH);
        near.min_by(|(_, a), (_, b)| a.total_cmp(b))
            .map(|(number, _)| number)
    }

    /// Растение, которое срубит лапа, протянутая к точке `at`.
    pub fn chop_target(&self, at: Vec2) -> Option<usize> {
        let near = |plant: &Plant| plant.root.distance_to(self.hero.position) <= CHOP_REACH;
        self.plant_at(at).filter(|&plant| near(&self.plants[plant]))
    }

    /// Рубить растение под лапой. `true` — лапы заняты им, копать и ставить некогда.
    pub(super) fn chop_by_hand(&mut self, hands: Hands) -> bool {
        let before = self.chopping.take();
        let works = hands.dig && !self.hero.is_dead();
        let Some(number) = self.chop_target(hands.at).filter(|_| works) else {
            return false;
        };
        self.hero.make_noise(CHOP_NOISE);
        let same = before.filter(|&(other, _)| other == number);
        let spent = same.map_or(0.0, |(_, spent)| spent) + STEP;
        let workshop = self.is_workshop();
        let plant = &mut self.plants[number];
        let mut need = plant.kind.breed().chop;
        if workshop {
            need = need.min(CREATIVE_CHOP);
        }
        let struck = spent % STRIKE < STEP;
        if struck {
            plant.strikes = plant.strikes.wrapping_add(1);
            plant.shake = SWAY;
        }
        let done = spent >= need;
        let share = if done {
            0.0
        } else {
            (spent / need).clamp(0.0, 0.99)
        };
        if struck {
            self.hear(Sound::Mine, -12.0, 0.7..=0.9);
        }
        self.with_land(|land, hero, _, paws, _| paws.chop(land, hero, hands.at, share, STEP));
        if !done {
            self.chopping = Some((number, spent));
            return true;
        }
        self.chopped += 1;
        match self.fell(number) {
            Ok(seeds) => {
                self.jot(Memo::Felled(self.plants[number].kind));
                self.tended = Some(Tended::Felled {
                    plant: number,
                    seeds,
                });
            }
            Err(denial) => self.denied = Some(denial),
        }
        true
    }

    /// Срубить растение: брёвна, семечки и спелые плоды падают у ствола. Возвращает, сколько
    /// вышло семечек. В новом мире семечки и так не кончаются, и у ствола ничего не остаётся.
    pub fn fell(&mut self, number: usize) -> Result<u32, Denial> {
        let is_cradle = self.is_cradle();
        let is_foreign = self.orchard_of(&self.plants[number]).is_some();
        let plant = &mut self.plants[number];
        if !plant.alive {
            return Ok(0);
        } else if is_foreign {
            return Err(Denial::Orchard);
        } else if plant.anchor {
            return Err(Denial::Anchor);
        } else if plant.kind.is_fixed() {
            return Err(Denial::Fixed(plant.kind));
        }
        if is_cradle {
            (plant.alive, plant.fruit) = (false, 0);
            return Ok(0);
        }
        let breed = plant.kind.breed();
        let stage = plant.stage(self.clock.seconds);
        let grown = stage == Stage::Grown;
        let at = plant.root.offset(0.0, -10.0);
        for (i, &(item, count)) in breed.wood.iter().enumerate() {
            let (count, shift) = match (stage, i) {
                (Stage::Grown, 0) => (count, (-6.0, 0.0)),
                (Stage::Grown, _) => (count, (0.0, -4.0)),
                (Stage::Young(_), 0) => (1, (-6.0, 0.0)),
                _ => break,
            };
            self.drops
                .toss(Stack::new(item, count), at.offset(shift.0, shift.1));
        }
        let seeds = 1 + u32::from(grown && self.rng.chance(breed.spare));
        let memory = plant::seed_memory(breed.seed, plant.dna);
        let seed = Stack::with_dna(breed.seed, seeds, memory);
        self.drops.toss(seed, at.offset(6.0, 0.0));
        if grown && plant.fruit > 0 {
            let fruit = Stack::new(breed.fruit, plant.fruit.into());
            self.drops.toss(fruit, at.offset(0.0, -6.0));
        }
        plant.alive = false;
        plant.fruit = 0;
        Ok(seeds)
    }

    /// Номер среди всех растений края, в том числе срубленных, как в Plant.has_squirrel.
    pub fn has_squirrel(&self, number: usize) -> bool {
        self.land.biome == Biome::Forest
            && number % SQUIRRELS == 1
            && self.plants.get(number).is_some_and(|plant| {
                plant.kind == PlantKind::Spruce && plant.is_grown(self.clock.seconds)
            })
    }

    /// Белка смотрит, что в лапе, даже если на самой ели нет шишек.
    pub fn offers_cone(&self) -> bool {
        let held = self.bag.selected_stack();
        held.item == Item::SEED_SPRUCE && !held.is_empty()
    }

    /// Потрясти дерево или собрать всё, что созрело внизу. Плоды с дерева падают на землю,
    /// остальное сразу в рюкзаке.
    pub fn pick_plant(&mut self, number: usize) -> Picked {
        if self.orchard_of(&self.plants[number]).is_some() {
            return Picked::Foreign;
        } else if self.has_squirrel(number) && self.offers_cone() {
            return self.feed_squirrel(number);
        }
        let plant = &mut self.plants[number];
        let kind = plant.kind;
        if plant.fruit == 0 {
            return Picked::Unripe;
        }
        // Из плошки каучукового дерева сок забирают весь, как с куста.
        let whole = !kind.is_tree() || kind == PlantKind::Rubber;
        let count = if whole {
            plant.fruit
        } else {
            plant.fruit.min(SHAKEN)
        };
        plant.fruit -= count;
        plant.shake = SWAY;
        let (item, root) = (kind.breed().fruit, plant.root);
        let fruit = Stack::new(item, count.into());
        if whole {
            self.pocket(fruit);
        } else {
            for k in 0..count {
                let at = root.offset(-10.0 + 20.0 * f64::from(k), -40.0);
                self.drops.toss(Stack::new(item, 1), at);
            }
        }
        Picked::Fruit(fruit)
    }

    /// Белка меняет шишку из лапы на гриб из своих запасов (`Game.squirrel_feed`).
    fn feed_squirrel(&mut self, number: usize) -> Picked {
        let seconds = self.clock.seconds;
        let fed = &mut self.plants[number].fed;
        if seconds - *fed < SQUIRREL_REST {
            return Picked::Busy;
        }
        if !self.bag.remove(Item::SEED_SPRUCE, 1) {
            return Picked::Unripe;
        }
        *fed = seconds;
        let treat = Stack::new(Item::MUSHROOM, SQUIRREL_GIFT as u32);
        self.pocket(treat);
        Picked::Treat(treat)
    }

    /// Положить вещи в рюкзак. Чему не хватило места, то падает под ноги.
    fn pocket(&mut self, stack: Stack) {
        let left = self.bag.add(&self.catalog, stack);
        if !left.is_empty() {
            self.drops.toss(left, self.hero.position);
        }
    }

    /// Посадить семечко из лапы в клетку над землёй.
    pub fn sow_held(&mut self, cell: Cell) -> Result<(), Denial> {
        let Stack {
            item, dna: memory, ..
        } = self.bag.selected_stack();
        let Some(kind) = PlantKind::from_seed(item) else {
            return Ok(());
        };
        self.can_sow(kind, cell).map_err(Denial::Barren)?;
        let mut mix = self.sower.dna;
        let memory = plant::seed_memory(item, memory);
        if memory != 0 {
            let salt = hash::ints(&[cell.x.into(), cell.y.into()]);
            mix = dna::cross(memory, mix, salt.into());
        }
        let by = self.sower.nick.clone();
        self.sprout(kind, cell, mix, &by);
        self.note_task(Goal::Seeds);
        self.spend_placed();
        self.jot(Memo::Sown(item));
        let plant = self.plants.len() - 1;
        self.tended = Some(Tended::Sown { plant, seed: kind });
        self.hear(Sound::Place, -10.0, 1.4);
        Ok(())
    }

    /// Новый росток в клетке над землёй, без плодов (`World.add_planted`).
    pub(super) fn sprout(&mut self, kind: PlantKind, cell: Cell, dna: i64, by: &str) {
        let kind = self.land.native(kind);
        let ground = Cell {
            y: cell.y + 1,
            ..cell
        };
        let mut plant = Plant::new(kind, ground);
        plant.born = self.clock.seconds;
        plant.fruit = 0;
        if kind.takes_dna() {
            plant.dna = dna;
            plant.by = by.to_owned();
        }
        self.plants.push(plant);
    }

    /// Прорастёт ли семечко, которое сажают лапами (`World.seed_denial`). Куст и колоски встают
    /// вплотную к любому соседу, дереву до другого дерева нужна пустая клетка.
    pub fn can_sow(&self, kind: PlantKind, cell: Cell) -> Result<(), Barren> {
        let tree = kind.is_tree();
        self.check_soil(kind, cell, if tree { 3 } else { 1 })?;
        for plant in self.plants.iter().filter(|plant| plant.alive) {
            let (x, y) = plant.stands();
            let away = (x - cell.x).abs();
            if away > 1 || (y - cell.y - 1).abs() >= TIER {
                continue;
            } else if away == 0 {
                return Err(Barren::Taken);
            } else if plant.kind.is_fixed() {
                return Err(Barren::Close);
            } else if tree && plant.kind.is_tree() {
                return Err(Barren::Crowded);
            }
        }
        self.check_fountain(cell)
    }

    /// То же для мира, который сажает сам: до соседа не меньше трёх клеток на любой высоте
    /// (`World.plant_denial`).
    pub(super) fn check_meadow(&self, kind: PlantKind, cell: Cell) -> Result<(), Barren> {
        self.check_grove(kind, cell, 0)
    }

    /// При заливке высокая роща не мешает посадке на другом ярусе.
    pub(crate) fn check_grove(&self, kind: PlantKind, cell: Cell, tier: i32) -> Result<(), Barren> {
        self.check_soil(kind, cell, 3)?;
        let mut alive = self.plants.iter().filter(|plant| plant.alive);
        if alive.any(|plant| {
            let (x, y) = plant.stands();
            (x - cell.x).abs() < 3 && (tier <= 0 || (y - cell.y - 1).abs() < tier)
        }) {
            return Err(Barren::Close);
        }
        self.check_fountain(cell)
    }

    /// Пусто ли в клетке и в `room` клетках над ней и есть ли под ней почва.
    fn check_soil(&self, kind: PlantKind, cell: Cell, room: i32) -> Result<(), Barren> {
        let Cell { x, y } = cell;
        let empty = |y| self.cells.tile(x, y) == AIR;
        if super::inside(x.into(), y.into()).is_none() || !empty(y) {
            return Err(Barren::Filled);
        }
        let soil = self.cells.tile(x, y + 1);
        if kind == PlantKind::Palm && soil != SAND {
            Err(Barren::NoSand)
        } else if kind != PlantKind::Palm && !matches!(soil, GRASS | DIRT | MOSS) {
            Err(Barren::NoSoil)
        } else if !(y - room..y).all(empty) {
            Err(Barren::Covered)
        } else {
            Ok(())
        }
    }

    /// Фонтан Мурграда стоит на траве, но клеток не занимает.
    fn check_fountain(&self, Cell { x, y }: Cell) -> Result<(), Barren> {
        let beside = self.land.village.as_ref().is_some_and(|village| {
            let Cell {
                x: middle,
                y: grass,
            } = village.cell;
            let away = f64::from(x * 16 + 8 - (middle + FOUNTAIN) * 16).abs();
            let above = f64::from(y * 16 + 8 - grass * 16).abs();
            away < POOL.0 && above < POOL.1
        });
        if beside {
            Err(Barren::Fountain)
        } else {
            Ok(())
        }
    }

    /// Плоды зреют, крона успокаивается, коровка ищет землю под лапами.
    pub(super) fn tend_plants(&mut self) {
        let (seconds, regrow) = (self.clock.seconds, self.rules.regrow);
        for plant in &mut self.plants {
            let breed = plant.kind.breed();
            if plant.fruit < breed.full && plant.is_grown(seconds) {
                plant.ripe = (f64::from(plant.ripe) + STEP) as f32;
                if f64::from(plant.ripe) >= breed.ripens / regrow {
                    plant.ripe = 0.0;
                    plant.fruit += 1;
                }
            }
            plant.shake = (plant.shake - STEP).max(0.0);
            if plant.kind == PlantKind::Cow && plant.alive {
                plant.graze(&self.cells, STEP);
            }
        }
    }
}
