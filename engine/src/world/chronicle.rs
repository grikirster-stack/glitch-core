//! Страница «Мир» журнала: карточка мира (`world_card` из scripts/ui/journal_panel.gd) и хроника — что
//! в нём случилось, смена за сменой (scripts/world/chronicle.gd). Хроника у каждого края своя и лежит
//! в его файле.

use super::{keeper::is_template, voyage::words::land, work::Tone, GameWorld, News, STEP};
use crate::{
    afar::{tales::tale, Name},
    catalog::Item,
    echo::song::grove_title,
    godot::{Dictionary, Variant},
    lore::{letter_title, LETTER_COUNT},
    state::State,
    theater::OwnTale,
};
use alloc::{borrow::ToOwned, format, string::String, vec, vec::Vec};
use core::cmp::Reverse;

/// Столько отрезков помнит мир, столько смен в отрезке и столько имён называет его строка.
const SPANS: usize = 40;
const DAYS: i64 = 12;
const NAMED: usize = 6;
/// Сколько имён, счетов соседа и новых построек называет карточка вернувшемуся.
const GUESTS_SHOWN: usize = 4;
const WORK_SHOWN: usize = 3;
const BUILT_SHOWN: usize = 3;
/// Длиннее стольких байтов строка о постройках не бывает: карточку читают и на телефоне.
const ROW: usize = 255;
/// Событий в отрезке: пока идёт смена и когда она слилась с прошлыми.
const EVENTS: usize = 10;
const MERGED: usize = 6;
/// Столько котиков помнит смена и столько букв в имени.
const CATS: usize = 8;
const NICK: usize = 16;
/// Раз в столько секунд она смотрит, кто играет.
const LOOKS: f64 = 5.0;
/// Работа соседа: как её зовёт файл и как — запись. «Поставлено» и «убрано лишних», а не «починено» и «убрано чужих»: сюда же
/// идут блоки его собственных построек.
const WORK: [(&str, &str); 6] = [
    ("fix", "поставлено блоков"),
    ("tidy", "убрано лишних"),
    ("dig", "выкопано в шахте"),
    ("chop", "срублено деревьев"),
    ("fuel", "подкинуто угля"),
    ("sow", "посеяно геля"),
];

/// Что случилось: вид, как его называет файл, кто, что и сколько.
#[derive(Clone, Debug, PartialEq, State)]
pub(super) struct Event {
    pub kind: String,
    pub who: String,
    pub what: String,
    pub count: i64,
}

/// Смены подряд, в которые в мире играли одни и те же котики.
#[derive(Clone, Debug, PartialEq, State)]
pub(super) struct Span {
    first: i64,
    pub last: i64,
    /// Котики сетевой игры. Играли без друзей — пусто.
    pub cats: Vec<String>,
    /// Работа соседа, как в файле.
    work: Variant,
    pub events: Vec<Event>,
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

    /// Название постройки, которое можно показать всем: оно из файла мира или с нашей заготовки, а не от модели.
    fn shown_build(&self) -> Option<&str> {
        let is_shown = self.kind == "lib" || self.kind == "own" && is_template(&self.who);
        Some(self.who.as_str()).filter(|who| is_shown && !who.is_empty())
    }

    /// Одной фразой. `None` — о таком говорит вся запись сразу ([`Span::story`]).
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
            "free" if who.is_empty() => {
                format!("Давно оставленное хозяйство стало общим — построек: {count}")
            }
            "free" => format!("Хозяйство котика {who} стало общим — построек: {count}"),
            "star" => by(&format!("Звезда получила имя «{}»", star(what)?)),
            "bell" => by(&format!(
                "Колокольчик звезды «{}» висит на Большом дереве",
                star(what)?
            )),
            "guest" => format!("В гости прилетал друг со звезды «{}»", star(what)?),
            "word" => by(&format!("В небе загорелось слово «{}»", star(what)?)),
            "greet" => by(&format!("Привет из мира «{what}»")),
            "circle" => by("Привет облетел все миры"),
            "tale" => format!(
                "Тим и Кир сыграли сказку «{}»",
                tale(what.parse().ok()?).title
            ),
            "own_tale" => by(&format!(
                "Новая сказка в театре: «{}»",
                OwnTale::numbered(what.parse().ok()?).title()
            )),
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

/// Имя звезды по его номеру. Слово котика из тех же слогов, и номер у него такой же.
pub(super) fn star(number: &str) -> Option<String> {
    Name::numbered(number.parse().ok()?).map(Name::title)
}

/// «Кира, Тим и ещё 2».
fn names(cats: &[String], most: usize) -> String {
    let named = cats[..cats.len().min(most)].join(", ");
    match cats.len().saturating_sub(most) {
        0 => named,
        more => format!("{named} и ещё {more}"),
    }
}

/// Что сосед построил: сколько названий влезет в строку, столько и назовём.
fn built_line(built: &[&str], own: i64) -> Option<String> {
    let tail = if own > 0 {
        format!("Придумано и построено своих построек: {own}.")
    } else {
        String::new()
    };
    if built.is_empty() {
        return Some(tail).filter(|tail| !tail.is_empty());
    }
    let head = if built.len() == 1 {
        "Новая постройка"
    } else {
        "Новые постройки"
    };
    let line = |shown: usize| {
        let named: Vec<String> = built[..shown]
            .iter()
            .map(|title| format!("«{title}»"))
            .collect();
        let what = match (shown, built.len() - shown) {
            (0, all) => format!("{all}"),
            (_, 0) => named.join(", "),
            (_, more) => format!("{} и ещё {more}", named.join(", ")),
        };
        let gap = if tail.is_empty() { "" } else { " " };
        format!("{head}: {what}.{gap}{tail}")
    };
    let mut lines = (0..=built.len().min(BUILT_SHOWN)).rev().map(line);
    lines.find(|line| line.len() <= ROW)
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

    /// «Дни 3–5 · играли: Кира, Тим». Где живёт сосед, там играют у него в гостях.
    fn title(&self, has_keeper: bool) -> String {
        let Self {
            first, last, cats, ..
        } = self;
        let mut words = if first == last {
            format!("День {first}")
        } else {
            format!("Дни {first}–{last}")
        };
        if !cats.is_empty() {
            let deed = if has_keeper {
                "в гостях"
            } else {
                "играли"
            };
            words += &format!(" · {deed}: {}", names(cats, NAMED));
        }
        words
    }

    /// События одного вида.
    fn of<'a>(&'a self, kind: &'a str) -> impl Iterator<Item = &'a Event> {
        self.events.iter().filter(move |event| event.kind == kind)
    }

    /// Рейсы и посылки по мирам: из какого и чьи.
    fn by_world<'a>(
        &'a self,
        kind: &'a str,
        line: fn(&Event) -> String,
    ) -> Vec<(&'a str, Vec<String>)> {
        let mut worlds: Vec<(&'a str, Vec<String>)> = Vec::new();
        for event in self.of(kind) {
            let known = worlds.iter().position(|(world, _)| *world == event.what);
            let i = known.unwrap_or_else(|| {
                worlds.push((&event.what, Vec::new()));
                worlds.len() - 1
            });
            let line = line(event);
            if !worlds[i].1.contains(&line) {
                worlds[i].1.push(line);
            }
        }
        worlds
    }

    /// Что сделал сосед. Как его зовут, неизвестно — просто «Сосед».
    fn keeper_story(&self, keeper: &str) -> Vec<String> {
        let mut story = Vec::new();
        let work = WORK.iter().filter_map(|&(deed, words)| {
            let count = self.work.int(deed, 0);
            (count > 0).then(|| format!("{words}: {count}"))
        });
        let work: Vec<String> = work.collect();
        if !work.is_empty() {
            let who = if keeper.is_empty() {
                "Сосед"
            } else {
                keeper
            };
            story.push(format!("{who} — {}", work.join(", ")));
        }
        story
    }

    /// Что он построил. Если название своей постройки придумала модель, его видит только тот, у кого в чате разрешён свой
    /// текст.
    fn builds_story(&self, own_names: bool) -> Vec<String> {
        let mut story = Vec::new();
        let quote = |event: &Event| format!("«{}»", event.who);
        let built: Vec<String> = self.of("lib").map(quote).collect();
        match built.len() {
            0 => {}
            1 => story.push(format!("Новая постройка: {}", built[0])),
            _ => story.push(format!("Новые постройки: {}", built.join(", "))),
        }
        let is_named =
            |event: &&Event| !event.who.is_empty() && (own_names || is_template(&event.who));
        let own: Vec<String> = self.of("own").filter(is_named).map(quote).collect();
        let more = self.of("own").filter(|event| !is_named(event));
        let more: i64 = more.map(|event| event.count.max(1)).sum();
        match (own.is_empty(), more) {
            (true, 0) => {}
            (true, _) => story.push(format!("Придумано и построено своих построек: {more}")),
            (false, 0) => story.push(format!("Придумано и построено: {}", own.join(", "))),
            (false, _) => story.push(format!(
                "Придумано и построено: {} и ещё {more}",
                own.join(", ")
            )),
        }
        story
    }

    /// Что было за эти смены: рейсы сюда, работа соседа, его постройки и новая шахта, помощь ему, посылки, всё остальное и рейсы
    /// отсюда (`Chronicle.sentences`).
    fn story(&self, keeper: &str, own_names: bool) -> Vec<String> {
        let who = |event: &Event| event.who.clone();
        let gift = |event: &Event| match event.who.as_str() {
            "" => format!("{}", event.count),
            who => format!("{who} — {}", event.count),
        };
        let mut story: Vec<String> = Vec::new();
        for (world, cats) in self.by_world("in", who) {
            story.push(format!("Рейс из мира «{world}»: {}", names(&cats, NAMED)));
        }
        story.extend(self.keeper_story(keeper));
        story.extend(self.builds_story(own_names));
        for Event { count, .. } in self.of("mine") {
            story.push(format!(
                "Порода в шахте соседа кончилась — открыта новая рядом, уже {count}-я"
            ));
        }
        let gifts = self.of("gift").filter(|event| event.count > 0);
        let gifts: Vec<String> = gifts.map(gift).collect();
        if !gifts.is_empty() {
            story.push(format!("Помощь соседу блоками: {}", gifts.join(", ")));
        }
        for (world, parcels) in self.by_world("post", gift) {
            let parcels = parcels.join(", ");
            story.push(format!("Посылки почтой из мира «{world}»: {parcels}"));
        }
        story.extend(self.events.iter().filter_map(Event::words));
        for (world, cats) in self.by_world("out", who) {
            story.push(format!("Рейс в мир «{world}»: {}", names(&cats, NAMED)));
        }
        story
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

    /// Помощь соседу: котик положил ему в сундук столько нужных блоков, а меньше нуля — забрал назад. Ответ — на сколько
    /// запись изменилась: вчерашняя помощь остаётся в хронике.
    pub(super) fn gift(&mut self, day: i64, nick: &str, more: i64) -> i64 {
        let nick: String = nick.trim().chars().take(NICK).collect();
        let has_day = self.spans.last().is_some_and(|span| span.last >= day);
        if nick.is_empty() || more == 0 || more < 0 && !has_day {
            return 0;
        }
        let events = &mut self.span(day).events;
        let is_his = |event: &Event| event.kind == "gift" && event.who == nick;
        let Some(i) = events.iter().position(is_his) else {
            if more < 0 || events.len() >= EVENTS {
                return 0;
            }
            events.push(Event {
                kind: "gift".into(),
                who: nick,
                what: String::new(),
                count: more,
            });
            return more;
        };
        let was = events[i].count;
        events[i].count = (was + more).max(0);
        let now = events[i].count;
        if now == 0 {
            events.remove(i);
        }
        now - was
    }

    /// Сколько нужных блоков соседу по всем записям принёс котик с этим ником (`Passport.gifts_of`).
    pub(super) fn gifts_of(&self, nick: &str) -> i64 {
        let nick: String = nick.trim().chars().take(NICK).collect();
        let gifts = self.spans.iter().flat_map(|span| span.of("gift"));
        let own = gifts.filter(|gift| gift.who == nick);
        own.map(|gift| gift.count).sum()
    }

    /// Рассвет: что сосед сделал с прошлого рассвета, идёт в запись смены `day` (`_sample`).
    fn note_work(&mut self, day: i64, deeds: [(&str, i64); 6]) {
        for (deed, count) in deeds {
            let more = count - self.work.int(deed, 0);
            if more > 0 {
                let work = &mut self.span(day).work;
                let count = work.int(deed, 0) + more;
                work.set(deed, count);
            }
        }
        self.start_work(deeds);
    }

    /// Считать его работу отсюда.
    fn start_work(&mut self, deeds: [(&str, i64); 6]) {
        let fields = deeds.map(|(deed, count)| (deed.into(), count.into()));
        self.work = Variant::Dictionary(Dictionary(fields.into()));
    }

    /// Что сделал сосед по имени `keeper` со смены `day` (`NetAway.keeper_rows`). Запись, начатая раньше, шла ещё при
    /// котике и не в счёт. О постройках, которые соседу назвала модель, говорим только числом.
    pub(super) fn keeper_since(&self, day: i64, keeper: &str) -> Vec<News> {
        let spans = || self.spans.iter().filter(|span| span.first >= day);
        let mut work = WORK.map(|(deed, words)| {
            let count = spans().map(|span| span.work.int(deed, 0)).sum::<i64>();
            (count, words)
        });
        // Поровну — в порядке хроники.
        work.sort_by_key(|&(count, _)| Reverse(count));
        let work = work.into_iter().filter(|&(count, _)| count > 0);
        let work = work.map(|(count, words)| format!("{words}: {count}"));
        let work: Vec<String> = work.take(WORK_SHOWN).collect();
        let did =
            (!work.is_empty()).then(|| format!("{keeper} за это время — {}.", work.join(", ")));
        let mut built: Vec<&str> = Vec::new();
        for title in spans().flat_map(|span| span.events.iter().filter_map(Event::shown_build)) {
            if !built.contains(&title) {
                built.push(title);
            }
        }
        let own = spans().flat_map(|span| span.of("own"));
        let own = own.filter(|event| event.shown_build().is_none());
        let own = own.map(|event| event.count.max(1)).sum();
        let mines = spans().flat_map(|span| span.of("mine"));
        let mine = mines.map(|event| event.count).max().unwrap_or(0);
        let mine = (mine > 0).then(|| {
            format!("Порода в шахте соседа кончилась — открыта новая рядом, уже {mine}-я.")
        });
        let rows = [
            (Item::STONE, did),
            (Item::PLANKS, built_line(&built, own)),
            (Item::STONE, mine),
        ];
        let rows = rows.into_iter().filter_map(|(icon, words)| {
            Some(News {
                words: words?,
                icon,
            })
        });
        rows.collect()
    }

    /// Все записи, свежие первыми: из них берёт истории сосед.
    pub(super) fn past(&self) -> impl Iterator<Item = &Span> {
        self.spans.iter().rev()
    }

    /// Последняя постройка соседа, чьё название можно показать всем.
    pub(super) fn latest_build(&self) -> Option<&str> {
        let mut events = self.past().flat_map(|span| span.events.iter().rev());
        events.find_map(Event::shown_build)
    }

    /// Кто заходил со смены `day`, кроме самого котика (`NetAway.visitors`).
    pub(super) fn guests_since(&self, day: i64, me: &str) -> Option<News> {
        let me: String = me.trim().chars().take(NICK).collect();
        let mut cats: Vec<String> = Vec::new();
        let spans = self.spans.iter().filter(|span| span.last >= day);
        for cat in spans.flat_map(|span| &span.cats) {
            if *cat != me && !cats.contains(cat) {
                cats.push(cat.clone());
            }
        }
        (!cats.is_empty()).then(|| News {
            words: format!("Заходили: {}.", names(&cats, GUESTS_SHOWN)),
            icon: Item::NONE,
        })
    }

    /// Страница журнала, новые смены первыми: какие это дни и что в них было. `keeper` — как зовут соседа этого мира, пусто —
    /// его здесь нет.
    pub fn pages<'a>(
        &'a self,
        keeper: &'a str,
        own_names: bool,
    ) -> impl Iterator<Item = (String, Vec<String>)> + 'a {
        let spans = self.spans.iter().rev();
        spans.map(move |span| {
            let title = span.title(!keeper.is_empty());
            (title, span.story(keeper, own_names))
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

    /// Смена `day` кончилась: в её запись идёт ещё и то, что за неё сделал сосед.
    pub fn close_chronicle(&mut self, day: i64) {
        if let Some(deeds) = self.keeper_deeds().filter(|_| !self.is_story()) {
            self.chronicle.note_work(day, deeds);
        }
        self.chronicle.close(day);
    }

    /// Файл старше хроники: всё, что сосед сделал за жизнь мира, в первую запись не пойдёт.
    pub(super) fn start_keeper_work(&mut self) {
        if let Some(deeds) = self.keeper_deeds() {
            self.chronicle.start_work(deeds);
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
        match self.charter() {
            Some(charter) => card.extend(self.keeper_card(&charter.name)),
            None => card.push((Tone::Dim, words.into())),
        }
        let far = self.far_asks();
        if !far.is_empty() {
            card.push((Tone::Gold, "Ждут в других мирах:".into()));
            card.extend(far.into_iter().map(|words| (Tone::Asks, words)));
            let words = "Это отправляют почтовой ракетой: заказ мира появится на её доске.";
            card.push((Tone::Dim, words.into()));
        }
        card
    }

    /// О соседе: чем он занят и чего ему не хватает.
    fn keeper_card(&self, name: &str) -> Vec<(Tone, String)> {
        let busy = self.keeper_business().map(|busy| format!(" — {busy}"));
        let line = format!("Сосед: {name}{}", busy.unwrap_or_default());
        let asks = self.keeper_asks_words();
        let mut card = vec![(Tone::Plain, line)];
        if asks.is_empty() {
            let words = "Помочь соседу — положить блоки в сундук у таблички. Имя помощника останется в хронике.";
            card.push((Tone::Dim, words.into()));
        } else {
            card.push((Tone::Asks, format!("Соседу не хватает: {asks}")));
            let words = "Положи это в сундук у таблички — имя помощника останется в хронике.";
            card.push((Tone::Dim, words.into()));
        }
        card
    }
}
