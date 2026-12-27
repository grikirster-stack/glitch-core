//! Конец генерации: вентиляция по готовым пещерам, небесный тайник и городская канатка.

use super::hidden::{Place, HALF};
use super::{Cell, Machine, Sign, World, CAMP, H, W};
use crate::catalog::{balance::SKY_LOOT, Item};
use crate::hash;
use crate::inventory::Stack;
use crate::rng::Rng;
use crate::state::State;
use crate::terrain::tile::*;
use alloc::{
    format,
    string::{String, ToString},
    vec::Vec,
};

const SALT: i64 = 0x534b_5946;
/// Названия из World.SKY_PLACES, к ним добавляется «Первой семёрки».
const PLACES: [&str; 4] = [
    "Небесный чердак",
    "Облачная кладовая",
    "Смотровая вышка",
    "Воздушная почта",
];

/// Обломок воздушной почты над землёй. Нос слева открыт, к нему приходит лестница.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub struct SkyCache {
    pub left: i32,
    pub right: i32,
    pub floor: i32,
    pub chest: Cell,
    /// Номер названия.
    pub name: usize,
    /// Левая клетка малого обломка.
    pub debris: Option<Cell>,
}

impl SkyCache {
    pub fn title(&self) -> String {
        format!("{} Первой семёрки", PLACES[self.name])
    }

    /// Клетка самописца с названием отсека.
    pub fn recorder(&self) -> Cell {
        Cell {
            x: self.left + 3,
            y: self.floor - 1,
        }
    }

    /// Клетки обломка и их тайлы: пол, днище, корма с иллюминатором и обрывок крыши.
    pub fn parts(&self) -> Vec<(Cell, u8)> {
        let (left, right, floor) = (self.left, self.right, self.floor);
        let mut parts = Vec::new();
        let mut row = |from: i32, to: i32, y: i32, tile: u8| {
            parts.extend((from..to).map(|x| (Cell { x, y }, tile)));
        };
        row(left, right + 1, floor, STEEL);
        row(left + 2, right - 1, floor + 1, PANEL);
        row(left + 4, right - 3, floor + 2, PANEL);
        row(right, right + 1, floor - 1, PANEL);
        row(right, right + 1, floor - 2, GLASS);
        row(right - 3, right + 1, floor - 3, PANEL);
        if let Some(Cell { x, y }) = self.debris {
            row(x, x + 3, y, PANEL);
            row(x + 1, x + 2, y - 1, GLASS);
        }
        parts
    }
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
        for (Cell { x, y }, id) in cache.parts() {
            if self.tile(x, y) == AIR {
                self.set(x, y, id);
            }
        }
        let mut rng = sky_rng(self.seed, 1);
        let kinds = rng.int(3, 6) as usize;
        let mut pool = SKY_LOOT;
        rng.shuffle(&mut pool);
        let mut items: Vec<Stack> = pool[..kinds]
            .iter()
            .map(|&(item, [from, to])| Stack::new(item, rng.int(from, to) as u32))
            .collect();
        // Без линзы лестница в небо ни к чему, она лежит всегда.
        items.push(Stack::new(Item::LENS, 1));
        let hoard = Machine::Chest {
            items,
            permanent: true,
        };
        self.place_machine(cache.chest, hoard);
        self.sky_cache = Some(cache);
    }

    /// Сид записки, которая лежит в тайнике.
    pub(crate) fn sky_note_seed(&self) -> i64 {
        sky_seed(self.seed, 2)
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
fn sky_seed(seed: i64, stream: i64) -> i64 {
    hash::ints(&[seed, SALT, stream]).into()
}

fn sky_rng(seed: i64, stream: i64) -> Rng {
    Rng::new(sky_seed(seed, stream))
}
