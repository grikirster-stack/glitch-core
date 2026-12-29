//! Доля за задание, которое сдал друг (`note_team_play` и `take_team_share` из
//! scripts/entities/player.gd). Её получает тот, кто сам играл: ходил, копал, строил, мастерил, гонял теней.

use super::{GameWorld, Memo};
use crate::{
    body::center,
    catalog::{balance::PLAY_CYCLE, Place},
    hero::Keys,
    paws::Event,
    state::State,
    worldgen::Cell,
};
use alloc::vec::Vec;
use core::mem::replace;

/// Рыбок другу за чужое задание (`Game.FISH_QUEST_TEAM`).
const QUEST_TEAM: i32 = 2;

/// Чем котик помог.
#[derive(Clone, Copy, Debug, Default, State)]
pub(super) struct Effort {
    /// Секунда игры, когда он последний раз что-то сделал.
    at: Option<f64>,
    /// В какую сторону он шёл.
    way: i32,
}

impl Effort {
    /// Взять свою долю. Второй раз за то же дело не выйдет, а через сутки оно уже не в счёт.
    fn take_share(&mut self, now: f64) -> bool {
        let is_fresh = |at: f64| (0.0..=PLAY_CYCLE).contains(&(now - at));
        let earned = self.at.is_some_and(is_fresh);
        if earned {
            self.at = None;
        }
        earned
    }
}

impl GameWorld {
    /// Котик сделал что-то полезное.
    pub(super) fn note_effort(&mut self) {
        self.effort.at = Some(self.clock.seconds);
    }

    /// Лапка тянется к вещи в этой клетке.
    pub(super) fn reach_for(&mut self, Cell { x, y }: Cell) {
        self.hero.feats.reached = Some(center((x, y)) - self.hero.position);
    }

    /// Он повернул и пошёл в другую сторону.
    pub(super) fn note_way(&mut self, keys: Keys) {
        let way = i32::from(keys.right) - i32::from(keys.left);
        if replace(&mut self.effort.way, way) != way && way != 0 {
            self.note_effort();
        }
    }

    /// Лапы выкопали клетку, поставили блок либо фон или скормили котику плод.
    pub(super) fn note_paws(&mut self) {
        let mut placed = None;
        let mut memos = Vec::new();
        for event in &self.paws.events {
            match *event {
                Event::Broken { tile, .. } => memos.push(Memo::Dug(tile)),
                Event::Used { cell, item } => match self.catalog.item(item) {
                    thing if matches!(thing.place, Place::Tile(_) | Place::Sheath(_)) => {
                        self.recap.placed += 1;
                        placed = Some(cell);
                        memos.push(Memo::Placed(item));
                    }
                    thing if thing.food > 0. => memos.push(Memo::Ate(item)),
                    _ => {}
                },
                _ => {}
            }
        }
        for memo in memos {
            if !matches!(memo, Memo::Ate(_)) {
                self.note_effort();
            }
            self.jot(memo);
        }
        if let Some((x, y)) = placed {
            self.reach_for(Cell { x, y });
        }
    }

    /// Житель принял задание у котика, чей ход: друзьям, которые тоже играли, — их доля.
    pub(super) fn share_quest(&mut self, npc: usize, done: i64) {
        let (own, now) = (self.seated(), self.clock.seconds);
        self.each_cat(|world| {
            let is_friend = world.seated() != own && !world.hero.is_dead();
            if is_friend && world.effort.take_share(now) {
                world.pay_quest(npc, done, QUEST_TEAM);
            }
        });
    }
}
