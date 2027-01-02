//! Письмо из Снега: «Я поставил маяк и мигаю в ответ. Сегодня мне ответили! Только не с неба, а из-под снега». Котик строит
//! маяк, мигает им, пока держит E, — и ему отвечают.

use super::super::{Mission, CHECK};
use crate::{
    body::center,
    campaign::Station::{self, *},
    knock::{Caller, Chime, UNDER},
    math::Vec2,
    sound::Sound,
    world::{GameWorld, STEP},
    worldgen::{letters::DRIFT, Cell},
};
use alloc::vec::Vec;

/// Из скольких частей маяк: две полосы башни и фонарь.
pub(crate) const PARTS: u8 = 3;
/// Сколько рядов снега в сугробе.
pub(crate) const DRIFT_ROWS: i32 = DRIFT.1.len() as i32;
/// Следующую часть ставят не раньше, чем встала эта.
const RAISED: f64 = 0.45;
/// Держали E дольше стольких секунд — вспышка длинная.
const LONG: f64 = 0.4;
/// Сигнал маяка, как стучат снизу: коротко, коротко, долго.
const CALL: [bool; 3] = [false, false, true];
/// Замолчал посреди сигнала на столько секунд — его начинают сначала.
const PAUSE: f64 = 2.5;
/// Столько раз вышло не то — поймут и так: важно, что он отзывается.
const PATIENCE: u8 = 3;
/// Сперва тихо: с неба никто не мигает. А потом отвечают снизу, раз в столько секунд.
const SILENCE: f64 = 2.6;
const AGAIN: f64 = 4.6;
/// Так близко к сугробу видно, что светится под ним. И сколько ещё слушают, когда его раскопали.
const NEAR: i32 = 4;
const LISTEN: f64 = 6.0;
/// Свет фонаря: на сколько точек выше горки, как ярко горит и как, пока держат E.
const LAMP: f64 = -150.0;
const DIM: f64 = 0.55;
/// Костёр у палатки: столбец от середины сцены и яркость. И тёплый свет из-под раскопанного сугроба.
pub(crate) const FIRE: i32 = 2;
const HEARTH: f64 = 0.6;
const WARMTH: f64 = 0.8;

const MISSED: [&str; 2] = [
    "Почти! Два раза коротко и один раз долго.",
    "Слушай: тук, тук, ту-у-ук. Последний раз держи подольше.",
];

impl Mission {
    /// Где под снегом отвечают маяку. `None` — ещё молчат.
    pub(super) fn glint(&self) -> Option<Vec2> {
        let is_heard = self.stage == 2 && self.act.since >= SILENCE || self.has(Glint);
        let at = self.place(Glint).filter(|_| is_heard)?;
        Some(at.offset(0.0, 16.0 * f64::from(UNDER)))
    }

    pub(super) fn blink_hint(&self) -> Option<&'static str> {
        let is_early = self.stage == 2 && self.act.since < SILENCE;
        is_early.then_some("Тихо… Небо молчит.")
    }

    /// Снег над тем местом, где светится: его середина, сверху вниз.
    fn crust(&self) -> Vec<Cell> {
        let Some(Cell { x, y }) = self.cell_of(Crust) else {
            return Vec::new();
        };
        let rows = (0..DRIFT_ROWS).rev();
        let cells = rows.flat_map(|row| (-1..=1).map(move |aside| (aside, row)));
        let cells = cells.map(|(aside, row)| Cell {
            x: x + aside,
            y: y - row,
        });
        cells.collect()
    }
}

impl GameWorld {
    /// Ещё одна часть маяка встала на место.
    pub(super) fn raise_tower(&mut self) {
        let Some(mission) = &mut self.mission else {
            return;
        };
        if mission.act.count > 0 && mission.act.time < RAISED {
            return;
        }
        mission.act.count += 1;
        mission.act.time = 0.0;
        let count = mission.act.count;
        let at = mission.place(Tower);
        if let Some(at) = at {
            let pitch = 0.8 + 0.15 * f64::from(count);
            self.hear_from(at, Sound::PlaceMachine, -4.0, pitch);
        }
        if count >= PARTS {
            self.complete(Tower);
        }
    }

    pub(super) fn light_lantern(&mut self) {
        if let Some(at) = self.stage_spot(Lantern) {
            self.hear_from(at, Sound::Power, -6.0, 1.2);
        }
        self.complete(Lantern);
    }

    fn stage_spot(&self, station: Station) -> Option<Vec2> {
        self.mission.as_ref()?.place(station)
    }

    pub(super) fn tend_blink(&mut self, released: Option<f64>) {
        self.shine_lantern();
        if let Some(held) = released {
            self.note_flash(held);
        }
        let Some(mission) = &mut self.mission else {
            return;
        };
        if !mission.act.tape.is_empty() && mission.act.quiet > PAUSE {
            mission.act.tape.clear();
        }
        if mission.glint().is_none() {
            return;
        }
        let (is_crust, is_hush) = (mission.is_open(Crust), mission.is_open(Hush));
        let has_listened = is_hush && mission.act.time >= LISTEN;
        mission.act.wait -= STEP;
        let is_time = mission.act.wait <= 0.0 && !self.knock.is_shown();
        if is_time {
            let mut chime = Chime::call(false);
            chime.caller = Caller::Deep;
            self.start_chime(chime);
            if let Some(mission) = &mut self.mission {
                mission.act.wait = AGAIN;
            }
        }
        if self.is_waiting(Glint) && self.stands_at(Glint, NEAR) {
            self.complete(Glint);
        } else if is_crust && self.snow_left() == 0 {
            self.complete(Crust);
        } else if has_listened {
            self.complete(Hush);
        }
    }

    fn is_waiting(&self, station: Station) -> bool {
        let mission = self.running();
        mission.is_some_and(|mission| mission.is_open(station))
    }

    /// Кончилась вспышка. Три подряд — уже сигнал.
    fn note_flash(&mut self, held: f64) {
        let Some(mission) = self.mission.as_mut().filter(|own| own.is_open(Flash)) else {
            return;
        };
        mission.act.tape.push(held >= LONG);
        if mission.act.tape.len() < CALL.len() {
            return;
        }
        let is_right = mission.act.tape == CALL;
        mission.act.misses += 1;
        let misses = mission.act.misses;
        if is_right || misses >= PATIENCE {
            self.complete(Flash);
            return;
        }
        mission.act.tape.clear();
        let words = MISSED[usize::from(misses - 1) % MISSED.len()];
        self.recite_all(words);
    }

    /// Фонарь светит на самом деле, а пока держат E — вдвое ярче. Сугроб раскопали — светит и оттуда.
    fn shine_lantern(&mut self) {
        let Some(mission) = &self.mission else {
            return;
        };
        let lantern = mission.place(Lantern).filter(|_| mission.has(Lantern));
        let warmth = mission.place(Crust).filter(|_| mission.has(Crust));
        let power = if mission.act.held > 0.0 { 1.0 } else { DIM };
        let fire = Some((mission.on_stage(FIRE), HEARTH));
        let lantern = lantern.map(|at| (at.offset(0.0, LAMP), power));
        let warmth = warmth.map(|at| (at, WARMTH));
        self.light_stage([fire, lantern, warmth].into_iter().flatten());
    }

    /// Сколько снега осталось над тем местом.
    fn snow_left(&self) -> usize {
        let crust = self.mission.as_ref().map(Mission::crust);
        let cells = crust.into_iter().flatten();
        cells.filter(|&Cell { x, y }| self.is_solid(x, y)).count()
    }

    pub(super) fn drift_dug(&self, mission: &Mission) -> Option<(i32, i32)> {
        let whole = mission.crust().len() as i32;
        let left = self.snow_left() as i32;
        Some((whole - left, whole))
    }

    /// Куда показывает рамка, пока копают: на верхний снег.
    pub(in crate::world::mission) fn crust_ahead(&self, mission: &Mission) -> Option<Vec2> {
        let mut cells = mission.crust().into_iter();
        let cell = cells.find(|&Cell { x, y }| self.is_solid(x, y))?;
        Some(center((cell.x, cell.y)))
    }
}

/// Задачи главы сверяют не чаще: за это время вспышка не кончится.
const _: () = assert!(CHECK < LONG);
