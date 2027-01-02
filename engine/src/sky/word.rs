//! Картинки Луминары в небе (docs/adr/0039-answer-me.md, глава 3): огоньки складываются в них по одному, и до рассвета они горят
//! над всем краем. Картинка здешнего хора — левее сказки, которую рисуют [звёзды](super::round), а рядом — слова, которые
//! принесли с собой гости, и у каждого подписано, чьё оно. Буквы для подписи даёт клиент: своих у ядра нет.

use super::{
    round::{Dot, Sketch},
    Label, Phase, View,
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

/// Где картинкам гореть: середина в долях кадра. Первая крупнее остальных и висит сразу под карточкой «Сейчас», а между ними
/// помещается подпись. Посередине остаётся место хороводу звёзд.
const PLACES: [(f32, f32); WORD_PLACES] = [
    (0.268, 0.365),
    (0.735, 0.33),
    (0.11, 0.4),
    (0.87, 0.4),
    (0.58, 0.42),
];
/// Слово есть у того, кто дал имена всем местам за озером. Значит, и роща у него на небе большая: в гостях она заслоняет место у
/// края, и картинка оттуда встаёт сюда, а дома занимает половину неба, и все они — на другой. Справа роща — то же в зеркале.
const SPARE: (f32, f32) = (0.44, 0.42);
const BESIDE: [(f32, f32); WORD_PLACES] = [
    (0.718, 0.365),
    (0.49, 0.4),
    (0.9445, 0.38),
    (0.604, 0.41),
    (0.832, 0.41),
];
/// Сколько точек в шаге картинки, если кадр высотой в одну точку. Кадр планшета выше обычного, но не шире, и меряют по ширине.
const PITCH: f32 = 2.8 / 360.;
const SMALL: f32 = 2.1 / 360.;
/// Насколько видно нитку света и звёздочку, и насколько она дышит.
const THREAD: f32 = 0.6;
const STAR: f32 = 1.;
const BREATH: f32 = 0.12;
/// Звёздочка вспыхивает, пока картинка складывается дальше ещё на такую долю, а потом горит ровно, вот так.
const FLARE: f32 = 0.22;
const STEADY: f32 = 0.2;
/// Самая высокая картинка поднимается над своей серединой на столько шагов: по ней и место подписей, чтобы стояли ровно.
const HIGH: f32 = 14.;
/// Подпись на столько точек дальше картинки, столько точек ростом, проступает под самый конец и видна вот так.
const ASIDE: i32 = 4;
const TALL: i32 = 7;
const SIGNED: f32 = 0.7;
const NAME: f32 = 0.8;

/// Насколько картинки видны в этот час. Сложили её в сумерках — видно и на светлом ещё небе.
fn darkness([_, dusk, night]: Phase) -> f32 {
    (night + 0.9 * dusk).max(0.6)
}

/// Где висит картинка под этим номером и сколько точек в её шаге.
fn place(i: usize, View { size, grove, .. }: View) -> ((f32, f32), f32) {
    let pitch = if i == 0 { PITCH } else { SMALL };
    let (across, down) = match grove {
        Some(grove) if !grove.is_far => {
            let (across, down) = BESIDE[i];
            (if grove.is_right { 1. - across } else { across }, down)
        }
        Some(grove) if i == if grove.is_right { 3 } else { 2 } => SPARE,
        _ => PLACES[i],
    };
    let middle = (across * size.0 as f32, down * size.1 as f32);
    (middle, pitch * size.1.min(size.0 * 9 / 16) as f32)
}

/// Точки картинок в кадре такого размера. Днём и пока ни о чём не пели, их нет.
pub(super) fn dots(world: &GameWorld, view: View) -> Vec<Dot> {
    let dark = darkness(view.phase);
    let mut sketch = Sketch::new(view.size);
    for (i, SkyWord { word, drawn, .. }) in world.sky_words().into_iter().enumerate() {
        let time = world.clock.seconds + 2.7 * i as f64;
        draw(
            &mut sketch,
            word,
            drawn as f32,
            place(i, view),
            (dark, time),
        );
    }
    sketch.dots
}

/// Подписи у чужих картинок.
pub(super) fn names(world: &GameWorld, view: View, letters: &Letters) -> Vec<Dot> {
    let dark = darkness(view.phase);
    let mut sketch = Sketch::new(view.size);
    for (i, SkyWord { word, drawn, nick }) in world.sky_words().into_iter().enumerate() {
        let share = (drawn as f32 - SIGNED) / (1. - SIGNED);
        if nick.is_empty() || share <= 0. {
            continue;
        }
        let ((middle, down), pitch) = place(i, view);
        // Снизу подпись закрыли бы холмы, деревья и то, что стоит во дворе.
        let high = HIGH * pitch;
        let at = (middle as i32, floor((down - high).into()), true);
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

#[cfg(test)]
mod tests {
    use super::{
        super::{
            grove::{Grove, Stand},
            round, worlds,
        },
        *,
    };
    use crate::afar::Keepsake;
    use alloc::{format, string::String, vec};

    /// Левый верхний и правый нижний углы на экране.
    type Area = [i32; 4];

    fn clash([a, b, c, d]: Area, [left, top, right, bottom]: Area) -> bool {
        a < right && left < c && b < bottom && top < d
    }

    /// Где может оказаться картинка под этим номером, какой бы она ни была, и подпись из двенадцати букв.
    fn area(i: usize, view: View) -> Area {
        let ((middle, down), pitch) = place(i, view);
        let dots = Keepsake::ALL
            .into_iter()
            .flat_map(|what| picture(what).stars.iter());
        let (mut wide, mut high, mut low) = (36, 0, 0);
        for &(x, y) in dots {
            let away = |step: i8| (pitch * f32::from(step)) as i32;
            wide = wide.max(away(x).abs());
            (high, low) = (high.min(away(y)), low.max(away(y)));
        }
        let (x, y) = (middle as i32, down as i32);
        [x - wide, y + high - ASIDE - TALL, x + wide, y + low]
    }

    /// Что ещё есть на небе: карточки «Сейчас» и карты, роща, хоровод звёзд — дома и созвездие миров — в гостях.
    fn neighbours(size: (i32, i32), stand: Option<Stand>) -> Vec<(String, Area)> {
        let mut taken: Vec<(String, Area)> = vec![
            ("карточка «Сейчас»".into(), [6, 48, 180, 73]),
            ("карта".into(), [size.0 - 194, 6, size.0 - 8, 57]),
        ];
        if let Some(stand) = stand {
            let grove = Grove::whole(stand);
            let areas = [0, size.1].map(|horizon| grove.area(size, horizon));
            taken.extend(areas.map(|area| ("роща".into(), area)));
        }
        if stand.is_none_or(|stand| stand.is_far) {
            taken.push(("созвездие миров".into(), worlds::area(size)));
        }
        if stand.is_none_or(|stand| !stand.is_far) {
            taken.push(("хоровод звёзд".into(), round::area(size)));
        }
        taken
    }

    /// Слово есть только у того, у кого и роща большая. Ни она, ни карточки, ни другие звёзды картинок не заслоняют, и друг друга
    /// они не заслоняют тоже — дома и в гостях, на мониторе, на телефоне и на планшете.
    #[test]
    fn nothing_in_the_sky_hides_a_word() {
        let at = |is_right, is_far| Some(Stand { is_right, is_far });
        let stands = [
            None,
            at(false, false),
            at(true, false),
            at(false, true),
            at(true, true),
        ];
        let sizes = [(640, 360), (800, 360), (640, 400), (640, 480), (1280, 720)];
        for (size, grove) in sizes
            .into_iter()
            .flat_map(|size| stands.map(|stand| (size, stand)))
        {
            let view = View {
                size,
                phase: [0., 0., 1.],
                grove,
            };
            let mut taken = neighbours(size, grove);
            for i in 0..WORD_PLACES {
                let own = area(i, view);
                for (name, other) in &taken {
                    assert!(
                        !clash(own, *other),
                        "{size:?} {grove:?}: картинка {i} {own:?} и {name} {other:?}"
                    );
                }
                taken.push((format!("картинка {i}"), own));
            }
        }
    }
}
