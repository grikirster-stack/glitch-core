//! Разговор листают, коснувшись облачка: читают его, туда и нажимают. Дальше всё как с клавишей E — но только пока до
//! того, кто говорит, она достаёт, и если под облачком нечего копать.
use super::{folk::Bubble, Scene};
use mur_glitch_core::{body::cell_of, canvas::Rect, math::Vec2, worldgen::Cell};

/// Облачко в мире: точка под лапками того, кто говорит, оно само и где ему можно стоять.
pub(super) type Said = (Vec2, Bubble, Rect);

/// Палец может промахнуться мимо облачка на столько точек.
const SLIP: f32 = 3.;

impl Scene {
    /// Чьё облачко в этой точке мира. Ответ — где стоит он сам: туда и нажмут E.
    pub(super) fn talker_under(&self, at: Vec2) -> Option<Vec2> {
        let (x, y) = cell_of(at);
        let world = &self.world;
        let digs = world.cells.solid(world.cells.tile(x, y));
        if digs || world.building_at(Cell { x, y }).is_some() || world.hero.indoors {
            return None;
        }
        let frame = self.frame();
        let is_on = |(feet, bubble, room): Said| {
            let place = bubble.place(feet, room).grow(SLIP);
            place.contains(at.x, at.y)
        };
        let is_radist = || self.radist_bubble(frame).is_some_and(is_on);
        let is_pal = || self.pal_bubble(frame).is_some_and(is_on);
        let is_guest = || self.guest_bubble(frame).is_some_and(is_on);
        let is_host = || self.host_bubble(frame).is_some_and(is_on);
        let radist = world.aerial_at_hand().filter(|_| is_radist());
        let pal = || world.pal_at_hand().filter(|_| is_pal());
        let guest = || world.guest_at_hand().filter(|_| is_guest());
        let host = || world.host_at_hand().filter(|_| is_host());
        radist
            .or_else(pal)
            .or_else(guest)
            .or_else(|| host().map(|(_, at)| at))
    }
}

#[cfg(test)]
pub(super) mod tests {
    use crate::scene::Trip;

    /// Коснуться середины облачка, которое сейчас видно.
    pub(in crate::scene) fn poke(trip: &mut Trip) {
        let scene = trip.scene();
        let frame = scene.frame();
        let said = scene.radist_bubble(frame);
        let said = said.or_else(|| scene.pal_bubble(frame));
        let said = said.or_else(|| scene.guest_bubble(frame));
        let said = said.or_else(|| scene.host_bubble(frame));
        let (feet, bubble, room) = said.expect("облачко есть");
        let place = bubble.place(feet, room);
        let (left, top) = scene.corner();
        let middle = [place.x + place.w * 0.5, place.y + place.h * 0.5];
        let at = (middle[0] as i32 - left, middle[1] as i32 - top);
        scene.put_finger(9, at);
        scene.lift_finger(9);
        trip.live(0.1);
    }
}
