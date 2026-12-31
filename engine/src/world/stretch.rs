//! Мурра потягивается во сне (docs/adr/0039-answer-me.md, тридцать седьмой проход). Последнее письмо сложено, и котик знает,
//! что живёт на боку у спящей кошки. С того утра раз в несколько дней она потягивается: снизу мурлычет, земля приподнимается
//! и опускается, а деревья кланяются одно за другим. Когда — решает мир, и у друзей это одно утро, а как это выглядит, рисует
//! экран: [`bow`] и engine/client/src/scene/stretch.rs.
//!
//! Клеток, вещей и котиков это не трогает, разбудить её нельзя, и рыбок за это нет. На Godot она спит тихо, и сверки с ней
//! включают [`GameWorld::bell_only`].

use super::{GameWorld, STEP};
use crate::{hero::Hero, math::sin, sound::Sound, state::State, yard};
use core::{f64::consts::TAU, ops::Range};

/// Столько секунд проходит от первого дерева до последнего листика.
const STRETCH: f64 = 5.0;
/// Потягивается она раз в столько дней.
const EVERY: i64 = 4;
/// Утро: до ночи осталось столько секунд. Котик уже встал, а далеко ещё не ушёл.
const MORNING: Range<f64> = 130.0..250.0;
/// Столько секунд подряд должно быть тихо: только открыл игру — сперва осмотрится.
const QUIET: f64 = 8.0;
/// За столько секунд дерево кланяется и встаёт, за столько его крона качнулась бы туда и обратно, и на столько точек она
/// клонится.
const BOWS: f64 = 1.6;
const SWING: f64 = 1.2;
const BEND: f64 = 6.0;

/// Поля раздела игры: с какого дня она потянется снова и сколько раз уже потягивалась.
const NEXT: &str = "murra_stretch";
const COUNT: &str = "murra_stretches";

/// Кто это, говорят один раз.
const FIRST: &str = "Деревья кланяются одно за другим. Это Мурра потягивается во сне!";
/// А что об этом думает Пушок — каждый раз, по кругу: его крыльцо на самой верхушке.
const QUOTES: [&str; 4] = [
    "Ой! Дерево поклонилось вместе со мной. Мурра потягивается!",
    "Опять потягушки! Держись за ветку, а лучше — за меня.",
    "Потянулась и спит дальше. Вот бы и мне так!",
    "Я как раз наливал молоко… Ну вот, теперь тут лужа.",
];

/// Все слова о том, как она потягивается.
pub fn words() -> impl Iterator<Item = &'static str> {
    core::iter::once(FIRST).chain(QUOTES)
}

/// Как Мурра спит под этим краем.
#[derive(Clone, Copy, Debug, Default, State)]
pub struct Murra {
    /// Сколько секунд подряд тихо и есть кому смотреть.
    quiet: f64,
    /// Сколько секунд она потягивается. `None` — спит спокойно.
    pub stretch: Option<f64>,
}

/// На сколько точек клонится крона через столько секунд после того, как её догнала волна: сперва туда, куда волна бежит,
/// потом назад.
pub fn bow(age: f64) -> f64 {
    if !(0.0..BOWS).contains(&age) {
        return 0.0;
    }
    BEND * (1.0 - age / BOWS) * sin(TAU * age / SWING)
}

impl GameWorld {
    /// Последнее письмо сложили: завтра утром она потянется в первый раз.
    pub(super) fn await_stretch(&mut self) {
        if self.letter_news().is_cat && self.tally(NEXT) == 0 {
            self.set_game(NEXT, (self.clock.day + 1).into());
        }
    }

    pub(super) fn step_murra(&mut self) {
        if let Some(age) = self.murra.stretch {
            let age = age + STEP;
            self.murra.stretch = (age < STRETCH).then_some(age);
        } else if !self.is_stretch_time() {
            self.murra.quiet = 0.0;
        } else {
            self.murra.quiet += STEP;
            if self.murra.quiet >= QUIET {
                self.stretch_murra();
            }
        }
    }

    fn stretch_murra(&mut self) {
        self.murra = Murra {
            quiet: 0.0,
            stretch: Some(0.0),
        };
        self.set_game(NEXT, (self.clock.day + EVERY).into());
        for ear in self.ears() {
            ear.hear(Sound::KnockPurr, -3.0, 0.7);
        }
        let count = self.tally(COUNT).max(0);
        self.set_game(COUNT, (count + 1).into());
        if count == 0 {
            self.recite_all(FIRST);
        }
        if yard::visible(self) {
            let quote = QUOTES[count as usize % QUOTES.len()];
            self.neighbour.speak(quote.into(), None);
        }
    }

    /// Который раз она потянулась, если радисты об этом ещё не говорили. Пока земля качается, они молчат.
    pub(super) fn stretch_news(&self) -> Option<i64> {
        let count = self.tally(COUNT);
        let is_new = self.murra.stretch.is_none() && self.aerial.has_missed_stretch(count);
        is_new.then_some(count)
    }

    /// Утро, срок вышел, вокруг спокойно и тихо, а увидеть есть кому.
    fn is_stretch_time(&self) -> bool {
        let is_morning = MORNING.contains(&self.clock.until_night());
        if !is_morning || self.clock.day < self.tally(NEXT) || !self.letter_news().is_cat {
            return false;
        }
        let is_quiet = !self.knock.is_ringing()
            && self.song_at().is_none()
            && !self.afar.horn.is_on()
            && !self.afar.theater.is_on();
        let sees = |cat: &Hero| cat.is_outside() && cat.nap.is_none() && !self.is_far_below(cat);
        self.has_saga()
            && !self.bell_only
            && !self.is_abandoned()
            && self.is_peaceful()
            && is_quiet
            && self.cats().any(sees)
    }
}
