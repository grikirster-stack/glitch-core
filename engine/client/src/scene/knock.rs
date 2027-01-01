//! «Кто стучит?» на экране (scripts/entities/knock_fx.gd, yard_bell.gd, hud.gd): колокольчик качается в такт,
//! под лапами толкается тёплый свет, под колокольчиком светится подарок, а плашка говорит, чего там ждут.
//! Далеко от двора светится и земля рядом с котиком: в ответ стучат прямо по ней. В краю, где двора нет, там же
//! ждёт и подарок. А после первого вечера в новом мире к тому, кто постучал, слетает огонёк котёнка и говорит облачком.
#[cfg(test)]
pub(super) mod tests;

use super::{pages::Said, Scene, STEP};
use mur_glitch_core::{
    canvas::{Canvas, Rect},
    knock::Chime,
    math::Vec2,
    sound::{Cue, Sound},
    street::{self, chimes, Thing},
    world::Deed,
    yard,
};

/// Столько секунд после победы в главах Снега внизу слушают, а потом отвечают.
const REPLY: f64 = 1.8;
/// Букв в строке облачка котёнка, низ этого облачка над огоньком и рамка, за которую он с облачком не выходит.
const COLUMNS: usize = 26;
const LOW: i32 = -13;
const REACH: Rect = Rect::new(-190., -130., 380., 200.);

/// Ответ на сигнал маяка в конце кампании. Мир под итогом главы стоит, поэтому звучит он отдельно.
pub(super) struct Answer {
    wait: f64,
    chime: Chime,
    /// Где под снегом толкается свет.
    pool: Vec2,
}

impl Scene {
    /// Колокольчик двора качается от каждого своего удара, и от лапы, и сам. Колокольчики звёзд — от своих.
    pub(super) fn hear_knock(&mut self) {
        let street = &mut self.sights.street;
        if self.world.knock.rings_bell() {
            street.swing.sway();
        }
        for (bell, note) in self.world.knock.star_strikes() {
            street.chimes.strike(bell, note);
        }
    }

    /// Колокольчики друзей под кроной и венки рассказанных сказок на стволе — в одном слое с колокольчиком двора.
    pub(super) fn draw_star_bells(&self, sketch: &mut Canvas, layer: i32, frame: Rect) {
        if layer != Thing::Bell.layer() || !self.sees_crown(frame) {
            return;
        }
        for (at, names) in self.world.star_wreaths() {
            chimes::wreath(sketch, at, names);
        }
        let (bells, time) = (self.world.star_bells(), self.world.clock.seconds);
        let own = &self.sights.street.chimes;
        own.draw(sketch, &bells, time, self.less_glitch);
    }

    /// Видно ли в кадре Большое дерево.
    fn sees_crown(&self, frame: Rect) -> bool {
        const TREE: Rect = Rect::new(-60., -400., 300., 420.);
        TREE.moved(yard::bell_pos(self.world.land.camp))
            .intersects(frame)
    }

    /// Глава в Снегу пройдена: скоро ответят снизу. `rings` — вместе с колокольчиком, который теперь у котика.
    pub(super) fn await_answer(&mut self, rings: bool) {
        self.story.answer = Some(Answer {
            wait: REPLY,
            chime: if rings {
                Chime::call(false)
            } else {
                Chime::below(self.world.hero.position)
            },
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
        let bells = strikes.iter().filter(|hit| hit.rings);
        self.cues.extend(bells.map(|hit| Cue {
            sound: if hit.is_long {
                Sound::KnockDong
            } else {
                Sound::KnockDing
            },
            at: None,
            volume: -8.,
            pitch: 1.0.into(),
        }));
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
        if !self.world.hero.indoors {
            self.world.draw_wisp(shine, self.less_glitch);
        }
        self.sights
            .street
            .chimes
            .shine(shine, &self.world.star_bells());
        if let Some(answer) = &self.story.answer {
            answer.chime.draw(shine, &[], answer.pool, self.less_glitch);
        }
    }

    /// Что говорит котёнок: облачко висит над его огоньком.
    pub(super) fn draw_wisp_speech(&self, sketch: &mut Canvas, frame: Rect) {
        if let Some((at, bubble, room)) = self.wisp_bubble(frame) {
            sketch.move_to(at);
            bubble.draw(sketch, at, room);
            sketch.move_to(Vec2::default());
        }
    }

    pub(super) fn wisp_bubble(&self, frame: Rect) -> Option<Said> {
        let wisp = self.world.wisp()?;
        let at = wisp.place(self.less_glitch).rounded();
        let is_seen = !self.world.hero.indoors && REACH.moved(at).intersects(frame);
        let speech = wisp.speech().filter(|_| is_seen)?;
        let bubble = self.bubble(&speech, COLUMNS, LOW);
        Some(self.unveiled((at, bubble, frame)))
    }

    /// Росток света, который ждёт под колокольчиком. Лежит он в одном слое с ним.
    pub(super) fn draw_knock_gift(&self, sketch: &mut Canvas, layer: i32) {
        if layer != Thing::Bell.layer() {
            return;
        }
        if let Some(at) = self.world.knock_gift() {
            sketch.move_to(at);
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
