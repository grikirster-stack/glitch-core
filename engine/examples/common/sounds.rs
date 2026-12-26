//! Сверка того, что слышно, с записью engine/tools/sound_spy.gd.
// Каждая проверка берёт отсюда своё.
#![allow(dead_code)]

use mur_glitch_core::{godot::Variant, sound::Cue};
use std::collections::BTreeMap;

/// Сколько каких звуков совпало.
#[derive(Default)]
pub struct Heard(BTreeMap<String, u32>);

impl Heard {
    /// Звуки одного шага: совпасть должны все, порядок не важен. Возвращает, что не так.
    pub fn compare(&mut self, cues: &[Cue], rows: &[[f64; 5]]) -> Option<String> {
        let mut extra = cues.to_vec();
        let mut lost = Vec::new();
        for row in rows {
            match extra.iter().position(|cue| same(cue, row)) {
                Some(i) => {
                    let name = format!("{:?}", extra.remove(i).sound);
                    *self.0.entry(name).or_default() += 1;
                }
                None => lost.push(row),
            }
        }
        let equal = extra.is_empty() && lost.is_empty();
        (!equal).then(|| format!("звуки: нет {lost:?}, лишние {extra:?}"))
    }

    pub fn total(&self) -> u32 {
        self.0.values().sum()
    }

    pub fn counts(&self) -> &BTreeMap<String, u32> {
        &self.0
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

/// Записанные звуки: по пять чисел на каждый.
pub fn rows(saved: &Variant) -> &[[f64; 5]] {
    match saved {
        Variant::PackedFloat64Array(numbers) => numbers.as_chunks().0,
        other => panic!("звуки — не числа, а {other:?}"),
    }
}
