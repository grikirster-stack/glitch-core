//! Грибной лес: Лисичка и Опёнок варят суп у домика под большой шляпкой. Каждый день, когда к ним заглядывают, от его запаха у
//! котелка вырастает ещё один грибок.

use super::{
    art::{dome, Air, Craft, Scene},
    first as fox, second as honey,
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
    names: ["Лисичка", "Опёнок"],
    both: "Лисичка и Опёнок",
    tones: [2, 7],
    news: "Из домика-гриба вкусно пахнет! У котелка хозяйничают Лисичка и Опёнок. Подойди к ним!",
    gift: "Лисичка дала тебе карту: всё вокруг домика-гриба теперь видно!",
    treat: "Лисичка дала тебе зелье улитки: с ним ползают по стенам и даже по потолку!",
    talks: Talks {
        hello: &[
            fox("Привет! Я Лисичка, а это Опёнок. Мы варим суп!").with(Cheers),
            honey("Он растёт с каждым днём. Суп ведь тоже гриб!"),
            fox("Нужны грибы — потряси ножку у большого. Сами посыплются."),
            fox("Держи карту. Это всё наши грибные места!"),
        ],
        letter: &[
            fox("Где-то тут письмо из Первой семёрки. Порвалось на кусочки!"),
            honey("Ищи конверты: они прыгают над терминалами!"),
            fox("Два кусочка рядом, а третий — в старой мастерской."),
            honey("Я туда один не хожу. Там даже грибы боятся темноты!").with(Gasps),
        ],
        whole: &[
            fox("Письмо целое! И тень приходила на чай? Налью ей супу."),
            honey("А вдруг она голодная? Поставлю ей мисочку!").with(Cheers),
            fox("Только маленькую. Из большой ты сам всё съешь."),
        ],
        knock: &[
            honey("Слышишь ночью: тук, тук, ту-у-ук? Это грибы растут!").with(Gasps),
            fox("Тук — ножка. Тук — шляпка. А ту-у-ук?"),
            honey("А это он вырос и стукнулся макушкой о землю!"),
        ],
        solved: &[
            honey("Там котёнок? А я кричал грибам: «Расти большой!»").with(Gasps),
            fox("Вот он и послушался. Вырос в целый мир!").with(Cheers),
        ],
        ready: &[
            fox("Суп готов! Пробуй скорее, пока Опёнок в него не нырнул.").with(Cheers),
            honey("Я только проверю, есть ли у него дно!"),
            fox("А это тебе в дорогу. Секрет: одна ложка — и ты улитка!"),
        ],
        new_year: &[
            fox("С Новым годом! В супе сюрприз, не проглоти."),
            honey("Это моя пуговица! Я её с прошлого года ищу!").with(Cheers),
        ],
        night: &[
            honey("Ночью грибы светятся. Чтобы мотыльки не заблудились."),
            fox("А ты почему не спишь?"),
            honey("Я тоже гриб. Я свечусь!").with(Cheers),
        ],
        chats: &[
            &[
                honey("Я посадил на грядке ложку. Вырастет половник!"),
                fox("А я думаю, куда у нас ложки пропадают."),
                honey("Ещё я посадил твою шляпку. Вырастет зонтик!").with(Cheers),
            ],
            &[
                fox("Мухоморы мы не едим. Мы ими любуемся."),
                honey("Я с ним здороваюсь, а он молчит. Стесняется?"),
                fox("Ещё бы. Он же весь в горошек!"),
            ],
            &[
                honey("Почему у гриба одна нога?"),
                fox("Чтобы не убежал от дождика."),
                honey("А у меня четыре. Я убегаю!").with(Cheers),
            ],
            &[
                fox("Соли маловато. Опёнок, подай соль!"),
                honey("Я уже подал. Вместе с солонкой.").with(Gasps),
                fox("Так вот что там звенит…"),
            ],
            &[
                honey("На меня сел светлячок. Теперь я фонарь!"),
                fox("Фонарь, посвети в котелок. Там кто-то шевелится!"),
                honey("Это лапша. Она тоже хочет посмотреть.").with(Cheers),
            ],
        ],
        far: &[
            honey("Это мне! «Ты правда гриб? Я вот почти снежинка. Дружим? Тиша».").with(Cheers),
            fox("И что ты ответишь?"),
            honey("Уже написал: «ДА!» На весь лист. И суп нарисовал!").with(Cheers),
            fox("А это флажок Грибного леса. Отвези его на почту!"),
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
            tool: ladle,
            is_steady: true,
        },
        dress,
        is_cold: None,
    },
};

// ---------------------------------------------------------------------- РИСУНОК

const STALK: Rgba = Rgba::opaque(0xF1E5C6);
const STALK_SHADE: Rgba = Rgba::opaque(0xD6C39C);
const CAP: Rgba = Rgba::opaque(0xE0483E);
const CAP_SHADE: Rgba = Rgba::opaque(0xA8302E);
const CAP_LIGHT: Rgba = Rgba::opaque(0xF47A62);
const SPOT: Rgba = Rgba::opaque(0xFFF4EA);
const GILLS: Rgba = Rgba::opaque(0xC9AE8A);
const GILLS_LIGHT: Rgba = Rgba::opaque(0xE8D3AE);
const LILAC: Rgba = Rgba::opaque(0x9A72D0);
const LILAC_SHADE: Rgba = Rgba::opaque(0x6E4FA0);
const WOOD: Rgba = Rgba::opaque(0x8E5A3A);
const WOOD_SHADE: Rgba = Rgba::opaque(0x5E3826);
const IRON: Rgba = Rgba::opaque(0x3A3640);
const IRON_LIGHT: Rgba = Rgba::opaque(0x5E5868);
const SOUP: Rgba = Rgba::opaque(0xF2A93C);
const SOUP_LIGHT: Rgba = Rgba::opaque(0xFFD77E);
const FLAME: Rgba = Rgba::opaque(0xFF8A2E);
const GLOW: Rgba = Rgba::opaque(0x7FE6D2);

/// Низ шляпки домика и её половина. Середина очага и окно.
const EAVE: f64 = -58.0;
const MIDDLE: f64 = 112.0;
const HALF: f64 = 122.0;
const POT: f64 = 168.0;
const WINDOW: (f64, f64, f64, f64) = (98.0, -48.0, 22.0, 20.0);
/// Где вырастают грибки: сперва у котелка, потом дальше. Перед ними нет ничего от лагеря.
const SPROUTS: [f64; 5] = [136.0, 72.0, 104.0, 207.0, 56.0];

/// Гриб на земле: середина ножки, высота до шляпки, её половина и высота.
fn toadstool(pen: &mut Pen, x: f64, (leg, half, tall): (f64, f64, f64), [cap, shade]: [Rgba; 2]) {
    let stem = (half * 0.3).max(1.5);
    pen.rect((x - stem, -leg, stem * 2.0, leg), STALK);
    pen.rect((x, -leg, stem, leg), STALK_SHADE);
    pen.shape(&dome((x, -leg), half, tall), shade);
    pen.shape(&dome((x, -leg - tall * 0.18), half * 0.94, tall * 0.8), cap);
    for (right, up, size) in [(-0.45, 0.45, 0.16), (0.2, 0.62, 0.2), (0.55, 0.3, 0.13)] {
        pen.disk(
            (x + half * right, -leg - tall * up),
            (half * size).max(1.0),
            SPOT,
        );
    }
}

fn house(pen: &mut Pen, air: &Air) {
    toadstool(pen, 14.0, (34.0, 20.0, 17.0), [LILAC, LILAC_SHADE]);
    // Ножка: внизу шире, с тенью справа.
    let stalk = |from: f64, to: f64, ink: Rgba, pen: &mut Pen| {
        let [low, high] = [102.0, 84.0].map(|wide| (MIDDLE - wide * 0.5, wide));
        let edge = |share: f64| {
            [
                (low.0 + low.1 * share, 0.0),
                (high.0 + high.1 * share, EAVE),
            ]
        };
        let ([a, b], [d, c]) = (edge(from), edge(to));
        pen.shape(&[a, b, c, d], ink);
    };
    stalk(0.0, 1.0, STALK, pen);
    stalk(0.78, 1.0, STALK_SHADE, pen);
    // Труба, дым и шляпка поверх неё.
    smoke(pen, (70.0, -128.0), 0.2, air.age);
    pen.rect((65.0, -126.0, 10.0, 22.0), WOOD_SHADE);
    pen.rect((63.0, -128.0, 14.0, 4.0), WOOD);
    let gills = [
        (MIDDLE - HALF + 4.0, EAVE),
        (MIDDLE + HALF - 4.0, EAVE),
        (MIDDLE + 66.0, EAVE + 11.0),
        (MIDDLE - 66.0, EAVE + 11.0),
    ];
    pen.shape(&gills, GILLS);
    for i in 0..13 {
        let share = f64::from(i) / 12.0 * 2.0 - 1.0;
        let (from, to) = (
            (MIDDLE + share * (HALF - 14.0), EAVE),
            (MIDDLE + share * 62.0, EAVE + 10.0),
        );
        pen.line(from, to, 1.0, GILLS_LIGHT);
    }
    pen.shape(&dome((MIDDLE, EAVE), HALF, 60.0), CAP_SHADE);
    pen.shape(&dome((MIDDLE, EAVE - 7.0), HALF - 4.0, 52.0), CAP);
    pen.shape(&dome((MIDDLE - 34.0, EAVE - 30.0), 48.0, 25.0), CAP_LIGHT);
    pen.shape(&dome((MIDDLE - 26.0, EAVE - 26.0), 52.0, 23.0), CAP);
    let spots = [
        (52.0, 27.0, 10.0),
        (100.0, 44.0, 8.0),
        (138.0, 22.0, 12.0),
        (176.0, 36.0, 8.0),
        (20.0, 13.0, 6.0),
        (206.0, 14.0, 7.0),
        (92.0, 15.0, 5.0),
    ];
    for (x, up, size) in spots {
        pen.disk((x, EAVE - up), size, SPOT);
    }
    // Дверь под козырьком, на ней окошко-звёздочка.
    pen.shape(&dome((79.0, -26.0), 11.0, 11.0), WOOD_SHADE);
    pen.rect((68.0, -26.0, 22.0, 26.0), WOOD_SHADE);
    pen.shape(&dome((79.0, -25.0), 9.0, 9.0), WOOD);
    pen.rect((70.0, -25.0, 18.0, 25.0), WOOD);
    pen.line((79.0, -32.0), (79.0, 0.0), 1.0, WOOD_SHADE);
    pen.disk((85.0, -13.0), 1.5, SOUP_LIGHT);
}

fn windows(pen: &mut Pen, _: &Air, dark: f64) {
    lit_window(pen, WINDOW, dark);
}

fn porch(pen: &mut Pen, air: &Air) {
    const KINDS: [[Rgba; 2]; 3] = [
        [Rgba::opaque(0xF2A03A), Rgba::opaque(0xB86A1E)],
        [LILAC, LILAC_SHADE],
        [CAP, CAP_SHADE],
    ];
    let grown = air.grown.min(SPROUTS.len());
    for (i, &x) in SPROUTS[..grown].iter().enumerate() {
        // Первые успели подрасти.
        let size = (grown - i).min(3) as f64;
        let body = (4.0 + size * 2.0, 4.0 + size, 3.0 + size);
        toadstool(pen, x, body, KINDS[i % KINDS.len()]);
    }
    for (x, up) in [(-11.0, 4.0), (-4.0, 3.0), (4.0, 3.0), (8.0, 4.0)] {
        pen.rect((POT + x, -up, 5.0, up), IRON_LIGHT);
    }
    // Котелок на цепи под треногой.
    pen.line((POT - 15.0, 0.0), (POT, -34.0), 2.0, WOOD_SHADE);
    pen.line((POT + 15.0, 0.0), (POT, -34.0), 2.0, WOOD_SHADE);
    pen.line((POT, -33.0), (POT, -20.0), 1.0, IRON_LIGHT);
    let pot = [
        (POT - 10.0, -18.0),
        (POT + 10.0, -18.0),
        (POT + 11.0, -11.0),
        (POT + 6.0, -5.0),
        (POT - 6.0, -5.0),
        (POT - 11.0, -11.0),
    ];
    pen.shape(&pot, IRON);
    pen.rect((POT - 9.0, -16.0, 2.0, 7.0), IRON_LIGHT);
    pen.rect((POT - 12.0, -20.0, 24.0, 3.0), IRON_LIGHT);
    pen.rect((POT - 9.0, -20.0, 18.0, 1.0), SOUP);
    basket(pen);
}

/// Корзинка с грибами у стены.
fn basket(pen: &mut Pen) {
    const WICKER: Rgba = Rgba::opaque(0xC08A4E);
    let (x, top) = (216.0, -9.0);
    pen.disk((x - 4.0, top - 1.0), 3.5, CAP);
    pen.disk((x + 3.0, top - 2.0), 4.0, Rgba::opaque(0xF2A03A));
    pen.disk((x - 4.0, top - 2.0), 1.0, SPOT);
    pen.shape(
        &[
            (x - 8.0, top),
            (x + 8.0, top),
            (x + 6.0, 0.0),
            (x - 6.0, 0.0),
        ],
        WICKER,
    );
    pen.line((x - 7.0, top + 4.0), (x + 7.0, top + 4.0), 1.0, WOOD);
    pen.line((x - 8.0, top), (x - 3.0, top - 9.0), 1.0, WOOD);
    pen.line((x + 8.0, top), (x + 3.0, top - 9.0), 1.0, WOOD);
    pen.line((x - 3.0, top - 9.0), (x + 3.0, top - 9.0), 1.0, WOOD);
}

fn fire(pen: &mut Pen, air: &Air) {
    let beat = sin(air.age * 9.0);
    pen.disk((POT, -3.0), 9.0 + beat, FLAME.alpha(0.28));
    for (x, up) in [(-5.0, 5.0 + beat), (0.0, 7.0 - beat), (5.0, 5.0 + beat)] {
        let tongue = [(POT + x - 2.5, 0.0), (POT + x, -up), (POT + x + 2.5, 0.0)];
        pen.shape(&tongue, FLAME);
    }
    pen.rect((POT - 4.0, -2.0, 8.0, 2.0), SOUP_LIGHT);
    // Суп булькает, и над ним поднимается пар. Сварился — суп светится.
    for i in 0..3 {
        let share = (air.age * 0.7 + f64::from(i) * 0.34) % 1.0;
        let x = POT - 6.0 + f64::from(i) * 6.0;
        pen.disk((x, -20.0 - share * 3.0), 1.0 + share, SOUP_LIGHT);
        let steam = Rgba::rgb(1.0, 0.98, 0.92).alpha(0.35 * (1.0 - share));
        let drift = sin(share * 5.0 + f64::from(i)) * 3.0;
        pen.disk((x + drift, -24.0 - share * 20.0), 2.0 + share * 3.0, steam);
    }
    if air.is_done {
        pen.disk((POT, -20.0), 15.0, SOUP_LIGHT.alpha(0.25));
    }
    // Светятся и грибочки у порога.
    for (x, up) in [(40.0, 12.0), (48.0, 8.0), (148.0, 7.0)] {
        pen.rect((x - 0.5, -up, 1.0, up), GLOW.alpha(0.5));
        pen.disk((x, -up), 2.0, GLOW);
        pen.disk((x, -up), 5.0, GLOW.alpha(0.18));
    }
}

/// Половник: им мешают суп.
fn ladle(pen: &mut Pen, (x, y): (f64, f64)) {
    pen.line((x - 1.0, y - 8.0), (x + 3.0, y + 5.0), 1.0, WOOD);
    pen.disk((x + 3.0, y + 5.0), 2.0, IRON_LIGHT);
}

fn dress(who: Voice, _: bool) -> (Look, Outfit) {
    // Лисичка рыжая, с белой грудкой и кисточками на ушках. Опёнок — в крапинку и без рюкзака.
    let look = match who {
        Voice::First => Look(0x342e),
        _ => Look(0x340b),
    };
    (look, Outfit::of(Biome::Mushroom))
}
