//! Сигналы звуков, отсчёт в отсчёт как в scripts/autoload/sfx.gd. Шум берётся из генераторов
//! с постоянным сидом, поэтому звук каждый раз один и тот же.

use super::Sound;
use crate::{
    math::{exp, pow, sin, sqrt},
    rng::Rng,
};
use alloc::vec::Vec;
use core::f64::consts::{PI, TAU};

/// Отсчётов в секунде. Гулу и стуку из-под земли хватает половины.
pub(super) const RATE: f64 = 22_050.0;
pub(super) const RATE_LOW: f64 = 11_025.0;
/// Медленное — лопасти, слоги, огибающие — считаем раз в столько отсчётов. 49 делит 11 025
/// нацело, поэтому у петли гула последний отрезок кончается ровно на стыке.
const CONTROL: usize = 49;

/// Место в звуке: номер отсчёта, доля пройденного и секунды от начала.
#[derive(Clone, Copy)]
struct At {
    i: usize,
    t: f64,
    s: f64,
}

fn signal(seconds: f64, rate: f64, mut draw: impl FnMut(At) -> f64) -> Vec<f32> {
    let count = (seconds * rate) as usize;
    let at = |i: usize| At {
        i,
        t: i as f64 / count as f64,
        s: i as f64 / rate,
    };
    (0..count).map(|i| draw(at(i)) as f32).collect()
}

fn lerp(from: f64, to: f64, share: f64) -> f64 {
    from + (to - from) * share
}

/// Тон, который плывёт по высоте: фаза копится от отсчёта к отсчёту.
#[derive(Default)]
struct Tone(f64);

impl Tone {
    fn turn(&mut self, pitch: f64, rate: f64) -> f64 {
        self.0 += TAU * pitch / rate;
        self.0
    }
}

/// Простой фильтр: подтягивается к отсчёту на долю `open`. Чем она меньше, тем темнее шум.
fn soften(value: &mut f64, raw: f64, open: f64) -> f64 {
    *value += (raw - *value) * open;
    *value
}

struct Noise {
    rng: Rng,
    soft: f64,
}

impl Noise {
    fn new(seed: i64) -> Self {
        Self {
            rng: Rng::new(seed),
            soft: 0.0,
        }
    }

    fn raw(&mut self) -> f64 {
        self.rng.between(-1.0, 1.0)
    }

    fn soft(&mut self, open: f64) -> f64 {
        let raw = self.raw();
        soften(&mut self.soft, raw, open)
    }

    /// Шипение: из мягкого шума вычтено столько прошлого отсчёта, низа не остаётся.
    fn hiss(&mut self, open: f64, cut: f64) -> f64 {
        let last = self.soft;
        self.soft(open) - last * cut
    }

    /// Щелчок такой силы вверх или вниз.
    fn spark(&mut self, from: f32, to: f32) -> f64 {
        let power = self.rng.between(from, to);
        if self.rng.chance(0.5) {
            power
        } else {
            -power
        }
    }
}

/// Нота, которая началась в секунду `from` и звенит, пока не погаснет.
fn ring(s: f64, from: f64, pitch: f64, fade: f64) -> f64 {
    let s = s - from;
    if s < 0.0 {
        return 0.0;
    }
    sin(TAU * pitch * s) * exp(-s * fade)
}

pub(super) fn synth(sound: Sound) -> Vec<f32> {
    match sound {
        Sound::Mine => knock(0.05, 320, 0.35, 0.6),
        Sound::Break => knock(0.22, 180, 0.7, 0.9),
        Sound::Place => knock(0.07, 420, 0.3, 0.5),
        Sound::BirdSplash => blip(310.0, 96.0, 0.11, 0.35),
        Sound::Pickup => blip(520.0, 880.0, 0.10, 0.35),
        Sound::Craft => blip(440.0, 660.0, 0.16, 0.40),
        Sound::PlaceMachine => blip(180.0, 140.0, 0.18, 0.45),
        Sound::Hit => knock(0.25, 120, 0.9, 1.0),
        Sound::Alarm => alarm(),
        Sound::Power => blip(300.0, 1200.0, 0.22, 0.30),
        Sound::Step => knock(0.04, 140, 0.25, 0.25),
        Sound::VentHum => vent_hum(),
        Sound::TurretZap => turret_zap(),
        Sound::Swarm => swarm(),
        Sound::DoppelWhisper => doppel_whisper(),
        Sound::Siren => siren(),
        Sound::CatMeow => cat_meow(),
        Sound::FireworkWhoosh => firework_whoosh(),
        Sound::FireworkPop => firework_pop(),
        Sound::SkiSwish => ski_swish(),
        Sound::SkiJump => ski_jump(),
        Sound::SkiLand => ski_land(),
        Sound::GondolaGo => gondola_go(),
        Sound::GondolaBell => gondola_bell(),
        Sound::Coin => coin(),
        Sound::Fanfare => fanfare(),
        Sound::Boing => boing(),
        Sound::LavaHiss => lava_hiss(),
        Sound::Glass => glass(),
        Sound::Fuse => fuse(),
        Sound::Blast => blast(),
        Sound::AtomRumble => atom_rumble(),
        Sound::TrexRoar => trex_roar(),
        Sound::MixSneeze => mix_sneeze(),
        Sound::KnockDing => knock_bell(0.6, 784.0, 7.0),
        Sound::KnockDong => knock_bell(1.3, 1046.5, 2.8),
        Sound::KnockDeep => knock_deep(0.4, 196.0, 10.0, false),
        Sound::KnockPurr => knock_deep(1.6, 261.6, 4.2, true),
    }
}

/// Каменный удар: мягкий шум, который быстро гаснет.
fn knock(seconds: f64, pitch: i64, decay: f64, volume: f64) -> Vec<f32> {
    let count = (seconds * RATE) as i64;
    let mut noise = Noise::new(pitch * 31 + count);
    signal(seconds, RATE, |At { t, .. }| {
        noise.soft(0.28) * pow(1.0 - t, 1.0 + decay * 4.0) * volume
    })
}

fn blip(from: f64, to: f64, seconds: f64, volume: f64) -> Vec<f32> {
    let mut tone = Tone::default();
    signal(seconds, RATE, |At { t, .. }| {
        sin(tone.turn(lerp(from, to, t), RATE)) * (sin(PI * t) * volume)
    })
}

fn alarm() -> Vec<f32> {
    signal(0.9, RATE, |At { i, t, .. }| {
        let pitch = 420.0 + sin(t * TAU * 5.0) * 180.0;
        let phase = pitch * i as f64 / RATE * TAU;
        sin(phase).signum() * 0.28 * ((t * 8.0).min(1.0) * (1.0 - t * 0.4))
    })
}

/// Гул вентиляции: низкий тон, «воп-воп» лопастей и шум воздуха. Длится ровно секунду, все
/// частоты целые — это петля без щелчка на стыке.
fn vent_hum() -> Vec<f32> {
    let mut noise = Noise::new(9101);
    let air: Vec<f64> = (0..RATE_LOW as usize).map(|_| noise.raw()).collect();
    // Хвост петли прогревает фильтр: в начале он в том же состоянии, что и в конце.
    let mut wind = 0.0;
    for &raw in &air[air.len() - 256..] {
        soften(&mut wind, raw, 0.1);
    }
    let (mut loud_hum, mut loud_air) = (0.0, 0.0);
    signal(1.0, RATE_LOW, |At { i, s, .. }| {
        if i % CONTROL == 0 {
            let throb = (0.85 + 0.15 * sin(TAU * s)) * 0.4;
            loud_hum = throb * 0.55;
            loud_air = throb * 1.6 * (0.65 + 0.35 * sin(TAU * 6.0 * s));
        }
        // 50 Гц и гармоники 100 и 150 Гц из одного синуса: 1 − 2s² = cos 2x, 3s − 4s³ = sin 3x.
        let wave = sin(TAU * 50.0 / RATE_LOW * i as f64);
        let square = wave * wave;
        let hum = wave * 0.5 + (1.0 - 2.0 * square) * 0.25 + wave * (3.0 - 4.0 * square) * 0.12;
        hum * loud_hum + soften(&mut wind, air[i], 0.1) * loud_air
    })
}

/// Сирена: два тона, вверх и вниз.
fn siren() -> Vec<f32> {
    let mut tone = Tone::default();
    signal(0.7, RATE, |At { t, .. }| {
        let pitch = lerp(520.0, 880.0, 0.5 + 0.5 * sin(t * TAU * 3.0));
        let loud = (t * 12.0).min(1.0) * (1.0 - t * 0.35);
        sin(tone.turn(pitch, RATE)) * 0.42 * loud
    })
}

/// Мяу: два коротких слога, каждый тянется вверх.
fn cat_meow() -> Vec<f32> {
    let mut tone = Tone::default();
    signal(0.28, RATE, |At { t, .. }| {
        let syllable = t * 2.0 % 1.0;
        let phase = tone.turn(lerp(520.0, 880.0, syllable), RATE);
        sin(phase) * (sin(PI * syllable) * (1.0 - t * 0.35)) * 0.55
    })
}

/// Ракета салюта взлетает: шипение поднимается и стихает.
fn firework_whoosh() -> Vec<f32> {
    let (mut noise, mut tone) = (Noise::new(5150), Tone::default());
    signal(0.55, RATE, |At { t, .. }| {
        let rush = noise.soft(lerp(0.08, 0.6, t));
        let whistle = sin(tone.turn(lerp(700.0, 1900.0, t), RATE));
        (rush * 0.7 + whistle * 0.12) * ((t * 20.0).min(1.0) * (1.0 - t) * (1.0 - t))
    })
}

/// Хлопок салюта: удар, гулкий спад и треск искр после.
fn firework_pop() -> Vec<f32> {
    let (mut noise, mut crack) = (Noise::new(4242), 0.0);
    signal(0.9, RATE, |At { t, .. }| {
        let boom = noise.soft(0.12) * exp(-t * 14.0) * 1.6;
        if t > 0.12 && noise.rng.chance(0.004 * (1.0 - t)) {
            crack = noise.spark(0.5, 1.0);
        }
        crack *= 0.82;
        boom + crack * 0.5 * (1.0 - t)
    })
}

/// Фитиль: высокое шипение с редким треском.
fn fuse() -> Vec<f32> {
    let (mut noise, mut crack) = (Noise::new(3301), 0.0);
    signal(0.42, RATE, |At { t, .. }| {
        let hiss = noise.hiss(0.55, 0.75);
        if noise.rng.chance(0.006) {
            crack = noise.spark(0.4, 0.9);
        }
        crack *= 0.7;
        (hiss * 0.32 + crack * 0.4) * ((t * 25.0).min(1.0) * (1.0 - t * 0.6))
    })
}

/// Взрыв: мягкое «бум» с гулом, который опускается и гаснет, и шорох породы.
fn blast() -> Vec<f32> {
    let (mut noise, mut rubble, mut tone) = (Noise::new(7007), 0.0, Tone::default());
    signal(1.0, RATE, |At { t, .. }| {
        let phase = tone.turn(lerp(120.0, 42.0, (t * 3.0).min(1.0)), RATE);
        let thump = sin(phase) * exp(-t * 7.0);
        let boom = noise.soft(0.09) * exp(-t * 9.0) * 1.8;
        let raw = noise.raw();
        let falls = ((t - 0.12) * 6.0).clamp(0.0, 1.0);
        let tail = soften(&mut rubble, raw, 0.4) * 0.16 * falls * (1.0 - t);
        (thump * 0.75 + boom + tail) * (t * 90.0).min(1.0)
    })
}

/// Шорох и три затухающих толчка за фронтом большого взрыва.
fn atom_rumble() -> Vec<f32> {
    let mut noise = Noise::new(21757);
    signal(0.78, RATE_LOW, |At { t, s, .. }| {
        let push = 0.5 + 0.5 * sin(TAU * 5.3 * s - PI / 2.0);
        let pulse = 0.25 + 0.75 * (push * push);
        let grain = noise.soft(0.18);
        let tone = sin(TAU * 94.0 * s) * 0.14 + sin(TAU * 212.0 * s) * 0.09;
        let loud = (s * 24.0).min(1.0) * ((1.0 - t) * (1.0 - t));
        loud * (grain * 0.44 + pulse * tone)
    })
}

/// «Ап-ЧХИ!»: голос набирает воздух всё выше, короткая тишина — и шумный выдох.
fn mix_sneeze() -> Vec<f32> {
    let (mut noise, mut tone) = (Noise::new(27029), Tone::default());
    signal(0.62, RATE, |At { s, .. }| {
        let raw = noise.raw();
        let air = soften(&mut noise.soft, raw, 0.45);
        if s < 0.24 {
            let up = s / 0.24;
            let phase = tone.turn(lerp(430.0, 820.0, up * up), RATE);
            let voice = sin(phase) * 0.7 + sin(phase * 2.0) * 0.3;
            voice * sin(PI * (up * 1.05).min(1.0)) * 0.42
        } else if s >= 0.28 {
            let out = (s - 0.28) / 0.34;
            let phase = tone.turn(lerp(900.0, 360.0, (out * 1.6).min(1.0)), RATE);
            let burst = (raw - air) * 0.75 + air * 0.5 + sin(phase) * 0.45;
            let loud = (out * 40.0).min(1.0) * pow((1.0 - out).max(0.0), 2.2);
            burst.clamp(-1.0, 1.0) * loud * 0.7
        } else {
            0.0
        }
    })
}

/// «РРРЫ!»: низкий голос с частой дрожью. Обертоны слышны и на телефоне.
fn trex_roar() -> Vec<f32> {
    let (mut noise, mut tone) = (Noise::new(26029), Tone::default());
    signal(0.85, RATE, |At { t, s, .. }| {
        let phase = tone.turn(74.0 + 58.0 * sin(PI * pow(t, 0.7)), RATE);
        let breath = noise.soft(0.22);
        let voice = sin(phase) * 0.6
            + sin(phase * 2.0) * 0.4
            + sin(phase * 3.0) * 0.32
            + sin(phase * 5.0) * 0.2;
        let roll = 0.55 + 0.45 * sin(TAU * 27.0 * s);
        let loud = (t * 14.0).min(1.0) * pow(1.0 - t, 0.8);
        ((voice + breath * 0.7) * 1.3).clamp(-1.0, 1.0) * roll * loud * 0.62
    })
}

/// Снег под лыжами: мягкое «ш-ш».
fn ski_swish() -> Vec<f32> {
    let mut noise = Noise::new(7711);
    signal(0.26, RATE, |At { t, .. }| {
        noise.hiss(0.35, 0.6) * ((t * 12.0).min(1.0) * pow(1.0 - t, 1.6)) * 0.55
    })
}

/// Трамплин: свист вверх и снег, срывающийся с края.
fn ski_jump() -> Vec<f32> {
    let (mut noise, mut tone) = (Noise::new(9090), Tone::default());
    signal(0.6, RATE, |At { t, .. }| {
        let whistle = sin(tone.turn(lerp(320.0, 980.0, t * t), RATE));
        let snow = noise.soft(lerp(0.5, 0.15, t));
        (whistle * 0.35 + snow * 0.3 * (1.0 - t)) * ((t * 10.0).min(1.0) * (1.0 - t))
    })
}

/// Посадка в снег: низкий шлепок и рассыпающийся снег.
fn ski_land() -> Vec<f32> {
    let (mut noise, mut tone) = (Noise::new(3131), Tone::default());
    signal(0.32, RATE, |At { t, .. }| {
        let snow = noise.soft(0.2);
        let slap = sin(tone.turn(lerp(140.0, 60.0, t), RATE));
        slap * exp(-t * 9.0) * 0.6 + snow * exp(-t * 5.0) * 0.5
    })
}

/// Отскок от резины: «бойнг» дрожит, как пружина.
fn boing() -> Vec<f32> {
    let mut tone = Tone::default();
    signal(0.3, RATE, |At { t, s, .. }| {
        let rise = 250.0 * (1.0 - exp(-t * 7.0));
        let shake = sin(TAU * 26.0 * s) * 46.0 * (1.0 - t);
        let phase = tone.turn(170.0 + rise + shake, RATE);
        let loud = (t * 40.0).min(1.0) * exp(-t * 4.2);
        (sin(phase) * 0.55 + sin(phase * 2.0) * 0.16) * loud
    })
}

/// Лава остыла: хлопок пара и шипение, которое глохнет и темнеет.
fn lava_hiss() -> Vec<f32> {
    let mut noise = Noise::new(5150);
    signal(0.6, RATE, |At { t, .. }| {
        let hiss = noise.hiss(lerp(0.5, 0.2, t), 0.6);
        let pop = exp(-t * 60.0) * 0.5;
        let bubbles = 0.85 + 0.15 * sin(t * 95.0);
        let tail = (t * 40.0).min(1.0) * pow(1.0 - t, 2.2) * bubbles;
        hiss * (pop + tail) * 0.8
    })
}

/// Склянка разбилась: три звона осколков и плеск воды чуть позже.
fn glass() -> Vec<f32> {
    let mut noise = Noise::new(2718);
    signal(0.4, RATE, |At { t, s, .. }| {
        let shards = [(0.0, 3520.0), (0.025, 4186.0), (0.06, 2960.0)];
        let shards = shards.map(|(from, pitch)| ring(s, from, pitch, 38.0) * 0.22);
        let splash = (t * 12.0).min(1.0) * ((1.0 - t) * (1.0 - t)) * 0.45;
        shards.iter().sum::<f64>() + noise.soft(0.18) * splash
    })
}

/// Гондола трогается: щелчок зажима и гул мотора, набирающего ход.
fn gondola_go() -> Vec<f32> {
    let mut tone = Tone::default();
    signal(0.9, RATE, |At { t, s, .. }| {
        let turns = tone.turn(lerp(55.0, 110.0, (t * 1.6).min(1.0)), RATE) / TAU;
        // Пила от −1 до 1: дробная часть оборота, считая от его середины.
        let saw = 2.0 * (turns - f64::from(crate::math::floor(turns + 0.5)));
        let hum = saw * 0.3 * (t * 4.0).min(1.0) * (1.0 - t);
        let clank = if t < 0.06 {
            sin(TAU * 1600.0 * s) * (1.0 - t / 0.06) * 0.5
        } else {
            0.0
        };
        hum + clank
    })
}

/// Станция: «динь-дон».
fn gondola_bell() -> Vec<f32> {
    signal(1.1, RATE, |At { s, .. }| {
        let bell = |from: f64, pitch: f64| {
            let over = ring(s, from, pitch * 2.01, 4.5);
            (ring(s, from, pitch, 4.5) + 0.35 * over) * 0.32
        };
        bell(0.0, 988.0) + bell(0.42, 784.0)
    })
}

/// Колокольчик двора: одна чистая нота, по ней слышно ритм.
fn knock_bell(seconds: f64, pitch: f64, fade: f64) -> Vec<f32> {
    signal(seconds, RATE, |At { t, s, .. }| {
        let voice = sin(TAU * pitch * s) * 0.42
            + ring(s, 0.0, pitch * 2.0, 5.0) * 0.16
            + ring(s, 0.0, pitch * 3.01, 11.0) * 0.12;
        voice * exp(-s * fade) * (s * 500.0).min(1.0) * (12.0 * (1.0 - t)).min(1.0)
    })
}

/// Удар снизу, сквозь землю: «тук» с призвуками, которые сыграет и динамик телефона. У длинного
/// в хвосте тихое мурлыканье — 24 толчка в секунду.
fn knock_deep(seconds: f64, pitch: f64, fade: f64, purrs: bool) -> Vec<f32> {
    let (mut noise, mut tone) = (Noise::new(1207), Tone::default());
    signal(seconds, RATE_LOW, |At { t, s, .. }| {
        let phase = tone.turn(pitch * (1.0 + 0.3 * exp(-s * 45.0)), RATE_LOW);
        let soft = noise.soft(0.14);
        let mut voice = (sin(phase) * 0.40 + sin(phase * 0.5) * 0.22) * exp(-s * fade)
            + soft * exp(-s * 38.0) * 0.5
            + sin(phase * 2.4) * exp(-s * 24.0) * 0.30
            + sin(phase * 4.1) * exp(-s * 40.0) * 0.16;
        if purrs {
            let push = sin(TAU * 24.0 * s).max(0.0);
            let swell = sin(PI * ((s - 0.25) / 1.25).clamp(0.0, 1.0));
            let hum = 0.7 * sin(TAU * 98.0 * s)
                + 0.8 * sin(TAU * 196.0 * s)
                + 0.7 * sin(TAU * 392.0 * s)
                + 0.4 * sin(TAU * 588.0 * s);
            voice += (hum * 0.12 + soft * 0.45) * push * push * swell;
        }
        voice * (s * 160.0).min(1.0) * (12.0 * (1.0 - t)).min(1.0)
    })
}

/// Касса: две монетки и звонок.
fn coin() -> Vec<f32> {
    signal(0.45, RATE, |At { s, .. }| {
        ring(s, 0.0, 1319.0, 9.0) * 0.35 + ring(s, 0.09, 1976.0, 9.0) * 0.35
    })
}

/// Новый рекорд: три ноты вверх, последняя длинная.
fn fanfare() -> Vec<f32> {
    signal(1.15, RATE, |At { s, .. }| {
        let note = |(from, seconds, pitch): (f64, f64, f64)| {
            let s = s - from;
            if !(0.0..=seconds).contains(&s) {
                return 0.0;
            }
            let brass = if sin(TAU * pitch * s) >= 0.0 {
                0.18
            } else {
                -0.18
            };
            let loud = (s * 60.0).min(1.0) * pow(1.0 - s / seconds, 0.6);
            (brass + sin(TAU * pitch * 2.0 * s) * 0.1) * loud
        };
        let notes = [(0.0, 0.14, 523.0), (0.15, 0.14, 659.0), (0.30, 0.8, 784.0)];
        notes.map(note).iter().sum()
    })
}

/// Разряд турели: писк, быстро падающий вниз, и треск искр.
fn turret_zap() -> Vec<f32> {
    let (mut noise, mut tone, mut crack) = (Noise::new(7303), Tone::default(), 0.0);
    signal(0.16, RATE, |At { t, .. }| {
        let phase = tone.turn(lerp(2400.0, 260.0, sqrt(t)), RATE);
        if noise.rng.chance(0.08) {
            crack = noise.raw();
        }
        crack *= 0.6;
        let left = 1.0 - t;
        let loud = left * left * left * (t * 80.0).min(1.0);
        (sin(phase).signum() * 0.45 + crack * 0.5) * loud * 0.9
    })
}

/// Стрёкот стаи: у трёх «насекомых» свой тон и свой ритм щелчков, и ритм плывёт.
fn swarm() -> Vec<f32> {
    // Ритм в герцах, насколько быстро он плывёт, высота тона и начало.
    const INSECTS: [(f64, f64, f64, f64); 3] = [
        (34.0, 1.3, 3100.0, 0.0),
        (41.0, 2.0, 3900.0, 1.7),
        (29.0, 2.7, 4700.0, 3.9),
    ];
    let mut beats = INSECTS.map(|(.., start)| start);
    let mut speeds = [0.0; 3];
    let mut loud = 0.0;
    signal(0.4, RATE, |At { i, t, s }| {
        if i % CONTROL == 0 {
            speeds = INSECTS.map(|(rhythm, drift, ..)| {
                TAU * rhythm * (1.0 + 0.08 * sin(TAU * drift * s)) / RATE
            });
            loud = sin(PI * t) * 0.3;
        }
        let mut sum = 0.0;
        for ((beat, speed), (_, _, pitch, _)) in beats.iter_mut().zip(speeds).zip(INSECTS) {
            *beat += speed;
            // Щелчок — верхушка синуса в шестой степени.
            let top = sin(*beat).max(0.0);
            if top > 0.0 {
                let cube = top * top * top;
                sum += sin(TAU * pitch / RATE * i as f64) * cube * cube;
            }
        }
        sum * loud
    })
}

/// Шёпот двойника: шум «слогами» и еле слышный сползающий тон.
fn doppel_whisper() -> Vec<f32> {
    let (mut noise, mut dark, mut tone) = (Noise::new(6661), 0.0, Tone::default());
    let (mut band, mut hiss, mut hum, mut pitch) = (0.0, 0.0, 0.0, 0.0);
    signal(0.9, RATE, |At { i, t, .. }| {
        if i % CONTROL == 0 {
            // Слоги идут неровно, 3,6 в секунду. «С» слышно только на пике слога.
            let syllable = 0.5 + 0.5 * sin(TAU * (3.6 * t + 0.15 * sin(TAU * 1.4 * t)));
            let square = syllable * syllable;
            let loud = (t / 0.15).min(1.0) * ((1.0 - t) / 0.3).min(1.0);
            band = 0.55 * syllable * loud;
            hiss = 0.18 * square * square * loud;
            hum = 0.05 * loud;
            pitch = lerp(170.0, 140.0, t);
        }
        let raw = noise.raw();
        let bright = soften(&mut noise.soft, raw, 0.45);
        let dark = soften(&mut dark, raw, 0.07);
        (bright - dark) * band + (raw - bright) * hiss + sin(tone.turn(pitch, RATE)) * hum
    })
}
