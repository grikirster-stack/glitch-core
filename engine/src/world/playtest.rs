//! «Запись прогона»: что ребёнок делал, где застрял и куда ушло время — словами, по минутам. Включает её
//! взрослый, в файл пишет клиент (`PlaytestLog`, `PlayDiary`).
//!
//! Мир о записи не знает: она читает его дела ([`GameWorld::take_memos`]), сравнивает его с прошлым шагом и
//! ничего в нём не меняет.

mod deeds;
mod events;
mod goals;
mod path;
mod place;
mod session;
mod summary;
mod words;

pub use path::Chart;

use super::{Card, GameWorld, Memo, StoryStep};
use crate::{body::TILE, catalog::ItemSet, hero::Hurt, math::Vec2};
use alloc::{format, string::String, vec::Vec};
use deeds::{Chore, Deeds, Sum};
use events::{Day, Past};
use goals::Goals;
use path::{Mark, Trail};
use place::Stay;
use words::{clock, many, WALKED};

/// Время здесь считают шагами игры.
const SECOND: i64 = 60;
const MINUTE: i64 = 60 * SECOND;
/// Столько игру не трогали — это простой. Столько же провисела старая цель — о ней говорят снова.
const IDLE: i64 = 20 * SECOND;
/// Окно мелькнуло быстрее — строки оно не стоит.
const GLANCE: i64 = 3 * SECOND;
/// То же дело через столько шагов — всё ещё та же строка: десять ламп подряд, болтливый сосед.
const SERIES: i64 = 10 * SECOND;
/// О полном рюкзаке говорим не чаще.
const CRAMMED: i64 = 20 * SECOND;
/// Столько клеток за секунду — он шёл, а столько ногами не пройти: его перенесло.
const WALK: f64 = 1.5;
const LEAP: f64 = 100.0;
/// Меньше стольких клеток за минуту — топтался на месте.
const STROLL: i64 = 10;
/// Столько имён помещается в строку минуты.
const TOP: usize = 3;

/// Чего мир сам не знает: что на экране и давно ли трогали игру.
#[derive(Clone, Copy, Debug, Default)]
pub struct Sight<'a> {
    /// Карточка «Сейчас», если она на экране.
    pub card: Option<&'a Card>,
    /// Какое окно открыто: «рюкзак», «журнал».
    pub window: Option<&'static str>,
    /// Сколько секунд игру не трогали.
    pub still: f64,
}

/// Чем котик занят эту секунду. Если сразу всем, важнее то, что ниже.
#[derive(Clone, Copy, Debug, Default, Eq, Ord, PartialEq, PartialOrd)]
enum Busy {
    #[default]
    Stood,
    Walked,
    Dug,
    Built,
    Fought,
    Browsed,
    Crafted,
}

impl Busy {
    const ALL: [Self; 7] = [
        Self::Stood,
        Self::Walked,
        Self::Dug,
        Self::Built,
        Self::Fought,
        Self::Browsed,
        Self::Crafted,
    ];

    const fn word(self) -> &'static str {
        match self {
            Self::Stood => "стоял",
            Self::Walked => "ходил",
            Self::Dug => "копал",
            Self::Built => "строил",
            Self::Fought => "в бою",
            Self::Browsed => "в окне",
            Self::Crafted => "мастерил",
        }
    }
}

/// Одно занятие подряд: сколько секунд и с какого шага.
#[derive(Clone, Copy, Debug, Default)]
struct Run {
    busy: Busy,
    seconds: i64,
    since: i64,
}

/// Как долго игру не трогали.
#[derive(Clone, Copy, Debug, Default)]
struct Rest {
    /// Сколько секунд тишины было на прошлом шаге.
    still: f64,
    /// Сколько шагов она идёт.
    steps: i64,
    count: i64,
    most: i64,
}

impl Rest {
    /// Ещё шаг. Возвращает, что сказать: простой начался или кончился.
    fn watch(&mut self, still: f64) -> Option<String> {
        let is_touched = still <= 0.0 || still < self.still;
        self.still = still;
        if is_touched {
            let held = core::mem::take(&mut self.steps);
            return (held >= IDLE).then(|| format!("снова играет после {} простоя", clock(held)));
        }
        self.steps += 1;
        if self.steps < IDLE {
            return None;
        }
        self.most = self.most.max(self.steps);
        if self.steps > IDLE {
            return None;
        }
        self.count += 1;
        Some("**простой от 20 с**".into())
    }
}

/// Окно игры свернули или закрыли другим.
#[derive(Clone, Copy, Debug, Default)]
struct Away {
    is_on: bool,
    count: i64,
    steps: i64,
}

/// Что накопилось за минуту.
#[derive(Clone, Debug, Default)]
struct Minute {
    deeds: Deeds,
    path: f64,
    /// Сколько шагов было открыто окно.
    browsed: i64,
}

/// Один прогон: от входа в мир до выхода.
#[derive(Clone, Debug)]
pub struct Record {
    /// Сколько шагов в неё играли. Пока окно игры в фоне, счёт стоит.
    now: i64,
    /// Ни строк, ни карты пути: нужен только итог ([`Record::session`]).
    is_brief: bool,
    /// Строки, которых ещё нет в файле.
    lines: Vec<String>,
    past: Past,
    goals: Goals,
    rest: Rest,
    away: Away,
    /// Какое окно открыто и с какого шага. Сколько шагов ушло на каждое.
    window: Option<(&'static str, i64)>,
    windows: Sum,
    busy: Busy,
    /// Секунды на каждое занятие.
    spent: [i64; Busy::ALL.len()],
    run: Run,
    longest: Run,
    /// Где котик был секунду назад и сколько клеток прошёл.
    from: Vec2,
    path: f64,
    stay: Stay,
    /// Секунды в каждом месте.
    places: Sum,
    deepest: i32,
    /// Путь по каждому краю, где он побывал.
    trails: Vec<Trail>,
    minute: Minute,
    total: Deeds,
    /// Сколько рыбок сегодня пришло и сколько ушло.
    today: [Sum; 2],
    days: Vec<Day>,
    /// Отчего он погибал и как об этом сказать.
    deaths: Vec<(Option<Hurt>, String)>,
    /// На каком шаге и что впервые попало к нему в лапы.
    finds: Vec<(i64, String)>,
    /// Что он в этом прогоне уже мастерил.
    made: ItemSet,
    /// О каких шагах истории сегодня уже сказано.
    steps: Vec<StoryStep>,
    /// Последнее дело, о котором сказано строкой, и на каком шаге.
    told: Option<(Memo, i64)>,
    /// До этого шага о полном рюкзаке молчим.
    full_till: i64,
}

impl Record {
    /// Начать запись. Сделанное раньше в неё не попадёт.
    pub fn new(world: &mut GameWorld) -> Self {
        world.take_memos();
        Self {
            now: 0,
            is_brief: false,
            lines: Vec::new(),
            past: Past::of(world),
            goals: Goals::default(),
            rest: Rest::default(),
            away: Away::default(),
            window: None,
            windows: Sum::default(),
            busy: Busy::default(),
            spent: [0; Busy::ALL.len()],
            run: Run::default(),
            longest: Run::default(),
            from: world.hero.position,
            path: 0.0,
            stay: Stay::default(),
            places: Sum::default(),
            deepest: 0,
            trails: Vec::new(),
            minute: Minute::default(),
            total: Deeds::default(),
            today: Default::default(),
            days: Vec::new(),
            deaths: Vec::new(),
            finds: Vec::new(),
            made: ItemSet::default(),
            steps: Vec::new(),
            told: None,
            full_till: 0,
        }
    }

    /// Мир сделал шаг.
    pub fn step(&mut self, world: &mut GameWorld, sight: &Sight) {
        for memo in world.take_memos() {
            self.note(world, memo);
        }
        self.watch_world(world);
        if self.away.is_on {
            return;
        }
        self.now += 1;
        self.watch_player(world, sight);
        if self.now % SECOND == 0 {
            self.close_second(world);
        }
        if self.now % MINUTE == 0 {
            self.close_minute();
        }
    }

    /// Игра ушла в фон. Мир с друзьями идёт и без хозяина, а время прогона стоит.
    pub fn leave(&mut self) {
        if self.away.is_on {
            return;
        }
        self.close_window();
        (self.rest.still, self.rest.steps) = (0.0, 0);
        self.away.is_on = true;
        self.away.count += 1;
        self.say("окно игры в фоне (свернули, переключились или заблокировали экран)");
    }

    /// Игра снова перед глазами. `gone` — сколько секунд её не видели.
    pub fn come_back(&mut self, gone: f64) {
        if !core::mem::take(&mut self.away.is_on) {
            return;
        }
        let gone = (gone * SECOND as f64) as i64;
        self.away.steps += gone;
        let gone = clock(gone);
        self.say(&format!(
            "окно игры снова перед глазами — было в фоне {gone}"
        ));
    }

    /// Последняя строка: вышел из мира, закрыл игру. Файл без неё кончился сам — игра упала или её сняли.
    pub fn finish(&mut self, words: &str) {
        self.close_window();
        self.close_minute();
        self.say(words);
    }

    /// Новые строки таблицы «время — событие».
    pub fn take_lines(&mut self) -> Vec<String> {
        core::mem::take(&mut self.lines)
    }

    fn say(&mut self, words: &str) {
        if self.is_brief {
            return;
        }
        let words = words.replace(['|', '\n'], "/");
        self.lines
            .push(format!("| {} | {words} |", clock(self.now)));
    }

    /// Этой секундой он занят этим, если не чем-то поважнее.
    fn be(&mut self, busy: Busy) {
        self.busy = self.busy.max(busy);
    }

    /// На чём он сейчас: « на «Построй печку», окно «рюкзак»».
    fn aim(&self) -> String {
        let goal = self.goals.now().map(|text| format!(" на «{text}»"));
        let window = self.window.map(|(name, _)| format!(", окно «{name}»"));
        goal.into_iter().chain(window).collect()
    }

    /// Записать дело: в счёт — всегда, а строкой — только заметное.
    fn note(&mut self, world: &GameWorld, memo: Memo) {
        if matches!(memo, Memo::Story(step) if !self.is_news(step)) {
            return;
        }
        self.be(match memo {
            Memo::Dug(_) | Memo::Felled(_) => Busy::Dug,
            Memo::Placed(_) | Memo::Built(_) | Memo::Sown(_) => Busy::Built,
            Memo::Made(..) => Busy::Crafted,
            Memo::Dispelled => Busy::Fought,
            _ => Busy::Stood,
        });
        if matches!(memo, Memo::Built(_)) {
            self.mark(world, Mark::Built);
        }
        let (chore, name, count) = world.memo_words(memo);
        self.minute.deeds.add(chore, &name, count);
        let mut kind = chore;
        if let Memo::Fish(why, paid) = memo {
            self.today[usize::from(paid < 0)].add(&name, count);
            if why.is_move() {
                kind = Chore::Move;
            }
        }
        self.total.add(kind, &name, count);
        if let Some(words) = self.tell(memo, &name, count) {
            self.say(&words);
        }
    }

    /// Озеро и лапа зовут каждую ночь, а радисты болтают каждый день: об этих шагах говорим раз в день.
    fn is_news(&mut self, step: StoryStep) -> bool {
        use StoryStep::{Aerial, Glint, PawReturn};
        let is_usual = matches!(step, Glint | PawReturn | Aerial);
        if is_usual && self.steps.contains(&step) {
            return false;
        }
        self.steps.push(step);
        true
    }

    /// Что сказать о деле сразу, не дожидаясь конца минуты.
    fn tell(&mut self, memo: Memo, name: &str, count: i64) -> Option<String> {
        Some(match memo {
            Memo::Built(_) | Memo::Talked(_) | Memo::Read(_) if self.repeats(memo) => return None,
            Memo::Built(_) => format!("поставил: {name}"),
            Memo::Talked(_) => format!("поговорил: {name}"),
            Memo::Read(_) => format!("прочитал: {name}"),
            Memo::Made(item, _) if self.made.insert(item) => format!("сделал: {name}"),
            Memo::Stored(..) => format!("сложил груз на склад: {name} ×{count}"),
            Memo::Taught(_) => format!("научил работника: {name}"),
            Memo::Feast => "устроил праздник двора".into(),
            Memo::Story(_) => format!("история: {name}"),
            Memo::Fish(why, ..=-1) if !why.is_move() => {
                format!("потратил рыбок: {count} — {name}")
            }
            _ => return None,
        })
    }

    /// Такое же дело сразу вслед за таким же.
    fn repeats(&mut self, memo: Memo) -> bool {
        let told = self.told.replace((memo, self.now));
        told.is_some_and(|(last, at)| last == memo && self.now - at <= SERIES)
    }

    /// Что было на экране и трогал ли он игру.
    fn watch_player(&mut self, world: &GameWorld, sight: &Sight) {
        if let Some(words) = sight.card.and_then(|card| self.goals.watch(card)) {
            self.say(&words);
        }
        self.watch_window(sight.window);
        let was_idle = self.rest.steps >= IDLE;
        if let Some(words) = self.rest.watch(sight.still) {
            let aim = if was_idle { String::new() } else { self.aim() };
            self.say(&(words + &aim));
        }
        let chops = world.chopping.is_some_and(|(_, done)| done > 0.0);
        if chops || world.paws.progress > 0.0 {
            self.be(Busy::Dug);
        }
    }

    fn watch_window(&mut self, window: Option<&'static str>) {
        if window.is_some() {
            self.be(Busy::Browsed);
            self.minute.browsed += 1;
        }
        if window != self.window.map(|(name, _)| name) {
            self.close_window();
            self.window = window.map(|name| (name, self.now));
        }
    }

    fn close_window(&mut self) {
        let Some((name, since)) = self.window.take() else {
            return;
        };
        let held = self.now - since;
        self.windows.add(name, held);
        if held >= GLANCE {
            self.say(&format!("окно «{name}» — {}", clock(held)));
        }
    }

    /// Секунда прошла: чем он был занят, где и сколько прошёл.
    fn close_second(&mut self, world: &GameWorld) {
        let at = world.hero.position;
        let walked = core::mem::replace(&mut self.from, at).distance_to(at) / TILE;
        if walked < LEAP {
            self.path += walked;
            self.minute.path += walked;
            if walked >= WALK {
                self.be(Busy::Walked);
            }
        }
        let busy = core::mem::take(&mut self.busy);
        self.spent[busy as usize] += 1;
        if self.run.busy != busy {
            (self.run.busy, self.run.seconds) = (busy, 0);
            self.run.since = self.now - SECOND;
        }
        self.run.seconds += 1;
        if busy != Busy::Stood && self.run.seconds > self.longest.seconds {
            self.longest = self.run;
        }
        self.watch_place(world);
        self.watch_path(world, walked < LEAP);
        self.watch_dent(world);
    }

    /// Минута прошла, а последняя — и неполная: строка о том, что он успел. Ничего не успел — нет и строки.
    fn close_minute(&mut self) {
        let minute = core::mem::take(&mut self.minute);
        let mut parts = minute.deeds.words(&Chore::MINUTE, TOP);
        let path = minute.path as i64;
        if path >= STROLL {
            parts.push(format!("прошёл {}", many(path, WALKED)));
        }
        let browsed = minute.browsed / SECOND;
        if browsed > 0 {
            parts.push(format!("в окнах {browsed} с"));
        }
        if parts.is_empty() {
            return;
        }
        let (number, place) = ((self.now + MINUTE - 1) / MINUTE, &self.stay.place);
        let words = format!("минута {number} · {place} · {}", parts.join(" · "));
        self.say(&words);
    }
}
