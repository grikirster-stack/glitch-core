//! Мир под лапами героя: постройки, лианы и уступы домов.

use super::{GameWorld, Input, STEP};
use crate::{
    body::Space,
    flora,
    hero::{Ground, Traits},
    houses::Ledges,
    worldgen::{yard, Cell, Liana, Place},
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

    /// Ход котика. Пока он копает, на ступеньки сам не запрыгивает.
    pub(super) fn walk(&mut self, input: Input) {
        self.hero.recover(&self.traits, STEP);
        let alive = !self.hero.is_dead();
        if alive {
            self.tire(input.keys.sprint);
        }
        let digs = input.hands.dig || self.paws.progress > 0.;
        let traits = Traits {
            auto_step: self.traits.auto_step && !digs,
            ..self.traits
        };
        let mut hero = self.hero;
        hero.go(&self.space(), self, &traits, input.keys, STEP);
        self.hero = hero;
        self.check_life();
        if alive {
            let runs = input.keys.sprint && !self.traits.exhausted;
            self.hero.rustle(runs, STEP);
            self.ear.follow(&self.hero, runs);
        }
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

    /// Под Большим деревом лежит листва (`World.yard_soft`), а улица Мурграда в пещере и нора
    /// разведчика выстланы мхом (`village_soft`).
    fn is_soft(&self, x: i32, y: i32) -> bool {
        /// Крона от ствола и слой листвы под настилом лагеря, клеток.
        const CROWN: i32 = 17;
        const LEAVES: i32 = 2;
        const STREET: i32 = 52;
        let land = &self.land;
        let mossy = land.village.as_ref().is_some_and(|village| {
            let street = village.place == Place::Deep && y == village.cell.y;
            village.burrow.contains(x, y) || street && (x - village.cell.x).abs() <= STREET
        });
        let ground = usize::try_from(x).ok().and_then(|x| land.surface.get(x));
        let shaded = (x - land.camp.x).abs() <= CROWN
            && ground.is_some_and(|&ground| y <= i32::from(ground) + LEAVES);
        mossy || shaded && self.yard_stands()
    }

    /// Лианы не перекрываются, в клетке бывает только одна.
    fn has_liana(&self, x: i32, y: i32) -> bool {
        let row = |liana: &Liana| y - liana.top.y;
        let covers = |liana: &Liana| liana.top.x == x && (0..liana.len).contains(&row(liana));
        let lianas = &self.land.lianas;
        lianas.iter().position(covers).is_some_and(|number| {
            let mut runs = self.liana_runs(number).into_iter();
            runs.any(|(from, len)| (from..from + len).contains(&row(&lianas[number])))
        })
    }

    fn ledges(&self) -> &[Ledges] {
        &self.ledges
    }
}
