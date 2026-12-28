//! Форматы Godot 4.7.2, в которых игра хранит миры и профиль и обменивается данными.

mod config;
mod variant;
pub mod zstd;

pub(crate) use config::quoted;
pub use config::ConfigFile;
pub use variant::{Dictionary, Variant};
