//! Мурра потягивается глазами игрока: деревья кланяются по порядку, колокольчики звенят, а на паузе стоит и волна.
use super::*;
use crate::{
    scene::{knock::tests::starry_yard, Trip},
    screen::Device,
    tr::Lang,
};
use mur_glitch_core::{
    lore::{Page, PARTS},
    world::GameWorld,
};
