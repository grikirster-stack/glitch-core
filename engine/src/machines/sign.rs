//! Вывеска двора соседа по ярмарке (`FairYards.draw_sign`) и флажки побед: у соседа — на ней, у игрока — над его
//! копилкой (`FishPail.draw_wins`).

use super::{
    work::{GOLD, RED},
    Pen,
};
use crate::{
    canvas::{Canvas, Rect},
    catalog::Rgba,
    math::{round, Vec2},
    world::Bot,
};
use alloc::{format, string::String};

/// Доска вывески и плашка под числом побед.
pub const PLATE: Rgba = Rgba::opaque(0x392538);
const POLE: Rgba = Rgba::opaque(0x8E623E);
/// Вымпел по рядам сверху вниз, остриём вправо.
const PENNANT: [f32; 5] = [2.0, 4.0, 5.0, 4.0, 2.0];
const STEP: f64 = 7.0;
/// Столько точек занимает буква в шрифте клиента вместе с просветом: число рядом с флажками пишет он.
const LETTER: i32 = 6;

/// Ряд флажков побед. Не влезли все — их на один меньше, а слева число.
#[derive(Clone, Copy, Debug)]
pub struct Wins {
    count: i32,
    most: i32,
    /// Середина ряда у оснований древков.
    at: Vec2,
    /// Во сколько раз крупнее.
    scale: f32,
    /// По `at` встаёт середина всего ряда вместе с числом, а не одни флажки.
    is_centred: bool,
}

impl Wins {
    /// Над копилкой игрока, левее флага хозяйства.
    pub fn over_pail(count: i32) -> Self {
        Self {
            count,
            most: 3,
            at: Vec2 { x: -4.0, y: -9.0 },
            scale: 1.0,
            is_centred: false,
        }
    }

    /// На верхней рейке вывески.
    pub fn on_sign(bot: Bot, count: i32) -> Self {
        Self {
            count,
            most: 5,
            at: Vec2 {
                x: bot.side(),
                y: bot.sign().y,
            },
            scale: 2.0,
            is_centred: true,
        }
    }

    /// Число слева и где его пишут: левый край и низ букв. `None` — все флажки и так видно.
    pub fn label(&self) -> Option<(String, Vec2)> {
        let label = (self.count > self.most).then(|| format!("×{}", self.count))?;
        let spot = Vec2 {
            x: self.first() - 3.0 * self.scale - self.wide() as f32,
            y: self.at.y - 3.0 * self.scale,
        };
        Some((label, spot))
    }

    /// Ширина числа. Ноль — его нет.
    fn wide(&self) -> i32 {
        if self.count <= self.most {
            return 0;
        }
        let digits = self.count.unsigned_abs().ilog10() as i32 + 1;
        (digits + 1) * LETTER - 1
    }

    fn shown(&self) -> i32 {
        if self.count > self.most {
            self.most - 1
        } else {
            self.count
        }
    }

    /// Где стоит первое древко.
    fn first(&self) -> f32 {
        let (x, scale, wide) = (self.at.x(), f64::from(self.scale), f64::from(self.wide()));
        let row = f64::from(self.shown() - 1) * STEP * scale;
        round(if self.is_centred && wide > 0.0 {
            let whole = row + 11.0 * scale + wide;
            x - whole * 0.5 + 5.0 * scale + wide
        } else {
            x - row * 0.5 - 3.0 * scale
        }) as f32
    }

    pub fn draw(&self, canvas: &mut Canvas) {
        let (first, scale) = (self.first(), self.scale);
        let top = self.at.y - 9.0 * scale;
        for i in 0..self.shown() {
            let x = first + i as f32 * STEP as f32 * scale;
            canvas.rect(Rect::new(x, top, scale, 9.0 * scale), POLE);
            canvas.rect(Rect::new(x, top - scale, scale, scale), GOLD);
            for (row, long) in (0..).zip(PENNANT) {
                let color = if row < 2 { Rgba::opaque(0xFF7A5C) } else { RED };
                let y = top + row as f32 * scale;
                canvas.rect(Rect::new(x + scale, y, long * scale, scale), color);
            }
        }
    }
}

impl Pen<'_> {
    /// Столбы, доска, рейка и гирлянда у копилки соседа. Название двора пишет клиент.
    pub fn fair_sign(&mut self, bot: Bot) {
        let (x, tint, canvas) = (bot.side(), bot.tint(), &mut *self.canvas);
        for post in [x - 31.0, x + 31.0] {
            canvas.rect(Rect::new(post, -68.0, 3.0, 76.0), Rgba::opaque(0x754733));
            canvas.rect(Rect::new(post, -68.0, 1.0, 76.0), Rgba::opaque(0xD2995D));
        }
        canvas.rect(Rect::new(x - 40.0, -80.0, 80.0, 22.0), PLATE);
        canvas.frame(Rect::new(x - 39.0, -79.0, 78.0, 20.0), 1.0, tint);
        let rail = Rect::new(x - 43.0, -83.0, 86.0, 4.0);
        canvas.rect(rail, Rgba::opaque(0xA16343));
        for i in 0..7 {
            let left = x - 35.0 + (11 * i) as f32;
            let corners = [(0.0, 0.0), (8.0, 0.0), (4.0, 7.0)];
            let corners = corners.map(|(dx, dy)| Vec2 {
                x: left + dx,
                y: dy - 58.0,
            });
            let color = if i % 2 == 0 {
                tint
            } else {
                Rgba::opaque(0xFFF1C8)
            };
            canvas.triangle(corners, color);
        }
    }
}
