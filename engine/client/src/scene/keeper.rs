//! Сосед мира в кадре (scripts/machines/keeper_post.gd): котик с ником и нашивкой, блок в лапках, облачко, строка в чате и
//! таблички с никами тех, кто помогал ему строить. Чем он занят, решает мир
//! ([`Keeper`](mur_glitch_core::world::Keeper)).
#[cfg(test)]
pub(super) mod tests;

use super::{folk, talk::Message, Scene, FULL_ROWS};
use crate::text;
use mur_glitch_core::{
    canvas::{Canvas, Rect},
    cat::{self, patch::Embroidery, Look, Mood, Outfit},
    catalog::Rgba,
    chat::Mode,
    hero,
    keeper::Charter,
    math::Vec2,
    worker,
    world::{Keeper, KeeperDuty, KeeperStance, Speech},
};

/// Котик с блоком в лапках не выходит за эту рамку вокруг своих лап.
const REACH: Rect = Rect::new(-20., -42., 40., 46.);
/// Быстро ли он перебирает лапками.
const PACE: f64 = 12.;
/// Букв в строке облачка и его низ над серединой котика: выше ника, как у друзей.
const COLUMNS: usize = 26;
const LOW: i32 = -35;
/// Котиков в мире больше стольких — его строку в чате читают только те, кто не дальше стольких точек, и погибшие.
const CROWD: usize = 8;
const HEARS: f64 = 2400.;
/// Дощечка с никами помощников: рамка, доска и буквы.
const FRAME: Rgba = Rgba::opaque(0x5E3F27);
const BOARD: Rgba = Rgba::opaque(0xE9D7A8);
const INK: Rgba = Rgba::opaque(0x3A2616);
const TALL: f32 = 11.;

/// Сосед, который сейчас в кадре: каким его описал файл мира, чем он занят и где стоит.
struct Resident<'a> {
    keeper: &'a Keeper,
    charter: &'a Charter,
    stance: KeeperStance,
}

impl Resident<'_> {
    /// Середина котика.
    fn middle(&self) -> Vec2 {
        self.stance.at.offset(0., hero::SIZE.y() * -0.5).rounded()
    }
}

impl Scene {
    fn resident(&self) -> Option<Resident<'_>> {
        Some(Resident {
            keeper: self.world.keeper()?,
            charter: self.world.charter()?,
            stance: self.world.keeper_stance()?,
        })
    }

    /// Он же на улице, которую видно. Дымок в стене — ещё не котик.
    fn resident_outside(&self) -> Option<Resident<'_>> {
        let resident = self.resident()?;
        (self.indoors.is_none() && !resident.stance.is_smoke).then_some(resident)
    }

    /// Его ник: где стоит котик, как его зовут на языке игрока и какой он масти.
    pub(super) fn resident_nick(&self) -> Option<(Vec2, &str, Look)> {
        let resident = self.resident_outside()?;
        let Charter { name, look, .. } = resident.charter;
        Some((resident.middle(), self.lang.text(name), *look))
    }

    /// Он на миникарте: точка, как у друга, и в одиночной игре.
    pub(super) fn resident_beacon(&self) -> Option<(Vec2, Look)> {
        let resident = self.resident()?;
        Some((resident.middle(), resident.charter.look))
    }

    pub(super) fn draw_resident(&self, sketch: &mut Canvas, frame: Rect) {
        let Some(resident) = self.resident() else {
            return;
        };
        let KeeperStance { at, walks, .. } = resident.stance;
        if self.indoors.is_some() || !REACH.moved(at).intersects(frame) {
            return;
        }
        let time = self.world.keeper_time();
        sketch.move_to(Vec2::default());
        if resident.stance.is_smoke {
            return worker::smoke(sketch, at, time);
        }
        let Resident {
            keeper, charter, ..
        } = resident;
        let carries = keeper.carries();
        let mut pose = folk::pose(
            resident.stance.facing,
            if walks { time * PACE } else { 0. },
            time,
        );
        pose.work = carries || keeper.duty == KeeperDuty::Works;
        let patch = keeper.patch(charter);
        let sewn = patch.as_ref().map(|patch| Embroidery {
            chest: Some(patch),
            hat: None,
            light: 0,
            shine: 0,
        });
        let outfit = Outfit::of(self.world.land.biome);
        sketch.move_to(resident.middle());
        cat::draw_stitched(sketch, charter.look, &pose, &Mood::default(), &outfit, sewn);
        if carries {
            let color = self.world.catalog.tile(keeper.cargo).color;
            worker::carry(sketch, &pose, color);
        }
        sketch.move_to(Vec2::default());
    }

    /// Что говорит сосед и где он сам. `None` — молчит, его не видно или его не слушают.
    pub(super) fn resident_speech(&self) -> Option<(Vec2, Speech)> {
        let resident = self.resident_outside()?;
        if self.unheard.contains_key(&resident.charter.ear()) {
            return None;
        }
        let words = self.resident_words(&resident);
        Some((resident.middle(), resident.keeper.voice().speech(words)?))
    }

    /// Его облачко и где он сам.
    pub(super) fn resident_bubble(&self) -> Option<(folk::Bubble, Vec2)> {
        let (at, speech) = self.resident_speech()?;
        let bubble = folk::Bubble::told(&speech, &speech.text, COLUMNS, LOW, self.lang);
        Some((bubble, at))
    }

    pub(super) fn draw_resident_speech(&self, sketch: &mut Canvas, frame: Rect) {
        let Some((bubble, at)) = self.resident_bubble() else {
            return;
        };
        if frame.contains(at.x, at.y) {
            sketch.move_to(at);
            bubble.draw(sketch, at, frame);
            sketch.move_to(Vec2::default());
        }
    }

    /// Что он говорит, на языке игрока.
    fn resident_words(&self, resident: &Resident) -> String {
        // Слово гостя — те же слоги, что у имён: по-английски «Лу-на-ра» пишут латиницей.
        let say = |words: &str| {
            let sung = self.lang.song(words);
            sung.unwrap_or_else(|| self.lang.text(words).to_owned())
        };
        resident.keeper.voice().words_in(resident.charter, say)
    }

    /// Он написал и в чат: его строка стоит в ленте и в окне чата, как строка друга. В одиночной игре говорить больше не с
    /// кем, и строку видит сам игрок, если не выключил чат у себя.
    pub(super) fn hear_resident(&mut self) {
        let Some(resident) = self.resident() else {
            return;
        };
        if !resident.keeper.voice().writes || self.reads() == Mode::Off {
            return;
        }
        let hero = &self.world.hero;
        let is_near = self.world.players() <= CROWD
            || hero.is_dead()
            || hero.position.distance_to(resident.stance.at) <= HEARS;
        let uid = resident.charter.ear();
        if !is_near || self.unheard.contains_key(&uid) {
            return;
        }
        let nick = self.lang.text(&resident.charter.name).to_owned();
        let text = self.resident_words(&resident);
        let note = format!("{nick}: {text}");
        if let Some(party) = &mut self.party {
            party.talks.keep(Message::of_resident(uid, nick, text));
        }
        // Он назвал игрока по имени: переводить и менять подписи клавиш в такой строке нельзя.
        self.notes.notify(&note, self.letters(), FULL_ROWS);
        self.arrange_notes();
    }

    /// Дощечки на его постройках: кто помогал строить.
    pub(super) fn draw_plaques(&self, sketch: &mut Canvas, frame: Rect) {
        for (at, nicks) in self.world.plaques() {
            let words = self.plaque_words(nicks);
            let board = Rect::new(0., -TALL, (text::width(&words, 1) + 5) as f32, TALL);
            if !board.grow(1.).moved(at).intersects(frame) {
                continue;
            }
            sketch.move_to(at);
            sketch.rect(board.grow(1.), FRAME);
            sketch.rect(board, BOARD);
            text::write_in(sketch, self.lang, (3, -9), &words, INK);
        }
        sketch.move_to(Vec2::default());
    }

    fn plaque_words(&self, nicks: &[String]) -> String {
        let nicks = nicks.join(", ");
        self.lang
            .fill("Помогали строить: {names}", &[("names", &nicks)])
    }
}
