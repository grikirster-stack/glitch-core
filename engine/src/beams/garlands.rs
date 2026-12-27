//! Гирлянда — провод для света (scripts/world/garlands.gd). Луч прошёл сквозь фонарик, и его
//! цвет бежит по нитке в обе стороны, по фонарику за такт логики. Свет мира от огоньков
//! не меняется, в файл мира они не пишутся.

use super::Light;
use crate::{
    catalog::{balance::GARLAND_STEP_TICKS, Tile},
    state::State,
    terrain::WIDTH,
};
use alloc::{collections::BTreeMap, vec, vec::Vec};

/// Темнее стольких тактов — и нитка снова светит, как обычные фонари.
const QUIET: u32 = 20;
/// Дальше стольких фонариков нитку не ведём.
const LONGEST: usize = 96;
/// Вход мог появиться и без перемен в лучах: фонарик повесили прямо в луч.
const REFRESH: u32 = 10;

/// Нитка в работе, фонарики по порядку от левого края.
#[derive(Clone, Debug, Default, State)]
pub struct Garland {
    /// Цвет огоньков, которые бегут вправо и влево.
    right: Vec<u8>,
    left: Vec<u8>,
    quiet: u32,
}

impl Garland {
    /// Чем горит каждый фонарик. Ноль — темно.
    pub fn lit(&self) -> impl Iterator<Item = u8> + '_ {
        self.right.iter().zip(&self.left).map(|(a, b)| a | b)
    }
}

#[derive(Default, State)]
pub(super) struct Garlands {
    /// По клетке левого фонарика.
    pub lines: BTreeMap<usize, Garland>,
    /// Фонарики на луче: нитка, место на ней и цвет.
    feeds: BTreeMap<usize, Vec<(usize, u8)>>,
    /// Какую картину лучей видели и сколько тактов назад.
    seen: Option<u64>,
    age: u32,
}

impl Garlands {
    /// Такт логики. `light` и `changed` — картина последнего перестроения лучей.
    pub fn step(&mut self, tick: i64, light: &BTreeMap<usize, Light>, changed: u64, tiles: &[u8]) {
        self.age += 1;
        if self.seen != Some(changed) || self.age >= REFRESH {
            (self.seen, self.age) = (Some(changed), 0);
            self.feeds.clear();
            for (&cell, light) in light {
                if is_lantern(tiles, cell) {
                    let start = left_end(tiles, cell);
                    let feed = self.feeds.entry(start).or_default();
                    feed.push((cell - start, light.any));
                }
            }
        }
        for &start in self.feeds.keys() {
            self.lines.entry(start).or_default();
        }
        let moves = tick.rem_euclid(i64::from(GARLAND_STEP_TICKS)) == 0;
        let feeds = &self.feeds;
        self.lines.retain(|start, line| {
            let length = length(tiles, *start);
            if length == 0 {
                // Нитку разобрали, или она выросла влево.
                return false;
            }
            if length != line.right.len() {
                *line = Garland {
                    right: vec![0; length],
                    left: vec![0; length],
                    quiet: 0,
                };
            }
            if moves {
                line.right.rotate_right(1);
                line.right[0] = 0;
                line.left.rotate_left(1);
                line.left[length - 1] = 0;
            }
            let feed = feeds.get(start);
            for &(place, color) in feed.into_iter().flatten() {
                if place < length {
                    line.right[place] |= color;
                    line.left[place] |= color;
                }
            }
            let quiet = feed.is_none() && line.lit().all(|color| color == 0);
            line.quiet = if quiet { line.quiet + 1 } else { 0 };
            line.quiet <= QUIET
        });
    }
}

fn is_lantern(tiles: &[u8], cell: usize) -> bool {
    tiles[cell] == Tile::GARLAND.0
}

fn left_end(tiles: &[u8], cell: usize) -> usize {
    let row = cell - cell % WIDTH;
    let left = (row..cell).rev().take(LONGEST);
    cell - left.take_while(|&cell| is_lantern(tiles, cell)).count()
}

/// Сколько фонариков в нитке. Ноль — это не её левый край.
fn length(tiles: &[u8], start: usize) -> usize {
    let column = start % WIDTH;
    if column > 0 && is_lantern(tiles, start - 1) {
        return 0;
    }
    let right = (start..start + WIDTH - column).take(LONGEST);
    right.take_while(|&cell| is_lantern(tiles, cell)).count()
}
