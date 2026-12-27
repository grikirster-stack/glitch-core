//! Указатель у Большого дерева (YardSignpost). Стрелки видно издалека,
//! надписи над ними проступают, когда подходит котик или камера редактора.

use crate::{
    art::SIZE,
    canvas::Rect,
    catalog::Rgba,
    math::{move_toward, Vec2},
    world::GameWorld,
    worldgen::{Cell, Lake, Place, World},
};
use alloc::{format, string::String, vec::Vec};

/// Столбик и стрелки в местных координатах. Их же рисует второй слой улицы.
pub use crate::street::signpost as draw;

const SIGN_X: i32 = 14;
const SHOW_DIST: f64 = 140.0;
pub const POST_H: f32 = 24.0;

/// Место у земли посередине клетки, как в HomeYard.signpost_pos.
pub fn position(camp: Cell) -> Vec2 {
    let size = f64::from(SIZE);
    Vec2::new(
        (f64::from(camp.x) + f64::from(SIGN_X) + 0.5) * size,
        (f64::from(camp.y) + 1.0) * size,
    )
}

pub fn visible(world: &GameWorld) -> bool {
    world.land.has_yard && world.yard_stands()
}

/// Готовая строка над дощечкой и направление её острия.
#[derive(Clone, Debug, Default, Eq, PartialEq)]
pub struct Board {
    pub text: String,
    pub to_right: bool,
}

impl Board {
    fn new(name: &str, to_right: bool) -> Self {
        let text = if to_right {
            format!("{name} →")
        } else {
            format!("← {name}")
        };
        Self { text, to_right }
    }
}

/// Сверху Мурград, ниже ближайшее дикое озеро. При равных расстояниях
/// остаётся первое в списке. Лужу двора узнаём по запасу рыбы.
pub fn boards_for(x: i32, village: Option<(i32, Place)>, lakes: &[Lake]) -> Vec<Board> {
    let town = village.filter(|&(at, _)| at >= 0).map(|(at, place)| {
        let name = match place {
            Place::Surface => "Мурград",
            Place::Sky => "Мурград ↑",
            Place::Deep => "Мурград ↓",
        };
        Board::new(name, at > x)
    });
    let lake = lakes
        .iter()
        .filter(|lake| lake.fish.is_none())
        .map(|lake| lake.x + lake.w / 2)
        .min_by_key(|mid| mid.abs_diff(x))
        .filter(|&mid| mid >= 0)
        .map(|mid| Board::new("Озеро", mid > x));
    town.into_iter().chain(lake).collect()
}

pub fn boards(land: &World) -> Vec<Board> {
    let village = land.village.as_ref().map(|v| (v.cell.x, v.place));
    boards_for(land.camp.x + SIGN_X, village, &land.lakes)
}

/// Плавность надписей живёт в сцене. Пока дерева нет, прозрачность не меняется.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Fade {
    alpha: f64,
}

impl Fade {
    pub fn step(&mut self, dt: f64, eye: Vec2, at: Vec2, visible: bool) {
        if visible {
            let near = eye.distance_to(at) < SHOW_DIST;
            self.alpha = move_toward(self.alpha, if near { 1.0 } else { 0.0 }, dt * 3.0);
        }
    }

    pub fn alpha(&self) -> f64 {
        self.alpha
    }

    pub fn readable(&self) -> bool {
        self.alpha > 0.01
    }
}

/// Подложка и её цвет, начало строки на базовой линии и цвет букв.
/// Ширину даёт шрифт клиента. Нумерация сверху, нижняя строка всегда над столбиком.
pub fn board_label(i: usize, count: usize, width: f32, alpha: f64) -> (Rect, Rgba, Vec2, Rgba) {
    let x = -width * 0.5;
    let y = -POST_H - 4.0 - (count as f32 - 1.0 - i as f32) * 10.0;
    (
        Rect::new(x - 2.0, y - 7.0, width + 4.0, 9.0),
        Rgba::rgb(0.13, 0.10, 0.13).alpha(0.7 * alpha),
        Vec2 { x, y },
        Rgba::rgb(1.0, 0.95, 0.78).alpha(alpha),
    )
}
