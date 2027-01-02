//! Первая семёрка в полный рост: для страницы «Кто есть кто» (docs/adr/0039-answer-me.md, шестьдесят девятый проход). Котики те же, что на
//! картинках писем, у рощи и в новом мире.
use super::{seat_of, LANDS};
use crate::{
    canvas::Canvas,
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

/// Каким цветом светит огонёк котика с этой [ролью](crate::lore::ROLES) и во сколько раз его звоночек выше нижнего «до».
pub fn bell_of(role: usize) -> (Rgba, f64) {
    let color = SCALE[seat_of(role)];
    (tone(color), 2.0 * pitch(color))
}

/// Он сам, точка ноль — между лапками. `home` — сид дома: по нему у семёрки её шёрстка. `called` — сколько секунд назад его позвали.
pub fn draw_friend(
    canvas: &mut Canvas,
    home: i64,
    role: usize,
    time: f64,
    called: Option<f64>,
    is_calm: bool,
) {
    let seat = seat_of(role);
    let called = called.filter(|age| (0.0..CALLED).contains(age));
    let hop = called.filter(|age| *age < HOP && !is_calm);
    let up = hop.map_or(0.0, |age| f64::from(round(HIGH * sin(PI * age / HOP))));
    actor(
        canvas,
        Vec2::new(0.0, -up),
        1.0,
        member(home, seat),
        Outfit::of(LANDS[seat]),
        Some(tone(SCALE[seat])),
        None,
        1,
        false,
        called.is_some(),
        called.map(|_| Face::Happy),
        seat as f64 * 1.7,
        time,
        is_calm,
    );
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::lore::ROLES;
    use alloc::{collections::BTreeSet, vec::Vec};

    /// Семеро котиков — семь голосов: никто не звенит чужой нотой и не стоит на чужом месте.
    #[test]
    fn everyone_has_a_bell_of_their_own() {
        let seats: BTreeSet<usize> = (0..ROLES.len()).map(seat_of).collect();
        assert_eq!(seats.len(), LANDS.len());
        let mut pitches: Vec<f64> = (0..ROLES.len()).map(|role| bell_of(role).1).collect();
        pitches.sort_by(f64::total_cmp);
        assert!(pitches.windows(2).all(|pair| pair[1] > pair[0] * 1.05));
    }
}
