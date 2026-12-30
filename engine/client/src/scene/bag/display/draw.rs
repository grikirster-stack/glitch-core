use super::{Area, Button, Display, Scene};
use crate::{
    render::Canvas,
    scene::{
        bag::draw::{DIM, HELD, TEXT},
        paint::bytes,
    },
    text, title,
};
use mur_glitch_core::art::pal::BEAM;

const GLASS: u32 = 0x080910;
const SLEEP: u32 = 0x232836;

fn ink(color: u8) -> u32 {
    u32::from_be_bytes(bytes(BEAM[usize::from(color)])) >> 8
}

fn center(c: &mut Canvas, area: Area, words: &str, big: i32, color: u32) {
    let (x, y) = area.middle();
    let words = c.lang.shown(words);
    let (size, words) = text::squeeze(&words, big, area.2 - 4);
    c.label(
        x - text::width(&words, size) / 2,
        y - 7 * size / 2,
        size,
        &words,
        color,
    );
}

/// Матрица экрана 8×8 во всю эту клетку. Цвет — как у луча.
pub(in crate::scene::bag) fn matrix(
    c: &mut Canvas,
    Area(x, y, w, _): Area,
    dots: &[u8; 8],
    color: u8,
) {
    let step = w / 8;
    for (row, &line) in dots.iter().enumerate() {
        for column in 0..8 {
            let paint = if line & (128 >> column) != 0 {
                ink(color)
            } else {
                SLEEP
            };
            c.rect(
                x + column * step,
                y + row as i32 * step,
                step - 1,
                step - 1,
                paint,
            );
        }
    }
}

impl Scene {
    pub(in crate::scene::bag) fn draw_display(&self, c: &mut Canvas) {
        let Some(layout) = self.display_layout() else {
            return;
        };
        let panel = self.display.as_ref().unwrap();
        let Area(x, y, w, h) = layout.frame;
        title::panel(c, (x, y, w, h), title::BORDER, title::BACKGROUND);
        let count = format!("{} / {}", layout.place + 1, layout.group.len());
        let right = x + w - 67 - text::width(&count, 2);
        let room = right - x - 20;
        c.say(
            (x + 12, y + 13),
            2,
            room,
            "Экран — пиши и рисуй",
            title::MINT,
        );
        c.label(right, y + 13, 2, &count, HELD);
        let Area(u, v, wide, tall) = layout.view;
        c.rect(u, v, wide, tall, GLASS);
        for (i, s) in layout.group.iter().enumerate() {
            if let Some(area) = layout.visible(i) {
                matrix(c, area, &s.dots, s.color);
            }
        }
        let hot = |area: Area| self.is_hot() && area.holds(self.pointer);
        for i in 0..layout.group.len() {
            let Some(r @ Area(a, b, width, height)) = layout.visible(i) else {
                continue;
            };
            if i == layout.place {
                c.border(a, b, width, height, HELD);
            }
            if hot(r) {
                c.border(a + 1, b + 1, width - 2, height - 2, TEXT);
            }
        }
        let Area(a, b, side, _) = layout.pad;
        c.rect(a, b, side, side, GLASS);
        if layout.drawing {
            let now = layout.group[layout.place];
            for i in 0..64 {
                let r @ Area(u, v, d, _) = layout.key(i);
                let paint = if now.has_dot(i) {
                    ink(now.color)
                } else {
                    SLEEP
                };
                c.rect(u + 1, v + 1, d - 2, d - 2, paint);
                if hot(r) {
                    c.border(u, v, d, d, HELD);
                }
            }
        } else {
            for i in 1..=7 {
                for key in [i, i * 8] {
                    let (u, v) = layout.key(key).middle();
                    c.rect(u - 7, v - 7, 14, 14, ink(i as u8));
                    c.border(u - 8, v - 8, 16, 16, SLEEP);
                }
            }
        }
        for (button, area) in layout.buttons() {
            use Button::*;
            let Area(u, v, width, height) = area;
            let chosen = match button {
                Draw(on) => layout.drawing == on,
                Color(i) => panel.pen == i,
                _ => false,
            };
            let rect = (u + 1, v + 1, width - 2, height - 2);
            let focused = hot(area);
            if chosen {
                title::panel(c, rect, title::MINT, title::CHOSEN);
            } else if !focused && matches!(button, Letter(_)) {
                c.rect(u + 1, v + 1, width - 2, height - 2, title::INK);
            } else {
                title::control(c, rect, focused);
            }
            if focused || chosen {
                let rim = if focused { title::MINT } else { TEXT };
                c.border(u + 2, v + 2, width - 4, height - 4, rim);
            }
            let title = match button {
                Close => "×",
                Draw(false) => "Буквы",
                Draw(true) => "Точки",
                Paint => "Цвет табло",
                Clear => "Стереть всё",
                Alphabet if layout.abc == 0 => "Буквы: АБВ",
                Alphabet => "Буквы: ABC",
                Erase => "Стереть",
                Color(i) => {
                    c.rect(u + 6, v + 6, width - 12, height - 12, ink(i));
                    continue;
                }
                Letter(i) => {
                    let dots = Display::glyph(i);
                    let (px, py) = area.middle();
                    if dots == [0; 8] {
                        c.rect(px - 7, py + 5, 14, 2, DIM);
                        c.rect(px - 7, py + 1, 2, 4, DIM);
                        c.rect(px + 5, py + 1, 2, 4, DIM);
                    } else {
                        c.symbol(
                            px - 10,
                            py - 10,
                            3,
                            &dots,
                            8,
                            if focused { title::MINT } else { TEXT },
                        );
                    }
                    continue;
                }
            };
            center(c, area, title, 2, TEXT);
        }
        let hint = if panel.note > 0. {
            "Знака нет. Нарисуй его точками."
        } else if layout.drawing {
            "Рисуй мышью или пальцем по обеим сеткам"
        } else {
            "Выбери место и напиши букву"
        };
        let room = if w > h { layout.view.2 } else { w - 18 };
        center(c, Area(layout.view.0, y + h - 16, room, 12), hint, 1, DIM);
    }
}
