//! Конец генерации: вентиляция по готовым пещерам, небесный тайник и городская канатка.

use super::hidden::{Place, HALF};
use super::{Cell, Machine, Sign, Stack, World, CAMP, H, W};
use crate::rng::Rng;
use crate::terrain::tile::*;
use alloc::{format, string::ToString, vec::Vec};

const SALT: i64 = 0x534b_5946;
/// Названия из World.SKY_PLACES, к ним добавляется «Первой семёрки».
pub const PLACES: [&str; 4] = [
    "Небесный чердак",
    "Облачная кладовая",
    "Смотровая вышка",
    "Воздушная почта",
];
/// Balance.SKY_LOOT: слитки, стекло, кристаллы, уголь, коллектор, маяк, горелка и фейерверки.
const LOOT: [(u16, i32, i32); 9] = [
    (10, 2, 4),
    (9, 2, 4),
    (11, 2, 4),
    (3, 3, 6),
    (4, 4, 8),
    (44, 1, 1),
    (40, 1, 1),
    (39, 1, 1),
    (79, 3, 6),
];
const LENS: u16 = 47;

/// Обломок воздушной почты над землёй. Нос слева открыт, к нему приходит лестница.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct SkyCache {
    pub left: i32,
    pub right: i32,
    pub floor: i32,
    pub chest: Cell,
    /// Номер в [`PLACES`].
    pub name: usize,
    /// Левая клетка малого обломка.
    pub debris: Option<Cell>,
}

impl World {
    /// Озёра и деревня могли засыпать вентиляцию или вынуть пол из-под неё.
    /// Висящую опускаем, засыпанную и залитую убираем.
    pub(super) fn settle_vents(&mut self) {
        let mut kept: Vec<Cell> = Vec::new();
        for &Cell { x, mut y } in &self.vents {
            if self.tile(x, y) != AIR {
                continue;
            }
            while y < H - 5 && self.tile(x, y + 1) == AIR {
                y += 1;
            }
            if solid(self.tile(x, y + 1)) && !kept.contains(&Cell { x, y }) {
                kept.push(Cell { x, y });
            }
        }
        self.vents = kept;
    }

    pub(super) fn place_sky_cache(&mut self) {
        let Some(cache) = self.plan_sky_cache() else {
            return;
        };
        let (left, right, floor) = (cache.left, cache.right, cache.floor);
        let mut parts = Vec::new();
        parts.extend((left..=right).map(|x| (x, floor, STEEL)));
        parts.extend((left + 2..right - 1).map(|x| (x, floor + 1, PANEL)));
        parts.extend((left + 4..right - 3).map(|x| (x, floor + 2, PANEL)));
        parts.extend([(right, floor - 1, PANEL), (right, floor - 2, GLASS)]);
        parts.extend((right - 3..=right).map(|x| (x, floor - 3, PANEL)));
        if let Some(Cell { x, y }) = cache.debris {
            parts.extend((x..x + 3).map(|x| (x, y, PANEL)));
            parts.push((x + 1, y - 1, GLASS));
        }
        for (x, y, id) in parts {
            if self.tile(x, y) == AIR {
                self.set(x, y, id);
            }
        }
        let mut rng = sky_rng(self.seed, 1);
        let kinds = rng.int(3, 6) as usize;
        let mut pool = LOOT;
        rng.shuffle(&mut pool);
        let mut items: Vec<Stack> = pool[..kinds]
            .iter()
            .map(|&(item, from, to)| Stack {
                item,
                count: rng.int(from, to) as u16,
            })
            .collect();
        // Без линзы лестница в небо ни к чему, она лежит всегда.
        items.push(Stack {
            item: LENS,
            count: 1,
        });
        self.place_machine(cache.chest, Machine::Chest(items));
        self.sky_cache = Some(cache);
    }

    /// Обломок висит над рельефом в стороне от лагеря, острова Мурграда и города.
    fn plan_sky_cache(&self) -> Option<SkyCache> {
        let mut rng = sky_rng(self.seed, 0);
        let debris = rng.chance(0.5);
        let width = rng.int(9, 11);
        let span = width + if debris { 6 } else { 1 };
        let want = rng.int(9, 12);
        let name = rng.pick(PLACES.len());
        let (dx, dy) = (rng.int(3, 4), rng.int(1, 3));
        let island = self
            .village
            .as_ref()
            .filter(|village| village.place == Place::Sky)
            .map(|village| village.cell.x);
        for _ in 0..32 {
            let x = rng.int(32, W - 9 - span);
            let near = |from: i32, to: i32| x + span + 1 >= from - 4 && x - 2 <= to + 4;
            let over_city = self.city.as_ref().is_some_and(|city| {
                let cable = city.cable.as_ref().is_some_and(|cable| {
                    let (first, last) = cable.ends();
                    near(first.x.min(last.x), first.x.max(last.x))
                });
                cable || near(city.span.0, city.span.1)
            });
            if (x + width / 2 - CAMP).abs() < 40
                || island.is_some_and(|cx| (x + span / 2 - cx).abs() < HALF + span + 8)
                || over_city
            {
                continue;
            }
            // Самая высокая занятая клетка под обломком, с деревьями и постройками.
            let ground = (x - 2..=x + span + 1)
                .filter_map(|x| (0..H - 1).find(|&y| self.tile(x, y) != AIR))
                .min()
                .unwrap_or(H - 1);
            let room = ground - 9;
            if room < 9 {
                continue;
            }
            let floor = ground - want.min(room) - 3;
            let right = x + width - 1;
            return Some(SkyCache {
                left: x,
                right,
                floor,
                chest: Cell {
                    x: right - 2,
                    y: floor - 1,
                },
                name,
                debris: debris.then_some(Cell {
                    x: right + dx,
                    y: floor - dy,
                }),
            });
        }
        None
    }

    /// Канатка над крышами. Не встаёт, если место опоры занято или под канатом стена.
    pub(super) fn build_city_cable(&mut self) {
        let Some(cable) = self.city.as_ref().and_then(|city| city.cable.clone()) else {
            return;
        };
        let free = |cell: &Cell| self.tile(cell.x, cell.y) == AIR && self.machine(*cell).is_none();
        let ready = cable
            .pylons
            .iter()
            .chain([&cable.lever, &cable.ember])
            .all(free)
            && cable
                .pylons
                .windows(2)
                .all(|pair| self.is_cable_clear(pair[0], pair[1]));
        if !ready {
            return;
        }
        for &cell in &cable.pylons {
            self.place_machine(cell, Machine::Pylon);
        }
        for pair in cable.pylons.windows(2) {
            self.cables.push((pair[0], pair[1]));
        }
        let (first, last) = cable.ends();
        self.cabins.push(first);
        self.place_machine(cable.lever, Machine::Lever { on: true });
        let dir = (last.x - first.x).signum();
        let ember = Machine::Ember {
            dir: if dir > 0 { 0 } else { 2 },
            coal: 4,
        };
        self.place_machine(cable.ember, ember);

        let to = if cable.to_village {
            "до Мурграда"
        } else {
            "до края города"
        };
        let notices = [
            format!(
                "Городская канатка: гондола ходит сама над крышами — {to}. Сесть — E у гондолы, \
                 позвать — E у опоры"
            ),
            "Городская канатка: над крышами — до площади котолёта. Сесть — E у гондолы, позвать — \
             E у опоры"
                .to_string(),
        ];
        for (x, notice) in [first.x + dir, last.x - dir].into_iter().zip(notices) {
            self.place_sign(Sign {
                cell: Cell {
                    x,
                    y: self.top(x) - 1,
                },
                title: "Канатка".to_string(),
                notice,
            });
        }
        self.has_city_cable = true;
    }

    /// Кабинка высотой 36 px задевает три ряда: пол станции и два над ним.
    /// Канаты города только отвесные и горизонтальные, поэтому хватает рамки между опорами.
    fn is_cable_clear(&self, a: Cell, b: Cell) -> bool {
        (a.x.min(b.x)..=a.x.max(b.x))
            .all(|x| (a.y.min(b.y) - 2..=a.y.max(b.y)).all(|y| !solid(self.tile(x, y))))
    }
}

/// У соседних сидов первые числа PCG почти одинаковы, поэтому Godot перемешивает сид,
/// соль и номер потока через hash([seed, SALT, stream]).
fn sky_rng(seed: i64, stream: i64) -> Rng {
    Rng::new(i64::from(hash_ints(&[seed, SALT, stream])))
}

/// Variant::hash для массива целых чисел, core/variant/array.cpp Godot 4.7.2.
fn hash_ints(list: &[i64]) -> u32 {
    const ARRAY: u32 = 28;
    let step = |h: u32, word: u32| {
        let part = word
            .wrapping_mul(0xcc9e_2d51)
            .rotate_left(15)
            .wrapping_mul(0x1b87_3593);
        (h ^ part)
            .rotate_left(13)
            .wrapping_mul(5)
            .wrapping_add(0xe654_6b64)
    };
    let start = step(0x07f0_7c65, ARRAY);
    let h = list.iter().fold(start, |h, &n| step(h, hash_int(n)));
    let h = (h ^ (h >> 16)).wrapping_mul(0x85eb_ca6b);
    let h = (h ^ (h >> 13)).wrapping_mul(0xc2b2_ae35);
    h ^ (h >> 16)
}

/// hash_one_uint64 из core/templates/hashfuncs.h.
fn hash_int(n: i64) -> u32 {
    let mut v = n as u64;
    v = (!v).wrapping_add(v << 18);
    v ^= v >> 31;
    v = v.wrapping_mul(21);
    v ^= v >> 11;
    v = v.wrapping_add(v << 6);
    v ^= v >> 22;
    v as u32
}
