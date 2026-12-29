//! Колокольчики звёзд на Большом дереве (docs/adr/0039-answer-me.md, глава 6). Хоровод, который сейчас собирают, висит
//! на длинных нитках под кроной: купол — цвета первого слога имени, кромка — второго, а внизу — подвеска, которую
//! подарил котёнок. Рассказанные сказки остаются на стволе венками. Где они висят и когда звенят, решает
//! [`crate::world`].

use super::{c, OUT};
use crate::{
    afar::{Keepsake, Name, ROUND},
    canvas::{Canvas, Rect},
    catalog::Rgba,
    echo::tone,
    math::{exp, round, sin, Vec2},
};
use core::f64::consts::PI;

const THREAD: Rgba = c(0xD8C6A0);
const TWINE: Rgba = c(0x7A5230);
/// Купол с блеском латуни, и без неё цвет слога был бы плоским.
const BRASS: Rgba = c(0xE8B84A);
/// Ширина купола по строкам, сверху вниз. Последняя — кромка.
const DOME: [i32; 6] = [3, 5, 7, 7, 7, 9];
/// Подвеска начинается на столько ниже ушка.
const PENDANT: f32 = 10.;
/// От удара колокольчик отлетает на столько точек, качается с такой частотой и за столько секунд стихает.
const KICK: f64 = 7.;
const BEAT: f64 = 6.2;
const CALMS: f64 = 1.1;
/// Свет удара держится столько секунд.
const GLOWS: f64 = 0.7;
/// Венок на стволе: ширина ствола и насколько верёвка провисает.
const TRUNK: f64 = 80.;
const SAG: f64 = 5.;

/// Подвеска пять на пять: рисунок и цвета букв a, b и c.
fn keepsake(kind: Keepsake) -> ([&'static str; 5], [Rgba; 3]) {
    match kind {
        Keepsake::Ember => (
            ["..a..", ".aba.", "abcba", "abba.", ".aa.."],
            [c(0x5A3338), c(0xE2553D), c(0xFFD064)],
        ),
        Keepsake::Leaf => (
            ["...aa", "..aba", ".aba.", "aba..", "c...."],
            [c(0x3F9B4C), c(0x97E274), c(0x7A5230)],
        ),
        Keepsake::Crystal => (
            ["..a..", ".aba.", "abaac", ".aac.", "..c.."],
            [c(0x5AA9FF), c(0xE0F4FF), c(0x2F6FC9)],
        ),
        Keepsake::Lantern => (
            [".aaa.", "abbba", "abcba", "abbba", ".aaa."],
            [c(0x7A5230), c(0xFFC94D), c(0xFFF8D0)],
        ),
        Keepsake::Feather => (
            ["....a", "..aab", ".aab.", ".ab..", "c...."],
            [c(0xF4FBFF), c(0x7FD9E8), c(0xB58A5A)],
        ),
        Keepsake::Berry => (
            ["..c.c", ".cc..", ".aaa.", "abaaa", ".aaa."],
            [c(0xB44BD6), c(0xF3C2FF), c(0x4FA85A)],
        ),
        Keepsake::Snowflake => (
            ["a.a.a", ".aba.", "abbba", ".aba.", "a.a.a"],
            [c(0xCFE8FF), c(0xFFFFFF), c(0xCFE8FF)],
        ),
    }
}

/// Колокольчик друга: где его ушко и откуда спускается нитка.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct StarBell {
    pub name: Name,
    pub at: Vec2,
    pub hook: Vec2,
    /// Ещё не висит: котик держит его в лапах, и на ветке видно только место.
    pub is_ghost: bool,
}

/// Когда и каким голосом ударили в каждый.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Chimes([(f64, u8); ROUND]);

impl Default for Chimes {
    fn default() -> Self {
        Self([(1e6, 0); ROUND])
    }
}

impl Chimes {
    pub fn strike(&mut self, bell: usize, note: u8) {
        if let Some(own) = self.0.get_mut(bell) {
            *own = (0., note);
        }
    }

    pub fn step(&mut self, dt: f64) {
        self.0.iter_mut().for_each(|(age, _)| *age += dt);
    }

    /// На сколько точек колокольчик отлетел в сторону: от удара, а без него — от ветерка.
    fn aside(&self, bell: usize, time: f64, is_calm: bool) -> f64 {
        if is_calm {
            return 0.;
        }
        let breeze = 1.2 * sin(time * 0.8 + 1.7 * bell as f64);
        let age = self.0.get(bell).map_or(1e6, |own| own.0);
        let kick = if age < 5. {
            KICK * exp(-age / CALMS) * sin(age * BEAT)
        } else {
            0.
        };
        f64::from(round(breeze + kick))
    }

    pub fn draw(&self, canvas: &mut Canvas, bells: &[StarBell], time: f64, is_calm: bool) {
        for (i, bell) in bells.iter().enumerate() {
            let at = bell.at.offset(self.aside(i, time, is_calm), 0.);
            let ink = if bell.is_ghost { 0.35 } else { 1. };
            let half = Vec2::new(0.5, 0.);
            canvas.stroke(bell.hook + half, at + half, 1., THREAD.alpha(0.8 * ink));
            canvas.aside(at, |canvas| {
                if bell.is_ghost {
                    ghost(canvas, time, is_calm);
                } else {
                    big(canvas, bell.name);
                }
            });
        }
    }

    /// Свет удара поверх темноты.
    pub fn shine(&self, canvas: &mut Canvas, bells: &[StarBell]) {
        for (bell, &(age, note)) in bells.iter().zip(&self.0) {
            let level = 1. - age / GLOWS;
            if level > 0. {
                let color = tone(note).alpha(0.75 * level);
                for radius in [26., 11.] {
                    let middle = bell.at.offset(0., 5.);
                    let corner = Rect::new(-radius, -radius, radius * 2., radius * 2.);
                    canvas.glow(corner.moved(middle), color);
                }
            }
        }
    }
}

/// Строка купола шириной `wide` под ушком.
fn row(wide: i32, y: usize) -> Rect {
    Rect::new(-((wide / 2) as f32), 1. + y as f32, wide as f32, 1.)
}

fn big(canvas: &mut Canvas, name: Name) {
    let [first, second, _] = name.notes().map(tone);
    let dome = first.lerp(BRASS, 0.22);
    canvas.rect(Rect::new(0., 0., 1., 2.), OUT);
    for (y, wide) in DOME.into_iter().enumerate() {
        canvas.rect(row(wide + 2, y), OUT);
    }
    canvas.rect(row(11, DOME.len()), OUT);
    for (y, wide) in DOME.into_iter().enumerate() {
        let color = if y + 1 == DOME.len() { second } else { dome };
        canvas.rect(row(wide, y), color);
    }
    canvas.rect(Rect::new(-2., 2., 1., 4.), dome.lightened(0.55));
    canvas.rect(Rect::new(3., 3., 1., 3.), dome.darkened(0.22));
    canvas.rect(Rect::new(0., 8., 1., 3.), OUT);
    let (rows, colors) = keepsake(name.keepsake());
    stamp(canvas, Vec2 { x: -2., y: PENDANT }, rows, colors);
}

/// Место для колокольчика, который ещё в лапах: светлый контур.
fn ghost(canvas: &mut Canvas, time: f64, is_calm: bool) {
    let breath = if is_calm {
        0.5
    } else {
        0.5 + 0.5 * sin(time * 2.6)
    };
    let ink = c(0xFFF2BF).alpha(0.45 + 0.4 * breath);
    for (y, wide) in DOME.into_iter().enumerate() {
        let line = row(wide, y);
        canvas.rect(Rect { w: 1., ..line }, ink);
        canvas.rect(Rect::new(line.right() - 1., line.y, 1., 1.), ink);
    }
    canvas.rect(row(9, DOME.len()), ink);
}

/// Рисунок из букв: сперва контур вокруг, потом сами точки.
fn stamp(canvas: &mut Canvas, at: Vec2, rows: [&str; 5], colors: [Rgba; 3]) {
    let dots = || {
        rows.iter().enumerate().flat_map(move |(y, row)| {
            let letters = row.bytes().enumerate();
            letters.filter_map(move |(x, letter)| {
                let color = usize::from(letter.checked_sub(b'a')?);
                Some((at.x + x as f32, at.y + y as f32, color))
            })
        })
    };
    for (x, y, _) in dots() {
        canvas.rect(Rect::new(x - 1., y, 3., 1.), OUT);
        canvas.rect(Rect::new(x, y - 1., 1., 3.), OUT);
    }
    for (x, y, color) in dots() {
        canvas.rect(Rect::new(x, y, 1., 1.), colors[color]);
    }
}

/// Венок на стволе: `at` — середина верёвки у левого края ствола. Сказка рассказана, и семь её колокольчиков висят
/// вместе.
pub fn wreath(canvas: &mut Canvas, at: Vec2, names: &[Name]) {
    let sag = |share: f64| SAG * sin(PI * share);
    let mut last = at;
    for step in 1..=8 {
        let share = f64::from(step) / 8.;
        let next = at.offset(TRUNK * share, sag(share));
        canvas.stroke(last, next, 2., TWINE.darkened(0.35));
        last = next;
    }
    for (i, name) in names.iter().take(ROUND).enumerate() {
        let share = (i as f64 + 0.5) / ROUND as f64;
        let [first, second, _] = name.notes().map(tone);
        let place = at.offset(TRUNK * share, sag(share) + 1.).rounded();
        canvas.aside(place, |canvas| {
            canvas.rect(Rect::new(-2., 0., 5., 5.), OUT);
            canvas.rect(Rect::new(-3., 3., 7., 3.), OUT);
            canvas.rect(Rect::new(-1., 1., 3., 3.), first.lerp(BRASS, 0.22));
            canvas.rect(Rect::new(-2., 4., 5., 1.), second);
            canvas.rect(Rect::new(-1., 1., 1., 2.), first.lightened(0.55));
        });
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::canvas::Draw;
    use alloc::vec::Vec;

    fn bells() -> Vec<StarBell> {
        let name = |i: u8| Name::new([i, 6 - i, i]).unwrap();
        let bell = |i: u8| StarBell {
            name: name(i),
            at: Vec2::new(20. * f64::from(i), 100.),
            hook: Vec2::new(20. * f64::from(i), 10.),
            is_ghost: i == 6,
        };
        (0..7).map(bell).collect()
    }

    /// Качается только тот, в который ударили, и светится он своим голосом.
    #[test]
    fn only_the_struck_bell_swings_and_shines() {
        let mut chimes = Chimes::default();
        let still = chimes;
        chimes.strike(2, 3);
        chimes.step(0.2);
        for bell in 0..ROUND {
            let moved = chimes.aside(bell, 0., false) != still.aside(bell, 0., false);
            assert_eq!(moved, bell == 2, "{bell}");
            assert_eq!(
                chimes.aside(bell, 0., true),
                0.,
                "«меньше глитча»: ничего не качается"
            );
        }
        let lights = |chimes: &Chimes| {
            let mut shine = Canvas::default();
            chimes.shine(&mut shine, &bells());
            shine.list.len()
        };
        assert_eq!((lights(&still), lights(&chimes)), (0, 2));
        chimes.step(1.);
        assert_eq!(lights(&chimes), 0);
        // Номер мимо веток ничего не ломает.
        chimes.strike(9, 1);
    }

    /// Семь имён — семь разных колокольчиков: и цвет, и подвеска.
    #[test]
    fn every_name_has_its_own_bell() {
        let drawing = |name: Name| {
            let mut canvas = Canvas::default();
            big(&mut canvas, name);
            let colors = canvas.list.iter().filter_map(|draw| match draw {
                Draw::Rect(_, color) => {
                    Some([color.r, color.g, color.b].map(|part| (part * 255.) as u8))
                }
                _ => None,
            });
            colors.collect::<Vec<_>>()
        };
        let all: Vec<_> = (0..Name::COUNT)
            .step_by(11)
            .map(|number| drawing(Name::numbered(number).unwrap()))
            .collect();
        for (i, one) in all.iter().enumerate() {
            assert!(!all[..i].contains(one), "{i}");
        }
        for kind in Keepsake::ALL {
            let (rows, _) = keepsake(kind);
            assert!(rows.iter().all(|row| row.len() == 5), "{kind:?}");
        }
    }

    /// Венок не шире ствола.
    #[test]
    fn a_wreath_fits_the_trunk() {
        let names: Vec<Name> = bells().iter().map(|bell| bell.name).collect();
        let mut canvas = Canvas::default();
        wreath(&mut canvas, Vec2::default(), &names);
        for draw in &canvas.list {
            if let Draw::Rect(rect, _) = draw {
                assert!(
                    rect.x >= 0. && rect.right() <= 80. && rect.bottom() <= 14.,
                    "{rect:?}"
                );
            }
        }
    }
}
