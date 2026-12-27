//! Элитры за спиной у котика (`_draw_elytra` из scripts/entities/player.gd): сложенные — узкий клин
//! вдоль рюкзака, а в полёте два крыла назад и вверх. В пике они прижаты.

use crate::{
    canvas::Canvas,
    cat::{self, Look, Pose},
    catalog::Rgba,
    hero::Hero,
    math::{round, sin, Vec2},
};

const NEAR: Rgba = Rgba::rgb(0.60, 0.54, 0.78);
const FAR: Rgba = Rgba::rgb(0.42, 0.37, 0.58);
const EDGE: Rgba = Rgba::rgb(0.88, 0.84, 0.98);

/// Крылья за спиной.
#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Elytra {
    Folded,
    /// Раскрыты. Наклон носа в радианах, вниз — плюс.
    Open(f64),
}

impl Elytra {
    /// `has_wings` — элитры у котика в рюкзаке.
    pub fn of(hero: &Hero, has_wings: bool) -> Option<Self> {
        let open = hero.glide.map(|glide| Self::Open(glide.pitch));
        has_wings.then(|| open.unwrap_or(Self::Folded))
    }

    /// Рисуем до котика: крылья растут из-за спины.
    pub(crate) fn draw(self, canvas: &mut Canvas, look: Look, pose: &Pose) {
        let (root, back) = (cat::shoulders(look, pose), -f64::from(pose.facing));
        // Углы крыла считаем от плеч: сколько точек назад и сколько вниз.
        let wing = |corners: [(f64, f64); 5]| {
            corners.map(|(behind, down)| root + Vec2::new(back * behind, down))
        };
        let Self::Open(pitch) = self else {
            let folded = [(0., 0.), (4., 2.), (4., 12.), (2., 14.), (0., 10.)];
            return canvas.fan(&wing(folded), FAR);
        };
        let sweep = pitch.clamp(-0.6, 1.2) * 5.;
        let tip = sweep + f64::from(round(sin(pose.breath * 9.) * 0.6));
        let far = wing([
            (0., 0.),
            (15., -9. + sweep),
            (20., -6. + tip),
            (13., 1. + sweep * 0.5),
            (3., 5.),
        ]);
        let near = wing([
            (0., 1.),
            (13., -5. + sweep),
            (19., -1. + tip),
            (11., 4. + sweep * 0.5),
            (2., 7.),
        ]);
        canvas.fan(&far, FAR);
        canvas.fan(&near, NEAR);
        canvas.stroke(near[0], near[1], 1., EDGE);
        canvas.stroke(near[1], near[2], 1., EDGE);
    }
}
