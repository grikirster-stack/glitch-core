//! Гость дремлет в летающем кресле, а за ним плывут цветы с лицами (scripts/world/star_echo_guest.gd). На вдохе
//! приподнимается мантия, на слоге светится застёжка и из-под усов вылетает нота цвета рощи.

use super::art::{bake, block, INK, LIGHT, PAD};
use crate::{
    canvas::{Canvas, Rect},
    catalog::Rgba,
    math::{round, sin, Vec2},
    pixels::Image,
};
use alloc::rc::Rc;

/// Половинки с общей осью, как у головы над озером.
const CHAIR: [&str; 23] = [
    "....ooooo.....",
    "...ohhhhgooooo",
    "..ohggggghhhhh",
    "..ogabbbbggggg",
    "..ogabbbbbbbbb",
    "..ogabbdbbbbbb",
    "..ogabdhdbbbbb",
    "..ogabbdbbbbbb",
    "..ogabbbbbbbbb",
    "..ogabbbbbbbbb",
    "..ogabbbbbbbbb",
    ".oooooobbbbbbb",
    "ohhhhhgobbbbbb",
    "ohgggggobbbbbb",
    "ogabbdgodddddd",
    "ogbhbdgoaaaaaa",
    "ogbbbdgobbbbbb",
    ".ogddgobbbbbbb",
    ".ogggoaaaaaaaa",
    ".oabbbbbbbbbbb",
    ".ohhhhhhhhhhhh",
    "..oggggggggggg",
    "...ooooooooooo",
];
const FACE: [&str; 16] = [
    ".oo.......",
    ".owo......",
    ".owwoo....",
    ".owppwoooo",
    ".owppvwwww",
    ".owwvwwwww",
    "olwvwoowww",
    "olwwoowwww",
    "ollwwwwwww",
    "olvwowwoww",
    "olvwwoowwp",
    "olvwppwwwo",
    "oljvwwwwow",
    "ojllvooooo",
    "olljo.....",
    ".ooo......",
];
const ROBE: [&str; 11] = [
    "..ooooooo",
    ".ovwwhhgw",
    "ovwwwvhgw",
    "owwoovhgw",
    "ovvovvhgw",
    ".ooowwhgw",
    "..oohwhgw",
    ".owwovvvl",
    ".opwovvvl",
    ".oppooooo",
    "..oo.....",
];
const POP: [&str; 17] = [
    ".........o",
    "........oh",
    ".......ohr",
    "......ohrr",
    ".....ohrrr",
    "....ohrooo",
    "....orowww",
    "...orowoww",
    "...orowoww",
    "....orowwp",
    "..ooooowww",
    ".ohhrrrooo",
    "ohrrrroorr",
    "oryyrroorr",
    ".oyyyoyyrr",
    "..ooooyyyy",
    ".....ooooo",
];
const ROSE: [&str; 14] = [
    "....ooooo",
    "..ooppfff",
    ".opfppppp",
    ".oppppppp",
    "opppdoooo",
    "opdddbbbd",
    "opdbwwwww",
    "opdbwowow",
    "opdbwwowp",
    ".opdbwwww",
    ".oypdbbbd",
    ".oyyppppp",
    "..ooyyyyy",
    "....ooooo",
];

fn ink(mark: u8) -> Rgba {
    match mark {
        b'a' => Rgba::opaque(0x9586da),
        b'b' => Rgba::opaque(0x554d8d),
        b'd' => Rgba::opaque(0x353361),
        b'h' => LIGHT,
        b'g' => Rgba::opaque(0xe59b51),
        b'w' => Rgba::opaque(0xfffdf3),
        b'v' => Rgba::opaque(0xdde8ff),
        b'l' => Rgba::opaque(0xa5bee9),
        b'j' => Rgba::opaque(0x7385ac),
        b'p' => PAD,
        b'r' => Rgba::opaque(0xf85656),
        b'y' => Rgba::opaque(0xbe405f),
        b'f' => Rgba::opaque(0xffe1f4),
        _ => INK,
    }
}

pub(super) struct Guest {
    chair: Rc<Image>,
    face: Rc<Image>,
    robe: Rc<Image>,
    pop: Rc<Image>,
    rose: Rc<Image>,
}

impl Default for Guest {
    fn default() -> Self {
        Self {
            chair: bake(&CHAIR, ink, true),
            face: bake(&FACE, ink, true),
            robe: bake(&ROBE, ink, true),
            pop: bake(&POP, ink, true),
            rose: bake(&ROSE, ink, true),
        }
    }
}

fn whole(x: f64) -> f64 {
    round(x).into()
}

/// Картинка вдвое крупнее.
fn stamp(canvas: &mut Canvas, image: &Rc<Image>, at: Vec2) {
    let (w, h) = (image.width as f32, image.height as f32);
    let to = Rect::new(at.x, at.y, w * 2.0, h * 2.0);
    canvas.region(image, to, Rect::new(0.0, 0.0, w, h), Rgba::WHITE);
}

impl Guest {
    /// `time` — сколько секунд он уже здесь, `tint` — цвет рощи, `pulse` — его слог звучит.
    pub fn draw(&self, canvas: &mut Canvas, at: Vec2, time: f64, pulse: f64, tint: Rgba) {
        let at = at.rounded();
        let glow = tint.lightened(0.45);
        // Кресло держится на трёх волнах света, бегущих вниз от золотого обода.
        canvas.disk(at.offset(0.0, 20.0), 14.0 + 4.0 * pulse, glow.alpha(0.18));
        for i in 0..3 {
            let step = (time * 3.2 + f64::from(i)) % 3.0;
            let half = whole(15.0 - 4.0 * step);
            let wave = [-half, 22.0 + whole(3.0 * step), half * 2.0, 2.0];
            let share = 1.0 - step / 3.0;
            block(canvas, at, wave.map(|part| part as f32), glow.alpha(share));
        }
        stamp(canvas, &self.chair, at.offset(-27.0, -24.0));
        let breath = sin(time * 1.85);
        let body = at.offset(0.0, -whole(breath));
        let nod = -26.0 - whole(1.6 * breath + 1.5 * pulse);
        let head = at.offset(whole(sin(time * 0.93)), nod);
        stamp(canvas, &self.robe, body.offset(-17.0, -2.0));
        stamp(canvas, &self.face, head.offset(-19.0, 0.0));
        let clasp = body.offset(0.0, 9.0);
        canvas.disk(clasp, 5.0 + 4.0 * pulse, glow.alpha(0.3 + pulse * 0.4));
        block(canvas, clasp, [-4.0, -2.0, 8.0, 4.0], INK);
        block(canvas, clasp, [-2.0, -4.0, 4.0, 8.0], INK);
        let lit = tint.lerp(Rgba::WHITE, pulse);
        block(canvas, clasp, [-2.0, -2.0, 4.0, 4.0], lit);
        if pulse <= 0.0 {
            return;
        }
        if pulse > 0.35 {
            block(canvas, head, [-3.0, 23.0, 6.0, 4.0], INK);
            block(canvas, head, [-1.0, 25.0, 2.0, 2.0], PAD);
        }
        let note = head.offset(25.0 - whole(6.0 * pulse), whole(18.0 * pulse));
        canvas.disk(note, 6.0, glow.alpha(pulse * 0.38));
        block(canvas, note, [-3.0, -2.0, 6.0, 5.0], INK);
        block(canvas, note, [1.0, -8.0, 2.0, 7.0], INK);
        block(canvas, note, [3.0, -8.0, 4.0, 3.0], INK);
        block(canvas, note, [-2.0, -1.0, 4.0, 3.0], glow);
    }

    /// Мак, а за ним и Роза. Она чуть отстаёт.
    pub fn draw_flowers(&self, canvas: &mut Canvas, at: Vec2, time: f64, has_rose: bool) {
        let at = at.rounded();
        let bob = |high: f64, late: f64| whole(high * sin(time * 2.1 - late));
        let pop = at.offset(-9.0, -8.0 + bob(2.0, 0.0));
        canvas.picture(&self.pop, pop, Rgba::WHITE);
        if has_rose {
            let rose = at.offset(-30.0, -7.0 + bob(3.0, 1.4));
            canvas.picture(&self.rose, rose, Rgba::WHITE);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn every_row_of_the_guest_is_as_long_as_the_first() {
        for rows in [&CHAIR[..], &FACE[..], &ROBE[..], &POP[..], &ROSE[..]] {
            assert!(rows.iter().all(|row| row.len() == rows[0].len()));
        }
        assert_eq!(Guest::default().chair.width, 27);
    }

    #[test]
    fn a_note_flies_out_only_while_he_sings() {
        let guest = Guest::default();
        let count = |pulse| {
            let mut canvas = Canvas::default();
            guest.draw(&mut canvas, Vec2::default(), 1.0, pulse, Rgba::WHITE);
            canvas.list.len()
        };
        assert!(count(0.0) < count(0.2) && count(0.2) < count(1.0));
    }
}
