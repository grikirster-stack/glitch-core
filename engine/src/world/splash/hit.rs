//! Куда упала капля «Плюха»: вода, земля, крыша, постройка или кто-то живой.

use super::{GameWorld, Target};
use crate::{
    body::{cell_of, center},
    canvas::Rect,
    catalog::{Machine as Kind, Slope, Tile},
    cells::{VISIBLE, WATER_FULL},
    drops::Drop,
    math::{atan2, ceil, Vec2},
    terrain::{HEIGHT, WIDTH},
    world::{fair::Bot, folk::Walker, giant, kitten},
    worldgen::{Cell, PlantKind},
};
use alloc::vec::Vec;
use core::f64::consts::FRAC_PI_2;

/// Брызги задевают тень, если капля прошла в стольких точках от неё: тень узкая и бегает.
const SPLAT: f32 = 6.0;
/// Точку поверхности ищем шагами не длиннее этого, а потом делим пополам.
const STRIDE: f64 = 1.8;
const HALVES: usize = 5;
/// Мимо капля летит, а целей не касается.
const MISS: f64 = f64::INFINITY;

#[derive(Clone, Copy, Debug)]
pub(super) enum Surface {
    Cell(Cell),
    Roof,
    Target(Target),
}

/// Обо что капля ударилась.
#[derive(Clone, Copy, Debug)]
pub(super) struct Hit {
    /// На какой доле хода.
    pub share: f64,
    pub surface: Surface,
    /// Наклон поверхности, радианы.
    pub angle: f64,
}

/// Цель капли, как она стоит сейчас.
pub(super) struct Spot {
    at: Vec2,
    /// Куда смотрит: клякса на котике поворачивается вместе с ним.
    side: f64,
    body: Rect,
    /// Горожанин ночью дома, и кляксы на нём не видно.
    pub is_seen: bool,
}

impl Spot {
    fn new(at: Vec2, body: Rect) -> Self {
        Self {
            at,
            side: 1.0,
            body: body.moved(at),
            is_seen: true,
        }
    }

    /// Тело такого размера с серединой в этой точке.
    fn around(at: Vec2, wide: f32, tall: f32) -> Self {
        Self::new(at, Rect::new(-wide * 0.5, -tall * 0.5, wide, tall))
    }

    fn cat(walker: &Walker) -> Self {
        Self {
            side: walker.facing.into(),
            ..Self::around(walker.at, 14.0, 22.0)
        }
    }

    /// Точка мира, если клякса сдвинута так от середины цели, которая смотрит вправо.
    pub fn place(&self, shift: Vec2) -> Vec2 {
        self.at + Vec2::new(shift.x() * self.side, shift.y())
    }

    /// Сдвиг кляксы от капли, упавшей в эту точку. Её середина чуть внутри силуэта, чтобы край
    /// остался на месте удара.
    pub fn pin(&self, point: Vec2) -> Vec2 {
        let body = self.body;
        let inset = Vec2::new(1.0, (f64::from(body.h) * 0.25).min(2.0));
        let coat = point + Vec2::new(0.0, inset.y());
        let low = Vec2 {
            x: body.x,
            y: body.y,
        } + inset;
        let high = Vec2 {
            x: body.right(),
            y: body.bottom(),
        } - inset;
        let inside = Vec2 {
            x: coat.x.max(low.x).min(high.x),
            y: coat.y.max(low.y).min(high.y),
        };
        let shift = inside - self.at;
        Vec2::new(shift.x() * self.side, shift.y())
    }
}

/// Не ушла ли капля за край мира. Выше неба ей лететь можно.
pub(super) fn is_over_land(at: Vec2) -> bool {
    let (wide, tall) = ((WIDTH * 16) as f32, (HEIGHT * 16) as f32);
    (0.0..wide).contains(&at.x) && at.y < tall
}

/// На какой доле хода капля войдёт в прямоугольник. Он и сам мог в неё въехать: тогда сразу.
fn share_of(from: Vec2, to: Vec2, body: Rect) -> f64 {
    if body.w <= 0.0 || body.h <= 0.0 {
        return MISS;
    }
    let (mut low, mut high) = (0.0f64, 1.0f64);
    let motion = to - from;
    for (start, way, near, far) in [
        (from.x, motion.x, body.x, body.right()),
        (from.y, motion.y, body.y, body.bottom()),
    ] {
        let [start, way, near, far] = [start, way, near, far].map(f64::from);
        if way.abs() < 0.0001 {
            if start < near || start > far {
                return MISS;
            }
            continue;
        }
        let (a, b) = ((near - start) / way, (far - start) / way);
        low = low.max(a.min(b));
        high = high.min(a.max(b));
        if low > high {
            return MISS;
        }
    }
    low
}

/// Где отрезок `from` — `to` пересекает другой, как `Geometry2D.segment_intersects_segment`.
fn crossing(from: Vec2, to: Vec2, a: Vec2, b: Vec2) -> Option<Vec2> {
    const CLOSE: f32 = 0.00001;
    let way = to - from;
    let long = way.x * way.x + way.y * way.y;
    if long <= 0.0 {
        return None;
    }
    let (along, across) = (way.x / long, way.y / long);
    let turn = |Vec2 { x, y }: Vec2| (x * along + y * across, y * along - x * across);
    let ((ax, ay), (bx, by)) = (turn(a - from), turn(b - from));
    let beside = ay < -CLOSE && by < -CLOSE || ay > CLOSE && by > CLOSE;
    let parallel = (ay - by).abs() < (CLOSE * ay.abs()).max(CLOSE);
    if beside || parallel {
        return None;
    }
    let share = bx + (ax - bx) * by / (by - ay);
    (0.0..=1.0)
        .contains(&share)
        .then(|| from + way * share.into())
}

impl GameWorld {
    /// Стоит ли в этой точке вода.
    pub(super) fn is_flooded(&self, at: Vec2) -> bool {
        let (x, y) = cell_of(at);
        let level = self.cells.water_at(x, y);
        let is_water = level >= VISIBLE && Tile(self.cells.tile(x, y)) == Tile::WATER;
        let top =
            f64::from((y + 1) * 16) - f64::from(i32::from(level) * 16) / f64::from(WATER_FULL);
        is_water && at.y() >= top
    }

    fn is_ground(&self, at: Vec2) -> bool {
        let (x, y) = cell_of(at);
        let is_inside = super::super::inside(x.into(), y.into()).is_some();
        let space = self.space();
        let def = space.def(x, y);
        let left = at.x() - f64::from(x * 16);
        is_inside
            && match def.slope {
                Slope::Full => def.solid,
                slope => at.y() >= f64::from((y + 1) * 16) - slope.height(left),
            }
    }

    /// Кто сейчас под каплей: жители, Большой Мур, котёнок, ниндзя, дикие черви, коровки, вещи, мячики и
    /// тени.
    pub(super) fn targets_near(&self, at: Vec2) -> Vec<Target> {
        let window = Rect::new(-80.0, -62.0, 160.0, 210.0).moved(at);
        let cows = self.plants.iter().enumerate();
        let cows = cows.filter(|(_, plant)| plant.kind == PlantKind::Cow);
        let things = self.drops.list.iter();
        let things = things.chain(self.loot.iter().map(|loot| &loot.drop));
        let all = (0..self.villagers.len())
            .map(Target::Villager)
            .chain((0..self.citizens.len()).map(Target::Citizen))
            .chain(self.giant.iter().map(|_| Target::Giant))
            .chain(self.kitten.iter().map(|_| Target::Kitten))
            .chain(self.ninjas.iter().map(|ninja| Target::Ninja(ninja.number)))
            .chain(self.wilds.iter().map(|worm| Target::Wild(worm.number)))
            .chain(cows.map(|(i, _)| Target::Cow(i)))
            .chain(things.map(|thing| Target::Thing(thing.number())))
            .chain(self.balls.list.iter().map(|ball| Target::Ball(ball.number)))
            .chain(
                self.phantoms
                    .iter()
                    .map(|shade| Target::Shade(shade.number)),
            );
        let near = all.filter(|&target| {
            let spot = self.spot(target);
            spot.is_some_and(|spot| window.contains(spot.at.x, spot.at.y))
        });
        // Вывеска двора висит в стороне от своей копилки, и по клеткам пути каплю к ней не приведёт.
        let signs = Bot::ALL.into_iter().filter_map(|bot| {
            let sign = Target::Building(self.yard_cell(bot)?);
            let body = self.spot(sign)?.body;
            window.intersects(body).then_some(sign)
        });
        near.chain(signs).collect()
    }

    /// Цель на своём месте. `None` — её больше нет.
    pub(super) fn spot(&self, target: Target) -> Option<Spot> {
        Some(match target {
            Target::Building(cell) => {
                let kind = self.buildings[self.building_at(cell)?].kind;
                let at = center((cell.x, cell.y));
                let sign = self.sign_at(cell).filter(|_| kind == Kind::Pail);
                match (sign, kind) {
                    (Some(bot), _) => Spot::new(at, bot.sign()),
                    (None, Kind::SignalLamp) => Spot::around(at, 10.0, 16.0),
                    (None, _) => Spot::around(at, 15.0, 15.0),
                }
            }
            Target::Villager(i) => {
                let villager = self.villagers.get(i)?;
                Spot {
                    is_seen: !villager.is_gone,
                    ..Spot::cat(&villager.body)
                }
            }
            Target::Citizen(i) => {
                let citizen = self.citizens.get(i)?;
                Spot {
                    is_seen: citizen.outside,
                    ..Spot::cat(&citizen.body)
                }
            }
            Target::Giant => {
                let giant = self.giant.as_ref()?;
                let Vec2 { x: wide, y: tall } = giant::SIZE;
                Spot {
                    side: giant.facing.into(),
                    ..Spot::around(giant.body.position, wide, tall)
                }
            }
            Target::Kitten => {
                let kitten = self.kitten.as_ref()?;
                let Vec2 { x: wide, y: tall } = kitten::SIZE;
                Spot {
                    side: kitten.facing.into(),
                    ..Spot::around(kitten.body.position, wide, tall)
                }
            }
            Target::Ninja(number) => {
                let mut squad = self.ninjas.iter().filter(|ninja| ninja.is_spelled());
                let ninja = squad.find(|ninja| ninja.number == number)?;
                Spot {
                    side: ninja.facing.into(),
                    ..Spot::around(ninja.position, 12.0, 22.0)
                }
            }
            Target::Wild(number) => {
                let worm = self.wilds.iter().find(|worm| worm.number == number)?;
                Spot::around(worm.position, 16.0, 16.0)
            }
            Target::Cow(i) => {
                let cow = self.plants.get(i).filter(|cow| cow.alive)?;
                Spot::new(cow.root, Rect::new(-17.0, -20.0, 34.0, 20.0))
            }
            Target::Thing(number) => {
                let sacks = self.loot.iter().map(|loot| &loot.drop);
                let mut things = self.drops.list.iter().chain(sacks);
                // Влившаяся в соседнюю кучку ещё шаг числится в списке пустой.
                let is_it = |thing: &&Drop| thing.number() == number && !thing.stack.is_empty();
                Spot::around(things.find(is_it)?.position, 12.0, 12.0)
            }
            Target::Ball(number) => Spot::around(self.balls.find(number)?.position, 10.0, 10.0),
            Target::Shade(number) => {
                let mut pack = self.phantoms.iter();
                let shade = pack.find(|shade| shade.number == number && shade.alive)?;
                let Vec2 { x: wide, y: tall } = shade.size();
                Spot::around(shade.position, wide, tall)
            }
        })
    }

    /// Во что капля ударится на этом ходу.
    pub(super) fn trace(&self, from: Vec2, to: Vec2, near: &[Target]) -> Option<Hit> {
        let mut hit = self.ground_hit(from, to);
        let is_sooner =
            |hit: &Option<Hit>, share: f64| share < hit.as_ref().map_or(MISS, |hit| hit.share);
        if to.y > from.y {
            for (share, angle) in self.roof_hits(from, to) {
                if is_sooner(&hit, share) {
                    let surface = Surface::Roof;
                    hit = Some(Hit {
                        share,
                        surface,
                        angle,
                    });
                }
            }
        }
        let low = Vec2 {
            x: from.x.min(to.x),
            y: from.y.min(to.y),
        };
        let high = Vec2 {
            x: from.x.max(to.x),
            y: from.y.max(to.y),
        };
        let start = low - Vec2::new(1.0, 1.0);
        let (left, top) = cell_of(start);
        let (right, bottom) = cell_of(start + ((high - low) + Vec2::new(2.0, 2.0)));
        let around = (top..=bottom).flat_map(|y| (left..=right).map(move |x| Cell { x, y }));
        let built = around.filter(|&cell| self.building_at(cell).is_some());
        let built = built.map(Target::Building);
        for target in built.chain(near.iter().copied()) {
            let share = self.target_share(target, from, to);
            if is_sooner(&hit, share) {
                let surface = Surface::Target(target);
                hit = Some(Hit {
                    share,
                    surface,
                    angle: 0.0,
                });
            }
        }
        hit
    }

    fn target_share(&self, target: Target, from: Vec2, to: Vec2) -> f64 {
        let Some(Spot { at, body, .. }) = self.spot(target).filter(|spot| spot.is_seen) else {
            return MISS;
        };
        match target {
            // Морда у коровки выше спины. Над пустым местом за рожками капля не виснет.
            Target::Cow(_) => {
                let back = Rect::new(-13.0, -12.0, 23.0, 12.0).moved(at);
                let head = Rect::new(7.0, -20.0, 11.0, 12.0).moved(at);
                share_of(from, to, back).min(share_of(from, to, head))
            }
            Target::Shade(_) => {
                let wide = Rect {
                    x: body.x - SPLAT,
                    w: body.w + SPLAT * 2.0,
                    ..body
                };
                share_of(from, to, wide)
            }
            _ => share_of(from, to, body),
        }
    }

    /// Земля и вода. У горки поверхность — её скат, а не пустая половина клетки.
    fn ground_hit(&self, from: Vec2, to: Vec2) -> Option<Hit> {
        let motion = to - from;
        let steps = ceil(motion.length() / STRIDE).max(1);
        let stops = |at: Vec2| self.is_ground(at) || self.is_flooded(at);
        for i in 0..=steps {
            let mut share = f64::from(i) / f64::from(steps);
            let at = from.lerp(to, share);
            if !stops(at) {
                continue;
            }
            let mut low = (f64::from(i - 1) / f64::from(steps)).max(0.0);
            for _ in 0..HALVES {
                let middle = (low + share) * 0.5;
                if stops(from.lerp(to, middle)) {
                    share = middle;
                } else {
                    low = middle;
                }
            }
            let (x, y) = cell_of(from.lerp(to, share));
            let angle = match self.space().def(x, y).slope {
                Slope::Full => {
                    let is_wall = motion.x != 0.0 && cell_of(from.lerp(to, low)).0 != x;
                    if is_wall && !self.is_flooded(at) {
                        FRAC_PI_2
                    } else {
                        0.0
                    }
                }
                slope => atan2(slope.height(0.0) - slope.height(16.0), 16.0),
            };
            let surface = Surface::Cell(Cell { x, y });
            return Some(Hit {
                share,
                surface,
                angle,
            });
        }
        None
    }

    /// Крыши и карнизы, которые капля пересекла: доля хода и наклон.
    fn roof_hits(&self, from: Vec2, to: Vec2) -> impl Iterator<Item = (f64, f64)> + '_ {
        let (left, right) = (from.x.min(to.x), from.x.max(to.x));
        let houses = self.ledges.iter();
        let houses = houses.filter(move |house| house.span.1 >= left && house.span.0 <= right);
        let edges =
            houses.flat_map(|house| house.list.iter().flat_map(|ledge| ledge.line.windows(2)));
        edges.filter_map(move |edge| {
            let at = crossing(from, to, edge[0], edge[1])?;
            let share = (from.y() - at.y()) / (from.y() - to.y());
            Some((share, (edge[1] - edge[0]).angle()))
        })
    }
}
