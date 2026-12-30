//! Растения и лианы на экране: деревья, пальма, куст и мелочь на земле
//! (scripts/entities/plant.gd, scripts/entities/liana_layer.gd).
//!
//! Рисунок и цвет опадающих лепестков зависят от ДНК посадившего.

mod fir;
mod hold;
mod palm;
mod petals;
mod squirrel;
mod tree;

use crate::{
    art::Atlas,
    canvas::{Canvas, Rect},
    catalog::Rgba,
    cells::Cells,
    dna,
    math::{round, sin, Vec2},
    pixels::{edge, Grid, Image},
    terrain::{
        tile::{FOLIAGE, LEAVES},
        Biome,
    },
    world::Stage,
    worldgen::{Liana, PlantKind},
};
use alloc::{collections::VecDeque, rc::Rc, vec::Vec};
use core::cell::RefCell;

pub use fir::Fir;
pub use petals::Petals;
pub use squirrel::Squirrel;
pub use tree::Tree;

const OUTLINE: Rgba = Rgba::opaque(0x2A1E24);
const SHADOW: Rgba = Rgba::rgb(0., 0., 0.).alpha(0.22);
/// Рядов в картинке дерева до ковра лепестков.
const BARE: i32 = tree::ROOT.1 - tree::CARPET + 1;

/// Дерево картинками: ствол стоит, крона качается отдельно. Корень — в (52, 112).
#[derive(Clone)]
struct Wood {
    trunk: Rc<Image>,
    crown: Rc<Image>,
    /// Отсюда летят лепестки. Плоды часто висят ниже.
    middle: Vec2,
    /// Середина плодов от корня.
    fruit: Vec2,
}

/// У каждого вида есть обычные картинки. Деревья с ДНК рисуем при первом
/// появлении и храним последние 48 пар картинок, как в PixelFlora.
pub struct Flora {
    trees: [Wood; Tree::ALL.len()],
    planted: RefCell<VecDeque<(Tree, i64, Wood)>>,
    bush: Rc<Image>,
    palm: palm::Palm,
    vines: [Rc<Image>; 3],
    /// Лапы елей до лиан, со сдвигом лианы от ствола. Рисуем, когда такую ель увидели.
    paws: RefCell<Vec<(Tree, i32, Rc<Image>)>>,
}

/// Растение, которое рисуем. Корень — в начале координат холста.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Plant {
    pub kind: PlantKind,
    /// Нити нашивки и окрас посадившего. Ноль у обычного растения.
    pub dna: i64,
    /// Номер в мире. От него зависит вид: пышная сакура или на ветру, какая ель, какой гриб.
    pub number: usize,
    pub biome: Biome,
    pub stage: Stage,
    /// Сколько плодов висит.
    pub fruit: usize,
    /// Земля без обрыва слева и справа от корня. Дальше тень и опавшие лепестки не ложатся.
    pub ground: (f64, f64),
    /// Сдвиг кроны, когда дерево трясут, целыми точками.
    pub sway: f64,
    /// Коровка плавает.
    pub floats: bool,
    pub time: f64,
}

/// Сколько плодов на растении, пока их не трогали.
pub fn full(kind: PlantKind) -> usize {
    use PlantKind::*;
    match kind {
        Sakura => 5,
        Apple => 4,
        Bush | Palm | Spruce | Mushroom | Rubber | Wheat => 3,
        Nest | Boletus => 2,
        Cow => 1,
    }
}

/// Видимые куски лианы: сдвиг от верха и длина в клетках (`World.liana_runs`).
///
/// Дикая держится за потолок или листву и кончается на первой твёрдой клетке. Лиана-дорога
/// висит с дерева на всю длину, в занятых клетках её просто нет. Живо ли дерево, проверяет
/// вызывающий.
pub fn runs(cells: &Cells, liana: &Liana) -> Vec<(i32, i32)> {
    let (x, top) = (liana.top.x, liana.top.y);
    let open = |k: i32| k < liana.len && !cells.solid(cells.tile(x, top + k));
    let from = |start: i32| (start..).take_while(|&k| open(k)).count() as i32;
    if liana.anchor.is_none() {
        let above = cells.tile(x, top - 1);
        let held = matches!(above, LEAVES | FOLIAGE) || cells.solid(above);
        let length = if held { from(0) } else { 0 };
        return (length > 0).then_some((0, length)).into_iter().collect();
    }
    let starts = (0..liana.len).filter(|&k| open(k) && (k == 0 || !open(k - 1)));
    starts.map(|k| (k, from(k))).collect()
}

impl Flora {
    pub fn new(atlas: &Atlas) -> Self {
        Self {
            trees: Tree::ALL.map(|tree| tree.paint(0)),
            planted: RefCell::default(),
            bush: Rc::new(tree::bush()),
            palm: palm::Palm::new(atlas),
            vines: [tree::Vine::Flower, tree::Vine::Orange, tree::Vine::Leaf]
                .map(|kind| Rc::new(tree::vine(kind))),
            paws: RefCell::default(),
        }
    }

    fn wood(&self, tree: Tree, dna: i64) -> Wood {
        const DNA_CACHE: usize = 48;
        if dna == 0 {
            return self.trees[tree as usize].clone();
        }
        let mut cache = self.planted.borrow_mut();
        if let Some((_, _, wood)) = cache.iter().find(|(t, d, _)| *t == tree && *d == dna) {
            return wood.clone();
        }
        let wood = tree.paint(dna);
        if cache.len() == DNA_CACHE {
            cache.pop_front();
        }
        cache.push_back((tree, dna, wood.clone()));
        wood
    }

    pub fn draw(&self, canvas: &mut Canvas, plant: &Plant) {
        use PlantKind::*;
        let plain;
        let plant = if plant.dna != 0 && dna::clean(plant.dna) == 0 {
            plain = Plant { dna: 0, ..*plant };
            &plain
        } else {
            plant
        };
        match plant.stage {
            Stage::Sprout(growth) if plant.kind == Wheat => {
                return young_wheat(canvas, plant, growth);
            }
            Stage::Sprout(growth) => return sprout(canvas, plant, growth),
            Stage::Young(size) => return self.draw_young(canvas, plant, size),
            Stage::Grown => (),
        }
        match plant.kind {
            Palm => self.palm.draw(canvas, plant, false),
            Bush => self.draw_bush(canvas, plant),
            Wheat => wheat(canvas, plant),
            Nest => nest(canvas, plant),
            Cow if plant.floats => floating_cow(canvas, plant),
            Cow => {
                shadow(canvas, plant, 34.);
                cow(canvas, plant, 0.);
            }
            Boletus => boletus(canvas, plant.fruit),
            Sakura | Apple | Spruce | Mushroom | Rubber => self.draw_tree(canvas, plant),
        }
    }

    /// Картинки взрослого дерева, уменьшенные в `size` раз. Плодов и опавших лепестков ещё нет.
    fn draw_young(&self, canvas: &mut Canvas, plant: &Plant, size: f64) {
        shadow(canvas, plant, width(plant.kind) * 14. * size);
        let wood;
        let (corner, trunk, crown, bare) = if plant.kind == PlantKind::Palm {
            let (corner, trunk, crown) = self.palm.parts(plant.dna, false);
            (corner, trunk, crown, trunk.height)
        } else {
            wood = self.wood(Tree::of(plant), plant.dna);
            let corner = Vec2::new((-tree::ROOT.0).into(), (-tree::ROOT.1).into());
            (corner, &wood.trunk, &wood.crown, BARE)
        };
        let corner = corner * size;
        for (image, height) in [(trunk, bare), (crown, crown.height)] {
            let from = Rect::new(0., 0., image.width as f32, height as f32);
            let by = size as f32;
            let to = Rect::new(corner.x, corner.y, from.w * by, from.h * by);
            canvas.region(image, to, from, Rgba::WHITE);
        }
    }

    fn draw_tree(&self, canvas: &mut Canvas, plant: &Plant) {
        let tree = Tree::of(plant);
        let wood = self.wood(tree, plant.dna);
        shadow(canvas, plant, width(plant.kind) * 14.);
        // Ковёр лепестков у корней виден только над землёй, ствол — всегда.
        let corner = Vec2::new((-tree::ROOT.0).into(), (-tree::ROOT.1).into());
        let (w, h) = (wood.trunk.width as f32, wood.trunk.height as f32);
        let band = BARE as f32;
        let part = |x: f32, y: f32, w: f32, h: f32| {
            (
                Rect::new(corner.x + x, corner.y + y, w, h),
                Rect::new(x, y, w, h),
            )
        };
        let (to, from) = part(0., 0., w, band);
        canvas.region(&wood.trunk, to, from, Rgba::WHITE);
        let side = |edge: f64| (edge - corner.x()).clamp(0., w.into());
        let (left, right) = (side(plant.ground.0), side(plant.ground.1));
        if right - left >= 1. {
            let (to, from) = part(left as f32, band, (right - left) as f32, h - band);
            canvas.region(&wood.trunk, to, from, Rgba::WHITE);
        }
        let crown = corner.offset(plant.sway, 0.);
        canvas.picture(&wood.crown, crown, Rgba::WHITE);

        let middle = wood.fruit.offset(plant.sway, 0.);
        let spot = |k: usize, start: f64, step: f64, drop: f64| {
            let at = middle.offset(start + k as f64 * step, drop);
            Vec2::new(round(at.x()).into(), round(at.y()).into())
        };
        for k in 0..plant.fruit {
            match plant.kind {
                PlantKind::Sakura => {
                    cherries(
                        canvas,
                        spot(k, -22., 11., [0., 5., 2., 6., 1.][k % 5]),
                        plant.dna != 0,
                    );
                }
                PlantKind::Spruce => cone(canvas, spot(k, -14., 14., [0., 4., 1.][k % 3])),
                PlantKind::Apple => {
                    let drop = ((k * 7) % 3) as f64 * 4.;
                    apple(
                        canvas,
                        spot(k, -16., 11., drop),
                        tree == Tree::AppleAutumn,
                        plant.dna != 0,
                    );
                }
                PlantKind::Mushroom => mushroom(canvas, k, plant.ground),
                _ => (),
            }
        }
        if plant.kind == PlantKind::Rubber {
            latex(canvas, plant);
        }
    }

    fn draw_bush(&self, canvas: &mut Canvas, plant: &Plant) {
        shadow(canvas, plant, 30.);
        let sway = f64::from(round(plant.sway * 0.5));
        let mut look = BushLook::of(plant.biome);
        if plant.dna != 0 {
            look.petal = dna::color(plant.dna, 0);
            look.heart = dna::color(plant.dna, 1);
        }
        canvas.picture(
            &self.bush,
            Vec2::new(-20., -25.).offset(sway, 0.),
            look.tint,
        );
        let mut brush = Brush(canvas, Vec2::new(sway, 0.));
        if plant.biome == Biome::Mountains {
            let caps = [
                (-9., -22., 8.),
                (2., -24., 9.),
                (-15., -17., 6.),
                (10., -18., 6.),
            ];
            for (x, y, w) in caps {
                brush.rect(x, y, w, 2., Rgba::opaque(0xF6FAFF));
                brush.rect(x + 1., y + 2., w - 2., 1., Rgba::opaque(0xC4D8EC));
            }
        }
        for &(x, y) in tree::BUSH_FLOWERS.iter().take(plant.fruit * 2) {
            brush.flower(x, y, look.petal, look.heart);
        }
        // Угольки тлеют и без цветов, черника с бликом, клумба — кирпичный ящик.
        match plant.biome {
            Biome::Hell => {
                for (x, y) in [(-12., -10.), (7., -14.), (-3., -20.), (13., -6.)] {
                    brush.rect(x, y, 2., 2., Rgba::opaque(0xFF7A2A));
                    brush.rect(x, y, 1., 1., Rgba::opaque(0xFFE27A));
                }
            }
            Biome::Forest => {
                let berries = [
                    (-11., -9.),
                    (-4., -15.),
                    (5., -11.),
                    (11., -7.),
                    (0., -6.),
                    (-8., -19.),
                ];
                for (x, y) in berries {
                    brush.rect(x, y, 2., 2., Rgba::opaque(0x3A3E8C));
                    brush.rect(x, y, 1., 1., Rgba::opaque(0x8A92E0));
                }
            }
            Biome::City => {
                brush.1 = Vec2::default();
                brush.rect(-14., -6., 28., 6., Rgba::opaque(0x5A3428));
                brush.rect(-13., -5., 26., 4., Rgba::opaque(0xB5654A));
                brush.rect(-13., -5., 26., 1., Rgba::opaque(0xD08A6A));
                for x in [-5., 4.] {
                    brush.rect(x, -4., 1., 3., Rgba::opaque(0x8E4A36));
                }
            }
            _ => (),
        }
    }

    /// Лиана от верхней точки вниз на `cells` клеток. С дерева она начинается на `rise` точек выше, у самой
    /// [кроны](Self::hold). Низ чуть качается.
    pub fn vine(
        &self,
        canvas: &mut Canvas,
        top: Vec2,
        (rise, cells): (f64, i32),
        number: usize,
        time: f64,
    ) {
        let image = &self.vines[number % self.vines.len()];
        let top = top.offset(0., -rise);
        let length = rise + f64::from(cells) * 16. - 2.;
        let swing = sin(time * 1.6 + number as f64);
        let mut y = 0.;
        while y < length {
            let part = f64::min(32., length - y);
            let sway = f64::from(round(swing * ((y + 16.) / length.max(1.)) * 2.));
            let to = Rect::new(
                (top.x() - 6. + sway) as f32,
                (top.y() + y) as f32,
                12.,
                part as f32,
            );
            let from = Rect::new(0., 0., 12., part as f32);
            canvas.region(image, to, from, Rgba::WHITE);
            y += 32.;
        }
    }
}

/// Куст края: оттенок листвы, лепестки и серединка (`BiomeStyle.BUSHES`).
struct BushLook {
    tint: Rgba,
    petal: Rgba,
    heart: Rgba,
}

impl BushLook {
    fn of(biome: Biome) -> Self {
        let (tint, petal, heart) = match biome {
            Biome::City => (0xE6F2D0, 0xFFD84A, 0xFF8A5C),
            Biome::Mountains => (0x8FB8A8, 0x8FB0FF, 0xFFFFFF),
            Biome::Hell => (0x6E4A44, 0xFF8A2A, 0xFFE27A),
            Biome::Forest => (0x7FA488, 0xF4F2FF, 0xFFE27A),
            Biome::Bones => (0xE0B858, 0xFFD84A, 0xE87A3A),
            Biome::Meadow | Biome::Snow | Biome::Mushroom => (0xFFFFFF, 0xF7B6CF, 0xFFD39A),
        };
        Self {
            tint: Rgba::opaque(tint),
            petal: Rgba::opaque(petal),
            heart: Rgba::opaque(heart),
        }
    }
}

/// Прямоугольники от точки на холсте.
struct Brush<'a>(&'a mut Canvas, Vec2);

impl Brush<'_> {
    fn rect(&mut self, x: f64, y: f64, w: f64, h: f64, color: Rgba) {
        // Сложение векторов в игре идёт в f32.
        let at = self.1.offset(x, y);
        let rect = Rect::new(at.x, at.y, w as f32, h as f32);
        self.0.rect(rect, color);
    }

    fn rects(&mut self, color: Rgba, rects: &[(f64, f64, f64, f64)]) {
        for &(x, y, w, h) in rects {
            self.rect(x, y, w, h, color);
        }
    }

    /// Цветочек с рисунка детей: плюсик с серединкой.
    fn flower(&mut self, x: f64, y: f64, petal: Rgba, heart: Rgba) {
        self.rect(x - 1., y - 2., 1., 1., petal);
        self.rect(x - 2., y - 1., 3., 1., petal);
        self.rect(x - 1., y, 1., 1., petal);
        self.rect(x - 1., y - 1., 1., 1., heart);
    }
}

/// Ширина кроны в клетках, от неё — тень.
fn width(kind: PlantKind) -> f64 {
    match kind {
        PlantKind::Sakura | PlantKind::Palm => 5.,
        PlantKind::Mushroom => 6.,
        _ => 4.,
    }
}

/// Две полоски под растением.
fn shadow(canvas: &mut Canvas, plant: &Plant, width: f64) {
    strip(canvas, plant, -width * 0.5, width, (-1., 2.));
    strip(canvas, plant, -width * 0.35, width * 0.7, (1., 1.));
}

/// Полоска тени, обрезанная по земле. `rows` — верх и высота.
fn strip(canvas: &mut Canvas, plant: &Plant, from: f64, width: f64, rows: (f32, f32)) {
    let (from, width) = (
        f64::from(round(from)) as f32,
        f64::from(round(width)) as f32,
    );
    let left = f64::from(from).max(plant.ground.0);
    let right = f64::from(from + width).min(plant.ground.1);
    if right - left >= 1. {
        let rect = Rect::new(left as f32, rows.0, (right - left) as f32, rows.1);
        canvas.rect(rect, SHADOW);
    }
}

/// Росток: стебель, пары листиков и макушка.
fn sprout(canvas: &mut Canvas, plant: &Plant, growth: f64) {
    use PlantKind::*;
    let leaf = match plant.kind {
        Sakura => 0xFFAACC,
        Apple => 0x8CC86A,
        Palm => 0x7CC08A,
        Spruce => 0x2F8058,
        Mushroom => 0xC6A8F0,
        Rubber => 0x45A87A,
        Bush | Wheat | Nest | Cow | Boletus => 0xA8D86A,
    };
    let leaf = if plant.dna == 0 {
        Rgba::opaque(leaf)
    } else {
        dna::color(plant.dna, 0)
    };
    let stem = Rgba::opaque(if plant.kind == Palm {
        0xC8A06A
    } else {
        0x7B4D33
    });
    strip(canvas, plant, -6., 12., (-1., 2.));
    let mut rect = |x: f64, y: f64, w: f32, h: f64, color| {
        Grid::rect(canvas, Rect::new(x as f32, y as f32, w, h as f32), color);
    };
    let tall = f64::from(round(6. + 22. * growth));
    rect(-1., -tall, 3., tall, edge(stem));
    rect(0., -tall, 1., tall, stem);
    for pair in 0..=(growth * 3.) as i32 {
        let y = -tall + 2. + f64::from(pair) * 6.;
        rect(-5., y, 4., 3., edge(leaf));
        rect(-4., y + 1., 3., 1., leaf);
        rect(2., y - 1., 4., 3., edge(leaf));
        rect(2., y, 3., 1., leaf);
    }
    rect(-2., -tall - 3., 5., 3., leaf);
    if plant.dna != 0 {
        let bloom = dna::bloom(plant.dna);
        Brush(canvas, Vec2::default()).flower(1., -tall - 3., bloom[1], bloom[0]);
    }
}

/// Молодые колоски: три зелёных стебелька в траве.
fn young_wheat(canvas: &mut Canvas, plant: &Plant, growth: f64) {
    const GREEN: Rgba = Rgba::opaque(0x7FB04A);
    shadow(canvas, plant, 20.);
    let mut brush = Brush(canvas, Vec2::default());
    for x in [-10., 9.] {
        brush.rect(x, -3., 1., 3., Rgba::opaque(0x7E7A34));
    }
    for (k, tall) in [9., 12., 8.].into_iter().enumerate() {
        let x = -7. + k as f64 * 7.;
        let height = f64::from(round(3. + tall * growth));
        brush.rect(x, -height, 1., height, GREEN);
        brush.rect(x + 1., -height + 1., 1., 1., GREEN);
        if growth > 0.5 {
            brush.rect(x - 1., -height + 3., 1., 1., GREEN);
        }
    }
}

/// Две вишенки на общем хвостике.
fn cherries(canvas: &mut Canvas, at: Vec2, outline: bool) {
    let mut brush = Brush(canvas, at);
    let stalk = [(0., -5., 1., 2.), (-2., -3., 1., 1.), (1., -3., 1., 1.)];
    brush.rects(Rgba::opaque(0x5C7A3A), &stalk);
    for x in [-3., 1.] {
        if outline {
            brush.rect(x - 1., -3., 5., 5., OUTLINE);
        }
        brush.rect(x, -2., 3., 3., Rgba::opaque(0xC21A48));
        brush.rect(x, -2., 2., 2., Rgba::opaque(0xE8325E));
        brush.rect(x, -2., 1., 1., Rgba::opaque(0xFFB0C4));
    }
}

fn cone(canvas: &mut Canvas, at: Vec2) {
    let mut brush = Brush(canvas, at);
    brush.rect(-2., -1., 4., 6., OUTLINE);
    brush.rect(-1., 0., 2., 4., Rgba::opaque(0x8E623E));
    brush.rect(-1., 1., 1., 1., Rgba::opaque(0xB08258));
}

fn apple(canvas: &mut Canvas, at: Vec2, autumn: bool, outline: bool) {
    let (skin, shade) = if autumn {
        (0xE8B030, 0xB87818)
    } else {
        (0xE03A3A, 0xA82430)
    };
    let mut brush = Brush(canvas, at);
    if outline {
        brush.rects(OUTLINE, &[(-3., -2., 7., 4.), (-2., -4., 5., 8.)]);
    }
    let skin = Rgba::opaque(skin);
    brush.rects(skin, &[(-2., -2., 5., 4.), (-1., -3., 3., 1.)]);
    let shade = Rgba::opaque(shade);
    brush.rects(shade, &[(-1., 2., 3., 1.), (2., 0., 1., 2.)]);
    brush.rect(-1., -2., 1., 1., Rgba::opaque(0xFFF2E0));
    brush.rect(0., -5., 1., 2., Rgba::opaque(0x5E3A26));
    brush.rect(1., -5., 2., 1., Rgba::opaque(0x5C9A3A));
}

/// Грибочек у ножки гигантского гриба. У края уступа он ближе к ножке, а не в воздухе.
fn mushroom(canvas: &mut Canvas, k: usize, ground: (f64, f64)) {
    let mut x: f64 = [-16., 15., 22.][k % 3];
    if ground != (0., 0.) {
        // clampf из Godot: при узкой земле побеждает нижняя граница, если x меньше неё.
        let (low, high) = (ground.0 + 3., ground.1 - 4.);
        x = if x < low { low } else { x.min(high) };
    }
    let mut brush = Brush(canvas, Vec2::new(x, 0.));
    let cap = Rgba::opaque(0xC9865A);
    brush.rect(-1., -4., 3., 4., OUTLINE);
    brush.rect(0., -4., 1., 4., Rgba::opaque(0xF2E6D0));
    brush.rect(-3., -7., 7., 3., OUTLINE);
    brush.rects(cap, &[(-2., -7., 5., 2.), (-1., -8., 3., 1.)]);
    brush.rect(-1., -7., 1., 1., Rgba::opaque(0xF2C8A0));
}

/// Сок каучука: струйка от надреза, уровень в плошке, из полной сползает капля.
fn latex(canvas: &mut Canvas, plant: &Plant) {
    let level = plant.fruit.min(3) as f64;
    if level == 0. {
        return;
    }
    let (cut, cup) = (f64::from(tree::CUT), f64::from(tree::CUP));
    let milk = Rgba::opaque(0xF6F1E2);
    let mut brush = Brush(canvas, Vec2::default());
    brush.rect(0., 1. - cut, 1., cut - cup - 1., milk);
    let brim = 1. - cup - level;
    brush.rect(-5., brim, 10., level, milk);
    brush.rect(3., brim, 2., level, Rgba::opaque(0xD8D0BC));
    brush.rect(-4., brim, 2., 1., Rgba::WHITE);
    if level == 3. {
        let drip = f64::from(round(sin(plant.time * 2.2).abs() * 3.));
        brush.rect(-7., 1. - cup + drip, 1., 2., milk);
    }
}

/// Колоски: налилось столько, сколько срежут. Срезанный стебель стоит коротким.
fn wheat(canvas: &mut Canvas, plant: &Plant) {
    const STEM: Rgba = Rgba::opaque(0xA9A04A);
    const GRASS: Rgba = Rgba::opaque(0x7E7A34);
    const EAR: Rgba = Rgba::opaque(0xE8C24A);
    const GLINT: Rgba = Rgba::opaque(0xFFE58A);
    const SHADE: Rgba = Rgba::opaque(0xB88A2A);
    shadow(canvas, plant, 26.);
    let sway = f64::from(round(plant.sway * 0.5));
    let mut brush = Brush(canvas, Vec2::default());
    for (x, height) in [(-10., 5.), (-5., 8.), (4., 7.), (9., 5.)] {
        brush.rect(x, -height, 1., height, GRASS);
    }
    for (k, tall) in [17., 20., 16.].into_iter().enumerate() {
        let x = -7. + k as f64 * 7.;
        let ripe = k < plant.fruit;
        let (height, top) = if ripe { (tall, sway) } else { (9., 0.) };
        brush.rect(x, -height * 0.5, 1., height * 0.5, STEM);
        brush.rect(x + top, -height, 1., height * 0.5, STEM);
        brush.rect(x + 1., -6., 2., 1., GRASS);
        if !ripe {
            continue;
        }
        // Колос в тёмной кромке: зёрна ёлочкой, три усика, макушка клонится от середины.
        let (x, y, lean) = (x + top, -height, k as f64 - 1.);
        brush.rect(x - 2., y - 5., 5., 7., OUTLINE);
        brush.rect(x - 1. + lean, y - 7., 3., 2., OUTLINE);
        brush.rect(x - 1., y + 2., 3., 1., OUTLINE);
        brush.rect(x - 1., y - 5., 3., 7., EAR);
        brush.rect(x + lean, y - 6., 1., 1., EAR);
        for row in 0..4 {
            let grain = y - 5. + f64::from(row) * 2.;
            brush.rect(x - 1., grain, 1., 1., GLINT);
            brush.rect(x + 1., grain, 1., 1., SHADE);
            if row < 3 {
                brush.rect(x, grain + 1., 1., 1., SHADE);
            }
        }
        for (dx, height) in [(-2., 2.), (0., 3.), (2., 2.)] {
            brush.rect(x + dx + lean, y - 7. - height, 1., height, GLINT);
        }
    }
}

/// Гнездо пыхтунов: чаша из сухой травы, за её краем макушки яиц в крапинку.
fn nest(canvas: &mut Canvas, plant: &Plant) {
    const TWIG: Rgba = Rgba::opaque(0xB89A5A);
    const DARK: Rgba = Rgba::opaque(0x7E6436);
    const SPECK: Rgba = Rgba::opaque(0xB98A5E);
    shadow(canvas, plant, 22.);
    let mut brush = Brush(canvas, Vec2::default());
    for k in 0..plant.fruit {
        let x = -5. + k as f64 * 6.;
        brush.rect(x - 1., -11., 5., 6., OUTLINE);
        brush.rect(x, -10., 3., 5., Rgba::opaque(0xF6EBD2));
        brush.rect(x, -10., 1., 2., Rgba::WHITE);
        brush.rects(SPECK, &[(x + 1., -8., 1., 1.), (x + 2., -10., 1., 1.)]);
    }
    brush.rect(-9., -7., 18., 7., OUTLINE);
    brush.rect(-8., -6., 16., 5., TWIG);
    brush.rect(-8., -6., 16., 1., Rgba::opaque(0xE0C888));
    for x in (-7..8).step_by(3).map(f64::from) {
        brush.rects(DARK, &[(x, -4., 2., 1.), (x + 1., -2., 2., 1.)]);
    }
    let twigs = [(-11., -8., 3., 1.), (8., -9., 3., 1.), (-10., -1., 20., 1.)];
    brush.rects(DARK, &twigs);
}

/// Коровка на воде: качается на волне, лапы и живот под водой, вокруг рябь.
fn floating_cow(canvas: &mut Canvas, plant: &Plant) {
    const DEPTH: f64 = 7.;
    const VEIL: Rgba = Rgba::rgb(0.42, 0.57, 0.56).alpha(0.62);
    const EDGE: Rgba = Rgba::rgb(0.75, 0.85, 0.79).alpha(0.75);
    let phase = plant.number as f64;
    let bob = f64::from(round(sin(plant.time * 1.7 + phase)));
    cow(canvas, plant, bob);
    let mut brush = Brush(canvas, Vec2::default());
    brush.rect(-13., -DEPTH + 1., 22., DEPTH - 1. + bob, VEIL);
    brush.rect(9., -2. + bob, 2., 2., VEIL);
    brush.rect(-13., -DEPTH, 22., 1., EDGE);
    let wave = 0.5 + 0.5 * sin(plant.time * 2.3 + phase);
    let foam = Rgba::rgb(0.86, 0.95, 1.).alpha(0.45 + 0.35 * wave);
    let faint = foam.alpha(f64::from(foam.a) * 0.6);
    for (side, x) in [(-1., -19.), (1., 15.)] {
        brush.rect(x + side * wave * 2., -DEPTH, 4., 1., foam);
        brush.rect(x + side * (6. + wave * 3.), -DEPTH + 1., 3., 1., faint);
    }
}

/// Коровка-котик лежит в траве, жуёт, машет хвостом и моргает. Над спиной капелька
/// молока: пора доить. `bob` — на сколько точек её опустила волна.
fn cow(canvas: &mut Canvas, plant: &Plant, bob: f64) {
    const WHITE: Rgba = Rgba::opaque(0xF6F3EA);
    const SPOT: Rgba = Rgba::opaque(0x2E2A30);
    const PINK: Rgba = Rgba::opaque(0xF2A6B4);
    const HORN: Rgba = Rgba::opaque(0xE8D6A0);
    let time = plant.time;
    let chew = if (time * 3.) % 1. < 0.5 { 1. } else { 0. };
    let wag = f64::from(round(sin(time * 2.4) * 2.));
    let blink = (time + plant.number as f64 * 0.7) % 4. < 0.15;
    let mut brush = Brush(canvas, Vec2::new(0., bob));
    brush.rect(-17., -10. + wag, 5., 3., OUTLINE);
    brush.rect(-16., -9. + wag, 3., 1., WHITE);
    brush.rect(-18., -12. + wag * 1.5, 3., 4., OUTLINE);
    brush.rect(-17., -11. + wag * 1.5, 1., 2., SPOT);
    brush.rect(-13., -12., 22., 12., OUTLINE);
    brush.rect(-12., -11., 20., 10., WHITE);
    brush.rect(-12., -3., 20., 2., Rgba::opaque(0xD8D2C4));
    let spots = [
        (-10., -10., 5., 3.),
        (-3., -7., 4., 3.),
        (3., -11., 4., 2.),
        (-8., -5., 3., 2.),
    ];
    brush.rects(SPOT, &spots);
    brush.rect(5., -2., 6., 2., OUTLINE);
    brush.rect(6., -2., 4., 1., WHITE);
    brush.rect(7., -19., 11., 10. + chew, OUTLINE);
    brush.rect(8., -18., 9., 8. + chew, WHITE);
    brush.rect(8., -18., 3., 3., SPOT);
    brush.rects(OUTLINE, &[(8., -21., 3., 3.), (14., -21., 3., 3.)]);
    brush.rects(PINK, &[(9., -20., 1., 2.), (15., -20., 1., 2.)]);
    brush.rects(HORN, &[(7., -22., 2., 2.), (16., -22., 2., 2.)]);
    let (y, height) = if blink { (-15., 1.) } else { (-16., 2.) };
    brush.rects(SPOT, &[(10., y, 2., height), (14., y, 2., height)]);
    brush.rect(12., -13., 2., 1., PINK);
    brush.rect(10., -9. + chew, 3., 3., OUTLINE);
    brush.rect(11., -8. + chew, 1., 1., Rgba::opaque(0xF2C440));
    if plant.fruit > 0 {
        let drop = f64::from(round(sin(time * 3.) * 1.5));
        brush.1 = Vec2::new(-2., -20. + drop).offset(0., bob);
        brush.rect(-2., -1., 5., 6., OUTLINE);
        brush.rects(WHITE, &[(-1., 1., 3., 3.), (0., 0., 1., 1.)]);
        brush.rect(-1., 1., 1., 1., Rgba::WHITE);
    }
}

/// Боровики: кочка мха с хвоинками и папоротничком, в ней до двух грибов.
fn boletus(canvas: &mut Canvas, fruit: usize) {
    const MOSS: Rgba = Rgba::opaque(0x4E8A3E);
    const LIGHT: Rgba = Rgba::opaque(0x86B65A);
    const CAP: Rgba = Rgba::opaque(0x8A5232);
    let mut brush = Brush(canvas, Vec2::default());
    brush.rect(-10., -3., 20., 3., OUTLINE);
    brush.rect(-9., -2., 18., 2., MOSS);
    for x in [-8., -4., 1., 5.] {
        brush.rect(x, -2., 2., 1., LIGHT);
    }
    let needles = [(-6., -1., 2., 1.), (3., -1., 3., 1.)];
    brush.rects(Rgba::opaque(0xA8743E), &needles);
    for k in [0., 1., 2.] {
        brush.rect(7. + k, -4. - k * 2., 3., 1., MOSS);
    }
    for k in 0..fruit {
        // Первый крупный посередине, второй поменьше слева.
        let (x, stem, height, cap) = if k == 0 {
            (0., 4., 5., 9.)
        } else {
            (-6., 3., 4., 7.)
        };
        brush.1 = Vec2::new(x, 0.);
        brush.rect(
            -stem * 0.5 - 1.,
            -height - 2.,
            stem + 2.,
            height + 1.,
            OUTLINE,
        );
        brush.rect(
            -stem * 0.5,
            -height - 1.,
            stem,
            height,
            Rgba::opaque(0xF2E6CC),
        );
        brush.rect(
            stem * 0.5 - 1.,
            -height - 1.,
            1.,
            height,
            Rgba::opaque(0xCDBB98),
        );
        let y = -height - 5.;
        brush.rect(-cap * 0.5 - 1., y - 1., cap + 2., 5., OUTLINE);
        brush.rect(-cap * 0.5 + 1., y - 2., cap - 2., 1., OUTLINE);
        brush.rect(-cap * 0.5, y, cap, 3., CAP);
        brush.rect(-cap * 0.5 + 1., y - 1., cap - 2., 1., CAP);
        brush.rect(-cap * 0.5 + 1., y, 3., 1., Rgba::opaque(0xB8784A));
        brush.rect(-cap * 0.5, y + 2., cap, 1., CAP.darkened(0.25));
    }
}
