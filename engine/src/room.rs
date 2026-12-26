//! Комната, в которую входит котик: у неё своя карта поверх мира, свои стены, дверь и вещи
//! (scripts/entities/house_interior.gd). Пока комната одна — кабина котолёта (rocket_cabin.gd), домики
//! жителей придут следом.

use crate::{
    body::{Moved, TILE},
    math::{floor, Vec2},
    worldgen::Cell,
};
use core::ops::RangeInclusive;

/// Ближе стольких пикселей до вещи и до двери достаёт E.
const REACH: f64 = 20.0;
const DOOR_REACH: f64 = 18.0;
/// На столько середина котика выше пола.
const STANDS: f64 = 11.0;
/// Зазор между телом и стеной, в которую оно упёрлось.
const GAP: f64 = 0.01;

/// Вещь кабины, у которой есть дело для E.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Fixture {
    Seat,
    /// Карта Мурры: куда летим.
    Map,
    /// Бак.
    Gauge,
    /// Красная кнопка.
    Button,
}

/// Вещи кабины и столбцы, в которых они стоят.
const CABIN: [(Fixture, i32); 7] = [
    (Fixture::Seat, 4),
    (Fixture::Seat, 5),
    (Fixture::Seat, 6),
    (Fixture::Seat, 7),
    (Fixture::Map, 8),
    (Fixture::Gauge, 9),
    (Fixture::Button, 10),
];

#[derive(Clone, Debug)]
pub struct Room {
    /// Левый край карты и её пол, пиксели мира. Под полом — ещё один ряд, это нижняя стена.
    pub corner: Vec2,
    /// Клеток в карте вместе со стенами.
    pub columns: i32,
    pub rows: i32,
    /// Столбец двери.
    pub door: i32,
    pub things: &'static [(Fixture, i32)],
}

/// Клетки, которые задевает отрезок. Касание не в счёт.
fn covered(from: f32, size: f32) -> RangeInclusive<i32> {
    floor(f64::from(from) / TILE)..=floor((f64::from(from + size) - 0.001) / TILE)
}

impl Room {
    /// Кабина котолёта, который стоит в этой клетке. Дверь в ней там же, где дверца снаружи.
    pub fn cabin(Cell { x, y }: Cell) -> Self {
        const DOOR: i32 = 2;
        let edge = |cell: i32| f64::from(cell) * TILE;
        Self {
            corner: Vec2::new(edge(x - DOOR), edge(y + 1)),
            columns: 12,
            rows: 6,
            door: DOOR,
            things: &CABIN,
        }
    }

    /// Стена ли эта клетка. Ряд 0 — под полом, выше него ряды отрицательные.
    pub(crate) fn is_wall(&self, column: i32, row: i32) -> bool {
        !(1..self.columns - 1).contains(&column) || !(2 - self.rows..0).contains(&row)
    }

    /// Упёрлось бы в стену тело, у которого здесь левый верхний угол. Отсчёт — от угла комнаты.
    fn blocks(&self, corner: Vec2, size: Vec2) -> bool {
        let mut rows = covered(corner.y, size.y);
        rows.any(|row| covered(corner.x, size.x).any(|column| self.is_wall(column, row)))
    }

    /// Ход тела: сначала вбок, потом по высоте (`move_body`).
    pub fn move_body(&self, from: Vec2, motion: Vec2, size: Vec2) -> Moved {
        let half = size * 0.5;
        let edge = |at: f64| f64::from(floor(at / TILE)) * TILE;
        let mut moved = Moved::default();
        let mut p = from - self.corner;
        if motion.x != 0.0 {
            p.x += motion.x;
            if self.blocks(p - half, size) {
                moved.hit_x = true;
                p.x = if motion.x > 0.0 {
                    edge(p.x() + half.x()) - half.x() - GAP
                } else {
                    edge(p.x() - half.x()) + TILE + half.x() + GAP
                } as f32;
            }
        }
        if motion.y != 0.0 {
            p.y += motion.y;
            if self.blocks(p - half, size) {
                moved.hit_y = true;
                moved.on_ground = motion.y > 0.0;
                p.y = if motion.y > 0.0 {
                    edge(p.y() + half.y()) - half.y() - GAP
                } else {
                    edge(p.y() - half.y()) + TILE + half.y() + GAP
                } as f32;
            }
        }
        moved.position = p + self.corner;
        moved
    }

    fn place(&self, column: i32) -> Vec2 {
        self.corner
            .offset((f64::from(column) + 0.5) * TILE, -STANDS)
    }

    /// Где стоит тот, кто только что вошёл.
    pub fn threshold(&self) -> Vec2 {
        self.place(self.door)
    }

    /// Вещь, до которой отсюда достаёт E, и где она.
    pub fn thing_near(&self, at: Vec2) -> Option<(Fixture, Vec2)> {
        let things = self.things.iter();
        let things = things.map(|&(thing, column)| (thing, self.place(column)));
        let near = things.filter(|(_, place)| place.distance_to(at) < REACH);
        near.min_by(|(_, a), (_, b)| a.distance_to(at).total_cmp(&b.distance_to(at)))
    }

    /// Отсюда E выпускает наружу: котик у двери, и вещи ближе неё нет.
    pub fn leads_out(&self, at: Vec2) -> bool {
        let away = at.distance_to(self.threshold());
        let thing = self.thing_near(at);
        away < DOOR_REACH && thing.is_none_or(|(_, place)| away <= place.distance_to(at))
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::hero::SIZE;

    const PAD: Cell = Cell { x: 100, y: 40 };

    #[test]
    fn walls_stop_the_cat_on_every_side() {
        let room = Room::cabin(PAD);
        let start = room.threshold();
        // Дверь в кабине — ровно над дверцей снаружи.
        assert_eq!((start.x, start.y), (100. * 16. + 8., 41. * 16. - 11.));
        let run = |x: f64, y: f64| {
            let mut at = start;
            let mut last = Moved::default();
            for _ in 0..200 {
                last = room.move_body(at, Vec2::new(x, y), SIZE);
                at = last.position;
            }
            (at - room.corner, last)
        };
        let (left, moved) = run(-3.0, 0.0);
        assert!((left.x() - (16. + 6.01)).abs() < 0.001 && moved.hit_x);
        let (right, _) = run(3.0, 0.0);
        assert!((right.x() - (11. * 16. - 6.01)).abs() < 0.001);
        let (down, moved) = run(0.0, 3.0);
        assert!((down.y() + 11.01).abs() < 0.001 && moved.on_ground);
        let (up, moved) = run(0.0, -3.0);
        assert!((up.y() - (-4. * 16. + 11.01)).abs() < 0.001 && moved.hit_y && !moved.on_ground);
    }

    #[test]
    fn nearest_thing_answers_and_the_door_only_beside_itself() {
        let room = Room::cabin(PAD);
        let at = |column: f64| room.corner.offset(column * TILE, -STANDS);
        let thing = |column: f64| room.thing_near(at(column)).map(|(thing, _)| thing);
        assert_eq!(thing(2.5), None);
        assert_eq!(thing(8.4), Some(Fixture::Map));
        assert_eq!(thing(9.6), Some(Fixture::Gauge));
        assert_eq!(thing(11.2), Some(Fixture::Button));
        assert!(room.leads_out(at(2.5)) && room.leads_out(at(3.4)));
        assert!(!room.leads_out(at(3.7)) && !room.leads_out(at(4.0)));
    }
}
