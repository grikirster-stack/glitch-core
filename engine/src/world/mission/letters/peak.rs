//! Письмо из Гор: «Я выше облаков! Отсюда видно всю Мурру. Она круглая и мохнатая от лесов… Ветра нет, а гора подо мной —
//! вверх-вниз». Ветер поднимает летуна от пещерки к пещерке, с вершины он смотрит вниз, а потом просто стоит и слушает.

use super::super::Mission;
use crate::{
    body::{center, TILE},
    campaign::{
        Chapter,
        Station::{self, *},
    },
    math::{sin, Vec2},
    sound::Sound,
    state::State,
    world::{GameWorld, STEP},
    worldgen::{
        letters::{PILLAR, SUMMIT, TUNNELS},
        Cell,
    },
};
use core::f64::consts::TAU;

/// Ветер по обе стороны горы: его столбец и полуширина, точек. Слева он сперва достаёт до первой пещерки, а из второй уносит на
/// самую вершину. Справа — от первой ко второй.
pub(crate) const WINDS: [i32; 2] = [7, 18];
pub(crate) const WIND: f64 = 30.0;
/// Поднимает он с такой скоростью, точек в секунду, и держит на этой высоте над полом пещерки.
const RISE: f64 = 120.0;
const HOVER: f64 = 1.4;
/// Вдох и выдох горы, секунд, и на сколько точек она при этом ходит.
pub(crate) const BREATH: f64 = 3.2;
const SWAY: f64 = 5.0;
/// Сколько раз гора вздохнёт, прежде чем летун поверит.
pub(super) const BREATHS: u8 = 3;
const LISTEN: f64 = 4.0;
/// Облака расходятся за столько секунд.
const PARTS: f64 = 1.6;

/// Полёт к вершине.
#[derive(Clone, Copy, Debug, Default, PartialEq, State)]
pub struct Peak {
    /// Сколько секунд летун стоит смирно и слушает.
    still: f64,
    /// Сколько секунд назад он разогнал облака.
    parted: f64,
}

impl Peak {
    /// Насколько разошлись облака: от нуля до единицы.
    pub fn parted(&self) -> f64 {
        (self.parted / PARTS).min(1.0)
    }
}

impl Mission {
    /// Докуда поднимает каждый ветер, клеток от земли.
    pub(crate) fn winds(&self) -> [(i32, i32); 2] {
        let high = if self.has(Cloud) { SUMMIT } else { TUNNELS[0] };
        [(WINDS[0], high), (WINDS[1], TUNNELS[1])]
    }

    /// На какой высоте эта точка, клеток от земли: стоит котик на ней — ноль.
    fn height(&self, at: Vec2) -> f64 {
        let Cell { x, y } = self.middle;
        (center((x, y)).y() - at.y()) / TILE
    }

    /// На сколько точек вся гора сейчас выше или ниже: она дышит.
    pub fn sway(&self) -> f64 {
        if self.chapter == Chapter::Peak && self.stage >= 2 {
            SWAY * sin(self.act.since * TAU / BREATH)
        } else {
            0.0
        }
    }

    /// Какой ветер несёт к этой пещерке или вершине. Упал с неё — поднимет снова.
    fn wind_to(&self, station: Station) -> (i32, i32) {
        let [left, right] = self.winds();
        if station == Cloud {
            right
        } else {
            left
        }
    }

    /// Куда показывает стрелка: в ветер, а у самого верха — на пол, куда шагнуть.
    pub(in crate::world::mission) fn peak_arrow(
        &self,
        station: Station,
        here: Vec2,
    ) -> Option<Vec2> {
        let goal = self.place(station)?;
        let (column, top) = self.wind_to(station);
        let up = self.height(here);
        if up > f64::from(top) - 0.5 {
            return Some(goal);
        }
        let Cell { x, y } = self.middle;
        let high = (up as i32 + 2).min(top);
        Some(center((x + column, y - high)))
    }
}

impl GameWorld {
    pub(super) fn tend_peak(&mut self) {
        self.light_stage([]);
        self.ride_the_wind();
        let here = self.hero.position;
        let (is_still, is_landed) = (self.hero.velocity.x().abs() < 4.0, self.hero.on_ground);
        let Some(mission) = &mut self.mission else {
            return;
        };
        if mission.has(Vista) {
            mission.act.peak.parted += STEP;
        }
        let up = mission.height(here);
        let (left, right) = (mission.middle.x + PILLAR.0, mission.middle.x + PILLAR.1);
        let column = crate::body::cell_of(here).0;
        let is_inside = (left..=right).contains(&column);
        let floors = [(Gust, TUNNELS[0]), (Cloud, TUNNELS[1]), (Crest, SUMMIT)];
        let reached = floors.into_iter().find(|&(station, floor)| {
            let is_level = (up - f64::from(floor)).abs() < 1.5;
            mission.is_open(station) && is_inside && is_level && is_landed
        });
        let is_up = is_inside && is_landed && up > f64::from(SUMMIT) - 1.5;
        let is_breathing = mission.is_open(Breath) && is_up && is_still;
        if is_breathing {
            mission.act.peak.still += STEP;
        }
        let breathes = is_breathing && mission.act.peak.still >= BREATH;
        let is_over = mission.is_open(Hush) && mission.act.time >= LISTEN;
        if let Some((station, _)) = reached {
            self.complete(station);
        } else if breathes {
            self.hear(Sound::KnockPurr, -12.0, 0.8);
            if let Some(mission) = &mut self.mission {
                mission.act.peak.still = 0.0;
            }
            self.count_deed(Breath, BREATHS);
        } else if is_over {
            self.complete(Hush);
        }
    }

    pub(super) fn part_clouds(&mut self) {
        self.hear(Sound::SkiSwish, -4.0, 0.7);
        self.complete(Vista);
    }

    /// Ветер несёт вверх, а мимо него летун опускается мягко, как пёрышко.
    fn ride_the_wind(&mut self) {
        let here = self.hero.position;
        self.hero.floats = !self.hero.on_ground;
        let Some(mission) = &self.mission else {
            return;
        };
        let (middle, up) = (mission.middle, mission.height(here));
        let wind = mission.winds().into_iter().find(|&(column, _)| {
            let at = center((middle.x + column, middle.y));
            (at.x() - here.x()).abs() < WIND
        });
        let Some((_, top)) = wind else {
            return;
        };
        let bob = 0.25 * sin(mission.act.since * 3.0);
        let goal = f64::from(top) + HOVER + bob;
        let pull = ((up - goal) * TILE * 5.0).clamp(-RISE, 60.0);
        self.hero.velocity.y = pull as f32;
    }
}
