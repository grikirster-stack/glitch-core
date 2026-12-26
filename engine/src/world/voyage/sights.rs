//! Что видно в телескоп: какие края уже можно разглядеть, что о них написать под линзой, и желание
//! на падающую звезду (scripts/ui/telescope_view.gd). Саму линзу рисует [`crate::telescope`].

use super::{cargo, next, place, words::land, GameWorld, Hitch, TASKS};
use crate::{
    telescope::{Choir, News, Shot, View},
    terrain::Biome,
};
use alloc::{format, string::String, vec::Vec};

/// Листки Первой семёрки лежат в журнале после глав дневника: край за краем, по столько на письмо
/// (scripts/core/seven_letters.gd). В Мурграде письма нет.
const FIRST_PAGE: i64 = 9;
const PARTS: i64 = 3;
/// Чьё письмо у каждого места в кругу семёрки (`RollCall.VOICES`).
const SEATS: [Biome; 7] = [
    Biome::Hell,
    Biome::Mushroom,
    Biome::Bones,
    Biome::City,
    Biome::Mountains,
    Biome::Forest,
    Biome::Snow,
];
/// Сам котёнок поёт, когда знает имя рощи и столько имён сверх него (`StarEchoSong.EXTRA`).
const NAMES: usize = 6;
/// При таком свете звёзды уже видно.
const DUSK: f64 = 0.35;

/// Что написано под линзой о крае, который разглядывают.
#[derive(Clone, Debug, PartialEq)]
pub struct Sighting {
    pub name: &'static str,
    /// Край уже можно разглядеть.
    pub is_known: bool,
    /// Что там, были ли мы там и пускают ли туда.
    pub story: String,
    /// Груз для полёта. Пусто — туда не летают.
    pub cargo: String,
    /// Туда летают, но сейчас курс не на него: пора показать «Летим туда!».
    pub calls: bool,
}

impl GameWorld {
    /// Виден ли край: там были, или он следующий по цепочке. Остальные — тёмные пятна.
    fn is_sighted(&self, to: Biome) -> bool {
        let voyage = &self.voyage;
        let been = to == self.land.biome || voyage.visited.contains(&to);
        been || next(voyage.frontier()) == Some(to)
    }

    /// Сложено ли письмо из этого края.
    fn has_letter(&self, from: Biome) -> bool {
        let journal = self.rest.get("tech");
        let pages = journal.map_or(&[][..], |journal| journal.list("read_chapters"));
        let first = FIRST_PAGE + (place(from) as i64 - 1) * PARTS;
        let read = |page| pages.iter().any(|known| known.as_int() == Some(page));
        (first..first + PARTS).all(read)
    }

    /// Что письма рассказали о Мурре: это теперь видно и на рисунке.
    pub fn letter_news(&self) -> News {
        News {
            breathes: self.has_letter(Biome::Mountains),
            knocks: self.has_letter(Biome::Hell),
            is_cat: self.has_letter(Biome::Bones),
        }
    }

    /// Кто из Первой семёрки отозвался на сигнал ядра: те, чьи письма сложены.
    pub fn choir(&self) -> Choir {
        if self.rainbow.sends == 0 {
            return Choir::default();
        }
        let answers = SEATS.into_iter().enumerate();
        let voices = answers.map(|(seat, from)| u8::from(self.has_letter(from)) << seat);
        let voices = voices.sum();
        let song = self.rest.get("game").and_then(|game| game.get("star_echo"));
        let song = song.filter(|song| song.list("words").len() >= NAMES);
        let light = song.map_or(0, |song| song.int("color", 0));
        let all = voices == (1 << SEATS.len()) - 1;
        let newborn = u8::try_from(light).ok();
        Choir {
            voices,
            newborn: newborn.filter(|light| all && (1..=7).contains(light)),
        }
    }

    /// Что покажет линза, если навести её на этот край. `time` — часы рисунка.
    pub fn view(&self, chosen: Biome, time: f64, shot: Option<Shot>) -> View {
        let clock = &self.clock;
        View {
            time,
            is_night: clock.is_night() || clock.daylight() < DUSK,
            here: self.land.biome,
            target: self.destination(),
            chosen,
            visited: Biome::ALL.map(|land| self.voyage.visited.contains(&land)),
            known: Biome::ALL.map(|land| self.is_sighted(land)),
            open: Biome::ALL.map(|land| self.can_fly(land)),
            news: self.letter_news(),
            choir: self.choir(),
            is_calm: false,
            shot,
        }
    }

    /// Почему в этот край пока не полететь. `None` — дальше краёв нет.
    pub(super) fn shut_words(&self, to: Option<Biome>) -> String {
        let voyage = &self.voyage;
        if to == Some(self.land.biome) {
            "мы здесь".into()
        } else if next(voyage.frontier()) == to {
            let done = voyage.helped.min(TASKS);
            format!("помоги котикам этого края: заданий {done}/{TASKS}")
        } else {
            "сначала открой края по порядку".into()
        }
    }

    pub fn sighting(&self, to: Biome) -> Sighting {
        let [name, blurb] = land(to);
        let (is_known, opens) = (self.is_sighted(to), self.can_fly(to));
        let story = if to == self.land.biome {
            format!("Мы здесь — {blurb}")
        } else if !is_known {
            "Его ещё не разглядеть — сначала открой ближние края".into()
        } else if self.voyage.visited.contains(&to) {
            format!("Уже были: {blurb}. Обратно — за четверть груза")
        } else if opens {
            format!("Открыт! Там {blurb}")
        } else {
            format!("Там {blurb}. Закрыт: {}", self.shut_words(Some(to)))
        };
        Sighting {
            name: if is_known {
                name
            } else {
                "Далёкий край"
            },
            is_known,
            story,
            cargo: self.course_cargo(to),
            calls: opens && self.destination() != Some(to),
        }
    }

    /// Груз для полёта в этот край. Пока склад собирает как раз его — сколько уже лежит.
    fn course_cargo(&self, to: Biome) -> String {
        let voyage = &self.voyage;
        if !self.can_fly(to) {
            return String::new();
        } else if self.destination() == Some(to) && voyage.board.is_some() {
            return format!("Груз на складе: {}", self.cargo_words());
        }
        let known = voyage.visited.contains(&to);
        let list = cargo::list(to, known, self.land.biome).into_iter();
        let list = list.map(|(item, count)| {
            let name = self.catalog.item_name(item).to_lowercase();
            format!("{name} {count}")
        });
        let list = list.collect::<Vec<_>>().join(", ");
        format!("Груз для котолёта: {list}")
    }

    /// Бортовой компьютер котолёта: куда летим и что держит старт. Пока разглядывают Город, важнее
    /// редкость в его лавках.
    pub fn computer_words(&self, chosen: Biome) -> String {
        let to = self.destination();
        if chosen == Biome::City && self.is_sighted(chosen) && to != Some(chosen) {
            return self.rarity_words();
        }
        let Some(to) = to else {
            let why = self.shut_words(next(self.land.biome));
            return format!("Бип! Лететь пока некуда: {why}");
        };
        let [name, _] = land(to);
        match self.launch_hitch().map(Hitch::words) {
            Some(why) => format!("Курс на «{name}». {why}"),
            None => format!("Курс на «{name}»! Все на борт — и красная кнопка."),
        }
    }
}
