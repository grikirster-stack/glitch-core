//! Домик у лагеря на экране: сам он за клетками мира, очаг, его хозяева, облачко над тем, кто говорит, и буква E. Рисунок — в
//! [`mur_glitch_core::lodge`], сценки ведёт мир.
#[cfg(test)]
mod tests;

use super::{folk, pages::Said, words, Scene};
use crate::text;
use mur_glitch_core::{
    canvas::{Canvas, Rect},
    letters,
    lodge::{Show, Site, Voice},
    math::Vec2,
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
/// Облачко растёт от очага в свою сторону: так видно обоих. За очаг оно заходит на столько точек.
const OVER: f32 = 22.;

/// Слева ли от очага этот котик.
fn is_left(site: Site, who: Voice) -> bool {
    site.seat(who).x < site.hearth().x
}

/// Где пишут имя: над головой, а длинное отступает от очага, чтобы не наехать на соседнее.
fn name_at(site: Site, who: Voice, name: &str) -> Vec2 {
    let half = text::width(name, 1) as f32 * 0.5 + 2.;
    let (seat, between) = (site.seat(who), site.hearth().x + 5. * site.way() as f32);
    let x = if is_left(site, who) {
        seat.x.min(between - half)
    } else {
        seat.x.max(between + half)
    };
    Vec2 { x, ..seat }
}

impl Scene {
    /// Где стоит домик, если его сейчас видно.
    pub(super) fn lodge_in(&self, frame: Rect) -> Option<Site> {
        let site = self.world.lodge.site.filter(|_| !self.world.hero.indoors)?;
        site.frame().intersects(frame).then_some(site)
    }

    /// Рисунок домика, если его сейчас видно.
    fn lodge_show(&self, frame: Rect) -> Option<Show> {
        let (site, pair) = (self.lodge_in(frame)?, self.world.lodgers()?);
        let lodge = &self.world.lodge;
        Some(Show {
            pair,
            site,
            time: lodge.time,
            line: lodge
                .line()
                .map(|(line, speech)| (line.who, line.act, speech.age)),
            guest: Some(self.world.hero.position),
            is_out: lodge.is_out,
            rings: lodge.rings(),
            stamps: lodge.bag.stamps,
            days: lodge.days,
            is_done: lodge.is_done(),
            calm: self.less_glitch,
        })
    }

    /// Кто из хозяев говорит, что и каким голосом.
    pub(super) fn lodge_line(&self) -> Option<(Voice, Speech, i8)> {
        let (line, speech) = self.world.lodge.line()?;
        let tone = self.world.lodgers()?.tone(line.who);
        Some((line.who, speech, tone))
    }

    /// Домик: он стоит за клетками мира, как здания глав.
    pub(super) fn draw_lodge_house(&self, behind: &mut Canvas, frame: Rect) {
        if let Some(show) = self.lodge_show(frame) {
            show.draw_house(behind, &self.world.lodge_depths());
        }
    }

    /// Его окна: ночью домик темнеет, а они светятся. `dark` — как темно вокруг, 0..=1.
    pub(super) fn draw_lodge_windows(&self, panes: &mut Canvas, frame: Rect, dark: f64) {
        if let Some(show) = self.lodge_show(frame) {
            show.draw_windows(panes, dark);
        }
    }

    /// Огонь в очаге: его темнота тоже не гасит.
    pub(super) fn draw_lodge_fire(&self, sketch: &mut Canvas, frame: Rect) {
        if let Some(show) = self.lodge_show(frame) {
            show.draw_fire(sketch);
        }
    }

    /// Очаг, вещи вокруг него и оба котика.
    pub(super) fn draw_lodge(&self, sketch: &mut Canvas, frame: Rect) {
        let Some(show) = self.lodge_show(frame) else {
            return;
        };
        sketch.move_to(Vec2::default());
        show.draw(sketch);
        for who in Voice::BOTH {
            if self.is_lodger_named(show.site, who) {
                let name = self.lang.shout(self.lang.text(show.pair.name(who)));
                sketch.move_to(name_at(show.site, who, &name));
                folk::draw_name(sketch, &name);
            }
        }
        sketch.move_to(Vec2::default());
    }

    /// У Ивы есть письмо, и отнести его некому: над ней прыгает конверт. Заговорили — он не мешает облачку.
    pub(super) fn draw_mail(&self, sketch: &mut Canvas, frame: Rect) {
        let waits = self.has_letter_waiting();
        let Some(site) = self.lodge_in(frame).filter(|_| waits) else {
            return;
        };
        let low = ENVELOPE[usize::from(self.is_lodger_named(site, Voice::First))];
        sketch.move_to(site.seat(Voice::First));
        letters::mail(sketch, low, self.world.lodge.time);
        sketch.move_to(Vec2::default());
    }

    fn has_letter_waiting(&self) -> bool {
        self.world.has_letter_to_send() && self.world.lodge.line().is_none()
    }

    fn is_lodger_named(&self, site: Site, who: Voice) -> bool {
        let near = self.world.hero.position.distance_to(site.seat(who)) < NAMED;
        near && self.world.lodge.is_out
    }

    /// Облачко над тем, кто говорит, от какой точки оно растёт и где ему можно стоять.
    pub(super) fn lodge_bubble(&self, frame: Rect) -> Option<Said> {
        let site = self.lodge_in(frame)?;
        let (who, speech, _) = self.lodge_line()?;
        Some(self.lodge_said(frame, site, who, &speech))
    }

    fn lodge_said(&self, frame: Rect, site: Site, who: Voice, speech: &Speech) -> Said {
        let at = site.seat(who);
        let low = if self.is_lodger_named(site, who) {
            LOW_NAMED
        } else {
            LOW
        };
        let hearth = site.hearth().x;
        let (left, right) = if is_left(site, who) {
            (frame.x, frame.right().min(hearth + OVER))
        } else {
            (frame.x.max(hearth - OVER), frame.right())
        };
        let room = Rect::new(left, frame.y, right - left, frame.h);
        self.unveiled((at, self.bubble(speech, COLUMNS, low), room))
    }

    pub(super) fn draw_lodge_speech(&self, sketch: &mut Canvas, frame: Rect) {
        if let Some((at, bubble, room)) = self.lodge_bubble(frame) {
            sketch.move_to(at);
            bubble.draw(sketch, at, room);
            sketch.move_to(Vec2::default());
        }
    }

    /// Кому из двоих досталась E: буква встаёт под его лапками.
    pub(super) fn lodger_aimed(&self) -> Option<Vec2> {
        let target = self.target()?;
        (target.deed == Deed::Lodge).then(|| self.world.lodger_at_hand())?
    }

    /// Плашка: с кем поговорит клавиша E, а у ящика — что в него бросят.
    pub(super) fn lodge_words(&self) -> Option<String> {
        let target = self.target()?;
        if target.deed == Deed::Postbox {
            return Some("Почтовый ящик. E - послать открытку".into());
        }
        let words = if self.has_letter_waiting() {
            words::take_letter
        } else {
            words::talk
        };
        let pair = self.world.lodgers()?;
        (target.deed == Deed::Lodge).then(|| words(pair.both))
    }
}
