//! Куда на дом залезают с земли (`VillageHouse.climb_spot`). Там, на самом верху, и сидит котёнок.

use super::{GameWorld, SIZE as KITTEN};
use crate::{
    body::Walker,
    hero::{ledges, SIZE as CAT},
    houses::Ledges,
    math::{ceil, floor, Vec2},
    worldgen::house::Kind,
};
use alloc::{vec, vec::Vec};

/// До уступа не выше стольких точек котик достаёт прыжком с места и подтягивается. Полточки — запас.
const HOP: f64 = 54.5;
/// Прыгают вверх из места не уже стольких точек: в щель поуже не попасть.
const ROOM: usize = 5;
/// Подоконник — ещё не крыша. Крыша начинается на столько точек выше земли.
const HIGH: f64 = 40.0;
/// На самом коньке — флюгер, поэтому малыш сидит на скате, в стольких точках от него.
const ASIDE: f64 = 9.0;

impl GameWorld {
    /// Где на крыше этого дома сидел бы малыш (`Game.kitten_spot` и `kitten_seat`). `None` — с земли на неё
    /// не залезть.
    pub(super) fn kitten_seat(&self, house: usize) -> Option<Vec2> {
        let roof = self.land.houses[house].floor().y() - HIGH;
        let top = self.climb_spot(house).filter(|top| top.y() <= roof)?;
        let seat = |x: f64| {
            let near = ledges::nearest(&self.ledges, (x, KITTEN.x()), top.y(), ASIDE * 1.5);
            let lower = near.filter(|&y| y > top.y() + 0.5 && self.can_hop(x, y, y));
            lower.map(|y| Vec2::new(x, y))
        };
        let seats = [ASIDE, -ASIDE].map(|aside| top.x() + aside);
        Some(seats.into_iter().find_map(seat).unwrap_or(top))
    }

    /// Самое высокое место дома, куда котик залезает с земли. Труба не в счёт: на неё прыгают отдельно.
    fn climb_spot(&self, house: usize) -> Option<Vec2> {
        let lot = &self.land.houses[house];
        // У норы уступ один — крышка колодца на улице.
        if lot.house.kind == Kind::Scout {
            return None;
        }
        let chimney = lot.house.chimney.as_ref();
        let chimney = chimney.map(|chimney| lot.floor().y() + chimney.top - 5.0);
        let mut best: Option<Vec2> = None;
        let ledges = self.ledges[house]
            .list
            .iter()
            .zip(self.climbed_ledges(house));
        for (ledge, _) in ledges.filter(|(_, is_climbed)| *is_climbed) {
            let line = &ledge.line;
            let is_flat = ledge.is_flat();
            if is_flat && chimney.is_some_and(|top| (line[0].y() - top).abs() < 0.01) {
                continue;
            }
            let mut top = (line[0] + line[line.len() - 1]) * 0.5;
            for &point in line.iter().filter(|_| !is_flat) {
                if point.y < top.y {
                    top = point;
                }
            }
            let is_higher = best.is_none_or(|best| top.y < best.y);
            if is_higher && self.can_hop(top.x(), top.y(), top.y()) {
                best = Some(top);
            }
        }
        best
    }

    /// До каких уступов дома котик добирается с земли: прыгает вверх с места, а вниз сходит.
    fn climbed_ledges(&self, house: usize) -> Vec<bool> {
        let Ledges { list, span } = &self.ledges[house];
        let ground = self.land.houses[house].floor().y();
        let start = f64::from(floor(span.0.into())) - 8.0;
        let columns = ceil(span.1.into()) - floor(span.0.into()) + 17;
        let x = |column: i32| start + f64::from(column);
        // Высоту уступа над столбцом игра хранит в f32.
        let height = |i: usize, column: i32| {
            let y = ledges::under_cat(&list[i], x(column))?;
            Some(f64::from(y as f32))
        };
        let mut climbed = vec![false; list.len()];
        let mut next = vec![None];
        while let Some(from) = next.pop() {
            let (first, last) = from.map_or((0, columns - 1), |i: usize| {
                let line = &list[i].line;
                let left = floor(line[0].x() - start) - 8;
                let right = ceil(line[line.len() - 1].x() - start) + 8;
                (left.clamp(0, columns - 1), right.clamp(0, columns - 1))
            });
            let mut room = vec![0; list.len()];
            for column in first..=last {
                let feet = from.map_or(Some(ground), |i| height(i, column));
                for to in 0..list.len() {
                    if climbed[to] {
                        continue;
                    }
                    let step = feet.zip(height(to, column)).filter(|&(feet, goal)| {
                        let (lower, upper) = (feet.max(goal), feet.min(goal));
                        goal >= feet - HOP && self.can_hop(x(column), lower, upper)
                    });
                    let Some((feet, goal)) = step else {
                        room[to] = 0;
                        continue;
                    };
                    room[to] += 1;
                    if goal >= feet || room[to] >= ROOM {
                        climbed[to] = true;
                        next.push(Some(to));
                    }
                }
            }
        }
        climbed
    }

    /// От макушки котика на верхнем уступе до его лап на нижнем пусто: прыгнуть ничто не мешает.
    fn can_hop(&self, x: f64, lower: f64, upper: f64) -> bool {
        let top = upper - CAT.y();
        let corner = Vec2::new(x - CAT.x() * 0.5, top);
        let size = Vec2::new(CAT.x(), (lower - 0.5 - top).max(1.0));
        !self.space().blocked_from(Walker::Hero, corner, size)
    }
}
