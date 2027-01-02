//! Стук снизу: как он звучит и выглядит (scripts/entities/knock_fx.gd) и как его узнают в мигании лампы
//! (scripts/world/light_call.gd). Кто стучит, кому отвечают и что из этого выйдет — в [`crate::world`].
//!
//! Партитура — список ударов. Позывной — «соль, соль, до!»: два коротких и длинный. Звонит котик — его удары
//! ложатся в ту же партитуру, а замолчал — снизу повторяют их с теми же промежутками: там слушают и учатся.

use crate::{
    canvas::{Canvas, Rect},
    catalog::Rgba,
    echo::song::{pitch, SCALE},
    math::{ease_out, floor, Vec2},
    seven::BELL_DO,
    state::State,
};
use alloc::{vec, vec::Vec};

/// Удар партитуры.
#[derive(Clone, Copy, Debug, Default, PartialEq, State)]
pub struct Hit {
    pub at: f64,
    /// Звенит ли колокольчик (или бьёт по земле лапа), стучат ли снизу и мигает ли в небе звезда. Бывает и всё
    /// разом.
    pub rings: bool,
    pub knocks: bool,
    pub shines: bool,
    pub is_long: bool,
    /// Каким голосом: цвет лепестка. Ноль — обычным голосом колокольчика.
    pub note: u8,
    /// Какой колокольчик: ноль — колокольчик двора, а дальше те, что висят на Большом дереве.
    pub bell: u8,
}

const fn hit(at: f64, is_long: bool) -> Hit {
    Hit {
        at,
        rings: true,
        knocks: true,
        shines: false,
        is_long,
        note: 0,
        bell: 0,
    }
}

impl Hit {
    /// Во сколько раз выше обычного звенит колокольчик: у ноты свой голос.
    pub fn voice(&self) -> f64 {
        if self.note == 0 {
            1.0
        } else {
            BELL_DO * pitch(self.note)
        }
    }
}

/// «Я здесь, отзовись!»
pub const CALL: [Hit; 3] = [hit(0.0, false), hit(0.46, false), hit(0.92, true)];
/// Котик молчит столько секунд или ударил столько раз — снизу повторяют чуть погодя, а свой позывной, если он
/// нужен, стучат ещё позже.
const LISTEN: f64 = 1.0;
pub(crate) const TAPS: usize = 8;
const ECHO: f64 = 0.35;
const SIGN: f64 = 1.3;
/// Сколько секунд тускнеет удар, короткий и длинный, и сколько после последнего ждать слов.
const FADE: (f64, f64) = (0.32, 1.1);
const TAIL: f64 = 1.2;
/// Вспышки не чаще одной за столько секунд, как бы быстро ни звонили.
const FLASH_GAP: f64 = 0.42;
/// На столько клеток ниже земли толкается свет.
pub const UNDER: i32 = 5;
/// Радиус пятна света и самого широкого круга, пиксели, и сколько секунд круг расходится.
const POOL: f64 = 104.0;
const RING: f64 = 118.0;
const RING_TIME: f64 = 0.9;
const DOTS: i32 = 28;
const LAMP: f64 = 26.0;
/// Место, где в ответ стучат лапой: радиус света, его яркость между толчками и сколько секунд от зова до зова.
const SPOT: f64 = 30.0;
const GLOW: f64 = 0.45;
const REST: f64 = 4.0;
/// След лапы на земле: подушечка и три пальца.
const PRINT: [[f32; 4]; 4] = [
    [-3.0, 0.0, 6.0, 4.0],
    [-5.0, -3.0, 2.0, 2.0],
    [-1.0, -5.0, 2.0, 2.0],
    [3.0, -3.0, 2.0, 2.0],
];
const WARM: Rgba = Rgba::rgb(1.0, 0.82, 0.5);
const DEEP: Rgba = Rgba::rgb(1.0, 0.62, 0.5);

/// Голоса, которыми мир поёт своё имя: до, ре, ми, соль и ля. Вместе они звучат ладно в любом порядке.
const SINGS: [usize; 5] = [0, 1, 2, 4, 5];
/// Слогов в такой песне не больше.
const SUNG: usize = 7;

/// На каком голосе поют слог с этой гласной. `None` — это не гласная.
fn vowel(letter: char) -> Option<usize> {
    Some(match letter {
        'а' | 'я' | 'a' => 0,
        'и' | 'ы' | 'i' | 'y' => 1,
        'о' | 'ё' | 'o' => 2,
        'у' | 'ю' | 'u' => 3,
        'е' | 'э' | 'e' => 4,
        _ => return None,
    })
}

/// Ноты имени, которое дали не слогами: «Мурграда», «Пончика» и любого ника. Слог — нота, её выбирает гласная, а одинаковые
/// гласные подряд поднимаются. «Мурград» — «соль, до»: этим кончается и стук «соль, соль, до».
pub fn name_notes(name: &str) -> Vec<u8> {
    let name = name.to_lowercase();
    let (mut last, mut voices) = (None, Vec::new());
    for own in name.chars().filter_map(vowel).take(SUNG) {
        let above = voices.last().filter(|_| last == Some(own));
        voices.push(above.map_or(own, |voice| (voice + 1) % SINGS.len()));
        last = Some(own);
    }
    if voices.is_empty() {
        voices = vec![3, 0];
    }
    let notes = voices.into_iter().map(|voice| SCALE[SINGS[voice]]);
    notes.collect()
}

/// Как мир поёт своё имя: слог — удар, а последний длинный, как в позывном.
pub fn name_song(name: &str) -> Vec<Hit> {
    let notes = name_notes(name);
    let end = notes.len() - 1;
    let hits = notes.into_iter().enumerate().map(|(i, note)| Hit {
        note,
        ..hit(CALL[1].at * i as f64, i == end)
    });
    hits.collect()
}

/// Вспышка: сколько ей ещё гореть, сколько всего и когда она началась.
#[derive(Clone, Copy, Debug, Default, PartialEq, State)]
struct Flash {
    left: f64,
    whole: f64,
    since: Option<f64>,
}

impl Flash {
    fn light(&mut self, now: f64, is_long: bool) {
        // Прошлая ещё горит — пусть догорает.
        if self.since.is_some_and(|since| now - since < FLASH_GAP) {
            return;
        }
        let whole = fade(is_long);
        (self.left, self.whole, self.since) = (whole, whole, Some(now));
    }

    fn level(&self) -> f64 {
        ease_out(self.left / self.whole.max(0.01))
    }
}

const fn fade(is_long: bool) -> f64 {
    if is_long {
        FADE.1
    } else {
        FADE.0
    }
}

/// Кто слушает котика, а потом повторяет его удары.
#[derive(Clone, Copy, Debug, Default, Eq, PartialEq, State)]
pub enum Listener {
    /// Котёнок Мурры: стучит снизу.
    #[default]
    Below,
    /// Звезда: мигает.
    Star,
    Both,
    /// Котёнок в новом мире: к тому, кто стучит, слетает его огонёк.
    Kitten,
}

/// Кому отвечают снизу.
#[derive(Clone, Copy, Debug, Default, PartialEq, State)]
pub enum Caller {
    /// Колокольчику двора: он звонит сам или от лапы.
    #[default]
    Bell,
    /// Лампе в этой точке.
    Lamp(Vec2),
    /// Лапе, которая стучит здесь по земле.
    Paw(Vec2),
    /// Взрывам: отвечают под каждым котиком, который был рядом.
    Boom,
    /// Никому: колокольчика здесь нет, и снизу стучат сами, прямо под лапами.
    Ground,
    /// Никому: в шестой главе кампании стучат сами — из-под люка, а в шахте — из-за тёплой стенки.
    Deep,
    /// Никому: снизу возвращают мешок, и в этой точке он вылетит.
    Parcel(Vec2),
}

/// Звон, пока он не отзвучал.
#[derive(Clone, Debug, Default, PartialEq, State)]
pub struct Chime {
    score: Vec<Hit>,
    /// Звонят тихо.
    pub is_soft: bool,
    pub caller: Caller,
    /// Сколько ударов уже прозвучало.
    struck: usize,
    /// Когда ударил котик, от начала партитуры.
    taps: Vec<f64>,
    /// Столько последних ударов — просто песня колокольчиков: её можно перебить.
    song: usize,
    /// Кто его слушает и чем, повторив, подпишется. Пусто — только повторит.
    listener: Listener,
    sign: Vec<Hit>,
    /// Сколько ещё ждать следующего удара котика. Ноль — не ждём.
    listen: f64,
    /// Сколько секунд слушатель ещё в пути, когда котик замолчал.
    travel: f64,
    time: f64,
    garland: Flash,
    pool: Flash,
    star: Flash,
    rings: Vec<f64>,
}

impl Chime {
    /// Колокольчик звонит сам, и снизу стучат вместе с ним.
    pub fn call(is_soft: bool) -> Self {
        Self {
            score: CALL.to_vec(),
            is_soft,
            ..Self::default()
        }
    }

    /// Колокольчик здоровается тем же позывным, а внизу тихо: котёнок там больше не живёт.
    pub fn greeting() -> Self {
        let score = CALL.map(|hit| Hit {
            knocks: false,
            ..hit
        });
        Self::of(score.to_vec(), true)
    }

    /// Звон по этой партитуре.
    pub fn of(score: Vec<Hit>, is_soft: bool) -> Self {
        Self {
            score,
            is_soft,
            ..Self::default()
        }
    }

    /// А отзвучал — через `gap` секунд поют колокольчики. Главное уже сказано, и песню можно перебить.
    pub fn then_song(mut self, song: Vec<Hit>, gap: f64) -> Self {
        let from = self.score.last().map_or(0.0, |hit| hit.at + gap);
        self.song = song.len();
        self.score.extend(song.into_iter().map(|hit| Hit {
            at: from + hit.at,
            ..hit
        }));
        self
    }

    /// Котик ударил и начал фразу. `signs` — снизу ответят ещё и по-своему.
    pub fn phrase(signs: bool) -> Self {
        let sign = if signs { CALL.to_vec() } else { Vec::new() };
        Self::phrase_for(Listener::Below, sign)
    }

    /// Котик ударил, а этот слушатель повторит и подпишется стуком `sign`.
    pub fn phrase_for(listener: Listener, sign: Vec<Hit>) -> Self {
        let mut chime = Self {
            listener,
            sign,
            ..Self::default()
        };
        chime.tap();
        chime
    }

    /// Котик ударил, а котёнок повторит, когда огонёк прилетит: через `travel` секунд.
    pub fn phrase_for_kitten(travel: f64) -> Self {
        Self {
            travel,
            ..Self::phrase_for(Listener::Kitten, Vec::new())
        }
    }

    /// Снизу возвращают мешок и стучат перед этим: здесь он и вылетит.
    pub fn parcel(at: Vec2) -> Self {
        Self {
            caller: Caller::Parcel(at),
            ..Self::below(at)
        }
    }

    /// Снизу отвечают лампе.
    pub fn below(at: Vec2) -> Self {
        let answer = CALL.map(|hit| Hit {
            at: ECHO + hit.at,
            rings: false,
            ..hit
        });
        Self {
            score: answer.to_vec(),
            caller: Caller::Lamp(at),
            ..Self::default()
        }
    }

    /// Отгремело: взрывы `booms`, хотя бы один, секунды от первого, слушатель повторяет с теми же промежутками
    /// и подписывается стуком `sign`.
    pub fn boom(booms: Vec<f64>, listener: Listener, sign: Vec<Hit>) -> Self {
        let mut chime = Self {
            caller: Caller::Boom,
            taps: booms,
            listener,
            sign,
            ..Self::default()
        };
        chime.answer();
        chime
    }

    /// Слушает ли его котёнок из нового мира.
    pub fn is_for_kitten(&self) -> bool {
        self.listener == Listener::Kitten
    }

    /// Котик звонит, а снизу слушают: следующий удар ляжет в ту же фразу.
    pub fn listens(&self) -> bool {
        self.listen > 0.0
    }

    /// Удары ещё идут, и новый их перебил бы. Песню перебить не жалко.
    pub fn is_busy(&self) -> bool {
        !self.listens() && self.struck + self.song < self.score.len()
    }

    /// Дошло до песни колокольчиков: всё, чего ждут от котика, уже прозвучало.
    pub fn sings(&self) -> bool {
        self.song > 0 && !self.is_busy()
    }

    /// Ещё удар в ту же фразу.
    pub fn tap(&mut self) {
        if self.taps.len() >= TAPS {
            return;
        }
        self.taps.push(self.time);
        self.score.push(Hit {
            knocks: false,
            ..hit(self.time, false)
        });
        self.listen = LISTEN;
    }

    /// Котик замолчал: его удары повторяют.
    fn answer(&mut self) {
        self.listen = 0.0;
        let voice = Hit {
            knocks: matches!(self.listener, Listener::Below | Listener::Both),
            shines: self.listener != Listener::Below,
            ..Hit::default()
        };
        let from = self.time + ECHO + self.travel - self.taps[0];
        let last = self.taps.len() - 1;
        let echo = |(i, tap): (usize, &f64)| Hit {
            at: from + tap,
            is_long: i == last,
            ..voice
        };
        self.score.extend(self.taps.iter().enumerate().map(echo));
        let from = self.score.last().map_or(0.0, |hit| hit.at) + SIGN;
        let sign = self.sign.iter().map(|hit| Hit {
            at: from + hit.at,
            is_long: hit.is_long,
            note: hit.note,
            ..voice
        });
        self.score.extend(sign);
    }

    fn length(&self) -> f64 {
        self.score.last().map_or(0.0, |hit| hit.at) + TAIL
    }

    /// Прошло `dt` секунд. Ответ — какие удары прозвучали и отзвучало ли всё.
    pub fn step(&mut self, dt: f64) -> (Vec<Hit>, bool) {
        let mut strikes = Vec::new();
        while let Some(&hit) = self
            .score
            .get(self.struck)
            .filter(|hit| self.time >= hit.at)
        {
            if hit.rings {
                self.garland.light(self.time, hit.is_long);
            }
            if hit.knocks {
                self.pool.light(self.time, hit.is_long);
                self.rings.push(0.0);
            }
            if hit.shines {
                self.star.light(self.time, hit.is_long);
            }
            self.struck += 1;
            strikes.push(hit);
        }
        self.time += dt;
        if self.listens() {
            self.listen -= dt;
            if self.listen <= 0.0 || self.taps.len() >= TAPS {
                self.answer();
            }
        }
        for flash in [&mut self.garland, &mut self.pool, &mut self.star] {
            flash.left = (flash.left - dt).max(0.0);
        }
        self.rings.iter_mut().for_each(|age| *age += dt);
        self.rings.retain(|&age| age < RING_TIME);
        let is_over = !self.listens() && self.time >= self.length();
        (strikes, is_over)
    }

    /// Как ярко сейчас мигает звезда: от нуля до единицы.
    pub fn star(&self) -> f64 {
        self.star.level()
    }

    /// С какой силой сейчас толкаются снизу: от нуля до единицы.
    pub fn push(&self) -> f64 {
        self.pool.level()
    }

    /// Свет поверх мира: `lamps` мигают в такт колокольчику, а под землёй в точке `pool` толкается тёплый
    /// свет. С «Меньше глитча» всё вдвое слабее, а кругов нет.
    pub fn draw(&self, canvas: &mut Canvas, lamps: &[Vec2], pool: Vec2, is_calm: bool) {
        let share = if self.is_soft || is_calm { 0.45 } else { 1.0 };
        let level = self.garland.level() * share;
        if level > 0.01 {
            for &lamp in lamps {
                halo(
                    canvas,
                    lamp,
                    LAMP * (0.7 + 0.3 * level),
                    WARM.alpha(0.95 * level),
                );
                halo(
                    canvas,
                    lamp,
                    LAMP * 0.4,
                    Rgba::rgb(1.0, 1.0, 0.9).alpha(level),
                );
            }
        }
        let level = self.pool.level() * share;
        if level > 0.01 {
            halo(canvas, pool, POOL, DEEP.alpha(0.62 * level));
            halo(canvas, pool, POOL * 0.5, WARM.alpha(0.5 * level));
        }
        for age in self.rings.iter().filter(|_| !is_calm) {
            let age = age / RING_TIME;
            let radius = 14.0 + (RING - 14.0) * ease_out(age);
            ring(canvas, pool, radius, WARM.alpha(0.55 * (1.0 - age) * share));
        }
    }
}

/// Здесь снизу услышат и лапу: земля в точке `at` светится, а под ней виден след. Раз в [`REST`] секунд свет
/// толкается позывным. `is_even` — горит ровно.
pub fn draw_spot(canvas: &mut Canvas, at: Vec2, time: f64, is_even: bool) {
    let now = time % REST;
    let push = CALL.iter().map(|hit| {
        let left = 1.0 - (now - hit.at) / fade(hit.is_long);
        if left > 1.0 {
            0.0
        } else {
            ease_out(left)
        }
    });
    let push = if is_even {
        0.3
    } else {
        push.fold(0.0, f64::max)
    };
    let level = GLOW + (1.0 - GLOW) * push;
    halo(canvas, at, SPOT, DEEP.alpha(0.8 * level));
    halo(canvas, at, SPOT * 0.5, WARM.alpha(0.7 * level));
    let below = at.offset(0.0, 8.0);
    for [x, y, w, h] in PRINT {
        let toe = Rect::new(below.x + x, below.y + y, w, h);
        canvas.rect(toe, WARM.alpha(level));
    }
    let age = (now - CALL[2].at) / RING_TIME;
    if !is_even && (0.0..1.0).contains(&age) {
        let radius = 8.0 + (SPOT - 8.0) * ease_out(age);
        ring(canvas, at, radius, WARM.alpha(0.6 * (1.0 - age)));
    }
}

pub(crate) fn halo(canvas: &mut Canvas, at: Vec2, radius: f64, color: Rgba) {
    let r = radius as f32;
    canvas.glow(Rect::new(at.x - r, at.y - r, r * 2.0, r * 2.0), color);
}

/// Круг из квадратиков по сетке в два пикселя: линия с дробным радиусом размыла бы рисунок.
pub fn ring(canvas: &mut Canvas, at: Vec2, radius: f64, color: Rgba) {
    for i in 0..DOTS {
        let turn = core::f64::consts::TAU * f64::from(i) / f64::from(DOTS);
        let dot = at + Vec2::from_angle(turn) * radius;
        let [x, y] = [dot.x(), dot.y()].map(|part| floor(part * 0.5) as f32 * 2.0);
        canvas.rect(Rect::new(x, y, 2.0, 2.0), color);
    }
}

/// Узнаёт позывной в мигании лампы: две короткие вспышки и одна длинная. Считает такты логики лучей.
#[derive(Clone, Copy, Debug, Default, Eq, PartialEq, State)]
pub struct Blinks {
    lit: u8,
    dark: u8,
    shorts: u8,
}

impl Blinks {
    /// С этого такта вспышка длинная, а темнее стольких тактов — и зов начинают заново.
    const LONG: u8 = 9;
    const GAP: u8 = 15;

    /// Зажглась ли она на последнем такте.
    pub fn is_fresh(self) -> bool {
        self.lit == 1
    }

    /// Прошёл такт. `true` — на нём позывной сложился: длинная стала длинной, а коротких перед ней было две.
    pub fn hear(&mut self, is_lit: bool) -> bool {
        if is_lit {
            self.dark = 0;
            self.lit = self.lit.saturating_add(1);
            if self.lit != Self::LONG {
                return false;
            }
            return core::mem::take(&mut self.shorts) == 2;
        }
        if (1..Self::LONG).contains(&self.lit) {
            self.shorts = self.shorts.saturating_add(1);
        }
        self.lit = 0;
        self.dark = self.dark.saturating_add(1);
        if self.dark > Self::GAP {
            self.shorts = 0;
        }
        false
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::canvas::Draw;

    const DT: f64 = 1.0 / 60.0;

    /// Когда и какие удары прозвучали, пока всё не стихло.
    fn listen(mut chime: Chime, taps: &[f64]) -> Vec<(i32, bool, bool)> {
        let (mut heard, mut taps) = (Vec::new(), taps.iter().peekable());
        for frame in 0..2000 {
            let now = f64::from(frame) * DT;
            if taps.next_if(|&&tap| now >= tap).is_some() {
                chime.tap();
            }
            let (strikes, is_over) = chime.step(DT);
            heard.extend(strikes.iter().map(|hit| {
                let hundredths = floor(now * 100.0 + 0.5);
                (hundredths, hit.rings, hit.is_long)
            }));
            if is_over {
                return heard;
            }
        }
        panic!("звон не кончился");
    }

    #[test]
    fn the_answer_repeats_any_rhythm_and_then_signs() {
        let heard = listen(Chime::phrase(true), &[0.2, 0.5]);
        let own: Vec<_> = heard.iter().filter(|(_, rings, _)| *rings).collect();
        let below: Vec<_> = heard.iter().filter(|(_, rings, _)| !*rings).collect();
        assert_eq!((own.len(), below.len()), (3, 3 + 3));
        // Промежутки те же, а последний удар всегда длинный.
        let gap = |a: &(i32, bool, bool), b: &(i32, bool, bool)| b.0 - a.0;
        assert!((gap(own[0], own[1]) - gap(below[0], below[1])).abs() <= 2);
        assert!((gap(own[1], own[2]) - gap(below[1], below[2])).abs() <= 2);
        let long: Vec<_> = below.iter().map(|hit| hit.2).collect();
        assert_eq!(long, [false, false, true, false, false, true]);
        assert_eq!(listen(Chime::phrase(false), &[]).len(), 2);
        assert_eq!(listen(Chime::call(false), &[]).len(), 3);
    }

    #[test]
    fn an_impatient_cat_is_answered_after_the_eighth_knock() {
        let taps: Vec<f64> = (1..20).map(|i| f64::from(i) * 0.1).collect();
        let heard = listen(Chime::phrase(false), &taps);
        assert_eq!(heard.iter().filter(|(_, rings, _)| *rings).count(), 8);
        assert_eq!(heard.iter().filter(|(_, rings, _)| !*rings).count(), 8);
        let mut chime = Chime::phrase(false);
        assert!(chime.listens() && !chime.is_busy());
        for _ in 0..70 {
            chime.step(DT);
        }
        assert!(!chime.listens() && chime.is_busy());
    }

    #[test]
    fn the_glowing_ground_beckons_with_the_same_knock() {
        let draw = |time: f64, is_even: bool| {
            let mut canvas = Canvas::default();
            draw_spot(&mut canvas, Vec2::new(100.0, 50.0), time, is_even);
            let Draw::Glow(_, color) = canvas.list[0] else {
                panic!("сперва рисуется свет");
            };
            (color.a, canvas.list.len())
        };
        for hit in CALL {
            let [before, after] = [-0.02, 0.02].map(|dt| draw(REST + hit.at + dt, false).0);
            assert!(before < after, "толкается на каждый удар");
        }
        let (quiet, shapes) = draw(REST - 0.1, false);
        let last = CALL[2].at + 0.3;
        assert_eq!(draw(last, false).1, shapes + DOTS as usize);
        // Ровный свет не толкается и кругов не пускает, но виден не хуже.
        let even = [0.0, last, REST - 0.1].map(|time| draw(time, true));
        assert_eq!(even, [even[0]; 3]);
        assert!(even[0].0 > quiet && even[0].1 == shapes);
    }

    #[test]
    fn a_lamp_calls_with_two_short_flashes_and_a_long_one() {
        let hear = |ticks: &[(bool, usize)]| {
            let mut blinks = Blinks::default();
            let ticks = ticks.iter();
            let ticks = ticks.flat_map(|&(lit, count)| core::iter::repeat_n(lit, count));
            ticks.filter(|&lit| blinks.hear(lit)).count()
        };
        let call = [
            (true, 5),
            (false, 5),
            (true, 5),
            (false, 5),
            (true, 10),
            (false, 5),
        ];
        assert_eq!(hear(&call), 1);
        assert_eq!(hear(&[call, call].concat()), 2);
        // Три короткие, одна короткая или слишком долгая темнота — это не позывной.
        assert_eq!(hear(&[&[(true, 5), (false, 5)], &call[..]].concat()), 0);
        assert_eq!(hear(&call[2..]), 0);
        let mut slow = call;
        slow[3].1 = 16;
        assert_eq!(hear(&slow), 0);
    }
}
