//! Картинки Луминары в небе (docs/adr/0039-answer-me.md, глава 3): огоньки складываются в них по одному, и до рассвета они горят
//! над всем краем. Картинка здешнего хора — левее сказки, которую рисуют [звёзды](super::round), а рядом — слова, которые
//! принесли с собой гости, и у каждого подписано, чьё оно. Буквы для подписи даёт клиент: своих у ядра нет.

use super::{
    round::{Dot, Sketch},
    Label, Phase,
};
use crate::{
    afar::{Name, SYLLABLES},
    catalog::Rgba,
    echo::{
        lumin::{picture, Point},
        tone,
    },
    math::{floor, sin},
    world::{GameWorld, SkyWord, WORD_PLACES},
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
/// Подпись на столько точек дальше картинки, столько точек ростом, проступает под самый конец и видна вот так.
const ASIDE: i32 = 6;
const TALL: i32 = 7;
const SIGNED: f32 = 0.7;
const NAME: f32 = 0.8;

/// Насколько картинки видны в этот час. Сложили её в сумерках — видно и на светлом ещё небе.
fn darkness([_, dusk, night]: Phase) -> f32 {
    (night + 0.9 * dusk).max(0.6)
}

/// Где висит картинка под этим номером и сколько точек в её шаге.
fn place(i: usize, size: (i32, i32)) -> ((f32, f32), f32) {
    let pitch = if i == 0 { PITCH } else { SMALL };
    let (across, down) = PLACES[i];
    let middle = (across * size.0 as f32, down * size.1 as f32);
    (middle, pitch * size.1 as f32)
}

/// Точки картинок в кадре такого размера. Днём и пока ни о чём не пели, их нет.
pub(super) fn dots(world: &GameWorld, size: (i32, i32), phase: Phase) -> Vec<Dot> {
    let dark = darkness(phase);
    let mut sketch = Sketch::new(size);
    for (i, SkyWord { word, drawn, .. }) in world.sky_words().into_iter().enumerate() {
        let time = world.clock.seconds + 2.7 * i as f64;
        draw(
            &mut sketch,
            word,
            drawn as f32,
            place(i, size),
            (dark, time),
        );
    }
    sketch.dots
}

/// Подписи у чужих картинок.
pub(super) fn names(
    world: &GameWorld,
    size: (i32, i32),
    phase: Phase,
    letters: &Letters,
) -> Vec<Dot> {
    let dark = darkness(phase);
    let mut sketch = Sketch::new(size);
    for (i, SkyWord { word, drawn, nick }) in world.sky_words().into_iter().enumerate() {
        let share = (drawn as f32 - SIGNED) / (1. - SIGNED);
        if nick.is_empty() || share <= 0. {
            continue;
        }
        let ((middle, down), pitch) = place(i, size);
        let stars = picture(word.keepsake()).stars.iter();
        let rows = stars.map(|star| floor((down + pitch * f32::from(star.1)).into()));
        // Снизу подпись закрыли бы холмы и деревья. А над первой картинкой — карточка «Сейчас»: её подпись всё-таки под ней.
        let edge = if i == 0 { rows.max() } else { rows.min() };
        let at = (middle as i32, edge.unwrap_or(down as i32), i != 0);
        let color = tone(word.notes()[SYLLABLES - 1]).lightened(0.35);
        put_label(
            &mut sketch,
            letters(Label::Nick(&nick)),
            at,
            (color, NAME * dark * share),
        );
    }
    sketch.dots
}

/// Буквы подписи: точки от левого верхнего угла и ширина. Их даёт клиент.
pub(super) type Letters<'a> = dyn Fn(Label) -> (Vec<(i32, i32)>, i32) + 'a;

/// Подписать то, что кончается на этой высоте: сверху или снизу. Длинная подпись у самого края кадра сдвигается, чтобы её
/// прочли целиком.
pub(super) fn put_label(
    sketch: &mut Sketch,
    (dots, wide): (Vec<(i32, i32)>, i32),
    (middle, edge, is_above): (i32, i32, bool),
    (color, share): (Rgba, f32),
) {
    let top = if is_above {
        edge - ASIDE - TALL
    } else {
        edge + ASIDE
    };
    let left = (middle - wide / 2).min(sketch.size.0 - wide - 2).max(2);
    for (x, y) in dots {
        sketch.dot(left + x, top + y, color, share);
    }
}

/// Одна картинка: нитка тянется вслед за звёздочками.
fn draw(
    sketch: &mut Sketch,
    word: Name,
    drawn: f32,
    (middle, pitch): ((f32, f32), f32),
    (dark, time): (f32, f64),
) {
    let color = tone(word.notes()[SYLLABLES - 1]);
    let picture = picture(word.keepsake());
    let place = |(right, down): Point| {
        let at = |middle: f32, away: i8| floor((middle + pitch * f32::from(away)).into());
        (at(middle.0, right), at(middle.1, down))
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
