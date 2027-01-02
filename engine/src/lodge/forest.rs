//! Ёлочный лес: мастерская ёлочных игрушек. Дед Шишкин их делает и тут же забывает, сколько сделал, а Мишура украшает всё, что
//! не убежало. Каждый день, когда к ним заглядывают, на ёлке прибавляется шарик, а звезда ждёт гостя.

use super::{
    art::{Air, Craft, Scene},
    first as shishkin, second as tinsel,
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
    names: ["Дед Шишкин", "Мишура"],
    both: "Дед Шишкин и Мишура",
    tones: [-6, 6],
    news: "На ёлке огоньки, в окошке шарики! В мастерской игрушек хозяйничают Дед Шишкин и Мишура. Подойди к ним!",
    gift: "Дед Шишкин дал тебе карту: всё вокруг мастерской теперь видно!",
    treat: "Мишура дала тебе зелье белки: с ним лазают по ёлкам до самой макушки!",
    talks: Talks {
        hello: &[
            tinsel("Привет! Это мастерская ёлочных игрушек. Я Мишура!").with(Cheers),
            shishkin("А я Дед Шишкин. Было тут сто шариков… или сто один?"),
            tinsel("Под ёлками прячутся грибы, а белка меняет их на шишки!"),
            shishkin("Держи карту. Кружок — это ёлка. Остальное — тоже ёлки."),
        ],
        letter: &[
            shishkin("Было тут письмо. Куда ж я его дел? Ах да, в терминалы!"),
            tinsel("Два кусочка рядом: над ними прыгает конверт."),
            shishkin("А третий — в старой мастерской. Не в моей! В очень старой."),
            tinsel("Дедушка, твоя тоже очень старая.").with(Cheers),
        ],
        whole: &[
            tinsel("Письмо целое! Так тени — это чей-то сон? Тогда тс-с!").with(Gasps),
            shishkin("Сны надо беречь. Сделаю самый тихий шарик, без звона."),
        ],
        knock: &[
            shishkin("Тук, тук, ту-у-ук… Это дятел. У него ночная смена."),
            tinsel("А почему он стучит снизу?").with(Gasps),
            shishkin("Заработался. Продолбил ёлку насквозь!"),
        ],
        solved: &[
            tinsel("Дедушка, это не дятел! Это котёнок!").with(Cheers),
            shishkin("А я ему червячков носил… То-то он не брал.").with(Gasps),
        ],
        ready: &[
            tinsel("Пять шариков висят! А звезду у нас зажигает гость.").with(Cheers),
            shishkin("Вот она и горит. Сто лет такой красоты не видел. Или сто один?"),
            tinsel("Это тебе: будешь прыгать по ёлкам, как белка!"),
        ],
        new_year: &[
            tinsel("С Новым годом! Тут он каждый день, но сегодня — настоящий!").with(Cheers),
            shishkin("Сто лет делаю игрушки, а жду его, как маленький."),
        ],
        night: &[
            shishkin("Ночью огоньки шепчутся. Красный говорит: «Спи». Зелёный: «Спи»."),
            tinsel("А жёлтый?"),
            shishkin("А жёлтый уже спит."),
        ],
        chats: &[
            &[
                shishkin("Этот шарик я начал красить, когда был маленьким."),
                tinsel("Он же ещё не высох!").with(Gasps),
                shishkin("Я никогда не торопился."),
            ],
            &[
                tinsel("Я украсила пенёк, лопату и белку!").with(Cheers),
                shishkin("А ёлку?"),
                tinsel("Ой. Ёлку забыла!").with(Gasps),
            ],
            &[
                shishkin("Мишура, где мои очки?"),
                tinsel("На ёлке, дедушка. Между шариком и сосулькой."),
                shishkin("А я гляжу: чего это ёлка на меня уставилась?").with(Gasps),
            ],
            &[
                tinsel("Я вся в блёстках! Как их смыть?"),
                shishkin("Никак. Я в них с прошлого века."),
            ],
            &[
                shishkin("Посадишь шишку — вырастет ёлка. А если шарик посадить?"),
                tinsel("Вырастет Новый год!").with(Cheers),
                shishkin("Тогда копай ямку побольше."),
            ],
        ],
        far: &[
            shishkin("От маяка: «Сто лет мигаю одной лампочкой. Хочу разноцветную»."),
            tinsel("Пошлём ему гирлянду! И блёсток, целый мешок!").with(Cheers),
            shishkin("Вот флажок Ёлочного леса. Или ёлочка? Нет, флажок."),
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
            tool: bauble,
            is_steady: true,
        },
        dress,
        is_cold: None,
    },
};

// ---------------------------------------------------------------------- РИСУНОК

const LOG: Rgba = Rgba::opaque(0x8A5E40);
const LOG_LIGHT: Rgba = Rgba::opaque(0xA87850);
const LOG_SHADE: Rgba = Rgba::opaque(0x5E3E2A);
const MOSS: Rgba = Rgba::opaque(0x4E8A3E);
const MOSS_LIGHT: Rgba = Rgba::opaque(0x86B65A);
const MOSS_SHADE: Rgba = Rgba::opaque(0x2E5A30);
const FIR: Rgba = Rgba::opaque(0x2F7A4E);
const FIR_LIGHT: Rgba = Rgba::opaque(0x52A36A);
const FIR_SHADE: Rgba = Rgba::opaque(0x1E5638);
const SNOW: Rgba = Rgba::opaque(0xF2F6FB);
const GOLD: Rgba = Rgba::opaque(0xFFD75E);
const WIRE: Rgba = Rgba::opaque(0x2E2A33);
const LAMPS: [Rgba; 4] = [
    Rgba::opaque(0xFF5A52),
    Rgba::opaque(0xFFE14D),
    Rgba::opaque(0x5BE07A),
    Rgba::opaque(0x6FB8FF),
];
const BALLS: [Rgba; 5] = [
    Rgba::opaque(0xE0483E),
    Rgba::opaque(0xF2C84A),
    Rgba::opaque(0x4D9BFF),
    Rgba::opaque(0xF27FA6),
    Rgba::opaque(0xC78CF0),
];

/// Середина ёлки, её макушка и окно-витрина.
const TREE: f64 = 168.0;
const TOP: f64 = -62.0;
const WINDOW: (f64, f64, f64, f64) = (50.0, -52.0, 56.0, 30.0);
/// Где висят шарики: от середины ёлки и вверх от земли. И огоньки гирлянды.
const HANGS: [(f64, f64); 5] = [
    (-7.0, 22.0),
    (8.0, 20.0),
    (1.0, 33.0),
    (-9.0, 11.0),
    (4.0, 46.0),
];
const TWINKLES: [(f64, f64); 7] = [
    (-11.0, 15.0),
    (-3.0, 13.0),
    (6.0, 12.0),
    (-6.0, 30.0),
    (4.0, 27.0),
    (-3.0, 42.0),
    (10.0, 10.0),
];

fn house(pen: &mut Pen, air: &Air) {
    smoke(pen, (104.0, -130.0), 0.0, air.age);
    pen.rect((98.0, -128.0, 12.0, 30.0), LOG_SHADE);
    pen.rect((96.0, -131.0, 16.0, 4.0), SNOW);
    // Бревенчатые стены под мшистой крышей.
    pen.rect((4.0, -66.0, 136.0, 66.0), LOG);
    for row in 0..8 {
        let y = -66.0 + f64::from(row) * 8.5;
        pen.rect((4.0, y, 136.0, 2.0), LOG_LIGHT);
        pen.rect((4.0, y + 7.0, 136.0, 1.0), LOG_SHADE);
        for x in [4.0, 140.0] {
            pen.disk((x, y + 4.0), 4.0, LOG_SHADE);
            pen.disk((x, y + 4.0), 2.5, LOG_LIGHT);
        }
    }
    let roof = [
        (-10.0, -60.0),
        (30.0, -112.0),
        (114.0, -112.0),
        (154.0, -60.0),
    ];
    pen.shape(&roof, MOSS);
    for (i, ink) in (0..9).zip([MOSS_SHADE, MOSS_LIGHT].into_iter().cycle()) {
        let x = 2.0 + f64::from(i) * 17.0;
        pen.disk((x, -62.0), 7.0, MOSS_SHADE);
        pen.disk((x + 2.0, -66.0), 5.0, ink);
    }
    for (x, y) in [
        (40.0, -100.0),
        (70.0, -92.0),
        (98.0, -102.0),
        (118.0, -84.0),
        (24.0, -82.0),
    ] {
        pen.rect((x, y, 10.0, 3.0), MOSS_LIGHT);
        pen.rect((x + 3.0, y + 4.0, 12.0, 2.0), MOSS_SHADE);
    }
    pen.rect((28.0, -114.0, 88.0, 4.0), SNOW);
    door(pen);
    garland(pen);
}

/// Дверь, а на ней венок.
fn door(pen: &mut Pen) {
    pen.rect((9.0, -40.0, 24.0, 40.0), LOG_SHADE);
    pen.rect((11.0, -38.0, 20.0, 38.0), Rgba::opaque(0xB04A3E));
    pen.line((21.0, -38.0), (21.0, 0.0), 1.0, Rgba::opaque(0x7E3228));
    pen.disk((21.0, -27.0), 7.0, FIR);
    pen.disk((21.0, -27.0), 3.5, Rgba::opaque(0xB04A3E));
    pen.disk((21.0, -21.0), 2.0, GOLD);
    pen.disk((28.0, -14.0), 1.5, GOLD);
}

/// Провод с лампочками от крыши до правого края. Сами огоньки — в [`fire`].
fn garland(pen: &mut Pen) {
    let points: [(f64, f64); 13] = core::array::from_fn(|i| lamp(i as f64 / 12.0));
    pen.path(&points, 1.0, WIRE);
    pen.rect((221.0, -76.0, 3.0, 76.0), LOG_SHADE);
}

fn lamp(share: f64) -> (f64, f64) {
    let wave = sin(share * core::f64::consts::PI * 3.0).abs();
    (-4.0 + 226.0 * share, -60.0 - 14.0 * share + 9.0 * wave)
}

fn windows(pen: &mut Pen, _: &Air, dark: f64) {
    lit_window(pen, WINDOW, dark);
    // За стеклом сохнут игрушки.
    let (x, y, ..) = WINDOW;
    for (i, ink) in BALLS.into_iter().enumerate() {
        let (x, long) = (x + 8.0 + i as f64 * 10.0, 7.0 + (i * 5 % 9) as f64);
        pen.line((x, y + 2.0), (x, y + long), 1.0, WIRE);
        pen.disk((x, y + long + 3.0), 3.5, ink);
    }
}

fn porch(pen: &mut Pen, air: &Air) {
    // Ёлка в кадке, снизу вверх.
    pen.shape(
        &[
            (TREE - 7.0, -8.0),
            (TREE + 7.0, -8.0),
            (TREE + 5.0, 0.0),
            (TREE - 5.0, 0.0),
        ],
        LOG_LIGHT,
    );
    for (low, top, half) in [(-7.0, -32.0, 15.0), (-21.0, -45.0, 12.0), (-34.0, TOP, 9.0)] {
        pen.shape(
            &[(TREE - half, low), (TREE + half, low), (TREE, top)],
            FIR_SHADE,
        );
        pen.shape(
            &[
                (TREE - half + 2.0, low - 1.0),
                (TREE + half - 5.0, low - 1.0),
                (TREE - 1.0, top + 2.0),
            ],
            FIR,
        );
        pen.line(
            (TREE - half + 3.0, low - 2.0),
            (TREE - 2.0, top + 6.0),
            1.0,
            FIR_LIGHT,
        );
    }
    for (&(x, up), ink) in HANGS.iter().zip(BALLS).take(air.grown) {
        pen.disk((TREE + x, -up), 3.0, ink);
        pen.rect((TREE + x - 2.0, -up - 2.0, 1.0, 1.0), SNOW);
        pen.rect((TREE + x - 0.5, -up - 4.0, 1.0, 1.0), GOLD);
    }
    if !air.is_done {
        star(pen, Rgba::opaque(0x9A8A5E));
    }
    bench(pen);
}

/// Звезда на макушке.
fn star(pen: &mut Pen, ink: Rgba) {
    let (x, y) = (TREE, TOP - 3.0);
    pen.shape(&[(x - 2.5, y), (x, y - 7.0), (x + 2.5, y)], ink);
    pen.shape(&[(x - 7.0, y - 2.0), (x + 7.0, y - 2.0), (x, y + 2.5)], ink);
    pen.shape(
        &[(x - 4.0, y + 5.0), (x - 2.0, y - 1.0), (x + 2.0, y + 1.0)],
        ink,
    );
    pen.shape(
        &[(x + 4.0, y + 5.0), (x + 2.0, y - 1.0), (x - 2.0, y + 1.0)],
        ink,
    );
}

/// Верстак с красками и коробка готовых шариков.
fn bench(pen: &mut Pen) {
    pen.rect((207.0, -13.0, 17.0, 3.0), LOG_LIGHT);
    pen.rect((208.0, -10.0, 2.0, 10.0), LOG_SHADE);
    pen.rect((221.0, -10.0, 2.0, 10.0), LOG_SHADE);
    for (x, ink) in [(209.0, BALLS[0]), (214.0, BALLS[1]), (219.0, BALLS[2])] {
        pen.rect((x, -17.0, 4.0, 4.0), SNOW);
        pen.rect((x, -18.0, 4.0, 2.0), ink);
    }
    pen.rect((211.0, -6.0, 9.0, 6.0), Rgba::opaque(0xD8A868));
    pen.disk((213.0, -7.0), 2.0, BALLS[3]);
    pen.disk((218.0, -7.0), 2.0, BALLS[4]);
}

fn fire(pen: &mut Pen, air: &Air) {
    // Огоньки перемигиваются, а с «Меньше глитча» горят ровно.
    let bright = |i: usize| {
        let is_lit = air.calm || (air.age * 1.6) as usize % 2 == i % 2;
        if is_lit {
            1.0
        } else {
            0.35
        }
    };
    for i in 0..19 {
        let ink = LAMPS[i % LAMPS.len()];
        let (x, y) = lamp((i as f64 + 0.5) / 19.0);
        pen.disk((x, y + 2.0), 4.5, ink.alpha(0.2 * bright(i)));
        pen.disk((x, y + 2.0), 1.8, ink.alpha(0.3 + 0.7 * bright(i)));
    }
    for (i, &(x, up)) in TWINKLES.iter().enumerate() {
        let ink = LAMPS[i % LAMPS.len()];
        pen.disk((TREE + x, -up), 3.5, ink.alpha(0.25 * bright(i)));
        pen.disk((TREE + x, -up), 1.2, ink.alpha(0.3 + 0.7 * bright(i)));
    }
    if air.is_done {
        let beat = sin(air.age * 2.0);
        pen.disk((TREE, TOP - 4.0), 16.0 + beat, GOLD.alpha(0.16));
        pen.disk((TREE, TOP - 4.0), 10.0, GOLD.alpha(0.25));
        star(pen, GOLD);
    }
}

/// Шарик на кисточке: красят его с изнанки.
fn bauble(pen: &mut Pen, (x, y): (f64, f64)) {
    pen.line((x - 1.0, y + 3.0), (x + 5.0, y - 3.0), 1.0, LOG_LIGHT);
    pen.disk((x + 6.0, y - 4.0), 3.0, BALLS[0]);
    pen.rect((x + 5.0, y - 6.0, 1.0, 1.0), SNOW);
}

fn dress(who: Voice, _: bool) -> (Look, Outfit) {
    // Дед седой, вислоухий и с сумкой, а очки его на ёлке. Мишура розовая, с бантиком.
    let look = match who {
        Voice::First => Look(0x1034),
        _ => Look(0x312d),
    };
    (look, Outfit::of(Biome::Forest))
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::lodge::GROWS;

    /// Сверху вниз веток всё больше, а шарики висят на них, а не в воздухе.
    #[test]
    fn every_ball_hangs_on_the_tree() {
        assert_eq!(HANGS.len(), usize::from(GROWS));
        for (x, up) in HANGS.into_iter().chain(TWINKLES) {
            assert!(up > 7.0 && -up > TOP, "{up}");
            let half = match up {
                up if up < 32.0 => 15.0 * (1.0 - (up - 7.0) / 25.0),
                _ => 0.0,
            };
            let middle = if (21.0..45.0).contains(&up) {
                12.0 * (1.0 - (up - 21.0) / 24.0)
            } else {
                0.0
            };
            let high = if up > 34.0 {
                9.0 * (1.0 - (up - 34.0) / 28.0)
            } else {
                0.0
            };
            assert!(x.abs() <= half.max(middle).max(high) + 1.5, "{x} {up}");
        }
    }

    /// Шарики и огоньки друг друга не закрывают.
    #[test]
    fn lights_and_balls_do_not_meet() {
        for (x, up) in HANGS {
            for (other, high) in TWINKLES {
                let gap = (x - other).abs().max((up - high).abs());
                assert!(gap >= 3.0, "{x} {up} и {other} {high}");
            }
        }
    }
}
