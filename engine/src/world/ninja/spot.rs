//! Глаза и дым ниндзя: видно ли героя, куда встать и куда шагнуть.

use super::{sign, GameWorld, Ninja, Omen, GLANCE, HAND, SIGHT_PAUSE, STEP};
use crate::{
    body::{cell_of, Walker},
    catalog::balance::{NINJA_BLIND, NINJA_KEEP_MAX, NINJA_KEEP_MIN, NINJA_SMOKE_CD, NINJA_SPEED},
    hero::{ledges, SIZE},
    math::{floor, Vec2},
    terrain::{HEIGHT, WIDTH},
};

/// Дальше стольких пикселей ниндзя звёздочку не бросает.
const SIGHT: f64 = 300.0;
/// Высота звёздочки, нацеленной в голову: столько пикселей от макушки.
const HEAD: f64 = 3.0;
/// Где встать, чтобы видеть героя, клеток от него: сначала на обычном расстоянии, потом дальше.
const BANDS: [(i32, i32); 2] = [(7, 10), (11, 17)];
/// Столько клеток камня от земли ниндзя не перепрыгнет: за такой стеной двор. Ищет он её не
/// дальше `YARD_LOOK` клеток от героя.
const WALL: i32 = 4;
const YARD_LOOK: i32 = 26;
/// Потолок ниже стольких клеток над землёй — это комната или пещера, а не улица.
const ROOF: i32 = 6;
/// Ближе стольких пикселей к другому ниндзя не встаёт.
const ELBOW: f64 = 28.0;
/// На сколько клеток ниже героя ищет землю.
const DOWN: i32 = 24;
/// Земля или уступ не дальше стольких пикселей от ступней героя — на его высоте.
const LEVEL: f64 = 56.0;

/// Весь отряд, кроме того, чей сейчас ход.
pub(super) type Others<'a> = [&'a [Ninja]; 2];

impl Ninja {
    /// Смотрит, видно ли героя. `true` — давно не видно, а сам ниндзя никуда не продвинулся: пора
    /// шагнуть туда, откуда видно.
    pub(super) fn look(&mut self, world: &GameWorld, hero: Vec2) -> bool {
        self.glance -= STEP;
        if self.glance > 0.0 {
            return false;
        }
        self.glance = GLANCE;
        self.seen = world.star_aim(self.position, hero).is_some();
        self.perch &= self.seen;
        let x = self.position.x();
        if self.seen && self.on_ground {
            self.blind = 0.0;
        } else if (x - self.last_x).abs() < NINJA_SPEED * GLANCE * 0.5 {
            self.blind += GLANCE;
        }
        self.last_x = x;
        self.blind >= NINJA_BLIND && self.smoke <= 0.0
    }

    /// Дымовой шаг туда, откуда видно героя. `false` — такого места нет: он в укрытии.
    pub(super) fn step_into_sight(
        &mut self,
        world: &mut GameWorld,
        hero: Vec2,
        others: Others,
    ) -> bool {
        self.blind = 0.0;
        let Some(spot) = self.find_sight(world, hero, others) else {
            return false;
        };
        self.smoke = NINJA_SMOKE_CD;
        self.smoke_to(world, spot);
        self.throw = self.throw.max(SIGHT_PAUSE);
        (self.seen, self.perch) = (true, true);
        true
    }

    /// Место, откуда видно героя: на улице, на суше, со своей стороны, а нет там — с другой.
    fn find_sight(&mut self, world: &GameWorld, hero: Vec2, others: Others) -> Option<Vec2> {
        if !world.is_outside(hero) {
            return None;
        }
        let (column, _) = cell_of(hero);
        let own = if self.position.x >= hero.x { 1 } else { -1 };
        let sides = [own, -own].map(|side| (side, world.has_yard_wall(column, side)));
        for (from, to) in BANDS {
            let count = to - from + 1;
            for (side, _) in sides.into_iter().filter(|(_, walled)| !walled) {
                let first = self.rng.int(0, count - 1);
                for k in 0..count {
                    let x = column + side * (from + (first + k) % count);
                    if !(2..=WIDTH as i32 - 3).contains(&x) {
                        continue;
                    }
                    let middle = (f64::from(x) + 0.5) * 16.0;
                    let spot = world.stand_at(middle, hero.y(), self.roofs, true);
                    let free = |spot: &Vec2| {
                        let mut squad = others.into_iter().flatten().filter(|n| n.is_spelled());
                        squad.all(|other| other.position.distance_to(*spot) >= ELBOW)
                    };
                    let good = |spot: &Vec2| {
                        world.is_street(*spot, self.roofs)
                            && free(spot)
                            && !world.is_at_rocket(*spot)
                            && world.star_aim(*spot, hero).is_some()
                    };
                    if let Some(spot) = spot.filter(good) {
                        return Some(spot);
                    }
                }
            }
        }
        None
    }

    /// Дымовой шаг прочь от героя или тени, что подошли вплотную.
    pub(super) fn smoke_away(&mut self, world: &mut GameWorld, from: Vec2) {
        self.smoke = NINJA_SMOKE_CD;
        let mut side = -sign(from.x() - self.position.x());
        if side == 0.0 {
            side = 1.0;
        }
        let open = world.is_outside(from);
        let (near, far) = ((NINJA_KEEP_MIN + 20.0) as f32, NINJA_KEEP_MAX as f32);
        for _ in 0..2 {
            let x = from.x() + side * self.rng.between(near, far);
            if let Some(spot) = world.stand_at(x, from.y(), self.roofs, open) {
                return self.smoke_to(world, spot);
            }
            side = -side;
        }
    }

    fn smoke_to(&mut self, world: &mut GameWorld, to: Vec2) {
        let from = core::mem::replace(&mut self.position, to);
        self.perch = false;
        self.velocity = Vec2::default();
        world.omens.push(Omen::Smoke { from, to });
    }
}

impl GameWorld {
    /// Точка снаружи, а не в шахте и не в пещере: не глубже двух клеток под природной землёй.
    pub(super) fn is_outside(&self, at: Vec2) -> bool {
        let column = usize::try_from(floor(at.x() / 16.0)).ok();
        let ground = column.and_then(|column| self.land.surface.get(column));
        ground.is_some_and(|&ground| at.y() <= f64::from((i32::from(ground) + 2) * 16))
    }

    /// Куда ниндзя из точки `from` бросит звёздочку: в середину героя, чей ход, а закрыта она — в
    /// голову. Смотрим от героя к лапке, путём самой звёздочки.
    pub(super) fn star_aim(&self, from: Vec2, hero: Vec2) -> Option<Vec2> {
        if from.distance_to(hero) >= SIGHT {
            return None;
        }
        let (forward, up) = HAND;
        let hand = from.offset(if hero.x >= from.x { forward } else { -forward }, up);
        let size = self.hero.size();
        let corner = hero.offset(-size.x() * 0.5, -size.y() * 0.5);
        let middle = corner.offset(size.x() * 0.5, size.y() * 0.5);
        let head = Vec2::new(middle.x(), corner.y() + HEAD);
        let mut aims = [middle, head].into_iter();
        aims.find(|&aim| self.is_clear(aim, hand))
    }

    /// Куда встать в столбце `x` возле высоты `y` — середины тела героя. Обычно на землю, а кто
    /// знает уступы (`roofs`), встаёт и на уступ, когда герой высоко. `open` — герой снаружи, и
    /// встать надо снаружи: на вершину холма, а не в пещеру под ней.
    pub(super) fn stand_at(&self, x: f64, y: f64, roofs: bool, open: bool) -> Option<Vec2> {
        let half = SIZE.y() * 0.5;
        let feet = y + half;
        let ground = self.ground_at(x, y, open);
        let is_level = |at: Vec2| (at.y() + half - feet).abs() <= LEVEL;
        if !roofs || ground.is_some_and(is_level) {
            return ground;
        }
        let ledge = ledges::nearest(&self.ledges, (x, SIZE.x()), feet, LEVEL);
        let ledge = ledge.map(|ledge| Vec2::new(x, ledge - half - 0.01));
        let ledge = ledge.filter(|&at| !self.space().blocked(Walker::Thing, at, SIZE));
        ledge.or(ground)
    }

    /// Первая твёрдая клетка столбца, над которой есть место.
    fn ground_at(&self, x: f64, y: f64, open: bool) -> Option<Vec2> {
        let column = floor(x / 16.0).clamp(1, WIDTH as i32 - 2);
        let row = floor(y / 16.0);
        let space = self.space();
        let solid = |y: i32| space.def(column, y).solid;
        let mut top = row - 5;
        if open {
            // С верха столбца: от природной земли, а стоит на ней постройка — от её верха.
            top = top.min(self.land.surface[column as usize].into());
            let built = (0..DOWN).take_while(|up| solid(top - up)).count();
            top -= built as i32;
        }
        let rows = top.max(2)..=(row + DOWN).min(HEIGHT as i32 - 2);
        let mut floors = rows.filter(|&y| solid(y) && !solid(y - 1) && !solid(y - 2));
        let floor = f64::from(floors.next()? * 16);
        Some(Vec2::new(
            f64::from(column * 16) + 8.0,
            floor - SIZE.y() * 0.5 - 0.5,
        ))
    }

    /// Стоит ли с этой стороны героя стена двора: через неё ниндзя не перепрыгнет.
    fn has_yard_wall(&self, column: i32, side: i32) -> bool {
        let space = self.space();
        let columns = (1..=YARD_LOOK).map(|d| column + side * d);
        let mut columns = columns.take_while(|x| (0..WIDTH as i32).contains(x));
        columns.any(|x| {
            let ground = i32::from(self.land.surface[x as usize]);
            (1..=WALL).all(|up| space.def(x, ground - up).solid)
        })
    }

    /// На улице ли середина тела: не под низким потолком, не в воде и не на высокой постройке. На
    /// уступы домов клан Крыш забирается и так.
    fn is_street(&self, at: Vec2, roofs: bool) -> bool {
        let (x, y) = cell_of(at);
        let space = self.space();
        let ground = i32::from(self.land.surface[x as usize]);
        let high = !roofs && y < ground - WALL;
        !space.tile(x, y).is_liquid() && !high && (2..ROOF).all(|up| !space.def(x, y - up).solid)
    }
}
