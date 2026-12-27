//! Что при котике и как он отвечает на случившееся: вещь в лапе, реакции на мордочке и луч, которым
//! он копает. Рисунки — engine/src/props.rs, engine/src/reactions.rs и engine/src/dig.rs.
use super::Scene;
use mur_glitch_core::{
    body::center,
    canvas::Canvas,
    catalog::balance::CLAW_PICKS,
    dig::Dig,
    elytra::Elytra,
    math::Vec2,
    nap::Kit,
    props::{Flashlight, Held, Net},
    skis::Ride,
    world::STEP,
};

impl Scene {
    /// Шаг мира прошёл, и на то, что в нём случилось, котик отвечает мордочкой.
    pub(super) fn react(&mut self) {
        let hero = &self.world.hero;
        let swims = self.indoors.is_none() && hero.is_in_water(&self.space());
        self.reactions
            .step(&self.world.hero, swims, self.less_glitch, STEP);
    }

    /// На чём котик едет, что у него в лапе и за спиной.
    pub(super) fn kit(&self, ride: Ride) -> Kit {
        let (world, hero) = (&self.world, &self.world.hero);
        let item = world.bag.selected_stack().item;
        let daylight = if world.is_underground() {
            0.
        } else {
            world.clock.daylight()
        };
        let light = || Flashlight::of(hero, item, daylight, self.sky.hour().ambient);
        let net = Net::of(hero, item).map(Held::Net);
        Kit {
            ride,
            wings: Elytra::of(hero, world.has_wings()),
            held: net.or_else(|| light().map(Held::Flashlight)),
            floats: hero.floats,
            dives: self.indoors.is_none() && hero.head_in_water(&self.space()),
            reactions: (!self.less_glitch).then_some(self.reactions),
        }
    }

    /// Луч, трещины и кирка там, где котик копает. `at` — середина его тела, `paw` — лапка от неё.
    pub(super) fn draw_dig(&self, sketch: &mut Canvas, at: Vec2, paw: Vec2) {
        let Some((cell, done)) = self.world.paws.digs() else {
            return;
        };
        let (bag, catalog) = (&self.world.bag, &self.world.catalog);
        let pick = bag.pick_tier().checked_sub(1);
        let dig = Dig {
            paw,
            cell: center(cell) - at,
            done,
            pick: pick.map(|i| catalog.item(CLAW_PICKS[i].0).color),
        };
        sketch.move_to(at);
        dig.draw(sketch);
    }
}

#[cfg(test)]
mod tests {
    use super::{super::tests::terrace, *};
    use crate::{render::Canvas as Paper, Action, Press};
    use mur_glitch_core::{
        canvas::{Draw, Rect},
        catalog::{Item, Rgba, Tile},
        inventory::Stack,
        world::Pace,
    };

    /// Полоса раскопанного под лучом.
    const BAR: Rgba = Rgba::rgb(1.0, 0.78, 0.28);

    fn count(scene: &mut Scene, wanted: impl Fn(&Draw) -> bool) -> usize {
        scene.settle();
        scene.sketch.list.iter().filter(|draw| wanted(draw)).count()
    }

    #[test]
    fn a_digging_cat_shows_the_beam_in_the_world_and_no_second_bar_above_it() {
        let mut scene = terrace();
        scene.world.set_tile(102, 13, Tile::STONE.0);
        let bar = |draw: &Draw| matches!(draw, Draw::Rect(Rect { h, .. }, color) if *color == BAR && *h == 2.5);
        assert_eq!(count(&mut scene, bar), 0);
        for _ in 0..10 {
            let (left, top) = scene.corner();
            let press = Press {
                at: (102 * 16 + 8 - left, 13 * 16 + 8 - top),
                main: true,
                ..Press::default()
            };
            scene.step(|_| false, press);
        }
        assert!(scene.world.paws.digs().is_some() && scene.world.works_ahead());
        assert_eq!(count(&mut scene, bar), 1);
        let bare = scene.sketch.list.len();
        // С киркой в рюкзаке коготь виден в лапке: семь частей по два треугольника.
        scene.world.bag.slots[5] = Stack::new(Item::CLAW_PICK, 1);
        scene.settle();
        assert_eq!(scene.sketch.list.len(), bare + 14);

        let (wide, tall) = scene.shape.size;
        let mut pixels = vec![0; (wide * tall) as usize];
        scene.draw_aim(&mut Paper::new(&mut pixels, (wide, tall)));
        let (left, top) = scene.corner();
        let dot =
            |x: i32, y: i32| pixels[((13 * 16 - top + y) * wide + 102 * 16 - left + x) as usize];
        assert_eq!(dot(0, 0), 0xffe3_b341, "рамка прицела на месте");
        assert_eq!(dot(4, 11), 0, "а полоса одна, в мире");
        scene.step(|_| false, Press::default());
        assert_eq!(count(&mut scene, bar), 0);
    }

    #[test]
    fn the_flashlight_lights_the_night_and_the_night_does_not_dim_it() {
        let mut scene = terrace();
        (scene.world.clock.pace, scene.world.clock.time) = (Pace::Workshop, 0.9);
        let slot = scene.world.bag.selected;
        let mut shine = |item: Item| {
            scene.world.bag.slots[slot] = Stack::new(item, 1);
            let cones = count(&mut scene, |draw| matches!(draw, Draw::Cone(..)));
            // Точка в двадцати точках перед котиком, на высоте его лапки.
            let (left, top) = scene.corner();
            let at = scene.world.hero.position.offset(20., 3.);
            let (x, y) = (at.x as i32 - left, at.y as i32 - top);
            let dot = scene.shot()[(y * scene.shape.size.0 + x) as usize];
            let [_, red, _, blue] = dot.to_be_bytes().map(i32::from);
            (cones, red - blue, red)
        };
        let (dark, light) = (shine(Item::LAMP), shine(Item::FLASHLIGHT));
        assert_eq!((dark.0, light.0), (0, 1));
        assert!(
            light.2 > dark.2 + 40,
            "луч тёплый и яркий: {dark:?} и {light:?}"
        );
        assert!(light.1 > dark.1);
    }

    #[test]
    fn the_face_answers_a_pulse_unless_the_player_wants_less_glitch() {
        let mut faces = Vec::new();
        for calm in [false, true] {
            let mut scene = terrace();
            scene.less_glitch = calm;
            scene.settle();
            let before = scene.sketch.list.len();
            scene.choose(Action::Pulse);
            scene.step(|_| false, Press::default());
            scene.settle();
            faces.push(scene.sketch.list.len() - before);
        }
        // Кольцо импульса видно и так, а прядки, искры и глаза — только без «поменьше глитча».
        assert!(faces[0] > faces[1] + 40, "{faces:?}");
    }
}
