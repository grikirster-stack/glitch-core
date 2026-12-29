//! Радисты Тим и Кир у Большого дерева на экране: антенна, котики, облачко над тем, кто говорит, и буква E.
//! Рисунок — в [`mur_glitch_core::aerial`], сценки ведёт мир.
#[cfg(test)]
mod tests;

use super::{folk, words, Scene};
use mur_glitch_core::{
    aerial::{Show, Site, Voice, FRAME_AROUND, KIR_NAME, NAMES, TIM_NAME},
    canvas::{Canvas, Rect},
    fog,
    math::Vec2,
    world::Deed,
};

/// Ближе стольких точек к котику видно, как его зовут.
const NAMED: f64 = 64.;
/// Кир поворачивается к гостю, который подошёл так близко.
const NOTICE: f64 = 72.;
/// Букв в строке облачка и его низ над головой, где имени нет и где есть.
const COLUMNS: usize = 26;
const LOW: i32 = -28;
const LOW_NAMED: i32 = -40;
/// Половина антенны: ближе к мачте облачко не подходит.
const ASIDE: f32 = 26.;
/// Облачко со словами вокруг мачты за эту рамку не выходит.
const REACH: Rect = Rect::new(-190., -190., 380., 210.);

impl Scene {
    /// Где стоят радисты, если их сейчас видно.
    pub(super) fn aerial_in(&self, frame: Rect) -> Option<Site> {
        let site = self
            .world
            .aerial
            .site
            .filter(|_| !self.world.hero.indoors)?;
        REACH.moved(site.root()).intersects(frame).then_some(site)
    }

    fn aerial_show(&self, site: Site) -> Show {
        let aerial = &self.world.aerial;
        let gap = self.world.hero.position - site.root();
        let is_near = gap.x().abs() < NOTICE && gap.y().abs() < NOTICE;
        let stage = self.booth(site);
        let line = aerial.line();
        let line = line.map(|(line, speech)| (line.who, line.act, speech.age));
        Show {
            site,
            time: aerial.time,
            line: line.or_else(|| self.theater_role()),
            guest: (is_near && stage.is_none()).then(|| gap.x()),
            stage,
            calm: self.less_glitch,
        }
    }

    pub(super) fn draw_aerial(&self, sketch: &mut Canvas, frame: Rect) {
        let Some(site) = self.aerial_in(frame) else {
            return;
        };
        let at = site.root();
        if FRAME_AROUND.moved(at).intersects(frame) {
            let show = self.aerial_show(site);
            sketch.move_to(at);
            show.draw(sketch);
            if show.stage.is_some() {
                self.draw_theater(sketch);
            }
        }
        for who in [Voice::Tim, Voice::Kir] {
            if self.is_named_radist(site, who) {
                let name = if who == Voice::Tim {
                    TIM_NAME
                } else {
                    KIR_NAME
                };
                sketch.move_to(site.seat(who));
                folk::draw_name(sketch, &self.lang.shout(self.lang.text(name)));
            }
        }
        sketch.move_to(Vec2::default());
    }

    fn is_named_radist(&self, site: Site, who: Voice) -> bool {
        who != Voice::Air && self.world.hero.position.distance_to(site.seat(who)) < NAMED
    }

    /// Лампочки, цифры и волны. Сквозь туман их не видно.
    pub(super) fn draw_aerial_lights(&self, shine: &mut Canvas, frame: Rect) {
        let Some(site) = self.aerial_in(frame) else {
            return;
        };
        if fog::hides(&self.world.explored, site.mast.x, site.mast.y) {
            return;
        }
        let show = self.aerial_show(site);
        shine.move_to(site.root());
        show.shine(shine);
        shine.move_to(Vec2::default());
        if show.stage.is_some() {
            self.draw_theater_lights(shine);
        }
    }

    /// Облачко над тем, кто говорит: у эфира — над трансивером. Растёт оно в сторону от антенны, чтобы её не
    /// закрыть: у Кира вправо, у остальных влево.
    pub(super) fn draw_aerial_speech(&self, sketch: &mut Canvas, frame: Rect) {
        let Some(site) = self.aerial_in(frame) else {
            return;
        };
        let Some((line, speech)) = self.world.aerial.line() else {
            return self.draw_theater_speech(sketch, site, frame);
        };
        let at = site.seat(line.who);
        let low = if self.is_named_radist(site, line.who) {
            LOW_NAMED
        } else {
            LOW
        };
        let mast = site.root().x;
        let (left, right) = if line.who == Voice::Kir {
            (frame.x.max(mast + ASIDE), frame.right())
        } else {
            (frame.x, frame.right().min(mast - ASIDE))
        };
        let room = Rect::new(left, frame.y, right - left, frame.h);
        sketch.move_to(at);
        self.bubble(&speech, COLUMNS, low).draw(sketch, at, room);
        sketch.move_to(Vec2::default());
    }

    /// Кому из радистов досталась E: буква встаёт под его лапками.
    pub(super) fn radist_aimed(&self) -> Option<Vec2> {
        let target = self.target()?;
        (target.deed == Deed::Aerial).then(|| self.world.aerial_at_hand())?
    }

    /// Плашка: с кем поговорит клавиша E, а в день театра — что она покажет.
    pub(super) fn aerial_words(&self) -> Option<String> {
        if self.target()?.deed != Deed::Aerial {
            return None;
        }
        let show = self.theater_words().map(str::to_owned);
        Some(show.unwrap_or_else(|| words::talk(NAMES)))
    }
}
