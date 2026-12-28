//! Песенка, которая звучит у озера: голос котика или лапы, а следом, тише, — ответ рощи.

use super::song::Shape;
use crate::{math::Vec2, state::State};
use alloc::vec::Vec;

/// Сколько секунд звучит слог.
pub const BEAT: f64 = 0.39;

#[derive(Clone, Debug, Default, PartialEq, State)]
pub struct Chant {
    /// Слоги по цветам лепестков.
    pub notes: Vec<u8>,
    /// Чья это песенка: на горизонте засветится это место.
    pub shape: Shape,
    /// Откуда она слышна.
    pub source: Vec2,
    /// Сколько слогов ещё впереди вместе с ответом.
    pub left: usize,
    /// Роща отвечает на неё.
    pub replies: bool,
    wait: f64,
    /// Голос, который звучал последним.
    pub voice: u8,
    /// Насколько ещё звучат его слог и ответ рощи: единица — только что начались.
    pub pulse: f64,
    pub echo: f64,
}

impl Chant {
    pub fn new(notes: Vec<u8>, shape: Shape, source: Vec2, replies: bool) -> Self {
        let left = notes.len() * if replies { 2 } else { 1 };
        Self {
            notes,
            shape,
            source,
            left,
            replies,
            ..Self::default()
        }
    }

    /// Песенку уже спели или сыграли, и теперь отвечает одна роща.
    pub fn reply(notes: Vec<u8>, shape: Shape, source: Vec2) -> Self {
        let left = notes.len();
        Self {
            left,
            wait: 2.0 * BEAT,
            ..Self::new(notes, shape, source, true)
        }
    }

    /// Замолчать на полуслове.
    pub fn hush(&mut self) {
        (self.left, self.pulse, self.echo) = (0, 0.0, 0.0);
    }

    pub fn is_silent(&self) -> bool {
        self.left == 0
    }

    /// Прошло `dt` секунд. Ответ — какой голос запел и роща ли это.
    pub fn step(&mut self, dt: f64) -> Option<(u8, bool)> {
        self.pulse = (self.pulse - dt / BEAT).max(0.0);
        self.echo = (self.echo - dt / BEAT).max(0.0);
        if self.is_silent() {
            return None;
        }
        self.wait -= dt;
        if self.wait > 0.0 {
            return None;
        }
        let count = self.notes.len();
        self.voice = self.notes[(count - self.left % count) % count];
        let is_answer = self.replies && self.left <= count;
        if is_answer {
            self.echo = 1.0;
        } else {
            self.pulse = 1.0;
        }
        self.left -= 1;
        // Перед ответом роща молчит на слог дольше.
        let is_turn = self.replies && self.left == count;
        self.wait = if is_turn { 2.0 * BEAT } else { BEAT };
        Some((self.voice, is_answer))
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use alloc::vec;

    const DT: f64 = 1.0 / 60.0;

    /// Какие голоса прозвучали и на каком шаге.
    fn listen(mut chant: Chant) -> Vec<(usize, u8, bool)> {
        let steps = (0..600).filter_map(|i| chant.step(DT).map(|(voice, echo)| (i, voice, echo)));
        steps.collect()
    }

    #[test]
    fn the_grove_repeats_the_name_after_a_pause() {
        let at = Vec2::default();
        let heard = listen(Chant::new(vec![4, 1, 4], Shape::Lake, at, true));
        let voices: Vec<_> = heard
            .iter()
            .map(|(_, voice, echo)| (*voice, *echo))
            .collect();
        let own = [(4, false), (1, false), (4, false)];
        let answer = [(4, true), (1, true), (4, true)];
        assert_eq!(voices, [own, answer].concat());
        let gap = |i: usize| heard[i + 1].0 - heard[i].0;
        assert!(gap(0) == gap(1) && gap(3) == gap(4) && gap(2) > gap(1) * 3 / 2);
        assert_eq!(
            listen(Chant::new(vec![2, 2], Shape::Grove, at, false)).len(),
            2
        );
        let reply = listen(Chant::reply(vec![2, 2], Shape::Grove, at));
        assert!(reply.iter().all(|(_, _, echo)| *echo) && reply[0].0 > 40);
    }

    #[test]
    fn a_hushed_chant_says_nothing_more() {
        let mut chant = Chant::new(vec![1, 1], Shape::Grove, Vec2::default(), true);
        assert_eq!(chant.step(DT), Some((1, false)));
        assert!(chant.pulse > 0.9);
        chant.hush();
        assert!(chant.is_silent() && chant.pulse == 0.0);
        assert!(listen(chant).is_empty());
    }
}
