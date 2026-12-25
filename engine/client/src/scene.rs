//! Полный мир под камерой. Тайлы нарисованы как в игре, вода и лава текут.
//! Героя, света и тумана здесь пока нет, мир не сохраняется.
use crate::render::{blend, Canvas};
use crate::{Action, BUTTONS, HEIGHT, WIDTH};
use mur_glitch_core::{
    art::{variant, Atlas, SIZE, TEXTURES},
    catalog::Catalog,
    cells::Cells,
    terrain::{self, tile, Biome},
    view::View,
    worldgen::World,
};
use std::rc::Rc;

const FRAME: (i32, i32) = (WIDTH as i32, HEIGHT as i32);
const EDGE: (i32, i32) = (
    terrain::WIDTH as i32 * SIZE - FRAME.0,
    terrain::HEIGHT as i32 * SIZE - FRAME.1,
);
/// Пикселей за шаг, пока держат стрелку.
const SPEED: i32 = 8;
/// Сдвиг указателя меньше этого считается касанием, а не перетаскиванием.
const SLOP: i32 = 6;
const BUCKET: i32 = 8;

const GOLD: u32 = 0xffc767;
const MINT: u32 = 0x76f1cf;
const IVORY: u32 = 0xfff4d0;

#[derive(Clone, Copy, PartialEq, Eq)]
enum Tool {
    Pick,
    Bucket,
}

struct Drag {
    finger: i32,
    last: (i32, i32),
    travel: i32,
}

pub(crate) struct Scene {
    atlas: Rc<Atlas>,
    seed: i64,
    biome: Biome,
    surface: [u8; terrain::WIDTH],
    cells: Cells,
    view: View,
    /// Левый верхний угол кадра в пикселях мира.
    camera: (i32, i32),
    tool: Tool,
    drag: Option<Drag>,
}

impl Scene {
    /// Открывает мир так, чтобы клетка оказалась в середине кадра.
    /// Без клетки показывает лагерь, откуда в игре начинает герой.
    pub fn new(atlas: Rc<Atlas>, seed: i64, biome: Biome, cell: Option<(i32, i32)>) -> Self {
        let world = World::generate(seed, biome);
        let (x, y) = cell.unwrap_or((world.camp.x, world.camp.y));
        let cells = Cells::new(&Catalog::new(biome), world.tiles);
        let mut view = View::new(biome, &world.surface, &cells);
        if let Some(city) = &world.city {
            view.pave(city.span);
        }
        let mut scene = Self {
            atlas,
            seed,
            biome,
            view,
            surface: world.surface,
            cells,
            camera: (0, 0),
            tool: Tool::Pick,
            drag: None,
        };
        scene.look(x * SIZE - FRAME.0 / 2, y * SIZE - FRAME.1 / 2);
        scene
    }

    fn look(&mut self, x: i32, y: i32) {
        self.camera = (x.clamp(0, EDGE.0), y.clamp(0, EDGE.1));
    }

    pub fn choose(&mut self, action: Action) {
        match action {
            Action::Dig => self.tool = Tool::Pick,
            Action::Place => self.tool = Tool::Bucket,
            _ => (),
        }
    }

    pub fn step(&mut self, held: impl Fn(Action) -> bool) {
        let dx = i32::from(held(Action::Right)) - i32::from(held(Action::Left));
        // Клавиша S в эпизоде сохраняет, а здесь вместе со стрелкой ведёт вниз.
        let down = held(Action::Down) || held(Action::Save);
        let dy = i32::from(down) - i32::from(held(Action::Up));
        self.look(self.camera.0 + dx * SPEED, self.camera.1 + dy * SPEED);
        self.cells.step();
    }

    /// Уровни воды сложились в гладь. Зовём раз на кадр, сколько бы шагов ни прошло.
    pub fn settle(&mut self) {
        self.view.settle(&mut self.cells);
    }

    /// Первый палец ведёт камеру, остальные ей не мешают.
    pub fn press(&mut self, finger: i32, x: i32, y: i32) {
        let Some(drag) = &mut self.drag else {
            self.drag = Some(Drag {
                finger,
                last: (x, y),
                travel: 0,
            });
            return;
        };
        if drag.finger != finger {
            return;
        }
        let (dx, dy) = (x - drag.last.0, y - drag.last.1);
        drag.travel += dx.abs() + dy.abs();
        // Пока это похоже на касание, камера стоит, чтобы не увести цель из-под пальца.
        if drag.travel > SLOP {
            drag.last = (x, y);
            self.look(self.camera.0 - dx, self.camera.1 - dy);
        }
    }

    pub fn release(&mut self, finger: i32) {
        if let Some(drag) = self.drag.take_if(|drag| drag.finger == finger) {
            if drag.travel <= SLOP {
                self.act(drag.last.0, drag.last.1);
            }
        }
    }

    pub fn cancel(&mut self) {
        self.drag = None;
    }

    fn act(&mut self, x: i32, y: i32) {
        let (x, y) = ((self.camera.0 + x) / SIZE, (self.camera.1 + y) / SIZE);
        if self.tool == Tool::Bucket {
            self.cells.pour(x, y, BUCKET);
            return;
        }
        for y in y - 1..=y + 1 {
            for x in x - 1..=x + 1 {
                let id = self.cells.tile(x, y);
                if id != tile::BEDROCK && self.cells.solid(id) {
                    self.cells.set_tile(x, y, tile::AIR);
                }
            }
        }
    }

    pub fn draw(&self, pixels: &mut [u32], pressed: impl Fn(Action) -> bool) {
        let mut canvas = Canvas(pixels);
        let (high, low) = sky(self.biome);
        for y in 0..FRAME.1 {
            canvas.rect(0, y, FRAME.0, 1, blend(high, low, y * 256 / FRAME.1));
        }
        let (left, top) = self.camera;
        for y in top / SIZE..=(top + FRAME.1 - 1) / SIZE {
            for x in left / SIZE..=(left + FRAME.0 - 1) / SIZE {
                let (column, row) = (x as usize, y as usize);
                let at = (x * SIZE - left, y * SIZE - top);
                if y >= i32::from(self.surface[column]) {
                    // Задняя стена пещер — та же порода в глубокой тени.
                    let ground = self.view.ground_at(column, row);
                    let texture = (column ^ row) & (TEXTURES - 1);
                    let wall = self.atlas.slot(tile::STONE, variant(ground, texture, 0));
                    canvas.tile(&self.atlas, wall, at, 72);
                }
                let slot = self.view.slot(&self.atlas, &self.cells, column, row);
                canvas.tile(&self.atlas, slot, at, 256);
            }
        }
        for (action, x, y) in BUTTONS {
            let color = match action {
                Action::Dig if self.tool == Tool::Pick => GOLD,
                Action::Place if self.tool == Tool::Bucket => MINT,
                Action::Dig | Action::Place | Action::Left | Action::Right => IVORY,
                Action::Atlas => MINT,
                _ => continue,
            };
            canvas.button(x, y, action, pressed(action), color, None);
        }
    }

    pub fn summary(&self) -> String {
        let total = |levels: &[u8]| levels.iter().map(|&n| u32::from(n)).sum::<u32>();
        format!(
            "world={} biome={} x={} y={} water={} lava={}",
            self.seed,
            self.biome as usize,
            self.camera.0,
            self.camera.1,
            total(self.cells.water()),
            total(self.cells.lava())
        )
    }
}

/// Дневное небо края, верх и горизонт, из scripts/ui/sky_backdrop.gd.
fn sky(biome: Biome) -> (u32, u32) {
    match biome {
        Biome::Meadow => (0xd8b6a8, 0xf3e2c8),
        Biome::Snow => (0x9ebedc, 0xe6f0f8),
        Biome::Mushroom => (0xb49ad8, 0xdceae6),
        Biome::City => (0xe0b898, 0xfbead0),
        Biome::Mountains => (0x6e9ed6, 0xd8e8f4),
        Biome::Hell => (0x7a2a22, 0xf09a5a),
        Biome::Forest => (0x86b8a8, 0xdceed4),
        Biome::Bones => (0xd8a868, 0xf6e0b8),
    }
}

impl Canvas<'_> {
    /// Картинка клетки поверх кадра. `light` меньше 256 уводит её в тень.
    fn tile(&mut self, atlas: &Atlas, slot: u16, (x, y): (i32, i32), light: i32) {
        let Some(picture) = atlas.tiles.get(usize::from(slot)) else {
            return; // Воздух.
        };
        for (v, row) in (y..).zip(picture.0.chunks(SIZE as usize)) {
            if !(0..FRAME.1).contains(&v) {
                continue;
            }
            for (u, &[r, g, b, a]) in (x..).zip(row) {
                if a == 0 || !(0..FRAME.0).contains(&u) {
                    continue;
                }
                let color = u32::from_be_bytes([0, r, g, b]);
                let pixel = &mut self.0[v as usize * WIDTH + u as usize];
                let shaded = blend(0x100a18, color, light);
                *pixel = 0xff000000 | blend(*pixel, shaded, (i32::from(a) * 256 + 127) / 255);
            }
        }
    }
}
