//! Сверка звука со свежей записью tools/sound_reference.gd: готовые звуки и смесь голосов.
mod common;

use common::Recording;
use mur_glitch_core::{
    math::Vec2,
    sound::{
        mixer::{Hum, Mixer, STEP},
        Cue, Sound,
    },
};

/// Смесь считают в f32, последние биты могут разойтись. Динамику отсчёт 16-битный, это 3e-5.
const CLOSE: f32 = 1e-6;

/// `VentHum` → `vent_hum`: так звук зовут в игре.
fn name(sound: Sound) -> String {
    let mut name = String::new();
    for letter in format!("{sound:?}").chars() {
        if letter.is_uppercase() && !name.is_empty() {
            name.push('_');
        }
        name.extend(letter.to_lowercase());
    }
    name
}

fn long(recording: &mut Recording) -> u32 {
    u32::from_le_bytes(recording.bytes())
}

/// Готовые звуки, отсчёт в отсчёт. Возвращает, сколько отсчётов сверено.
fn check_sounds(recording: &mut Recording) -> usize {
    assert_eq!(Sound::ALL.len(), recording.u16().into(), "звуков");
    let mut total = 0;
    for sound in Sound::ALL {
        assert_eq!(name(sound), recording.text());
        let theirs = (
            f64::from(recording.u16()),
            recording.u8() != 0,
            recording.u8() != 0,
            u64::from(recording.u16()),
        );
        let ours = (
            sound.rate(),
            sound.is_looped(),
            sound.is_tuned(),
            sound.gap(),
        );
        assert_eq!(ours, theirs, "{sound:?}");
        let ours = sound.samples();
        assert_eq!(ours.len(), long(recording) as usize / 2, "{sound:?}: длина");
        for (i, &ours) in ours.iter().enumerate() {
            let theirs = i16::from_le_bytes(recording.bytes());
            assert_eq!(ours, theirs, "{sound:?}: отсчёт {i}");
        }
        total += ours.len();
    }
    total
}

fn main() {
    let mut recording = Recording::open();
    let samples = check_sounds(&mut recording);

    let mut mixer = Mixer::new(long(&mut recording).into());
    let width = f64::from(recording.f32());
    let mut hums: Vec<Hum> = Vec::new();
    let mut mixed = Vec::new();
    let (mut events, mut played, mut last_hum) = (0, 0, 0);
    mixer.listen(Vec2::default(), width);
    loop {
        let event = recording.u8();
        let done = long(&mut recording) as usize;
        while mixed.len() < done {
            mixed.extend(mixer.mix());
        }
        assert_eq!(mixed.len(), done, "сервер мешает звук шагами по {STEP}");
        if event == 5 {
            break;
        }
        events += 1;
        let at = Vec2 {
            x: recording.f32(),
            y: recording.f32(),
        };
        match event {
            0 | 1 => {
                let sound = Sound::ALL[usize::from(recording.u8())];
                let now = long(&mut recording).into();
                let cue = Cue {
                    sound,
                    at: (event == 1).then_some(at),
                    volume: recording.f32(),
                    pitch: f64::from(recording.f32()).into(),
                };
                let heard = recording.u8() != 0;
                assert_eq!(mixer.play(cue, now), heard, "событие {events}: {cue:?}");
                played += u32::from(heard);
            }
            2 => mixer.listen(at, width),
            3 => {
                last_hum += 1;
                hums.push(Hum {
                    id: last_hum,
                    at,
                    volume: recording.f32(),
                });
            }
            _ => {
                hums.remove(recording.u8().into());
            }
        }
        mixer.set_hums(&hums);
    }
    let mut worst = 0.0_f32;
    for (i, pair) in mixed.iter().enumerate() {
        for ours in pair {
            let theirs = recording.f32();
            worst = worst.max((ours - theirs).abs());
            assert!(
                worst < CLOSE,
                "пара {i}: Godot {theirs}, Rust {ours}, шаг {}",
                i / STEP
            );
        }
    }
    recording.finish();
    println!(
        "Звук Godot и Rust совпал: звуков {}, отсчётов {samples}; событий {events}, сыграно \
         {played}, смешано пар {}, расхождение не больше {worst:e}",
        Sound::ALL.len(),
        mixed.len()
    );
}
