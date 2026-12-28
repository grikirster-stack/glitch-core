//! Тень налёта: идёт к постройке сквозь свет своей дорогой, запрыгивает на уступы и грызёт то, к чему
//! пришла. Героя она не ищет и не бьёт.

use super::{middle, spot, Mood, Phantom, BODY, JUMP, STEP};
use crate::{
    catalog::balance::{RAID_CONTACT_MAX, RAID_GNAW},
    math::{move_toward, Vec2},
    night::Shadow,
    rng::Rng,
    state::State,
    world::{raid::ground::LEAP, GameWorld},
    worldgen::Cell,
};

/// С какого расстояния тень вцепляется в постройку и раз в сколько секунд та хрустит.
const REACH: f64 = 18.0;
const CRUNCH: f64 = 0.8;
/// Курс к постройке даётся на столько секунд, на последней он обновляется.
const COURSE: f64 = 8.0;
const RENEWED: f64 = 1.0;
/// Вцепившись, тень тормозит: с разбега она проехала бы почти всю клетку.
const BRAKE: f64 = 2700.0;
/// Тело ниже обычного и опущено к полу: иначе в дверь в одну клетку не пройти.
const LOW: Vec2 = Vec2 { x: 10.0, y: 12.0 };
const SUNK: f64 = 2.0;
/// С какого расстояния от середины уступа прыгать: ближе в него упрётся голова.
const TAKE_OFF: core::ops::RangeInclusive<f64> = 13.0..=18.0;

#[derive(Clone, Copy, Debug, Default, State)]
pub(super) struct Raider {
    /// Сколько секунд уже грызла. Отогнали — счёт стоит, вернулась — грызёт дальше.
    gnawed: f64,
    /// Грызёт прямо сейчас.
    gnaws: bool,
    /// О том, что дошла, уже сказала.
    told: bool,
    /// Через сколько секунд постройка хрустнет снова.
    crunch: f64,
}

impl Phantom {
    pub(in crate::world) fn raider(at: Vec2, target: Vec2, dice: &mut Rng) -> Self {
        let mut shade = Self::new(Shadow::Echo, at, 0, dice);
        shade.raid = Some(Raider::default());
        shade.call(RAID_CONTACT_MAX, target, false);
        shade
    }

    /// Тень налёта.
    pub fn is_raider(&self) -> bool {
        self.raid.is_some()
    }

    /// Грызёт постройку прямо сейчас.
    pub fn is_gnawing(&self) -> bool {
        self.raid.is_some_and(|raider| raider.gnaws)
    }

    /// Сколько секунд она уже грызла.
    pub(in crate::world) fn gnawed(&self) -> f64 {
        self.raid.map_or(0.0, |raider| raider.gnawed)
    }

    /// Насколько постройка ещё вздрагивает от последнего укуса.
    pub(in crate::world) fn shiver(&self) -> f64 {
        const CALMS: f64 = 2.0;
        let crunch = self.raid.map_or(0.0, |raider| raider.crunch);
        (1.0 - (CRUNCH - crunch) * CALMS).max(0.0)
    }

    /// Грызть с того места, на котором игру записали.
    pub(in crate::world) fn gnaw_on(&mut self, seconds: f64) {
        if let Some(raider) = &mut self.raid {
            raider.gnawed = seconds;
        }
    }

    /// Сколько ей осталось до постройки: по дороге, а нет дороги — напрямик.
    pub(in crate::world) fn way_left(&self, at: Vec2) -> f64 {
        let ahead = self.route.ahead() as f64 * 16.0;
        self.position.distance_to(at).max(ahead)
    }

    /// Держать курс: идти к постройке, пока налёт не кончится.
    pub(in crate::world) fn keep_course(&mut self, at: Vec2) {
        if self.approach <= RENEWED {
            self.call(COURSE, at, false);
        }
    }

    /// Прежнюю постройку унесли: идти к другой и грызть её с начала.
    pub(in crate::world) fn turn_to(&mut self, at: Vec2) {
        if let Some(raider) = &mut self.raid {
            (raider.gnawed, raider.told) = (0.0, false);
        }
        self.call(COURSE, at, false);
    }

    /// Идёт своей дорогой: налёт — к постройке, лазутчик — к копилке.
    pub(super) fn is_on_raid(&self) -> bool {
        self.raid.is_some() && self.approach > 0.0 || self.is_spy() && self.mood == Mood::Chase
    }

    /// Последняя клетка дороги — сама постройка. Пола под ней может и не быть: тень подпрыгнет и
    /// вцепится.
    pub(super) fn takes_last_leap(&self) -> bool {
        self.is_on_raid() && self.route.ahead() == 1
    }

    /// Тело тени и насколько оно опущено к полу.
    pub(super) fn build(&self) -> (Vec2, f64) {
        if self.is_small() {
            (LOW, SUNK)
        } else {
            (BODY, 0.0)
        }
    }

    /// Сколько клеток нужно тени в высоту.
    pub(super) fn tall(&self) -> i32 {
        if self.is_small() {
            1
        } else {
            2
        }
    }

    /// Уступ выше тени, а под его краем пусто: стены перед собой она не видит и с ходу прошла бы под
    /// край. Встаёт рядом с ним, прыгает прямо вверх и шагает на уступ. Так же — к постройке, под
    /// которой выкопали яму.
    pub(super) fn climb_ledge(&mut self, world: &GameWorld, way: Vec2) -> Vec2 {
        let Some((from, to)) = self.route.step().filter(|_| self.is_small()) else {
            return way;
        };
        let back = from.x - to.x;
        let under = Cell { x: to.x, y: from.y };
        let is_ledge = (1..=LEAP).contains(&(from.y - to.y)) && back.abs() == 1;
        let edge = middle(to);
        if !is_ledge || world.paths.is_solid(under) || self.position.y() <= edge.y() + 1.0 {
            return way;
        }
        if !self.on_ground {
            return Vec2::default();
        }
        let back = f64::from(back);
        let off = (self.position.x() - edge.x()) * back;
        if off < *TAKE_OFF.start() {
            Vec2::new(back, 0.0)
        } else if off > *TAKE_OFF.end() {
            Vec2::new(-back, 0.0)
        } else {
            self.velocity = Vec2::new(0.0, -JUMP);
            self.on_ground = false;
            Vec2::default()
        }
    }

    /// Грызёт — стоит на месте, а если под постройкой выкопали яму, висит на ней.
    pub(super) fn hold_on(&mut self, world: &GameWorld) {
        self.velocity.x = move_toward(self.velocity.x(), 0.0, BRAKE * STEP) as f32;
        let hold = spot(self.position);
        let under = Cell {
            y: hold.y + 1,
            ..hold
        };
        if !world.paths.is_solid(under) {
            self.velocity.y = ((middle(hold).y() - self.position.y()) * 6.0) as f32;
        }
    }

    /// Дошла до постройки — грызёт. Догрызла — та сломана, а тень уходит.
    pub(super) fn gnaw(&mut self, world: &mut GameWorld) {
        let there = spot(self.lead);
        let is_there = spot(self.position) == there && self.position.distance_to(self.lead) < REACH;
        let is_awake = self.mood == Mood::Chase && self.stun <= 0.0;
        let is_near = is_there && is_awake && self.is_on_raid();
        let Some(raider) = &mut self.raid else { return };
        raider.gnaws = is_near;
        if !is_near {
            return;
        }
        if !core::mem::replace(&mut raider.told, true) {
            world.hear_gnawing();
        }
        raider.gnawed += STEP;
        if raider.gnawed >= RAID_GNAW {
            raider.gnaws = false;
            self.alive = false;
            world.break_prey(there);
            return;
        }
        raider.crunch -= STEP;
        if raider.crunch <= 0.0 {
            raider.crunch = CRUNCH;
            world.crunch(there);
        }
    }
}
