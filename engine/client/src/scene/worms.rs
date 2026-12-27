//! Ручной червь на экране: кличка над норой, звёздочки роста, сердечко и «ШШ!», а у спящего и ждущего —
//! знак (`WormBurrow.draw_plate`). Самого червя рисует нора.
use super::{crew, Scene};
use crate::text;
use mur_glitch_core::{
    canvas::{Canvas, Rect},
    catalog::Rgba,
    math::Vec2,
    world::{
        worm::{Lack, Mood},
        Burrow, Worm,
    },
};

/// Табличка с кличкой не поднимется над норой выше: оторвалась бы от неё.
const HIGHEST: f32 = 48.;

const PLATE: Rgba = Rgba::rgb(0.12, 0.09, 0.14);
const INK: Rgba = Rgba::opaque(0xFFF2D8);
const STAR: Rgba = Rgba::opaque(0xFFD84A);
const HEART: Rgba = Rgba::opaque(0xFF6A8A);
const HISS: Rgba = Rgba::opaque(0xC8323C);
const CLOUD: Rgba = Rgba::rgb(1., 0.97, 0.9);
const DREAM: Rgba = Rgba::rgb(0.85, 0.9, 1.);

/// На столько точек подросший червь высовывается выше.
fn rise(worm: &Worm) -> i32 {
    (i32::from(worm.level()) - 1) * 2
}

/// Табличка с кличкой от середины норы. У подросшего червя под ней звёздочки.
fn plate(worm: &Worm) -> Rect {
    let wide = text::width(worm.nick(), 1);
    let stars = if worm.level() > 1 { 4 } else { 0 };
    let (left, top) = (-wide / 2 - 3, -27 - rise(worm));
    Rect::new(left as f32, top as f32, (wide + 5) as f32, (11 + stars) as f32)
}

impl Scene {
    /// Подписать норы, где черви дома. Соседние таблички встают лесенкой: `placed` — всё, что уже подписано.
    pub(super) fn draw_worms(
        &self,
        sketch: &mut Canvas,
        mut homes: Vec<(Vec2, &Burrow)>,
        placed: &mut Vec<Rect>,
    ) {
        // Нижние и левые стоят на месте, остальные встают над ними.
        homes.sort_by(|(a, _), (b, _)| b.y.total_cmp(&a.y).then(a.x.total_cmp(&b.x)));
        for (middle, home) in homes {
            let Some(worm) = home.worm.as_ref().filter(|worm| !worm.is_away()) else {
                continue;
            };
            sketch.move_to(middle);
            self.draw_worm_sign(sketch, home, worm);
            let area = plate(worm);
            let up = crew::lift(area.moved(middle), placed, HIGHEST);
            let area = area.moved(Vec2::new(0., f64::from(-up)));
            placed.push(area.moved(middle));
            draw_plate(sketch, area, home, worm);
        }
        sketch.move_to(Vec2::default());
    }

    /// Спящий сопит, а тот, кому нужна лапа хозяина, ждёт со знаком вопроса.
    fn draw_worm_sign(&self, sketch: &mut Canvas, home: &Burrow, worm: &Worm) {
        let is_hissing = home.hiss > 0.;
        if worm.mood == Mood::Sleeps && !is_hissing {
            let phase = self.world.clock.seconds * 0.5 % 1.;
            let up = (phase * 6.).round() as i32;
            text::write(sketch, (7, -12 - up), "z", DREAM.alpha(1. - phase));
        } else if worm.mood == Mood::Waits && worm.lack != Some(Lack::Nothing) {
            let rise = rise(worm) + if is_hissing { 3 } else { 0 };
            text::write(sketch, (7, -13 - rise), "?", STAR);
        }
    }
}

fn draw_plate(sketch: &mut Canvas, area: Rect, home: &Burrow, worm: &Worm) {
    let (left, top) = (area.x as i32, area.y as i32);
    sketch.rect(area, PLATE.alpha(0.75));
    text::write(sketch, (left + 3, top + 2), worm.nick(), INK);
    let level = i32::from(worm.level());
    if level > 1 {
        for k in 0..level {
            let star = Rect::new((4 * k - 2 * level) as f32, (top + 11) as f32, 2., 2.);
            sketch.rect(star, STAR);
        }
    }
    if home.hug > 0. {
        let up = ((1. - home.hug / 1.6) * 8.).round() as i32;
        heart(sketch, top - 9 - up);
    }
    if home.hiss > 0. {
        let words = "ШШ!";
        let wide = text::width(words, 1);
        let cloud = Rect::new((-wide / 2 - 3) as f32, (top - 13) as f32, (wide + 5) as f32, 11.);
        sketch.rect(cloud, CLOUD);
        text::write(sketch, (-wide / 2, top - 11), words, HISS);
    }
}

/// Сердечко, `top` — его верхний край.
fn heart(sketch: &mut Canvas, top: i32) {
    let rows = [
        (-3, 0, 2, 1),
        (0, 0, 2, 1),
        (-4, 1, 7, 2),
        (-3, 3, 5, 1),
        (-2, 4, 3, 1),
        (-1, 5, 1, 1),
    ];
    for (x, y, wide, tall) in rows {
        let row = [x, top + y, wide, tall].map(|n| n as f32);
        sketch.rect(Rect::new(row[0], row[1], row[2], row[3]), HEART);
    }
}
