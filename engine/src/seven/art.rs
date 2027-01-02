//! Огоньки у ядра: летят на позывной, встают в круг и уносят песню обратно к звёздам.
use super::{Beat, Concert, Friend, JOIN_BEAT, RISE, SING_BEAT};
use crate::{
    canvas::{Canvas, Rect},
    catalog::Rgba,
    echo::{
        art::{star, INK},
        song::SCALE,
        tone,
    },
    knock::{halo, ring},
    math::{ease_out, round, sin, Vec2},
    telescope,
};

const MIDDLE: Vec2 = Vec2 { x: 0., y: -64. };
const SKY: f64 = 230.;
const RELAY: Rgba = Rgba::rgb(0.4, 1., 0.8);
const WARM: Rgba = Rgba::rgb(1., 0.82, 0.5);
const SILVER: Rgba = Rgba::rgb(0.72, 0.78, 0.94);
/// Нотка у головы слушателя всплывает столько секунд и на столько точек, и всплывает сбоку от него.
const NOTE: f64 = 2.4;
const FLOATS: f64 = 11.;
const BESIDE: f64 = 11.;
/// Нотка: головка, ножка и хвостик.
const SPRITE: [Rect; 4] = [
    Rect::new(-2., -3., 4., 3.),
    Rect::new(1., -9., 1., 6.),
    Rect::new(2., -9., 3., 2.),
    Rect::new(4., -7., 1., 2.),
];

impl Concert {
    pub(crate) fn seat(&self, k: u8, calm: bool) -> Vec2 {
        let sway = if calm {
            0.
        } else {
            1.4 * sin(self.time * 1.5 + f64::from(k) * 1.9)
        };
        (MIDDLE + telescope::seat(usize::from(k)) * 34.)
            .offset(0., sway)
            .rounded()
    }

    /// Сколько прошло после последнего такого события.
    fn age(&self, is: impl Fn(Beat) -> bool) -> Option<f64> {
        self.score[..self.struck]
            .iter()
            .rev()
            .find(|(_, what)| is(*what))
            .map(|(at, _)| self.time - at)
    }

    fn light_at(&self, k: u8, calm: bool, hush: f64) -> Option<(Vec2, f64)> {
        let seat = self.seat(k, calm);
        let lands = self.seats[usize::from(k)];
        if self.voices >> k & 1 == 0 || self.time < lands - 0.45 {
            return None;
        }
        if self.time < lands {
            let way = ease_out((self.time - lands + 0.45) / 0.45);
            return Some((MIDDLE.offset(0., -SKY).lerp(seat, way).rounded(), way));
        }
        let up = (self.time - self.leave - 0.1 * f64::from(k)) / RISE;
        if up > 0. {
            let way = up.min(1.);
            return Some((seat.offset(0., -SKY * way * way * way).rounded(), 1. - way));
        }
        Some((seat, 1. - 0.65 * hush))
    }

    /// Каким цветом звучит то, что слышно сейчас. `None` — пока стучат позывной и в тишине перед песней.
    fn sounds(&self) -> Option<Rgba> {
        let &(_, beat) = self.score[..self.struck].last()?;
        Some(match beat {
            Beat::Call(_) | Beat::Hush => return None,
            Beat::Twin(_) if self.twin != 0 => tone(self.twin),
            Beat::Seat(k) | Beat::Twin(k) => tone(SCALE[usize::from(k)]),
            Beat::Sing(k) | Beat::Join(k) => tone(self.tune[usize::from(k)]),
            _ => WARM,
        })
    }

    /// Нотки у тех, кто слушает: `heads` — середины их голов.
    pub fn draw_notes(&self, canvas: &mut Canvas, calm: bool, heads: impl Iterator<Item = Vec2>) {
        if let Some(ink) = self.sounds() {
            notes(canvas, ink, (self.time, self.fades()), calm, heads);
        }
    }

    /// Цвета и паузы одинаковы для мыши, пальца и геймпада. Тихий режим убирает качание, вспышки и кольца.
    pub fn draw(
        &self,
        canvas: &mut Canvas,
        shine: &mut Canvas,
        calm: bool,
        cats: impl Iterator<Item = Vec2>,
    ) {
        let dim = if calm { 0.5 } else { 1. };
        let joined = self.age(|beat| matches!(beat, Beat::Join(_)));
        let pulse =
            |age: Option<f64>, beat: f64| age.map_or(0., |age| (1.0_f64 - age / beat).max(0.));
        let join = pulse(joined, JOIN_BEAT * 1.6);
        let sing = pulse(self.age(|beat| matches!(beat, Beat::Sing(_))), SING_BEAT);
        let hush = self
            .age(|beat| beat == Beat::Hush)
            .filter(|_| joined.is_none())
            .map_or(0., |age| (age / 0.8).min(1.));
        canvas.move_to(self.at);
        shine.move_to(self.at);
        for &(when, beat) in &self.score[..self.struck] {
            let age = self.time - when;
            match beat {
                Beat::Call(long) if age < 0.9 => {
                    let k = age / 0.9;
                    let h = if long { 64. } else { 26. };
                    let way = 0.35 + 0.65 * k;
                    let y = f64::from(round(-SKY * 1.3 * way * way * way));
                    let light = (1. - k) * dim;
                    shine.rect(
                        Rect::new(-2., (y - h) as f32, 4., h as f32),
                        Rgba::WHITE.alpha(0.75 * light),
                    );
                    halo(
                        shine,
                        Vec2::new(0., y - h * 0.5),
                        22.,
                        RELAY.alpha(0.8 * light),
                    );
                    halo(shine, Vec2::default(), 40., RELAY.alpha(0.7 * light));
                }
                Beat::Echo(_) if !calm && age < 0.9 => ring(
                    shine,
                    Vec2::default(),
                    12. + 84. * ease_out(age / 0.9),
                    WARM.alpha(0.6 * (1. - age / 0.9)),
                ),
                // С именем у двойника свой огонёк: он горит рядом с тем, за кем раньше повторял, и улетает вместе со всеми.
                Beat::Twin(k) if self.twin != 0 => telescope::star(
                    canvas,
                    self.seat(k, calm).offset(11., 9.),
                    tone(self.twin),
                    3.6,
                    (age / 0.3).min(1.) * (1. - 0.65 * hush) * self.fades(),
                ),
                Beat::Twin(k) if age < 1.6 => telescope::star(
                    canvas,
                    self.seat(k, calm).offset(8., 6.),
                    SILVER,
                    3.,
                    0.6 * (1. - age / 1.6),
                ),
                _ => {}
            }
        }
        for k in 0..7 {
            if let Some((at, light)) = self.light_at(k, calm, hush) {
                if light <= 0. {
                    continue;
                }
                let tone = tone(SCALE[usize::from(k)]);
                let loud = if self.speaker == Some(k) && self.time < self.until {
                    2.
                } else {
                    0.
                };
                telescope::star(canvas, at, tone, 5. + loud + 1.5 * join, light);
                halo(shine, at, 15. + 9. * join * dim, tone.alpha(0.75 * light));
            } else if self.voices >> k & 1 == 0
                && self.time >= self.seats[usize::from(k)]
                && self.time < self.leave
            {
                telescope::star(canvas, self.seat(k, calm), SILVER, 2., 0.42);
            }
        }
        if let Some(life) = self.age(|beat| beat == Beat::Sing(0)) {
            let fade = |duration: f64| 1. - ((self.time - self.leave) / duration).clamp(0., 1.);
            eyes(canvas, life, sing > 0.35, fade(0.6));
            let warm = tone(self.tune[0]).lerp(WARM, 0.35);
            halo(
                shine,
                MIDDLE,
                30. + 16. * sing * dim,
                warm.alpha((0.4 + 0.45 * sing * dim) * fade(RISE)),
            );
            if let Some(age) = self.age(|beat| beat == Beat::Eighth) {
                let way = ease_out((age / 0.9).min(1.));
                let beat = if calm { 0. } else { 0.06 * sin(self.time * 4.) };
                for head in cats {
                    star(
                        canvas,
                        MIDDLE.lerp(head - self.at, way),
                        (0.55 + beat) * fade(RISE),
                    );
                }
            }
        }
        canvas.move_to(Vec2::default());
        shine.move_to(Vec2::default());
    }

    /// Лица в огоньках: кто долетел, того и видно. Слой свой, поверх [`draw`](Self::draw): в игре на Godot лиц не было. `home` —
    /// сид дома.
    pub fn draw_faces(&self, canvas: &mut Canvas, home: i64, calm: bool) {
        /// За столько секунд лицо проявляется, и столько звучит нота.
        const SHOWS: f64 = 0.3;
        const NOTE: f64 = 0.45;
        for k in 0..7 {
            let seat = usize::from(k);
            let born = (self.time - self.seats[seat]) / SHOWS;
            let Some((at, light)) = self.light_at(k, calm, 0.) else {
                continue;
            };
            let light = light * born.clamp(0., 1.);
            if light <= 0. {
                continue;
            }
            let sings = self.age(|beat| match beat {
                Beat::Seat(voice) => voice == k,
                Beat::Sing(i) => self.tune[usize::from(i)] == SCALE[seat],
                Beat::Join(_) => true,
                _ => false,
            });
            let sings = sings.is_some_and(|age| age < NOTE);
            let hop = if sings && !calm { 2. } else { 0. };
            canvas.move_to(self.at + at.offset(0., -hop));
            Friend::at_seat(home, seat).draw_face(canvas, sings, light);
        }
        canvas.move_to(Vec2::default());
    }
}

/// Нотки цвета `ink` над головами слушателей. Всплывают они вразнобой, а в тихом режиме висят. `fades` — насколько их ещё
/// видно.
pub(crate) fn notes(
    canvas: &mut Canvas,
    ink: Rgba,
    (time, fades): (f64, f64),
    calm: bool,
    heads: impl Iterator<Item = Vec2>,
) {
    for (i, head) in heads.enumerate() {
        let turn = (time / NOTE + 0.37 * i as f64) % 1.;
        let (up, sway, light) = if calm {
            (0.5 * FLOATS, 0., 0.8)
        } else {
            let light = (1.6 * (1. - turn)).min(5. * turn).min(1.);
            (FLOATS * turn, 1.6 * sin(turn * 9.), light)
        };
        let side = if i % 2 == 0 { BESIDE } else { -BESIDE };
        canvas.move_to(head.offset(side + sway, -up).rounded());
        let light = light * fades;
        // Обводка: нотку видно и на небе, и на светлом островке рощи.
        for part in SPRITE {
            canvas.rect(part.grow(1.), INK.alpha(0.6 * light));
        }
        for part in SPRITE {
            canvas.rect(part, ink.alpha(light));
        }
    }
    canvas.move_to(Vec2::default());
}

fn eyes(canvas: &mut Canvas, life: f64, sings: bool, fade: f64) {
    if fade <= 0. {
        return;
    }
    let shut = life < 0.12 || fade < 0.5 || life % 2.9 > 2.78;
    let gold = Rgba::opaque(0xffe9a8).alpha(fade);
    for x in [-7.0_f32, 7.0] {
        let mut pen = |x0: f32, y0: f32, w: f32, h: f32, color: Rgba| {
            canvas.rect(Rect::new(x + x0, -70. + y0, w, h), color)
        };
        let edge = INK.alpha(0.55 * fade);
        pen(-3., -2., 7., 5., edge);
        pen(-2., -3., 5., 1., edge);
        pen(-2., 3., 5., 1., edge);
        if sings {
            pen(-2., 0., 1., 1., gold);
            pen(-1., -1., 3., 1., gold);
            pen(2., 0., 1., 1., gold);
        } else if shut {
            pen(-2., 0., 5., 1., gold);
        } else {
            pen(-2., -1., 5., 3., gold);
            pen(-1., -2., 3., 5., gold);
            pen(0., -1., 1., 3., INK.alpha(fade));
            pen(-1., -2., 1., 1., Rgba::WHITE.alpha(fade));
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use alloc::vec;

    /// Сколько команд в рисунке лиц в эту секунду.
    fn drawn(show: &mut Concert, time: f64) -> usize {
        show.time = time;
        while show.next_beat().is_some() {}
        let mut canvas = Canvas::default();
        show.draw_faces(&mut canvas, 7, true);
        canvas.list.len()
    }

    /// Лицо появляется, когда огонёк долетел. Чьё письмо не сложено, того на перекличке и не видно, а с последним огоньком
    /// улетают все.
    #[test]
    fn a_light_shows_its_face_once_it_lands() {
        let mut canvas = Canvas::default();
        Friend::at_seat(7, 0).draw_face(&mut canvas, false, 1.);
        let face = canvas.list.len();
        let voices = 0b101_0011;
        let mut show = Concert::new(Vec2::default(), voices, vec![1, 2, 1], None, false);
        assert_eq!(drawn(&mut show, 0.5), 0);
        let lands = show.seats;
        let mut seen = 0;
        for (k, at) in lands.into_iter().enumerate() {
            seen += usize::from(voices >> k & 1 == 1);
            // Полсекунды спустя нота уже отзвучала, и рот у него закрыт.
            assert_eq!(drawn(&mut show, at + 0.49), seen * face, "место {k}");
        }
        let leave = show.leave;
        assert_eq!(drawn(&mut show, leave + RISE + 1.), 0);
    }
}
