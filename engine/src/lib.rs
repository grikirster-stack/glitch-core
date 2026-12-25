//! Правила «Мур-Глитч», общие для клиента и сервера.

#![no_std]
#![forbid(unsafe_code)]

extern crate alloc;

pub mod body;
pub mod catalog;
pub mod episode;
pub mod flight_beam;
pub mod hero;
pub mod inventory;
pub mod lore;
pub mod math;
mod rng;
pub mod terrain;
pub mod worldgen;
