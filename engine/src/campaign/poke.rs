//! Палец на рисунке станции. Что нарисовано, то и трогают: уголок крутится, посылка открывается, а кружок на карте
//! идёт туда, куда показали. Рисунок при этом нажимает те же кнопки, что стоят рядом с ним, поэтому правила прибора,
//! друзья и путевой журнал ничего нового не узнают. В Godot рисунок на касание не отвечал.

use super::{
    chart::{self, Ground, Walk},
    crossing,
    picture::{bend, grid, growth, lattice, lens, KITS, LAMPS, PARCELS, POSTS, SHEETS, SIGHT},
    scope, Device, Hands,
};
use crate::{
    math::{floor, round, Vec2},
    worldgen::Cell,
};
use alloc::{collections::VecDeque, vec, vec::Vec};

/// Кнопки карты и телескопа: влево, вверх, вниз, вправо.
const WAYS: [(i32, i32); 4] = [(-1, 0), (0, -1), (0, 1), (1, 0)];
/// «Посмотреть отсюда» на карте, «Ближе / дальше» у телескопа и «Проверить» у луча.
const LOOK: usize = 4;
const CLOSER: usize = 5;
const TRACE: usize = 4;
/// Самое близкое приближение телескопа.
const CLOSE: u8 = 2;
/// «Поменять балки местами» у моста и «Поставить / убрать фонарь» в тёмном ходе.
const SWAP: usize = 2;
const LAMP: usize = 2;
/// Палец мимо уголка не дальше стольких клеток схемы, мимо поворота хода — точек картинки, а мимо домика в окуляре —
/// точек вбок и вверх-вниз.
const NEAR: f64 = 1.0;
const TURN: f64 = 16.0;
const HOUSE: (f64, f64) = (14.0, 12.0);

/// Какие кнопки нажать одну за другой, если тронули точку `at` рисунка в рамке `size`. Пусто — трогать там нечего.
pub fn presses(device: Device, hands: &Hands, size: Vec2, at: Vec2) -> Vec<usize> {
    let local = (at - size * 0.5) / growth(size);
    // Одна из картинок в ряд: их середины, а от середины — столько вбок и вверх-вниз.
    let row = |places: &[f64], middle: f64, (wide, tall): (f64, f64)| {
        let level = (local.y() - middle).abs() <= tall;
        let hit = |x: &f64| level && (local.x() - x).abs() <= wide;
        places.iter().position(hit).into_iter().collect()
    };
    match device {
        Device::Bearing | Device::Trail | Device::Stow => walk(device, hands, size, at),
        Device::Scope => aim(hands, size, at),
        _ if device.is_ray() => turn(device, size, at),
        Device::Deck | Device::DeckFar => span(hands, local),
        Device::Tunnel | Device::TunnelFar => light(device, hands, local),
        Device::Glass => row(&PARCELS, 6.0, (38.0, 36.0)),
        Device::Order => row(&SHEETS, -17.0, (32.0, 32.0)),
        Device::Kit => row(&KITS, 0.0, (66.0, 48.0)),
        Device::Probe | Device::Guard => row(&LAMPS, 0.0, (30.0, 30.0)),
        // Открытку переворачивают.
        Device::Card => row(&[0.0], 0.0, (101.0, 47.0)),
        // Дело одно: ящик открывают, тронув сам ящик. А мордочку в разговоре трогают просто так.
        _ if device.options().len() == 1 && device != Device::Cat => vec![0],
        _ => Vec::new(),
    }
}

/// Дорога по карте к клетке под пальцем. Ящик рядом с тележкой толкают, а на себе смотрят отсюда.
fn walk(device: Device, hands: &Hands, size: Vec2, at: Vec2) -> Vec<usize> {
    let initial;
    let Walk {
        at: from, boxes, ..
    } = match hands {
        Hands::Walk(walk) => walk,
        _ => {
            initial = chart::initial(device);
            &initial
        }
    };
    let (corner, unit) = grid(device, size);
    let spot = (at - corner) / unit;
    let goal = Cell {
        x: floor(spot.x()),
        y: floor(spot.y()),
    };
    if goal == *from {
        let looks = device != Device::Stow;
        return looks.then_some(LOOK).into_iter().collect();
    }
    let step = |cell: Cell, way: usize| Cell {
        x: cell.x + WAYS[way].0,
        y: cell.y + WAYS[way].1,
    };
    if boxes.contains(&goal) {
        let beside = (0..WAYS.len()).find(|&way| step(*from, way) == goal);
        return beside.into_iter().collect();
    }
    let is_free =
        |cell: Cell| chart::ground(device, cell) != Ground::Wall && !boxes.contains(&cell);
    let mut roads = VecDeque::from([(*from, Vec::new())]);
    let mut seen = vec![*from];
    while let Some((cell, road)) = roads.pop_front() {
        if cell == goal {
            return road;
        }
        for way in 0..WAYS.len() {
            let next = step(cell, way);
            if is_free(next) && !seen.contains(&next) {
                seen.push(next);
                let mut road = road.clone();
                road.push(way);
                roads.push_back((next, road));
            }
        }
    }
    Vec::new()
}

/// Навести телескоп на точку под пальцем. Она и так в кружке — посмотреть поближе.
fn aim(hands: &Hands, size: Vec2, at: Vec2) -> Vec<usize> {
    let sight = scope::sight(hands);
    let away = (at - size * 0.5) / lens(size, sight.zoom);
    // У домика на самом краю видно одну стенку: наводим всё равно на него.
    let ways = scope::SIGHTS.map(|(x, y)| (i32::from(x - sight.at.0), i32::from(y - sight.at.1)));
    let mut houses = ways.into_iter().filter(|&(right, down)| {
        let (x, y) = (f64::from(right) * SIGHT.0, f64::from(down) * SIGHT.1);
        (away.x() - x).abs() <= HOUSE.0 && (away.y() - y).abs() <= HOUSE.1
    });
    let straight = || (round(away.x() / SIGHT.0), round(away.y() / SIGHT.1));
    let (right, down) = houses.next().unwrap_or_else(straight);
    if (right, down) == (0, 0) {
        return (sight.zoom < CLOSE).then_some(CLOSER).into_iter().collect();
    }
    let along = |far: i32, back: usize, forth: usize| {
        let button = if far < 0 { back } else { forth };
        core::iter::repeat_n(button, far.unsigned_abs() as usize)
    };
    along(right, 0, 3).chain(along(down, 1, 2)).collect()
}

/// Повернуть ближний уголок. Кольцо — «Проверить».
fn turn(device: Device, size: Vec2, at: Vec2) -> Vec<usize> {
    let (corner, step) = lattice(size);
    let spot = (at - corner) / step;
    let away = |Cell { x, y }: Cell| spot.distance_to(Vec2::new(x.into(), y.into()));
    let mirrors = device.mirrors().into_iter().map(away).enumerate();
    let ends = mirrors.chain([(TRACE, away(device.outlet()))]);
    let best = ends.min_by(|(_, one), (_, other)| one.total_cmp(other));
    let best = best.filter(|&(_, away)| away <= NEAR);
    best.map(|(button, _)| button).into_iter().collect()
}

/// Переставить ближнюю опору на столбик под пальцем. Выше столбиков лежат балки: их меняют местами.
fn span(hands: &Hands, local: Vec2) -> Vec<usize> {
    let bridge = crossing::bridge(hands);
    let (left, top, apart) = POSTS;
    let post = round((local.x() - left - 3.5) / apart);
    if !(0..=10).contains(&post) {
        return Vec::new();
    } else if local.y() < top - 9.0 {
        return vec![SWAP];
    }
    // Левая опора ходит по столбикам с первого по четвёртый, правая — с шестого по девятый.
    let (button, now, wanted) = match post {
        1..=4 => (0, bridge.left, post - 1),
        6..=9 => (1, bridge.right, post - 6),
        _ => return Vec::new(),
    };
    let times = (wanted - i32::from(now)).rem_euclid(4);
    vec![button; times as usize]
}

/// Дойти до ближнего места хода и поставить там фонарь, а стоит он уже — убрать.
fn light(device: Device, hands: &Hands, local: Vec2) -> Vec<usize> {
    let (lane, from) = (crossing::lane(device), crossing::tunnel(hands).at);
    let away = |i: usize| {
        let (x, y) = bend(lane[i]);
        local.distance_to(Vec2::new(x, y))
    };
    // Концы хода светлые и так.
    let places = 1..lane.len() - 1;
    let best = places.min_by(|&one, &other| away(one).total_cmp(&away(other)));
    let Some(goal) = best.filter(|&i| away(i) <= TURN) else {
        return Vec::new();
    };
    let mut presses = vec![usize::from(goal > from); goal.abs_diff(from)];
    presses.push(LAMP);
    presses
}
