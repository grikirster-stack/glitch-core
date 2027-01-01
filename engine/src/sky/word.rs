//! Картинка Луминары в небе (docs/adr/0039-answer-me.md, глава 3): огоньки с озера складываются в неё по одному, и до рассвета
//! она горит над всем краем, левее сказки, которую рисуют [звёзды](super::round).

use super::{
    round::{Dot, Sketch},
    Phase,
};
use crate::{
    afar::SYLLABLES,
    echo::{
        lumin::{picture, Point},
        tone,
    },
    math::{floor, sin},
    world::GameWorld,
};
use alloc::vec::Vec;

/// Середина картинки в долях кадра и сколько точек в её шаге, если кадр высотой в одну точку.
const PLACE: (f32, f32) = (0.27, 0.31);
const PITCH: f32 = 2.8 / 360.;
/// Насколько видно нитку света и звёздочку, и насколько она дышит.
const THREAD: f32 = 0.6;
const STAR: f32 = 1.;
const BREATH: f32 = 0.12;
/// Звёздочка вспыхивает, пока картинка складывается дальше ещё на такую долю, а потом горит ровно, вот так.
const FLARE: f32 = 0.22;
const STEADY: f32 = 0.2;

/// Точки картинки в кадре такого размера. Днём и пока хор ни о чём не пел, их нет.
pub(super) fn dots(world: &GameWorld, size: (i32, i32), phase: Phase) -> Vec<Dot> {
    let Some((word, drawn)) = world.sky_word() else {
        return Vec::new();
    };
    let [_, dusk, night] = phase;
    // Сложили её в сумерках — видно и на светлом ещё небе.
    let dark = (night + 0.9 * dusk).max(0.6);
    let (drawn, color) = (drawn as f32, tone(word.notes()[SYLLABLES - 1]));
    let picture = picture(word.keepsake());
    let place = |(right, down): Point| {
        let step = PITCH * size.1 as f32;
        let at = |share: f32, side: i32, away: i8| {
            floor((share * side as f32 + step * f32::from(away)).into())
        };
        (at(PLACE.0, size.0, right), at(PLACE.1, size.1, down))
    };
    let mut sketch = Sketch::new(size);
    let edges = picture.threads.iter().flat_map(|thread| thread.windows(2));
    let count = edges.clone().count() as f32;
    // Нитка тянется вслед за звёздочками.
    for (i, edge) in edges.enumerate() {
        let share = (drawn * (count + 2.) - i as f32 - 1.).clamp(0., 1.);
        sketch.thread(
            place(edge[0]),
            place(edge[1]),
            color,
            THREAD * dark * share,
        );
    }
    let count = picture.stars.len() as f32;
    for (i, &star) in picture.stars.iter().enumerate() {
        let since = drawn - i as f32 / count;
        if since > 0. {
            let breath = sin(world.clock.seconds * 1.3 + i as f64 * 1.9) as f32;
            let flare = if drawn < 1. {
                (1. - since / FLARE).max(STEADY)
            } else {
                STEADY
            };
            let share = (STAR - BREATH * (1. + breath) * 0.5) * dark;
            sketch.star(place(star), color, share, flare);
        }
    }
    sketch.dots
}
