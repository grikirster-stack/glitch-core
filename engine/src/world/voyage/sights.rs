//! Что видно в телескоп: какие края уже можно разглядеть, что о них написать под линзой, и желание
//! на падающую звезду (scripts/ui/telescope_view.gd). Саму линзу рисует [`crate::telescope`].

use super::{next, place, words::land, GameWorld, Port, TASKS};
use crate::{
    afar::Name,
    catalog::Rgba,
    echo::{song::SCALE, tone},
    telescope::{
        answer::{Gate, Voices},
        stars::{Speck, SEATS as SKY},
        Beacon, Choir, Cradle, News, Shot, View,
    },
    terrain::Biome,
};
use alloc::{format, string::String, vec::Vec};

pub(in crate::world) use crate::seven::LANDS as SEATS;
/// При таком свете звёзды уже видно.
const DUSK: f64 = 0.35;

/// Кто подсказывает у линзы: в кабине котолёта — бортовой компьютер, а в обсерватории — Звёздочка.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Guide {
    Computer,
    Stargazer,
}

/// На что смотрит линза: край Мурры, новый мир или звезда. Имени у звезды может ещё не быть.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Spot {
    Land(Biome),
    Cradle,
    Star(Option<Name>),
}

impl From<Biome> for Spot {
    fn from(land: Biome) -> Self {
        Self::Land(land)
    }
}

impl Spot {
    /// Куда отсюда полетит котолёт. `None` — к звезде без имени дороги нет.
    pub fn port(self) -> Option<Port> {
        match self {
            Self::Land(land) => Some(Port::Land(land)),
            Self::Cradle => Some(Port::Cradle),
            Self::Star(name) => name.map(Port::Star),
        }
    }

    /// Каким светом горит звезда: первым слогом имени.
    fn beacon(self) -> Option<Beacon> {
        let Self::Star(name) = self else {
            return None;
        };
        Some(Beacon {
            color: name.map_or(0, |name| name.notes()[0]),
            light: 0.0,
        })
    }
}

/// Что предлагает кнопка под рассказом.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Offer {
    /// «Летим туда!»: туда летают, но сейчас курс не на это место.
    Fly,
    /// Дать звезде имя.
    Name,
}

/// Что написано под линзой о месте, которое разглядывают.
#[derive(Clone, Debug, PartialEq)]
pub struct Sighting {
    pub name: String,
    /// Его уже можно разглядеть.
    pub is_known: bool,
    /// Что там, были ли мы там и пускают ли туда.
    pub story: String,
    /// Груз для полёта. Пусто — туда не летают.
    pub cargo: String,
    pub offer: Option<Offer>,
}

impl GameWorld {
    /// Виден ли край: там были, или он следующий по цепочке. Остальные — тёмные пятна.
    fn is_sighted(&self, to: Biome) -> bool {
        let been = to == self.land.biome || self.voyage.visited.contains(&to);
        been || self.further() == Some(to)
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
            one_planet: self.is_alone(),
            song: &self.echo.song,
        }
    }

    /// Имя края письма и позывной его автора, в порядке гаммы.
    pub fn answer_author(&self, seat: usize) -> Option<(&'static str, &'static str)> {
        let from = *SEATS.get(seat)?;
        let author = crate::lore::letter_author(from as u8 - 1);
        Some((land(from)[0], self.land.lore.crew[author].callsign))
    }

    /// Всё, на что можно навести линзу, по кругу: края, новый мир, звезда, которая стучит, и звёзды-друзья, новые
    /// первыми.
    pub fn sights(&self) -> Vec<Spot> {
        let lands = Biome::ALL.into_iter().map(Spot::Land);
        let cradle = self.sees_cradle().then_some(Spot::Cradle);
        let nameless = self.can_name_star().then_some(Spot::Star(None));
        let stars = self.star_names().map(|name| Spot::Star(Some(name)));
        lands.chain(cradle).chain(nameless).chain(stars).collect()
    }

    /// Звёзды вокруг Мурры. У каждой своё место, и на небе она всегда там же, а девятая встаёт туда, где горела
    /// первая. Днём их не видно.
    pub fn sky_stars(&self) -> [Option<Spot>; SKY] {
        let mut sky = [None; SKY];
        if !self.has_stars() {
            return sky;
        }
        let nameless = self
            .can_name_star()
            .then(|| (self.afar.count(), Spot::Star(None)));
        // Новые первыми: место двоим достаётся той, что моложе.
        let named = self.star_names();
        let named = named.map(|name| (self.afar.number_of(name), Spot::Star(Some(name))));
        for (number, star) in nameless.into_iter().chain(named) {
            sky[number % SKY].get_or_insert(star);
        }
        sky
    }

    /// Видно ли в линзу новый мир: дорога туда есть, или мы в нём стоим.
    fn sees_cradle(&self) -> bool {
        self.is_cradle() || self.can_fly(Port::Cradle)
    }

    /// Куда вернуться от звёзд: к краю, где стоит котолёт. А на самой звезде — к Мурграду, оттуда к ней и прилетели.
    pub fn murra_sight(&self) -> Spot {
        Spot::Land(self.harbour().land().unwrap_or(Biome::Meadow))
    }

    /// Место, куда летит котолёт, а некуда — этот край. Соседних миров и дома в линзу не видно.
    pub fn course_sight(&self) -> Spot {
        let seen = |port: Port| match port {
            Port::Land(land) => Some(Spot::Land(land)),
            Port::Cradle => Some(Spot::Cradle),
            Port::Star(name) => Some(Spot::Star(Some(name))),
            Port::World(_) | Port::Home => None,
        };
        let course = self.course().and_then(seen);
        course
            .or_else(|| seen(self.harbour()))
            .unwrap_or(Spot::Land(self.land.biome))
    }

    /// Что покажет линза, если навести её сюда. `time` — часы рисунка.
    pub fn view(&self, chosen: impl Into<Spot>, time: f64, shot: Option<Shot>) -> View {
        let chosen = chosen.into();
        let course = self.course();
        let speck = |spot: Spot| {
            Some(Speck {
                star: spot.beacon()?,
                is_chosen: spot == chosen,
                is_target: course.is_some() && spot.port() == course,
            })
        };
        View {
            time,
            is_night: self.has_stars(),
            here: self.harbour().land(),
            target: self.destination(),
            chosen: match chosen {
                Spot::Land(land) => Some(land),
                Spot::Cradle | Spot::Star(_) => None,
            },
            star: chosen.beacon(),
            specks: self.sky_stars().map(|spot| spot.and_then(speck)),
            visited: Biome::ALL.map(|land| self.voyage.visited.contains(&land)),
            known: Biome::ALL.map(|land| self.is_sighted(land)),
            open: Biome::ALL.map(|land| self.can_fly(land)),
            news: self.letter_news(),
            choir: self.choir(),
            cradle: self.sees_cradle().then(|| Cradle {
                is_here: self.is_cradle(),
                is_chosen: chosen == Spot::Cradle,
                is_target: course == Some(Port::Cradle),
            }),
            is_calm: false,
            shot,
            flick: None,
        }
    }

    /// Почему в этот край пока не полететь. `None` — дальше краёв нет.
    pub(super) fn shut_words(&self, to: Option<Biome>) -> String {
        let voyage = &self.voyage;
        if self.is_beyond() {
            "отсюда летают только домой".into()
        } else if to == Some(self.land.biome) {
            "мы здесь".into()
        } else if self.flies_out() {
            format!(
                "отсюда котолёт летает в соседние миры: {}",
                self.sister_names()
            )
        } else if self.laps() {
            "этот сервер живёт в одном краю — котолёт летает над своей планетой".into()
        } else if self.further() == to {
            let done = voyage.helped.min(TASKS);
            format!("помоги котикам этого края: заданий {done}/{TASKS}")
        } else {
            "сначала открой края по порядку".into()
        }
    }

    /// То же о звезде и новом мире: к ним летают из дома.
    pub(super) fn shut_port_words(&self, to: Port) -> String {
        match to {
            Port::Land(to) => self.shut_words(Some(to)),
            to if to == self.harbour() => "мы здесь".into(),
            Port::Star(_) if !self.flies_out() => "к звёздам летают из Мурграда".into(),
            Port::Cradle if !self.flies_out() => "в новый мир летают из Мурграда".into(),
            _ => self.shut_words(None),
        }
    }

    pub fn sighting(&self, to: impl Into<Spot>) -> Sighting {
        let to = match to.into() {
            Spot::Land(to) => to,
            Spot::Cradle => return self.cradle_sighting(),
            Spot::Star(name) => return self.star_sighting(name),
        };
        let [_, blurb] = land(to);
        let (is_known, opens) = (self.is_sighted(to), self.can_fly(to));
        let story = if self.harbour() == to.into() {
            format!("Мы здесь — {blurb}")
        } else if !is_known {
            "Его ещё не разглядеть — сначала открой ближние края".into()
        } else if self.voyage.visited.contains(&to) {
            format!("Уже были: {blurb}. Обратно — за четверть груза")
        } else if to == Biome::Meadow && self.longs_home() && self.has_saga() && opens {
            "Открыт! Там Большое дерево: под ним стучат громче всего".into()
        } else if opens {
            format!("Открыт! Там {blurb}")
        } else {
            format!("Там {blurb}. Закрыт: {}", self.shut_words(Some(to)))
        };
        Sighting {
            name: if is_known {
                self.port_name(to.into())
            } else {
                "Далёкий край".into()
            },
            is_known,
            story,
            cargo: self.course_cargo(to.into()),
            offer: self.flight_offer(to.into()),
        }
    }

    fn flight_offer(&self, to: Port) -> Option<Offer> {
        (self.can_fly(to) && self.course() != Some(to)).then_some(Offer::Fly)
    }

    /// Что видно в новом мире котёнка.
    fn cradle_sighting(&self) -> Sighting {
        let to = Port::Cradle;
        let song = &self.echo.song;
        let friend = self.awaited_friend().filter(|_| song.visited);
        let story = if to == self.harbour() {
            "Мы здесь! Имена всему вокруг — твои.".into()
        } else if let Some(name) = friend {
            format!(
                "Туда собирается «{}»: он хочет дачу рядом с котёнком.",
                name.title()
            )
        } else if song.homes > 0 {
            "Там горят окошки: это дачи твоих друзей со звёзд. И все ждут тебя в гости!".into()
        } else if song.visited {
            "Там растёт твой цветок, а семёрка и котёнок ждут в гости.".into()
        } else {
            "Там вырос твой цветок, и туда уже можно прилететь! Возьми гостинцы для семёрки.".into()
        };
        Sighting {
            name: self.port_name(to),
            is_known: true,
            story,
            cargo: self.course_cargo(to),
            offer: self.flight_offer(to),
        }
    }

    /// Что видно у звезды. Первый слог её имени — край, на который похож её мир.
    fn star_sighting(&self, name: Option<Name>) -> Sighting {
        let Some(name) = name else {
            let is_night = self.has_stars();
            let story = if is_night {
                "Она отвечает на твой стук. Там кто-то живёт! Как зовут эту звезду?"
            } else {
                "Днём звёзд не видно. Приходи вечером: у этой ещё нет имени."
            };
            return Sighting {
                name: "Без имени".into(),
                is_known: true,
                story: story.into(),
                cargo: String::new(),
                offer: is_night.then_some(Offer::Name),
            };
        };
        let to = Port::Star(name);
        let story = if to == self.harbour() {
            "Мы здесь! А Мурра отсюда — клубочек на небе.".into()
        } else if self.afar.is_friend(name) {
            // Строчку сказки он говорит один раз, при знакомстве, а здесь её можно перечитать.
            format!("Твой друг рассказывал: «{}»", self.afar.line_of(name))
        } else {
            let [like, _] = land(name.land());
            format!("Там кто-то стучит и ждёт гостей. Похоже на «{like}»!")
        };
        let story = if to == self.harbour() || self.can_fly(to) {
            story
        } else {
            format!("{story} К звёздам летают из Мурграда.")
        };
        Sighting {
            name: name.title(),
            is_known: true,
            story,
            cargo: self.course_cargo(to),
            offer: self.flight_offer(to),
        }
    }

    /// Груз для полёта туда. Пока склад собирает как раз его — сколько уже лежит.
    fn course_cargo(&self, to: Port) -> String {
        let voyage = &self.voyage;
        if !self.can_fly(to) {
            return String::new();
        } else if self.course() == Some(to) && voyage.board.is_some() {
            return format!("Груз на складе: {}", self.cargo_words());
        }
        let list = self.cargo_for(to).into_iter();
        let list = list.map(|(item, count)| {
            let name = self.catalog.item_name(item).to_lowercase();
            format!("{name} {count}")
        });
        let list = list.collect::<Vec<_>>().join(", ");
        format!("Груз для котолёта: {list}")
    }

    /// Что скажут у линзы. Пока разглядывают Город, важнее редкость в его лавках, но если курс уже на
    /// него, компьютер говорит о старте.
    pub fn guide_words(&self, guide: Guide, chosen: impl Into<Spot>) -> String {
        let chosen = match chosen.into() {
            Spot::Land(chosen) => chosen,
            Spot::Cradle if self.can_fly(Port::Cradle) && self.course() != Some(Port::Cradle) => {
                let words = match guide {
                    Guide::Stargazer => "Мур! Там тебя все ждут. Собери гостинцы — и лети!",
                    Guide::Computer => "Бип! Новый мир — на карте. Жми «Летим туда!»",
                };
                return words.into();
            }
            Spot::Cradle => Biome::Meadow,
            Spot::Star(name) => {
                let star = self.star_guide_words(guide, name);
                return star.unwrap_or_else(|| self.guide_words(guide, Biome::Meadow));
            }
        };
        let is_bound = guide == Guide::Computer && self.destination() == Some(chosen);
        // С сервера в Город не слетать.
        if chosen == Biome::City && self.is_sighted(chosen) && !is_bound && !self.is_alone() {
            return self.rarity_words();
        }
        match guide {
            Guide::Computer => self.computer_words(),
            Guide::Stargazer => self.stargazer_words(chosen),
        }
    }

    /// Что скажут о звезде. `None` — то же, что и всегда: о грузе, заправке и старте.
    fn star_guide_words(&self, guide: Guide, name: Option<Name>) -> Option<String> {
        let words = match (guide, name) {
            (_, None) if !self.has_stars() => return None,
            (Guide::Stargazer, None) => {
                "Мур! Выбери три голоса — и сложится имя. Оно и решит, какой там мир!"
            }
            (Guide::Computer, None) => "Бип! Новая точка на карте. Имя: пусто. Нужны три слога!",
            (_, Some(name)) if self.course() == Some(Port::Star(name)) => return None,
            (_, Some(name)) if !self.can_fly(Port::Star(name)) => return None,
            (Guide::Stargazer, Some(name)) if self.afar.is_friend(name) => {
                "Загляни к другу в гости! Он обрадуется."
            }
            (Guide::Stargazer, Some(_)) => {
                "Собери гостинцы — и лети! Кто там живёт, слышно по стуку."
            }
            (Guide::Computer, Some(_)) => "Бип! Звезда на карте. Жми «Летим туда!»",
        };
        Some(words.into())
    }

    /// Звёздочка: что делать дальше, чтобы котолёт полетел. Днём она зовёт прийти ночью, пока
    /// желания сегодня не было.
    fn stargazer_words(&self, chosen: Biome) -> String {
        let voyage = &self.voyage;
        let words = if !self.has_stars() && !self.has_wished() {
            "Днём видно только Мурру. Приходи ночью — может, упадёт звезда и сбудется желание!"
        } else if self.flies_out() {
            return format!(
                "Отсюда котолёт летает в соседние миры: {}. Куда — выбирают стрелками на доске склада у \
                 котолёта.",
                self.sister_names()
            );
        } else if voyage.board.is_none() && self.laps() {
            "Этот сервер живёт в одном краю. Котолёт облетит планету, если собрать груз: поставь доску \
             склада и сундуки рядом!"
        } else if voyage.board.is_none() {
            let way = self.port_way(self.course().unwrap_or(chosen.into()));
            return format!(
                "Котолёт полетит {way}, если собрать груз. Поставь доску склада и сундуки рядом!"
            );
        } else if self.is_loaded() {
            "Груз в трюме! Заправь котолёт у Радужного ядра — и все на борт."
        } else if voyage.ready {
            "Груз собран! Беги к доске склада — строй котолёт!"
        } else if !self.laps() && self.further().is_some_and(|further| !self.can_fly(further)) {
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
        let Some(to) = self.course() else {
            let why = self.shut_words(next(self.land.biome));
            return format!("Бип! Лететь пока некуда: {why}");
        };
        let name = self.port_name(to);
        let why = self.launch_hitch().map(|hitch| hitch.words(self));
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
