//! Адский край: баня у самой лавы. Парок поддаёт жару, а Ледышка приехала из Снега погреться — и всё никак. Каждый день, когда
//! к ним заглядывают, она снимает ещё один шарф.

use super::{
    art::{dome, Air, Craft, Scene},
    first as steam, second as icicle,
    Act::{Cheers, Gasps, Shivers},
    Pair, Talks, Voice,
};
use crate::{
    campaign::{
        scenery::{lit_window, smoke},
        sketch::Pen,
    },
    cat::{Look, Outfit},
    catalog::Rgba,
    math::sin,
    terrain::Biome,
};

pub(super) static PAIR: Pair = Pair {
    names: ["Парок", "Ледышка"],
    both: "Парок и Ледышка",
    tones: [-4, 4],
    news: "Смотри, баня у самой лавы! Там Парок и Ледышка в ушанке. Подойди к ним!",
    gift: "Парок дал тебе карту: всё вокруг бани теперь видно!",
    treat: "Ледышка дала тебе зелье саламандры: с ним купаются прямо в лаве!",
    talks: Talks {
        hello: &[
            steam("С лёгким паром! Я Парок, а это Ледышка."),
            icicle("Я из Снега. Приехала погреться, и пока — бр-р!").with(Shivers),
            steam("Лаву обходи: жжётся! А воды тут нет, носи с собой."),
            icicle("Зато у лавы застывает обсидиан. Вот кому тепло!"),
            steam("Держи карту. Только в лаву не урони!"),
        ],
        letter: &[
            icicle("Тут осталось письмо. Порвалось, зато не сгорело!"),
            steam("Два кусочка — в терминалах рядом. Ищи прыгающий конверт."),
            icicle("А третий — в старой мастерской. Там темно и с-сквозняк!").with(Shivers),
        ],
        whole: &[
            steam("Письмо целое! И Ядро, выходит, тоже целое?"),
            icicle("К нему прижимались ухом? Можно и мне? Оно же тёплое!").with(Cheers),
            steam("Сперва шарф сними."),
        ],
        knock: &[
            steam("Ночью по трубам: тук, тук, ту-у-ук! Кто-то просит: «Поддай!»"),
            icicle("Это сосед снизу. Ему тоже холодно, бедному!").with(Gasps),
            steam("Я ему постучал: «Уже топим!»"),
        ],
        solved: &[
            icicle("Сосед снизу — котёнок! Свяжу ему шарфик.").with(Cheers),
            steam("На такого соседа шерсти не хватит: он же целый мир!"),
            icicle("Начну с одного ушка."),
        ],
        ready: &[
            icicle("Ой. Мне тепло! Совсем! Смотрите, я без шарфа!").with(Cheers),
            steam("Пять дней парились, пять шарфов сняли. Рекорд!"),
            icicle("Бери зелье саламандры. Мне теперь и без него жарко!"),
        ],
        new_year: &[
            steam("С Новым годом! Снега нет, зато пара — целый сугроб."),
            icicle("Я слепила из него снеговика! Вот он… был.").with(Gasps),
        ],
        night: &[
            icicle("Ночью лава светится, как ночник."),
            steam("И булькает, как каша. Хорошо под неё спится!"),
            icicle("Особенно под тремя одеялами.").with(Shivers),
        ],
        chats: &[
            &[
                steam("Веник берёзовый, веник дубовый, веник белый…"),
                icicle("Ой! Белый — это мой хвост!").with(Gasps),
                steam("А я смотрю: какой пушистый."),
            ],
            &[
                icicle("Я спала на печке. Снилось, что я пирожок!"),
                steam("С чем?"),
                icicle("С рыбой! Проснулась, а рыбы нет.").with(Gasps),
            ],
            &[
                steam("У нас три пара: лёгкий, средний и «где мои усы?»."),
                icicle("Мне два раза «где мои усы»!").with(Cheers),
                steam("Усы потом ищи на потолке."),
            ],
            &[
                icicle("Я просила чаю погорячее. Мне налили лавы!").with(Gasps),
                steam("Сама сказала: «погорячее»."),
                icicle("Зато чашка теперь светится."),
            ],
            &[
                steam("Обсидиан — это лава, которая устала."),
                icicle("А лёд — это вода, которая уснула?"),
                steam("А ты — котик, который не допил чай."),
            ],
        ],
        far: &[
            icicle("Это от бабули из Снега: «Ледышка, ты шарф надела?»").with(Gasps),
            steam("Пиши: «Надела пять»."),
            icicle("И попрошу шестой. Для красоты!").with(Cheers),
            steam("Вот флажок Адского края. Не бойся, он не горячий."),
        ],
        ..Talks::NONE
    },
    scene: Scene {
        house,
        windows,
        porch,
        fire,
        craft: Craft {
            who: Voice::First,
            tool: dipper,
            is_steady: true,
        },
        dress,
        is_cold: Some(Voice::Second),
    },
};

// ---------------------------------------------------------------------- РИСУНОК

const ROCK: Rgba = Rgba::opaque(0x5A434C);
const ROCK_LIGHT: Rgba = Rgba::opaque(0x74596A);
const ROCK_SHADE: Rgba = Rgba::opaque(0x3E2D36);
const PLANK: Rgba = Rgba::opaque(0x9A5E3C);
const PLANK_LIGHT: Rgba = Rgba::opaque(0xC08252);
const PLANK_SHADE: Rgba = Rgba::opaque(0x6B3E28);
const IRON: Rgba = Rgba::opaque(0x2E2A33);
const IRON_LIGHT: Rgba = Rgba::opaque(0x5E5868);
const WATER: Rgba = Rgba::opaque(0x5FB8D8);
const WATER_LIGHT: Rgba = Rgba::opaque(0xBFE6F5);
const EMBER: Rgba = Rgba::opaque(0xFF7A2E);
const HOT: Rgba = Rgba::opaque(0xFFD86E);
const LEAF: Rgba = Rgba::opaque(0x6FAE52);
const MIST: Rgba = Rgba::rgb(0.95, 0.96, 1.0);
const SCARVES: [Rgba; 5] = [
    Rgba::opaque(0xD84A5A),
    Rgba::opaque(0x4D9BFF),
    Rgba::opaque(0xF2C84A),
    Rgba::opaque(0x7ACB6A),
    Rgba::opaque(0xC78CF0),
];

/// Середина каменки и окошки: в бане их много не надо.
const STOVE: f64 = 168.0;
const WINDOWS: [(f64, f64, f64, f64); 2] = [(48.0, -48.0, 20.0, 16.0), (92.0, -48.0, 20.0, 16.0)];

fn house(pen: &mut Pen, air: &Air) {
    // Пара столько, что он валит из обеих труб и из-под двери.
    for (x, phase) in [(44.0, 0.0), (104.0, 0.37)] {
        smoke(pen, (x, -120.0), phase, air.age);
        smoke(pen, (x + 2.0, -116.0), phase + 0.13, air.age);
        pen.rect((x - 6.0, -118.0, 12.0, 24.0), ROCK_SHADE);
        pen.rect((x - 8.0, -121.0, 16.0, 4.0), ROCK_LIGHT);
    }
    let roof = [
        (-10.0, -64.0),
        (18.0, -98.0),
        (122.0, -98.0),
        (150.0, -64.0),
    ];
    pen.shape(&roof, PLANK_SHADE);
    for (up, pull) in [(72.0, 6.5), (80.0, 13.2), (88.0, 19.8)] {
        pen.line((-10.0 + pull, -up), (150.0 - pull, -up), 1.0, PLANK);
    }
    pen.rect((-12.0, -66.0, 164.0, 4.0), PLANK);
    pen.rect((0.0, -62.0, 140.0, 62.0), ROCK);
    for row in 0..6 {
        for i in 0..8 {
            let x = f64::from(i) * 18.0 + f64::from(row % 2) * 9.0;
            let wide = (140.0 - x).min(16.0);
            if wide > 3.0 {
                let y = -61.0 + f64::from(row) * 10.0;
                let ink = if (i * 3 + row) % 4 == 0 {
                    ROCK_LIGHT
                } else {
                    ROCK
                };
                pen.rect((x, y, wide, 8.0), ink);
                pen.rect((x, y + 8.0, wide, 1.0), ROCK_SHADE);
            }
        }
    }
    // Дверь с месяцем.
    pen.rect((7.0, -38.0, 24.0, 38.0), PLANK_SHADE);
    pen.rect((9.0, -36.0, 20.0, 36.0), PLANK);
    for x in [15.0, 22.0] {
        pen.line((x, -36.0), (x, 0.0), 1.0, PLANK_SHADE);
    }
    pen.disk((19.0, -26.0), 4.0, HOT);
    pen.disk((21.0, -27.0), 3.5, PLANK);
    pen.disk((26.0, -15.0), 1.5, IRON);
    canopy(pen, air);
}

/// Навес над каменкой, а на его жерди — шарфы, которые Ледышка уже сняла.
fn canopy(pen: &mut Pen, air: &Air) {
    for x in [142.0, 220.0] {
        pen.rect((x, -64.0, 4.0, 64.0), PLANK_SHADE);
    }
    pen.shape(
        &[
            (136.0, -62.0),
            (140.0, -72.0),
            (232.0, -72.0),
            (234.0, -62.0),
        ],
        PLANK,
    );
    pen.rect((136.0, -64.0, 98.0, 3.0), PLANK_LIGHT);
    pen.rect((146.0, -56.0, 74.0, 2.0), PLANK_LIGHT);
    for (i, ink) in SCARVES.into_iter().enumerate().take(air.grown) {
        let x = 149.0 + i as f64 * 14.0;
        let sway = sin(air.age * 1.4 + i as f64 * 1.3);
        pen.rect((x, -57.0, 7.0, 16.0), ink);
        pen.rect((x, -49.0, 7.0, 3.0), Rgba::WHITE.alpha(0.45));
        for thread in [0.0, 3.0, 6.0] {
            pen.line(
                (x + thread + 0.5, -41.0),
                (x + thread + 0.5 + sway, -38.0),
                1.0,
                ink,
            );
        }
    }
}

fn windows(pen: &mut Pen, _: &Air, dark: f64) {
    for window in WINDOWS {
        lit_window(pen, window, dark);
        // Стёкла запотели.
        let (x, y, wide, tall) = window;
        pen.rect(
            (x + 2.0, y + tall * 0.5, wide - 4.0, tall * 0.5 - 2.0),
            MIST.alpha(0.35),
        );
    }
}

fn porch(pen: &mut Pen, _: &Air) {
    // Каменка: железная печь, сверху горка камней.
    pen.rect((STOVE - 11.0, -14.0, 22.0, 14.0), IRON);
    pen.rect((STOVE - 13.0, -15.0, 26.0, 2.0), IRON_LIGHT);
    let stones = [
        (-8.0, 18.0, 4.0),
        (0.0, 18.0, 4.5),
        (8.0, 18.0, 4.0),
        (-4.0, 23.0, 4.0),
        (4.0, 23.0, 4.0),
        (0.0, 27.0, 3.5),
    ];
    for (x, up, size) in stones {
        pen.disk((STOVE + x, -up), size, ROCK_SHADE);
        pen.disk((STOVE + x - 1.0, -up - 1.0), size - 1.5, ROCK_LIGHT);
    }
    // Бочка воды — одна на весь край. На ней веник.
    let (x, top) = (216.0, -19.0);
    pen.shape(
        &[
            (x - 7.0, top),
            (x + 7.0, top),
            (x + 9.0, top * 0.5),
            (x + 7.0, 0.0),
            (x - 7.0, 0.0),
            (x - 9.0, top * 0.5),
        ],
        PLANK,
    );
    for up in [4.0, 14.0] {
        pen.rect((x - 8.0, -up - 1.0, 16.0, 2.0), IRON_LIGHT);
    }
    pen.rect((x - 7.0, top - 1.0, 14.0, 2.0), WATER);
    pen.rect((x - 5.0, top - 1.0, 5.0, 1.0), WATER_LIGHT);
    pen.line((x + 9.0, -1.0), (x + 9.0, -10.0), 2.0, PLANK_SHADE);
    pen.shape(
        &[(x + 5.0, -22.0), (x + 9.0, -9.0), (x + 13.0, -21.0)],
        LEAF,
    );
}

fn fire(pen: &mut Pen, air: &Air) {
    let beat = sin(air.age * 7.0);
    pen.rect((STOVE - 7.0, -10.0, 14.0, 7.0), EMBER);
    pen.rect((STOVE - 5.0, -7.0, 10.0, 4.0), HOT);
    for x in [-3.0, 1.0] {
        pen.rect((STOVE + x, -11.0, 1.0, 9.0), IRON);
    }
    pen.disk((STOVE, -7.0), 12.0 + beat, EMBER.alpha(0.2));
    for (x, up) in [(-6.0, 15.0), (1.0, 15.0), (5.0, 19.0), (-2.0, 20.0)] {
        pen.rect((STOVE + x, -up, 2.0, 1.0), EMBER);
    }
    // Плеснули на камни — и над ними облако.
    for i in 0..4 {
        let share = (air.age * 0.45 + f64::from(i) * 0.25) % 1.0;
        let drift = sin(share * 4.0 + f64::from(i) * 2.0) * 5.0;
        let ink = MIST.alpha(0.4 * (1.0 - share));
        pen.disk(
            (STOVE + drift, -30.0 - share * 26.0),
            3.0 + share * 6.0,
            ink,
        );
    }
    // Согрелись — по всему навесу зажигаются фонарики.
    if air.is_done {
        for (i, x) in (0..6).map(|i| (i, 146.0 + f64::from(i) * 15.0)) {
            let glow = if air.calm {
                0.0
            } else {
                sin(air.age * 2.0 + f64::from(i))
            };
            pen.disk((x, -60.0), 5.0 + glow, HOT.alpha(0.25));
            pen.disk((x, -60.0), 2.0, HOT);
        }
    }
}

/// Ковшик: из него плещут на камни.
fn dipper(pen: &mut Pen, (x, y): (f64, f64)) {
    pen.line((x - 2.0, y + 1.0), (x + 4.0, y - 2.0), 1.0, PLANK_LIGHT);
    pen.shape(&dome((x + 7.0, y - 2.0), 3.0, -4.0), IRON_LIGHT);
    pen.rect((x + 4.0, y - 3.0, 6.0, 1.0), WATER_LIGHT);
}

fn dress(who: Voice, is_done: bool) -> (Look, Outfit) {
    // Парок рыжий, как огонь. А белая Ледышка так и ходит в ушанке, варежках и шарфе, пока не согреется.
    match who {
        Voice::First => {
            let outfit = Outfit {
                respirator: false,
                ..Outfit::of(Biome::Hell)
            };
            (Look(0x3232), outfit)
        }
        _ if is_done => (Look(0x3225), Outfit::default()),
        _ => (Look(0x3025), Outfit::of(Biome::Snow)),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Шарфов столько, сколько дней нужно, чтобы согреться.
    #[test]
    fn a_scarf_for_every_day() {
        assert_eq!(SCARVES.len(), usize::from(super::super::GROWS));
    }
}
