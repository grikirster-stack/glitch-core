//! Край целиком: котик ходит по нему, вода и лава текут.
//! Копка и вёдра пока учебные, мир не сохраняется. Как всё выглядит — в `paint.rs`.
mod paint;

use crate::{Action, HEIGHT, WIDTH};
use mur_glitch_core::{
    art::SIZE,
    body::Space,
    canvas::Canvas,
    cat::Gait,
    catalog::Catalog,
    cells::Cells,
    hero::{self, Hero, Keys, Traits},
    math::Vec2,
    terrain::{self, tile, Biome},
    view::View,
    worldgen::{Cell, Liana, Plant, World},
};
use std::rc::Rc;

pub(crate) use paint::Gallery;

const FRAME: (i32, i32) = (WIDTH as i32, HEIGHT as i32);
const EDGE: (i32, i32) = (
    terrain::WIDTH as i32 * SIZE - FRAME.0,
    terrain::HEIGHT as i32 * SIZE - FRAME.1,
);
const STEP: f64 = 1. / 60.;
/// Скорость, с которой камера догоняет героя (`position_smoothing_speed`).
const FOLLOW: f64 = 9.;
const BUCKET: i32 = 8;

#[derive(Clone, Copy, PartialEq, Eq)]
enum Tool {
    Pick,
    Bucket,
}

pub(crate) struct Scene {
    gallery: Rc<Gallery>,
    seed: i64,
    catalog: Catalog,
    surface: [u8; terrain::WIDTH],
    /// Клетки построек: котик может в них стоять, но не появиться.
    machines: Vec<Cell>,
    plants: Vec<Plant>,
    lianas: Vec<Liana>,
    cells: Cells,
    view: View,
    spawn: Vec2,
    hero: Hero,
    gait: Gait,
    traits: Traits,
    /// Секунд с открытия края.
    time: f64,
    /// Левый верхний угол кадра в пикселях мира.
    camera: (f64, f64),
    tool: Tool,
    sketch: Canvas,
}

impl Scene {
    /// Открывает край и ставит котика у клетки. Без клетки — в лагере, как новую игру.
    pub fn new(gallery: Rc<Gallery>, seed: i64, biome: Biome, cell: Option<(i32, i32)>) -> Self {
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
            gallery,
            seed,
            catalog,
            surface: world.surface,
            machines: world.machines.iter().map(|&(cell, _)| cell).collect(),
            plants: world.plants,
            lianas: world.lianas,
            cells,
            view,
            spawn,
            hero: Hero::new(spawn),
            gait: Gait::default(),
            traits: Traits {
                auto_step: cfg!(target_os = "android"),
                ..Traits::default()
            },
            time: 0.,
            camera: (0., 0.),
            tool: Tool::Pick,
            sketch: Canvas::default(),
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

    /// Угол кадра целыми точками.
    fn corner(&self) -> (i32, i32) {
        (self.camera.0.round() as i32, self.camera.1.round() as i32)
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
        self.time += STEP;
        let goal = self.aim();
        self.camera.0 += (goal.0 - self.camera.0) * FOLLOW * STEP;
        self.camera.1 += (goal.1 - self.camera.1) * FOLLOW * STEP;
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
