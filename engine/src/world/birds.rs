//! Ночные птицы (`Game._tick_birds` и scripts/entities/bird.gd, ADR-025). Стая прилетает не каждую
//! ночь, кружит над котиком и ныряет к нему — тут её и сбивают. Со сбитой птицы падает перо, а
//! изредка и элитры. Сачком птицу ловят живой: перо она оставит и так, а сама улетит.

mod bird;

pub use bird::{Bird, Flight};

use super::{mates::pick, Cause, GameWorld, Omen};
use crate::{
    catalog::{balance::*, Item},
    inventory::Stack,
    math::Vec2,
    rng::Rng,
    sound::Sound,
    state::State,
};

const SALT: i64 = 0x4249_5244;
/// Рыбок за птицу (`Game.FISH_BIRD`).
const FISH: i32 = 2;
/// Когти бьют птицу не дальше стольких пикселей от курсора, звёздочка задевает её ближе.
const SLASH: f64 = 20.0;
const STAR_HIT: f64 = 12.0;
/// После взмаха сачком лапы отдыхают столько секунд.
const NET_CD: f64 = 0.45;

/// Ночь какой смены уже разыграна.
#[derive(Clone, Copy, Debug, Default, State)]
pub(super) struct Flock {
    night: Option<i64>,
}

impl GameWorld {
    /// Раз за ночь решает, прилетит ли стая. Случай — от сида мира и номера смены, поэтому загрузка
    /// ночь не перебрасывает.
    pub(super) fn call_birds(&mut self) {
        let day = self.clock.day;
        let decided = self.flock.night == Some(day);
        if !self.rules().birds || !self.clock.is_night() || decided {
            return;
        }
        self.flock.night = Some(day);
        let salted = self.land.seed ^ SALT;
        let mut luck = Rng::new(salted.wrapping_add(day.wrapping_mul(7907)));
        if luck.chance(BIRD_NIGHT_CHANCE) {
            self.send_flock(salted.wrapping_add(day.wrapping_mul(131)));
        }
    }

    /// Стая прилетает из-за края экрана, случай у неё свой (`Game.spawn_bird_flock`).
    pub fn send_flock(&mut self, seed: i64) {
        let mut rng = Rng::new(seed);
        let guest = pick(&mut rng, &self.awake());
        let above_all = self.cat(guest).position;
        let count = rng.int(BIRD_FLOCK_MIN, BIRD_FLOCK_MAX);
        let side = if rng.chance(0.5) { 1.0 } else { -1.0 };
        for _ in 0..count {
            let aside = side * rng.between(380.0, 520.0);
            let above = -rng.between(140.0, 220.0);
            let at = self.clear_air(above_all.offset(aside, above));
            self.birds.push(Bird::new(at, rng.word()));
        }
        self.omens.push(Omen::Flock);
    }

    /// Ход птиц.
    pub(super) fn move_birds(&mut self) {
        let mut birds = core::mem::take(&mut self.birds);
        birds.retain_mut(|bird| bird.step(self));
        self.birds = birds;
    }

    /// Взмах достаёт до птицы под этим номером. Сачок длиннее когтей.
    pub(super) fn bird_at_hand(&self, at: Vec2) -> Option<usize> {
        let reach = if self.holds_net() { NET_REACH } else { SLASH };
        self.bird_near(at, reach)
    }

    fn holds_net(&self) -> bool {
        self.bag.selected_stack().item == Item::NET
    }

    fn bird_near(&self, at: Vec2, reach: f64) -> Option<usize> {
        let mut birds = self.birds.iter();
        birds.position(|bird| !bird.is_free && bird.position.distance_to(at) < reach)
    }

    /// Ударить птицу, а с сачком в лапе — поймать.
    pub(super) fn swing_at_bird(&mut self, number: usize, at: Vec2) {
        if self.holds_net() {
            self.hero.claws = NET_CD;
            self.hear(Sound::Pickup, -8.0, 1.6);
            self.net_bird(number, at);
        } else {
            self.hero.claws = CLAW_CD;
            self.omens.push(Omen::Slash { at });
            self.hurt_bird(number, CLAW_DMG);
        }
    }

    /// Звёздочка котика задела птицу.
    pub(super) fn strike_bird(&mut self, at: Vec2) -> bool {
        let hit = self.bird_near(at, STAR_HIT);
        if let Some(number) = hit {
            self.hurt_bird(number, STAR_THROW_DMG);
        }
        hit.is_some()
    }

    fn hurt_bird(&mut self, number: usize, damage: f64) {
        if !self.birds[number].hurt(damage, self.hero.position) {
            return;
        }
        let mut bird = self.birds.remove(number);
        let at = bird.position;
        self.purse.earn(FISH, Cause::Bird);
        let elytra = bird.has_elytra();
        if elytra {
            self.drops.toss(Stack::new(Item::ELYTRA, 1), at);
        }
        self.toss_feather(at);
        // Про элитры говорят вместо пера, и как им взмахнуть, расскажет следующая птица.
        let teach = !elytra && !core::mem::replace(&mut self.lessons.feather, true);
        self.omens.push(Omen::Downed {
            by: self.seated(),
            at,
            elytra,
            teach,
        });
    }

    /// Птицу рассмотрели и отпустили. Она идёт в альбом того, кто поймал.
    fn net_bird(&mut self, number: usize, aim: Vec2) {
        let bird = &mut self.birds[number];
        bird.let_go();
        let at = bird.position;
        self.purse.earn(FISH, Cause::Bird);
        self.toss_feather(at);
        let teach = !core::mem::replace(&mut self.lessons.feather, true);
        self.omens.push(Omen::Netted {
            by: self.seated(),
            at,
            aim,
            teach,
        });
        self.note_bird();
    }

    fn toss_feather(&mut self, at: Vec2) {
        let feathers = Stack::new(Item::FEATHER, BIRD_FEATHERS as u32);
        self.drops.toss(feathers, at);
    }

    /// Птица этого края теперь в альбоме. Мастерская его не трогает.
    pub(super) fn note_bird(&mut self) {
        if !self.is_workshop() {
            self.album.note(self.land.biome);
        }
    }
}
