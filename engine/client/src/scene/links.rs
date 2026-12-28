//! Связи хозяйства на экране (scripts/ui/farm_links.gd): рамка «рядом» и стрелки к сундукам. Кто с кем связан,
//! знает engine/src/world/work/links.rs.
use super::{crew::Zones, Scene};
use mur_glitch_core::{
    art::SIZE,
    body::center,
    canvas::{Canvas, Rect},
    catalog::{Machine, Place, Rgba, Tile},
    math::Vec2,
    world::{
        work::links::{plans, Flow, Links, Reach},
        STEP,
    },
    worldgen::Cell,
};

/// Пока связи видны, их пересчитывают раз в столько секунд: поставили сундук — появилась стрелка.
const REFRESH: f64 = 0.5;
/// Штрих стрелки, просвет за ним и сколько точек они проходят за секунду туда, куда едут вещи.
const DASH: f64 = 4.;
const GAP: f64 = 3.;
const PACE: f64 = 14.;
/// Встречные стрелки к одному сундуку расходятся. Половинка — чтобы линия легла точно в ряд точек.
const SPLIT: f64 = 2.5;

const CHESTS: Rgba = Rgba::rgb(1., 0.95, 0.8);
const TREES: Rgba = Rgba::rgb(0.55, 1., 0.55);
const TAKES: Rgba = Rgba::rgb(0.5, 0.85, 1.);
const PUTS: Rgba = Rgba::rgb(1., 0.72, 0.35);
pub(super) const SHADE: Rgba = Rgba::rgb(0.08, 0.06, 0.1).alpha(0.6);

/// Чьи связи сейчас видны.
#[derive(Default)]
pub(super) struct Bonds {
    /// Постройка под курсором и сколько секунд он на ней.
    aimed: Option<(Cell, f64)>,
    /// Последняя, чьи связи показали, и сколько секунд им ещё висеть.
    last: Option<(Cell, f64)>,
    /// Клетка и постройка из лапы, если она ещё не стоит.
    shown: Option<(Cell, Option<Machine>)>,
    links: Links,
    rest: f64,
}

impl Bonds {
    /// Чьи связи показать: той, на которой курсор задержался, а ушёл он — ещё немного её же.
    fn look(&mut self, cell: Cell, linger: f64, works: impl Fn(Cell) -> bool) -> Option<Cell> {
        self.aimed = works(cell).then(|| {
            let before = self.aimed.filter(|&(known, _)| known == cell);
            (cell, before.map_or(0., |(_, time)| time) + STEP)
        });
        if self.aimed.is_some_and(|(_, time)| time >= Zones::DWELL) {
            self.last = Some((cell, linger));
            return Some(cell);
        }
        let last = self.last.map(|(cell, left)| (cell, left - STEP));
        self.last = last.filter(|&(cell, left)| left > 0. && works(cell));
        self.last.map(|(cell, _)| cell)
    }
}

impl Scene {
    pub(super) fn watch_links(&mut self) {
        let world = &self.world;
        let mut bonds = std::mem::take(&mut self.bonds);
        let is_off = self.has_window() || world.hero.is_dead() || self.indoors.is_some();
        if !is_off {
            let cell = world.aim_cell(self.aimed());
            let linger = if self.by_touch() {
                Zones::TOUCHED
            } else {
                Zones::LINGER
            };
            let works = |cell| world.building_at(cell).is_some_and(|i| world.has_links(i));
            let plan = self.planned(cell).map(|kind| (cell, Some(kind)));
            let shown = plan.or_else(|| Some((bonds.look(cell, linger, works)?, None)));
            bonds.rest -= STEP;
            if shown != bonds.shown || bonds.rest <= 0. {
                (bonds.shown, bonds.rest) = (shown, REFRESH);
                let links = shown.map(|(cell, kind)| match kind {
                    Some(kind) => world.links_ahead(kind, cell),
                    None => world
                        .building_at(cell)
                        .map_or(Links::default(), |i| world.links(i)),
                });
                bonds.links = links.unwrap_or_default();
            }
            self.bonds = bonds;
        }
    }

    /// Постройка хозяйства из лапы над свободной клеткой. У пальца призрака нет: касание ставит её сразу.
    fn planned(&self, cell: Cell) -> Option<Machine> {
        let world = &self.world;
        let held = world.bag.selected_stack().item;
        let Place::Machine(kind) = world.catalog.item(held).place else {
            return None;
        };
        let is_free = world.building_at(cell).is_none();
        let is_free = is_free && world.cells.tile(cell.x, cell.y) == Tile::AIR.0;
        (is_free && !self.by_touch() && plans(kind)).then_some(kind)
    }

    pub(super) fn draw_links(&self, sketch: &mut Canvas) {
        let Bonds { shown, links, .. } = &self.bonds;
        let Some((own, _)) = *shown else {
            return;
        };
        for &(cell, side, what) in &links.frames {
            let color = match what {
                Reach::Chests => CHESTS,
                Reach::Trees => TREES,
                Reach::Needs => PUTS,
            };
            draw_square(sketch, cell, side, color);
        }
        // «Меньше глитча»: штрихи стоят.
        let run = if self.less_glitch {
            0.
        } else {
            self.world.clock.seconds * PACE % (DASH + GAP)
        };
        for &(from, into, flow) in &links.lines {
            let color = match flow {
                Flow::Takes => TAKES,
                Flow::Puts => PUTS,
            };
            sketch.move_to(Vec2::default());
            draw_arrow(sketch, [from, into], own, color, run);
            let far = if from == own { into } else { from };
            draw_border(sketch, far, 1, color.alpha(0.9));
        }
        sketch.move_to(Vec2::default());
    }
}

/// Рамка в точку вокруг постройки, которая стоит в этой клетке. `tall` — сколько клеток она занимает вверх.
pub(super) fn draw_border(sketch: &mut Canvas, cell: Cell, tall: i32, color: Rgba) {
    sketch.move_to(center((cell.x, cell.y)));
    let half = SIZE as f32 / 2. + 1.;
    let top = -half - ((tall - 1) * SIZE) as f32;
    for edge in [top, half - 1.] {
        sketch.rect(Rect::new(-half, edge, 2. * half, 1.), color);
    }
    for edge in [-half, half - 1.] {
        sketch.rect(Rect::new(edge, top + 1., 1., half - top - 2.), color);
    }
}

/// Квадрат на столько клеток в каждую сторону: штрих на клетку, а под ним тень — видно и на песке, и на тёмной
/// породе.
fn draw_square(sketch: &mut Canvas, cell: Cell, side: i32, color: Rgba) {
    let corner = |at: i32| f64::from((at - side) * SIZE);
    sketch.move_to(Vec2::new(corner(cell.x), corner(cell.y)));
    let (far, long) = (((2 * side + 1) * SIZE - 1) as f32, (SIZE - 6) as f32);
    for k in 0..=2 * side {
        let from = (k * SIZE + 3) as f32;
        for dash in [
            Rect::new(from, 0., long, 1.),
            Rect::new(from, far, long, 1.),
            Rect::new(0., from, 1., long),
            Rect::new(far, from, 1., long),
        ] {
            sketch.rect(dash.moved(Vec2::new(1., 1.)), SHADE);
            sketch.rect(dash, color.alpha(0.85));
        }
    }
}

/// Пунктир от клетки к клетке, со стрелкой на конце. `run` — на сколько точек штрихи уже сдвинулись. Считаем их от
/// клетки `own`: стрелки к двум сундукам на одной прямой ложатся штрих в штрих.
fn draw_arrow(sketch: &mut Canvas, ends: [Cell; 2], own: Cell, color: Rgba, run: f64) {
    let [from, into] = ends.map(|Cell { x, y }| center((x, y)));
    let long = from.distance_to(into);
    if long < 1. {
        return;
    }
    let way = (into - from) / long;
    let aside = Vec2::new(way.y(), -way.x());
    // Начало и конец — у края клеток, а не посередине значков.
    let start = from + way * 6. + aside * SPLIT;
    let span = long - 13.;
    let point = |at: f64| start + way * at;
    let ink = color.alpha(0.95);
    let run = if ends[1] == own { run + span } else { run };
    let first = run % (DASH + GAP) - DASH - GAP;
    let dashes = (0..).map(|k| first + f64::from(k) * (DASH + GAP));
    for dash in dashes.take_while(|&dash| dash < span) {
        let (a, b) = (point(dash.max(0.)), point((dash + DASH).clamp(0., span)));
        if a.distance_to(b) >= 1. {
            let below = Vec2::new(1., 1.);
            sketch.stroke(a + below, b + below, 1., SHADE);
            sketch.stroke(a, b, 1., ink);
        }
    }
    let (tip, wing) = (point(span), aside * 3.);
    let back = point(span - 5.);
    sketch.triangle([tip, back + wing, back - wing], ink);
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{
        scene::{
            crew::tests::{at, look, material_of, yard},
            light::Material,
        },
        screen::Device,
        Action,
    };
    use mur_glitch_core::{catalog::Item, inventory::Stack};

    /// Рисунок связей, какой он сейчас.
    fn drawn(scene: &Scene) -> Canvas {
        let mut sketch = Canvas::default();
        scene.draw_links(&mut sketch);
        sketch
    }

    #[test]
    fn arrows_show_while_the_cursor_stays_and_a_little_longer() {
        let mut scene = yard(&[(Machine::Basket, 2), (Machine::Chest, 1)]);
        look(&mut scene, 2, 0.2, &[]);
        assert!(drawn(&scene).list.is_empty(), "курсор просто проехал мимо");
        look(&mut scene, 2, 0.1, &[]);
        let list = drawn(&scene).list;
        assert_eq!(scene.bonds.links.lines, [(at(2), at(1), Flow::Puts)]);
        // Два квадрата, сундуков и деревьев, стрелка и рамка сундука. Ночь их не гасит.
        assert!(list.len() > 4 * 2 * (13 + 17), "{}", list.len());
        scene.settle();
        assert!(material_of(&scene, &list) == Material::Lit);

        look(&mut scene, 9, 1.4, &[]);
        assert!(!drawn(&scene).list.is_empty());
        look(&mut scene, 9, 0.2, &[]);
        assert!(drawn(&scene).list.is_empty());

        // Окно закрыло мир — связей не видно, пока не покажут снова.
        look(&mut scene, 1, 0.3, &[]);
        assert!(!drawn(&scene).list.is_empty());
        look(&mut scene, 1, 0.05, &[Action::Use]);
        look(&mut scene, 1, 0.05, &[]);
        assert!(scene.has_window() && drawn(&scene).list.is_empty());
    }

    #[test]
    fn a_new_chest_gets_its_arrow_and_a_chest_in_the_paw_shows_it_beforehand() {
        let mut scene = yard(&[(Machine::Oven, 2)]);
        look(&mut scene, 2, 0.3, &[]);
        assert!(scene.bonds.links.lines.is_empty());
        scene.world.build(Machine::Chest, at(4)).unwrap();
        look(&mut scene, 2, REFRESH + 0.05, &[]);
        assert_eq!(scene.bonds.links.lines, [(at(2), at(4), Flow::Puts)]);

        let slot = scene.world.bag.selected;
        scene.world.bag.slots[slot] = Stack::new(Item::CHEST, 1);
        look(&mut scene, 1, 0.02, &[]);
        assert_eq!(scene.bonds.links.lines, [(at(2), at(1), Flow::Puts)]);
        // Палец ставит сундук сразу, и заранее ему ничего не показать.
        scene.fit(scene.shape, Device::Touch);
        assert!(scene.planned(at(1)).is_none());
    }

    /// Штрихи бегут туда, куда едут вещи, а с «Меньше глитча» стоят.
    #[test]
    fn dashes_run_along_the_arrow() {
        let mut scene = yard(&[(Machine::Oven, 2), (Machine::Chest, 6)]);
        look(&mut scene, 2, 0.3, &[]);
        let before = drawn(&scene).list;
        scene.world.clock.seconds += 0.1;
        assert_ne!(drawn(&scene).list, before);
        scene.less_glitch = true;
        let still = drawn(&scene).list;
        scene.world.clock.seconds += 0.1;
        assert_eq!(drawn(&scene).list, still);
    }
}
