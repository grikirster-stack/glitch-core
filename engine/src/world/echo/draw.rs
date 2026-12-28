//! Лапа, звёздочка, Гость и песенка над пианино, какими их видит котик, чей ход.

use super::{super::GameWorld, FLIGHT};
use crate::{
    body::center,
    canvas::Canvas,
    echo::{
        art::{draw_fall, star, Paw},
        choir::Choice,
        song::{voice, Shape},
        Art,
    },
    math::Vec2,
};

impl GameWorld {
    /// Всё, что видно у озера.
    pub fn draw_echo(&self, canvas: &mut Canvas, art: &Art) {
        let singer = &self.singer;
        if !singer.is_shown {
            return;
        }
        let time = self.clock.seconds;
        let song = &self.echo.song;
        if let Some(guest) = &singer.guest {
            let pulse = guest.source.map_or(0.0, |_| singer.chant.pulse);
            art.draw_guest(canvas, guest.at, (guest.time, pulse), song.color);
            if guest.stage >= 5 {
                let behind = if guest.side > 0.0 { 64.0 } else { -42.0 };
                let at = guest.at.offset(behind, 9.0);
                art.draw_flowers(canvas, at, guest.time, guest.stage == 7);
            }
        }
        let Some(shore) = self.echo.shore else {
            return;
        };
        canvas.aside(shore.at(), |canvas| {
            self.draw_star(canvas, singer.from - shore.at());
            if song.awake {
                self.draw_paw(canvas, art, time);
            }
        });
    }

    /// Звёздочка летит к озеру всё быстрее. Даже при дальнем береге начало следа видно у котика.
    fn draw_star(&self, canvas: &mut Canvas, from: Vec2) {
        let left = self.singer.fall / FLIGHT;
        if left > 0.0 {
            draw_fall(canvas, from * (1.0 - (1.0 - left) * (1.0 - left)), from);
        }
    }

    fn draw_paw(&self, canvas: &mut Canvas, art: &Art, time: f64) {
        let (singer, song) = (&self.singer, &self.echo.song);
        let (chant, trial) = (&singer.chant, singer.trial);
        let is_first = trial.is_none_or(|trial| trial.shape == Shape::Grove);
        let look = Paw {
            time,
            pulse: chant.pulse,
            color: trial.map_or(song.color, |trial| voice(trial.color)),
            is_solo: song.words.is_empty() && is_first,
            is_named: song.color != 0,
            lean: singer.glint.lean,
            dip: singer.glint.dip,
        };
        art.draw_paw(canvas, look);
        art.draw_glint(canvas, &singer.glint, time);
        let choice = trial.map(|trial| Choice {
            shape: trial.shape,
            color: trial.color,
            second: trial.second,
            has_more: song.next_shape(trial.shape) != Some(trial.shape),
        });
        let sound = (chant.voice, chant.pulse.max(chant.echo));
        art.draw_choir(canvas, &self.voices(), choice, time, sound);
        if trial.is_none() {
            return;
        }
        // Слоги имени звёздочками: поющая — крупнее.
        let count = chant.notes.len();
        let shift = if is_first {
            Vec2::default()
        } else {
            Vec2::new(47.0, 42.0)
        };
        for i in 0..count {
            let x = (i as f64 - (count as f64 - 1.0) * 0.5) * 10.0;
            let size = if chant.left + i + 1 == count {
                0.54
            } else {
                0.34
            };
            star(canvas, shift.offset(x, -78.0), size);
        }
    }

    /// Песенка над пианино, на котором котик её играет.
    pub fn draw_piano_song(&self, canvas: &mut Canvas, art: &Art) {
        let singer = &self.singer;
        let Some((cell, keys)) = singer.piano else {
            return;
        };
        let chant = &singer.chant;
        let color = chant.notes.first().copied().unwrap_or(0);
        canvas.aside(center((cell.x, cell.y)), |canvas| {
            let count = chant.notes.len();
            art.draw_keys(
                canvas,
                (keys, count),
                color,
                (self.clock.seconds, chant.echo),
            );
        });
    }
}
