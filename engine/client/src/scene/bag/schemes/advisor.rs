//! Совет двору в ленте (`SchemeAdvice.tick`, `tip_line`): совет продержался — одна строка, что не так, какая схема
//! поможет и где она. О каждой странице — раз за запуск, между советами — не меньше пяти минут, в начале игры минуту
//! молчим. Сами советы считает ядро (`GameWorld::scheme_advice`), тетрадь показывает их в «Сейчас пригодится».
use super::{layout::STAR, Scene};
use crate::screen::Device;
use mur_glitch_core::world::Advice;

/// Как часто смотреть на двор, сколько совет должен продержаться, пауза между советами и сколько молчать в начале
/// игры, с.
const LOOK: f64 = 5.;
const HOLD: f64 = 20.;
const GAP: f64 = 300.;
const QUIET: f64 = 60.;

/// Кто говорит о советах в ленте. Сказанное помнит до конца запуска.
pub(in crate::scene) struct Advisor {
    /// Через сколько секунд снова посмотреть на двор и сколько ещё молчать после прошлого совета.
    look: f64,
    gap: f64,
    /// Страница, которую советуют, и сколько секунд её уже советуют.
    page: Option<usize>,
    hold: f64,
    /// Страницы, о которых уже сказано.
    told: Vec<usize>,
}

impl Default for Advisor {
    fn default() -> Self {
        Self {
            look: 0.,
            gap: QUIET,
            page: None,
            hold: 0.,
            told: Vec::new(),
        }
    }
}

impl Advisor {
    /// Прошло столько секунд. `can_speak` — окна закрыты и призраков нет, `picks` — советы двору. Совет продержался —
    /// о нём пора сказать.
    fn step(
        &mut self,
        seconds: f64,
        can_speak: bool,
        picks: impl FnOnce() -> Vec<Advice>,
    ) -> Option<Advice> {
        self.gap = (self.gap - seconds).max(0.);
        self.look -= seconds;
        if self.look > 0. {
            return None;
        }
        let since = LOOK - self.look;
        self.look = LOOK;
        if self.gap > 0. || !can_speak {
            return None;
        }
        let mut picks = picks().into_iter();
        let found = picks.find(|advice| advice.is_loud && !self.told.contains(&advice.page));
        let page = found.as_ref().map(|advice| advice.page);
        if page.is_none() || page != self.page {
            (self.page, self.hold) = (page, 0.);
            return None;
        }
        self.hold += since;
        if self.hold < HOLD {
            return None;
        }
        self.told.extend(page);
        (self.gap, self.hold) = (GAP, 0.);
        found
    }
}

impl Scene {
    /// Прошло столько секунд: советник смотрит на двор. Пока открыто окно или стоит призрак схемы, он молчит. О том,
    /// что уже предложила карточка «Сейчас», не повторяет.
    pub(in crate::scene) fn advise(&mut self, seconds: f64) {
        let can_speak = !self.has_window() && !self.has_ghost();
        let world = &self.world;
        let advice = self.advisor.step(seconds, can_speak, || {
            let mut picks = world.scheme_advice();
            picks.retain(|advice| !world.has_offered_scheme(advice.page));
            picks
        });
        if let Some(advice) = advice {
            let line = self.advice_line(&advice);
            self.say_with_ink(&line, Some(STAR));
        }
    }

    /// Строка ленты: что не так, какая схема поможет и где её найти. Геймпад и палец открывают тетрадь из журнала:
    /// их кнопки подпишет [`Scene::say_with_ink`].
    fn advice_line(&self, advice: &Advice) -> String {
        let place = match self.device {
            Device::Keys => "N",
            Device::Gamepad | Device::Touch => "J → «Тетрадь схем»",
        };
        let title = advice.title();
        format!("{} Поможет схема «{title}» ({place}).", advice.why)
    }
}
