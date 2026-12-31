//! Гость во сне (scripts/world/star_echo.gd): в первую спокойную ночь после третьего имени он прилетает в кресле,
//! поёт имя рощи и слышит, как ему отвечает новая вещь. После пятого и седьмого имён — снова, и уже с цветами.

use super::super::{GameWorld, Memo, StoryStep, STEP};
use crate::{
    body::cell_of,
    catalog::balance::{NIGHT_END, NIGHT_START},
    echo::{chant::Chant, song::title, song::Shape},
    math::Vec2,
    state::State,
    worldgen::Cell,
};
use alloc::format;

/// Доли ночи: раньше первой он не прилетает — отряд ниндзя приходит с первой её секундой. После второй прилетает и
/// при ниндзя: они не отстают от котика до рассвета.
const FROM: f64 = 0.03;
const TILL: f64 = 0.7;
/// Заколдованный ниндзя ближе этого мешает слушать.
const NINJA_NEAR: f64 = 480.0;
/// Глубже стольких клеток под травой Гость не прилетает.
const DEEP: i32 = 2;
/// Где он появляется, через сколько секунд запоёт и сколько всего гостит.
const APPEARS: (f64, f64) = (112.0, -24.0);
const SINGS: f64 = 1.7;
const STAYS: f64 = 8.0;
/// Плывёт с такой скоростью. Котик ушёл дальше этого — сна не вышло.
const SPEED: f64 = 9.0;
const LOST: f64 = 250.0;

/// Сон, который котик видит сейчас.
#[derive(Clone, Debug, Default, State)]
pub(super) struct Guest {
    /// Сколько секунд он идёт и после скольких имён.
    pub time: f64,
    pub stage: i64,
    pub at: Vec2,
    /// Плывёт вправо или влево.
    pub side: f64,
    /// Откуда он запел. `None` — ещё молчит.
    pub source: Option<Vec2>,
}

impl GameWorld {
    /// Сну не место под звёздочками ниндзя: Гость подождёт, пока их расколдуют или от них уйдут.
    fn is_noisy(&self) -> bool {
        let since = self.clock.time - NIGHT_START;
        let since = if since < 0.0 { since + 1.0 } else { since };
        let share = since / (1.0 - NIGHT_START + NIGHT_END);
        if share < FROM {
            return true;
        }
        let hero = self.hero.position;
        let mut ninjas = self.ninjas.iter().filter(|ninja| ninja.is_spelled());
        share < TILL && ninjas.any(|ninja| ninja.position.distance_to(hero) < NINJA_NEAR)
    }

    /// Поют у лапы или на пианино, примеряют имя.
    fn is_choir_busy(&self) -> bool {
        let singer = &self.singer;
        !singer.chant.is_silent() || singer.piano.is_some() || singer.trial.is_some()
    }

    pub(super) fn step_guest(&mut self) {
        let Some(mut guest) = self.singer.guest.take().or_else(|| self.meet_guest()) else {
            return;
        };
        guest.time += STEP;
        guest.at = guest.at.offset(STEP * SPEED * guest.side, 0.0);
        if guest.source.is_none() && guest.time >= SINGS {
            let is_lost = self.hero.position.distance_squared_to(guest.at) > LOST * LOST;
            if self.is_choir_busy() || is_lost {
                return;
            }
            guest.source = Some(guest.at);
            self.hear_guest(guest.at);
        }
        if let Some(source) = guest.source {
            self.answer_guest(&guest, source);
        }
        if guest.time <= STAYS {
            self.singer.guest = Some(guest);
        }
    }

    /// Пора ли ему прилететь. Ушёл котик домой до песни или начался налёт — сон ещё можно застать.
    fn meet_guest(&self) -> Option<Guest> {
        let count = self.echo.song.words.len();
        let stage = match count {
            0 | 1 => return None,
            2 | 3 => 3,
            4 | 5 => 5,
            _ => 7,
        };
        let is_seen = self.singer.dream >= stage || !self.clock.is_night();
        let hero = self.hero.position;
        let (x, y) = cell_of(hero);
        let is_deep = self.is_in_mine(Cell { x, y }, DEEP);
        if is_seen
            || self.rainbow.concert.is_some()
            || self.is_choir_busy()
            || self.is_noisy()
            || is_deep
        {
            return None;
        }
        let paw = self.echo.shore.map_or(0.0, |shore| shore.at().x());
        let side = if paw < hero.x() { -1.0 } else { 1.0 };
        Some(Guest {
            stage,
            at: hero.offset(APPEARS.0 * side, APPEARS.1),
            side,
            ..Guest::default()
        })
    }

    fn hear_guest(&mut self, at: Vec2) {
        let song = &self.echo.song;
        let tune = song.tune(song.color);
        let latest = song.words.last().map(|word| title(&word.notes));
        self.said.push(format!(
            "Гость во сне: «{}… Там у вещей не было имён. Теперь они зовут друг друга. {}!»",
            title(&tune),
            latest.unwrap_or_default(),
        ));
        self.singer.sing(tune, Shape::Grove, at, false);
    }

    /// Последняя названная вещь впервые отвечает самой роще. Дослушал её — сон запомнился.
    fn answer_guest(&mut self, guest: &Guest, source: Vec2) {
        let singer = &mut self.singer;
        let chant = &singer.chant;
        if chant.source != source || singer.dream >= guest.stage || !chant.is_silent() {
            return;
        }
        if chant.replies {
            if chant.echo > 0.0 {
                singer.dream = guest.stage;
                self.jot(Memo::Story(StoryStep::StarDream));
            }
            return;
        }
        let Some(last) = self.echo.song.words.last() else {
            return;
        };
        singer.piano = None;
        singer.chant = Chant::reply(last.notes.clone(), last.shape, source);
    }
}
