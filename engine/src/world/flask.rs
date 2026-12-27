//! Склянки (scripts/entities/water_flask.gd): котик бросает их дугой туда, куда показывает. Вода из
//! склянки гасит лаву издалека, а брызги зелья превращают котиков рядом: и жителей, и друзей (ADR-029
//! § 19).

use super::{ninja::touches, potion::number_of, GameWorld, Input, Omen, STEP};
use crate::{
    body::cell_of,
    catalog::{balance::*, Form, Place},
    math::{ceil, Vec2},
    paws::inside,
    sound::Sound,
    state::State,
    worldgen::Cell,
};
use alloc::{string::String, vec::Vec};

const GRAVITY: f64 = 900.0;
const MAX_FALL: f64 = 520.0;
/// Путь за шаг проверяем через столько пикселей: быстрая склянка не проскакивает тонкую стенку.
const STRIDE: f64 = 4.0;
/// Скорость вращения рисунка.
const SPIN: f64 = 12.0;
/// Бросают из точки на столько выше середины тела, а не показали, куда, — на столько вперёд.
const HAND_UP: f64 = 6.0;
const AHEAD: f64 = 64.0;
/// Номера склянок идут по кругу.
const NUMBERS: u32 = 0xFFFF;

/// Склянка в полёте.
#[derive(Clone, Copy, Debug, PartialEq, State)]
pub struct Flask {
    pub position: Vec2,
    velocity: Vec2,
    /// Часы вращения.
    pub spin: f64,
    /// Чьё в ней зелье. `None` — вода.
    pub potion: Option<Form>,
    life: f64,
    number: u32,
    /// Номер игрока, который её бросил: сам он не превратится.
    by: i64,
}

/// Скорость, с которой склянка долетит дугой от одной точки до другой. Далеко силы броска не хватит,
/// и она упадёт раньше.
fn lob(from: Vec2, to: Vec2, gravity: f64) -> Vec2 {
    let way = to - from;
    let time = (way.length() / FLASK_THROW).clamp(FLASK_T_MIN, FLASK_T_MAX);
    let up = way.y() / time - 0.5 * gravity * time;
    Vec2::new(way.x() / time, up).limit_length(FLASK_THROW_MAX)
}

impl Flask {
    /// Склянка в числах: по ним её сверяют с игрой.
    pub fn numbers(&self) -> [f64; 8] {
        [
            self.position.x(),
            self.position.y(),
            self.velocity.x(),
            self.velocity.y(),
            self.life,
            self.spin,
            self.number.into(),
            number_of(self.potion),
        ]
    }

    /// Летит дальше или разбилась.
    fn step(&mut self, world: &mut GameWorld) -> bool {
        self.spin += STEP * SPIN;
        self.life -= STEP;
        if self.life <= 0.0 {
            world.shatter(self);
            return false;
        }
        let fall = self.velocity.y() + GRAVITY * world.traits.world_gravity * STEP;
        self.velocity.y = fall.min(MAX_FALL) as f32;
        let way = self.velocity * STEP;
        let strides = ceil(way.length() / STRIDE).max(1);
        for _ in 0..strides {
            let next = self.position + way / f64::from(strides);
            if world.stops_flask(next) {
                world.shatter(self);
                return false;
            }
            self.position = next;
            let hits = |world: &GameWorld| {
                world.street_cat_at(next, 0.0).is_some() || !world.friends_by(self, 0.0).is_empty()
            };
            if self.potion.is_some() && hits(world) {
                world.shatter(self);
                return false;
            }
        }
        true
    }
}

impl GameWorld {
    /// Летят первые `flying` склянок: остальные бросили на этом шаге.
    pub(super) fn move_flasks(&mut self, flying: usize) {
        let mut flasks = core::mem::take(&mut self.flasks);
        let thrown = flasks.split_off(flying);
        flasks.retain_mut(|flask| flask.step(self));
        flasks.extend(thrown);
        self.flasks = flasks;
    }

    /// Котик бросает склянку из лапы туда, куда показывает (`Player._throw_flask`).
    pub(super) fn throw_flask(&mut self, input: Input) {
        if self.paws.throw > 0.0 {
            return;
        }
        let (hero, aim) = (&self.hero, input.hands.at);
        let hand = hero.position.offset(0.0, -HAND_UP);
        let is_aimed = aim.x.is_finite() && aim.y.is_finite() && (aim - hand).length() >= 2.0;
        let to = if is_aimed {
            aim
        } else {
            hand + Vec2::new(f64::from(hero.facing) * AHEAD, 0.0)
        };
        let gravity = GRAVITY * self.traits.world_gravity;
        let held = self.bag.selected_stack().item;
        let potion = held.flask_potion();
        let potion = potion.and_then(|potion| match self.catalog.item(potion).place {
            Place::Wave(form) => Some(form),
            _ => None,
        });
        self.paws.throw = STAR_THROW_CD;
        self.bag.spend_held();
        self.thrown = self.thrown % NUMBERS + 1;
        self.flasks.push(Flask {
            position: hand,
            velocity: lob(hand, to, gravity),
            spin: 0.0,
            potion,
            life: FLASK_LIFE,
            number: self.thrown,
            by: self.uid,
        });
        self.hear(Sound::Place, -10.0, 1.9);
    }

    /// Разобьётся ли склянка в этой точке: о землю, о воду, о лаву или о край мира.
    fn stops_flask(&self, at: Vec2) -> bool {
        let (x, y) = cell_of(at);
        let space = self.space();
        !inside((x, y)) || space.tile(x, y).is_liquid() || space.def(x, y).solid
    }

    /// Места игроков, до которых от склянки не больше `margin` пикселей: под небом и кроме того, кто её
    /// бросил.
    fn friends_by(&self, flask: &Flask, margin: f64) -> Vec<usize> {
        let reaches = |&who: &usize| {
            let cat = self.cat(who);
            let is_target = cat.is_outside() && self.uid_of(who) != flask.by;
            is_target && touches((cat.position, cat.size()), margin, flask.position)
        };
        (0..self.players()).filter(reaches).collect()
    }

    /// Склянка разбилась там, куда успела долететь. Вода выливается в эту клетку, а стоит в ней
    /// постройка — в соседнюю.
    fn shatter(&mut self, flask: &Flask) {
        let at = flask.position;
        if let Some(form) = flask.potion {
            let by = self.seat_of(flask.by);
            let by = by.map_or(String::new(), |who| self.nick_of(who).into());
            for who in self.friends_by(flask, PRANK_SPLASH) {
                self.as_cat(who, |world| world.douse(form, &by));
            }
            self.bewitch(at, form, flask.number);
        } else {
            let (x, y) = cell_of(at);
            let cells = [(0, 0), (0, -1), (-1, 0), (1, 0), (0, 1)];
            let mut cells = cells.map(|(dx, dy)| (x + dx, y + dy)).into_iter();
            cells.any(|(x, y)| {
                self.building_at(Cell { x, y }).is_none() && self.pour(x, y, FLASK_WATER) > 0
            });
        }
        let potion = flask.potion;
        self.omens.push(Omen::Shattered { at, potion });
    }
}
