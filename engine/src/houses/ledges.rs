//! Уступы дома — подоконники, карнизы, навесы, скаты, труба, — на которых стоит котик,
//! и приставная лестница там, где без неё на крышу не залезть (ADR-026).

use super::{cornice, look::Look, overhang, roof_line, DOOR};
use crate::{
    art::SIZE,
    canvas::Rect,
    math::{floor, round, sin, Vec2},
    state::State,
    worldgen::{
        house::{Block, House, Kind, Roof},
        Cell, Den, World,
    },
};
use alloc::{vec, vec::Vec};
use core::f64::consts::{FRAC_PI_2, PI};

/// Уступ — ломаная слева направо, считая от левого нижнего угла дома.
#[derive(Clone, Debug, PartialEq, State)]
pub struct Ledge {
    pub line: Vec<Vec2>,
    /// Под снегом едут санки и лыжи.
    pub snowy: bool,
}

impl Ledge {
    /// Ровная полка, а не скат.
    pub(crate) fn is_flat(&self) -> bool {
        let start = self.line[0].y();
        let mut line = self.line.iter();
        line.all(|point| (point.y() - start).abs() <= 0.01)
    }
}

/// Уступы одного дома, поставленного в мир.
#[derive(State)]
pub struct Ledges {
    pub list: Vec<Ledge>,
    /// Левый край самого левого уступа и правый край самого правого.
    pub span: (f32, f32),
}

impl Ledges {
    /// Уступы всех домов по порядку. У норы он один — крышка колодца на улице. За домами идёт когтеточка
    /// верхолаза, если это его звезда.
    pub fn of(land: &World) -> Vec<Self> {
        let corner = |cell: Cell| Vec2 {
            x: (cell.x * SIZE) as f32,
            y: (cell.y * SIZE) as f32,
        };
        let lid = land.village.as_ref().map(|village| {
            let left = corner(village.lid());
            let line = vec![left, left.offset(f64::from(2 * SIZE), 0.)];
            Ledge { line, snowy: false }
        });
        let placed = land.houses.iter().map(|lot| {
            if lot.house.kind == Kind::Scout {
                return lid.clone().into_iter().collect();
            }
            let at = corner(lot.cell);
            let mut list = ledges(&lot.house, &Look::new(&lot.house, land.biome));
            for point in list.iter_mut().flat_map(|ledge| &mut ledge.line) {
                *point = *point + at;
            }
            list
        });
        let post = land.den.iter().map(Den::shelves);
        let post = post.filter(|shelves| !shelves.is_empty());
        placed.chain(post).map(Self::new).collect()
    }

    fn new(list: Vec<Ledge>) -> Self {
        let left = list.iter().map(|ledge| ledge.line[0].x);
        let right = list.iter().map(|ledge| ledge.line[ledge.line.len() - 1].x);
        Self {
            span: (
                left.fold(f32::INFINITY, f32::min),
                right.fold(f32::NEG_INFINITY, f32::max),
            ),
            list,
        }
    }
}

/// Верх стены: по верхней кромке карниза.
pub(crate) const RISE: f64 = 3.;

/// Стоит на земле, заходит на стену. Ступеньки — такие же уступы.
pub(super) struct Ladder {
    pub left: f64,
    pub top: f64,
    pub rungs: Vec<f64>,
}

impl Ladder {
    pub const WIDTH: f64 = 14.;

    fn ledges(&self) -> impl Iterator<Item = Vec<Vec2>> + '_ {
        let right = self.left + Self::WIDTH;
        self.rungs.iter().map(move |&y| flat(y, self.left, right))
    }
}

fn flat(y: f64, left: f64, right: f64) -> Vec<Vec2> {
    vec![Vec2::new(left, y), Vec2::new(right, y)]
}

pub(super) fn ledges(house: &House, look: &Look) -> Vec<Ledge> {
    let mut list = Vec::new();
    let mut add = |line: Vec<Vec2>, snowy: bool| list.push(Ledge { line, snowy });
    let thick = look.thickness();
    for block in house.blocks.iter().filter(|b| b.roof != Roof::None) {
        let wall = block.area();
        let (left, right) = match block.roof {
            Roof::Ledge => (cornice(house), cornice(house)),
            Roof::Flat => {
                let (left, right) = overhang(house, block);
                (left * 0.5, right * 0.5)
            }
            _ => (2., 2.),
        };
        let [x, y, end] = [wall.x, wall.y, wall.right()].map(f64::from);
        add(flat(y - RISE, x - left, end + right), false);
        let slope = roof_line(house, block);
        if !slope.is_empty() {
            let edge = slope.iter().map(|p| p.offset(0., -thick * 0.4));
            add(edge.collect(), look.is_snowy());
        } else if matches!(block.roof, Roof::Dome | Roof::Observatory) {
            add(dome_line(block), false);
        }
    }
    for window in house.windows.iter().filter(|w| !w.round) {
        // В городе подоконник держит только у витрин: выше — карнизы и балкончики.
        let is_low = window.y > -64.;
        if look.hides(house, window) || house.is_town() && !is_low {
            continue;
        }
        let (x, y, size) = (f64::from(window.x), f64::from(window.y), window.size);
        let (under, margin) = if look.cabin.is_some() {
            (1., 4.)
        } else {
            (2., 2.)
        };
        add(flat(y + size + under, x - margin, x + size + margin), false);
        if is_low && (house.awning.is_some() || house.kind == Kind::Bakery) {
            add(flat(y - 8., x - 4., x + size + 4.), false);
        }
    }
    for &(x, y) in &house.balconies {
        let rail = Rect::new(x, y, 34., 10.);
        let floor = f64::from(rail.bottom()) - 3.;
        add(flat(floor, x.into(), rail.right().into()), false);
    }
    if let Some(cabin) = &look.cabin {
        if cabin.balcony {
            let floor = house.top().area();
            let (left, right) = (f64::from(floor.x), f64::from(floor.right()));
            add(
                flat(f64::from(floor.bottom()) - 2., left - 5., right + 5.),
                false,
            );
        }
        if cabin.porch {
            add(porch_line(house).to_vec(), look.is_snowy());
        }
    }
    if let Some(chimney) = &house.chimney {
        let (left, right) = (chimney.x - 3., chimney.x + chimney.width + 3.);
        add(flat(chimney.top - 5., left, right), false);
    }
    for rung in look.ladder.iter().flat_map(Ladder::ledges) {
        add(rung, false);
    }
    list
}

/// Навес крыльца: левый свес, конёк, правый свес.
pub(super) fn porch_line(house: &House) -> [Vec2; 3] {
    let (left, right) = (house.door - 8., house.door + DOOR + 8.);
    let (eave, peak) = (-house.door_height() - 3., -house.door_height() - 10.);
    [
        Vec2::new(left - 3., eave + 1.),
        Vec2::new(house.door + DOOR * 0.5, peak - 1.),
        Vec2::new(right + 3., eave + 1.),
    ]
}

/// Середина и радиус купола.
pub(super) fn dome(block: &Block) -> (Vec2, f64) {
    let wall = block.area();
    let half = f64::from(wall.w) * 0.5;
    let center = Vec2::new(f64::from(wall.x) + half, f64::from(wall.y) + 2.);
    (center, half - 4.)
}

/// По куполу ходят не дальше 54 градусов от макушки: ниже стекло слишком крутое.
fn dome_line(block: &Block) -> Vec<Vec2> {
    let (center, radius) = dome(block);
    let point = |k: i32| {
        let turn = (-54. + 108. * (f64::from(k) / 6.)) * (PI / 180.);
        center + Vec2::new(sin(turn), -sin(turn + FRAC_PI_2)) * radius
    };
    (0..=6).map(point).collect()
}

/// Высота уступа под точкой x. За его краями — высота края.
pub(crate) fn height(line: &[Vec2], x: f64) -> f64 {
    if x <= line[0].x() {
        return line[0].y();
    }
    let slopes = line.windows(2).find(|pair| x <= pair[1].x());
    slopes.map_or(line[line.len() - 1].y(), |pair| {
        let (from, to) = (pair[0], pair[1]);
        let share = (x - from.x()) / (to.x() - from.x()).max(0.001);
        from.y() + (to.y() - from.y()) * share
    })
}

/// Нужна ли дому лестница и где ей стоять. Лучше та, по которой лезут только вверх.
pub(super) fn plan_ladder(house: &House, look: &Look) -> Option<Ladder> {
    if house.is_town() || house.blocks.is_empty() {
        return None;
    }
    let lines: Vec<Vec<Vec2>> = ledges(house, look).into_iter().map(|l| l.line).collect();
    let top = house.top().area();
    let goal = f64::from(top.y) - RISE;
    if climb(&lines, false) <= goal + 0.5 {
        return None;
    }
    let plans = [true, false].into_iter().flat_map(|only_up| {
        sides(house).into_iter().flat_map(move |on_left| {
            let walls = [top, house.ground().area()];
            walls.map(|wall| (only_up, ladder(wall, on_left, goal)))
        })
    });
    let mut good = plans.filter(|(only_up, ladder)| {
        let mut lines = lines.clone();
        lines.extend(ladder.ledges());
        climb(&lines, *only_up) <= goal + 0.5
    });
    good.next().map(|(_, ladder)| ladder)
}

/// С какой стороны ставить лестницу: где нет пристройки, садика и куста, сначала слева.
fn sides(house: &House) -> Vec<bool> {
    let wing = house
        .wing()
        .map(|wing| if wing.cols.0 == 0 { -1 } else { 1 });
    let garden = house.garden.map(|garden| garden.side);
    let is_free = |side: i32| ![wing, garden, Some(house.big_bush)].contains(&Some(side));
    let free: Vec<bool> = [-1, 1]
        .into_iter()
        .filter(|&side| is_free(side))
        .map(|side| side < 0)
        .collect();
    if free.is_empty() {
        vec![true, false]
    } else {
        free
    }
}

fn ladder(wall: Rect, on_left: bool, top: f64) -> Ladder {
    const LEAN: f64 = 6.;
    const STEP: f64 = 40.;
    let left = if on_left {
        f64::from(wall.x) - Ladder::WIDTH + LEAN
    } else {
        f64::from(wall.right()) - LEAN
    };
    let count = -floor(top / STEP) - 1;
    let rung = |k: i32| f64::from(round(top * f64::from(k) / f64::from(count + 1)));
    Ladder {
        left,
        top,
        rungs: (1..=count).map(rung).collect(),
    }
}

/// Как высоко котик залезает с земли прыжками с места и шагом по уступам. С `only_up` прыжок
/// сажает на самый высокий уступ, до которого достаёт, а вниз не сходят.
fn climb(lines: &[Vec<Vec2>], only_up: bool) -> f64 {
    const HOP: f64 = 54.5;
    /// Дальше стольких точек от края уступа котик на нём не стоит.
    const REACH: f64 = 4.;
    if lines.is_empty() {
        return 0.;
    }
    let first = |line: &Vec<Vec2>| line[0].x();
    let last = |line: &Vec<Vec2>| line[line.len() - 1].x();
    let start = lines.iter().map(first).fold(f64::INFINITY, f64::min);
    let end = lines.iter().map(last).fold(f64::NEG_INFINITY, f64::max);
    let start = floor(start) - 8;
    let columns = -floor(-end) - start + 9;
    // Высота каждого уступа в каждом столбце, если котик там над ним.
    let heights: Vec<Vec<Option<f64>>> = lines
        .iter()
        .map(|line| {
            let place = |n: i32| {
                let x = f64::from(start + n);
                let above = x + REACH >= first(line) && x - REACH <= last(line);
                above.then(|| f64::from(height(line, x) as f32))
            };
            (0..columns).map(place).collect()
        })
        .collect();
    let mut reached = vec![false; lines.len()];
    let mut queue = vec![None];
    let mut best = 0.;
    while let Some(from) = queue.pop() {
        for n in 0..columns as usize {
            let Some(feet) = from.map_or(Some(0.), |i: usize| heights[i][n]) else {
                continue;
            };
            let above = (0..lines.len())
                .filter_map(|j| Some((j, heights[j][n]?)))
                .filter(|&(_, y)| y >= feet - HOP);
            let hits: Vec<usize> = if only_up {
                let higher = above.filter(|&(j, y)| Some(j) != from && y < feet - 2.);
                let top = higher.reduce(|a, b| if b.1 < a.1 { b } else { a });
                top.into_iter().map(|(j, _)| j).collect()
            } else {
                above.map(|(j, _)| j).collect()
            };
            for j in hits {
                if !core::mem::replace(&mut reached[j], true) {
                    queue.push(Some(j));
                    best = lines[j].iter().map(|p| p.y()).fold(best, f64::min);
                }
            }
        }
    }
    best
}
