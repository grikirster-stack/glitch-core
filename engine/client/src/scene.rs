//! Край целиком: котик ходит по нему, вода и лава текут.
//! Копка и вёдра пока учебные, мир не сохраняется.
use crate::render::{blend, Canvas};
use crate::{Action, BUTTONS, HEIGHT, WIDTH};
use mur_glitch_core::{
    art::{variant, Atlas, SIZE, TEXTURES},
    body::Space,
    canvas::{self, Draw},
    cat::{self, Gait, Look, Outfit},
    catalog::{Catalog, Rgba},
    cells::Cells,
    hero::{self, Hero, Keys, Traits},
    math::Vec2,
    shadow,
    terrain::{self, tile, Biome},
    view::View,
    worldgen::{Cell, World},
};
use std::rc::Rc;

const FRAME: (i32, i32) = (WIDTH as i32, HEIGHT as i32);
const EDGE: (i32, i32) = (
    terrain::WIDTH as i32 * SIZE - FRAME.0,
    terrain::HEIGHT as i32 * SIZE - FRAME.1,
);
const STEP: f64 = 1. / 60.;
/// Скорость, с которой камера догоняет героя (`position_smoothing_speed`).
const FOLLOW: f64 = 9.;
const BUCKET: i32 = 8;
/// Котик по умолчанию (`Profile.DEFAULT_LOOK`).
const CAT: Look = Look(0x0240);

const GOLD: u32 = 0xffc767;
const MINT: u32 = 0x76f1cf;
const IVORY: u32 = 0xfff4d0;

#[derive(Clone, Copy, PartialEq, Eq)]
enum Tool {
    Pick,
    Bucket,
}

pub(crate) struct Scene {
    atlas: Rc<Atlas>,
    seed: i64,
    catalog: Catalog,
    surface: [u8; terrain::WIDTH],
    /// Клетки построек: котик может в них стоять, но не появиться.
    machines: Vec<Cell>,
    cells: Cells,
    view: View,
    spawn: Vec2,
    hero: Hero,
    gait: Gait,
    traits: Traits,
    /// Левый верхний угол кадра в пикселях мира.
    camera: (f64, f64),
    tool: Tool,
    sketch: canvas::Canvas,
}

impl Scene {
    /// Открывает край и ставит котика у клетки. Без клетки — в лагере, как новую игру.
    pub fn new(atlas: Rc<Atlas>, seed: i64, biome: Biome, cell: Option<(i32, i32)>) -> Self {
        let world = World::generate(seed, biome);
        let catalog = Catalog::new(biome);
        let cells = Cells::new(&catalog, world.tiles);
        let mut view = View::new(biome, &world.surface, &cells);
        if let Some(city) = &world.city {
            view.pave(city.span);
        }
        let middle = |cell: i32| f64::from(cell * SIZE + SIZE / 2);
        let floor = i32::from(world.surface[world.camp.x as usize]) * SIZE;
        let spawn = Vec2::new(middle(world.camp.x - 4), f64::from(floor - 12));
        let mut scene = Self {
            atlas,
            seed,
            catalog,
            surface: world.surface,
            machines: world.machines.iter().map(|&(cell, _)| cell).collect(),
            cells,
            view,
            spawn,
            hero: Hero::new(spawn),
            gait: Gait::default(),
            traits: Traits {
                auto_step: cfg!(target_os = "android"),
                ..Traits::default()
            },
            camera: (0., 0.),
            tool: Tool::Pick,
            sketch: canvas::Canvas::default(),
        };
        if let Some((x, y)) = cell {
            let near = Vec2::new(middle(x), middle(y));
            let radius = terrain::HEIGHT as i32;
            let free = scene.space().free_spot(near, hero::SIZE, radius, |x, y| {
                scene.machines.contains(&Cell { x, y })
            });
            scene.hero = Hero::new(free.unwrap_or(spawn));
        }
        scene.camera = scene.aim();
        scene
    }

    fn space(&self) -> Space<'_> {
        Space {
            catalog: &self.catalog,
            tiles: self.cells.tiles(),
        }
    }

    /// Куда смотрит камера, когда догонит героя. За край мира она не выходит.
    fn aim(&self) -> (f64, f64) {
        let axis = |middle: f64, frame: i32, edge: i32| {
            (middle - f64::from(frame / 2)).clamp(0., f64::from(edge))
        };
        let at = self.hero.position;
        (axis(at.x(), FRAME.0, EDGE.0), axis(at.y(), FRAME.1, EDGE.1))
    }

    pub fn choose(&mut self, action: Action) {
        match action {
            Action::Dig => self.tool = Tool::Pick,
            Action::Place => self.tool = Tool::Bucket,
            _ => (),
        }
    }

    pub fn step(&mut self, held: impl Fn(Action) -> bool) {
        let keys = Keys {
            left: held(Action::Left),
            right: held(Action::Right),
            up: held(Action::Up),
            // Клавиша S в эпизоде сохраняет, а здесь это «вниз».
            down: held(Action::Down) || held(Action::Save),
            jump: held(Action::Jump),
            sprint: held(Action::Sprint),
        };
        let space = Space {
            catalog: &self.catalog,
            tiles: self.cells.tiles(),
        };
        let taken = |x, y| self.machines.contains(&Cell { x, y });
        self.hero.step(&space, taken, &self.traits, keys, STEP);
        if self.hero.is_dead() {
            self.hero = Hero::new(self.spawn);
        }
        self.gait.step(&self.hero, STEP);
        self.cells.step();
        let goal = self.aim();
        self.camera.0 += (goal.0 - self.camera.0) * FOLLOW * STEP;
        self.camera.1 += (goal.1 - self.camera.1) * FOLLOW * STEP;
    }

    /// Готовит кадр: уровни воды складываются в гладь, котик и тень — в список команд.
    /// Зовём раз на кадр, сколько бы шагов ни прошло.
    pub fn settle(&mut self) {
        self.view.settle(&mut self.cells);
        let hero = &self.hero;
        let feet = hero.position.offset(0., hero::SIZE.y() * 0.5);
        let space = Space {
            catalog: &self.catalog,
            tiles: self.cells.tiles(),
        };
        self.sketch.clear();
        shadow::draw(&mut self.sketch, &space, feet, hero.on_ground, shadow::CAT);
        self.sketch.move_to(hero.position);
        cat::draw(
            &mut self.sketch,
            CAT,
            &self.gait.pose(hero),
            &self.gait.mood(),
            &Outfit::of(self.catalog.biome),
        );
    }

    fn corner(&self) -> (i32, i32) {
        (self.camera.0.round() as i32, self.camera.1.round() as i32)
    }

    /// Касание мира: инструмент действует там, куда показали.
    pub fn tap(&mut self, x: i32, y: i32) {
        let (left, top) = self.corner();
        let (x, y) = ((left + x) / SIZE, (top + y) / SIZE);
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
        let (high, low) = sky(self.catalog.biome);
        for y in 0..FRAME.1 {
            canvas.rect(0, y, FRAME.0, 1, blend(high, low, y * 256 / FRAME.1));
        }
        let (left, top) = self.corner();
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
        canvas.play(&self.sketch.list, (left, top));
        for (action, x, y) in BUTTONS {
            let color = match action {
                Action::Dig if self.tool == Tool::Pick => GOLD,
                Action::Place if self.tool == Tool::Bucket => MINT,
                Action::Dig | Action::Place | Action::Left | Action::Right | Action::Jump => IVORY,
                Action::Atlas => MINT,
                _ => continue,
            };
            canvas.button(x, y, action, pressed(action), color, None);
        }
    }

    pub fn summary(&self) -> String {
        let total = |levels: &[u8]| levels.iter().map(|&n| u32::from(n)).sum::<u32>();
        format!(
            "world={} biome={} x={} y={} hp={} water={} lava={}",
            self.seed,
            self.catalog.biome as usize,
            self.hero.position.x as i32,
            self.hero.position.y as i32,
            self.hero.hp as i32,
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
                *pixel = 0xff000000 | blend(*pixel, shaded, share(a));
            }
        }
    }

    /// Команды холста в точках мира. `corner` — левый верхний угол кадра.
    fn play(&mut self, list: &[Draw], (left, top): (i32, i32)) {
        for &Draw::Rect(rect, color) in list {
            // Видеокарта красит точку, если её середина внутри прямоугольника.
            let edge = |v: f32, corner: i32| (v - 0.5).ceil() as i32 - corner;
            let (x, y) = (edge(rect.x, left), edge(rect.y, top));
            let (w, h) = (edge(rect.right(), left) - x, edge(rect.bottom(), top) - y);
            let [r, g, b, a] = bytes(color);
            let ink = u32::from_be_bytes([0, r, g, b]);
            if a == 255 {
                self.rect(x, y, w, h, ink);
                continue;
            }
            for v in y.max(0)..(y + h).min(FRAME.1) {
                for u in x.max(0)..(x + w).min(FRAME.0) {
                    let pixel = &mut self.0[v as usize * WIDTH + u as usize];
                    *pixel = 0xff000000 | blend(*pixel, ink, share(a));
                }
            }
        }
    }
}

/// Непрозрачность 0..=255 в долях `blend`.
fn share(alpha: u8) -> i32 {
    (i32::from(alpha) * 256 + 127) / 255
}

fn bytes(color: Rgba) -> [u8; 4] {
    [color.r, color.g, color.b, color.a].map(|part| (part * 255.).round() as u8)
}
