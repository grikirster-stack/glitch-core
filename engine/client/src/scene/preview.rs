//! Предпросмотр стройки (scripts/ui/build_fx.gd): призрак вещи из лапы под курсором и пунктир луча у погасших ламп.
//! Что куда встанет, решает engine/src/world/aim.rs.
use super::{
    crew::{DENIED, FITS},
    links::{draw_border, SHADE},
    Scene,
};
use mur_glitch_core::{
    art::SIZE,
    body::center,
    canvas::{Canvas, Rect},
    catalog::{balance::BEAM_LEN, Machine, Place, Rgba, Slope},
    math::Vec2,
    world::{Preview, Shows},
    worldgen::Cell,
};

const BEAM: Rgba = Rgba::rgb(1., 0.92, 0.55);
/// Насколько видны лампа под курсором и остальные рядом, а у призрака — встанет ли он.
const AIMED: f64 = 1.;
const NEAR: f64 = 0.45;
const READY: f64 = 0.9;
const WRONG: f64 = 0.35;

impl Scene {
    pub(super) fn draw_preview(&self, sketch: &mut Canvas) {
        let world = &self.world;
        if self.has_window() || !self.is_up() {
            return;
        }
        let cell = world.aim_cell(self.aimed());
        for (lamp, dir) in world.dark_lamps() {
            let bright = if lamp == cell { AIMED } else { NEAR };
            self.draw_path(sketch, lamp, dir, bright);
        }
        // Палец закрыл бы призрак собой, а касание ставит вещь сразу.
        let preview = world.preview(cell).filter(|_| !self.by_touch());
        if let Some(preview) = preview {
            self.draw_thing_ghost(sketch, cell, preview);
        }
        sketch.move_to(Vec2::default());
    }

    fn draw_thing_ghost(&self, sketch: &mut Canvas, cell: Cell, preview: Preview) {
        let Preview { fits, shows, tall } = preview;
        sketch.move_to(center((cell.x, cell.y)));
        let seen = Rgba::WHITE.alpha(if fits { 0.55 } else { 0.3 });
        match shows {
            Shows::Thing(item) => {
                let side = SIZE as f32;
                let icon = self.gallery.album.icon(item);
                let place = Rect::new(-side / 2., -side / 2., side, side);
                sketch.region(icon, place, Rect::new(0., 0., side, side), seen);
                // Новая лампа смотрит вправо.
                let place = self.world.catalog.item(item).place;
                if let Place::Machine(Machine::Burner | Machine::Collector) = place {
                    self.draw_path(sketch, cell, 0, if fits { READY } else { WRONG });
                }
            }
            Shows::Snow(slope) => sketch.fan(&corners(slope), seen),
            Shows::Frame => {}
        }
        let color = if fits { FITS } else { DENIED };
        draw_border(sketch, cell, tall, color.alpha(0.9));
    }

    /// Куда лампа посветит: точки в клетках воздуха, дальние тусклее, а у постройки, куда луч придёт, — рамка.
    fn draw_path(&self, sketch: &mut Canvas, lamp: Cell, dir: u8, bright: f64) {
        let (air, hit) = self.world.beam_path(lamp, dir);
        for (i, cell) in air.into_iter().enumerate() {
            sketch.move_to(center((cell.x, cell.y)));
            let fade = 1. - i as f64 / f64::from(BEAM_LEN) * 0.6;
            let dot = Rect::new(-1., -1., 3., 3.);
            // Тёмный ободок: жёлтую точку видно и на светлом небе.
            sketch.rect(dot.grow(1.), SHADE.alpha(0.35 * bright * fade));
            sketch.rect(dot, BEAM.alpha(0.8 * bright * fade));
        }
        if let Some(cell) = hit {
            draw_border(sketch, cell, 1, BEAM.alpha(0.75 * bright));
        }
    }
}

/// Снежный блок, горка или полублок в клетке вокруг начала координат.
fn corners(slope: Slope) -> Vec<Vec2> {
    let half = f64::from(SIZE) / 2.;
    let [left_low, right_low] = [Vec2::new(-half, half), Vec2::new(half, half)];
    let [left_top, right_top] = [Vec2::new(-half, -half), Vec2::new(half, -half)];
    match slope {
        Slope::Full => vec![left_top, right_top, right_low, left_low],
        Slope::Right => vec![right_top, right_low, left_low],
        Slope::Left => vec![left_top, right_low, left_low],
        Slope::Half => vec![
            Vec2::new(-half, 0.),
            Vec2::new(half, 0.),
            right_low,
            left_low,
        ],
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{
        scene::{
            crew::tests::{at, look, material_of, yard},
            light::Material,
        },
        screen::Device,
    };
    use mur_glitch_core::{canvas::Draw, catalog::Item, inventory::Stack};

    fn drawn(scene: &Scene) -> Vec<Draw> {
        let mut sketch = Canvas::default();
        scene.draw_preview(&mut sketch);
        sketch.list
    }

    /// Какого цвета рамка у призрака.
    fn border(scene: &Scene) -> Option<Rgba> {
        drawn(scene).last().map(|draw| match draw {
            Draw::Rect(_, color) => color.alpha(1.),
            other => panic!("{other:?}"),
        })
    }

    #[test]
    fn a_block_in_the_paw_is_green_where_it_fits_and_red_where_it_does_not() {
        let mut scene = yard(&[]);
        look(&mut scene, 2, 0.02, &[]);
        assert_eq!(border(&scene), None, "лапы пустые");
        let slot = scene.world.bag.selected;
        scene.world.bag.slots[slot] = Stack::new(Item::PLANKS, 9);
        assert_eq!(border(&scene), Some(FITS));
        let ghost = drawn(&scene);
        scene.settle();
        assert!(material_of(&scene, &ghost) == Material::Lit);
        look(&mut scene, 0, 0.02, &[]);
        assert_eq!(border(&scene), Some(DENIED), "тут стоит котик");
        look(&mut scene, 9, 0.02, &[]);
        assert_eq!(border(&scene), Some(DENIED), "сюда лапа не достаёт");
        look(&mut scene, 2, 0.02, &[]);
        scene.fit(scene.shape, Device::Touch);
        assert_eq!(border(&scene), None, "палец ставит сразу");
    }

    #[test]
    fn a_burner_shows_its_beam_before_it_is_placed_and_lit() {
        let mut scene = yard(&[(Machine::Mirror, 6)]);
        let slot = scene.world.bag.selected;
        scene.world.bag.slots[slot] = Stack::new(Item::BURNER, 1);
        look(&mut scene, 2, 0.02, &[]);
        let dots = |scene: &Scene| {
            let is_dot =
                |draw: &&Draw| matches!(draw, Draw::Rect(rect, _) if rect.w * rect.h == 9.);
            drawn(scene).iter().filter(is_dot).count()
        };
        assert_eq!(dots(&scene), 3, "до зеркала три клетки");
        scene.world.build(Machine::Burner, at(2)).unwrap();
        scene.world.bag.slots[slot] = Stack::EMPTY;
        look(&mut scene, 2, 0.02, &[]);
        let aimed = drawn(&scene);
        assert_eq!(dots(&scene), 3);
        look(&mut scene, 4, 0.02, &[]);
        assert_ne!(drawn(&scene), aimed, "курсор ушёл, и пунктир бледнее");
        scene.world.hero.position = scene.world.hero.position.offset(-16. * 6., 0.);
        assert!(drawn(&scene).is_empty(), "лампа далеко");
    }
}
