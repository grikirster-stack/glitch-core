//! Лазанье по лианам и уступам: подсказки, пока игрок не освоился, и стрелки телефона.
use super::Scene;
use crate::{render::Canvas, PHONE};
use mur_glitch_core::{
    art::SIZE,
    body::cell_of,
    hero::{Ground, Hero, Keys},
};

/// Столько раз игрок должен сделать сам, чтобы строка погасла.
const LEARNT: u8 = 3;

/// Чему игрок уже научился.
#[derive(Default)]
pub(super) struct Climb {
    is_on_ledge: bool,
    lands: u8,
    drops: u8,
    /// Стрелку вверх нажали, чтобы спрыгнуть с лианы, и ещё не отпустили.
    leaps: bool,
}

impl Climb {
    /// Смотрит, как котик сделал шаг. Первый уступ в игре — повод рассказать, как лезть дальше.
    pub fn watch(&mut self, hero: &Hero) -> Option<&'static str> {
        self.drops += u8::from(hero.has_dropped() && self.drops < LEARNT);
        let was_on_ledge = std::mem::replace(&mut self.is_on_ledge, hero.ledge.is_some());
        if !self.is_on_ledge || was_on_ledge {
            return None;
        }
        let is_first = self.lands == 0;
        self.lands = (self.lands + 1).min(LEARNT);
        is_first.then_some(if PHONE {
            "Котик на уступе! Стрелка вверх - выше, вниз - ниже"
        } else {
            "Котик на уступе! Выше - держи W. Ниже - S"
        })
    }

    /// Стрелка вверх на телефоне одна: она и прыгает, и лезет. На лиане вместе с «вбок» она
    /// спрыгивает, а пока её не отпустят — за лиану не хватается.
    pub fn thumb(&mut self, hero: &Hero, keys: Keys) -> Keys {
        let aside = hero.on_liana && keys.left != keys.right;
        self.leaps = keys.jump && (self.leaps || aside);
        Keys {
            up: keys.jump && !self.leaps,
            jump: self.leaps,
            ..keys
        }
    }

    fn words(&self, hero: &Hero, ground: &impl Ground) -> Option<&'static str> {
        let (on_keys, on_screen) = if hero.on_liana || hero.is_under_liana(ground) {
            (
                "W и S - лезть по лиане, пробел - спрыгнуть",
                "Стрелки вверх и вниз - лезть, вбок и вверх - спрыгнуть",
            )
        } else if hero.ledge.is_some() && self.drops < LEARNT {
            (
                "S - спрыгнуть ниже, держи W - выше",
                "Стрелка вниз - спрыгнуть ниже",
            )
        } else if self.lands < LEARNT && hero.is_under_ledge(ground.ledges()) {
            (
                "Держи W - запрыгнуть на уступ",
                "Стрелка вверх - запрыгнуть на уступ",
            )
        } else {
            return None;
        };
        Some(if PHONE { on_screen } else { on_keys })
    }
}

impl Scene {
    pub(super) fn climb_words(&self) -> Option<&'static str> {
        self.climb.words(&self.world.hero, &self.world)
    }

    /// Нужна ли сейчас стрелка вниз: на лиане, над ней, на уступе и в воде.
    pub fn has_way_down(&self) -> bool {
        let hero = &self.world.hero;
        let is_wet = self.space().tile_at(hero.position).is_liquid();
        hero.on_liana || hero.ledge.is_some() || is_wet || hero.hangs_over_liana(&self.world)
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
        self.draw_key(canvas, place, if PHONE { "↑" } else { "W" });
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use mur_glitch_core::math::Vec2;

    #[test]
    fn one_arrow_jumps_climbs_and_leaps_off() {
        let mut hero = Hero::new(Vec2::default());
        let mut climb = Climb::default();
        let arrow = Keys {
            jump: true,
            ..Keys::default()
        };
        let aside = Keys {
            right: true,
            ..arrow
        };
        let mut press = |hero: &Hero, keys| {
            let keys = climb.thumb(hero, keys);
            (keys.up, keys.jump)
        };
        assert_eq!(press(&hero, aside), (true, false));
        hero.on_liana = true;
        assert_eq!(press(&hero, arrow), (true, false));
        assert_eq!(press(&hero, aside), (false, true));
        // Спрыгнул, а палец ещё на стрелке: за лиану он не хватается.
        hero.on_liana = false;
        assert_eq!(press(&hero, aside), (false, true));
        assert_eq!(press(&hero, Keys::default()), (false, false));
        assert_eq!(press(&hero, arrow), (true, false));
    }
}
