//! Звери из котла на экране (ADR-029): мышка, саламандра, ящерица, пингвин, крот, улитка, мячик и
//! белка (`_draw_mouse` и семь её соседей из scripts/entities/player.gd). Окрас и бубенчик у них
//! котика: себя узнаёт и хозяин, и товарищ по сети. В смеси на теле первого зверя сидит голова
//! второго, а песок вместо ящерки даёт тирекса. Как звери двигаются — в `hero/form.rs`.

mod ball;
mod head;
mod lizard;
mod mole;
mod mouse;
mod penguin;
mod salamander;
mod snail;
mod squirrel;

use crate::{
    body::Space,
    canvas::{Canvas, Rect},
    cat::{self, Gait, Look},
    catalog::{Form, Rgba, Tile},
    hero::{self, Hero, Side, MOUSE},
    math::{cos, round, sin, Vec2},
    shadow,
    world::{Spell, Walker},
};
use core::f64::consts::FRAC_PI_2;

const DARK: Rgba = Rgba::opaque(0x2A1E24);
const PINK: Rgba = Rgba::opaque(0xF2A0B4);
const BELL: Rgba = Rgba::opaque(0xF2C230);
const HURT: Rgba = Rgba::rgb(1.0, 0.45, 0.45);
const GRAIN: Rgba = Rgba::rgb(0.96, 0.85, 0.6);
/// Сквозь песок ящерица видна вот настолько.
const SUNK: f64 = 0.85;
/// Ступни от середины тела.
const FEET: f32 = 11.;
/// Медленнее этого зверь стоит (`Player.MOVE_EPS`).
const STILL: f64 = 12.;
/// Быстрее этого пингвин плывёт на пузе.
const DIVES: f64 = 30.;
/// Житель-мячик подпрыгивает на столько пикселей, и как часто.
const HOP: f64 = 7.;
const HOP_RATE: f64 = 6.;

/// Чем зверь занят, если не стоит и не бежит.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub enum Stance {
    #[default]
    Stands,
    /// Белка в прыжке: вытянулась, хвост за спиной.
    Leaps,
    /// Белка на стволе, головой вверх.
    Climbs,
    /// Пингвин на пузе: едет по снегу или плывёт.
    Slides,
    /// Ящерица или тирекс в песке.
    Sinks,
    /// Улитка на стене или на потолке. `true` — не сползает.
    Clings(Side, bool),
    /// Мячик: насколько он сплющен и вытянут, от нуля до единицы, и на сколько повёрнут.
    Rolls {
        squash: f64,
        stretch: f64,
        turn: f64,
    },
}

/// Зверь в этом кадре.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Beast {
    pub body: Form,
    /// Чужая голова, от второго зелья.
    pub head: Option<Form>,
    /// Куда смотрит: 1 — вправо, −1 — влево.
    pub facing: i32,
    /// Фаза шага, пока он бежит.
    pub walk: Option<f64>,
    pub breath: f64,
    pub hurt: bool,
    /// Сколько секунд ещё открыта пасть и просили ли поменьше глитча: тогда голова не дрожит.
    pub roar: f64,
    pub calm: bool,
    pub stance: Stance,
}

impl Beast {
    /// Кого рисовать вместо котика. Последние секунды зелья рисунок мигает котиком.
    pub fn of(hero: &Hero, space: &Space, gait: &Gait) -> Option<Self> {
        let body = hero.looks_like()?;
        let (speed, rise) = (hero.velocity.x().abs(), hero.velocity.y());
        let swims = speed > DIVES && space.tile_at(hero.position) == Tile::WATER;
        let stance = match body {
            Form::Penguin if hero.gear.is_some() || swims => Stance::Slides,
            Form::Lizard if hero.in_sand(space) => Stance::Sinks,
            Form::Squirrel if hero.is_on_trunk() => Stance::Climbs,
            Form::Squirrel if !hero.on_ground => Stance::Leaps,
            Form::Snail => match hero.clings(space) {
                Side::Floor => Stance::Stands,
                side => Stance::Clings(side, rise <= 0.),
            },
            Form::Ball => ball::rolls(hero),
            _ => Stance::Stands,
        };
        let speed = if stance == Stance::Sinks {
            hero.velocity.length()
        } else {
            speed
        };
        let pose = gait.pose(hero, cat::Stance::Free);
        Some(Self {
            body,
            head: hero.shape.head,
            facing: pose.facing,
            walk: (speed > STILL).then_some(pose.walk),
            breath: pose.breath,
            hurt: gait.mood().hurt > 0.,
            roar: hero.roar,
            calm: false,
            stance,
        })
    }

    /// Заколдованный житель (`NpcSpell._pose`) и точка, вокруг которой его рисовать. Мячиком он
    /// подпрыгивает на месте, а мышка ниже него. `None` — рисунок мигнул котиком.
    pub fn of_walker(walker: &Walker) -> Option<(Self, Vec2)> {
        let (beast, at) = Self::enchanted(
            walker.spell?,
            walker.at,
            walker.facing,
            walker.stride,
            walker.breath,
        );
        Some((beast?, at))
    }

    /// Кукла NpcSpell повторяет шаг и дыхание жителя. Пушок всегда на месте (stride = 0).
    /// Когда сквозь чары проступает котик, ему остаётся та же точка рисунка.
    pub fn enchanted(
        spell: Spell,
        at: Vec2,
        facing: i32,
        stride: f64,
        breath: f64,
    ) -> (Option<Self>, Vec2) {
        let hop = match spell.body {
            Form::Ball => round(sin(spell.left * HOP_RATE).abs() * HOP).into(),
            _ => 0.,
        };
        let lower = match spell.body {
            Form::Mouse => (hero::SIZE.y() - MOUSE.y()) * 0.5,
            _ => 0.,
        };
        let at = at.offset(0., lower - hop);
        if hero::blinks(spell.left) {
            return (None, at);
        }
        let stance = match spell.body {
            Form::Ball => Stance::Rolls {
                squash: 0.,
                stretch: 0.,
                turn: 0.,
            },
            _ => Stance::Stands,
        };
        let beast = Self {
            body: spell.body,
            head: spell.head,
            facing,
            walk: (stride > 0.).then_some(stride),
            breath,
            hurt: false,
            roar: spell.roar,
            calm: false,
            stance,
        };
        (Some(beast), at)
    }

    /// Ширина тени. В песке и на стене тени нет.
    pub fn shadow(&self) -> Option<f64> {
        Some(match (self.body, self.stance) {
            (_, Stance::Sinks | Stance::Clings(..)) => return None,
            (Form::Ball, stance) => ball::Oval::of(stance).wide * 2.,
            (Form::Salamander, _) => 12.,
            (Form::Penguin | Form::Mole, _) => 11.,
            (Form::Lizard, _) if self.head.is_some() => 16.,
            (Form::Lizard, _) => 14.,
            _ => 10.,
        })
    }

    /// Тень под зверем, которого рисуют вокруг точки `at`.
    pub fn draw_shadow(&self, canvas: &mut Canvas, space: &Space, at: Vec2, on_ground: bool) {
        let Some(wide) = self.shadow() else { return };
        let size = if self.body == Form::Mouse {
            MOUSE
        } else {
            hero::SIZE
        };
        // Мышка мала: её тень и стоя ищет землю под ней.
        let grounded = on_ground && self.body != Form::Mouse;
        let feet = at.offset(0., size.y() * 0.5);
        shadow::draw(canvas, space, feet, grounded, wide);
    }

    /// Рисует зверя вокруг точки `at`, середины его тела.
    pub fn draw(&self, canvas: &mut Canvas, at: Vec2, look: Look) {
        canvas.move_to(at);
        let mut pen = Pen {
            canvas,
            left: self.facing < 0,
            look,
        };
        match self.body {
            Form::Mouse => mouse::draw(&mut pen, self),
            Form::Salamander => salamander::draw(&mut pen, self),
            // Песок в смеси — уже не ящерка.
            Form::Lizard if self.head.is_some() => lizard::draw_trex(&mut pen, self),
            Form::Lizard => lizard::draw(&mut pen, self),
            Form::Penguin => penguin::draw(&mut pen, self),
            Form::Mole => mole::draw(&mut pen, self),
            Form::Snail => {
                let (left, tilt) = snail::turned(self);
                let first = pen.canvas.list.len();
                pen.canvas.move_to(Vec2::default());
                pen.left = left;
                snail::draw(&mut pen, self);
                canvas.move_to(at);
                tilt.apply(canvas, first);
            }
            Form::Ball => ball::draw(&mut pen, self),
            Form::Squirrel => squirrel::draw(&mut pen, self),
            Form::Bird => {}
        }
    }

    /// Откуда у зверя растёт луч, которым он копает, от середины тела. Белка на стволе и в прыжке,
    /// как и пингвин на пузе, копают без луча.
    pub fn paw(&self) -> Option<Vec2> {
        let step = f64::from(self.step());
        let (ahead, down) = match (self.body, self.stance) {
            (Form::Penguin, Stance::Slides) | (Form::Squirrel, Stance::Climbs | Stance::Leaps) => {
                return None;
            }
            (Form::Ball, stance) => return Some(ball::Oval::of(stance).middle),
            (Form::Mouse, _) => (4., 1. - step),
            (Form::Salamander, _) => (6., -1.),
            (Form::Lizard, _) if self.head.is_some() => (8., -step),
            (Form::Lizard, _) => (10., 5.),
            (Form::Penguin | Form::Mole, _) => (6., 2.),
            (Form::Squirrel, _) => (6., 2. - step),
            (Form::Snail | Form::Bird, _) => (0., 0.),
        };
        Some(Vec2::new(f64::from(self.facing) * ahead, down))
    }

    /// На бегу лапы переставлены через раз.
    fn step(&self) -> f32 {
        self.walk
            .map_or(0., |walk| ((walk / FRAC_PI_2) as i64 % 2) as f32)
    }

    /// Дрожит целыми точками: `far` в обе стороны, столько радиан в секунду.
    fn sway(&self, speed: f64, far: f64) -> f32 {
        round(sin(self.breath * speed) * far) as f32
    }

    fn tinted(&self, color: Rgba) -> Rgba {
        if self.hurt {
            color.lerp(HURT, 0.6)
        } else {
            color
        }
    }
}

/// Прямоугольник рисунка и его цвет: `x`, `y`, ширина, высота.
type Dots = (f32, f32, f32, f32, Rgba);

/// Рисует вокруг середины тела. `x` — вперёд по взгляду, влево зверь отражается целиком.
struct Pen<'a> {
    canvas: &'a mut Canvas,
    left: bool,
    look: Look,
}

impl Pen<'_> {
    fn dots(&mut self, (left, top): (f32, f32), list: &[Dots]) {
        for &(x, y, w, h, color) in list {
            let x = left + x;
            let x = if self.left { -(x + w) } else { x };
            self.canvas.rect(Rect::new(x, top + y, w, h), color);
        }
    }

    /// Песчинки клубятся вокруг того, кто плывёт сквозь песок. Их не отражаем.
    fn grains(&mut self, middle: f64, (wide, tall): (f64, f64), breath: f64) {
        for k in 0..6 {
            let phase = breath * 2.6 + f64::from(k) * 1.7;
            let at = Vec2::new(sin(phase) * wide, middle + cos(phase * 1.3) * tall);
            let grain = Rect::new(at.x, at.y, 1., 1.);
            self.canvas.rect(grain, GRAIN.alpha(0.8));
        }
    }
}
