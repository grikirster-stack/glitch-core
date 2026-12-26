//! Котики-ниндзя на экране: что о них сказать, чем отбить звёздочку пальцем и как их нарисовать.
use super::{Press, Scene, GRAB};
use crate::PHONE;
use mur_glitch_core::{
    canvas::{Canvas, Rect},
    catalog::{Item, Place, Rgba, Throw},
    hero,
    math::Vec2,
    ninja::{self, Clan},
    paws::{Hands, REACH},
    pixels::Image,
    shadow,
    world::{Ninja, Omen},
};
use std::rc::Rc;

/// Ближе стольких точек к ниндзя подсказываем, как его расколдовать (`HUD.NINJA_HINT_REACH`).
const NEAR: f64 = 260.;
/// Столько шагов после касания тап ещё отбивает звёздочку (`TouchControls.STAR_TAP_FRAMES`).
const FRESH: u8 = 20;
/// Искорки над головой выше котика.
const TALL: f32 = 40.;

const PARRY: &str = if PHONE {
    "Тап, когда летит звёздочка"
} else {
    "Ниндзя рядом! ЛКМ по звёздочке её отобьёт"
};
const THROW: &str = if PHONE {
    "Тап - бросить звёздочку, целься во врага"
} else {
    "ПКМ - бросить звёздочку в ниндзя или в тень"
};

/// Палец, который отбивает звёздочки.
#[derive(Default)]
pub(super) struct Swing {
    held: bool,
    /// Столько шагов тап ещё свежий.
    fresh: u8,
    /// Этим тапом уже отбили: ни копать, ни строить он больше не будет.
    spent: bool,
}

impl Scene {
    /// Что сказать о ниндзя и их звёздочках после этого шага.
    pub(super) fn ninja_news(&self) -> Option<String> {
        let clan = Clan::of(self.world.land.biome).name;
        self.world.omens.iter().find_map(|omen| {
            Some(match *omen {
                Omen::Ambush if PHONE => format!(
                    "Пришли котики-ниндзя клана {clan} — они заколдованы! Тапни, когда летит \
                     звёздочка: она полетит обратно и расколдует котика"
                ),
                Omen::Ambush => format!(
                    "Пришли котики-ниндзя клана {clan} — они заколдованы! Нажми на летящую \
                     звёздочку: она полетит обратно и расколдует котика"
                ),
                Omen::Cracked { tell: true, .. } => {
                    "Чары треснули! Ещё один удар — и котик-ниндзя расколдован".into()
                }
                Omen::Stuck { teach: true, .. } => {
                    "Звёздочка воткнулась рядом! Подойди — заберёшь её и бросишь снова".into()
                }
                Omen::Dispelled { star: true, .. } => "Звёздочка ниндзя рассеяла тень!".into(),
                _ => return None,
            })
        })
    }

    /// Рядом заколдованный котик: чем его расколдовать.
    pub(super) fn parry_words(&self) -> Option<&'static str> {
        let hero = self.world.hero.position;
        let near = |ninja: &Ninja| ninja.is_spelled() && ninja.position.distance_to(hero) <= NEAR;
        self.world.ninjas.iter().any(near).then_some(PARRY)
    }

    /// В лапе звёздочка: её бросают.
    pub(super) fn throw_words(&self) -> Option<&'static str> {
        let held = self.world.bag.selected_stack().item;
        let place = self.world.catalog.item(held).place;
        (place == Place::Throw(Throw::Star)).then_some(THROW)
    }

    /// Заколдованный ниндзя под пальцем. Он выше тени, и палец берёт его издалека.
    pub(super) fn ninja_at(&self, at: Vec2) -> Option<Vec2> {
        let grab = GRAB + hero::SIZE.y() * 0.5;
        let hero = self.world.hero.position;
        let spelled = self.world.ninjas.iter().filter(|ninja| ninja.is_spelled());
        let mut places = spelled.map(|ninja| ninja.position);
        places.find(|ninja| ninja.distance_to(at) <= grab && ninja.distance_to(hero) <= REACH)
    }

    /// Звёздочка, которую отобьёт тап: та, что у пальца, а нет такой — ближняя к котику.
    pub(super) fn star_near(&self, tap: Vec2) -> Option<Vec2> {
        let hero = self.world.hero.position;
        let flying = self.world.stars.iter().filter(|star| !star.golden);
        let near = flying.map(|star| (star.position, star.position.distance_to(hero)));
        let near = near.filter(|&(_, away)| away <= REACH);
        let near = near.map(|(star, away)| {
            let aimed = star.distance_to(tap) <= GRAB;
            (star, if aimed { away - REACH } else { away })
        });
        near.min_by(|a, b| a.1.total_cmp(&b.1))
            .map(|(star, _)| star)
    }

    /// Пальцем в летящую звёздочку не попасть, поэтому её отбивает свежий тап куда угодно.
    pub(super) fn swing(&mut self, press: Press, hands: &mut Hands) {
        let swing = &mut self.swing;
        swing.fresh = match (press.main, swing.held) {
            (false, _) => 0,
            (true, false) => FRESH,
            (true, true) => swing.fresh.saturating_sub(1),
        };
        swing.held = press.main;
        swing.spent &= press.main;
        let star = (self.swing.fresh > 0)
            .then(|| self.star_near(self.under(press.at)))
            .flatten();
        self.swing.spent |= star.is_some();
        if self.swing.spent {
            (hands.dig, hands.place) = (star.is_some(), false);
        }
        hands.at = star.unwrap_or(hands.at);
    }

    fn ninjas_in(&self, frame: Rect) -> impl Iterator<Item = &Ninja> {
        let near = frame.grow(TALL);
        let ninjas = self.world.ninjas.iter();
        ninjas.filter(move |ninja| near.contains(ninja.position.x, ninja.position.y))
    }

    pub(super) fn draw_ninjas(&self, sketch: &mut Canvas, frame: Rect) {
        let clan = Clan::of(self.world.land.biome);
        for ninja in self.ninjas_in(frame) {
            let figure = ninja.figure();
            if figure.hired.is_none() {
                // У того, кто остаётся работать, тень своя.
                let feet = ninja.position.offset(0., hero::SIZE.y() * 0.5);
                sketch.move_to(Vec2::default());
                shadow::draw(sketch, &self.space(), feet, ninja.on_ground, shadow::CAT);
            }
            sketch.move_to(ninja.position);
            ninja::draw(sketch, &figure, &clan);
        }
        sketch.move_to(Vec2::default());
    }

    /// Зрачки ниндзя светятся в темноте.
    pub(super) fn draw_ninja_eyes(&self, sketch: &mut Canvas, frame: Rect) {
        for ninja in self.ninjas_in(frame) {
            sketch.move_to(ninja.position);
            ninja::eyes(sketch, &ninja.figure());
        }
        sketch.move_to(Vec2::default());
    }

    pub(super) fn draw_stars(&self, sketch: &mut Canvas) {
        let blade = Clan::of(self.world.land.biome).blade;
        let hero = &self.world.hero;
        for star in &self.world.stars {
            let near = !hero.is_dead() && star.position.distance_to(hero.position) <= REACH;
            sketch.move_to(star.position);
            ninja::star(sketch, blade, star.golden, star.spin, near);
        }
        sketch.move_to(Vec2::default());
    }
}

/// Звёздочка, которая торчит из стены: значок меньше лежащего и под углом (`ItemEntity._draw`).
/// Два наклона, в клетках они чередуются.
pub(super) struct Pins([Rc<Image>; 2]);

impl Pins {
    /// Сторона картинки и сторона значка на ней.
    const SIDE: i32 = 14;
    const ICON: f64 = 10.;
    /// Синус и косинус наклона в полрадиана.
    const TURN: (f64, f64) = (0.479_425_5, 0.877_582_6);

    pub fn new(icon: &Image) -> Self {
        let (sin, cos) = Self::TURN;
        Self([sin, -sin].map(|sin| {
            let mut pin = Image::new(Self::SIDE, Self::SIDE);
            let scale = f64::from(icon.width) / Self::ICON;
            let half = f64::from(Self::SIDE) * 0.5;
            for (i, pixel) in (0..).zip(&mut pin.pixels) {
                let x = f64::from(i % Self::SIDE) + 0.5 - half;
                let y = f64::from(i / Self::SIDE) + 0.5 - half;
                let from =
                    |along: f64| (along * scale + f64::from(icon.width) * 0.5).floor() as i32;
                let (u, v) = (from(x * cos + y * sin), from(y * cos - x * sin));
                if (0..icon.width).contains(&u) && (0..icon.height).contains(&v) {
                    *pixel = icon.pixels[(v * icon.width + u) as usize];
                }
            }
            Rc::new(pin)
        }))
    }

    pub fn draw(&self, sketch: &mut Canvas, (x, y): (i32, i32), alpha: f64) {
        let image = &self.0[((x + y) % 2) as usize];
        let half = f64::from(Self::SIDE) * -0.5;
        sketch.picture(image, Vec2::new(half, half), Rgba::WHITE.alpha(alpha));
    }
}

/// Кто сейчас торчит в стенах, рисуется звёздочкой: других таких вещей нет.
pub(super) const PINNED: Item = Item::NINJA_STAR;
