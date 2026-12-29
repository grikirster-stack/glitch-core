//! Кукольный театр у Большого дерева на экране: сцена, гости на траве, их облачка и подсказка. Балаганчик рисует ядро
//! на месте антенны ([`mur_glitch_core::theater`]), представление ведёт мир.
#[cfg(test)]
mod tests;

use super::{
    folk::{self, Bubble},
    Scene,
};
use mur_glitch_core::{
    aerial::{Act, Site, Voice, FRAME_AROUND},
    afar::{art::Portrait, Temper},
    canvas::{Canvas, Rect},
    math::Vec2,
    theater::{Booth, HALF, MIDDLE},
    world::{Speaker, Spectator},
};

/// Гости сидят чуть ближе к игроку, чем балаганчик.
const NEARER: f64 = 3.;
/// Слетают они за столько секунд с такой высоты.
const LANDS: f64 = 0.4;
const FROM: f64 = 70.;
/// Букв в строке облачка. Тим и Кир говорят сбоку от сцены, выше своих ушек и имён, а гости — над крышей.
const COLUMNS: usize = 24;
const LOW: i32 = -48;
const WIDE: usize = 36;
/// Верх крыши над землёй и с какого расстояния видно, что это театр.
const ROOF: f64 = 67.;
const NAMED: f64 = 110.;

/// Верх флажка на крыше.
fn roof(site: Site) -> Vec2 {
    let up = ROOF + 16. * f64::from(site.raise());
    site.root().offset(MIDDLE, -up)
}

impl Scene {
    /// Балаганчик этого кадра. `None` — сегодня у дерева обычная антенна.
    pub(super) fn booth(&self, site: Site) -> Option<Booth> {
        let bill = self.world.playbill()?;
        Some(Booth {
            site,
            round: bill.round,
            act: bill.act,
            age: bill.age,
            time: self.world.aerial.time,
            fur: self.look.fur(),
            calm: self.less_glitch,
        })
    }

    /// Что делают Тим и Кир, пока идёт сказка: объявляют, просят ещё и кланяются.
    pub(super) fn theater_role(&self) -> Option<(Voice, Act, f64)> {
        let (who, speech) = self.world.afar.theater.speech()?;
        match who {
            Speaker::Radist(Voice::Kir) => Some((Voice::Kir, Act::Cheers, speech.age)),
            Speaker::Radist(who) => Some((who, Act::Talks, speech.age)),
            Speaker::Guest(_) => None,
        }
    }

    fn spectator(&self, i: usize, guest: &Spectator) -> (Vec2, Portrait) {
        let time = self.world.aerial.time + 0.37 * i as f64;
        let left = if self.less_glitch {
            0.
        } else {
            (1. - guest.age / LANDS).clamp(0., 1.)
        };
        let portrait = Portrait {
            name: guest.name,
            temper: Temper::Rascal,
            time,
            facing: guest.facing,
            runs: false,
            speaks: guest.speaks,
            is_friend: true,
            is_lit: true,
            is_shut: false,
            struck: guest.age.max(0.),
            cheer: guest.cheer - 0.12 * i as f64,
            calm: self.less_glitch,
        };
        (guest.at.offset(0., NEARER - FROM * left * left), portrait)
    }

    fn spectators(&self) -> impl Iterator<Item = (Vec2, Portrait)> + '_ {
        let guests = self.world.theater_guests().enumerate();
        let guests = guests.filter(|(_, guest)| guest.age > 0.);
        guests.map(|(i, guest)| self.spectator(i, &guest))
    }

    /// Сцена с куклами, занавес и вывеска: рампа светит им и ночью. Ширму, крышу и котиков рисует антенна.
    pub(super) fn draw_stage(&self, sketch: &mut Canvas, frame: Rect) {
        let Some(site) = self.aerial_in(frame) else {
            return;
        };
        let Some(booth) = self.booth(site) else {
            return;
        };
        let at = site.root();
        if FRAME_AROUND.moved(at).intersects(frame) {
            sketch.move_to(at);
            booth.inside(sketch);
        }
        let is_near = self.world.hero.position.distance_to(at) < NAMED;
        if is_near && !self.world.afar.theater.is_on() {
            sketch.move_to(roof(site).offset(0., 27.));
            let sign = self.lang.shout(self.lang.text("Кукольный театр"));
            folk::draw_name(sketch, &sign);
        }
        sketch.move_to(Vec2::default());
    }

    /// Гости на траве. Балаганчик уже нарисован.
    pub(super) fn draw_theater(&self, sketch: &mut Canvas) {
        for (at, portrait) in self.spectators() {
            sketch.move_to(at);
            portrait.draw(sketch);
        }
        sketch.move_to(Vec2::default());
    }

    /// Круги, когда гость слетел на траву, и сердечки, когда сказка понравилась.
    pub(super) fn draw_theater_lights(&self, shine: &mut Canvas) {
        for (at, portrait) in self.spectators() {
            shine.move_to(at);
            portrait.rings(shine);
            portrait.shine(shine);
        }
        shine.move_to(Vec2::default());
    }

    /// Облачко того, кто сейчас говорит, точка под его лапками и где облачку можно стоять. Сцену оно не закрывает: у
    /// Тима висит слева от неё, у Кира — справа, а у гостей — над крышей.
    fn theater_bubble(&self, site: Site, frame: Rect) -> Option<(Vec2, Bubble, Rect)> {
        let theater = &self.world.afar.theater;
        let (who, speech) = theater.speech()?;
        let who = match who {
            Speaker::Radist(who) => who,
            Speaker::Guest(guest) => {
                let at = theater.seat(guest)?;
                // Кайма и хвостик флажка не касаются.
                let low = (roof(site).y() - at.y()) as i32 - 3;
                return Some((at, self.bubble(&speech, WIDE, low), frame));
            }
        };
        let middle = (site.root().x() + MIDDLE) as f32;
        let aside = HALF as f32 + 3.;
        let (left, right) = if who == Voice::Kir {
            (frame.x.max(middle + aside), frame.right())
        } else {
            (frame.x, frame.right().min(middle - aside))
        };
        let room = Rect::new(left, frame.y, right - left, frame.h);
        let at = site.seat(who).offset(0., 11.);
        Some((at, self.bubble(&speech, COLUMNS, LOW), room))
    }

    pub(super) fn draw_theater_speech(&self, sketch: &mut Canvas, site: Site, frame: Rect) {
        if let Some((at, bubble, room)) = self.theater_bubble(site, frame) {
            sketch.move_to(at);
            bubble.draw(sketch, at, room);
            sketch.move_to(Vec2::default());
        }
    }

    /// Плашка: что сделает клавиша E у театра. `None` — у дерева антенна.
    pub(super) fn theater_words(&self) -> Option<&'static str> {
        self.world.theater_round()?;
        Some(if self.world.afar.theater.is_on() {
            "E - дальше"
        } else {
            "E - смотреть сказку"
        })
    }
}
