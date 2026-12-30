//! Что при котике и как он отвечает на случившееся: вещь в лапе, реакции на мордочке и луч, которым
//! он копает. Рисунки — engine/src/props.rs, engine/src/reactions.rs и engine/src/dig.rs.
use super::{paint::Shown, Scene};
use mur_glitch_core::{
    body::center,
    canvas::Canvas,
    catalog::{balance::CLAW_PICKS, Item, Rgba},
    dig::Dig,
    elytra::Elytra,
    math::Vec2,
    nap::Kit,
    paws::Cell,
    props::{Flashlight, Held, Net},
    skis::Ride,
    world::{GameWorld, STEP},
};

/// Что при котике и чем заняты его лапы. Поля мира достаются котикам по очереди, поэтому о друге это
/// запоминаем.
#[derive(Clone, Copy, Default)]
pub(super) struct Gear {
    /// Вещь в лапе и есть ли в рюкзаке элитры.
    held: Item,
    wings: bool,
    /// Он так глубоко, что дневной свет туда не доходит.
    deep: bool,
    /// Лапка вытянута вперёд.
    pub works: bool,
    /// Клетка под лучом, сколько в ней раскопано, и цвет кирки.
    digs: Option<(Cell, f64)>,
    pick: Option<Rgba>,
    /// Огонёк переклички: отозвался он или молчит.
    pub lamp: Option<bool>,
}

impl Gear {
    /// О котике, которому сейчас достались поля мира.
    pub fn of(world: &GameWorld) -> Self {
        let pick = world.bag.pick_tier().checked_sub(1);
        Self {
            held: world.bag.selected_stack().item,
            wings: world.has_wings(),
            deep: world.is_underground(),
            works: world.works_ahead(),
            digs: world.paws.digs(),
            pick: pick.map(|i| world.catalog.item(CLAW_PICKS[i].0).color),
            lamp: world.lamp(),
        }
    }
}

impl Scene {
    /// Шаг мира прошёл, и на то, что в нём случилось, котик отвечает мордочкой.
    pub(super) fn react(&mut self) {
        let hero = &self.world.hero;
        let swims = self.indoors.is_none() && hero.is_in_water(&self.space());
        self.reactions
            .step(&self.world.hero, swims, self.less_glitch, STEP);
    }

    /// На чём котик едет, что у него в лапе и за спиной.
    pub(super) fn kit(&self, cat: &Shown, ride: Ride) -> Kit {
        let Shown { hero, gear, .. } = *cat;
        let daylight = if gear.deep {
            0.
        } else {
            self.world.clock.daylight()
        };
        let light = || Flashlight::of(hero, gear.held, daylight, self.sky.hour().ambient);
        let net = Net::of(hero, gear.held).map(Held::Net);
        Kit {
            ride,
            wings: Elytra::of(hero, gear.wings),
            held: net.or_else(|| light().map(Held::Flashlight)),
            floats: hero.floats,
            dives: self.indoors.is_none() && hero.head_in_water(&self.space()),
            // Кто просил поменьше глитча, увидит только звёздочки от ушиба, и они стоят.
            reactions: (!self.less_glitch || cat.reactions.is_dizzy()).then_some(*cat.reactions),
            digs: gear.digs.is_some(),
        }
    }
}

/// Луч, трещины и кирка там, где котик копает. `at` — середина его тела, `paw` — лапка от неё.
pub(super) fn draw_dig(sketch: &mut Canvas, gear: &Gear, at: Vec2, paw: Vec2) {
    let Some((cell, done)) = gear.digs else {
        return;
    };
    let dig = Dig {
        paw,
        cell: center(cell) - at,
        done,
        pick: gear.pick,
    };
    sketch.move_to(at);
    dig.draw(sketch);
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

    /// Упал и ушибся — над головой звёздочки. Кто просил поменьше глитча, видит их тоже, но они стоят на месте.
    #[test]
    fn stars_after_a_fall_are_there_even_with_less_glitch() {
        for calm in [false, true] {
            let mut scene = terrace();
            scene.less_glitch = calm;
            let at = scene.world.hero.position;
            scene.world.hero.teleport(at.offset(0., -11. * 16.));
            let mut steps = 0;
            while !scene.reactions.is_dizzy() {
                scene.step(|_| false, Press::default());
                steps += 1;
                assert!(steps < 200, "не упал");
            }
            let gold = |scene: &mut Scene| {
                scene.settle();
                let hero = scene.world.hero.position;
                let stars = scene.sketch.list.iter().filter_map(|draw| match draw {
                    Draw::Rect(rect, color) if color.alpha(1.) == Rgba::opaque(0xFFE45C) => {
                        Some((f64::from(rect.x) - hero.x(), f64::from(rect.w)))
                    }
                    _ => None,
                });
                stars.collect::<Vec<_>>()
            };
            for _ in 0..30 {
                scene.step(|_| false, Press::default());
            }
            let before = gold(&mut scene);
            for _ in 0..12 {
                scene.step(|_| false, Press::default());
            }
            assert!(before.len() >= 15, "{before:?}");
            assert_eq!(before == gold(&mut scene), calm);
        }
    }
}
