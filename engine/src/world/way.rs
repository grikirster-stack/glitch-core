//! Дорога к котикам: куда идти и «горячо-холодно», пока Мурград не нашли (`village_hint_text`, `_village_way` и
//! `_tick_village_warmth` из scripts/autoload/game.gd). Когда это сказать, решает экран: дорога у каждого котика своя.
use super::GameWorld;
use crate::{
    body::{center, TILE},
    math::Vec2,
    terrain::{Biome, WIDTH},
    worldgen::Place,
};
use alloc::{format, string::String};

/// Ближе стольких клеток деревня на траве видна и так.
const BESIDE: f64 = 30.;
/// Со скольких клеток слышно мурчание, а со скольких до котиков уже лапой подать. Ближе третьего числа котик на улице.
const WARM: f64 = 60.;
const HOT: f64 = 30.;
const THERE: f64 = 12.;
/// Выше или ниже хотя бы на столько клеток — зовём вверх или вниз, а не вбок.
const LEVEL: f64 = 6.;

/// Далеко ли до ненайденного Мурграда.
#[derive(Clone, Copy, Debug, Eq, Ord, PartialEq, PartialOrd)]
pub enum Warmth {
    /// Слышно мурчание.
    Warm,
    /// Совсем рядом.
    Hot,
}

impl GameWorld {
    /// Сколько клеток от котика до Мурграда. `None` — деревни здесь нет, или её уже нашли.
    fn lost_village(&self) -> Option<Vec2> {
        let cell = self.land.village.as_ref()?.cell;
        let row = usize::try_from(cell.y - 2).ok()?;
        let is_found = self.explored[row * WIDTH + cell.x as usize] != 0;
        let away = (center((cell.x, cell.y)) - self.hero.position) * (1. / TILE);
        (!is_found && away.length() >= THERE).then_some(away)
    }

    /// Куда идти к котикам, пока их не нашли. В первом чужом краю ещё и откуда они тут взялись: прилетели следом.
    pub fn village_way(&self) -> Option<String> {
        let way = self.way(self.lost_village()?);
        let is_abroad = self.land.biome != Biome::Meadow && !self.is_served();
        if !is_abroad || self.voyage.visited.len() != 2 {
            return way;
        }
        Some(match way {
            Some(way) => format!("Мурград прилетел следом! {way}"),
            None => "Мурград прилетел следом — вон его домики!".into(),
        })
    }

    /// Мурград бывает и на острове в небе, и глубоко под землёй: туда зовём, даже если он прямо над головой.
    fn way(&self, away: Vec2) -> Option<String> {
        let side = if away.x > 0. {
            "направо →"
        } else {
            "← налево"
        };
        let (home, end) = match self.land.village.as_ref()?.place {
            Place::Surface => {
                let is_far = away.x().abs() >= BESIDE;
                return is_far
                    .then(|| format!("Котики Мурграда ждут тебя: иди {side} по табличкам"));
            }
            Place::Sky if self.land.way.trees.is_empty() => {
                ("на острове в небе", " и смотри вверх ↑")
            }
            Place::Sky => ("на острове в небе", ", у последней лезь вверх по лиане ↑"),
            Place::Deep if self.land.way.well.is_some() => {
                ("глубоко под землёй", ", у последней лезь вниз по лиане ↓")
            }
            Place::Deep => ("глубоко под землёй", ", у последней копай вниз ↓"),
        };
        Some(format!(
            "Котики Мурграда живут {home}: иди {side} по табличкам{end}"
        ))
    }

    /// «Горячо-холодно»: чем ближе котик к спрятанному Мурграду, тем громче мурчание.
    pub fn village_warmth(&self) -> Option<(Warmth, String)> {
        let away = self.lost_village()?;
        let side = match (away.x(), away.y()) {
            (_, up) if up < -LEVEL => "наверху ↑",
            (_, down) if down > LEVEL => "внизу ↓",
            (right, _) if right > 0. => "справа →",
            _ => "← слева",
        };
        match away.length() {
            ..HOT => Some((Warmth::Hot, format!("Совсем рядом! Мурград {side}"))),
            ..WARM => {
                let words = format!("Слышно мурчание! Мурград где-то {side}");
                Some((Warmth::Warm, words))
            }
            _ => None,
        }
    }
}
