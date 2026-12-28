//! Телескоп Звёздочки (scripts/campaign/flight_scope.gd): три края, три приближения и дом с двумя трубами.

use super::device::Hands;
use crate::state::State;
use alloc::{format, string::String};

pub(super) const OPTIONS: [&str; 7] = [
    "←  Влево",
    "↑  Вверх",
    "↓  Вниз",
    "→  Вправо",
    "Другой край",
    "Ближе / дальше",
    "Это он!",
];
pub const LANDS: [&str; 3] = ["Мурград", "Снег", "Грибной лес"];
const ZOOMS: [&str; 3] = [
    "смотрим издалека",
    "смотрим поближе",
    "смотрим совсем близко",
];
const WAYS: [(i8, i8); 4] = [(-1, 0), (0, -1), (0, 1), (1, 0)];
/// Что видно в каждом крае: лёд на озере, дом с одной трубой и дом с двумя.
pub const SIGHTS: [(i8, i8); 3] = [(-3, 1), (2, -2), (4, 2)];
const SNOW: u8 = 1;

/// Край, куда смотрит кружок и насколько близко.
#[derive(Clone, Copy, Debug, Default, PartialEq, State)]
pub struct Sight {
    pub land: u8,
    pub at: (i8, i8),
    pub zoom: u8,
}

pub fn sight(hands: &Hands) -> Sight {
    match hands {
        Hands::Scope(sight) => *sight,
        _ => Sight::default(),
    }
}

pub(super) fn readout(hands: &Hands) -> String {
    let Sight { land, zoom, .. } = sight(hands);
    let (land, zoom) = (LANDS[usize::from(land)], ZOOMS[usize::from(zoom)]);
    format!("Край: {land}   ·   {zoom}   ·   Ищи дом с двумя трубами")
}

pub(super) fn press(hands: &mut Hands, button: usize) -> Result<bool, String> {
    let mut sight = sight(hands);
    match button {
        0..4 => {
            let (dx, dy) = WAYS[button];
            let (x, y) = sight.at;
            sight.at = ((x + dx).clamp(-5, 5), (y + dy).clamp(-3, 3));
        }
        4 => (sight.land, sight.at) = ((sight.land + 1) % 3, (0, 0)),
        5 => sight.zoom = (sight.zoom + 1) % 3,
        _ => {
            return match SIGHTS.iter().position(|&place| place == sight.at) {
                Some(2) if sight.land == SNOW && sight.zoom == 2 => Ok(true),
                _ if sight.zoom != 2 => Err(
                    "Слишком мелко — не разглядеть. Наведи кружок на дом и нажимай «Ближе / дальше».",
                ),
                Some(0) => Err("Это лёд на озере. В нём только отражаются чужие окна."),
                Some(1) => Err("У этого дома одна труба. А на открытке — две."),
                _ => Err("В кружке пусто. Отодвинься и поищи дом с двумя трубами."),
            }
            .map_err(Into::into);
        }
    }
    *hands = Hands::Scope(sight);
    Ok(false)
}
