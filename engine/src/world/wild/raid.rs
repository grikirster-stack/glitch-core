//! Ночной набег на ящик червя (scripts/world/worm_raids.gd). Раз в две-три ночи дикий червь ползёт к ящику, в
//! который носит ручной. Свет, стена и сытый пирогом сторож его остановят, а нет их — земля дрожит, червь
//! вылезает и жуёт. Прогнать его можно ударом, светом или угощением.

use super::{Doing, Wild, DOWN};
use crate::{
    body::{cell_of, center},
    catalog::{balance::*, Item, Machine as Kind, Tile},
    inventory::Stack,
    math::{ceil, Vec2},
    rng::Rng,
    sound::Sound,
    state::State,
    world::{GameWorld, Omen, STEP},
    worldgen::Cell,
    worm::Breed,
};
use alloc::{format, string::String, vec::Vec};

/// «RAID»: сид набега не совпадает с сидом мира.
const SALT: i64 = 0x5241_4944;
/// Пока земля дрожит, крошка сыплется раз в столько секунд.
const RUMBLE: f64 = 0.8;
/// Червь вылезает на столько пикселей от середины ящика, а сторожа ящика ищет раз в столько секунд.
const BESIDE: f64 = 13.0;
const LOOK: f64 = 0.25;

/// Набег в пути: к какому ящику, через сколько секунд, дрожит ли уже земля и когда посыплется крошка.
#[derive(Clone, Copy, Debug, PartialEq, State)]
pub(super) struct Raid {
    cell: Cell,
    left: f64,
    warned: bool,
    rumble: f64,
}

impl Raid {
    pub fn numbers(&self) -> [f64; 5] {
        let Cell { x, y } = self.cell;
        let warned = u8::from(self.warned);
        [x.into(), y.into(), self.left, warned.into(), self.rumble]
    }
}

/// Червь вылез у ящика: чей груз он жуёт, сколько ему осталось и когда он снова оглядится.
#[derive(Clone, Copy, Debug, PartialEq, State)]
pub(super) struct Meal {
    cell: Cell,
    pub left: f64,
    look: f64,
}

/// Что бережёт ящик.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
enum Guard {
    Light,
    /// Со всех четырёх сторон — порода, которую червь этого края не грызёт.
    Wall,
    /// Ручной червь, сытый пирогом.
    Friend,
}

impl Guard {
    fn words(self, name: &str) -> String {
        match self {
            Self::Light => format!(
                "{name} подкрался к ящику червя, но испугался света и уполз. Фонарь бережёт груз!"
            ),
            Self::Wall => format!("{name} не смог прогрызть стену вокруг ящика червя и уполз."),
            Self::Friend => {
                format!("{name} подкрался к ящику червя, но твой червь его прогнал!")
            }
        }
    }
}

impl Wild {
    /// Жуёт груз. Ящик сняли или он опустел — уползает, а у ящика посветлело — пугается.
    pub(super) fn devour(&mut self, world: &mut GameWorld) {
        let Some(meal) = &mut self.meal else {
            return self.sink();
        };
        let cell = meal.cell;
        let Some(i) = world.laden_box(cell) else {
            return self.sink();
        };
        meal.look -= STEP;
        if meal.look <= 0.0 {
            meal.look = LOOK;
            let light = world.scares_worm(cell_of(self.position));
            let guard = world.box_guard(i).or(light.then_some(Guard::Light));
            if let Some(guard) = guard {
                world.tell_box_owner(i, guard.words(Breed::of(world.land.biome).name));
                return self.sink();
            }
        }
        meal.left -= STEP;
        if meal.left > 0.0 {
            return;
        }
        self.sink();
        // Хозяин вышел, пока червь жевал: прогнать его некому, и есть он не станет.
        let Some(who) = world.box_keeper(i) else {
            return;
        };
        let eaten = world.tip_box(i);
        world.hear_from(self.position, Sound::Break, -4.0, 0.7);
        let name = Breed::of(world.land.biome).name;
        world.tell_cat(who, format!("{name} съел из ящика червя {eaten} шт. и опрокинул его! Поставь у ящика фонарь — света он боится."));
    }
}

impl GameWorld {
    /// С началом ночи разыграть набеги, а потом вести те, что в пути.
    pub(super) fn run_worm_raids(&mut self) {
        let day = self.clock.day;
        if self.clock.time >= NIGHT_START && self.den.night != day {
            self.den.night = day;
            self.den.raids = self.plan_raids();
        }
        for k in (0..self.den.raids.len()).rev() {
            let mut raid = self.den.raids[k];
            raid.left -= STEP;
            if raid.warned {
                raid.rumble -= STEP;
                if raid.rumble <= 0.0 {
                    raid.rumble = RUMBLE;
                    self.shake_ground(raid.cell);
                }
            }
            if raid.left <= 0.0 && !self.advance_raid(&mut raid) {
                self.den.raids.remove(k);
            } else {
                self.den.raids[k] = raid;
            }
        }
    }

    /// Случай набега зависит только от мира, смены и того, к кому он.
    fn raid_dice(&self, key: i64) -> Rng {
        let seed = (self.land.seed ^ SALT)
            .wrapping_add(self.clock.day.wrapping_mul(7919))
            .wrapping_add(key.wrapping_mul(104_729));
        Rng::new(seed)
    }

    /// Каждому хозяину, который сейчас в игре, — жребий, и один из его непустых ящиков.
    fn plan_raids(&self) -> Vec<Raid> {
        let mut owners: Vec<(i64, Vec<Cell>)> = Vec::new();
        for building in &self.buildings {
            let Some(i) = self.laden_box(building.cell) else {
                continue;
            };
            let Some(who) = self.box_keeper(i) else {
                continue;
            };
            let uid = self.uid_of(who);
            match owners.iter_mut().find(|(owner, _)| *owner == uid) {
                Some((_, cells)) => cells.push(building.cell),
                None => owners.push((uid, alloc::vec![building.cell])),
            }
        }
        let raids = owners.into_iter().filter_map(|(uid, mut cells)| {
            let mut dice = self.raid_dice(uid);
            if f64::from(dice.randf()) >= PET_RAID_CHANCE {
                return None;
            }
            cells.sort_unstable_by_key(|cell| (cell.x, cell.y));
            let cell = cells[dice.word() as usize % cells.len()];
            let (soon, late) = PET_RAID_DELAY;
            Some(Raid {
                cell,
                left: dice.between(soon, late),
                warned: false,
                rumble: 0.0,
            })
        });
        raids.collect()
    }

    /// Набег на этот ящик без жребия, через столько секунд.
    pub fn raid_box(&mut self, cell: Cell, left: f64) {
        self.den.raids.push(Raid {
            cell,
            left,
            warned: false,
            rumble: 0.0,
        });
    }

    /// Дикий у ящика. Защищён тот — уходит ни с чем, нет — сперва дрожит земля, потом он вылезает. `true` —
    /// набег продолжается.
    fn advance_raid(&mut self, raid: &mut Raid) -> bool {
        let Some(i) = self.laden_box(raid.cell) else {
            return false;
        };
        if self.box_keeper(i).is_none() {
            return false;
        }
        if let Some(guard) = self.box_guard(i) {
            self.tell_box_owner(i, guard.words(Breed::of(self.land.biome).name));
            return false;
        }
        if !raid.warned {
            (raid.warned, raid.left) = (true, PET_RAID_WARN);
            let words = "Земля дрожит у ящика червя! Ползёт дикий червь: поставь рядом фонарь или \
                         прогони его.";
            self.tell_box_owner(i, words.into());
            return true;
        }
        let Cell { x, y } = raid.cell;
        let key = i64::from(x) * 4099 + i64::from(y);
        let seed = self.raid_dice(key).word();
        self.post_raider(raid.cell, seed);
        false
    }

    /// Червь вылезает сбоку от ящика, где пусто, а нет такого места — снизу (`GiantWorm.raider`).
    fn post_raider(&mut self, cell: Cell, seed: u32) {
        let is_open = |&(dx, dy): &(i32, i32)| {
            let beside = Cell {
                x: cell.x + dx,
                y: cell.y + dy,
            };
            !self.is_rock(beside) && self.building_at(beside).is_none()
        };
        let (dx, dy) = [(-1, 0), (1, 0), (0, -1)]
            .into_iter()
            .find(is_open)
            .unwrap_or((0, 1));
        let side = Vec2::new(dx.into(), dy.into());
        let tail = if dy == 0 { DOWN } else { side };
        let at = center((cell.x, cell.y)) + side * BESIDE;
        let mut worm = Wild::new(self.squad.count_in(), at, tail, seed);
        (worm.doing, worm.is_raider) = (Doing::Raids, true);
        worm.dir = side * -1.0;
        worm.meal = Some(Meal {
            cell,
            left: PET_RAID_TIME,
            look: 0.0,
        });
        self.wilds.push(worm);
    }

    /// Земля под ящиком дрожит.
    fn shake_ground(&mut self, Cell { x, y }: Cell) {
        let cell = Cell { x, y: y + 1 };
        let tile = Tile(self.cells.tile(cell.x, cell.y));
        self.omens.push(Omen::Rumble { cell, tile });
    }

    /// Ящик червя в этой клетке, если в нём что-то лежит.
    fn laden_box(&self, cell: Cell) -> Option<usize> {
        let i = self.building_at(cell)?;
        let building = &self.buildings[i];
        let chest = building.chest.as_ref()?;
        let is_laden = chest.slots.iter().any(|slot| !slot.is_empty());
        (building.kind == Kind::RequestBox && is_laden).then_some(i)
    }

    /// Нора с червём, который носит в этот ящик.
    fn box_burrow(&self, chest: usize) -> Option<usize> {
        let mut homes = self.burrows().filter(|(_, home)| home.worm.is_some());
        homes.find_map(|(i, _)| (self.worm_box(i) == Some(chest)).then_some(i))
    }

    /// Место его хозяина. `None` — его сейчас нет в игре.
    fn box_keeper(&self, chest: usize) -> Option<usize> {
        let home = self.burrow(self.box_burrow(chest)?)?;
        self.seat_of(home.owner?)
    }

    fn tell_box_owner(&mut self, chest: usize, words: String) {
        if let Some(who) = self.box_keeper(chest) {
            self.tell_cat(who, words);
        }
    }

    /// Что бережёт ящик от дикого червя (`WormPets.box_guard`).
    fn box_guard(&self, chest: usize) -> Option<Guard> {
        let cell @ Cell { x, y } = self.buildings[chest].cell;
        if self.scares_worm((cell.x, cell.y)) {
            return Some(Guard::Light);
        }
        let is_shut = |(dx, dy): (i32, i32)| {
            let beside = Cell {
                x: x + dx,
                y: y + dy,
            };
            let is_built = self.building_at(beside).is_some();
            is_built || self.is_rock(beside) && !self.lets_worm(beside)
        };
        if [(1, 0), (-1, 0), (0, 1), (0, -1)].into_iter().all(is_shut) {
            return Some(Guard::Wall);
        }
        let fed = self.burrows().any(|(i, home)| {
            let is_fed = home.worm.as_ref().is_some_and(|worm| worm.boost > 0);
            is_fed && self.worm_box(i) == Some(chest)
        });
        fed.then_some(Guard::Friend)
    }

    /// Дожевал: половина каждой стопки съедена, а ящик с остатком лежит на земле и не пропадёт. Ответ —
    /// сколько съедено (`WormPets.raid_eat`).
    fn tip_box(&mut self, i: usize) -> u32 {
        let Cell { x, y } = self.buildings[i].cell;
        let at = center((x, y)).offset(0.0, -4.0);
        let Some(chest) = self.buildings[i].chest.as_mut() else {
            return 0;
        };
        let slots: Vec<Stack> = chest.slots.iter_mut().map(core::mem::take).collect();
        let mut eaten = 0;
        let mut k = 0;
        for slot in slots.into_iter().filter(|slot| !slot.is_empty()) {
            let bite = ceil(f64::from(slot.count) * 0.5) as u32;
            eaten += bite;
            let left = slot.count - bite;
            if left > 0 {
                let at = at.offset(f64::from(k % 5 - 2) * 4.0, 0.0);
                self.drops.spill(Stack::new(slot.item, left), at, true);
                k += 1;
            }
        }
        self.remove(i, false);
        self.drops.spill(Stack::new(Item::REQUEST_BOX, 1), at, true);
        eaten
    }
}
