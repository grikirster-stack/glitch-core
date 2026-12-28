//! Уступы домов под лапами (docs/adr/0026-city-ledges.md): подоконники, карнизы, навесы, скаты и
//! трубы. Снизу сквозь уступ проходят, сверху на него встают (`World.ledge_land`). По ним ходят
//! герой и ниндзя клана Крыш, тело у них одного размера. А мячик уступ ловит сверху, и по скату
//! он катится вниз.

use super::{Hero, SIZE};
use crate::{
    body::{Moved, Space, Walker},
    houses::{ledge_height, Ledge, Ledges},
    math::Vec2,
    state::State,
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
#[derive(Clone, Copy, Debug, PartialEq, State)]
pub struct Footing {
    /// Номер дома.
    pub house: usize,
    /// На сколько точек скат опускается за точку хода вправо. У ровного уступа — `None`.
    pub slope: Option<f64>,
    /// На скате снег: по нему едут санки и лыжи.
    pub is_snowy: bool,
    /// Самая высокая точка уступа.
    top: f64,
}

/// Что котик помнит об уступах.
#[derive(Clone, Copy, Debug, PartialEq, State)]
pub(crate) struct Climber {
    /// Высота, с которой он пришёл, а на скате — его конёк. Уступы не выше ловят его сами.
    from: f64,
    /// Откуда он спрыгивает и сколько ещё секунд.
    drop: Vec2,
    drop_left: f64,
    was_down: bool,
}

impl Climber {
    /// Котика с неба ловит любой уступ.
    pub const fn new() -> Self {
        Self {
            from: f64::NEG_INFINITY,
            drop: Vec2 { x: 0., y: 0. },
            drop_left: 0.,
            was_down: false,
        }
    }

    /// Сложил крылья: теперь он с неба.
    pub fn forget(&mut self) {
        self.from = f64::NEG_INFINITY;
    }

    /// С «вверх» ловит любой уступ, но не тот, с которого котик спрыгивает.
    pub fn catch(&self, up: bool) -> Catch {
        Catch {
            from: if up { f64::NEG_INFINITY } else { self.from },
            except: (self.drop_left > 0.).then_some(self.drop),
        }
    }

    /// Скоро уступ, с которого спрыгнули, поймает снова.
    pub fn wait(&mut self, dt: f64) {
        self.drop_left = (self.drop_left - dt).max(0.);
    }

    /// Спрыгивает с уступа, на котором стоит тело такого размера с серединой в `at`.
    pub fn drop_from(&mut self, at: Vec2, size: Vec2) {
        self.drop_left = DROP_TIME;
        self.drop = at.offset(0., size.y() * 0.5 + 1.);
    }

    /// Встал ступнями на эту высоту: с неё он дальше прыгнет или сойдёт.
    pub fn stand(&mut self, feet: f64, ledge: Option<Footing>) {
        self.from = ledge.map_or(feet, |ledge| ledge.top.min(feet));
    }
}

/// Каким тело было до хода.
#[derive(Clone, Copy)]
pub(crate) struct Stance {
    pub at: Vec2,
    pub size: Vec2,
    pub on_ground: bool,
    /// Стоит на скате: пойдёт по нему, не отрываясь.
    pub on_slope: bool,
}

/// Какие уступы ловят котика на этом ходу.
#[derive(Clone, Copy)]
pub(crate) struct Catch {
    /// Не выше этой высоты. Минус бесконечность — любые, а в воздухе он ещё и подтягивается.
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

/// Уступ под серединой тела, его высота там и чей он.
struct Hit<'a> {
    y: f64,
    ledge: &'a Ledge,
    house: usize,
}

impl Hit<'_> {
    /// На сколько точек уступ опускается за точку хода вправо.
    fn slope(&self, x: f64) -> f64 {
        let line = &self.ledge.line;
        let last = line.len() - 2;
        let part = (0..last).find(|&i| x <= line[i + 1].x()).unwrap_or(last);
        let (from, to) = (line[part], line[part + 1]);
        (to.y() - from.y()) / (to.x() - from.x()).max(0.001)
    }

    fn footing(&self, x: f64) -> Footing {
        let Ledge { line, snowy } = self.ledge;
        let is_flat = self.ledge.is_flat();
        Footing {
            house: self.house,
            slope: (!is_flat).then(|| self.slope(x)),
            is_snowy: *snowy && !is_flat,
            top: line.iter().map(|p| p.y()).fold(f64::INFINITY, f64::min),
        }
    }
}

/// На столько точек от середины лапы котика достают до края уступа.
const REACH: f64 = SIZE.x as f64 * 0.5 - INSET;

/// То же для тела другой ширины.
fn reach_of(width: f64) -> f64 {
    width * 0.5 - INSET
}

/// Высота уступа под телом, которое достаёт на `reach` точек в стороны. За его краем — высота края, пока
/// на нём хотя бы лапа.
fn height(ledge: &Ledge, x: f64, reach: f64) -> Option<f64> {
    let line = &ledge.line;
    let is_above = x + reach >= line[0].x() && x - reach <= line[line.len() - 1].x();
    is_above.then(|| ledge_height(line, x))
}

/// Уступы домов, под которыми или на которых стоит тело, вместе с номером дома.
fn near(houses: &[Ledges], x: f64, reach: f64) -> impl Iterator<Item = (usize, &Ledge)> {
    let (left, right) = (x - reach, x + reach);
    let houses = houses.iter().enumerate();
    let houses = houses
        .filter(move |(_, house)| right >= house.span.0.into() && left <= house.span.1.into());
    houses.flat_map(|(number, house)| house.list.iter().map(move |ledge| (number, ledge)))
}

/// Скат, по которому герой идёт дальше, а кончился — ровный уступ рядом (`World.ledge_along`).
fn along(houses: &[Ledges], feet: f64, x: f64, reach: f64, step: f64) -> Option<Hit<'_>> {
    let mut best: Option<(bool, Hit)> = None;
    for (house, ledge) in near(houses, x, reach) {
        let y = height(ledge, x, reach);
        let Some(y) = y.filter(|y| (feet - step..=feet + step).contains(y)) else {
            continue;
        };
        let is_sloped = !ledge.is_flat();
        let is_better = match &best {
            Some((was_sloped, hit)) if *was_sloped == is_sloped => y < hit.y,
            Some(_) => is_sloped,
            None => true,
        };
        if is_better {
            best = Some((is_sloped, Hit { y, ledge, house }));
        }
    }
    best.map(|(_, hit)| hit)
}

/// Есть ли уступ над телом с серединой в `at`, не выше стольких точек от ступней
/// (`World.ledge_above`).
pub(crate) fn is_above(houses: &[Ledges], at: Vec2, reach: f64) -> bool {
    let (x, feet) = (at.x(), at.y() + SIZE.y() * 0.5);
    let is_near = |y: f64| y < feet - 1. && y >= feet - reach;
    near(houses, x, REACH).any(|(_, ledge)| height(ledge, x, REACH).is_some_and(is_near))
}

/// На какой высоте котик стоит над этим уступом. `None` — под ним пусто.
pub(crate) fn under_cat(ledge: &Ledge, x: f64) -> Option<f64> {
    height(ledge, x, REACH)
}

/// Ближайший по высоте уступ в столбце `x` под телом такой ширины, не дальше `limit` от ступней
/// (`World.ledge_near`).
pub(crate) fn nearest(
    houses: &[Ledges],
    (x, width): (f64, f64),
    feet: f64,
    limit: f64,
) -> Option<f64> {
    let away = |y: &f64| (y - feet).abs();
    let reach = reach_of(width);
    let found = near(houses, x, reach).filter_map(|(_, ledge)| height(ledge, x, reach));
    let found = found.filter(|y| away(y) <= limit);
    found.min_by(|a, b| away(a).total_cmp(&away(b)))
}

/// Мячик такого радиуса летел вниз. Если он прошёл сквозь уступ — высота уступа под ним и на сколько
/// точек тот там опускается за точку вправо (`ToyBall._ledge_catch`).
pub(crate) fn catch_ball(
    houses: &[Ledges],
    radius: f64,
    from: Vec2,
    to: Vec2,
) -> Option<(f64, f64)> {
    let fall = Fall {
        feet: (from.y() + radius, to.y() + radius),
        x: (from.x(), to.x()),
        reach: radius - INSET,
    };
    let hit = crossed(houses, &fall, Catch::ANY, false)?;
    Some((hit.y, hit.slope(to.x())))
}

/// Лежит ли мячик на уступе: тот не дальше `limit` точек от его низа.
pub(crate) fn holds_ball(houses: &[Ledges], radius: f64, at: Vec2, limit: f64) -> bool {
    let (x, reach) = (at.x(), radius - INSET);
    let holds = |y: f64| (y - (at.y() + radius)).abs() <= limit;
    near(houses, x, reach).any(|(_, ledge)| height(ledge, x, reach).is_some_and(holds))
}

/// Ход лап: откуда и куда опустились ступни и прошла середина тела. На `reach` точек от неё тело достаёт
/// до уступа.
struct Fall {
    feet: (f64, f64),
    x: (f64, f64),
    reach: f64,
}

/// Верхний уступ, через который прошли ступни (`World.ledge_between`).
fn crossed<'a>(houses: &'a [Ledges], fall: &Fall, catch: Catch, in_air: bool) -> Option<Hit<'a>> {
    let mantle = if catch.from == f64::NEG_INFINITY && in_air {
        MANTLE
    } else {
        0.
    };
    let left = |ledge: &Ledge| {
        catch.except.is_some_and(|at| {
            let y = height(ledge, at.x(), fall.reach);
            y.is_some_and(|y| y <= at.y())
        })
    };
    let mut best: Option<Hit> = None;
    for (house, ledge) in near(houses, fall.x.1, fall.reach) {
        let Some(y) = height(ledge, fall.x.1, fall.reach) else {
            continue;
        };
        let is_lower = best.as_ref().is_some_and(|hit| y >= hit.y);
        if is_lower || y > fall.feet.1 + 0.01 {
            continue;
        }
        // До хода котик был на уступе или над ним: скат над головой не ловит.
        let was_below = fall.feet.0 > ledge_height(&ledge.line, fall.x.0) + GRIP + mantle;
        if !was_below && y >= catch.from - 1. && !left(ledge) {
            best = Some(Hit { y, ledge, house });
        }
    }
    best
}

/// Клетки мира ответили `moved`. Если лапы прошли через уступ или идут по скату, котик встаёт
/// на него.
pub(crate) fn land(
    stance: Stance,
    space: &Space,
    houses: &[Ledges],
    motion: Vec2,
    moved: &mut Moved,
    catch: Catch,
) -> Option<Footing> {
    let half = stance.size.y() * 0.5;
    let (from, to) = (stance.at, moved.position);
    let feet = (from.y() + half, to.y() + half);
    // Клетки подняли героя на горку — уступ тут ни при чём.
    if motion.y < 0. || houses.is_empty() || feet.1 < feet.0 - 0.001 {
        return None;
    }
    let reach = reach_of(stance.size.x());
    let step = STEP.max(motion.x().abs() * 2. + 2.);
    let is_walking = stance.on_ground && stance.on_slope;
    let slope = is_walking.then(|| along(houses, feet.0, to.x(), reach, step));
    let hit = slope.flatten().or_else(|| {
        let fall = Fall {
            feet,
            x: (from.x(), to.x()),
            reach,
        };
        crossed(houses, &fall, catch, !stance.on_ground)
    })?;
    let stand = Vec2::new(to.x(), hit.y - half - 0.01);
    // На уступе стоит блок мира: встать некуда.
    let is_far = (stand.y() - to.y()).abs() > 0.001;
    if is_far && space.blocked(Walker::Hero, stand, stance.size) {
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

impl Hero {
    /// Стоит под уступом, до которого допрыгнет с зажатым «вверх».
    pub fn is_under_ledge(&self, houses: &[Ledges]) -> bool {
        const HOP: f64 = 50.;
        self.on_ground && is_above(houses, self.position, HOP)
    }

    /// Только что спрыгнул с уступа «вниз».
    pub fn has_dropped(&self) -> bool {
        self.climber.drop_left == DROP_TIME
    }

    /// «Вниз» на уступе или на лапе ели — спрыгнуть на тот, что ниже. На санках это тормоз.
    pub(super) fn drop_from_ledge(&mut self, down: bool, jumped: bool, rides: bool, dt: f64) {
        let fresh = down && !self.climber.was_down;
        self.climber.was_down = down;
        self.climber.wait(dt);
        let drops = self.falls_through(fresh, down) || fresh;
        let stands = self.ledge.is_some() && self.on_ground && !jumped && !rides;
        if stands && drops && self.stun <= 0. {
            self.climber.drop_from(self.position, self.size());
            self.on_ground = false;
            self.stop_falling_through();
        }
        self.drop_from_bough(fresh, jumped);
    }

    pub(super) fn land_on_ledge(
        &self,
        space: &Space,
        houses: &[Ledges],
        motion: Vec2,
        moved: &mut Moved,
        catch: Catch,
    ) -> Option<Footing> {
        let stance = Stance {
            at: self.position,
            size: self.size(),
            on_ground: self.on_ground,
            on_slope: self.ledge.is_some_and(|ledge| ledge.slope.is_some()),
        };
        land(stance, space, houses, motion, moved, catch)
    }

    /// Ход сделан: запоминает, с какой высоты герой отсюда прыгнет или сойдёт.
    pub(super) fn stand_on(&mut self, ledge: Option<Footing>) {
        self.ledge = ledge.filter(|_| self.on_ground);
        if self.on_ground {
            self.climber.stand(self.feet_y(), ledge);
            if ledge.is_none() {
                self.stop_falling_through();
            }
        }
    }
}
