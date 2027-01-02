//! Догадки жителей картинками (docs/adr/0039-answer-me.md, семьдесят первый проход): кто стучит, каждый объясняет по-своему и немножко
//! ошибается. Картинка стоит в облачке над словами, и в ней ровно то же, что в них: сама тайна остаётся письмам.

use super::{blinks, c, Shot, AMBER, EARTH, GLASS, HEART, INK, NIGHT, OUTLINE, WHITE, WOOD};
use crate::{
    cat::Look,
    catalog::Rgba,
    math::{round, sin, Vec2},
    seven::{head, Friend, LANDS},
};
use core::f64::consts::{PI, TAU};

/// Размер картинки: за него она не выходит.
pub const GUESS: (i32, i32) = (72, 32);
const WIDE: f64 = 72.0;
const TALL: f64 = 32.0;
const PALE: Rgba = c(0xD8C7A2);
const STEEL: Rgba = c(0x8C98A8);
const STEEL_DARK: Rgba = c(0x66717F);
const RED: Rgba = c(0xE0504A);
const LEAF: Rgba = c(0x5E9A4E);

/// Когда раздаются два коротких и длинный, и через сколько секунд всё сначала.
pub(super) const BEATS: [f64; 3] = [0.2, 0.6, 1.0];
pub(super) const ROUND: f64 = 2.8;

impl Shot<'_, '_> {
    /// Версия этого жителя, по его номеру в деревне. `look` — его шёрстка, `home` — сид дома.
    pub(super) fn draw_guess(&mut self, npc: usize, look: Look, home: i64) {
        match npc {
            0 => self.seven_heard_it(home),
            1 => self.pipes(),
            2 => self.deeper(look),
            3 => self.listening_flowers(),
            4 => self.empty_place(),
            _ => self.needs_a_friend(look),
        }
    }

    /// Сколько прошло с последнего удара. Удары — в том же ритме, что и снизу.
    fn since_beat(&self) -> Option<f64> {
        let turn = self.time % ROUND;
        BEATS
            .into_iter()
            .rev()
            .find(|&at| turn >= at)
            .map(|at| turn - at)
    }

    /// «Я здесь, отзовись!» — этот сигнал слышала и Первая семёрка.
    fn seven_heard_it(&mut self, home: i64) {
        let turn = self.time % ROUND;
        for (at, (left, wide)) in BEATS
            .into_iter()
            .zip([(15.0, 6.0), (25.0, 6.0), (35.0, 22.0)])
        {
            self.pen.rect((left - 1.0, 1.0, wide + 2.0, 7.0), OUTLINE);
            let ink = if turn >= at { AMBER } else { PALE };
            self.pen.rect((left, 2.0, wide, 5.0), ink);
        }
        for seat in 0..LANDS.len() {
            let hop = sin(self.time * 4.0 - seat as f64 * 0.8).max(0.0) * 2.0;
            let at = Vec2::new(6.0 + 10.0 * seat as f64, 24.0 - f64::from(round(hop)));
            self.pen.0.aside(at, |canvas| {
                Friend::at_seat(home, seat).draw_face(canvas, false, 1.0)
            });
        }
    }

    /// Трубы в кузне остывают. Хотя… трубы ведь не мурчат.
    fn pipes(&mut self) {
        let shakes = self.since_beat().is_some_and(|age| age < 0.12);
        let down = if shakes { 1.0 } else { 0.0 };
        for (x, y, wide, tall) in [(4.0, 19.0, 44.0, 8.0), (40.0, 9.0, 8.0, 18.0)] {
            self.pen
                .rect((x - 1.0, y - 1.0 + down, wide + 2.0, tall + 2.0), OUTLINE);
        }
        self.pen.rect((4.0, 19.0 + down, 44.0, 8.0), STEEL);
        self.pen.rect((40.0, 9.0 + down, 8.0, 18.0), STEEL);
        self.pen.rect((4.0, 24.0 + down, 44.0, 3.0), STEEL_DARK);
        self.pen.rect((45.0, 9.0 + down, 3.0, 15.0), STEEL_DARK);
        for x in [12.0, 28.0] {
            self.pen.rect((x, 17.0 + down, 4.0, 12.0), OUTLINE);
            self.pen.rect((x + 1.0, 18.0 + down, 2.0, 10.0), STEEL);
        }
        self.pen.rect((38.0, 7.0 + down, 12.0, 4.0), OUTLINE);
        self.pen.rect((39.0, 8.0 + down, 10.0, 2.0), STEEL);
        for i in 0..3 {
            let share = (self.time * 0.5 + f64::from(i) / 3.0) % 1.0;
            let x = 43.0 + f64::from(round(2.0 * sin(share * 6.0)));
            let ink = STEEL_DARK.alpha(0.6 * (1.0 - share));
            self.pen.rect((x, 5.0 - 5.0 * share, 3.0, 2.0), ink);
        }
        // Звяк.
        if shakes {
            for (x, y) in [(19.0, 14.0), (22.0, 12.0), (25.0, 14.0)] {
                self.pen.rect((x, y, 1.0, 3.0), AMBER);
            }
        }
        self.guess_mark((61.0, 15.0));
    }

    /// Знак вопроса: сам рассказчик в своей догадке не уверен.
    fn guess_mark(&mut self, (x, y): (f64, f64)) {
        let y = y + f64::from(round(sin(self.time * 3.0)));
        for (left, down, wide, tall) in [
            (-4.0, -7.0, 7.0, 2.0),
            (2.0, -6.0, 2.0, 5.0),
            (-4.0, -6.0, 2.0, 2.0),
            (-1.0, -1.0, 3.0, 2.0),
            (-1.0, 4.0, 2.0, 2.0),
        ] {
            self.pen.rect((x + left, y + down, wide, tall), INK);
        }
    }

    /// Шахта кончилась, а стучит ещё глубже. Ровно, как сердце.
    fn deeper(&mut self, look: Look) {
        self.pen.rect((0.0, 0.0, WIDE, TALL), EARTH);
        self.pen.rect((0.0, 0.0, WIDE, 5.0), NIGHT[2]);
        self.pen.rect((0.0, 4.0, WIDE, 2.0), c(0x4C6B4A));
        for (x, y) in [(28.0, 11.0), (60.0, 9.0), (4.0, 24.0), (64.0, 25.0)] {
            self.pen.rect((x, y, 6.0, 2.0), c(0x453A46));
        }
        self.pen.rect((9.0, 2.0, 14.0, 21.0), c(0x120E16));
        self.pen.rect((8.0, 2.0, 1.0, 21.0), WOOD);
        self.pen.rect((23.0, 2.0, 1.0, 21.0), WOOD);
        let at = Vec2::new(16.0, 18.0);
        let inks = [look.fur(), OUTLINE, AMBER];
        self.pen
            .0
            .aside(at, |canvas| head(canvas, inks, false, 1.0));
        for i in 0..4 {
            let x = 27.0 + 4.0 * f64::from(i);
            self.pen.rect((x, 21.0, 2.0, 1.0), AMBER.alpha(0.7));
        }
        // Бьётся — раздаётся на точку во все стороны.
        let age = self.since_beat().unwrap_or(ROUND);
        let grown = i32::from(age < 0.25);
        self.pen.rect(
            (45.0, 14.0, 14.0, 14.0),
            c(0xFF9A6A).alpha(0.16 + 0.2 * f64::from(grown)),
        );
        self.heart((52.0, 17.0), grown, RED);
    }

    /// Цветы наклонились к земле и слушают.
    fn listening_flowers(&mut self) {
        const GROUND: f64 = 23.0;
        self.pen.rect((0.0, GROUND, WIDE, TALL - GROUND), EARTH);
        self.pen.rect((0.0, GROUND, WIDE, 2.0), LEAF);
        let age = self.since_beat().unwrap_or(ROUND);
        for ring in 0..2 {
            let radius = 3.0 + 3.0 * f64::from(ring);
            if age > 0.08 * f64::from(ring) && age < 0.5 {
                self.pen
                    .arc((36.0, TALL), radius, (PI, TAU), 10, 1.5, AMBER);
            }
        }
        let hues = [0xF06A7A, 0xF2C84A, 0x8C7AE0, 0xF09A4A, 0x5FB8D8];
        for (i, hue) in hues.into_iter().enumerate() {
            let x = 8.0 + 14.0 * i as f64;
            let way = if x < 36.0 { 1.0 } else { -1.0 };
            let bow = f64::from(round(1.0 + sin(self.time * 1.6 + i as f64 * 0.7)));
            let tip = (x + way * 6.0, GROUND - 9.0 + bow);
            self.pen.path(
                &[
                    (x, GROUND),
                    (x, GROUND - 9.0),
                    (x + way * 3.0, GROUND - 13.0),
                    tip,
                ],
                1.5,
                LEAF,
            );
            self.pen.rect((x - 2.0, GROUND - 4.0, 4.0, 1.0), LEAF);
            for (left, down) in [(-3.0, 0.0), (1.0, 0.0), (-1.0, -2.0), (-1.0, 2.0)] {
                self.pen
                    .rect((tip.0 + left, tip.1 + down, 2.0, 2.0), c(hue));
            }
            self.pen.rect((tip.0 - 1.0, tip.1, 2.0, 2.0), AMBER);
        }
    }

    /// Звёзды вокруг пустого места ждут: там кого-то не хватает.
    fn empty_place(&mut self) {
        self.pen.rect((0.0, 0.0, WIDE, TALL), NIGHT[0]);
        self.pen.rect((0.0, 16.0, WIDE, 16.0), NIGHT[1]);
        let (x, y) = (36.0, 16.0);
        for i in 0..8 {
            let turn = TAU * (f64::from(i) + 0.5) / 8.0;
            let at = (
                f64::from(round(x + 27.0 * sin(turn))),
                f64::from(round(y + 11.0 * sin(turn + PI / 2.0))),
            );
            let light = 0.6 + 0.4 * sin(self.time * 2.6 - f64::from(i) * PI / 4.0);
            self.pen
                .rect((at.0 - 2.0, at.1, 5.0, 1.0), WHITE.alpha(light));
            self.pen
                .rect((at.0, at.1 - 2.0, 1.0, 5.0), WHITE.alpha(light));
        }
        let light = 0.55 + 0.3 * sin(self.time * 1.8);
        for i in 0..12 {
            let turn = TAU * f64::from(i) / 12.0;
            let (x, y) = (x + 7.0 * sin(turn), y + 7.0 * sin(turn + PI / 2.0));
            let spot = (
                f64::from(round(x)) - 1.0,
                f64::from(round(y)) - 1.0,
                2.0,
                2.0,
            );
            self.pen.rect(spot, AMBER.alpha(light));
        }
        if blinks(self.time) {
            self.pen.rect((x - 1.0, y - 1.0, 2.0, 2.0), WHITE);
        }
    }

    /// Летел один и стучал: вдруг кто-нибудь отзовётся. Ему просто нужен друг.
    fn needs_a_friend(&mut self, look: Look) {
        let bob = f64::from(round(1.5 * sin(self.time * 2.0)));
        let (x, y) = (14.0, 16.0 + bob);
        self.ball((x, y), 12.0, OUTLINE);
        self.ball((x, y), 11.0, GLASS);
        self.pen.rect((x - 7.0, y - 7.0, 3.0, 3.0), WHITE);
        let inks = [look.fur(), OUTLINE, AMBER];
        self.pen.0.aside(Vec2::new(x, y + 1.0), |canvas| {
            head(canvas, inks, false, 1.0)
        });
        // Сигнал летит к тому, кто отзовётся.
        let turn = self.time % ROUND;
        for (at, (left, wide)) in BEATS
            .into_iter()
            .zip([(30.0, 3.0), (35.0, 3.0), (40.0, 9.0)])
        {
            let ink = if turn >= at { AMBER } else { PALE };
            self.pen.rect((left, 15.0, wide, 3.0), ink);
        }
        let grown = i32::from(turn > 1.5 && turn < 1.9);
        self.heart((61.0, 12.0), 1 + grown, OUTLINE);
        self.heart((61.0, 12.0), grown, HEART);
    }
}

#[cfg(test)]
mod tests {
    use super::super::draw_guess;
    use super::*;
    use crate::{canvas::Canvas, pixels::Image};
    use alloc::{collections::BTreeSet, vec::Vec};

    /// Вокруг картинки столько пустых точек: если она вылезет, краска окажется там.
    const AROUND: i32 = 12;

    fn image(npc: usize, time: f64) -> Image {
        let mut canvas = Canvas::default();
        draw_guess(&mut canvas, npc, Look(4214), 7, time);
        let mut image = Image::new(GUESS.0 + 2 * AROUND, GUESS.1 + 2 * AROUND);
        image.play(&canvas.list, AROUND);
        image
    }

    /// Шесть жителей — шесть разных картинок. Они живые и не выходят за своё место: вокруг них слова.
    #[test]
    fn every_guess_keeps_to_its_place() {
        let mut seen = BTreeSet::new();
        for npc in 0..6 {
            let frames: Vec<Image> = (0..60)
                .map(|step| image(npc, f64::from(step) * 0.1))
                .collect();
            for (step, picture) in frames.iter().enumerate() {
                let pixels = picture.pixels.iter().enumerate();
                let painted = pixels.filter(|(_, [.., light])| *light > 0);
                let out: Vec<(i32, i32)> = painted
                    .map(|(i, _)| (i as i32 % picture.width, i as i32 / picture.width))
                    .map(|(x, y)| (x - AROUND, y - AROUND))
                    .filter(|&(x, y)| !(0..GUESS.0).contains(&x) || !(0..GUESS.1).contains(&y))
                    .collect();
                assert!(
                    out.is_empty(),
                    "{npc}, {step}: {:?}",
                    &out[..out.len().min(4)]
                );
            }
            let pairs = frames.windows(2);
            let moves = pairs.filter(|pair| pair[0].pixels != pair[1].pixels);
            assert!(moves.count() > 4, "{npc}: стоит");
            let first = frames[0].pixels.clone();
            assert!(seen.insert(first), "{npc}: такая уже была");
        }
    }
}
