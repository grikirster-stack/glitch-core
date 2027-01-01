//! Друг со звезды в гостях на экране: слетает с неба на падающей звезде, бежит за котиком, говорит облачком, а в
//! сумерках прыгает домой. Рисунок — в [`mur_glitch_core::afar::art`], ходит он в мире.
#[cfg(test)]
mod tests;

use super::{folk, pages::Said, Scene};
use mur_glitch_core::{
    afar::{
        art::{Portrait, FRAME_AROUND},
        Name, Temper,
    },
    body::cell_of,
    canvas::{Canvas, Rect},
    catalog::Rgba,
    echo::tone,
    fog,
    math::Vec2,
    world::{Deed, StarGuest},
};

/// Ближе стольких точек к нему видно, как его зовут.
const NAMED: f64 = 60.;
/// Букв в строке облачка и его низ над лапками.
const COLUMNS: usize = 26;
const LOW: i32 = -30;
/// Облачко со словами за эту рамку не выходит.
const REACH: Rect = Rect::new(-190., -150., 380., 260.);
/// Слетает он за столько секунд с такой высоты и на столько же прыгает домой.
pub(super) const LANDS: f64 = 0.45;
const LEAPS: f64 = 0.6;
const HIGH: f64 = 230.;
/// Хвост падающей звезды: сколько в нём искр, через сколько точек и какой ширины первая.
const TAIL: (i32, f64, f64) = (12, 7., 7.);
/// Кончики ушек над лапками.
const EARS: f64 = -18.;

/// На сколько точек он над землёй, когда лететь осталось такую долю пути.
pub(super) fn height(share: f64) -> f64 {
    HIGH * share.min(1.) * share.min(1.)
}

/// Хвост падающей звезды остаётся там, откуда друг летит, — над ушками или под лапками, но не под землёй: белый посередине и
/// цвета его имени по краям.
pub(super) fn draw_tail(canvas: &mut Canvas, name: Name, (up, falls): (f64, bool), bright: f64) {
    let color = tone(name.notes()[0]);
    let (count, gap, size) = TAIL;
    for i in 0..count {
        let left = 1. - f64::from(i) / f64::from(count);
        let away = gap * (f64::from(i) + 0.5);
        let y = if falls { EARS - away } else { away };
        if y > up {
            break;
        }
        let (y, tall) = (y.round() as f32, gap as f32);
        for (share, color) in [(1., color), (0.4, Rgba::WHITE)] {
            let half = (0.5 * size * share * left).round().max(1.) as f32;
            let spark = Rect::new(-half, y - tall * 0.5, half * 2., tall);
            canvas.rect(spark, color.alpha(bright * left));
        }
    }
}

impl Scene {
    fn guest_in(&self, frame: Rect, around: Rect) -> Option<&StarGuest> {
        let guest = self.world.afar.horn.guest.as_ref()?;
        let is_seen = !self.world.hero.indoors && around.moved(guest.at).intersects(frame);
        is_seen.then_some(guest)
    }

    /// На сколько точек он над землёй и летит ли вниз. `None` — стоит на ней.
    fn guest_flight(&self, guest: &StarGuest) -> Option<(f64, bool)> {
        if self.less_glitch {
            return None;
        }
        let (share, falls) = match guest.leaps {
            Some(since) => (since / LEAPS, false),
            None => (1. - guest.landed / LANDS, true),
        };
        (share > 0.).then(|| (height(share), falls))
    }

    fn guest_portrait(&self, guest: &StarGuest) -> (Vec2, Portrait) {
        let speaks = guest.speech().is_some_and(|speech| speech.age < 1.6);
        let up = self.guest_flight(guest).map_or(0., |(up, _)| up);
        let portrait = Portrait {
            name: guest.name,
            // Дом его остался на звезде: ни мешка, ни коробки с ним нет.
            temper: Temper::Rascal,
            time: guest.time,
            facing: guest.facing,
            runs: guest.walks,
            speaks,
            is_friend: true,
            is_lit: true,
            is_shut: false,
            struck: guest.landed,
            cheer: guest.cheer,
            calm: self.less_glitch,
        };
        (guest.at.offset(0., -up), portrait)
    }

    pub(super) fn draw_guest(&self, sketch: &mut Canvas, frame: Rect) {
        let Some(guest) = self.guest_in(frame, REACH) else {
            return;
        };
        let (at, portrait) = self.guest_portrait(guest);
        if FRAME_AROUND.moved(at).intersects(frame) {
            sketch.move_to(at);
            self.draw_star_tail(sketch, guest, 0.55);
            portrait.draw(sketch);
        }
        let is_near = self.world.hero.position.distance_to(guest.at) < NAMED;
        let is_still = !guest.walks && guest.speech().is_none();
        if is_near && is_still && self.guest_flight(guest).is_none() {
            let name = guest.name.title();
            let name = self.lang.song(&name).unwrap_or(name);
            sketch.move_to(at);
            folk::draw_name(sketch, &self.lang.shout(&name));
        }
        sketch.move_to(Vec2::default());
    }

    /// Круги, когда он слетел, ореол, сердечки и хвост падающей звезды.
    pub(super) fn draw_guest_lights(&self, shine: &mut Canvas, frame: Rect) {
        let Some(guest) = self.guest_in(frame, REACH) else {
            return;
        };
        let (x, y) = cell_of(guest.body());
        if fog::hides(&self.world.explored, x, y) {
            return;
        }
        let (at, portrait) = self.guest_portrait(guest);
        shine.move_to(guest.at);
        portrait.rings(shine);
        shine.move_to(at);
        portrait.shine(shine);
        self.draw_star_tail(shine, guest, 0.7);
        shine.move_to(Vec2::default());
    }

    /// Днём хвост видно на светлом небе, а ночью он ещё и светится.
    fn draw_star_tail(&self, canvas: &mut Canvas, guest: &StarGuest, bright: f64) {
        if let Some(flight) = self.guest_flight(guest) {
            draw_tail(canvas, guest.name, flight, bright);
        }
    }

    pub(super) fn draw_guest_speech(&self, sketch: &mut Canvas, frame: Rect) {
        if let Some((at, bubble, room)) = self.guest_bubble(frame) {
            sketch.move_to(at);
            bubble.draw(sketch, at, room);
            sketch.move_to(Vec2::default());
        }
    }

    /// Пока он летит, облачка не видно.
    pub(super) fn guest_bubble(&self, frame: Rect) -> Option<Said> {
        let guest = self.guest_in(frame, REACH)?;
        let speech = guest
            .speech()
            .filter(|_| self.guest_flight(guest).is_none())?;
        let bubble = self.bubble(&speech, COLUMNS, LOW);
        Some(self.unveiled((guest.at, bubble, frame)))
    }

    /// Буква E встаёт у него под лапками.
    pub(super) fn guest_aimed(&self) -> Option<Vec2> {
        let is_his = self.target()?.deed == Deed::Guest;
        is_his.then(|| self.world.guest_at_hand())?
    }

    /// Плашка: что сделает клавиша E. Подсказкам о вещи в лапе она уступает: гость рядом весь день.
    pub(super) fn guest_words(&self) -> Option<String> {
        let is_his = self.target()?.deed == Deed::Guest;
        let talks = self.world.afar.horn.guest.as_ref()?.speech().is_some();
        let words = if talks {
            "E - дальше"
        } else {
            "E - поговорить"
        };
        is_his.then(|| words.into())
    }
}
