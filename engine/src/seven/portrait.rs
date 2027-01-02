//! Первая семёрка в лицо (docs/adr/0039-answer-me.md): в полный рост — на странице «Кто есть кто» (шестьдесят девятый проход) и в разговоре в
//! телескопе, одной мордочкой — в огоньках переклички (семидесятый). Котики те же, что на картинках писем, у рощи и в новом мире.
use super::{seat_of, LANDS};
use crate::{
    canvas::{Canvas, Rect},
    cat::Outfit,
    catalog::Rgba,
    echo::{
        song::{pitch, SCALE},
        tone,
    },
    math::{round, sin, Vec2},
    reactions::Face,
    telescope::clearing::{actor, member},
};
use core::f64::consts::PI;

/// Столько секунд машет тот, кого позвали, а подпрыгивает он сразу.
pub const CALLED: f64 = 1.6;
const HOP: f64 = 0.35;
const HIGH: f64 = 5.0;
const EDGE: Rgba = Rgba::opaque(0x2A1E24);
const MOUTH: Rgba = Rgba::opaque(0x8E3A42);

/// Один из семёрки. Шёрстку ей даёт сид дома, а голос, цвет и одёжку — место в гамме.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Friend {
    home: i64,
    seat: usize,
}

/// Что он делает.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub enum Act {
    #[default]
    Stands,
    /// Его позвали столько секунд назад: подпрыгнул и машет.
    Called(f64),
    Sings,
    Smiles,
}

impl Friend {
    /// С этой [ролью](crate::lore::ROLES).
    pub fn with_role(home: i64, role: usize) -> Self {
        let seat = seat_of(role);
        Self { home, seat }
    }

    /// На этом месте в гамме, от нуля до шести.
    pub fn at_seat(home: i64, seat: usize) -> Self {
        let seat = seat % LANDS.len();
        Self { home, seat }
    }

    /// Каким цветом светит его огонёк.
    pub fn hue(self) -> Rgba {
        tone(SCALE[self.seat])
    }

    /// Во сколько раз его звоночек выше нижнего «до».
    pub fn bell(self) -> f64 {
        2.0 * pitch(SCALE[self.seat])
    }

    /// Он сам в полный рост. Точка ноль — между лапками.
    pub fn draw(self, canvas: &mut Canvas, time: f64, act: Act, is_calm: bool) {
        let (waves, age) = match act {
            Act::Called(age) if (0.0..CALLED).contains(&age) => (true, age),
            _ => (false, CALLED),
        };
        let up = if age < HOP && !is_calm {
            round(HIGH * sin(PI * age / HOP)).into()
        } else {
            0.0
        };
        let face = match act {
            Act::Sings => Some(Face::Sing),
            Act::Smiles => Some(Face::Happy),
            _ => waves.then_some(Face::Happy),
        };
        actor(
            canvas,
            Vec2::new(0.0, -up),
            1.0,
            member(self.home, self.seat),
            Outfit::of(LANDS[self.seat]),
            Some(self.hue()),
            None,
            1,
            false,
            waves,
            face,
            self.seat as f64 * 1.7,
            time,
            is_calm,
        );
    }

    /// Одна мордочка, точка ноль — её середина. `light` — насколько её видно.
    pub fn draw_face(self, canvas: &mut Canvas, sings: bool, light: f64) {
        let fur = member(self.home, self.seat).fur();
        head(canvas, [fur, EDGE, self.hue()], sings, light);
    }

    /// Она же спит.
    pub fn draw_asleep(self, canvas: &mut Canvas) {
        let fur = member(self.home, self.seat).fur();
        head(canvas, [fur, fur, self.hue()], false, 1.0);
        for x in [-3.0, 2.0] {
            canvas.rect(Rect::new(x, 0.0, 2.0, 1.0), EDGE);
        }
    }
}

/// Мордочка издалека: ушки, глазки и шарфик. `inks` — шёрстка, глаза и шарфик.
pub(crate) fn head(canvas: &mut Canvas, [fur, eyes, scarf]: [Rgba; 3], sings: bool, light: f64) {
    let mut dot = |x: f32, y: f32, wide: f32, tall: f32, ink: Rgba| {
        let ink = if light < 1.0 { ink.alpha(light) } else { ink };
        canvas.rect(Rect::new(x, y, wide, tall), ink);
    };
    dot(-4.0, -4.0, 9.0, 9.0, EDGE);
    dot(-4.0, -6.0, 3.0, 2.0, EDGE);
    dot(2.0, -6.0, 3.0, 2.0, EDGE);
    dot(-3.0, -3.0, 7.0, 5.0, fur);
    dot(-3.0, -5.0, 1.0, 2.0, fur);
    dot(3.0, -5.0, 1.0, 2.0, fur);
    for x in [-2.0, 2.0] {
        if sings {
            dot(x, 0.0, 1.0, 1.0, eyes);
        } else {
            dot(x, -1.0, 1.0, 2.0, eyes);
        }
    }
    if sings {
        dot(0.0, 0.0, 1.0, 2.0, MOUTH);
    }
    dot(-3.0, 2.0, 7.0, 2.0, scarf);
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::lore::ROLES;
    use alloc::{collections::BTreeSet, vec::Vec};

    /// Семеро котиков — семь голосов: никто не звенит чужой нотой и не стоит на чужом месте.
    #[test]
    fn everyone_has_a_bell_of_their_own() {
        let friends = (0..ROLES.len()).map(|role| Friend::with_role(7, role));
        let seats: BTreeSet<usize> = friends.clone().map(|friend| friend.seat).collect();
        assert_eq!(seats.len(), LANDS.len());
        let mut pitches: Vec<f64> = friends.map(Friend::bell).collect();
        pitches.sort_by(f64::total_cmp);
        assert!(pitches.windows(2).all(|pair| pair[1] > pair[0] * 1.05));
    }
}
