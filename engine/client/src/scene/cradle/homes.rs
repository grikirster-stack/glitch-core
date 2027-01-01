//! Дачи друзей со звёзд на экране: пунктир там, где ещё нет блока, имя над крышей, сам друг и хвост звёздочки, на которой он
//! прилетел. Планы — в [`mur_glitch_core::cradle::homes`], правила — в мире.
use super::{draw_title, folk, Scene};
use crate::scene::guest::{draw_tail, height, LANDS};
use mur_glitch_core::{
    afar::{art::Portrait, Temper},
    body::TILE,
    canvas::{Canvas, Rect},
    cradle::{
        art::{draw_gap, draw_smoke, draw_spark},
        homes::{Home, WIDE},
    },
    math::Vec2,
    world::{Cradle, Host},
};

/// Друг вместе с хвостом звёздочки за эту рамку не выходит, а дача с именем — за эту.
const AROUND: Rect = Rect::new(-40., -330., 80., 350.);
const YARD: Rect = Rect::new(-80., -180., 280., 220.);
/// Имя стоит выше крыши на столько точек.
const ABOVE: f64 = 6.;

impl Scene {
    /// Пунктир и имена над крышами.
    pub(super) fn draw_homes(&self, sketch: &mut Canvas, cradle: &Cradle, frame: Rect) {
        let (world, is_calm) = (&self.world, self.less_glitch);
        let corner = |home: &Home| {
            let side = |cell: i32| f64::from(cell) * TILE;
            Vec2::new(side(home.cell.x), side(home.cell.y))
        };
        let homes = cradle.homes().iter().enumerate();
        for (i, home) in homes.filter(|(_, home)| YARD.moved(corner(home)).intersects(frame)) {
            let finishes = cradle.finishing().filter(|(other, _)| *other == i);
            if !home.is_built && finishes.is_none() {
                for cell in world.wall_gaps(home) {
                    draw_gap(sketch, cell, cradle.time, is_calm);
                }
            }
            if let Some((_, row)) = finishes {
                let parts = home.parts().filter(|(cell, _)| cell.y == row + 1);
                parts.for_each(|(cell, _)| draw_spark(sketch, cell, cradle.time));
            }
            if let Some(chimney) = home.chimney() {
                draw_smoke(sketch, chimney, cradle.time, is_calm);
            }
            self.draw_home_title(sketch, home);
        }
    }

    fn draw_home_title(&self, sketch: &mut Canvas, home: &Home) {
        let title = self.lang.shown(&home.title()).into_owned();
        let roof = home.roof().offset(0., -ABOVE);
        draw_title(sketch, roof, &title, folk::CREAM);
    }

    /// Вечером в дачах светло: друга и имя над крышей видно, как днём.
    pub(super) fn draw_lit_homes(&self, sketch: &mut Canvas, cradle: &Cradle, frame: Rect) {
        for (who, home) in (0..).map(Host::Friend).zip(cradle.homes()) {
            let ground = self.world.host_place(who);
            if home.is_built && YARD.moved(ground).intersects(frame) {
                self.draw_settler(sketch, cradle, (who, home), ground);
                self.draw_home_title(sketch, home);
            }
        }
    }

    /// Кадр без пунктира: облачко друга отходит от плана, и видно, куда класть блоки. `None` — дача уже стоит.
    pub(super) fn beside_dashes(&self, who: Host, frame: Rect) -> Option<Rect> {
        let Host::Friend(number) = who else {
            return None;
        };
        let homes = self.cradle()?.homes();
        let home = homes.get(usize::from(number)).filter(|it| !it.is_built)?;
        let left = (home.cell.x * TILE as i32) as f32;
        let right = left + (WIDE * TILE as i32) as f32;
        let is_before = self.world.host_place(who).x() < f64::from(left);
        let (from, to) = if is_before {
            (frame.x, frame.right().min(left))
        } else {
            (frame.x.max(right), frame.right())
        };
        Some(Rect::new(from, frame.y, to - from, frame.h))
    }

    /// Сами друзья: стоят у будущей двери, а потом в комнате.
    pub(super) fn draw_settlers(&self, sketch: &mut Canvas, cradle: &Cradle, frame: Rect) {
        for (who, home) in (0..).map(Host::Friend).zip(cradle.homes()) {
            let ground = self.world.host_place(who);
            if AROUND.moved(ground).intersects(frame) {
                self.draw_settler(sketch, cradle, (who, home), ground);
            }
        }
        sketch.move_to(Vec2::default());
    }

    fn draw_settler(
        &self,
        sketch: &mut Canvas,
        cradle: &Cradle,
        (who, home): (Host, &Home),
        ground: Vec2,
    ) {
        let left = 1. - home.landed / LANDS;
        let flight = (left > 0. && !self.less_glitch).then(|| (height(left), true));
        let speech = cradle.speech().filter(|(other, _)| *other == who);
        let hero = self.world.hero.position;
        // Коробку и мешок гостинцев он привозит, когда есть куда. Мешок стоит за спиной, поэтому сластёна не вертится.
        let temper = match home.temper {
            own @ (Temper::Sweet | Temper::Homebody) if home.is_built => own,
            _ => Temper::Rascal,
        };
        let door = f64::from(home.cell.x + WIDE / 2) * TILE;
        let looks_at = if temper == Temper::Sweet {
            2. * door - ground.x()
        } else {
            hero.x()
        };
        let portrait = Portrait {
            name: home.name,
            temper,
            time: cradle.time,
            facing: if looks_at >= ground.x() { 1 } else { -1 },
            runs: false,
            speaks: speech.is_some_and(|(_, speech)| speech.age < 1.6),
            is_friend: true,
            is_lit: true,
            is_shut: false,
            struck: home.landed,
            cheer: home.cheer,
            calm: self.less_glitch,
        };
        sketch.move_to(ground);
        portrait.draw_home(sketch);
        sketch.move_to(ground.offset(0., -flight.map_or(0., |(up, _)| up)));
        if let Some(flight) = flight {
            draw_tail(sketch, home.name, flight, 0.55);
        }
        portrait.draw(sketch);
        portrait.draw_front(sketch);
    }
}
