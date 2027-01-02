//! Созвездие «Наших миров» (docs/adr/0039-answer-me.md, шестьдесят восьмой проход): у каждого мира своя звезда, и стоят они всегда в
//! одном порядке. Чей сосед получил от котика [привет](crate::world::greet), та горит в полную силу и зовётся по имени, а между
//! такими тянется красная нитка. Остальные еле видны. Играют там сейчас котики — звезда мигает, и видно, сколько их.

use super::{
    round::{Dot, Sketch, THREAD},
    word::{put_label, Letters},
    Label, Phase, View,
};
use crate::{
    catalog::Rgba,
    globe::emblem,
    math::{floor, sin},
    world::{GameWorld, WorldStar},
};
use alloc::vec::Vec;

/// Созвездие — уголками вверх и вниз: края его и две высоты в долях кадра. Так имена соседних звёзд не сталкиваются ни между
/// собой, ни с карточкой «Сейчас», ни с [картинками слов](super::word) под ними.
const SIDES: (f32, f32) = (0.385, 0.615);
const ROWS: [f32; 2] = [0.25, 0.18];
/// Насколько видно звезду, которая ещё ждёт привета, горящую и нитку между ними.
const DIM: f32 = 0.35;
const LIT: f32 = 0.95;
const LINE: f32 = 0.5;
/// Как часто мигает мир, в котором играют, и насколько ярко.
const BLINK: f64 = 2.6;
const GLOWS: f32 = 0.45;
const NAME: f32 = 0.85;

/// Где стоит звезда под этим номером, если всего их столько.
fn place(seat: usize, count: usize, size: (i32, i32)) -> (i32, i32) {
    let share = seat as f32 / (count.max(2) - 1) as f32;
    let across = SIDES.0 + (SIDES.1 - SIDES.0) * share;
    let at = |share: f32, side: i32| floor((share * side as f32).into());
    (at(across, size.0), at(ROWS[seat % 2], size.1))
}

/// Насколько звезда видна: ночью — каждая, а пока миры поют, и днём.
fn share(star: &WorldStar, [_, dusk, night]: Phase) -> f32 {
    let dark = (night + 0.8 * dusk) * if star.is_lit { LIT } else { DIM };
    dark.max(star.shown as f32 * LIT)
}

fn is_named(star: &WorldStar) -> bool {
    star.is_lit || star.players > 0 || star.shown > 0.
}

/// Цвет края того мира. Ночью он светлее, а на дневном небе, наоборот, темнее: иначе имя не прочесть.
fn ink(star: &WorldStar, [day, ..]: Phase, light: f64) -> Rgba {
    let color = Rgba::opaque(emblem(star.biome).0);
    if day > 0.5 {
        color.darkened(0.45)
    } else {
        color.lightened(light)
    }
}

pub(super) fn dots(world: &GameWorld, View { size, phase, .. }: View) -> Vec<Dot> {
    let stars = world.world_stars();
    let mut sketch = Sketch::new(size);
    let at = |star: &WorldStar| place(star.seat, stars.len(), size);
    for pair in stars.windows(2) {
        let is_tied = pair.iter().all(|star| star.is_lit || star.shown > 0.);
        let seen = share(&pair[0], phase).min(share(&pair[1], phase));
        if is_tied && seen > 0.05 {
            sketch.thread(at(&pair[0]), at(&pair[1]), THREAD, LINE * seen);
        }
    }
    for star in &stars {
        let seen = share(star, phase);
        if seen > 0.05 {
            let turn = world.clock.seconds * BLINK + star.seat as f64 * 1.7;
            let blink = if star.players > 0 {
                sin(turn).max(0.) as f32
            } else {
                0.
            };
            let light = (star.light as f32).max(GLOWS * blink);
            let color = ink(star, phase, 0.25);
            sketch.star(at(star), color, seen.max(light), light);
        }
    }
    sketch.dots
}

/// Имена звёзд: над верхними — сверху, под нижними — снизу.
pub(super) fn names(
    world: &GameWorld,
    View { size, phase, .. }: View,
    letters: &Letters,
) -> Vec<Dot> {
    let stars = world.world_stars();
    let mut sketch = Sketch::new(size);
    for star in stars.iter().filter(|star| is_named(star)) {
        let seen = share(star, phase).max(if star.players > 0 {
            phase[2] * NAME
        } else {
            0.
        });
        if seen > 0.05 {
            let (x, y) = place(star.seat, stars.len(), size);
            let color = ink(star, phase, 0.55);
            let label = Label::World(&star.name, star.players);
            put_label(
                &mut sketch,
                letters(label),
                (x, y, star.seat % 2 == 1),
                (color, NAME * seen),
            );
        }
    }
    sketch.dots
}

/// Какой кусок кадра занимает созвездие с именами длиной до тринадцати букв: «Резиновый лес».
#[cfg(test)]
pub(super) fn area(size: (i32, i32)) -> [i32; 4] {
    let ((left, low), (right, high)) = (place(0, 4, size), place(3, 4, size));
    [left - 39, high - 13, right + 39, low + 13]
}
