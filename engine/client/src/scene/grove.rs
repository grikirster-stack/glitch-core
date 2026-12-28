//! Своя роща в гостях (scripts/world/star_echo.gd, раздел «В ГОСТЯХ»). Имена, которые лапа из озера спела в своём
//! мире, лежат в профиле (`story/grove`). В мире на сервере, где своей рощи нет, котик видит на горизонте свою, и через
//! 25 секунд игра напоминает о ней. Мир при этом не меняется: роща гостя есть только на его экране.

use super::Scene;
use mur_glitch_core::{echo::song::title, world::STEP};

/// Через столько секунд в гостях игра говорит о своей роще.
const HELLO_AFTER: f64 = 25.;

impl Scene {
    /// Видна ли своя роща: котик в гостях на сервере, у мира рощи нет, а у котика есть.
    pub(super) fn shows_own_grove(&self) -> bool {
        self.is_visiting()
            && self.world.is_served()
            && self.world.far_grove().is_none()
            && self.own_grove.color != 0
    }

    /// Котик пришёл в чужой мир: если это мир сервера, скоро скажем о своей роще.
    pub(super) fn greet_grove_later(&mut self) {
        self.grove_hello = Some(HELLO_AFTER);
    }

    pub(super) fn step_grove(&mut self) {
        self.keep_grove();
        if !self.shows_own_grove() {
            return;
        }
        let Some(left) = &mut self.grove_hello else {
            return;
        };
        *left -= STEP;
        if *left > 0. {
            return;
        }
        self.grove_hello = None;
        let name = title(&self.own_grove.tune(self.own_grove.color));
        self.say(&format!(
            "Посмотри на горизонт: твоя роща «{name}» видна и отсюда!"
        ));
    }

    /// Имена своей рощи — в профиль: их видно и из миров на сервере. Своя — из мира, в который котик играет у себя.
    /// Рощу друга, у которого он в гостях, помним, только пока своей нет. Миры сервера не в счёт.
    fn keep_grove(&mut self) {
        if self.world.is_served() {
            return;
        }
        let is_home = !self.is_visiting();
        let Some(song) = self.world.far_grove() else {
            return;
        };
        let is_kept = *song == self.own_grove && is_home == self.own_grove_home;
        if is_kept || !is_home && self.own_grove_home {
            return;
        }
        let Some(mut file) = song.save(0, false) else {
            return;
        };
        file.set("home", is_home);
        (self.own_grove, self.own_grove_home) = (song.clone(), is_home);
        self.grove_news = Some(file);
    }
}
