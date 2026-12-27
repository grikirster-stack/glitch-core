//! Картинки тайлов 16 × 16, нарисованные кодом: DB._build_atlas из scripts/autoload/db.gd.
//! Цвета считаются в f32, при записи дробь отбрасывается, как в Image Godot 4.7.2.
//! Поэтому атлас совпадает с игрой до байта.

mod built;
mod decor;
mod flora;
mod ground;
mod items;
mod liquid;
mod ore;
pub mod pal;

use crate::{
    catalog,
    catalog::Rgba,
    math::{round, sin},
    pixels::Image,
    rng::Rng,
};
use alloc::{boxed::Box, vec, vec::Vec};

pub use built::{hollow, plank_wall, Pattern, Style};
pub use decor::decor;
pub(crate) use flora::LANTERN;
pub use items::{block as block_icon, icon};

/// Сторона тайла в пикселях.
pub const SIZE: i32 = 16;
/// Тайлов в `IDs.T`, вместе с воздухом.
pub const TILES: usize = catalog::Tile::COUNT;
/// Видов поверхности: луг, средние пещеры, глубина, снег, мицелий, мостовая, лес, кости.
pub const GROUNDS: usize = 8;
/// Фактур на вид поверхности. Какую взять, решает хэш клетки.
pub const TEXTURES: usize = 4;
const MASKS: usize = 16;
/// Вариантов на тайл: поверхность × фактура × маска открытых сторон.
pub const VARIANTS: usize = GROUNDS * TEXTURES * MASKS;
/// Высот водяного столба, у каждой своя картинка.
pub const WATER_HEIGHTS: usize = 80;

/// Маска сторон, к которым тайл открыт.
pub const TOP: u8 = 1;
pub const RIGHT: u8 = 2;
pub const BOTTOM: u8 = 4;
pub const LEFT: u8 = 8;

const PAVED: usize = 5;
const FOREST: usize = 6;
const BONES: usize = 7;

const SIDES: [(i32, i32); 4] = [(1, 0), (-1, 0), (0, 1), (0, -1)];

/// Действия над цветом с точностью Color из Godot.
impl Rgba {
    pub const WHITE: Self = Self::rgb(1.0, 1.0, 1.0);

    pub const fn rgb(r: f32, g: f32, b: f32) -> Self {
        Self { r, g, b, a: 1.0 }
    }

    /// `Color("#RRGGBB")`.
    pub const fn opaque(rgb: u32) -> Self {
        Self::hex(rgb << 8 | 0xff)
    }

    pub const fn alpha(self, a: f64) -> Self {
        Self {
            a: a as f32,
            ..self
        }
    }

    fn map(self, other: Self, f: impl Fn(f32, f32) -> f32) -> Self {
        Self {
            r: f(self.r, other.r),
            g: f(self.g, other.g),
            b: f(self.b, other.b),
            a: f(self.a, other.a),
        }
    }

    pub fn lerp(self, to: Self, weight: f64) -> Self {
        let weight = weight as f32;
        self.map(to, |from, to| from + (to - from) * weight)
    }

    pub fn lightened(self, amount: f64) -> Self {
        let amount = amount as f32;
        let up = |v: f32| v + (1.0 - v) * amount;
        Self {
            a: self.a,
            ..Self::rgb(up(self.r), up(self.g), up(self.b))
        }
    }

    pub fn darkened(self, amount: f64) -> Self {
        let keep = 1.0 - amount as f32;
        Self {
            a: self.a,
            ..Self::rgb(self.r * keep, self.g * keep, self.b * keep)
        }
    }

    /// Насколько он светлый для глаза (`Color.get_luminance`).
    pub(crate) fn luminance(self) -> f32 {
        0.2126 * self.r + 0.7152 * self.g + 0.0722 * self.b
    }

    /// Светлее при положительном сдвиге, темнее при отрицательном.
    pub(crate) fn toned(self, tone: f64) -> Self {
        if tone >= 0.0 {
            self.lightened(tone)
        } else {
            self.darkened(-tone)
        }
    }

    /// Поверх другого цвета (`Color.blend`). Хотя бы один из двух не прозрачен.
    pub(crate) fn over(self, under: Self) -> Self {
        let keep = 1.0 - self.a;
        let a = under.a * keep + self.a;
        let mix = |under_part: f32, part: f32| (under_part * under.a * keep + part * self.a) / a;
        Self {
            a,
            ..Self::rgb(
                mix(under.r, self.r),
                mix(under.g, self.g),
                mix(under.b, self.b),
            )
        }
    }

    pub(crate) fn bytes(self) -> [u8; 4] {
        // Приведение к u8 насыщается и отбрасывает дробь, как CLAMP и uint8_t в Image.
        [self.r, self.g, self.b, self.a].map(|v| (f64::from(v) * 255.0) as u8)
    }

    pub(crate) fn from_bytes(rgba: [u8; 4]) -> Self {
        let [r, g, b, a] = rgba.map(|v| (f64::from(v) / 255.0) as f32);
        Self { r, g, b, a }
    }
}

/// Картинка одной клетки, пиксели RGBA по строкам.
#[derive(Clone, PartialEq, Eq)]
pub struct Picture(pub [[u8; 4]; 256]);

impl Picture {
    fn new() -> Self {
        Self([[0; 4]; 256])
    }

    /// Точка за краем картинки пропускается.
    fn set(&mut self, x: i32, y: i32, color: Rgba) {
        if (0..SIZE).contains(&x) && (0..SIZE).contains(&y) {
            self.0[(y * SIZE + x) as usize] = color.bytes();
        }
    }

    fn rect(&mut self, x: i32, y: i32, w: i32, h: i32, color: Rgba) {
        for row in y..y + h {
            for column in x..x + w {
                self.set(column, row, color);
            }
        }
    }

    fn dots(&mut self, places: &[(i32, i32)], color: Rgba) {
        for &(x, y) in places {
            self.set(x, y, color);
        }
    }

    fn alpha(&self, x: i32, y: i32) -> u8 {
        self.0[(y * SIZE + x) as usize][3]
    }

    fn empty(&self, x: i32, y: i32) -> bool {
        self.alpha(x, y) < 128
    }

    /// Зеркально слева направо.
    fn flip(&mut self) {
        for row in self.0.chunks_mut(SIZE as usize) {
            row.reverse();
        }
    }

    /// Контур в одну точку вокруг нарисованного (`DB.outline_icon`).
    fn outline(&mut self, color: Rgba) {
        let drawn = self.clone();
        let inside = |x: i32, y: i32| (0..SIZE).contains(&x) && (0..SIZE).contains(&y);
        let solid = |x: i32, y: i32| inside(x, y) && !drawn.empty(x, y);
        for y in 0..SIZE {
            for x in 0..SIZE {
                let beside = SIDES.iter().any(|(dx, dy)| solid(x + dx, y + dy));
                if beside && drawn.alpha(x, y) <= 25 {
                    self.set(x, y, color);
                }
            }
        }
    }

    /// `Image.blend_rect` на всю клетку.
    fn blend(&mut self, over: &Self) {
        for (under, &over) in self.0.iter_mut().zip(&over.0) {
            if over[3] != 0 {
                let mixed = Rgba::from_bytes(over).over(Rgba::from_bytes(*under));
                *under = mixed.bytes();
            }
        }
    }
}

impl From<&Picture> for Image {
    fn from(picture: &Picture) -> Self {
        Self {
            width: SIZE,
            height: SIZE,
            pixels: picture.0.to_vec(),
        }
    }
}

/// Все картинки тайлов и таблица «тайл и вариант → картинка».
pub struct Atlas {
    pub tiles: Vec<Picture>,
    slots: Box<[u16]>,
}

/// Картинки нет: воздух.
pub const NONE: u16 = u16::MAX;

impl Atlas {
    /// Рисует атлас. `styles` — вид восьми своих блоков мира сервера.
    pub fn new(styles: &[Style; 8]) -> Self {
        let mut atlas = Self {
            tiles: Vec::with_capacity(7104),
            slots: vec![NONE; TILES * VARIANTS].into_boxed_slice(),
        };
        for id in 1..TILES as u8 {
            match kind(id) {
                Kind::Ground => atlas.ground(id),
                Kind::Water => atlas.water(id),
                Kind::Topped => {
                    let base = base(id, 0, 0, styles);
                    let mut open = base.clone();
                    open.blend(&built::top(id));
                    let slot = atlas.push(base);
                    atlas.push(open);
                    for variant in 0..VARIANTS {
                        atlas.slots[index(id, variant)] = slot + (variant & 1) as u16;
                    }
                }
                Kind::Flora => {
                    for texture in 0..TEXTURES {
                        for mask in 0..MASKS as u8 {
                            let slot = atlas.push(flora::tile(id, texture as i32, mask));
                            for ground in 0..GROUNDS {
                                let variant = variant(ground, texture, mask);
                                atlas.slots[index(id, variant)] = slot;
                            }
                        }
                    }
                }
                Kind::Single => {
                    let slot = atlas.push(base(id, 0, 0, styles));
                    atlas.slots[index(id, 0)..index(id, VARIANTS)].fill(slot);
                }
            }
        }
        atlas
    }

    fn push(&mut self, tile: Picture) -> u16 {
        self.tiles.push(tile);
        (self.tiles.len() - 1) as u16
    }

    fn ground(&mut self, id: u8) {
        for ground in 0..GROUNDS {
            let [top, right, bottom, left] = ground::edges(id, ground);
            for texture in 0..TEXTURES {
                let base = ground::tile(id, ground, texture);
                for mask in 0..MASKS as u8 {
                    let mut tile = base.clone();
                    // Верх поверх углов, поэтому он последний.
                    for (side, edge) in [
                        (RIGHT, &right),
                        (LEFT, &left),
                        (BOTTOM, &bottom),
                        (TOP, &top),
                    ] {
                        if mask & side != 0 {
                            tile.blend(edge);
                        }
                    }
                    let slot = self.push(tile);
                    self.slots[index(id, variant(ground, texture, mask))] = slot;
                }
            }
        }
    }

    fn water(&mut self, id: u8) {
        let start = index(id, 0);
        for height in 1..=WATER_HEIGHTS {
            self.slots[start + height] = self.push(liquid::water(height as i32));
        }
        self.slots[start] = self.slots[start + SIZE as usize];
        let deepest = self.slots[start + WATER_HEIGHTS];
        self.slots[start + WATER_HEIGHTS..start + VARIANTS].fill(deepest);
    }

    /// Номер картинки в `tiles`. У воздуха — `NONE`.
    pub fn slot(&self, id: u8, variant: usize) -> u16 {
        self.slots[index(id, variant)]
    }
}

fn index(id: u8, variant: usize) -> usize {
    usize::from(id) * VARIANTS + variant
}

/// Номер варианта по поверхности, фактуре и маске открытых сторон.
pub fn variant(ground: usize, texture: usize, mask: u8) -> usize {
    ((ground * TEXTURES + texture) << 4) | usize::from(mask)
}

enum Kind {
    /// Порода: поверхность, фактура и кромки со всех сторон.
    Ground,
    /// Две картинки: верх закрыт и открыт.
    Topped,
    Flora,
    Water,
    Single,
}

fn kind(id: u8) -> Kind {
    use pal::id::*;
    match id {
        STONE | DIRT | GRASS | SAND | SANDSTONE | MOSS | COPPER_ORE | IRON_ORE | CRYSTAL_ORE
        | COAL_ORE | SCRAP_ORE | SULFUR_ORE | FOSSIL => Kind::Ground,
        WATER => Kind::Water,
        STEEL | PANEL | STEEL_WALL | LAVA | ICE | MUSH_CAP | RUBBER => Kind::Topped,
        TREE | LEAVES | BARK | FOLIAGE | GARLAND => Kind::Flora,
        _ => Kind::Single,
    }
}

fn base(id: u8, ground: usize, texture: usize, styles: &[Style; 8]) -> Picture {
    let mut rng = brush(id, ground, texture, 0);
    let mut tile = Picture::new();
    if id == pal::id::LAVA {
        liquid::lava(&mut tile, &mut rng);
    } else {
        built::tile(&mut tile, id, styles, &mut rng);
    }
    tile
}

/// Генератор картинки: у каждого тайла, поверхности и фактуры свой поток (`DB._rng_for`).
fn brush(id: u8, ground: usize, texture: usize, salt: i64) -> Rng {
    Rng::new(9871 + i64::from(id) * 7717 + ground as i64 * 1319 + texture as i64 * 977 + salt * 31)
}

fn chance(rng: &mut Rng, share: f64) -> bool {
    f64::from(rng.randf()) < share
}
