//! Вулкан Адского края (scripts/world/volcano.gd). Дым позади героев, огонь
//! и метки падения камней поверх них. Оба слоя рисуются в точках мира.
use crate::{
    canvas::{Canvas, Rect},
    catalog::{
        balance::{VOLCANO_COOL, VOLCANO_ERUPT},
        Rgba,
    },
    math::{floor, sin, Vec2},
    world::{Eruption, GameWorld, Rock, VolcanoPhase as Phase},
    worldgen::volcano::RIM,
};

const LAVA: Rgba = Rgba::opaque(0xFF6A2A);
const GOLD: Rgba = Rgba::opaque(0xFFB040);

fn cycle(value: f64) -> f64 {
    let tail = value % 1.;
    if tail < 0. {
        tail + 1.
    } else {
        tail
    }
}

/// У каждого клуба дыма и каждой искры своя траектория, без расхода ГСЧ мира.
fn noise(i: i32, k: i32) -> f64 {
    cycle(sin(f64::from(i) * 12.9898 + f64::from(k) * 78.233) * 43_758.545_3)
}

fn rect(canvas: &mut Canvas, at: Vec2, wide: f64, tall: f64, tone: Rgba) {
    canvas.rect(Rect::new(at.x, at.y, wide as f32, tall as f32), tone);
}

/// Центр квадрата привязан к сетке с шагом в две точки.
fn dot(canvas: &mut Canvas, at: Vec2, side: f64, tone: Rgba) {
    let corner = (at / 2.).rounded() * 2. - Vec2::new(side, side) * 0.5;
    rect(canvas, corner, side, side, tone);
}

/// Клубы дыма расплываются по мере подъёма. Над каменной пробкой
/// их мало и снизу их не подсвечивает лава.
pub fn smoke(canvas: &mut Canvas, world: &GameWorld) {
    let Some(v) = world.land.volcano else { return };
    let e = &world.eruption;
    if !e.alive && e.key == 0 {
        return;
    }
    let awake = e.key != 0 && e.phase != Phase::Sleep;
    let asleep = !awake && world.volcano_plugged();
    let count = if awake && e.phase != Phase::Cool {
        90
    } else if asleep {
        8
    } else {
        44
    };
    let (speed, tall, opacity) = if awake {
        (0.09, 560., 0.8)
    } else {
        (0.05, 420., 0.62)
    };
    let from = e.mouth(v);
    for i in 0..count {
        let u = cycle(e.clock * speed + f64::from(i) / f64::from(count));
        let (wide, side) = if awake {
            (60. + u * 210., 20 + 4 * floor(u * 10.))
        } else {
            (34. + u * 80., 14 + 4 * floor(u * 7.))
        };
        let at = from.offset((noise(i, 2) - 0.5) * wide + u * u * 110., -u * tall);
        let mut tone = Rgba::opaque(if i % 3 != 0 { 0x3A3038 } else { 0x5C4C54 });
        if !asleep {
            tone = tone.lerp(Rgba::opaque(0xB4502C), 0.6 * (1. - u / 0.3).max(0.));
        }
        let alpha = opacity * (u * 9.).min(1.) * (1. - u * u);
        dot(canvas, at, f64::from(side + 4 * (i % 3)), tone.alpha(alpha));
    }
}

/// Светящийся слой. В спокойном режиме зарево и фонтан не пульсируют.
pub fn fire(canvas: &mut Canvas, world: &GameWorld, calm: bool) {
    let Some(v) = world.land.volcano else { return };
    let e = &world.eruption;
    let awake = e.key != 0 && e.phase != Phase::Sleep;
    if !awake && (!e.alive || world.volcano_plugged()) {
        return;
    }
    let from = e.mouth(v);
    let beat = if calm {
        0.
    } else {
        0.12 * sin(e.clock * if awake { 6. } else { 1.6 })
    };
    let k = (if awake { 1. } else { 0.55 }) * (1. + beat);
    let glow = Rgba::rgb(1., 0.45, 0.16).alpha(0.05 * k);
    for r in 0..4 {
        let wide = 150. - f64::from(r) * 26.;
        let high = 74. - f64::from(r) * 14.;
        rect(canvas, from.offset(-wide * 0.5, -high), wide, high, glow);
    }
    if matches!(e.phase, Phase::Erupt | Phase::Cool) {
        flows(canvas, e, v.x);
    }
    if e.phase == Phase::Erupt {
        fountain(canvas, e, from, calm);
        rocks(canvas, e, from);
    }
}

fn flows(canvas: &mut Canvas, e: &Eruption, cx: i32) {
    let cool = ((e.age - VOLCANO_ERUPT) / VOLCANO_COOL).clamp(0., 1.);
    let fade = 1. - ((cool - 0.6) / 0.4).clamp(0., 1.);
    let band = (e.clock * 4.) as i64;
    for (i, side) in [1, -1].into_iter().enumerate() {
        let rows = &e.flows[i][..e.flow_len(i)];
        for (k, &row) in rows.iter().enumerate() {
            let x = ((cx + side * (RIM + k as i32)) * 16) as f32;
            let y = (row * 16 - 4) as f32;
            let hot = e.phase == Phase::Erupt && (k as i64 - band) % 4 == 0;
            let tone = if hot { Rgba::opaque(0xFFC04A) } else { LAVA };
            let tone = tone
                .lerp(Rgba::opaque(0x2C2234), (cool * 1.6).min(1.))
                .alpha(fade);
            canvas.rect(Rect::new(x, y, 16., 9.), tone);
            // С уступа лава падает по стенке до следующего столбца потока.
            if let Some(&next) = rows.get(k + 1).filter(|&&next| next > row) {
                let edge = x + if side > 0 { 16. } else { -5. };
                canvas.rect(Rect::new(edge, y, 5., ((next - row) * 16 + 4) as f32), tone);
            }
        }
    }
}

fn fountain(canvas: &mut Canvas, e: &Eruption, from: Vec2, calm: bool) {
    let push = (e.age / 1.5).clamp(0., 1.) * ((VOLCANO_ERUPT - e.age) / 3.).clamp(0., 1.);
    let high = 16. * push + 1.;
    for r in 0..9 {
        let beat = if calm {
            0.
        } else {
            6. * sin(e.clock * 11. + f64::from(r) * 1.7)
        };
        let wide = (58. - f64::from(r) * 5. + beat).max(6.);
        let y = -f64::from(r + 1) * 15. * push;
        let tone = if r % 2 == 0 {
            LAVA
        } else {
            Rgba::opaque(0xFF8A34)
        };
        let at = |dx| from + Vec2::new(dx, y).rounded();
        rect(canvas, at(-wide * 0.5), wide, high, tone);
        rect(
            canvas,
            at(-wide * 0.22),
            wide * 0.44,
            high,
            Rgba::opaque(0xFFD060),
        );
    }
    for i in 0..56 {
        let u = cycle(e.clock * 0.62 + noise(i, 3));
        let out = (noise(i, 4) - 0.5) * 330.;
        let up = (150. + 170. * noise(i, 5)) * push;
        let at = from.offset(out * u, -up * 4. * u * (1. - u));
        let tone = if u < 0.3 {
            Rgba::opaque(0xFFE080)
        } else if u < 0.65 {
            GOLD
        } else {
            Rgba::opaque(0xFF5A24)
        };
        dot(canvas, at, 4. + 2. * f64::from(i % 3), tone);
    }
}

fn rocks(canvas: &mut Canvas, e: &Eruption, from: Vec2) {
    for rock in &e.rocks {
        let u = (e.age - rock.t) / Rock::FLY;
        if !(0.0..1.0).contains(&u) || rock.y < 0 {
            continue;
        }
        // Метка на земле расширяется к моменту падения.
        let to = rock.at();
        let half = 10. + 14. * u;
        let red = Rgba::rgb(1., 0.36, 0.2).alpha(0.9);
        let gold = Rgba::rgb(1., 0.76, 0.3).alpha(0.8);
        rect(canvas, to.offset(-half, -4.), half * 2., 4., red);
        rect(canvas, to.offset(-half * 0.5, -8.), half, 4., gold);
        for tail in 0..5 {
            let w = (u - f64::from(tail) * 0.035).max(0.);
            let at = from.lerp(to, w).offset(0., -rock.tall * 4. * w * (1. - w));
            if tail == 0 {
                dot(canvas, at, 16., Rgba::opaque(0xFF7A2C));
                dot(canvas, at, 10., Rgba::opaque(0x3A2A34));
            } else {
                let tone = GOLD.alpha(0.85 - 0.17 * f64::from(tail));
                dot(canvas, at, 12. - 2. * f64::from(tail), tone);
            }
        }
    }
}
