//! Солнечный зайчик у лапы (scripts/world/star_echo_glint.gd, docs/star-echo.md). Луч упал на воду рядом с
//! ладонью — по воде скачет зайчик из света, и лапа ловит его, как любая кошка: тянется, хлопает, подержит на
//! пальцах и отпустит. Куда светят, туда он и прыгает. Воды, рыбы и луча он не трогает.

use super::art::{bend, tips};
use crate::{
    math::{exp, move_toward, round, sin, Vec2},
    state::State,
};
use core::f64::consts::PI;

/// Дальше стольких клеток от ладони зайчика не видно.
pub const FAR: i32 = 8;
/// Дальше стольких пикселей лапа до него не дотянется — он её дразнит.
const GRAB: f64 = 4.0 * 16.0;
/// Луч погас: столько секунд зайчик ещё держится (схема мигает) и столько лапа к нему тянется.
const HOLD: f64 = 0.3;
const SEEK: f64 = 0.9;
/// Прыжок на пальцы или с них и сколько секунд он на них сидит.
const HOP: f64 = 0.28;
const SIT: f64 = 1.2;
/// Сильнее пальцы вбок не гнутся, пиксели.
const LEAN: f64 = 26.0;
/// Раз в столько секунд он смотрит, куда светит луч.
const LOOK: f64 = 0.2;
/// Песен подряд, дальше — одна за столько секунд: луч горит сам, а лапу у берега не выключить.
const SONGS: f64 = 4.0;
const REST: f64 = 60.0;

/// Чем занята лапа.
#[derive(Clone, Copy, Debug, Default, Eq, PartialEq, State)]
pub enum Hunt {
    /// Примеряется.
    #[default]
    Aim,
    /// Хлопнула, и зайчик прыгнул на пальцы.
    Up,
    /// Сидит на пальцах.
    Top,
    /// Спрыгнул обратно на воду.
    Down,
}

#[derive(Clone, Debug, PartialEq, State)]
pub struct Glint {
    /// Цвет зайчика. Ноль — его нет.
    pub color: u8,
    /// Куда упал луч и где зайчик сейчас, от поверхности воды под ладонью.
    pub spot: Vec2,
    pub at: Vec2,
    /// На сколько пикселей пальцы тянутся вбок и хлопок ладони: ноль — стоит, единица — внизу.
    pub lean: f64,
    pub dip: f64,
    pub hunt: Hunt,
    /// Сколько раз поймала на этом месте: с каждым разом лапа терпеливее.
    catches: i32,
    /// На сколько песен хватит охоты.
    songs: f64,
    /// Что показал луч, когда на него смотрели.
    seen: u8,
    seen_at: Vec2,
    from: Vec2,
    reach: f64,
    goal: f64,
    /// Сколько секунд идёт нынешнее дело, сколько до следующего взгляда и как давно темно.
    pub time: f64,
    look: f64,
    dark: f64,
}

impl Default for Glint {
    fn default() -> Self {
        Self {
            color: 0,
            spot: Vec2::default(),
            at: Vec2::default(),
            lean: 0.0,
            dip: 0.0,
            hunt: Hunt::Aim,
            catches: 0,
            songs: SONGS,
            seen: 0,
            seen_at: Vec2::default(),
            from: Vec2::default(),
            reach: 0.0,
            goal: 0.0,
            time: 0.0,
            look: 0.0,
            dark: SEEK,
        }
    }
}

impl Glint {
    /// Лапы не видно: зайчика тоже нет. О том, сколько она уже напела, он помнит.
    pub fn clear(&mut self) {
        *self = Self {
            spot: self.spot,
            at: self.at,
            catches: self.catches,
            songs: self.songs,
            seen_at: self.seen_at,
            from: self.from,
            time: self.time,
            ..Self::default()
        };
    }

    /// Шаг охоты: который час на рисунке и как громко лапа сейчас поёт. `is_free` — она не занята именем.
    /// `look` — цвет луча и куда он упал. Ответ — что началось: хлопнула ([`Hunt::Up`]) или поймала
    /// ([`Hunt::Top`]).
    pub fn step(
        &mut self,
        dt: f64,
        (clock, pulse): (f64, f64),
        is_free: bool,
        look: impl FnOnce() -> Option<(u8, Vec2)>,
    ) -> Option<Hunt> {
        self.songs = (self.songs + dt / REST).min(SONGS);
        self.look -= dt;
        if self.look <= 0.0 {
            self.look = LOOK;
            self.seen = 0;
            if let Some(seen) = look() {
                (self.seen, self.seen_at) = seen;
            }
        }
        self.time += dt;
        if is_free && self.seen != 0 {
            self.dark = 0.0;
            if (self.seen, self.seen_at) != (self.color, self.spot) {
                if self.color == 0 {
                    self.at = self.seen_at;
                }
                (self.color, self.spot, self.catches) = (self.seen, self.seen_at, 0);
                self.begin(Hunt::Down);
            }
        } else {
            self.dark += dt;
            if self.dark >= HOLD {
                self.color = 0;
            }
        }
        let was = self.hunt;
        self.stretch(dt);
        if self.color == 0 {
            self.hunt = Hunt::Aim;
        } else {
            let fingers = Vec2::new(bend(self.lean, -66.0), tips(clock, pulse, self.dip) + 3.0);
            self.jump(fingers);
        }
        let is_news = self.hunt != was && matches!(self.hunt, Hunt::Up | Hunt::Top);
        is_news.then_some(self.hunt)
    }

    /// Споёт ли она на этот раз.
    pub fn sings(&mut self) -> bool {
        let sings = self.songs >= 1.0;
        if sings {
            self.songs -= 1.0;
        }
        sings
    }

    /// Дотянется ли до него лапа.
    fn is_near(&self) -> bool {
        self.spot.x().abs() <= GRAB
    }

    fn patience(&self) -> f64 {
        (0.9 + 0.6 * f64::from(self.catches)).min(8.0)
    }

    fn begin(&mut self, hunt: Hunt) {
        (self.hunt, self.from, self.time) = (hunt, self.at, 0.0);
    }

    fn stretch(&mut self, dt: f64) {
        let is_seen = self.color != 0;
        if is_seen {
            let side = (self.spot.x() * 0.6).clamp(-LEAN, LEAN);
            self.goal = if self.hunt == Hunt::Top { 0.0 } else { side };
        } else if self.dark >= SEEK {
            self.goal = 0.0;
        }
        self.reach += (self.goal - self.reach) * (1.0 - exp(-7.0 * dt));
        if (self.reach - self.goal).abs() < 0.5 {
            self.reach = self.goal;
        }
        self.lean = self.reach;
        let is_ready = self.hunt == Hunt::Aim && self.time > self.patience() - 0.4;
        if is_seen && is_ready && self.is_near() {
            // Вот-вот прыгнет: по-кошачьи дрожит.
            self.lean += 2.0 * sin(self.time * 42.0).signum();
        }
        let slap = if is_seen && self.hunt == Hunt::Up {
            1.0
        } else {
            0.0
        };
        self.dip = move_toward(self.dip, slap, dt * 6.0);
    }

    fn jump(&mut self, fingers: Vec2) {
        match self.hunt {
            Hunt::Aim => {
                // До дальнего лапе не достать, и скачет он выше.
                let high = if self.is_near() { 4.0 } else { 9.0 };
                let hop = high * sin(self.time * 5.0).max(0.0);
                self.at = self.spot.offset(0.0, -f64::from(round(hop)));
                if self.is_near() && self.time >= self.patience() {
                    self.begin(Hunt::Up);
                }
            }
            Hunt::Top => {
                self.at = fingers;
                if self.time >= SIT {
                    self.begin(Hunt::Down);
                }
            }
            Hunt::Up | Hunt::Down => {
                let share = (self.time / HOP).min(1.0);
                let is_up = self.hunt == Hunt::Up;
                let to = if is_up { fingers } else { self.spot };
                let arc = 18.0 * sin(PI * share);
                self.at = self.from.lerp(to, share).offset(0.0, -arc);
                if share >= 1.0 {
                    self.catches += i32::from(is_up);
                    self.begin(if is_up { Hunt::Top } else { Hunt::Aim });
                }
            }
        }
    }

    /// Сколько секунд расходится круг по воде от хлопка. `None` — уже разошёлся.
    pub fn ripple(&self) -> Option<f64> {
        let age = match self.hunt {
            Hunt::Up => self.time,
            Hunt::Top => self.time + HOP,
            _ => return None,
        };
        (age < 0.6).then_some(age)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use alloc::vec::Vec;

    const DT: f64 = 1.0 / 60.0;

    /// Что лапа сделала за столько секунд, если луч светит в эту точку.
    fn hunt(glint: &mut Glint, seconds: f64, beam: Option<(u8, Vec2)>) -> Vec<Hunt> {
        let steps = (0..(seconds / DT) as usize).map(|i| i as f64 * DT);
        let steps = steps.filter_map(|now| glint.step(DT, (now, 0.0), true, || beam));
        steps.collect()
    }

    #[test]
    fn the_paw_catches_a_near_glint_and_waits_longer_each_time() {
        let mut glint = Glint::default();
        let near = Some((2, Vec2::new(48.0, 0.0)));
        assert_eq!(hunt(&mut glint, 2.0, near), [Hunt::Up, Hunt::Top]);
        assert!(glint.lean.abs() < 26.5);
        assert_eq!(glint.catches, 1);
        // Дальше она поймает его на пятой и на девятой секунде, а потом только на четырнадцатой.
        let caught = hunt(&mut glint, 10.0, near);
        assert_eq!(caught.iter().filter(|&&news| news == Hunt::Top).count(), 2);
        // Луч переставили: терпение кончилось сначала.
        let moved = Some((2, Vec2::new(-32.0, 0.0)));
        hunt(&mut glint, DT, moved);
        hunt(&mut glint, LOOK, moved);
        assert_eq!((glint.catches, glint.spot.x()), (0, -32.0));
    }

    #[test]
    fn a_far_glint_teases_and_the_dark_hides_it() {
        let mut glint = Glint::default();
        let far = Some((4, Vec2::new(112.0, 0.0)));
        assert!(hunt(&mut glint, 6.0, far).is_empty());
        assert!(glint.lean > 25.0, "тянется, но не достаёт");
        hunt(&mut glint, 0.6, None);
        assert_eq!(glint.color, 0);
        assert!(glint.lean > 20.0, "ещё ищет его");
        hunt(&mut glint, 2.0, None);
        assert_eq!(glint.lean, 0.0);
    }

    #[test]
    fn she_does_not_sing_all_night() {
        let mut glint = Glint::default();
        let songs = (0..8).filter(|_| glint.sings()).count();
        assert_eq!(songs, 4);
        hunt(&mut glint, 61.0, None);
        assert!(glint.sings() && !glint.sings());
    }
}
