//! Преграда на пути Мура: упёрся в стену, которую не перепрыгнуть, — замах и «БАМ!». Стена во весь его рост
//! трескается и рассыпается вещами. Домики Мурграда, терминалы и коренную породу он не ломает.
//!
//! Гуляющий чужие стены не трогает и разворачивается, если только его не заперли с обеих сторон.

use super::{GameWorld, Giant, Temper, SIZE, STEP};
use crate::{
    body::center,
    catalog::{balance::*, Item, Tile},
    inventory::Stack,
    math::floor,
    sound::Sound,
    state::State,
    world::Omen,
    worldgen::Cell,
};
use alloc::vec::Vec;

/// Сколько секунд над ним «БАМ!».
const BANG: f64 = 0.8;
/// Крепче этого он не ломает.
const HARDEST: f64 = 100.0;
const BREAKS: &str = "БАМ! Большой Мур ломает стену — от него не спрячешься. Угости его фруктом!";

#[derive(Clone, Debug, State)]
pub(super) struct Wall {
    /// Сколько секунд он упирается и сколько ещё замахивается.
    stuck: f64,
    pub windup: f64,
    pub bang: f64,
    /// Ударов подряд, от которых ничего не сломалось.
    misses: i32,
    /// Треснувшие клетки и на сколько они треснули.
    pub cracks: Vec<(Cell, f64)>,
    /// Когда гуляющий упирался слева и справа, по часам мира: заперли ли его.
    left: f64,
    right: f64,
    /// Обидчику уже сказали, что стена его не спасёт.
    pub told: bool,
}

impl Wall {
    pub fn new() -> Self {
        Self {
            stuck: 0.0,
            windup: 0.0,
            bang: 0.0,
            misses: 0,
            cracks: Vec::new(),
            left: f64::NEG_INFINITY,
            right: f64::NEG_INFINITY,
            told: false,
        }
    }
}

impl Giant {
    /// Шёл со скоростью `way` из столбца `from`. Не сдвинулся — перед ним стена.
    pub(super) fn meet_wall(&mut self, world: &mut GameWorld, way: f64, from: f64) {
        let moved = (self.body.position.x() - from).abs();
        let is_stuck = way.abs() >= 1.0 && moved <= way.abs() * STEP * 0.25;
        if !is_stuck || self.wall_ahead(world).next().is_none() {
            self.wall.stuck = 0.0;
            return;
        }
        self.wall.stuck += STEP;
        if self.wall.stuck < GIANT_SMASH_STUCK {
            return;
        }
        self.wall.stuck = 0.0;
        if self.temper == Temper::Wanders {
            self.play.give_up();
            let now = world.clock.seconds;
            if way < 0.0 {
                self.wall.left = now;
            } else {
                self.wall.right = now;
            }
            let is_caged = |side: f64| now - side <= GIANT_CAGED;
            if !is_caged(self.wall.left) || !is_caged(self.wall.right) {
                let aside = self.rng.between(40.0, GIANT_WANDER as f32);
                self.goal = self.body.position.x() - way.signum() * aside;
                return;
            }
        }
        self.wall.windup = GIANT_SMASH_WINDUP;
        self.hear(world, Sound::CatMeow, -6.0, 0.5);
    }

    /// Твёрдые клетки перед ним во весь рост, сверху вниз.
    fn wall_ahead<'a>(&self, world: &'a GameWorld) -> impl Iterator<Item = Cell> + 'a {
        let at = self.body.position;
        let half = SIZE.y() * 0.5;
        let ahead = at.x() + f64::from(self.facing) * (SIZE.x() * 0.5 + 4.0);
        let x = floor(ahead / 16.0);
        let (top, bottom) = (
            floor((at.y() - half) / 16.0),
            floor((at.y() + half - 1.0) / 16.0),
        );
        let space = world.space();
        (top..=bottom)
            .map(move |y| Cell { x, y })
            .filter(move |&Cell { x, y }| crate::paws::inside((x, y)) && space.def(x, y).solid)
    }

    /// Удар по стене: каждая клетка трескается, а треснула до конца — рассыпается.
    pub(super) fn smash(&mut self, world: &mut GameWorld) {
        let cells: Vec<Cell> = self.wall_ahead(world).collect();
        let (mut broke, mut held) = (false, false);
        for cell in cells {
            if !world.is_smashable(cell) {
                held = true;
                continue;
            }
            let tile = Tile(world.cells.tile(cell.x, cell.y));
            world.omens.push(Omen::Smashed { cell, tile });
            let cracks = &mut self.wall.cracks;
            let place = cracks.iter().position(|(cracked, _)| *cracked == cell);
            let crack = place.map_or(0.0, |i| cracks[i].1) + GIANT_SMASH_POWER;
            if crack + 0.001 < world.catalog.tile(tile).hard {
                match place {
                    Some(i) => cracks[i].1 = crack,
                    None => cracks.push((cell, crack)),
                }
                continue;
            }
            place.map(|i| cracks.remove(i));
            self.shatter(world, cell, tile);
            broke = true;
        }
        self.wall.bang = BANG;
        self.hear(world, Sound::Break, -2.0, 0.55);
        self.hear(world, Sound::Hit, -6.0, 0.4);
        if !broke && held {
            self.wall.misses += 1;
            if self.wall.misses >= GIANT_SMASH_TRIES {
                self.wall.misses = 0;
                self.give_in();
            }
            return;
        }
        self.wall.misses = 0;
        let offender = self.offender.and_then(|uid| world.seat_of(uid));
        if let Some(who) = offender.filter(|_| broke && self.is_angry() && !self.wall.told) {
            self.wall.told = true;
            world.as_cat(who, |world| world.said.push(BREAKS.into()));
        }
    }

    /// Эту стену ему не сломать: сердитый идёт домой, а идущий домой остаётся жить здесь.
    fn give_in(&mut self) {
        match self.temper {
            Temper::Angry => self.calm(false),
            Temper::GoesHome => {
                self.home = self.body.position;
                self.temper = Temper::Wanders;
            }
            Temper::Wanders | Temper::Naps => (),
        }
    }

    fn shatter(&mut self, world: &mut GameWorld, cell: Cell, tile: Tile) {
        world.set_tile(cell.x, cell.y, Tile::AIR.0);
        let drop = world.catalog.drop(tile);
        if drop != Item::NONE {
            let aside = self.rng.between(-3.0, 3.0);
            let at = center((cell.x, cell.y)).offset(aside, -2.0);
            world.drops.toss(Stack::new(drop, 1), at);
        }
    }
}

impl GameWorld {
    /// Сломает ли Мур эту клетку. Постройки ему не помеха: он проходит мимо них.
    fn is_smashable(&self, Cell { x, y }: Cell) -> bool {
        let tile = Tile(self.cells.tile(x, y));
        !self.land.is_protected(x, y)
            && tile != Tile::TERMINAL
            && self.catalog.tile(tile).hard < HARDEST
    }
}
