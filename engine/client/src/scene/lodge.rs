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
/// Букв в строке облачка и его низ над головой, где имени нет и где есть. А гость сидит на крыше, и оно висит под ним: там
/// пусто, и друзей оно не закроет.
const COLUMNS: usize = 26;
const LOW: i32 = -28;
const LOW_NAMED: i32 = -40;
const HUNG: i32 = 14;
/// Низ голубого конверта над Ивой, пока письмо у неё, и над тем, кому его привезли: над самой головой или над именем.
const ENVELOPE: [f64; 2] = [-26., -38.];
/// Облачко растёт от очага в свою сторону: так видно обоих. За очаг оно заходит на столько точек.
const OVER: f32 = 22.;
/// В вечер друзей кадр приподнимают, пока котик не дальше стольких точек от очага: над землёй видно вот столько, с гостями на
/// крыше и салютом, а ещё выше — место под плашки, точек экрана. Сам котик остаётся хотя бы на столько точек выше низа.
const PARTY: f64 = 150.;
const TALL: f64 = 190.;
const PLATES: f64 = 36.;
const KEPT: f64 = 40.;

/// Слева ли от очага этот котик.
fn is_left(site: Site, who: Voice) -> bool {
    site.seat(who).x < site.hearth().x
}

/// Где пишут имя: над головой, а длинное отступает от очага, чтобы не наехать на соседнее.
fn name_at(site: Site, who: Voice, name: &str) -> Vec2 {
    if let Voice::Guest(_) = who {
        return site.seat(who);
    }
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
    /// На сколько точек приподнять кадр такой высоты в вечер друзей: на телефоне крыша почты иначе не поместится.
    pub(super) fn lodge_lift(&self, tall: i32) -> f64 {
        let (lodge, hero) = (&self.world.lodge, &self.world.hero);
        let site = lodge.site.filter(|_| lodge.evening.is_on && !hero.indoors);
        let site = site.filter(|site| hero.position.distance_to(site.hearth()) < PARTY);
        let half = f64::from(tall) / 2.;
        site.map_or(0., |site| {
            let top = site.root().y() - TALL - PLATES / self.scale();
            (hero.position.y() - half - top).clamp(0., (half - KEPT).max(0.))
        })
    }

    /// Где стоит домик, если его сейчас видно.
    pub(super) fn lodge_in(&self, frame: Rect) -> Option<Site> {
        let site = self.world.lodge.site.filter(|_| !self.world.hero.indoors)?;
        site.frame().intersects(frame).then_some(site)
    }

    /// Рисунок домика, если его сейчас видно.
    fn lodge_show(&self, frame: Rect) -> Option<Show> {
        self.lodge_in(frame)?;
        self.show_of_lodge()
    }

    fn show_of_lodge(&self) -> Option<Show> {
        let lodge = &self.world.lodge;
        let site = lodge.site.filter(|_| !self.world.hero.indoors)?;
        let pair = self.world.lodgers()?;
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
            far: lodge.bag.far,
            is_evening: lodge.evening.is_on,
            beacon: self.world.beacon(),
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

    /// Домик: он стоит за клетками мира, как здания глав. А за почтой Снега — маяк: он высокий, и его лучи видно издалека.
    pub(super) fn draw_lodge_house(&self, behind: &mut Canvas, frame: Rect) {
        if let Some(show) = self.show_of_lodge().filter(|show| show.has_beacon(frame)) {
            show.draw_beacon(behind);
        }
        if let Some(show) = self.lodge_show(frame) {
            show.draw_house(behind, &self.world.lodge_depths());
        }
    }

    /// Его окна: ночью домик темнеет, а они светятся. `dark` — как темно вокруг, 0..=1.
    pub(super) fn draw_lodge_windows(&self, panes: &mut Canvas, frame: Rect, dark: f64) {
        if let Some(show) = self.show_of_lodge().filter(|show| show.has_beacon(frame)) {
            show.draw_beacon_light(panes, dark);
        }
        if let Some(show) = self.lodge_show(frame) {
            show.draw_windows(panes, dark);
        }
    }

    /// Огонь в очаге и гости на крыше: их темнота тоже не гасит.
    pub(super) fn draw_lodge_fire(&self, sketch: &mut Canvas, frame: Rect) {
        let Some(show) = self.lodge_show(frame) else {
            return;
        };
        show.draw_fire(sketch);
        show.draw_guests(sketch);
        // Подписан только тот, кто говорит: все двенадцать имён не поместятся.
        let speaker = self.lodge_line().map(|(who, ..)| who);
        if let Some(who @ Voice::Guest(_)) = speaker {
            self.draw_lodger_name(sketch, &show, who);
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
                self.draw_lodger_name(sketch, &show, who);
            }
        }
    }

    fn draw_lodger_name(&self, sketch: &mut Canvas, show: &Show, who: Voice) {
        let name = self.lang.shout(self.lang.text(show.pair.name(who)));
        sketch.move_to(name_at(show.site, who, &name));
        folk::draw_name(sketch, &name);
        sketch.move_to(Vec2::default());
    }

    /// У Ивы есть письмо, и отнести его некому, или кому-то из хозяев привезли своё: над ним прыгает конверт.
    pub(super) fn draw_mail(&self, sketch: &mut Canvas, frame: Rect) {
        let (Some(site), Some((who, _))) = (self.lodge_in(frame), self.lodge_letter()) else {
            return;
        };
        let low = ENVELOPE[usize::from(self.is_lodger_named(site, who))];
        sketch.move_to(site.seat(who));
        letters::mail(sketch, low, self.world.lodge.time);
        sketch.move_to(Vec2::default());
    }

    /// Над кем конверт и своё ли это письмо. Заговорили — он не мешает облачку.
    fn lodge_letter(&self) -> Option<(Voice, bool)> {
        let world = &self.world;
        let sends = world.has_letter_to_send().then_some((Voice::First, false));
        let letter = sends.or_else(|| Some((world.far_letter_to()?, true)));
        letter.filter(|_| world.lodge.line().is_none())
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
        if let Voice::Guest(_) = who {
            let mut bubble = self.bubble(speech, COLUMNS, HUNG);
            bubble.hang();
            return self.unveiled((at, bubble, frame));
        }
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
        let pair = self.world.lodgers()?;
        (target.deed == Deed::Lodge).then(|| match self.lodge_letter() {
            _ if self.world.can_climb() => words::climb(pair.both),
            Some((to, true)) => words::give_letter(pair.name(to)),
            Some((_, false)) => words::take_letter(pair.both),
            None => words::talk(pair.both),
        })
    }

    /// Плашка для того, кто сидит с друзьями на крыше почты.
    pub(super) fn roof_words(&self) -> Option<&'static str> {
        let is_perched = self.world.hero.is_perched();
        is_perched.then(|| words::on_the_roof(self.by_touch()))
    }
}
