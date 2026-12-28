//! Выбор мира из главного меню. Карта и места нажатий общие с атласом.

use super::{marks, name, workshop, Canvas, Page, FAIR, PLAY, TOP};
use crate::{
    text,
    title::{centered, panel, shade, sky, BORDER, GOLD, INK, LIGHT, MINT, PLAY_FILL, TEXT},
};

pub(crate) fn draw(
    c: &mut Canvas<'_>,
    page: &Page,
    count: usize,
    refusal: Option<&str>,
    phone: bool,
    gamepad: bool,
) {
    sky(c);
    header(c, page, count);
    c.rect(0, TOP as i32 - 1, 640, 1, BORDER);
    c.rect(0, 360 - TOP as i32, 640, 1, BORDER);
    match page.map() {
        Ok(map) => {
            c.map(map);
            if let Page::New(_, Some(view)) = page {
                // Лупа занимает место кнопки запуска, карта теперь открывает туман.
                view.draw(c, map);
                if !phone && !gamepad {
                    c.rect(326, 306, 166, 42, INK);
                    c.label(330, 309, 2, "Нажми ещё раз", TEXT);
                    c.label(330, 330, 2, "для поворота", GOLD);
                }
            } else {
                let play = match page {
                    Page::New(..) => "Играть",
                    Page::Own(_) => "Продолжить",
                };
                panel(c, PLAY, MINT, PLAY_FILL);
                let left = 329 - text::width(play, 2) / 2;
                c.symbol(left - 20, 312, 2, &[16, 24, 28, 31, 28, 24, 16], 5, TEXT);
                c.label(left, 312, 2, play, TEXT);
                if gamepad {
                    centered(c, 320, 279, 2, "A", MINT);
                }
            }
        }
        Err(why) => {
            centered(c, 320, 164, 2, reason(why), GOLD);
            centered(c, 320, 198, 1, "Выбери другой мир или создай новый", LIGHT);
        }
    }

    if let Some(why) = refusal {
        panel(c, (19, 151, 602, 58), BORDER, INK);
        centered(c, 320, 163, 2, "Файл не открылся", GOLD);
        centered(c, 320, 189, 1, reason(why), TEXT);
    }
    if phone {
        // Импорт остаётся поверх карты, в том числе в режиме тумана.
        key(c, 606, 240, GOLD, &[28, 28, 127, 62, 28, 73, 127]);
    }
    let (arrows, dice) = match page {
        Page::New(..) => ("Край", "Номер"),
        Page::Own(_) => ("Мир", "Новый"),
    };
    centered(c, 68, 282, 1, arrows, LIGHT);
    centered(c, 542, 282, 1, dice, GOLD);
    centered(c, 602, 282, 1, "Меню", LIGHT);
    key(c, 38, 325, MINT, &[8, 24, 48, 127, 48, 24, 8]);
    key(c, 98, 325, MINT, &[8, 12, 6, 127, 6, 12, 8]);
    key(c, 542, 325, GOLD, &[62, 127, 93, 119, 93, 127, 62]);
    key(c, 602, 325, TEXT, &[99, 119, 62, 28, 62, 119, 99]);
    if gamepad {
        let fog = matches!(page, Page::New(..)).then_some((488, 77, "X"));
        for (x, y, label) in [(558, 341, "Y"), (618, 341, "B")].into_iter().chain(fog) {
            panel(c, (x - 8, y - 8, 17, 17), BORDER, INK);
            centered(c, x, y - 3, 1, label, TEXT);
        }
    }
}

/// «Ярмарка с соседями: да» рядом с «Играть» (`_fair_button` из scripts/ui/main_menu.gd).
pub(crate) fn draw_fair(c: &mut Canvas<'_>, is_on: bool, gamepad: bool) {
    let (x, y, wide, _) = FAIR;
    let (edge, ink, choice) = if is_on {
        (MINT, TEXT, "с соседями: да")
    } else {
        (BORDER, LIGHT, "с соседями: нет")
    };
    panel(c, FAIR, edge, shade(is_on, false));
    let middle = x + wide / 2;
    centered(c, middle, y + 10, 1, "Ярмарка", GOLD);
    centered(c, middle, y + 24, 1, choice, ink);
    if gamepad {
        centered(c, middle, y - 12, 1, "Back", LIGHT);
    }
}

fn reason(why: &str) -> &str {
    match why {
        "Мир сервера пока не открывается" => {
            "Сетевой мир пока доступен только в Godot"
        }
        _ => why,
    }
}

fn header(c: &mut Canvas<'_>, page: &Page, count: usize) {
    let [x, y, w, h] = workshop::OPEN;
    panel(c, (x, y, w, h), BORDER, INK);
    if let Ok(map) = page.map() {
        c.emblem(29, 20, 5, map.biome);
    } else {
        // Мастерская доступна даже у мира без карты.
        c.symbol(29, 20, 5, &[28, 62, 127, 8, 8, 8, 8], 7, GOLD);
    }
    let title = match page {
        Page::New(map, view) => {
            c.label(102, 15, 2, "Новый мир", MINT);
            let (edge, fill) = if view.is_some() {
                (MINT, shade(true, false))
            } else {
                (BORDER, INK)
            };
            panel(c, (414, 36, 84, 46), edge, fill);
            centered(c, 456, 52, 2, "Туман", TEXT);
            centered(c, 569, 19, 1, "Номер", LIGHT);
            let seed = map.seed.to_string();
            let scale = if text::width(&seed, 2) <= 126 { 2 } else { 1 };
            centered(c, 569, 51, scale, &seed, GOLD);
            name(map.biome)
        }
        Page::Own(own) => {
            c.label(102, 15, 2, "Загрузить", MINT);
            let source = if own.godot { " · Godot" } else { "" };
            let place = format!("Мир {} из {count}{source}", own.number + 1);
            c.label(marks::LEFT, 15, 1, &place, LIGHT);
            if own.map.is_ok() {
                let day = format!("День {}", own.day);
                let scale = if text::width(&day, 2) <= 200 { 2 } else { 1 };
                c.label(618 - text::width(&day, scale), 52, scale, &day, GOLD);
            }
            own.name.as_str()
        }
    };
    let width = marks::LEFT - 112;
    let title = text::cut(&title.to_uppercase(), text::fit(width));
    let scale = (1..=3)
        .rev()
        .find(|&n| text::width(&title, n) <= width)
        .unwrap_or(1);
    c.label(102, 59 - 7 * scale / 2, scale, &title, TEXT);
}

fn key(c: &mut Canvas<'_>, x: i32, y: i32, color: u32, symbol: &[u8; 7]) {
    panel(c, (x - 22, y - 22, 44, 44), BORDER, INK);
    c.symbol(x - 10, y - 10, 3, symbol, 7, color);
}
