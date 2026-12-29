//! Атомный взрыв вокруг гриба: карта, которую фронт волны перекрашивает на бегу
//! (`World.sweep_blast_paint`), и взгляд камеры на воронку (`Player.blast_glance`).
use super::Scene;
use mur_glitch_core::{
    art::{Atlas, NONE},
    body::center,
    canvas::{Canvas, Rect},
    catalog::{balance::BOMB_WIDE_RADIUS, Catalog},
    cells::Cells,
    math::{smoothstep, Vec2},
    mushroom::{Block, Mushroom},
    pixels::Image,
    sound::Cue,
    terrain::{HEIGHT, WIDTH},
    view::View,
    world::{arrival, Scenery, STEP, WAVE},
    worldgen::Cell,
};
use std::rc::Rc;

/// Больше стольких взрывов разом не рисуем: новый вытесняет самый старый.
const MOST: usize = 8;
/// Камера подходит к воронке, смотрит и возвращается, секунды.
const COMES: f64 = 0.3;
const LOOKS: f64 = 2.6;
const LEAVES: f64 = 0.9;
/// Доля пути от котика до взрыва, где камера встаёт. Котик остаётся не дальше такой доли половины кадра, а
/// взрыв дальше стольких половин камера не показывает.
const SHARE: f64 = 0.5;
const EDGE: f64 = 0.7;
const REACH: f64 = 2.2;

/// Столбцы карты вокруг бомбы, какими их видно перед самым взрывом.
pub(super) struct Sweep {
    first: i32,
    wide: usize,
    /// Прежняя картинка клетки и секунда, на которой её сменит новая.
    cells: Vec<(u16, f32)>,
    age: f64,
}

impl Sweep {
    /// Картинка клетки, до которой фронт ещё не дошёл.
    fn slot(&self, x: i32, y: i32) -> Option<u16> {
        let (slot, time) = self.cells[self.place(x, y)?];
        (f64::from(time) > self.age).then_some(slot)
    }

    fn place(&self, x: i32, y: i32) -> Option<usize> {
        let column = usize::try_from(x - self.first).ok();
        let column = column.filter(|&column| column < self.wide)?;
        Some(y as usize * self.wide + column)
    }

    /// Взрыв прошёл: клетки, которые он сменил, ждут фронта, а остальные такие же, как были.
    fn start(&mut self, scenery: &Scenery, now: impl Fn(i32, i32) -> u16) {
        let Cell { x: left, y: top } = scenery.cell;
        for (i, (slot, time)) in self.cells.iter_mut().enumerate() {
            let x = self.first + (i % self.wide) as i32;
            let y = (i / self.wide) as i32;
            if now(x, y) != *slot {
                let way = Vec2::new((x - left).into(), (y - top).into());
                *time = arrival(way, scenery.radius.into(), scenery.aspect()) as f32;
            }
        }
    }
}

struct Glance {
    at: Vec2,
    age: f64,
    /// Воронка шире кадра: камера ещё и отъезжает.
    is_wide: bool,
}

impl Glance {
    /// Насколько камера сейчас занята взрывом, от нуля до единицы.
    fn share(&self) -> f64 {
        let comes = smoothstep(0., COMES, self.age);
        let leaves = smoothstep(COMES + LOOKS, COMES + LOOKS + LEAVES, self.age);
        comes * (1. - leaves)
    }
}

#[derive(Default)]
pub(super) struct Atoms {
    mushrooms: Vec<Mushroom>,
    sweeps: Vec<Sweep>,
    glance: Option<Glance>,
}

impl Atoms {
    /// Какой показать клетку, пока фронт до неё бежит.
    pub fn slot(&self, x: i32, y: i32) -> Option<u16> {
        self.sweeps.iter().rev().find_map(|sweep| sweep.slot(x, y))
    }

    fn look(&self, view: &View, atlas: &Atlas, cells: &Cells, x: i32, y: i32) -> u16 {
        let old = self.slot(x, y);
        old.unwrap_or_else(|| view.slot(atlas, cells, x as usize, y as usize))
    }

    pub fn draw(&self, canvas: &mut Canvas, view: Rect, calm: bool) {
        for mushroom in &self.mushrooms {
            mushroom.draw(canvas, view, calm);
        }
    }

    /// На сколько сдвинут кадр, чтобы были видны и котик, и воронка. `half` — половина кадра.
    pub fn shift(&self, hero: Vec2, half: Vec2) -> Vec2 {
        let Some(glance) = &self.glance else {
            return Vec2::default();
        };
        let way = (glance.at - hero) * SHARE;
        let (wide, tall) = (half.x() * EDGE, half.y() * EDGE);
        let way = Vec2::new(way.x().clamp(-wide, wide), way.y().clamp(-tall, tall));
        way * glance.share()
    }

    /// Насколько камера отъехала, чтобы широкая воронка поместилась в кадр.
    pub fn away(&self) -> f64 {
        let wide = self.glance.as_ref().filter(|glance| glance.is_wide);
        wide.map_or(0., Glance::share)
    }

    fn advance(&mut self, dt: f64) -> Vec<Cue> {
        for sweep in &mut self.sweeps {
            sweep.age += dt;
        }
        self.sweeps.retain(|sweep| sweep.age <= WAVE);
        if let Some(glance) = &mut self.glance {
            glance.age += dt;
        }
        self.glance = self
            .glance
            .take()
            .filter(|glance| glance.age < COMES + LOOKS + LEAVES);
        let cues = self
            .mushrooms
            .iter_mut()
            .flat_map(|mushroom| mushroom.advance(dt));
        let cues = cues.collect();
        self.mushrooms.retain(|mushroom| !mushroom.is_over());
        cues
    }

    fn show(
        &mut self,
        scenery: &Scenery,
        sweep: Sweep,
        catalog: &Catalog,
        ear: Vec2,
        (view, atlas): (&View, &Atlas),
    ) {
        let picture = |slot: u16| {
            let picture = atlas.tiles.get(usize::from(slot));
            picture
                .filter(|_| slot != NONE)
                .map(|picture| Rc::new(Image::from(picture)))
        };
        let look = |block: Block| match block {
            Block::Standing(Cell { x, y }) => picture(sweep.cells[sweep.place(x, y)?].0),
            Block::Flying(rock) => {
                let (x, y) = (rock.from.x as usize, rock.from.y as usize);
                picture(view.block(atlas, rock.tile.0, rock.sides, x, y))
            }
        };
        if self.mushrooms.len() == MOST {
            self.mushrooms.remove(0);
        }
        self.mushrooms
            .push(Mushroom::new(scenery, catalog, ear, look));
        self.sweeps.push(sweep);
    }
}

impl Scene {
    /// Запоминает, как выглядит земля вокруг бомбы, которая вот-вот рванёт. Зовём перед шагом мира.
    pub(super) fn foresee_blast(&self) -> Option<Sweep> {
        let (cell, radius) = self.world.next_bomb()?;
        let first = (cell.x - radius - 1).max(0);
        let last = (cell.x + radius + 1).min(WIDTH as i32 - 1);
        let (atlas, cells) = (&self.gallery.tiles, &self.world.cells);
        let look = |x, y| (self.atoms.look(&self.view, atlas, cells, x, y), 0.);
        let rows = 0..HEIGHT as i32;
        Some(Sweep {
            first,
            wide: (last - first + 1) as usize,
            cells: rows
                .flat_map(|y| (first..=last).map(move |x| (x, y)))
                .map(|(x, y)| look(x, y))
                .collect(),
            age: 0.,
        })
    }

    /// Показывает взрыв прошедшего шага и проживает кадр остальных.
    pub(super) fn step_blasts(&mut self, sweep: Option<Sweep>) {
        let ear = self.middle();
        let mut at = None;
        if let (Some(mut sweep), Some(scenery)) = (sweep, &self.world.scenery) {
            let (atlas, world) = (&self.gallery.tiles, &self.world);
            sweep.start(scenery, |x, y| {
                self.view.slot(atlas, &world.cells, x as usize, y as usize)
            });
            self.atoms
                .show(scenery, sweep, &world.catalog, ear, (&self.view, atlas));
            let is_wide = scenery.radius == BOMB_WIDE_RADIUS;
            at = Some((center((scenery.cell.x, scenery.cell.y)), is_wide));
        }
        if let Some((at, is_wide)) = at.filter(|&(at, _)| self.can_glance(at)) {
            self.atoms.glance = Some(Glance {
                at,
                age: 0.,
                is_wide,
            });
        }
        let cues = self.atoms.advance(STEP);
        self.cues.extend(cues);
        if self.less_glitch || self.world.hero.is_dead() {
            self.atoms.glance = None;
        }
    }

    /// Дотянется ли камера котика до взрыва. В комнате и в обзоре мастерской она стоит на месте.
    fn can_glance(&self, at: Vec2) -> bool {
        let (way, half) = (at - self.world.hero.position, self.half());
        let is_near = way.x().abs() <= half.x() * REACH && way.y().abs() <= half.y() * REACH;
        is_near && self.indoors.is_none() && self.editor.is_none()
    }

    /// Половина кадра.
    pub(super) fn half(&self) -> Vec2 {
        let (wide, tall) = self.field();
        Vec2::new(f64::from(wide) * 0.5, f64::from(tall) * 0.5)
    }
}
