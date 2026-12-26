//! Сверка того, что слышно, с записью engine/tools/sound_spy.gd.
// Каждая проверка берёт отсюда своё.
#![allow(dead_code)]

use mur_glitch_core::{godot::Variant, sound::Cue, world::Ear};
use std::collections::BTreeMap;

/// Сколько каких звуков совпало и сколько кадров гудели вентиляции.
#[derive(Default)]
pub struct Heard {
    sounds: BTreeMap<String, u32>,
    hums: u32,
}

impl Heard {
    /// Всё, что слышно в кадре `frame` записанной секунды: и звуки, и гул вентиляций.
    pub fn listen(&mut self, ear: &Ear, second: &Variant, frame: usize) -> Option<String> {
        let mut hums = ear.hums();
        hums.sort_by_key(|hum| hum.id);
        let hums = hums.iter();
        let hums: Vec<[f64; 4]> = hums
            .map(|hum| [hum.id.into(), hum.at.x(), hum.at.y(), hum.volume.into()])
            .collect();
        self.hums += u32::from(!hums.is_empty());
        let godot = rows(&second.list("hums")[frame]);
        let hum = (hums != godot).then(|| format!("гул: {godot:?} и {hums:?}"));
        let noise = self.compare(&ear.cues, rows(&second.list("sounds")[frame]));
        noise.or(hum)
    }

    /// Звуки одного шага: совпасть должны все, порядок не важен. Возвращает, что не так.
    pub fn compare(&mut self, cues: &[Cue], rows: &[[f64; 5]]) -> Option<String> {
        let mut extra = cues.to_vec();
        let mut lost = Vec::new();
        for row in rows {
            match extra.iter().position(|cue| same(cue, row)) {
                Some(i) => {
                    let name = format!("{:?}", extra.remove(i).sound);
                    *self.sounds.entry(name).or_default() += 1;
                }
                None => lost.push(row),
            }
        }
        let equal = extra.is_empty() && lost.is_empty();
        (!equal).then(|| format!("звуки: нет {lost:?}, лишние {extra:?}"))
    }

    pub fn total(&self) -> u32 {
        self.sounds.values().sum()
    }

    pub fn counts(&self) -> &BTreeMap<String, u32> {
        &self.sounds
    }

    pub fn hums(&self) -> u32 {
        self.hums
    }
}

fn same(cue: &Cue, &[sound, x, y, volume, pitch]: &[f64; 5]) -> bool {
    const SLACK: f64 = 1e-4;
    let close = |ours: f64, theirs: f64| ours == theirs || (ours - theirs).abs() < SLACK;
    let [u, v] = cue.at.map_or([f64::INFINITY; 2], |at| [at.x(), at.y()]);
    let (low, high) = (f64::from(cue.pitch.low), f64::from(cue.pitch.high));
    cue.sound as usize == sound as usize
        && close(u, x)
        && close(v, y)
        && close(cue.volume.into(), volume)
        && (low - SLACK..=high + SLACK).contains(&pitch)
}

/// Записанные звуки, по пять чисел на каждый, или гул, по четыре.
pub fn rows<const N: usize>(saved: &Variant) -> &[[f64; N]] {
    match saved {
        Variant::PackedFloat64Array(numbers) => numbers.as_chunks().0,
        other => panic!("звуки — не числа, а {other:?}"),
    }
}
