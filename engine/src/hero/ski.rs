//! Санки, лыжи и сноуборд (docs/ski.md): снежная горка разгоняет, с её края подбрасывает, а на
//! спуск по ходу котик садится мягко (`_ski`, `_ski_launch`, `_soft_ski_landing`, `ski_pose`
//! и `_tick_ski_records` из scripts/entities/player.gd).

use super::{Hero, ACCEL, SPEED};
use crate::{
    body::{cell_of, Space, TILE},
    catalog::{
        balance::{
            SkiGearRow, JUMP_MIN_AIR, JUMP_MIN_TILES, RUN_MIN_SPEED, SKI_AIR_BRAKE, SKI_BRAKE,
            SKI_FRICTION, SKI_GEAR, SKI_STAIR_LOOK,
        },
        Item, Slope, Tile,
    },
    math::{move_toward, sqrt},
    state::State,
};
use core::f64::consts::SQRT_2;

/// Последние пиксели тело едет по самому ребру горки, под серединой уже пусто. Скорость подъёма
/// помним ещё столько секунд.
const LIP_TIME: f64 = 0.12;
/// Быстрее этого котик смотрит туда, куда едет.
const TURNS: f64 = 8.;
/// Медленнее этого заезд кончился, а с трамплина падают камнем.
const STOPS: f64 = 40.;
/// Столько секунд с отрыва идёт трюк.
const TRICK_TIME: f64 = 0.7;

/// Что лыжник помнит о своей езде.
#[derive(Clone, Copy, Debug, Default, PartialEq, State)]
pub(super) struct Rider {
    /// Слетел с разгона: в полёте скорость не гаснет.
    soars: bool,
    /// Сколько секунд он так летит.
    trick: f64,
    /// Как быстро он поднимался в горку и сколько секунд это ещё помнить.
    climb: f64,
    climb_left: f64,
    /// Последней опорой был снег: в прыжке с него котик остаётся на санках.
    left_snow: bool,
    /// Откуда он сейчас летит, пиксели, и сколько секунд.
    leap: Option<(f64, f64)>,
    /// Лучшая скорость этого заезда.
    top: f64,
}

impl Hero {
    /// Доля трюка в полёте с трамплина, от 0 до 1. `None` — трюка нет.
    pub fn trick(&self) -> Option<f64> {
        let time = self.rider.trick;
        (!self.on_ground && time > 0. && time < TRICK_TIME).then_some(time / TRICK_TIME)
    }

    /// Куда спускается горка под лапами: 1 — вправо, −1 — влево, 0 — под ними ровно.
    pub fn downhill(&self, space: &Space) -> i32 {
        let foot = self.position.offset(0., self.size().y() * 0.5);
        let under = [2., 7.].map(|dy| space.def_at(foot.offset(0., dy)));
        match under.iter().find(|def| def.solid).map(|def| def.slope) {
            Some(Slope::Right) => -1,
            Some(Slope::Left) => 1,
            _ => 0,
        }
    }

    /// На сколько снежный скат крыши под лапами опускается за пиксель хода вправо.
    pub fn snowy_roof(&self) -> Option<f64> {
        let ledge = self
            .ledge
            .filter(|ledge| ledge.is_snowy && self.on_ground)?;
        ledge.slope.filter(|slope| slope.abs() >= 0.01)
    }

    /// Снег под серединой или под краем ступни, которым тело держится за клетку, либо снежный скат
    /// крыши.
    fn is_on_snow(&self, space: &Space) -> bool {
        let edge = self.size().x() * 0.5 - 0.01;
        let is_snowy = |dx: f64| {
            let feet = self.size().y() * 0.5 + 2.;
            let under = [0., 6.].map(|dy| space.tile_at(self.position.offset(dx, feet + dy)));
            let first = under.into_iter().find(|&tile| tile != Tile::AIR);
            first.is_some_and(|tile| space.catalog.snowy(tile))
        };
        [0., -edge, edge].into_iter().any(is_snowy) || self.snowy_roof().is_some()
    }

    /// Снаряжение, на котором котик сейчас катится: по снегу или в полёте с разгона.
    pub(super) fn slides(&self, space: &Space, gear: Option<Item>) -> Option<&'static SkiGearRow> {
        let (_, row) = SKI_GEAR.iter().find(|(item, _)| Some(*item) == gear)?;
        let is_sliding = if self.on_ground {
            self.is_on_snow(space)
        } else {
            self.rider.soars
        };
        is_sliding.then_some(row)
    }

    fn drift(&mut self, to: f64, step: f64) {
        self.velocity.x = move_toward(self.velocity.x(), to, step) as f32;
    }

    /// Горка разгоняет вниз, стрелки толкают, против хода и «вниз» — тормоз. Возвращает, с какой
    /// скоростью котик поднимается в горку: столько достанется трамплину.
    pub(super) fn slide(
        &mut self,
        space: &Space,
        gear: &SkiGearRow,
        way: i32,
        brakes: bool,
        dt: f64,
    ) -> f64 {
        let ahead = f64::from(way);
        if !self.on_ground {
            // В полёте стрелка против хода чуть гасит скорость, а по ходу разгоняет до шага.
            if self.velocity.x() * ahead < 0. {
                self.drift(0., SKI_AIR_BRAKE * dt);
            } else if way != 0 && self.velocity.x().abs() < SPEED {
                self.drift(ahead * SPEED, ACCEL * 0.5 * dt);
            }
            return 0.;
        }
        let (down, pull) = match (self.downhill(space), self.snowy_roof()) {
            (0, Some(roof)) => {
                // Горка мира — 45°. Скат крыши разгоняет сильнее или слабее неё, как синус угла.
                let steep = SQRT_2 * roof.abs() / sqrt(1. + roof * roof);
                (roof.signum(), gear.slope * steep)
            }
            (down, _) => (f64::from(down), gear.slope),
        };
        let uphill = gear.push_max * 0.5;
        if ahead * down < 0. && self.velocity.x().abs() < uphill + 1. {
            // «Ёлочкой» вверх по горке: медленно, зато не скатываешься.
            self.drift(ahead * uphill, gear.push * dt);
        } else {
            self.velocity.x = (self.velocity.x() + down * pull * dt) as f32;
            if self.velocity.x() * ahead < -1. {
                self.drift(0., SKI_BRAKE * dt);
            } else if way != 0 && self.velocity.x().abs() < gear.push_max {
                self.drift(ahead * gear.push_max, gear.push * dt);
            }
            if down == 0. {
                self.drift(0., SKI_FRICTION * dt);
            }
        }
        if brakes {
            self.drift(0., SKI_BRAKE * dt);
        }
        let speed = self.velocity.x().clamp(-gear.max, gear.max);
        self.velocity.x = speed as f32;
        if speed.abs() > TURNS {
            self.facing = if speed > 0. { 1 } else { -1 };
        } else if way != 0 {
            self.facing = way;
        }
        let rider = &mut self.rider;
        if speed * down < 0. {
            (rider.climb, rider.climb_left) = (speed.abs(), LIP_TIME);
        }
        if rider.climb_left > 0. {
            rider.climb.min(speed.abs())
        } else {
            0.
        }
    }

    /// Забывает, как въезжал в горку.
    pub(super) fn cool(&mut self, dt: f64) {
        self.rider.climb_left = (self.rider.climb_left - dt).max(0.);
    }

    /// Сошёл с санок: в полёте птичкой они ни при чём.
    pub(super) fn step_off(&mut self) {
        (self.gear, self.rider.soars) = (None, false);
    }

    /// Трамплин подбросил вверх с такой скоростью.
    pub(super) fn launch(&mut self, up: f64) {
        self.velocity.y = self.velocity.y().min(-up) as f32;
        (self.rider.soars, self.rider.trick) = (true, 0.);
        self.coyote = 0.;
        self.feats.launched = true;
    }

    /// Ход сделан: летит ли котик с разгона. С земли быстрее бега слетает и тот, кто не на снегу.
    pub(super) fn soar(&mut self, had_ground: bool, has_gear: bool, dt: f64) {
        let leaves = had_ground && self.velocity.x().abs() > SPEED;
        let rider = &mut self.rider;
        if self.on_ground {
            (rider.soars, rider.trick) = (false, 0.);
            return;
        }
        rider.soars = has_gear && (rider.soars || leaves);
        if rider.soars {
            rider.trick += dt;
        }
    }

    /// Садится на склон, который идёт вниз по ходу: мягко с любой высоты, как прыгун с трамплина.
    pub(super) fn lands_on_slope(&self, space: &Space, gear: Option<Item>) -> bool {
        let speed = self.velocity.x();
        if gear.is_none() || speed.abs() < STOPS {
            return false;
        }
        if speed * f64::from(self.downhill(space)) > 0. {
            return true;
        }
        match self.snowy_roof() {
            Some(roof) => speed * roof > 0.,
            None => self.is_on_stairs(space, if speed > 0. { 1 } else { -1 }),
        }
    }

    /// Склон лесенкой из снежных клеток: по ходу ступень вот-вот кончится, а ниже — следующая.
    fn is_on_stairs(&self, space: &Space, side: i32) -> bool {
        let foot = self.position.offset(0., self.size().y() * 0.5);
        let (x, y) = cell_of(foot.offset(0., 2.));
        let is_step = |x: i32| space.def(x, y).solid && space.def(x, y).slope == Slope::Full;
        let mut ahead = (1..=SKI_STAIR_LOOK).map(|k| x + side * k);
        let end = ahead.find(|&x| !is_step(x));
        self.is_on_snow(space)
            && end.is_some_and(|x| (0..=2).any(|down| space.def(x, y + down).solid))
    }

    /// Прыжок и заезд для табло. Прыжок длится от отрыва до посадки, заезд — пока котик не
    /// остановится. `dies` — он разбился, и рюкзак уже в мешке.
    pub(super) fn track(&mut self, space: &Space, gear: Option<Item>, dies: bool, dt: f64) {
        let (x, speed) = (self.position.x(), self.velocity.x().abs());
        let flown = |(from, time): (f64, f64)| {
            let tiles = (x - from).abs() / TILE;
            (time >= JUMP_MIN_AIR && tiles >= JUMP_MIN_TILES).then_some(tiles)
        };
        let leap = self.rider.leap.and_then(flown).map(|tiles| (tiles, dies));
        let busy = self.ride.is_some() || self.indoors || self.flying;
        if dies || gear.is_none() || busy {
            self.feats.leapt = leap.filter(|_| dies);
            (self.rider.leap, self.rider.top) = (None, 0.);
            return;
        }
        let glides = self.glide.is_some();
        if !self.on_ground && !glides {
            let (_, time) = self.rider.leap.get_or_insert((x, 0.));
            *time += dt;
            self.rider.top = self.rider.top.max(speed);
            return;
        }
        // Раскрыл крылья — это уже полёт, а не прыжок: на табло он не попадёт.
        (self.feats.leapt, self.rider.leap) = (leap.filter(|_| !glides), None);
        if self.on_ground && self.is_on_snow(space) {
            self.rider.top = self.rider.top.max(speed);
        }
        if speed < STOPS && self.rider.top >= RUN_MIN_SPEED {
            self.feats.raced = Some(core::mem::take(&mut self.rider.top));
        }
    }

    /// На чём котик едет в конце шага: в лапе снаряжение, а под ним снег — или он прыгнул со снега.
    pub(crate) fn mount(&mut self, space: &Space, gear: Option<Item>) -> Option<Item> {
        let flies = self.flying || self.glide.is_some();
        let is_free = self.nap.is_none() && self.ride.is_none() && !flies;
        let gear = gear.filter(|_| is_free && !self.in_tile(space, Tile::WATER))?;
        let foot = self.position.offset(0., self.size().y() * 0.5);
        if self.is_on_snow(space) {
            self.rider.left_snow = true;
        } else if self.on_ground || space.tile_at(foot.offset(0., 3.)) != Tile::AIR {
            self.rider.left_snow = false;
        }
        self.rider.left_snow.then_some(gear)
    }

    /// Зелье сменило лапы посреди шага: пингвин на снегу тут же ложится на пузо, а кто им быть перестал —
    /// встаёт. Чем кончился прыжок со снега, решит конец шага.
    pub(crate) fn remount(&mut self, space: &Space, gear: Option<Item>) {
        let left_snow = self.rider.left_snow;
        self.gear = self.mount(space, gear);
        self.rider.left_snow |= left_snow;
    }
}
