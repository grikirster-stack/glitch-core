//! Элитры и фейерверк на экране: как лететь, что сделает ракета и пламя у котика за спиной
//! (`HUD._hint_for`, `Player._on_item_first_seen` и `Player._tick_firework_trail`). Правила —
//! engine/src/world/wings.rs и engine/src/hero/glide.rs.
use super::{words::wings as words, Scene, STEP};
use mur_glitch_core::{
    catalog::Item,
    world::{Firework, GameWorld},
};

/// Быстрее этого котик падает, и пора раскрыть крылья.
const FALLS: f64 = 80.;
/// Пламя за спиной вспыхивает раз в столько секунд.
const FLASH: f64 = 0.025;

fn has_rocket(world: &GameWorld) -> bool {
    world.bag.count_of(Item::FIREWORK) > 0
}

impl Scene {
    /// Кнопка «ракета» видна, пока есть что пускать.
    pub(super) fn can_launch(&self) -> bool {
        has_rocket(&self.world)
    }

    /// Как раскрыть крылья, как ими править и что сделает ракета в лапе. У двери и в гондоле плашка
    /// говорит о них.
    pub(super) fn wing_words(&self) -> Option<&'static str> {
        let (world, touch) = (&self.world, self.by_touch());
        let hero = &world.hero;
        let falls = !hero.on_ground && !hero.climbing && hero.velocity.y() > FALLS;
        let words = if hero.on_liana {
            return None;
        } else if hero.glide.is_some() {
            words::steer(has_rocket(world), touch)
        } else if falls && world.has_wings() {
            words::unfurl(touch)
        } else if world.bag.selected_stack().item == Item::FIREWORK {
            words::launch(world.has_wings(), touch)
        } else {
            return None;
        };
        // Подошёл к друзьям у печки — плашка о них: с ракетой в лапе её зовут к ним на крышу.
        let is_near = self.cabin_words().is_some()
            || self.room_words().is_some()
            || self.lodge_words().is_some();
        (!is_near).then_some(words)
    }

    /// Первые элитры и первый фейерверк: что с ними делать. Об остальных вещах говорит справочник.
    pub(super) fn wing_lesson(&self, item: Item) -> Option<Vec<String>> {
        let touch = self.by_touch();
        Some(match item {
            Item::ELYTRA => vec![words::first_wings(touch).into(), words::RECIPE.into()],
            Item::FIREWORK => vec![words::first_rocket(self.world.has_wings(), touch).into()],
            _ => return None,
        })
    }

    /// При выдаче первого салюта подсказка о кнопке идёт перед поздравлением за гербарий.
    pub(super) fn rocket_lesson(&self, lines: &mut Vec<String>) {
        let lesson = words::first_rocket(self.world.has_wings(), self.by_touch());
        lines.insert(lines.len().saturating_sub(1), lesson.into());
    }

    /// Фейерверки этого шага: салют взлетает сам, а ракета за спиной вспыхивает и потом горит.
    pub(super) fn fire(&mut self) {
        let hero = &self.world.hero;
        for firework in &self.world.fireworks {
            match *firework {
                Firework::Salute { at, look } => {
                    let look = look.unwrap_or_else(|| self.fireworks.look());
                    self.fireworks.launch(at, look);
                }
                Firework::Burst { at, look } => self.fireworks.burst(at, look),
                Firework::Boost(who) => {
                    let cat = self.world.cat(who);
                    let back = cat.position.offset(0., 4.);
                    self.fireworks.puff(back, cat.velocity);
                }
            }
        }
        if !hero.is_boosting() {
            self.flame = 0.;
            return;
        }
        self.flame += STEP;
        while self.flame >= FLASH {
            self.flame -= FLASH;
            let nozzle = hero.position.offset(-5. * f64::from(hero.facing), 3.);
            self.fireworks.trail(nozzle, hero.velocity);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::{
        super::tests::{live, terrace},
        *,
    };
    use crate::{
        pad::Key,
        screen::{Device, Screen},
        Action,
    };
    use mur_glitch_core::{hero::SIZE, inventory::Stack, math::Vec2};

    fn put(scene: &mut Scene, slot: usize, item: Item, count: u32) {
        scene.world.bag.slots[slot] = Stack::new(item, count);
    }

    fn plate(scene: &Scene) -> String {
        let words = scene.plate_words().map(|(lines, _)| lines.join("; "));
        words.unwrap_or_default()
    }

    #[test]
    fn plate_teaches_to_fly() {
        let mut scene = terrace();
        scene.world.bag.selected = 1;
        put(&mut scene, 1, Item::FIREWORK, 3);
        live(&mut scene, 0.2);
        assert_eq!(plate(&scene), words::launch(false, false));
        put(&mut scene, 20, Item::ELYTRA, 1);
        assert_eq!(plate(&scene), words::launch(true, false));

        let hero = &mut scene.world.hero;
        hero.teleport(hero.position.offset(0., -200.));
        hero.velocity = Vec2::new(0., 150.);
        live(&mut scene, 0.15);
        assert_eq!(plate(&scene), words::unfurl(false));
        scene.step(|action| action == Action::Jump, Default::default());
        assert_eq!(plate(&scene), words::steer(true, false));
        put(&mut scene, 1, Item::NONE, 0);
        assert_eq!(plate(&scene), words::steer(false, false));
    }

    #[test]
    fn first_wings_and_rockets_are_explained() {
        let mut scene = terrace();
        let find = |scene: &mut Scene, item| {
            let seen = scene.world.bag.seen;
            let world = &mut scene.world;
            world.bag.add(&world.catalog, Stack::new(item, 1));
            scene.discover(seen);
        };
        let said = |scene: &Scene, words: &str| {
            let notes = scene.notes.notes();
            notes.iter().any(|note| note.text.contains(words))
        };
        find(&mut scene, Item::FIREWORK);
        assert!(said(&scene, words::first_rocket(false, false)));
        find(&mut scene, Item::ELYTRA);
        assert!(said(&scene, words::first_wings(false)) && said(&scene, words::RECIPE));
    }

    #[test]
    fn rocket_key_and_button_launch_what_is_in_the_bag() {
        const PHONE: Screen = Screen {
            size: (2400, 1080),
            dpi: 420,
            insets: [96, 0, 0, 0],
        };
        let mut scene = terrace();
        scene.fit(PHONE.frame(), Device::Touch);
        live(&mut scene, 0.2);
        assert!(!scene.has_key(Key::Rocket), "пускать нечего");
        put(&mut scene, 20, Item::FIREWORK, 2);
        assert!(scene.has_key(Key::Rocket));
        let round = scene.pad.key(Key::Rocket);
        scene.put_finger(1, (round.x, round.y));
        scene.lift_finger(1);
        live(&mut scene, 0.1);
        assert_eq!(scene.world.bag.count_of(Item::FIREWORK), 1);
        assert!(!scene.fireworks.is_over(), "салют в небе");

        // С элитрами та же ракета несёт котика вверх, а за спиной у него пламя.
        live(&mut scene, 0.5);
        put(&mut scene, 21, Item::ELYTRA, 1);
        let ground = scene.world.hero.position.y();
        scene.step(|action| action == Action::Rocket, Default::default());
        live(&mut scene, 0.5);
        assert!(scene.world.hero.is_boosting() && scene.flame > 0.);
        assert!(scene.world.hero.position.y() < ground - SIZE.y());
        assert!(!scene.has_key(Key::Rocket));
        live(&mut scene, 1.5);
        assert_eq!(scene.flame, 0.);
    }
}
