//! Котолёт в полёте: экран темнеет в космос, звёзды летят вниз, сбоку проплывает газовый гигант
//! (scripts/ui/flight_fx.gd). Пока экран в звёздах, меняется мир.

use crate::{
    canvas::{Canvas, Rect},
    catalog::Rgba,
    math::{floor, sin, Vec2},
    rng::Rng,
    rocket::{BODY, FLAME, FLAME_HOT, GLASS, NOSE, RIVET, STRIPE},
    world::FLIGHT,
};

/// Столько секунд экран темнеет в начале и светлеет в конце.
const FADE: f64 = 0.8;
const VOID: Rgba = Rgba::opaque(0x0B0E24);
const STAR: Rgba = Rgba::opaque(0xFFF2C8);
const FUR: Rgba = Rgba::opaque(0xF4EAD2);
const EYE: Rgba = Rgba::opaque(0x2A2030);

/// Небо, в котором летит котолёт.
#[derive(Clone, Debug)]
pub struct Space {
    /// Место в долях экрана и близость: ближние звёзды длиннее, ярче и быстрее.
    stars: [(f32, f32, f32); 90],
}

impl Default for Space {
    fn default() -> Self {
        let mut dice = Rng::new(99);
        let star = |_| (dice.randf(), dice.randf(), dice.range(0.4, 1.0));
        Self {
            stars: core::array::from_fn(star),
        }
    }
}

/// Насколько экран занят космосом на этой секунде полёта, от нуля до одного.
pub fn shade(time: f64) -> f64 {
    (time.min(FLIGHT - time) / FADE).clamp(0.0, 1.0)
}

impl Space {
    /// Кадр во весь экран такого размера.
    pub fn draw(&self, canvas: &mut Canvas, size: Vec2, time: f64) {
        let (wide, tall) = (size.x(), size.y());
        let shade = shade(time);
        canvas.rect(Rect::new(0.0, 0.0, size.x, size.y), VOID.alpha(shade));
        if shade <= 0.02 {
            return;
        }
        for &(x, y, near) in &self.stars {
            let near = f64::from(near);
            let fall = (f64::from(y) * tall + time * 420.0 * near) % tall;
            let star = area(f64::from(x) * wide, fall, 2.0, 2.0 + 10.0 * near);
            canvas.rect(star, STAR.alpha(shade * near));
        }
        let giant = Vec2::new(wide * 0.82, tall * 0.3 + time * 18.0);
        let radius = wide.min(tall) * 0.16;
        canvas.disk(giant, radius, Rgba::rgb(0.85, 0.55, 0.9).alpha(shade));
        for belt in 0..3 {
            let (x, y) = (giant.x() - radius * 0.9, giant.y() - radius * 0.5);
            let y = y + f64::from(belt) * radius * 0.35;
            let color = Rgba::rgb(0.95, 0.75, 0.95).alpha(shade * 0.8);
            canvas.rect(area(x, y, radius * 1.8, radius * 0.12), color);
        }
        let middle = Vec2::new(wide * 0.5, tall * 0.55 + sin(time * 6.0) * 3.0);
        let scale = f64::from(floor(wide.min(tall) / 120.0)).max(3.0);
        for ([x, y, w, h], color) in parts(6.0 + sin(time * 30.0) * 2.0) {
            let corner = (middle + Vec2::new(x, y) * scale).rounded();
            let side = (Vec2::new(w, h) * scale).rounded();
            let part = Rect::new(corner.x, corner.y, side.x, side.y);
            canvas.rect(part, color.alpha(shade));
        }
    }
}

/// Прямоугольник из чисел GDScript.
fn area(x: f64, y: f64, w: f64, h: f64) -> Rect {
    let [x, y, w, h] = [x, y, w, h].map(|side| side as f32);
    Rect::new(x, y, w, h)
}

/// Котолёт издалека, в иллюминаторе — котик. Место и размер от его середины, `flame` — длина огня.
fn parts(flame: f64) -> impl Iterator<Item = ([f64; 4], Rgba)> {
    let hull = [
        ([-5.0, -18.0, 10.0, 22.0], BODY),
        ([-3.0, -24.0, 6.0, 6.0], NOSE),
        ([-1.0, -27.0, 2.0, 3.0], NOSE),
        ([-2.0, -14.0, 4.0, 4.0], GLASS),
        ([-1.5, -12.5, 3.0, 2.5], FUR),
        ([-1.5, -13.5, 1.0, 1.0], FUR),
        ([0.5, -13.5, 1.0, 1.0], FUR),
        ([-1.0, -12.0, 0.6, 0.6], EYE),
        ([0.4, -12.0, 0.6, 0.6], EYE),
    ];
    let rivets = (0..8).map(|i| {
        let x = if i % 2 == 0 { -4.5 } else { 3.9 };
        ([x, -16.0 + f64::from(i / 2) * 5.0, 0.6, 0.6], RIVET)
    });
    let rest = [
        ([-5.0, -6.0, 10.0, 1.0], STRIPE),
        ([-8.0, 0.0, 3.0, 4.0], NOSE),
        ([5.0, 0.0, 3.0, 4.0], NOSE),
        ([-3.0, 4.0, 6.0, flame], FLAME_HOT),
        ([-1.5, 4.0, 3.0, flame * 0.7], FLAME),
    ];
    hull.into_iter().chain(rivets).chain(rest)
}
