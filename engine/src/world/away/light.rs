//! Цветок света на бумаге (scripts/core/away_light.gd): пока игрока нет, ростки растут под лучами горелок.
//! Секунда луча — секунда роста, секунда горения — секунда топлива. Коллектор и накопитель без хозяина не
//! светят: росток, в чей луч они подмешаны, ждёт. Топливо жгут только горелки, которые растят росток, а
//! раскрылся цветок — и они гаснут до возвращения хозяина.

use super::super::{index, GameWorld, Work};
use crate::catalog::Machine as Kind;
use alloc::{collections::BTreeSet, vec::Vec};
use core::mem::take;

/// Отдых идёт шагами не длиннее стольких секунд: горелка вовремя берёт уголь, который ей привезли.
const STEP: f64 = 20.;
/// Больше событий за шаг не разбираем: единица топлива догорела, цветок раскрылся.
const EVENTS: usize = 4096;

/// Что стало с ростками света.
#[derive(Clone, Copy, Debug, Default, Eq, PartialEq)]
pub struct Blooms {
    pub opened: i32,
    /// Росли и остались без луча: кончилось топливо.
    pub starved: i32,
    /// Росли и растут дальше.
    pub growing: i32,
}

/// Счёт ростков за время отдыха.
pub(super) struct Garden {
    /// Нераскрывшиеся ростки. Пусто — растить нечего или нечем.
    buds: Vec<usize>,
    burners: Vec<usize>,
    /// Ростки, которые подросли.
    grown: BTreeSet<usize>,
    opened: i32,
    /// Горелка погасла, зажглась или сменила цвет: лучи пора сложить заново.
    is_stale: bool,
}

impl Garden {
    pub fn open(world: &mut GameWorld) -> Self {
        let mut buds = world.closed_buds().collect::<Vec<_>>();
        let all = world.buildings.iter().enumerate();
        let burners = all.filter(|(_, building)| building.kind == Kind::Burner);
        let burners: Vec<_> = burners.map(|(i, _)| i).collect();
        if burners.is_empty() {
            buds.clear();
        }
        if !buds.is_empty() {
            world.trace_on_paper();
        }
        Self {
            buds,
            burners,
            grown: BTreeSet::new(),
            opened: 0,
            is_stale: false,
        }
    }

    /// Прошло столько секунд. Пока есть росток, которому может светить горелка, шаги мелкие.
    pub fn pass(&mut self, world: &mut GameWorld, seconds: f64) {
        if !self.buds.iter().any(|&bud| world.is_closed(bud)) {
            return;
        }
        let mut time = 0.;
        while time < seconds - 0.0001 {
            let step = STEP.min(seconds - time);
            self.advance(world, step);
            time += step;
        }
    }

    fn advance(&mut self, world: &mut GameWorld, seconds: f64) {
        for &burner in &self.burners {
            if world.paper_flame(burner) == 0 && world.refuel(burner) != 0 {
                self.is_stale = true;
            }
        }
        let mut left = seconds;
        for _ in 0..EVENTS {
            if left <= 0.0001 {
                break;
            }
            self.trace(world);
            let mut step = left;
            let mut growing = Vec::new();
            let mut burning = Vec::new();
            for &bud in &self.buds {
                let feeders = world.bud_feeders(bud);
                let Some(needs) = world.bud_needs(bud).filter(|_| !feeders.is_empty()) else {
                    continue;
                };
                step = step.min(needs);
                growing.push(bud);
                for &burner in feeders {
                    if !burning.contains(&burner) {
                        burning.push(burner);
                    }
                }
            }
            if growing.is_empty() {
                return;
            }
            let lasts = burning.iter().map(|&burner| world.burns_for(burner));
            let step = lasts.fold(step, f64::min).max(0.001);
            for burner in burning {
                let color = world.paper_flame(burner);
                if world.burn(burner, step) {
                    self.is_stale |= world.refuel(burner) != color;
                }
            }
            for bud in growing {
                self.grown.insert(bud);
                self.opened += i32::from(world.grow_bud(bud, step));
            }
            left -= step;
        }
        self.trace(world);
    }

    fn trace(&mut self, world: &mut GameWorld) {
        if take(&mut self.is_stale) {
            world.trace_on_paper();
        }
    }

    /// `None` — ростков под горелками не было.
    pub fn close(self, world: &mut GameWorld) -> Option<Blooms> {
        if self.buds.is_empty() {
            return None;
        }
        let mut blooms = Blooms {
            opened: self.opened,
            ..Blooms::default()
        };
        for bud in self.grown {
            match (world.is_closed(bud), world.bud_feeders(bud)) {
                (true, []) => blooms.starved += 1,
                (true, _) => blooms.growing += 1,
                (false, _) => {}
            }
        }
        // Двери и свет в клетках о погасших лучах узнают на первом шаге игры.
        world.beams.mark_dirty();
        Some(blooms)
    }
}

impl GameWorld {
    /// Растёт ли ещё росток.
    fn is_closed(&self, i: usize) -> bool {
        matches!(&self.buildings[i].work, Work::Bud(bud) if bud.bloom == 0)
    }

    /// Ростки, которым есть куда расти.
    pub(super) fn closed_buds(&self) -> impl Iterator<Item = usize> + '_ {
        (0..self.buildings.len()).filter(|&i| self.is_closed(i))
    }

    /// Горелки, чьи лучи растят росток. Пусто — темно, он уже раскрылся или в луч подмешано то, что без
    /// хозяина не светит.
    pub(super) fn bud_feeders(&self, i: usize) -> &[usize] {
        let building = &self.buildings[i];
        let grows = matches!(&building.work, Work::Bud(bud) if bud.bloom == 0 && bud.lit != 0);
        if building.broken || !grows {
            return &[];
        }
        let from = self.beams.sources_of(index(building.cell));
        if from.iter().all(|&burner| self.paper_flame(burner) != 0) {
            from
        } else {
            &[]
        }
    }
}
