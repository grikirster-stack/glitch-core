//! Миникарта из scripts/ui/hud.gd. Рельеф берём с левого края пикселя, разведку
//! из центра, а для постройки достаточно одной клетки где угодно в пикселе.

use crate::{
    art::pal,
    body::cell_of,
    canvas::Rect,
    catalog::Rgba,
    pixels::Image,
    terrain::{tile, HEIGHT as H, WIDTH as W},
    world::{GameWorld, STEP},
    worldgen::Cell,
};

pub const WIDTH: usize = 186;
pub const HEIGHT: usize = 52;
const SKY: Rgba = Rgba::opaque(0x4e3f5c);
/// Первые две главы журнала находятся в лагере, остальные — в руинах.
const BASE_TERMINALS: u8 = 2;

/// Слой рельефа и построек. Туман и метки читают мир при каждом показе.
pub struct Minimap {
    image: Image,
    surface: Option<[(u8, u8); WIDTH]>,
    revision: u32,
    ticks: u32,
}

impl Minimap {
    pub fn new(world: &GameWorld) -> Self {
        let mut map = Self {
            image: Image::new(WIDTH as i32, HEIGHT as i32),
            surface: None,
            revision: 0,
            ticks: 0,
        };
        map.refresh(world);
        map
    }

    pub fn image(&self) -> &Image {
        &self.image
    }

    /// Как MAP_CHECK_SEC в HUD, сверяем клетки раз за игровую секунду.
    pub fn step(&mut self, world: &GameWorld) {
        self.ticks += 1;
        if self.ticks >= (1. / STEP) as u32 {
            self.refresh(world);
        }
    }

    pub fn refresh(&mut self, world: &GameWorld) {
        self.ticks = 0;
        let surface = &world.land.surface;
        let cells = &world.cells;
        // Твёрдость меняется при стройке, но не при замене камня песком.
        let profile = core::array::from_fn(|px| {
            let x = px * W / WIDTH;
            let top = surface[x];
            (top, cells.tile(x as i32, i32::from(top)))
        });
        if self.surface != Some(profile) {
            self.paint_ground(&profile);
            self.surface = Some(profile);
        } else if self.revision == cells.revision() {
            return;
        } else {
            // После демонтажа HUD возвращает цвет неба даже на границе с землёй.
            let metal = pal::METAL.bytes();
            let sky = SKY.bytes();
            for dot in &mut self.image.pixels {
                if *dot == metal {
                    *dot = sky;
                }
            }
        }
        self.revision = cells.revision();
        self.paint_buildings(world, &profile);
    }

    fn paint_ground(&mut self, profile: &[(u8, u8); WIDTH]) {
        let sky = SKY.bytes();
        for (px, &(top, id)) in profile.iter().enumerate() {
            let ground = match id {
                tile::SAND => pal::SAND,
                tile::STONE => pal::M_BASE,
                _ => pal::S_TOP,
            }
            .bytes();
            // _bake_map_if_changed сначала вычисляет масштаб. В строке 45
            // получается 12.999… и земля начинается с 12, а не с 13.
            let scale = HEIGHT as f64 / H as f64;
            let horizon = ((f64::from(top) * scale) as usize).min(HEIGHT - 1);
            for py in 0..HEIGHT {
                self.image.pixels[py * WIDTH + px] = if py < horizon { sky } else { ground };
            }
        }
    }

    fn paint_buildings(&mut self, world: &GameWorld, profile: &[(u8, u8); WIDTH]) {
        let built = pal::METAL.bytes();
        let surface = &world.land.surface;
        let cells = &world.cells;
        for (px, &(top, _)) in profile.iter().enumerate() {
            // _paint_sky_px перемножает до деления и проверяет весь край постройки.
            let sky_rows = (usize::from(top) * HEIGHT / H).min(HEIGHT - 1);
            let left = (px * W).div_ceil(WIDTH);
            let right = ((px + 1) * W).div_ceil(WIDTH);
            for (dx, &height) in surface[left..right].iter().enumerate() {
                for y in 0..usize::from(height) {
                    let py = y * HEIGHT / H;
                    if py >= sky_rows {
                        break;
                    }
                    let tile = cells.tile((left + dx) as i32, y as i32);
                    if tile != tile::LEAVES && cells.solid(tile) {
                        self.image.pixels[py * WIDTH + px] = built;
                    }
                }
            }
        }
    }
}

/// Открыт ли пиксель миникарты. Даже у уменьшенной карты телефона маска общая.
pub fn open(world: &GameWorld, px: usize, py: usize) -> bool {
    let x = (2 * px + 1) * W / (2 * WIDTH);
    let y = (2 * py + 1) * H / (2 * HEIGHT);
    world.explored[y * W + x] != 0
}

fn visible(world: &GameWorld, cell: Cell) -> bool {
    let x = cell.x.clamp(0, W as i32 - 1) as usize;
    let y = cell.y.clamp(0, H as i32 - 1) as usize;
    open(world, x * WIDTH / W, y * HEIGHT / H)
}

pub fn ruins(world: &GameWorld) -> impl Iterator<Item = Cell> + '_ {
    world
        .land
        .terminals
        .iter()
        .filter(|t| t.chapter >= Some(BASE_TERMINALS) && visible(world, t.cell))
        .map(|t| t.cell)
}

/// Открытые на карте вентиляции и есть ли на каждой решётка.
pub fn vents(world: &GameWorld) -> impl Iterator<Item = (Cell, bool)> + '_ {
    world
        .land
        .vents
        .iter()
        .copied()
        .filter(|&cell| visible(world, cell))
        .map(|cell| (cell, world.grates.iter().any(|&(at, _)| at == cell)))
}

/// Активное ядро видно и в тумане. HUD привязывает метку к углу клетки
/// без округления и сохраняет её размер на уменьшенной карте.
pub fn core_marker(world: &GameWorld, (width, height): (i32, i32)) -> Option<Rect> {
    let cell = world.rainbow.cell?;
    let x = f64::from(cell.x) * (f64::from(width) / W as f64);
    let y = f64::from(cell.y) * (f64::from(height) / H as f64);
    Some(Rect::new(x as f32 - 3., y as f32 - 3., 6., 6.))
}

/// Угол клетки игрока в пикселях карты. HUD округляет его до рисования рамки.
pub fn player_marker(world: &GameWorld, (width, height): (i32, i32)) -> (i32, i32) {
    let (x, y) = cell_of(world.hero.position);
    (x * width / W as i32, y * height / H as i32)
}

/// Мурград выдаёт только разведанная улица. Здесь важны сами клетки мира.
pub fn village(world: &GameWorld) -> Option<Cell> {
    let cell = world.land.village.as_ref()?.cell;
    let y = cell.y - 2;
    let seen = [cell.x, cell.x - 20, cell.x + 20].into_iter().any(|x| {
        (0..W as i32).contains(&x)
            && (0..H as i32).contains(&y)
            && world.explored[y as usize * W + x as usize] != 0
    });
    seen.then_some(cell)
}
