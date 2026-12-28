//! Что видно в телескоп: какие края уже можно разглядеть, что о них написать под линзой, и желание
//! на падающую звезду (scripts/ui/telescope_view.gd). Саму линзу рисует [`crate::telescope`].

use super::{cargo, next, place, words::land, GameWorld, Hitch, TASKS};
use crate::{
    catalog::Rgba,
    echo::{song::SCALE, tone},
    telescope::{
        answer::{Gate, Voices},
        Choir, News, Shot, View,
    },
    terrain::Biome,
};
use alloc::{format, string::String, vec::Vec};

/// Чьё письмо у каждого места в кругу семёрки (`RollCall.VOICES`).
pub(in crate::world) const SEATS: [Biome; 7] = [
    Biome::Hell,
    Biome::Mushroom,
    Biome::Bones,
    Biome::City,
    Biome::Mountains,
    Biome::Forest,
    Biome::Snow,
];
/// При таком свете звёзды уже видно.
const DUSK: f64 = 0.35;

/// Кто подсказывает у линзы: в кабине котолёта — бортовой компьютер, а в обсерватории — Звёздочка.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Guide {
    Computer,
    Stargazer,
}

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

    /// Сложено ли письмо из этого края. В Мурграде письма нет.
    fn has_letter(&self, from: Biome) -> bool {
        self.diary.is_whole(place(from) as u8 - 1)
    }

    /// Что письма рассказали о Мурре: это теперь видно и на рисунке.
    pub fn letter_news(&self) -> News {
        News {
            breathes: self.has_letter(Biome::Mountains),
            knocks: self.has_letter(Biome::Hell),
            is_cat: self.has_letter(Biome::Bones),
        }
    }

    /// Биты по гамме, не по порядку краёв. Состав известен и до первого сигнала.
    pub fn seven_answers(&self) -> u8 {
        SEATS.into_iter().enumerate().fold(0, |bits, (seat, from)| {
            bits | (u8::from(self.has_letter(from)) << seat)
        })
    }

    /// Кто из Первой семёрки отозвался на сигнал ядра: те, чьи письма сложены.
    pub fn choir(&self) -> Choir {
        if self.rainbow.sends == 0 {
            return Choir::default();
        }
        let voices = self.seven_answers();
        // Сам котёнок поёт, когда знает имя рощи и все имена вокруг неё.
        let song = &self.echo.song;
        let sings = voices == (1 << SEATS.len()) - 1 && song.is_whole();
        Choir {
            voices,
            newborn: sings.then_some(song.color),
            planted: Some(song.gift).filter(|&gift| sings && gift != 0),
        }
    }

    /// Звёздочка автора этого письма — та же, что горит над ядром и в телескопе. `None` — он ещё молчит.
    pub fn letter_star(&self, letter: u8) -> Option<Rgba> {
        let is_his = |&from: &Biome| place(from) as u8 - 1 == letter;
        let seat = SEATS.iter().position(is_his)?;
        let answered = self.choir().voices >> seat & 1 == 1;
        answered.then(|| tone(SCALE[seat]))
    }

    /// Уже темно, и в небе звёзды.
    fn has_stars(&self) -> bool {
        self.clock.is_night() || self.clock.daylight() < DUSK
    }

    /// Только ночью, после сигнала, когда ядро закончило петь. Рассвет не закрывает начатый разговор.
    pub fn answer_gate(&self) -> Gate {
        if self.rainbow.sends <= 0
            || !self.has_stars()
            || !self.has_seven()
            || self.rainbow.concert.is_some()
        {
            return Gate::Closed;
        }
        let lit = self.seven_answers();
        if lit == 0 {
            Gate::Closed
        } else if lit & self.rainbow.heard == 0 {
            Gate::SendAgain
        } else {
            Gate::Open
        }
    }

    pub fn answer_voices(&self) -> Voices<'_> {
        let letters = self.seven_answers();
        Voices {
            letters,
            heard: if self.rainbow.sends > 0 {
                letters & self.rainbow.heard
            } else {
                0
            },
            together: self.heard_eighth(),
            one_planet: self.laps(),
            song: &self.echo.song,
        }
    }

    /// Имя края письма и позывной его автора, в порядке гаммы.
    pub fn answer_author(&self, seat: usize) -> Option<(&'static str, &'static str)> {
        let from = *SEATS.get(seat)?;
        let author = crate::lore::letter_author(from as u8 - 1);
        Some((land(from)[0], self.land.lore.crew[author].callsign))
    }

    /// Что покажет линза, если навести её на этот край. `time` — часы рисунка.
    pub fn view(&self, chosen: Biome, time: f64, shot: Option<Shot>) -> View {
        View {
            time,
            is_night: self.has_stars(),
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
        } else if self.laps() {
            "этот сервер живёт в одном краю — котолёт летает над своей планетой".into()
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

    /// Что скажут у линзы. Пока разглядывают Город, важнее редкость в его лавках, но если курс уже на
    /// него, компьютер говорит о старте.
    pub fn guide_words(&self, guide: Guide, chosen: Biome) -> String {
        let is_bound = guide == Guide::Computer && self.destination() == Some(chosen);
        // С сервера в Город не слетать.
        if chosen == Biome::City && self.is_sighted(chosen) && !is_bound && !self.laps() {
            return self.rarity_words();
        }
        match guide {
            Guide::Computer => self.computer_words(),
            Guide::Stargazer => self.stargazer_words(chosen),
        }
    }

    /// Звёздочка: что делать дальше, чтобы котолёт полетел. Днём она зовёт прийти ночью, пока
    /// желания сегодня не было.
    fn stargazer_words(&self, chosen: Biome) -> String {
        let voyage = &self.voyage;
        let words = if !self.has_stars() && !self.has_wished() {
            "Днём видно только Мурру. Приходи ночью — может, упадёт звезда и сбудется желание!"
        } else if voyage.board.is_none() && self.laps() {
            "Этот сервер живёт в одном краю. Котолёт облетит планету, если собрать груз: поставь доску \
             склада и сундуки рядом!"
        } else if voyage.board.is_none() {
            let [name, _] = land(self.destination().unwrap_or(chosen));
            return format!(
                "Котолёт полетит в «{name}», если собрать груз. Поставь доску склада и сундуки рядом!"
            );
        } else if self.is_loaded() {
            "Груз в трюме! Заправь котолёт у Радужного ядра — и все на борт."
        } else if voyage.ready {
            "Груз собран! Беги к доске склада — строй котолёт!"
        } else if !self.laps()
            && next(voyage.frontier()).is_some_and(|further| !self.can_fly(further))
        {
            let done = voyage.helped.min(TASKS);
            return format!(
                "Новый край откроется, когда поможешь котикам: заданий {done} из {TASKS}."
            );
        } else {
            "Носи груз на склад. Собранное видно на доске склада — и здесь, в телескопе!"
        };
        words.into()
    }

    /// Бортовой компьютер котолёта: куда летим и что держит старт.
    fn computer_words(&self) -> String {
        let Some(to) = self.destination() else {
            let why = self.shut_words(next(self.land.biome));
            return format!("Бип! Лететь пока некуда: {why}");
        };
        let [name, _] = land(to);
        let why = self.launch_hitch().map(Hitch::words);
        if self.laps() {
            let why = why.unwrap_or("Кто на борту — летит. Красная кнопка!".into());
            return format!("Курс — вокруг «{name}»! {why}");
        }
        match why {
            Some(why) => format!("Курс на «{name}». {why}"),
            None => format!("Курс на «{name}»! Все на борт — и красная кнопка."),
        }
    }
}
