//! Письмо из Адского края: «Все говорят: Ядро сломалось. Я спустился и проверил. Целое, ни одной трещинки. Тогда я приложил к
//! нему ухо… Там внутри кто-то живой. Кричу: «Ты кто?» Молчит».

use super::{super::Mission, Role};
use crate::{
    campaign::Station::*,
    math::{move_toward, Vec2},
    sound::Sound,
    state::State,
    world::{GameWorld, STEP},
};

/// Сколько раз стучат по Ядру молоточком, не чаще чем раз в столько секунд, и сколько секунд слушают.
pub(super) const TAPS: u8 = 3;
const SWING: f64 = 0.45;
pub(super) const HEARS: u8 = 3;
/// Середина Ядра над полом чаши, точек.
pub(crate) const CORE: f64 = 44.0;
/// У Ядра светло всегда: оно само светит.
const GLOW: f64 = 0.9;
/// Ответа ждут столько секунд: там внутри огонёк подплывает к самой лапе.
const WAITS: f64 = 7.0;
const COMES: f64 = 0.35;
const PITCH: [f64; 3] = [1.0, 1.19, 1.41];
const ASK: &str = "Ты кто?";
const ECHO: &str = "…кто? …кто?";

/// Кто-то внутри Ядра.
#[derive(Clone, Copy, Debug, Default, PartialEq, State)]
pub struct Ember {
    /// Насколько близко огонёк к тому, кто слушает: от нуля до единицы.
    pub near: f64,
}

impl Mission {
    /// Середина Ядра.
    pub(crate) fn core(&self) -> Option<Vec2> {
        let at = self.place(Shell)?;
        Some(at.offset(0.0, 8.0 - CORE))
    }
}

impl GameWorld {
    pub(super) fn tap_core(&mut self) {
        let Some(mission) = &mut self.mission else {
            return;
        };
        let act = &mut mission.act;
        if act.count > 0 && act.time < SWING {
            return;
        }
        act.time = 0.0;
        let (count, at) = (usize::from(act.count), mission.core());
        if let Some(at) = at {
            self.hear_from(at, Sound::KnockDing, -4.0, PITCH[count % PITCH.len()]);
        }
        self.count_deed(Shell, TAPS);
    }

    pub(super) fn shout(&mut self) {
        self.hear(Sound::CatMeow, -4.0, 0.9);
        if let Some(mission) = &mut self.mission {
            mission.act.say(Role::Author, ASK, 0.0);
            mission.act.say(Role::Core, ECHO, 1.4);
        }
        self.complete(Shout);
    }

    pub(super) fn tend_heart(&mut self) {
        let Some(mission) = &self.mission else {
            return;
        };
        let core = mission.core().map(|at| (at, GLOW));
        self.light_stage(core);
        if self.is_waiting(Descend) && self.stands_at(Descend, 4) {
            self.complete(Descend);
        }
        if let Some(beat) = self.hold_deed(Ear, HEARS) {
            self.hear(Sound::KnockDeep, -10.0, 1.3);
            if beat == HEARS {
                self.wait_for_knock(0.6);
            }
        }
        let Some(mission) = &mut self.mission else {
            return;
        };
        let is_called = mission.has(Shout) && mission.act.is_silent();
        let goal = match () {
            () if is_called => 1.0,
            () if mission.act.held > 0.0 || mission.has(Ear) => 0.45,
            () => 0.0,
        };
        let near = &mut mission.act.ember.near;
        *near = move_toward(*near, goal, COMES * STEP);
        if mission.is_open(Hush) && mission.act.time >= WAITS {
            self.complete(Hush);
        }
    }
}
