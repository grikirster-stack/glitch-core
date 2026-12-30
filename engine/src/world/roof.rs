//! Котик на чужой крыше (`Player._roof_greet`, docs/adr/0026-city-ledges.md): хозяин, если он рядом с домом,
//! замечает его и говорит облачком. Наград и заданий тут нет.

use super::{clock::STEP, GameWorld};
use crate::{daily::Goal, state::State, worldgen::house::Kind};
use alloc::borrow::ToOwned;

/// Хозяин замечает котика не чаще раза в столько секунд и не дальше стольких точек вбок от себя.
const REST: f64 = 30.0;
const SIGHT: f64 = 260.0;
/// Подоконник первого этажа — ещё не крыша. Крыша начинается на столько точек выше земли.
const HIGH: f64 = 40.0;

/// Что говорят хозяева, по кругу. У норы разведчика крыши нет, а на своей крыше котик хозяин сам.
fn lines(npc: usize) -> Option<[&'static str; 2]> {
    Some(match npc {
        0 => [
            "Ох, внучек, осторожнее там, на крыше!",
            "Слезай к чаю, верхолаз! Только черепицу не урони.",
        ],
        1 => [
            "Эй, на крыше! Трубу мне не погни!",
            "Крыша крепкая: гвозди ковал сам.",
        ],
        3 => [
            "С крыши мой сад как на ладони, правда?",
            "Мяу! Только цветы под окном не помни.",
        ],
        4 => [
            "Мур! С крыши звёзды ближе.",
            "Телескоп лапами не трогай — собьёшь наводку!",
        ],
        5 => [
            "Бип! Купол скользкий — я проверял.",
            "Бип-мяу! Оттуда видно мою звезду?",
        ],
        _ => return None,
    })
}

/// Сколько хозяевам ещё молчать и сколько раз они уже замечали котика.
#[derive(Clone, Copy, Debug, Default, PartialEq, State)]
pub(super) struct Roof {
    rest: f64,
    greets: usize,
}

impl GameWorld {
    /// Котик сейчас сделает ход, а хозяева домов помолчали ещё шаг. Пока он спит, едет или в гостях,
    /// этот счёт стоит. Ответ — на уступе ли он уже.
    pub(super) fn rest_roofs(&mut self) -> bool {
        let hero = &self.hero;
        let flies = hero.flying || hero.glide.is_some();
        let waits = hero.is_dead() || hero.indoors || flies;
        if !waits && hero.nap.is_none() && hero.ride.is_none() {
            self.roof.rest = (self.roof.rest - STEP).max(0.0);
        }
        hero.ledge.is_some()
    }

    /// Ход сделан. `was_up` — котик и до него стоял на уступе.
    pub(super) fn watch_roofs(&mut self, was_up: bool) {
        // Уступы когтеточки на звезде идут за домами, и хозяев у них нет.
        let houses = self.land.houses.len();
        let ledge = self.hero.ledge.filter(|ledge| ledge.house < houses);
        if let (false, Some(ledge)) = (was_up, ledge) {
            self.search_spire();
            self.greet_on_roof(ledge.house);
            if ledge.slope.is_none() && self.is_on_own_chimney(ledge.house) {
                self.note_task(Goal::Roof);
            }
        }
    }

    fn is_on_own_chimney(&self, house: usize) -> bool {
        let lot = &self.land.houses[house];
        let top = lot.chimney_top().filter(|_| lot.house.kind == Kind::Hero);
        let feet = self.hero.position.y() + self.hero.size().y() * 0.5;
        top.is_some_and(|top| (feet - top).abs() < 1.0)
    }

    fn greet_on_roof(&mut self, house: usize) {
        let lot = &self.land.houses[house];
        let feet = self.hero.position.y() + self.hero.size().y() * 0.5;
        let is_low = feet > lot.floor().y() - HIGH;
        // Житель, которого описал автор мира, чужих слов не говорит.
        let is_ours = |owner: &usize| !is_low && !self.tale.locals[*owner].is_own;
        let Some(owner) = lot.house.kind.owner().filter(is_ours) else {
            return;
        };
        let (Some(lines), Some(host)) = (lines(owner), self.villagers.get_mut(owner)) else {
            return;
        };
        let gap = (host.body.at.x() - self.hero.position.x()).abs();
        if self.roof.rest > 0.0 || host.body.speech.is_some() || gap > SIGHT {
            return;
        }
        host.say(lines[self.roof.greets % lines.len()].to_owned());
        self.roof.greets += 1;
        self.roof.rest = REST;
    }
}
