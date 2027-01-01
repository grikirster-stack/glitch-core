//! Друзья на связи (docs/adr/0039-answer-me.md, глава 6). На мачте у радистов висит рупор, и по утрам в него звонит
//! кто-то из друзей со звёзд: его звезда мигает, его колокольчик на Большом дереве поёт, а рупор говорит. Ответил —
//! друг прыгает на падающую звезду и до сумерек гостит во дворе: [`super::guest`].
//!
//! Вечером стучит новая звезда, поэтому старые друзья звонят на рассвете. Не дозвонился — не обиделся: попробует
//! завтра. Звонят они по очереди, кто за кем подружился. Что в рупоре говорят — в [`crate::aerial::call`] и
//! [`crate::afar::guest`].

use super::{
    super::{GameWorld, Memo, Speech, StoryStep, STEP},
    guest::Guest,
    Afar,
};
use crate::{
    aerial::{self, Act, Line, Site, Voice},
    afar::{Name, Temper},
    godot::Variant,
    knock::{Chime, Hit},
    math::move_toward,
    sound::Sound,
    state::State,
};
use alloc::{
    format,
    string::{String, ToString},
};

/// Раз в столько дней звонит кто-то из друзей. Не услышали — звонит и назавтра, но столько утр подряд, не больше.
const EVERY: i64 = 3;
const TRIES: i64 = 3;
/// Звонят, пока до ночи больше стольких секунд: гость успеет погостить.
const MORNING: f64 = 140.0;
/// Гудок — раз в столько секунд.
const RING: f64 = 7.5;
/// Столько секунд слышно ответное «мяу», прежде чем в рупоре заговорят.
const MEOW: f64 = 1.1;
/// Реплику, которую только что начали, E не проглатывает.
const SKIP: f64 = 0.4;
/// За столько секунд рупор выезжает.
const SLIDE: f64 = 0.3;

/// Рупор одной игры. Летит с котиком вместе со звёздами.
#[derive(Clone, Debug, Default, State)]
pub struct Horn {
    /// С какого дня могут звонить снова и сколько утр подряд звонили зря.
    next: i64,
    missed: i64,
    /// Кому ответили последнему и в какой день: до сумерек он в гостях.
    pub(super) last: Option<Name>,
    pub(super) day: i64,
    /// Сколько раз уже отвечали.
    pub(super) visits: i64,
    /// О чём во дворе уже говорил этот гость и о чём — прошлый.
    pub(super) told: [u32; 2],
    /// Кого позвали по имени: хор у озера спел его на все миры, и он позвонит без очереди.
    invited: Option<Name>,
    call: Option<Call>,
    /// Насколько рупор выехал: от нуля до единицы.
    out: f64,
    /// Другу ответили, и он вот-вот прилетит.
    pub(super) is_expected: bool,
    pub guest: Option<Guest>,
}

/// Звонок, который сейчас идёт.
#[derive(Clone, Copy, Debug, State)]
struct Call {
    name: Name,
    temper: Temper,
    /// Который это гудок, от единицы: на нечётных он называет себя, на чётных болтает.
    rings: u32,
    /// Какая реплика звучит: ноль — котик мяукнул в ответ, дальше разговор. `None` — ещё гудит.
    line: Option<usize>,
    /// Который это гость, от нуля.
    visit: usize,
    /// Сколько секунд идёт гудок или реплика.
    age: f64,
}

impl Call {
    fn script(&self) -> &'static [Line] {
        aerial::call(self.visit)
    }

    /// Кто говорит, что при этом видно и какими словами. «Мяу» котика — без слов.
    fn words(&self) -> (Voice, Act, String) {
        let horn = |words: String| (Voice::Horn, Act::Talks, words);
        match self.line {
            None if self.rings % 2 == 1 => horn(format!("Алло! Это {}!", self.name.title())),
            None => horn(self.temper.hail().into()),
            Some(0) => (Voice::Horn, Act::Calls, String::new()),
            Some(line) => {
                let line = &self.script()[line - 1];
                (line.who, line.act, line.words.into())
            }
        }
    }

    /// Сколько секунд видны слова.
    fn lasts(&self) -> f64 {
        match self.line {
            Some(0) => MEOW,
            _ => aerial::lasts(&self.words().2),
        }
    }
}

impl Horn {
    /// Из раздела звёзд. Звонок в файл не ложится, а гость прилетит снова.
    pub(super) fn read(file: &Variant) -> Self {
        let Some(file) = file.get("horn") else {
            return Self::default();
        };
        let number = |key| file.int(key, 0).max(0);
        Self {
            next: number("next"),
            missed: number("missed"),
            last: Name::numbered(file.int("last", -1)),
            day: number("day"),
            visits: number("visits"),
            told: ["told", "told_before"].map(|key| number(key) as u32),
            invited: Name::numbered(file.int("invited", -1)),
            ..Self::default()
        }
    }

    pub(super) fn save(&self, file: &mut Variant) {
        if self.next == 0 && self.invited.is_none() {
            return;
        }
        let mut horn = Variant::Nil;
        horn.set("next", self.next);
        horn.set("missed", self.missed);
        horn.set("last", self.last.map_or(-1, Name::number));
        horn.set("day", self.day);
        horn.set("visits", self.visits);
        let [told, before] = self.told.map(i64::from);
        horn.set("told", told);
        horn.set("told_before", before);
        if let Some(name) = self.invited {
            horn.set("invited", name.number());
        }
        file.set("horn", horn);
    }

    /// Раньше этого дня не позвонят.
    pub(super) fn rest_until(&mut self, day: i64) {
        self.next = self.next.max(day);
    }

    /// Сегодня друзья были здесь все: соскучатся они не сразу.
    pub(in crate::world) fn rest_after(&mut self, day: i64) {
        self.rest_until(day + EVERY);
    }

    /// Ни звонка, ни гостя: мир сменился или антенну накрыли балаганчиком.
    pub(in crate::world) fn hush(&mut self) {
        (self.call, self.guest) = (None, None);
        (self.out, self.is_expected) = (0.0, false);
    }

    /// Антенна переехала: гудок начнётся заново, а тот, кому уже ответили, и так найдёт дорогу.
    pub(in crate::world) fn hang_up(&mut self) {
        let is_answered = self.call.take().is_some_and(|call| call.line.is_some());
        self.is_expected |= is_answered;
        self.out = 0.0;
    }

    /// Гудит и ждёт ответа.
    fn rings(&self) -> bool {
        self.call.as_ref().is_some_and(|call| call.line.is_none())
    }

    /// Идёт ли звонок: гудок или разговор.
    pub fn is_on(&self) -> bool {
        self.call.is_some()
    }

    /// Друг говорит в рупор, вот-вот слетит или уже гостит.
    pub(in crate::world) fn is_busy(&self) -> bool {
        self.is_on() || self.is_expected || self.guest.is_some()
    }

    /// Насколько рупор выехал.
    pub fn out(&self) -> f64 {
        self.out
    }

    /// Кто сейчас говорит, что при этом видно и какими словами. Без слов — это котик мяукнул в ответ.
    pub fn speech(&self) -> Option<(Voice, Act, Speech)> {
        let call = self.call.as_ref()?;
        let left = call.lasts() - call.age;
        let (who, act, text) = call.words();
        let age = call.age;
        (left > 0.0).then_some((who, act, Speech { text, age, left }))
    }
}

impl Afar {
    /// Друга позвали по имени — он позвонит с этого утра, раньше всех. `false` — его колокольчика на дереве ещё нет.
    pub(in crate::world) fn invite(&mut self, name: Name, day: i64) -> bool {
        let is_known = self.knows(name);
        if is_known {
            self.horn.invited = Some(name);
            (self.horn.next, self.horn.missed) = (self.horn.next.min(day), 0);
        }
        is_known
    }

    /// Чья очередь звонить: того, кого позвали по имени, а потом — того, с кем подружились сразу после прошлого гостя.
    fn next_caller(&self) -> Option<Name> {
        let invited = self.horn.invited.filter(|&name| self.knows(name));
        if invited.is_some() {
            return invited;
        }
        let last = |last| self.friends.iter().rposition(|&friend| friend == last);
        let next = self.horn.last.and_then(last).map_or(0, |last| last + 1);
        self.friends
            .get(next)
            .or_else(|| self.friends.first())
            .copied()
    }
}

impl GameWorld {
    /// Висит ли на мачте рупор: с первым колокольчиком на Большом дереве.
    pub fn has_horn(&self) -> bool {
        self.afar.count() > 0 && self.aerial.site.is_some() && self.hears_stars()
    }

    /// Рупор гудит и ждёт ответа. Ответить можно и у колокольчика двора: звёздам отвечали там.
    pub fn horn_calls(&self) -> bool {
        self.afar.horn.rings()
    }

    /// Звонят в самый первый раз: где рупор, игрок ещё не знает.
    pub(in crate::world) fn is_first_call(&self) -> bool {
        let horn = &self.afar.horn;
        horn.rings() && horn.visits == 0 && horn.missed == 0
    }

    /// Шаг рупора. `true` — идёт звонок: сценки радистов подождут.
    pub(in crate::world) fn tend_horn(&mut self, site: Site) -> bool {
        let horn = &mut self.afar.horn;
        let goal = if horn.is_on() { 1.0 } else { 0.0 };
        horn.out = move_toward(horn.out, goal, STEP / SLIDE);
        let Some(call) = &mut horn.call else {
            if self.is_call_time() {
                self.start_call(site);
            }
            return false;
        };
        call.age += STEP;
        let call = *call;
        match call.line {
            None if !self.is_morning() => self.miss_call(),
            None if call.age >= RING => self.ring_again(site),
            Some(_) if call.age >= call.lasts() => self.next_word(site),
            _ => {}
        }
        true
    }

    fn is_morning(&self) -> bool {
        self.clock.until_night() > MORNING
    }

    /// Пора ли звонить: срок вышел, утро, никто не поёт и не говорит, а услышать есть кому. Привёз котик новый
    /// колокольчик — сперва повесит его.
    fn is_call_time(&self) -> bool {
        let horn = &self.afar.horn;
        let is_free = horn.guest.is_none() && !horn.is_expected && !self.star_bell_waits();
        let is_due = self.clock.day >= horn.next && is_free;
        let is_quiet =
            || !self.knock.is_ringing() && !self.is_choral() && !self.aerial.talks();
        let is_heard = || {
            let mut cats = self.cats();
            !self.is_abandoned() && cats.any(|hero| !self.is_far_below(hero))
        };
        is_due && self.is_morning() && self.has_horn() && is_quiet() && is_heard()
    }

    fn start_call(&mut self, site: Site) {
        let Some(name) = self.afar.next_caller() else {
            return;
        };
        let temper = self.temper_of(name);
        let horn = &mut self.afar.horn;
        horn.call = Some(Call {
            name,
            temper,
            rings: 1,
            line: None,
            visit: horn.visits as usize,
            age: 0.0,
        });
        if horn.missed < TRIES {
            self.recite_all(&format!(
                "Гудит рупор у Большого дерева: звонит «{}», твой друг со звезды!",
                name.title()
            ));
            self.jot_all(Memo::Story(StoryStep::HornCall));
        }
        self.sound_call(site, name, temper, false);
    }

    fn ring_again(&mut self, site: Site) {
        if let Some(call) = &mut self.afar.horn.call {
            (call.rings, call.age) = (call.rings + 1, 0.0);
            let Call { name, temper, .. } = *call;
            self.sound_call(site, name, temper, true);
        }
    }

    /// Гудок: хрипит рупор, мигает его звезда и поёт его колокольчик, если он ещё на ветке, а не в венке.
    fn sound_call(&mut self, site: Site, name: Name, temper: Temper, is_soft: bool) {
        self.voice_from(site, Voice::Horn);
        if self.knock.is_ringing() {
            return;
        }
        let round = self.afar.round();
        let bell = round.iter().position(|&friend| friend == name);
        let score = temper.score(Some(name.notes()), 0.0).map(|hit| Hit {
            shines: true,
            rings: bell.is_some(),
            bell: bell.map_or(0, |i| i as u8 + 1),
            ..hit
        });
        self.start_chime(Chime::of(score.to_vec(), is_soft));
    }

    /// Утро кончилось, а никто не ответил. Он не обиделся: позвонит завтра, а потом — в свой черёд.
    fn miss_call(&mut self) {
        let today = self.clock.day;
        let horn = &mut self.afar.horn;
        horn.call = None;
        horn.missed += 1;
        horn.next = today + if horn.missed < TRIES { 1 } else { EVERY };
        horn.invited = horn.invited.filter(|_| horn.missed < TRIES);
    }

    /// Котик мяукает в ответ. Дальше разговор идёт сам, а кончится он — друг прилетит.
    pub(in crate::world) fn answer_horn(&mut self) {
        let today = self.clock.day;
        let horn = &mut self.afar.horn;
        let Some(call) = horn.call.as_mut().filter(|call| call.line.is_none()) else {
            return;
        };
        (call.line, call.age) = (Some(0), 0.0);
        let name = call.name;
        (horn.day, horn.last) = (today, Some(name));
        (horn.next, horn.missed, horn.invited) = (today + EVERY, 0, None);
        horn.visits += 1;
        horn.told = [0, horn.told[0]];
        let nick = self.sower.nick.clone();
        self.note_thing(["guest", &nick, &name.number().to_string()], 1);
        self.jot(Memo::Story(StoryStep::HornAnswer));
        self.hear(Sound::CatMeow, -7.0, 0.95..=1.1);
    }

    /// E у радистов, пока идёт звонок: ответить, а потом — дальше по разговору.
    pub(in crate::world) fn ask_horn(&mut self, site: Site) {
        match &self.afar.horn.call {
            Some(call) if call.line.is_none() => self.answer_horn(),
            Some(call) if call.age >= SKIP => self.next_word(site),
            _ => {}
        }
    }

    fn next_word(&mut self, site: Site) {
        let horn = &mut self.afar.horn;
        let Some(call) = &mut horn.call else {
            return;
        };
        let line = call.line.map_or(0, |line| line + 1);
        if line > call.script().len() {
            (horn.call, horn.is_expected) = (None, true);
            return;
        }
        (call.line, call.age) = (Some(line), 0.0);
        let who = call.words().0;
        self.voice_from(site, who);
    }
}
