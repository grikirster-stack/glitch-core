//! Стена с улицы: окна, двери, ставни, крыльцо, балконы, вывески и часы ратуши.

use super::{
    c,
    ledges::porch_line,
    look::{anvil_sign, arch, Cabin, Door, Fabric, Ridge, Season, Wing},
    roof::whole,
    Painter, DOOR, FRAME, OUT, SNOW, STONE, WINDOW,
};
use crate::{
    canvas::Rect,
    catalog::Rgba,
    math::{round, sin, sqrt, Vec2},
    pixels::{edge, Grid},
    terrain::Biome,
    worldgen::house::{Block, House, Kind, Window},
};
use core::f64::consts::{FRAC_PI_2, TAU};

const FLOWERS: [Rgba; 3] = [c(0xED1C24), c(0xFFD84A), c(0xFF8AC0)];
/// Навесы лавок: рыбная, зелёная, банк и игрушки.
const AWNINGS: [Rgba; 4] = [c(0x4A8EC8), c(0x3E9E6A), c(0xE0A030), c(0x9A6AC8)];
const CLOCK: f64 = 11.;

/// Арка: полукруг сверху и прямоугольник под ним, шире на `grow`.
pub(super) fn draw_arch(grid: &mut impl Grid, frame: Rect, color: Rgba, grow: f64) {
    let radius = f64::from(frame.w) * 0.5;
    let (x, y) = (f64::from(frame.x), f64::from(frame.y) + radius);
    grid.circle(Vec2::new(x + radius, y), radius + grow, color);
    let tall = f64::from(frame.bottom()) - y + grow;
    grid.bar(x - grow, y, f64::from(frame.w) + grow * 2., tall, color);
}

/// Где у ратуши часы.
pub(super) fn clock(house: &House) -> Option<Vec2> {
    let tower = house.blocks.iter().find(|block| block.tower)?;
    let wall = tower.area();
    let middle = f64::from(wall.x) + f64::from(wall.w) * 0.5;
    Some(Vec2::new(middle, f64::from(wall.y) + 32.))
}

pub(super) fn clock_face(grid: &mut impl Grid, center: Vec2) {
    grid.circle(center, CLOCK + 2., OUT);
    grid.circle(center, CLOCK + 1., c(0xC8A040));
    grid.circle(center, CLOCK - 1., c(0xFFF8EA));
    for k in 0..12 {
        let mark = (center + hand(f64::from(k) * TAU / 12., CLOCK - 3.)).rounded();
        let at = (round(mark.x()), round(mark.y()));
        if k % 3 == 0 {
            grid.bars(at, &[(-1, -1, 2, 2, OUT)]);
        } else {
            grid.bars(at, &[(0, 0, 1, 1, OUT)]);
        }
    }
}

/// Часовая стрелка делает два оборота за сутки Мурры, минутная — двадцать четыре.
pub(super) fn clock_hands(grid: &mut impl Grid, center: Vec2, day: f64) {
    let turn = |laps: f64| day * TAU * laps - FRAC_PI_2;
    grid.line(center, center + hand(turn(2.), CLOCK - 6.), OUT, 2);
    let minute = center + hand(turn(24.), CLOCK - 3.);
    grid.line(center, minute, c(0xD84A5A), 1);
    grid.bar(center.x() - 1., center.y() - 1., 2., 2., OUT);
}

fn hand(turn: f64, long: f64) -> Vec2 {
    Vec2::new(sin(turn + FRAC_PI_2), sin(turn)) * long
}

impl Painter<'_> {
    pub(super) fn front(&mut self) {
        let (house, look) = (self.house, self.look);
        let season = look.season();
        if season != Some(Season::Winter) {
            for &(x, y, w) in &house.flower_boxes {
                self.flower_box(round(x.into()), round(y.into()), w as i32);
            }
        }
        let cabin = look.cabin.as_ref();
        if cabin.is_some_and(|cabin| cabin.wing == Some(Wing::Forge)) {
            self.forge();
        }
        for window in &house.windows {
            if look.hides(house, window) {
                continue;
            }
            match cabin {
                _ if window.round => self.round_window(window),
                Some(cabin) => self.arch_window(window, cabin),
                None => self.square_window(window),
            }
        }
        if let Some(cabin) = cabin {
            for &shutter in &cabin.shutters {
                self.shutter(shutter, cabin);
            }
            if cabin.balcony {
                self.balcony(cabin);
            }
        }
        for &(x, y) in &house.balconies {
            self.town_balcony(round(x.into()), round(y.into()));
        }
        if let Some(clock) = clock(house) {
            clock_face(self, clock);
            self.flag();
        }
        let middle = house.door + DOOR * 0.5;
        match house.kind {
            Kind::Hero => self.heart(Vec2::new(middle, -56.)),
            Kind::Bakery => self.pie_sign(middle as i32, -58),
            Kind::Smith => self.anvil_sign(),
            Kind::Stars => {
                let gold = c(0xFFE7A0);
                let wide = house.width();
                for (x, y) in [(10., -56.), (wide - 14., -42.), (wide * 0.3, -20.)] {
                    self.star(Vec2::new(x, y), 2., gold);
                }
            }
            _ => (),
        }
        if let Some(shop) = house.awning {
            self.shop_sign(middle as i32, -58, shop);
        }
        match cabin {
            Some(cabin) => {
                self.cabin_door(cabin);
                if cabin.porch {
                    self.porch(cabin);
                }
                if let Some(ridge) = cabin.ridge {
                    self.ridge(ridge, cabin);
                }
            }
            None => self.door(),
        }
    }

    fn flower_box(&mut self, x: i32, y: i32, wide: i32) {
        let wood = c(0xB8705A);
        self.bars(
            (x, y),
            &[(0, 0, wide, 7, edge(wood)), (1, 1, wide - 2, 5, wood)],
        );
        for k in 0..wide / 6 {
            let flower = FLOWERS[k as usize % 3];
            self.bars((x + 3 + k * 6, y - 3), &[(0, 0, 3, 3, flower)]);
        }
    }

    /// Окно два на два: деревянная рама, тёплый свет, крест. Под ним подоконник, а у лавок
    /// и пекарни над ним навес.
    fn square_window(&mut self, window: &Window) {
        let (x, y, size) = (
            round(window.x.into()),
            round(window.y.into()),
            window.size as i32,
        );
        self.pane(x, y, size);
        let house = self.house;
        let is_low = y > -64;
        let is_boxed = house.flower_boxes.iter().any(|&(left, top, _)| {
            let below = f64::from(top) - f64::from(window.y) - window.size;
            (left - (window.x - 3.)).abs() < 2. && (-2. ..=6.).contains(&below)
        });
        if (!house.is_town() || is_low) && !is_boxed {
            let bars = [
                (-3, size + 2, size + 6, 2, FRAME.lightened(0.35)),
                (-3, size + 4, size + 6, 1, FRAME.darkened(0.25)),
            ];
            self.bars((x, y), &bars);
        }
        let stripe = match house.awning {
            Some(shop) => AWNINGS[shop],
            None if house.kind == Kind::Bakery => c(0xD8483E),
            None => return,
        };
        if is_low {
            self.awning(x - 4, y - 7, size + 8, stripe);
        }
    }

    pub(super) fn pane(&mut self, x: i32, y: i32, size: i32) {
        let light = self.look.window;
        let half = size / 2 - 1;
        let bars = [
            (-2, -2, size + 4, size + 4, FRAME),
            (-1, -1, size + 2, size + 2, FRAME.lightened(0.18)),
            (0, 0, size, size, light),
            (0, size - 3, size, 3, light.darkened(0.12)),
            (half, 0, 2, size, FRAME),
            (0, half, size, 2, FRAME),
        ];
        self.bars((x, y), &bars);
        if self.look.biome == Biome::Snow {
            self.frost(x, y, size);
        }
    }

    /// Полосатый навес над витриной.
    fn awning(&mut self, x: i32, y: i32, wide: i32, stripe: Rgba) {
        for (k, left) in (0..wide).step_by(4).enumerate() {
            let color = [stripe, c(0xF6EAD2)][k % 2];
            let part = (wide - left).min(4);
            let bars = [
                (left, 0, part, 5, color),
                (left, 5, part, 2, color.darkened(0.15)),
            ];
            self.bars((x, y), &bars);
        }
        self.bars((x, y), &[(0, -1, wide, 1, stripe.darkened(0.35))]);
    }

    fn round_window(&mut self, window: &Window) {
        let (center, radius) = (
            Vec2 {
                x: window.x,
                y: window.y,
            },
            window.size,
        );
        let (x, y) = (center.x(), center.y());
        let frame = self.look.cabin.as_ref().map_or(FRAME, Cabin::bar);
        if self.look.season() == Some(Season::Winter) && y < -64. {
            self.circle(center.offset(0., -1.), radius + 3., SNOW);
        }
        self.circle(center, radius + 2., frame);
        self.circle(center, radius, self.look.window);
        self.bar(x - 1., y - radius, 2., radius * 2., frame);
        self.bar(x - radius, y - 1., radius * 2., 2., frame);
        let glare = center.offset(-radius * 0.6, -radius * 0.6);
        self.bar(glare.x(), glare.y(), 2., 4., Rgba::rgb(1., 1., 0.86));
    }

    /// Арочное окно сруба: наличник краской хозяина, перекрестье и подоконник. Зимой на арке
    /// и подоконнике лежит снег.
    fn arch_window(&mut self, window: &Window, cabin: &Cabin) {
        let frame = arch(window);
        let is_winter = cabin.season == Season::Winter;
        let radius = window.size * 0.5;
        let [x, y, bottom] = [frame.x, frame.y, frame.bottom()].map(f64::from);
        let (middle, center) = (x + radius, y + radius);
        if is_winter {
            let reach = radius + 2.5;
            for column in x as i32 - 3..(x + window.size) as i32 + 3 {
                let across = f64::from(column) + 0.5 - middle;
                if across.abs() > reach {
                    continue;
                }
                let top = center - sqrt((reach * reach - across * across).max(0.));
                let thick = whole(3. - across.abs() / reach * 2.);
                self.bar(column.into(), whole(top) - thick, 1., thick + 1., SNOW);
            }
        }
        let (trim, bar, light) = (cabin.trim, cabin.bar(), self.look.window);
        draw_arch(self, frame, edge(trim), 2.);
        draw_arch(self, frame, trim, 1.);
        draw_arch(self, frame, light, 0.);
        self.bar(x, bottom - 3., window.size, 3., light.darkened(0.12));
        self.bar(middle - 1., y, 2., frame.h.into(), bar);
        self.bar(x, center + 3., window.size, 2., bar);
        let (sill, wide) = (x - 4., window.size + 8.);
        self.bar(sill, bottom + 1., wide, 3., bar);
        self.bar(sill + 1., bottom + 1., wide - 2., 1., trim.lightened(0.18));
        if is_winter {
            self.bar(sill, bottom - 1., wide, 2., SNOW);
            self.bar(sill + 1., bottom - 2., wide - 2., 1., SNOW);
        }
    }

    /// Дощечка краской дома с петлями и сердечком-прорезью.
    fn shutter(&mut self, frame: Rect, cabin: &Cabin) {
        let trim = cabin.trim;
        let [x, y, w, h] = [frame.x, frame.y, frame.w, frame.h].map(|side| round(side.into()));
        let bars = [
            (0, 0, w, h, edge(trim)),
            (1, 1, w - 2, h - 2, trim),
            (1, 1, w - 2, 1, trim.lightened(0.25)),
        ];
        self.bars((x, y), &bars);
        let middle = whole(f64::from(frame.y) + f64::from(frame.h) * 0.5);
        self.bar(f64::from(x) + 2., middle - 1., 2., 2., cabin.bar());
        let hinge = trim.darkened(0.2);
        self.bars(
            (x, y),
            &[(1, 3, w - 2, 1, hinge), (1, h - 4, w - 2, 1, hinge)],
        );
    }

    /// Балкон во всю ширину второго этажа: летом на перилах цветы, зимой снег.
    fn balcony(&mut self, cabin: &Cabin) {
        let wall = self.house.top().area();
        let (x, y) = (wall.x as i32 - 5, wall.bottom() as i32);
        let wide = wall.w as i32 + 10;
        let (wood, light) = (self.look.wall.darkened(0.3), self.look.wall.lightened(0.12));
        let brackets = [
            (3, 1, 2, 3, wood),
            (5, 1, 2, 1, wood),
            (wide - 5, 1, 2, 3, wood),
            (wide - 7, 1, 2, 1, wood),
        ];
        self.bars((x, y), &brackets);
        for post in (1..wide - 1).step_by(3) {
            self.bars((x, y), &[(post, -8, 1, 6, light)]);
        }
        let rails = [
            (0, -2, wide, 3, wood),
            (0, -2, wide, 1, light),
            (0, -10, wide, 2, wood),
            (0, -10, wide, 1, light),
        ];
        self.bars((x, y), &rails);
        if cabin.season != Season::Summer {
            self.bars((x, y), &[(0, -11, wide, 1, SNOW)]);
            return;
        }
        for left in [4, wide - 16] {
            self.bars((x + left, y), &[(0, -9, 12, 4, cabin.trim.darkened(0.15))]);
            for (k, flower) in (0..).zip(FLOWERS) {
                let stem = c(0x4E8E2A);
                let bars = [(1, -12, 2, 2, flower), (2, -10, 1, 1, stem)];
                self.bars((x + left + k * 4, y), &bars);
            }
        }
    }

    /// Балкончик городского дома перед нижней половиной окна.
    fn town_balcony(&mut self, x: i32, y: i32) {
        let (iron, wall) = (self.look.roof.darkened(0.35), self.look.wall);
        let slab = [
            (0, 7, 34, 3, wall.darkened(0.22)),
            (0, 7, 34, 1, wall.lightened(0.15)),
            (0, 0, 34, 1, iron),
        ];
        self.bars((x, y), &slab);
        for post in (0..34).step_by(3).chain([33]) {
            self.bars((x, y), &[(post, 0, 1, 7, iron)]);
        }
    }

    /// Флажок на шпиле ратуши.
    fn flag(&mut self) {
        let tower = self.house.blocks.iter().find(|block| block.tower);
        let Some((wall, rise)) = tower.map(|tower| (tower.area(), tower.rise)) else {
            return;
        };
        let middle = whole(f64::from(wall.x) + f64::from(wall.w) * 0.5);
        let tip = Vec2::new(middle, f64::from(wall.y) - rise - 8.);
        self.bar(tip.x(), tip.y() - 12., 1., 16., OUT);
        let cloth = [(1., -12.), (11., -9.), (1., -6.)];
        self.polygon(&cloth.map(|(x, y)| tip.offset(x, y)), c(0xE0483E));
    }

    fn heart(&mut self, at: Vec2) {
        let red = c(0xED1C24);
        self.circle(at.offset(-2., 0.), 2.5, red);
        self.circle(at.offset(2., 0.), 2.5, red);
        let tip = [(-4.5, 1.), (4.5, 1.), (0., 6.)];
        self.polygon(&tip.map(|(x, y)| at.offset(x, y)), red);
    }

    pub(super) fn star(&mut self, at: Vec2, reach: f64, color: Rgba) {
        let (x, y, long) = (at.x(), at.y(), reach * 2. + 1.);
        self.bar(x - reach, y - 0.5, long, 1., color);
        self.bar(x - 0.5, y - reach, 1., long, color);
    }

    fn anvil_sign(&mut self) {
        let at = anvil_sign(self.house, self.look.cabin.is_some());
        let iron = c(0x5E6B78);
        let bars = [
            (-9, -7, 18, 12, FRAME),
            (-8, -6, 16, 10, c(0xF2E6CC)),
            (-5, -3, 10, 2, iron),
            (-2, -1, 4, 3, iron),
        ];
        self.bars((round(at.x()), round(at.y())), &bars);
    }

    /// Дощечка вывески над дверью.
    fn board(&mut self, x: i32, y: i32) {
        let bars = [
            (-1, -12, 2, 4, FRAME),
            (-13, -8, 26, 16, FRAME),
            (-12, -7, 24, 14, c(0xF2E6CC)),
        ];
        self.bars((x, y), &bars);
    }

    /// На вывеске пекарни вишнёвый пирог.
    fn pie_sign(&mut self, x: i32, y: i32) {
        self.board(x, y);
        self.bars((x, y), &[(-9, 3, 18, 2, c(0x8E5A34))]);
        let crust = [(-8, 3), (-7, -1), (-4, -3), (4, -3), (7, -1), (8, 3)];
        let crust = crust.map(|(dx, dy)| Vec2::new((x + dx).into(), (y + dy).into()));
        self.polygon(&crust, c(0xE0A050));
        let cherry = c(0xC8283A);
        let bars = [
            (-6, -2, 12, 1, c(0xF4C878)),
            (-5, -1, 2, 2, cherry),
            (-1, -2, 2, 2, cherry),
            (3, -1, 2, 2, cherry),
        ];
        self.bars((x, y), &bars);
    }

    /// На вывеске лавки то, чем тут заняты.
    fn shop_sign(&mut self, x: i32, y: i32, shop: usize) {
        self.board(x, y);
        let at = |dx: f64, dy: f64| Vec2::new(f64::from(x) + dx, f64::from(y) + dy);
        match shop {
            0 => {
                let fish = c(0x3E8ED8);
                self.bars((x, y), &[(-6, -3, 10, 6, fish), (-4, -4, 6, 8, fish)]);
                self.polygon(&[at(4., 0.), at(9., -4.), at(9., 4.)], c(0x2A6AB0));
                let bars = [
                    (-4, -2, 6, 1, c(0x8EC8F4)),
                    (-4, -1, 2, 2, Rgba::WHITE),
                    (-4, 0, 1, 1, OUT),
                ];
                self.bars((x, y), &bars);
            }
            1 => {
                let apple = c(0xD8383E);
                let bars = [
                    (-4, -2, 8, 7, apple),
                    (-5, -1, 10, 5, apple),
                    (-3, -1, 2, 2, c(0xFFC8C0)),
                    (0, -5, 1, 3, c(0x6A4A2E)),
                    (1, -5, 4, 2, c(0x4E9E3A)),
                ];
                self.bars((x, y), &bars);
            }
            2 => {
                let dark = c(0xB88A20);
                self.circle(at(0., 0.), 6., dark);
                self.circle(at(0., 0.), 5., c(0xF2C84A));
                let bars = [
                    (-3, -1, 5, 3, dark),
                    (2, -2, 2, 5, dark),
                    (-3, -3, 2, 1, c(0xFFF2B0)),
                ];
                self.bars((x, y), &bars);
            }
            _ => {
                let yarn = c(0xB45ED8);
                self.circle(at(-1., 0.), 5., yarn);
                self.arc(at(-1., 0.), 3., (0.4, 2.6), 6, c(0xE6B8FF), 1);
                self.arc(at(-1., 0.), 4.5, (3.4, 5.4), 6, c(0x7E3AA8), 1);
                self.bars((x, y), &[(4, 3, 5, 1, yarn)]);
            }
        }
    }

    /// Высокая дверь чуть наискось с белой ручкой-треугольником.
    fn door(&mut self) {
        let height = self.house.door_height();
        let at = Vec2::new(self.house.door, 0.);
        let board = [(0., 0.), (1., -height), (21., -height - 1.), (23., 0.)];
        let board = board.map(|(x, y)| at.offset(x, y));
        self.shape(&board, self.look.door, Some(Fabric::Plank));
        let knob = at.offset(15., -height * 0.48);
        let knob = [(0., 0.), (5., 0.), (2.5, 4.)].map(|(x, y)| knob.offset(x, y));
        self.shape(&knob, c(0xFFF8EE), None);
    }

    /// Дверь сруба из досок в наличнике, на ней то, что любит хозяин.
    fn cabin_door(&mut self, cabin: &Cabin) {
        let height = self.house.door_height();
        let (x, tall, wide) = (self.house.door as i32, height as i32, DOOR as i32);
        let (trim, wood) = (cabin.trim, self.look.door);
        let frame = [
            (-2, -tall - 1, 2, tall + 1, trim),
            (wide, -tall - 1, 2, tall + 1, trim),
            (-3, -tall - 3, wide + 6, 2, trim),
            (-3, -tall - 1, wide + 6, 1, edge(trim)),
        ];
        self.bars((x, 0), &frame);
        let at = Vec2::new(self.house.door, 0.);
        let board = [(0., 0.), (0., -height), (DOOR, -height), (DOOR, 0.)];
        self.shape(&board.map(|(x, y)| at.offset(x, y)), wood, None);
        let seam = wood.darkened(0.18);
        let seams = [
            (7, 2 - tall, 1, tall - 3, seam),
            (14, 2 - tall, 1, tall - 3, seam),
            (1, 1 - tall, wide - 2, 1, wood.lightened(0.12)),
        ];
        self.bars((x, 0), &seams);
        let knob = (x + wide - 6, -round(height * 0.45));
        let emblem = at.offset(DOOR * 0.5, 13. - height);
        match cabin.door {
            Door::Iron => {
                let iron = c(0x6E7A88);
                for up in [tall - 9, 13] {
                    let rivet = iron.lightened(0.4);
                    let band = [
                        (1, 0, wide - 2, 2, iron),
                        (1, 2, wide - 2, 1, iron.darkened(0.4)),
                        (3, 0, 1, 1, rivet),
                        (10, 0, 1, 1, rivet),
                        (17, 0, 1, 1, rivet),
                    ];
                    self.bars((x, -up), &band);
                }
                self.bars(knob, &[(-1, -1, 5, 5, iron), (0, 0, 3, 3, wood)]);
                return;
            }
            Door::Window => {
                let (bar, light) = (cabin.bar(), self.look.window);
                self.circle(emblem, 6., bar);
                self.circle(emblem, 4., light);
                self.bar(emblem.x() - 0.5, emblem.y() - 4., 1., 8., bar);
                self.bar(emblem.x() - 4., emblem.y() - 0.5, 8., 1., bar);
            }
            Door::Star => {
                let gold = c(0xFFE7A0);
                self.star(emblem, 4., gold);
                self.bar(emblem.x() - 1.5, emblem.y() - 1.5, 3., 3., gold);
                for (dx, dy) in [(-6., 8.), (5., 11.), (-3., 17.)] {
                    let spark = emblem.offset(dx, dy);
                    self.bar(spark.x(), spark.y(), 1., 1., gold);
                }
            }
            Door::Plank => {
                let bars = [(0, 0, 3, 3, c(0x2A170D)), (0, 0, 1, 1, c(0x8A5A3A))];
                self.bars(knob, &bars);
                return;
            }
            Door::Painted => (),
        }
        self.bars(
            knob,
            &[(0, 0, 3, 3, c(0x8A6420)), (0, 0, 2, 2, c(0xE3B341))],
        );
    }

    /// Крыльцо: навес домиком на столбиках и ступенька. Летом по нему вьётся плющ, зимой снег.
    fn porch(&mut self, cabin: &Cabin) {
        let (left, right) = (self.house.door - 8., self.house.door + DOOR + 8.);
        let middle = self.house.door + DOOR * 0.5;
        let (eave, peak) = (
            -self.house.door_height() - 3.,
            -self.house.door_height() - 10.,
        );
        for x in [left + 1., right - 4.] {
            self.bar(x, eave + 3., 3., -eave - 3., edge(cabin.trim));
            self.bar(x + 1., eave + 3., 1., -eave - 3., cabin.trim);
        }
        let roof = self.look.roof;
        let mut band = porch_line(self.house).to_vec();
        band.extend([
            Vec2::new(right + 3., eave + 5.),
            Vec2::new(middle, peak + 3.),
            Vec2::new(left - 3., eave + 5.),
        ]);
        self.shape(&band, roof, None);
        let slope = |up: f64| {
            [(left - 3., eave), (middle, peak), (right + 3., eave)]
                .map(|(x, y)| Vec2::new(x, y - up))
        };
        let [from, top, to] = slope(0.);
        let bright = [from.offset(0., 2.), top, to.offset(0., 2.)];
        self.polyline(&bright, roof.lightened(0.25));
        let step = self.look.wall.lightened(0.18);
        self.bar(left, -2., right - left, 2., step);
        self.bar(left, -1., right - left, 1., step.darkened(0.3));
        if cabin.season == Season::Summer {
            self.porch_ivy(left, middle, eave, peak);
            return;
        }
        for up in [0., 1.] {
            let [from, top, to] = slope(up);
            let snow = [from.offset(0., 1.), top.offset(0., -1.), to.offset(0., 1.)];
            self.polyline(&snow, SNOW);
        }
    }

    /// На гребне крыши головка котика или флюгер-рыбка.
    fn ridge(&mut self, ridge: Ridge, cabin: &Cabin) {
        let block = self.house.top();
        let wall = block.area();
        let middle = round(f64::from(wall.x) + f64::from(wall.w) * 0.5);
        let top = round(f64::from(wall.y) - block.rise - self.look.thickness() * 0.4);
        let dark = self.look.roof.darkened(0.3);
        let gold = c(0xE3B341);
        let bars: &[_] = match ridge {
            Ridge::Cat => &[
                (-4, -5, 8, 6, dark),
                (-4, -8, 2, 3, dark),
                (2, -8, 2, 3, dark),
                (-3, -7, 1, 1, cabin.trim),
                (2, -7, 1, 1, cabin.trim),
                (-2, -3, 1, 1, WINDOW),
                (1, -3, 1, 1, WINDOW),
            ],
            Ridge::Vane => &[
                (0, -13, 1, 13, dark),
                (-6, -9, 13, 1, gold),
                (6, -10, 1, 3, gold),
                (-4, -17, 6, 3, gold),
                (-3, -18, 4, 5, gold),
                (2, -18, 2, 1, gold),
                (2, -14, 2, 1, gold),
                (2, -17, 1, 3, gold),
                (-3, -17, 1, 1, dark),
                (-2, -18, 3, 1, gold.lightened(0.4)),
            ],
        };
        self.bars((middle, top), bars);
    }

    /// Каменная арка горна в пристройке кузнеца, внутри тлеют угли.
    fn forge(&mut self) {
        let Some(wing) = self.house.wing().map(Block::area) else {
            return;
        };
        let middle = whole(f64::from(wing.x) + f64::from(wing.w) * 0.5);
        let hollow = |half: f64, tall: f64| {
            let [x, y, w, h] = [middle - half, -tall, half * 2., tall].map(|side| side as f32);
            Rect::new(x, y, w, h)
        };
        draw_arch(self, hollow(14., 30.), edge(STONE), 1.);
        self.sheet.fabric = Some(self.fabric(Fabric::Stone, STONE));
        draw_arch(self, hollow(14., 30.), STONE, 0.);
        self.sheet.fabric = None;
        draw_arch(self, hollow(9., 22.), c(0x2A1A18), 0.);
        draw_arch(self, hollow(7., 12.), c(0x5A2418), 0.);
        let ember = c(0xFFD86E);
        let bars = [
            (-7, -4, 14, 4, c(0xC8482A)),
            (-6, -5, 12, 2, c(0xFF7A2E)),
            (-4, -6, 2, 2, ember),
            (0, -6, 2, 2, ember),
            (3, -6, 2, 2, ember),
        ];
        self.bars((middle as i32, 0), &bars);
    }
}
