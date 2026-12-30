//! Фигура памятника: неподвижный котик из Avatar и металл CatStatue.METAL_SHADER.
use super::Scene;
use mur_glitch_core::{
    canvas::{Canvas, Draw, Rect},
    cat::{
        self,
        patch::{Embroidery, Sewn},
        Look, Mood, Outfit, Pose, Stance,
    },
    catalog::Rgba,
    hero,
    machines::Pen,
    math::Vec2,
    world::Statue,
};

/// Место под котика с рюкзачком и ушками. Отрицательная яркость — прозрачная точка.
const LEFT: i32 = -12;
const TOP: i32 = -24;
type Mold = [[f32; 24]; 36];

fn brightness(c: Rgba) -> f32 {
    (c.r * 0.299 + c.g * 0.587 + c.b * 0.114).powf(0.8)
}

/// Команды котика временно занимают хвост того же холста. В отливке остаётся
/// яркость только верхнего слоя, до округления цвета в байты.
fn mold(canvas: &mut Canvas, look: Look, facing: i32, sewn: Option<&Sewn>) -> Mold {
    let pose = Pose {
        facing,
        walk: 0.,
        breath: 0.,
        speed: 0.,
        air: false,
        work: false,
        crouch: false,
        stance: Stance::Free,
    };
    // Металл не светится и не блестит чужим блеском: от ниток остаётся один цвет.
    let stitch = sewn.map(|sewn| Embroidery {
        light: 0,
        shine: 0,
        ..sewn.embroidery()
    });
    let (mood, outfit) = (Mood::default(), Outfit::default());
    let start = canvas.list.len();
    canvas.move_to(Vec2::default());
    cat::draw_stitched(canvas, look, &pose, &mood, &outfit, stitch);
    let mut mold = [[-1.; 24]; 36];
    for draw in canvas.list.drain(start..) {
        let Draw::Rect(rect, color) = draw else {
            continue;
        };
        let rows = (rect.y as i32 - TOP) as usize..(rect.bottom() as i32 - TOP) as usize;
        let cols = (rect.x as i32 - LEFT) as usize..(rect.right() as i32 - LEFT) as usize;
        let value = brightness(color);
        for row in &mut mold[rows] {
            row[cols.clone()].fill(value);
        }
    }
    mold
}

struct Metal {
    palette: [Rgba; 3],
    ambient: Rgba,
    rainbow: bool,
    calm: bool,
    time: f32,
}

impl Metal {
    /// x и y — целые точки исходной фигуры, до удвоения размера.
    fn shade(&self, x: f32, y: f32, l: f32) -> Rgba {
        let [dark, mut mid, light] = self.palette;
        let mut high = light;
        if self.rainbow {
            let t = if self.calm { 0. } else { self.time };
            let h = ((x * 0.6 - y) / 34. + t * 0.12).rem_euclid(1.) * 6.;
            let hue = |k: f32| (((h + k) % 6. - 3.).abs() - 1.).clamp(0., 1.);
            let tone = Rgba::rgb(hue(0.), hue(4.), hue(2.));
            mid = Rgba::rgb(0.55, 0.55, 0.55).lerp(tone, 0.7);
            high = Rgba::WHITE.lerp(tone, 0.42);
        }
        let mut c = if l < 0.5 {
            dark.lerp(mid, (l * 2.).into())
        } else {
            mid.lerp(high, (l * 2. - 1.).into())
        };
        let band = (x - y * 0.5) / 120. - self.time * 0.22;
        if !self.calm && l >= 0.2 && band.rem_euclid(1.) >= 0.95 {
            c = c.lerp(light, 0.55);
        }
        let sky = self.ambient;
        Rgba::rgb(c.r * sky.r, c.g * sky.g, c.b * sky.b)
    }
}

impl Scene {
    pub(super) fn draw_statue(
        &self,
        canvas: &mut Canvas,
        at: Vec2,
        statue: &Statue,
        left: bool,
        ambient: Rgba,
    ) {
        let Some(palette) = Pen::statue_metal(statue.level) else {
            return;
        };
        let (look, sewn) = if statue.is_of(self.world.uid) {
            (self.look, Some(self.own_sewn()))
        } else {
            (Look(statue.look), self.drawing_of(statue.owner_uid))
        };
        let glow = match statue.level {
            3 => 0.45,
            4 => 0.9,
            _ => 0.,
        };
        let metal = Metal {
            palette,
            // После CanvasModulate: amb × mix(1, 1/amb, glow) = mix(amb, 1, glow).
            ambient: ambient.lightened(glow),
            rainbow: statue.level == 4,
            calm: self.less_glitch,
            time: (self.world.clock.seconds % 3600.) as f32,
        };
        let scale = if statue.level == 1 { 1. } else { 2. };
        let pixels = mold(canvas, look, if left { -1 } else { 1 }, sewn);
        canvas.move_to(at);
        for (y, row) in (TOP..).zip(pixels) {
            let colors: [_; 24] = std::array::from_fn(|i| {
                let x = LEFT + i as i32;
                (row[i] >= 0.).then(|| metal.shade(x as f32, y as f32, row[i]))
            });
            let mut x = LEFT as f32 * scale;
            let y = -2. + (y as f32 - hero::SIZE.y * 0.5) * scale;
            for run in colors.chunk_by(|a, b| a == b) {
                let width = run.len() as f32 * scale;
                if let Some(ink) = run[0] {
                    canvas.rect(Rect::new(x, y, width, scale), ink);
                }
                x += width;
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::scene::tests::terrace;
    use mur_glitch_core::{catalog::Machine, dna::PALETTE, worldgen::Cell};

    #[test]
    fn embroidery_mirrors_with_the_cat_and_stays_under_the_satchel_strap() {
        let mut canvas = Canvas::default();
        let mut patch = [0; 56];
        patch[11] = 1; // Под ремнём.
        patch[14] = 2;
        let chest = Sewn {
            chest: Some(patch),
            ..Sewn::default()
        };
        for facing in [-1, 1] {
            let bare = mold(&mut canvas, Look(0x1200), facing, None);
            let sewn = mold(&mut canvas, Look(0x1200), facing, Some(&chest));
            let x = |p: i32| ((if facing < 0 { -p - 1 } else { p }) - LEFT) as usize;
            let y = (-2 - TOP) as usize;
            assert_eq!(sewn[y][x(-1)], bare[y][x(-1)]);
            assert_eq!(sewn[y][x(2)], brightness(PALETTE[2]));
            assert!(canvas.list.is_empty());
        }
    }

    #[test]
    fn the_figure_wears_the_sewn_hat() {
        let hat = Sewn {
            hat: Some([2; 32]),
            ..Sewn::default()
        };
        let red = |sewn: Option<&Sewn>| {
            let figure = mold(&mut Canvas::default(), Look(0), 1, sewn);
            let ink = brightness(PALETTE[2]);
            figure.iter().flatten().filter(|&&dot| dot == ink).count()
        };
        assert_eq!((red(None), red(Some(&hat))), (0, 32));
    }

    #[test]
    fn statue_grows_above_the_plinth_and_glows_only_at_the_last_two_levels() {
        let mut scene = terrace();
        let cell = Cell { x: 102, y: 13 };
        scene.world.build(Machine::Statue, cell).unwrap();
        let i = scene.world.building_at(cell).unwrap();
        let mut statue = scene.world.statue(i).unwrap().clone();
        let picture = |s: &Scene, statue: &Statue, light| {
            let mut canvas = Canvas::default();
            s.draw_statue(&mut canvas, Vec2::default(), statue, false, light);
            canvas.list
        };
        assert!(picture(&scene, &statue, Rgba::WHITE).is_empty());
        scene.less_glitch = true;
        for (level, multiplier) in [(1, 0.2), (2, 0.2), (3, 0.56), (4, 0.92)] {
            statue.level = level;
            let day = picture(&scene, &statue, Rgba::WHITE);
            let night = picture(&scene, &statue, Rgba::rgb(0.2, 0.2, 0.2));
            let expected = if level == 1 { -33. } else { -64. };
            assert_eq!(day[0].bounds().y, expected);
            for (a, b) in day.iter().zip(night) {
                let (Draw::Rect(_, lit), Draw::Rect(_, dim)) = (a, b) else {
                    panic!()
                };
                assert!((lit.r * multiplier - dim.r).abs() < 1e-6);
            }
        }
        let calm = picture(&scene, &statue, Rgba::WHITE);
        scene.world.clock.seconds += 1.;
        assert_eq!(picture(&scene, &statue, Rgba::WHITE), calm);
        scene.less_glitch = false;
        assert_ne!(picture(&scene, &statue, Rgba::WHITE), calm);
    }

    #[test]
    fn three_bursts_start_at_the_nose_and_fade_out() {
        let mut canvas = Canvas::default();
        Pen::new(&mut canvas, (1, 2), 0.).statue_sparkles(3, true, 0.4);
        assert_eq!(canvas.list.len(), 15);
        for dot in &canvas.list {
            let at = dot.bounds();
            assert!((at.x + 4.).abs() <= 4. && (at.y + 32.).abs() <= 1.5);
        }
        canvas.clear();
        Pen::new(&mut canvas, (1, 2), 0.4).statue_sparkles(3, true, 0.);
        assert!(canvas.list.is_empty());
    }
}
