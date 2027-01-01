//! Вечер в новом мире (docs/adr/0039-answer-me.md, глава 5, «Первый вечер»). Утро тут не кончалось: стучал котёнок оттого, что ему было
//! темно и одному, и темноты он не звал. Построена первая дача — и есть кому зажечь окошко. Цветок поёт на ночь все имена, и, пока он
//! поёт, солнце садится. Споёт ещё раз — наступит утро.
//!
//! Ночных гостей нет и в темноте: солнце здесь просто стоит в другом месте, как на звёздах. Слова — в
//! [`crate::cradle::evening`].

use super::*;
use crate::{
    cradle::evening as words,
    echo::song::Promise,
    light::{Light, LightId, RADIUS, RADIUS_PER_POWER},
};

/// Где солнце останавливается вечером: окошки уже горят, а небо ещё синее.
const DUSK: f64 = 0.7;
/// Столько секунд оно садится и столько встаёт.
const SETS: f64 = 11.0;
const RISES: f64 = 7.0;
/// Огоньки на поляне загораются, когда солнце прошло такую часть пути к вечеру, и гаснут на такой же части пути к утру.
const LIT: f64 = 0.7;
/// Сила света у цветка и у огонька над каждым из семёрки, а ещё — насколько они выше лапок.
const FLOWER: (f64, f64) = (1.0, 30.0);
const MEMBER: (f64, f64) = (0.45, 38.0);
/// После заката котёнок молчит столько секунд: сперва смотрят на небо.
const HUSH: f64 = 1.5;
/// Облачко котёнка видно тому, кто к нему не дальше.
const NEAR: f64 = 190.0;
/// Кто подошёл к даче ближе, того друг видит в окошко.
const WINDOW: f64 = 96.0;

/// Что наступит, если попросить цветок спеть.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Hour {
    Evening,
    Morning,
}

/// Солнце нового мира и слова первого вечера.
#[derive(Clone, Debug, Default, PartialEq, State)]
pub(super) struct Evening {
    /// Куда солнце идёт: к вечеру или к утру.
    is_dark: bool,
    /// Докуда оно дошло: ноль — утро, единица — вечер, двойка — следующее утро.
    sun: f64,
    /// Сколько раз тут уже темнело.
    count: u32,
    /// Сколько слов первого вечера котёнок ещё не сказал и сколько секунд он молчит.
    left: u8,
    hush: f64,
    /// Кто из друзей в этот вечер уже пожелал спокойной ночи: биты по порядку дач.
    greeted: u32,
    lamps: Vec<LightId>,
}

impl Evening {
    pub fn read(file: &Variant) -> Self {
        let is_dark = file.flag("dark", false);
        Self {
            is_dark,
            sun: f64::from(u8::from(is_dark)),
            count: file.int("evenings", 0).try_into().unwrap_or(0),
            left: file.int("untold", 0).clamp(0, words::TOLD.into()) as u8,
            greeted: file.int("greeted", 0).try_into().unwrap_or(0),
            ..Self::default()
        }
    }

    pub fn save(&self, file: &mut Variant) {
        if self.count > 0 {
            file.set("evenings", i64::from(self.count));
        }
        if self.is_dark {
            file.set("dark", true);
        }
        if self.left > 0 {
            file.set("untold", i64::from(self.left));
        }
        if self.greeted != 0 {
            file.set("greeted", i64::from(self.greeted));
        }
    }

    fn is_moving(&self) -> bool {
        self.sun != f64::from(u8::from(self.is_dark))
    }

    fn walk(&mut self) {
        self.sun += STEP / if self.is_dark { SETS } else { RISES };
        if self.is_dark {
            self.sun = self.sun.min(1.0);
        } else if self.sun >= 2.0 {
            self.sun = 0.0;
        }
    }

    /// Доля суток, где стоит солнце. К вечеру оно идёт через полдень, а к утру — через ночь.
    pub fn sun(&self) -> f64 {
        let (from, to, share) = if self.sun <= 1.0 {
            (DAWN, DUSK, self.sun)
        } else {
            (DUSK, 1.0 + DAWN, self.sun - 1.0)
        };
        let share = share * share * (3.0 - 2.0 * share);
        (from + (to - from) * share) % 1.0
    }
}

impl Cradle {
    /// Темно: горят окошки, огоньки и звёзды.
    pub fn is_dark(&self) -> bool {
        (LIT..1.0 + LIT).contains(&self.evening.sun)
    }

    /// Что наступит, если попросить цветок спеть. `None` — ничего: дач ещё нет, и зажечь окошко некому, или солнце уже в пути.
    pub fn next_hour(&self) -> Option<Hour> {
        let is_ready = self.homes.built() > 0 && !self.evening.is_moving();
        is_ready.then_some(if self.evening.is_dark {
            Hour::Morning
        } else {
            Hour::Evening
        })
    }

    /// Солнце село и стоит, а слова первого вечера котёнок уже сказал.
    pub(super) fn is_evening(&self) -> bool {
        let evening = &self.evening;
        evening.is_dark && !evening.is_moving() && evening.left == 0
    }

    /// Вечера тут ещё не было, а окошко для него уже есть.
    pub fn longs_for_evening(&self) -> bool {
        self.evening.count == 0 && self.homes.built() > 0
    }

    /// Идёт самый первый вечер, а в окошки к соседям ещё никто не заглянул.
    pub fn is_first_evening(&self) -> bool {
        let evening = &self.evening;
        let is_set = evening.is_dark && !evening.is_moving();
        is_set && evening.count == 1 && evening.greeted == 0
    }

    /// Цветок поёт, и солнце идёт: песню не обрывают.
    pub(super) fn is_lulling(&self) -> bool {
        self.evening.is_moving() && !self.chant.is_silent()
    }
}

impl GameWorld {
    /// Цветок запел — и солнце пошло.
    pub(super) fn turn_day(&mut self) {
        let Some(cradle) = &mut self.cradle else {
            return;
        };
        if cradle.next_hour().is_none() {
            return;
        }
        // К ночи все собираются на поляне: и котёнок, который радовался своему рисунку.
        cradle.proud = None;
        cradle.bedtime.wake();
        let is_first = cradle.longs_for_evening();
        let evening = &mut cradle.evening;
        evening.is_dark = !evening.is_dark;
        evening.count += u32::from(evening.is_dark);
        evening.greeted = 0;
        let line = match evening.is_dark {
            true if is_first => words::FIRST,
            true => words::DUSK,
            false => words::DAWN,
        };
        if is_first {
            evening.left = words::TOLD;
            self.jot_all(Memo::Story(StoryStep::CradleEvening));
        }
        self.recite_all(line);
    }

    /// Шаг вечера: солнце, огоньки на поляне и то, что котёнок говорит в самый первый раз.
    pub(super) fn tend_evening(&mut self) {
        let Some(cradle) = &mut self.cradle else {
            return;
        };
        if cradle.evening.is_moving() {
            cradle.evening.walk();
            self.clock.held = self.cradle_sun();
        }
        self.light_glade();
        self.tell_first_evening();
        self.greet_from_window();
        self.keep_promise_in_mind();
    }

    /// Слова первого вечера прозвучали, а в них и обещание: дома котёнок теперь отзывается на стук.
    fn keep_promise_in_mind(&mut self) {
        let Some(Cradle { evening, .. }) = &self.cradle else {
            return;
        };
        let is_said = evening.count > 0 && evening.left == 0;
        if is_said && self.echo.song.promise == Promise::Unsaid {
            self.echo.song.promise = Promise::Given;
        }
    }

    fn light_glade(&mut self) {
        let Some(cradle) = &mut self.cradle else {
            return;
        };
        let is_dark = cradle.is_dark();
        if is_dark != cradle.evening.lamps.is_empty() {
            return;
        }
        for lamp in core::mem::take(&mut cradle.evening.lamps) {
            self.lights.remove(lamp);
        }
        if !is_dark {
            return;
        }
        let members = (0..SEATS.len() as u8).map(|seat| (Host::Seat(seat), MEMBER));
        let places = [(Host::Flower, FLOWER)].into_iter().chain(members);
        let lamps: Vec<Light> = places
            .map(|(who, (power, up))| {
                let Vec2 { x, y } = self.host_place(who).offset(0.0, -up);
                let radius = RADIUS + RADIUS_PER_POWER * power;
                Light {
                    x,
                    y,
                    radius,
                    power,
                }
            })
            .collect();
        let lamps = lamps.into_iter().map(|light| self.lights.add(light));
        let lamps = lamps.collect();
        if let Some(cradle) = &mut self.cradle {
            cradle.evening.lamps = lamps;
        }
    }

    /// Первый вечер: котёнок смотрит на окошки и говорит сам. Слова ждут, пока он на поляне, а рядом есть кому их услышать.
    fn tell_first_evening(&mut self) {
        let kitten = self.host_place(Host::Kitten);
        let is_near = |hero: &crate::hero::Hero| hero.position.distance_to(kitten) < NEAR;
        let is_heard = self.kitten_isle().is_none() && self.cats().any(is_near);
        let Some(cradle) = &mut self.cradle else {
            return;
        };
        let homes = cradle.homes.built();
        let is_quiet = cradle.speech.is_none() && cradle.chant.is_silent();
        let evening = &mut cradle.evening;
        let is_over = evening.left == 0 || !evening.is_dark || evening.is_moving();
        if is_over || !is_heard || !is_quiet {
            evening.hush = 0.0;
            return;
        }
        evening.hush += STEP;
        if evening.hush < HUSH {
            return;
        }
        let line = words::first(homes, words::TOLD - evening.left);
        (evening.left, evening.hush) = (evening.left - 1, 0.0);
        cradle.say(Host::Kitten, line.into());
        self.hear_from(kitten, Sound::CatMeow, -12.0, 1.35..=1.5);
    }

    /// Котик идёт вечером мимо дачи, и друг желает ему спокойной ночи сам: раз за вечер, а имя его тихонько поёт.
    fn greet_from_window(&mut self) {
        let Some(cradle) = &self.cradle else {
            return;
        };
        let evening = &cradle.evening;
        let is_quiet = cradle.speech.is_none() && cradle.chant.is_silent();
        if !evening.is_dark || evening.is_moving() || !is_quiet {
            return;
        }
        let homes = (0..).zip(&cradle.homes.list);
        let mut awake = homes.filter(|(i, home)| home.is_built && evening.greeted >> i & 1 == 0);
        let found = awake.find_map(|(i, home)| {
            let at = self.friend_place(i);
            let sees = |hero: &crate::hero::Hero| {
                !hero.is_dead() && hero.position.distance_to(at) < WINDOW
            };
            let is_seen = self.cats().any(sees);
            is_seen.then(|| (i, at, home.name, home.temper.good_night()))
        });
        let (Some((i, at, name, line)), Some(cradle)) = (found, &mut self.cradle) else {
            return;
        };
        cradle.evening.greeted |= 1 << i;
        cradle.chant = Chant::new(name.notes().to_vec(), Shape::Grove, at, false);
        cradle.say(Host::Friend(i), line.into());
    }
}
