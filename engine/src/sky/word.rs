//! Картинки Луминары в небе (docs/adr/0039-answer-me.md, глава 3): огоньки складываются в них по одному, и до рассвета они горят
//! над всем краем. Картинка здешнего хора — левее сказки, которую рисуют [звёзды](super::round), а рядом — слова, которые
//! принесли с собой гости.

use super::{
    round::{Dot, Sketch},
    Phase,
};
use crate::{
    afar::{Name, SYLLABLES},
    echo::{
        lumin::{picture, Point},
        tone,
    },
    math::{floor, sin},
    world::{GameWorld, WORD_PLACES},
};
use alloc::vec::Vec;

/// Где картинкам гореть: середина в долях кадра. Первая крупнее остальных и висит сразу под карточкой «Сейчас». Между ними
/// остаётся место хороводу звёзд.
const PLACES: [(f32, f32); WORD_PLACES] = [
    (0.27, 0.345),
    (0.72, 0.33),
    (0.11, 0.4),
    (0.87, 0.4),
    (0.58, 0.42),
];
/// Сколько точек в шаге картинки, если кадр высотой в одну точку.
const PITCH: f32 = 2.8 / 360.;
const SMALL: f32 = 2.1 / 360.;
/// Насколько видно нитку света и звёздочку, и насколько она дышит.
const THREAD: f32 = 0.6;
const STAR: f32 = 1.;
const BREATH: f32 = 0.12;
/// Звёздочка вспыхивает, пока картинка складывается дальше ещё на такую долю, а потом горит ровно, вот так.
const FLARE: f32 = 0.22;
const STEADY: f32 = 0.2;

/// Точки картинок в кадре такого размера. Днём и пока ни о чём не пели, их нет.
pub(super) fn dots(world: &GameWorld, size: (i32, i32), phase: Phase) -> Vec<Dot> {
    let [_, dusk, night] = phase;
    // Сложили её в сумерках — видно и на светлом ещё небе.
    let dark = (night + 0.9 * dusk).max(0.6);
    let mut sketch = Sketch::new(size);
    for (i, ((word, drawn), middle)) in world.sky_words().into_iter().zip(PLACES).enumerate() {
        let pitch = if i == 0 { PITCH } else { SMALL };
        let time = world.clock.seconds + 2.7 * i as f64;
        draw(
            &mut sketch,
            word,
            drawn as f32,
            (middle, pitch),
            (dark, time),
            size,
        );
    }
    sketch.dots
}

/// Одна картинка: нитка тянется вслед за звёздочками.
fn draw(
    sketch: &mut Sketch,
    word: Name,
    drawn: f32,
    (middle, pitch): ((f32, f32), f32),
    (dark, time): (f32, f64),
    size: (i32, i32),
) {
    let color = tone(word.notes()[SYLLABLES - 1]);
    let picture = picture(word.keepsake());
    let place = |(right, down): Point| {
        let step = pitch * size.1 as f32;
        let at = |share: f32, side: i32, away: i8| {
            floor((share * side as f32 + step * f32::from(away)).into())
        };
        (at(middle.0, size.0, right), at(middle.1, size.1, down))
    };
    let edges = picture.threads.iter().flat_map(|thread| thread.windows(2));
    let count = edges.clone().count() as f32;
    for (i, edge) in edges.enumerate() {
        let share = (drawn * (count + 2.) - i as f32 - 1.).clamp(0., 1.);
        sketch.thread(place(edge[0]), place(edge[1]), color, THREAD * dark * share);
    }
    let count = picture.stars.len() as f32;
    for (i, &star) in picture.stars.iter().enumerate() {
        let since = drawn - i as f32 / count;
        if since > 0. {
            let breath = sin(time * 1.3 + i as f64 * 1.9) as f32;
            let flare = if drawn < 1. {
                (1. - since / FLARE).max(STEADY)
            } else {
                STEADY
            };
            let share = (STAR - BREATH * (1. + breath) * 0.5) * dark;
            sketch.star(place(star), color, share, flare);
        }
    }
}
