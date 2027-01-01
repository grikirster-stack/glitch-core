//! Двойник с именем ночью дома (docs/adr/0039-answer-me.md, глава 5, «Имя для двойника»). Раньше он выходил вместе с другими
//! тенями, прикидывался котиком и кусался: своего у него ничего не было. Дали ему имя в новом мире — и с тенями он больше не
//! ходит, а заглядывает в гости. Идёт за котиком хвостиком, под взглядом по старой привычке замирает, на перекличке отзывается
//! сам, а на рассвете уходит.
//!
//! Никого он не трогает, и его не тронуть: маяки, звёздочки и налёт его не видят. Как ему дали имя — в `cradle::twin`, слова — в
//! [`crate::cradle::twin`].

use super::{cradle::TwinShow, GameWorld, Speech, STEP};
use crate::{
    body::{cell_of, center, TILE},
    catalog::balance::DOPPEL_GAZE_PX,
    cradle::twin as words,
    hero::Hero,
    math::Vec2,
    sound::Sound,
    state::State,
};
use alloc::string::String;
use core::{mem::take, ops::RangeInclusive};

/// Стемнело — и через столько секунд он приходит, за столько клеток за спиной у котика.
const COMES: f64 = 6.0;
const BEHIND: RangeInclusive<i32> = 7..=11;
/// Идёт с такой скоростью: чуть медленнее котика.
const WALKS: f64 = 118.0;
/// Хвостиком идёт, когда котик отошёл дальше первого, и встаёт ближе второго.
const TAIL: (f64, f64) = (72.0, 34.0);
/// Котик дальше этого или выше и ниже стольких пикселей — отстал. Столько секунд не может дойти — выходит из темноты рядом.
const LOST: f64 = 430.0;
const LEVEL: f64 = 5.0 * TILE;
/// Ближе этого он здоровается, даже если под взглядом замер.
const GREETS: f64 = 120.0;
const WAITS: f64 = 1.2;
/// Столько секунд он выходит из темноты и тает в ней.
const FADES: f64 = 0.6;
/// Рот он открывает, пока облачко новое.
const SPEAKS: f64 = 1.6;
/// Середина его тела выше лапок.
const MIDDLE: f64 = 11.0;

/// Двойник, пока он в гостях.
#[derive(Clone, Debug, PartialEq, State)]
struct Guest {
    /// Точка под лапками и куда он смотрит.
    at: Vec2,
    facing: i32,
    is_frozen: bool,
    walks: bool,
    time: f64,
    /// Насколько его видно: от нуля до единицы.
    share: f64,
    /// Сколько секунд он не может дойти до котика.
    stuck: f64,
    /// Поздоровался, отозвался на этой перекличке, собрался домой.
    is_greeted: bool,
    has_answered: bool,
    leaves: bool,
    speech: Option<String>,
    age: f64,
}

/// Ночные гостины двойника.
#[derive(Clone, Debug, Default, PartialEq, State)]
pub(super) struct Visits {
    guest: Option<Guest>,
    /// Сколько секунд его уже ждут.
    wait: f64,
}

/// Сколько секунд висит облачко: чтобы ребёнок успел прочитать.
fn lasts(line: &str) -> f64 {
    1.8 + 0.06 * line.chars().count() as f64
}

fn side(gap: f64) -> i32 {
    if gap < 0.0 {
        -1
    } else {
        1
    }
}

impl Guest {
    fn at(at: Vec2, facing: i32) -> Self {
        Self {
            at,
            facing,
            is_frozen: false,
            walks: false,
            time: 0.0,
            share: 0.0,
            stuck: 0.0,
            is_greeted: false,
            has_answered: false,
            leaves: false,
            speech: None,
            age: 0.0,
        }
    }

    fn say(&mut self, line: String) {
        (self.speech, self.age) = (Some(line), 0.0);
    }

    fn breathe(&mut self) {
        self.time += STEP;
        self.age += STEP;
        if self
            .speech
            .as_ref()
            .is_some_and(|line| self.age >= lasts(line))
        {
            self.speech = None;
        }
    }
}

impl GameWorld {
    /// Есть ли у двойника имя. С ним он больше не выходит вместе с тенями.
    pub(super) fn is_twin_friend(&self) -> bool {
        !self.echo.song.twin.is_empty() && self.has_saga() && !self.bell_only
    }

    /// Смотрит ли хоть один котик на того, кто стоит в этой точке.
    pub(super) fn is_watched(&self, at: Vec2) -> bool {
        (0..self.players()).any(|who| {
            let hero = self.cat(who);
            let aside = at.x() - hero.position.x();
            let is_near = at.distance_to(hero.position) < DOPPEL_GAZE_PX;
            let is_turned = aside.abs() > 4.0 && side(aside) != hero.facing;
            let is_away = hero.is_dead() || hero.indoors || self.is_engrossed(who);
            is_near && !is_turned && !is_away && self.in_sight(cell_of(at), cell_of(hero.position))
        })
    }

    /// Двойник, которого сейчас видно: на поляне нового мира или дома.
    pub fn twin(&self) -> Option<TwinShow> {
        if let Some(cradle) = &self.cradle {
            return cradle.twin(self.host_place(super::Host::Twin));
        }
        let guest = self.visits.guest.as_ref()?;
        Some(TwinShow {
            at: guest.at,
            facing: guest.facing,
            is_frozen: guest.is_frozen,
            walks: guest.walks,
            time: guest.time,
            share: guest.share,
            speaks: guest.speech.is_some() && guest.age < SPEAKS,
        })
    }

    /// Что он говорит дома.
    pub fn twin_speech(&self) -> Option<(Vec2, Speech)> {
        let guest = self.visits.guest.as_ref()?;
        let text = guest.speech.as_ref()?;
        let speech = Speech {
            text: text.clone(),
            age: guest.age,
            left: lasts(text) - guest.age,
        };
        Some((guest.at, speech))
    }

    /// Шаг гостя.
    pub(super) fn tend_visits(&mut self) {
        if !self.is_twin_friend() {
            return;
        }
        match take(&mut self.visits.guest) {
            Some(mut guest) => {
                if self.step_visitor(&mut guest) {
                    self.visits.guest = Some(guest);
                }
            }
            None => self.await_visitor(),
        }
    }

    /// К кому он идёт: ближайший котик под открытым небом.
    fn twin_host(&self, at: Vec2) -> Option<&Hero> {
        let who = self.cat_near(at, |hero| hero.is_outside() && !self.is_far_below(hero))?;
        Some(self.cat(who))
    }

    /// Темно, а его ещё нет.
    fn await_visitor(&mut self) {
        let host = self.twin_host(self.spawn).filter(|_| self.clock.is_night());
        let spot = host.and_then(|hero| Some((self.dark_spot(hero)?, hero.position.x())));
        let Some((at, hero)) = spot else {
            self.visits.wait = 0.0;
            return;
        };
        self.visits.wait += STEP;
        if self.visits.wait >= COMES {
            self.visits = Visits {
                guest: Some(Guest::at(at, side(hero - at.x()))),
                wait: 0.0,
            };
        }
    }

    /// Откуда он выйдет: земля за спиной у котика, а нет её там — перед ним.
    fn dark_spot(&self, hero: &Hero) -> Option<Vec2> {
        let (column, row) = cell_of(hero.position.offset(0.0, MIDDLE + 2.0));
        let sides = [-hero.facing, hero.facing].into_iter();
        let mut columns = sides.flat_map(|side| BEHIND.map(move |far| column + side * far));
        columns.find_map(|x| {
            let floor = self.pal_floor(x, row)?;
            Some(Vec2::new(center((x, 0)).x(), f64::from(floor) * TILE))
        })
    }

    /// `false` — он ушёл.
    fn step_visitor(&mut self, guest: &mut Guest) -> bool {
        guest.breathe();
        guest.at = self.paws_down(guest.at);
        let is_dark = self.clock.is_night();
        let host = self.twin_host(guest.at).map(|hero| hero.position);
        if !is_dark && !guest.leaves {
            guest.leaves = true;
            guest.say(words::DAWN.into());
        }
        let is_over = guest.leaves && guest.speech.is_none();
        let Some(host) = host.filter(|_| !is_over) else {
            // Светает, или все ушли под землю и спать: до следующего раза.
            (guest.walks, guest.is_frozen) = (false, false);
            guest.share -= STEP / FADES;
            return guest.share > 0.0;
        };
        guest.share = (guest.share + STEP / FADES).min(1.0);
        self.answer_muster(guest);
        let middle = guest.at.offset(0.0, -MIDDLE);
        let (gap, above) = (host.x() - guest.at.x(), host.y() - middle.y());
        let is_shown = guest.share >= 1.0 && gap.abs() < GREETS && above.abs() < LEVEL;
        if is_shown && !guest.is_greeted {
            guest.is_greeted = true;
            let name = self.echo.song.twin_title().unwrap_or_default();
            let night = usize::try_from(self.clock.day).unwrap_or(0);
            guest.say(words::visits(&name, night));
            self.hear_from(middle, Sound::CatMeow, -12.0, 0.85..=0.95);
        }
        guest.is_frozen = self.is_watched(middle);
        let goes = gap.abs() > if guest.walks { TAIL.1 } else { TAIL.0 };
        guest.walks = goes && !guest.is_frozen && !guest.leaves;
        let is_lost = gap.abs() > LOST || above.abs() > LEVEL;
        let mut is_stuck = is_lost && !guest.is_frozen;
        if guest.walks {
            guest.facing = side(gap);
            match self.pal_step(guest.at, guest.facing, WALKS * STEP) {
                Some(at) => guest.at = at,
                None => (guest.walks, is_stuck) = (false, true),
            }
        } else if !guest.is_frozen {
            guest.facing = side(gap);
        }
        guest.stuck = if is_stuck { guest.stuck + STEP } else { 0.0 };
        if guest.stuck >= WAITS {
            self.reappear(guest);
        }
        true
    }

    /// Отстал или упёрся в стену: тает и выходит из темноты рядом с котиком.
    fn reappear(&self, guest: &mut Guest) {
        guest.stuck = 0.0;
        let Some(hero) = self.twin_host(guest.at) else {
            return;
        };
        if let Some(at) = self.dark_spot(hero) {
            guest.facing = side(hero.position.x() - at.x());
            (guest.at, guest.share) = (at, 0.0);
        }
    }

    /// Котики зовут друг друга — и он отзывается.
    fn answer_muster(&mut self, guest: &mut Guest) {
        let is_called = self.roll_call > 0.0;
        if is_called && !guest.has_answered {
            let name = self.echo.song.twin_title().unwrap_or_default();
            guest.say(words::answers(&name));
            self.hear_from(guest.at, Sound::CatMeow, -10.0, 0.85..=0.95);
        }
        guest.has_answered = is_called;
    }
}
