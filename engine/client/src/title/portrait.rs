//! Ночное небо и живое превью героя из scripts/ui/main_menu.gd.

use crate::render::{blend, Canvas};
use mur_glitch_core::{
    canvas::{self, Draw},
    cat::{self, patch::Embroidery, waking::WakingCat, Look, Mood, Outfit, Pose, Stance},
    math::{sin, Vec2},
    profile::Profile,
};

pub(super) fn sky(canvas: &mut Canvas<'_>, (w, h): (i32, i32), tick: u64) {
    if w <= 0 || h <= 0 {
        return;
    }
    let blue = |y| blend(0x080a14, 0x12212e, y * 256 / h);
    for y in 0..h {
        canvas.rect(0, y, w, 1, blue(y));
    }

    // Звёзды остаются на своих местах при каждом кадре и повороте экрана.
    let mut seed = 9u32;
    for i in 0..140 {
        seed = seed.wrapping_mul(1664525).wrapping_add(1013904223);
        let x = (seed >> 16) as i32 * w / 65536;
        let y = (seed & 0xffff) as i32 * h / 81920;
        let phase = f64::from(i) * 2.4 + tick as f64 / (30. + f64::from(i % 23));
        let light = 64 + (i * 37 % 11) * 128 / 10 + (18. * sin(phase)) as i32;
        canvas.rect(x, y, 1, 1, blend(blue(y), 0xcce6ff, light));
    }

    // Те же 32 склона, высоты вдвое меньше, чем на холсте Godot 1280 × 720.
    let ridge = |i: i32| {
        let t = f64::from(i);
        23. + 9. * sin(t * 0.9) + 5. * sin(t * 2.3)
    };
    for i in 0..32 {
        let (left, right) = (w * i / 32, w * (i + 1) / 32);
        let (a, b) = (ridge(i), ridge(i + 1));
        for x in left..right {
            let t = f64::from(x - left) / f64::from(right - left);
            let height = (a + (b - a) * t).round() as i32;
            canvas.rect(x, h - height, 1, height, 0x0f141a);
        }
    }
}

/// Котик игрока: глядит то направо, то налево. А пока поёт — направо, куда летят нотки.
pub(super) fn cat(
    canvas: &mut Canvas<'_>,
    at: (i32, i32),
    profile: &Profile,
    tick: u64,
    sings: bool,
) {
    let pose = Pose {
        facing: if sings || tick % 240 < 120 { 1 } else { -1 },
        walk: 0.,
        breath: tick as f64 / 60.,
        speed: 0.,
        air: false,
        work: false,
        crouch: false,
        stance: Stance::Free,
    };
    let mut sketch = canvas::Canvas::default();
    cat::draw_stitched(
        &mut sketch,
        Look(profile.look),
        &pose,
        &Mood::default(),
        &Outfit::default(),
        Some(embroidery(profile)),
    );

    stamp(canvas, at, 3, sketch);
}

/// Нашивка и шапка из ателье.
pub(super) fn embroidery(profile: &Profile) -> Embroidery<'_> {
    Embroidery {
        chest: profile.chest.as_ref(),
        hat: profile.hat.as_ref(),
        light: profile.light_threads,
        shine: profile.shiny_threads,
    }
}

/// Котик просыпается, такой же крупный. `at` — земля у него под лапками.
pub(super) fn waking(
    canvas: &mut Canvas<'_>,
    (x, y): (i32, i32),
    profile: &Profile,
    cat: &WakingCat,
    calm: bool,
) {
    let mut sketch = canvas::Canvas::default();
    sketch.move_to(Vec2::new(x.into(), y.into()));
    let (look, sewn) = (Look(profile.look), Some(embroidery(profile)));
    sketch.enlarged(3., |sketch| cat.draw(sketch, look, sewn, calm));
    canvas.sketch(&sketch.list);
}

/// Маленький котик анфас, как он стоит в мире. С нашивкой и шапкой из ателье, если они его.
pub(crate) fn kitty(
    canvas: &mut Canvas<'_>,
    at: (i32, i32),
    look: Look,
    sewn: Option<Embroidery<'_>>,
) {
    let pose = Pose {
        facing: 1,
        walk: 0.,
        breath: 0.,
        speed: 0.,
        air: false,
        work: false,
        crouch: false,
        stance: Stance::Free,
    };
    let (mut sketch, mood) = (canvas::Canvas::default(), Mood::default());
    cat::draw_stitched(&mut sketch, look, &pose, &mood, &Outfit::default(), sewn);
    stamp(canvas, at, 1, sketch);
}

/// Перенести рисунок котика в кадр, каждую его точку — квадратом с такой стороной.
fn stamp(canvas: &mut Canvas<'_>, (cx, cy): (i32, i32), big: i32, sketch: canvas::Canvas) {
    // С контуром и кисточками стоящий котик занимает от −22 до +12 по Y.
    // Начало координат неподвижно, чтобы при вдохе лапки оставались на месте.
    for command in sketch.list {
        if let Draw::Rect(rect, color) = command {
            let [r, g, b] = [color.r, color.g, color.b].map(|v| (v * 255.).round() as u8);
            canvas.rect(
                cx + rect.x as i32 * big,
                cy + (rect.y as i32 + 5) * big,
                rect.w as i32 * big,
                rect.h as i32 * big,
                u32::from_be_bytes([0, r, g, b]),
            );
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use mur_glitch_core::godot::ConfigFile;

    #[test]
    fn portrait_uses_the_same_patch_and_threads_as_the_hero() {
        let mut profile = Profile::read(&ConfigFile::default());
        let draw = |profile: &Profile, tick| {
            let mut pixels = vec![0; 128 * 128];
            cat(
                &mut Canvas::new(&mut pixels, (128, 128)),
                (64, 64),
                profile,
                tick,
                false,
            );
            pixels
        };
        let mut chest = [0; 56];
        chest[0] = 4;
        for tick in [17, 137] {
            profile.chest = None;
            profile.hat = None;
            profile.light_threads = 0;
            let plain = draw(&profile, tick);
            profile.chest = Some(chest);
            let red = draw(&profile, tick);
            profile.light_threads = 1;
            let glowing = draw(&profile, tick);
            let diff = |a: &[u32], b: &[u32]| a.iter().zip(b).filter(|(p, q)| p != q).count();
            assert_eq!(diff(&plain, &red), 9);
            assert_eq!(diff(&red, &glowing), 9);
            let mut hat = [0; 32];
            hat[4] = 4;
            profile.hat = Some(hat);
            assert!(diff(&glowing, &draw(&profile, tick)) >= 9);
        }
    }
}
