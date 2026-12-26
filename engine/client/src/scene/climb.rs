//! Лазанье по лианам и уступам: подсказки, пока игрок не освоился.
use super::Scene;
use crate::render::Canvas;
use mur_glitch_core::{
    art::SIZE,
    body::cell_of,
    hero::{Ground, Hero},
};

/// Столько раз игрок должен сделать сам, чтобы строка погасла.
const LEARNT: u8 = 3;

/// Чему игрок уже научился.
#[derive(Default)]
pub(super) struct Climb {
    is_on_ledge: bool,
    lands: u8,
    drops: u8,
}

impl Climb {
    /// Смотрит, встал ли котик на уступ и спрыгнул ли с него.
    pub fn watch(&mut self, hero: &Hero) {
        let was_on_ledge = std::mem::replace(&mut self.is_on_ledge, hero.ledge.is_some());
        let lands = self.is_on_ledge && !was_on_ledge;
        for (count, is_done) in [
            (&mut self.lands, lands),
            (&mut self.drops, hero.has_dropped()),
        ] {
            *count = (*count + u8::from(is_done)).min(LEARNT);
        }
    }

    fn words(&self, hero: &Hero, ground: &impl Ground, touch: bool) -> Option<&'static str> {
        let (on_keys, on_screen) = if hero.on_liana || hero.is_under_liana(ground) {
            (
                "W и S - лезть по лиане, пробел - спрыгнуть",
                "Джойстик вверх и вниз - лезть, прыжок - спрыгнуть",
            )
        } else if hero.ledge.is_some() && self.drops < LEARNT {
            (
                "S - спрыгнуть ниже, держи W - выше",
                "Джойстик вниз - спрыгнуть ниже, вверх - выше",
            )
        } else if self.lands < LEARNT && hero.is_under_ledge(ground.ledges()) {
            (
                "Держи W - запрыгнуть на уступ",
                "Держи джойстик вверх - запрыгнуть на уступ",
            )
        } else {
            return None;
        };
        Some(if touch { on_screen } else { on_keys })
    }
}

impl Scene {
    pub(super) fn climb_words(&self) -> Option<&'static str> {
        self.climb
            .words(&self.world.hero, &self.world, self.by_touch())
    }

    /// Клавиша «вверх» над лианой, под которой стоит котик.
    pub(super) fn draw_liana_key(&self, canvas: &mut Canvas) {
        let hero = &self.world.hero;
        if !hero.is_under_liana(&self.world) {
            return;
        }
        let (left, top) = self.corner();
        let (x, y) = cell_of(hero.position);
        let place = (x * SIZE - left, (y - 2) * SIZE - top);
        self.draw_key(canvas, place, if self.by_touch() { "↑" } else { "W" });
    }
}
