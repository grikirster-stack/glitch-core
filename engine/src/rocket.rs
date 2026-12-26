//! Котолёт на площадке: сопло, рыжий бак, кабина с иллюминатором и красный нос с ушками
//! (scripts/entities/rocket.gd). Собирается он снизу вверх, перед стартом дрожит и пыхтит паром.

use crate::{
    canvas::{Canvas, Rect},
    catalog::Rgba,
    math::{cos, round, sin, Vec2},
    rng::Rng,
    world::STEP,
};
use alloc::vec::Vec;
use core::f32::consts::PI;

const OUT: Rgba = Rgba::opaque(0x4A3A44);
pub(crate) const BODY: Rgba = Rgba::opaque(0xF2994A);
pub(crate) const BODY_D: Rgba = Rgba::opaque(0xD0763A);
pub(crate) const BODY_HI: Rgba = Rgba::opaque(0xFFC27A);
pub(crate) const RIVET: Rgba = Rgba::opaque(0xB85E2C);
pub(crate) const NOSE: Rgba = Rgba::opaque(0xE8483A);
const NOSE_D: Rgba = Rgba::opaque(0xB8302A);
pub(crate) const STRIPE: Rgba = Rgba::opaque(0xFFF2D6);
pub(crate) const GLASS: Rgba = Rgba::opaque(0x9EDCF2);
const GLASS_HI: Rgba = Rgba::opaque(0xE8FAFF);
const FRAME: Rgba = Rgba::opaque(0x6A5A6A);
const NOZZLE: Rgba = Rgba::opaque(0x5E5A66);
const NOZZLE_D: Rgba = Rgba::opaque(0x3E3A46);
pub(crate) const DOOR: Rgba = Rgba::opaque(0xC25A3A);
pub(crate) const FLAME: Rgba = Rgba::opaque(0xFFD24A);
pub(crate) const FLAME_HOT: Rgba = Rgba::opaque(0xFF7A2A);
const EAR: Rgba = Rgba::opaque(0xFFAEC9);
const FLAG: Rgba = Rgba::opaque(0x7ED957);
const STEAM: Rgba = Rgba::WHITE.alpha(0.7);
/// Верх корпуса. Антенна с флажком ещё выше.
const TOP: f64 = -112.0;
const TIP: f64 = -126.0;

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
}

impl Steam {
    pub fn new(seed: i64) -> Self {
        Self {
            puffs: Vec::new(),
            dice: Rng::new(seed),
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

/// Корпус, который стоит низом сопла в этой точке. Выше линии `cut` его ещё не собрали.
struct Hull<'a> {
    canvas: &'a mut Canvas,
    x: f64,
    y: f64,
    cut: f64,
}

impl Hull<'_> {
    /// Деталь, от верха которой отсчитывают остальное. Её место игра держит в `f32`.
    fn detail(&mut self, y: f64) -> Hull<'_> {
        Hull {
            canvas: self.canvas,
            x: self.x,
            y: f64::from((self.y + y) as f32),
            cut: self.cut,
        }
    }

    fn part(&mut self, color: Rgba, [x, y, wide, tall]: [f64; 4]) {
        let Rect { x, y, w, h } = Rect::new(
            (self.x + x) as f32,
            (self.y + y) as f32,
            wide as f32,
            tall as f32,
        );
        let bottom = f64::from(y + h);
        let top = f64::from(y).max(self.cut);
        if top < bottom {
            let rect = Rect::new(x, top as f32, w, (bottom - top) as f32);
            self.canvas.rect(rect, color);
        }
    }

    fn disk(&mut self, color: Rgba, radius: i32) {
        for y in -radius..=radius {
            let half = f64::from((radius * radius - y * y).isqrt());
            self.part(color, [-half, y.into(), half * 2.0 + 1.0, 1.0]);
        }
    }

    fn draw(&mut self) {
        self.part(NOZZLE, [-10.0, -8.0, 20.0, 8.0]);
        self.part(NOZZLE_D, [-8.0, -3.0, 16.0, 3.0]);
        for i in 0..4 {
            let step = f64::from(i);
            let tall = 28.0 - step * 6.0;
            self.part(NOSE, [-18.0 - step * 2.0, -8.0 - tall, 3.0, tall]);
            self.part(NOSE, [15.0 + step * 2.0, -8.0 - tall, 3.0, tall]);
        }
        let mut tank = self.detail(TOP + 18.0);
        tank.part(OUT, [-15.0, 0.0, 30.0, 86.0]);
        tank.part(BODY, [-14.0, 1.0, 28.0, 84.0]);
        tank.part(BODY_HI, [-13.0, 2.0, 3.0, 82.0]);
        tank.part(BODY_D, [10.0, 2.0, 3.0, 82.0]);
        self.part(STRIPE, [-14.0, -50.0, 28.0, 3.0]);
        let mut tank = self.detail(TOP + 18.0);
        for row in 0..10 {
            let y = 6.0 + f64::from(row) * 8.0;
            tank.part(RIVET, [-12.0, y, 1.0, 1.0]);
            tank.part(RIVET, [11.0, y, 1.0, 1.0]);
        }
        let mut window = self.detail(-74.0);
        window.disk(FRAME, 8);
        window.disk(GLASS, 6);
        window.part(GLASS_HI, [-3.0, -4.0, 2.0, 2.0]);
        let mut door = self.detail(-40.0);
        door.part(OUT, [-7.0, 0.0, 14.0, 32.0]);
        door.part(DOOR, [-6.0, 1.0, 12.0, 30.0]);
        door.part(STRIPE, [3.0, 16.0, 2.0, 2.0]);
        door.part(BODY_HI, [-5.0, 2.0, 10.0, 1.0]);
        // Нос — ступенчатый конус, на кончике ушки и флажок.
        for i in 0..6 {
            let step = f64::from(i);
            let wide = 30.0 - step * 5.0;
            let color = if i % 2 == 0 { NOSE } else { NOSE_D };
            self.part(color, [wide * -0.5, TOP + 15.0 - step * 3.0, wide, 3.0]);
        }
        for x in [-8.0, 4.0] {
            self.part(NOSE_D, [x, TOP - 2.0, 4.0, 2.0]);
            self.part(NOSE_D, [x + 1.0, TOP - 4.0, 2.0, 2.0]);
            self.part(EAR, [x + 1.0, TOP - 2.0, 2.0, 1.0]);
        }
        self.part(OUT, [0.0, TOP - 10.0, 1.0, 10.0]);
        self.part(FLAG, [1.0, TOP - 10.0, 6.0, 4.0]);
    }
}

/// Котолёт, который стоит низом сопла в начале координат.
pub fn draw(canvas: &mut Canvas, look: &Look, steam: &Steam) {
    let (x, y) = (look.shake(), f64::from(-look.lift() as f32));
    let mut flame = |color: Rgba, half: f64, tall: f64| {
        let rect = [x - half, y, half * 2.0, tall].map(|n| n as f32);
        let [x, y, wide, tall] = rect;
        canvas.rect(Rect::new(x, y, wide, tall), color);
    };
    let puffs = look.countdown.filter(|&left| left < 2.0);
    let tall = match (look.flight, puffs) {
        (Some(_), _) => Some(26.0 + sin(look.time * 30.0) * 5.0),
        (None, Some(_)) => Some(8.0 + sin(look.time * 40.0) * 3.0),
        (None, None) => None,
    };
    if let Some(tall) = tall {
        flame(FLAME_HOT, 7.0, tall * 0.6);
        flame(FLAME, 4.0, tall);
        flame(Rgba::WHITE, 2.0, tall * 0.4);
    }
    let cut = TIP * look.build.clamp(0.0, 1.0);
    Hull { canvas, x, y, cut }.draw();
    for &(at, _, left) in &steam.puffs {
        let share = left.clamp(0.0, 1.0);
        let size = Vec2::new(3.0 + (1.0 - share) * 4.0, 3.0 + (1.0 - share) * 4.0);
        let corner = at.offset(x, 0.0) - size * 0.5;
        let rect = Rect::new(corner.x, corner.y, size.x, size.y);
        canvas.rect(rect, STEAM.alpha(f64::from(STEAM.a) * share));
    }
}
