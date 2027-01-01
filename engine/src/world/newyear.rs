//! Новый год. Двор встречает его с каждым, кто пришёл, и один раз: в сумерках колокольчик бьёт двенадцать, с каждым
//! ударом над котиком взлетает ракета, потом в небе загорается сам год, а снизу отвечают: там тоже праздник.
//!
//! Календарь у каждого свой, поэтому о том, что год наступил, говорит клиент: [`Command::NewYear`](super::Command). А
//! праздник не торопит (ADR-016): пришёл через неделю — двор ждал. Наград за него нет.

use super::{knock::Stage, GameWorld, STEP};
use crate::{
    canvas::{Canvas, Rect},
    catalog::Rgba,
    echo::{song::SCALE, tone},
    hero::Hero,
    knock::{Chime, Hit, CALL},
    math::{sin, Vec2},
    state::State,
};
use alloc::vec::Vec;

/// Удары: первый, сколько их и сколько секунд между ними.
const FIRST: f64 = 0.5;
const STRIKES: i32 = 12;
const PACE: f64 = 1.0;
/// Ракеты взлетают то слева, то справа от котика и с каждым ударом дальше, а с этого удара — сразу с обеих сторон.
const NEAR: f64 = 34.0;
const APART: f64 = 13.0;
const PAIRS: i32 = 6;
/// Когда загорается год, за сколько секунд он загорится весь и сколько ракет взлетает вместе с ним.
const YEAR: f64 = 13.5;
const SPREAD: f64 = 1.8;
const VOLLEY: i32 = 7;
const WIDE: f64 = 220.0;
/// Когда снизу отвечают и когда об этом говорят.
const REPLY: f64 = 17.5;
const TOLD: f64 = 19.5;
/// Год гаснет, и праздник кончился.
const FADES: f64 = 1.5;
const END: f64 = 27.0;
/// Год стоит в небе над котиком: на столько точек выше его лапок, а клетка цифры — столько точек.
const HIGH: f64 = 128.0;
const CELL: f64 = 8.0;
/// Цифры пять на семь клеток, старший бит слева.
const DIGITS: [[u8; 7]; 10] = [
    [14, 17, 19, 21, 25, 17, 14],
    [4, 12, 4, 4, 4, 4, 14],
    [14, 17, 1, 2, 4, 8, 31],
    [31, 2, 4, 2, 1, 17, 14],
    [2, 6, 10, 18, 31, 2, 2],
    [31, 16, 30, 1, 1, 17, 14],
    [6, 8, 16, 30, 17, 17, 14],
    [31, 1, 2, 4, 8, 8, 8],
    [14, 17, 17, 14, 17, 17, 14],
    [14, 17, 17, 15, 1, 2, 12],
];
const COLUMNS: usize = 5;

/// Какие годы бывают: у них четыре цифры.
const YEARS: core::ops::RangeInclusive<i64> = 2000..=9999;
/// Последний год, который здесь встретили. Поле раздела игры.
const MET: &str = "new_year";

const WAITS: &str = "С Новым годом! Как стемнеет, будет салют.";
const STRIKES_NOW: &str = "Бьёт двенадцать! Загадай желание — и с Новым годом!";
const REPLIED: &str = "Снизу ответили: тук, тук, ту-у-ук! Там тоже встречают Новый год.";

/// Слова праздника светятся золотом.
pub(super) fn ink(words: &str) -> Option<Rgba> {
    let is_ours = [WAITS, STRIKES_NOW, REPLIED].contains(&words);
    is_ours.then_some(Rgba::rgb(1.0, 0.85, 0.45))
}

/// Праздник одного мира.
#[derive(Clone, Copy, Debug, Default, State)]
pub struct NewYear {
    /// Год, который ждёт сумерек. Ноль — ждать нечего.
    pub(super) due: i64,
    show: Option<Show>,
}

#[derive(Clone, Copy, Debug, State)]
struct Show {
    /// Где стоял котик, когда начали бить.
    at: Vec2,
    time: f64,
}

impl GameWorld {
    /// Встретят ли здесь этот год. В главе, в мастерской, на звезде и в новом мире у котика свои дела.
    pub fn awaits_year(&self, year: i64) -> bool {
        let is_free =
            !self.is_workshop() && !self.is_story() && !self.is_beyond() && !self.on_paper;
        is_free && YEARS.contains(&year) && self.new_year.due < year && self.tally(MET) < year
    }

    /// У игрока наступил этот год.
    pub(super) fn call_new_year(&mut self, year: i64) -> bool {
        if !self.awaits_year(year) {
            return false;
        }
        self.new_year.due = year;
        if !self.is_awake_below() {
            self.tell_all(WAITS);
        }
        true
    }

    /// Где бьёт двенадцать. Тени и ниндзя в это время стоят и слушают, как [песню](Self::song_at).
    pub(super) fn new_year_at(&self) -> Option<Vec2> {
        self.new_year.show.map(|show| show.at)
    }

    /// Бьют часы, и год горит в небе: на небо больше ничего не вешают.
    pub fn is_saluting(&self) -> bool {
        self.new_year.show.is_some()
    }

    pub(super) fn step_new_year(&mut self) {
        let Some(mut show) = self.new_year.show else {
            return self.begin_new_year();
        };
        let before = show.time;
        show.time += STEP;
        let is_now = |moment: f64| (before..show.time).contains(&moment);
        for strike in (0..STRIKES).filter(|&n| is_now(FIRST + PACE * f64::from(n))) {
            let aside = NEAR + APART * f64::from(strike);
            for (parity, side) in [(0, -aside), (1, aside)] {
                if strike >= PAIRS || strike % 2 == parity {
                    self.light_up(show.at, side, strike + STRIKES * parity);
                }
            }
        }
        let gap = SPREAD / f64::from(VOLLEY - 1);
        for shot in (0..VOLLEY).filter(|&n| is_now(YEAR + gap * f64::from(n))) {
            let along = f64::from(shot) / f64::from(VOLLEY - 1) - 0.5;
            self.light_up(show.at, along * WIDE, 2 * STRIKES + shot);
        }
        if is_now(TOLD) && self.hears_below() {
            self.tell_all(REPLIED);
        }
        self.new_year.show = (show.time < END).then_some(show);
        if show.time >= END {
            let year = core::mem::take(&mut self.new_year.due);
            self.set_game(MET, year.into());
        }
    }

    /// Стемнело, вокруг спокойно, и кто-то из котиков не спит и вышел из шахты — начинаем над ним.
    fn begin_new_year(&mut self) {
        let is_time = self.new_year.due != 0 && self.is_awake_below();
        let is_quiet = !self.knock.is_ringing() && self.song_at().is_none() && self.is_peaceful();
        if !is_time || !is_quiet || self.is_abandoned() {
            return;
        }
        let sees_sky =
            |cat: &&Hero| cat.is_outside() && cat.nap.is_none() && !self.is_far_below(cat);
        let Some(at) = self.cats().find(sees_sky).map(|cat| cat.position) else {
            return;
        };
        self.new_year.show = Some(Show { at, time: 0.0 });
        self.start_chime(Chime::of(self.midnight(), false));
        self.tell_all(STRIKES_NOW);
    }

    /// Знают ли уже того, кто живёт внизу: до первого ответа он пусть останется загадкой.
    fn hears_below(&self) -> bool {
        self.knock.stage >= Stage::Answered && self.has_saga()
    }

    /// Двенадцать ударов, песенка колокольчиков с Большого дерева и позывной снизу.
    fn midnight(&self) -> Vec<Hit> {
        let mut score: Vec<Hit> = (0..STRIKES)
            .map(|n| Hit {
                at: FIRST + PACE * f64::from(n),
                rings: true,
                is_long: true,
                ..Hit::default()
            })
            .collect();
        let bells = self.bell_song().into_iter();
        let bells = bells.map(|hit| Hit {
            at: YEAR + hit.at,
            ..hit
        });
        score.extend(bells.filter(|hit| hit.at < REPLY - 0.5));
        if self.hears_below() {
            score.extend(CALL.map(|hit| Hit {
                at: REPLY + hit.at,
                rings: false,
                ..hit
            }));
        }
        score
    }

    /// Ракета в стороне от котика.
    fn light_up(&mut self, at: Vec2, aside: f64, shot: i32) {
        let look = self.new_year.due + 5 * i64::from(shot);
        let pitch = 0.9 + 0.04 * f64::from(shot % 5);
        self.firework(at.offset(aside, 0.0), look, pitch);
    }

    /// Год в небе. С «Меньше глитча» огоньки горят ровно.
    pub fn draw_new_year(&self, canvas: &mut Canvas, is_calm: bool) {
        let Some(show) = self.new_year.show.filter(|show| show.time >= YEAR) else {
            return;
        };
        let (age, left) = (show.time - YEAR, END - show.time);
        let year = self.new_year.due;
        let digits = [1000, 100, 10, 1].map(|share| (year / share % 10) as usize);
        let columns = digits.len() * (COLUMNS + 1) - 1;
        let corner = show.at.offset(-0.5 * CELL * columns as f64, -HIGH);
        for (n, digit) in digits.into_iter().enumerate() {
            for (row, bits) in DIGITS[digit].into_iter().enumerate() {
                for column in (0..COLUMNS).filter(|column| bits >> (COLUMNS - 1 - column) & 1 == 1)
                {
                    let column = n * (COLUMNS + 1) + column;
                    let along = column as f64 / columns as f64;
                    let lit = ((age - SPREAD * along) * 5.0).min(left / FADES);
                    let twinkle =
                        0.85 + 0.15 * sin(4.0 * age + 1.7 * column as f64 + 2.3 * row as f64);
                    let light = lit.clamp(0.0, 1.0) * if is_calm { 0.9 } else { twinkle };
                    if light <= 0.0 {
                        continue;
                    }
                    let turn = if is_calm { 0.0 } else { 0.12 * age };
                    let color = (along + turn) * SCALE.len() as f64;
                    let color = tone(SCALE[color as usize % SCALE.len()]);
                    let at = corner.offset(CELL * (column as f64 + 0.5), CELL * (row as f64 + 0.5));
                    let square =
                        |half: f32| Rect::new(at.x - half, at.y - half, 2.0 * half, 2.0 * half);
                    canvas.glow(square(11.0), color.alpha(0.55 * light));
                    canvas.rect(square(3.0), color.alpha(light));
                }
            }
        }
    }
}
