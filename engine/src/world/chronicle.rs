//! Страница «Мир» журнала: карточка мира (`world_card` из scripts/ui/journal_panel.gd) и хроника — что
//! в нём случилось, смена за сменой (scripts/world/chronicle.gd). Хроника у каждого края своя и лежит
//! в его файле. О соседе, почте миров и рейсах между ними она пока молчит: этих систем в ядре нет.

use super::{voyage::words::land, work::Tone, GameWorld, STEP};
use crate::{
    afar::{tales::tale, Name},
    echo::song::grove_title,
    godot::{Dictionary, Variant},
    lore::{letter_title, LETTER_COUNT},
    state::State,
};
use alloc::{borrow::ToOwned, format, string::String, vec, vec::Vec};

/// Столько отрезков помнит мир, столько смен в отрезке и столько имён называет его строка.
const SPANS: usize = 40;
const DAYS: i64 = 12;
const NAMED: usize = 6;
/// Событий в отрезке: пока идёт смена и когда она слилась с прошлыми.
const EVENTS: usize = 10;
const MERGED: usize = 6;
/// Столько котиков помнит смена и столько букв в имени.
const CATS: usize = 8;
const NICK: usize = 16;
/// Раз в столько секунд она смотрит, кто играет.
const LOOKS: f64 = 5.0;

/// Что случилось: вид, как его называет файл, кто, что и сколько.
#[derive(Clone, Debug, PartialEq, State)]
struct Event {
    kind: String,
    who: String,
    what: String,
    count: i64,
}

/// Смены подряд, в которые в мире играли одни и те же котики.
#[derive(Clone, Debug, PartialEq, State)]
struct Span {
    first: i64,
    last: i64,
    /// Котики сетевой игры. Играли без друзей — пусто.
    cats: Vec<String>,
    /// Работа соседа, как в файле.
    work: Variant,
    events: Vec<Event>,
}

/// Хроника мира, старые смены первыми.
#[derive(Clone, Debug, PartialEq, State)]
pub struct Chronicle {
    spans: Vec<Span>,
    /// Сколько всего сосед сделал к прошлому рассвету, как в файле.
    work: Variant,
    /// Сколько секунд она следит за игрой друзей и сколько прошло с её прошлого взгляда на них.
    clock: f64,
    waited: f64,
}

fn nothing() -> Variant {
    Variant::Dictionary(Dictionary::default())
}

/// Раздел файла, который ядро не разбирает.
fn kept(file: &Variant, key: &str) -> Variant {
    file.get(key).cloned().unwrap_or_else(nothing)
}

impl Event {
    fn read(file: &Variant) -> Option<Self> {
        let [kind, who, what, count] = file.as_array()? else {
            return None;
        };
        let [kind, who, what] =
            [kind, who, what].map(|words| words.as_str().unwrap_or("").to_owned());
        Some(Self {
            kind,
            who,
            what,
            count: count.as_int()?,
        })
    }

    fn save(&self) -> Variant {
        let words = [&self.kind, &self.who, &self.what].into_iter();
        let words = words.map(|words| Variant::from(words.as_str()));
        words.chain([self.count.into()]).collect()
    }

    /// Рекорды, номер сигнала и номер шахты остаются одни — последние.
    fn is_record(&self) -> bool {
        matches!(self.kind.as_str(), "jump" | "speed" | "signal" | "mine")
    }

    /// Постройка соседа с названием записана один раз.
    fn is_named(&self) -> bool {
        self.kind == "lib" || self.kind == "own" && !self.who.is_empty()
    }

    /// Одной фразой. `None` — о таком ядро ещё не рассказывает.
    fn words(&self) -> Option<String> {
        let Self {
            kind,
            who,
            what,
            count,
        } = self;
        let by = |deed: &str| match who.as_str() {
            "" => deed.to_owned(),
            who => format!("{deed} — {who}"),
        };
        Some(match kind.as_str() {
            "jump" => by(&format!("Рекорд прыжка: {count} м")),
            "speed" => by(&format!("Рекорд скорости: {count} км/ч")),
            "raid" => format!("Отбито налётов теней: {count}"),
            "hit" => format!("Налётов с поломками: {count}"),
            "signal" => format!("К звёздам ушёл сигнал №{count}"),
            "brew" => by("Найден секретный рецепт края"),
            "muro" => by("Найден скелет мурозавра"),
            "knock" => by("На стук снизу ответили"),
            "kitten" if who.is_empty() => format!("Котёнок {what} снят с крыши"),
            "kitten" => format!("Котёнок {what} снят с крыши — герой дня: {who}"),
            "letter" if (0..LETTER_COUNT).any(|land| letter_title(land) == what) => {
                format!("Сложено: «{what}»")
            }
            "grove" => format!("За озером выросла роща «{}»", grove(*count)?),
            "seed" => by("В новом мире посажено семечко"),
            "star" => by(&format!("Звезда получила имя «{}»", star(what)?)),
            "bell" => by(&format!(
                "Колокольчик звезды «{}» висит на Большом дереве",
                star(what)?
            )),
            "guest" => format!("В гости прилетал друг со звезды «{}»", star(what)?),
            "tale" => format!(
                "Тим и Кир сыграли сказку «{}»",
                tale(what.parse().ok()?).title
            ),
            _ => return None,
        })
    }
}

/// Имя рощи: голос её цвета столько раз, сколько в песенке слогов. Цвет записан десятками.
fn grove(song: i64) -> Option<String> {
    let color = u8::try_from(song / 10).ok()?;
    let beats = u8::try_from(song % 10).ok()?;
    let is_song = (1..=7).contains(&color) && (2..=3).contains(&beats);
    is_song.then(|| grove_title(color, beats))
}

/// Имя звезды по его номеру.
fn star(number: &str) -> Option<String> {
    Name::numbered(number.parse().ok()?).map(Name::title)
}

impl Span {
    fn new(day: i64) -> Self {
        Self {
            first: day,
            last: day,
            cats: Vec::new(),
            work: nothing(),
            events: Vec::new(),
        }
    }

    fn read(file: &Variant) -> Option<Self> {
        let cats = file.list("who").iter().filter_map(Variant::as_str);
        let first = file.get("a")?.as_int()?;
        Some(Self {
            first,
            last: file.int("b", first),
            cats: cats.map(str::to_owned).collect(),
            work: kept(file, "n"),
            events: file.list("ev").iter().filter_map(Event::read).collect(),
        })
    }

    fn save(&self) -> Variant {
        let mut file = nothing();
        file.set("a", self.first);
        file.set("b", self.last);
        let cats = self.cats.iter().map(String::as_str);
        file.set("who", Variant::from_iter(cats));
        file.set("n", self.work.clone());
        file.set(
            "ev",
            Variant::from_iter(self.events.iter().map(Event::save)),
        );
        file
    }

    /// Добавить событие, если их меньше `most`. У такого же растёт счёт.
    fn add(&mut self, event: Event, most: usize) {
        let is_same = |known: &Event| {
            let named = (&known.who, &known.what) == (&event.who, &event.what);
            known.kind == event.kind && (event.is_record() || named)
        };
        let known = self.events.iter().position(is_same);
        match known {
            None if self.events.len() < most => self.events.push(event),
            Some(i) if !event.is_record() => {
                let more = if event.is_named() { 0 } else { event.count };
                let count = &mut self.events[i].count;
                *count = count.saturating_add(more);
            }
            Some(i) if event.count >= self.events[i].count => {
                self.events.remove(i);
                self.events.push(event);
            }
            _ => (),
        }
    }

    /// Работа соседа за ещё одну смену.
    fn add_work(&mut self, more: &Variant) {
        let more = more.as_dictionary().into_iter().flat_map(|more| &more.0);
        for (deed, count) in more {
            if let (Some(deed), Some(count)) = (deed.as_str(), count.as_int()) {
                let count = self.work.int(deed, 0).saturating_add(count);
                self.work.set(deed, count);
            }
        }
    }

    /// «Дни 3–5 · играли: Кира, Тим».
    fn title(&self) -> String {
        let Self {
            first, last, cats, ..
        } = self;
        let mut words = if first == last {
            format!("День {first}")
        } else {
            format!("Дни {first}–{last}")
        };
        if !cats.is_empty() {
            let named = &cats[..cats.len().min(NAMED)];
            words += &format!(" · играли: {}", named.join(", "));
            if cats.len() > NAMED {
                words += &format!(" и ещё {}", cats.len() - NAMED);
            }
        }
        words
    }
}

impl Default for Chronicle {
    fn default() -> Self {
        Self {
            spans: Vec::new(),
            work: nothing(),
            clock: 0.0,
            waited: 0.0,
        }
    }
}

impl Chronicle {
    pub fn read(file: Option<&Variant>) -> Self {
        let Some(file) = file else {
            return Self::default();
        };
        Self {
            spans: file.list("list").iter().filter_map(Span::read).collect(),
            work: kept(file, "base"),
            ..Self::default()
        }
    }

    pub fn save(&self) -> Variant {
        let mut file = nothing();
        file.set("v", 1);
        file.set(
            "list",
            Variant::from_iter(self.spans.iter().map(Span::save)),
        );
        file.set("base", self.work.clone());
        file
    }

    /// Запись, в которую идёт смена `day`.
    fn span(&mut self, day: i64) -> &mut Span {
        if self.spans.last().is_none_or(|span| span.last < day) {
            self.spans.push(Span::new(day));
        }
        self.spans.last_mut().expect("запись этой смены")
    }

    /// Записать событие смены `day`: вид, кто и что.
    pub fn note(&mut self, day: i64, event: [&str; 3], count: i64) {
        let [kind, who, what] = event.map(str::to_owned);
        let event = Event {
            kind,
            who,
            what,
            count,
        };
        self.span(day).add(event, EVENTS);
    }

    /// Идёт шаг игры с друзьями. `true` — пора посмотреть, кто играет: так раз в несколько секунд.
    pub(super) fn looks(&mut self) -> bool {
        self.clock += STEP;
        self.waited += STEP;
        let looks = self.waited >= LOOKS;
        if looks {
            self.waited = 0.0;
        }
        looks
    }

    /// Сколько секунд она уже следит за миром.
    pub(super) fn watched(&self) -> f64 {
        self.clock
    }

    /// В эту смену в мире играет котик с таким именем.
    pub fn meet(&mut self, day: i64, nick: &str) {
        let nick: String = nick.trim().chars().take(NICK).collect();
        if nick.is_empty() {
            return;
        }
        let cats = &mut self.span(day).cats;
        if cats.len() < CATS && !cats.contains(&nick) {
            cats.push(nick);
        }
    }

    /// Смена `day` кончилась. Она сливается с прошлыми, если играли те же и смены идут подряд: строка на
    /// каждую была бы шумом.
    pub fn close(&mut self, day: i64) {
        if let [.., before, now] = &mut self.spans[..] {
            let is_next = (now.first, now.last) == (day, day) && before.last + 1 == day;
            let is_short = before.last - before.first + 1 < DAYS
                && before.events.len() + now.events.len() <= MERGED;
            let is_same = before.cats.len() == now.cats.len()
                && before.cats.iter().all(|cat| now.cats.contains(cat));
            if is_next && is_short && is_same {
                before.last = day;
                before.add_work(&now.work);
                for event in core::mem::take(&mut now.events) {
                    before.add(event, MERGED);
                }
                self.spans.pop();
            }
        }
        let old = self.spans.len().saturating_sub(SPANS);
        self.spans.drain(..old);
    }

    /// Страница журнала, новые смены первыми: какие это дни и что в них было.
    pub fn pages(&self) -> impl Iterator<Item = (String, Vec<String>)> + '_ {
        let spans = self.spans.iter().rev();
        spans.map(|span| {
            let events = span.events.iter().filter_map(Event::words);
            (span.title(), events.collect())
        })
    }
}

impl GameWorld {
    /// Записать событие этой смены.
    pub(super) fn note(&mut self, kind: &str, who: &str, count: i64) {
        self.note_thing([kind, who, ""], count);
    }

    /// То же, когда надо назвать ещё и что: какое письмо сложили. Глава кампании хроники не ведёт.
    pub(super) fn note_thing(&mut self, event: [&str; 3], count: i64) {
        if !self.is_story() {
            self.chronicle.note(self.clock.day, event, count);
        }
    }

    /// Рисовали ли карту руками: по номеру такой мир не построить.
    pub(super) fn is_drawn(&self) -> bool {
        let game = self.rest.get("game");
        let is_handmade = game.is_some_and(|game| game.flag("handmade", false));
        is_handmade || self.has_pack() || self.is_workshop()
    }

    /// Карточка мира: как он зовётся, какой идёт день, его номер, задание дня и что сегодня просит город.
    pub fn world_card(&self) -> Vec<(Tone, String)> {
        let name = match self.title.as_str() {
            _ if self.is_flat() => "Ровная площадка",
            "" => land(self.land.biome)[0],
            title => title,
        };
        let mut card = vec![
            (Tone::Gold, format!("Мир «{name}»")),
            (Tone::Dim, format!("День {}", self.clock.day)),
        ];
        if self.home >= 0 && !self.is_drawn() {
            let words = "Назови его другу — у него будет такой же мир.";
            card.push((Tone::Dim, format!("Номер мира: {}. {words}", self.home)));
        }
        card.extend(self.daily_card());
        let kitten = self.kitten_card();
        card.extend(kitten.map(|words| (Tone::Gold, words)));
        let kittens = self.kittens_saved();
        if kittens > 0 {
            card.push((Tone::Works, format!("Котят спасено: {kittens}")));
        }
        card.extend(self.city_card());
        let words = "Хроника — что было в этом мире: рекорды, налёты и сигналы.";
        card.push((Tone::Dim, words.into()));
        card
    }
}
