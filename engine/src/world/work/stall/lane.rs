//! Дорожка очереди (`Stall.lane_of` из scripts/machines/stall.gd). Покупатели идут по полу сбоку от
//! прилавка: на ступеньку вверх или вниз — шагом, а стена, обрыв, вода и лава — конец дорожки. Дальше
//! конца покупателя не видно: он выходит оттуда и уходит туда дымком.

use super::{Guest, Stall, Step, SLOTS};
use crate::{
    body::TILE,
    hero,
    math::{move_toward, Vec2},
    state::State,
    world::{
        work::{path::Ground, GameWorld},
        STEP,
    },
    worldgen::Cell,
};
use alloc::{vec, vec::Vec};

/// Дальше стольких клеток покупатели не ходят, а на всю очередь хватает стольких.
const CELLS: i32 = 11;
const QUEUE: i32 = 6;
/// Первый стоит в стольких точках от прилавка, следующие — через столько. На короткой дорожке теснее,
/// но не теснее стольких: котик шириной двенадцать.
const FIRST: f64 = 24.;
const GAP: f64 = 32.;
const TIGHT: f64 = 14.;
/// Точек в секунду, и за сколько точек до своего места он показывается.
const PACE: f64 = 44.;
const ENTERS: f64 = 56.;
/// Дымок виден, пока ушедший за край не отошёл на столько.
const SMOKE: f64 = 24.;
/// За столько точек до ступеньки котик поднимается, и на столько отходит, сойдя с неё.
const RISE: f64 = 8.;
/// Пол от середины клетки и половина котика.
const FLOOR: f64 = 8.;
const HALF: f64 = hero::SIZE.x as f64 * 0.5;
/// Дорожку смотрят заново раз в столько секунд: рядом копают.
const LOOKS: f64 = 0.5;

#[derive(Clone, Debug, PartialEq, State)]
pub struct Lane {
    /// Пол в клетках от прилавка, точек от середины его клетки вниз.
    pub feet: Vec<f64>,
    /// Упёрлась раньше, чем кончились клетки.
    pub is_cut: bool,
    pub side: i32,
    wait: f64,
}

/// Где покупателя видно.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Spot {
    /// Его лапки, точек от середины прилавка.
    pub at: Vec2,
    /// Стоит на дорожке, а не за её краем.
    pub is_shown: bool,
    /// Только что скрылся или вот-вот выйдет: у края дымок.
    pub is_smoke: bool,
    /// Край дорожки: там дымок и заказ того, кто ждёт дальше.
    pub edge: Vec2,
}

impl Default for Lane {
    fn default() -> Self {
        Self {
            feet: vec![FLOOR],
            is_cut: false,
            side: 0,
            wait: 0.,
        }
    }
}

impl Lane {
    fn cells(&self) -> i32 {
        if self.is_cut {
            self.feet.len() as i32 - 1
        } else {
            CELLS
        }
    }

    /// До скольких точек от прилавка покупателя видно целиком.
    fn room(&self) -> f64 {
        if self.is_cut {
            (self.feet.len() - 1) as f64 * TILE + TILE * 0.5 - HALF
        } else {
            f64::INFINITY
        }
    }

    /// Шаг очереди: на короткой дорожке теснее, чтобы последний стоял на полу, а не в стене.
    fn gap(&self) -> f64 {
        let (room, rest) = (self.room(), (SLOTS - 1) as f64);
        if FIRST + GAP * rest <= room {
            GAP
        } else {
            ((room - FIRST) / rest).clamp(TIGHT, GAP)
        }
    }

    fn place(&self, rank: usize) -> f64 {
        FIRST + self.gap() * rank as f64
    }

    /// Лапки котика в стольких точках от прилавка. Стоит он на самом высоком полу под собой: к ступеньке
    /// поднимается заранее, а сходит, когда весь над нижним полом.
    fn point(&self, away: f64) -> Vec2 {
        let last = self.feet.len() - 1;
        let mut y = self.feet[((away / TILE + 0.5) as usize).min(last)];
        for (j, step) in self.feet.windows(2).enumerate() {
            let (near, far) = (step[0], step[1]);
            let edge = (j as f64 + 0.5) * TILE;
            let past = if near > far { edge - away } else { away - edge };
            if near != far && (0. ..HALF + RISE).contains(&past) {
                let share = ((past - HALF) / RISE).clamp(0., 1.);
                let ease = share * share * (3. - 2. * share);
                let (top, bottom) = (near.min(far), near.max(far));
                y = y.min(top + (bottom - top) * ease);
            }
        }
        Vec2::new(f64::from(self.side) * away, y)
    }

    fn spot(&self, guest: &Guest) -> Spot {
        let away = guest.away.unwrap_or(0.).max(0.);
        let (at, room) = (self.point(away), self.room());
        let is_shown = away <= room;
        Spot {
            at,
            is_shown,
            is_smoke: !is_shown && away <= room + SMOKE && guest.step != Step::Waits,
            edge: if is_shown { at } else { self.point(room) },
        }
    }
}

impl Stall {
    /// Покупатели и где их видно.
    pub fn guests(&self) -> impl Iterator<Item = (&Guest, Spot)> {
        self.queue
            .iter()
            .map(|guest| (guest, self.lane.spot(guest)))
    }

    /// Очередь стоит теснее обычного, и заказы над ней идут лесенкой.
    pub fn is_tight(&self) -> bool {
        self.lane.gap() < GAP
    }
}

impl GameWorld {
    /// Пройдёт ли тут покупатель: не камень и не вода.
    fn is_dry_way(&self, cell: Cell) -> bool {
        let ground = Ground(&self.cells);
        ground.is_open(cell) && !ground.is_wet(cell)
    }

    /// Встанет ли он тут: котик выше клетки, а под ним нужен пол.
    fn is_dry_floor(&self, cell @ Cell { x, y }: Cell) -> bool {
        self.is_dry_way(cell)
            && self.is_dry_way(Cell { x, y: y - 1 })
            && Ground(&self.cells).is_solid(x, y + 1)
    }

    fn lane(&self, from: Cell, side: i32) -> Lane {
        let mut feet = vec![FLOOR];
        let mut y = from.y;
        for x in (1..=CELLS).map(|k| from.x + side * k) {
            let at = |x, down| Cell { x, y: y + down };
            y += if self.is_dry_floor(at(x, 0)) {
                0
            } else if self.is_dry_floor(at(x, -1)) && self.is_dry_way(at(x - side, -2)) {
                -1
            } else if self.is_dry_way(at(x, -1)) && self.is_dry_floor(at(x, 1)) {
                1
            } else {
                break;
            };
            feet.push(f64::from(y - from.y) * TILE + FLOOR);
        }
        Lane {
            is_cut: feet.len() as i32 <= CELLS,
            feet,
            side,
            wait: LOOKS,
        }
    }

    /// С какой стороны встать очереди: где дорожка длиннее, а при равной — где у прилавка нет построек.
    pub(super) fn free_side(&self, i: usize) -> i32 {
        let cell = self.buildings[i].cell;
        let score = |side: i32| {
            let room = self.lane(cell, side).cells();
            let is_free = |k: &i32| {
                let x = cell.x + side * k;
                self.building_at(Cell { x, ..cell }).is_none()
            };
            let free = (1..=room.min(3)).take_while(is_free).count() as i32;
            room.min(QUEUE) * 4 + free
        };
        if score(1) > score(-1) {
            1
        } else {
            -1
        }
    }

    /// Шаги покупателей: к своему месту в очереди, а уходящие — прочь (`Stall._walk`).
    pub(super) fn walk_queue(&mut self, i: usize) {
        let cell = self.buildings[i].cell;
        let stall = self.stall_mut(i);
        if stall.queue.is_empty() {
            return;
        }
        let side = stall.side;
        stall.lane.wait -= STEP;
        if stall.lane.wait <= 0. || stall.lane.side != side {
            let lane = self.lane(cell, side);
            self.stall_mut(i).lane = lane;
        }
        let Stall { lane, queue, .. } = self.stall_mut(i);
        let mut rank = 0;
        for guest in queue {
            let goal = lane.place(rank);
            if guest.is_queued() {
                rank += 1;
                let enters = if guest.step == Step::Comes {
                    ENTERS
                } else {
                    0.
                };
                let away = guest.away.unwrap_or(goal + enters);
                guest.away = Some(move_toward(away, goal, PACE * STEP));
            } else {
                guest.away = Some(guest.away.unwrap_or(goal) + PACE * STEP);
            }
        }
    }
}
