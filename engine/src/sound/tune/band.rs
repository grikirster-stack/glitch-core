//! Оркестр музыки имён: превращает ноты в отсчёты. Каждая нота — несколько затухающих волн, а следующий отсчёт волны
//! получается из двух прошлых, поэтому и дюжина нот разом телефону почти ничего не стоит. Последним идёт зал: его отзвук
//! склеивает ноты в песню.

use super::{Note, Tune, Voice};
use crate::{
    math::{cos, exp, move_toward, sin, sqrt},
    sound::mixer::STEP,
};
use alloc::{vec, vec::Vec};
use core::f64::consts::{FRAC_PI_4, TAU};

/// Общая громкость оркестра рядом со звуками игры.
const LEVEL: f64 = 0.5;
/// За столько секунд песня смолкает, приглушается перед звуком игры и возвращается после него.
const HUSH: f64 = 0.9;
const DUCK: f64 = 0.2;
const RETURN: f64 = 1.6;
/// Во столько раз она тише, пока звучит важное.
const UNDER: f64 = 0.22;
/// Больше нот разом не звучит: самая старая уступает.
const RINGS: usize = 40;
/// Тише этого отзвука уже не слышно.
const SILENCE: f32 = 1e-5;
/// Высота, для которой записано затухание: ноты выше гаснут быстрее.
const MIDDLE: f64 = 523.25;
/// Мурлыкают толчками, столько раз в секунду.
const PURR: f64 = 24.0;
/// Насколько расстроены левый и правый голос долгого аккорда: так он дышит.
const DETUNE: f64 = 0.0016;

/// Голос инструмента: волны (во сколько раз выше ноты, громкость, затухание) и за сколько секунд нота вступает и смолкает.
struct Timbre {
    waves: &'static [(f64, f64, f64)],
    rise: f64,
    fall: f64,
}

const fn timbre(voice: Voice) -> Timbre {
    match voice {
        Voice::Bell => Timbre {
            waves: &[
                (1.0, 1.0, 2.2),
                (2.0, 0.3, 3.8),
                (3.01, 0.14, 7.0),
                (4.1, 0.05, 12.0),
            ],
            rise: 0.003,
            fall: 0.3,
        },
        Voice::Harp => Timbre {
            waves: &[
                (1.0, 1.0, 3.0),
                (2.0, 0.34, 5.0),
                (3.0, 0.14, 8.0),
                (4.0, 0.06, 12.0),
            ],
            rise: 0.004,
            fall: 0.15,
        },
        Voice::Bass => Timbre {
            waves: &[(1.0, 1.0, 1.2), (2.0, 0.42, 2.0), (3.0, 0.16, 3.2)],
            rise: 0.014,
            fall: 0.25,
        },
        Voice::Pad => Timbre {
            waves: &[(1.0, 1.0, 0.0), (2.0, 0.28, 0.0), (3.0, 0.09, 0.0)],
            rise: 0.6,
            fall: 0.9,
        },
        Voice::Purr => Timbre {
            waves: &[
                (1.0, 0.7, 0.0),
                (2.0, 0.8, 0.0),
                (4.0, 0.7, 0.0),
                (6.0, 0.4, 0.0),
            ],
            rise: 0.8,
            fall: 0.9,
        },
    }
}

/// Затухающая волна: `x[n] = 2r·cos ω·x[n−1] − r²·x[n−2]`.
#[derive(Clone, Copy, Default)]
struct Wave {
    turn: f64,
    shrink: f64,
    now: f64,
    last: f64,
    ears: [f64; 2],
}

impl Wave {
    fn new(pitch: f64, fade: f64, rate: f64, ears: [f64; 2]) -> Self {
        let angle = TAU * pitch / rate;
        let left = exp(-fade / rate);
        // Косинус маленького угла точнее считать через синус половины.
        let half = sin(angle / 2.0);
        Self {
            turn: 2.0 * left * (1.0 - 2.0 * half * half),
            shrink: left * left,
            now: 0.0,
            last: -sin(angle) / left,
            ears,
        }
    }

    fn next(&mut self) -> f64 {
        let value = self.now;
        self.now = self.turn * value - self.shrink * self.last;
        self.last = value;
        value
    }
}

/// Плавный вход: от нуля до единицы без угла в начале и в конце.
fn ease(share: f64) -> f64 {
    let share = share.clamp(0.0, 1.0);
    share * share * (3.0 - 2.0 * share)
}

/// Нота, которая звучит.
struct Ring {
    waves: [Wave; 6],
    count: usize,
    /// Толчки мурлыканья.
    push: Option<Wave>,
    /// Сколько отсчётов прошло, а до вступления — сколько ещё ждать, со знаком минус.
    passed: i64,
    rise: f64,
    end: f64,
    fall: f64,
}

impl Ring {
    fn new(note: &Note, wait: usize, rate: f64) -> Self {
        let Timbre { waves, rise, fall } = timbre(note.voice);
        let turn = (f64::from(note.side) + 1.0) * FRAC_PI_4;
        let near = [cos(turn), sin(turn)];
        let mut ring = Self {
            waves: [Wave::default(); 6],
            count: 0,
            push: None,
            passed: -(wait as i64),
            rise: rise * rate,
            end: (note.long + fall) * rate,
            fall: fall * rate,
        };
        let quick = sqrt(note.pitch / MIDDLE);
        for &(ratio, power, fade) in waves {
            let pitch = note.pitch * ratio;
            let power = power * f64::from(note.power);
            let mut add = |pitch: f64, ears: [f64; 2]| {
                ring.waves[ring.count] =
                    Wave::new(pitch, fade * quick, rate, ears.map(|ear| ear * power));
                ring.count += 1;
            };
            if note.voice == Voice::Pad {
                add(pitch * (1.0 - DETUNE), [1.0, 0.3]);
                add(pitch * (1.0 + DETUNE), [0.3, 1.0]);
            } else {
                add(pitch, near);
            }
        }
        ring.push = (note.voice == Voice::Purr).then(|| Wave::new(PURR, 0.0, rate, [0.0; 2]));
        ring
    }

    fn play(&mut self, out: &mut [[f32; 2]; STEP]) {
        for pair in out {
            if self.passed >= 0 {
                let time = self.passed as f64;
                let mut loud = ease(time / self.rise) * ease((self.end - time) / self.fall);
                if let Some(push) = &mut self.push {
                    loud *= push.next().max(0.0);
                }
                let mut sum = [0.0; 2];
                for wave in &mut self.waves[..self.count] {
                    let value = wave.next();
                    sum[0] += value * wave.ears[0];
                    sum[1] += value * wave.ears[1];
                }
                pair[0] += (sum[0] * loud) as f32;
                pair[1] += (sum[1] * loud) as f32;
            }
            self.passed += 1;
        }
    }

    /// Ноту отпустили раньше срока: она гаснет, а не щёлкает.
    fn let_go(&mut self) {
        self.end = self.end.min(self.passed as f64 + self.fall);
    }

    fn is_over(&self) -> bool {
        self.passed as f64 >= self.end
    }
}

/// Кольцо отсчётов: что вошло, выйдет через всю его длину.
struct Loop {
    values: Vec<f32>,
    at: usize,
    /// Насколько стены глушат верх.
    soft: f32,
}

impl Loop {
    fn new(long: usize, rate: f64) -> Self {
        let long = (long as f64 * rate / 44_100.0) as usize;
        Self {
            values: vec![0.0; long.max(1)],
            at: 0,
            soft: 0.0,
        }
    }

    fn turn(&mut self, value: f32) {
        self.values[self.at] = value;
        self.at = (self.at + 1) % self.values.len();
    }

    /// Эхо ходит по кругу и с каждым разом тише и глуше.
    fn echo(&mut self, input: f32) -> f32 {
        let output = self.values[self.at];
        self.soft += (output - self.soft) * 0.7;
        self.turn(input + self.soft * 0.86);
        output
    }

    /// Рассыпает эхо, не меняя его окраски.
    fn scatter(&mut self, input: f32) -> f32 {
        let output = self.values[self.at];
        self.turn(input + output * 0.5);
        output - input
    }
}

/// Зал: по четыре эха и два рассеивателя на каждое ухо (схема Шрёдера). Справа стены чуть дальше, оттого он и широкий.
struct Hall {
    ears: [([Loop; 4], [Loop; 2]); 2],
}

impl Hall {
    fn new(rate: f64) -> Self {
        let ear = |far: usize| {
            let walls = [1116, 1277, 1422, 1617].map(|long| Loop::new(long + far, rate));
            let dust = [556, 225].map(|long| Loop::new(long + far, rate));
            (walls, dust)
        };
        Self {
            ears: [ear(0), ear(23)],
        }
    }

    fn next(&mut self, input: f32) -> [f32; 2] {
        let input = input * 0.08;
        self.ears.each_mut().map(|(walls, dust)| {
            let sound = walls.iter_mut().map(|wall| wall.echo(input)).sum();
            dust.iter_mut()
                .fold(sound, |sound, grain| grain.scatter(sound))
        })
    }
}

/// Вся песня одним куском, моно: её отправляют другу. Самое громкое место — почти в полную силу.
pub fn record(tune: &Tune, rate: u32) -> Vec<i16> {
    let mut band = Band::new(rate.into());
    band.play(tune.notes.clone());
    let steps = (tune.long * f64::from(rate)) as usize / STEP;
    let mut sound = Vec::with_capacity(steps * STEP);
    for _ in 0..steps {
        let mut out = [[0.0; 2]; STEP];
        band.mix(&mut out);
        sound.extend(out.map(|[left, right]| (left + right) * 0.5));
    }
    let top = sound
        .iter()
        .fold(0.0_f32, |top, value| top.max(value.abs()));
    let loud = 0.8 * f32::from(i16::MAX) / top.max(1e-3);
    sound
        .into_iter()
        .map(|value| (value * loud) as i16)
        .collect()
}

pub struct Band {
    rate: f64,
    /// Ноты песни, которые ещё впереди, с конца, и сколько отсчётов она уже идёт.
    ahead: Vec<Note>,
    clock: u64,
    rings: Vec<Ring>,
    hall: Hall,
    /// Громкость сейчас и та, к которой она идёт.
    loud: f64,
    is_hushed: bool,
    /// Столько отсчётов ещё звучит важное.
    under: u64,
    /// Отзвук уже не слышен.
    is_still: bool,
}

impl Band {
    pub(in crate::sound) fn new(rate: f64) -> Self {
        Self {
            rate,
            ahead: Vec::new(),
            clock: 0,
            rings: Vec::with_capacity(RINGS),
            hall: Hall::new(rate),
            loud: 1.0,
            is_hushed: false,
            under: 0,
            is_still: true,
        }
    }

    /// Начать песню. Ноты прежней догорают под неё, а если она уже смолкала — обрываются.
    pub fn play(&mut self, mut notes: Vec<Note>) {
        notes.reverse();
        if self.is_hushed {
            self.rings.clear();
        }
        self.rings.retain(|ring| ring.passed > 0);
        self.rings.iter_mut().for_each(Ring::let_go);
        (self.ahead, self.clock, self.loud, self.under) = (notes, 0, 1.0, 0);
        (self.is_hushed, self.is_still) = (false, false);
    }

    /// Песня смолкает, и ждать от неё больше нечего.
    pub fn hush(&mut self) {
        self.is_hushed = true;
    }

    /// Песня отступает: столько секунд звучит важное.
    pub fn yield_for(&mut self, seconds: f64) {
        self.under = self.under.max((seconds * self.rate) as u64);
    }

    fn rest(&mut self) {
        self.ahead.clear();
        self.rings.clear();
        self.hall = Hall::new(self.rate);
        (self.clock, self.loud, self.under) = (0, 1.0, 0);
        (self.is_hushed, self.is_still) = (false, true);
    }

    /// Прибавить песню к звукам игры.
    pub(in crate::sound) fn mix(&mut self, out: &mut [[f32; 2]; STEP]) {
        if self.is_still {
            return;
        }
        self.call_in();
        let mut dry = [[0.0; 2]; STEP];
        self.rings.iter_mut().for_each(|ring| ring.play(&mut dry));
        self.rings.retain(|ring| !ring.is_over());
        let (goal, seconds) = match (self.is_hushed, self.under > 0) {
            (true, _) => (0.0, HUSH),
            (_, true) => (UNDER, DUCK),
            _ => (1.0, RETURN),
        };
        let step = 1.0 / (seconds * self.rate);
        let mut heard = 0.0_f32;
        for (pair, dry) in out.iter_mut().zip(dry) {
            let wet = self.hall.next((dry[0] + dry[1]) * 0.5);
            self.loud = move_toward(self.loud, goal, step);
            let loud = (self.loud * LEVEL) as f32;
            for ear in 0..2 {
                let value = dry[ear] + wet[ear];
                heard = heard.max(value.abs());
                pair[ear] += value * loud;
            }
        }
        self.clock += STEP as u64;
        self.under = self.under.saturating_sub(STEP as u64);
        let is_sung = self.ahead.is_empty() && self.rings.is_empty() && heard < SILENCE;
        if is_sung || self.is_hushed && self.loud == 0.0 {
            self.rest();
        }
    }

    /// Вступают ноты, чьё время — в этом шаге.
    fn call_in(&mut self) {
        let end = self.clock + STEP as u64;
        while let Some(note) = self.ahead.last() {
            let at = (note.at * self.rate) as u64;
            if at >= end {
                break;
            }
            let wait = at.saturating_sub(self.clock) as usize;
            if self.rings.len() == RINGS {
                self.rings.remove(0);
            }
            self.rings.push(Ring::new(note, wait, self.rate));
            self.ahead.pop();
        }
    }
}
