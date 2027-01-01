//! Куда вести стрелку, если прямо не пройти: в спрятанный Мурград — к лиане или колодцу
//! (`World.way_to` из scripts/autoload/world.gd), из забоя под его улицей — в обход фундамента
//! (`OreGoal.around` из scripts/world/ore_goal.gd).

use super::{
    hidden::{Place, CAVE, HALF, ISLAND},
    Area, Cell, World, W,
};
use alloc::vec::Vec;

/// Столько клеток до лианы — стрелка уже показывает вдоль неё.
const NEAR: i32 = 1;
/// На столько клеток выше пола острова лезут, чтобы шагнуть с лианы.
const OVER: i32 = 2;
/// Столько клеток под травой над самой пещерой — свой раскоп, и к колодцу не зовут.
const DUG: i32 = 8;
/// На столько ниже улицы лежит пол норы разведчика в пещере.
const BURROW: i32 = 14;
/// Дальше стольких столбцов край фундамента не ищут.
const EDGE: i32 = 64;

/// Столбец подъёма, его верхняя и нижняя клетки. Гора вровень с островом — они одинаковы.
#[derive(Clone, Copy, Debug, PartialEq)]
struct Climb {
    x: i32,
    top: i32,
    foot: i32,
}

/// Прямая от середины клетки `a` к клетке `b` идёт сквозь один из прямоугольников.
pub(crate) fn walled(walls: &[Area], a: Cell, b: Cell) -> bool {
    let from = [f64::from(a.x) + 0.5, f64::from(a.y) + 0.5];
    let way = [f64::from(b.x - a.x), f64::from(b.y - a.y)];
    walls.iter().any(|wall| {
        let near = [f64::from(wall.x), f64::from(wall.y)];
        let far = [f64::from(wall.x + wall.w), f64::from(wall.y + wall.h)];
        let (mut enter, mut leave) = (0.0_f64, 1.0_f64);
        for k in 0..2 {
            if way[k] == 0.0 {
                if from[k] <= near[k] || from[k] >= far[k] {
                    leave = -1.0;
                }
                continue;
            }
            let (u, w) = ((near[k] - from[k]) / way[k], (far[k] - from[k]) / way[k]);
            enter = enter.max(u.min(w));
            leave = leave.min(u.max(w));
        }
        enter < leave
    })
}

impl World {
    /// Ряд травы в столбце, а за краем карты — в крайнем.
    pub(crate) fn grass(&self, x: i32) -> i32 {
        self.top(x.clamp(0, W - 1))
    }

    /// Клетка в самом спрятанном Мурграде: на острове или над ним, в пещере или в её норе.
    fn in_refuge(&self, cell: Cell) -> bool {
        let Some(village) = &self.village else {
            return false;
        };
        let floor = village.cell.y;
        let beside = (cell.x - village.cell.x).abs() <= HALF + 2;
        beside
            && match village.place {
                Place::Surface => false,
                Place::Sky => cell.y <= floor + ISLAND.0,
                Place::Deep => (floor - CAVE..=floor + BURROW).contains(&cell.y),
            }
    }

    /// Подъёмы и спуски к спрятанному Мурграду. У острова — лиана с каждого края, а гора вровень
    /// с краем пускает и так. У пещеры — колодец.
    fn climbs(&self) -> Vec<Climb> {
        let Some(village) = &self.village else {
            return Vec::new();
        };
        let Cell {
            x: middle,
            y: floor,
        } = village.cell;
        // Лиана дороги держится за свою сакуру.
        let own = self
            .way
            .lianas
            .iter()
            .map(|&(_, tree)| self.way.plants[tree]);
        let own: Vec<usize> = own.collect();
        let hung = |x: i32| {
            let mut lianas = self.lianas.iter().filter(|liana| liana.top.x == x);
            lianas.find(|liana| liana.anchor.is_some_and(|tree| own.contains(&tree)))
        };
        let side = |side: i32| {
            let x = middle + side * (HALF + 3);
            match hung(x) {
                Some(liana) => Some(Climb {
                    x,
                    top: floor - 1 - OVER,
                    foot: liana.top.y + liana.len - 1,
                }),
                None => (4..W - 4).contains(&x).then_some(Climb {
                    x,
                    top: floor - 1,
                    foot: floor - 1,
                }),
            }
        };
        match village.place {
            Place::Surface => Vec::new(),
            Place::Sky => [-1, 1].into_iter().filter_map(side).collect(),
            Place::Deep => {
                let well = self.way.well.into_iter();
                let well = well.map(|well| Climb {
                    x: well.x,
                    top: well.top - 1,
                    foot: well.bottom,
                });
                well.collect()
            }
        }
    }

    /// Подъём, по которому идут из `from` в `to`. `None` — дорога прямая.
    fn way_between(&self, from: Cell, to: Cell) -> Option<Climb> {
        let village = self.village.as_ref()?;
        let inside = self.in_refuge(from);
        if village.place == Place::Surface || inside == self.in_refuge(to) {
            return None;
        }
        // Тот конец, что снаружи.
        let out = if inside { to } else { from };
        let aside = (out.x - village.cell.x).abs();
        let straight = if village.place == Place::Sky {
            // Снаружи уже вровень с островом — идти прямо, а с лианы — ещё чуть выше.
            let hung = (aside - HALF - 3).abs() <= NEAR;
            out.y < village.cell.y - if hung { OVER } else { 0 }
        } else {
            let well = self.way.well.map_or(-1, |well| well.x);
            out.y > self.grass(out.x) + DUG && aside <= HALF && (out.x - well).abs() > NEAR
        };
        if straight {
            return None;
        }
        let far = |climb: &Climb| (from.x - climb.x).abs() + (climb.x - to.x).abs();
        let best = self.climbs().into_iter().min_by_key(far)?;
        let level = best.top == best.foot && (from.x - best.x).abs() <= NEAR;
        (!level).then_some(best)
    }

    /// Куда идти из `from` к `to`: к лиане или колодцу, а у них — вверх или вниз.
    pub(crate) fn way_to(&self, from: Cell, to: Cell) -> Cell {
        let Some(way) = self.way_between(from, to) else {
            // С края острова на землю — вниз вдоль лианы, а не с обрыва.
            let down = to.y > from.y && !self.in_refuge(to);
            return self.way_down(from).filter(|_| down).unwrap_or(to);
        };
        let up = self.way_up(from);
        let (near, far) = if up {
            (way.foot, way.top)
        } else {
            (way.top, way.foot)
        };
        // Под лианой, но в шахте: до её низа ещё лезть.
        let mine = up && from.y > way.foot + NEAR;
        let there = !mine && (from.x - way.x).abs() <= NEAR;
        let y = if there { far } else { near };
        Cell { x: way.x, y }
    }

    /// Дорога к делу на островке звездочёта: внизу — к его лиане, а под ней — вверх. `None` — идти прямо: дело не
    /// там или котик уже наверху.
    pub(crate) fn way_to_star(&self, from: Cell, to: Cell) -> Option<Cell> {
        let star = self.village.as_ref()?.star;
        let is_up = |cell: Cell| cell.y <= star.y && (star.x - 1..star.x + 15).contains(&cell.x);
        if !is_up(to) || is_up(from) {
            return None;
        }
        // Она свисает с сакуры на краю островка, до самой земли.
        let mut lianas = self.lianas.iter();
        let liana = lianas.find(|liana| (liana.top.x, liana.top.y) == (star.x + 13, star.y - 4))?;
        let is_there = (from.x - liana.top.x).abs() <= NEAR;
        let y = if is_there { 0 } else { liana.len - 1 };
        Some(Cell {
            x: liana.top.x,
            y: liana.top.y + y,
        })
    }

    /// Дорога в нору разведчика под улицей и обратно: к лиане её колодца, а от неё — вниз или вверх. `true` — вверх. `None` —
    /// оба конца снаружи или оба в норе.
    pub(crate) fn way_by_burrow(&self, from: Cell, to: Cell) -> Option<(Cell, bool)> {
        let village = self.village.as_ref()?;
        let Area { x, y: floor, w, .. } = village.burrow;
        let (street, well) = (village.cell.y, x + w - 1);
        let is_inside = |cell: Cell| {
            (street + 1..=floor + 1).contains(&cell.y) && (x - 1..=well + 1).contains(&cell.x)
        };
        let up = is_inside(from);
        if up == is_inside(to) {
            return None;
        }
        let is_there = (from.x - well).abs() <= NEAR;
        let y = if up == is_there { street } else { floor };
        Some((Cell { x: well, y: y - 1 }, up))
    }

    /// Дорога отсюда ведёт вверх: на остров или из пещеры.
    pub(crate) fn way_up(&self, from: Cell) -> bool {
        let place = self.village.as_ref().map(|village| village.place);
        self.in_refuge(from) == (place == Some(Place::Deep))
    }

    fn is_island(&self) -> bool {
        let village = self.village.as_ref();
        village.is_some_and(|village| village.place == Place::Sky)
    }

    /// Котик под землёй, а дорога на остров начинается наверху.
    pub(crate) fn way_from_mine(&self, from: Cell) -> bool {
        self.is_island() && !self.in_refuge(from) && from.y > self.grass(from.x) + OVER
    }

    /// Котик на острове Мурграда или на лиане с него: низ ближней лианы.
    pub(crate) fn way_down(&self, from: Cell) -> Option<Cell> {
        if !self.is_island() {
            return None;
        }
        let climbs = self.climbs().into_iter();
        let best = climbs.min_by_key(|climb| (from.x - climb.x).abs())?;
        let hung = (from.x - best.x).abs() <= NEAR && from.y < best.foot - OVER;
        let leads = best.top != best.foot && (hung || self.in_refuge(from));
        leads.then_some(Cell {
            x: best.x,
            y: best.foot,
        })
    }

    /// Шагов до клетки с заходом к лиане или колодцу.
    pub(crate) fn way_steps(&self, from: Cell, to: Cell) -> i32 {
        let across = match self.way_between(from, to) {
            Some(way) => (from.x - way.x).abs() + (way.x - to.x).abs(),
            None => (from.x - to.x).abs(),
        };
        across + (from.y - to.y).abs()
    }

    /// Куда вести из забоя к цели над ним, если между ними фундамент Мурграда: под ним — вбок
    /// к его краю, за краем — прямо вверх, на траву.
    pub(crate) fn around(&self, from: Cell, goal: Cell) -> Cell {
        if goal.y >= from.y {
            return goal;
        }
        // Остров в небе — не стена: к нему свой путь.
        let blocks = |area: &&Area| {
            let foot = area.y + area.h;
            area.y < from.y && foot > goal.y && foot >= self.grass(area.x + area.w / 2)
        };
        let mut walls: Vec<Area> = self.protected.iter().filter(blocks).copied().collect();
        if !walled(&walls, from, goal) {
            return goal;
        }
        let top = self.grass(from.x);
        let beside = from.x + (goal.x - from.x).signum();
        // На траве обходят только саму мостовую, если она стоит над обрывом стеной.
        if from.y <= top && is_free(&walls, beside, from.y, goal.y) {
            return goal;
        }
        if let Some(village) = &self.village {
            // Из норы ведём к её колодцу, а не в стену перед ним.
            let Area { x, y, w, .. } = village.burrow;
            walls.push(Area {
                x: x + w - 3,
                y: y - 9,
                w: 1,
                h: 3,
            });
        }
        if is_free(&walls, from.x, from.y, goal.y) {
            let y = if top <= from.y {
                goal.y.max(top - 1)
            } else {
                goal.y
            };
            return Cell { x: from.x, y };
        }
        let side = |side: i32| {
            let steps = (1..2 * EDGE).map(|step| (step, from.x + side * step));
            let mut steps = steps.take_while(|&(_, x)| (1..W - 1).contains(&x));
            let free = |x: i32| is_free(&walls, x, from.y, goal.y);
            steps.find(|&(_, x)| free(x) && free(x + side))
        };
        let sides = [-1, 1].into_iter().filter_map(side);
        let best = sides.min_by_key(|&(step, x)| step + (goal.x - x).abs());
        best.map_or(goal, |(_, x)| Cell { x, y: from.y })
    }
}

/// В столбце между рядами `y` и `up`, который выше, фундамента нет.
fn is_free(walls: &[Area], x: i32, y: i32, up: i32) -> bool {
    let line = Area {
        x,
        y: up,
        w: 1,
        h: y - up + 1,
    };
    !walls.iter().any(|wall| wall.intersects(&line))
}
