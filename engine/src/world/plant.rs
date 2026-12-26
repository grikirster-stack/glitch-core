//! Растения: те, что поставил генератор, и посаженные котиками (`World.apply_plant_specs`).

use super::{inside, GameWorld};
use crate::{
    catalog::Item,
    godot::Variant,
    terrain::tile::{AIR, DIRT, GRASS, MOSS},
    worldgen::{self, Cell, PlantKind},
};
use alloc::{borrow::ToOwned, string::String, vec, vec::Vec};

/// Выросло само, когда создавался мир.
pub const WILD: f64 = -1.0;
/// Поставлено уже взрослым.
pub const GROWN: f64 = -2.0;

#[derive(Clone, Debug, PartialEq)]
pub struct Plant {
    pub kind: PlantKind,
    /// Клетка земли под стволом, по ней растение узнают в файле.
    pub ground: Cell,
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
    /// Куда волна взрыва отнесла коровку.
    pub landing: Option<Cell>,
}

/// Имя вида в файле, больше скольких плодов не вырастает и берёт ли растение ДНК.
fn traits(kind: PlantKind) -> (&'static str, u8, bool) {
    match kind {
        PlantKind::Sakura => ("sakura", 5, true),
        PlantKind::Apple => ("apple", 4, true),
        PlantKind::Bush => ("bush", 3, true),
        PlantKind::Palm => ("palm", 3, true),
        PlantKind::Spruce => ("spruce", 3, true),
        PlantKind::Mushroom => ("mushroom", 3, true),
        PlantKind::Rubber => ("rubber", 3, true),
        PlantKind::Wheat => ("wheat", 3, false),
        PlantKind::Nest => ("nest", 2, false),
        PlantKind::Cow => ("cow", 1, false),
        PlantKind::Boletus => ("boletus", 2, false),
    }
}

const KINDS: [PlantKind; 11] = [
    PlantKind::Sakura,
    PlantKind::Apple,
    PlantKind::Bush,
    PlantKind::Palm,
    PlantKind::Spruce,
    PlantKind::Mushroom,
    PlantKind::Rubber,
    PlantKind::Wheat,
    PlantKind::Nest,
    PlantKind::Cow,
    PlantKind::Boletus,
];

/// За сколько секунд росток становится взрослым.
fn grow_time(kind: PlantKind) -> f64 {
    match kind {
        PlantKind::Bush | PlantKind::Wheat => 90.0,
        PlantKind::Apple | PlantKind::Mushroom => 200.0,
        PlantKind::Sakura | PlantKind::Spruce | PlantKind::Rubber => 240.0,
        PlantKind::Palm => 260.0,
        PlantKind::Nest | PlantKind::Cow | PlantKind::Boletus => 1.0,
    }
}

impl Plant {
    /// Доля роста на этой секунде игры. Единица — взрослое, на нём бывают плоды.
    pub fn growth(&self, seconds: f64) -> f64 {
        if self.born < 0.0 {
            1.0
        } else {
            ((seconds - self.born) / grow_time(self.kind)).clamp(0.0, 1.0)
        }
    }

    /// Строка файла, её прочтёт [`restore`].
    pub(super) fn save(&self) -> Variant {
        let (name, _, _) = traits(self.kind);
        let Cell { x, y } = self.ground;
        let mut spec: Vec<Variant> = vec![
            name.into(),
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

    pub(super) fn wild(plant: worldgen::Plant) -> Self {
        Self::new(plant.kind, plant.ground, plant.anchor)
    }

    fn new(kind: PlantKind, ground: Cell, anchor: bool) -> Self {
        let (_, fruit, _) = traits(kind);
        Self {
            kind,
            ground,
            anchor,
            born: WILD,
            alive: true,
            dna: 0,
            by: String::new(),
            fruit,
            landing: None,
        }
    }
}

/// Сколько свободных клеток над землёй нужно растению, которое генератор научился сажать позже
/// прочих: в старом мире его место могло быть занято. У прочих — `None`.
pub(super) fn headroom(plant: &worldgen::Plant) -> Option<i32> {
    match plant.kind {
        PlantKind::Rubber => Some(4),
        _ if plant.late => Some(4),
        PlantKind::Wheat | PlantKind::Nest | PlantKind::Cow | PlantKind::Boletus => Some(2),
        _ => None,
    }
}

impl GameWorld {
    /// Растения из файла поверх тех, что поставил генератор. `headroom` — по номерам генератора.
    pub(super) fn restore_plants(&mut self, game: &Variant, headroom: &[Option<i32>]) {
        let known = restore(&mut self.plants, game.list("plants"), game.list("flora"));
        for (i, &height) in headroom.iter().enumerate() {
            // Яблоня двора стоит последней и растёт только у Большого дерева.
            let homeless = self.land.has_yard && i + 1 == headroom.len() && !self.yard_stands();
            let fits = height.is_none_or(|height| self.has_room(self.plants[i].ground, height));
            if !known[i] && (homeless || !fits) {
                self.plants[i].alive = false;
            }
        }
    }

    /// Земля, на которой растут, и над ней столько пустых клеток.
    fn has_room(&self, Cell { x, y }: Cell, height: i32) -> bool {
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
        let kind = KINDS
            .into_iter()
            .find(|&kind| name.as_str() == Some(traits(kind).0));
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
                plants.push(Plant::new(kind, ground, false));
                plants.last_mut().unwrap()
            }
        };
        plant.born = born;
        plant.alive = alive.as_int() != Some(0);
        if traits(kind).2 {
            plant.dna = rest.first().and_then(Variant::as_int).map_or(0, clean);
            let by = rest.get(1).and_then(Variant::as_str).unwrap_or("");
            plant.by = by.trim().to_owned();
        } else if let Some([x, y]) = rest
            .first()
            .and_then(|hop| hop.get("hop")?.as_array())
            .filter(|_| kind == PlantKind::Cow)
        {
            plant.landing = place(x, y);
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
    let remembers = matches!(
        item,
        Item::SEED_SAKURA
            | Item::SEED_APPLE
            | Item::SEED_PALM
            | Item::SEED_BUSH
            | Item::SEED_SPRUCE
            | Item::SPORE
            | Item::SEED_RUBBER
    );
    if remembers {
        clean(dna)
    } else {
        0
    }
}

/// Чужое число вместо ДНК превращается в ноль (`Dna.clean`): по генам рисуется дерево.
fn clean(dna: i64) -> i64 {
    let gene = |shift: u32, bits: u32| dna >> shift & ((1 << bits) - 1);
    let colors = [0, 4, 8].iter().all(|&shift| gene(shift, 4) != 0);
    let stitches = (1..=56).contains(&gene(12, 6));
    // Рисунок не выше холста, сдвиг от −3 до 3 клеток, окрасов у котиков шестнадцать.
    let shape = gene(21, 3) < 7 && gene(24, 3) < 7 && gene(33, 5) <= 16;
    if (1..1 << 38).contains(&dna) && colors && stitches && shape {
        dna
    } else {
        0
    }
}
