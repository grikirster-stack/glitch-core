//! Ценник над прилавком: товар дня, сколько его и почём (`HouseInterior._draw_wares`). И листок
//! ратуши с поручением города (`_draw_errand`).

use super::{c, things::corner, Home, OUT, SIDE};
use crate::{
    canvas::Canvas,
    catalog::{Item, Rgba},
    machines::{Album, DIGITS},
    math::{round, Vec2},
    pixels::Grid,
    room::{Fixture, Thing},
    world::{offer, Errand, Offer},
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
/// Листок с поручением пониже ценника: бумага, рамка награды, кнопка и печать-лапка.
const SHORT: i32 = 19;
const SHEET: Rgba = c(0xFFFCF6);
const PRIZE: Rgba = c(0xC8962A);
const PIN: Rgba = c(0xD81E50);
const INK: Rgba = c(0xC8283A);
const PAW: [(i32, i32, i32, i32, Rgba); 5] = [
    (6, 9, 8, 5, INK),
    (7, 14, 6, 1, INK),
    (4, 4, 2, 3, INK),
    (9, 4, 2, 3, INK),
    (14, 4, 2, 3, INK),
];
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

/// Значок вещи на бумажке и сколько её, если не одна. Число отступает от правого края на `inset`.
fn pack(
    canvas: &mut Canvas,
    (x, y): (i32, i32),
    (item, count): (Item, u32),
    (paper, inset): (Rgba, i32),
    album: &Album,
) {
    let icon = Vec2::new(f64::from(x + 2), f64::from(y + 1));
    canvas.picture(album.icon(item), icon, Rgba::WHITE);
    if count > 1 {
        let many = format!("×{count}");
        let start = WIDE - inset - width(&many);
        canvas.bars((x, y), &[(start - 2, 11, width(&many) + 2, 7, paper)]);
        write(canvas, (x + start - 1, y + 12), &many);
    }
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
        // У редкости число встаёт внутри золотой рамки.
        let inset = i32::from(offer.is_rare);
        pack(canvas, at, (offer.item, offer.count), (paper, inset), album);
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

    /// На доске — что просят, над столом с печатью — что дадут. Поручение выполнено — на листке
    /// печать-лапка, а над столом пусто.
    pub(super) fn draw_errand(&self, canvas: &mut Canvas, errand: Errand, album: &Album) {
        for thing in &self.room.things {
            let is_board = thing.kind == Fixture::Board;
            let (frame, up, wares) = match thing.kind {
                Fixture::Board => (OUT, 47, errand.ask),
                Fixture::Desk if !errand.is_done => (PRIZE, 52, errand.give),
                _ => continue,
            };
            let (left, floor) = corner(thing);
            let at = (left + (thing.width * SIDE - WIDE) / 2, floor - up);
            let sheet = [
                (-1, -1, WIDE + 2, SHORT + 2, frame),
                (0, 0, WIDE, SHORT, SHEET),
                (9, -1, 2, 2, PIN),
            ];
            canvas.bars(at, &sheet[..if is_board { 3 } else { 2 }]);
            if errand.is_done {
                canvas.bars(at, &PAW);
            } else {
                pack(canvas, at, wares, (SHEET, 0), album);
            }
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
