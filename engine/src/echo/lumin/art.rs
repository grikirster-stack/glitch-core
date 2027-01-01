//! Как выглядит Луминара: круг поющих голов вокруг лапы, огоньки с воды и свет, который бежит по двору. Начало координат —
//! поверхность воды под ладонью.

use super::{Beat, Circle, Lumin, Wheel, CRY, FLASH, LANTERNS, RISE, ROUND, VOICES, WAVE};
use crate::{
    afar::{Quirk, SYLLABLES},
    canvas::{Canvas, Rect},
    catalog::Rgba,
    echo::{art::LIGHT, choir, song::SCALE, tone, Art},
    knock::halo,
    math::{cos, ease_out, sin, smoothstep, Vec2},
    seven::notes,
    telescope,
};
use alloc::vec::Vec;
use core::f64::consts::TAU;

/// Середина круга и его радиусы: он ходит вокруг ладони, а смотрим чуть сверху, поэтому сплюснут.
const MIDDLE: Vec2 = Vec2 { x: 0.0, y: -64.0 };
const RADIUS: (f64, f64) = (66.0, 16.0);
/// Пойманные слоги стоят над кругом.
const WORD: f64 = -102.0;
const APART: f64 = 17.0;
/// Голова ловит палец на столько точек вокруг.
const NEAR: f64 = 17.0;
/// Голос, который вышел вперёд, звучит столько секунд.
const SINGS: f64 = 0.45;
/// Слово сложено — и головы снова встают в ряд, за столько секунд.
pub(super) const PARTS: f64 = 0.7;
/// Огонёк живёт столько секунд и поднимается на столько точек, а взлетает не дальше стольких от ладони.
const LIFE: f64 = 7.6;
const TALL: f64 = 300.0;
const SHORE: f64 = 34.0;
/// Свет, который бежит по двору: его ширина и на какой дороге он гаснет.
const FRONT: Rect = Rect::new(-85.0, -160.0, 170.0, 200.0);
const FADES: f64 = 1500.0;
/// Столько раз круг повернётся за праздник и сколько секунд он крутится.
const TURNS: f64 = 5.0;
const SPIN: (f64, f64) = (ROUND.0 - 0.4, 17.2);

impl Wheel {
    /// Где стоит голова с этой ступени и насколько она близко: единица — впереди всех, минус единица — дальше всех. `row` —
    /// где она поёт обычно.
    fn seat(self, step: usize, row: Vec2) -> (Vec2, f64) {
        let angle = TAU * (step as f64 - self.turn) / VOICES as f64;
        let near = cos(angle);
        let seat = MIDDLE.offset(RADIUS.0 * sin(angle), RADIUS.1 * near);
        (row.lerp(seat, self.gathered).rounded(), near)
    }

    /// Чья голова в этой точке. Передняя закрывает задних.
    pub(super) fn pick(self, at: Vec2) -> Option<u8> {
        let seats = (0..VOICES).map(|step| (step, self.seat(step, MIDDLE)));
        let hit = seats.filter(|(_, (seat, _))| seat.distance_to(at) <= NEAR);
        let front = hit.max_by(|a, b| a.1 .1.total_cmp(&b.1 .1));
        front.map(|(step, _)| step as u8)
    }

    /// Головы от дальних к ближним: сперва те, что за лапой, а после неё — остальные. `voices` — в каком порядке голоса стоят
    /// над лапой, `pulse` — как громко сейчас поёт голос с этой ступени.
    fn draw(
        self,
        canvas: &mut Canvas,
        art: &Art,
        voices: &[u8],
        (time, is_behind): (f64, bool),
        pulse: impl Fn(usize) -> f64,
    ) {
        let row = |step: usize| {
            let i = voices.iter().position(|&voice| voice == SCALE[step]);
            i.map_or(MIDDLE, |i| choir::place(i, voices.len()))
        };
        let heads = (0..VOICES).map(|step| (step, self.seat(step, row(step))));
        let hides = |near: f64| near < 0.0 && self.gathered > 0.5;
        let mut heads: Vec<_> = heads
            .filter(|(_, (_, near))| hides(*near) == is_behind)
            .collect();
        heads.sort_by(|a, b| a.1 .1.total_cmp(&b.1 .1));
        for (step, (at, near)) in heads {
            let light = 1.0 - 0.15 * self.gathered * (1.0 - near);
            canvas.faded(light, |canvas| {
                art.draw_singer(
                    canvas,
                    at,
                    SCALE[step],
                    time + 0.4 * step as f64,
                    pulse(step),
                );
            });
        }
    }
}

/// Где палец ловит голоса: пока они ходят по кругу и когда снова стоят в ряд.
const WHEEL: Rect = Rect::new(-86.0, -98.0, 172.0, 68.0);
const ROW: Rect = Rect::new(-114.0, -112.0, 228.0, 44.0);

impl Circle {
    /// Насколько ещё слышно голос, который вышел вперёд.
    fn pulse(&self) -> f64 {
        if self.word().is_some() || self.front().is_none() {
            return 0.0;
        }
        let since = self.way() % 1.0 * super::PACE;
        (1.0 - since / SINGS).max(0.0)
    }

    /// Показали ли на хор, а не мимо.
    pub fn covers(&self, at: Vec2) -> bool {
        let area = if self.word().is_some() { ROW } else { WHEEL };
        area.contains(at.x, at.y)
    }

    /// Головы за лапой или перед ней. `sung` — чей слог звучит, когда слово поют целиком, и насколько громко.
    pub fn draw(
        &self,
        canvas: &mut Canvas,
        art: &Art,
        voices: &[u8],
        (time, is_calm, is_behind): (f64, bool, bool),
        (voice, sung): (u8, f64),
    ) {
        let wheel = self.wheel(is_calm);
        let front = self.front().filter(|_| self.word().is_none());
        let pulse = self.pulse();
        wheel.draw(canvas, art, voices, (time, is_behind), |step| {
            let own = if SCALE[step] == voice { sung } else { 0.0 };
            let first = if front == Some(step as u8) {
                pulse
            } else {
                0.0
            };
            f64::max(own, 0.8 * first)
        });
        if is_behind {
            return;
        }
        if let Some(front) = front {
            let (at, _) = wheel.seat(front.into(), MIDDLE);
            canvas.arc(at, 15.0, (0.0, TAU), 24, 2.0, LIGHT);
        }
        let notes = self.notes();
        for i in 0..SYLLABLES {
            let at = Vec2::new((i as f64 - 1.0) * APART, WORD);
            match notes.get(i) {
                Some(&note) => {
                    let fresh = if i + 1 == notes.len() { self.rest } else { 1.0 };
                    let arm = 5.0 + 4.0 * (1.0 - fresh / 0.5).max(0.0);
                    telescope::star(canvas, at, tone(note), arm, 1.0);
                }
                None => telescope::star(canvas, at, LIGHT, 1.0, 0.5),
            }
        }
    }
}

impl Lumin {
    /// Сколько секунд назад было последнее такое событие.
    fn age(&self, is: impl Fn(Beat) -> bool) -> Option<f64> {
        let heard = self.score[..self.struck].iter().rev();
        let mut heard = heard.filter(|(_, beat)| is(*beat));
        heard.next().map(|(at, _)| self.time - at)
    }

    fn wheel(&self, is_calm: bool) -> Wheel {
        let spun = TURNS * VOICES as f64 * smoothstep(SPIN.0, SPIN.1, self.time);
        Wheel {
            turn: if is_calm { 0.0 } else { spun },
            gathered: smoothstep(0.0, 0.5, self.time).min(self.fades()),
        }
    }

    /// Как громко сейчас поёт голос с этой ступени.
    fn pulse(&self, step: usize) -> f64 {
        let sings = |beat| match beat {
            Beat::Word(_) | Beat::Cry(_) => true,
            Beat::Voice(voice, _) | Beat::Place(voice) => usize::from(voice) == step,
            _ => false,
        };
        let age = self.age(sings);
        age.map_or(0.0, |age| (1.0 - age / SINGS).max(0.0))
    }

    /// Цвет праздника — цвет первого слога.
    fn tone(&self) -> Rgba {
        tone(self.word.notes()[0])
    }

    /// Каким цветом звучит то, что слышно сейчас: его берут нотки у тех, кто слушает.
    fn ink(&self) -> Rgba {
        let heard = self.score[..self.struck].iter().rev();
        let mut notes = heard.filter_map(|&(_, beat)| match beat {
            Beat::Word(i) | Beat::Voice(_, i) => Some(self.word.notes()[usize::from(i)]),
            Beat::Place(voice) => Some(SCALE[usize::from(voice)]),
            _ => None,
        });
        tone(notes.next().unwrap_or(self.word.notes()[0]))
    }

    /// Огонёк номер `i`: где он сейчас и как ярко горит. Походку даёт второй слог.
    pub(super) fn lantern(&self, i: usize, is_calm: bool) -> Option<(Vec2, f64)> {
        let age = self.time - RISE.0 - RISE.1 * i as f64;
        if !(0.0..LIFE).contains(&age) {
            return None;
        }
        let (t, n) = (age / LIFE, i as f64);
        // Взлетают они вразброс по всей воде у ладони.
        let from = ((i * 37) % 69) as f64 / 34.0 - 1.0;
        let up = -TALL * t;
        let wave = |pace: f64, by: f64| {
            if is_calm {
                0.0
            } else {
                sin(age * pace + n * by)
            }
        };
        let light = (age / 0.4).min((1.0 - t) * 3.5).clamp(0.0, 1.0);
        let (x, y, light) = match self.word.quirk() {
            // Всё лёгкое: плывут, как пёрышки, широко качаясь.
            Quirk::Light => (
                1.7 * SHORE * from + 26.0 * wave(1.5, 1.0),
                0.85 * up + 6.0 * wave(3.0, 1.0),
                light,
            ),
            // Лапки бегут: винтом вокруг лапы, всё шире.
            Quirk::Swift => {
                let wide = 20.0 + 74.0 * t;
                let angle = if is_calm {
                    n * 0.9
                } else {
                    4.6 * age + n * 0.9
                };
                (wide * sin(angle), up + 9.0 * cos(angle), light)
            }
            // Полно кристаллов: мечутся из стороны в сторону, как блики на гранях.
            Quirk::Rich => {
                let way = (0.55 * age + 0.31 * n) % 2.0;
                let zig = if way < 1.0 { way } else { 2.0 - way };
                (SHORE * from + 44.0 * (zig - 0.5), up, light)
            }
            // Солнце не садится: лучами во все стороны.
            Quirk::Sunny => {
                let angle = ((i % VOICES) as f64 / (VOICES - 1) as f64 - 0.5) * 2.5;
                (TALL * t * sin(angle), up * cos(angle), light)
            }
            // Мягко: облачками по семь, которые дышат.
            Quirk::Soft => {
                let puff = (i / VOICES) as f64;
                let angle = TAU * (i % VOICES) as f64 / VOICES as f64;
                let wide = (13.0 + 20.0 * t) * (1.0 + 0.15 * wave(2.4, 0.0));
                let aside = (puff - 1.5) * 46.0 * t;
                (
                    aside + wide * sin(angle),
                    up + 0.7 * wide * cos(angle),
                    light,
                )
            }
            // Всё небо в звёздах: разлетаются далеко и мерцают.
            Quirk::Starry => {
                let wide = 190.0 * ease_out(t);
                let blink = 0.55 + 0.45 * wave(5.0, 2.1);
                (SHORE * from + wide * from, up, light * blink)
            }
            // Прыгаешь выше: скачут вверх, с каждым разом дальше от берега.
            Quirk::Springy => {
                let hop = if is_calm {
                    0.0
                } else {
                    sin(3.4 * age + 0.5 * n).abs()
                };
                (SHORE * from + 96.0 * from * t, up - 30.0 * hop, light)
            }
        };
        Some((Vec2::new(x, y - 4.0).rounded(), light))
    }

    /// Головы за лапой или перед ней.
    pub fn draw_ring(
        &self,
        canvas: &mut Canvas,
        art: &Art,
        voices: &[u8],
        (time, is_calm, is_behind): (f64, bool, bool),
    ) {
        let wheel = self.wheel(is_calm);
        wheel.draw(canvas, art, voices, (time, is_behind), |step| {
            self.pulse(step)
        });
    }

    /// Огоньки и свет. `lamps` — фонарики и гирлянды, до которых он добегает, в точках мира.
    pub fn draw(&self, canvas: &mut Canvas, shine: &mut Canvas, is_calm: bool, lamps: &[Vec2]) {
        let share = if is_calm { 0.5 } else { 1.0 };
        let (tint, fades) = (self.tone(), self.fades());
        for &lamp in lamps {
            if let Some(age) = self.lit(lamp.distance_to(self.at)) {
                let level = share * ease_out(1.0 - age / FLASH);
                halo(shine, lamp, 34.0, tint.alpha(0.95 * level));
                halo(shine, lamp, 12.0, Rgba::WHITE.alpha(0.9 * level));
            }
        }
        canvas.move_to(self.at);
        shine.move_to(self.at);
        let glow = (0.3 + 0.35 * self.loud() * share) * fades;
        halo(shine, MIDDLE, 104.0, tint.alpha(glow));
        // Свет бежит от озера в обе стороны и бледнеет с дорогой.
        let way = WAVE * (self.time - CRY.0);
        let left = 1.0 - way / FADES;
        if way > 0.0 && left > 0.0 {
            for x in [-way, way] {
                let front = FRONT.moved(Vec2::new(x, 0.0));
                shine.glow(front, tint.alpha(0.75 * left * share));
            }
        }
        for i in 0..LANTERNS {
            let Some((at, light)) = self.lantern(i, is_calm) else {
                continue;
            };
            canvas.faded(light, |canvas| draw_lantern(canvas, at, tint));
            halo(shine, at, 20.0, tint.alpha(0.6 * light));
        }
        canvas.move_to(Vec2::default());
        shine.move_to(Vec2::default());
    }

    /// Нотки у тех, кто пришёл послушать: `heads` — середины их голов.
    pub fn draw_notes(
        &self,
        canvas: &mut Canvas,
        is_calm: bool,
        heads: impl Iterator<Item = Vec2>,
    ) {
        notes(
            canvas,
            self.ink(),
            (self.time, self.fades()),
            is_calm,
            heads,
        );
    }

    /// Насколько громко сейчас поют: лапа приподнимается вместе с голосами.
    pub fn loud(&self) -> f64 {
        let voices = (0..VOICES).map(|step| self.pulse(step));
        voices.fold(0.0, f64::max)
    }
}

/// Бумажный фонарик: светлая середина, бока в цвет слога, крышка и донышко.
fn draw_lantern(canvas: &mut Canvas, at: Vec2, tint: Rgba) {
    let mut part = |x: f32, y: f32, w: f32, h: f32, color: Rgba| {
        canvas.rect(Rect::new(at.x + x, at.y + y, w, h), color);
    };
    let (edge, side) = (tint.darkened(0.4), tint.lightened(0.15));
    part(-1.0, -5.0, 3.0, 1.0, edge);
    part(-2.0, -4.0, 5.0, 7.0, side);
    part(-3.0, -3.0, 7.0, 5.0, side);
    part(-1.0, -3.0, 3.0, 5.0, LIGHT);
    part(0.0, -2.0, 1.0, 3.0, Rgba::WHITE);
    part(-1.0, 3.0, 3.0, 1.0, edge);
}
