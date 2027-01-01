//! Рисунки в окне станции: схемы приборов и картинки табличек (`Diagram` из scripts/campaign/flight_desk.gd,
//! `paint` из flight_field.gd, flight_crossing.gd и flight_scope.gd, flight_pictures.gd). Букв у холста нет:
//! подписи и котиков рисунок отдаёт списком, их ставит окно.

use super::{
    chart::{self, Ground},
    crossing, scope,
    sketch::{Pen, AMBER, GLASS, INK, PAPER, ROOF, STONE, STONE_DARK, WOOD, WOOD_DARK},
    Device, Hands, Station, TRIO,
};
use crate::{
    canvas::Canvas,
    catalog::Rgba,
    math::{sin, Vec2},
    worldgen::Cell,
};
use alloc::vec::Vec;
use core::f64::consts::{PI, TAU};

/// Под такую ширину и высоту нарисованы картинки. Схемы с клетками и телескоп считаются от своей рамки.
const SIZE: (f64, f64) = (280.0, 106.0);
/// Клетка карты и клетка схемы луча не крупнее.
const CELL: f64 = 30.0;
const RAY: f64 = 26.0;

// Где на картинках то, что трогают пальцем: по этим местам отвечает `poke`.
/// Посылки, листки на доске, наборы и лампы пульта: середины по горизонтали.
pub(super) const PARCELS: [f64; 3] = [-86.0, 0.0, 86.0];
pub(super) const SHEETS: [f64; 3] = [-66.0, 0.0, 66.0];
pub(super) const KITS: [f64; 2] = [-74.0, 74.0];
pub(super) const LAMPS: [f64; 3] = [-62.0, 0.0, 62.0];
/// Левый столбик под мостом, верх столбиков и сколько от одного до другого.
pub(super) const POSTS: (f64, f64, f64) = (-99.0, 12.0, 19.0);
/// Дома в окуляре: шаг прицела вбок и вниз.
pub(super) const SIGHT: (f64, f64) = (20.0, 12.0);

const SCREEN: Rgba = Rgba::opaque(0x171E2B);
const AQUA: Rgba = Rgba::opaque(0x83DED9);
const CREAM: Rgba = Rgba::opaque(0xF3ECDA);
const GRASS: Rgba = Rgba::opaque(0x6FAE5A);
const SOIL: Rgba = Rgba::opaque(0x5A4A40);
const ROCK: Rgba = Rgba::opaque(0x4C5664);
const COAL: Rgba = Rgba::opaque(0x2B2730);
const SNOW: Rgba = Rgba::opaque(0xE5E8DF);
const SHADE: Rgba = Rgba::opaque(0x1D1A24);
const EYE: Rgba = Rgba::opaque(0xFF6A5A);
const RIBBON: Rgba = Rgba::opaque(0xFF9A4D);
const RED: Rgba = Rgba::opaque(0xD0574E);
const FROST: Rgba = Rgba::opaque(0xBFE6FF);

/// Что показать.
pub struct Picture<'a> {
    pub device: Device,
    /// `None` — сани или третий ящик у котолёта.
    pub station: Option<Station>,
    pub hands: &'a Hands,
    /// Сколько секунд окно открыто: огоньки мигают, тень покачивается.
    pub age: f64,
    pub braked: bool,
    pub found: &'a [Station],
}

/// Подпись на рисунке: середина, слово, высота букв и цвет.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Label {
    pub at: Vec2,
    pub words: &'static str,
    pub tall: f64,
    pub ink: Rgba,
}

/// Котик на рисунке: чей он, где его середина и во сколько раз он крупнее.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Portrait {
    pub station: Station,
    pub at: Vec2,
    pub scale: f64,
}

/// То, что рисует уже само окно.
#[derive(Debug, Default)]
pub struct Guests {
    pub labels: Vec<Label>,
    pub cats: Vec<Portrait>,
    /// Своего рисунка у станции нет.
    pub is_blank: bool,
}

/// Мигает ли сейчас огонёк почты Снега: точка, точка, тире.
pub fn blinks(age: f64) -> bool {
    let beat = age % 3.8;
    beat < 0.23 || beat > 0.52 && beat < 0.76 || beat > 1.05 && beat < 1.90
}

/// Во сколько раз картинка крупнее своего размера в рамке `size`.
pub(super) fn growth(size: Vec2) -> f64 {
    (size.y() / SIZE.1).min(size.x() / SIZE.0)
}

/// Карта или трюм в рамке `size`: левый верхний угол и сторона клетки.
pub(super) fn grid(device: Device, size: Vec2) -> (Vec2, f64) {
    let (columns, rows) = chart::size(device);
    let (columns, rows) = (f64::from(columns), f64::from(rows));
    let unit = (size.y() / (rows + 0.3))
        .min(size.x() / (columns + 0.3))
        .min(CELL);
    ((size - Vec2::new(columns, rows) * unit) * 0.5, unit)
}

/// Схема луча в рамке `size`: где её клетка 0, 0 и сколько до следующей.
pub(super) fn lattice(size: Vec2) -> (Vec2, f64) {
    let step = (size.y() / 7.4).min(RAY);
    (size * 0.5 - Vec2::new(3.5, 3.0) * step, step)
}

/// Во сколько раз крупнее видно в окуляр.
pub(super) fn lens(size: Vec2, zoom: u8) -> f64 {
    [0.8, 1.5, 2.4][usize::from(zoom)] * (size.y() / SIZE.1)
}

/// Клетка тёмного хода на картинке.
pub(super) fn bend(Cell { x, y }: Cell) -> (f64, f64) {
    (-72.0 + f64::from(x) * 24.0, -40.0 + f64::from(y) * 24.0)
}

impl Picture<'_> {
    /// Рисует от левого верхнего угла рамки `size`.
    pub fn draw(&self, canvas: &mut Canvas, size: Vec2) -> Guests {
        let mut guests = Guests::default();
        let mut pen = Pen(canvas);
        pen.rect((0.0, 0.0, size.x(), size.y()), SCREEN);
        match self.device {
            Device::Bearing | Device::Trail | Device::Stow => {
                self.chart(&mut pen, size, &mut guests);
            }
            device if device.is_ray() => self.rays(&mut pen, size, &mut guests),
            Device::Scope => self.scope(&mut pen, size),
            _ => {
                let (middle, grow) = (size * 0.5, growth(size));
                canvas.aside(middle, |canvas| {
                    canvas.enlarged(grow as f32, |canvas| {
                        self.paint(&mut Pen(canvas), &mut guests);
                    });
                });
                for cat in &mut guests.cats {
                    (cat.at, cat.scale) = (middle + cat.at * grow, cat.scale * grow);
                }
            }
        }
        guests
    }

    // ------------------------------------------------------------------ СХЕМЫ С КЛЕТКАМИ

    /// Карта с флажками или трюм с ящиками.
    fn chart(&self, pen: &mut Pen, size: Vec2, guests: &mut Guests) {
        const NAMES: [&str; 2] = ["А", "Б"];
        const MARK: Rgba = Rgba::opaque(0xFFE197);
        const RING: Rgba = Rgba::opaque(0x86E5D4);
        const SIGHTS: [Rgba; 2] = [Rgba::opaque(0xAAE3CE), Rgba::opaque(0xBC9FD4)];
        let device = self.device;
        let (columns, rows) = chart::size(device);
        let (corner, unit) = grid(device, size);
        let initial;
        let walk = match self.hands {
            Hands::Walk(walk) => walk,
            _ => {
                initial = chart::initial(device);
                &initial
            }
        };
        let bold = (unit * 0.1).max(2.0);
        for y in 0..rows {
            for x in 0..columns {
                let cell = Cell { x, y };
                let ground = chart::ground(device, cell);
                let (left, top) = (
                    corner.x() + f64::from(x) * unit,
                    corner.y() + f64::from(y) * unit,
                );
                let side = unit - 1.0;
                let middle = (left + side * 0.5, top + side * 0.5);
                let ink = match ground {
                    Ground::Wall => 0x526274,
                    _ => 0x293845,
                };
                pen.rect((left, top, side, side), Rgba::opaque(ink));
                match ground {
                    Ground::Flag(flag) => guests.labels.push(Label {
                        at: Vec2::new(middle.0, middle.1),
                        words: NAMES[flag],
                        tall: unit * 0.8,
                        // На самом кружке жёлтой буквы не видно.
                        ink: if walk.at == cell { SCREEN } else { MARK },
                    }),
                    Ground::Ring => pen.arc(middle, unit * 0.37, (0.0, TAU), 16, bold, RING),
                    Ground::Floor | Ground::Wall => {}
                }
                if walk.boxes.contains(&cell) {
                    pen.rect(
                        (left + 2.0, top + 2.0, side - 4.0, side - 4.0),
                        Rgba::opaque(0xBB895B),
                    );
                    let strap = (left + unit * 0.42, top + 2.0, unit * 0.16, unit - 5.0);
                    pen.rect(strap, AMBER);
                }
                if walk.at == cell {
                    pen.disk(middle, unit * 0.31, Rgba::opaque(0xFFF0AC));
                }
                if device != Device::Stow && ground != Ground::Wall && walk.flags == 3 {
                    let seen = [0, 1].map(|flag| chart::is_sighted(device, flag, cell));
                    if seen[0] || seen[1] {
                        pen.disk(middle, unit * 0.1, SIGHTS[usize::from(!seen[0])]);
                    }
                    if seen[0] && seen[1] {
                        pen.arc(
                            middle,
                            unit * 0.42,
                            (0.0, TAU),
                            20,
                            bold,
                            Rgba::opaque(0xFFE394),
                        );
                    }
                }
            }
        }
    }

    /// Луч слева и четыре уголка, которые его поворачивают.
    fn rays(&self, pen: &mut Pen, size: Vec2, guests: &mut Guests) {
        const NUMBERS: [&str; 4] = ["1", "2", "3", "4"];
        let device = self.device;
        let marks = self.hands.marks();
        let (corner, step) = lattice(size);
        let place = |Cell { x, y }: Cell| {
            let at = corner + Vec2::new(x.into(), y.into()) * step;
            (at.x(), at.y())
        };
        for y in 0..7 {
            for x in 0..8 {
                pen.disk(place(Cell { x, y }), 1.5, Rgba::opaque(0x2F3B4D));
            }
        }
        let path = device.trace(marks);
        for pair in path.windows(2) {
            pen.line(place(pair[0]), place(pair[1]), 4.0, AMBER);
        }
        pen.disk(place(path[0]), step * 0.24, AMBER);
        for (i, mirror) in device.mirrors().into_iter().enumerate() {
            let (x, y) = place(mirror);
            let arm = step * 0.36;
            let rise = if marks >> i & 1 == 1 { arm } else { -arm };
            pen.line((x - arm, y - rise), (x + arm, y + rise), 4.0, AQUA);
            guests.labels.push(Label {
                at: Vec2::new(x + step * 0.6, y - step * 0.52),
                words: NUMBERS[i],
                tall: step * 0.62,
                ink: CREAM,
            });
        }
        pen.arc(
            place(device.outlet()),
            step * 0.34,
            (0.0, TAU),
            24,
            3.0,
            AQUA,
        );
    }

    /// Небо другого края в окуляре.
    fn scope(&self, pen: &mut Pen, size: Vec2) {
        const SKIES: [u32; 3] = [0x434E56, 0x54677F, 0x55405F];
        const GLASS: Rgba = Rgba::opaque(0xA9E4D5);
        let scope::Sight { land, at, zoom } = scope::sight(self.hands);
        let grow = size.y() / SIZE.1;
        let scale = lens(size, zoom);
        let middle = size * 0.5;
        let aim = Vec2::new(at.0.into(), at.1.into());
        pen.rect(
            (0.0, 0.0, size.x(), size.y()),
            Rgba::opaque(SKIES[usize::from(land)]),
        );
        for i in 0..25 {
            let star = Vec2::new(f64::from(i * 71 % 420 - 210), f64::from(i * 39 % 100 - 50));
            let at = middle + (star - aim * 6.0) * scale;
            pen.disk((at.x(), at.y()), 1.1 * grow, Rgba::opaque(0xECE4BF));
        }
        for (i, (x, y)) in scope::SIGHTS.into_iter().enumerate() {
            let away = Vec2::new(x.into(), y.into()) - aim;
            let at = middle + Vec2::new(away.x() * SIGHT.0, away.y() * SIGHT.1) * scale;
            let seen = |place: f64, side: f64| (-24.0..side + 24.0).contains(&place);
            if !seen(at.x(), size.x()) || !seen(at.y(), size.y()) {
                continue;
            }
            let is_lit = land == 1 && i == 2 && blinks(self.age);
            pen.0.aside(at, |canvas| {
                canvas.enlarged(scale as f32, |canvas| {
                    far_house(&mut Pen(canvas), i, land == 1, is_lit);
                });
            });
        }
        let (x, y, thin) = (middle.x(), middle.y(), grow.max(1.0));
        pen.arc((x, y), 10.0 * grow, (0.0, TAU), 30, thin, GLASS);
        for (dx, dy) in [(-1.0, 0.0), (1.0, 0.0), (0.0, -1.0), (0.0, 1.0)] {
            let point = |far: f64| (x + dx * far * grow, y + dy * far * grow);
            pen.line(point(11.0), point(17.0), thin, GLASS);
        }
    }

    // ------------------------------------------------------------------ КАРТИНКИ

    /// Картинка вокруг начала координат, в своём размере.
    fn paint(&self, pen: &mut Pen, guests: &mut Guests) {
        let marks = self.hands.marks();
        let lit = blinks(self.age);
        match (self.device, self.station) {
            (Device::Deck | Device::DeckFar, _) => bridge(pen, self.device, self.hands),
            (Device::Tunnel | Device::TunnelFar, _) => tunnel(pen, self.device, self.hands),
            (Device::Observe, Some(Station::Puddle)) => puddle(pen, lit),
            (Device::Observe, Some(Station::Pipe)) => pipe(pen, lit),
            (Device::Card, _) if marks == 1 => card_back(pen),
            (Device::Card, _) => {
                pen.rect((-101.0, -47.0, 202.0, 94.0), PAPER);
                house(pen, lit);
            }
            (Device::Signal | Device::Observe, _) => house(pen, lit),
            (Device::Shutter, _) => shutter(pen, lit),
            (Device::Fault, _) => fault(pen),
            (Device::Glass, _) => parcels(pen),
            (Device::Kit, _) => kits(pen, marks),
            (Device::Probe | Device::Guard, _) => lamps(pen, |i| marks >> i & 1 == 1, true),
            (Device::Forge, _) => lamps(pen, |i| marks > i, false),
            (Device::Order, _) => order(pen),
            (Device::Sled, _) => sled(pen, self.braked, self.found),
            (Device::Load, station) => load(pen, station),
            (Device::Trial, _) => trial(pen, self.age),
            (Device::Crew, _) => {
                let places = [(-58.0, 21.0, 1.9), (0.0, 21.0, 1.9), (58.0, 21.0, 1.9)];
                for (station, (x, y, scale)) in TRIO.into_iter().zip(places) {
                    let is_big = station == Station::Ember;
                    let (y, scale) = if is_big { (16.0, 2.6) } else { (y, scale) };
                    let at = Vec2::new(x, y);
                    guests.cats.push(Portrait { station, at, scale });
                }
            }
            (Device::Cat, Some(station)) => guests.cats.push(Portrait {
                station,
                at: Vec2::new(0.0, 12.0),
                scale: 2.8,
            }),
            (Device::Read, Some(station)) => match station {
                Station::Vine => vine(pen),
                Station::Manifest => manifest(pen),
                Station::Timber => timber(pen),
                Station::Gate => gate(pen),
                Station::Tracks => tracks(pen),
                Station::West => west(pen, self.age),
                Station::East => east(pen, self.age),
                Station::Crate => ribbon_crate(pen),
                Station::Stove => stove(pen),
                Station::Stair => climb(pen, false),
                Station::Ridge => climb(pen, true),
                Station::Wick => old_lamp(pen),
                _ => guests.is_blank = true,
            },
            _ => guests.is_blank = true,
        }
    }
}

/// Лампа фонарщика не горит, а стена рядом вся в царапинах: точка, точка, тире — ряд за рядом.
fn old_lamp(pen: &mut Pen) {
    const ROCK_WALL: Rgba = Rgba::opaque(0x3B3348);
    pen.rect((-124.0, -46.0, 248.0, 88.0), ROCK_WALL);
    pen.line((-124.0, 42.0), (124.0, 42.0), 3.0, SOIL);
    for row in 0..4 {
        for group in 0..3 {
            let (row, group) = (f64::from(row), f64::from(group));
            let left = -108.0 + group * 46.0 + (row * 7.0) % 9.0;
            let y = -30.0 + row * 17.0;
            for (from, long) in [(0.0, 5.0), (9.0, 5.0), (18.0, 17.0)] {
                pen.line((left + from, y), (left + from + long, y), 4.0, PAPER);
            }
        }
    }
    pen.rect((75.0, -6.0, 6.0, 48.0), WOOD_DARK);
    pen.rect((60.0, -36.0, 36.0, 34.0), INK);
    pen.rect((65.0, -31.0, 26.0, 24.0), SHADE);
    pen.line((78.0, -31.0), (78.0, -7.0), 2.0, INK);
    pen.rect((56.0, -42.0, 44.0, 7.0), STONE_DARK);
    pen.line((68.0, -12.0), (74.0, -26.0), 1.0, GLASS);
}

/// Что видно в окуляр: лёд на озере, дом с одной трубой, дом с двумя.
fn far_house(pen: &mut Pen, chimneys: usize, is_snowy: bool, is_lit: bool) {
    if chimneys == 0 {
        pen.line((-12.0, 1.0), (12.0, 1.0), 2.0, Rgba::opaque(0x9CF0EF));
        pen.line((-6.0, 3.0), (6.0, 3.0), 1.0, Rgba::opaque(0x73A3BD));
        return;
    }
    pen.rect((-8.0, -2.0, 16.0, 8.0), Rgba::opaque(0x906E65));
    for chimney in 0..chimneys {
        let x = -5.0 + chimney as f64 * 8.0;
        pen.rect((x, -9.0, 2.0, 6.0), Rgba::opaque(0x403F47));
    }
    let roof = if is_snowy { 0xE0E5DF } else { 0xBE8878 };
    pen.shape(
        &[(-10.0, -2.0), (0.0, -7.0), (10.0, -2.0)],
        Rgba::opaque(roof),
    );
    let window = if is_lit { 0xFFF6BB } else { 0x515968 };
    pen.rect((-1.0, 0.0, 3.0, 3.0), Rgba::opaque(window));
}

/// Мост в разрезе: камень и рыхлая земля, опоры и балки.
fn bridge(pen: &mut Pen, device: Device, hands: &Hands) {
    const GOLD: Rgba = Rgba::opaque(0xFFDB8C);
    const MINT: Rgba = Rgba::opaque(0x8ADFCB);
    let is_far = device == Device::DeckFar;
    let bridge = crossing::bridge(hands);
    let (left, right) = (i32::from(bridge.left) + 1, i32::from(bridge.right) + 6);
    let firm = if is_far { [0, 4, 8, 10] } else { [0, 2, 6, 10] };
    let (x, y, apart) = POSTS;
    let post = |n: i32| x + f64::from(n) * apart;
    for n in 0..11 {
        let x = post(n);
        if firm.contains(&n) {
            pen.rect((x, y, 7.0, 30.0), STONE);
        } else {
            for i in 0..3 {
                let low = y + 6.0 + f64::from(i) * 8.0;
                pen.line(
                    (x + 2.0, low),
                    (x + 5.0, low + 3.0),
                    2.0,
                    Rgba::opaque(0x7E6968),
                );
            }
        }
        if n == left || n == right {
            pen.line((x + 3.0, y - 11.0), (x + 3.0, y + 3.0), 5.0, MINT);
        }
        pen.line(
            (x + 2.0, y - 20.0),
            (x + 2.0, y - 17.0),
            1.0,
            Rgba::opaque(0x88939E),
        );
    }
    let first = if bridge.swapped { 4 } else { 2 };
    let high = y - 13.0;
    pen.line((x + 2.0, high), (post(first) + 2.0, high), 4.0, GOLD);
    let back = x + 192.0 - f64::from(6 - first) * apart;
    pen.line((x + 192.0, high), (back, high), 4.0, GOLD);
    pen.line(
        (post(left) + 2.0, y - 8.0),
        (post(right) + 2.0, y - 8.0),
        3.0,
        MINT,
    );
}

/// Тёмный ход сверху: докуда достаёт свет, где фонари и где сейчас стоят.
fn tunnel(pen: &mut Pen, device: Device, hands: &Hands) {
    let lane = crossing::lane(device);
    let tunnel = crossing::tunnel(hands);
    let end = crossing::lit(&lane, &tunnel.lamps);
    let place = |i: usize| bend(lane[i]);
    for i in 0..lane.len() {
        if i > 0 {
            let ink = if i <= end { 0x8ADFCB } else { 0x515E70 };
            pen.line(place(i - 1), place(i), 5.0, Rgba::opaque(ink));
        }
        if tunnel.lamps.contains(&i) {
            pen.disk(place(i), 6.0, Rgba::opaque(0xFFDB8C));
        }
        if tunnel.at == i {
            pen.arc(place(i), 8.0, (0.0, TAU), 16, 2.0, Rgba::WHITE);
        }
    }
}

/// Лужа у дороги, в ней мигает огонёк. Дом с двумя трубами покажет только открытка.
fn puddle(pen: &mut Pen, lit: bool) {
    const WATER: Rgba = Rgba::opaque(0x3F6F86);
    const GLINT: Rgba = Rgba::opaque(0x5D93A8);
    pen.rect((-95.0, -41.0, 190.0, 82.0), Rgba::opaque(0x4A3F3A));
    pen.rect((-70.0, -12.0, 140.0, 34.0), WATER);
    pen.rect((-56.0, -20.0, 112.0, 50.0), WATER);
    pen.line((-40.0, 14.0), (-12.0, 14.0), 2.0, GLINT);
    pen.line((14.0, -8.0), (44.0, -8.0), 2.0, GLINT);
    let spark = if lit {
        Rgba::WHITE
    } else {
        Rgba::opaque(0x35596B)
    };
    pen.rect((-16.0, -3.0, 32.0, 7.0), spark);
}

/// Труба под крыльцом: от стука по ней бегут дужки.
fn pipe(pen: &mut Pen, lit: bool) {
    pen.rect((-95.0, -41.0, 190.0, 82.0), Rgba::opaque(0x384C58));
    pen.rect((-95.0, 22.0, 190.0, 19.0), SNOW);
    pen.rect((-10.0, -34.0, 20.0, 58.0), Rgba::opaque(0x8A8F98));
    pen.rect((-14.0, -38.0, 28.0, 8.0), Rgba::opaque(0x6B7079));
    if !lit {
        return;
    }
    for (side, turn) in [(-1.0, PI), (1.0, 0.0)] {
        for ring in [10.0, 19.0] {
            let sweep = (turn - 0.6, turn + 0.6);
            pen.arc((side * 14.0, -6.0), ring, sweep, 10, 3.0, AMBER);
        }
    }
}

/// Открытка сзади: точка, точка, тире и два уха Уголька.
fn card_back(pen: &mut Pen) {
    pen.rect((-101.0, -47.0, 202.0, 94.0), PAPER);
    for (x, wide) in [(-52.0, 12.0), (-24.0, 12.0), (6.0, 46.0)] {
        pen.rect((x, -6.0, wide, 12.0), INK);
    }
    for x in [-74.0, 74.0] {
        pen.shape(&[(x - 7.0, 40.0), (x, 24.0), (x + 7.0, 40.0)], INK);
    }
}

/// Дом с двумя трубами: почта Снега.
fn house(pen: &mut Pen, lit: bool) {
    pen.rect((-95.0, -41.0, 190.0, 82.0), Rgba::opaque(0x384C58));
    pen.rect((-29.0, 0.0, 58.0, 29.0), Rgba::opaque(0xB59A80));
    for x in [-21.0, 7.0] {
        pen.rect((x, -24.0, 8.0, 18.0), Rgba::opaque(0x846E67));
    }
    pen.shape(&[(-38.0, 1.0), (0.0, -20.0), (38.0, 1.0)], SNOW);
    let window = if lit { AMBER } else { Rgba::opaque(0x4A4543) };
    pen.disk((0.0, 12.0), 6.0, window);
}

/// Стена кузницы: окно с рыжим светом, под ним лужа, и в ней мигает белый огонёк.
fn shutter(pen: &mut Pen, lit: bool) {
    const FRAME: Rgba = Rgba::opaque(0x33252A);
    pen.rect((-76.0, -46.0, 152.0, 66.0), Rgba::opaque(0x6B4A3A));
    pen.rect((-22.0, -36.0, 44.0, 40.0), Rgba::opaque(0xFF9A4D));
    pen.frame((-22.0, -36.0, 44.0, 40.0), 3.0, FRAME);
    pen.line((0.0, -36.0), (0.0, 4.0), 2.0, FRAME);
    for x in [-38.0, 38.0] {
        pen.rect((x - 8.0, -36.0, 16.0, 40.0), WOOD);
        for slat in 0..4 {
            let y = -30.0 + f64::from(slat) * 10.0;
            pen.line((x - 6.0, y), (x + 6.0, y), 2.0, WOOD_DARK);
        }
    }
    pen.line((-46.0, 38.0), (46.0, 38.0), 5.0, AQUA);
    if lit {
        pen.line((-10.0, 34.0), (12.0, 34.0), 3.0, Rgba::WHITE);
    }
}

/// Печка без огня и маяк с треснувшим стеклом.
fn fault(pen: &mut Pen) {
    let (x, y) = (-66.0, 4.0);
    pen.rect((x + 8.0, y - 46.0, 10.0, 26.0), Rgba::opaque(0x6F5A54));
    pen.rect((x - 24.0, y - 22.0, 48.0, 46.0), Rgba::opaque(0x8A6A5C));
    pen.rect((x - 14.0, y, 28.0, 18.0), Rgba::opaque(0x241F25));
    for flake in 0..3 {
        let i = f64::from(flake);
        pen.disk((x - 34.0 + i * 4.0, y - 34.0 - i * 7.0), 2.0, FROST);
    }
    let tower = [(50.0, 28.0), (82.0, 28.0), (76.0, -12.0), (56.0, -12.0)];
    pen.shape(&tower, Rgba::opaque(0xC9C2B8));
    pen.rect((53.0, -34.0, 26.0, 22.0), Rgba::opaque(0x50677A));
    let crack = [(59.0, -34.0), (67.0, -25.0), (62.0, -20.0), (72.0, -12.0)];
    pen.path(&crack, 2.0, Rgba::WHITE);
    pen.shape(&[(49.0, -34.0), (66.0, -46.0), (83.0, -34.0)], ROOF);
}

/// Три посылки с рисунками: перо, бокал и лапа.
fn parcels(pen: &mut Pen) {
    for x in PARCELS {
        let y = 6.0;
        pen.rect((x - 30.0, y - 26.0, 60.0, 52.0), Rgba::opaque(0xA47657));
        pen.frame((x - 30.0, y - 26.0, 60.0, 52.0), 2.0, INK);
        pen.rect((x - 18.0, y - 18.0, 36.0, 36.0), PAPER);
        if x < 0.0 {
            pen.line((x - 10.0, y + 12.0), (x + 10.0, y - 12.0), 2.0, INK);
            for barb in 0..4 {
                let i = f64::from(barb);
                let (u, v) = (x - 6.0 + i * 4.0, y + 7.0 - i * 5.0);
                pen.line((u, v), (u + 6.0, v + 1.0), 2.0, INK);
                pen.line((u, v), (u - 1.0, v - 6.0), 2.0, INK);
            }
        } else if x == 0.0 {
            pen.shape(
                &[(x - 9.0, y - 13.0), (x + 9.0, y - 13.0), (x, y + 1.0)],
                GLASS,
            );
            pen.line((x, y + 1.0), (x, y + 11.0), 2.0, INK);
            pen.line((x - 6.0, y + 12.0), (x + 6.0, y + 12.0), 2.0, INK);
        } else {
            pen.disk((x, y + 5.0), 7.0, INK);
            for (dx, dy) in [(-8.0, -7.0), (0.0, -10.0), (8.0, -7.0)] {
                pen.disk((x + dx, y + dy), 3.0, INK);
            }
        }
    }
}

/// Складной мост и фонари для тёмного хода. Выбранный набор — в жёлтой рамке.
fn kits(pen: &mut Pen, chosen: u8) {
    for (number, x) in (1..).zip(KITS) {
        let card = (x - 58.0, -40.0, 116.0, 80.0);
        pen.rect(card, Rgba::opaque(0x2A3646));
        if chosen == number {
            pen.frame(card, 3.0, AMBER);
        } else {
            pen.frame(card, 1.0, Rgba::opaque(0x526274));
        }
        if number == 1 {
            pen.rect((x - 50.0, 8.0, 22.0, 26.0), STONE);
            pen.rect((x + 28.0, 8.0, 22.0, 26.0), STONE);
            pen.line((x - 32.0, 6.0), (x + 32.0, 6.0), 6.0, WOOD);
            pen.line((x - 32.0, -10.0), (x + 32.0, -10.0), 2.0, WOOD);
            for post in 0..5 {
                let x = x - 32.0 + f64::from(post) * 16.0;
                pen.line((x, 6.0), (x, -10.0), 2.0, WOOD);
            }
        } else {
            let lane = [(-46.0, 22.0), (-12.0, 22.0), (-12.0, -14.0), (46.0, -14.0)];
            let lane = lane.map(|(dx, y)| (x + dx, y));
            pen.path(&lane, 8.0, Rgba::opaque(0x515E70));
            for lamp in lane {
                pen.disk(lamp, 6.0, AMBER);
            }
        }
    }
}

/// Три лампы пульта. У пульта проверки первая — питание, а две другие краснеют: там поломка.
fn lamps(pen: &mut Pen, is_lit: impl Fn(u8) -> bool, checks: bool) {
    const DARK: Rgba = Rgba::opaque(0x3A1D1D);
    for (i, x) in (0..).zip(LAMPS) {
        if i < 2 {
            pen.line((x, 0.0), (x + 62.0, 0.0), 4.0, Rgba::opaque(0x72625E));
        }
        let lit = is_lit(i);
        let is_fault = lit && i > 0 && checks;
        let ink = match (lit, is_fault) {
            (_, true) => EYE,
            (true, _) => AMBER,
            _ => Rgba::opaque(0x65707A),
        };
        pen.disk((x, 0.0), 11.0, ink);
        if is_fault {
            pen.line((x - 5.0, -5.0), (x + 5.0, 5.0), 3.0, DARK);
            pen.line((x - 5.0, 5.0), (x + 5.0, -5.0), 3.0, DARK);
        }
    }
}

/// Доска заказов на двух столбиках, на ней три листка — те же заказы, что на кнопках.
fn order(pen: &mut Pen) {
    for x in [-92.0, 84.0] {
        pen.rect((x, 0.0, 8.0, 46.0), WOOD_DARK);
    }
    pen.rect((-104.0, -46.0, 208.0, 58.0), WOOD);
    pen.frame((-104.0, -46.0, 208.0, 58.0), 2.0, INK);
    for x in SHEETS {
        let y = -17.0;
        pen.rect((x - 26.0, y - 23.0, 52.0, 46.0), PAPER);
        pen.disk((x, y - 19.0), 3.0, RED);
        if x < 0.0 {
            pen.rect((x - 20.0, y - 4.0, 18.0, 11.0), Rgba::opaque(0xB5523B));
            pen.line((x - 20.0, y + 1.0), (x - 2.0, y + 1.0), 1.0, PAPER);
            pen.line((x - 11.0, y - 4.0), (x - 11.0, y + 1.0), 1.0, PAPER);
            pen.rect((x + 4.0, y - 9.0, 14.0, 17.0), GLASS);
            pen.line((x + 7.0, y - 6.0), (x + 11.0, y - 2.0), 1.0, Rgba::WHITE);
        } else if x == 0.0 {
            for low in [y, y + 7.0] {
                pen.rect((x - 21.0, low - 6.0, 19.0, 6.0), WOOD_DARK);
                pen.disk((x - 21.0, low - 3.0), 3.0, WOOD);
            }
            pen.rect((x + 4.0, y - 9.0, 15.0, 17.0), Rgba::opaque(0xCFE3B0));
            let road = [(6.0, 5.0), (10.0, 0.0), (14.0, 2.0), (17.0, -6.0)];
            pen.path(&road.map(|(dx, dy)| (x + dx, y + dy)), 1.0, RED);
        } else {
            for (dx, dy) in [(-14.0, 3.0), (-7.0, -3.0), (-17.0, -5.0), (-6.0, 5.0)] {
                pen.disk((x + dx, y + dy), 4.0, COAL);
            }
            let lens = (x + 11.0, y);
            pen.disk(lens, 8.0, GLASS);
            pen.arc(lens, 8.0, (0.0, TAU), 20, 1.5, INK);
            pen.arc(lens, 5.0, (PI * 1.1, PI * 1.5), 6, 1.5, Rgba::WHITE);
        }
    }
}

/// Грузовые сани с тем, что на них уже погрузили. Рычаг тормоза опущен — стоят, поднят — едут за котиком.
fn sled(pen: &mut Pen, braked: bool, found: &[Station]) {
    pen.line((-124.0, 34.0), (124.0, 34.0), 3.0, SNOW);
    sled_at(pen, (0.0, 6.0), 1.0, braked);
    if !found.contains(&Station::Unload) {
        for (station, x) in [(Station::Coal, -26.0), (Station::Lens, 18.0)] {
            if found.contains(&station) {
                crate_at(pen, (x, -3.0));
            }
        }
    }
    if !braked {
        for y in [-4.0, 8.0, 20.0] {
            pen.line((-122.0, y), (-96.0, y), 2.0, AQUA.alpha(0.6));
        }
    }
}

fn sled_at(pen: &mut Pen, (x, y): (f64, f64), s: f64, braked: bool) {
    let at = |dx: f64, dy: f64| (x + dx * s, y + dy * s);
    pen.line(at(-70.0, 22.0), at(64.0, 22.0), 4.0 * s, AQUA);
    pen.line(at(64.0, 22.0), at(80.0, 8.0), 4.0 * s, AQUA);
    for post in [-52.0, -8.0, 36.0] {
        pen.line(at(post, 12.0), at(post, 22.0), 3.0 * s, INK);
    }
    let (left, top) = at(-68.0, 2.0);
    let deck = (left, top, 134.0 * s, 12.0 * s);
    pen.rect(deck, WOOD);
    pen.frame(deck, 2.0, INK);
    pen.line(at(66.0, 6.0), at(92.0, -14.0), 2.0 * s, WOOD_DARK);
    let handle = if braked {
        at(-80.0, 28.0)
    } else {
        at(-70.0, -18.0)
    };
    pen.line(at(-62.0, 4.0), handle, 4.0 * s, AMBER);
}

fn crate_at(pen: &mut Pen, (x, y): (f64, f64)) {
    pen.rect((x - 14.0, y - 11.0, 28.0, 22.0), WOOD);
    pen.rect((x - 3.0, y - 11.0, 6.0, 22.0), AMBER);
    pen.frame((x - 14.0, y - 11.0, 28.0, 22.0), 2.0, INK);
}

/// Пунктирная стрелка: что куда нести.
fn arrow(pen: &mut Pen, from: (f64, f64), to: (f64, f64)) {
    let (a, b) = (Vec2::new(from.0, from.1), Vec2::new(to.0, to.1));
    let way = (b - a).normalized();
    let length = a.distance_to(b);
    let point = |at: Vec2| (at.x(), at.y());
    let mut done = 0.0;
    while done < length - 12.0 {
        let end = (done + 7.0).min(length - 12.0);
        pen.line(point(a + way * done), point(a + way * end), 3.0, AMBER);
        done += 12.0;
    }
    let side = Vec2::new(-way.y(), way.x());
    let back = b - way * 12.0;
    pen.shape(
        &[to, point(back + side * 7.0), point(back - side * 7.0)],
        AMBER,
    );
}

/// Груз у метки и сани рядом, а у ангара наоборот — с саней в ангар.
fn load(pen: &mut Pen, station: Option<Station>) {
    pen.line((-124.0, 34.0), (124.0, 34.0), 3.0, SOIL);
    if station == Some(Station::Unload) {
        let hall = 62.0;
        pen.rect((hall - 56.0, -28.0, 112.0, 62.0), Rgba::opaque(0x4C5A6B));
        pen.shape(
            &[(hall - 64.0, -26.0), (hall, -48.0), (hall + 64.0, -26.0)],
            ROOF,
        );
        pen.rect((hall - 30.0, -10.0, 60.0, 44.0), Rgba::opaque(0x2B3340));
        for x in [hall - 10.0, hall + 10.0] {
            pen.line((x, -10.0), (x, 34.0), 2.0, Rgba::opaque(0x3E4A5A));
        }
        sled_at(pen, (-74.0, 12.0), 0.55, true);
        crate_at(pen, (-90.0, 3.0));
        crate_at(pen, (-60.0, 3.0));
        return arrow(pen, (-40.0, -18.0), (-6.0, -18.0));
    }
    let x = -74.0;
    crate_at(pen, (x, 23.0));
    if station == Some(Station::Coal) {
        for (dx, y) in [(-8.0, 9.0), (0.0, 7.0), (8.0, 9.0), (-4.0, 3.0), (5.0, 3.0)] {
            pen.disk((x + dx, y), 5.0, COAL);
        }
    } else {
        // Линза из сада Мятки: стекло над ящиком, вокруг цветы.
        pen.disk((x, -8.0), 15.0, GLASS);
        pen.arc((x, -8.0), 15.0, (0.0, TAU), 28, 2.0, INK);
        pen.arc((x, -8.0), 10.0, (PI * 1.1, PI * 1.55), 8, 2.0, Rgba::WHITE);
        for (dx, y) in [(-36.0, 26.0), (-28.0, 30.0), (30.0, 28.0)] {
            pen.line((x + dx, y), (x + dx, y + 8.0), 2.0, GRASS);
            pen.disk((x + dx, y), 4.0, Rgba::opaque(0xF08BB0));
        }
    }
    sled_at(pen, (66.0, 12.0), 0.6, true);
    arrow(pen, (-40.0, -2.0), (18.0, -2.0));
}

/// Тень с огоньками глаз.
fn shade(pen: &mut Pen, (x, y): (f64, f64), s: f64) {
    let at = |dx: f64, dy: f64| (x + dx * s, y + dy * s);
    pen.disk(at(0.0, -4.0), 18.0 * s, SHADE);
    let (left, top) = at(-18.0, -4.0);
    pen.rect((left, top, 36.0 * s, 16.0 * s), SHADE);
    for wisp in [-12.0, 0.0, 12.0] {
        pen.disk(at(wisp, 12.0), 6.0 * s, SHADE);
    }
    pen.disk(at(-6.0, -6.0), 3.0 * s, EYE);
    pen.disk(at(6.0, -6.0), 3.0 * s, EYE);
}

/// Пробная тень: свет её гонит, удар лапой — тоже.
fn trial(pen: &mut Pen, age: f64) {
    const PAD: Rgba = Rgba::opaque(0xF3C6B8);
    pen.line((-124.0, 36.0), (124.0, 36.0), 3.0, SOIL);
    let beam = [(-90.0, -6.0), (-18.0, -34.0), (-18.0, 28.0), (-90.0, 8.0)];
    pen.shape(&beam, AMBER.alpha(0.25));
    pen.rect((-112.0, 8.0, 22.0, 28.0), STONE_DARK);
    pen.rect((-108.0, -8.0, 16.0, 18.0), AMBER);
    shade(pen, (12.0, 6.0 + sin(age * 3.0) * 3.0), 1.0);
    pen.disk((86.0, 14.0), 11.0, PAD);
    for (dx, dy) in [(-12.0, -6.0), (-4.0, -12.0), (5.0, -12.0), (13.0, -6.0)] {
        pen.disk((86.0 + dx, 6.0 + dy), 4.5, PAD);
    }
}

/// Почтовая сумка висит на крюке у лианы.
fn vine(pen: &mut Pen) {
    pen.line((-46.0, -50.0), (-46.0, 46.0), 4.0, GRASS);
    for leaf in 0..4 {
        let (x, y) = (f64::from(leaf % 2) * 8.0, f64::from(leaf) * 22.0);
        pen.disk((x - 50.0, y - 34.0), 5.0, GRASS);
    }
    pen.line((-46.0, -40.0), (24.0, -40.0), 4.0, WOOD_DARK);
    pen.arc((14.0, -32.0), 6.0, (-PI * 0.5, PI * 0.9), 10, 3.0, STONE);
    let (x, y) = (14.0, 8.0);
    pen.line((14.0, -26.0), (x - 26.0, y - 16.0), 2.0, WOOD_DARK);
    pen.line((14.0, -26.0), (x + 26.0, y - 16.0), 2.0, WOOD_DARK);
    pen.rect((x - 28.0, y - 16.0, 56.0, 40.0), Rgba::opaque(0x8A6A4A));
    pen.rect((x - 12.0, y + 6.0, 24.0, 14.0), PAPER);
    let flap = [(x - 28.0, y - 16.0), (x + 28.0, y - 16.0), (x, y + 4.0)];
    pen.shape(&flap, Rgba::opaque(0x6F5338));
    pen.frame((x - 28.0, y - 16.0, 56.0, 40.0), 2.0, INK);
    pen.disk((x, y + 1.0), 3.0, AMBER);
}

/// Листок заказа — уголь и линза — несут на склад.
fn manifest(pen: &mut Pen) {
    let x = -64.0;
    pen.rect((x - 34.0, -44.0, 68.0, 88.0), PAPER);
    pen.frame((x - 34.0, -44.0, 68.0, 88.0), 2.0, INK);
    for (dx, y) in [(-20.0, -22.0), (-14.0, -27.0), (-24.0, -28.0)] {
        pen.disk((x + dx, y), 4.0, COAL);
    }
    pen.line((x - 6.0, -24.0), (x + 24.0, -24.0), 2.0, INK);
    pen.disk((x - 19.0, 4.0), 7.0, GLASS);
    pen.arc((x - 19.0, 4.0), 7.0, (0.0, TAU), 16, 1.5, INK);
    pen.line((x - 6.0, 4.0), (x + 24.0, 4.0), 2.0, INK);
    pen.line(
        (x - 24.0, 28.0),
        (x + 24.0, 28.0),
        2.0,
        Rgba::opaque(0x9E8F7A),
    );
    let (x, y) = (68.0, 6.0);
    pen.shape(
        &[(x - 46.0, y - 22.0), (x, y - 48.0), (x + 46.0, y - 22.0)],
        ROOF,
    );
    pen.rect((x - 40.0, y - 22.0, 80.0, 50.0), WOOD);
    pen.rect((x - 16.0, y - 2.0, 32.0, 30.0), WOOD_DARK);
    for dx in [-8.0, 0.0, 8.0] {
        pen.line(
            (x + dx, y - 2.0),
            (x + dx, y + 28.0),
            1.0,
            Rgba::opaque(0x5E4234),
        );
    }
    arrow(pen, (-24.0, 0.0), (18.0, 0.0));
}

/// Навес на двух столбах, под ним две балки для моста.
fn timber(pen: &mut Pen) {
    pen.line((-124.0, 38.0), (124.0, 38.0), 3.0, SOIL);
    pen.line((-84.0, 38.0), (-84.0, -27.0), 5.0, WOOD_DARK);
    pen.line((84.0, 38.0), (84.0, -19.0), 5.0, WOOD_DARK);
    let roof = [
        (-104.0, -38.0),
        (104.0, -28.0),
        (104.0, -18.0),
        (-104.0, -28.0),
    ];
    pen.shape(&roof, Rgba::opaque(0x6A4F3F));
    for row in 0..2 {
        let i = f64::from(row);
        let (x, y) = (-70.0 + i * 6.0, 30.0 - i * 11.0);
        let beam = (x, y - 5.0, 140.0 - i * 12.0, 10.0);
        pen.rect(beam, WOOD);
        pen.frame(beam, 1.5, INK);
        pen.disk((x, y), 4.0, Rgba::opaque(0xD9A57F));
    }
}

/// Ворота в каменной стене подняты, вода ушла: за ними сухая нижняя дорога.
fn gate(pen: &mut Pen) {
    let (left, top, wide, tall) = (-112.0, -44.0, 224.0, 82.0);
    pen.rect((left, top, wide, tall), STONE_DARK);
    for row in 1..4 {
        let y = top + f64::from(row) * 20.0;
        pen.line((left, y), (left + wide, y), 1.0, ROCK);
    }
    for row in 0..4 {
        let y = f64::from(row) * 20.0;
        let mut x = if row % 2 == 1 { 16.0 } else { 32.0 };
        while x < wide {
            let low = (y + 20.0).min(tall);
            pen.line((left + x, top + y), (left + x, top + low), 1.0, ROCK);
            x += 32.0;
        }
    }
    pen.rect((-36.0, -24.0, 72.0, 62.0), Rgba::opaque(0x1F2733));
    for i in 0..5 {
        let x = -30.0 + f64::from(i) * 15.0;
        pen.line((x, -24.0), (x, -8.0), 3.0, AMBER);
    }
    pen.line((-36.0, -8.0), (36.0, -8.0), 3.0, AMBER);
    pen.line((-36.0, 37.0), (36.0, 37.0), 4.0, Rgba::opaque(0x8A7A62));
    pen.line((-112.0, 40.0), (-60.0, 40.0), 2.0, AQUA.alpha(0.7));
    pen.line((60.0, 40.0), (112.0, 40.0), 2.0, AQUA.alpha(0.7));
}

/// Пустая полка, а по мокрой земле от неё уходит след колёс.
fn tracks(pen: &mut Pen) {
    const RUT: Rgba = Rgba::opaque(0x3A2E2A);
    pen.rect((-124.0, 20.0, 248.0, 24.0), Rgba::opaque(0x6B5A4E));
    pen.rect((-104.0, -28.0, 76.0, 7.0), WOOD);
    for x in [-98.0, -40.0] {
        pen.line((x, -21.0), (x + 8.0, -10.0), 3.0, WOOD_DARK);
    }
    pen.arc((-66.0, -38.0), 9.0, (0.0, TAU), 16, 2.0, GLASS.alpha(0.5));
    for i in 0..9 {
        let (x, y) = (-70.0 + f64::from(i) * 22.0, 34.0 - f64::from(i) * 1.2);
        pen.line((x, y - 6.0), (x + 12.0, y - 6.0), 3.0, RUT);
        pen.line((x + 4.0, y + 2.0), (x + 16.0, y + 2.0), 3.0, RUT);
    }
}

/// Узкий проход понизу: под скалой ползёт тень. Её остановит стена.
fn west(pen: &mut Pen, age: f64) {
    let rock = [
        (-124.0, -46.0),
        (124.0, -46.0),
        (124.0, -4.0),
        (-124.0, 4.0),
    ];
    pen.shape(&rock, ROCK);
    pen.rect((-124.0, 34.0, 248.0, 12.0), SOIL);
    shade(pen, (-50.0 + sin(age * 2.0) * 6.0, 22.0), 0.6);
    pen.rect((38.0, 2.0, 24.0, 32.0), STONE);
    for y in [10.0, 18.0, 26.0] {
        pen.line((38.0, y), (62.0, y), 1.0, STONE_DARK);
    }
    pen.frame((38.0, 2.0, 24.0, 32.0), 2.0, INK);
}

/// Уступ над площадкой: фонарь светит, и тень улетает от света.
fn east(pen: &mut Pen, age: f64) {
    pen.line((-124.0, 40.0), (60.0, 40.0), 3.0, SOIL);
    pen.shape(
        &[(40.0, -6.0), (124.0, -6.0), (124.0, 46.0), (60.0, 46.0)],
        ROCK,
    );
    let beam = [(66.0, -24.0), (-60.0, -46.0), (-60.0, 6.0), (66.0, -10.0)];
    pen.shape(&beam, AMBER.alpha(0.22));
    pen.rect((72.0, -28.0, 20.0, 22.0), STONE_DARK);
    pen.rect((66.0, -24.0, 8.0, 14.0), AMBER);
    let (x, y) = (-84.0, -16.0 + sin(age * 3.0) * 4.0);
    for side in [-1.0, 1.0] {
        let wing = [(8.0, -4.0), (26.0, -14.0), (16.0, 4.0)];
        pen.shape(&wing.map(|(dx, dy)| (x + side * dx, y + dy)), SHADE);
    }
    shade(pen, (x, y), 0.55);
}

/// Ящик с оранжевой лентой на снегу, рядом следы маленьких лап.
fn ribbon_crate(pen: &mut Pen) {
    const PRINT: Rgba = Rgba::opaque(0x9AA3B0);
    pen.rect((-124.0, 30.0, 248.0, 16.0), SNOW);
    let (x, y) = (-40.0, 2.0);
    pen.rect((x - 36.0, y - 28.0, 72.0, 56.0), WOOD);
    pen.rect((x - 5.0, y - 28.0, 10.0, 56.0), RIBBON);
    pen.rect((x - 36.0, y - 4.0, 72.0, 8.0), RIBBON);
    pen.frame((x - 36.0, y - 28.0, 72.0, 56.0), 2.0, INK);
    pen.disk((x - 7.0, y - 31.0), 6.0, RIBBON);
    pen.disk((x + 7.0, y - 31.0), 6.0, RIBBON);
    for i in 0..4 {
        let (x, y) = (20.0 + f64::from(i) * 26.0, 38.0 - f64::from(i % 2) * 6.0);
        pen.disk((x, y), 3.0, PRINT);
        for toe in [-3.0, 0.0, 3.0] {
            pen.disk((x + toe, y - 4.0), 1.5, PRINT);
        }
    }
}

/// Холодная печка на почте Снега, рядом уголь из Мурграда.
fn stove(pen: &mut Pen) {
    pen.line((-124.0, 34.0), (124.0, 34.0), 3.0, SOIL);
    let (x, y) = (-20.0, 4.0);
    pen.rect((x + 10.0, y - 50.0, 12.0, 28.0), Rgba::opaque(0x6F5A54));
    pen.rect((x - 30.0, y - 24.0, 60.0, 54.0), Rgba::opaque(0x8A6A5C));
    pen.rect((x - 18.0, y, 36.0, 22.0), Rgba::opaque(0x241F25));
    pen.frame((x - 30.0, y - 24.0, 60.0, 54.0), 2.0, INK);
    for flake in 0..4 {
        let i = f64::from(flake);
        pen.disk((x - 48.0 + i * 5.0, y - 40.0 + i * 8.0), 2.5, FROST);
    }
    for lump in [
        (56.0, 27.0),
        (68.0, 27.0),
        (62.0, 19.0),
        (80.0, 28.0),
        (74.0, 20.0),
    ] {
        pen.disk(lump, 6.0, COAL);
    }
    arrow(pen, (46.0, 8.0), (14.0, 8.0));
}

/// Ступеньки или уступы скалы вверх, наверху маяк.
fn climb(pen: &mut Pen, is_rocky: bool) {
    pen.line((-124.0, 40.0), (124.0, 40.0), 3.0, SOIL);
    for i in 0..5 {
        let (x, top) = (-112.0 + f64::from(i) * 30.0, 28.0 - f64::from(i) * 14.0);
        if is_rocky {
            let ledge = [
                (x, top + 4.0),
                (x + 12.0, top),
                (x + 30.0, top + 3.0),
                (x + 30.0, 40.0),
                (x, 40.0),
            ];
            pen.shape(&ledge, if i % 2 == 1 { ROCK } else { STONE_DARK });
        } else {
            pen.rect((x, top, 30.0, 40.0 - top), WOOD);
            pen.frame((x, top, 30.0, 40.0 - top), 1.5, INK);
        }
    }
    let x = 84.0;
    let tower = [
        (x - 14.0, 40.0),
        (x + 14.0, 40.0),
        (x + 9.0, -14.0),
        (x - 9.0, -14.0),
    ];
    pen.shape(&tower, Rgba::opaque(0xC9C2B8));
    pen.rect((x - 12.0, 4.0, 24.0, 5.0), RED);
    pen.rect((x - 10.0, 20.0, 20.0, 5.0), RED);
    pen.rect((x - 11.0, -32.0, 22.0, 18.0), Rgba::opaque(0x50677A));
    pen.disk((x, -23.0), 5.0, AMBER);
    pen.shape(&[(x - 15.0, -32.0), (x, -44.0), (x + 15.0, -32.0)], ROOF);
}
