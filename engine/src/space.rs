//! Котолёт в полёте: экран темнеет в космос, звёзды летят вниз, сбоку проплывает газовый гигант
//! (scripts/ui/flight_fx.gd). Пока экран в звёздах, меняется мир.

use crate::{
    canvas::{Canvas, Rect},
    catalog::Rgba,
    math::{floor, round, sin, Vec2},
    rng::Rng,
    rocket::{Ship, HEIGHT},
    world::FLIGHT,
};
use core::cell::OnceCell;

/// Столько секунд экран темнеет в начале и светлеет в конце.
const FADE: f64 = 0.8;
const VOID: Rgba = Rgba::opaque(0x0B0E24);
const STAR: Rgba = Rgba::opaque(0xFFF2C8);

/// Небо, в котором летит котолёт.
#[derive(Clone, Debug)]
pub struct Space {
    /// Место в долях экрана и близость: ближние звёзды длиннее, ярче и быстрее.
    stars: [(f32, f32, f32); 90],
    ship: OnceCell<Ship>,
}

impl Default for Space {
    fn default() -> Self {
        let mut dice = Rng::new(99);
        let star = |_| (dice.randf(), dice.randf(), dice.range(0.4, 1.0));
        Self {
            stars: core::array::from_fn(star),
            ship: OnceCell::new(),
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
        let ship = self.ship.get_or_init(Ship::bake);
        let scale = f64::from(floor(wide.min(tall) / 160.).max(1));
        let feet = Vec2::new(
            round(wide * 0.5).into(),
            round(tall * 0.54 + sin(time * 6.) * 3.).into(),
        );
        let length = 20. + f64::from(round(2. * sin(time * 15.) + sin(time * 23.)));
        let tint = Rgba::WHITE.alpha(shade);
        ship.flame(canvas, feet, scale, length * scale, tint);
        ship.hull(canvas, feet, scale, HEIGHT, true, tint);
    }
}

/// Прямоугольник из чисел GDScript.
fn area(x: f64, y: f64, w: f64, h: f64) -> Rect {
    let [x, y, w, h] = [x, y, w, h].map(|side| side as f32);
    Rect::new(x, y, w, h)
}
