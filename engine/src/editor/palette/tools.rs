//! Запоминаемая часть MapEditor. Рамка выделения, штамп и активный жест
//! живут только до выхода из редактора и в словарь мира не попадают.

use super::{Brush, Palette};
use crate::{
    catalog::{Item, Tile},
    godot::Variant,
};
use alloc::vec::Vec;

const QUICK: [Brush; 9] = [
    Brush::Tile(Tile::STONE),
    Brush::Tile(Tile::DIRT),
    Brush::Tile(Tile::GRASS),
    Brush::Tile(Tile::SAND),
    Brush::Tile(Tile::COAL_ORE),
    Brush::Tile(Tile::WATER),
    Brush::Tile(Tile::LIGHT_CRYSTAL),
    Brush::Tile(Tile::ROOM_PANEL),
    Brush::Item(Item::CHEST),
];
const SIZES: [i64; 5] = [1, 3, 5, 7, 9];
const DENSITIES: [f64; 3] = [0.04, 0.12, 0.30];

/// Порядок задан MapEditor.Tool и используется в сохранениях.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
#[repr(i64)]
pub enum Tool {
    Brush,
    Eraser,
    Area,
    Seed,
    Hand,
}

impl Tool {
    pub const ALL: [Self; 5] = [
        Self::Brush,
        Self::Eraser,
        Self::Area,
        Self::Seed,
        Self::Hand,
    ];

    fn from_index(index: i64) -> Self {
        Self::ALL[index.clamp(0, Self::Hand as i64) as usize]
    }

    pub fn name(self) -> &'static str {
        ["Кисть", "Ластик", "Область", "Сеятель", "Рука"][self as usize]
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Tools {
    quick: [Option<Brush>; 9],
    selected: usize,
    tool: Tool,
    sizes: [i64; 5],
    density: usize,
}

impl Tools {
    pub fn open(palette: &Palette, saved: &Variant) -> Self {
        let pairs = saved.list("quick");
        let quick = if pairs.is_empty() {
            QUICK.map(Some)
        } else {
            core::array::from_fn(|i| pairs.get(i).and_then(|v| palette.from_pair(v)))
        };
        let mut sizes = [1, 3, 1, 7, 1];
        let loaded = saved.list("sizes");
        if loaded.len() == sizes.len() {
            for (size, value) in sizes.iter_mut().zip(loaded) {
                // На середине между двумя размерами выбирается меньший.
                let n = value.as_int().unwrap_or(*size);
                *size = SIZES.into_iter().min_by_key(|s| s.abs_diff(n)).unwrap();
            }
        }
        Self {
            quick,
            selected: saved.int("sel", 0).clamp(0, 8) as usize,
            tool: Tool::from_index(saved.int("tool", 0)),
            sizes,
            density: saved.int("density", 1).clamp(0, 2) as usize,
        }
    }

    /// Обновляем только свои поля. В том же словаре хранится положение камеры.
    pub fn write(&self, saved: &mut Variant) {
        let pairs = self.quick.iter().map(|brush| {
            brush
                .map(Brush::pair)
                .unwrap_or_else(|| Variant::Array(Vec::new()))
        });
        saved.set("quick", pairs.collect::<Variant>());
        saved.set("sel", self.selected as i64);
        saved.set("tool", self.tool as i64);
        saved.set("sizes", self.sizes.into_iter().collect::<Variant>());
        saved.set("density", self.density as i64);
    }

    pub fn quick(&self) -> &[Option<Brush>; 9] {
        &self.quick
    }

    pub fn selected(&self) -> usize {
        self.selected
    }

    pub fn brush(&self) -> Option<Brush> {
        self.quick[self.selected]
    }

    /// Повторный выбор находит первую ячейку с такой кистью.
    pub fn pick(&mut self, palette: &Palette, brush: Brush) {
        if !palette.valid(brush) {
            return;
        }
        if let Some(i) = self.quick.iter().position(|&b| b == Some(brush)) {
            self.selected = i;
        } else {
            self.quick[self.selected] = Some(brush);
        }
        self.after_pick(brush);
    }

    pub fn select(&mut self, palette: &Palette, index: i64) {
        let Ok(i) = usize::try_from(index) else {
            return;
        };
        let Some(slot) = self.quick.get_mut(i) else {
            return;
        };
        self.selected = i;
        // Из альбома могли убрать набросок с тех пор, как открыли мастерскую.
        if let Some(brush) = *slot {
            if matches!(brush, Brush::Sketch(_)) && !palette.valid(brush) {
                *slot = None;
            } else {
                self.after_pick(brush);
            }
        }
    }

    fn after_pick(&mut self, brush: Brush) {
        if matches!(self.tool, Tool::Eraser | Tool::Hand) || matches!(brush, Brush::Sketch(_)) {
            self.tool = Tool::Brush;
        }
    }

    pub fn tool(&self) -> Tool {
        self.tool
    }

    /// Повторное нажатие сеятеля меняет густоту. При отмене штампа
    /// интерфейс оставляет прежний инструмент без повторного нажатия.
    pub fn set_tool(&mut self, index: i64) {
        let next = Tool::from_index(index);
        if next == self.tool && next == Tool::Seed {
            self.step_density();
        }
        self.tool = next;
    }

    pub fn size(&self) -> i64 {
        self.sizes[self.tool as usize]
    }

    pub fn step_size(&mut self, step: i64) {
        let index = (self.size() - 1) / 2;
        self.sizes[self.tool as usize] = SIZES[index.saturating_add(step).clamp(0, 4) as usize];
    }

    pub fn density(&self) -> usize {
        self.density
    }

    pub fn density_name(&self) -> &'static str {
        ["редко", "средне", "густо"][self.density]
    }

    pub fn seed_chance(&self) -> f64 {
        DENSITIES[self.density]
    }

    pub fn step_density(&mut self) {
        self.density = (self.density + 1) % DENSITIES.len();
    }
}
