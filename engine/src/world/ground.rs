//! Мир под лапами героя: постройки, лианы и уступы домов.

use super::{GameWorld, STEP};
use crate::{
    body::Space,
    flora,
    hero::{Ground, Keys},
    houses::Ledges,
    worldgen::{yard, Cell, Liana},
};
use alloc::vec::Vec;

impl GameWorld {
    /// Клетки мира для тех, кто по ним ходит.
    pub fn space(&self) -> Space<'_> {
        Space {
            catalog: &self.catalog,
            tiles: self.cells.tiles(),
        }
    }

    pub(super) fn walk(&mut self, keys: Keys) {
        let mut hero = self.hero;
        hero.step(&self.space(), self, &self.traits, keys, STEP);
        self.hero = hero;
    }

    /// Стоит ли над лагерем Большое дерево.
    pub fn yard_stands(&self) -> bool {
        yard::stands(self.land.camp, self.land.biome, |x, y| {
            self.cells.tile(x, y)
        })
    }

    /// Видимые куски лианы по её номеру: сдвиг от верха и длина (`World.liana_runs`). Без своего
    /// дерева лианы нет. Последняя в списке висит у ствола Большого дерева.
    pub fn liana_runs(&self, number: usize) -> Vec<(i32, i32)> {
        let liana = &self.land.lianas[number];
        let held = match liana.anchor {
            Some(tree) => self.plants[tree].alive,
            None => number + 1 < self.land.lianas.len() || self.yard_stands(),
        };
        if held {
            flora::runs(&self.cells, liana)
        } else {
            Vec::new()
        }
    }
}

impl Ground for GameWorld {
    fn is_built(&self, x: i32, y: i32) -> bool {
        self.building_at(Cell { x, y }).is_some()
    }

    /// Где лианы перекрылись, держит поставленная позже, а лиана двора уступает всем
    /// (`World.liana_at`).
    fn has_liana(&self, x: i32, y: i32) -> bool {
        let lianas = &self.land.lianas;
        let row = |liana: &Liana| y - liana.top.y;
        let covers = |liana: &Liana| liana.top.x == x && (0..liana.len).contains(&row(liana));
        let Some(last) = lianas.len().checked_sub(1) else {
            return false;
        };
        let number = (0..last).rev().chain([last]).find(|&i| covers(&lianas[i]));
        number.is_some_and(|i| {
            let row = row(&lianas[i]);
            let runs = self.liana_runs(i);
            runs.iter()
                .any(|&(from, len)| (from..from + len).contains(&row))
        })
    }

    fn ledges(&self) -> &[Ledges] {
        &self.ledges
    }
}
