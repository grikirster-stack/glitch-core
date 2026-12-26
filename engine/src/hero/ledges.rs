//! Уступы домов под лапами (docs/adr/0026-city-ledges.md): подоконники, карнизы, навесы, скаты и
//! трубы. Снизу сквозь уступ проходят, сверху на него встают (`World.ledge_land`).

use super::{Hero, SIZE};
use crate::{
    body::{Moved, Space, Walker},
    houses::{ledge_height, Ledge, Ledges},
    math::Vec2,
};

/// Лапа на столько точек от края тела — не опора.
const INSET: f64 = 2.;
/// Ступни ниже верха уступа не больше чем на столько — герой ещё на нём.
const GRIP: f64 = 0.5;
/// С зажатым «вверх» герой подтягивается на уступ, до которого не допрыгнул столько точек.
const MANTLE: f64 = 6.;
/// Идёт по скату: за ход поднимается и опускается вместе с ним не больше чем на столько.
const STEP: f64 = 14.;
/// Спрыгнул «вниз»: столько секунд уступ под лапами и всё, что над ним, не ловят.
const DROP_TIME: f64 = 0.25;

/// Уступ, на котором стоит герой.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Footing {
    /// На сколько точек скат опускается за точку хода вправо. У ровного уступа — `None`.
    pub slope: Option<f64>,
    /// На скате снег: по нему едут санки и лыжи.
    pub is_snowy: bool,
    /// Самая высокая точка уступа.
    top: f64,
}

/// Что герой помнит об уступах.
#[derive(Clone, Copy, Debug, PartialEq)]
pub(super) struct Climber {
    /// Высота, с которой он пришёл, а на скате — его конёк. Уступы не выше ловят его сами.
    from: f64,
    /// Откуда он спрыгивает и сколько ещё секунд.
    drop: Vec2,
    drop_left: f64,
    was_down: bool,
}

impl Climber {
    /// Героя с неба ловит любой уступ.
    pub const fn new() -> Self {
        Self {
            from: f64::NEG_INFINITY,
            drop: Vec2 { x: 0., y: 0. },
            drop_left: 0.,
            was_down: false,
        }
    }

    /// С «вверх» ловит любой уступ, но не тот, с которого герой спрыгивает.
    pub fn catch(&self, up: bool) -> Catch {
        Catch {
            from: if up { f64::NEG_INFINITY } else { self.from },
            except: (self.drop_left > 0.).then_some(self.drop),
        }
    }
}

/// Какие уступы ловят героя на этом ходу.
#[derive(Clone, Copy)]
pub(super) struct Catch {
    /// Не выше этой высоты. Минус бесконечность — любые, а в воздухе герой ещё и подтягивается.
    from: f64,
    /// Кроме того, что был под лапами в этой точке, и всего над ним.
    except: Option<Vec2>,
}

impl Catch {
    pub const ANY: Self = Self {
        from: f64::NEG_INFINITY,
        except: None,
    };
}

/// Уступ под серединой тела и его высота там.
struct Hit<'a> {
    y: f64,
    ledge: &'a Ledge,
}

impl Hit<'_> {
    fn footing(&self, x: f64) -> Footing {
        let line = &self.ledge.line;
        let is_flat = line
            .iter()
            .all(|point| (point.y() - line[0].y()).abs() <= 0.01);
        let last = line.len() - 2;
        let part = (0..last).find(|&i| x <= line[i + 1].x()).unwrap_or(last);
        let (from, to) = (line[part], line[part + 1]);
        let slope = (to.y() - from.y()) / (to.x() - from.x()).max(0.001);
        Footing {
            slope: (!is_flat).then_some(slope),
            is_snowy: self.ledge.snowy && !is_flat,
            top: line.iter().map(|p| p.y()).fold(f64::INFINITY, f64::min),
        }
    }
}

const REACH: f64 = SIZE.x as f64 * 0.5 - INSET;

/// Высота уступа под телом. За его краем — высота края, пока на нём хотя бы лапа.
fn height(ledge: &Ledge, x: f64) -> Option<f64> {
    let line = &ledge.line;
    let is_above = x + REACH >= line[0].x() && x - REACH <= line[line.len() - 1].x();
    is_above.then(|| ledge_height(line, x))
}

fn near(houses: &[Ledges], x: f64) -> impl Iterator<Item = &Ledge> {
    let (left, right) = (x - REACH, x + REACH);
    let houses = houses
        .iter()
        .filter(move |house| right >= house.span.0.into() && left <= house.span.1.into());
    houses.flat_map(|house| &house.list)
}

/// Скат, по которому герой идёт дальше, а кончился — ровный уступ рядом (`World.ledge_along`).
fn along(houses: &[Ledges], feet: f64, x: f64, step: f64) -> Option<Hit<'_>> {
    let mut best: Option<(bool, Hit)> = None;
    for ledge in near(houses, x) {
        let Some(y) = height(ledge, x).filter(|y| (feet - step..=feet + step).contains(y)) else {
            continue;
        };
        let start = ledge.line[0].y();
        let is_sloped = ledge.line.iter().any(|p| (p.y() - start).abs() > 0.01);
        let is_better = match &best {
            Some((was_sloped, hit)) if *was_sloped == is_sloped => y < hit.y,
            Some(_) => is_sloped,
            None => true,
        };
        if is_better {
            best = Some((is_sloped, Hit { y, ledge }));
        }
    }
    best.map(|(_, hit)| hit)
}

/// Ход лап: откуда и куда опустились ступни и прошла середина тела.
struct Fall {
    feet: (f64, f64),
    x: (f64, f64),
}

impl Hero {
    /// Стоит под уступом, до которого допрыгнет с зажатым «вверх» (`World.ledge_above`).
    pub fn is_under_ledge(&self, houses: &[Ledges]) -> bool {
        const HOP: f64 = 50.;
        let (x, feet) = (self.position.x(), self.position.y() + SIZE.y() * 0.5);
        let is_near = |y: f64| y < feet - 1. && y >= feet - HOP;
        self.on_ground && near(houses, x).any(|ledge| height(ledge, x).is_some_and(is_near))
    }

    /// Только что спрыгнул с уступа «вниз».
    pub fn has_dropped(&self) -> bool {
        self.climber.drop_left == DROP_TIME
    }

    /// Верхний уступ, через который прошли ступни (`World.ledge_between`).
    fn crossed<'a>(&self, houses: &'a [Ledges], fall: &Fall, catch: Catch) -> Option<Hit<'a>> {
        let mantle = if catch.from == f64::NEG_INFINITY && !self.on_ground {
            MANTLE
        } else {
            0.
        };
        let left = |ledge: &Ledge| {
            catch
                .except
                .is_some_and(|at| height(ledge, at.x()).is_some_and(|y| y <= at.y()))
        };
        let mut best: Option<Hit> = None;
        for ledge in near(houses, fall.x.1) {
            let Some(y) = height(ledge, fall.x.1) else {
                continue;
            };
            let is_lower = best.as_ref().is_some_and(|hit| y >= hit.y);
            if is_lower || y > fall.feet.1 + 0.01 {
                continue;
            }
            // До хода герой был на уступе или над ним: скат над головой не ловит.
            let was_below = fall.feet.0 > ledge_height(&ledge.line, fall.x.0) + GRIP + mantle;
            if !was_below && y >= catch.from - 1. && !left(ledge) {
                best = Some(Hit { y, ledge });
            }
        }
        best
    }

    /// «Вниз» на уступе — спрыгнуть на тот, что ниже.
    pub(super) fn drop_from_ledge(&mut self, down: bool, jumped: bool, dt: f64) {
        let fresh = down && !self.climber.was_down;
        self.climber.was_down = down;
        self.climber.drop_left = (self.climber.drop_left - dt).max(0.);
        if self.ledge.is_some() && self.on_ground && fresh && !jumped && self.stun <= 0. {
            self.climber.drop_left = DROP_TIME;
            self.climber.drop = self.position.offset(0., SIZE.y() * 0.5 + 1.);
            self.on_ground = false;
        }
    }

    /// Клетки мира ответили `moved`. Если лапы прошли через уступ или идут по скату, герой
    /// встаёт на него.
    pub(super) fn land_on_ledge(
        &self,
        space: &Space,
        houses: &[Ledges],
        motion: Vec2,
        moved: &mut Moved,
        catch: Catch,
    ) -> Option<Footing> {
        let half = SIZE.y() * 0.5;
        let (from, to) = (self.position, moved.position);
        let feet = (from.y() + half, to.y() + half);
        // Клетки подняли героя на горку — уступ тут ни при чём.
        if motion.y < 0. || houses.is_empty() || feet.1 < feet.0 - 0.001 {
            return None;
        }
        let is_walking = self.on_ground && self.ledge.is_some_and(|ledge| ledge.slope.is_some());
        let step = STEP.max(motion.x().abs() * 2. + 2.);
        let slope = is_walking.then(|| along(houses, feet.0, to.x(), step));
        let hit = slope.flatten().or_else(|| {
            let fall = Fall {
                feet,
                x: (from.x(), to.x()),
            };
            self.crossed(houses, &fall, catch)
        })?;
        let stand = Vec2::new(to.x(), hit.y - half - 0.01);
        // На уступе стоит блок мира: встать некуда.
        if (stand.y() - to.y()).abs() > 0.001 && space.blocked(Walker::Hero, stand, SIZE) {
            return None;
        }
        *moved = Moved {
            position: stand,
            hit_y: true,
            on_ground: true,
            ..*moved
        };
        Some(hit.footing(to.x()))
    }

    /// Ход сделан: запоминает, с какой высоты герой отсюда прыгнет или сойдёт.
    pub(super) fn stand_on(&mut self, ledge: Option<Footing>) {
        self.ledge = ledge.filter(|_| self.on_ground);
        if self.on_ground {
            let feet = self.position.y() + SIZE.y() * 0.5;
            self.climber.from = ledge.map_or(feet, |ledge| ledge.top.min(feet));
        }
    }
}
