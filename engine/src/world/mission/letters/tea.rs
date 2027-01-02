//! Письмо из Грибного леса: «Вчера на чай зашла тень. Взяла чашку точь-в-точь как я и даже подула». Тень повторяет за котиком
//! всё, с опозданием, как эхо: пьёт чай, бегает и прыгает, а на «Как тебя зовут?» отвечает тем же вопросом.

use super::{super::Mission, Role};
use crate::{
    body::cell_of,
    campaign::Station::{self, *},
    math::{move_toward, Vec2},
    sound::Sound,
    state::State,
    world::{GameWorld, STEP},
    worldgen::Cell,
};
use alloc::vec::Vec;
use core::mem::replace;

/// Где растут травы, где чайник и стол: столбцы от середины сцены.
pub(crate) const HERBS: [i32; 3] = [-12, -5, 20];
pub(crate) const KETTLE: i32 = 12;
pub(crate) const TABLE: i32 = 5;
/// Травку берут лапой, когда пробегают не дальше стольких точек.
const PICKS: f64 = 15.0;
/// Сколько раз отпить, подпрыгнуть и что спросить.
pub(super) const SIPS: u8 = 3;
pub(super) const JUMPS: u8 = 3;
pub(super) const ASKS: [&str; 2] = ["Как тебя зовут?", "Нет, это я спрашиваю!"];
/// Тень приходит с дальнего края сцены, и место у неё — напротив котика. Точек от середины стола и точек в секунду.
const COMES: f64 = 336.0;
const SEAT: f64 = 30.0;
const PACE: f64 = 74.0;
/// Повторяет она через столько секунд и не отходит от стола дальше стольких точек.
const LATE: f64 = 0.8;
const ROOM: f64 = 190.0;
/// Прыжок — это выше стольких точек над тем, где стоят.
const HOP: f64 = 9.0;
/// Чашку держат у мордочки столько секунд.
pub const SIP: f64 = 0.9;
/// Дальше стольких точек от своего места она ещё не за столом.
const SEATED: f64 = 2.0;
/// Последние слова дослушали — ещё столько секунд на неё смотрят.
const LISTEN: f64 = 4.5;
/// Как быстро на сцене темнеет, пока тень идёт к столу: долей суток в секунду, и до какой.
const DUSK: f64 = 0.02;
const EVENING: f64 = 0.625;
/// Как ярко светит костёр под чайником и фонарик на столе.
const HEARTH: f64 = 0.6;
const CANDLE: f64 = 0.55;

/// Где котик был мгновение назад: его место от середины стола, насколько он выше земли и куда смотрел.
#[derive(Clone, Copy, Debug, Default, PartialEq, State)]
struct Step {
    at: Vec2,
    facing: i32,
}

/// Гостья. Она тень: идёт, стоит и прыгает, как котик, только чуть позже и с другой стороны стола.
#[derive(Clone, Copy, Debug, Default, PartialEq, State)]
pub struct Visitor {
    pub at: Vec2,
    pub facing: i32,
    /// Фаза шага.
    pub stride: f64,
    pub is_flying: bool,
    /// Сколько секунд ей ещё держать чашку у мордочки.
    pub cup: f64,
}

/// Чаепитие: какие травы уже в сумке, кто пьёт и за кем повторяют.
#[derive(Clone, Debug, Default, State)]
pub struct Party {
    /// По биту на травку.
    picked: u8,
    /// Сколько секунд котику держать чашку и через сколько тень сделает то же.
    pub cup: f64,
    echo: f64,
    pub shade: Option<Visitor>,
    trail: Vec<Step>,
}

impl Party {
    pub fn has(&self, herb: usize) -> bool {
        self.picked >> herb & 1 == 1
    }

    pub(super) fn picked(&self) -> i32 {
        self.picked.count_ones() as i32
    }

    /// Пьют ли сейчас: вторую чашку поднимают, когда тень допила первую.
    fn is_drinking(&self) -> bool {
        self.cup > 0.0 || self.echo > 0.0 || self.shade.is_some_and(|shade| shade.cup > 0.0)
    }
}

impl Mission {
    /// Села ли гостья за стол.
    fn is_seated(&self) -> bool {
        let seat = self.on_stage(TABLE).x() + SEAT;
        let shade = self.act.tea.shade.as_ref();
        shade.is_some_and(|shade| (shade.at.x() - seat).abs() < SEATED)
    }

    pub(super) fn tea_hint(&self) -> Option<&'static str> {
        let waits = self.stage == 1 && !self.has(Sip) && !self.is_seated();
        waits.then_some("Не спугни! Она идёт к столу.")
    }
}

impl GameWorld {
    pub(super) fn tend_tea(&mut self) {
        self.pick_herbs();
        let Some(mission) = &self.mission else {
            return;
        };
        let (stage, table) = (mission.stage, mission.on_stage(TABLE));
        let hearth = mission.on_stage(KETTLE);
        self.light_stage([(table, CANDLE), (hearth, HEARTH)]);
        if stage == 0 {
            return;
        }
        let time = &mut self.clock.time;
        *time = move_toward(*time, EVENING, DUSK * STEP);
        self.welcome_shade(table);
        let Some(mission) = &self.mission else {
            return;
        };
        let act = &mission.act;
        if mission.is_open(Hush) && act.is_silent() && act.time >= LISTEN {
            self.complete(Hush);
        }
    }

    /// Пробежал по травке — она в сумке.
    fn pick_herbs(&mut self) {
        let here = self.hero.position;
        let Some(mission) = self.mission.as_mut().filter(|own| own.is_open(Herbs)) else {
            return;
        };
        let spots = HERBS.map(|aside| mission.on_stage(aside));
        let party = &mission.act.tea;
        let left = (0..).zip(spots).filter(|&(herb, _)| !party.has(herb));
        let mut left: Vec<(usize, Vec2)> = left.collect();
        let away = |at: Vec2| (at.x() - here.x()).abs();
        left.sort_by(|a, b| away(a.1).total_cmp(&away(b.1)));
        let is_near = |&(_, at): &(usize, Vec2)| {
            away(at) <= PICKS && (at.y() - here.y()).abs() <= 2.0 * PICKS
        };
        let near = left.first().copied().filter(is_near);
        // Стрелка ведёт к ближней из тех, что ещё растут.
        if let Some(&(_, at)) = left.get(usize::from(near.is_some())) {
            let (x, y) = cell_of(at);
            mission.lead_to(Herbs, Cell { x, y });
        }
        let Some((herb, at)) = near else {
            return;
        };
        mission.act.tea.picked |= 1 << herb;
        let count = mission.act.tea.picked();
        self.hear_from(at, Sound::Pickup, -6.0, 0.9 + 0.1 * f64::from(count));
        if count as usize == HERBS.len() {
            self.complete(Herbs);
        }
    }

    pub(super) fn brew_tea(&mut self) {
        let at = self.mission.as_ref().and_then(|own| own.place(Kettle));
        if let Some(at) = at {
            self.hear_from(at, Sound::LavaHiss, -14.0, 1.5);
        }
        self.complete(Kettle);
    }

    /// Отпить. Гостья ещё допивает или не дошла — чашка подождёт.
    pub(super) fn sip_tea(&mut self) {
        let Some(mission) = self.mission.as_mut().filter(|own| own.is_seated()) else {
            return;
        };
        let party = &mut mission.act.tea;
        if party.is_drinking() {
            return;
        }
        (party.cup, party.echo) = (SIP, LATE);
        self.hear(Sound::BirdSplash, -16.0, 1.5);
    }

    pub(super) fn ask_name(&mut self) {
        let Some(mission) = self.mission.as_mut().filter(|own| own.act.is_silent()) else {
            return;
        };
        let act = &mut mission.act;
        let words = ASKS[usize::from(act.count) % ASKS.len()];
        act.say(Role::Author, words, 0.0);
        act.say(Role::Shade, words, super::SPOKEN + 0.3);
        act.count += 1;
        let is_last = usize::from(act.count) == ASKS.len();
        self.hear(Sound::CatMeow, -12.0, 1.2);
        if is_last {
            self.complete(Riddle);
        }
    }

    /// Тень подходит к столу, а когда чай выпит — повторяет за котиком всё, что он делает.
    fn welcome_shade(&mut self, table: Vec2) {
        let (here, facing) = (self.hero.position, self.hero.facing);
        let Some(mission) = &mut self.mission else {
            return;
        };
        let (plays, late) = (mission.has(Sip), (LATE / STEP) as usize);
        let party = &mut mission.act.tea;
        let aside = (here.x() - table.x()).clamp(-ROOM, ROOM);
        party.trail.push(Step {
            at: Vec2::new(aside, (here.y() - table.y()).min(0.0)),
            facing,
        });
        let past = party.trail[party.trail.len().saturating_sub(late)];
        if party.trail.len() > late {
            party.trail.remove(0);
        }
        let shade = party.shade.get_or_insert(Visitor {
            at: table.offset(COMES, 0.0),
            facing: -1,
            ..Visitor::default()
        });
        let goal = if plays {
            table.offset(-past.at.x(), past.at.y())
        } else {
            table.offset(SEAT, 0.0)
        };
        let pace = if plays { 4.0 * PACE } else { PACE };
        let x = move_toward(shade.at.x(), goal.x(), pace * STEP);
        let step = x - shade.at.x();
        shade.at = Vec2::new(x, goal.y());
        let was_flying = replace(&mut shade.is_flying, goal.y() < table.y() - HOP);
        let has_landed = was_flying && !shade.is_flying;
        shade.stride = if step == 0.0 {
            0.0
        } else {
            shade.stride + step.abs() * 0.08
        };
        shade.facing = match step {
            _ if plays => -past.facing,
            step if step > 0.0 => 1,
            _ => -1,
        };
        shade.cup = (shade.cup - STEP).max(0.0);
        party.cup = (party.cup - STEP).max(0.0);
        let is_her_turn = party.echo > 0.0 && party.echo <= STEP;
        party.echo = (party.echo - STEP).max(0.0);
        if is_her_turn {
            shade.cup = SIP;
            let at = shade.at;
            self.hear_from(at, Sound::BirdSplash, -16.0, 1.2);
            self.count_deed(Sip, SIPS);
        } else if has_landed {
            self.count_deed(Mirror, JUMPS);
        }
    }

    /// Гостья сделала то же, что и котик: ещё раз из стольких.
    fn count_deed(&mut self, station: Station, need: u8) {
        let Some(mission) = self.mission.as_mut().filter(|own| own.is_open(station)) else {
            return;
        };
        mission.act.count += 1;
        if mission.act.count >= need {
            self.complete(station);
        }
    }
}
