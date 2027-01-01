//! Огонёк котёнка (docs/adr/0039-answer-me.md, глава 5, «Теперь отзовусь я»). Вся история началась со стука снизу: стучал
//! котёнок, а отзывался ребёнок. В первый вечер нового мира котёнок обещает наоборот — и с этого дня дома на вечерний стук
//! отвечает он. К тому, кто позвонил в колокольчик или постучал лапой, слетает с неба огонёк, повторяет ритм, говорит пару слов
//! и улетает домой.
//!
//! Лампам и взрывам по-прежнему отвечают снизу: схема мигает весь вечер, и котёнок не отходил бы от неё. Слова — в
//! [`crate::cradle::reply`].

use super::*;
use crate::{
    catalog::{balance::FATIGUE_TIRED, Rgba},
    canvas::Rect,
    cradle::reply as words,
    echo::{
        song::{pitch, Promise},
        tone,
    },
    knock::halo,
    math::sin,
    world::{Ninja, Port, Speech},
};

/// Где он висит: сбоку от котика и над ушками, пиксели.
const ASIDE: f64 = 16.0;
const ABOVE: f64 = 46.0;
/// Столько секунд он слетает с неба и столько же улетает, а начинает отсюда: вбок и вверх.
const FLIES: f64 = 1.1;
const SKY: (f64, f64) = (130.0, 250.0);
/// Какую долю пути до котика он догоняет за секунду, когда тот идёт.
const CHASE: f64 = 3.5;
/// Всё сказал — и ждёт ещё столько секунд: вдруг постучат снова.
const LINGERS: f64 = 5.0;
/// Ниндзя ближе стольких точек — котёнок его слышит.
const SNEAKS: f64 = 420.0;
/// Радиус ореола: в покое и на сколько больше, пока он повторяет удар. И сколько искр в хвосте.
const HALO: (f64, f64) = (17.0, 20.0);
const TAIL: i32 = 7;

/// Сколько вечеров карточка зовёт постучать котёнку и когда звала в последний раз.
#[derive(Clone, Copy, Debug, Default, State)]
pub(super) struct Hopes {
    pub times: i64,
    pub day: i64,
    /// Сколько раз он уже ответил с тех пор, как мир подняли.
    pub replies: usize,
}

/// Огонёк, пока он здесь.
#[derive(Clone, Debug, PartialEq, State)]
pub struct Wisp {
    /// Номер игрока, который стучал: за ним огонёк и летает.
    uid: i64,
    /// Где он висел бы, если бы уже прилетел.
    hover: Vec2,
    /// Часы рисунка. Пока они не дошли до конца пути, он ещё летит сюда.
    time: f64,
    /// Сколько секунд он уже летит домой.
    leaves: Option<f64>,
    /// Облачка, которые он ещё скажет. Первое уже висит, и висит столько секунд.
    lines: Vec<String>,
    age: f64,
    quiet: f64,
}

impl Wisp {
    fn new(uid: i64, hover: Vec2) -> Self {
        Self {
            uid,
            hover,
            time: 0.0,
            leaves: None,
            lines: Vec::new(),
            age: 0.0,
            quiet: 0.0,
        }
    }

    /// Какая доля пути между небом и котиком ему осталась: ноль — он здесь.
    fn away(&self) -> f64 {
        let share = self.leaves.unwrap_or(FLIES - self.time) / FLIES;
        share.clamp(0.0, 1.0)
    }

    /// Где его видно. `is_calm` — «Меньше глитча»: он не летает, а загорается на месте.
    pub fn place(&self, is_calm: bool) -> Vec2 {
        let away = if is_calm { 0.0 } else { self.away() };
        let side = if self.leaves.is_some() { 1.0 } else { -1.0 };
        let bob = if is_calm { 0.0 } else { 2.0 * sin(self.time * 2.2) };
        let (right, up) = (side * SKY.0 * away, SKY.1 * away * away);
        self.hover.offset(right, bob - up)
    }

    /// Что он говорит сейчас.
    pub fn speech(&self) -> Option<Speech> {
        let text = self.lines.first()?;
        Some(Speech {
            text: text.clone(),
            age: self.age,
            left: lasts(text) - self.age,
        })
    }

    fn say(&mut self, lines: Vec<String>) {
        (self.lines, self.age) = (lines, 0.0);
    }

    /// Прошёл шаг. `at` — над кем он летает, `is_asked` — ему ещё стучат или он повторяет. `false` — улетел совсем.
    fn step(&mut self, at: Option<Vec2>, is_asked: bool) -> bool {
        self.time += STEP;
        self.age += STEP;
        if let Some(leaves) = &mut self.leaves {
            *leaves += STEP;
            return *leaves < FLIES;
        }
        let Some(at) = at else {
            return self.part();
        };
        self.hover = self.hover + (at - self.hover) * (CHASE * STEP).min(1.0);
        if self.lines.first().is_some_and(|line| self.age >= lasts(line)) {
            self.lines.remove(0);
            self.age = 0.0;
        }
        self.quiet = if is_asked || !self.lines.is_empty() {
            0.0
        } else {
            self.quiet + STEP
        };
        self.quiet < LINGERS || self.part()
    }

    /// Пора домой.
    fn part(&mut self) -> bool {
        self.lines.clear();
        self.leaves = Some(0.0);
        true
    }

    /// Он здесь и никуда не улетает.
    fn stays(&self) -> bool {
        self.leaves.is_none()
    }
}

/// Сколько секунд висит облачко: чтобы ребёнок успел прочитать.
fn lasts(line: &str) -> f64 {
    2.0 + 0.06 * line.chars().count() as f64
}

/// Где огоньку висеть рядом с этим котиком. Вниз головой, в воде и верхом на чём угодно — всё равно над ним.
fn beside(hero: &Hero) -> Vec2 {
    hero.position.offset(ASIDE, -ABOVE)
}

impl GameWorld {
    /// Отвечает ли на стук дома котёнок из нового мира: он обещал, и живёт он теперь там.
    pub(super) fn kitten_hears(&self) -> bool {
        self.echo.song.promise > Promise::Unsaid && self.has_saga()
    }

    /// Он обещал, а постучать ему ещё не успели: E у колокольчика — ему, даже если в этот вечер стучит и звезда.
    pub(super) fn owes_reply(&self) -> bool {
        self.echo.song.promise == Promise::Given
            && self.knock.stage > Stage::Called
            && self.kitten_hears()
            && self.is_awake_below()
    }

    /// Сегодня вечером карточка зовёт постучать котёнку, а вдали от двора для этого светится земля.
    pub(in crate::world) fn hopes_for_knock(&self) -> bool {
        self.owes_reply() && self.knock.hopes.day == self.clock.day
    }

    /// Стемнело. Звать к нему начинают в первый же вечер дома, но не больше [`CALLS`] вечеров.
    pub(super) fn hope_for_knock(&mut self) {
        let hopes = &mut self.knock.hopes;
        if self.echo.song.promise == Promise::Given && hopes.times < CALLS {
            (hopes.times, hopes.day) = (hopes.times + 1, self.clock.day);
        }
    }

    /// Котик ударил, и слушает его котёнок.
    pub(super) fn phrase_for_kitten(&mut self) -> Chime {
        self.knock.host = self.uid;
        let is_here = self.knock.wisp.as_ref().is_some_and(Wisp::stays);
        Chime::phrase_for_kitten(if is_here { 0.0 } else { FLIES })
    }

    /// Огонёк рядом с тем, кто стучал.
    pub fn wisp(&self) -> Option<&Wisp> {
        self.knock.wisp.as_ref()
    }

    /// Шаг огонька: котик замолчал — слетает, сказал своё — улетает.
    pub(super) fn tend_wisp(&mut self) {
        let chime = self.knock.chime.as_ref();
        let is_asked = chime.is_some_and(Chime::is_for_kitten);
        if is_asked && chime.is_some_and(|chime| !chime.listens()) {
            self.call_wisp();
        }
        let Some(mut wisp) = self.knock.wisp.take() else {
            return;
        };
        let host = self.seat_of(wisp.uid).map(|who| self.cat(who));
        let host = host.filter(|hero| !hero.indoors && !self.is_far_below(hero));
        if wisp.step(host.map(beside), is_asked) {
            self.knock.wisp = Some(wisp);
        }
    }

    fn call_wisp(&mut self) {
        let uid = self.knock.host;
        let Some(at) = self.seat_of(uid).map(|who| beside(self.cat(who))) else {
            return;
        };
        match &mut self.knock.wisp {
            Some(wisp) => {
                // Улетал, а ему постучали снова: возвращается оттуда, где был.
                if let Some(leaves) = wisp.leaves.take() {
                    wisp.time = FLIES - leaves;
                }
                wisp.uid = uid;
            }
            none => *none = Some(Wisp::new(uid, at)),
        }
    }

    /// Откуда и каким голосом огонёк повторяет удары. `None` — сейчас отвечает не он.
    pub(super) fn wisp_voice(&self) -> (Option<Vec2>, f64) {
        let is_his = self.knock.chime.as_ref().is_some_and(Chime::is_for_kitten);
        let at = self.wisp().filter(|_| is_his).map(|wisp| wisp.hover);
        (at, 2.0 * pitch(self.echo.song.gift))
    }

    /// Ритм повторён — котёнок говорит. В первый раз он вспоминает, как стучал сам.
    pub(super) fn speak_wisp(&mut self) {
        let Some((uid, at)) = self.wisp().map(|wisp| (wisp.uid, wisp.hover)) else {
            return;
        };
        let lines = if self.echo.song.promise == Promise::Given {
            self.echo.song.promise = Promise::Kept;
            self.jot_all(Memo::Story(StoryStep::KittenReply));
            let next = if self.star_calls() {
                words::STAR
            } else {
                words::ALWAYS
            };
            vec![words::FIRST.into(), next.into()]
        } else {
            vec![self.kitten_talk(uid).into()]
        };
        self.hear_from(at, Sound::CatMeow, -12.0, 1.35..=1.5);
        if let Some(wisp) = &mut self.knock.wisp {
            wisp.say(lines);
        }
    }

    /// Что он скажет: через раз — о том, что видит рядом, а иначе просто болтает.
    fn kitten_talk(&mut self, uid: i64) -> &'static str {
        let replies = &mut self.knock.hopes.replies;
        *replies += 1;
        let turn = *replies;
        let seen = self.seat_of(uid).and_then(|who| self.kitten_sees(who));
        if let Some(line) = seen.filter(|_| turn % 2 == 1) {
            return line;
        }
        let day = usize::try_from(self.clock.day).unwrap_or(0);
        words::TALK[(day + turn) % words::TALK.len()]
    }

    fn kitten_sees(&self, who: usize) -> Option<&'static str> {
        let hero = self.cat(who);
        let sneaks = |ninja: &Ninja| {
            ninja.is_spelled() && ninja.position.distance_to(hero.position) < SNEAKS
        };
        if self.ninjas.iter().any(sneaks) {
            Some(words::NINJA)
        } else if self.fatigue_on() && hero.fatigue >= FATIGUE_TIRED {
            Some(words::TIRED)
        } else if self.awaited_friend().is_some() && self.can_fly(Port::Cradle) {
            Some(words::FRIEND)
        } else {
            None
        }
    }

    /// Огонёк цвета того тюльпана, который ребёнок посадил в новом мире. Каждый удар он вспыхивает.
    pub fn draw_wisp(&self, canvas: &mut Canvas, is_calm: bool) {
        let Some(wisp) = self.wisp() else {
            return;
        };
        let (at, away) = (wisp.place(is_calm), wisp.away());
        let light = self.knock.wisp_light();
        let color = tone(self.echo.song.gift);
        // В спокойном виде он не летает, а тает на месте.
        let share = if is_calm { 1.0 - away } else { 1.0 };
        let flash = if is_calm { 0.4 * light } else { light };
        let halo_size = HALO.0 + HALO.1 * flash;
        halo(canvas, at, halo_size, color.alpha((0.5 + 0.4 * flash) * share));
        halo(
            canvas,
            at,
            halo_size * 0.45,
            Rgba::WHITE.alpha((0.55 + 0.45 * flash) * share),
        );
        if away > 0.0 && !is_calm {
            for i in 1..=TAIL {
                let mut behind = wisp.clone();
                let lag = 0.05 * f64::from(i);
                match &mut behind.leaves {
                    Some(leaves) => *leaves = (*leaves - lag).max(0.0),
                    None => behind.time -= lag,
                }
                let dot = behind.place(false);
                let fade = 1.0 - f64::from(i) / f64::from(TAIL + 1);
                let spark = Rect::new(dot.x().round() as f32 - 1.0, dot.y().round() as f32 - 1.0, 2.0, 2.0);
                canvas.rect(spark, color.alpha(0.7 * fade));
            }
        }
        draw_core(canvas, at.rounded(), color, (flash, share));
    }
}

/// Сердцевина крестиком: от удара лучи длиннее.
fn draw_core(canvas: &mut Canvas, at: Vec2, color: Rgba, (flash, share): (f64, f64)) {
    let (x, y) = (at.x() as f32, at.y() as f32);
    let ray = 4.0 + (4.0 * flash).round() as f32;
    for (wide, tall) in [(ray, 1.0), (1.0, ray)] {
        let rect = Rect::new(x - wide, y - tall, 2.0 * wide, 2.0 * tall);
        canvas.rect(rect, color.lightened(0.4).alpha(0.85 * share));
    }
    canvas.rect(Rect::new(x - 2.0, y - 2.0, 4.0, 4.0), Rgba::WHITE.alpha(share));
}
