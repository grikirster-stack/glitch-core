//! Санки, лыжи и доска: как на них ездить, что сказать лыжнику и что написано на табло.
use super::{words::ski as words, Scene, STEP};
use crate::{
    render::{Canvas, DIGITS},
    text,
};
use mur_glitch_core::{
    canvas,
    catalog::{balance::RENT_WARN, Item, Rgba},
    hero::{Hero, SPEED},
    world::{rental_clock, Run},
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

    /// Остаток срока только на прокатной копии. Пока котик докатывается, часов уже нет.
    pub(super) fn draw_rental_clock(
        &self,
        canvas: &mut Canvas,
        item: Item,
        (x, y, side): (i32, i32, i32),
    ) {
        let Some(gear) = item.ski_gear().filter(|&gear| gear != item) else {
            return;
        };
        let left = self.world.rent_seconds(gear);
        if left <= 0. {
            return;
        }
        let color = if left <= RENT_WARN {
            0xff8a6e
        } else {
            0xffd86e
        };
        let clock = rental_clock(left);
        let wide = text::width(&clock, 1);
        let (right, low) = (x + side - 2, y + side - 2);
        if wide + 5 <= side {
            canvas.outlined(right - wide, low - 8, &clock, color);
            return;
        }
        // В узком ряду цифры 3 × 5. Если даже так тесно (120:00 в 20 точек),
        // минуты пишем над секундами.
        let mut u = right;
        let mut v = low - 5;
        let split = clock.len() as i32 * 4 - 3 > side - 3;
        for ch in clock.bytes().rev() {
            if split && ch == b':' {
                u = right;
                v -= 6;
            }
            let width = if ch == b':' { 1 } else { 3 };
            u -= width;
            if u <= x {
                break;
            }
            canvas.rect(u - 1, v - 1, width + 2, 7, super::hud::PLATE);
            if ch == b':' {
                canvas.rect(u, v + 1, 1, 1, color);
                canvas.rect(u, v + 3, 1, 1, color);
            } else {
                let bits = DIGITS[usize::from(ch - b'0')];
                for dot in (0..15).filter(|dot| bits >> (14 - dot) & 1 == 1) {
                    canvas.rect(u + dot % 3, v + dot / 3, 1, 1, color);
                }
            }
            u -= 1;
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
        let lang = self.lang;
        let rows = [
            (lang.text("Курорт").into(), TITLE),
            (words::jump(lang, records.jump.0), LED),
            (words::speed(lang, records.speed.0), LED),
            (words::last(lang, last), color),
        ];
        for (row, (line, color)) in (0..).zip(rows) {
            text::write_in(sketch, lang, (-48, -48 + row * 9), &line, color);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::{
        super::{paint::Gallery, tests::terrace, Press},
        *,
    };
    use crate::{screen::Device, Action};
    use mur_glitch_core::{
        cat::Look,
        inventory::Stack,
        math::Vec2,
        skills::Skills,
        terrain::Biome,
        world::{Best, GameWorld, Player},
    };
    use std::rc::Rc;

    /// На каждом языке, и ни слова по-русски, кроме самого русского.
    #[test]
    fn board_has_room_for_every_line() {
        use crate::tr::Lang;
        for code in ["ru", "en", "es", "pt", "id", "tr"] {
            let lang = Lang::from_code(code);
            let runs = [Run::Jump(999.), Run::Crash(999.), Run::Speed(99)];
            let last = runs.map(|run| words::last(lang, Some(run)));
            let lines = [
                lang.text("Курорт").to_owned(),
                words::jump(lang, 999.),
                words::jump(lang, 0.),
                words::speed(lang, 99),
                words::speed(lang, 0),
                words::last(lang, None),
            ];
            for line in lines.iter().chain(&last) {
                assert!(
                    text::width(line, 1) <= 96,
                    "{code}: «{line}» не влезет на доску"
                );
                let is_russian = line.chars().any(|ch| matches!(ch, 'А'..='я' | 'Ё' | 'ё'));
                assert_eq!(is_russian, code == "ru", "{code}: {line}");
            }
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

    fn resort_scene(right: i32) -> Scene {
        let player = Player {
            hotbar: 10,
            skills: Skills::default(),
            auto_step: false,
        };
        let mut world = GameWorld::new(31337, Biome::Snow, player);
        let resort = world.land.resort.unwrap();
        world.bag.slots[0] = Stack::new(Item::SKIS, 1);
        let place = Some((resort.x + right, resort.floor - 1));
        Scene::new(Rc::new(Gallery::new()), world, Look(0), place)
    }

    #[test]
    fn claim_the_resort_then_right_click_to_choose_and_use_to_rent() {
        let mut scene = resort_scene(5);
        let plate = |s: &Scene| s.plate().unwrap().1.join(" ");
        assert_eq!(plate(&scene), "E - занять прокат: он ничей");
        let cell = scene.target().unwrap().cell;
        let (left, top) = scene.corner();
        let at = (cell.x * 16 + 8 - left, cell.y * 16 + 8 - top);
        let use_key = |scene: &mut Scene| scene.step(|a| a == Action::Use, Press::default());
        use_key(&mut scene);
        // Рядом висит длинная табличка курорта, поэтому сначала видна лишь первая строка.
        assert!(scene
            .lines
            .lines
            .iter()
            .any(|line| line.text.starts_with("Прокат теперь твой")));
        assert_eq!(scene.keys.assign(b'E', b'R'), None);
        assert_eq!(plate(&scene), "R - санки бесплатно · ПКМ - выбрать");
        assert!(!scene.click(at, true));
        scene.step(
            |_| false,
            Press {
                at,
                second: true,
                ..Press::default()
            },
        );
        scene.play_with(Device::Gamepad);
        assert_eq!(plate(&scene), "X - лыжи бесплатно · LT - выбрать");
        use_key(&mut scene);
        assert_eq!(scene.world.bag.selected_stack().item, Item::RENT_SKIS);
        assert!(scene
            .notes
            .notes()
            .iter()
            .any(|n| n.original().starts_with("Прокат: лыжи на ")));
    }

    #[test]
    fn hotbar_clock_fits_and_only_warns_on_the_rented_copy() {
        let mut scene = terrace();
        let clock = |scene: &Scene, item, side| {
            let mut dots = vec![0; 48 * 48];
            let mut canvas = Canvas::new(&mut dots, (48, 48));
            scene.draw_rental_clock(&mut canvas, item, (3, 3, side));
            for (p, &dot) in dots.iter().enumerate().filter(|(_, dot)| **dot != 0) {
                let inside = 3..3 + side as usize;
                assert!(
                    inside.contains(&(p % 48)) && inside.contains(&(p / 48)),
                    "{dot:x}"
                );
            }
            dots
        };
        scene.world.set_rental_rules(1, 120);
        scene.world.rent_take(Item::SKIS).unwrap();
        assert!(clock(&scene, Item::SKIS, 27).iter().all(|&p| p == 0));
        for side in [20, 27, 42] {
            assert!(clock(&scene, Item::RENT_SKIS, side).contains(&0xffffd86e));
        }
        scene.world.tick_rent(119. * 60.);
        assert!(clock(&scene, Item::RENT_SKIS, 27).contains(&0xffff8a6e));
        scene.world.tick_rent(60.);
        assert!(clock(&scene, Item::RENT_SKIS, 27).iter().all(|&p| p == 0));
    }

    #[test]
    fn plate_teaches_to_ride_and_names_the_champions() {
        let mut scene = resort_scene(30);
        let resort = scene.world.land.resort.unwrap();
        scene.world.records.speed = (71, "Мурзик".into());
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
