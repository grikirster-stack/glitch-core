//! Огонёк котёнка: светлячок с ушками, который слетает к тому, кто постучал из дома (docs/adr/0039-answer-me.md, глава 5,
//! «Теперь отзовусь я»). Рисуют его поверх мира, как свет. Когда он прилетает и что говорит — в `world::knock::wisp`.

use crate::{
    canvas::{Canvas, Rect},
    catalog::Rgba,
    knock::halo,
    math::Vec2,
};

/// Мордочка по рядам, точка за точкой. Глаза — прорези: сквозь них видно вечер.
const HEAD: [u16; 9] = [
    0b01000000010,
    0b01100000110,
    0b01111111110,
    0b11111111111,
    0b11101110111,
    0b11101110111,
    0b11111111111,
    0b01111111110,
    0b00111111100,
];
const WIDE: i32 = 11;
/// Ряд, где у него рот, и этот ряд, пока рот открыт.
const MOUTH: (usize, u16) = (6, 0b11111011111);
/// Сколько раз в секунду он открывается и через сколько секунд и надолго ли огонёк жмурится.
const MUNCH: f64 = 5.0;
const BLINKS: (f64, f64) = (3.4, 0.16);
/// Радиус ореола: в покое и на сколько больше, пока он повторяет удар.
const HALO: (f64, f64) = (20.0, 24.0);
/// Лучи вспышки: откуда от середины они начинаются и какой длины самый длинный.
const RAYS: (f32, f32) = (9.0, 7.0);

/// Как он выглядит сейчас.
#[derive(Clone, Copy, Debug)]
pub struct Look {
    pub color: Rgba,
    /// Насколько ярко он вспыхнул, повторяя удар: от нуля до единицы.
    pub flash: f64,
    /// Часы рисунка.
    pub time: f64,
    pub speaks: bool,
    /// Насколько его видно.
    pub share: f64,
    /// «Меньше глитча»: ни лучей, ни хвоста, и вспышки вполсилы.
    pub is_calm: bool,
}

/// Искры, которые остаются за ним в полёте, от ближней к дальней.
pub fn draw_tail(canvas: &mut Canvas, tail: impl Iterator<Item = Vec2>, color: Rgba) {
    for (i, at) in tail.enumerate() {
        let size = if i < 3 { 3.0 } else { 2.0 };
        let Vec2 { x, y } = at.rounded();
        let spark = Rect::new(x - 1.0, y - 1.0, size, size);
        canvas.rect(spark, color.alpha(0.8 / (1.0 + 0.5 * i as f64)));
    }
}

/// Сам огонёк. `at` — его середина.
pub fn draw(canvas: &mut Canvas, at: Vec2, look: Look) {
    let Look { color, share, .. } = look;
    let flash = if look.is_calm {
        0.4 * look.flash
    } else {
        look.flash
    };
    let size = HALO.0 + HALO.1 * flash;
    halo(canvas, at, size, color.alpha((0.5 + 0.4 * flash) * share));
    let heart = Rgba::WHITE.alpha((0.35 + 0.4 * flash) * share);
    halo(canvas, at, size * 0.5, heart);
    let light = color.lightened(0.5).alpha(0.95 * share);
    let (left, top) = (at.x - (WIDE / 2) as f32, at.y - (HEAD.len() / 2) as f32);
    for (row, dots) in (0..).zip(rows(look)) {
        for (from, wide) in runs(dots) {
            let y = top + row as f32;
            canvas.rect(Rect::new(left + from as f32, y, wide as f32, 1.0), light);
        }
    }
    let long = (RAYS.1 * flash as f32).round();
    if look.is_calm || long < 1.0 {
        return;
    }
    let ray = color.lightened(0.35).alpha(0.9 * share);
    for (right, down) in [(1.0, 0.0), (-1.0, 0.0), (0.0, 1.0), (0.0, -1.0)] {
        let [near, far] = [RAYS.0, RAYS.0 + long];
        let (x, y) = (at.x + right * near, at.y + down * near);
        let (u, v) = (at.x + right * far, at.y + down * far);
        let corner = (x.min(u), y.min(v));
        let size = ((x - u).abs().max(1.0), (y - v).abs().max(1.0));
        canvas.rect(Rect::new(corner.0, corner.1, size.0, size.1), ray);
    }
}

/// Мордочка в эту секунду: говорит он или жмурится.
fn rows(look: Look) -> [u16; HEAD.len()] {
    let mut rows = HEAD;
    if look.is_calm {
        return rows;
    }
    if look.speaks && (look.time * MUNCH) as i64 % 2 == 0 {
        rows[MOUTH.0] = MOUTH.1;
    }
    if look.time % BLINKS.0 < BLINKS.1 {
        rows[4] = HEAD[3];
    }
    rows
}

/// Отрезки этого ряда: откуда и какой длины.
fn runs(dots: u16) -> impl Iterator<Item = (i32, i32)> {
    let is_lit = move |x: i32| (0..WIDE).contains(&x) && dots >> (WIDE - 1 - x) & 1 == 1;
    let starts = (0..WIDE).filter(move |&x| is_lit(x) && !is_lit(x - 1));
    starts.map(move |x| (x, (x..).take_while(|&x| is_lit(x)).count() as i32))
}

#[cfg(test)]
mod tests {
    use super::*;
    use alloc::vec::Vec;

    const LOOK: Look = Look {
        color: Rgba::WHITE,
        flash: 0.0,
        time: 1.0,
        speaks: false,
        share: 1.0,
        is_calm: false,
    };

    #[test]
    fn the_face_has_two_ears_two_eyes_and_looks_straight() {
        let mirrored = |dots: u16| dots.reverse_bits() >> (16 - WIDE);
        assert!(HEAD.iter().all(|&dots| mirrored(dots) == dots));
        assert_eq!(runs(HEAD[0]).collect::<Vec<_>>(), [(1, 1), (9, 1)]);
        assert_eq!(runs(HEAD[4]).count(), 3, "щёки и нос между глазами");
    }

    #[test]
    fn a_flash_has_rays_unless_the_picture_is_calm() {
        let shapes = |look: Look| {
            let mut canvas = Canvas::default();
            draw(&mut canvas, Vec2::new(100.0, 50.0), look);
            canvas.list.len()
        };
        let still = shapes(LOOK);
        assert_eq!(shapes(Look { flash: 1.0, ..LOOK }), still + 4);
        let calm = Look {
            flash: 1.0,
            is_calm: true,
            ..LOOK
        };
        assert_eq!(shapes(calm), still);
    }
}
