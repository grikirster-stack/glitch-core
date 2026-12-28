//! «Кто стучит?» на экране (scripts/entities/knock_fx.gd, yard_bell.gd, hud.gd): колокольчик качается в такт,
//! под лапами толкается тёплый свет, под колокольчиком светится подарок, а плашка говорит, чего там ждут.
//! Далеко от двора светится и земля рядом с котиком: в ответ стучат прямо по ней.
#[cfg(test)]
mod tests;

use super::{Scene, STEP};
use mur_glitch_core::{
    canvas::Canvas,
    knock::Chime,
    math::Vec2,
    sound::{Cue, Sound},
    street::{self, Thing},
    world::Deed,
    yard,
};

/// Столько секунд после победы в последней главе внизу слушают маяк, а потом отвечают.
const REPLY: f64 = 1.8;

/// Ответ на сигнал маяка в конце кампании. Мир под итогом главы стоит, поэтому звучит он отдельно.
pub(super) struct Answer {
    wait: f64,
    chime: Chime,
    /// Где под снегом толкается свет.
    pool: Vec2,
}

impl Scene {
    /// Колокольчик двора качается от каждого своего удара, и от лапы, и сам.
    pub(super) fn hear_knock(&mut self) {
        if self.world.knock.rings_bell() {
            self.sights.street.swing.sway();
        }
    }

    /// Последняя глава пройдена: скоро ответят снизу.
    pub(super) fn await_answer(&mut self) {
        self.story.answer = Some(Answer {
            wait: REPLY,
            chime: Chime::below(self.world.hero.position),
            pool: self.world.glow_below(),
        });
    }

    pub(super) fn step_answer(&mut self) {
        let Some(answer) = &mut self.story.answer else {
            return;
        };
        answer.wait -= STEP;
        if answer.wait > 0. {
            return;
        }
        let (strikes, is_over) = answer.chime.step(STEP);
        let at = Some(answer.pool);
        self.cues.extend(strikes.iter().map(|hit| Cue {
            sound: if hit.is_long {
                Sound::KnockPurr
            } else {
                Sound::KnockDeep
            },
            at,
            volume: -1.,
            pitch: 1.0.into(),
        }));
        if is_over {
            self.story.answer = None;
        }
    }

    /// Свет стука: под двором, под лапами или под снегом у маяка. И место, где ждут ответа лапой.
    pub(super) fn draw_knock(&self, shine: &mut Canvas) {
        self.world.draw_knock_spot(shine, self.less_glitch);
        self.world.draw_knock(shine, self.less_glitch);
        if let Some(answer) = &self.story.answer {
            answer.chime.draw(shine, &[], answer.pool, self.less_glitch);
        }
    }

    /// Росток света, который ждёт под колокольчиком. Лежит он в одном слое с ним.
    pub(super) fn draw_knock_gift(&self, sketch: &mut Canvas, layer: i32) {
        if layer == Thing::Bell.layer() && self.world.has_knock_gift() {
            sketch.move_to(yard::bell_pos(self.world.land.camp));
            street::gift(sketch, self.world.clock.seconds);
            sketch.move_to(Vec2::default());
        }
    }

    /// Чего история ждёт у колокольчика и там, где светится земля. `true` — котик у цели, и можно нажать E.
    pub(super) fn knock_words(&self) -> Option<(String, bool)> {
        let words = match self.target()?.deed {
            Deed::Bell => self.world.bell_hint()?,
            Deed::Knock => self.world.spot_hint(),
            _ => return None,
        };
        let is_button = words.starts_with("[E]");
        Some((words.replace("[E] —", "E -"), is_button))
    }
}
