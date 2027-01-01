//! Луминара, праздник света у озера (docs/adr/0039-answer-me.md, глава 3). Когда имена есть у всех семи голосов, вечером они
//! встают в круг: «Скажи одно слово, а мы повторим!» Котик ловит три слога, и хор повторяет их так, что слышат все миры: по
//! двору бежит свет, с воды взлетают огоньки, а в небе до рассвета горит картинка. Можно и шепнуть слово одной лапе.
//!
//! Слово — та же тройка слогов, что и [имя звезды](crate::afar::Name), и читается так же: первый слог даёт огонькам цвет, второй —
//! походку, третий — картинку. Игра этого не объясняет: спел пару слов — и понял. Здесь круг голосов и партитура праздника, а
//! что из них выходит, решает [`crate::world`]. На Godot праздника нет.

mod art;
mod picture;
pub mod words;

use super::song::SCALE;
use crate::{
    afar::{Keepsake, Name, SYLLABLES},
    godot::Variant,
    math::{floor, smoothstep, Vec2},
    state::State,
};
use alloc::vec::Vec;

pub use picture::{picture, Point};

/// Голосов в кругу: по одному на ступень гаммы.
pub const VOICES: usize = SCALE.len();
/// За столько секунд головы встают в круг.
const GATHER: f64 = 0.8;
/// Впереди каждый голос столько секунд, и такую долю из них круг стоит: успеешь поймать.
const PACE: f64 = 0.95;
const STAYS: f64 = 0.66;
/// Столько секунд после пойманного голоса следующего не берут: лапка нажала один раз.
const LOCK: f64 = 0.35;
/// Слово сложено: через столько секунд его поют целиком, а ещё через столько — спрашивают, кому его сказать.
const PAUSE: f64 = 0.6;
const SUNG: f64 = 1.7;
/// Просьбу хора видно столько секунд.
const PLEA: f64 = 5.5;

/// Круг голосов перед котиком и слово, которое он в нём ловит.
#[derive(Clone, Debug, Default, PartialEq, State)]
pub struct Circle {
    /// Пойманные ступени гаммы.
    steps: Vec<u8>,
    /// Сколько секунд головы ходят по кругу и сколько прошло с последнего пойманного голоса.
    time: f64,
    rest: f64,
}

/// О чём просит хор.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Plea {
    Word,
    Whom,
}

/// Что случилось в кругу за шаг.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Turn {
    /// Вперёд вышел голос с этой ступени.
    Front(u8),
    /// Слово сложено, и его поют целиком.
    Whole(Name),
}

impl Circle {
    pub fn step(&mut self, dt: f64) -> Option<Turn> {
        let rested = self.rest;
        self.rest += dt;
        if let Some(word) = self.word() {
            return (rested < PAUSE && self.rest >= PAUSE).then_some(Turn::Whole(word));
        }
        let before = self.front();
        self.time += dt;
        let front = self.front().filter(|_| self.front() != before);
        front.map(Turn::Front)
    }

    /// На сколько голосов круг повернулся. Отрицательно — ещё собирается.
    fn way(&self) -> f64 {
        (self.time - GATHER) / PACE
    }

    /// Чей голос сейчас впереди. `None` — головы ещё встают в круг.
    pub fn front(&self) -> Option<u8> {
        let way = self.way();
        (way >= 0.0).then(|| floor(way) as u8 % VOICES as u8)
    }

    /// Поймать голос. `false` — рано: круг ещё собирается, лапку не отпустили или слово уже сложено.
    pub fn catch(&mut self, step: u8) -> bool {
        let is_open = self.front().is_some() && self.rest >= LOCK;
        let fits = is_open && self.steps.len() < SYLLABLES && usize::from(step) < VOICES;
        if fits {
            self.steps.push(step);
            self.rest = 0.0;
        }
        fits
    }

    /// Что уже поймали — цветами слогов.
    pub fn notes(&self) -> Vec<u8> {
        let steps = self.steps.iter();
        steps.map(|&step| SCALE[usize::from(step)]).collect()
    }

    /// Всё слово. `None` — ещё не сложено.
    pub fn word(&self) -> Option<Name> {
        let steps: [u8; SYLLABLES] = self.steps.as_slice().try_into().ok()?;
        Name::new(steps)
    }

    /// Слово спето, и хор спрашивает, кому его сказать.
    pub fn asks(&self) -> Option<Name> {
        self.word().filter(|_| self.rest >= PAUSE + SUNG)
    }

    /// О чём хор просит, сколько секунд и сколько ещё: сперва — сказать слово, а потом — кому его повторить.
    pub fn plea(&self) -> Option<(Plea, f64, f64)> {
        if self.asks().is_some() {
            return Some((Plea::Whom, self.rest - PAUSE - SUNG, PLEA));
        }
        let left = PLEA - self.time;
        (self.steps.is_empty() && left > 0.0).then_some((Plea::Word, self.time, left))
    }

    /// Как стоит круг.
    fn wheel(&self, is_calm: bool) -> Wheel {
        let way = self.way().max(0.0);
        let (slot, rest) = (floor(way).into(), way % 1.0);
        let turn = if is_calm {
            slot
        } else {
            slot + smoothstep(STAYS, 1.0, rest)
        };
        // Слово спели — и головы снова в ряду: выше — хор, ниже — одна лапа, не перепутаешь.
        let parts = self.word().map_or(0.0, |_| {
            smoothstep(PAUSE + SUNG - art::PARTS, PAUSE + SUNG, self.rest)
        });
        Wheel {
            turn,
            gathered: smoothstep(0.0, GATHER, self.time) * (1.0 - parts),
        }
    }

    /// На чью голову показали точкой, отмеренной от воды под ладонью.
    pub fn pick(&self, at: Vec2, is_calm: bool) -> Option<u8> {
        self.wheel(is_calm).pick(at)
    }
}

/// Круг из семи голов: сколько голосов уже прошло вперёд и собрался ли он.
#[derive(Clone, Copy, Debug)]
struct Wheel {
    turn: f64,
    gathered: f64,
}

// ------------------------------------------------------------------ ПРАЗДНИК

/// Слово поют хором: когда начинают и через сколько секунд следующий слог.
const WORD: (f64, f64) = (0.7, 0.5);
/// Потом его подхватывают голоса, каждый на слог позже соседа.
const ROUND: (f64, f64) = (2.9, 0.27);
/// «Лу-ми-на-ра!» — и по двору бежит свет.
const CRY: (f64, f64) = (6.0, 0.36);
/// Ступени, на которых поют само имя праздника.
pub const LUMINARA: [u8; 4] = [0, 2, 1, 3];
/// С воды взлетают огоньки: сколько их, когда первый, через сколько секунд следующий и каждый который звенит.
const LANTERNS: usize = 35;
const RISE: (f64, f64) = (6.7, 0.19);
const RINGS: usize = 5;
/// Отзываются места за озером.
const PLACES: (f64, f64) = (9.6, 0.5);
/// В небе загорается картинка, и через столько секунд она горит вся.
const PICTURE: f64 = 13.8;
const DRAWN: f64 = 3.2;
/// Хор говорит, кто услышал, потом из темноты отзывается кто-то ещё, и голоса прощаются.
const TOLD: f64 = 17.4;
const ANSWER: f64 = 19.2;
const LEAVE: f64 = 23.0;
const END: f64 = LEAVE + 1.4;
/// Свет бежит по двору со скоростью столько точек в секунду, и фонарик вспыхивает на столько секунд.
const WAVE: f64 = 220.0;
const FLASH: f64 = 1.5;

/// Что слышно в этот миг праздника.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub enum Beat {
    /// Слог слова: его поют все вместе.
    Word(u8),
    /// Тот же слог подхватил один из голосов.
    Voice(u8, u8),
    /// Слог самого праздника. С первым по двору бежит свет.
    Cry(u8),
    /// Взлетел огонёк, который звенит.
    Rise(u8),
    /// Отозвалось место за озером.
    Place(u8),
    /// Огоньки складываются в картинку.
    Picture,
    Told,
    Answer,
    Leave,
}

fn score() -> Vec<(f64, Beat)> {
    let along = |(from, gap): (f64, f64), i: usize| from + gap * i as f64;
    let word = (0..SYLLABLES).map(|i| (along(WORD, i), Beat::Word(i as u8)));
    let voices = (0..VOICES).flat_map(|voice| {
        (0..SYLLABLES).map(move |i| {
            let at = along(ROUND, voice + i);
            (at, Beat::Voice(voice as u8, i as u8))
        })
    });
    let cry = (0..LUMINARA.len()).map(|i| (along(CRY, i), Beat::Cry(i as u8)));
    let rise = (0..LANTERNS).step_by(RINGS);
    let rise = rise.map(|i| (along(RISE, i), Beat::Rise((i / RINGS) as u8)));
    let places = (0..VOICES).map(|i| (along(PLACES, i), Beat::Place(i as u8)));
    let ends = [
        (PICTURE, Beat::Picture),
        (TOLD, Beat::Told),
        (ANSWER, Beat::Answer),
        (LEAVE, Beat::Leave),
    ];
    let all = word.chain(voices).chain(cry).chain(rise).chain(places);
    let mut score: Vec<_> = all.chain(ends).collect();
    score.sort_by(|a, b| a.0.total_cmp(&b.0));
    score
}

/// Кто отзывается последним, когда все уже спели.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub enum Reply {
    /// Спели имя друга со звезды: он услышал, что его зовут.
    Friend,
    /// Спели имя двойника.
    Twin,
    /// Двойник повторяет слово с опозданием: своим голосом, если имя у него уже есть.
    Echo(bool),
}

/// Праздник, который сейчас идёт. У мира он один на всех.
#[derive(Clone, Debug, State)]
pub struct Lumin {
    /// Поверхность воды под ладонью.
    pub at: Vec2,
    pub word: Name,
    pub reply: Reply,
    /// Первый за этот вечер: после него слушатели уходят.
    pub is_first: bool,
    pub time: f64,
    score: Vec<(f64, Beat)>,
    struck: usize,
}

impl Lumin {
    pub fn new(at: Vec2, word: Name, reply: Reply, is_first: bool) -> Self {
        Self {
            at,
            word,
            reply,
            is_first,
            time: 0.0,
            score: score(),
            struck: 0,
        }
    }

    /// Следующее, что пора услышать.
    pub(crate) fn next_beat(&mut self) -> Option<Beat> {
        let &(at, beat) = self.score.get(self.struck)?;
        if at > self.time {
            return None;
        }
        self.struck += 1;
        Some(beat)
    }

    pub fn is_over(&self) -> bool {
        self.time >= END
    }

    /// Бежит ли ещё свет по двору.
    pub fn runs(&self) -> bool {
        (CRY.0..LEAVE).contains(&self.time)
    }

    /// Насколько ещё видны те, кто пришёл послушать: голоса прощаются — и тени тают.
    pub fn fades(&self) -> f64 {
        1.0 - ((self.time - LEAVE) / (END - LEAVE)).clamp(0.0, 1.0)
    }

    /// Какая часть картинки уже горит.
    pub fn drawn(&self) -> f64 {
        ((self.time - PICTURE) / DRAWN).clamp(0.0, 1.0)
    }

    /// Что говорит хор, сколько секунд он это говорит и сколько ещё: своё слово, имя праздника, ответ из темноты.
    pub fn cry(&self) -> Option<(Cry, f64, f64)> {
        let sung = |(from, gap): (f64, f64), count: usize| {
            let sung = floor((self.time - from) / gap) + 1;
            sung.clamp(1, count as i32) as usize
        };
        let lines = [
            (WORD.0, CRY.0 - 0.6, Cry::Word(sung(WORD, SYLLABLES))),
            (CRY.0, CRY.0 + 3.6, Cry::Name(sung(CRY, LUMINARA.len()))),
            (ANSWER, LEAVE - 0.2, Cry::Reply),
        ];
        let mut lines = lines.into_iter();
        let (from, till, cry) =
            lines.find(|(from, till, _)| (*from..*till).contains(&self.time))?;
        Some((cry, self.time - from, till - self.time))
    }

    /// Сколько секунд назад свет добежал до точки на таком расстоянии от озера.
    fn lit(&self, away: f64) -> Option<f64> {
        let age = self.time - CRY.0 - away / WAVE;
        (0.0..FLASH).contains(&age).then_some(age)
    }
}

/// Слова над кругом голосов.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Cry {
    /// Столько слогов своего слова уже спели.
    Word(usize),
    /// Столько слогов «Луминары».
    Name(usize),
    Reply,
}

// ------------------------------------------------------------------ ЧТО ЗАПОМНИЛИ

/// Что хор уже говорил всем и что — одной лапе.
#[derive(Clone, Debug, Default, PartialEq, State)]
pub struct Said {
    /// Последнее слово, которое услышали все, и день, в который его пели: до рассвета в небе горит его картинка.
    pub word: Option<Name>,
    pub day: i64,
    /// Какие картинки уже загорались: бит — ступень третьего слога.
    pub pictures: u8,
    /// Звали ли уже по имени друга со звезды.
    pub has_called: bool,
    /// Слово, которое знает только лапа.
    pub secret: Option<Name>,
    /// Сколько вечеров хор звал котика сам и в какой день — в последний раз.
    pub calls: i64,
    pub called: i64,
}

/// Столько вечеров хор зовёт сам. Дальше он ждёт молча, сколько угодно.
const CALLS: i64 = 3;

impl Said {
    /// Пора ли хору звать в этот вечер: на все миры ещё не пели, а звали не так уж часто.
    pub fn is_due(&self, day: i64) -> bool {
        self.word.is_none() && self.calls < CALLS && self.called != day
    }

    pub fn call(&mut self, day: i64) {
        (self.calls, self.called) = (self.calls + 1, day);
    }

    /// Слово услышали все.
    pub fn spread(&mut self, word: Name, day: i64) {
        (self.word, self.day) = (Some(word), day);
        self.pictures |= 1 << word.steps()[SYLLABLES - 1];
    }

    /// Горела ли уже в небе эта картинка.
    pub fn has_seen(&self, what: Keepsake) -> bool {
        self.pictures >> what as u8 & 1 == 1
    }

    /// Сколько разных картинок уже видели в небе.
    pub fn seen(&self) -> usize {
        self.pictures.count_ones() as usize
    }

    pub(super) fn read(file: &Variant) -> Self {
        let Some(said) = file.get("luminara") else {
            return Self::default();
        };
        let name = |key| Name::numbered(said.int(key, -1));
        let word = name("word");
        let number = |key| said.int(key, 0).max(0);
        let mut read = Self {
            word,
            day: number("day"),
            pictures: (number("pictures") & 0x7f) as u8,
            has_called: word.is_some() && said.flag("friend", false),
            secret: name("secret"),
            calls: number("calls"),
            called: number("called"),
        };
        if let Some(word) = word {
            read.spread(word, read.day);
        } else {
            (read.day, read.pictures) = (0, 0);
        }
        read
    }

    pub(super) fn save(&self, file: &mut Variant) {
        if *self == Self::default() {
            return;
        }
        let mut said = Variant::Nil;
        if let Some(word) = self.word {
            said.set("word", word.number());
            said.set("day", self.day);
            said.set("pictures", i64::from(self.pictures));
        }
        if self.has_called {
            said.set("friend", true);
        }
        if let Some(secret) = self.secret {
            said.set("secret", secret.number());
        }
        if self.calls > 0 {
            said.set("calls", self.calls);
            said.set("called", self.called);
        }
        file.set("luminara", said);
    }

    /// Сложить с тем, что пели в другом краю вселенной: последним остаётся то слово, которое спели позже.
    pub(super) fn absorb(&mut self, other: &Self) {
        let pictures = self.pictures | other.pictures;
        let has_called = self.has_called || other.has_called;
        if other.day > self.day || self.word.is_none() {
            (self.word, self.day) = (other.word, other.day);
        }
        (self.pictures, self.has_called) = (pictures, has_called);
        self.secret = self.secret.or(other.secret);
        self.calls = self.calls.max(other.calls);
        self.called = self.called.max(other.called);
    }
}

#[cfg(test)]
mod tests;
