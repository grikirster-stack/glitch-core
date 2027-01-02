//! Котёнок звезды на экране: его дом, он сам, круги стука, облачко и буква E. Рисунок — в
//! [`mur_glitch_core::afar::art`], живёт он в мире.
#[cfg(test)]
pub(super) mod tests;

use super::{folk, pages::Said, Scene};
use mur_glitch_core::{
    afar::{art, art::Portrait, Temper},
    body::cell_of,
    canvas::{Canvas, Rect},
    fog,
    math::Vec2,
    world::{Deed, Pal, PAL_LOUDEST},
};

/// Ближе стольких точек к нему видно, как его зовут, а дальше друг-домосед закрывает крышку.
const NAMED: f64 = 72.;
/// Букв в строке облачка и его низ над лапками.
const COLUMNS: usize = 26;
const LOW: i32 = -30;
/// Облачко со словами и со сценой над ними за эту рамку не выходит.
const REACH: Rect = Rect::new(-190., -190., 380., 300.);

/// Где дорога от одной точки к другой пересекает край кадра.
fn edge(frame: Rect, from: Vec2, to: Vec2) -> Vec2 {
    let way = to - from;
    let share = |way: f32, low: f32, high: f32| match way {
        _ if way > 0. => high / way,
        _ if way < 0. => low / way,
        _ => f32::INFINITY,
    };
    let across = share(way.x, frame.x - from.x, frame.right() - from.x);
    let down = share(way.y, frame.y - from.y, frame.bottom() - from.y);
    from + way * f64::from(across.min(down).clamp(0., 1.))
}

impl Scene {
    /// Котёнок, если мы на его звезде и его место в кадре.
    fn pal_in(&self, frame: Rect, around: Rect) -> Option<&Pal> {
        let pal = self.world.pal.as_ref()?;
        let is_seen = !self.world.hero.indoors && around.moved(pal.at).intersects(frame);
        is_seen.then_some(pal)
    }

    fn portrait(&self, pal: &Pal) -> Portrait {
        let is_near = self.world.hero.position.distance_to(pal.at) < NAMED;
        let speaks = pal.speech().is_some_and(|speech| speech.age < 1.6);
        Portrait {
            name: pal.name,
            temper: pal.temper,
            time: pal.time,
            facing: pal.facing,
            runs: pal.runs(),
            speaks,
            is_friend: pal.is_friend,
            is_lit: self.world.is_pal_lit(),
            is_shut: pal.temper == Temper::Homebody && pal.is_friend && !is_near && !speaks,
            struck: pal.struck,
            cheer: pal.cheer,
            calm: self.less_glitch,
        }
    }

    pub(super) fn draw_pal(&self, sketch: &mut Canvas, frame: Rect) {
        let Some(pal) = self.pal_in(frame, art::FRAME_AROUND) else {
            return;
        };
        let show = self.portrait(pal);
        // Когтеточка стоит на земле, а верхолаз — на её площадке. Остальных дом сопровождает.
        let home = match (pal.temper, self.world.land.den) {
            (Temper::Climber, Some(den)) => den.floor(),
            _ => pal.at,
        };
        sketch.move_to(home);
        show.draw_home(sketch);
        sketch.move_to(pal.at);
        show.draw(sketch);
        show.draw_front(sketch);
        let is_near = self.world.hero.position.distance_to(pal.at) < NAMED;
        if pal.is_friend && is_near && pal.speech().is_none() {
            let name = pal.name.title();
            let name = self.lang.song(&name).unwrap_or(name);
            folk::draw_name(sketch, &self.lang.shout(&name));
        }
        sketch.move_to(Vec2::default());
    }

    /// Круги стука видно и сквозь землю, а ореол и глаза — только там, где уже светло от карты. Котёнок за краем
    /// кадра — волна идёт от этого края.
    pub(super) fn draw_pal_lights(&self, shine: &mut Canvas, frame: Rect) {
        let Some(pal) = self.pal_in(frame, art::FRAME_AROUND) else {
            return self.draw_pal_echo(shine, frame);
        };
        let show = self.portrait(pal);
        shine.move_to(pal.at);
        show.rings(shine);
        let (x, y) = cell_of(pal.body());
        if !fog::hides(&self.world.explored, x, y) {
            show.shine(shine);
        }
        shine.move_to(Vec2::default());
    }

    /// Котёнка ещё ищут, а он далеко.
    fn draw_pal_echo(&self, shine: &mut Canvas, frame: Rect) {
        let world = &self.world;
        let is_sought = |pal: &&Pal| !pal.is_met() && !world.hero.indoors;
        let Some(pal) = world.pal.as_ref().filter(is_sought) else {
            return;
        };
        let loud = f64::from(world.pal_loudness()) / f64::from(PAL_LOUDEST);
        shine.move_to(edge(frame, world.hero.position, pal.body()));
        self.portrait(pal).echo(shine, loud);
        shine.move_to(Vec2::default());
    }

    pub(super) fn draw_pal_speech(&self, sketch: &mut Canvas, frame: Rect) {
        if let Some((at, bubble, room)) = self.pal_bubble(frame) {
            sketch.move_to(at);
            bubble.draw(sketch, at, room);
            sketch.move_to(Vec2::default());
        }
    }

    pub(super) fn pal_bubble(&self, frame: Rect) -> Option<Said> {
        let pal = self.pal_in(frame, REACH)?;
        let speech = pal.speech()?;
        let mut bubble = self.line_bubble(&speech, COLUMNS, LOW);
        // Чего он ждёт, видно и без слов. А у молчуна их и нет.
        if speech.text == pal.temper.plea() {
            let longs = self.world.pal_longs_for();
            bubble.picture = longs.and_then(|token| self.longed_for(token, 1));
        }
        Some(self.unveiled((pal.at, bubble, frame)))
    }

    /// Буква E встаёт у него под лапками.
    pub(super) fn pal_aimed(&self) -> Option<Vec2> {
        let is_his = self.target()?.deed == Deed::Pal;
        is_his.then(|| self.world.pal_at_hand())?
    }

    /// Плашка: что сделает клавиша E.
    pub(super) fn pal_words(&self) -> Option<String> {
        let pal = self.world.pal.as_ref()?;
        if self.target()?.deed != Deed::Pal {
            return None;
        }
        let words = match pal.temper {
            _ if pal.is_friend => "E - поговорить",
            Temper::Sweet => "E - угостить",
            Temper::Singer => "E - спеть имя",
            Temper::Homebody | Temper::Silent => "E - поговорить",
            _ => "E - познакомиться",
        };
        Some(words.into())
    }
}
