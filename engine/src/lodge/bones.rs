//! Костяной край: раскопки. Профессор Косточкин всё знает точно, а Совочек всё находит случайно. Каждый день, когда к ним
//! заглядывают, на подмостках прибавляется ещё одна часть скелета.

use super::{
    art::{dome, Air, Craft, Scene},
    first as professor, second as scoop,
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
    names: ["Косточкин", "Совочек"],
    both: "Косточкин и Совочек",
    tones: [-5, 7],
    news:
        "Осторожно, раскопки! Профессор Косточкин и Совочек собирают чей-то скелет. Подойди к ним!",
    gift: "Профессор Косточкин дал тебе карту: всё вокруг раскопок теперь видно!",
    treat: "Совочек дал тебе зелье ящерицы: с ним ныряют в песок, как в воду!",
    talks: Talks {
        hello: &[
            professor("Осторожно, наука! Я профессор Косточкин, а это Совочек."),
            scoop("Мы собираем мурозавра! Он был огромный. Наверное.").with(Cheers),
            professor("Кости торчат прямо из обрывов. Копни — и ты учёный!"),
            scoop("А где из земли торчат рёбра, там пещера и целый скелет!"),
            professor("Держи карту. Крестик — раскоп. Второй крестик — я споткнулся."),
        ],
        letter: &[
            scoop("Профессор, тут было письмо! Теперь три кусочка."),
            professor("Два — в терминалах рядом. Над ними прыгает конверт."),
            scoop("А третий — в старой мастерской. Темно там, как в норе!").with(Gasps),
        ],
        whole: &[
            scoop("Письмо целое! Профессор, вам лучше сесть.").with(Cheers),
            professor("Я уже сижу. Погоди… А на чём это я сижу?!").with(Gasps),
        ],
        knock: &[
            professor("Тук, тук, ту-у-ук! По науке, это мурозавр виляет хвостом."),
            scoop("Он же из одних костей! Ему, наверно, щекотно.").with(Gasps),
            professor("Записывай: «Мурозавры боятся щекотки»."),
        ],
        solved: &[
            scoop("Профессор, это не мурозавр. Это котёнок!").with(Cheers),
            professor("А копали мы на спине у его мамы… Совочек, извинись!").with(Gasps),
            scoop("Простите! Мы всё закопаем обратно. И почешем!").with(Cheers),
        ],
        ready: &[
            scoop("Последняя косточка! Профессор, он же… с плавниками!").with(Gasps),
            professor("Рыбозавр! Самая большая рыба в науке!").with(Cheers),
            scoop("Держи склянку. Поплывёшь в песке, как рыбозавр!"),
        ],
        new_year: &[
            professor("С Новым годом! По науке, ему сегодня ноль лет."),
            scoop("Совсем маленький! Чур, его не копать.").with(Cheers),
        ],
        night: &[
            scoop("Профессор, по ночам скелет светится!").with(Gasps),
            professor("Это ты забыл в нём фонарик."),
            scoop("А-а. Тогда пусть не боится темноты."),
        ],
        chats: &[
            &[
                professor("Этой косточке миллион лет!"),
                scoop("И два дня. Мы же её позавчера нашли."),
                professor("Молодец, Совочек. Наука любит точность!").with(Cheers),
            ],
            &[
                scoop("Я выкопал яму, а в ней — ещё одна яма!").with(Cheers),
                professor("Двойная яма! Зарисуй, пока не сбежала."),
                scoop("Уже. Вот: в тетрадке дырка."),
            ],
            &[
                professor("Нежнее, Совочек! Как будто гладишь облако."),
                scoop("Апчхи!").with(Gasps),
                professor("Ну вот. Сдул триста лет истории."),
            ],
            &[
                scoop("А что ел мурозавр?"),
                professor("Судя по зубам — всё."),
                scoop("А судя по животу — мало. Там пусто!").with(Gasps),
            ],
            &[
                scoop("Песок в ушах, песок в чае, песок в тетрадке!"),
                professor("Это не песок. Это очень маленькие горы."),
                scoop("Тогда я только что выпил вершину!").with(Cheers),
            ],
        ],
        far: &[
            scoop("Козы пишут: «Мы нашли рог! Это мурозавр?»").with(Gasps),
            professor("По науке — рогозавр! Великое открытие!").with(Cheers),
            scoop("Профессор, тут приписка: «Ой, это рог дедушки. Верните»."),
            professor("Хм. Тогда держи флажок Костяного края. Он точно наш."),
        ],
        ..Talks::NONE
    },
    scene: Scene {
        house,
        windows,
        porch,
        fire,
        craft: Craft {
            who: Voice::Second,
            tool: trowel,
            is_steady: true,
        },
        dress,
        is_cold: None,
    },
};

// ---------------------------------------------------------------------- РИСУНОК

const CANVAS: Rgba = Rgba::opaque(0xE8D2A4);
const CANVAS_SHADE: Rgba = Rgba::opaque(0xBE9E6C);
const STRIPE: Rgba = Rgba::opaque(0xC8603E);
const STRIPE_SHADE: Rgba = Rgba::opaque(0x96442C);
const INSIDE: Rgba = Rgba::opaque(0x4A3428);
const WOOD: Rgba = Rgba::opaque(0x8E5E3A);
const WOOD_SHADE: Rgba = Rgba::opaque(0x5E3E28);
const BONE: Rgba = Rgba::opaque(0xF4EAD2);
const BONE_SHADE: Rgba = Rgba::opaque(0xB8A47E);
const ROPE: Rgba = Rgba::opaque(0xD8BC84);
const SAND: Rgba = Rgba::opaque(0xE2C07E);
const SAND_SHADE: Rgba = Rgba::opaque(0xB8925A);
const IRON: Rgba = Rgba::opaque(0x3A3640);
const IRON_LIGHT: Rgba = Rgba::opaque(0x5E5868);
const FLAME: Rgba = Rgba::opaque(0xFF8A2E);
const WARM: Rgba = Rgba::opaque(0xFFD77E);

const FIRE: f64 = 168.0;
/// Палатка: середина, половина и высота. И окошко в ней.
const TENT: (f64, f64, f64) = (48.0, 58.0, 84.0);
const FLAP: (f64, f64, f64, f64) = (64.0, -38.0, 16.0, 13.0);
/// Подмостки: столбы и перекладина, на ней висит скелет. Он глядит вправо, хребет на такой высоте.
const POSTS: [f64; 2] = [84.0, 220.0];
const BEAM: f64 = -122.0;
const SPINE: f64 = -92.0;

fn house(pen: &mut Pen, air: &Air) {
    scaffold(pen);
    let parts: [fn(&mut Pen); 5] = [spine, ribs, skull, fins, tail];
    for part in parts.into_iter().take(air.grown) {
        part(pen);
    }
    tent(pen, air);
}

fn scaffold(pen: &mut Pen) {
    for x in POSTS {
        pen.rect((x - 2.0, BEAM, 4.0, -BEAM), WOOD_SHADE);
        pen.line(
            (x, BEAM + 16.0),
            (x + 12.0 * (152.0 - x).signum(), BEAM + 2.0),
            2.0,
            WOOD_SHADE,
        );
    }
    pen.rect(
        (POSTS[0] - 8.0, BEAM - 3.0, POSTS[1] - POSTS[0] + 14.0, 4.0),
        WOOD,
    );
}

/// Кость в обводке, чтобы её было видно и на светлом небе.
fn bone(pen: &mut Pen, from: (f64, f64), to: (f64, f64), wide: f64) {
    pen.line(from, to, wide + 2.0, BONE_SHADE);
    pen.line(from, to, wide, BONE);
}

fn spine(pen: &mut Pen) {
    for x in [112.0, 148.0, 184.0] {
        pen.line((x, BEAM), (x, SPINE), 1.0, ROPE);
    }
    bone(pen, (108.0, SPINE), (188.0, SPINE), 3.0);
    for i in 0..10 {
        let x = 110.0 + f64::from(i) * 8.4;
        pen.disk((x, SPINE), 3.0, BONE);
        pen.disk((x, SPINE + 1.0), 1.0, BONE_SHADE);
    }
}

fn ribs(pen: &mut Pen) {
    // В середине они длиннее: бока у рыбы круглые.
    for (i, long) in [9.0, 14.0, 17.0, 18.0, 17.0, 14.0, 10.0]
        .into_iter()
        .enumerate()
    {
        let x = 122.0 + i as f64 * 9.0;
        bone(pen, (x, SPINE), (x - 5.0, SPINE + long), 1.5);
        bone(pen, (x, SPINE), (x - 5.0, SPINE - long * 0.75), 1.5);
    }
}

fn skull(pen: &mut Pen) {
    pen.line((202.0, BEAM), (202.0, SPINE - 10.0), 1.0, ROPE);
    let head = [
        (186.0, SPINE - 12.0),
        (198.0, SPINE - 14.0),
        (214.0, SPINE - 2.0),
        (212.0, SPINE + 2.0),
        (186.0, SPINE + 8.0),
    ];
    pen.shape(&head, BONE_SHADE);
    let face = [
        (187.0, SPINE - 11.0),
        (198.0, SPINE - 13.0),
        (212.0, SPINE - 2.0),
        (187.0, SPINE + 5.0),
    ];
    pen.shape(&face, BONE);
    // Нижняя челюсть отвисла от удивления.
    bone(pen, (188.0, SPINE + 9.0), (208.0, SPINE + 8.0), 2.0);
    for x in [196.0, 201.0, 206.0] {
        pen.rect((x, SPINE + 1.0, 2.0, 4.0), BONE);
    }
    pen.disk((199.0, SPINE - 5.0), 3.5, INSIDE);
    pen.disk((200.0, SPINE - 6.0), 1.0, BONE);
}

fn fins(pen: &mut Pen) {
    for i in 0..5 {
        let x = 140.0 + f64::from(i) * 7.0;
        let high = 18.0 + f64::from(4 - (i - 2) * (i - 2));
        bone(pen, (x, SPINE - 11.0), (x - 6.0, SPINE - high), 1.0);
    }
    for i in 0..3 {
        let x = 158.0 - f64::from(i) * 5.0;
        bone(pen, (x, SPINE + 16.0), (x - 9.0, SPINE + 25.0), 1.0);
    }
}

fn tail(pen: &mut Pen) {
    bone(pen, (108.0, SPINE), (100.0, SPINE), 2.0);
    for (x, y) in [(88.0, -14.0), (91.0, -7.0), (91.0, 7.0), (88.0, 14.0)] {
        bone(pen, (101.0, SPINE), (x, SPINE + y), 1.5);
    }
}

fn tent(pen: &mut Pen, air: &Air) {
    let (middle, half, tall) = TENT;
    let top = (middle, -tall);
    pen.shape(&[(middle - half, 0.0), top, (middle + half, 0.0)], CANVAS);
    pen.shape(
        &[(middle + 20.0, 0.0), top, (middle + half, 0.0)],
        CANVAS_SHADE,
    );
    for (from, to, ink) in [(-44.0, -30.0, STRIPE), (26.0, 40.0, STRIPE_SHADE)] {
        pen.shape(&[(middle + from, 0.0), top, (middle + to, 0.0)], ink);
    }
    // Вход: полы отогнуты.
    pen.shape(
        &[
            (middle - 20.0, 0.0),
            (middle - 6.0, -44.0),
            (middle + 8.0, 0.0),
        ],
        INSIDE,
    );
    pen.shape(
        &[
            (middle - 24.0, 0.0),
            (middle - 6.0, -46.0),
            (middle - 14.0, 0.0),
        ],
        CANVAS_SHADE,
    );
    pen.line((middle - half, 0.0), top, 2.0, WOOD_SHADE);
    pen.line((middle + half, 0.0), top, 2.0, WOOD_SHADE);
    for side in [-1.0, 1.0] {
        pen.line(
            (middle + side * 30.0, -41.0),
            (middle + side * (half + 2.0), -1.0),
            1.0,
            ROPE,
        );
    }
    // Флажок: на нём косточка.
    pen.rect((middle - 1.0, -tall - 18.0, 2.0, 20.0), WOOD_SHADE);
    let wave = sin(air.age * 2.6) * 1.5;
    let flag = [
        (middle + 1.0, -tall - 18.0),
        (middle + 21.0, -tall - 16.0 + wave),
        (middle + 21.0, -tall - 6.0 + wave),
        (middle + 1.0, -tall - 7.0),
    ];
    pen.shape(&flag, STRIPE);
    pen.line(
        (middle + 7.0, -tall - 10.0),
        (middle + 15.0, -tall - 13.0 + wave * 0.5),
        2.0,
        BONE,
    );
    smoke(pen, (FIRE, -34.0), 0.15, air.age);
}

fn windows(pen: &mut Pen, air: &Air, dark: f64) {
    lit_window(pen, FLAP, dark);
    // Скелет собран — внутри него забыли фонарик.
    if air.is_done {
        pen.disk((154.0, SPINE), 15.0, WARM.alpha(0.1 + 0.25 * dark));
        pen.disk((154.0, SPINE + 2.0), 4.0, WARM);
    }
}

fn porch(pen: &mut Pen, _: &Air) {
    // Костёр, над ним котелок с чаем.
    for (x, up) in [(-12.0, 4.0), (-7.0, 3.0), (3.0, 3.0), (8.0, 4.0)] {
        pen.rect((FIRE + x, -up, 5.0, up), SAND_SHADE);
    }
    pen.line((FIRE - 6.0, -2.0), (FIRE + 5.0, -5.0), 2.0, WOOD_SHADE);
    pen.line((FIRE + 6.0, -2.0), (FIRE - 5.0, -5.0), 2.0, WOOD_SHADE);
    pen.line((FIRE - 13.0, 0.0), (FIRE + 2.0, -30.0), 2.0, WOOD);
    pen.line((FIRE + 13.0, 0.0), (FIRE - 2.0, -30.0), 2.0, WOOD);
    pen.line((FIRE, -28.0), (FIRE, -20.0), 1.0, IRON_LIGHT);
    pen.rect((FIRE - 6.0, -19.0, 12.0, 8.0), IRON);
    pen.rect((FIRE - 7.0, -20.0, 14.0, 2.0), IRON_LIGHT);
    // Куча песка, а из неё торчит косточка.
    pen.shape(&dome((215.0, 0.0), 11.0, 8.0), SAND_SHADE);
    pen.shape(&dome((213.0, 0.0), 8.0, 7.0), SAND);
    bone(pen, (217.0, -5.0), (221.0, -14.0), 2.0);
    for x in [219.5, 222.5] {
        pen.disk((x, -15.0), 2.0, BONE);
    }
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
}

/// Совочек в лапке у Совочка, и с него сыплется песок.
fn trowel(pen: &mut Pen, (x, y): (f64, f64)) {
    pen.line((x, y), (x + 4.0, y + 4.0), 2.0, WOOD);
    pen.shape(
        &[(x + 3.0, y + 5.0), (x + 6.0, y + 2.0), (x + 9.0, y + 9.0)],
        IRON_LIGHT,
    );
    for (right, down) in [(8.0, 11.0), (5.0, 12.0)] {
        pen.rect((x + right, y + down, 1.0, 1.0), SAND);
    }
}

fn dress(who: Voice, _: bool) -> (Look, Outfit) {
    // Профессор пятнистый, в очках и с сумкой, а Совочек — с рюкзаком. Респираторы сняли: в них не поговоришь.
    let look = match who {
        Voice::First => Look(0x1300),
        _ => Look(0x002b),
    };
    let outfit = Outfit {
        respirator: false,
        ..Outfit::of(Biome::Bones)
    };
    (look, outfit)
}
