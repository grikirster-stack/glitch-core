//! Вода и рыба в кадре: рыбки, рачки и таблички запаса, кого поймает клавиша E и что делать с ведром
//! (scripts/entities/water_life.gd, `HUD._hint_for`).
use super::Scene;
use mur_glitch_core::{
    canvas::{Canvas, Rect},
    catalog::Item,
    critters, machines, paws,
    sound::Sound,
    world::{work::Cast, STEP},
};

/// Рачок с клешнями и хвост рыбки не выходят за свою точку дальше.
const TAIL: f32 = 8.;
/// Вылитая вода долетает до лавы за столько секунд.
const HISSES: f64 = 2.;

impl Scene {
    /// Живность в кадре, а над водой рядом с котиком — сколько в ней рыбы.
    pub(super) fn draw_critters(&self, sketch: &mut Canvas, frame: Rect) {
        let near = frame.grow(TAIL);
        let life = &self.world.critters;
        let swims = life.list.iter().filter(|critter| critter.gone <= 0.);
        for critter in swims.filter(|critter| near.contains(critter.at.x, critter.at.y)) {
            critters::draw(sketch, critter, life.time);
        }
        for label in life.labels_near(self.world.hero.position) {
            machines::stock(sketch, label.at, label.fish, label.cap);
        }
    }

    /// Кого поймает клавиша E. Без лап рыбку не поймать.
    pub(super) fn prey(&self) -> Option<usize> {
        let prey = self.world.prey(self.world.aim_cell(self.aimed()));
        prey.filter(|_| !self.world.hero.is_shaped())
    }

    /// Рыбка или рачок у лапок. Постройка под прицелом говорит о себе.
    pub(super) fn catch_words(&self) -> Option<&'static str> {
        let prey = self.prey().filter(|_| self.pointed().is_none())?;
        Some(if self.world.critters.list[prey].is_crab {
            "E - поймать рачка"
        } else {
            "E - поймать рыбку"
        })
    }

    /// Закинута ли эта удочка, и если да — ждут ли ещё поклёвки.
    pub(super) fn cast(&self, i: usize) -> Option<bool> {
        match self.world.rod(i)?.cast {
            Cast::Idle => None,
            Cast::Waits(_) => Some(true),
            Cast::Bites(_) => Some(false),
        }
    }

    /// Ведро в лапе: что с ним сделает правая кнопка.
    pub(super) fn bucket_words(&self) -> Option<&'static str> {
        let held = self.world.bag.selected_stack().item;
        let (on_keys, on_screen) = match held {
            Item::BUCKET => (
                "ПКМ по воде - зачерпнуть ведро",
                "Тап по воде - зачерпнуть ведро",
            ),
            Item::BUCKET_WATER => ("ПКМ - вылить воду", "Тап - вылить воду"),
            Item::BUCKET_FISH => (
                "ПКМ по своему пруду - выпустить рыбку",
                "Тап по своему пруду - выпустить рыбку",
            ),
            _ => return None,
        };
        Some(if self.by_touch() { on_screen } else { on_keys })
    }

    /// Сделала ли лапа на этом шаге своё дело этой вещью.
    pub(super) fn has_used(&self, thing: Item) -> bool {
        let used =
            |event: &paws::Event| matches!(event, paws::Event::Used { item, .. } if *item == thing);
        self.world.paws.events.iter().any(used)
    }

    /// Первое полное ведро: зачем котику вода. Первое, вылитое на лаву: почему она стала камнем и куда делась вода.
    pub(super) fn hear_bucket(&mut self) {
        self.pours = if self.has_used(Item::BUCKET_WATER) {
            HISSES
        } else {
            (self.pours - STEP).max(0.)
        };
        let hisses = self.cues.iter().any(|cue| cue.sound == Sound::LavaHiss);
        if self.pours > 0. && hisses && !std::mem::replace(&mut self.has_quenched, true) {
            self.say("Пш-ш! Вода остужает лаву в камень и уходит паром: ведра хватает на 4 клетки");
        }
        if self.has_used(Item::BUCKET) && !std::mem::replace(&mut self.has_scooped, true) {
            self.say(
                "Ведро полное! Вылей воду в яму: шесть клеток воды — уже пруд, в нём можно \
                 разводить рыбу",
            );
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{
        scene::{
            tests::{live, pier, terrace},
            Press,
        },
        Action,
    };
    use mur_glitch_core::{art::SIZE, inventory::Stack, math::Vec2};

    fn plate(scene: &Scene) -> String {
        let words = scene.plate_words().map(|(lines, _)| lines.join("; "));
        words.unwrap_or_default()
    }

    fn press(scene: &mut Scene, key: Action) {
        scene.step(|_| false, Press::default());
        scene.step(|action| action == key, Press::default());
    }

    #[test]
    fn the_key_catches_a_critter_instead_of_opening_the_bag() {
        let mut scene = terrace();
        live(&mut scene, 0.1);
        let away = Vec2::default();
        for (is_crab, words) in [(true, "E - поймать рачка"), (false, "E - поймать рыбку")]
        {
            let list = &scene.world.critters.list;
            let is_same = |critter: &mur_glitch_core::world::Critter| critter.is_crab == is_crab;
            let i = list.iter().position(is_same).unwrap();
            scene.step(|_| false, Press::default());
            scene.world.critters.list[i].at = scene.world.hero.position;
            assert_eq!(plate(&scene), words);
            scene.step(|action| action == Action::Use, Press::default());
            assert!(!scene.has_window(), "{words}");
            scene.world.critters.list[i].at = away;
        }
        press(&mut scene, Action::Use);
        assert!(scene.has_window(), "рядом никого — E открывает рюкзак");
    }

    #[test]
    fn swimmers_are_drawn_only_near_the_frame() {
        let mut scene = terrace();
        live(&mut scene, 0.1);
        let commands = |scene: &mut Scene| {
            scene.settle();
            scene.sketch.list.len()
        };
        let empty = commands(&mut scene);
        scene.world.critters.list[0].at = scene.world.hero.position.offset(40., 0.);
        assert_eq!(commands(&mut scene), empty + 5, "рыбка — пять кусочков");
        scene.world.critters.list[0].gone = 1.;
        assert_eq!(commands(&mut scene), empty);
    }

    #[test]
    fn a_bucket_says_what_it_is_for() {
        let (mut scene, _) = pier(4.);
        scene.pointer = (0, 0);
        scene.world.bag.slots[0] = Stack::new(Item::BUCKET, 1);
        scene.world.hero.position.x -= 48.;
        live(&mut scene, 0.1);
        assert_eq!(plate(&scene), "ПКМ по воде - зачерпнуть ведро");
        scene.world.hero.position.x += 48.;
        live(&mut scene, 0.5);
        let scoop = |scene: &mut Scene| {
            let (left, top) = scene.corner();
            let at = (104 * SIZE + 8 - left, 14 * SIZE + 8 - top);
            let press = Press {
                at,
                second: true,
                ..Press::default()
            };
            scene.step(|_| false, press);
            scene.step(|_| false, Press::default());
            scene.world.bag.selected_stack().item
        };
        assert_eq!(scoop(&mut scene), Item::BUCKET_WATER);
        let teaches = |scene: &Scene| {
            let mut notes = scene.notes.notes().iter();
            notes.any(|note| note.original().starts_with("Ведро полное!"))
        };
        assert!(teaches(&scene));
        scene.world.bag.slots[0] = Stack::new(Item::BUCKET_FISH, 1);
        assert_eq!(scoop(&mut scene), Item::BUCKET);
        let notes = scene.notes.notes().iter().map(|note| note.original());
        let notes: Vec<_> = notes.collect();
        let let_go = "Рыбка выпущена: рыбы 5 из 9.";
        assert!(
            notes.iter().any(|note| note.starts_with(let_go)),
            "{notes:?}"
        );
        assert!(!notes.iter().any(|note| note.contains("не работает")));
    }
}
