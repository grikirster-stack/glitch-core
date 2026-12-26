//! Канатка в кадре: канаты, гондолы и что с ними сделают клавиши.
use super::{words, Scene, TAP};
use crate::PHONE;
use mur_glitch_core::{
    art::SIZE,
    canvas::{self, Rect},
    math::Vec2,
    street::{self, CabinLook},
    world::{Cabin, Lift},
};

/// Гондолу видно и немного за краем кадра.
const MARGIN: f32 = 3. * SIZE as f32;

impl Scene {
    /// Канаты и гондолы на них. Котик стоит внутри, а не перед ними.
    pub(super) fn draw_cable(&self, sketch: &mut canvas::Canvas, frame: Rect) {
        sketch.move_to(Vec2::default());
        for (from, to) in self.world.cable.ropes() {
            street::rope(sketch, from, to);
        }
        for cabin in self.cabins(frame) {
            let look = CabinLook {
                is_automatic: self.world.is_automatic(cabin),
                is_moving: cabin.is_moving,
                load: cabin.load(),
            };
            sketch.move_to(cabin.floor().rounded());
            street::cabin(sketch, look);
        }
    }

    /// Передние стенки гондол — поверх седока.
    pub(super) fn draw_cabin_fronts(&self, sketch: &mut canvas::Canvas, frame: Rect) {
        for cabin in self.cabins(frame) {
            sketch.move_to(cabin.floor().rounded());
            street::cabin_front(sketch);
        }
    }

    fn cabins(&self, frame: Rect) -> impl Iterator<Item = &Cabin> {
        let seen = frame.grow(MARGIN);
        let cabins = self.world.cable.cabins.iter();
        cabins.filter(move |cabin| {
            let Vec2 { x, y } = cabin.floor();
            seen.contains(x, y)
        })
    }

    /// Гондола рядом или та, в которой котик едет: что с ней сделает E. `true` — на телефоне
    /// это ещё и кнопка.
    pub(super) fn cabin_words(&self) -> Option<(&'static str, bool)> {
        let cabin = self.world.cabin_at_hand()?;
        let rides = self.world.hero.ride.is_some();
        let words = match (rides, cabin.is_moving) {
            (false, false) if PHONE => "Сесть в гондолу",
            (false, false) => "Гондола. E - сесть",
            (false, true) => "Гондола едет, подожди её у опоры",
            (true, false) if PHONE => "Выйти из гондолы",
            (true, false) => "E - выйти, пробел - выпрыгнуть",
            (true, true) if PHONE => "Стрелка вверх - выпрыгнуть",
            (true, true) => "Гондола едет. Пробел - выпрыгнуть",
        };
        Some((words, !cabin.is_moving))
    }

    /// Плашка гондолы — та же клавиша E.
    pub(super) fn tap_cabin(&mut self) -> bool {
        let is_near = self.world.cabin_at_hand().is_some();
        if is_near {
            self.tapped = (self.world.hero.position, TAP);
        }
        is_near
    }

    /// Что за шаг вышло с канаткой. Как ездить, говорим один раз.
    pub(super) fn hear_lift(&mut self) {
        let Some(lift) = self.world.lift else { return };
        let knows = lift == Lift::Boarded && std::mem::replace(&mut self.has_ridden, true);
        if !knows {
            self.say(&words::cable::lift(lift, self.world.hero.ride.is_some()));
        }
    }
}
