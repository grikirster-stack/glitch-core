//! Звёзды на домашней карточке (docs/adr/0039-answer-me.md, глава 6): ответить звезде, дать ей имя, выбрать к ней курс,
//! повесить колокольчик её котёнка на Большое дерево, а сложилась сказка — посмотреть её в театре. Друг в рупоре —
//! только в самый первый раз. Груз и заправку дальше ведут обычные карточки котолёта, а на самой звезде — карточка
//! `now/star.rs`.

use super::{super::Step, step, Part, Picto};
use crate::{
    aerial::Voice,
    catalog::Item,
    math::Vec2,
    room::Fixture,
    world::{afar::Phase, GameWorld, Port},
    worldgen::house::Kind,
    yard,
};
use alloc::format;

pub(super) const TITLE: &str = "Звёзды стучат";
/// К линзе зовут не раньше, чем за столько секунд до ночи: днём звёзд не видно.
const EARLY: f64 = 80.0;

impl GameWorld {
    /// Что не ждёт очереди. Колокольчик звезды уже в лапах — на дерево, в любой час, а висят все семь — в театр.
    /// Сумерки, и в небе мигает звезда — до рассвета карточка зовёт ответить, а ответили — к телескопу за именем.
    pub(super) fn star_evening_step(&self) -> Option<Step> {
        // Звёздам отвечает колокольчик, и свои они вешают на дерево: без двора здесь только котёнок снизу.
        if !yard::visible(self) {
            return None;
        } else if self.is_star_replying() {
            return self.star_answer_step();
        } else if self.star_bell_waits() {
            return Some(self.star_bell_step());
        } else if let Some(show) = self.star_show_step() {
            return Some(show);
        } else if let Some(call) = self.horn_step() {
            return Some(call);
        } else if !self.is_awake_below() {
            return None;
        }
        if self.star_calls() && self.afar.said == self.clock.day {
            self.star_answer_step()
        } else if self.star_answered() && self.can_name_star() {
            self.star_name_step()
        } else {
            None
        }
    }

    /// Следующий шаг знакомства со звездой. `None` — звать пока некуда.
    pub(super) fn star_step(&self) -> Option<(Part, Step)> {
        if !self.hears_stars() || !yard::visible(self) {
            return None;
        } else if let Some(show) = self.star_show_step() {
            return Some((Part::StarShow, show));
        }
        Some(match self.afar.phase {
            Phase::Calls if self.is_awake_below() => (Part::StarCall, self.star_answer_step()?),
            Phase::Hears => (Part::StarName, self.star_name_step()?),
            Phase::Named => (Part::StarWay, self.star_way_step()?),
            Phase::Found => (Part::StarBell, self.star_bell_step()),
            Phase::Quiet | Phase::Calls => return None,
        })
    }

    /// Каждая звезда — новое дело: ко второй зовут так же, как к первой.
    fn star_done(&self) -> i32 {
        200 + self.afar.count() as i32
    }

    fn star_answer_step(&self) -> Option<Step> {
        let (at, detail, picto) = self.answer_place()?;
        let step = step("Ответь звезде", Item::GARLAND, at, self.star_done(), detail);
        Some(step.drawn(picto).titled(TITLE))
    }

    fn star_name_step(&self) -> Option<Step> {
        if self.clock.until_night() > EARLY {
            return None;
        }
        let (at, text, picto) = self.lens_at_hand()?;
        let detail = "Звезда ждёт имени: сложи его из трёх голосов";
        let step = step(text, Item::LENS, Some(at), self.star_done(), detail);
        Some(step.drawn(picto).titled(TITLE))
    }

    /// Имя есть, а курс ещё не туда. Дальше карточка собирает груз сама. Загруженный котолёт сперва слетает,
    /// куда собрался: звезда подождёт.
    fn star_way_step(&self) -> Option<Step> {
        let name = self.afar.name()?;
        if self.course() == Some(Port::Star(name)) || self.is_loaded() {
            return None;
        }
        let (at, text, picto) = self.lens_at_hand()?;
        let detail = format!("Найди там «{}» и жми «Летим туда!»", name.title());
        let step = step(text, Item::LENS, Some(at), self.star_done(), detail);
        Some(step.drawn(picto).titled(TITLE))
    }

    fn star_bell_step(&self) -> Step {
        let bell = yard::bell_center(self.land.camp);
        let detail = "Подойди к колокольчику двора: место на ветке уже есть";
        let step = step(
            "Повесь колокольчик на дерево",
            Item::GARLAND,
            Some(bell),
            self.star_done(),
            detail,
        );
        step.drawn(Picto::Bell).titled(TITLE)
    }

    /// Сказка сложилась, а котик её ещё не видел. Идёт — карточка не мешает.
    fn star_show_step(&self) -> Option<Step> {
        let site = self.aerial.site.filter(|_| self.has_premiere())?;
        let is_idle = !self.afar.theater.is_on() && self.hears_stars();
        let step = is_idle.then(|| {
            let detail = "Тим и Кир ждут тебя у Большого дерева";
            step(
                "Посмотри сказку в театре",
                Item::GARLAND,
                Some(self.show_seat(site)),
                self.star_done(),
                detail,
            )
        });
        Some(step?.drawn(Picto::Theater).titled(TITLE))
    }

    /// Друг со звезды звонит в первый раз. О следующих звонках карточка молчит: их и так слышно.
    pub(super) fn horn_step(&self) -> Option<Step> {
        let site = self.aerial.site.filter(|_| self.is_first_call())?;
        let step = step(
            "Ответь другу со звезды",
            Item::GARLAND,
            Some(site.seat(Voice::Kir)),
            self.star_done(),
            "Гудит рупор на мачте у Тима и Кира",
        );
        Some(step.drawn(Picto::Friend).titled(TITLE))
    }

    /// Ближайшая линза: телескоп Звёздочки или карта в готовом котолёте, что с ней делать и её рисунок. Котик уже
    /// внутри — рамка стоит на самой линзе, а не на двери.
    pub(super) fn lens_at_hand(&self) -> Option<(Vec2, &'static str, Picto)> {
        let house = |at| (at, "Загляни в телескоп Звёздочки", Picto::Telescope);
        let cabin = |at| (at, "Открой карту в котолёте", Picto::Rocket);
        if let Some(at) = self.place_in_room(Fixture::Map) {
            return Some(cabin(at));
        } else if let Some(at) = self.place_in_room(Fixture::Telescope) {
            return Some(house(at));
        }
        let mut houses = self.land.houses.iter();
        let observatory = houses.find(|lot| lot.house.kind == Kind::Stars);
        let house = observatory.map(|lot| house(lot.door()));
        let rocket = self.voyage.rocket.as_ref();
        let ready = rocket.filter(|rocket| rocket.build >= 1.0);
        let cabin = ready.map(|rocket| cabin(rocket.hatch()));
        let away = |at: Vec2| self.hero.position.distance_squared_to(at);
        house
            .into_iter()
            .chain(cabin)
            .min_by(|a, b| away(a.0).total_cmp(&away(b.0)))
    }
}
