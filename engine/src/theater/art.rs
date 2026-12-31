//! Балаганчик: полосатая крыша, занавес и ширма со звёздами. Он стоит на месте антенны и не выше места, которое ей
//! проверили: [`crate::world::Aerial`].

use super::{
    puppets::{flower, part, Cue},
    scene, Act, HALF, MIDDLE,
};
use crate::{
    aerial::Site,
    canvas::{Canvas, Draw, Rect},
    catalog::Rgba,
    math::{round, sin, Vec2},
};
use core::f64::consts::PI;

const fn c(rgb: u32) -> Rgba {
    Rgba::opaque(rgb)
}

/// Свет, середина и тень.
const WOOD: [Rgba; 3] = [c(0xD8A66C), c(0xB07A48), c(0x7A5230)];
const RED: [Rgba; 3] = [c(0xF48A7A), c(0xD9483B), c(0xA8322A)];
const CREAM: [Rgba; 2] = [c(0xFFF4EA), c(0xE2D0C0)];
const CLOTH: [Rgba; 3] = [c(0x5B5FA8), c(0x43468A), c(0x2E3068)];
const GOLD: Rgba = c(0xFFD977);
const STAGE: [Rgba; 2] = [c(0x1B1E48), c(0x2A2F66)];
const STICK: Rgba = c(0xC9A86A);

/// Высоты над землёй: край ширмы, верх сцены и карниз. Крыша — до шестидесяти.
const EDGE: f32 = 20.0;
const TALL: f32 = 26.0;
const EAVES: f32 = 52.0;
/// Половина сцены между столбами.
const OPENING: f32 = 22.0;
/// Занавес открывается за столько секунд, и по краям от него остаются складки.
const OPENS: f64 = 1.1;
const FOLD: f32 = 4.0;
/// Куда упадут цветы, через сколько секунд после конца их бросят и сколько они летят.
const FLOWERS: [(f64, f64); 2] = [(-15.0, 0.5), (14.0, 0.9)];
const FLIES: f64 = 0.7;
/// Высота клетки.
const STEP: f64 = 16.0;

/// Балаганчик в этом кадре.
#[derive(Clone, Copy, Debug)]
pub struct Booth {
    pub site: Site,
    /// Какую по счёту сказку показывают.
    pub round: usize,
    pub act: Act,
    /// Сколько секунд это уже идёт.
    pub age: f64,
    /// Часы рисунка.
    pub time: f64,
    /// Мех котика, который смотрит сказку: в одной из них есть и он.
    pub fur: Rgba,
    /// «Меньше глитча»: куклы стоят на своих местах.
    pub calm: bool,
}

impl Booth {
    /// Середина балаганчика на своей земле.
    fn middle(&self) -> Vec2 {
        Vec2::new(MIDDLE, -STEP * f64::from(self.site.raise()))
    }

    /// Сцена с куклами и занавес. Их освещает рампа: ночь их не гасит. Начало координат — земля под мачтой.
    pub fn inside(&self, canvas: &mut Canvas) {
        canvas.aside(self.middle(), |canvas| {
            // Без движения куклы стоят так, как встали бы через секунду.
            let time = if self.calm { 1.0 } else { self.age };
            stage(canvas, (self.round, self.act), time, self.fur);
            self.curtain(canvas);
            self.flowers(canvas);
        });
    }

    /// Ширма, столбы и крыша: они стоят поверх сцены.
    pub fn draw(&self, canvas: &mut Canvas) {
        let raise = self.site.raise();
        let up = |cells: i32| -STEP * f64::from(cells);
        // Земля под ящиком и под мачтой бывает на разной высоте: ширма доходит до неё везде.
        for (left, right, floor) in [(-HALF, 2.0, self.site.desk), (2.0, HALF, 0)] {
            if floor < raise {
                let (top, bottom) = (up(raise) as f32, up(floor) as f32);
                let left = (MIDDLE + left) as f32;
                let width = (MIDDLE + right) as f32 - left;
                part(
                    canvas,
                    &[Rect::new(left, top, width, bottom - top)],
                    CLOTH[2],
                );
            }
        }
        canvas.aside(self.middle(), |canvas| {
            front(canvas);
            self.roof(canvas);
        });
    }

    /// Огоньки рампы: светятся и ночью.
    pub fn shine(&self, canvas: &mut Canvas) {
        canvas.aside(self.middle(), |canvas| {
            for i in 0..5 {
                let x = -16.0 + 8.0 * i as f32;
                let flicker = if self.calm {
                    1.0
                } else {
                    0.9 + 0.1 * sin(self.time * 7.0 + f64::from(i) * 2.1)
                };
                canvas.rect(Rect::new(x, -EDGE - 1.0, 1.0, 1.0), GOLD.alpha(flicker));
                let halo = Rect::new(x - 5.0, -EDGE - 6.0, 11.0, 11.0);
                canvas.glow(halo, GOLD.alpha(0.35 * flicker));
            }
        });
    }

    /// Конец сказки: зрители бросают на сцену цветы-звёзды. Летят они из-за ширмы и падают на край.
    fn flowers(&self, canvas: &mut Canvas) {
        if self.act != Act::Picture {
            return;
        }
        for (right, starts) in FLOWERS {
            let share = if self.calm {
                1.0
            } else {
                ((self.age - starts) / FLIES).clamp(0.0, 1.0)
            };
            if share > 0.0 {
                let up = f64::from(EDGE) - 12.0 * (1.0 - share) + 16.0 * sin(PI * share);
                canvas.aside(Vec2::new(right, -up).rounded(), flower);
            }
        }
    }

    /// На сколько занавес открыт.
    fn opened(&self) -> f64 {
        match self.act {
            Act::Closed => 0.0,
            Act::Opens if self.calm => 1.0,
            Act::Opens => (self.age / OPENS).clamp(0.0, 1.0),
            Act::Line(_) | Act::Picture => 1.0,
        }
    }

    fn curtain(&self, canvas: &mut Canvas) {
        let share = self.opened() as f32;
        let wide = round(f64::from((OPENING - FOLD) * (1.0 - share) + FOLD)) as f32;
        for left in [-OPENING, OPENING - wide] {
            let half = Rect::new(left, -EDGE - TALL, wide, TALL);
            canvas.rect(half, RED[1]);
            let mut fold = 1.0;
            while fold < wide {
                canvas.rect(
                    Rect {
                        x: left + fold,
                        w: 1.0,
                        ..half
                    },
                    RED[2],
                );
                fold += 4.0;
            }
            let hem = Rect::new(left, half.bottom() - 1.0, wide, 1.0);
            canvas.rect(hem, GOLD);
        }
        if share < 0.05 {
            canvas.rect(Rect::new(0.0, -EDGE - TALL, 1.0, TALL), RED[2]);
        }
    }

    fn roof(&self, canvas: &mut Canvas) {
        let half = HALF as f32;
        let tiers = [(1.0, 3.0), (5.0, 2.0), (11.0, 2.0)];
        let mut y = -EAVES;
        let mut shape = [Rect::default(); 3];
        for (tier, (inset, high)) in shape.iter_mut().zip(tiers) {
            y -= high;
            *tier = Rect::new(-half + inset, y, (half - inset) * 2.0, high);
        }
        part(canvas, &shape, RED[1]);
        for tier in shape {
            stripes(canvas, tier, CREAM[0]);
        }
        // Фестоны карниза.
        let valance = Rect::new(-half, -EAVES, half * 2.0, 5.0);
        part(canvas, &[valance], RED[1]);
        stripes(canvas, valance, CREAM[0]);
        for i in 0..7 {
            let x = -half + 8.0 * i as f32;
            let color = if i % 2 == 0 { RED[1] } else { CREAM[0] };
            canvas.rect(Rect::new(x + 1.0, -EAVES + 5.0, 6.0, 1.0), color);
            canvas.rect(Rect::new(x + 2.0, -EAVES + 6.0, 4.0, 1.0), color);
        }
        canvas.rect(
            Rect::new(-half, -EAVES + 4.0, half * 2.0, 1.0),
            RED[2].alpha(0.5),
        );
        // Флажок.
        let top = y;
        canvas.rect(Rect::new(0.0, top - 4.0, 1.0, 4.0), WOOD[2]);
        let wave = if self.calm {
            0.0
        } else {
            round(sin(self.time * 4.0)) as f32
        };
        canvas.rect(Rect::new(1.0, top - 4.0, 3.0, 2.0), GOLD);
        canvas.rect(Rect::new(4.0, top - 4.0 + wave.max(0.0), 2.0, 1.0), GOLD);
    }
}

/// Задник и куклы через `time` секунд от начала сцены.
fn stage(canvas: &mut Canvas, (round, act): (usize, Act), time: f64, fur: Rgba) {
    let back = Rect::new(-OPENING, -EDGE - TALL, OPENING * 2.0, TALL);
    canvas.rect(back, STAGE[0]);
    canvas.rect(
        Rect {
            y: back.bottom() - 9.0,
            h: 9.0,
            ..back
        },
        STAGE[1],
    );
    for (x, y) in [(-17, 22), (-6, 24), (4, 21), (18, 23), (10, 15), (-12, 13)] {
        let at = Rect::new(x as f32, -EDGE - y as f32, 1.0, 1.0);
        canvas.rect(at, CREAM[0].alpha(0.45));
    }
    for prop in scene(round, act) {
        let (moved, spin) = prop.moves.at(time);
        let (right, up) = prop.at;
        let at = Vec2::new(f64::from(right), -f64::from(EDGE) - f64::from(up)) + moved;
        let at = at.rounded();
        let cue = Cue {
            round,
            fur,
            time,
            spin,
            room: (HALF - 2.0 - at.x()) as f32,
        };
        canvas.aside(at, |canvas| {
            if let Some(low) = prop.what.stick() {
                let long = (-f64::from(EDGE) - at.y()) as f32 - low;
                if long > 0.0 {
                    canvas.rect(Rect::new(0.0, low, 1.0, long), STICK);
                }
            }
            prop.what.draw(canvas, cue);
        });
    }
}

/// Размер снимка со сцены.
pub const SNAPSHOT: (f32, f32) = (OPENING * 2.0, TALL);

/// Снимок со сцены: строчка сказки без балаганчика, в `larger` раз крупнее. Начало координат — левый верхний угол, и
/// за края ничего не вылезает: куклы сложены из прямоугольников, и каждый обрезан.
pub fn snapshot(
    canvas: &mut Canvas,
    (round, line): (usize, usize),
    larger: f32,
    time: f64,
    fur: Rgba,
) {
    let mut whole = Canvas::default();
    let corner = Vec2::new(OPENING.into(), (EDGE + TALL).into());
    whole.aside(corner, |whole| {
        stage(whole, (round, Act::Line(line)), time, fur);
    });
    for draw in whole.list {
        let Draw::Rect(rect, color) = draw else {
            continue;
        };
        let (left, top) = (rect.x.max(0.0), rect.y.max(0.0));
        let right = rect.right().min(SNAPSHOT.0);
        let bottom = rect.bottom().min(SNAPSHOT.1);
        if left < right && top < bottom {
            let [x, y, w, h] = [left, top, right - left, bottom - top].map(|side| side * larger);
            canvas.rect(Rect::new(x, y, w, h), color);
        }
    }
}

/// Полоски шириной в восемь точек, через одну.
fn stripes(canvas: &mut Canvas, over: Rect, color: Rgba) {
    let half = HALF as f32;
    for i in (1..7).step_by(2) {
        let from = (-half + 8.0 * i as f32).max(over.x);
        let to = (-half + 8.0 * (i + 1) as f32).min(over.right());
        if from < to {
            canvas.rect(
                Rect {
                    x: from,
                    w: to - from,
                    ..over
                },
                color,
            );
        }
    }
}

/// Столбы, край сцены и ширма со звёздами.
fn front(canvas: &mut Canvas) {
    let half = HALF as f32;
    let post = half - OPENING;
    let posts = [
        Rect::new(-half, -EAVES, post, EAVES - EDGE),
        Rect::new(OPENING, -EAVES, post, EAVES - EDGE),
    ];
    for rect in posts {
        part(canvas, &[rect], WOOD[1]);
        canvas.rect(Rect { w: 1.0, ..rect }, WOOD[0]);
        canvas.rect(
            Rect {
                x: rect.right() - 1.0,
                w: 1.0,
                ..rect
            },
            WOOD[2],
        );
    }
    let screen = Rect::new(-half, -EDGE + 2.0, half * 2.0, EDGE - 2.0);
    part(canvas, &[screen], CLOTH[1]);
    for i in 0..7 {
        let fold = Rect::new(-half + 8.0 * i as f32, screen.y, 1.0, screen.h);
        canvas.rect(fold, CLOTH[2]);
        canvas.rect(
            Rect {
                x: fold.x + 1.0,
                ..fold
            },
            CLOTH[0],
        );
    }
    for (x, y) in [(-22.0, -11.0), (-9.0, -7.0), (3.0, -12.0), (17.0, -8.0)] {
        canvas.rect(Rect::new(x, y - 1.0, 1.0, 3.0), GOLD);
        canvas.rect(Rect::new(x - 1.0, y, 3.0, 1.0), GOLD);
    }
    let shelf = Rect::new(-half - 1.0, -EDGE, half * 2.0 + 2.0, 2.0);
    part(canvas, &[shelf], WOOD[1]);
    canvas.rect(Rect { h: 1.0, ..shelf }, WOOD[0]);
}
