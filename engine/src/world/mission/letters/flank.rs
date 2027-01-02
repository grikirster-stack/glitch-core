//! Письмо из Костяного края: «Копаю глубже — а там тёплое, мягкое и мурлычет. Это бок! Мурра — кошка! Она такая большая, что мы
//! живём у неё на спине». Рудокоп докапывается до тёплого, гладит его — и его поднимает наверх, а за холмами встают уши.

use super::super::Mission;
use crate::{
    body::{center, TILE},
    campaign::Station::*,
    math::{sin, Vec2},
    sound::Sound,
    world::GameWorld,
    worldgen::{
        letters::{DRIFT, PIT},
        Cell,
    },
};

/// Сколько секунд гладят тёплый бок.
pub(super) const STROKES: u8 = 3;
/// Вздох поднимает рудокопа на столько клеток над землёй и не быстрее стольких точек в секунду.
const LIFT: f64 = 2.2;
const RISE: f64 = 230.0;
/// Наверху смотрят на уши столько секунд: первые из них те ещё поднимаются.
const LISTEN: f64 = 7.0;
pub(crate) const RISES: f64 = 2.5;
/// Тёплому боку и тому, что из раскопа, свет нужен и днём: внизу темно.
const WARMTH: f64 = 0.8;

/// У сугроба в Снегу и у раскопа свои столбцы: они из разных писем.
const _: () = assert!(DRIFT.0 != PIT.0);

impl Mission {
    /// Ряд за рядом вниз, середина раскопа.
    fn pit(&self) -> impl Iterator<Item = Cell> {
        let Cell { x, y } = self.middle;
        (0..PIT.2).map(move |row| Cell {
            x: x + PIT.0,
            y: y + 1 + row,
        })
    }
}

impl GameWorld {
    /// Сколько рядов уже выкопали.
    pub(super) fn pit_dug(&self, mission: &Mission) -> (i32, i32) {
        let left = mission.pit().filter(|&Cell { x, y }| self.is_solid(x, y));
        (PIT.2 - left.count() as i32, PIT.2)
    }

    /// Куда показывает рамка, пока копают: на следующий ряд.
    pub(in crate::world::mission) fn pit_ahead(&self, mission: &Mission) -> Option<Vec2> {
        let mut cells = mission.pit();
        let cell = cells.find(|&Cell { x, y }| self.is_solid(x, y))?;
        Some(center((cell.x, cell.y)))
    }

    pub(super) fn tend_flank(&mut self) {
        let Some(mission) = &self.mission else {
            return;
        };
        let warm = mission.place(Fur).filter(|_| mission.has(Pit));
        self.light_stage(warm.map(|at| (at, WARMTH)));
        if self.is_waiting(Pit)
            && self
                .mission
                .as_ref()
                .is_some_and(|own| self.pit_dug(own).0 == PIT.2)
        {
            self.complete(Pit);
        }
        if let Some(beat) = self.hold_deed(Fur, STROKES) {
            self.hear(Sound::KnockPurr, -8.0 + 3.0 * f64::from(beat), 0.9);
        }
        self.sigh();
        let Some(mission) = &self.mission else {
            return;
        };
        if mission.is_open(Hush) && mission.act.time >= LISTEN {
            self.complete(Hush);
        }
    }

    /// Мурра вздохнула: из раскопа поднимает наверх, и обратно в него уже не упасть.
    fn sigh(&mut self) {
        let (here, on_ground) = (self.hero.position, self.hero.on_ground);
        let Some(mission) = self.mission.as_ref().filter(|own| own.has(Fur)) else {
            return;
        };
        let Cell { x, y } = mission.middle;
        let pit = center((x + PIT.0, y));
        let half = (f64::from(PIT.1) + 0.9) * TILE;
        let up = (pit.y() - here.y()) / TILE;
        let is_out = (pit.x() - here.x()).abs() > half;
        let bob = 0.2 * sin(mission.act.since * 3.0);
        if !is_out {
            let pull = ((up - LIFT - bob) * TILE * 5.0).clamp(-RISE, 60.0);
            self.hero.velocity.y = pull as f32;
            self.hero.floats = true;
        } else if on_ground && up > -1.5 && self.is_waiting(Ears) {
            self.complete(Ears);
            self.hear(Sound::Fanfare, -10.0, 0.9);
        }
    }
}
