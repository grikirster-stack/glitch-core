//! Что говорит сосед: облачком над собой, а изредка и строкой в чат, как любой игрок. С котиком, которого увидел, он
//! здоровается по имени, на готовые фразы отвечает готовыми же. Своего текста игроков он не читает.

use super::{
    recall::{Part, Saying},
    Case, Charter, Duty, Job, Keeper, Post, Stance,
};
use crate::{
    body::center,
    chat::{Mode, PHRASES},
    keeper::{fill, is_named},
    math::Vec2,
    state::State,
    world::{GameWorld, Speech, STEP},
};
use alloc::{borrow::ToOwned, format, string::String, vec::Vec};

/// Облачко висит столько секунд.
const LASTS: f64 = 5.0;
/// Котика он видит с такого расстояния, а с тем, кто подошёл к табличке вплотную, здоровается ещё раз — облачком и не
/// чаще, чем раз в столько секунд.
const SEES: f64 = 240.0;
const BESIDE: f64 = 72.0;
const HELLO: f64 = 45.0;
/// В чат он пишет не чаще раза в столько секунд, а с одним и тем же котиком здоровается там раз в десять минут.
const CHAT: f64 = 45.0;
const AGAIN: f64 = 600.0;
/// Стольких, с кем здоровался, он помнит.
const KNOWN: usize = 64;
/// Готовую фразу он слышит с такого расстояния, отвечает через столько секунд, как тот, кто набирает ответ, и не чаще.
const HEARS: f64 = 480.0;
const THINKS: f64 = 1.4;
const REPLIES: f64 = 8.0;
/// На место этих слов в его воспоминании встают «вчера» и рекорд.
const WHEN: &str = "{when}";
const COUNT: &str = "{count}";
/// Счёт фраз по кругу.
const ROUND: usize = 250;

/// Что именно он сказал.
#[derive(Clone, Copy, Debug, PartialEq, State)]
pub enum Line {
    /// Фраза устава на этот случай, с таким номером.
    Own(Case, usize),
    /// Готовая фраза чата с этим номером.
    Ready(usize),
    /// Он вспоминает, как отозвался на стук.
    Recalls(Part),
}

/// Кому и чем он собирается ответить. `None` — приветствием.
#[derive(Clone, Copy, Debug, PartialEq, State)]
struct Answer {
    uid: i64,
    phrase: Option<usize>,
    wait: f64,
}

/// Голос соседа.
#[derive(Clone, Debug, PartialEq, State)]
pub struct Voice {
    pub line: Line,
    /// К кому он обращается и как того зовут. Никого рядом — пусто.
    pub to: Option<i64>,
    pub nick: String,
    /// О какой постройке речь.
    pub thing: String,
    /// Сколько ещё висит облачко и сколько ему висеть всего.
    pub left: f64,
    lasts: f64,
    /// Эту фразу он только что написал и в чат.
    pub writes: bool,
    /// Сколько всего сказал и сколько из этого написал.
    said: usize,
    pub wrote: i64,
    /// Через сколько секунд он снова поздоровается у таблички и напомнит о нехватке.
    hello: f64,
    nag: f64,
    /// До какой отметки своих часов он молчит в чате — вообще и о каждом деле.
    quiet: f64,
    pauses: [f64; Case::ALL.len()],
    greeted: Vec<(String, f64)>,
    answer: Option<Answer>,
    answers_from: f64,
}

impl Default for Voice {
    fn default() -> Self {
        Self {
            line: Line::Own(Case::Hello, 0),
            to: None,
            nick: String::new(),
            thing: String::new(),
            left: 0.0,
            lasts: LASTS,
            writes: false,
            said: 0,
            wrote: 0,
            hello: 3.0,
            nag: 0.0,
            quiet: 3.0,
            pauses: [0.0; Case::ALL.len()],
            greeted: Vec::new(),
            answer: None,
            answers_from: 0.0,
        }
    }
}

impl Voice {
    /// Облачко понемногу гаснет.
    pub(super) fn breathe(&mut self) {
        self.writes = false;
        self.left = (self.left - STEP).max(0.0);
    }

    /// Вспоминает ли он сейчас, как отозвался.
    pub(super) fn recalls(&self) -> bool {
        matches!(self.line, Line::Recalls(_))
    }

    pub(super) fn tick(&mut self) {
        self.hello -= STEP;
        self.nag -= STEP;
    }

    /// Пора ли напомнить, что блоков не хватает.
    pub(super) fn nags(&mut self, period: f64) -> bool {
        let is_due = self.nag <= 0.0;
        if is_due {
            self.nag = period;
        }
        is_due
    }

    /// Здоровался ли он с этим котиком недавно.
    fn knows(&self, nick: &str, clock: f64) -> bool {
        let mut greeted = self.greeted.iter();
        greeted.any(|(known, until)| known == nick && clock < *until)
    }

    /// Запомнить, что поздоровался (`_remember`).
    fn remember(&mut self, nick: &str, clock: f64) {
        self.greeted.retain(|(known, _)| known != nick);
        if self.greeted.len() >= KNOWN {
            self.greeted.retain(|&(_, until)| clock < until);
        }
        if self.greeted.len() >= KNOWN {
            let oldest = self.greeted.iter().enumerate();
            let oldest = oldest.min_by(|(_, (_, a)), (_, (_, b))| a.total_cmp(b));
            let oldest = oldest.map(|(i, _)| i);
            oldest.map(|i| self.greeted.remove(i));
        }
        self.greeted.push((nick.into(), clock + AGAIN));
    }

    /// Случай, номер фразы и сколько написано в чат: числа, по которым голос сверяют с игрой. Готовая фраза — сотый случай.
    pub(super) fn numbers(&self) -> (i64, i64, i64) {
        let (case, number) = match self.line {
            Line::Own(case, number) => (case as i64, number),
            Line::Ready(number) => (100, number),
            Line::Recalls(part) => (101, part.number()),
        };
        (case, number as i64, self.wrote)
    }

    /// Слова облачка на русском: `{nick}` и `{thing}` уже на месте.
    pub fn words(&self, charter: &Charter) -> String {
        self.words_in(charter, str::to_owned)
    }

    /// То же на языке игрока. `say` переводит строку словаря: фразу, пока в ней нет имени, название постройки и «новую
    /// штуку». Ник котика не переводят.
    pub fn words_in(&self, charter: &Charter, say: impl Fn(&str) -> String) -> String {
        match self.line {
            Line::Own(case, number) => {
                let phrase = say(charter.phrase(case, number));
                fill(&phrase, &self.nick, &say(&self.thing), &say("новую штуку"))
            }
            Line::Ready(number) => say(PHRASES[number]),
            Line::Recalls(part) => {
                let mut phrase = say(part.words(charter));
                if let Part::Memory(memory, when) = part {
                    phrase = phrase.replace(WHEN, &say(when.word()));
                    if let Some(count) = memory.count() {
                        phrase = phrase.replace(COUNT, &format!("{count}"));
                    }
                }
                // Привет — от соседа, а его имя, в отличие от ника котика, переводят.
                let nick = match part {
                    Part::Thanks(_) => say(&self.nick),
                    _ => self.nick.clone(),
                };
                fill(&phrase, &nick, &say(&self.thing), &say("новую штуку"))
            }
        }
    }

    /// Облачко с этими словами. `None` — оно уже погасло.
    pub fn speech(&self, text: String) -> Option<Speech> {
        (self.left > 0.0).then_some(Speech {
            age: self.lasts - self.left,
            left: self.left,
            text,
        })
    }
}

/// На какую готовую фразу чем отвечают. `Some(None)` — приветствием (`REPLIES`).
fn reply(phrase: usize) -> Option<Option<usize>> {
    Some(match PHRASES.get(phrase).copied()? {
        "Привет!" => None,
        "Пока!" => Some("Пока!"),
        "Спасибо!" | "Мяу!" => Some("Мяу!"),
        "Где ты?" => Some("Я тут!"),
        "Давай строить!" => Some("Да"),
        "Молодец!" => Some("Спасибо!"),
        _ => return None,
    })
    .map(|answer| answer.and_then(|words| PHRASES.iter().position(|&known| known == words)))
}

impl GameWorld {
    /// Где он сейчас в мире: пока сосед в чужих лапах, спросить об этом больше некого.
    pub(super) fn keeper_place(&self, keeper: &Keeper, post: &Post) -> Vec2 {
        let Stance { at, .. } = keeper.stance();
        post.middle() + at
    }

    /// Кого он сейчас видит, ближний из них (`_seen`).
    pub(super) fn seen_by_keeper(&self, here: Vec2) -> Option<usize> {
        let mut best: Option<(f64, usize)> = None;
        for (who, cat) in self.cats().enumerate() {
            let away = cat.position.distance_to(here);
            if !cat.is_dead() && away <= best.map_or(SEES, |(near, _)| near) {
                best = Some((away, who));
            }
        }
        best.map(|(_, who)| who)
    }

    /// Сказать фразу на этот случай тому, кого он видит.
    pub(super) fn keeper_says(&mut self, keeper: &mut Keeper, post: &Post, case: Case) {
        if self.on_paper {
            return;
        }
        let whom = self.seen_by_keeper(self.keeper_place(keeper, post));
        self.keeper_tells(keeper, post, case, whom, (true, false));
    }

    /// Обратиться к котику. `writes` — можно ли ещё и в чат, `replies` — это ответ на его слова, и перерывы не в счёт
    /// (`_say`).
    fn keeper_tells(
        &mut self,
        keeper: &mut Keeper,
        post: &Post,
        case: Case,
        whom: Option<usize>,
        (writes, replies): (bool, bool),
    ) {
        let lines = post.charter.phrases(case);
        let said = keeper.voice.said;
        let mut number = (said + post.cell.x as usize) % lines.len();
        // Здоровается лично и в чат — берёт фразу с именем, если такая есть.
        let named: Vec<usize> = (0..lines.len()).filter(|&i| is_named(lines[i])).collect();
        if case == Case::Hello && writes && !named.is_empty() {
            number = named[said % named.len()];
        }
        let thing = if case == Case::Idea {
            ""
        } else {
            keeper.thing(post)
        };
        self.show_words(keeper, Line::Own(case, number), whom);
        keeper.voice.thing = thing.into();
        let clock = keeper.clock;
        let voice = &mut keeper.voice;
        let is_time = clock >= voice.quiet
            && match case.pause() {
                None => case == Case::Hello,
                Some(_) => clock >= voice.pauses[case as usize],
            };
        if !writes || whom.is_none() || !(replies || is_time) || !self.keeper_chats() {
            return;
        }
        voice.writes = true;
        voice.wrote += 1;
        voice.quiet = clock + CHAT;
        if let Some(pause) = case.pause() {
            voice.pauses[case as usize] = clock + pause;
        }
    }

    /// Строчка рассказа: она для всех, кто рядом, и в чат не идёт. Счёта обычных фраз она не сбивает.
    pub(super) fn keeper_recalls(&self, keeper: &mut Keeper, post: &Post, saying: Saying) {
        let Saying { part, nick, thing } = saying;
        let voice = &mut keeper.voice;
        (voice.line, voice.to) = (Line::Recalls(part), None);
        (voice.nick, voice.thing) = (nick, thing);
        let letters = voice.words(post.charter).chars().count() as f64;
        voice.lasts = (2.0 + 0.06 * letters).clamp(2.8, 8.0);
        voice.left = voice.lasts;
    }

    fn show_words(&self, keeper: &mut Keeper, line: Line, whom: Option<usize>) {
        let voice = &mut keeper.voice;
        voice.line = line;
        voice.lasts = LASTS;
        voice.said = (voice.said + 1) % ROUND;
        voice.to = whom.map(|who| self.uid_of(who));
        voice.nick = whom.map_or_else(String::new, |who| self.nick_of(who).into());
        voice.left = LASTS;
    }

    /// Есть ли здесь чат. В одиночной игре его строки видит сам игрок.
    fn keeper_chats(&self) -> bool {
        !self.is_open_to_friends() || self.chat_mode() != Mode::Off
    }

    /// Первое «привет» этому котику. `false` — с ним уже здоровались.
    pub(super) fn first_hello(&mut self, keeper: &mut Keeper, post: &Post, who: usize) -> bool {
        let clock = keeper.clock;
        if keeper.voice.knows(self.nick_of(who), clock) {
            return false;
        }
        keeper.voice.remember(self.nick_of(who), clock);
        keeper.voice.hello = HELLO;
        self.keeper_tells(keeper, post, Case::Hello, Some(who), (true, false));
        true
    }

    /// Поздороваться с тем, кого увидел (`_greet`).
    pub(super) fn greet_cats(&mut self, keeper: &mut Keeper, post: &Post) {
        if keeper.voice.left > 0.0 {
            return;
        }
        let clock = keeper.clock;
        let is_near = |world: &Self, who: usize, at: Vec2, reach: f64| {
            let cat = world.cat(who);
            !cat.is_dead() && cat.position.distance_to(at) <= reach
        };
        if clock >= keeper.voice.quiet {
            let here = self.keeper_place(keeper, post);
            let new = (0..self.players()).find(|&who| {
                is_near(self, who, here, SEES) && !keeper.voice.knows(self.nick_of(who), clock)
            });
            if let Some(who) = new {
                self.first_hello(keeper, post, who);
                // Ждёт блоков — скажет и об этом, как только погаснет облачко.
                if keeper.duty == Duty::Waits {
                    keeper.voice.nag = keeper.voice.nag.min(LASTS);
                }
                return;
            }
        }
        if keeper.voice.hello > 0.0 {
            return;
        }
        let beside = (0..self.players()).find(|&who| is_near(self, who, post.middle(), BESIDE));
        if let Some(who) = beside {
            keeper.voice.hello = HELLO;
            self.keeper_tells(keeper, post, Case::Hello, Some(who), (false, false));
        }
    }

    /// Котик, чей ход, сказал готовую фразу. Сосед недалеко — он ответит (`hear`).
    pub fn keeper_hears(&mut self, phrase: usize) {
        let Some(i) = self.keeper_post() else {
            return;
        };
        let (uid, at, is_dead) = (self.uid, self.hero.position, self.hero.is_dead());
        self.with_keeper(i, |world, keeper, post| {
            let is_busy = keeper.voice.answer.is_some() || keeper.clock < keeper.voice.answers_from;
            let away = at.distance_to(world.keeper_place(keeper, post));
            let Some(phrase) = reply(phrase).filter(|_| !is_dead && !is_busy && away <= HEARS)
            else {
                return;
            };
            keeper.voice.answer = Some(Answer {
                uid,
                phrase,
                wait: THINKS,
            });
        });
    }

    /// Ответить, когда подумал (`_tick_reply`).
    pub(super) fn answer_phrase(&mut self, keeper: &mut Keeper, post: &Post) {
        // Рассказывает — сперва договорит.
        let is_free = !keeper.recall.is_on();
        let Some(answer) = keeper.voice.answer.as_mut().filter(|_| is_free) else {
            return;
        };
        answer.wait -= STEP;
        if answer.wait > 0.0 {
            return;
        }
        let Answer { uid, phrase, .. } = *answer;
        let clock = keeper.clock;
        keeper.voice.answer = None;
        keeper.voice.answers_from = clock + REPLIES;
        let who = self.seat_of(uid).filter(|&who| !self.cat(who).is_dead());
        let Some(who) = who else {
            return;
        };
        let nick = String::from(self.nick_of(who));
        if phrase.is_none() && !keeper.voice.knows(&nick, clock) {
            keeper.voice.remember(&nick, clock);
            keeper.voice.hello = HELLO;
            self.keeper_tells(keeper, post, Case::Hello, Some(who), (true, true));
        } else {
            self.show_words(keeper, Line::Ready(phrase.unwrap_or(0)), Some(who));
            if self.keeper_chats() {
                keeper.voice.writes = true;
                keeper.voice.wrote += 1;
            }
        }
        keeper.voice.quiet = keeper.voice.quiet.max(clock + REPLIES);
    }

    // ------------------------------------------------------------------ СЛОВА О НЁМ

    /// Чем он сейчас занят — коротко, для страницы «Мир» (`now_line`).
    pub(in crate::world) fn keeper_business(&self) -> Option<&'static str> {
        let keeper = self.keeper()?;
        Some(match (keeper.duty, keeper.job) {
            (Duty::Goes | Duty::Works, Job::Dig) => "копает в своей шахте",
            (Duty::Goes | Duty::Works, Job::Chop) => "рубит дерево",
            (Duty::Goes | Duty::Works, Job::Sow) => "засевает гелем пустоты своей шахты",
            (Duty::Goes | Duty::Works, Job::Take) => "берёт блоки из ничьего сундука",
            (Duty::Goes | Duty::Works, Job::Fix) => "чинит и строит",
            (Duty::Returns, _) => "несёт находки в сундук",
            (Duty::Waits, _) => "ждёт блоки: нужных в сундуке нет",
            (Duty::Home, _) => "следит за порядком",
        })
    }

    /// Чего он ждёт от игроков: «Резина ×12, Стекло ×4».
    pub fn keeper_asks_words(&self) -> String {
        let asks = self.keeper().map_or(&[][..], |keeper| &keeper.asks);
        self.parcel_words(asks)
    }

    /// Плашка у его таблички: чья она и что даст клавиша E (`logic_hint`).
    pub fn keeper_plate(&self) -> Option<String> {
        let name = &self.charter()?.name;
        let asks = self.keeper_asks_words();
        Some(if asks.is_empty() {
            format!("{name}. E - хроника мира. Блоки — в сундук рядом")
        } else {
            format!("{name} ждёт: {asks} — в сундук рядом")
        })
    }

    /// Таблички помощников: где стоит и чьи ники на ней. Точка — низ таблички слева, на стене постройки
    /// (`plaque_spots`).
    pub fn plaques(&self) -> Vec<(Vec2, &[String])> {
        let Some((keeper, town)) = self.keeper().zip(self.land.town.as_ref()) else {
            return Vec::new();
        };
        let corner = |area: crate::worldgen::Area| {
            let (x, y) = (area.x, area.y + area.h - 1);
            center((x, y)).offset(-6.0, -10.0)
        };
        let own = keeper.works.iter().filter(|own| !own.is_busy);
        let own = own.map(|own| (own.area, &own.helpers[..]));
        let builds = town.builds.list.iter().zip(&town.stood);
        let builds = builds.filter_map(|(build, stood)| {
            let mut plaques = keeper.plaques.iter();
            let (_, helpers) = plaques.find(|(name, _)| *name == build.name)?;
            Some(((*stood)?, &helpers[..]))
        });
        let all = own.chain(builds).filter(|(_, helpers)| !helpers.is_empty());
        all.map(|(area, helpers)| (corner(area), helpers)).collect()
    }
}
