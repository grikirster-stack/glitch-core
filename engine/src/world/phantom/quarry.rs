//! За кем тень охотится, когда котиков несколько (`_net_pick_target` и `_net_doppel_pick` из
//! scripts/entities/phantom.gd). Обычная идёт к ближайшему, а двойник — к самому отбившемуся, прикинувшись
//! самым дальним от него другом.

use super::{Phantom, STEP};
use crate::{
    catalog::balance::MP_DOPPEL_REVEAL, hero::Hero, night::Shadow, state::State, world::GameWorld,
};
use alloc::vec::Vec;

/// Цель выбирают заново раз в столько секунд.
const SEEK: f64 = 0.5;
/// Двойник не меняет ни жертву, ни облик ради выигрыша меньше стольких пикселей: иначе он метался бы.
const SWITCH: f64 = 32.0;

#[derive(Clone, Debug, Default, State)]
pub(super) struct Quarry {
    /// Номер игрока.
    uid: i64,
    wait: f64,
    /// Чьим обликом прикрылся двойник и сколько секунд после удара проступает настоящий.
    mask: Option<i64>,
    glitch: f64,
}

impl Phantom {
    /// Котик, за которым она охотится.
    pub(super) fn quarry<'a>(&self, world: &'a GameWorld) -> &'a Hero {
        world.cat(self.quarry_seat(world))
    }

    /// Место этого котика среди игроков.
    pub(in crate::world) fn quarry_seat(&self, world: &GameWorld) -> usize {
        world.seat_of(self.quarry.uid).unwrap_or(0)
    }

    /// Номер игрока, которым прикинулся двойник.
    pub fn mask(&self) -> Option<i64> {
        self.quarry.mask
    }

    /// Удар по двойнику сбивает облик: сейчас он «глючит».
    pub fn glitches(&self) -> bool {
        self.quarry.glitch > 0.0
    }

    pub(super) fn shake_mask(&mut self) {
        if self.quarry.mask.is_some() {
            self.quarry.glitch = MP_DOPPEL_REVEAL;
        }
    }

    /// Выбрать, за кем идти, и дать этому котику ход: дальше тень знает только его.
    pub(super) fn face_quarry(&mut self, world: &mut GameWorld) {
        if world.players() == 1 {
            return;
        }
        self.quarry.glitch = (self.quarry.glitch - STEP).max(0.0);
        self.quarry.wait -= STEP;
        let now = world.seat_of(self.quarry.uid);
        let keeps = now.is_some_and(|who| world.cat(who).is_noticed());
        if self.quarry.wait <= 0.0 || !keeps {
            self.quarry.wait = SEEK;
            let victim = match self.kind {
                Shadow::Doppel => self.find_victim(world, now),
                _ => None,
            };
            // Все в гостях или бегают мышками — стережёт ближайшего живого.
            let next = victim
                .or_else(|| world.cat_near(self.position, Hero::is_noticed))
                .or_else(|| world.cat_near(self.position, |hero| !hero.is_dead()));
            if let Some(who) = next.filter(|&who| Some(who) != now) {
                self.quarry.uid = world.uid_of(who);
                self.sight.seen = None;
                self.route.wait = 0.0;
            }
        }
        world.pass_turn(self.quarry_seat(world));
    }

    /// Самый отбившийся котик, а облик — самого дальнего от него. Одному прикидываться некем.
    fn find_victim(&mut self, world: &GameWorld, now: Option<usize>) -> Option<usize> {
        let alive: Vec<usize> = (0..world.players())
            .filter(|&who| !world.cat(who).is_dead())
            .collect();
        let gap = |a: usize, b: usize| world.cat(a).position.distance_to(world.cat(b).position);
        let others = |who: usize| alive.iter().copied().filter(move |&other| other != who);
        let lonely = |who: usize| {
            others(who)
                .map(|other| gap(who, other))
                .fold(f64::INFINITY, f64::min)
        };
        let old = self.quarry.mask.take();
        if alive.len() < 2 {
            return None;
        }
        let is_seen = |&who: &usize| world.cat(who).is_noticed();
        let victims = alive.iter().copied().filter(is_seen);
        let victim = best(victims, lonely, now)?;
        let old = old.and_then(|uid| world.seat_of(uid));
        let mask = best(others(victim), |other| gap(other, victim), old)?;
        self.quarry.mask = Some(world.uid_of(mask));
        Some(victim)
    }
}

/// Кто первый по этому счёту. Прежний остаётся, пока отстаёт ненамного.
fn best(
    list: impl Iterator<Item = usize>,
    score: impl Fn(usize) -> f64,
    old: Option<usize>,
) -> Option<usize> {
    let mut top: Option<(f64, usize)> = None;
    let mut last = None;
    for who in list {
        let points = score(who);
        if Some(who) == old {
            last = Some((points, who));
        }
        if top.is_none_or(|(most, _)| points > most) {
            top = Some((points, who));
        }
    }
    let (most, who) = top?;
    let keeps = last.filter(|(points, _)| most - points < SWITCH);
    Some(keeps.map_or(who, |(_, old)| old))
}
