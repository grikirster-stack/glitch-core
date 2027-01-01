//! Лапа, звёздочка, Гость и песенка над пианино, какими их видит котик, чей ход.

use super::{super::GameWorld, FLIGHT};
use crate::{
    body::{cell_of, center},
    canvas::{Canvas, Rect},
    echo::{
        art::{draw_fall, star, Paw},
        choir::Choice,
        song::{voice, Shape},
        Art,
    },
    math::Vec2,
    worldgen::Area,
};
use alloc::vec::Vec;

impl GameWorld {
    /// Всё, что видно у озера. С «Меньше глитча» круг голосов не крутится, а переступает.
    pub fn draw_echo(&self, canvas: &mut Canvas, art: &Art, is_calm: bool) {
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
                self.draw_paw(canvas, art, (time, is_calm));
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

    fn draw_paw(&self, canvas: &mut Canvas, art: &Art, (time, is_calm): (f64, bool)) {
        let (singer, song) = (&self.singer, &self.echo.song);
        let (chant, trial) = (&singer.chant, singer.trial);
        let is_first = trial.is_none_or(|trial| trial.shape == Shape::Grove);
        let feast = self.lumin().map(|show| show.loud());
        let look = Paw {
            time,
            pulse: feast.unwrap_or(chant.pulse),
            color: trial.map_or(song.color, |trial| voice(trial.color)),
            is_solo: song.words.is_empty() && is_first,
            is_named: song.color != 0,
            lean: singer.glint.lean,
            dip: singer.glint.dip,
        };
        let sound = (chant.voice, chant.pulse.max(chant.echo));
        // Круг голосов ходит вокруг лапы: сперва те, что за ней.
        let has_ring = self.draw_ring(canvas, art, (time, is_calm, true), sound);
        art.draw_paw(canvas, look);
        art.draw_glint(canvas, &singer.glint, time);
        if has_ring {
            self.draw_ring(canvas, art, (time, is_calm, false), sound);
            return;
        }
        let choice = trial.map(|trial| Choice {
            shape: trial.shape,
            color: trial.color,
            second: trial.second,
            has_more: song.next_shape(trial.shape) != Some(trial.shape),
        });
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

    /// Круг голосов: в нём ловят слово, и в нём же поют праздник. `false` — голоса стоят по местам.
    fn draw_ring(
        &self,
        canvas: &mut Canvas,
        art: &Art,
        clock: (f64, bool, bool),
        sound: (u8, f64),
    ) -> bool {
        let voices: Vec<u8> = self.echo.song.voices().collect();
        if let Some(show) = self.lumin() {
            show.draw_ring(canvas, art, &voices, clock);
        } else if let Some(circle) = self.circle() {
            circle.draw(canvas, art, &voices, clock, sound);
        } else {
            return false;
        }
        true
    }

    /// Праздник света: огоньки с воды и свет, который бежит по двору. `frame` — что видно на экране.
    pub fn draw_lumin(
        &self,
        canvas: &mut Canvas,
        shine: &mut Canvas,
        frame: Rect,
        is_calm: bool,
    ) {
        let Some(show) = self.lumin() else {
            return;
        };
        let lamps = if show.runs() {
            let (x, y) = cell_of(Vec2::new(frame.x.into(), frame.y.into()));
            self.lanterns(Area {
                x,
                y,
                w: (frame.w / 16.0) as i32 + 2,
                h: (frame.h / 16.0) as i32 + 2,
            })
        } else {
            Vec::new()
        };
        show.draw(canvas, shine, is_calm, &lamps);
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
