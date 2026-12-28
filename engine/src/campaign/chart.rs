//! Приборы, на которых ходят по клеткам (scripts/campaign/flight_field.gd): карта с двумя флажками, где сходятся
//! два взгляда, и погрузка ящиков тележкой.

use super::device::{Device, Hands};
use crate::{
    math::{atan2, round},
    state::State,
    worldgen::Cell,
};
use alloc::{format, string::String, vec::Vec};
use core::f64::consts::PI;

pub(super) const SURVEY: [&str; 5] = [
    "←  Влево",
    "↑  Вверх",
    "↓  Вниз",
    "→  Вправо",
    "Посмотреть отсюда",
];
pub(super) const YARD: [&str; 5] = [
    "←  Влево",
    "↑  Вверх",
    "↓  Вниз",
    "→  Вправо",
    "Начать заново",
];
const WAYS: [(i32, i32); 4] = [(-1, 0), (0, -1), (0, 1), (1, 0)];

/// Стена `#`, кольцо `.`, ящик `$`, тележка `@`.
const HOLD: [&str; 7] = [
    "##########",
    "#  .   . #",
    "#  #  #  #",
    "#   $ $  #",
    "# $ #    #",
    "#   .  @ #",
    "##########",
];
/// Флажки `A` и `B`, игрок начинает в `@`.
const MAP: [&str; 8] = [
    "###########",
    "#A    #   #",
    "# ### # # #",
    "# #     # #",
    "#   ##    #",
    "###    ## #",
    "#B  #    @#",
    "###########",
];
const FLAGS: [(&str, Cell); 2] = [("А", Cell { x: 1, y: 1 }), ("Б", Cell { x: 1, y: 6 })];
const COMPASS: [&str; 8] = [
    "вверху",
    "справа вверху",
    "справа",
    "справа внизу",
    "внизу",
    "слева внизу",
    "слева",
    "слева вверху",
];

/// Где игрок или его тележка, где ящики и с каких флажков уже смотрели: бит — флажок.
#[derive(Clone, Debug, PartialEq, State)]
pub struct Walk {
    pub at: Cell,
    pub boxes: Vec<Cell>,
    pub flags: u8,
}

impl Walk {
    /// Стоит ли всё это на карте такого прибора: игрок не в стене, а ящиков столько же.
    pub(crate) fn fits(&self, device: Device) -> bool {
        let is_free = |&cell: &Cell| ground(device, cell) != Ground::Wall;
        let count = initial(device).boxes.len();
        is_free(&self.at) && self.boxes.len() == count && self.boxes.iter().all(is_free)
    }
}

/// Что в клетке карты.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Ground {
    Floor,
    Wall,
    Ring,
    /// Флажок с этим номером.
    Flag(usize),
}

fn rows(device: Device) -> &'static [&'static str] {
    match device {
        Device::Stow => &HOLD,
        _ => &MAP,
    }
}

/// Клеток вбок и вниз.
pub fn size(device: Device) -> (i32, i32) {
    let rows = rows(device);
    (rows[0].len() as i32, rows.len() as i32)
}

fn sign(device: Device, cell: Cell) -> u8 {
    let row = usize::try_from(cell.y)
        .ok()
        .and_then(|y| rows(device).get(y));
    let sign = row.and_then(|row| row.as_bytes().get(usize::try_from(cell.x).ok()?));
    sign.copied().unwrap_or(b'#')
}

pub fn ground(device: Device, cell: Cell) -> Ground {
    match sign(device, cell) {
        b'#' => Ground::Wall,
        b'.' => Ground::Ring,
        b'A' => Ground::Flag(0),
        b'B' => Ground::Flag(1),
        _ => Ground::Floor,
    }
}

/// Как всё стоит вначале.
pub fn initial(device: Device) -> Walk {
    let (wide, tall) = size(device);
    let cells = (0..tall).flat_map(|y| (0..wide).map(move |x| Cell { x, y }));
    let of = |wanted: u8| {
        cells
            .clone()
            .filter(move |&cell| sign(device, cell) == wanted)
    };
    Walk {
        at: of(b'@').next().expect("на карте есть, откуда начать"),
        boxes: of(b'$').collect(),
        flags: 0,
    }
}

/// Где сходятся оба взгляда.
fn destination(device: Device) -> Cell {
    match device {
        Device::Trail => Cell { x: 6, y: 4 },
        _ => Cell { x: 7, y: 2 },
    }
}

/// Восьмая часть круга, в которой видно клетку.
fn compass(from: Cell, to: Cell) -> usize {
    let (dx, dy) = (to.x - from.x, to.y - from.y);
    let angle = atan2(f64::from(dx), f64::from(-dy));
    round(angle / (PI / 4.)).rem_euclid(8) as usize
}

fn far(from: Cell, to: Cell) -> i32 {
    let (dx, dy) = (to.x - from.x, to.y - from.y);
    dx * dx + dy * dy
}

/// Лежит ли клетка там, куда указывают с этого флажка: в той же стороне и так же далеко.
pub fn is_sighted(device: Device, flag: usize, cell: Cell) -> bool {
    let (anchor, target) = (FLAGS[flag].1, destination(device));
    compass(anchor, cell) == compass(anchor, target) && far(anchor, cell) == far(anchor, target)
}

fn sighting(device: Device, flag: usize) -> String {
    let (name, anchor) = FLAGS[flag];
    let to = destination(device);
    let steps = round(crate::math::sqrt(f64::from(far(anchor, to))));
    let side = COMPASS[compass(anchor, to)];
    format!("{name}: {side}, шагов {steps}.")
}

pub(super) fn readout(device: Device, hands: &Hands) -> String {
    if device == Device::Stow {
        return "Жёлтый кружок — твоя тележка. Толкай ею ящики на кольца. Тележка двигает один ящик перед собой."
            .into();
    }
    let flags = match hands {
        Hands::Walk(walk) => walk.flags,
        _ => 0,
    };
    match flags {
        0 => "Жёлтый кружок — это ты. Дойди до флажка А, потом до флажка Б. На каждом нажми «Посмотреть отсюда».".into(),
        1 | 2 => format!(
            "Теперь дойди до второго флажка и посмотри с него.   {}",
            sighting(device, usize::from(flags == 2))
        ),
        _ => format!(
            "Оба взгляда сходятся на клетке с колечком. Встань на неё и нажми «Посмотреть отсюда».   {}   {}",
            sighting(device, 0),
            sighting(device, 1)
        ),
    }
}

pub(super) fn press(hands: &mut Hands, device: Device, button: usize) -> Result<bool, String> {
    if !matches!(hands, Hands::Walk(_)) {
        *hands = Hands::Walk(initial(device));
    }
    let Hands::Walk(walk) = hands else {
        unreachable!()
    };
    let is_yard = device == Device::Stow;
    let Some((dx, dy)) = WAYS.get(button) else {
        if is_yard {
            *walk = initial(device);
            return Ok(false);
        }
        return look(walk, device);
    };
    let step = |cell: Cell| Cell {
        x: cell.x + dx,
        y: cell.y + dy,
    };
    let next = step(walk.at);
    if ground(device, next) == Ground::Wall {
        return Ok(false);
    }
    if let Some(i) = walk.boxes.iter().position(|&place| place == next) {
        let beyond = step(next);
        if ground(device, beyond) == Ground::Wall || walk.boxes.contains(&beyond) {
            return Err("Ящик упёрся. Зайди к нему с другой стороны.".into());
        }
        walk.boxes[i] = beyond;
    }
    walk.at = next;
    let on_ring = |&place: &Cell| ground(device, place) == Ground::Ring;
    Ok(is_yard && walk.boxes.iter().all(on_ring))
}

/// Посмотреть с этой клетки.
fn look(walk: &mut Walk, device: Device) -> Result<bool, String> {
    if let Ground::Flag(flag) = ground(device, walk.at) {
        walk.flags |= 1 << flag;
        let (name, anchor) = FLAGS[flag];
        let side = COMPASS[compass(anchor, destination(device))];
        return Err(format!("С флажка {name} видно: искать надо {side}."));
    }
    match walk.flags {
        3 if walk.at == destination(device) => Ok(true),
        3 => Err("Не здесь. Встань на клетку с колечком — там сходятся оба взгляда.".into()),
        _ => Err("Сначала дойди до флажков А и Б и посмотри с каждого.".into()),
    }
}
