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
    fn watch(&mut self, hero: &Hero) -> Option<String> {
        self.launched = (self.launched - STEP).max(0.);
        let feats = hero.feats;
        if let Some(tiles) = feats.eased {
            return Some(words::eased(tiles));
        }
        if feats.launched && self.launched == 0. {
            self.launched = REMIND;
            return Some(words::launched(hero.gear));
        }
        let on_roof = hero.gear.is_some() && hero.snowy_roof().is_some();
        let is_new = on_roof && !std::mem::replace(&mut self.has_ridden_roof, true);
        is_new.then(|| words::ROOF.into())
    }
}

impl Scene {
    /// Трамплин, мягкая посадка и рекорды.
    pub(super) fn cheer(&mut self) {
        if let Some(words) = self.skis.watch(&self.world.hero) {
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
            Some(_) => (!rides || is_fast).then_some(words::SLIDE),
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
