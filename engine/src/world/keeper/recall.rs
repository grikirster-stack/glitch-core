//! Сосед вспоминает, как отозвался (docs/adr/0039-answer-me.md, сорок девятый проход). Его мир когда-то тоже стучал, а он
//! постучал в ответ и дал миру имя. Гость подошёл к табличке — сосед рассказывает об этом сам, по строчке за раз, и
//! показывает: первую — лапой по земле, а под последнюю мир тихонько поёт своё имя. Ушёл по делам — ради гостя вернётся.
//!
//! Кому уже рассказал, тому не повторяет. Вечером он зовёт постучать там, где светится земля ([`super::super::knock`]), днём —
//! прийти вечером, а когда мир ответил, напоминает: в твоём мире тоже стучат. Старому знакомому он раз в день вспоминает, что
//! [тут было](super::memory), а чьё [слово](crate::world::word) горело над этим миром, того спросит о нём. И передаёт с гостем
//! [привет](crate::world::greet) соседям из других миров.

use super::{
    memory::{memories, Memory, When},
    words::Line,
    Charter, Duty, Keeper, Post,
};
use crate::{
    body::TILE,
    catalog::Tile,
    knock::{Caller, Chime, Hit, CALL},
    math::Vec2,
    state::State,
    world::{knock::AT_HOME, GameWorld, Memo, StoryStep, STEP},
};
use alloc::{string::String, vec::Vec};

/// Ближе стольких точек к табличке котик — гость, а дальше стольких рассказа уже не слышно.
const BESIDE: f64 = 144.0;
const LEAVES: f64 = 320.0;
/// Кто пробегает мимо, того не задерживают: начинает он, когда гость постоял рядом столько секунд.
const LINGERS: f64 = 1.5;
/// А старому знакомому вспоминает, что тут было, когда тот посидит рядом столько секунд.
const SITS: f64 = 4.0;
/// Столько секунд он молчит между строчками.
const PAUSE: f64 = 0.35;

const INVITES: &str = "Постучи там, где светится земля: тебе тоже отзовутся!";
const WAITS: &str = "Приходи сюда вечером: земля засветится, и тебе тоже отзовутся!";
const GLAD: &str = "Слышишь? Мир поёт! Значит, тебе тут рады.";
const HOME: &str = "А в твоём мире тоже стучат по вечерам. Отзовись и ты!";
const WATCHES: &str = "Первые ночи я присмотрю: тени тебя не тронут.";
const SINGS: &str = "Теперь в его песне есть и твоё имя!";
/// Слово гостя [горело](crate::world::word) над этим миром. Кто именно пел, сосед не знает: игрок может быть и девочкой.
const WORD: &str = "«{thing}»! Так это твоё слово? Здесь все слышали!";
/// Гость привёз [привет](crate::world::greet): от кого и из какого мира. Каждый раз другими словами.
const THANKS: [&str; 3] = [
    "Привет от соседа? Да это же {nick} из мира «{thing}»! Спасибо!",
    "«{thing}»! Там живёт {nick}. Он передал мне привет? Вот здорово!",
    "{nick} машет мне из мира «{thing}»? И я ему машу!",
];
/// Гость [прилетел из дома](GameWorld::visits_worlds) не с пустыми лапами.
const TREAT: &str = "Гостинец из дома? Спасибо! Полетишь назад — и я кое-что положу в кабину!";
const CARRY: &str = "Полетишь к другим соседям — передай им от меня привет!";
const ROUND: &str = "Твой привет облетел все наши миры! Слышишь? Они поют вместе!";
/// Что сосед построил, [пока в мире никого не было](super::alone).
const SHOWS_LEFT: &str = "Пока никого не было, я построил «{thing}». Это слева, загляни!";
const SHOWS_RIGHT: &str = "Пока никого не было, я построил «{thing}». Это справа, загляни!";

/// Что он сейчас вспоминает.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub enum Part {
    /// Строчка рассказа с этим номером.
    Tale(usize),
    /// Зовёт постучать — сейчас или вечером.
    Invites,
    Waits,
    /// Мир ответил гостю.
    Glad,
    Home,
    /// Новенькому: [первые ночи](super::super::guests) его не замечают.
    Watches,
    /// Мир запомнил имя гостя и поёт его.
    Sings,
    /// Слово гостя слышали и здесь.
    Word,
    /// Гость привёз привет от другого соседа. Число — какими словами сказать спасибо.
    Thanks(u8),
    /// Просит передать привет дальше.
    Carry,
    /// Привет обошёл все миры.
    Round,
    /// Гость привёз гостинец из дома.
    Treat,
    /// Показывает, что построил без гостей: это слева от таблички или справа.
    ShowsLeft,
    ShowsRight,
    /// Что тут было и как давно.
    Memory(Memory, When),
}

impl Part {
    pub const AFTER: [Self; 15] = [
        Self::Invites,
        Self::Waits,
        Self::Glad,
        Self::Home,
        Self::Watches,
        Self::Sings,
        Self::Word,
        Self::Thanks(0),
        Self::Thanks(1),
        Self::Thanks(2),
        Self::Carry,
        Self::Round,
        Self::Treat,
        Self::ShowsLeft,
        Self::ShowsRight,
    ];

    pub fn words(self, charter: &Charter) -> &str {
        match self {
            Self::Tale(number) => charter.tale().get(number).copied().unwrap_or_default(),
            Self::Invites => INVITES,
            Self::Waits => WAITS,
            Self::Glad => GLAD,
            Self::Home => HOME,
            Self::Watches => WATCHES,
            Self::Sings => SINGS,
            Self::Word => WORD,
            Self::Thanks(number) => THANKS[usize::from(number) % THANKS.len()],
            Self::Carry => CARRY,
            Self::Round => ROUND,
            Self::Treat => TREAT,
            Self::ShowsLeft => SHOWS_LEFT,
            Self::ShowsRight => SHOWS_RIGHT,
            Self::Memory(memory, _) => memory.words(),
        }
    }

    /// Номер строчки: свои слова идут после рассказа.
    pub(super) fn number(self) -> usize {
        match self {
            Self::Tale(number) => number,
            other => {
                10 + Self::AFTER
                    .iter()
                    .position(|&part| part == other)
                    .unwrap_or(0)
            }
        }
    }
}

/// Строчка и кого с чем в ней назвать.
#[derive(Clone, Debug, PartialEq, State)]
pub(super) struct Saying {
    pub part: Part,
    pub nick: String,
    pub thing: String,
}

impl Saying {
    pub(super) fn of(part: Part) -> Self {
        Self {
            part,
            nick: String::new(),
            thing: String::new(),
        }
    }
}

/// Рассказ, пока он идёт.
#[derive(Clone, Debug, Default, PartialEq, State)]
pub(super) struct Recall {
    /// Что ещё осталось сказать.
    script: Vec<Saying>,
    /// Сколько ещё молчать перед следующей строчкой.
    pause: f64,
    /// Сколько секунд он нужен гостю у таблички и сколько рядом сидит старый знакомый.
    near: f64,
    sits: f64,
}

impl Recall {
    pub(super) fn is_on(&self) -> bool {
        !self.script.is_empty()
    }
}

impl Keeper {
    /// Рассказывает ли он что-нибудь сейчас.
    pub(super) fn is_telling(&self) -> bool {
        self.voice.left > 0.0 && self.voice.recalls()
    }

    /// Гость у таблички, а сосед ушёл: он бросает дело на полпути и идёт домой. Что было в сумке, ляжет в сундук.
    pub(super) fn hurry_home(&mut self) {
        self.duty = Duty::Returns;
        self.timer = self.span * self.progress.clamp(0.0, 1.0);
        self.cargo = Tile::AIR;
    }
}

impl GameWorld {
    /// Кто сейчас не дальше `reach` точек от таблички: на улице и при силах.
    fn guests_of(&self, post: &Post, reach: f64) -> Vec<usize> {
        let is_here = |&who: &usize| {
            let cat = self.cat(who);
            !cat.is_dead() && !cat.indoors && cat.position.distance_to(post.middle()) <= reach
        };
        (0..self.players()).filter(is_here).collect()
    }

    /// Нужен ли сосед у таблички: новый гость ждёт рассказа, вечером собирается постучать, а старый знакомый присел рядом. Возле
    /// гостя тень или перед ним окно с подарком рассвета — не до того.
    pub(super) fn mind_guests(&mut self, keeper: &mut Keeper, post: &Post) -> bool {
        let guests = if self.sings_name() {
            self.guests_of(post, BESIDE)
        } else {
            Vec::new()
        };
        let is_calm =
            |who: usize| !self.is_foe_by(self.cat(who).position) && !self.is_picking_gift(who);
        let is_lit = !guests.is_empty() && self.name_spot_by(post.cell).is_some();
        let has_show = !keeper.alone.built.is_empty();
        let waits = guests.iter().any(|&who| {
            let uid = self.uid_of(who);
            let is_new = !self.knows_tale(uid) || is_lit && !self.heard_name(uid);
            (is_new || has_show || self.brings_any(who)) && is_calm(who)
        });
        let today = self.clock.day;
        let has_news = |who| {
            let greets = self.is_round_done(who, false) || self.can_carry(who);
            greets
                || self.word_to_praise(who).is_some()
                || self.hears_memories(self.uid_of(who), today)
        };
        let is_friend = |who| has_news(who) && is_calm(who);
        let has_friend = guests.into_iter().any(is_friend) && !waits && !keeper.recall.is_on();
        let recall = &mut keeper.recall;
        recall.near = if waits { recall.near + STEP } else { 0.0 };
        recall.sits = if has_friend { recall.sits + STEP } else { 0.0 };
        if recall.sits >= SITS {
            recall.sits = 0.0;
            // О слове гостя — раньше, чем о том, что тут было: горело оно только что. А привет ждать не любит.
            let part = self.greets_for(post).or_else(|| self.word_of_guest(post));
            keeper.recall.script = match part {
                Some(saying) => Vec::from([saying]),
                None => self.memories_for(keeper, post),
            };
        }
        keeper.recall.near >= LINGERS || keeper.recall.is_on()
    }

    /// Привет знакомого гостя обошёл все миры, а песни о нём ещё не было. Или гостю самому пора везти привет.
    fn greets_for(&self, post: &Post) -> Option<Saying> {
        let guests = self.guests_of(post, BESIDE);
        let has = |is_his: fn(&Self, usize) -> bool| guests.iter().any(|&who| is_his(self, who));
        if has(|world, who| world.is_round_done(who, false)) {
            Some(Saying::of(Part::Round))
        } else if has(Self::can_carry) {
            Some(Saying::of(Part::Carry))
        } else {
            None
        }
    }

    /// Не с пустыми ли лапами этот гость: у него привет от другого соседа или гостинец из дома.
    fn brings_any(&self, who: usize) -> bool {
        self.greeting_of(who).is_some() || self.has_treat(who)
    }

    /// Что сосед построил без гостей и ещё никому не показал.
    fn show_for(&self, keeper: &Keeper, post: &Post) -> Option<Saying> {
        let name = Some(&keeper.alone.built).filter(|name| !name.is_empty())?;
        let is_left = self.is_left_of(keeper, post, name)?;
        let part = if is_left {
            Part::ShowsLeft
        } else {
            Part::ShowsRight
        };
        Some(Saying {
            thing: name.clone(),
            ..Saying::of(part)
        })
    }

    /// Стоит ли постройка с этим названием левее таблички. `None` — её тут нет.
    fn is_left_of(&self, keeper: &Keeper, post: &Post, name: &str) -> Option<bool> {
        let area = self.area_of(keeper, name)?;
        Some(area.x + area.w / 2 < post.cell.x)
    }

    /// Гость привёз привет: сосед узнаёт, от кого он.
    fn thanks_to(&self, who: usize) -> Option<Saying> {
        let from = self.greeting_of(who)?;
        let turn = self.clock.day.unsigned_abs() as usize + who;
        Some(Saying {
            part: Part::Thanks((turn % THANKS.len()) as u8),
            nick: from.trade.keeper.clone(),
            thing: from.name.clone(),
        })
    }

    /// Над миром горело слово того, кто сидит рядом, и сосед его узнал.
    fn word_of_guest(&mut self, post: &Post) -> Option<Saying> {
        let guests = self.guests_of(post, BESIDE).into_iter();
        let word = { guests }.find_map(|who| self.praise_word(who))?;
        Some(Saying {
            thing: word.title(),
            ..Saying::of(Part::Word)
        })
    }

    /// Что сосед вспомнит старому знакомому и всем, кто рядом: до завтра им этих историй не повторяют.
    fn memories_for(&mut self, keeper: &Keeper, post: &Post) -> Vec<Saying> {
        let beside = |name: &str| {
            let is_left = self.is_left_of(keeper, post, name)?;
            Some(if is_left {
                Memory::BuiltLeft
            } else {
                Memory::BuiltRight
            })
        };
        let today = self.clock.day;
        let listeners = self.guests_of(post, LEAVES);
        let nicks = listeners.iter().map(|&who| self.nick_of(who));
        let nicks: Vec<&str> = nicks.collect();
        let praised = listeners
            .iter()
            .filter(|&&who| self.is_word_praised_today(who));
        let praised: Vec<&str> = praised.map(|&who| self.nick_of(who)).collect();
        let told = memories(self.chronicle.past(), today, &nicks, &praised, beside);
        for who in listeners {
            self.hear_memories(self.uid_of(who), today);
        }
        told
    }

    /// Шаг рассказа, `waits` — у таблички ждут. `true` — сосед занят гостем: не строит и не здоровается.
    pub(super) fn recall(&mut self, keeper: &mut Keeper, post: &Post, waits: bool) -> bool {
        let speaks = keeper.voice.left > 0.0;
        let tells = keeper.is_telling();
        if tells {
            self.face_listener(keeper, post);
        }
        if !keeper.recall.is_on() {
            if speaks || !waits {
                return tells;
            }
            let guests = self.guests_of(post, BESIDE);
            let is_new = |who: &usize| !self.knows_tale(self.uid_of(*who));
            let new = guests.iter().copied().find(is_new);
            let courier = guests.iter().copied().find(|&who| self.brings_any(who));
            let show = self.show_for(keeper, post);
            if show.is_none() {
                // Того, что он хотел показать, уже нет.
                keeper.alone.built.clear();
            }
            // Новенькому тут всё новое: сперва — рассказ.
            let show = show.filter(|_| new.is_none());
            let viewer = guests.first().copied().filter(|_| show.is_some());
            let Some(who) = new.or(courier).or(viewer) else {
                return false;
            };
            // Сперва «привет», а потом рассказ.
            if self.first_hello(keeper, post, who) {
                return true;
            }
            keeper.recall.script = self.script_for(post, new.is_some(), courier, show);
        }
        if speaks {
            return true;
        }
        if self.guests_of(post, LEAVES).is_empty() {
            keeper.recall = Recall::default();
            return false;
        }
        keeper.recall.pause -= STEP;
        if keeper.recall.pause <= 0.0 {
            keeper.recall.pause = PAUSE;
            let mut saying = keeper.recall.script.remove(0);
            // Пока он рассказывал, стемнело: вечера ждать уже не надо.
            if saying.part == Part::Waits && self.name_spot_by(post.cell).is_some() {
                saying.part = Part::Invites;
            }
            if matches!(saying.part, Part::ShowsLeft | Part::ShowsRight) {
                keeper.show_built();
            }
            self.keeper_recalls(keeper, post, saying);
            self.show_part(keeper, post);
        }
        true
    }

    /// Кто привёз привет, того встречают им, и новенького тоже: рассказ о стуке — следом. Дальше привет летит уже от двоих, а
    /// обошёл он все миры — это в конце. Гостинец из дома — раньше всего, а после подарков — что сосед построил один.
    fn script_for(
        &self,
        post: &Post,
        is_new: bool,
        courier: Option<usize>,
        show: Option<Saying>,
    ) -> Vec<Saying> {
        let treat = courier.filter(|&who| self.has_treat(who));
        let treat = treat.map(|_| Saying::of(Part::Treat));
        let courier = courier.filter(|&who| self.greeting_of(who).is_some());
        let thanks = courier.and_then(|who| self.thanks_to(who));
        let tale = if is_new {
            self.tale_for_guests(post)
        } else {
            Vec::new()
        };
        let last = courier.and_then(|who| {
            if self.is_round_done(who, true) {
                Some(Part::Round)
            } else {
                (!is_new && self.has_far_stops(who)).then_some(Part::Carry)
            }
        });
        let last = last.map(Saying::of);
        let gifts = treat.into_iter().chain(thanks);
        gifts.chain(show).chain(tale).chain(last).collect()
    }

    /// Пока он рассказывает, он смотрит на ближнего гостя, а вспомнил о постройке — в её сторону.
    fn face_listener(&self, keeper: &mut Keeper, post: &Post) {
        let here = self.keeper_place(keeper, post);
        let right = match keeper.voice.line {
            Line::Recalls(Part::Memory(Memory::BuiltLeft, _) | Part::ShowsLeft) => -TILE,
            Line::Recalls(Part::Memory(Memory::BuiltRight, _) | Part::ShowsRight) => TILE,
            _ => self.seen_by_keeper(here).map_or(0.0, |who| {
                let cat = self.cat(who);
                cat.position.x() - here.x()
            }),
        };
        if right.abs() > 0.25 * TILE {
            keeper.facing = if right > 0.0 { 1 } else { -1 };
        }
    }

    /// Весь рассказ, а в конце — что делать дальше. Кому мир уже отвечал, того стучать не зовут. Новенького сосед ещё и
    /// успокоит: стемнело — раньше всего остального, а днём — когда позовёт прийти вечером. Рядом кто-то, кого тени замечают, —
    /// об этом ни слова.
    fn tale_for_guests(&self, post: &Post) -> Vec<Saying> {
        let guests = self.guests_of(post, LEAVES);
        let is_answered = guests.iter().all(|&who| self.heard_name(self.uid_of(who)));
        let are_new = guests.iter().all(|&who| !self.is_local(who));
        let is_dark = self.clock.is_dusk() || self.clock.is_night();
        let calms = |is_time: bool| (are_new && is_time).then_some(Part::Watches);
        let last = if is_answered {
            Part::Home
        } else if self.name_spot_by(post.cell).is_some() {
            Part::Invites
        } else {
            Part::Waits
        };
        let lines = (0..post.charter.tale().len()).map(Part::Tale);
        let parts = calms(is_dark).into_iter().chain(lines);
        let parts = parts.chain([last]).chain(calms(!is_dark));
        parts.map(Saying::of).collect()
    }

    /// Строчку он и показывает: стук — лапой, имя — поёт земля под ним. Дошёл до имени — гости рассказ знают. А вспомнил о доме
    /// гостя — лента подскажет, где тот дом.
    fn show_part(&mut self, keeper: &Keeper, post: &Post) {
        let Line::Recalls(part) = keeper.voice.line else {
            return;
        };
        let guests = self.guests_of(post, LEAVES).into_iter();
        let last = post.charter.tale().len() - 1;
        let score: Vec<Hit> = match part {
            Part::Tale(number) if number == last => {
                for who in guests {
                    let uid = self.uid_of(who);
                    if self.learn_tale(uid) {
                        self.as_cat(who, |world| world.jot(Memo::Story(StoryStep::KeeperTale)));
                    }
                }
                let notes = self.name_song().into_iter();
                notes
                    .map(|hit| Hit {
                        rings: false,
                        ..hit
                    })
                    .collect()
            }
            Part::Tale(0) => {
                let pats = CALL.map(|hit| Hit {
                    knocks: false,
                    ..hit
                });
                pats.to_vec()
            }
            Part::Home => {
                return guests.for_each(|who| self.tell_one(self.uid_of(who), AT_HOME));
            }
            Part::Thanks(_) => {
                return guests.for_each(|who| self.give_greeting(who, &keeper.voice.thing));
            }
            Part::Treat => return guests.for_each(|who| self.give_treat(who)),
            Part::Carry => return guests.for_each(|who| self.take_greeting(who)),
            Part::Round => return self.start_parade(post.middle()),
            _ => return,
        };
        if !self.knock.is_ringing() {
            let paws: Vec2 = post.middle() + keeper.stance().at;
            let mut chime = Chime::of(score, true);
            chime.caller = Caller::Paw(paws);
            self.start_chime(chime);
        }
    }

    /// Мир спел гостю своё имя и запомнил его: сосед рад и напоминает о доме. `false` — соседа у таблички нет.
    pub(in crate::world) fn keeper_rejoices(&mut self) -> bool {
        let cheer = |world: &mut Self, keeper: &mut Keeper, post: &Post| {
            let is_home = matches!(keeper.duty, Duty::Home | Duty::Waits);
            if is_home {
                keeper.voice.left = 0.0;
                // Мир гостя уже знает — можно и попросить о деле.
                let mut guests = world.guests_of(post, LEAVES).into_iter();
                let carries = guests.any(|who| world.can_carry(who));
                let script = [Part::Glad, Part::Sings, Part::Home].into_iter();
                let script = script.chain(carries.then_some(Part::Carry));
                keeper.recall.script = script.map(Saying::of).collect();
                keeper.recall.pause = PAUSE;
            }
            is_home
        };
        let post = self.keeper_post();
        post.and_then(|i| self.with_keeper(i, cheer))
            .unwrap_or(false)
    }
}
