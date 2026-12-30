//! Рыба в лапах котика: рыбку и рачка он ловит в озере, а малька из ведра выпускает в свой пруд
//! (`_critter_input` и `_use_bucket` из scripts/entities/player.gd).

use super::{buckets_short, stock, GameWorld};
use crate::{
    body::cell_of,
    catalog::{
        balance::{FISH_MIN, POND_MIN_CELLS},
        Item, Machine as Kind,
    },
    cells::WATER_FULL,
    inventory::Stack,
    paws::{pour_cell, Event, Refusal},
    sound::Sound,
    world::{Cause, Deed},
    worldgen::Cell,
};
use alloc::{format, string::String};

/// До воды озера от котика столько клеток: рыбка бывает и у самого берега.
const NEAR: i32 = 3;
/// Где у клетки, на которую показывают, искать воду: сначала под ней.
const AROUND: [(i32, i32); 7] = [(0, 0), (0, 1), (-1, 0), (1, 0), (0, 2), (-1, 1), (1, 1)];

impl GameWorld {
    /// Кого поймает E: номер рыбки или рачка в [`Critters::list`](super::Critters::list). Гондола,
    /// дверца котолёта, окна и копилка под курсором важнее, а сундук, дверь и житель подождут.
    pub fn prey(&self, aim: Cell) -> Option<usize> {
        let near = self.critter_near().filter(|_| self.hero.is_outside());
        near.filter(|_| self.cabin_to_board(aim).is_none() && !self.has_first_word(aim))
    }

    pub(in crate::world) fn catch_critter(&mut self, aim: Cell, held: bool) {
        let is_fresh = self.key.is_fresh(held);
        let Some(i) = is_fresh.then(|| self.prey(aim)).flatten() else {
            return;
        };
        let words = self.try_catch(i);
        self.said.extend(words);
        self.hear(Sound::Pickup, -8., 1.6);
        self.key.spend();
    }

    /// Достанется ли E раньше рыбки дверце котолёта или постройке, которая открывает окно либо берёт
    /// рыбок из кошелька.
    fn has_first_word(&self, aim: Cell) -> bool {
        let Some(target) = self.target(aim) else {
            return false;
        };
        if matches!(target.deed, Deed::Scheme | Deed::Paw) {
            return true;
        }
        let building = self.building_at(target.cell);
        let Some(i) = building.filter(|_| matches!(target.deed, Deed::Open | Deed::Visit)) else {
            return target.deed == Deed::Enter;
        };
        let opens = matches!(
            self.buildings[i].kind,
            Kind::Clockwork
                | Kind::KeeperPost
                | Kind::Neuron
                | Kind::Pail
                | Kind::SkiRental
                | Kind::Statue
                | Kind::Storage
        );
        opens || self.asks_sample(i)
    }

    /// `None` — озера рядом нет, и сказать об этом нечего.
    fn try_catch(&mut self, i: usize) -> Option<String> {
        let (x, y) = cell_of(self.hero.position);
        let lake = self.lake_at(Cell { x, y }, NEAR)?;
        let is_puddle = self.is_puddle(lake);
        let water = self.lake_water(lake)?;
        if !water.catch() {
            let words = if is_puddle {
                "Последняя рыбка в луже ещё маленькая — пусть подрастёт. Загляни попозже!"
            } else {
                "Рыбы в озере почти не осталось — дай ей подрасти."
            };
            return Some(words.into());
        }
        let left = stock(water.count(), water.cap);
        self.purse.earn(1, Cause::Catch);
        self.hide_critter(i);
        self.hero.feats.fished = true;
        let who = if self.critters.list[i].is_crab {
            "Рачок пойман!"
        } else {
            "Рыбка поймана!"
        };
        let place = if is_puddle { "луже" } else { "озере" };
        Some(format!("{who} В {place} осталось: {left}."))
    }

    /// Ведро с рыбкой: в пруд — малёк, а мимо пруда — рыбка в кошелёк.
    pub(in crate::world) fn release_fish(&mut self, at: Cell) {
        let built = |x, y| self.building_at(Cell { x, y }).is_some();
        let pours = pour_cell(&self.cells, (at.x, at.y), built);
        let mut around = AROUND.into_iter().map(|(dx, dy)| Cell {
            x: at.x + dx,
            y: at.y + dy,
        });
        let water = around.find(|&cell| self.is_water(cell));
        let pond = water.and_then(|water| self.water_body(water));
        let pond = pond.filter(|&n| self.waters.list[n].cap > 0);
        let (Some(water), Some(n)) = (water, pond) else {
            let Some((x, y)) = pours else {
                let why = Refusal::NoRoom;
                return self.paws.events.push(Event::Refused {
                    cell: (at.x, at.y),
                    why,
                });
            };
            self.pour(x, y, WATER_FULL.into());
            self.empty_bucket();
            self.purse.earn(1, Cause::Bucket);
            return self.said.push(format!(
                "Пруда тут нет: рыбке нужно хотя бы {POND_MIN_CELLS} клеток воды. Рыбка — в кошелёк."
            ));
        };
        let pond = &mut self.waters.list[n];
        let was_empty = pond.fish <= 0.;
        if !pond.release(1) {
            let words = stock(pond.count(), pond.cap);
            return self
                .said
                .push(format!("В этом водоёме рыбе уже тесно: {words}."));
        }
        if was_empty {
            self.claim_pond(n);
        }
        if let Some((x, y)) = pours {
            self.pour(x, y, WATER_FULL.into());
        }
        self.empty_bucket();
        self.hear(Sound::Pickup, -8., 1.5);
        // Ведро долило и воды: пруд подрос.
        let n = self.water_body(water).unwrap_or(n);
        let pond = &self.waters.list[n];
        let left = stock(pond.count(), pond.cap);
        let short = match pond.lake {
            None => buckets_short(pond.cap),
            Some(_) => 0,
        };
        self.said
            .push(if short > 0 && f64::from(pond.count()) >= FISH_MIN {
                format!(
                "Рыбка выпущена: {left}. Пруд ожил, но для рыбака мал: долей воды, вёдер — {short}."
            )
            } else {
                format!("Рыбка выпущена: {left}. Двух хватит, чтобы пруд ожил.")
            });
    }

    fn empty_bucket(&mut self) {
        self.bag.spend_held();
        self.hand_over(Stack::new(Item::BUCKET, 1));
    }
}
