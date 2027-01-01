//! Почта Снега на экране: дом за клетками мира, печка, Ива и Тиша, облачко над тем, кто говорит, и буква E. Рисунок — в
//! [`mur_glitch_core::snow_post`], сценки ведёт мир.
#[cfg(test)]
mod tests;

use super::{folk, pages::Said, words, Scene};
use mur_glitch_core::{
    canvas::{Canvas, Rect},
    letters,
    math::Vec2,
    snow_post::{Show, Site, Voice, AROUND, IVA_NAME, NAMES, TISHA_NAME},
    world::{Deed, Speech},
};

/// Ближе стольких точек к котику видно, как его зовут.
const NAMED: f64 = 64.;
/// Букв в строке облачка и его низ над головой, где имени нет и где есть.
const COLUMNS: usize = 26;
const LOW: i32 = -28;
const LOW_NAMED: i32 = -40;
/// Низ голубого конверта над Ивой, пока письмо у неё: над самой головой или над именем.
const ENVELOPE: [f64; 2] = [-26., -38.];
/// Облачко Ивы растёт влево от печки, а Тиши — вправо: так видно обоих. За печку оно заходит на столько точек.
const OVER: f32 = 22.;

impl Scene {
    /// Где стоит почта, если её сейчас видно.
    pub(super) fn post_in(&self, frame: Rect) -> Option<Site> {
        let site = self.world.post.site.filter(|_| !self.world.hero.indoors)?;
        AROUND.moved(site.root()).intersects(frame).then_some(site)
    }

    fn post_show(&self, site: Site) -> Show {
        let post = &self.world.post;
        let line = post.line();
        Show {
            site,
            time: post.time,
            line: line.map(|(line, speech)| (line.who, line.act, speech.age)),
            guest: Some(self.world.hero.position),
            is_out: post.is_out,
            rings: post.rings(),
            stamps: post.stamps,
            calm: self.less_glitch,
        }
    }

    /// Кто из них говорит и что.
    pub(super) fn post_line(&self) -> Option<(Voice, Speech)> {
        let (line, speech) = self.world.post.line()?;
        Some((line.who, speech))
    }

    /// Дом: он стоит за клетками мира, как здания глав.
    pub(super) fn draw_post_house(&self, behind: &mut Canvas, frame: Rect) {
        if let Some(site) = self.post_in(frame) {
            let show = self.post_show(site);
            show.draw_house(behind, &self.world.post_depths());
        }
    }

    /// Его окна: ночью дом темнеет, а они светятся. `dark` — как темно вокруг, 0..=1.
    pub(super) fn draw_post_windows(&self, panes: &mut Canvas, frame: Rect, dark: f64) {
        if let Some(site) = self.post_in(frame) {
            self.post_show(site).draw_windows(panes, dark);
        }
    }

    /// Огонь в печке: его темнота тоже не гасит.
    pub(super) fn draw_post_fire(&self, sketch: &mut Canvas, frame: Rect) {
        if let Some(site) = self.post_in(frame) {
            self.post_show(site).draw_fire(sketch);
        }
    }

    /// Печка, труба и оба котика.
    pub(super) fn draw_post(&self, sketch: &mut Canvas, frame: Rect) {
        let Some(site) = self.post_in(frame) else {
            return;
        };
        sketch.move_to(Vec2::default());
        self.post_show(site).draw(sketch);
        for (who, name) in [(Voice::Iva, IVA_NAME), (Voice::Tisha, TISHA_NAME)] {
            if self.is_named_postman(site, who) {
                sketch.move_to(site.seat(who));
                folk::draw_name(sketch, &self.lang.shout(self.lang.text(name)));
            }
        }
        sketch.move_to(Vec2::default());
    }

    /// У Ивы есть письмо, и отнести его некому: над ней прыгает конверт. Заговорили — он не мешает облачку.
    pub(super) fn draw_mail(&self, sketch: &mut Canvas, frame: Rect) {
        let waits = self.world.post_has_mail() && self.world.post.line().is_none();
        let Some(site) = self.post_in(frame).filter(|_| waits) else {
            return;
        };
        let low = ENVELOPE[usize::from(self.is_named_postman(site, Voice::Iva))];
        sketch.move_to(site.seat(Voice::Iva));
        letters::mail(sketch, low, self.world.post.time);
        sketch.move_to(Vec2::default());
    }

    fn is_named_postman(&self, site: Site, who: Voice) -> bool {
        let near = self.world.hero.position.distance_to(site.seat(who)) < NAMED;
        near && self.world.post.is_out
    }

    /// Облачко над тем, кто говорит, от какой точки оно растёт и где ему можно стоять.
    pub(super) fn post_bubble(&self, frame: Rect) -> Option<Said> {
        let site = self.post_in(frame)?;
        let (who, speech) = self.post_line()?;
        let at = site.seat(who);
        let low = if self.is_named_postman(site, who) {
            LOW_NAMED
        } else {
            LOW
        };
        let stove = site.stove().x;
        let (left, right) = match who {
            Voice::Iva => (frame.x, frame.right().min(stove + OVER)),
            Voice::Tisha => (frame.x.max(stove - OVER), frame.right()),
        };
        let room = Rect::new(left, frame.y, right - left, frame.h);
        Some(self.unveiled((at, self.bubble(&speech, COLUMNS, low), room)))
    }

    pub(super) fn draw_post_speech(&self, sketch: &mut Canvas, frame: Rect) {
        if let Some((at, bubble, room)) = self.post_bubble(frame) {
            sketch.move_to(at);
            bubble.draw(sketch, at, room);
            sketch.move_to(Vec2::default());
        }
    }

    /// Кому из двоих досталась E: буква встаёт под его лапками.
    pub(super) fn postman_aimed(&self) -> Option<Vec2> {
        let target = self.target()?;
        (target.deed == Deed::Post).then(|| self.world.post_at_hand())?
    }

    /// Плашка: с кем поговорит клавиша E, а у ящика — что в него бросят.
    pub(super) fn post_words(&self) -> Option<String> {
        let target = self.target()?;
        if target.deed == Deed::Postbox {
            return Some("Почтовый ящик. E - послать открытку".into());
        }
        let words = if self.world.post_has_mail() && self.world.post.line().is_none() {
            words::take_letter
        } else {
            words::talk
        };
        (target.deed == Deed::Post).then(|| words(NAMES))
    }
}
