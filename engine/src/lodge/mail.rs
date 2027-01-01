//! Почтовая сумка Снега: шесть писем котиков друг другу. Кому письмо, тот читает его вслух, а на почте за каждое вешают
//! марку. Какое сейчас несут и сколько марок висит, знает мир — [`crate::world::Lodge`].

use crate::{
    canvas::{Canvas, Rect},
    catalog::Rgba,
};

/// Письмо.
pub struct Mail {
    /// Кому оно: номер жителя в [`NPCS`](crate::world::NPCS).
    pub to: usize,
    /// Что он говорит, когда прочтёт. Слова русские, они же ключ перевода.
    pub words: &'static str,
    stamp: Stamp,
}

/// Марка: бумага и рисунок. Буква — краска, точка — бумага.
struct Stamp {
    paper: u32,
    dots: [&'static str; SIDE],
}

const SIDE: usize = 8;
pub(super) const LETTERS: usize = 6;

/// По порядку: сперва — в первый дом на улице, третье — в нору под ней, а последним — то, о котором никто ничего не знает.
pub const MAIL: [Mail; LETTERS] = [
    Mail {
        to: 0,
        words: "Ох, внучек! Тиша связал варежку. Одну. И пишет: «Вторая будет, когда найду клубок». Надену пока на хвост!",
        stamp: Stamp {
            paper: 0xf4d27a,
            dots: [
                "..rrr...",
                ".rrrrr..",
                ".rrrrr.r",
                ".rrrrrrr",
                ".rrrrrr.",
                "..rrrr..",
                "..wwww..",
                "..wwww..",
            ],
        },
    },
    Mail {
        to: 1,
        words: "Клац-клац! «Скриплю по ночам, всех бужу. Хочу масла. Маяк». Уже наливаю целое ведро!",
        stamp: Stamp {
            paper: 0x35477d,
            dots: [
                "...yy...",
                "yyyyyyyy",
                "...yy...",
                "..wwww..",
                "..rrrr..",
                "..wwww..",
                "..rrrr..",
                ".wwwwww.",
            ],
        },
    },
    Mail {
        to: 2,
        words: "Тс-с, читаю… «Шлю тебе ложку каши. Ложку верни. Тиша». М-м, ещё тёплая! Ложку передай ему, она чистая.",
        stamp: Stamp {
            paper: 0x8fc4ec,
            dots: [
                ".....ss.",
                "....ssss",
                "....ssss",
                "....sss.",
                "...s....",
                "..s.....",
                ".s......",
                "s.......",
            ],
        },
    },
    Mail {
        to: 3,
        words: "Мяу! «Ваша клумба была очень вкусная. Простите. Козы». А в конверте — семена! Ладно, прощаю: посажу новую.",
        stamp: Stamp {
            paper: 0xa9dc8c,
            dots: [
                "...pp...",
                "..pppp..",
                ".ppyypp.",
                ".ppyypp.",
                "..pppp..",
                "...pg...",
                ".gg.g...",
                "..ggg...",
            ],
        },
    },
    Mail {
        to: 5,
        words: "Бип-мяу! Вернулось? Ой! Я же считал звёзды вверх ногами. Моя — третья справа! Сейчас перепишу.",
        stamp: Stamp {
            paper: 0x6d55a5,
            dots: [
                "...yy...",
                "...yy...",
                "yyyyyyyy",
                ".yyyyyy.",
                "..yyyy..",
                ".yyyyyy.",
                ".yy..yy.",
                "........",
            ],
        },
    },
    Mail {
        to: 4,
        words: "Мур… Тут ни одной буквы: две точки и чёрточка! И конверт тёплый. Кто же это? Спрошу у звёзд.",
        stamp: Stamp {
            paper: 0xb4523a,
            dots: [
                "........",
                "..oooo..",
                ".oooooo.",
                "w.w.wwww",
                "w.w.wwww",
                ".oooooo.",
                "..oooo..",
                "........",
            ],
        },
    },
];

fn ink(letter: char) -> Option<Rgba> {
    let color = match letter {
        'w' => 0xfff8ea,
        'r' => 0xd8483c,
        'y' => 0xffd75e,
        'g' => 0x3f8a4a,
        'p' => 0xf27fa6,
        's' => 0x6b7688,
        'o' => 0xf0975a,
        _ => return None,
    };
    Some(Rgba::opaque(color))
}

/// Дощечка на стене и место под марку с её зубчиками.
const BOARD: Rgba = Rgba::opaque(0x5b3b2f);
const EDGE: Rgba = Rgba::opaque(0x3a2620);
const EMPTY: Rgba = Rgba::opaque(0x7c5747);
const PAPER: Rgba = Rgba::opaque(0xfff8ea);
const ROOM: f32 = 12.0;
/// Где она висит: левый верхний угол от угла дома на земле.
const PLACE: (f32, f32) = (42.0, -35.0);

/// Почтовый ящик: голубой, как здешние конверты, под снежной шапкой и с флажком. Начало координат — середина клетки.
pub(super) fn draw_postbox(canvas: &mut Canvas) {
    const BLUE: Rgba = Rgba::opaque(0x4c8fd0);
    const LIGHT: Rgba = Rgba::opaque(0x7fb9ee);
    const SNOW: Rgba = Rgba::opaque(0xeef3f7);
    const FLAG: Rgba = Rgba::opaque(0xe0483e);
    let parts = [
        ((-2.0, -3.0, 4.0, 11.0), EDGE),
        ((-1.0, -3.0, 2.0, 11.0), EMPTY),
        ((-8.0, -14.0, 16.0, 12.0), EDGE),
        ((-7.0, -13.0, 14.0, 10.0), BLUE),
        ((-7.0, -13.0, 14.0, 2.0), LIGHT),
        ((-5.0, -10.0, 10.0, 2.0), EDGE),
        ((-3.0, -7.0, 6.0, 3.0), PAPER),
        ((-9.0, -16.0, 18.0, 3.0), SNOW),
        ((8.0, -12.0, 1.0, 7.0), EDGE),
        ((9.0, -12.0, 4.0, 3.0), FLAG),
    ];
    for ((x, y, wide, tall), ink) in parts {
        canvas.rect(Rect::new(x, y, wide, tall), ink);
    }
}

/// Дощечка с марками: сколько их уже висит, столько и видно, а остальные места пусты.
pub(super) fn draw_board(canvas: &mut Canvas, stamps: usize) {
    let (left, top) = PLACE;
    let wide = ROOM * MAIL.len() as f32 + 2.0;
    canvas.rect(Rect::new(left - 1.0, top - 1.0, wide + 2.0, 16.0), EDGE);
    canvas.rect(Rect::new(left, top, wide, 14.0), BOARD);
    for (number, mail) in MAIL.iter().enumerate() {
        let (x, y) = (left + 2.0 + ROOM * number as f32, top + 2.0);
        if number >= stamps {
            canvas.rect(Rect::new(x + 1.0, y + 1.0, 8.0, 8.0), EMPTY);
            continue;
        }
        canvas.rect(Rect::new(x, y, 10.0, 10.0), PAPER);
        canvas.rect(
            Rect::new(x + 1.0, y + 1.0, 8.0, 8.0),
            Rgba::opaque(mail.stamp.paper),
        );
        for (row, line) in (1u8..).zip(mail.stamp.dots) {
            for (column, letter) in (1u8..).zip(line.chars()) {
                if let Some(ink) = ink(letter) {
                    let dot = Rect::new(x + f32::from(column), y + f32::from(row), 1.0, 1.0);
                    canvas.rect(dot, ink);
                }
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::world::NPCS;
    use alloc::vec::Vec;

    /// Письма разные, у каждого жителя по одному, и на марке есть что разглядывать.
    #[test]
    fn everybody_gets_one_letter() {
        let names = MAIL.iter().map(|mail| NPCS[mail.to].name);
        let names: Vec<&str> = names.collect();
        let order = [
            "Бабушка Мурлыка",
            "Рыжик-кузнец",
            "Уголёк-разведчик",
            "Мятка-садовница",
            "Зелёнчик",
            "Звёздочка-звездочёт",
        ];
        assert_eq!(names, order);
        for mail in &MAIL {
            assert!(mail.words.chars().count() <= 140, "{}", mail.words);
            let rows = mail.stamp.dots;
            assert!(rows.iter().all(|row| row.len() == SIDE), "{}", mail.words);
            let dots = rows.iter().flat_map(|row| row.chars());
            assert!(dots.clone().all(|dot| dot == '.' || ink(dot).is_some()));
            assert!(dots.filter(|&dot| dot != '.').count() >= 12);
        }
    }

    /// Повесили марку — на дощечке прибавилось, а сама она не выросла.
    #[test]
    fn stamps_fill_the_board() {
        let drawn = |stamps: usize| {
            let mut canvas = Canvas::default();
            draw_board(&mut canvas, stamps);
            canvas.list.len()
        };
        for stamps in 0..MAIL.len() {
            assert!(drawn(stamps + 1) > drawn(stamps), "{stamps}");
        }
        let wide = ROOM * MAIL.len() as f32;
        assert!(PLACE.0 + wide < 120.0, "до второго окна");
    }
}
