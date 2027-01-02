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
/// С вершины в Горах смотрят вниз: кадр опущен на такую долю своей высоты, как только до неё осталось вот столько точек.
const DOWN: f64 = 0.27;
const CLOSE: f64 = 96.;

impl Scene {
    pub(super) fn draw_letter_layer(&self, sketch: &mut Canvas, layer: Layer) {
        if self.world.is_letter() {
            sketch.move_to(Vec2::default());
            scenery::draw_letter(sketch, &self.world, self.story.age, layer);
            sketch.move_to(Vec2::default());
        }
    }

    /// На сколько точек приподнять кадр такой высоты, чтобы фонарь маяка поместился и на телефоне. А с вершины видно то, что
    /// внизу, и кадр, наоборот, опущен.
    pub(super) fn letter_lift(&self, tall: i32) -> f64 {
        let Some(mission) = self.world.mission.as_ref() else {
            return 0.;
        };
        let (here, tall) = (self.world.hero.position, f64::from(tall));
        match mission.chapter {
            Chapter::Blink => {
                let tower = mission.place(Station::Tower);
                let near = tower.filter(|at| (at.x() - here.x()).abs() < TOWER);
                near.map_or(0., |at| {
                    let high = here.y() - tall / 2. - (at.y() - TALL);
                    high.clamp(0., (tall / 2. - KEPT).max(0.))
                })
            }
            Chapter::Peak => {
                let crest = mission.place(Station::Crest);
                let is_near = crest.is_some_and(|at| here.y() < at.y() + CLOSE);
                if is_near {
                    -DOWN * tall
                } else {
                    0.
                }
            }
            _ => 0.,
        }
    }

    /// Котик на сцене письма, и никакое окно не открыто. Вещи, журнал и навыки тут ни к чему: клавиши их не откроют, как и E, если
    /// нажать её мимо метки.
    pub(super) fn is_onstage(&self) -> bool {
        self.world.is_letter() && !self.has_window()
    }

    /// Остальные шесть писем уже прожиты.
    pub(crate) fn owe_seven(&mut self) {
        self.story.owes_seven = true;
    }

    /// Последние картинки посмотрели: пора домой.
    pub(crate) fn goes_home(&mut self) -> bool {
        std::mem::take(&mut self.story.goes_home)
    }

    /// Гора дышит — и кадр ходит вместе с ней.
    pub(super) fn letter_sway(&self) -> f64 {
        let mission = self.world.mission.as_ref();
        mission.map_or(0., |mission| mission.sway())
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
