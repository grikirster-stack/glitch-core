//! Лапа из озера (docs/adr/0038-star-seed.md, 0039-answer-me.md): имена из слогов, песенки, голоса над берегом,
//! солнечный зайчик и рисунки. Кто где стоит и что слышит, решает [`crate::world`].

pub mod art;
pub mod chant;
pub mod choir;
pub mod glint;
mod guest;
pub mod horizon;
pub mod lumin;
pub mod note;
pub mod song;
pub mod staff;

use crate::{art::pal, catalog::Rgba, world::RAINBOW};

pub use art::Art;

/// Цвет лепестка для подписей и рисунков. У радужного — светлый, всех цветов сразу.
pub fn tone(color: u8) -> Rgba {
    match color {
        1..=7 => pal::BEAM[usize::from(color)],
        RAINBOW => Rgba::opaque(0xffe9a8),
        _ => Rgba::rgb(0.85, 0.9, 1.0),
    }
}
