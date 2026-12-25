//! Мир на экране: котик ходит по нему, вода и лава текут, постройки света работают.
//! Копка и вёдра пока учебные, мир не сохраняется. Как всё выглядит — в `paint.rs`.
mod paint;

use crate::{Action, HEIGHT, WIDTH};
use mur_glitch_core::{
    art::SIZE,
    body::Space,
    canvas::Canvas,
    cat::Gait,
    hero::{self, Hero, Keys, Traits},
    math::Vec2,
    terrain::{self, tile},
    view::View,
    world::{GameWorld, STEP},
    worldgen::Cell,
};
use std::rc::Rc;

pub(crate) use paint::Gallery;

const FRAME: (i32, i32) = (WIDTH as i32, HEIGHT as i32);
const EDGE: (i32, i32) = (
    terrain::WIDTH as i32 * SIZE - FRAME.0,
    terrain::HEIGHT as i32 * SIZE - FRAME.1,
);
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
    world: GameWorld,
    view: View,
    gait: Gait,
    traits: Traits,
    /// Левый верхний угол кадра в пикселях мира.
    camera: (f64, f64),
    tool: Tool,
    sketch: Canvas,
}

impl Scene {
    /// Показывает мир. С клеткой котик переходит к ней, без неё стоит, где стоял.
    pub fn new(gallery: Rc<Gallery>, world: GameWorld, cell: Option<(i32, i32)>) -> Self {
        let land = &world.land;
        let mut view = View::new(land.biome, &land.surface, &world.cells);
        if let Some(city) = &land.city {
            view.pave(city.span);
        }
        let mut scene = Self {
            gallery,
            world,
            view,
            gait: Gait::default(),
            traits: Traits {
                auto_step: cfg!(target_os = "android"),
                ..Traits::default()
            },
            camera: (0., 0.),
            tool: Tool::Pick,
            sketch: Canvas::default(),
        };
        if let Some((x, y)) = cell {
            let middle = |cell: i32| f64::from(cell * SIZE + SIZE / 2);
            let near = Vec2::new(middle(x), middle(y));
            let radius = terrain::HEIGHT as i32;
            let built = |x, y| is_built(&scene.world, x, y);
            let free = scene.space().free_spot(near, hero::SIZE, radius, built);
            scene.world.hero = Hero::new(free.unwrap_or(scene.world.spawn));
        }
        scene.camera = scene.aim();
        scene
    }

    fn space(&self) -> Space<'_> {
        Space {
            catalog: &self.world.catalog,
            tiles: self.world.cells.tiles(),
        }
    }

    /// Куда смотрит камера, когда догонит героя. За край мира она не выходит.
    fn aim(&self) -> (f64, f64) {
        let axis = |middle: f64, frame: i32, edge: i32| {
            (middle - f64::from(frame / 2)).clamp(0., f64::from(edge))
        };
        let at = self.world.hero.position;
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
        let mut hero = self.world.hero;
        let built = |x, y| is_built(&self.world, x, y);
        hero.step(&self.space(), built, &self.traits, keys, STEP);
        if hero.is_dead() {
            hero = Hero::new(self.world.spawn);
        }
        self.world.hero = hero;
        self.gait.step(&hero, STEP);
        self.world.step();
        let goal = self.aim();
        self.camera.0 += (goal.0 - self.camera.0) * FOLLOW * STEP;
        self.camera.1 += (goal.1 - self.camera.1) * FOLLOW * STEP;
    }

    /// Касание мира: инструмент действует там, куда показали.
    pub fn tap(&mut self, x: i32, y: i32) {
        let (left, top) = self.corner();
        let (x, y) = ((left + x) / SIZE, (top + y) / SIZE);
        if self.tool == Tool::Bucket {
            self.world.pour(x, y, BUCKET);
            return;
        }
        for y in y - 1..=y + 1 {
            for x in x - 1..=x + 1 {
                let id = self.world.cells.tile(x, y);
                if id != tile::BEDROCK && self.world.cells.solid(id) {
                    self.world.set_tile(x, y, tile::AIR);
                }
            }
        }
    }

    pub fn summary(&self) -> String {
        let total = |levels: &[u8]| levels.iter().map(|&n| u32::from(n)).sum::<u32>();
        let GameWorld {
            land, hero, cells, ..
        } = &self.world;
        format!(
            "world={} biome={} x={} y={} hp={} water={} lava={}",
            land.seed,
            land.biome as usize,
            hero.position.x as i32,
            hero.position.y as i32,
            hero.hp as i32,
            total(cells.water()),
            total(cells.lava())
        )
    }
}

/// Стоит ли в клетке постройка: котик может в ней стоять, но не появиться.
fn is_built(world: &GameWorld, x: i32, y: i32) -> bool {
    let cell = Cell { x, y };
    world.buildings.iter().any(|building| building.cell == cell)
}
