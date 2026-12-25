//! Шейдер FogLayer в центрах исследованных клеток атласа, без двора.
use mur_glitch_core::fog::REACH;

const DIM: f32 = 0.55;
const EDGE: f32 = 3.0;
const BEAM_COS: f32 = 0.882_947_56; // cos(28°)
const BEAM_END: f32 = 40.0 / 16.0; // 40 пикселей мира в клетках

fn smoothstep(a: f32, b: f32, x: f32) -> f32 {
    let t = ((x - a) / (b - a)).clamp(0.0, 1.0);
    t * t * (3.0 - 2.0 * t)
}

/// Доля чёрного для render::blend. Направление 0 означает взгляд вправо.
pub(super) fn darkness(dx: i32, dy: i32, radius: u16, beam: Option<i32>) -> i32 {
    let (x, y) = (dx as f32, dy as f32);
    let distance = (x * x + y * y).sqrt();
    let far = f32::from(radius);
    let near = (far - EDGE).max(0.0);
    if distance <= near {
        return 0;
    }
    let mut shade = DIM * smoothstep(near, far, distance);
    if let Some(facing) = beam {
        let along = (if facing < 0 { -x } else { x }) / distance;
        let len = f32::from(REACH) + 0.5;
        let lit = smoothstep(BEAM_COS - 0.06, BEAM_COS + 0.02, along)
            * (1.0 - smoothstep(len - BEAM_END, len, distance));
        shade *= 1.0 - lit;
    }
    (shade * 256.0).round() as i32
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn explored_circle_has_three_cells_of_falloff() {
        assert_eq!(darkness(3, 4, 8, None), 0);
        assert_eq!(darkness(6, 0, 8, None), 37);
        assert_eq!(darkness(0, 8, 8, None), 141);
        assert_eq!(darkness(12, 0, 16, None), 0);
    }

    #[test]
    fn beam_softens_at_the_sides_and_tip() {
        assert_eq!(darkness(0, 0, 8, Some(1)), 0);
        assert_eq!(darkness(12, 0, 8, Some(0)), 0);
        assert_eq!(darkness(-13, 0, 8, Some(-1)), 50);
        assert_eq!(darkness(-13, 0, 8, Some(1)), 141);
        assert_eq!(darkness(15, 0, 8, Some(1)), 141);
        assert!((1..141).contains(&darkness(9, 5, 8, Some(1))));
    }
}
