//! Котёнок с крыши в кадре: сам малыш, а над ним — знак «!» и «мяу!», пока он ждёт помощи (`_draw` из
//! scripts/entities/kitten.gd). Рисунок — engine/src/kitten.rs, правила — engine/src/world/kitten.rs.
use super::{
    folk::{self, CREAM, DARK},
    giant::plate,
    Scene,
};
use mur_glitch_core::{
    canvas::{Canvas, Rect},
    kitten::{self, Figure},
    math::Vec2,
    world::Mark,
};

/// Малыш со всем, что над ним, не выходит за эту рамку.
const REACH: Rect = Rect::new(-40., -44., 80., 56.);
/// Низ знака «!» и низ букв «мяу!» над ним.
const MARK: i32 = -13;
const MEOW: i32 = -26;
/// Мяукает в сторону: слово на столько точек впереди.
const AHEAD: i32 = 14;

impl Scene {
    /// Малыш, если он сейчас в кадре.
    fn kitten_in(&self, frame: Rect) -> Option<Figure> {
        let figure = self.world.kitten.as_ref()?.figure();
        let is_seen = !self.world.hero.indoors && REACH.moved(figure.at).intersects(frame);
        is_seen.then_some(figure)
    }

    /// `rides` — рисуем того, кто едет на спине: котик закроет его, и видно только, что торчит.
    pub(super) fn draw_kitten(&self, sketch: &mut Canvas, frame: Rect, rides: bool) {
        let kitten = self.kitten_in(frame);
        if let Some(kitten) = kitten.filter(|kitten| kitten.rides == rides) {
            sketch.move_to(kitten.at);
            kitten::draw(sketch, &kitten);
            sketch.move_to(Vec2::default());
        }
    }

    /// Он зовёт на помощь, и это видно с улицы.
    pub(super) fn draw_kitten_words(&self, sketch: &mut Canvas, frame: Rect) {
        let kitten = self.kitten_in(frame);
        let Some(kitten) = kitten.filter(|kitten| kitten.calls) else {
            return;
        };
        sketch.move_to(kitten.at);
        folk::draw_mark(sketch, Mark::Asks, MARK, kitten.breath);
        if kitten.meows() {
            let at = (kitten.facing * AHEAD, MEOW);
            plate(sketch, self.lang, at, "мяу!", (DARK.alpha(0.75), CREAM));
        }
        sketch.move_to(Vec2::default());
    }
}

#[cfg(test)]
mod tests {
    use super::{
        super::tests::{live, terrace},
        *,
    };
    use crate::text;
    use mur_glitch_core::world::Trouble;

    /// День, когда на крыше сидит чей-то малыш. Котик стоит на той же крыше, но чуть поодаль.
    fn rooftop() -> Scene {
        let mut scene = terrace();
        let mut days = 2..60;
        let day = days.find(|&day| {
            (scene.world.clock.day, scene.world.clock.time) = (day, 0.3);
            live(&mut scene, 0.1);
            scene.world.kitten.is_some()
        });
        day.expect("за два месяца кто-нибудь залезет");
        visit(&mut scene, 40.);
        scene
    }

    /// Котик рядом с малышом, на столько точек правее.
    fn visit(scene: &mut Scene, right: f64) {
        let at = scene.world.kitten.as_ref().unwrap().body.position;
        scene.world.hero.teleport(at.offset(right, -7.));
        scene.camera = scene.aim();
    }

    /// Сколько команд рисует это в кадре.
    fn count(scene: &Scene, draw: impl Fn(&Scene, &mut Canvas, Rect)) -> usize {
        let mut sketch = Canvas::default();
        draw(scene, &mut sketch, scene.frame());
        sketch.list.len()
    }

    fn words(scene: &Scene) -> usize {
        count(scene, Scene::draw_kitten_words)
    }

    fn body(scene: &Scene, rides: bool) -> usize {
        count(scene, |scene, sketch, frame| {
            scene.draw_kitten(sketch, frame, rides);
        })
    }

    #[test]
    fn a_kitten_calls_for_help_until_it_rides_on_a_back() {
        let mut scene = rooftop();
        let (mut mark, mut meow) = (0, 0);
        for _ in 0..200 {
            live(&mut scene, 1. / 60.);
            visit(&mut scene, 40.);
            let kitten = scene.world.kitten.as_ref().unwrap().figure();
            let seen = words(&scene);
            if kitten.meows() {
                meow = seen;
            } else {
                mark = seen;
            }
        }
        assert!(mark > 0 && meow > mark, "«!» — {mark}, с «мяу!» — {meow}");
        assert!(body(&scene, false) > 0 && body(&scene, true) == 0);

        visit(&mut scene, 4.);
        live(&mut scene, 0.1);
        let kitten = scene.world.kitten.as_ref().unwrap();
        assert!(matches!(kitten.trouble, Trouble::Rides(_)));
        assert_eq!(words(&scene), 0, "со спины не зовёт");
        assert!(body(&scene, true) > 0 && body(&scene, false) == 0);
        let mut notes = scene.notes.notes().iter();
        assert!(notes.any(|note| note.original().contains("прыгнул к тебе на спину!")));
    }

    #[test]
    fn a_meow_has_letters() {
        assert!("мяу!".chars().all(text::knows));
    }
}
