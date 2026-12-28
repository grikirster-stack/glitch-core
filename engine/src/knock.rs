//! Стук снизу: как он звучит и выглядит (scripts/entities/knock_fx.gd) и как его узнают в мигании лампы
//! (scripts/world/light_call.gd). Кто стучит, кому отвечают и что из этого выйдет — в [`crate::world`].
//!
//! Партитура — список ударов. Позывной — «соль, соль, до!»: два коротких и длинный. Звонит котик — его удары
//! ложатся в ту же партитуру, а замолчал — снизу повторяют их с теми же промежутками: там слушают и учатся.

use crate::{
    canvas::{Canvas, Rect},
    catalog::Rgba,
    math::{ease_out, floor, Vec2},
    state::State,
};
use alloc::vec::Vec;

/// Удар партитуры.
#[derive(Clone, Copy, Debug, PartialEq, State)]
pub struct Hit {
    pub at: f64,
    /// Звенит ли колокольчик и стучат ли снизу. Бывает и то и другое разом.
    pub rings: bool,
    pub knocks: bool,
    pub is_long: bool,
}

const fn hit(at: f64, is_long: bool) -> Hit {
    Hit {
        at,
        rings: true,
        knocks: true,
        is_long,
    }
}

/// «Я здесь, отзовись!»
pub const CALL: [Hit; 3] = [hit(0.0, false), hit(0.46, false), hit(0.92, true)];
/// Котик молчит столько секунд или ударил столько раз — снизу повторяют чуть погодя, а свой позывной, если он
/// нужен, стучат ещё позже.
const LISTEN: f64 = 1.0;
const TAPS: usize = 8;
const ECHO: f64 = 0.35;
const SIGN: f64 = 1.3;
/// Сколько секунд тускнеет удар, короткий и длинный, и сколько после последнего ждать слов.
const FADE: (f64, f64) = (0.32, 1.1);
const TAIL: f64 = 1.2;
/// Вспышки не чаще одной за столько секунд, как бы быстро ни звонили.
const FLASH_GAP: f64 = 0.42;
/// На столько клеток ниже земли толкается свет.
pub const UNDER: i32 = 5;
/// Радиус пятна света и самого широкого круга, пиксели, и сколько секунд круг расходится.
const POOL: f64 = 104.0;
const RING: f64 = 118.0;
const RING_TIME: f64 = 0.9;
const DOTS: i32 = 28;
const LAMP: f64 = 26.0;
const WARM: Rgba = Rgba::rgb(1.0, 0.82, 0.5);
const DEEP: Rgba = Rgba::rgb(1.0, 0.62, 0.5);

/// Вспышка: сколько ей ещё гореть, сколько всего и когда она началась.
#[derive(Clone, Copy, Debug, Default, PartialEq, State)]
struct Flash {
    left: f64,
    whole: f64,
    since: Option<f64>,
}

impl Flash {
    fn light(&mut self, now: f64, is_long: bool) {
        // Прошлая ещё горит — пусть догорает.
        if self.since.is_some_and(|since| now - since < FLASH_GAP) {
            return;
        }
        let whole = if is_long { FADE.1 } else { FADE.0 };
        (self.left, self.whole, self.since) = (whole, whole, Some(now));
    }

    fn level(&self) -> f64 {
        ease_out(self.left / self.whole.max(0.01))
    }
}

/// Звон, пока он не отзвучал.
#[derive(Clone, Debug, Default, PartialEq, State)]
pub struct Chime {
    score: Vec<Hit>,
    /// Звонят тихо.
    pub is_soft: bool,
    /// Отвечают не двору, а лампе в этой точке.
    pub lamp: Option<Vec2>,
    /// Сколько ударов уже прозвучало.
    struck: usize,
    /// Когда ударил котик, от начала партитуры.
    taps: Vec<f64>,
    /// Повторив, снизу стучат ещё и по-своему.
    signs: bool,
    /// Сколько ещё ждать следующего удара котика. Ноль — не ждём.
    listen: f64,
    time: f64,
    garland: Flash,
    pool: Flash,
    rings: Vec<f64>,
}

impl Chime {
    /// Колокольчик звонит сам, и снизу стучат вместе с ним.
    pub fn call(is_soft: bool) -> Self {
        Self {
            score: CALL.to_vec(),
            is_soft,
            ..Self::default()
        }
    }

    /// Котик ударил в колокольчик и начал фразу. `signs` — снизу ответят ещё и по-своему.
    pub fn phrase(signs: bool) -> Self {
        let mut chime = Self {
            signs,
            ..Self::default()
        };
        chime.tap();
        chime
    }

    /// Снизу отвечают лампе.
    pub fn below(at: Vec2) -> Self {
        let answer = CALL.map(|hit| Hit {
            at: ECHO + hit.at,
            rings: false,
            ..hit
        });
        Self {
            score: answer.to_vec(),
            lamp: Some(at),
            ..Self::default()
        }
    }

    /// Котик звонит, а снизу слушают: следующий удар ляжет в ту же фразу.
    pub fn listens(&self) -> bool {
        self.listen > 0.0
    }

    /// Удары ещё идут, и новый их перебил бы.
    pub fn is_busy(&self) -> bool {
        !self.listens() && self.struck < self.score.len()
    }

    /// Ещё удар в ту же фразу.
    pub fn tap(&mut self) {
        if self.taps.len() >= TAPS {
            return;
        }
        self.taps.push(self.time);
        self.score.push(Hit {
            knocks: false,
            ..hit(self.time, false)
        });
        self.listen = LISTEN;
    }

    /// Котик замолчал: снизу повторяют его удары.
    fn answer(&mut self) {
        self.listen = 0.0;
        let from = self.time + ECHO - self.taps[0];
        let last = self.taps.len() - 1;
        let echo = |(i, tap): (usize, &f64)| Hit {
            at: from + tap,
            rings: false,
            knocks: true,
            is_long: i == last,
        };
        self.score.extend(self.taps.iter().enumerate().map(echo));
        if self.signs {
            let from = self.score.last().map_or(0.0, |hit| hit.at) + SIGN;
            self.score.extend(CALL.map(|hit| Hit {
                at: from + hit.at,
                rings: false,
                ..hit
            }));
        }
    }

    fn length(&self) -> f64 {
        self.score.last().map_or(0.0, |hit| hit.at) + TAIL
    }

    /// Прошло `dt` секунд. Ответ — какие удары прозвучали и отзвучало ли всё.
    pub fn step(&mut self, dt: f64) -> (Vec<Hit>, bool) {
        let mut strikes = Vec::new();
        while let Some(&hit) = self
            .score
            .get(self.struck)
            .filter(|hit| self.time >= hit.at)
        {
            if hit.rings {
                self.garland.light(self.time, hit.is_long);
            }
            if hit.knocks {
                self.pool.light(self.time, hit.is_long);
                self.rings.push(0.0);
            }
            self.struck += 1;
            strikes.push(hit);
        }
        self.time += dt;
        if self.listens() {
            self.listen -= dt;
            if self.listen <= 0.0 || self.taps.len() >= TAPS {
                self.answer();
            }
        }
        for flash in [&mut self.garland, &mut self.pool] {
            flash.left = (flash.left - dt).max(0.0);
        }
        self.rings.iter_mut().for_each(|age| *age += dt);
        self.rings.retain(|&age| age < RING_TIME);
        let is_over = !self.listens() && self.time >= self.length();
        (strikes, is_over)
    }

    /// Свет поверх мира: `lamps` мигают в такт колокольчику, а под землёй в точке `pool` толкается тёплый
    /// свет. С «Меньше глитча» всё вдвое слабее, а кругов нет.
    pub fn draw(&self, canvas: &mut Canvas, lamps: &[Vec2], pool: Vec2, is_calm: bool) {
        let share = if self.is_soft || is_calm { 0.45 } else { 1.0 };
        let level = self.garland.level() * share;
        if level > 0.01 {
            for &lamp in lamps {
                halo(
                    canvas,
                    lamp,
                    LAMP * (0.7 + 0.3 * level),
                    WARM.alpha(0.95 * level),
                );
                halo(
                    canvas,
                    lamp,
                    LAMP * 0.4,
                    Rgba::rgb(1.0, 1.0, 0.9).alpha(level),
                );
            }
        }
        let level = self.pool.level() * share;
        if level > 0.01 {
            halo(canvas, pool, POOL, DEEP.alpha(0.62 * level));
            halo(canvas, pool, POOL * 0.5, WARM.alpha(0.5 * level));
        }
        for age in self.rings.iter().filter(|_| !is_calm) {
            let age = age / RING_TIME;
            let radius = 14.0 + (RING - 14.0) * ease_out(age);
            ring(canvas, pool, radius, WARM.alpha(0.55 * (1.0 - age) * share));
        }
    }
}

pub(crate) fn halo(canvas: &mut Canvas, at: Vec2, radius: f64, color: Rgba) {
    let r = radius as f32;
    canvas.glow(Rect::new(at.x - r, at.y - r, r * 2.0, r * 2.0), color);
}

/// Круг из квадратиков по сетке в два пикселя: линия с дробным радиусом размыла бы рисунок.
pub fn ring(canvas: &mut Canvas, at: Vec2, radius: f64, color: Rgba) {
    for i in 0..DOTS {
        let turn = core::f64::consts::TAU * f64::from(i) / f64::from(DOTS);
        let dot = at + Vec2::from_angle(turn) * radius;
        let [x, y] = [dot.x(), dot.y()].map(|part| floor(part * 0.5) as f32 * 2.0);
        canvas.rect(Rect::new(x, y, 2.0, 2.0), color);
    }
}

/// Узнаёт позывной в мигании лампы: две короткие вспышки и одна длинная. Считает такты логики лучей.
#[derive(Clone, Copy, Debug, Default, Eq, PartialEq, State)]
pub struct Blinks {
    lit: u8,
    dark: u8,
    shorts: u8,
}

impl Blinks {
    /// С этого такта вспышка длинная, а темнее стольких тактов — и зов начинают заново.
    const LONG: u8 = 9;
    const GAP: u8 = 15;

    /// Зажглась ли она на последнем такте.
    pub fn is_fresh(self) -> bool {
        self.lit == 1
    }

    /// Прошёл такт. `true` — на нём позывной сложился: длинная стала длинной, а коротких перед ней было две.
    pub fn hear(&mut self, is_lit: bool) -> bool {
        if is_lit {
            self.dark = 0;
            self.lit = self.lit.saturating_add(1);
            if self.lit != Self::LONG {
                return false;
            }
            return core::mem::take(&mut self.shorts) == 2;
        }
        if (1..Self::LONG).contains(&self.lit) {
            self.shorts = self.shorts.saturating_add(1);
        }
        self.lit = 0;
        self.dark = self.dark.saturating_add(1);
        if self.dark > Self::GAP {
            self.shorts = 0;
        }
        false
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const DT: f64 = 1.0 / 60.0;

    /// Когда и какие удары прозвучали, пока всё не стихло.
    fn listen(mut chime: Chime, taps: &[f64]) -> Vec<(i32, bool, bool)> {
        let (mut heard, mut taps) = (Vec::new(), taps.iter().peekable());
        for frame in 0..2000 {
            let now = f64::from(frame) * DT;
            if taps.next_if(|&&tap| now >= tap).is_some() {
                chime.tap();
            }
            let (strikes, is_over) = chime.step(DT);
            heard.extend(strikes.iter().map(|hit| {
                let hundredths = floor(now * 100.0 + 0.5);
                (hundredths, hit.rings, hit.is_long)
            }));
            if is_over {
                return heard;
            }
        }
        panic!("звон не кончился");
    }

    #[test]
    fn the_answer_repeats_any_rhythm_and_then_signs() {
        let heard = listen(Chime::phrase(true), &[0.2, 0.5]);
        let own: Vec<_> = heard.iter().filter(|(_, rings, _)| *rings).collect();
        let below: Vec<_> = heard.iter().filter(|(_, rings, _)| !*rings).collect();
        assert_eq!((own.len(), below.len()), (3, 3 + 3));
        // Промежутки те же, а последний удар всегда длинный.
        let gap = |a: &(i32, bool, bool), b: &(i32, bool, bool)| b.0 - a.0;
        assert!((gap(own[0], own[1]) - gap(below[0], below[1])).abs() <= 2);
        assert!((gap(own[1], own[2]) - gap(below[1], below[2])).abs() <= 2);
        let long: Vec<_> = below.iter().map(|hit| hit.2).collect();
        assert_eq!(long, [false, false, true, false, false, true]);
        assert_eq!(listen(Chime::phrase(false), &[]).len(), 2);
        assert_eq!(listen(Chime::call(false), &[]).len(), 3);
    }

    #[test]
    fn an_impatient_cat_is_answered_after_the_eighth_knock() {
        let taps: Vec<f64> = (1..20).map(|i| f64::from(i) * 0.1).collect();
        let heard = listen(Chime::phrase(false), &taps);
        assert_eq!(heard.iter().filter(|(_, rings, _)| *rings).count(), 8);
        assert_eq!(heard.iter().filter(|(_, rings, _)| !*rings).count(), 8);
        let mut chime = Chime::phrase(false);
        assert!(chime.listens() && !chime.is_busy());
        for _ in 0..70 {
            chime.step(DT);
        }
        assert!(!chime.listens() && chime.is_busy());
    }

    #[test]
    fn a_lamp_calls_with_two_short_flashes_and_a_long_one() {
        let hear = |ticks: &[(bool, usize)]| {
            let mut blinks = Blinks::default();
            let ticks = ticks.iter();
            let ticks = ticks.flat_map(|&(lit, count)| core::iter::repeat_n(lit, count));
            ticks.filter(|&lit| blinks.hear(lit)).count()
        };
        let call = [
            (true, 5),
            (false, 5),
            (true, 5),
            (false, 5),
            (true, 10),
            (false, 5),
        ];
        assert_eq!(hear(&call), 1);
        assert_eq!(hear(&[call, call].concat()), 2);
        // Три короткие, одна короткая или слишком долгая темнота — это не позывной.
        assert_eq!(hear(&[&[(true, 5), (false, 5)], &call[..]].concat()), 0);
        assert_eq!(hear(&call[2..]), 0);
        let mut slow = call;
        slow[3].1 = 16;
        assert_eq!(hear(&slow), 0);
    }
}
