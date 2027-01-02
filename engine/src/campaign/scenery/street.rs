//! Письмо мастера: четыре домика на выбор — чайник, башмак, рыбка и клубок, — колышки на пустых участках, молоток в лапе и
//! табличка, на которой нечего написать.

use super::{lerp, Site, COLD, FRAME, TIMBER, WARM};
use crate::{
    campaign::{
        sketch::{Pen, AMBER, PAPER},
        Station,
    },
    canvas::Canvas,
    catalog::Rgba,
    knock::halo,
    math::{cos, sin, Vec2},
    world::{House, HITS, SHAPES},
};
use core::f64::consts::{PI, TAU};

const fn c(rgb: u32) -> Rgba {
    Rgba::opaque(rgb)
}

const GLOW: Rgba = Rgba::rgb(1.0, 0.8, 0.45);
const WOOD: Rgba = c(0xC99A62);
const STEEL: Rgba = c(0xAEB8C4);
/// Какой величины домик после каждого удара: сперва маленький, с третьего — целый. Вырастает он за столько секунд, с подскоком.
const GROWTH: [f64; HITS as usize + 1] = [0.15, 0.5, 0.76, 1.0];
const POP: f64 = 0.34;
/// Тот, что ещё выбирают, — полупрозрачный.
const GHOST: f64 = 0.62;
/// Молотком машут столько секунд.
const SWING: f64 = 0.26;
/// Табличка: где стоит её столбик, высота и сама дощечка.
const POST: f64 = 62.0;
const BOARD: (f64, f64) = (34.0, 24.0);
/// Окна зажигаются на этой доле суток и разгораются столько.
const DUSK: f64 = 0.555;
const KINDLES: f64 = 0.05;

/// Круглые окошки каждого домика: середина и радиус.
const WINDOWS: [&[(f64, f64, f64)]; SHAPES as usize] = [
    &[(-16.0, -42.0, 7.0), (17.0, -42.0, 7.0)],
    &[(-16.0, -54.0, 8.0), (31.0, -23.0, 5.0)],
    &[(25.0, -40.0, 8.0), (-20.0, -36.0, 5.0)],
    &[(-17.0, -46.0, 7.0), (17.0, -46.0, 7.0)],
];
/// Где у каждого дверь и какого она цвета.
const DOORS: [(f64, u32); SHAPES as usize] = [
    (0.0, 0xE0785A),
    (-14.0, 0x4F8FB0),
    (3.0, 0x3F8A7C),
    (0.0, 0x8B6BD6),
];
/// Откуда идёт дымок.
const SMOKE: [(f64, f64); SHAPES as usize] = [
    (0.0, -88.0),
    (-31.0, -106.0),
    (-14.0, -84.0),
    (22.0, -104.0),
];

/// Чайник: носик, ручка и крышка с шишечкой, а в шишечке — труба.
fn kettle(pen: &mut Pen) {
    let (dark, base, light) = (c(0x2F7C86), c(0x47A3AB), c(0x7FD0D2));
    pen.shape(
        &[
            (-26.0, -40.0),
            (-28.0, -20.0),
            (-60.0, -56.0),
            (-52.0, -60.0),
        ],
        dark,
    );
    pen.rect((-66.0, -63.0, 17.0, 6.0), base);
    pen.arc((34.0, -36.0), 18.0, (-PI * 0.5, PI * 0.5), 18, 6.0, dark);
    pen.disk((0.0, -36.0), 37.0, dark);
    pen.disk((-2.0, -38.0), 34.0, base);
    pen.disk((-16.0, -56.0), 7.0, light);
    pen.rect((-27.0, -5.0, 54.0, 5.0), dark);
    pen.shape(
        &[(-25.0, -66.0), (-15.0, -77.0), (15.0, -77.0), (25.0, -66.0)],
        c(0xD9534A),
    );
    pen.rect((-27.0, -68.0, 54.0, 5.0), c(0xB33F3B));
    pen.rect((-4.0, -88.0, 8.0, 12.0), AMBER);
}

/// Башмак: в голенище — комнаты, на нём крыша, а спереди шнурки.
fn shoe(pen: &mut Pen) {
    let (dark, base, light) = (c(0x8E4634), c(0xC06A48), c(0xE39A6A));
    pen.disk((31.0, -23.0), 21.0, dark);
    pen.disk((30.0, -24.0), 19.0, base);
    pen.rect((-42.0, -72.0, 50.0, 66.0), dark);
    pen.rect((-40.0, -72.0, 46.0, 66.0), base);
    pen.shape(
        &[(6.0, -62.0), (34.0, -42.0), (34.0, -6.0), (6.0, -6.0)],
        base,
    );
    pen.disk((38.0, -32.0), 5.0, light);
    for step in 0..3 {
        let (x, y) = (8.0 + 8.0 * f64::from(step), -56.0 + 6.0 * f64::from(step));
        pen.line((x, y), (x + 9.0, y + 9.0), 2.0, PAPER);
        pen.line((x + 9.0, y), (x, y + 9.0), 2.0, PAPER);
    }
    pen.rect((-46.0, -7.0, 99.0, 7.0), c(0x4A3530));
    pen.rect((-46.0, -7.0, 99.0, 2.0), c(0x6E5048));
    pen.rect((-36.0, -104.0, 10.0, 26.0), c(0x8A7F78));
    pen.rect((-38.0, -106.0, 14.0, 4.0), c(0xA89C94));
    pen.shape(
        &[(-52.0, -72.0), (-17.0, -98.0), (18.0, -72.0)],
        c(0x4F7FA8),
    );
    pen.rect((-52.0, -74.0, 70.0, 5.0), c(0x3A6489));
}

/// Рыбка: чешуя из черепицы, хвост торчит за дом, а глаз — круглое окно.
fn fish(pen: &mut Pen) {
    let (dark, base, light) = (c(0xC46A2E), c(0xF09A45), c(0xFFD08A));
    for (tip, root) in [(-62.0, -38.0), (-12.0, -32.0)] {
        pen.shape(&[(-36.0, root), (-68.0, tip), (-56.0, -35.0)], dark);
    }
    pen.shape(&[(-22.0, -58.0), (-4.0, -82.0), (20.0, -60.0)], dark);
    pen.rect((-18.0, -84.0, 8.0, 18.0), c(0x8A7F78));
    let ellipse = |half: f64, tall: f64, low: f64| {
        (0..28).map(move |i| {
            let turn = TAU * f64::from(i) / 28.0;
            (half * cos(turn), -35.0 + low + tall * sin(turn))
        })
    };
    let body: alloc::vec::Vec<_> = ellipse(48.0, 30.0, 0.0).collect();
    pen.shape(&body, dark);
    let body: alloc::vec::Vec<_> = ellipse(46.0, 28.0, -1.0).collect();
    pen.shape(&body, base);
    let belly: alloc::vec::Vec<_> = ellipse(34.0, 13.0, 12.0).collect();
    pen.shape(&belly, light);
    for (row, shift) in [(-52.0, 0.0), (-44.0, 5.0), (-36.0, 0.0), (-28.0, 5.0)] {
        for i in 0..3 {
            let x = -30.0 + shift + 10.0 * f64::from(i);
            pen.arc((x, row), 5.0, (0.2, PI - 0.2), 8, 2.0, dark);
        }
    }
    pen.line((38.0, -27.0), (46.0, -30.0), 2.0, c(0x7A3A1C));
    for x in [-24.0, 18.0] {
        pen.rect((x, -9.0, 9.0, 9.0), c(0x8A7F78));
    }
}

/// Клубок: нитки в три стороны, ушки, а вместо трубы — спица.
fn yarn(pen: &mut Pen) {
    let (dark, base, light) = (c(0xB95A7E), c(0xE98BA8), c(0xFBC2D2));
    pen.line((8.0, -60.0), (30.0, -104.0), 4.0, TIMBER);
    pen.disk((30.0, -105.0), 4.0, AMBER);
    for way in [-1.0, 1.0] {
        pen.shape(
            &[(way * 31.0, -56.0), (way * 28.0, -88.0), (way * 7.0, -70.0)],
            dark,
        );
        pen.shape(
            &[
                (way * 26.0, -60.0),
                (way * 25.0, -80.0),
                (way * 12.0, -68.0),
            ],
            light,
        );
    }
    pen.disk((0.0, -37.0), 38.0, dark);
    pen.disk((0.0, -38.0), 36.0, base);
    for (x, y, radius, from, to) in [
        (-30.0, -14.0, 34.0, -1.5, 0.1),
        (-30.0, -14.0, 44.0, -1.35, -0.1),
        (26.0, -68.0, 30.0, 1.1, 2.9),
        (26.0, -68.0, 40.0, 1.3, 2.7),
        (30.0, -10.0, 26.0, 3.3, 4.6),
    ] {
        pen.arc((x, y), radius, (from, to), 18, 2.0, dark);
    }
    pen.disk((-14.0, -62.0), 5.0, light);
    let thread = [
        (28.0, -4.0),
        (40.0, -1.0),
        (50.0, -4.0),
        (60.0, -1.0),
        (68.0, -3.0),
    ];
    pen.path(&thread, 3.0, base);
}

/// Дверь с кошачьими ушками, как на всех домиках этого города.
fn door(pen: &mut Pen, x: f64, ink: Rgba) {
    pen.rect((x - 10.0, -23.0, 20.0, 23.0), FRAME);
    for way in [-1.0, 1.0] {
        pen.shape(
            &[
                (x + way * 10.0, -23.0),
                (x + way * 9.0, -32.0),
                (x + way * 2.0, -23.0),
            ],
            FRAME,
        );
    }
    pen.rect((x - 8.0, -21.0, 16.0, 21.0), ink);
    pen.rect((x - 8.0, -21.0, 16.0, 2.0), ink.lightened(0.3));
    pen.rect((x + 3.0, -11.0, 3.0, 3.0), AMBER);
}

fn window(pen: &mut Pen, (x, y, radius): (f64, f64, f64), glass: Rgba) {
    pen.disk((x, y), radius + 2.0, FRAME);
    pen.disk((x, y), radius, glass);
    pen.rect((x - 0.5, y - radius, 1.0, 2.0 * radius), FRAME);
    pen.rect((x - radius, y - 0.5, 2.0 * radius, 1.0), FRAME);
}

/// Домик целиком. Начало координат — земля под его серединой.
fn whole(pen: &mut Pen, shape: u8) {
    let shape = usize::from(shape) % WINDOWS.len();
    [kettle, shoe, fish, yarn][shape](pen);
    let (x, ink) = DOORS[shape];
    door(pen, x, c(ink));
    for &pane in WINDOWS[shape] {
        window(pen, pane, COLD);
    }
}

impl House {
    /// Во сколько раз он сейчас меньше целого.
    fn size(&self) -> f64 {
        let Some(before) = self.hits.checked_sub(1) else {
            return 1.0;
        };
        let share = (self.age / POP).min(1.0);
        let grown = lerp(
            GROWTH[usize::from(before)],
            GROWTH[usize::from(self.hits)],
            share,
        );
        grown * (1.0 + 0.16 * sin(share * PI))
    }

    fn is_whole(&self) -> bool {
        self.hits >= HITS
    }
}

impl Site<'_> {
    /// Три участка: на пустом — колышки и доски, на следующем — домик, который выбирают.
    pub(super) fn street(&self, canvas: &mut Canvas) {
        let houses = self.mission.houses();
        for station in [Station::HouseOne, Station::HouseTwo, Station::HouseThree] {
            let Some(foot) = self.foot(station) else {
                continue;
            };
            let house = houses.iter().find(|house| house.station == station);
            canvas.aside(foot, |canvas| {
                if house.is_none_or(|house| !house.is_whole()) {
                    plot(&mut Pen(canvas));
                }
                let Some(house) = house else {
                    return;
                };
                let light = match house.hits {
                    0 => GHOST + 0.14 * sin(self.age * 3.0),
                    _ => 1.0,
                };
                canvas.faded(light, |canvas| {
                    canvas.enlarged(house.size() as f32, |canvas| {
                        whole(&mut Pen(canvas), house.shape);
                    });
                });
                if house.is_whole() && house.age > POP {
                    self.smoke(&mut Pen(canvas), SMOKE[usize::from(house.shape)]);
                }
            });
        }
        self.name_plate(canvas);
    }

    fn smoke(&self, pen: &mut Pen, (x, y): (f64, f64)) {
        for i in 0..4 {
            let share = (self.age * 0.22 + f64::from(i) * 0.25) % 1.0;
            let drift = 9.0 * share + 2.0 * sin(self.age + f64::from(i));
            let light = 0.34 * (1.0 - share);
            pen.disk(
                (x + drift, y - 30.0 * share),
                3.0 + 4.0 * share,
                Rgba::WHITE.alpha(light),
            );
        }
    }

    /// Столбик с табличкой у последнего домика. На ней — только вопрос.
    fn name_plate(&self, canvas: &mut Canvas) {
        let Some(foot) = self
            .foot(Station::Plate)
            .filter(|_| self.is_done(Station::Plate))
        else {
            return;
        };
        let share = (self.mission.act.time / POP).min(1.0);
        let is_new = self.mission.found.last() == Some(&Station::Plate);
        let pop = if is_new {
            1.0 + 0.2 * sin(share * PI)
        } else {
            1.0
        };
        canvas.aside(foot.offset(POST, 0.0), |canvas| {
            canvas.enlarged(pop as f32, |canvas| {
                let mut pen = Pen(canvas);
                let (half, tall) = (BOARD.0 * 0.5, BOARD.1);
                pen.rect((-2.0, -22.0, 4.0, 22.0), TIMBER);
                pen.rect((-half, -22.0 - tall, BOARD.0, tall), TIMBER);
                pen.rect(
                    (-half + 2.0, -20.0 - tall, BOARD.0 - 4.0, tall - 4.0),
                    PAPER,
                );
                let light = 0.7 + 0.3 * sin(self.age * 3.0);
                question(&mut pen, (0.0, -24.0), 2.0, FRAME.alpha(light));
            });
        });
    }

    /// Вечером окна построенных домиков светятся.
    pub(super) fn street_panes(&self, canvas: &mut Canvas) {
        let light = ((self.world.clock.time - DUSK) / KINDLES).clamp(0.0, 1.0);
        if light <= 0.0 {
            return;
        }
        for house in self
            .mission
            .houses()
            .iter()
            .filter(|house| house.is_whole())
        {
            let Some(foot) = self.foot(house.station) else {
                continue;
            };
            canvas.aside(foot, |canvas| {
                for &(x, y, radius) in WINDOWS[usize::from(house.shape)] {
                    halo(
                        canvas,
                        Vec2::new(x, y),
                        radius * 3.4,
                        GLOW.alpha(0.3 * light),
                    );
                    window(&mut Pen(canvas), (x, y, radius), COLD.lerp(WARM, light));
                }
            });
        }
    }

    /// Молоток в лапе: поднят, пока выбирают, и опускается с каждым ударом.
    pub(super) fn street_hammer(&self, canvas: &mut Canvas) {
        let builds = self.mission.is_running() && self.mission.stage < 2;
        if !builds {
            return;
        }
        let (hero, act) = (&self.world.hero, &self.mission.act);
        let has_hit = act.count > 0 || !self.mission.found.is_empty();
        let blow = if has_hit {
            (1.0 - act.time / SWING).clamp(0.0, 1.0)
        } else {
            0.0
        };
        let way = f64::from(hero.facing);
        let paw = hero.position.offset(way * 7.0, -1.0);
        let turn = lerp(-1.25, 0.25, sin(blow * PI * 0.5));
        let (x, y) = (way * cos(turn), sin(turn));
        canvas.aside(paw, |canvas| {
            let mut pen = Pen(canvas);
            let head = (x * 13.0, y * 13.0);
            let side = (-y * way * 5.0, x * way * 5.0);
            pen.line((0.0, 0.0), head, 3.0, WOOD);
            for (far, thick, ink) in [(1.25, 8.0, FRAME), (1.0, 5.0, STEEL)] {
                pen.line(
                    (head.0 - side.0 * far, head.1 - side.1 * far),
                    (head.0 + side.0 * far, head.1 + side.1 * far),
                    thick,
                    ink,
                );
            }
        });
    }
}

/// Пустой участок: колышки, верёвка и доски для домика.
fn plot(pen: &mut Pen) {
    let (left, right) = (-46.0, 46.0);
    for x in [left, right] {
        pen.rect((x - 1.5, -12.0, 3.0, 12.0), WOOD);
    }
    let rope = [
        (left, -10.0),
        (-20.0, -6.0),
        (0.0, -5.0),
        (20.0, -6.0),
        (right, -10.0),
    ];
    pen.path(&rope, 1.0, PAPER.alpha(0.8));
    for (row, (x, wide)) in [(54.0, 34.0), (57.0, 30.0), (55.0, 32.0)]
        .into_iter()
        .enumerate()
    {
        let y = -4.0 - 4.0 * row as f64;
        pen.rect((x, y, wide, 3.0), WOOD);
        pen.rect((x, y + 2.0, wide, 1.0), TIMBER);
    }
}

/// Вопросительный знак: `dot` — сторона точки, низ и середина — в `(x, low)`.
pub(super) fn question(pen: &mut Pen, (x, low): (f64, f64), dot: f64, ink: Rgba) {
    const ROWS: [&str; 7] = [".##.", "#..#", "...#", "..#.", ".#..", "....", ".#.."];
    for (row, dots) in ROWS.iter().enumerate() {
        for (column, _) in dots.bytes().enumerate().filter(|&(_, dot)| dot == b'#') {
            let left = x + (column as f64 - 2.0) * dot;
            pen.rect((left, low - (7.0 - row as f64) * dot, dot, dot), ink);
        }
    }
}
