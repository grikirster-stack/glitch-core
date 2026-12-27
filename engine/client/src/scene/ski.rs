//! Санки, лыжи и доска: как на них ездить, что сказать лыжнику и что написано на табло.
use super::{words::ski as words, Scene, STEP};
use crate::text;
use mur_glitch_core::{
    canvas,
    catalog::Rgba,
    hero::{Hero, SPEED},
    world::Run,
};

/// О том, как садиться с трамплина, напоминаем не чаще, секунды.
const REMIND: f64 = 20.;
/// Буквы на табло: первая строка, числа и посадка, после которой котик разбился.
const TITLE: Rgba = Rgba::opaque(0x7FE6D2);
const LED: Rgba = Rgba::opaque(0xFFD86E);
const CRASH: Rgba = Rgba::opaque(0xFF7A6E);

/// Что лыжнику уже говорили.
#[derive(Default)]
pub(super) struct Skis {
    /// Сколько секунд не говорить о трамплине снова.
    launched: f64,
    /// Котик знает, что по снежной крыше тоже едут.
    has_ridden_roof: bool,
}

impl Skis {
    /// Что сказать о прошедшем шаге.
    fn watch(&mut self, hero: &Hero, has_wings: bool, touch: bool) -> Option<String> {
        self.launched = (self.launched - STEP).max(0.);
        let feats = hero.feats;
        if let Some(tiles) = feats.eased {
            return Some(words::eased(tiles));
        }
        if feats.launched && self.launched == 0. {
            self.launched = REMIND;
            return Some(words::launched(hero.gear, has_wings, touch));
        }
        let on_roof = hero.gear.is_some() && hero.snowy_roof().is_some();
        let is_new = on_roof && !std::mem::replace(&mut self.has_ridden_roof, true);
        is_new.then(|| words::roof(touch).into())
    }
}

impl Scene {
    /// Трамплин, мягкая посадка и рекорды.
    pub(super) fn cheer(&mut self) {
        let (world, touch) = (&self.world, self.by_touch());
        if let Some(words) = self.skis.watch(&world.hero, world.has_wings(), touch) {
            self.say(&words);
        }
        for best in self.world.bests.clone() {
            self.announce(words::best(best));
        }
    }

    /// Как катиться. `rides` — пока котик едет, иначе — когда больше подсказать нечего.
    pub(super) fn ride_words(&self, rides: bool) -> Option<&'static str> {
        let world = &self.world;
        let gear = world.bag.selected_stack().item.ski_gear()?;
        let is_fast = world.hero.velocity.x().abs() > SPEED;
        match world.hero.gear {
            Some(_) => (!rides || is_fast).then(|| words::slide(self.by_touch())),
            None => (!rides).then(|| words::find_snow(gear)),
        }
    }

    /// Строки на доске рекордов. Кто их поставил, говорит плашка.
    pub(super) fn draw_records(&self, sketch: &mut canvas::Canvas) {
        let records = &self.world.records;
        let last = records.last.as_ref().map(|&(run, _)| run);
        let color = match last {
            Some(Run::Crash(_)) => CRASH,
            Some(_) => LED,
            None => TITLE,
        };
        let rows = [
            ("Курорт".into(), TITLE),
            (words::jump(records.jump.0), LED),
            (words::speed(records.speed.0), LED),
            (words::last(last), color),
        ];
        for (row, (line, color)) in (0..).zip(rows) {
            text::write(sketch, (-48, -48 + row * 9), &line, color);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::{super::paint::Gallery, *};
    use mur_glitch_core::{
        cat::Look,
        catalog::Item,
        inventory::Stack,
        math::Vec2,
        skills::Skills,
        terrain::Biome,
        world::{Best, GameWorld, Player},
    };
    use std::rc::Rc;

    #[test]
    fn board_has_room_for_every_line() {
        let runs = [Run::Jump(999.), Run::Crash(999.), Run::Speed(99)];
        let last = runs.map(|run| words::last(Some(run)));
        let lines = [words::jump(999.), words::speed(99), words::last(None)];
        for line in lines.iter().chain(&last) {
            assert!(text::width(line, 1) <= 96, "«{line}» не влезет на доску");
        }
    }

    #[test]
    fn landing_advice_comes_once_in_a_while() {
        let mut skis = Skis::default();
        let mut hero = Hero::new(Vec2::default());
        (hero.gear, hero.feats.launched) = (Some(Item::SNOWBOARD), true);
        assert!(skis.watch(&hero, false, false).unwrap().contains("сальто"));
        assert_eq!(skis.watch(&hero, false, false), None);
        hero.feats.launched = false;
        for _ in 0..(REMIND / STEP) as i32 {
            assert_eq!(skis.watch(&hero, false, false), None);
        }
        (hero.gear, hero.feats.launched) = (Some(Item::SLED), true);
        assert!(!skis.watch(&hero, false, false).unwrap().contains("сальто"));
        hero.feats.eased = Some(9);
        assert!(skis
            .watch(&hero, false, false)
            .unwrap()
            .contains("Мягкая посадка"));
    }

    #[test]
    fn plate_teaches_to_ride_and_names_the_champions() {
        let player = Player {
            hotbar: 10,
            skills: Skills::default(),
            auto_step: false,
        };
        let mut world = GameWorld::new(31337, Biome::Snow, player);
        let resort = world.land.resort.unwrap();
        world.bag.slots[0] = Stack::new(Item::SKIS, 1);
        world.records.speed = (71, "Мурзик".into());
        let place = Some((resort.x + 30, resort.floor - 1));
        let mut scene = Scene::new(Rc::new(Gallery::new()), world, Look(0), place);
        let plate = |scene: &Scene| scene.plate_words().unwrap().0;
        assert_eq!(plate(&scene), [words::find_snow(Item::SKIS)]);
        for _ in 0..30 {
            scene.step(|_| false, Default::default());
        }
        assert_eq!(plate(&scene), [words::slide(false)]);
        let board = (resort.x + 53, resort.floor - 1);
        scene.world.hero.position =
            Vec2::new((board.0 * 16 - 20).into(), scene.world.hero.position.y());
        scene.camera = scene.aim();
        let (left, top) = scene.corner();
        scene.pointer = (board.0 * 16 + 8 - left, board.1 * 16 + 8 - top);
        assert_eq!(plate(&scene)[0], "Скорость 71 км/ч, Мурзик");
        scene.world.bests = vec![Best::Speed(80), Best::Jump(12)];
        scene.cheer();
        let speed = words::best(Best::Speed(80));
        let jump = words::best(Best::Jump(12));
        assert_eq!(scene.notes.notes().len(), 2);
        scene.check_news(&speed, &jump);
    }
}
