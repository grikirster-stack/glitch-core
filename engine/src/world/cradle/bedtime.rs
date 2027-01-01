//! Сказка на ночь (docs/adr/0039-answer-me.md, глава 5). Вечером в новом мире у котёнка можно попросить сказку, и над поляной
//! собираются огоньки друзей со звёзд. Каждый говорит свою строчку, а красная нитка рисует ту же картинку, что дома на небе.
//! Хоровод полон — в седьмой строчке ответ, и котёнок засыпает. Не полон — «дальше знает следующая звезда», а засыпает он, когда
//! его оставят в покое.
//!
//! Листают сказку клавишей E у котёнка. Ушли с поляны все — она ждёт. Слова котёнка — в [`crate::cradle::bedtime`].

use super::*;
use crate::{
    afar::{
        tales::{tale, Tale},
        Name,
    },
    canvas::Canvas,
    cradle::{
        bedtime::{self as art, GOES_ON, LISTENS, SLEEPS, WAKES},
        wisp::{self, Look},
    },
    echo::tone,
    world::Speech,
};

/// Столько секунд огонёк слетает на своё место, прежде чем заговорить, и с такой высоты, пиксели.
const ARRIVES: f64 = 0.8;
const HIGH: f64 = 70.0;
/// Сказка кончилась — столько секунд смотрят на картинку и слушают колокольчики семерых.
const SHOWN: f64 = 5.0;
/// Столько секунд огоньки гаснут.
const FADES: f64 = 1.2;
/// Сказку слышно тем, кто к котёнку не дальше, пиксели.
const NEAR: f64 = 260.0;
/// Рот у огонька открыт, пока его облачко новое.
const SPEAKS: f64 = 1.6;
/// Сказка была, а сейчас с котёнком не говорят: через столько секунд он уснёт и сам.
const DOZES: f64 = 7.0;

/// Сказки нового мира.
#[derive(Clone, Debug, Default, PartialEq, State)]
pub(super) struct Bedtime {
    /// Та, которую рассказывают сейчас.
    tale: Option<Telling>,
    /// Сколько сказок тут уже рассказали, сколько друзей котик знал в прошлый раз — появился новый, и его сказка первая, — и
    /// чья очередь потом.
    told: u32,
    heard: usize,
    next: usize,
    /// После сказки котёнок сперва просто поговорит, а потом попросит ещё.
    is_chatty: bool,
    /// Дослушал до конца и спит до утра, пока его не тронут.
    sleeps: bool,
    /// В этот вечер сказка уже была, и сколько секунд с ним не говорят.
    is_lulled: bool,
    dozes: f64,
}

/// Сказка, пока её рассказывают.
#[derive(Clone, Debug, PartialEq, State)]
struct Telling {
    round: usize,
    /// Кто её рассказывает, по порядку хоровода. Семеро — известна вся.
    friends: Vec<Name>,
    /// Чья строчка звучит и сколько секунд. Строчек больше нет — сколько секунд смотрят на картинку.
    line: usize,
    age: f64,
    /// Часы рисунка.
    time: f64,
    /// Всё сказано: сколько секунд огоньки уже гаснут.
    fades: Option<f64>,
}

impl Telling {
    fn tale(&self) -> &'static Tale {
        tale(self.round)
    }

    fn is_whole(&self) -> bool {
        self.friends.len() == ROUND
    }

    /// Сколько секунд занимает эта строчка вместе с прилётом.
    fn lasts(&self) -> f64 {
        ARRIVES
            + self
                .tale()
                .lines
                .get(self.line)
                .map_or(0.0, |text| lasts(text))
    }

    /// Следующая строчка. `true` — это была последняя.
    fn turn_page(&mut self) -> bool {
        (self.line, self.age) = (self.line + 1, 0.0);
        self.line == self.friends.len()
    }
}

impl Bedtime {
    pub fn read(file: &Variant) -> Self {
        Self {
            told: file.int("tales", 0).try_into().unwrap_or(0),
            heard: file.int("heard", 0).try_into().unwrap_or(0),
            next: file.int("next_tale", 0).try_into().unwrap_or(0),
            sleeps: file.flag("asleep", false),
            is_lulled: file.flag("lulled", false),
            ..Self::default()
        }
    }

    pub fn save(&self, file: &mut Variant) {
        if self.told > 0 {
            file.set("tales", i64::from(self.told));
            file.set("heard", self.heard as i64);
            file.set("next_tale", self.next as i64);
        }
        for (key, is_set) in [("asleep", self.sleeps), ("lulled", self.is_lulled)] {
            if is_set {
                file.set(key, true);
            }
        }
    }

    pub fn is_on(&self) -> bool {
        self.tale.is_some()
    }

    /// Настало утро: сказка обрывается, а котёнок просыпается.
    pub fn wake(&mut self) {
        (self.tale, self.is_chatty, self.sleeps) = (None, false, false);
        (self.is_lulled, self.dozes) = (false, 0.0);
    }

    /// Сказка была, и котёнка оставили в покое. `true` — глаза закрылись сами.
    fn doze(&mut self, is_quiet: bool) {
        let is_sleepy = self.is_lulled && !self.sleeps && is_quiet;
        self.dozes = if is_sleepy { self.dozes + STEP } else { 0.0 };
        if self.dozes >= DOZES {
            (self.sleeps, self.is_chatty, self.dozes) = (true, false, 0.0);
        }
    }
}

impl Cradle {
    /// Можно ли попросить у котёнка сказку: на поляне вечер, свои первые слова он уже сказал и сейчас не рассказывают другую.
    pub fn offers_tale(&self) -> bool {
        let bedtime = &self.bedtime;
        let is_free = !bedtime.is_on() && !bedtime.is_chatty && !bedtime.sleeps;
        self.is_evening() && is_free && self.shown().is_none()
    }

    /// Рассказывают сказку: E листает её.
    pub fn tells_tale(&self) -> bool {
        self.bedtime.is_on()
    }

    /// Ни одной сказки здесь ещё не было.
    pub fn longs_for_tale(&self) -> bool {
        self.offers_tale() && self.bedtime.told == 0
    }

    /// Котёнок дослушал сказку и спит.
    pub fn is_kitten_asleep(&self) -> bool {
        self.bedtime.sleeps
    }

    /// Сказки в этот вечер ещё не было, а двойник, который придёт в его сон, имени ещё не просил.
    pub fn awaits_dream(&self) -> bool {
        self.offers_tale() && !self.bedtime.is_lulled && !self.twin.has_asked()
    }
}

impl GameWorld {
    /// Посреди поляны, на траве: над этой точкой и висит картинка.
    fn glade(&self) -> Vec2 {
        let Cell { x, y } = self.land.camp;
        center((x, y)).offset(0.0, TILE * 0.5)
    }

    /// Какую сказку рассказать: сперва ту, где появился новый друг, а потом все по кругу. Одна строчка на ночь — обидно:
    /// только начатая подождёт, а сперва звучит прошлая, целиком.
    fn choose_round(&self) -> usize {
        let count = self.afar.count();
        let rounds = count.div_ceil(ROUND).max(1);
        let bedtime = self.cradle.as_ref().map(|cradle| &cradle.bedtime);
        match bedtime {
            Some(bedtime) if bedtime.heard >= count => bedtime.next % rounds,
            _ if rounds > 1 && count % ROUND == 1 => rounds - 2,
            _ => rounds - 1,
        }
    }

    /// E у котёнка вечером: попросить сказку или листнуть её. `false` — он просто поговорит.
    pub(super) fn ask_tale(&mut self) -> bool {
        let Some(cradle) = &mut self.cradle else {
            return false;
        };
        if cradle.tells_tale() {
            self.turn_tale();
            return true;
        } else if !cradle.offers_tale() {
            cradle.bedtime.is_chatty = false;
            return false;
        }
        let round = self.choose_round();
        let friends = self.afar.friends_of(round).to_vec();
        if friends.is_empty() {
            return false;
        }
        let (count, title) = (self.afar.count(), tale(round).title);
        let Some(cradle) = &mut self.cradle else {
            return false;
        };
        let bedtime = &mut cradle.bedtime;
        let line = LISTENS[bedtime.told as usize % LISTENS.len()];
        // После самой новой очередь идёт с первой.
        bedtime.next = if (round + 1) * ROUND < count {
            round + 1
        } else {
            0
        };
        (bedtime.told, bedtime.heard) = (bedtime.told + 1, count);
        let is_first = bedtime.told == 1;
        bedtime.tale = Some(Telling {
            round,
            friends,
            line: 0,
            age: 0.0,
            time: 0.0,
            fades: None,
        });
        cradle.say(Host::Kitten, line.into());
        if is_first {
            self.jot_all(Memo::Story(StoryStep::CradleTale));
        }
        self.recite_all(&format!("Сказка на ночь: «{title}»"));
        true
    }

    /// Он дослушал сказку и спал, а его тронули.
    pub(super) fn wake_kitten(&mut self) -> Option<String> {
        let sleeps = &mut self.cradle.as_mut()?.bedtime.sleeps;
        core::mem::take(sleeps).then(|| WAKES.into())
    }

    /// Листнуть: сперва слова котёнка, потом строчку. Смотрят на картинку — торопить некуда.
    fn turn_tale(&mut self) {
        let Some(cradle) = &mut self.cradle else {
            return;
        };
        let Some(telling) = &mut cradle.bedtime.tale else {
            return;
        };
        if telling.fades.is_some() {
            return;
        } else if cradle.speech.is_some() {
            if cradle.age >= SKIP {
                cradle.speech = None;
            }
        } else if telling.line < telling.friends.len()
            && telling.age >= ARRIVES + SKIP
            && telling.turn_page()
        {
            self.close_tale();
        }
    }

    /// Последняя строчка прозвучала. Семеро поют по слогу, а оборвалась сказка — котёнок спрашивает, что дальше.
    fn close_tale(&mut self) {
        let at = self.host_place(Host::Kitten);
        let Some(cradle) = &mut self.cradle else {
            return;
        };
        let Some(telling) = &cradle.bedtime.tale else {
            return;
        };
        if telling.is_whole() {
            let notes = telling.friends.iter().map(|name| name.notes()[0]).collect();
            cradle.chant = Chant::new(notes, Shape::Grove, at, false);
        } else {
            let turn = cradle.bedtime.told as usize;
            cradle.say(Host::Kitten, GOES_ON[turn % GOES_ON.len()].into());
            self.hear_from(at, Sound::CatMeow, -12.0, 1.35..=1.5);
        }
    }

    /// Шаг сказки.
    pub(super) fn tend_bedtime(&mut self) {
        let kitten = self.host_place(Host::Kitten);
        let is_near = |hero: &crate::hero::Hero| hero.position.distance_to(kitten) < NEAR;
        let is_heard = self.cats().any(is_near);
        let glade = self.glade();
        let Some(cradle) = &mut self.cradle else {
            return;
        };
        let is_quiet = cradle.speech.is_none();
        let Some(telling) = &mut cradle.bedtime.tale else {
            return cradle.bedtime.doze(is_quiet);
        };
        telling.time += STEP;
        if let Some(fades) = &mut telling.fades {
            *fades += STEP;
            if *fades >= FADES {
                cradle.bedtime.tale = None;
            }
            return;
        }
        if !is_heard || !is_quiet {
            return;
        }
        let was = telling.age;
        telling.age += STEP;
        if let Some(name) = telling.friends.get(telling.line) {
            // Огонёк долетел и звенит первым слогом своего имени.
            if was < ARRIVES && telling.age >= ARRIVES {
                let at = art::place(telling.tale(), telling.line, glade);
                let voice = 2.0 * pitch(name.notes()[0]);
                self.hear_from(at, Sound::KnockDing, -10.0, voice);
            } else if telling.age >= telling.lasts() && telling.turn_page() {
                self.close_tale();
            }
            return;
        }
        let is_whole = telling.is_whole();
        if is_whole && telling.age < SHOWN {
            return;
        }
        telling.fades = Some(0.0);
        let bedtime = &mut cradle.bedtime;
        (bedtime.is_chatty, bedtime.sleeps, bedtime.is_lulled) = (true, is_whole, true);
        if is_whole {
            let turn = bedtime.told as usize;
            cradle.say(Host::Kitten, SLEEPS[turn % SLEEPS.len()].into());
            self.hear_from(kitten, Sound::CatMeow, -14.0, 1.1..=1.2);
        }
    }

    // ------------------------------------------------------------------ ЧТО ВИДНО

    /// Чья строчка звучит: который огонёк, где он и что говорит.
    pub fn tale_speech(&self) -> Option<(usize, Vec2, Speech)> {
        let cradle = self.cradle.as_ref()?;
        let telling = cradle.bedtime.tale.as_ref()?;
        let is_on = cradle.speech.is_none() && telling.line < telling.friends.len();
        let age = telling.age - ARRIVES;
        if !is_on || age < 0.0 {
            return None;
        }
        let text = telling.tale().lines[telling.line];
        let speech = Speech {
            text: text.into(),
            age,
            left: lasts(text) - age,
        };
        let at = art::place(telling.tale(), telling.line, self.glade());
        Some((telling.line, at, speech))
    }

    /// Где висят слова звёзд: под картинкой, у края травы.
    pub fn tale_foot(&self) -> Vec2 {
        art::foot(self.glade())
    }

    /// Как зовут звезду, которая рассказывает сейчас.
    pub fn tale_teller(&self) -> Option<Name> {
        let (star, ..) = self.tale_speech()?;
        let telling = self.cradle.as_ref()?.bedtime.tale.as_ref()?;
        telling.friends.get(star).copied()
    }

    /// Нитка и места звёзд, до которых ещё не долетели.
    pub fn draw_tale(&self, canvas: &mut Canvas, is_calm: bool) {
        let Some(telling) = self.telling() else {
            return;
        };
        let (light, glade, shown) = (telling.light(), self.glade(), telling.line);
        let at = |star: usize| art::place(telling.tale(), star, glade);
        for star in 1..telling.friends.len().min(shown + 1) {
            let is_last = star == shown;
            let share = if is_last && !is_calm {
                (telling.age / ARRIVES).min(1.0)
            } else {
                1.0
            };
            art::draw_thread(canvas, [at(star - 1), at(star)], share, 0.9 * light);
        }
        if telling.is_whole() && shown == ROUND {
            let share = if is_calm {
                1.0
            } else {
                (telling.age / ARRIVES).min(1.0)
            };
            art::draw_thread(canvas, [at(ROUND - 1), at(0)], share, 0.9 * light);
        }
        for star in telling.friends.len()..ROUND {
            art::draw_unknown(canvas, at(star), light);
        }
    }

    /// Огоньки друзей: у каждого цвет первого слога его имени.
    pub fn draw_tale_lights(&self, canvas: &mut Canvas, is_calm: bool) {
        let Some(telling) = self.telling() else {
            return;
        };
        let (light, glade) = (telling.light(), self.glade());
        let speech = self.tale_speech();
        let pulse = self
            .cradle
            .as_ref()
            .map_or(0.0, |cradle| cradle.chant.pulse);
        let friends = telling.friends.iter().enumerate();
        for (star, name) in friends.take(telling.line + 1) {
            let is_last = star == telling.line;
            let lands = if is_last {
                (telling.age / ARRIVES).min(1.0)
            } else {
                1.0
            };
            let up = if is_calm {
                0.0
            } else {
                HIGH * (1.0 - lands) * (1.0 - lands)
            };
            let own = speech.as_ref().filter(|(other, ..)| *other == star);
            let glows = match own {
                Some(_) => 0.45,
                None if telling.line == ROUND => 0.9 * pulse,
                None => 0.0,
            };
            let look = Look {
                color: tone(name.notes()[0]),
                flash: glows,
                // Моргают вразнобой.
                time: telling.time + star as f64 * 0.7,
                speaks: own.is_some_and(|(.., speech)| speech.age < SPEAKS),
                share: light * lands,
                is_calm,
            };
            let at = art::place(telling.tale(), star, glade).offset(0.0, -up);
            wisp::draw(canvas, at.rounded(), look);
        }
    }

    fn telling(&self) -> Option<&Telling> {
        self.cradle.as_ref()?.bedtime.tale.as_ref()
    }
}

impl Telling {
    /// Насколько видно картинку: в конце она гаснет.
    fn light(&self) -> f64 {
        1.0 - (self.fades.unwrap_or(0.0) / FADES).min(1.0)
    }
}
