//! Свет часа на мире, как `CanvasModulate` и scripts/ui/emission.gd: цвета умножаются на цвет
//! неба, а мицелий, лава, кристаллы, экраны и лучи светятся сами.
use super::paint::lay;
use mur_glitch_core::{
    art::{Atlas, Picture},
    canvas::Rect,
    catalog::Rgba,
    glow::{fade, SIDE},
    pixels::Image,
    sky::{glow_colors, GLOW_GAP},
};
use std::array::from_fn;
use std::collections::HashMap;
use std::ops::Range;
use std::rc::{Rc, Weak};

/// Прозрачнее этого точка не светится.
const DENSE: u8 = 250;

/// Как рисунок встречает ночь.
#[derive(Clone, Copy, PartialEq, Eq, Hash)]
pub(super) enum Material {
    /// Темнеет целиком, как домики, котик и вещи на земле.
    Plain,
    /// Темнеет всё, кроме мицелия, лавы и экранов, как у тайлов и построек.
    Glowing,
    /// Не темнеет вовсе, как окна домов ночью.
    Lit,
}

/// Картинка клетки под этим светом, точки 0xAARRGGBB.
pub(super) struct Tile {
    pub dots: [u32; 256],
    /// Сквозь неё ничего не видно.
    pub solid: bool,
}

pub(super) struct Light {
    /// Цвет неба и байт каждого канала после умножения на него.
    ambient: Rgba,
    parts: [[u8; 256]; 3],
    glow: [Rgba; 17],
    /// Какие из них искать у точки, по старшим битам её цвета.
    near: Vec<u32>,
    pub backs: Vec<Tile>,
    pub tiles: Tiles,
    pictures: HashMap<(*const Image, Material), Painted>,
    pub halos: Halos,
    /// Ряды клеток кадра: от какой до какой точки в них что-то видно сквозь туман. Пусто — тумана нет.
    pub seen: Vec<Range<usize>>,
}

/// Освещённые картинки атласа по номерам: в кадре одни и те же стоят десятки раз.
#[derive(Default)]
pub(super) struct Tiles(Vec<Option<Box<Tile>>>);

impl Tiles {
    pub fn get(&self, slot: u16) -> Option<&Tile> {
        self.0.get(usize::from(slot))?.as_deref()
    }

    fn keep(&mut self, slot: u16, tile: Tile) {
        let slot = usize::from(slot);
        if slot >= self.0.len() {
            self.0.resize_with(slot + 1, || None);
        }
        self.0[slot] = Some(Box::new(tile));
    }
}

/// Ореолы, растянутые на свои рамки. Ламп в кадре десятки, а рамок у них всего несколько, и лампы стоят на месте:
/// готовый ореол служит много кадров.
pub(super) struct Halos {
    /// Плотность ореола по точкам его картинки, 0..=255.
    fade: Box<[[u8; SIDE]; SIDE]>,
    /// Последним стоит тот, что понадобился позже всех.
    ready: Vec<Halo>,
}

/// Чем один ореол отличается от другого: размер рамки, где в ней середина первой точки, насколько он плотный и
/// сколько точек занимает.
type Key = ([f32; 5], (i32, i32));

pub(super) struct Halo {
    key: Key,
    /// Сколько цвета ложится в точку, в долях `blend`, ряд за рядом.
    shares: Vec<u16>,
    /// Где в `shares` ряд ореола начинается и какие точки в нём видны. Соседние ряды кадра бывают одинаковы.
    rows: Vec<(usize, Range<usize>)>,
}

impl Halos {
    /// Больше разных рамок в кадре не бывает.
    const KEPT: usize = 32;

    fn new() -> Self {
        Self {
            fade: Box::new(from_fn(|row| from_fn(|column| fade(column, row)))),
            ready: Vec::new(),
        }
    }

    /// Ореол для такой рамки. `first` — первая точка мира внутри неё, `size` — сколько точек она занимает.
    pub fn of(&mut self, rect: Rect, alpha: f32, first: (i32, i32), size: (i32, i32)) -> &Halo {
        let gap = |place: i32, corner: f32| place as f32 + 0.5 - corner;
        let (x, y) = (gap(first.0, rect.x), gap(first.1, rect.y));
        let key = ([rect.w, rect.h, x, y, alpha], size);
        let halo = match self.ready.iter().position(|halo| halo.key == key) {
            Some(place) => self.ready.remove(place),
            None => Halo::new(&self.fade, key),
        };
        if self.ready.len() == Self::KEPT {
            self.ready.remove(0);
        }
        self.ready.push(halo);
        &self.ready[self.ready.len() - 1]
    }
}

impl Halo {
    fn new(fade: &[[u8; SIDE]; SIDE], key: Key) -> Self {
        let ([w, h, x, y, alpha], (wide, tall)) = key;
        let shares: [u16; 256] =
            from_fn(|dense| (dense as f32 * alpha * (256. / 255.)).round() as u16);
        let texel = |place: i32, first: f32, side: f32| {
            let texel = (place as f32 + first) * (SIDE as f32 / side);
            (texel as usize).min(SIDE - 1)
        };
        let columns: Vec<_> = (0..wide).map(|place| texel(place, x, w)).collect();
        let mut halo = Self {
            key,
            shares: Vec::new(),
            rows: Vec::with_capacity(tall.max(0) as usize),
        };
        let mut ready = usize::MAX;
        for place in 0..tall {
            // Точка картинки ореола занимает несколько рядов кадра: доли у них общие.
            let texel = texel(place, y, h);
            if texel == ready {
                halo.rows.extend(halo.rows.last().cloned());
                continue;
            }
            ready = texel;
            let from = halo.shares.len();
            let row = columns.iter().map(|&column| fade[texel][column]);
            halo.shares
                .extend(row.map(|dense| shares[usize::from(dense)]));
            let row = &halo.shares[from..];
            let first = row.iter().position(|&share| share > 0).unwrap_or(0);
            let last = row
                .iter()
                .rposition(|&share| share > 0)
                .map_or(0, |last| last + 1);
            halo.rows.push((from, first..last));
        }
        halo
    }

    /// Ряды сверху вниз: место первой видимой точки и доли всех видимых.
    pub fn rows(&self) -> impl Iterator<Item = (usize, &[u16])> {
        self.rows
            .iter()
            .map(|(from, seen)| (seen.start, &self.shares[from + seen.start..from + seen.end]))
    }
}

/// Большая картинка, крона или дом, по номерам своих цветов. Сменился свет — перекрашиваем
/// сотни цветов, а не десятки тысяч точек.
pub(super) struct Painted {
    /// Удерживаем адрес ключа, но даём освободить пиксели после вытеснения
    /// кроны из Flora. У одной картинки могут быть разные материалы.
    image: Weak<Image>,
    size: (i32, i32),
    places: Vec<u16>,
    /// Видимые куски каждого ряда. Пустых точек в кронах и вокруг домов половина, и до них дела нет.
    runs: Vec<Vec<Run>>,
    colors: Vec<[u8; 4]>,
    /// Те же цвета под светом, 0xAARRGGBB.
    lit: Vec<u32>,
}

/// Точки ряда подряд: от какой до какой и сплошные ли они все. Сплошная просто заменяет ту, что под ней.
struct Run {
    from: i32,
    to: i32,
    solid: bool,
}

/// Куски ряда, в которых что-то видно.
fn runs(row: &[[u8; 4]]) -> Vec<Run> {
    let mut runs: Vec<Run> = Vec::new();
    for (at, dot) in (0..).zip(row).filter(|(_, dot)| dot[3] != 0) {
        let solid = dot[3] == 255;
        match runs.last_mut() {
            Some(run) if run.to == at && run.solid == solid => run.to += 1,
            _ => runs.push(Run {
                from: at,
                to: at + 1,
                solid,
            }),
        }
    }
    runs
}

impl Painted {
    /// `None`, если цветов слишком много для номеров.
    fn new(image: &Rc<Image>) -> Option<Self> {
        let mut numbers = HashMap::new();
        let mut colors = Vec::new();
        let mut places = Vec::with_capacity(image.pixels.len());
        let mut last = ([0; 4], None);
        for &color in &image.pixels {
            // Соседние точки чаще всего одного цвета.
            if last.1.is_none() || last.0 != color {
                let number = *numbers.entry(color).or_insert_with(|| {
                    colors.push(color);
                    colors.len() - 1
                });
                last = (color, Some(u16::try_from(number).ok()?));
            }
            places.extend(last.1);
        }
        Some(Self {
            image: Rc::downgrade(image),
            size: (image.width, image.height),
            places,
            runs: image
                .pixels
                .chunks(image.width.max(1) as usize)
                .map(runs)
                .collect(),
            lit: vec![0; colors.len()],
            colors,
        })
    }

    /// Кладёт ряд картинки на точки кадра. Первая из них лежит под точкой `first` этого ряда.
    pub fn lay(&self, row: i32, first: i32, line: &mut [u32]) {
        let wide = self.size.0 as usize;
        let places = &self.places[row as usize * wide..][..wide];
        let last = first + line.len() as i32;
        for run in &self.runs[row as usize] {
            let (from, to) = (run.from.max(first), run.to.min(last));
            if from >= to {
                continue;
            }
            let dots = places[from as usize..to as usize].iter();
            let dots = dots.map(|&place| self.lit[usize::from(place)]);
            let line = line[(from - first) as usize..].iter_mut().zip(dots);
            if run.solid {
                line.for_each(|(below, dot)| *below = dot);
            } else {
                line.for_each(|(below, dot)| lay(below, dot));
            }
        }
    }
}

/// Ячейка цвета в таблице свечения: по четыре старших бита канала.
fn cell([r, g, b]: [u8; 3]) -> usize {
    usize::from(r >> 4) << 8 | usize::from(g >> 4) << 4 | usize::from(b >> 4)
}

fn close(color: [u8; 3], glow: Rgba, gap: f32) -> bool {
    let parts = [glow.r, glow.g, glow.b];
    (0..3).all(|i| (f32::from(color[i]) / 255. - parts[i]).abs() < gap)
}

impl Light {
    pub fn new() -> Self {
        let glow = glow_colors();
        let mark = |i: usize| {
            // Половина ячейки таблицы и сам допуск.
            let reach = GLOW_GAP + 8. / 255.;
            let middle = [i >> 8, i >> 4 & 15, i & 15].map(|part| part as u8 * 16 + 8);
            let near = |bit: usize| u32::from(close(middle, glow[bit], reach)) << bit;
            (0..glow.len()).map(near).sum()
        };
        Self {
            ambient: Rgba::WHITE,
            parts: [[0; 256]; 3],
            glow,
            near: (0..4096).map(mark).collect(),
            backs: Vec::new(),
            tiles: Tiles::default(),
            pictures: HashMap::new(),
            halos: Halos::new(),
            seen: Vec::new(),
        }
    }

    /// Свет сменился: старые картинки больше не годятся.
    pub fn turn(&mut self, ambient: Rgba, backs: &[Picture]) {
        // Мастерская может менять растения и при остановленных часах.
        self.pictures
            .retain(|_, painted| painted.image.strong_count() != 0);
        self.ambient = ambient;
        let parts = [ambient.r, ambient.g, ambient.b]
            .map(|light| from_fn(|part| (part as f32 * light).round() as u8));
        if parts != self.parts {
            self.parts = parts;
            self.tiles.0.clear();
            let mut pictures = std::mem::take(&mut self.pictures);
            for ((_, material), painted) in &mut pictures {
                self.relight(painted, *material);
            }
            self.pictures = pictures;
            let lit = |back| self.lit(back, Material::Plain);
            self.backs = backs.iter().map(lit).collect();
        }
    }

    /// Цвет под этим светом.
    pub fn on(&self, [r, g, b, a]: [u8; 4], material: Material) -> [u8; 4] {
        let is_bright = match material {
            Material::Plain => false,
            Material::Glowing => a >= DENSE && self.glows([r, g, b]),
            Material::Lit => true,
        };
        if is_bright {
            return [r, g, b, a];
        }
        let [red, green, blue] = &self.parts;
        [
            red[usize::from(r)],
            green[usize::from(g)],
            blue[usize::from(b)],
            a,
        ]
    }

    /// То же до округления: у луча фонарика части цвета бывают ярче белого.
    pub fn tint(&self, color: Rgba, material: Material) -> Rgba {
        if material == Material::Lit {
            return color;
        }
        let sky = self.ambient;
        Rgba {
            r: color.r * sky.r,
            g: color.g * sky.g,
            b: color.b * sky.b,
            a: color.a,
        }
    }

    fn glows(&self, color: [u8; 3]) -> bool {
        let near = self.near[cell(color)];
        near != 0 && {
            let same = |bit: usize| near >> bit & 1 != 0 && close(color, self.glow[bit], GLOW_GAP);
            (0..self.glow.len()).any(same)
        }
    }

    fn dot(&self, dot: [u8; 4], material: Material) -> u32 {
        let [r, g, b, a] = self.on(dot, material);
        u32::from_be_bytes([a, r, g, b])
    }

    fn relight(&self, painted: &mut Painted, material: Material) {
        for (lit, &color) in painted.lit.iter_mut().zip(&painted.colors) {
            *lit = self.dot(color, material);
        }
    }

    /// Большая картинка под этим светом. Разбираем её на цвета один раз.
    pub fn picture(&mut self, image: &Rc<Image>, material: Material) -> Option<&Painted> {
        let key = (Rc::as_ptr(image), material);
        if !self.pictures.contains_key(&key) {
            let mut painted = Painted::new(image)?;
            self.relight(&mut painted, material);
            self.pictures.insert(key, painted);
        }
        self.pictures.get(&key)
    }

    fn lit(&self, picture: &Picture, material: Material) -> Tile {
        Tile {
            dots: from_fn(|i| self.dot(picture.0[i], material)),
            solid: picture.0.iter().all(|dot| dot[3] == 255),
        }
    }

    /// Освещает картинку атласа, если её ещё не показывали. Воздуха в атласе нет.
    pub fn light_up(&mut self, atlas: &Atlas, slot: u16) {
        if let Some(picture) = atlas.tiles.get(usize::from(slot)) {
            if self.tiles.get(slot).is_none() {
                let tile = self.lit(picture, Material::Glowing);
                self.tiles.keep(slot, tile);
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::{Material::*, *};

    #[test]
    fn discarded_crowns_leave_the_light_cache_even_with_frozen_time() {
        use mur_glitch_core::{
            art::Style,
            canvas::{Canvas, Draw},
            dna,
            flora::{Flora, Plant},
            terrain::Biome,
            world::Stage,
            worldgen::PlantKind,
        };
        let flora = Flora::new(&Atlas::new(&[Style::default(); 8]));
        let mut light = Light::new();
        let mut canvas = Canvas::default();
        for i in (0u8..49).cycle().take(3 * 49) {
            canvas.clear();
            let tree = Plant {
                kind: PlantKind::Apple,
                number: 0,
                biome: Biome::Meadow,
                dna: dna::of(&[1 + i % 15; 56], i / 15),
                stage: Stage::Grown,
                fruit: 4,
                ground: (-56., 56.),
                sway: 0.,
                floats: false,
                time: 0.,
            };
            flora.draw(&mut canvas, &tree);
            let crown = canvas
                .list
                .iter()
                .find_map(|draw| match draw {
                    Draw::Picture { image, .. } if draw.piece().is_some() => Some(image),
                    _ => None,
                })
                .unwrap();
            light.picture(crown, Glowing).unwrap();
            light.turn(Rgba::WHITE, &[]);
            assert!(light.pictures.len() <= 48);
        }
        assert_eq!(light.pictures.len(), 48);
        canvas.clear();
        drop(flora);
        light.turn(Rgba::WHITE, &[]);
        assert!(light.pictures.is_empty());
    }

    #[test]
    fn night_dims_the_world_but_not_the_lava() {
        let mut light = Light::new();
        light.turn(Rgba::rgb(0.25, 0.2, 0.3), &[]);
        let lava = [0xff, 0x7a, 0x2e, 255];
        let [white, clay] = [[255; 4], [0xb5, 0x8a, 0x72, 255]];
        assert_eq!(light.on(lava, Glowing), lava);
        assert_eq!(
            light.on([0xfd, 0x78, 0x30, 255], Glowing)[0],
            0xfd,
            "в пределах допуска"
        );
        assert_eq!(
            light.on([0xfb, 0x7a, 0x2e, 255], Glowing)[0],
            63,
            "уже другой цвет"
        );
        assert_eq!(light.on(clay, Glowing), [45, 28, 34, 255]);
        // Полупрозрачное не светится, белый котик ночью серый, а окна домов горят.
        assert_eq!(light.on([255, 255, 255, 120], Glowing), [64, 51, 77, 120]);
        assert_eq!(light.on(white, Glowing), white);
        assert_eq!(light.on(white, Plain), [64, 51, 77, 255]);
        assert_eq!(light.on(clay, Lit), clay);
    }

    #[test]
    fn every_glowing_colour_is_found_by_the_table() {
        let mut light = Light::new();
        light.turn(Rgba::rgb(0., 0., 0.), &[]);
        for glow in glow_colors() {
            let byte = |part: f32| (part * 255.).round() as u8;
            let color = [byte(glow.r), byte(glow.g), byte(glow.b), 255];
            assert_eq!(light.on(color, Glowing), color);
        }
    }
}
