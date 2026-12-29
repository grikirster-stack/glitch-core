//! Растения: те, что поставил генератор, и посаженные котиками (`Plant`,
//! `World.apply_plant_specs`). Как за ними ухаживают — в `garden.rs`.

use super::{cow::Cow, inside, GameWorld};
use crate::{
    body::cell_of,
    catalog::Item,
    dna,
    godot::Variant,
    math::Vec2,
    state::State,
    terrain::{
        tile::{AIR, DIRT, GRASS, MOSS},
        Biome,
    },
    worldgen::{self, Cell, PlantKind},
};
use alloc::{borrow::ToOwned, string::String, vec, vec::Vec};
use PlantKind::{
    Apple, Boletus, Bush, Cow as Milker, Mushroom, Nest, Palm, Rubber, Sakura, Spruce, Wheat,
};

/// Выросло само, когда создавался мир.
pub const WILD: f64 = -1.0;
/// Поставлено уже взрослым.
pub const GROWN: f64 = -2.0;
/// Доля роста, с которой росток становится деревом, и размер его рисунка с этой доли.
const YOUNG: [(f64, f64); 2] = [(0.8, 0.75), (0.6, 0.5)];

#[derive(Clone, Debug, PartialEq, State)]
pub struct Plant {
    pub kind: PlantKind,
    /// Клетка земли под стволом, по ней растение узнают в файле.
    pub ground: Cell,
    /// Низ ствола, пиксели мира. Только коровка со своей клетки может уйти.
    pub root: Vec2,
    /// Держит лиану, поэтому не рубится.
    pub anchor: bool,
    /// Когда посажено, секунды игры. Меньше нуля — [`WILD`] или [`GROWN`].
    pub born: f64,
    /// Срубленное остаётся в списке: номер растения нужен его соседям.
    pub alive: bool,
    /// ДНК котика, который посадил дерево. 0 — обычное.
    pub dna: i64,
    /// Кто посадил. Ник приходит из файла, показывать его можно только после фильтра слов.
    pub by: String,
    /// Сколько плодов висит.
    pub fruit: u8,
    /// Сколько секунд зреет следующий. В файл игра этого не пишет.
    pub ripe: f32,
    /// Крона качается ещё столько секунд.
    pub shake: f64,
    /// Счётчик ударов топора для рисунка. Несколько шагов могут попасть в один кадр.
    pub(crate) strikes: u8,
    /// Когда белку на этой ели угощали шишкой, секунды игры.
    pub(super) fed: f64,
    /// Куда волна взрыва отнесла коровку.
    pub landing: Option<Cell>,
    pub(super) cow: Cow,
}

/// Каким растение выросло.
#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Stage {
    /// Росток, доля роста.
    Sprout(f64),
    /// Юное дерево: оно как взрослое, но меньше во столько раз и без плодов.
    Young(f64),
    Grown,
}

/// Что даёт вид и сколько растёт (`Plant.KINDS`).
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Breed {
    kind: PlantKind,
    /// Имя в файле.
    pub name: &'static str,
    /// Что на нём зреет, сколько помещается и за сколько секунд вырастает одно.
    pub fruit: Item,
    pub full: u8,
    pub ripens: f64,
    /// За сколько секунд росток становится взрослым.
    pub grows: f64,
    /// Сколько секунд рубить.
    pub chop: f64,
    /// Что остаётся от ствола. Юное дерево даёт только первое и одну штуку.
    pub wood: &'static [(Item, u32)],
    /// Семечко и с какой вероятностью их два.
    pub seed: Item,
    pub spare: f64,
}

const fn breed(
    (kind, name): (PlantKind, &'static str),
    (fruit, full, ripens): (Item, u8, f64),
    (seed, spare): (Item, f64),
    (grows, chop): (f64, f64),
    wood: &'static [(Item, u32)],
) -> Breed {
    Breed {
        kind,
        name,
        fruit,
        full,
        ripens,
        grows,
        chop,
        wood,
        seed,
        spare,
    }
}

const LOGS: &[(Item, u32)] = &[(Item::LOG, 3)];
/// Гнездо, коровку и грибницу не рубят и не сажают.
const NO_SEED: (Item, f64) = (Item::NONE, 0.0);

/// По порядку `PlantKind`.
#[rustfmt::skip]
const BREEDS: [Breed; 11] = [
    breed((Sakura, "sakura"), (Item::CHERRY, 5, 50.0), (Item::SEED_SAKURA, 0.4), (240.0, 1.6), LOGS),
    breed((Apple, "apple"), (Item::APPLE, 4, 60.0), (Item::SEED_APPLE, 0.4), (200.0, 1.4), LOGS),
    breed((Bush, "bush"), (Item::FLOWER, 3, 40.0), (Item::SEED_BUSH, 0.5), (90.0, 0.5), &[]),
    breed((Palm, "palm"), (Item::COCONUT, 3, 70.0), (Item::SEED_PALM, 0.3), (260.0, 1.4), LOGS),
    breed((Spruce, "spruce"), (Item::SEED_SPRUCE, 3, 60.0), (Item::SEED_SPRUCE, 0.4), (240.0, 1.5), &[(Item::LOG, 4)]),
    breed((Mushroom, "mushroom"), (Item::MUSHROOM, 3, 55.0), (Item::SPORE, 0.5), (200.0, 1.2), &[(Item::MUSH_CAP, 3), (Item::LOG, 2)]),
    breed((Rubber, "rubber"), (Item::LATEX, 3, 55.0), (Item::SEED_RUBBER, 0.4), (240.0, 1.6), LOGS),
    breed((Wheat, "wheat"), (Item::WHEAT, 3, 45.0), (Item::WHEAT, 0.5), (90.0, 0.5), &[]),
    breed((Nest, "nest"), (Item::EGG, 2, 150.0), NO_SEED, (1.0, 0.5), &[]),
    breed((Milker, "cow"), (Item::MILK, 1, 240.0), NO_SEED, (1.0, 0.5), &[]),
    breed((Boletus, "boletus"), (Item::MUSHROOM, 2, 120.0), NO_SEED, (1.0, 0.5), &[]),
];

impl PlantKind {
    /// Имя вида в файле мира и в альбоме мастерской.
    pub(crate) fn from_name(name: &str) -> Option<Self> {
        BREEDS.iter().find(|b| b.name == name).map(|b| b.kind)
    }

    pub fn breed(self) -> &'static Breed {
        &BREEDS[self as usize]
    }

    /// Растёт ли такое на растении: плод, цветок, молоко.
    pub fn bears(item: Item) -> bool {
        BREEDS.iter().any(|breed| breed.fruit == item)
    }

    /// Какое растение вырастет из семечка.
    pub fn from_seed(item: Item) -> Option<Self> {
        let seeds = BREEDS.iter().filter(|breed| breed.seed != Item::NONE);
        let mut found = seeds.filter(|breed| breed.seed == item);
        found.next().map(|breed| breed.kind)
    }

    /// Каким растение видно на этой доле роста.
    pub fn stage(self, growth: f64) -> Stage {
        let young = YOUNG.iter().find(|(from, _)| growth >= *from);
        match young {
            _ if growth >= 1.0 => Stage::Grown,
            Some(&(_, size)) if self.is_tree() => Stage::Young(size),
            _ => Stage::Sprout(growth),
        }
    }

    /// Дерево даёт брёвна. Остальным хватает клетки, соседям они не мешают.
    pub fn is_tree(self) -> bool {
        !self.breed().wood.is_empty()
    }

    /// Куст и деревья берут ДНК того, кто их посадил.
    pub fn takes_dna(self) -> bool {
        self.is_tree() || self == Bush
    }

    /// Гнездо, коровка и грибница: их не рубят и не сажают, только собирают.
    pub fn is_fixed(self) -> bool {
        self.breed().seed == Item::NONE
    }
}

impl Plant {
    pub(super) fn wild(plant: worldgen::Plant) -> Self {
        Self {
            anchor: plant.anchor,
            ..Self::new(plant.kind, plant.ground)
        }
    }

    /// Взрослое растение со всеми плодами.
    pub(super) fn new(kind: PlantKind, ground: Cell) -> Self {
        Self {
            kind,
            ground,
            root: foot(ground),
            anchor: false,
            born: WILD,
            alive: true,
            dna: 0,
            by: String::new(),
            fruit: kind.breed().full,
            ripe: 0.0,
            shake: 0.0,
            strikes: 0,
            fed: f64::NEG_INFINITY,
            landing: None,
            cow: Cow::default(),
        }
    }

    /// Доля роста на этой секунде игры. Единица — взрослое, на нём бывают плоды.
    pub fn growth(&self, seconds: f64) -> f64 {
        if self.born < 0.0 {
            1.0
        } else {
            ((seconds - self.born) / self.kind.breed().grows).clamp(0.0, 1.0)
        }
    }

    pub fn stage(&self, seconds: f64) -> Stage {
        self.kind.stage(self.growth(seconds))
    }

    pub fn is_grown(&self, seconds: f64) -> bool {
        self.alive && self.growth(seconds) >= 1.0
    }

    /// Клетка, на которой растение стоит сейчас.
    pub(super) fn stands(&self) -> (i32, i32) {
        cell_of(self.root)
    }

    /// Плавает ли коровка.
    pub fn floats(&self) -> bool {
        self.cow.floats
    }

    /// Рамка растения под этим номером (`Plant.hit_rect`): левый верхний угол, ширина и высота.
    fn bounds(&self, number: usize, biome: Biome, seconds: f64) -> (Vec2, f64, f64) {
        let (left, wide, tall) = match self.stage(seconds) {
            Stage::Sprout(growth) => (-7.0, 14.0, 10.0 + 22.0 * growth),
            Stage::Young(size) => {
                let (left, wide, tall) = frame(self.kind, number, biome);
                (left * size, wide * size, tall * size)
            }
            Stage::Grown => frame(self.kind, number, biome),
        };
        let from = match self.stage(seconds) {
            Stage::Sprout(_) => Vec2::new(self.root.x() + left, self.root.y() - tall),
            _ => self.root.offset(left, -tall),
        };
        (from, wide, tall)
    }

    /// Верхушка растения под этим номером.
    pub(super) fn top(&self, number: usize, biome: Biome, seconds: f64) -> f64 {
        let (from, ..) = self.bounds(number, biome, seconds);
        from.y()
    }

    /// Накрывает ли растение под этим номером точку мира.
    pub(super) fn covers(&self, number: usize, biome: Biome, seconds: f64, at: Vec2) -> bool {
        let (from, wide, tall) = self.bounds(number, biome, seconds);
        let to = from.offset(wide, tall);
        (from.x..to.x).contains(&at.x) && (from.y..to.y).contains(&at.y)
    }

    /// Строка файла, её прочтёт [`restore`].
    pub(super) fn save(&self) -> Variant {
        let Cell { x, y } = self.ground;
        let mut spec: Vec<Variant> = vec![
            self.kind.breed().name.into(),
            x.into(),
            y.into(),
            self.born.into(),
            self.alive.into(),
        ];
        // Ник срубленного дерева игра забывает.
        let by = if self.alive { self.by.as_str() } else { "" };
        if self.dna != 0 || !by.is_empty() {
            spec.push(self.dna.into());
        }
        if !by.is_empty() {
            spec.push(by.into());
        }
        if let Some(Cell { x, y }) = self.landing {
            let mut hop = Variant::Nil;
            hop.set("hop", Variant::from_iter([x, y]));
            spec.push(hop);
        }
        spec.into()
    }
}

/// Середина верхней грани клетки земли.
pub(super) fn foot(Cell { x, y }: Cell) -> Vec2 {
    Vec2::new(f64::from(x * 16 + 8), f64::from(y * 16))
}

/// Где у взрослого ствол и крона: левый край от корня, ширина и высота в точках (`Plant.HIT`).
/// Какая это сакура или ель, решает номер растения.
fn frame(kind: PlantKind, number: usize, biome: Biome) -> (f64, f64, f64) {
    match (kind, number % 3) {
        (Sakura, 2) => (-28.0, 72.0, 85.0),
        (Sakura, _) => (-43.0, 86.0, 95.0),
        (Apple, _) if number % 2 == 1 => (-42.0, 85.0, 87.0),
        (Apple, _) => (-31.0, 63.0, 93.0),
        (Spruce, 0) if biome == Biome::Forest => (-34.0, 69.0, 109.0),
        (Spruce, 1) if biome == Biome::Forest => (-30.0, 61.0, 112.0),
        (Spruce, _) if biome == Biome::Forest => (-38.0, 77.0, 94.0),
        (Spruce, _) => (-32.0, 66.0, 95.0),
        (Mushroom, 0) => (-43.0, 87.0, 90.0),
        (Mushroom, 1) => (-35.0, 71.0, 95.0),
        (Mushroom, _) => (-47.0, 95.0, 84.0),
        (Rubber, _) => (-38.0, 76.0, 104.0),
        (Palm, _) => (-22.0, 64.0, 122.0),
        (Bush, _) => (-16.0, 32.0, 24.0),
        (Wheat, _) => (-13.0, 26.0, 24.0),
        (Milker, _) => (-17.0, 34.0, 20.0),
        (Nest | Boletus, _) => (-11.0, 22.0, 12.0),
    }
}

/// Сколько свободных клеток над землёй нужно растению, которое генератор научился сажать позже
/// прочих: в старом мире его место могло быть занято. У прочих — `None`.
pub(super) fn headroom(plant: &worldgen::Plant) -> Option<i32> {
    match plant.kind {
        Rubber => Some(4),
        _ if plant.late => Some(4),
        kind if !kind.takes_dna() => Some(2),
        _ => None,
    }
}

impl GameWorld {
    /// Растения из файла поверх тех, что поставил генератор. `headroom` — по номерам генератора.
    pub(super) fn restore_plants(&mut self, game: &Variant, headroom: &[Option<i32>]) {
        let known = restore(&mut self.plants, game.list("plants"), game.list("flora"));
        // Файл старше самих растений: место под любым из них могло быть занято. Игра на Godot сажала их и в
        // породу.
        let is_bare = game.get("plants").is_none();
        for (i, &height) in headroom.iter().enumerate() {
            let ground = self.plants[i].ground;
            // Яблоня двора стоит последней и растёт только у Большого дерева.
            let homeless = self.land.has_yard && i + 1 == headroom.len() && !self.yard_stands();
            let fits = match height {
                Some(height) => self.has_room(ground, height),
                None => !is_bare || self.is_rooted(ground),
            };
            if !known[i] && (homeless || !fits) {
                self.plants[i].alive = false;
            }
        }
    }

    /// Растению есть на чём стоять, и его не засыпало. Кочка мха у корней не в счёт: её кладёт и генератор.
    fn is_rooted(&self, Cell { x, y }: Cell) -> bool {
        self.cells.solid(self.cells.tile(x, y))
            && matches!(self.cells.tile(x, y - 1), AIR | MOSS)
            && self.cells.tile(x, y - 2) == AIR
    }

    /// Земля, на которой растут, и над ней столько пустых клеток.
    pub(super) fn has_room(&self, Cell { x, y }: Cell, height: i32) -> bool {
        let taken = |cell| self.buildings.iter().any(|b| b.cell == cell);
        matches!(self.cells.tile(x, y), GRASS | DIRT | MOSS)
            && (y - height..y).all(|y| self.cells.tile(x, y) == AIR && !taken(Cell { x, y }))
    }
}

/// `specs` — вид, клетка, когда посажено, растёт ли, ДНК и ник, `fruit` — плоды по номерам.
/// Возвращает, про какие растения генератора файл знает.
fn restore(plants: &mut Vec<Plant>, specs: &[Variant], fruit: &[Variant]) -> Vec<bool> {
    let mut taken = vec![false; plants.len()];
    for (number, spec) in specs.iter().enumerate() {
        let Some([name, x, y, born, alive, rest @ ..]) = spec.as_array() else {
            continue;
        };
        let kind = name.as_str().and_then(PlantKind::from_name);
        let (Some(kind), Some(ground)) = (kind, place(x, y)) else {
            continue;
        };
        // Номер сходится, пока в генераторе те же растения. Иначе ищем по виду и клетке.
        let here = |&i: &usize| !taken[i] && plants[i].kind == kind && plants[i].ground == ground;
        let found = Some(number)
            .filter(|&i| i < taken.len())
            .filter(here)
            .or_else(|| (0..taken.len()).find(here));
        let born = match born.as_float() {
            Some(born) if born >= 0.0 || born == WILD => born,
            _ => GROWN,
        };
        let plant = match found {
            Some(i) => {
                taken[i] = true;
                &mut plants[i]
            }
            // Дерево генератора, которого тут больше нет.
            None if born == WILD => continue,
            None => {
                plants.push(Plant::new(kind, ground));
                plants.last_mut().unwrap()
            }
        };
        plant.born = born;
        plant.alive = alive.as_int() != Some(0);
        if kind.takes_dna() {
            plant.dna = rest.first().and_then(Variant::as_int).map_or(0, dna::clean);
            let by = rest.get(1).and_then(Variant::as_str).unwrap_or("");
            plant.by = by.trim().to_owned();
        } else if let Some([x, y]) = rest
            .first()
            .and_then(|hop| hop.get("hop")?.as_array())
            .filter(|_| kind == Milker)
        {
            plant.landing = place(x, y);
            plant.root = foot(plant.landing.unwrap_or(ground));
        }
    }
    // Список плодов другой длины записан для других растений, тогда всё полное.
    if fruit.len() == plants.len() {
        for (plant, saved) in plants.iter_mut().zip(fruit) {
            let ripe = saved.as_int().unwrap_or(0);
            plant.fruit = ripe.clamp(0, plant.fruit.into()) as u8;
        }
    }
    taken
}

fn place(x: &Variant, y: &Variant) -> Option<Cell> {
    inside(x.as_int()?, y.as_int()?)
}

/// Память семечка (`Plant.seed_memory`). У остальных вещей её не бывает.
pub(super) fn seed_memory(item: Item, dna: i64) -> i64 {
    let remembers = PlantKind::from_seed(item).is_some_and(PlantKind::takes_dna);
    if remembers {
        dna::clean(dna)
    } else {
        0
    }
}
