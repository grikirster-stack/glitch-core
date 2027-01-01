//! Облачка тех, кто ведёт историю. Их слов в ленте нет, поэтому облачко видно целиком, где бы ни стоял котик: из-за
//! верхнего края кадра и из-под полосок оно спускается ниже.
//!
//! Разговор листают, коснувшись облачка: читают его, туда и нажимают. Дальше всё как с клавишей E — но только пока до
//! того, кто говорит, она достаёт, и если под облачком нечего копать.
use super::{
    folk::Bubble,
    now::{crosses, Area},
    Scene,
};
use mur_glitch_core::{body::cell_of, canvas::Rect, math::Vec2, worldgen::Cell};

/// Облачко в мире: точка под лапками того, кто говорит, оно само и где ему можно стоять.
pub(super) type Said = (Vec2, Bubble, Rect);

/// Палец может промахнуться мимо облачка на столько точек.
const SLIP: f32 = 3.;
/// Столько точек кадра остаётся между облачком и тем, из-под чего оно спустилось.
const GAP: i32 = 2;
/// Столько раз оно уступает место: под одной плашкой бывает другая.
const YIELDS: usize = 4;

impl Scene {
    /// Облачко там, где его видно целиком. Ниже середины кадра оно не спускается: там котик и кнопки.
    pub(super) fn unveiled(&self, (at, mut bubble, room): Said) -> Said {
        let middle = self.shape.size.1 / 2;
        let above = |panel: &Area| panel[1] + panel[3] < middle;
        let panels: Vec<Area> = self.panels().into_iter().filter(above).collect();
        let edge = self.shape.insets[1] + GAP;
        for _ in 0..YIELDS {
            let place = bubble.place(at, room);
            let (x, y) = self.onto((place.x as i32, place.y as i32));
            let area = [x, y, self.grown(place.w as i32), self.grown(place.h as i32)];
            let over = panels.iter().filter(|&&panel| crosses(area, panel));
            let lows = over.map(|panel| panel[1] + panel[3] + GAP);
            let drop = lows.chain([edge]).max().unwrap_or(edge) - y;
            if drop <= 0 || y + drop + area[3] > middle {
                break;
            }
            bubble.rise(-(f64::from(drop) / self.scale()).ceil() as f32);
        }
        (at, bubble, room)
    }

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
        let is_postman = || self.post_bubble(frame).is_some_and(is_on);
        let is_pal = || self.pal_bubble(frame).is_some_and(is_on);
        let is_guest = || self.guest_bubble(frame).is_some_and(is_on);
        // Сказку на ночь листают у котёнка, какая бы звезда ни говорила.
        let is_tale = || self.tale_bubble(frame).is_some_and(is_on);
        let is_host = || self.host_bubble(frame).is_some_and(is_on) || is_tale();
        let radist = world.aerial_at_hand().filter(|_| is_radist());
        let postman = || world.post_at_hand().filter(|_| is_postman());
        let pal = || world.pal_at_hand().filter(|_| is_pal());
        let guest = || world.guest_at_hand().filter(|_| is_guest());
        let host = || world.host_at_hand().filter(|_| is_host());
        radist
            .or_else(postman)
            .or_else(pal)
            .or_else(guest)
            .or_else(|| host().map(|(_, at)| at))
    }
}

#[cfg(test)]
pub(super) mod tests {
    use super::*;
    use crate::{
        scene::{knock::tests::starry_yard, Trip},
        screen::Device,
    };
    use mur_glitch_core::canvas::Canvas;

    /// Крыльцо Пушка — у самого верха кадра, а что он говорит, видно и с земли: ни край кадра, ни плашки слов не закрывают.
    #[test]
    fn the_neighbour_is_heard_from_the_ground() {
        for home in [Device::Keys, Device::Touch] {
            let mut trip = starry_yard(&format!("pages-{home:?}"), home, 0, None);
            let scene = trip.scene();
            let friend = &mut scene.world.neighbour;
            friend.say = "Ой! Дерево поклонилось вместе со мной.".into();
            friend.say_t = 7.;
            let mut sketch = Canvas::default();
            scene.draw_neighbour_speech(&mut sketch, scene.frame());
            let paper = sketch.list.first().expect("облачко видно").bounds();
            let (x, y) = scene.onto((paper.x as i32, paper.y as i32));
            let area = [x, y, paper.w as i32, paper.h as i32];
            let high = scene.panels().into_iter().filter(|panel| panel[1] < 90);
            assert!(y >= 0, "{home:?}: {area:?}");
            assert_eq!(high.filter(|&panel| crosses(area, panel)).count(), 0);
        }
    }

    /// Коснуться середины облачка, которое сейчас видно.
    pub(in crate::scene) fn poke(trip: &mut Trip) {
        let scene = trip.scene();
        let frame = scene.frame();
        let said = scene.radist_bubble(frame);
        let said = said.or_else(|| scene.post_bubble(frame));
        let said = said.or_else(|| scene.pal_bubble(frame));
        let said = said.or_else(|| scene.guest_bubble(frame));
        let said = said.or_else(|| scene.host_bubble(frame));
        let said = said.or_else(|| scene.tale_bubble(frame));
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
