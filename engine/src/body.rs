//! Тело среди клеток: стены, пол и снежные горки
//! (move_body, move_hero и трассировка из scripts/autoload/world.gd).

use crate::catalog::{Catalog, Slope, Tile, TileDef};
use crate::math::{floor, Vec2};
use crate::terrain::{HEIGHT, WIDTH};

pub const TILE: f64 = 16.;
const W: i32 = WIDTH as i32;
const H: i32 = HEIGHT as i32;
/// Зазор между телом и стеной, в которую оно упёрлось.
const GAP: f64 = 0.01;
/// На столько герой сам шагает вверх, стоя на земле. Полублок — да, клетка — нет.
pub const SLOPE_STEP: f64 = 8.;
/// Прочнее стольких секунд — жидкости и коренная порода, их не копают.
pub const UNBREAKABLE: f64 = 100.;
/// Делений пополам при поиске точки касания с горкой.
const BISECT: usize = 10;

/// Кого останавливают клетки.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Walker {
    /// Вещи, мячи и котики. Горка для них — целая клетка.
    Thing,
    /// Тень. Шлюз для неё стена, даже открытый.
    Phantom,
    /// Герой ходит по поверхности горок.
    Hero,
    /// Котик-ящерица плывёт сквозь песок и песчаник, а прочее для неё — как для героя.
    Lizard,
}

/// Чем кончился ход.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Moved {
    pub position: Vec2,
    pub hit_x: bool,
    pub hit_y: bool,
    pub on_ground: bool,
}

/// Клетки мира и их свойства.
#[derive(Clone, Copy)]
pub struct Space<'a> {
    pub catalog: &'a Catalog,
    /// Идентификаторы IDs.T, индекс y * WIDTH + x.
    pub tiles: &'a [u8],
}

fn cell(p: f64) -> i32 {
    floor(p / TILE)
}

/// Клетка, в которой точка мира.
pub fn cell_of(p: Vec2) -> (i32, i32) {
    (cell(p.x()), cell(p.y()))
}

/// Перекрываются ли прямоугольники: у каждого левый верхний угол и размер. Касание не в счёт.
pub(crate) fn overlap((a, wide): (Vec2, Vec2), (b, side): (Vec2, Vec2)) -> bool {
    a.x < b.x + side.x && b.x < a.x + wide.x && a.y < b.y + side.y && b.y < a.y + wide.y
}

/// Сквозь что плывёт ящерица (`World.SAND_TILES`).
pub(crate) fn is_sand(tile: Tile) -> bool {
    matches!(tile, Tile::SAND | Tile::SANDSTONE)
}

/// Середина клетки в мире.
pub fn center((x, y): (i32, i32)) -> Vec2 {
    let middle = |cell| f64::from(cell) * TILE + TILE * 0.5;
    Vec2::new(middle(x), middle(y))
}

/// Ряды или столбцы, которые задевает отрезок от from длиной size. Касание не в счёт.
fn covered(from: f32, size: f32) -> core::ops::RangeInclusive<i32> {
    let from = f64::from(from);
    cell(from)..=cell(from + f64::from(size) - GAP)
}

impl Space<'_> {
    /// За боковыми и нижним краями карты — коренная порода, выше неба пусто.
    pub fn tile(&self, x: i32, y: i32) -> Tile {
        if !(0..W).contains(&x) || y >= H {
            Tile::BEDROCK
        } else if y < 0 {
            Tile::AIR
        } else {
            Tile(self.tiles[(y * W + x) as usize])
        }
    }

    pub fn tile_at(&self, p: Vec2) -> Tile {
        self.tile(cell(p.x()), cell(p.y()))
    }

    pub fn def(&self, x: i32, y: i32) -> &TileDef {
        self.catalog.tile(self.tile(x, y))
    }

    pub fn def_at(&self, p: Vec2) -> &TileDef {
        self.catalog.tile(self.tile_at(p))
    }

    /// Клетка на dy рядов ниже точки p.
    pub fn def_at_below(&self, p: Vec2, dy: i32) -> &TileDef {
        self.def(cell(p.x()), cell(p.y()) + dy)
    }

    /// Клетка со сдвигом от той, в которой точка p.
    pub fn neighbor(&self, p: Vec2, dx: i32, dy: i32) -> Tile {
        self.tile(cell(p.x()) + dx, cell(p.y()) + dy)
    }

    /// Упирается ли во что-нибудь тело размера size с серединой в center.
    pub fn blocked(&self, who: Walker, center: Vec2, size: Vec2) -> bool {
        let corner = center.offset(-0.5 * size.x(), -0.5 * size.y());
        self.blocked_from(who, corner, size)
    }

    /// То же по левому верхнему углу тела.
    pub fn blocked_from(&self, who: Walker, corner: Vec2, size: Vec2) -> bool {
        let end = corner.offset(size.x(), size.y());
        covered(corner.y, size.y).any(|y| {
            covered(corner.x, size.x).any(|x| {
                let tile = self.tile(x, y);
                let def = self.catalog.tile(tile);
                let climbs = matches!(who, Walker::Hero | Walker::Lizard);
                if !climbs || def.slope == Slope::Full {
                    let airlock = matches!(tile, Tile::AIRLOCK | Tile::AIRLOCK_OPEN);
                    let is_open = who == Walker::Lizard && is_sand(tile);
                    return def.solid && !is_open || who == Walker::Phantom && airlock;
                }
                // Горка держит героя самой высокой точкой под его телом.
                let left = f64::from(x) * TILE;
                let from = corner.x().max(left) - left;
                let to = end.x().min(left + TILE) - left;
                let top = def.slope.height(from).max(def.slope.height(to));
                end.y() > f64::from(y + 1) * TILE - top + GAP
            })
        })
    }

    /// Задевает ли тело с серединой в center хоть одну клетку песка или песчаника.
    pub fn in_sand(&self, center: Vec2, size: Vec2) -> bool {
        let corner = center.offset(-0.5 * size.x(), -0.5 * size.y());
        covered(corner.y, size.y)
            .any(|y| covered(corner.x, size.x).any(|x| is_sand(self.tile(x, y))))
    }

    /// Двигает тело по осям раздельно, сначала вбок, потом по высоте.
    pub fn move_body(&self, who: Walker, from: Vec2, motion: Vec2, size: Vec2) -> Moved {
        let half = Vec2::new(size.x() * 0.5, size.y() * 0.5);
        let mut moved = Moved {
            position: from,
            ..Moved::default()
        };
        let p = &mut moved.position;
        if motion.x != 0. {
            p.x += motion.x;
            if self.blocked(who, *p, size) {
                moved.hit_x = true;
                p.x = if motion.x > 0. {
                    f64::from(cell(p.x() + half.x())) * TILE - half.x() - GAP
                } else {
                    f64::from(cell(p.x() - half.x()) + 1) * TILE + half.x() + GAP
                } as f32;
            }
        }
        if motion.y != 0. {
            p.y += motion.y;
            if self.blocked(who, *p, size) {
                moved.hit_y = true;
                moved.on_ground = motion.y > 0.;
                p.y = if motion.y > 0. {
                    f64::from(cell(p.y() + half.y())) * TILE - half.y() - GAP
                } else {
                    f64::from(cell(p.y() - half.y()) + 1) * TILE + half.y() + GAP
                } as f32;
            }
        }
        moved
    }

    /// Резина вплотную к телу: (0, 1) — под ним, (0, −1) — над ним, (±1, 0) — сбоку.
    pub fn rubber_beside(&self, center: Vec2, size: Vec2, (dx, dy): (i32, i32)) -> bool {
        let half = size * 0.5;
        [-0.8, 0., 0.8].iter().any(|k| {
            let p = if dy != 0 {
                center.offset(half.x() * k, f64::from(dy) * (half.y() + 2.))
            } else {
                center.offset(f64::from(dx) * (half.x() + 2.), half.y() * k)
            };
            self.def_at(p).rubber
        })
    }

    /// Есть ли горка рядом с телом и его ходом, с запасом в клетку.
    fn slopes_near(&self, from: Vec2, motion: Vec2, size: Vec2) -> bool {
        let reach = |from: f32, motion: f32, size: f32| {
            let [from, motion] = [from, motion].map(f64::from);
            let half = (f64::from(size) * 0.5) as f32;
            let low = from.min(from + motion) as f32 - half;
            let high = from.max(from + motion) as f32 + half;
            cell(low.into()) - 1..=cell(high.into()) + 1
        };
        reach(from.y, motion.y, size.y)
            .any(|y| reach(from.x, motion.x, size.x).any(|x| self.def(x, y).slope != Slope::Full))
    }

    /// Ход героя. Стоя на земле (grounded), он сам шагает на горку и полублок
    /// и прилипает к спуску, а не слетает с него.
    pub fn move_hero(&self, from: Vec2, motion: Vec2, size: Vec2, grounded: bool) -> Moved {
        if !self.slopes_near(from, motion, size) {
            return self.move_body(Walker::Hero, from, motion, size);
        }
        let blocked = |p: Vec2| self.blocked(Walker::Hero, p, size);
        let mut moved = Moved::default();
        let mut stepped = false;
        let mut p = from;
        // Горку поставили прямо в героя — выталкиваем его вверх.
        if blocked(p) {
            let mut above = (1..=16).map(|k| p.offset(0., -f64::from(k)));
            p = above.find(|&up| !blocked(up)).unwrap_or(p);
        }
        if motion.x != 0. {
            let next = p.offset(motion.x(), 0.);
            let step = SLOPE_STEP.max(motion.x().abs() + 1.);
            if !blocked(next) {
                p = next;
            } else if grounded && !blocked(next.offset(0., -step)) && !blocked(p.offset(0., -step))
            {
                let (_, up) = bisect(step, |up| !blocked(next.offset(0., -up)));
                p = next.offset(0., -up);
                stepped = true;
            } else {
                moved.hit_x = true;
                // Встаём ровно туда, где проверили: сумма, посчитанная заново, заходила в стенку.
                let (free, _) = bisect(1., |k| blocked(p.offset(motion.x() * k, 0.)));
                p = p.offset(motion.x() * free, 0.);
            }
        }
        if motion.y != 0. {
            let next = p.offset(0., motion.y());
            if !blocked(next) {
                p = next;
            } else {
                moved.hit_y = true;
                moved.on_ground = motion.y > 0.;
                let (free, _) = bisect(1., |k| blocked(p.offset(0., motion.y() * k)));
                p = p.offset(0., motion.y() * free);
            }
        }
        if grounded && !moved.on_ground && !stepped && motion.y >= 0. {
            let snap = SLOPE_STEP.max(motion.x().abs() + 2.);
            if blocked(p.offset(0., snap)) {
                let (free, _) = bisect(snap, |down| blocked(p.offset(0., down)));
                p = p.offset(0., free);
                moved.hit_y = true;
                moved.on_ground = true;
            }
        }
        moved.position = p;
        moved
    }
}

/// Что останавливает луч.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Ray {
    /// Видимость: только твёрдые клетки.
    Sight,
    /// Копка: ещё и всё проходимое, что ломается, например ствол или листва.
    Dig,
}

impl Space<'_> {
    /// Первая преграда на отрезке между точками мира, считая конечную клетку.
    /// Начальная не проверяется. Щель между двумя клетками наискосок закрыта, кроме
    /// самой цели за углом. occupied — клетки построек, если они тоже мешают лучу.
    pub fn first_on_ray(
        &self,
        ray: Ray,
        from: Vec2,
        to: Vec2,
        occupied: impl Fn(i32, i32) -> bool,
    ) -> Option<(i32, i32)> {
        let hit = |x: i32, y: i32| {
            // Левее карты луч игры ни обо что не стукается.
            if x < 0 {
                return false;
            }
            let tile = self.tile(x, y);
            let def = self.catalog.tile(tile);
            let breaks = tile != Tile::AIR && !tile.is_liquid() && def.hard <= UNBREAKABLE;
            def.solid || occupied(x, y) || ray == Ray::Dig && breaks
        };
        let mut x = Axis::new(from.x, to.x);
        let mut y = Axis::new(from.y, to.y);
        while x.left > 0 || y.left > 0 {
            let corner = x.left > 0 && y.left > 0 && nearly(x.next, y.next);
            if corner && x.left + y.left > 2 {
                let side = (x.cell + x.sign, y.cell);
                if hit(side.0, side.1) && hit(x.cell, y.cell + y.sign) {
                    return Some(side);
                }
            }
            // Ось выбирается один раз, до сдвига, иначе клетка между шагами пропадёт.
            let go_x = corner || y.left == 0 || x.left > 0 && x.next < y.next;
            if go_x {
                x.step();
            }
            if corner || !go_x {
                y.step();
            }
            if hit(x.cell, y.cell) {
                return Some((x.cell, y.cell));
            }
        }
        None
    }

    /// Ближайшее место, где тело не в блоках, не в постройке и не в воде с лавой.
    /// Лучше, если под лапами пол. None — свободного нет за radius клеток.
    pub fn free_spot(
        &self,
        near: Vec2,
        size: Vec2,
        radius: i32,
        occupied: impl Fn(i32, i32) -> bool,
    ) -> Option<Vec2> {
        let (cx, cy) = (cell(near.x()), cell(near.y()));
        let wall = |x: i32, y: i32| {
            let def = self.def(x, y);
            def.solid && def.slope == Slope::Full
        };
        let stand = |x: i32, y: i32| {
            let inside = (0..W).contains(&x) && (0..H).contains(&y);
            let taken = wall(x, y) || occupied(x, y) || self.tile(x, y).is_liquid();
            let feet = f64::from((y + 1) * TILE as i32);
            let spot = Vec2::new(f64::from(x) * TILE + 8., feet - size.y() * 0.5 - 1.);
            (inside && !taken && !self.blocked(Walker::Hero, spot, size)).then_some(spot)
        };
        let far = |spot: Vec2| {
            let (dx, dy) = (spot.x - near.x, spot.y - near.y);
            dx * dx + dy * dy
        };
        let mut in_air = None;
        for r in 0..=radius {
            let mut best: Option<Vec2> = None;
            for dy in -r..=r {
                let step = if dy.abs() == r { 1 } else { 2 * r };
                for dx in (-r..=r).step_by(step as usize) {
                    let Some(spot) = stand(cx + dx, cy + dy) else {
                        continue;
                    };
                    if !wall(cx + dx, cy + dy + 1) {
                        in_air = in_air.or(Some(spot));
                    } else if best.is_none_or(|b| far(spot) < far(b)) {
                        best = Some(spot);
                    }
                }
            }
            if best.is_some() {
                return best;
            }
        }
        in_air
    }
}

/// Ход луча по одной оси: в какой клетке он сейчас и на какой доле пути до границы.
struct Axis {
    cell: i32,
    sign: i32,
    left: i32,
    next: f64,
    gap: f64,
}

impl Axis {
    fn new(from: f32, to: f32) -> Self {
        let start = cell(from.into());
        let left = (cell(to.into()) - start).abs();
        // Направление луча Godot хранит в f32 и делит на размер клетки там же.
        let way = f64::from((to - from) / TILE as f32);
        let sign = if way > 0. { 1 } else { -1 };
        let border = f64::from(start + i32::from(sign > 0));
        let (mut next, mut gap) = (f64::INFINITY, f64::INFINITY);
        if left > 0 {
            next = (border - f64::from(from) / TILE) / way;
            gap = (1. / way).abs();
        }
        Self {
            cell: start,
            sign,
            left,
            next,
            gap,
        }
    }

    fn step(&mut self) {
        self.cell += self.sign;
        self.next += self.gap;
        self.left -= 1;
    }
}

/// is_equal_approx из Godot.
pub(crate) fn nearly(a: f64, b: f64) -> bool {
    const EPSILON: f64 = 0.00001;
    a == b || (a - b).abs() < (EPSILON * a.abs()).max(EPSILON)
}

/// Делит отрезок 0..high пополам и возвращает границы, между которыми меняется ответ.
fn bisect(high: f64, beyond: impl Fn(f64) -> bool) -> (f64, f64) {
    let (mut low, mut high) = (0., high);
    for _ in 0..BISECT {
        let middle = (low + high) * 0.5;
        if beyond(middle) {
            high = middle;
        } else {
            low = middle;
        }
    }
    (low, high)
}
