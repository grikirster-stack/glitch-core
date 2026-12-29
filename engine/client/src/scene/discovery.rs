//! Первая встреча с цветом луча. Плашка из _draw_discovery в HUD.
use super::{
    hud::{LINE, PLATE},
    paint::bytes,
    words, Scene,
};
use crate::{
    render::{blend, Canvas},
    screen::Frame,
    text,
};
use mur_glitch_core::{art::pal::BEAM, hero::SIZE, machines::marks};

const EFFECT: [&str; 8] = [
    "",
    "Маяк под красным жжёт теней",
    "Маяк под зелёным чинит постройки",
    "Маяк под жёлтым светит ярко — эхо уходит",
    "Маяк под синим морозит теней",
    "Маяк под пурпурным манит рой к себе",
    "Маяк под голубым ставит купол-щит",
    "Белый показывает руду сквозь стены",
];
const FULL: i32 = 62;

// Под верхней полосой, над головой героя и правее карточки «Сейчас», её край — `clear`. Тесно —
// прячем счётчик.
fn area(frame: Frame, hero: i32, wide: i32, clear: i32) -> Option<[i32; 4]> {
    let [left, top, right, bottom] = frame.insets;
    let across = frame.size.0 - left - right;
    let low = frame.size.1 - bottom;
    let high = top + 62;
    let room = low.min(hero - SIZE.y as i32 / 2 - 12);
    let tall = if room - high >= FULL { FULL } else { 46 };
    let x = left + (across - wide) / 2;
    let x = x.max(clear.min(left + across - wide));
    let y = (top + (low - top) / 5).min(room - tall).max(high);
    (wide <= across && y + tall <= low).then_some([x, y, wide, tall])
}

// ColorMarks: красный даёт черту, зелёный — столбец, синий — углы.
fn swatch(panel: &mut Canvas, mask: u8, ink: u32, marks: bool) {
    let (x, y) = (10, (panel.size.1 - 32) / 2);
    panel.rect(x, y, 32, 32, ink);
    panel.frame(x, y, 32, blend(ink, LINE, 205));
    if marks {
        let bg = marks::background(BEAM[usize::from(mask)]);
        panel.rect(x + 4, y + 4, 24, 24, u32::from_be_bytes(bytes(bg)) >> 8);
        for (dy, row) in (0..).zip(marks::glyph(mask)) {
            for (dx, lit) in (0..).zip(row) {
                if lit {
                    panel.rect(x + 7 + dx * 6, y + 7 + dy * 6, 6, 6, ink);
                }
            }
        }
    }
}

impl Scene {
    pub(super) fn draw_discovery(&self, canvas: &mut Canvas) {
        let alpha = (self.discovery.opacity() * 256.).round() as i32;
        let mask = self.discovery.color;
        if alpha == 0 || !(1..=7).contains(&mask) {
            return;
        }
        let [head, color, line] = [
            "НОВЫЙ ЦВЕТ: ",
            words::color(mask),
            EFFECT[usize::from(mask)],
        ]
        .map(|words| self.lang.text(words));
        let title = format!("{head}{color}");
        let wide = 62 + text::width(&title, 2).max(text::width(line, 1));
        let (_, hero) = self.onto((0, self.world.hero.position.y.round() as i32));
        let clear = self.card_area().map_or(0, |[x, _, wide, _]| x + wide + 4);
        let Some([x, y, w, h]) = area(self.shape, hero, wide, clear) else {
            return;
        };
        let mut panel = canvas.part((x, y), (w, h));
        // Только на время появления и затухания запоминаем фон под всей плашкой.
        let mut under = Vec::new();
        if alpha < 256 {
            under.reserve_exact((w * h) as usize);
            for v in 0..h {
                under.extend_from_slice(panel.row(v));
            }
        }
        for v in 0..h {
            for dot in panel.row(v) {
                *dot = 0xff000000 | blend(*dot, PLATE, 236);
            }
        }
        let ink = u32::from_be_bytes(bytes(BEAM[usize::from(mask)])) >> 8;
        for d in 0..2 {
            panel.border(d, d, w - 2 * d, h - 2 * d, blend(PLATE, ink, 230));
        }
        swatch(&mut panel, mask, ink, self.color_marks);
        panel.label(52, 8, 2, &title, blend(ink, 0xffffff, 90));
        panel.outlined(52, 30, line, LINE);
        if h == FULL {
            let count = format!("Цветов найдено: {} из 7", self.discovery.count());
            panel.fading_label(52, 45, &self.lang.shown(&count), LINE, 191);
        }
        for (v, row) in under.chunks_exact(w as usize).enumerate() {
            for (dot, &old) in panel.row(v as i32).iter_mut().zip(row) {
                *dot = 0xff000000 | blend(old, *dot, alpha);
            }
        }
    }
}

#[test]
fn banner_clears_the_hero_and_respects_the_notch() {
    use crate::screen::STAGE;
    let phone = Frame {
        size: (800, 360),
        insets: [32, 8, 0, 0],
        ..STAGE
    };
    for (frame, middle) in [(STAGE, 320), (phone, 416)] {
        let [x, y, w, h] = area(frame, 180, 314, 0).unwrap();
        assert_eq!((x + w / 2, h), (middle, FULL));
        assert!(y + h <= 157);
        let [beside, ..] = area(frame, 180, 314, x + 20).unwrap();
        assert_eq!(beside, x + 20, "карточка сдвигает плашку вправо");
        let [_, y, _, h] = area(frame, 145, 314, 0).unwrap();
        assert!(h < FULL && y >= frame.insets[1] + 62 && y + h <= 122);
    }
}
