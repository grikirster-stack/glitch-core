//! Превращения от зелий котла (ADR-029): у котика тело одного зверя, а от второго зелья — ещё и голова
//! другого (`mouse_begin`, `_mouse_tick` и такие же у остальных семи, `_prank_tick` и `_reset_forms` из
//! scripts/entities/player.gd).
//!
//! Как двигаются мячик, улитка, белка и ящерица — в [`super::ball`], [`super::snail`],
//! [`super::squirrel`] и [`super::lizard`]. Мышка, саламандра, пингвин и крот ходят как котик, только
//! быстрее или медленнее.

use super::{ball::Bounce, snail::Grip, squirrel::Perch, Ground, Hero, Traits, MAX_AIR, SIZE};
use crate::{
    body::{Space, Walker},
    catalog::{
        balance::{LAVA_BITE_GAP, POTION_WARN},
        Form, Item, Tile,
    },
    math::Vec2,
    state::State,
};

/// Мышка ниже котика.
pub(crate) const MOUSE: Vec2 = Vec2 { x: 12., y: 10. };
/// Кадр зверя и кадр котика, когда зелье вот-вот кончится, секунды.
const BLINK: f64 = 0.15;

/// Кем сейчас бегает котик.
#[derive(Clone, Copy, Debug, Default, PartialEq, State)]
pub struct Shape {
    /// Чьё у него тело. `None` — своё, хотя бы и птичье.
    pub body: Option<Form>,
    /// Чья голова: она досталась от второго зелья.
    pub head: Option<Form>,
    /// Заколдован брызгами склянки. Снимет чары «Расколдунчик» из этой породы.
    pub curse: Option<Item>,
    /// Сколько секунд осталось. Ноль — срок вышел, а котиком пока не стать: мышке тесно, саламандра в
    /// лаве, пингвин под водой, ящерица в песке.
    pub left: f64,
    pub(super) grip: Grip,
    pub(super) bounce: Bounce,
    pub(super) perch: Perch,
    /// Ящерица уже плывёт в песке.
    pub(super) digs: bool,
}

impl Shape {
    /// Таким его записали: с головой второго зверя или без неё. Чары и чужая голова без срока не
    /// держатся.
    pub(crate) fn restore(body: Form, head: Option<Form>, left: f64, curse: Option<Item>) -> Self {
        Self {
            body: Some(body),
            head: head.filter(|&head| left > 0. && head != body),
            curse: curse.filter(|_| left > 0.),
            left,
            ..Self::default()
        }
    }
}

/// Последние секунды зелья рисунок мигает: кадр зверь, кадр котик.
pub(crate) fn blinks(left: f64) -> bool {
    left > 0. && left <= POTION_WARN && left % (BLINK * 2.) < BLINK
}

/// Чем смесь отзывается на Q вместо импульса (`Player.mix_voice`).
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub enum Voice {
    /// Рык тирекса.
    Roar,
    /// Чих саламандры и чих пингвина.
    Fire,
    Ice,
}

impl Voice {
    /// Голос зверя с таким телом и такой головой. Песок в смеси — уже не ящерка, а тирекс, и он
    /// громче всех, а из огня и льда чихает голова.
    pub(crate) fn of(body: Form, head: Option<Form>) -> Option<Self> {
        let halves = [head?, body];
        if halves.contains(&Form::Lizard) {
            return Some(Self::Roar);
        }
        halves.into_iter().find_map(|half| match half {
            Form::Salamander => Some(Self::Fire),
            Form::Penguin => Some(Self::Ice),
            _ => None,
        })
    }

    /// Сколько секунд пасть открыта.
    pub fn seconds(self) -> f64 {
        match self {
            Self::Roar => 0.9,
            Self::Fire | Self::Ice => 0.8,
        }
    }
}

/// Чем кончилось зелье на этом шаге.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Ending {
    /// Снова котик.
    Cat(Form),
    /// Срок вышел, но пока он останется зверем.
    Stuck(Form),
}

impl Hero {
    /// Коробка тела. Середина её — положение героя.
    pub fn size(&self) -> Vec2 {
        if self.is(Form::Mouse) {
            MOUSE
        } else {
            SIZE
        }
    }

    /// У котика тело этого зверя.
    pub fn is(&self, form: Form) -> bool {
        self.shape.body == Some(form)
    }

    /// Тело или голова у него этого зверя.
    fn has(&self, form: Form) -> bool {
        self.is(form) || self.shape.head == Some(form)
    }

    /// Лап нет: он летит птичкой, бежит мышкой, ползёт улиткой или скачет мячиком.
    pub fn is_shaped(&self) -> bool {
        self.is_bird() || self.has_no_paws()
    }

    /// Не котик: выпил зелье или взмахнул пером.
    pub fn is_transformed(&self) -> bool {
        self.is_bird() || self.shape.body.is_some()
    }

    /// Мышку и новенького не замечают ни тени, ни ниндзя.
    pub fn is_unseen(&self) -> bool {
        let is_mouse =
            self.is(Form::Mouse) && self.shape.left > 0. || self.shape.head == Some(Form::Mouse);
        is_mouse || self.quiet > 0
    }

    /// Попадётся ли на глаза тени или ниндзя.
    pub(crate) fn is_noticed(&self) -> bool {
        self.is_outside() && !self.is_unseen()
    }

    /// Лава не жжётся, и в ней он плывёт.
    pub fn is_fireproof(&self) -> bool {
        self.has(Form::Salamander)
    }

    /// Под водой воздух не кончается.
    pub fn breathes_water(&self) -> bool {
        self.has(Form::Penguin)
    }

    /// Падает на домик, на мячик или на пушистый хвост, а после зелья — ещё раз так же мягко.
    pub(super) fn lands_softly(&self) -> bool {
        self.soft || self.has(Form::Snail) || self.has(Form::Ball) || self.is(Form::Squirrel)
    }

    /// Зверь в числах, для сверки: срок, мягкость, хватка улитки, мячик, белка, ящерица и рык.
    pub fn beast_numbers(&self) -> [f64; 13] {
        let flag = |on: bool| f64::from(u8::from(on));
        let Shape {
            left,
            grip,
            bounce,
            perch,
            digs,
            ..
        } = self.shape;
        let fir = |number: Option<usize>| number.map_or(-1., |number| number as f64);
        let [trunk, bough] = [perch.trunk, perch.bough].map(fir);
        [
            left,
            flag(self.soft),
            grip.wall.into(),
            flag(grip.ceiling),
            bounce.squash,
            bounce.roll,
            flag(bounce.drops),
            trunk,
            bough,
            perch.drop.1,
            flag(digs),
            self.roar,
            flag(self.is_unseen()),
        ]
    }

    /// Кого рисовать вместо котика. Последние секунды рисунок мигает.
    pub fn looks_like(&self) -> Option<Form> {
        self.shape.body.filter(|_| !blinks(self.shape.left))
    }

    /// Мышка, улитка или мячик.
    pub(super) fn has_no_paws(&self) -> bool {
        matches!(
            self.shape.body,
            Some(Form::Mouse | Form::Snail | Form::Ball)
        )
    }

    /// На чём он едет по снегу. Мышке, улитке и мячику снаряжение не по лапам, а пингвин едет на пузе,
    /// как на санках.
    pub fn rides_on(&self, gear: Option<Item>) -> Option<Item> {
        match self.shape.body {
            Some(Form::Penguin) => Some(Item::SLED),
            _ => gear.filter(|_| !self.has_no_paws()),
        }
    }

    pub(super) fn feet_y(&self) -> f64 {
        self.position.y() + self.size().y() * 0.5
    }

    /// Меняет тело, а ступни остаются на месте.
    fn reshape(&mut self, body: Option<Form>) {
        let was = self.size();
        self.shape.body = body;
        self.position.y += ((was.y() - self.size().y()) * 0.5) as f32;
    }

    /// Стал этим зверем на столько секунд. То же тело только заводит срок заново. `true` — при этом
    /// сложил крылья.
    pub(crate) fn turn_into(&mut self, form: Form, seconds: f64, traits: &Traits) -> bool {
        self.reshape(Some(form));
        self.shape.left = seconds;
        match form {
            Form::Salamander => self.burn = LAVA_BITE_GAP,
            Form::Penguin => self.air = MAX_AIR * traits.air,
            Form::Snail => (self.shape.grip, self.soft) = (Grip::default(), false),
            Form::Ball => {
                (self.shape.bounce, self.soft) = (Bounce::default(), false);
                self.climbing = false;
            }
            Form::Squirrel => self.soft = false,
            _ => {}
        }
        if !self.is_shaped() {
            return false;
        }
        // Мышке, улитке и мячику ни санки, ни крылья не по лапам.
        self.step_off();
        self.fold_wings()
    }

    /// Снова котик с любым зельем. Голова остаётся: её снимает [`Self::lose_head`].
    pub(crate) fn reset_shape(&mut self) {
        self.reshape(None);
        self.shape = Shape {
            head: self.shape.head,
            curse: self.shape.curse,
            ..Shape::default()
        };
        self.soft = false;
    }

    /// Превращение кончилось или осталось без срока — чужой головы и чар больше нет.
    pub(crate) fn lose_head(&mut self, traits: &Traits) {
        if self.shape.left > 0. {
            return;
        }
        if self.shape.head == Some(Form::Penguin) {
            self.air = MAX_AIR * traits.air;
        }
        (self.shape.head, self.shape.curse) = (None, None);
    }

    /// Сменил тело не на земле: сядет мягко.
    pub(crate) fn soften_landing(&mut self) {
        self.soft = !self.on_ground;
    }

    /// Чем он отзовётся на Q. `None` — обычный импульс.
    pub fn voice(&self) -> Option<Voice> {
        Voice::of(self.shape.body?, self.shape.head)
    }

    /// «Расколдунчик» действует, только пока котик заколдован: без чар это просто леденец.
    pub fn is_cured_by(&self, item: Item) -> bool {
        self.shape.curse.is_some() && item == Item::CURE_CANDY
    }

    /// Разинул пасть.
    pub(crate) fn open_mouth(&mut self, voice: Voice) {
        self.roar = voice.seconds();
    }

    /// Хватит ли котику места там, где сейчас мышка.
    pub(crate) fn fits_as_cat(&self, space: &Space) -> bool {
        let corner = Vec2::new(self.position.x() - SIZE.x() * 0.5, self.feet_y() - SIZE.y());
        !space.blocked_from(Walker::Hero, corner, SIZE)
    }

    /// В лаве хотя бы ступни: котик у самой поверхности соскользнул бы в неё.
    pub fn touches_lava(&self, space: &Space) -> bool {
        let soles = self.position.offset(0., self.size().y() * 0.5 - 1.);
        self.in_tile(space, Tile::LAVA) || space.tile_at(soles) == Tile::LAVA
    }

    /// Мешает ли что-нибудь этому зверю снова стать котиком.
    fn is_stuck(&self, form: Form, space: &Space) -> bool {
        match form {
            Form::Mouse => !self.fits_as_cat(space),
            Form::Salamander => self.touches_lava(space),
            Form::Penguin => self.head_in_water(space),
            Form::Lizard => self.in_sand(space),
            _ => false,
        }
    }

    /// Сколько ещё действует зелье. Зовём перед ходом. Уснул, вошёл в дом или сел в гондолу — оно
    /// кончается сразу.
    pub(crate) fn hold_shape(
        &mut self,
        space: &Space,
        ground: &impl Ground,
        traits: &Traits,
        dt: f64,
    ) -> Option<Ending> {
        let form = self.shape.body?;
        if form == Form::Ball {
            self.roll_on(dt);
        }
        self.shape.perch.wait(dt);
        let rests = self.nap.is_some() || self.ride.is_some() || self.indoors;
        let expires = self.shape.left > 0.;
        if expires {
            self.shape.left -= dt;
            if self.shape.left > 0. && !rests {
                return None;
            }
        }
        if !expires && self.is_stuck(form, space) {
            return None;
        }
        self.end_shape(space, ground, traits)
    }

    /// Срок вышел или котик съел «Расколдунчик»: он снова котик, если ему ничего не мешает.
    pub(crate) fn end_shape(
        &mut self,
        space: &Space,
        ground: &impl Ground,
        traits: &Traits,
    ) -> Option<Ending> {
        let form = self.shape.body?;
        let is_stuck = self.is_stuck(form, space);
        self.shape.left = 0.;
        if form == Form::Penguin {
            self.air = MAX_AIR * traits.air;
        }
        // Комната может стоять и над лавой, и над прудом, и над песком.
        if is_stuck && (form == Form::Mouse || !self.indoors) {
            return Some(Ending::Stuck(form));
        }
        let hangs = match form {
            Form::Snail | Form::Ball => !self.on_ground,
            Form::Squirrel => !self.on_ground || self.bough_under(ground).is_some(),
            _ => false,
        };
        if form == Form::Snail {
            self.climbing = false;
        }
        let was_soft = self.soft;
        self.reset_shape();
        self.soft = match form {
            Form::Snail | Form::Ball | Form::Squirrel => hangs,
            _ => was_soft,
        };
        Some(Ending::Cat(form))
    }
}
