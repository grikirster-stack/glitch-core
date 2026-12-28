//! Рисунок Большого Мура (`GiantCat._draw`): обычный котик, только вдвое больше. Во сне глаза у него
//! закрыты, а когда он сердит — красные. Здесь же трещины в стене от его лапы и сердечки. Имя и слова над
//! ним пишет клиент.

use crate::{
    body::center,
    canvas::{Canvas, Rect},
    cat::{self, Look, Mood, Outfit, Pose, Stance},
    catalog::Rgba,
    math::Vec2,
    ninja, worker,
    worldgen::Cell,
};

/// Окрас «Дымок», обычные ушки и шарфик, без рюкзака.
const LOOK: Look = Look(4 | 4 << 4 | 3 << 12);
/// Во сколько раз он больше котика.
const SCALE: f32 = 2.0;
/// С такой скоростью он шагает во всю длину лап.
const STRIDE_SPEED: f64 = 60.0;
const RED: Rgba = Rgba::opaque(0xE83A3A);
const OUT: Rgba = Rgba::opaque(0x2A1E24);
const CRACK: Rgba = Rgba::rgb(0.1, 0.07, 0.09).alpha(0.85);
/// Точки трещины от левого верхнего угла клетки.
const CRACKS: [(f32, f32); 11] = [
    (7.0, 1.0),
    (8.0, 3.0),
    (6.0, 5.0),
    (7.0, 7.0),
    (9.0, 9.0),
    (8.0, 11.0),
    (10.0, 13.0),
    (4.0, 8.0),
    (3.0, 9.0),
    (12.0, 6.0),
    (13.0, 5.0),
];

/// Что видно у Мура в этом кадре.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Figure<'a> {
    pub at: Vec2,
    pub facing: i32,
    /// Фаза шага и часы рисунка.
    pub stride: f64,
    pub breath: f64,
    /// Скорость вбок, пикселей в секунду.
    pub speed: f64,
    pub naps: bool,
    pub is_angry: bool,
    /// Замахнулся: лапа поднята.
    pub aims: bool,
    /// Светлый после удара.
    pub hurt: bool,
    /// Над ним «ШШШ!» и «БАМ!».
    pub hisses: bool,
    pub bangs: bool,
    /// Сколько секунд над ним летят сердечки.
    pub hearts: Option<f64>,
    /// Клетки, которые треснули от его лапы.
    pub cracks: &'a [(Cell, f64)],
}

impl Figure<'_> {
    fn pose(&self) -> Pose {
        Pose {
            facing: self.facing,
            walk: self.stride,
            breath: self.breath * if self.naps { 0.4 } else { 1.0 },
            speed: self.speed.abs() / STRIDE_SPEED,
            air: false,
            work: self.aims,
            crouch: false,
            stance: Stance::Free,
        }
    }
}

/// Рисует Мура вокруг начала координат.
pub fn draw(canvas: &mut Canvas, figure: &Figure, outfit: &Outfit) {
    let pose = figure.pose();
    let mood = Mood {
        hurt: if figure.hurt { 1.0 } else { 0.0 },
        ..Mood::default()
    };
    canvas.enlarged(SCALE, |canvas| {
        worker::shadow(canvas);
        cat::draw(canvas, LOOK, &pose, &mood, outfit);
        for eye in cat::eyes(&pose) {
            let line = |y| Rect::new(eye.x, y, eye.w, 1.0);
            if figure.naps {
                canvas.rect(eye, LOOK.fur());
                canvas.rect(line(eye.bottom() - 2.0), OUT);
            } else if figure.is_angry {
                canvas.rect(eye, RED);
                canvas.rect(line(eye.y), OUT);
            }
        }
    });
    for &(Cell { x, y }, _) in figure.cracks {
        let corner = center((x, y)) - figure.at - Vec2::new(8.0, 8.0);
        for (dx, dy) in CRACKS {
            canvas.rect(Rect::new(corner.x + dx, corner.y + dy, 1.0, 1.0), CRACK);
        }
    }
}

/// Сердечки, пока он мурлычет. Летят они поверх имени.
pub fn hearts(canvas: &mut Canvas, figure: &Figure) {
    let Some(age) = figure.hearts else {
        return;
    };
    for i in 0..3 {
        let (aside, down) = (f64::from(i) * 10.0, f64::from(i % 2) * 4.0);
        let Vec2 { x, y } = Vec2::new(-12.0 + aside, -30.0 - age * 22.0 - down).rounded();
        ninja::heart(canvas, (x, y));
    }
}
