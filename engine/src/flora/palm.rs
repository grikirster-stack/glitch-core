//! Пальма у воды: ствол кольцами с наклоном, перья веером, кокосы под кроной.

use super::{shadow, Plant};
use crate::{
    art::{pal::id, variant, Atlas},
    canvas::{Canvas, Rect},
    catalog::Rgba,
    dna,
    math::{sqrt, Vec2},
    pixels::{edge, material, Grid, Image, Sheet},
};
use alloc::rc::Rc;
use core::cell::OnceCell;

const TRUNK: Rgba = Rgba::opaque(0xC8A06A);
const LEAF: Rgba = Rgba::opaque(0x7CC08A);
const VEIN: Rgba = Rgba::opaque(0x5E9E70);
const NUT: Rgba = Rgba::opaque(0x8E623E);
const RINGS: i32 = 12;
/// Место кроны и кокосов над корнем.
const CROWN: f64 = -92.;
const AREA: Rect = Rect::new(-52., -136., 104., 142.);

pub(super) struct Palm {
    /// Ствол с наклоном вправо и влево.
    trunks: [Rc<Image>; 2],
    leaves: Image,
    // У пальмы от ДНК зависит только главный цвет нашивки. Ноль — обычная крона.
    crowns: [[OnceCell<Rc<Image>>; 16]; 2],
}

/// Точка ствола на доле высоты `t`, он чуть изогнут вправо.
fn bend(t: f64) -> Vec2 {
    Vec2::new(10. * t * t, -88. * t)
}

impl Palm {
    pub fn new(atlas: &Atlas) -> Self {
        let tile = |tile: u8| {
            let slot = atlas.slot(tile, variant(0, 1, 0));
            Image::from(&atlas.tiles[usize::from(slot)])
        };
        let trunk = trunk(material(&tile(id::TREE), TRUNK));
        let left = trunk.mirrored();
        Self {
            trunks: [trunk, left].map(Rc::new),
            leaves: tile(id::LEAVES),
            crowns: Default::default(),
        }
    }

    /// Угол картинок от корня, ствол и крона. `is_left` — пальма наклонилась влево.
    pub fn parts(&self, dna: i64, is_left: bool) -> (Vec2, &Rc<Image>, &Rc<Image>) {
        let corner = Vec2::new(AREA.x.into(), AREA.y.into());
        let color = (dna & 15) as usize;
        let side = usize::from(is_left);
        let image = self.crowns[side][color].get_or_init(|| {
            let (leaf, vein) = if color == 0 {
                (LEAF, VEIN)
            } else {
                let tones = dna::leaf(dna);
                (tones[2], tones[4])
            };
            let crown = crown(material(&self.leaves, leaf), leaf, vein);
            Rc::new(if is_left { crown.mirrored() } else { crown })
        });
        (corner, &self.trunks[side], image)
    }

    pub fn draw(&self, canvas: &mut Canvas, plant: &Plant, is_left: bool) {
        shadow(canvas, plant, 40.);
        let (corner, trunk, crown) = self.parts(plant.dna, is_left);
        canvas.picture(trunk, corner, Rgba::WHITE);
        canvas.picture(crown, corner.offset(plant.sway, 0.), Rgba::WHITE);
        let lean = if is_left { -bend(1.).x() } else { bend(1.).x() };
        let top = Vec2::new(plant.sway, CROWN).offset(lean, 6.);
        for k in 0..plant.fruit {
            let nut = top.offset(-5. + k as f64 * 5., (k % 2) as f64 * 2.);
            canvas.circle(nut, 3.5, edge(NUT));
            canvas.circle(nut, 2.5, NUT);
        }
    }
}

fn trunk(fabric: Image) -> Image {
    let mut sheet = Sheet::new(AREA);
    let ring = |i: i32| {
        let at = bend(f64::from(i) / f64::from(RINGS));
        (at, 9. - f64::from(i) * 0.25)
    };
    let slab = |at: Vec2, width: f64, up: f64, height: f64| {
        let left = (at.x() - width * 0.5) as f32;
        Rect::new(left, (at.y() - up) as f32, width as f32, height as f32)
    };
    for i in 0..RINGS {
        let (at, width) = ring(i);
        let mut rect = slab(at, width, 8., 9.);
        rect.x = (at.x() - width * 0.5 - 1.) as f32;
        rect.w = (width + 2.) as f32;
        sheet.rect(rect, edge(TRUNK));
    }
    sheet.fabric = Some(fabric);
    for i in 0..RINGS {
        let (at, width) = ring(i);
        sheet.rect(slab(at, width, 7., 7.), TRUNK);
    }
    sheet.fabric = None;
    for i in 0..RINGS {
        let (at, width) = ring(i);
        sheet.rect(slab(at, width, 1., 1.), TRUNK.darkened(0.2));
    }
    sheet.image
}

fn crown(fabric: Image, leaf: Rgba, vein: Rgba) -> Image {
    let top = Vec2::new(0., CROWN).offset(bend(1.).x(), 0.);
    // Перо: основание, два бока и кончик. Vector2 в игре считает в f32.
    let fronds = [
        (-1., 0.15),
        (-1., -0.35),
        (-0.5, -0.9),
        (0.5, -0.9),
        (1., -0.35),
        (1., 0.15_f32),
    ]
    .map(|(x, y): (f32, f32)| {
        let long = sqrt((x * x + y * y).into()) as f32;
        let (x, y) = (x / long, y / long);
        let along = |by: f32| Vec2 {
            x: top.x + x * by,
            y: top.y + y * by,
        };
        let droop = if x.abs() > 0.6 { 10. } else { 0. };
        let tip = along(30.).offset(0., droop);
        let side = Vec2 {
            x: -y * 5.,
            y: x * 5.,
        };
        let waist = along(12.);
        let shift = |sign: f32| Vec2 {
            x: waist.x + side.x * sign,
            y: waist.y + side.y * sign,
        };
        [top, shift(1.), tip, shift(-1.)]
    });
    let mut sheet = Sheet::new(AREA);
    for frond in &fronds {
        for (k, &from) in frond.iter().enumerate() {
            sheet.line(from, frond[(k + 1) % 4], edge(leaf), 2);
        }
    }
    sheet.fabric = Some(fabric);
    for frond in &fronds {
        sheet.polygon(frond, leaf);
    }
    sheet.fabric = None;
    for frond in &fronds {
        sheet.line(frond[0], frond[2], vein, 1);
    }
    sheet.image
}
