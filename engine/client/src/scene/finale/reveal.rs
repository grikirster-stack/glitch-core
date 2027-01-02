//! Письмо из Костяного края говорит, кто стучит (docs/adr/0039-answer-me.md, шестьдесят второй проход). Кто не читает, этого не узнал
//! бы. Поэтому чуть погодя, когда листок дочитан и вокруг тихо, то же самое говорят три картинки.
//!
//! Видят их по разу. Кто сложил письмо раньше, чем они появились, увидит их в следующий раз, как откроет свой мир. А в гостях, где
//! всё уже прочли без котика, картинок нет: тайну ему пока никто не раскрывал.
#[cfg(test)]
mod tests;

use super::{Scene, STEP};
use mur_glitch_core::world::{GameWorld, Port};

/// Как часто спрашиваем мир, не сложилось ли письмо.
const LOOK: f64 = 0.5;
/// Столько секунд должно быть тихо.
const CALM: f64 = 1.5;

/// Знает ли этот котик, кто стучит.
pub(in crate::scene) struct Reveal {
    is_told: bool,
    port: Port,
    /// Картинки ждут тихой минуты. И сколько она уже длится.
    is_due: bool,
    calm: f64,
    look: f64,
}

/// Какие картинки игрок посмотрел в этот раз: их запомнит профиль.
#[derive(Clone, Copy, Default)]
pub(crate) struct Seen {
    /// Кто стучит.
    pub knocker: bool,
    /// До какого снимка альбома досмотрел «В прошлый раз». Ноль — не смотрел.
    pub lately: u32,
    /// Все семь писем прожиты, и где ждёт Первая семёрка, он видел.
    pub seven: bool,
}

impl Reveal {
    /// Что прочли до котика, он и не должен узнать сразу у входа.
    pub fn new(world: &GameWorld) -> Self {
        Self {
            is_told: world.letter_news().is_cat,
            port: world.harbour(),
            is_due: false,
            calm: 0.,
            look: 0.,
        }
    }
}

impl Scene {
    /// Открыли свой мир. Письмо в нём сложено, а картинок игрок ещё не видел — они подождут тихой минуты.
    pub(crate) fn owe_reveal(&mut self, is_seen: bool) {
        let reveal = &mut self.reveal;
        reveal.is_due |= reveal.is_told && !is_seen;
    }

    /// Свободен ли экран, и не до чего ли ещё котику: ни окна, ни тени рядом, ни стука, ни листка, который читают вслух.
    pub(in crate::scene) fn is_quiet(&self) -> bool {
        let is_busy = self.covers_heading() || !self.heading.is_away() || self.indoors.is_some();
        let is_loud = self.world.has_foe_near() || self.world.is_listening();
        !(is_busy || is_loud || self.hears_paper())
    }

    pub(in crate::scene) fn step_reveal(&mut self) {
        self.reveal.look -= STEP;
        if self.reveal.look <= 0. {
            self.reveal.look = LOOK;
            let (is_cat, port) = (self.world.letter_news().is_cat, self.world.harbour());
            let reveal = &mut self.reveal;
            // Котик прилетел туда, где письмо уже прочли: для здешних это не новость.
            let is_moved = std::mem::replace(&mut reveal.port, port) != port;
            reveal.is_due |= is_cat && !reveal.is_told && !is_moved;
            reveal.is_told |= is_cat;
        }
        if !self.reveal.is_due {
            return;
        }
        self.reveal.calm = if self.is_quiet() {
            self.reveal.calm + STEP
        } else {
            0.
        };
        if self.reveal.calm >= CALM {
            (self.reveal.is_due, self.seen.knocker) = (false, true);
            self.open_answer();
        }
    }
}
