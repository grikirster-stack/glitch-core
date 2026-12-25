//! Правила «Мур-Глитч», общие для клиента и сервера.

#![no_std]
#![forbid(unsafe_code)]

extern crate alloc;

pub mod art;
pub mod beams;
pub mod body;
pub mod canvas;
pub mod cat;
pub mod catalog;
pub mod cells;
pub mod episode;
pub mod flight_beam;
pub mod flora;
pub mod godot;
mod hash;
pub mod hero;
pub mod inventory;
pub mod legacy_save;
pub mod light;
pub mod lore;
pub mod math;
pub mod pixels;
pub mod profile;
mod rng;
pub mod shadow;
pub mod sort;
pub mod terrain;
pub mod view;
pub mod worldgen;
