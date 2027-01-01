//! Радисты Тим и Кир у Большого дерева на экране: антенна с рупором, котики, облачко над тем, кто говорит, и буква E.
//! Рисунок — в [`mur_glitch_core::aerial`], сценки и звонки со звёзд ведёт мир.
#[cfg(test)]
mod tests;

use super::{folk, pages::Said, words, Scene};
use mur_glitch_core::{
    aerial::{Easel, Show, Site, Voice, EASEL_TOP, FRAME_AROUND, KIR_NAME, NAMES, TIM_NAME},
    canvas::{Canvas, Rect},
    fog,
    math::Vec2,
    world::{Deed, Speech},
};

/// Ближе стольких точек к котику видно, как его зовут.
const NAMED: f64 = 64.;
/// Кир поворачивается к гостю, который подошёл так близко.
const NOTICE: f64 = 72.;
/// Букв в строке облачка и его низ над головой, где имени нет и где есть.
const COLUMNS: usize = 26;
const LOW: i32 = -28;
const LOW_NAMED: i32 = -40;
/// Облачко рупора висит над планками антенны: сам он под ними, и видно, что говорит он, а не Кир.
const LOW_HORN: i32 = -36;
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
        let horn = &self.world.afar.horn;
        let call = horn
            .speech()
            .map(|(who, act, speech)| (who, act, speech.age));
        Show {
            site,
            time: aerial.time,
            line: line.or(call).or_else(|| self.theater_role()),
            guest: (is_near && stage.is_none()).then(|| gap.x()),
            stage,
            horn: self.world.has_horn().then(|| horn.out()),
            calm: self.less_glitch,
        }
    }

    /// Кто из них говорит словами: в сценке или в разговоре с другом со звезды.
    pub(super) fn aerial_line(&self) -> Option<(Voice, Speech)> {
        let line = self.world.aerial.line();
        let line = line.map(|(line, speech)| (line.who, speech));
        let call = || {
            let (who, _, speech) = self.world.afar.horn.speech()?;
            Some((who, speech))
        };
        line.or_else(call)
            .filter(|(_, speech)| !speech.text.is_empty())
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
        self.draw_easel(sketch);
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

    /// Доска улик рядом с Киром: нитку на ней видно издали.
    fn draw_easel(&self, sketch: &mut Canvas) {
        let Some((at, legs)) = self.world.clue_board() else {
            return;
        };
        let case = &self.world.aerial.case;
        sketch.move_to(at);
        let easel = Easel {
            case: self.world.board_case(),
            yarn: self.world.yarn(),
            legs,
            age: case.age(),
            calm: self.less_glitch,
        };
        easel.draw(sketch);
    }

    fn is_named_radist(&self, site: Site, who: Voice) -> bool {
        let is_cat = matches!(who, Voice::Tim | Voice::Kir);
        is_cat && self.world.hero.position.distance_to(site.seat(who)) < NAMED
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

    /// Облачко над тем, кто говорит, от какой точки оно растёт и где ему можно стоять. У эфира оно над трансивером, у
    /// рупора — над всей антенной, а у остальных — сбоку от неё, чтобы её не закрыть: у Кира справа, у Тима слева.
    pub(super) fn aerial_bubble(&self, site: Site, frame: Rect) -> Option<Said> {
        let (who, speech) = self.aerial_line()?;
        let at = site.seat(who);
        let low = if who == Voice::Horn {
            LOW_HORN
        } else if self.is_named_radist(site, who) {
            LOW_NAMED
        } else {
            LOW
        };
        let mast = site.root().x;
        // Доску улик облачко не закрывает: на ней как раз вешают снимок.
        let board = self.world.clue_board().map(|(board, _)| board);
        let board = board.filter(|board| match who {
            Voice::Horn => false,
            Voice::Kir => board.x > mast,
            Voice::Tim | Voice::Air => board.x < mast,
        });
        let above = |board: Vec2| (board.y() - EASEL_TOP - at.y()) as i32 - 3;
        let low = board.map_or(low, |board| low.min(above(board)));
        let (left, right) = match who {
            Voice::Horn => (frame.x, frame.right()),
            Voice::Kir => (frame.x.max(mast + ASIDE), frame.right()),
            Voice::Tim | Voice::Air => (frame.x, frame.right().min(mast - ASIDE)),
        };
        let room = Rect::new(left, frame.y, right - left, frame.h);
        Some((at, self.bubble(&speech, COLUMNS, low), room))
    }

    pub(super) fn draw_aerial_speech(&self, sketch: &mut Canvas, frame: Rect) {
        if let Some((at, bubble, room)) = self.radist_bubble(frame) {
            sketch.move_to(at);
            bubble.draw(sketch, at, room);
            sketch.move_to(Vec2::default());
        }
    }

    /// Облачко у антенны, а в день театра — у сцены.
    pub(super) fn radist_bubble(&self, frame: Rect) -> Option<Said> {
        let site = self.aerial_in(frame)?;
        let bubble = self.aerial_bubble(site, frame);
        let bubble = bubble.or_else(|| self.theater_bubble(site, frame))?;
        Some(self.unveiled(bubble))
    }

    /// Кому из радистов досталась E: буква встаёт под его лапками.
    pub(super) fn radist_aimed(&self) -> Option<Vec2> {
        let target = self.target()?;
        (target.deed == Deed::Aerial).then(|| self.world.aerial_at_hand())?
    }

    /// Куда встаёт буква E, если она откроет доску улик: под ножки, а на склоне — под ту, что длиннее.
    pub(super) fn clues_aimed(&self) -> Option<Vec2> {
        self.target().filter(|target| target.deed == Deed::Clues)?;
        let (at, [left, right]) = self.world.clue_board()?;
        Some(at.offset(0., left.max(right).into()))
    }

    /// Плашка: с кем поговорит клавиша E, а гудит рупор или пришёл театр — что она сделает.
    pub(super) fn aerial_words(&self) -> Option<String> {
        match self.target()?.deed {
            Deed::Aerial => {}
            Deed::Clues => return Some("E - доска улик".to_owned()),
            _ => return None,
        }
        let show = self.theater_words().or_else(|| self.horn_words());
        let show = show.map(str::to_owned);
        Some(show.unwrap_or_else(|| words::talk(NAMES)))
    }

    /// Что сделает клавиша E, пока на связи друг со звезды.
    fn horn_words(&self) -> Option<&'static str> {
        if self.world.horn_calls() {
            Some("E - ответить другу")
        } else {
            let is_on = self.world.afar.horn.is_on();
            is_on.then_some("E - дальше")
        }
    }
}
