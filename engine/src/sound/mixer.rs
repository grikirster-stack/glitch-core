//! Голоса игры и их смесь: пары отсчётов для динамиков. Кому достаётся голос — из
//! scripts/autoload/sfx.gd, громкость, сторона и высота — как их считает `AudioServer` Godot 4.7.2.

use super::{tune::band::Band, Cue, Sound};
use crate::{
    math::{exp, Vec2},
    rng::Rng,
    state::State,
};
use alloc::{boxed::Box, collections::BTreeMap, vec::Vec};

/// Столько пар отсчётов готовится за раз.
pub const STEP: usize = 512;
/// Смесь отстаёт от звука на столько пар: на них сглаживается обрыв.
const AHEAD: usize = 64;
/// Проигрывателей без места в мире, с местом и для гула вентиляции.
const PLAIN: usize = 12;
const PLACED: usize = 6;
const HUMS: usize = 4;
/// Дальше этого от середины экрана не слышно, пиксели мира.
pub const HEARING: f64 = 720.0;
/// Насколько звук у края экрана уходит в ближнее ухо.
const PAN: f32 = 0.25;
/// Децибелы уровней «Звук» из настроек: выключен, тихо, средне, громко.
const LEVELS: [Option<f32>; 4] = [None, Some(-18.0), Some(-8.0), Some(0.0)];
/// Доля звука в 65 536-х частях отсчёта.
const FRACTION: u32 = 16;

/// Гул из вентиляции: кто-то идёт. Номер у каждого свой, по нему отличаются тон и начало петли.
#[derive(Clone, Copy, Debug, PartialEq, State)]
pub struct Hum {
    pub id: u32,
    pub at: Vec2,
    pub volume: f32,
}

fn linear(decibels: f32) -> f32 {
    exp(f64::from(decibels * 0.115_129_255)) as f32
}

struct Voice {
    sound: Sound,
    /// Проигрыватель. Новый звук на нём обрывает прежний.
    slot: usize,
    /// Номер гула, у прочих звуков ноль.
    hum: u32,
    at: Option<Vec2>,
    power: f32,
    /// С какого отсчёта звук начался, сколько их проходит за отсчёт смеси и сколько уже прошло.
    first: usize,
    speed: u64,
    passed: u64,
    ahead: [f32; AHEAD],
    /// Громкость в левом и правом ухе на прошлом шаге. Новый голос вступает сразу в полную силу.
    before: Option<[f32; 2]>,
    /// Доиграл или обрывается: этот шаг последний.
    over: bool,
}

impl Voice {
    /// Громкость в каждом ухе, если слушать из середины экрана такой ширины.
    fn volume(&self, ear: Vec2, width: f32) -> [f32; 2] {
        let Some(at) = self.at else {
            return [self.power; 2];
        };
        let away = ear.distance_to(at) as f32 / HEARING as f32;
        if away > 1.0 {
            return [0.0; 2];
        }
        let power = (1.0 - away) * self.power;
        let right = 0.5 + ((at.x - ear.x) / width).clamp(-1.0, 1.0) * PAN;
        [(1.0 - right) * power, right * power]
    }

    /// Отсчёт звука. После конца — тишина, а гул идёт по кругу.
    fn sample(&self, samples: &[i16], i: usize) -> f32 {
        let i = self.first + i;
        let i = if self.sound.is_looped() {
            i % samples.len()
        } else {
            i
        };
        let value = samples.get(i).copied().unwrap_or(0);
        (f64::from(value) / 32_767.0) as f32
    }

    /// Следующий отсчёт смеси: кубическая кривая через четыре соседних отсчёта звука.
    fn curve(&self, samples: &[i16]) -> f32 {
        let last = (self.passed >> FRACTION) as usize;
        let [y0, y1, y2, y3] = [3, 2, 1, 0].map(|back| {
            let i = last.checked_sub(back);
            i.map_or(0.0, |i| self.sample(samples, i))
        });
        let part = 1 << FRACTION;
        let mu = (self.passed % part) as f32 / part as f32;
        let square = mu * mu;
        let h11 = square * (mu - 1.0);
        let z = square - h11;
        let (h01, h10) = (z - h11, mu - z);
        y1 + (y2 - y1) * h01 + ((y2 - y0) * h10 + (y3 - y1) * h11) * 0.5
    }

    /// Шаг звука. Последние отсчёты гаснут, чтобы обрыв не щёлкнул.
    fn play(&mut self, samples: &[i16]) -> [f32; AHEAD + STEP] {
        let mut wave = [0.0; AHEAD + STEP];
        wave[..AHEAD].copy_from_slice(&self.ahead);
        // Godot подаёт звук окнами по 128 отсчётов и в последнем спешит закончить на четыре.
        let end = samples.len() - (samples.len() % 128).min(4);
        let mut mixed = STEP;
        for i in 0..STEP {
            let done = (self.passed >> FRACTION) as usize >= end;
            if done && !self.sound.is_looped() {
                mixed = mixed.min(i);
            }
            wave[AHEAD + i] = self.curve(samples);
            self.passed += self.speed;
        }
        let mut fade = 1.0;
        for value in &mut wave[mixed..STEP] {
            fade *= 0.94;
            *value *= fade;
        }
        self.over |= mixed < STEP;
        self.ahead.copy_from_slice(&wave[STEP..]);
        wave
    }
}

pub struct Mixer {
    rate: f64,
    /// Готовые звуки. Пустой ещё не понадобился.
    bank: Box<[Vec<i16>]>,
    voices: Vec<Voice>,
    /// Следующий проигрыватель без места и с местом.
    next: [usize; 2],
    /// Когда каждый звук играли в прошлый раз, миллисекунды. У нот — каждую высоту, в сотых.
    last: BTreeMap<(usize, i32), u64>,
    ear: Vec2,
    width: f32,
    level: usize,
    /// Насколько громкой была прошлая порция. Уровень меняется и посреди звука: под голос, который читает вслух.
    loud: Option<f32>,
    /// Случай для высоты: два удара подряд звучат чуть по-разному.
    rng: Rng,
    /// Музыка имён. На Godot её нет, и пока песню не начали, смесь та же.
    pub band: Band,
}

impl Mixer {
    /// Микшер для динамиков, которым нужно столько пар отсчётов в секунду.
    pub fn new(rate: f64) -> Self {
        Self {
            rate,
            bank: Sound::ALL.map(|_| Vec::new()).into(),
            voices: Vec::new(),
            next: [0; 2],
            last: BTreeMap::new(),
            ear: Vec2::default(),
            width: 1.0,
            level: LEVELS.len() - 1,
            loud: None,
            rng: Rng::new(0),
            band: Band::new(rate),
        }
    }

    /// Приготовить заранее ещё один звук.
    pub fn warm(&mut self) {
        let mut left = Sound::ALL.into_iter();
        let next = left.find(|&sound| self.bank[sound as usize].is_empty());
        if let Some(sound) = next {
            self.prepare(sound);
        }
    }

    fn prepare(&mut self, sound: Sound) {
        let samples = &mut self.bank[sound as usize];
        if samples.is_empty() {
            *samples = sound.samples();
        }
    }

    /// Уровень «Звук» из настроек, 0–3.
    pub fn set_level(&mut self, level: u8) {
        self.level = usize::from(level).min(LEVELS.len() - 1);
    }

    /// Слушаем из середины экрана, а видно мир на столько пикселей в ширину.
    pub fn listen(&mut self, ear: Vec2, width: f64) {
        (self.ear, self.width) = (ear, width as f32);
    }

    /// Сыграть звук. `false` — отсюда его не слышно или он только что звучал.
    pub fn play(&mut self, cue: Cue, now: u64) -> bool {
        let heard = |at| self.ear.distance_to(at) <= HEARING;
        if !cue.at.is_none_or(heard) {
            return false;
        }
        let pitch = self.rng.range(cue.pitch.low, cue.pitch.high);
        let note = if cue.sound.is_tuned() {
            (pitch * 100.0 + 0.5) as i32
        } else {
            0
        };
        let key = (cue.sound as usize, note);
        let last = self.last.get(&key);
        if last.is_some_and(|last| now - last < cue.sound.gap()) {
            return false;
        }
        self.last.insert(key, now);
        let (pool, first, count) = match cue.at {
            None => (0, 0, PLAIN),
            Some(_) => (1, PLAIN, PLACED),
        };
        let slot = first + self.next[pool];
        self.next[pool] = (self.next[pool] + 1) % count;
        self.start(slot, cue, pitch, 0, 0);
        true
    }

    fn start(&mut self, slot: usize, cue: Cue, pitch: f32, hum: u32, first: usize) {
        self.stop(slot);
        self.prepare(cue.sound);
        let rate = cue.sound.rate() as f32 * pitch;
        self.voices.push(Voice {
            sound: cue.sound,
            slot,
            hum,
            at: cue.at,
            power: linear(cue.volume),
            first,
            speed: (f64::from(rate) / self.rate * f64::from(1 << FRACTION)) as u64,
            passed: 0,
            ahead: [0.0; AHEAD],
            before: None,
            over: false,
        });
    }

    fn stop(&mut self, slot: usize) {
        let mut voices = self.voices.iter_mut();
        if let Some(voice) = voices.find(|voice| voice.slot == slot && !voice.over) {
            voice.over = true;
        }
    }

    /// Где сейчас гудит вентиляция. Звучат ближайшие; те, что уже звучат, не начинают заново.
    pub fn set_hums(&mut self, hums: &[Hum]) {
        let away = |hum: &Hum| self.ear.distance_to(hum.at);
        let mut near: Vec<_> = hums.iter().filter(|hum| away(hum) <= HEARING).collect();
        near.sort_by(|a, b| away(a).total_cmp(&away(b)).then(a.id.cmp(&b.id)));
        near.truncate(HUMS);
        for voice in self.voices.iter_mut().filter(|voice| voice.hum != 0) {
            match near.iter().position(|hum| hum.id == voice.hum) {
                Some(i) if !voice.over => voice.at = Some(near.remove(i).at),
                _ => voice.over = true,
            }
        }
        for hum in near {
            let first = PLAIN + PLACED;
            let busy = |slot: usize| {
                let mut voices = self.voices.iter();
                voices.any(|voice| voice.slot == slot && !voice.over)
            };
            let Some(slot) = (first..first + HUMS).find(|&slot| !busy(slot)) else {
                break;
            };
            // Две вентиляции рядом не сливаются в один гул: тон чуть другой, начало тоже.
            let id = f64::from(hum.id);
            let detune = (id % 5.0 - 2.0) * 0.012;
            let first = f64::from((id * 0.37) as f32) * Sound::VentHum.rate();
            let cue = Cue {
                sound: Sound::VentHum,
                at: Some(hum.at),
                volume: hum.volume,
                pitch: (1.0 + detune).into(),
            };
            self.start(slot, cue, cue.pitch.low, hum.id, first as usize);
        }
    }

    /// Следующие пары отсчётов, левый и правый канал.
    pub fn mix(&mut self) -> [[f32; 2]; STEP] {
        let mut out = [[0.0; 2]; STEP];
        for voice in &mut self.voices {
            let volume = if voice.over {
                [0.0; 2]
            } else {
                voice.volume(self.ear, self.width)
            };
            let before = voice.before.replace(volume).unwrap_or(volume);
            let wave = voice.play(&self.bank[voice.sound as usize]);
            for (i, (pair, value)) in out.iter_mut().zip(wave).enumerate() {
                // Громкость доходит до новой за весь шаг, без щелчка.
                let share = i as f32 / STEP as f32;
                for ear in 0..2 {
                    pair[ear] += (volume[ear] * share + (1.0 - share) * before[ear]) * value;
                }
            }
        }
        self.voices.retain(|voice| !voice.over);
        self.band.mix(&mut out);
        let loud = LEVELS[self.level].map_or(0.0, linear);
        let before = self.loud.replace(loud).unwrap_or(loud);
        for (i, pair) in out.iter_mut().enumerate() {
            let share = i as f32 / STEP as f32;
            let loud = before + (loud - before) * share;
            *pair = pair.map(|value| value * loud);
        }
        out
    }
}
