//! Город котиков: бюро находок. Заплатка всё чинит, Напёрсток всё записывает. Каждый день, когда к ним заглядывают, на полке
//! за стеклом прибавляется ещё одна пропажа.

use super::{
    art::{dome, Air, Craft, Scene},
    first as patch, second as thimble,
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
    names: ["Заплатка", "Напёрсток"],
    both: "Заплатка и Напёрсток",
    tones: [1, 6],
    news: "Смотри, бюро находок! Заплатка и Напёрсток возвращают пропажи. Подойди к ним!",
    gift: "Заплатка дала тебе карту: весь квартал вокруг теперь видно!",
    treat: "Напёрсток отдал тебе зелье мячика: с ним скачут и отскакивают от стен!",
    talks: Talks {
        hello: &[
            patch("Привет! Это бюро находок. Что у тебя потерялось?"),
            thimble("Ничего? Так и запишем: «Потерялось ничего»!").with(Cheers),
            patch("Он Напёрсток, я Заплатка. Потеряешься — заходи, вернём!"),
            thimble("А на площади ходит гондола: прокатись над крышами!"),
            patch("Держи карту. Её тоже кто-то потерял, а я подшила."),
        ],
        letter: &[
            thimble("Находка номер один: письмо. Порвано на три кусочка!"),
            patch("Два — в терминалах рядом: над ними прыгает конверт."),
            thimble("А третий — в старой мастерской. Так в тетрадке и записано."),
        ],
        whole: &[
            patch("Письмо целое, и шва не видно. Чистая работа!").with(Cheers),
            thimble("Дверь есть, а имени на ней нет? Запишу: «Ищем имя»."),
            patch("Оно не потерялось. Его просто ещё не придумали."),
        ],
        knock: &[
            thimble("Ночью внизу кто-то прыгал: тук, тук, ту-у-ук. На одной ноге!"),
            patch("Так это хозяин левого тапка! Босиком холодно, вот и скачет."),
            thimble("А ту-у-ук — это он споткнулся. Записано!").with(Gasps),
        ],
        solved: &[
            thimble("Стучал котёнок! Вычёркиваю тапок. Чей же он тогда?").with(Gasps),
            patch("Подарим котёнку! Осталось найти ещё три.").with(Cheers),
        ],
        ready: &[
            thimble("Ура! Нашёлся хозяин зонтика!").with(Cheers),
            patch("Это дождик. Зашёл, забрал и сам под ним прячется."),
            thimble("А эту склянку никто не забрал. Бери: она от самого мячика!"),
        ],
        new_year: &[
            thimble("С Новым годом! Старый кто-то забыл у нас на полке."),
            patch("Хороший был год. Заштопаю — и пусть стоит.").with(Cheers),
        ],
        night: &[
            patch("По ночам нам приносят сны. Их теряют, когда просыпаются."),
            thimble("Вчера был про рыбу. Я его пока никому не отдаю!").with(Cheers),
        ],
        chats: &[
            &[
                patch("Кто-то забыл у нас дверь. Стоит и никуда не ведёт."),
                thimble("Ведёт! Я в неё вошёл и вышел с другой стороны."),
                patch("И что там?"),
                thimble("Тоже бюро находок!").with(Cheers),
            ],
            &[
                thimble("Принесли мяуканье. В коробке! Откроешь — мяукает."),
                patch("Напёрсток, это котик в коробке."),
                thimble("То-то оно просит сметаны…").with(Gasps),
            ],
            &[
                patch("Я всё чиню: носки, паруса, облака."),
                thimble("Облако уже забрали. Хозяин расписался молнией!"),
                patch("Очень неразборчиво."),
            ],
            &[
                thimble("Находка сто семь — пуговица. Сто восемь — пальто к ней."),
                patch("Может, пришить?"),
                thimble("Нельзя! Тогда находок станет меньше.").with(Gasps),
            ],
            &[
                patch("Кто-то считал овец и потерял счёт. Вот он, на полке."),
                thimble("Тысяча два… Тысяча три… Хр-р…"),
                patch("Напёрсток! Ты на работе!").with(Gasps),
            ],
        ],
        far: &[
            thimble("Пишут: «К нам пришёл левый валенок. Один. Не ваш?»").with(Gasps),
            patch("А у нас давно скучает правый! Пусть встретятся.").with(Cheers),
            thimble("Записываю: «Пара нашлась». А тебе — флажок Города!"),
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
            tool: needle,
            is_steady: true,
        },
        dress,
        is_cold: None,
    },
};

// ---------------------------------------------------------------------- РИСУНОК

const PLASTER: Rgba = Rgba::opaque(0xE6B98A);
const PLASTER_SHADE: Rgba = Rgba::opaque(0xC08F66);
const BRICK: Rgba = Rgba::opaque(0xB86A52);
const BRICK_SHADE: Rgba = Rgba::opaque(0x934F3E);
const SLATE: Rgba = Rgba::opaque(0x4E6488);
const SLATE_LIGHT: Rgba = Rgba::opaque(0x6F89B2);
const TRIM: Rgba = Rgba::opaque(0xF6E8CC);
const DARK: Rgba = Rgba::opaque(0x3A2E36);
const WOOD: Rgba = Rgba::opaque(0x8E5A3A);
const WOOD_LIGHT: Rgba = Rgba::opaque(0xB07A4E);
const RED: Rgba = Rgba::opaque(0xD84A5A);
const GREEN: Rgba = Rgba::opaque(0x4FA07A);
const TEAL: Rgba = Rgba::opaque(0x3E9AA8);
const GOLD: Rgba = Rgba::opaque(0xF2C84A);
const SHELF: Rgba = Rgba::opaque(0x6B4434);

/// Конторка с лампой, витрина с пропажами и окна второго этажа.
const DESK: f64 = 168.0;
const CASE: (f64, f64, f64, f64) = (36.0, -66.0, 90.0, 42.0);
const UPPER: [(f64, f64, f64, f64); 2] = [(42.0, -104.0, 18.0, 20.0), (102.0, -104.0, 18.0, 20.0)];

fn house(pen: &mut Pen, air: &Air) {
    // Труба, крыша и второй этаж.
    smoke(pen, (132.0, -138.0), 0.1, air.age);
    pen.rect((127.0, -136.0, 10.0, 20.0), BRICK_SHADE);
    pen.rect((125.0, -138.0, 14.0, 4.0), TRIM);
    let roof = [
        (14.0, -112.0),
        (34.0, -130.0),
        (128.0, -130.0),
        (148.0, -112.0),
    ];
    pen.shape(&roof, SLATE);
    for (up, pull) in [(118.0, 6.5), (124.0, 13.0)] {
        pen.line((14.0 + pull, -up), (148.0 - pull, -up), 1.0, SLATE_LIGHT);
    }
    pen.rect((24.0, -113.0, 114.0, 41.0), BRICK);
    for row in 0..5 {
        let y = -106.0 + f64::from(row) * 8.0;
        pen.line((24.0, y), (138.0, y), 1.0, BRICK_SHADE);
        for i in 0..7 {
            let x = 30.0 + f64::from(i * 16 + row % 2 * 8);
            pen.line((x, y), (x, (y + 8.0).min(-72.0)), 1.0, BRICK_SHADE);
        }
    }
    pen.rect((20.0, -115.0, 122.0, 4.0), TRIM);
    sign(pen);
    // Нижний этаж во всю ширину.
    pen.rect((0.0, -72.0, 224.0, 72.0), PLASTER);
    pen.rect((0.0, -10.0, 224.0, 10.0), PLASTER_SHADE);
    pen.rect((-4.0, -75.0, 232.0, 5.0), TRIM);
    pen.rect((-4.0, -70.0, 232.0, 1.0), PLASTER_SHADE);
    shop_case(pen, air);
    // Дверь с колокольчиком.
    pen.rect((7.0, -38.0, 22.0, 38.0), TRIM);
    pen.rect((9.0, -36.0, 18.0, 36.0), TEAL);
    pen.rect((12.0, -32.0, 12.0, 12.0), Rgba::opaque(0xFFCF6E));
    pen.frame((12.0, -32.0, 12.0, 12.0), 1.0, DARK);
    pen.disk((23.0, -14.0), 1.5, GOLD);
    awning(pen);
}

/// Вывеска: лупа, а в ней — внимательный кошачий глаз.
fn sign(pen: &mut Pen) {
    let (x, y) = (81.0, -94.0);
    pen.line((x + 8.0, y + 8.0), (x + 15.0, y + 15.0), 4.0, DARK);
    pen.line((x + 9.0, y + 9.0), (x + 14.0, y + 14.0), 2.0, WOOD_LIGHT);
    pen.disk((x, y), 13.0, DARK);
    pen.disk((x, y), 11.0, TRIM);
    pen.disk((x, y), 7.0, GREEN);
    pen.shape(
        &[(x - 2.0, y), (x, y - 6.0), (x + 2.0, y), (x, y + 6.0)],
        DARK,
    );
    pen.rect((x + 2.0, y - 5.0, 2.0, 2.0), TRIM);
}

/// Полосатый навес над крыльцом.
fn awning(pen: &mut Pen) {
    for i in 0..8 {
        let x = 136.0 + f64::from(i) * 11.0;
        let ink = if i % 2 == 0 { RED } else { TRIM };
        let stripe = [
            (x + 2.0, -66.0),
            (x + 13.0, -66.0),
            (x + 11.0, -50.0),
            (x, -50.0),
        ];
        pen.shape(&stripe, ink);
        pen.disk((x + 5.5, -50.0), 5.5, ink);
    }
    pen.rect((137.0, -68.0, 91.0, 3.0), DARK);
}

/// Как нарисовать одну пропажу, которая стоит в этой точке полки.
type Thing = fn(&mut Pen, (f64, f64));

/// Витрина: две полки, и на них всё, что потеряли.
fn shop_case(pen: &mut Pen, air: &Air) {
    let (x, y, wide, tall) = CASE;
    pen.rect((x - 3.0, y - 3.0, wide + 6.0, tall + 6.0), TRIM);
    pen.rect(CASE, Rgba::opaque(0x5A4450));
    for shelf in [y + 21.0, y + tall - 2.0] {
        pen.rect((x, shelf, wide, 2.0), SHELF);
    }
    let things: [Thing; 5] = [slipper, umbrella, key, clock, kite];
    let places = [
        (x + 14.0, y + 21.0),
        (x + 46.0, y + 21.0),
        (x + 74.0, y + tall - 2.0),
        (x + 20.0, y + tall - 2.0),
        (x + 74.0, y + 21.0),
    ];
    for (i, (thing, at)) in things.into_iter().zip(places).enumerate() {
        // Зонтик забрал хозяин.
        let is_taken = air.is_done && i == 1;
        if i < air.grown && !is_taken {
            thing(pen, at);
        }
    }
}

/// Левый тапок.
fn slipper(pen: &mut Pen, (x, y): (f64, f64)) {
    pen.rect((x - 9.0, y - 3.0, 18.0, 3.0), Rgba::opaque(0xE8C8A0));
    pen.shape(&dome((x + 3.0, y - 2.0), 7.0, 7.0), RED);
    pen.disk((x + 4.0, y - 8.0), 2.0, TRIM);
}

fn umbrella(pen: &mut Pen, (x, y): (f64, f64)) {
    pen.line((x, y - 1.0), (x, y - 14.0), 1.0, TRIM);
    pen.shape(&dome((x, y - 9.0), 10.0, 8.0), GOLD);
    pen.shape(&dome((x, y - 9.0), 4.0, 8.0), RED);
    pen.line((x, y - 1.0), (x + 3.0, y - 1.0), 1.0, TRIM);
}

fn key(pen: &mut Pen, (x, y): (f64, f64)) {
    pen.disk((x - 6.0, y - 6.0), 5.0, GOLD);
    pen.disk((x - 6.0, y - 6.0), 2.0, Rgba::opaque(0x5A4450));
    pen.rect((x - 1.0, y - 7.0, 11.0, 2.0), GOLD);
    pen.rect((x + 5.0, y - 5.0, 2.0, 3.0), GOLD);
    pen.rect((x + 8.0, y - 5.0, 2.0, 3.0), GOLD);
}

fn clock(pen: &mut Pen, (x, y): (f64, f64)) {
    pen.disk((x, y - 7.0), 7.0, WOOD_LIGHT);
    pen.disk((x, y - 7.0), 5.0, TRIM);
    pen.line((x, y - 7.0), (x, y - 11.0), 1.0, DARK);
    pen.line((x, y - 7.0), (x + 3.0, y - 6.0), 1.0, DARK);
}

fn kite(pen: &mut Pen, (x, y): (f64, f64)) {
    let body = [
        (x, y - 17.0),
        (x + 7.0, y - 9.0),
        (x, y - 2.0),
        (x - 7.0, y - 9.0),
    ];
    pen.shape(&body, TEAL);
    pen.line((x, y - 17.0), (x, y - 2.0), 1.0, TRIM);
    pen.line((x - 7.0, y - 9.0), (x + 7.0, y - 9.0), 1.0, TRIM);
    pen.line((x, y - 2.0), (x + 8.0, y - 1.0), 1.0, RED);
}

fn windows(pen: &mut Pen, _: &Air, dark: f64) {
    for window in UPPER {
        lit_window(pen, window, dark);
    }
    // Витрина ночью подсвечена.
    let (x, y, wide, tall) = CASE;
    let light = Rgba::rgb(1.0, 0.8, 0.4).alpha(0.3 * dark);
    pen.rect((x, y, wide, tall), light);
}

fn porch(pen: &mut Pen, air: &Air) {
    lost_door(pen);
    // Конторка: на ней лампа и то, что Заплатка сегодня чинит.
    pen.rect((DESK - 12.0, -14.0, 24.0, 14.0), WOOD);
    pen.rect((DESK - 14.0, -16.0, 28.0, 3.0), WOOD_LIGHT);
    pen.frame((DESK - 9.0, -10.0, 18.0, 7.0), 1.0, SHELF);
    pen.rect(
        (DESK - 12.0, -19.0, 9.0, 3.0),
        if air.is_done { TEAL } else { RED },
    );
    pen.line((DESK + 6.0, -16.0), (DESK + 6.0, -27.0), 1.0, DARK);
    let shade = [
        (DESK, -25.0),
        (DESK + 3.0, -32.0),
        (DESK + 9.0, -32.0),
        (DESK + 12.0, -25.0),
    ];
    pen.shape(&shade, GREEN);
    pen.rect((DESK + 3.0, -17.0, 6.0, 1.0), DARK);
}

/// Чья-то дверь. Стоит и никуда не ведёт.
fn lost_door(pen: &mut Pen) {
    pen.rect((207.0, -34.0, 17.0, 34.0), DARK);
    pen.rect((208.0, -33.0, 15.0, 33.0), Rgba::opaque(0x5E7FC0));
    pen.frame((210.0, -30.0, 11.0, 11.0), 1.0, Rgba::opaque(0x3E5A94));
    pen.frame((210.0, -16.0, 11.0, 12.0), 1.0, Rgba::opaque(0x3E5A94));
    pen.disk((211.0, -17.0), 1.5, GOLD);
}

fn fire(pen: &mut Pen, air: &Air) {
    let warm = Rgba::opaque(0xFFD77E);
    let breath = sin(air.age * 2.0);
    pen.rect((DESK + 2.0, -25.0, 8.0, 2.0), warm);
    pen.shape(
        &[
            (DESK + 1.0, -24.0),
            (DESK + 11.0, -24.0),
            (DESK + 20.0, -15.0),
            (DESK - 8.0, -15.0),
        ],
        warm.alpha(0.3),
    );
    pen.disk((DESK + 6.0, -23.0), 11.0 + breath, warm.alpha(0.16));
}

/// Иголка, а за ней нитка.
fn needle(pen: &mut Pen, (x, y): (f64, f64)) {
    pen.line(
        (x + 1.0, y),
        (x + 6.0, y + 2.0),
        1.0,
        Rgba::opaque(0xE3E6EE),
    );
    pen.line((x + 1.0, y), (x - 4.0, y + 4.0), 1.0, RED);
    pen.line((x - 4.0, y + 4.0), (x + 2.0, y + 6.0), 1.0, RED);
}

fn dress(who: Voice, _: bool) -> (Look, Outfit) {
    // Заплатка трёхцветная, с бантиком, а Напёрсток чёрный с белой грудкой и в очках: он же всё записывает.
    let look = match who {
        Voice::First => Look(0x1106),
        _ => Look(0x3303),
    };
    (look, Outfit::of(Biome::City))
}
