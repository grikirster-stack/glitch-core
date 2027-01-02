//! Письмо Первой семёрки, в которое вошли (docs/adr/0039-answer-me.md, шестьдесят четвёртый проход), на экране: что стоит на сцене,
//! огни, которые темнота не гасит, и облачка над теми, кто говорит. Сам рисунок — в [`mur_glitch_core::campaign::scenery`].

#[cfg(test)]
mod tests;

use super::{pages::Said, Scene};
use mur_glitch_core::{
    campaign::{
        scenery::{self, Layer},
        Chapter, Station,
    },
    canvas::{Canvas, Rect},
    lore::Tales,
    math::Vec2,
};

/// Букв в строке облачка и его низ над головой.
const COLUMNS: usize = 24;
const LOW: i32 = -26;
/// Маяк высокий. Пока котик не дальше стольких точек от него, кадр приподнят: над горкой видно вот столько.
const TOWER: f64 = 130.;
const TALL: f64 = 196.;
/// Сам котик остаётся хотя бы на столько точек выше низа кадра.
const KEPT: f64 = 64.;

impl Scene {
    pub(super) fn draw_letter_layer(&self, sketch: &mut Canvas, layer: Layer) {
        if self.world.is_letter() {
            sketch.move_to(Vec2::default());
            scenery::draw_letter(sketch, &self.world, self.story.age, layer);
            sketch.move_to(Vec2::default());
        }
    }

    /// На сколько точек приподнять кадр такой высоты, чтобы фонарь маяка поместился и на телефоне.
    pub(super) fn letter_lift(&self, tall: i32) -> f64 {
        let mission = self.world.mission.as_ref();
        let tower = mission.filter(|mission| mission.chapter == Chapter::Blink);
        let tower = tower.and_then(|mission| mission.place(Station::Tower));
        let here = self.world.hero.position;
        let near = tower.filter(|at| (at.x() - here.x()).abs() < TOWER);
        let half = f64::from(tall) / 2.;
        near.map_or(0., |at| {
            (here.y() - half - (at.y() - TALL)).clamp(0., (half - KEPT).max(0.))
        })
    }

    /// Облачко над тем, кто говорит на сцене.
    pub(super) fn letter_bubble(&self, frame: Rect) -> Option<Said> {
        let (_, speech, at) = self.world.act_speech()?;
        Some(self.unveiled((at, self.bubble(speech, COLUMNS, LOW), frame)))
    }

    pub(super) fn draw_letter_speech(&self, sketch: &mut Canvas, frame: Rect) {
        if let Some((at, bubble, room)) = self.letter_bubble(frame) {
            sketch.move_to(at);
            bubble.draw(sketch, at, room);
            sketch.move_to(Vec2::default());
        }
    }

    /// Дневник и письма Первой семёрки этого дома, на языке игрока.
    pub(super) fn letter_tales(&self) -> Tales {
        Tales::new_in(self.world.home, self.lang.tongue())
    }

}
