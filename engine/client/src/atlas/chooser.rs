//! Выбор мира из главного меню. Карта и места нажатий общие с атласом.

use super::{marks, name, workshop, Canvas, Page, CHOICE, PLAY, TOP};
use crate::{
    text,
    title::{centered, panel, sky, BORDER, GOLD, INK, LIGHT, MINT, PLAY_FILL, TEXT},
};

pub(crate) fn draw(
    c: &mut Canvas<'_>,
    page: &Page,
    count: usize,
    refusal: Option<&str>,
    phone: bool,
    gamepad: bool,
    pointer: super::Pointer,
) {
    let lang = c.lang;
    sky(c);
    header(c, page, count, pointer);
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
                    c.label(330, 309, 2, lang.text("Нажми ещё раз"), TEXT);
                    c.label(330, 330, 2, lang.text("для поворота"), GOLD);
                }
            } else {
                let play = lang.text(match page {
                    Page::New(..) => "Играть",
                    Page::Own(_) => "Продолжить",
                });
                panel(
                    c,
                    PLAY,
                    MINT,
                    if pointer.over(PLAY) {
                        crate::title::PLAY_HOVER
                    } else {
                        PLAY_FILL
                    },
                );
                let left = 329 - text::width(play, 2) / 2;
                c.symbol(left - 20, 312, 2, &[16, 24, 28, 31, 28, 24, 16], 5, TEXT);
                c.label(left, 312, 2, play, TEXT);
                if gamepad {
                    centered(c, 320, 279, 2, "A", MINT);
                }
            }
        }
        Err(why) => {
            centered(c, 320, 164, 2, lang.text(reason(why)), GOLD);
            let other = lang.text("Выбери другой мир или создай новый");
            centered(c, 320, 198, 1, other, LIGHT);
        }
    }

    if let Some(why) = refusal {
        panel(c, (19, 151, 602, 58), BORDER, INK);
        let title = if why == super::favorites::ERROR {
            "Ошибка записи"
        } else {
            "Файл не открылся"
        };
        centered(c, 320, 163, 2, lang.text(title), GOLD);
        centered(c, 320, 189, 1, lang.text(reason(why)), TEXT);
    }
    // Импорт остаётся поверх карты, в том числе в режиме тумана.
    key(c, pointer, 606, 240, GOLD, &[28, 28, 127, 62, 28, 73, 127]);
    let import = lang.text("Принять файл");
    let import = if phone || gamepad {
        import.into()
    } else {
        format!("O  {import}")
    };
    let left = 628 - text::width(&import, 1);
    c.rect(left - 4, 202, 632 - left, 13, INK);
    c.label(left, 205, 1, &import, LIGHT);
    let (arrows, dice) = match page {
        Page::New(..) => ("Край", "Номер"),
        Page::Own(_) => ("Мир", "Новый"),
    };
    centered(c, 68, 282, 1, lang.text(arrows), LIGHT);
    centered(c, 542, 282, 1, lang.text(dice), GOLD);
    centered(c, 602, 282, 1, lang.text("Меню"), LIGHT);
    key(c, pointer, 38, 325, MINT, &[8, 24, 48, 127, 48, 24, 8]);
    key(c, pointer, 98, 325, MINT, &[8, 12, 6, 127, 6, 12, 8]);
    key(c, pointer, 542, 325, GOLD, &[62, 127, 93, 119, 93, 127, 62]);
    key(c, pointer, 602, 325, TEXT, &[99, 119, 62, 28, 62, 119, 99]);
    if gamepad {
        let fog = matches!(page, Page::New(..)).then_some((488, 77, "X"));
        for (x, y, label) in [(558, 341, "Y"), (618, 341, "B")].into_iter().chain(fog) {
            panel(c, (x - 8, y - 8, 17, 17), BORDER, INK);
            centered(c, x, y - 3, 1, label, TEXT);
        }
    }
}

/// «Ярмарка с соседями: да» рядом с «Играть» (`_fair_button` из scripts/ui/main_menu.gd).
pub(crate) fn draw_fair(c: &mut Canvas<'_>, is_on: bool, gamepad: bool, pointer: super::Pointer) {
    let (x, y, wide, _) = CHOICE;
    let lang = c.lang;
    let (ink, choice) = if is_on {
        (TEXT, "с соседями: да")
    } else {
        (LIGHT, "с соседями: нет")
    };
    crate::title::toggle(c, CHOICE, is_on, pointer.over(CHOICE));
    let middle = x + wide / 2;
    centered(c, middle, y + 10, 1, lang.text("Ярмарка"), GOLD);
    centered(c, middle, y + 24, 1, lang.text(choice), ink);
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

fn header(c: &mut Canvas<'_>, page: &Page, count: usize, pointer: super::Pointer) {
    let lang = c.lang;
    let [x, y, w, h] = workshop::OPEN;
    crate::title::control(c, (x, y, w, h), pointer.over(workshop::OPEN));
    if let Ok(map) = page.map() {
        c.emblem(29, 20, 5, map.biome);
    } else {
        // Мастерская доступна даже у мира без карты.
        c.symbol(29, 20, 5, &[28, 62, 127, 8, 8, 8, 8], 7, GOLD);
    }
    let title = match page {
        Page::New(map, view) => {
            c.label(102, 15, 2, lang.text("Новый мир"), MINT);
            let fog = super::FOG_OR_COPIES;
            crate::title::toggle(c, fog.into(), view.is_some(), pointer.over(fog));
            centered(c, fog[0] + fog[2] / 2, 52, 2, lang.text("Туман"), TEXT);
            centered(c, 569, 19, 1, lang.text("Номер"), LIGHT);
            let seed = map.seed.to_string();
            let scale = if text::width(&seed, 2) <= 126 { 2 } else { 1 };
            centered(c, 569, 51, scale, &seed, GOLD);
            crate::title::land_name(lang, map.biome)
        }
        Page::Own(own) => {
            c.label(102, 15, 2, lang.text("Загрузить"), MINT);
            let source = if own.godot { " · Godot" } else { "" };
            let (n, all) = ((own.place + 1).to_string(), count.to_string());
            let place = lang.fill("Мир {n} из {count}", &[("n", &n), ("count", &all)]);
            c.label(marks::LEFT, 15, 1, &(place + source), LIGHT);
            if own.map.is_ok() {
                let day = lang.fill("День {day}", &[("day", &own.day.to_string())]);
                let scale = if text::width(&day, 2) <= 112 { 2 } else { 1 };
                c.label(618 - text::width(&day, scale), 52, scale, &day, GOLD);
            }
            // Мир без своего названия зовётся по краю — его и переводим.
            match &own.map {
                Ok(map) if own.name == name(map.biome) => crate::title::land_name(lang, map.biome),
                _ => own.name.clone(),
            }
        }
    };
    let width = marks::LEFT - 112;
    let title = text::cut(&lang.shout(&title), text::fit(width));
    let scale = (1..=3)
        .rev()
        .find(|&n| text::width(&title, n) <= width)
        .unwrap_or(1);
    c.label(102, 59 - 7 * scale / 2, scale, &title, TEXT);
}

fn key(c: &mut Canvas<'_>, pointer: super::Pointer, x: i32, y: i32, color: u32, symbol: &[u8; 7]) {
    let area = super::key_area(x, y);
    crate::title::control(c, area, pointer.over(area));
    c.symbol(x - 10, y - 10, 3, symbol, 7, color);
}
