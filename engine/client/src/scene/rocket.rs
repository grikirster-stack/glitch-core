//! Котолёт на площадке: что о нём и о складе слышно, пар вокруг него и он сам. Правила —
//! engine/src/world/voyage.rs, рисунок — engine/src/rocket.rs, окно склада — `bag/board.rs`.
use super::Scene;
use mur_glitch_core::{
    art::SIZE,
    body::center,
    canvas::Canvas,
    math::Vec2,
    rocket::{self, Look, Steam},
    world::VoyageEvent,
    worldgen::Cell,
};

impl Scene {
    /// Что случилось со складом и котолётом, вслух и словами.
    pub(super) fn hear_store(&mut self) {
        self.cues.append(&mut self.world.ear.cues);
        for event in std::mem::take(&mut self.world.voyage.events) {
            self.touched |= !matches!(event, VoyageEvent::Enough(..));
            self.announce(event.words(&self.world).replace("[E]", "E"));
        }
    }

    /// Каким котолёт стоит на площадке. `None` — его нет.
    fn rocket_look(&self) -> Option<Look> {
        let rocket = self.world.voyage.rocket.as_ref()?;
        Some(Look {
            build: rocket.build,
            countdown: None,
            flight: None,
            time: self.world.clock.seconds,
        })
    }

    pub(super) fn step_rocket(&mut self) {
        match self.rocket_look() {
            Some(look) => self.steam.step(&look),
            None => self.steam = Steam::new(0),
        }
    }

    pub(super) fn draw_rocket(&self, sketch: &mut Canvas) {
        let (Some(look), Some(rocket)) = (self.rocket_look(), &self.world.voyage.rocket) else {
            return;
        };
        let Cell { x, y } = rocket.cell;
        sketch.move_to(center((x, y)).offset(0., f64::from(SIZE / 2)));
        rocket::draw(sketch, &look, &self.steam);
        sketch.move_to(Vec2::default());
    }
}
