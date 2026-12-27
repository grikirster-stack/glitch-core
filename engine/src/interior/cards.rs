//! Ценник над прилавком: товар дня, сколько его и почём (`HouseInterior._draw_wares`).

use super::{c, things::corner, Home, OUT, SIDE};
use crate::{
    canvas::Canvas,
    catalog::Rgba,
    machines::{Album, DIGITS},
    math::{round, Vec2},
    pixels::Grid,
    room::{Fixture, Thing},
    world::{offer, Offer},
};
use alloc::{format, string::ToString};

/// Бумага и рамка обычного ценника и редкости.
const PAPER: Rgba = c(0xFFF8EA);
const RARE: Rgba = c(0xFFF1C2);
const GOLD: Rgba = c(0xE3B341);
const FISH: Rgba = c(0xF09A4A);
/// Ценник без рамки: ширина, высота и верх над полом.
const WIDE: i32 = 20;
const TALL: i32 = 26;
const TOP: i32 = 61;
/// Звёздочка редкости вспыхивает раз в столько секунд.
const TWINKLE: f64 = 1.0;
const TIMES: [u8; 5] = [0, 5, 2, 5, 0];

/// Число пиксельными цифрами 3 × 5 (`PixelCanvas.draw_glyphs`).
fn write(canvas: &mut Canvas, (x, y): (i32, i32), words: &str) {
    for (place, sign) in (0..).zip(words.chars()) {
        let rows = match sign.to_digit(10) {
            Some(digit) => &DIGITS[digit as usize],
            None => &TIMES,
        };
        for (row, bits) in (0..).zip(rows) {
            for column in (0..3).filter(|column| bits & 4 >> column != 0) {
                canvas.bars((x + place * 4 + column, y + row), &[(0, 0, 1, 1, OUT)]);
            }
        }
    }
}

fn width(words: &str) -> i32 {
    words.chars().count() as i32 * 4 - 1
}

impl Home {
    pub(super) fn draw_cards(&self, canvas: &mut Canvas, day: i64, album: &Album) {
        for thing in &self.room.things {
            if let Some(offer) = offer(thing.kind, day) {
                self.card(canvas, thing, offer, album);
            }
        }
    }

    fn card(&self, canvas: &mut Canvas, thing: &Thing, offer: Offer, album: &Album) {
        let (left, floor) = corner(thing);
        // Справа за прилавком стоит продавец, а у ящиков его нет.
        let aside = match thing.kind {
            Fixture::Counter(_) => 1,
            _ => (thing.width * SIDE - WIDE) / 2,
        };
        let at @ (x, y) = (left + aside, floor - TOP);
        let frame = [
            (9, -3, 2, 2, OUT),
            (-1, -1, WIDE + 2, TALL + 2, OUT),
            (0, 0, WIDE, TALL, if offer.is_rare { GOLD } else { PAPER }),
        ];
        canvas.bars(at, &frame);
        let paper = if offer.is_rare { RARE } else { PAPER };
        if offer.is_rare {
            canvas.bars(at, &[(1, 1, WIDE - 2, TALL - 2, paper)]);
        }
        let icon = Vec2::new(f64::from(x + 2), f64::from(y + 1));
        canvas.picture(album.icon(offer.item), icon, Rgba::WHITE);
        if offer.count > 1 {
            // У редкости число встаёт внутри золотой рамки.
            let many = format!("×{}", offer.count);
            let start = WIDE - i32::from(offer.is_rare) - width(&many);
            canvas.bars(at, &[(start - 2, 11, width(&many) + 2, 7, paper)]);
            write(canvas, (x + start - 1, y + 12), &many);
        }
        let price = offer.price.to_string();
        let start = round(f64::from(WIDE - width(&price) - 9) * 0.5);
        write(canvas, (x + start, y + 19), &price);
        let fish = [
            (2, 1, 4, 3, FISH),
            (3, 0, 2, 5, FISH),
            (6, 0, 1, 5, FISH.darkened(0.2)),
            (3, 2, 1, 1, OUT),
        ];
        canvas.bars((x + start + width(&price), y + 19), &fish);
        if offer.is_rare {
            self.twinkle(canvas, (x + WIDE - 3, y + 2));
        }
    }

    fn twinkle(&self, canvas: &mut Canvas, at: (i32, i32)) {
        let glows = self.time % TWINKLE < TWINKLE * 0.5;
        let color = if glows { Rgba::WHITE } else { GOLD };
        let star = [
            (-1, 0, 3, 1, color),
            (0, -1, 1, 3, color),
            (-2, 0, 1, 1, GOLD),
            (2, 0, 1, 1, GOLD),
        ];
        canvas.bars(at, &star[..if glows { 4 } else { 2 }]);
    }
}
