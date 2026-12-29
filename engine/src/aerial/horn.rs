//! Рупор на мачте: в него звонят друзья со звёзд. Рамка в оранжевую и белую полоску, раструб и белый язычок с
//! чёрной точкой, который вертится, пока говорит, — из «Звёздного зёрнышка 4» (`_paint_horn` из
//! tools/video/star4_props.gd, docs/video_star_seed_4.md), только вчетверо меньше: на мачте тесно. Начало координат —
//! земля под мачтой.

use super::{
    art::{part, Show},
    Voice,
};
use crate::{
    canvas::{Canvas, Rect},
    cat::OUTLINE,
    catalog::Rgba,
    math::{sin, Vec2},
};
use core::f64::consts::TAU;

const fn c(rgb: u32) -> Rgba {
    Rgba::opaque(rgb)
}

const STEEL: Rgba = c(0x7A8290);
const ORANGE: Rgba = c(0xF2742A);
const WHITE: Rgba = c(0xF4EDE4);
/// Корпус уходит назад, к мачте: доска и щель между досками.
const CASE: [Rgba; 2] = [c(0x8E3E14), c(0x6A2C0E)];
/// Раструб: верхняя грань в тени, нижняя на свету, левая и правая.
const FUNNEL: [Rgba; 4] = [c(0x8E3A12), c(0xFFA050), c(0xC8581C), c(0xE06A24)];
const HOLE: Rgba = c(0x1A0A08);
const TONGUE: Rgba = c(0xFFFFFF);
const WAVE: Rgba = c(0xFFE2B0);

/// Половина рамки и половина раструба.
const HALF: i32 = 6;
const MOUTH: i32 = 4;
/// На столько точек он выезжает вперёд и вниз, когда зовёт.
const SLIDES: (f64, f64) = (3.0, 2.0);
/// Корпус в толщину.
const DEEP: i32 = 6;
/// Кругов звука, от какого радиуса и до какого, и сколько их проходит за секунду.
const RINGS: (i32, f64, f64, f64) = (3, 9.0, 27.0, 0.9);
/// Гудит — и столько секунд дрожит, как телефон.
const SHAKES: f64 = 0.7;

impl Show {
    /// Середина рупора и насколько он выехал. `None` — его ещё не повесили.
    fn horn_place(&self) -> Option<(Vec2, f64)> {
        let out = self.horn?.clamp(0.0, 1.0);
        let at = self.site.seat(Voice::Horn) - self.site.root();
        let (right, down) = SLIDES;
        let shake = match self.role(Voice::Horn) {
            Some((_, age)) if age < SHAKES && !self.calm => sin(age * 60.0),
            _ => 0.0,
        };
        let place = at.offset(right * out + shake, down * out).rounded();
        Some((place, out))
    }

    /// Рупор на кронштейне. Молчит — язычок спрятан.
    pub(super) fn draw_horn(&self, canvas: &mut Canvas) {
        let Some((at, out)) = self.horn_place() else {
            return;
        };
        let mount = self.site.seat(Voice::Horn) - self.site.root();
        let arm = Rect::new(1.0, mount.y - 1.0, mount.x - 1.0, 2.0);
        part(canvas, &[arm], STEEL);
        canvas.aside(at, |canvas| {
            let half = HALF as f32;
            let face = Rect::new(-half, -half, half * 2.0, half * 2.0);
            // Корпус уходит назад: сперва один контур на все доски, потом сами доски, дальние первыми.
            let boards = (0..=DEEP).rev().map(|back| {
                let shift = Vec2::new(-f64::from(back), -f64::from(back / 2));
                (face.moved(shift), CASE[usize::from(back % 3 == 2)])
            });
            for (board, _) in boards.clone() {
                canvas.rect(board.grow(1.0), OUTLINE);
            }
            for (board, color) in boards {
                canvas.rect(board, color);
            }
            canvas.rect(face.grow(1.0), OUTLINE);
            for (dot, color) in frame() {
                canvas.rect(dot, color);
            }
            funnel(canvas);
            if out > 0.5 {
                self.tongue(canvas);
            }
        });
    }

    /// Белый язычок с точкой: похож на глаз, и пока говорит — вертится.
    fn tongue(&self, canvas: &mut Canvas) {
        let speaks = self.role(Voice::Horn).is_some() && !self.calm;
        let turn = if speaks { self.time * 5.0 } else { 0.6 };
        let way = Vec2::from_angle(turn);
        let Vec2 { x, y } = Vec2::new(1.4 * way.x(), 1.0 * way.y()).rounded();
        canvas.rect(Rect::new(x - 2.0, y - 1.0, 4.0, 3.0), TONGUE.darkened(0.2));
        canvas.rect(Rect::new(x - 1.0, y - 2.0, 3.0, 4.0), TONGUE);
        canvas.rect(Rect::new(x, y - 1.0, 1.0, 2.0), HOLE);
    }

    /// Круги звука, пока он говорит. Видно их и ночью.
    pub(super) fn shine_horn(&self, canvas: &mut Canvas) {
        let place = self.horn_place().map(|(at, _)| at);
        let Some((at, (_, age))) = place.zip(self.role(Voice::Horn)) else {
            return;
        };
        let (count, from, to, speed) = RINGS;
        let fades = (age * 4.0).min(1.0) * ((2.6 - age) * 1.5).clamp(0.0, 1.0);
        for i in 0..count {
            let shift = f64::from(i) / f64::from(count);
            let run = if self.calm { 0.3 } else { self.time * speed };
            let life = (run + shift) % 1.0;
            let ink = WAVE.alpha(fades * 0.7 * (1.0 - life));
            canvas.arc(at, from + (to - from) * life, (0.0, TAU), 25, 1.0, ink);
        }
    }
}

/// Рамка: оранжевые и белые куски, как у спасательного круга. Верхний левый угол на свету.
fn frame() -> impl Iterator<Item = (Rect, Rgba)> {
    let cells = (-HALF..HALF).flat_map(|y| (-HALF..HALF).map(move |x| (x, y)));
    // Сколько точек до середины, если считать половинками: у точки нет середины на оси.
    let far = |part: i32| (2 * part + 1).abs();
    let cells = cells.filter(move |&(x, y)| far(x).max(far(y)) > 2 * MOUTH);
    cells.map(move |(x, y)| {
        let along = if far(y) >= far(x) { far(x) } else { far(y) };
        let is_white = (4..8).contains(&along);
        let color = if is_white { WHITE } else { ORANGE };
        let color = if x == HALF - 1 || y == HALF - 1 {
            color.darkened(0.22)
        } else if x + y < -HALF {
            color.lightened(0.18)
        } else {
            color
        };
        (Rect::new(x as f32, y as f32, 1.0, 1.0), color)
    })
}

/// Раструб внутрь: четыре грани темнеют к чёрной дырке.
fn funnel(canvas: &mut Canvas) {
    let [top, bottom, left, right] = FUNNEL;
    for ring in 0..2 {
        let half = (MOUTH - ring) as f32;
        let deep = 0.2 * f64::from(ring);
        for (rect, color) in [
            (Rect::new(-half, -half, 1.0, half * 2.0), left),
            (Rect::new(half - 1.0, -half, 1.0, half * 2.0), right),
            (Rect::new(-half, -half, half * 2.0, 1.0), top),
            (Rect::new(-half, half - 1.0, half * 2.0, 1.0), bottom),
        ] {
            canvas.rect(rect, color.darkened(deep));
        }
    }
    let half = (MOUTH - 2) as f32;
    canvas.rect(Rect::new(-half, -half, half * 2.0, half * 2.0), HOLE);
}

#[cfg(test)]
mod tests {
    use super::{super::Site, *};
    use crate::{
        aerial::{Act, FRAME_AROUND},
        worldgen::Cell,
    };

    fn show(out: Option<f64>, line: Option<f64>, calm: bool) -> Show {
        Show {
            site: Site {
                mast: Cell { x: 0, y: 0 },
                desk: 0,
                kir: 0,
            },
            time: 3.3,
            line: line.map(|age| (Voice::Horn, Act::Talks, age)),
            guest: None,
            stage: None,
            horn: out,
            calm,
        }
    }

    fn picture(show: &Show) -> (Canvas, Canvas) {
        let (mut sketch, mut shine) = (Canvas::default(), Canvas::default());
        show.draw_horn(&mut sketch);
        show.shine_horn(&mut shine);
        (sketch, shine)
    }

    #[test]
    fn it_hangs_only_when_there_is_somebody_to_call() {
        let (sketch, shine) = picture(&show(None, None, false));
        assert!(sketch.list.is_empty() && shine.list.is_empty());
        let (idle, silent) = picture(&show(Some(0.0), None, false));
        assert!(!idle.list.is_empty() && silent.list.is_empty());
        let (calls, rings) = picture(&show(Some(1.0), Some(1.0), false));
        assert!(calls.list.len() > idle.list.len(), "высунул язычок");
        assert!(!rings.list.is_empty(), "слышно, что он говорит");
    }

    /// Он не выходит за рамку антенны и не залезает на Кира, хоть дрожит, хоть выезжает.
    #[test]
    fn it_fits_between_the_mast_and_kir() {
        for step in 0..40 {
            let age = f64::from(step) * 0.05;
            for out in [0.0, 0.4, 1.0] {
                let (sketch, shine) = picture(&show(Some(out), Some(age), false));
                for draw in &sketch.list {
                    let place = draw.bounds();
                    assert!(place.right() <= 23.0, "{place:?}");
                    assert!(place.bottom() <= -12.0, "{place:?}");
                }
                for draw in &shine.list {
                    assert!(FRAME_AROUND.encloses(draw.bounds()));
                }
            }
        }
    }

    #[test]
    fn a_calm_horn_stands_still() {
        let early = show(Some(1.0), Some(0.3), true);
        let later = Show { time: 9.1, ..early };
        assert_eq!(picture(&early), picture(&later));
    }
}
