//! Котолёт на площадке: сопло, рыжий бак, кабина с иллюминатором и красный нос с ушками
//! (scripts/entities/rocket.gd). Собирается он снизу вверх, перед стартом дрожит и пыхтит паром.

use crate::{
    canvas::{Canvas, Rect},
    catalog::Rgba,
    math::{cos, floor, round, sin, Vec2},
    pixels::Image,
    rng::Rng,
    world::STEP,
};
use alloc::{rc::Rc, vec::Vec};
use core::{cell::OnceCell, f32::consts::PI};

const STEAM: Rgba = Rgba::WHITE.alpha(0.7);
/// Высота, до которой поднимается пар при сборке.
const TOP: f64 = -112.0;
const WIDTH: i32 = 42;
pub(crate) const HEIGHT: i32 = 58;

/// Котолёт сейчас.
#[derive(Clone, Copy, Debug)]
pub struct Look {
    /// Доля сборки.
    pub build: f64,
    /// Сколько секунд до старта.
    pub countdown: Option<f64>,
    /// Сколько секунд он летит.
    pub flight: Option<f64>,
    /// Часы рисунка.
    pub time: f64,
}

impl Look {
    /// На сколько пикселей он уже поднялся.
    pub fn lift(&self) -> f64 {
        self.flight.map_or(0.0, |time| time * time * 60.0)
    }

    fn shake(&self) -> f64 {
        self.countdown.map_or(0.0, |left| {
            let most = if left < 3.0 { 1.0 } else { 0.5 };
            f64::from(round(sin(self.time * 47.0) * most))
        })
    }
}

/// Облачка пара вокруг корпуса.
#[derive(Debug)]
pub struct Steam {
    /// Где, с какой скоростью и сколько секунд осталось.
    puffs: Vec<(Vec2, Vec2, f64)>,
    dice: Rng,
    // У пустой площадки Steam создаётся каждый кадр. Картинки нужны только при отрисовке.
    ship: OnceCell<Ship>,
}

impl Steam {
    pub fn new(seed: i64) -> Self {
        Self {
            puffs: Vec::new(),
            dice: Rng::new(seed),
            ship: OnceCell::new(),
        }
    }

    /// Котолёт сел: пыль из-под сопла летит в обе стороны.
    pub fn land(&mut self) {
        for _ in 0..18 {
            let turn = self.dice.between(PI * 1.05, PI * 1.95);
            let at = Vec2::new(self.dice.between(-20.0, 20.0), -2.0);
            let way = Vec2::new(cos(turn), sin(turn) * 0.4);
            let speed = way * self.dice.between(30.0, 70.0);
            self.puffs.push((at, speed, self.dice.between(0.6, 1.3)));
        }
    }

    /// Кадр: пар идёт вдоль ступеней, пока котолёт собирают, и из сопла, когда он стартует.
    pub fn step(&mut self, look: &Look) {
        let dice = &mut self.dice;
        if look.build < 1.0 && dice.chance(STEP * 14.0) {
            let at = Vec2::new(dice.between(-18.0, 18.0), look.build * TOP);
            let speed = Vec2::new(dice.between(-12.0, 12.0), -20.0);
            self.puffs.push((at, speed, 0.8));
        }
        let starts = look.countdown.is_some() || look.flight.is_some();
        if starts && dice.chance(STEP * 24.0) {
            let at = Vec2::new(dice.between(-8.0, 8.0), -2.0 - look.lift());
            let speed = Vec2::new(dice.between(-40.0, 40.0), dice.between(-6.0, 10.0));
            self.puffs.push((at, speed, 0.9));
        }
        for (at, speed, left) in &mut self.puffs {
            *at = *at + *speed * STEP;
            *speed = *speed * 0.96;
            *left -= STEP;
        }
        self.puffs.retain(|(_, _, left)| *left > 0.0);
    }
}

/// Таблица цветов и рисунки общие с Godot. Разделы отделены пустой строкой.
fn rows(section: &str) -> impl Iterator<Item = &'static str> {
    let mut lines = include_str!("../../assets/rocket.txt").lines();
    assert!(lines.any(|line| line == section), "Нет раздела {section}");
    lines.take_while(|line| !line.is_empty())
}

/// Палитра корпуса и кабины. В рисунке цвет задаёт один знак ASCII.
pub(crate) struct Palette([Option<Rgba>; 128]);

impl Palette {
    pub(crate) fn new() -> Self {
        let mut palette = [None; 128];
        for line in rows("[PALETTE]") {
            let (mark, hex) = line.split_at(1);
            let rgb = u32::from_str_radix(hex, 16).expect("Цвет котолёта");
            palette[mark.as_bytes()[0] as usize] = Some(Rgba::opaque(rgb));
        }
        Self(palette)
    }

    /// Наложить рисунок из раздела. Сквозь точки виден предыдущий слой.
    pub(crate) fn paint(&self, image: &mut Image, section: &str, x: i32, y: i32) {
        for (dy, row) in rows(section).enumerate() {
            for (dx, mark) in row.bytes().enumerate() {
                if mark != b'.' {
                    let ink = self.0[mark as usize].expect("Нет цвета в палитре котолёта");
                    image.set(x + dx as i32, y + dy as i32, ink);
                }
            }
        }
    }
}

#[derive(Clone, Debug)]
pub(crate) struct Ship {
    landed: Rc<Image>,
    airborne: Rc<Image>,
    flame: Rc<Image>,
}

impl Ship {
    pub(crate) fn bake() -> Self {
        let palette = Palette::new();
        let mut landed = Image::new(WIDTH, HEIGHT);
        palette.paint(&mut landed, "[HULL]", 0, 0);
        let mut airborne = landed.clone();
        palette.paint(&mut landed, "[LANDED]", 0, 38);
        palette.paint(&mut airborne, "[AIRBORNE]", 0, 38);
        palette.paint(&mut airborne, "[PILOT]", 15, 19);
        let mut flame = Image::new(16, 20);
        palette.paint(&mut flame, "[FLAME]", 0, 0);
        Self {
            landed: Rc::new(landed),
            airborne: Rc::new(airborne),
            flame: Rc::new(flame),
        }
    }

    /// Огонь из сопла, которое на четыре точки выше нижнего края опор.
    pub(crate) fn flame(
        &self,
        canvas: &mut Canvas,
        feet: Vec2,
        scale: f64,
        length: f64,
        tint: Rgba,
    ) {
        let p = feet - Vec2::new(8., 4.) * scale;
        let to = Rect::new(p.x, p.y, (16. * scale) as f32, length as f32);
        canvas.region(&self.flame, to, Rect::new(0., 0., 16., 20.), tint);
    }

    /// Корпус собирают снизу вверх. В полёте линия среза едет вместе с кораблём.
    pub(crate) fn hull(
        &self,
        canvas: &mut Canvas,
        feet: Vec2,
        scale: f64,
        rows: i32,
        flies: bool,
        tint: Rgba,
    ) {
        let image = if flies { &self.airborne } else { &self.landed };
        let from = Rect::new(0., (HEIGHT - rows) as f32, WIDTH as f32, rows as f32);
        let size = Vec2::new(WIDTH.into(), rows.into()) * scale;
        let to = Rect::new(feet.x - size.x * 0.5, feet.y - size.y, size.x, size.y);
        canvas.region(image, to, from, tint);
    }
}

/// Котолёт в ангаре, пока его грузят: трюм с ящиками открыт, вправо до пола идут сходни (`Rocket.paint_hold`).
#[derive(Debug, Default)]
pub struct Hold(OnceCell<Rc<Image>>);

impl Hold {
    fn bake() -> Rc<Image> {
        let palette = Palette::new();
        let mut image = Image::new(WIDTH, HEIGHT);
        palette.paint(&mut image, "[HULL]", 0, 0);
        palette.paint(&mut image, "[CARGO]", 0, 38);
        Rc::new(image)
    }

    pub fn draw(&self, canvas: &mut Canvas, feet: Vec2) {
        const DOOR: Rgba = Rgba::opaque(0xC25A3A);
        const EDGE: Rgba = Rgba::opaque(0xFFF2D6);
        let image = self.0.get_or_init(Self::bake);
        let (wide, tall) = (WIDTH as f32, HEIGHT as f32);
        let to = Rect::new(feet.x - wide, feet.y - 2. * tall, 2. * wide, 2. * tall);
        canvas.region(image, to, Rect::new(0., 0., wide, tall), Rgba::WHITE);
        let (sill, end) = (feet.offset(10., -20.), feet.offset(40., 0.));
        canvas.triangle([sill, end, feet.offset(10., 0.)], DOOR);
        canvas.stroke(sill, end, 2., EDGE);
    }
}

/// Котолёт на площадке. Начало координат — между опорами на земле.
pub fn draw(canvas: &mut Canvas, look: &Look, steam: &Steam) {
    let x = look.shake();
    let rows = floor(look.build.clamp(0., 1.) * f64::from(HEIGHT));
    if rows > 0 {
        let ship = steam.ship.get_or_init(Ship::bake);
        let feet = Vec2::new(x, -look.lift());
        let length = match (look.flight, look.countdown) {
            (Some(_), _) => Some(26. + sin(look.time * 30.) * 5.),
            (None, Some(left)) if left < 2. => Some(8. + sin(look.time * 40.) * 3.),
            _ => None,
        };
        if let Some(length) = length {
            ship.flame(canvas, feet, 2., length, Rgba::WHITE);
        }
        let flies = look.countdown.is_some() || look.flight.is_some();
        ship.hull(canvas, feet, 2., rows, flies, Rgba::WHITE);
    }
    for &(at, _, left) in &steam.puffs {
        let share = left.clamp(0.0, 1.0);
        let size = Vec2::new(3.0 + (1.0 - share) * 4.0, 3.0 + (1.0 - share) * 4.0);
        let corner = at.offset(x, 0.0) - size * 0.5;
        let rect = Rect::new(corner.x, corner.y, size.x, size.y);
        canvas.rect(rect, STEAM.alpha(f64::from(STEAM.a) * share));
    }
}
