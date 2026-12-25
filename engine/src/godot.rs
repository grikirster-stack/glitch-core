//! Форматы Godot 4.7.2, в которых игра хранит миры и профиль и обменивается данными.

mod variant;
pub mod zstd;

pub use variant::{Dictionary, Variant};
