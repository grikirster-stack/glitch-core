//! Горы: домик спасателей. Узелок вяжет верёвку до вершины, а Ау прибегает на каждое «Ау!» и повторяет за всеми. Каждый день,
//! когда к ним заглядывают, на верёвке прибавляется флажок.

use super::{
    art::{dome, Air, Craft, Scene},
    first as knot, second as yoohoo,
    Act::{Cheers, Gasps},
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
    names: ["Узелок", "Ау"],
    both: "Узелок и Ау",
    tones: [-3, 6],
    news: "Кто-то кричит «Ау!» Это домик горных спасателей, а в нём Узелок и Ау. Подойди к ним!",
    gift: "Узелок дал тебе карту: все тропинки вокруг домика теперь видно!",
    treat: "Узелок дал тебе зелье крота: с ним видно руду прямо сквозь камень!",
    talks: Talks {
        hello: &[
            knot("Привет! Мы горные спасатели. Я Узелок, а это Ау."),
            yoohoo("Все кричат «Ау!» — вот я и прибегаю!").with(Cheers),
            knot("В пещерах темно, бери фонарь. А ночью светятся вершины!"),
            yoohoo("Вершины! Вершины! Там кристаллы."),
            knot("Держи карту. Где узелок, там тропинка."),
        ],
        letter: &[
            knot("Отсюда улетели на разведку и оставили письмо. В кусочках."),
            yoohoo("В кусочках! Конверты прыгают над терминалами."),
            knot("Два кусочка у самого лагеря, а третий — в старой мастерской."),
            yoohoo("В мастерской! Ой. Там тоже кто-то за всеми повторяет…").with(Gasps),
        ],
        whole: &[
            yoohoo("Целое! Целое! Можно я прочитаю его со скалы?").with(Cheers),
            knot("Гора дышит… То-то у меня верёвка то длиннее, то короче."),
            yoohoo("Короче! Короче!"),
        ],
        knock: &[
            yoohoo("Тук, тук, ту-у-ук! Это не я. Я так не умею!").with(Gasps),
            knot("Это старое эхо. Кто-то постучал сто лет назад…"),
            yoohoo("…а оно только сейчас вернулось. Заблудилось!"),
        ],
        solved: &[
            knot("Выходит, стучал котёнок. А мы думали — старое эхо."),
            yoohoo("Котёнок! Котёнок! А вдруг он тоже умеет кричать «Ау!»?").with(Cheers),
        ],
        ready: &[
            knot("Готово! Верёвка — до самой вершины, пять флажков.").with(Cheers),
            yoohoo("Флажков! Теперь никто не заблудится. Даже эхо!"),
            knot("Держи склянку: под землёй ты теперь как крот!"),
        ],
        new_year: &[
            knot("С Новым годом! Крикни в ущелье желание — вернётся два."),
            yoohoo("Два! Два! Хочу два пирога!").with(Cheers),
        ],
        night: &[
            knot("Ночью верёвка гудит: ветер на ней играет."),
            yoohoo("Я ему подпеваю. Он — басом, а я — ау-у-у!").with(Cheers),
            knot("Теперь ясно, почему совы в наушниках."),
        ],
        chats: &[
            &[
                yoohoo("Меня спросили: «Кто там?» Я ответил: «Там! Там!»"),
                knot("И что?"),
                yoohoo("Они туда и пошли. А я-то тут!").with(Cheers),
            ],
            &[
                knot("Есть узел морской, есть узел простой. А есть «потом развяжу»."),
                yoohoo("Развяжу! Развяжу!").with(Cheers),
                knot("Уже третий год развязываем."),
            ],
            &[
                knot("Ау, какая наверху погода?"),
                yoohoo("Погода! Погода!"),
                knot("Да какая?"),
                yoohoo("Какая! Какая! С облаками.").with(Cheers),
            ],
            &[
                yoohoo("Я крикнул: «Кто тут самый громкий?» А гора сказала: «…омкий!»"),
                knot("Не спорь с ней. Она выше."),
                yoohoo("Выше! Зато я пушистее.").with(Cheers),
            ],
            &[
                knot("Вчера спасали козу. Она не хотела."),
                yoohoo("Не хотела! Не хотела!").with(Gasps),
                knot("Пришлось спасать обратно."),
            ],
        ],
        far: &[
            yoohoo("Тут одно слово: «Ау!» Ау! Ау!").with(Cheers),
            knot("Это Тиша тебя зовёт. Напиши ему ответ."),
            yoohoo("Ответ! Ответ! Уже готов: «Ау!»").with(Cheers),
            knot("А от меня — флажок Гор. Привяжи покрепче!"),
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
            tool: rope,
            is_steady: true,
        },
        dress,
        is_cold: None,
    },
};

// ---------------------------------------------------------------------- РИСУНОК

const STONE: Rgba = Rgba::opaque(0x8A8794);
const STONE_SHADE: Rgba = Rgba::opaque(0x65626F);
const STONE_LIGHT: Rgba = Rgba::opaque(0xA9A6B2);
const LOG: Rgba = Rgba::opaque(0x9A6A44);
const LOG_SHADE: Rgba = Rgba::opaque(0x734A2E);
const TILE_ROOF: Rgba = Rgba::opaque(0xB8483E);
const ROOF_SHADE: Rgba = Rgba::opaque(0x87302C);
const SNOW: Rgba = Rgba::opaque(0xF2F6FB);
const ROPE: Rgba = Rgba::opaque(0xE0C48A);
const ROPE_SHADE: Rgba = Rgba::opaque(0xB08F58);
const POLE: Rgba = Rgba::opaque(0x5E4430);
const IRON: Rgba = Rgba::opaque(0x3A3640);
const IRON_LIGHT: Rgba = Rgba::opaque(0x5E5868);
const WARM: Rgba = Rgba::opaque(0xFFD77E);
const FLAME: Rgba = Rgba::opaque(0xFF8A2E);
const GOLD: Rgba = Rgba::opaque(0xF2C84A);
const FLAGS: [Rgba; 5] = [
    Rgba::opaque(0xE0483E),
    Rgba::opaque(0xF2C84A),
    Rgba::opaque(0x4D9BFF),
    Rgba::opaque(0x5BC07A),
    Rgba::opaque(0xF27FA6),
];

const FIRE: f64 = 168.0;
/// Конёк крыши, верх мачты и на сколько верёвка между ними провисает.
const RIDGE: (f64, f64) = (70.0, -122.0);
const MAST: (f64, f64) = (219.0, -150.0);
const SAG: f64 = 20.0;
const ATTIC: (f64, f64, f64, f64) = (60.0, -94.0, 20.0, 17.0);
const WINDOW: (f64, f64, f64, f64) = (100.0, -50.0, 24.0, 18.0);

/// Точка верёвки: 0 — у конька, 1 — у мачты.
fn along(share: f64) -> (f64, f64) {
    let x = RIDGE.0 + (MAST.0 - RIDGE.0) * share;
    let y = RIDGE.1 + (MAST.1 - RIDGE.1) * share;
    (x, y + SAG * 4.0 * share * (1.0 - share))
}

fn house(pen: &mut Pen, air: &Air) {
    smoke(pen, (112.0, -118.0), 0.3, air.age);
    pen.rect((106.0, -116.0, 12.0, 34.0), STONE_SHADE);
    pen.rect((104.0, -119.0, 16.0, 4.0), SNOW);
    // Мачта с колоколом.
    pen.rect((MAST.0 - 2.0, MAST.1, 4.0, -MAST.1), POLE);
    pen.line((MAST.0 - 12.0, -92.0), (MAST.0, -92.0), 2.0, POLE);
    pen.line((MAST.0 - 10.0, -92.0), (MAST.0 - 2.0, -84.0), 1.0, POLE);
    pen.shape(&dome((MAST.0 - 10.0, -82.0), 5.0, 8.0), GOLD);
    pen.rect((MAST.0 - 16.0, -83.0, 12.0, 2.0), GOLD);
    pen.disk((MAST.0 - 10.0, -80.0), 1.5, IRON);
    // Сруб на каменном подклете.
    pen.rect((6.0, -66.0, 130.0, 44.0), LOG);
    for row in 0..5 {
        let y = -58.0 + f64::from(row) * 9.0;
        pen.line((6.0, y), (136.0, y), 1.0, LOG_SHADE);
        for x in [5.0, 137.0] {
            pen.disk((x, y - 4.0), 4.0, LOG_SHADE);
            pen.disk((x, y - 4.0), 2.0, LOG);
        }
    }
    let gable = [(8.0, -66.0), (134.0, -66.0), RIDGE];
    pen.shape(&gable, LOG_SHADE);
    pen.rect((2.0, -24.0, 138.0, 24.0), STONE);
    for (i, x) in (0..9).map(|i| (i, 2.0 + f64::from(i) * 15.5)) {
        let down = f64::from(i % 2) * 11.0;
        pen.rect((x + 1.0, -23.0 + down, 13.0, 10.0), STONE_LIGHT);
        pen.rect((x + 1.0, -14.0 + down, 13.0, 1.0), STONE_SHADE);
    }
    // Крутая крыша, на краях снег.
    for (foot, side) in [(-10.0, -1.0), (152.0, 1.0)] {
        let slope = [
            (foot, -58.0),
            (RIDGE.0, RIDGE.1 - 4.0),
            (RIDGE.0, RIDGE.1 + 10.0),
            (foot - side * 16.0, -58.0),
        ];
        pen.shape(&slope, if side < 0.0 { TILE_ROOF } else { ROOF_SHADE });
        pen.line((foot, -59.0), (RIDGE.0, RIDGE.1 - 4.0), 4.0, SNOW);
    }
    pen.disk((RIDGE.0, RIDGE.1 - 3.0), 4.0, SNOW);
    door(pen);
    skis(pen);
    bunting(pen, air);
}

fn door(pen: &mut Pen) {
    pen.rect((8.0, -36.0, 22.0, 36.0), POLE);
    pen.rect((10.0, -34.0, 18.0, 34.0), LOG);
    pen.line((16.0, -34.0), (16.0, 0.0), 1.0, LOG_SHADE);
    pen.line((22.0, -34.0), (22.0, 0.0), 1.0, LOG_SHADE);
    // Над дверью — круг спасателей.
    pen.disk((19.0, -46.0), 7.0, SNOW);
    for (x, y) in [(6.0, 0.0), (0.0, 6.0), (-6.0, 0.0), (0.0, -6.0)] {
        pen.disk((19.0 + x, -46.0 + y), 2.5, TILE_ROOF);
    }
    pen.disk((19.0, -46.0), 3.0, LOG_SHADE);
    pen.disk((25.0, -16.0), 1.5, GOLD);
}

/// Лыжи у стены.
fn skis(pen: &mut Pen) {
    for (x, ink) in [(44.0, FLAGS[2]), (50.0, FLAGS[2])] {
        pen.line((x, -17.0), (x + 4.0, -54.0), 3.0, ink);
        pen.line((x + 4.0, -54.0), (x + 7.0, -57.0), 3.0, ink);
    }
}

/// Верёвка от конька до мачты и флажки на ней.
fn bunting(pen: &mut Pen, air: &Air) {
    let points: [(f64, f64); 13] = core::array::from_fn(|i| along(i as f64 / 12.0));
    pen.path(&points, 1.0, ROPE);
    for (i, ink) in FLAGS.into_iter().enumerate().take(air.grown) {
        // Вяжут от домика к вершине.
        let (x, y) = along((i as f64 + 1.0) / 6.0);
        let sway = sin(air.age * 2.2 + i as f64) * 2.0;
        pen.disk((x, y), 1.5, ROPE_SHADE);
        pen.shape(
            &[(x - 6.0, y + 1.0), (x + 6.0, y + 1.0), (x + sway, y + 14.0)],
            ink,
        );
    }
    if air.is_done {
        // На вершине — большой флаг.
        let (x, y) = MAST;
        let wave = sin(air.age * 3.0) * 2.0;
        let flag = [
            (x - 2.0, y),
            (x - 24.0, y + 3.0 + wave),
            (x - 24.0, y + 15.0 + wave),
            (x - 2.0, y + 13.0),
        ];
        pen.shape(&flag, FLAGS[0]);
        pen.disk((x - 13.0, y + 8.0 + wave * 0.5), 3.0, SNOW);
    }
}

fn windows(pen: &mut Pen, _: &Air, dark: f64) {
    lit_window(pen, ATTIC, dark);
    lit_window(pen, WINDOW, dark);
}

fn porch(pen: &mut Pen, _: &Air) {
    // Костёр в кольце камней, над ним чайник.
    for (x, up) in [(-12.0, 4.0), (-7.0, 3.0), (3.0, 3.0), (8.0, 4.0)] {
        pen.rect((FIRE + x, -up, 5.0, up), STONE);
    }
    pen.line((FIRE - 6.0, -2.0), (FIRE + 5.0, -5.0), 2.0, LOG_SHADE);
    pen.line((FIRE + 6.0, -2.0), (FIRE - 5.0, -5.0), 2.0, LOG_SHADE);
    for side in [-1.0, 1.0] {
        let foot = FIRE + side * 13.0;
        pen.line((foot, 0.0), (foot, -28.0), 2.0, POLE);
    }
    pen.line((FIRE - 14.0, -28.0), (FIRE + 14.0, -28.0), 2.0, POLE);
    pen.line((FIRE, -28.0), (FIRE, -22.0), 1.0, IRON_LIGHT);
    pen.shape(&dome((FIRE, -11.0), 8.0, 9.0), IRON);
    pen.rect((FIRE - 8.0, -12.0, 16.0, 2.0), IRON);
    pen.line((FIRE + 7.0, -14.0), (FIRE + 12.0, -18.0), 2.0, IRON);
    pen.rect((FIRE - 5.0, -17.0, 2.0, 4.0), IRON_LIGHT);
    // Бухта верёвки.
    for (x, up) in [(216.0, 3.0), (216.0, 7.0), (216.0, 11.0)] {
        pen.rect((x - 8.0, -up - 2.0, 16.0, 4.0), ROPE);
        pen.rect((x - 8.0, -up + 1.0, 16.0, 1.0), ROPE_SHADE);
    }
    pen.line((222.0, -12.0), (225.0, 0.0), 2.0, ROPE);
}

fn fire(pen: &mut Pen, air: &Air) {
    let beat = sin(air.age * 9.0);
    pen.disk((FIRE, -4.0), 10.0 + beat, FLAME.alpha(0.28));
    for (x, up) in [(-4.0, 7.0 + beat), (0.0, 9.0 - beat), (4.0, 7.0 + beat)] {
        let tongue = [
            (FIRE + x - 2.5, -1.0),
            (FIRE + x, -up),
            (FIRE + x + 2.5, -1.0),
        ];
        pen.shape(&tongue, FLAME);
    }
    pen.rect((FIRE - 3.0, -4.0, 6.0, 3.0), WARM);
    for i in 0..2 {
        let share = (air.age * 0.6 + f64::from(i) * 0.5) % 1.0;
        let steam = Rgba::rgb(1.0, 1.0, 1.0).alpha(0.35 * (1.0 - share));
        pen.disk(
            (FIRE + 13.0 + share * 4.0, -19.0 - share * 14.0),
            1.5 + share * 2.5,
            steam,
        );
    }
    // Фонарь на мачте: по нему находят дорогу.
    let (x, y) = (MAST.0 - 1.0, -64.0);
    pen.rect((x - 4.0, y - 5.0, 8.0, 10.0), IRON);
    pen.rect((x - 2.0, y - 3.0, 4.0, 6.0), WARM);
    pen.disk((x, y), 10.0, WARM.alpha(0.2));
}

/// Верёвка с узелком.
fn rope(pen: &mut Pen, (x, y): (f64, f64)) {
    pen.path(
        &[
            (x - 6.0, y + 7.0),
            (x, y + 1.0),
            (x + 4.0, y + 3.0),
            (x + 6.0, y + 9.0),
        ],
        1.0,
        ROPE,
    );
    pen.disk((x + 4.0, y + 3.0), 2.0, ROPE);
}

fn dress(who: Voice, _: bool) -> (Look, Outfit) {
    // Узелок полосатый, вислоухий, с рюкзаком. У Ау кисточки на ушках: он всё слышит.
    let look = match who {
        Voice::First => Look(0x0038),
        _ => Look(0x3027),
    };
    (look, Outfit::of(Biome::Mountains))
}
