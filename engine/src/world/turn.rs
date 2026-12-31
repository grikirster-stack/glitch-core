//! Ход сетевой игры (ADR-041). Хост, гости и сервер играют одни и те же ходы по порядку, поэтому мир у
//! всех один. Своего котика клиент показывает впереди мира: ввод ещё в пути, а куда он приведёт, видно и
//! сейчас.

use super::{
    Arrival, Command, Common, FarFriend, GameWorld, Guest, Input, KeeperPlan, Letter, Outcome,
    Sister, Traveler, STEP,
};
use crate::{
    hero::{Feats, Hero, Traits},
    math::Vec2,
    paws,
    state::State,
    worldgen::Cell,
};
use alloc::{boxed::Box, string::String, vec::Vec};

/// Кто пришёл играть и кто вышел.
#[derive(Clone, Debug, State)]
pub enum Crossing {
    Join(Box<Guest>),
    /// Номер профиля.
    Part(i64),
    /// Сервер говорит всем: скажем, что сейчас перезапустится.
    Notice(String),
    /// Сказать одному котику, остальные не услышат.
    Tell(i64, String),
    /// Котик говорит своими словами, а что из них услышат, уже решил сервер: фильтр, цензор, срок мурчания
    /// (ADR-014, § 3.6). Второе — номер реплики для [`Crossing::Mend`]. Слова показывает клиент, мир их не хранит. Во
    /// вселенной его слышат и в других краях.
    Say(i64, u64, String),
    /// То же, но это готовая фраза с таким номером и сказали её в другом краю. В своём краю фразы идут командой.
    FarPhrase(i64, u8),
    /// Реплика с этим номером теперь звучит так: цензор ответил позже, чем её услышали.
    Mend(u64, String),
    /// Цензор сервера замолчал или вернулся: `true` — свой текст закрыт.
    Rest(bool),
    /// Какие соседние миры видит сервер.
    Worlds(Vec<Sister>),
    /// Котик с этим номером только что вошёл, и прилетел он от соседей. Говорит это сервер, а не гость.
    Arrive(i64, Arrival),
    /// Сюда прилетели груз, посылка или плата из другого мира. Груз мог и вернуться: там его никто не забрал.
    Letter(Letter),
    /// Котик прилетел из другого края вселенной со всеми вещами.
    Land(Box<Traveler>),
    /// Что нашли в других краях вселенной.
    Common(Box<Common>),
    /// Котик с этим номером профиля играет в другом краю, и двор его здесь не заброшен.
    Seen(i64),
    /// Кто из друзей сейчас в других краях вселенной.
    FarFriends(Vec<FarFriend>),
    /// Соседу мира ответили, что построить.
    Plan(Box<KeeperPlan>),
}

impl Crossing {
    /// Сдвигаются ли от этого места в ходе. Остальное — только слова.
    pub fn moves_seats(&self) -> bool {
        matches!(self, Self::Join(_) | Self::Part(_) | Self::Land(_))
    }
}

/// Всё, что случилось с игроками за один шаг мира.
#[derive(Clone, Debug, Default)]
pub struct Turn {
    /// Который час у хозяина мира, секунды Unix.
    pub unix: i64,
    pub crossings: Vec<Crossing>,
    /// Что держал каждый, по местам. Места считаем уже с теми, кто вошёл.
    pub inputs: Vec<Input>,
    /// Дела из окон по порядку и место того, кто о них просил.
    pub deeds: Vec<(usize, Command)>,
}

/// Каким станет свой котик, когда мир дойдёт до его последнего ввода.
#[derive(Clone, Copy, Debug)]
pub struct Foresight {
    pub hero: Hero,
    /// Какую клетку копнёт лапа.
    pub aim: Option<paws::Cell>,
}

impl GameWorld {
    /// Сыграть ход. В ответе — чем кончились дела.
    pub fn take_turn(&mut self, turn: &Turn) -> Vec<(usize, Command, Outcome)> {
        self.unix = turn.unix;
        self.outbox.clear();
        // О том, что узнали на этом ходу, скажем на следующем: вошедший слышит мир только с него.
        let freed = self.take_untold();
        for crossing in &turn.crossings {
            match crossing {
                Crossing::Join(guest) => drop(self.join(Guest::clone(guest))),
                Crossing::Part(uid) => self.part(*uid),
                Crossing::Rest(rests) => self.talk.rests = *rests,
                Crossing::Worlds(sisters) => self.sisters.clone_from(sisters),
                Crossing::Arrive(uid, arrival) => self.meet_flight(*uid, arrival),
                Crossing::Letter(letter) => self.open_letter(letter),
                Crossing::Land(traveler) => self.receive(traveler),
                Crossing::Seen(uid) => self.see_elsewhere(*uid),
                Crossing::FarFriends(friends) => self.far_friends.clone_from(friends),
                Crossing::Plan(plan) => self.answer_keeper(plan),
                Crossing::Notice(_) | Crossing::Tell(..) | Crossing::Common(_) => {}
                Crossing::Say(..) | Crossing::Mend(..) | Crossing::FarPhrase(..) => {}
            }
        }
        // Выход последнего — ещё сетевой ход, но не шаг игры. Сторож не подбирает вещи и не будит тени.
        if matches!(self.warden, super::mates::Warden::Alone) {
            return Vec::new();
        }
        self.play_turn(&turn.inputs);
        for crossing in &turn.crossings {
            match crossing {
                Crossing::Notice(words) => self.tell_all(words),
                Crossing::Tell(uid, words) => self.tell_one(*uid, words),
                Crossing::Arrive(uid, arrival) => self.greet_flight(*uid, arrival),
                Crossing::Land(traveler) => self.greet_traveler(traveler),
                Crossing::Common(common) => self.share_common(common),
                _ => {}
            }
        }
        self.tell_freed(freed);
        self.tell_cargo();
        // Окно ждёт ответа, а новости шага он бы стёр. Поэтому дела идут за ним.
        let deeds = turn.deeds.iter().filter(|(who, _)| *who < self.players());
        let deeds: Vec<_> = deeds.cloned().collect();
        let fulfil = |(who, command): (usize, Command)| {
            let outcome = self.as_cat(who, |world| world.fulfil(command.clone()));
            (who, command, outcome)
        };
        deeds.into_iter().map(fulfil).collect()
    }

    /// Прожить этот ввод одним котиком, чей ход. Мир при этом стоит, поэтому ямы и блоки берутся
    /// нынешние.
    pub fn foresee<'a>(&self, inputs: impl IntoIterator<Item = &'a Input>) -> Foresight {
        let mut seen = Foresight {
            hero: self.hero,
            aim: self.paws.aim,
        };
        for input in inputs {
            let hero = &mut seen.hero;
            hero.feats = Feats::default();
            hero.recover(&self.traits, STEP);
            self.stride(hero, input);
            let is_idle = input.busy || hero.is_dead() || hero.is_shaped() || hero.nap.is_some();
            seen.aim = (!is_idle)
                .then(|| self.dig_target(&seen.hero, input.hands.at))
                .flatten();
        }
        seen
    }

    /// То же, что посчитают лапы в [`paws::Land::dig_target`], но мира они ещё не трогают.
    fn dig_target(&self, hero: &Hero, at: Vec2) -> Option<paws::Cell> {
        let (space, built) = (self.space(), |x, y| {
            self.building_at(Cell { x, y }).is_some()
        });
        let hit @ (x, y) = paws::first_hit(&space, hero, at, built)?;
        let is_free = self.is_workshop() || !self.is_protected(x, y);
        (is_free && paws::breaks(&space, hit)).then_some(hit)
    }

    /// Один шаг тела под этим вводом.
    pub(super) fn stride(&self, hero: &mut Hero, input: &Input) {
        // Пока он копает, на ступеньки сам не запрыгивает.
        let digs = input.hands.dig || self.paws.progress > 0.;
        let traits = Traits {
            auto_step: self.traits.auto_step && !digs,
            lives: self.has_spare_life(),
            gear: self.bag.selected_stack().item.ski_gear(),
            wings: self.has_wings(),
            ..self.traits
        };
        hero.hold_feather(&self.space(), STEP);
        hero.go(&self.space(), self, &traits, input.keys, STEP);
    }
}
