//! Вещи у станций: ящик с оранжевой лентой, следы лап, труба под крыльцом, сумка на крюке, ленточки Ивы. В Godot у
//! половины станций стояла одна и та же табличка или телескоп, и слова «открой ящик» вели к табличке.
//!
//! Начало координат — середина клетки станции, земля на восемь точек ниже.

use super::{
    picture::blinks,
    props::{crate_at, telescope, Prop},
    sketch::{Pen, GLASS, INK, PAPER, STONE, STONE_DARK, WOOD, WOOD_DARK},
    Station,
};
use crate::{
    catalog::Rgba,
    knock::halo,
    math::{sin, Vec2},
};
use core::f64::consts::{PI, TAU};

const AMBER: Rgba = Rgba::opaque(0xFFD178);
const LIGHT: Rgba = Rgba::opaque(0x88E4D1);
const RED: Rgba = Rgba::opaque(0xD0574E);
const ORANGE: Rgba = Rgba::opaque(0xFF9A4D);
/// Ленточки того же цвета, что и бантик Ивы.
const LACE: Rgba = Rgba::opaque(0xE03A5A);
const IRON: Rgba = Rgba::opaque(0x6E6878);
const IRON_LIGHT: Rgba = Rgba::opaque(0x928C9C);
const TIN: Rgba = Rgba::opaque(0x8A8F98);
const TIN_DARK: Rgba = Rgba::opaque(0x6B7079);
const BAG: Rgba = Rgba::opaque(0x8E623E);
const FLAP: Rgba = Rgba::opaque(0xB08258);
const PARCEL: Rgba = Rgba::opaque(0xA47657);
const COPPER: Rgba = Rgba::opaque(0xD07A4A);
const COAL: Rgba = Rgba::opaque(0x25222A);
const WATER: Rgba = Rgba::opaque(0x3F6F86);
const GLINT: Rgba = Rgba::opaque(0x7FB4C6);
/// Лампа, которая не горит, и след на снегу.
const DARK: Rgba = Rgba::opaque(0x3A2B30);
const PRINT: Rgba = Rgba::opaque(0x7D93A8);

/// Нарисовать вещь этой станции. `false` — своей у неё нет, хватит метки из Godot.
pub(super) fn draw(pen: &mut Pen, prop: &Prop) -> bool {
    use Station::*;
    let is_done = prop.found.contains(&prop.station);
    let lit = blinks(prop.age);
    match prop.station {
        Puddle => puddle(pen, lit),
        Vine => hook(pen, is_done),
        Loft => loft(pen, is_done),
        Card => satchel(pen, (0.0, 2.0), !is_done),
        Probe => {
            let power = if is_done || lit { AMBER } else { DARK };
            let broken = if is_done { RED } else { DARK };
            console(pen, &[power, broken, broken]);
        }
        Glass => parcels(pen, is_done),
        Forge => bench(pen, is_done),
        Call => beacon(pen, is_done && lit),
        Crew => receiver(pen),
        Fault => pictures(pen),
        Manifest => stores(pen, is_done),
        Sled => hitch(pen, is_done),
        Bridge => barrier(pen, is_done),
        Drain => valve(pen, is_done),
        Coal | Lens => load(pen, prop.station, is_done),
        Unload => {
            if !is_done {
                pallet(pen);
            } else if !prop.found.contains(&Hull) {
                marked_crate(pen, (-8.0, 4.0), Coal);
                marked_crate(pen, (8.0, 4.0), Lens);
            }
        }
        Kit => kits(pen),
        Hull => hold(pen, is_done),
        Shield => shield(pen, is_done),
        Trial => {
            console(pen, &[]);
            pen.disk((0.0, -3.0), 3.0, Rgba::opaque(0x9A6AD8));
        }
        // Отсюда смотрят вдаль.
        West | East | Stair | Ridge => telescope(pen),
        Crate => ribbon_crate(pen, is_done),
        Prints => prints(pen),
        Iva => map(pen),
        Pipe => pipe(pen, lit && !is_done),
        Cross1 => ribbon(pen, prop.age, 1),
        Cross2 => ribbon(pen, prop.age, 2),
        Drift => hatch(pen, is_done, prop.found.contains(&Lid)),
        Wick => wick(pen, is_done, prop.age),
        Bell => bell(pen, prop.age),
        _ => return false,
    }
    true
}

// ---------------------------------------------------------------------- ГЛАВА 1

/// Лужа у дороги, в ней мигает огонёк из Снега. Ниже восьми точек всё закрывает земля.
fn puddle(pen: &mut Pen, lit: bool) {
    pen.rect((-14.0, 6.0, 28.0, 2.0), WATER);
    pen.rect((-10.0, 5.0, 20.0, 1.0), WATER);
    pen.rect((-9.0, 6.0, 5.0, 1.0), GLINT);
    pen.rect((5.0, 7.0, 5.0, 1.0), GLINT);
    if lit {
        pen.rect((-3.0, 5.0, 7.0, 2.0), Rgba::WHITE);
    }
}

/// Почтовая сумка: середина и торчит ли из неё открытка.
fn satchel(pen: &mut Pen, (x, y): (f64, f64), has_card: bool) {
    pen.line((x - 5.0, y - 2.0), (x, y - 6.0), 1.0, INK);
    pen.line((x + 5.0, y - 2.0), (x, y - 6.0), 1.0, INK);
    if has_card {
        pen.rect((x - 3.0, y - 7.0, 7.0, 6.0), PAPER);
        pen.rect((x + 1.0, y - 6.0, 2.0, 2.0), RED);
    }
    pen.rect((x - 6.0, y - 3.0, 12.0, 9.0), BAG);
    pen.rect((x - 6.0, y - 3.0, 12.0, 4.0), FLAP);
    pen.rect((x - 1.0, y, 2.0, 2.0), AMBER);
    pen.frame((x - 6.0, y - 3.0, 12.0, 9.0), 1.0, INK);
}

/// Крюк на столбике. Сумка висит на нём, пока её не сняли. Стоит он левее метки: на ней самой гуляет Звёздочка.
fn hook(pen: &mut Pen, is_taken: bool) {
    pen.rect((-12.0, -19.0, 2.0, 27.0), WOOD_DARK);
    pen.rect((-22.0, -19.0, 11.0, 2.0), WOOD_DARK);
    pen.line((-21.0, -17.0), (-21.0, -14.0), 1.0, INK);
    if !is_taken {
        satchel(pen, (-21.0, -8.0), false);
    }
}

/// Пол кладовой: провалился, а починили — снова целый. Сумка ждёт наверху, на верёвке.
fn loft(pen: &mut Pen, is_mended: bool) {
    for x in [-14.0, 12.0] {
        pen.rect((x, 3.0, 2.0, 5.0), WOOD_DARK);
    }
    if is_mended {
        pen.rect((-16.0, 0.0, 32.0, 3.0), WOOD);
        for x in [-6.0, 4.0] {
            pen.rect((x, 0.0, 1.0, 3.0), WOOD_DARK);
        }
        return;
    }
    let left = [(-16.0, 0.0), (-5.0, 0.0), (-8.0, 3.0), (-16.0, 3.0)];
    let right = [(16.0, 0.0), (6.0, 0.0), (9.0, 3.0), (16.0, 3.0)];
    pen.shape(&left, WOOD);
    pen.shape(&right, WOOD);
    pen.line((-4.0, 5.0), (3.0, 7.0), 2.0, WOOD);
    pen.line((0.0, -27.0), (0.0, -20.0), 1.0, INK);
    satchel(pen, (0.0, -14.0), false);
}

// ---------------------------------------------------------------------- ГЛАВА 2

/// Пульт на двух ножках и его лампы.
fn console(pen: &mut Pen, lamps: &[Rgba]) {
    pen.rect((-8.0, 2.0, 3.0, 6.0), INK);
    pen.rect((5.0, 2.0, 3.0, 6.0), INK);
    pen.rect((-10.0, -8.0, 20.0, 10.0), IRON);
    pen.rect((-10.0, -8.0, 20.0, 2.0), IRON_LIGHT);
    pen.frame((-10.0, -8.0, 20.0, 10.0), 1.0, INK);
    for (x, &lamp) in [-7.0, -2.0, 3.0].into_iter().zip(lamps) {
        pen.rect((x, -4.0, 4.0, 4.0), INK);
        pen.rect((x + 1.0, -3.0, 2.0, 2.0), lamp);
    }
}

/// Три посылки: перо, бокал и лапа. Стекло было в средней, и её открыли.
fn parcels(pen: &mut Pen, is_open: bool) {
    for x in [-14.0, -4.0, 6.0] {
        pen.rect((x, -1.0, 9.0, 9.0), PARCEL);
        pen.frame((x, -1.0, 9.0, 9.0), 1.0, INK);
        pen.rect((x + 2.0, 1.0, 5.0, 5.0), PAPER);
    }
    pen.line((-11.0, 5.0), (-8.0, 2.0), 1.0, INK);
    pen.rect((9.0, 3.0, 3.0, 2.0), INK);
    pen.rect((8.0, 1.0, 1.0, 1.0), INK);
    pen.rect((10.0, 1.0, 1.0, 1.0), INK);
    pen.rect((12.0, 1.0, 1.0, 1.0), INK);
    if is_open {
        pen.rect((-3.0, -1.0, 7.0, 3.0), INK);
        pen.line((-4.0, -1.0), (-7.0, -5.0), 2.0, PARCEL);
    } else {
        pen.rect((-1.0, 2.0, 3.0, 2.0), GLASS);
        pen.rect((0.0, 4.0, 1.0, 2.0), INK);
    }
}

/// Верстак с рамой зеркала. Стекло встаёт в неё, когда зеркало готово.
fn bench(pen: &mut Pen, is_ready: bool) {
    pen.rect((-10.0, 2.0, 2.0, 6.0), WOOD_DARK);
    pen.rect((8.0, 2.0, 2.0, 6.0), WOOD_DARK);
    pen.rect((-12.0, -1.0, 24.0, 3.0), WOOD);
    let pane = if is_ready { GLASS } else { DARK };
    pen.rect((-6.0, -13.0, 9.0, 12.0), pane);
    if is_ready {
        pen.line((-4.0, -4.0), (0.0, -10.0), 1.0, Rgba::WHITE);
    }
    pen.frame((-6.0, -13.0, 9.0, 12.0), 2.0, WOOD_DARK);
    pen.rect((6.0, -3.0, 5.0, 2.0), COPPER);
    pen.rect((7.0, -5.0, 4.0, 2.0), COPPER);
}

/// Фонарь почты: им и говорят со Снегом. Стоит он левее метки: на ней самой ждёт Рыжик.
fn beacon(pen: &mut Pen, lit: bool) {
    pen.rect((-21.0, -9.0, 3.0, 17.0), WOOD_DARK);
    pen.rect((-26.0, -20.0, 13.0, 11.0), INK);
    pen.rect((-27.0, -22.0, 15.0, 2.0), IRON);
    let glass = if lit { AMBER } else { Rgba::opaque(0x5B7385) };
    pen.rect((-24.0, -18.0, 9.0, 7.0), glass);
}

/// Приёмник на ножке, из которого ползёт лента: на ней хвост большой и два маленьких. Поднят он выше луча мастерской, а
/// правее метки его закрыли бы её зеркала.
fn receiver(pen: &mut Pen) {
    pen.rect((-18.0, -8.0, 3.0, 16.0), WOOD_DARK);
    pen.rect((-24.0, -18.0, 14.0, 10.0), IRON);
    pen.frame((-24.0, -18.0, 14.0, 10.0), 1.0, INK);
    pen.disk((-17.0, -22.0), 4.0, PAPER);
    pen.disk((-17.0, -22.0), 1.5, INK);
    pen.rect((-10.0, -16.0, 13.0, 6.0), PAPER);
    for (x, tall) in [(-8.0, 4.0), (-4.0, 2.0), (0.0, 2.0)] {
        pen.rect((x, -11.0 - tall, 1.0, tall), INK);
        pen.rect((x, -11.0 - tall, 2.0, 1.0), INK);
    }
}

/// Две картинки от котиков: печка без огня и маяк с трещиной.
fn pictures(pen: &mut Pen) {
    pen.rect((-1.0, -6.0, 2.0, 14.0), WOOD_DARK);
    for x in [-15.0, 2.0] {
        pen.rect((x, -18.0, 13.0, 13.0), PAPER);
        pen.frame((x, -18.0, 13.0, 13.0), 1.0, INK);
    }
    pen.rect((-9.0, -16.0, 2.0, 4.0), INK);
    pen.rect((-12.0, -12.0, 8.0, 6.0), Rgba::opaque(0x8A6A5C));
    pen.rect((-10.0, -10.0, 4.0, 3.0), INK);
    pen.rect((7.0, -13.0, 3.0, 7.0), RED);
    pen.rect((7.0, -11.0, 3.0, 2.0), Rgba::WHITE);
    pen.rect((6.0, -16.0, 5.0, 3.0), GLASS);
    pen.line((7.0, -16.0), (10.0, -13.0), 1.0, INK);
}

/// Ящики склада. Приняли заказ — на верхнем листок.
fn stores(pen: &mut Pen, has_order: bool) {
    for place in [(-8.0, 4.0), (8.0, 4.0), (0.0, -7.0)] {
        crate_at(pen, place);
    }
    if has_order {
        pen.rect((-3.0, -13.0, 7.0, 7.0), PAPER);
        pen.rect((-2.0, -11.0, 5.0, 1.0), INK);
        pen.rect((-2.0, -9.0, 3.0, 1.0), INK);
    }
}

// ---------------------------------------------------------------------- ГЛАВА 3

/// Столбик, к которому привязаны сани: их самих рисуют там, где они сейчас.
fn hitch(pen: &mut Pen, is_free: bool) {
    pen.rect((-19.0, -3.0, 3.0, 11.0), WOOD_DARK);
    if is_free {
        pen.line((-17.0, -1.0), (-14.0, 7.0), 1.0, PAPER);
    } else {
        pen.line((-17.0, -1.0), (-12.0, 3.0), 1.0, PAPER);
    }
}

/// Дальше ямы: дорогу перегородили полосатой доской, пока через них нет моста.
fn barrier(pen: &mut Pen, is_open: bool) {
    if is_open {
        return;
    }
    pen.rect((-11.0, -4.0, 2.0, 12.0), WOOD_DARK);
    pen.rect((9.0, -4.0, 2.0, 12.0), WOOD_DARK);
    pen.rect((-14.0, -9.0, 28.0, 6.0), PAPER);
    for x in [-12.0, -4.0, 4.0] {
        let stripe = [(x, -3.0), (x + 4.0, -9.0), (x + 8.0, -9.0), (x + 4.0, -3.0)];
        pen.shape(&stripe, RED);
    }
    pen.frame((-14.0, -9.0, 28.0, 6.0), 1.0, INK);
}

/// Труба с красным вентилем. Пока он закрыт, под ней стоит вода.
fn valve(pen: &mut Pen, is_open: bool) {
    pen.rect((-16.0, 1.0, 32.0, 5.0), STONE_DARK);
    pen.rect((-16.0, 1.0, 32.0, 1.0), STONE);
    for x in [-16.0, 13.0] {
        pen.rect((x, 0.0, 3.0, 7.0), STONE);
    }
    pen.rect((-2.0, -6.0, 4.0, 8.0), STONE_DARK);
    pen.arc((0.0, -9.0), 5.0, (0.0, TAU), 14, 2.0, RED);
    pen.line((-5.0, -9.0), (5.0, -9.0), 1.0, RED);
    pen.line((0.0, -14.0), (0.0, -4.0), 1.0, RED);
    if !is_open {
        pen.rect((-18.0, 6.0, 36.0, 3.0), WATER);
        pen.rect((-12.0, 7.0, 6.0, 1.0), GLINT);
        pen.rect((5.0, 7.0, 7.0, 1.0), GLINT);
    }
}

/// Ящик, по которому видно, что в нём: уголь насыпан горкой, а линза блестит на боку.
pub(super) fn marked_crate(pen: &mut Pen, (x, y): (f64, f64), what: Station) {
    if what == Station::Coal {
        for (dx, dy) in [(-4.0, -7.0), (4.0, -7.0), (0.0, -9.0)] {
            pen.disk((x + dx, y + dy), 3.0, COAL);
        }
    }
    crate_at(pen, (x, y));
    if what == Station::Lens {
        pen.disk((x, y - 1.0), 4.0, INK);
        pen.disk((x, y - 1.0), 3.0, GLASS);
        pen.rect((x - 1.0, y - 3.0, 1.0, 2.0), Rgba::WHITE);
    }
}

fn load(pen: &mut Pen, what: Station, is_gone: bool) {
    if !is_gone {
        marked_crate(pen, (0.0, 4.0), what);
    }
}

fn pallet(pen: &mut Pen) {
    pen.rect((-13.0, 4.0, 26.0, 2.0), WOOD);
    for x in [-12.0, -1.0, 10.0] {
        pen.rect((x, 6.0, 2.0, 2.0), WOOD_DARK);
    }
}

/// Два набора в дорогу: доски складного моста и фонарь.
fn kits(pen: &mut Pen) {
    crate_at(pen, (-9.0, 4.0));
    for (step, y) in (0..).zip([-5.0, -7.0, -9.0]) {
        let short = f64::from(step);
        pen.rect((-16.0 + short, y, 14.0 - 2.0 * short, 1.0), WOOD);
    }
    crate_at(pen, (9.0, 4.0));
    pen.rect((7.0, -10.0, 5.0, 7.0), INK);
    pen.rect((8.0, -8.0, 3.0, 4.0), AMBER);
}

/// Груз у люка. Погрузили — его там больше нет.
fn hold(pen: &mut Pen, is_loaded: bool) {
    if !is_loaded {
        marked_crate(pen, (-8.0, 4.0), Station::Coal);
        marked_crate(pen, (8.0, 4.0), Station::Lens);
    }
}

// ---------------------------------------------------------------------- ГЛАВА 4

/// Пульт щита, а над ним — сам щит: включили, и он светится.
fn shield(pen: &mut Pen, is_on: bool) {
    let dome = if is_on { LIGHT } else { STONE_DARK };
    pen.arc((0.0, -9.0), 9.0, (PI, TAU), 14, 2.0, dome);
    let lamp = if is_on { LIGHT } else { DARK };
    let hole = if is_on { RED } else { DARK };
    console(pen, &[lamp, hole, hole]);
}

// ---------------------------------------------------------------------- ГЛАВА 5

/// Ящик с оранжевой лентой: пока закрыт — с бантиком, а открыли — крышка рядом.
fn ribbon_crate(pen: &mut Pen, is_open: bool) {
    let box_ = (-8.0, -3.0, 16.0, 11.0);
    pen.rect(box_, WOOD);
    pen.rect((-1.0, -3.0, 3.0, 11.0), ORANGE);
    if is_open {
        pen.rect((-7.0, -3.0, 14.0, 3.0), INK);
        pen.line((11.0, 7.0), (15.0, -5.0), 3.0, WOOD);
        pen.line((13.0, 1.0), (14.0, -2.0), 3.0, ORANGE);
    } else {
        pen.rect((-8.0, 1.0, 16.0, 2.0), ORANGE);
        for x in [-5.0, 2.0] {
            pen.rect((x, -7.0, 4.0, 3.0), ORANGE);
        }
        pen.rect((-1.0, -5.0, 3.0, 2.0), ORANGE);
    }
    pen.frame(box_, 1.0, INK);
}

/// Свежий сугроб, а по нему — следы маленьких лап.
fn prints(pen: &mut Pen) {
    const DRIFT: Rgba = Rgba::opaque(0xF4F8FB);
    let hill = [
        (-28.0, 8.0),
        (-22.0, -1.0),
        (-14.0, -4.0),
        (-3.0, -3.0),
        (12.0, 2.0),
        (24.0, 8.0),
    ];
    pen.shape(&hill, DRIFT);
    for (x, y) in [(-17.0, 2.0), (-5.0, 3.0), (7.0, 5.0)] {
        pen.rect((x - 2.0, y, 5.0, 2.0), PRINT);
        pen.rect((x - 1.0, y - 1.0, 3.0, 1.0), PRINT);
        for (dx, dy) in [(-3.0, -2.0), (-1.0, -3.0), (1.0, -3.0), (3.0, -2.0)] {
            pen.rect((x + dx, y + dy, 1.0, 1.0), PRINT);
        }
    }
}

/// Карта, которую Ива чертит прямо на снегу: дорога, ёлка и крестик.
fn map(pen: &mut Pen) {
    pen.rect((9.0, 4.0, 15.0, 4.0), PAPER);
    pen.line((11.0, 6.0), (17.0, 6.0), 1.0, INK);
    pen.rect((13.0, 5.0, 1.0, 1.0), Rgba::opaque(0x3E8A4E));
    pen.rect((20.0, 5.0, 2.0, 2.0), LACE);
}

/// Труба под крыльцом. От стука по ней бегут дужки.
pub(super) fn pipe(pen: &mut Pen, rings: bool) {
    pen.rect((-3.0, -19.0, 6.0, 23.0), TIN);
    pen.rect((-3.0, 3.0, 13.0, 5.0), TIN);
    pen.rect((-3.0, -19.0, 1.0, 26.0), Rgba::opaque(0xB4B8BF));
    pen.rect((9.0, 2.0, 2.0, 6.0), TIN_DARK);
    pen.rect((-5.0, -21.0, 10.0, 3.0), TIN_DARK);
    for y in [-13.0, -3.0] {
        pen.rect((-4.0, y, 8.0, 1.0), TIN_DARK);
    }
    if !rings {
        return;
    }
    for (side, turn) in [(-1.0, PI), (1.0, 0.0)] {
        for ring in [4.0, 8.0] {
            let sweep = (turn - 0.6, turn + 0.6);
            pen.arc((side * 4.0, -8.0), ring, sweep, 6, 1.0, AMBER);
        }
    }
}

/// Колышек с ленточками Ивы: на первом одна, на втором две.
fn ribbon(pen: &mut Pen, age: f64, count: u8) {
    pen.rect((-1.0, -18.0, 2.0, 26.0), WOOD_DARK);
    for i in 0..count {
        let (y, sway) = (
            -14.0 + f64::from(i) * 9.0,
            sin(age * 3.0 + f64::from(i)) * 1.5,
        );
        let long = [(1.0, y), (7.0, y - 1.0 + sway), (13.0, y + 1.0 - sway)];
        pen.path(&long, 3.0, LACE);
        pen.path(&[(1.0, y + 1.0), (6.0, y + 4.0 + sway)], 2.0, LACE);
        pen.rect((-2.0, y - 2.0, 4.0, 4.0), LACE);
    }
}

// ---------------------------------------------------------------------- ГЛАВА 6

/// Крышка люка под сугробом: на досках выцарапано «точка, точка, тире». Подняли её — она стоит рядом, у края шахты.
fn hatch(pen: &mut Pen, is_clear: bool, is_open: bool) {
    if !is_clear {
        return;
    }
    if is_open {
        let lid = [(-27.0, 8.0), (-23.0, 8.0), (-32.0, -18.0), (-36.0, -16.0)];
        pen.shape(&lid, WOOD);
        pen.line((-27.0, 8.0), (-36.0, -16.0), 1.0, INK);
        return;
    }
    pen.rect((-24.0, 8.0, 48.0, 14.0), WOOD);
    for x in [-12.0, 0.0, 12.0] {
        pen.line((x, 8.0), (x, 22.0), 1.0, WOOD_DARK);
    }
    for y in [10.0, 19.0] {
        pen.rect((-24.0, y, 48.0, 2.0), IRON);
    }
    pen.frame((-24.0, 8.0, 48.0, 14.0), 1.0, INK);
    for (x, long) in [(-10.0, 3.0), (-4.0, 3.0), (2.0, 10.0)] {
        pen.line((x, 15.5), (x + long, 15.5), 2.0, PAPER);
    }
}

/// Лампа фонарщика на столбике. Не горела с тех пор, как он ушёл.
fn wick(pen: &mut Pen, is_lit: bool, age: f64) {
    pen.rect((-1.0, -24.0, 3.0, 32.0), WOOD_DARK);
    pen.rect((-5.0, 6.0, 11.0, 2.0), WOOD_DARK);
    if is_lit {
        let glow = 22.0 + 1.5 * sin(age * 7.0);
        halo(pen.0, Vec2::new(0.5, -30.0), glow, AMBER.alpha(0.7));
    }
    pen.rect((-6.0, -37.0, 13.0, 14.0), INK);
    pen.rect((-4.0, -35.0, 9.0, 10.0), if is_lit { AMBER } else { DARK });
    pen.rect((-7.0, -39.0, 15.0, 3.0), IRON);
    pen.line((0.5, -35.0), (0.5, -25.0), 1.0, INK);
}

/// Колокольчик фонарщика висит на крючке у печки и чуть качается.
fn bell(pen: &mut Pen, age: f64) {
    let sway = sin(age * 2.4) * 1.5;
    pen.rect((-15.0, -22.0, 2.0, 30.0), WOOD_DARK);
    pen.rect((-15.0, -22.0, 10.0, 2.0), WOOD_DARK);
    pen.line((-7.0, -20.0), (-7.0 + sway * 0.4, -16.0), 1.0, INK);
    let (x, y) = (-7.0 + sway, -12.0);
    let cup = [
        (x - 2.0, y - 4.0),
        (x + 2.0, y - 4.0),
        (x + 5.0, y + 4.0),
        (x - 5.0, y + 4.0),
    ];
    pen.shape(&cup, AMBER);
    pen.rect((x - 6.0, y + 3.0, 12.0, 2.0), COPPER);
    pen.disk((x - sway * 0.5, y + 6.0), 1.5, INK);
}
