//! Как выглядит мир: небо, тайлы, растения, лианы, постройки, вещи на земле, котик, лучи
//! и кнопки.
use super::{Scene, Tool, FRAME};
use crate::render::{blend, Canvas, DIGITS};
use crate::{Action, BUTTONS, WIDTH};
use mur_glitch_core::{
    art::{hollow, plank_wall, variant, Atlas, Picture, Style, SIZE, TEXTURES},
    body::cell_of,
    canvas::{self, Draw, Rect},
    cat::{self, Outfit},
    catalog::{Catalog, Item, Machine, Rgba, Tile},
    flora::{self, Flora},
    hero,
    inventory::Stack,
    machines::{self, Album, Pen},
    math::Vec2,
    pixels::Image,
    shadow,
    terrain::{self, tile, Biome},
};

/// Крона выходит за корень не дальше стольких точек вбок и вверх (`Plant.DRAWN`).
const CROWN: (i32, i32) = (160, 260);
/// Постройка не выходит дальше за середину своей клетки: табло вбок, кольцо вверх.
const TALL: (i32, i32) = (56, 72);
/// Экран игры — 1280×720 точек, кадр клиента вдвое меньше.
const ZOOM: f64 = 2.;

const GOLD: u32 = 0xffc767;
const MINT: u32 = 0x76f1cf;
const IVORY: u32 = 0xfff4d0;

/// Картинки тайлов, растений и предметов. Рисуются кодом один раз на все края.
pub(crate) struct Gallery {
    tiles: Atlas,
    /// Фоны клеток по их кодам: обшивка, дощатая стенка, дупло.
    backs: [Picture; 3],
    flora: Flora,
    pub(super) album: Album,
}

impl Gallery {
    pub fn new() -> Self {
        let tiles = Atlas::new(&[Style::default(); 8]);
        // Обшивка — панель комнаты сквозь полупрозрачный зелёный (`World._build_sheath_layer`).
        let mut sheath = tiles.tiles[usize::from(tiles.slot(Tile::ROOM_PANEL.0, 0))].clone();
        for pixel in &mut sheath.0 {
            for (part, share) in pixel.iter_mut().zip([0.55, 0.72, 0.48, 0.55]) {
                *part = (f32::from(*part) * share).round() as u8;
            }
        }
        Self {
            backs: [sheath, plank_wall(), hollow()],
            flora: Flora::new(&tiles),
            album: Album::new(&tiles, &Catalog::new(Biome::Meadow)),
            tiles,
        }
    }

    /// Вещь на земле (`ItemEntity._draw`): значок и, если она не одна, сколько их.
    fn draw_thing(&self, sketch: &mut canvas::Canvas, item: Item, count: u32, alpha: f64) {
        let to = Rect::new(-7., -7., 14., 14.);
        let whole = Rect::new(0., 0., SIZE as f32, SIZE as f32);
        let icon = self.album.icon(item);
        sketch.region(icon, to, whole, Rgba::WHITE.alpha(alpha));
        if count < 2 {
            return;
        }
        let dark = Rgba::rgb(0., 0., 0.).alpha(0.45 * alpha);
        sketch.rect(Rect::new(-7., -9., 14., 8.), dark);
        let digits = count.min(999).to_string();
        let left = -2. * digits.len() as f32 + 0.5;
        for (i, digit) in digits.bytes().enumerate() {
            let bits = DIGITS[usize::from(digit - b'0')];
            for dot in (0..15).filter(|dot| bits >> (14 - dot) & 1 == 1) {
                let x = (left + (i * 4 + dot % 3) as f32).floor();
                let dot = Rect::new(x, -8. + (dot / 3) as f32, 1., 1.);
                sketch.rect(dot, Rgba::WHITE.alpha(alpha));
            }
        }
    }
}

impl Scene {
    /// Готовит кадр: уровни воды складываются в гладь, растения, лианы, котик и тень —
    /// в список команд. Зовём раз на кадр, сколько бы шагов ни прошло.
    pub fn settle(&mut self) {
        self.view.settle(&mut self.world.cells);
        let mut sketch = std::mem::take(&mut self.sketch);
        sketch.clear();
        let (left, top) = self.corner();
        let space = self.space();
        let across = left - CROWN.0..left + FRAME.0 + CROWN.0;
        let down = top..top + FRAME.1 + CROWN.1;
        let world = &self.world;
        let (biome, time) = (world.land.biome, world.clock.seconds);
        for (number, plant) in world.plants.iter().enumerate() {
            let root = plant.root;
            let seen = across.contains(&(root.x as i32)) && down.contains(&(root.y as i32));
            if !plant.alive || !seen {
                continue;
            }
            let from = |edge: f64| edge - root.x();
            let (x, y) = cell_of(root.offset(0., 1.));
            let ground = shadow::ground(&space, x, y, 3)
                .map_or((0., 0.), |(start, end)| (from(start), from(end)));
            let look = flora::Plant {
                kind: plant.kind,
                number,
                biome,
                stage: plant.stage(time),
                fruit: plant.fruit.into(),
                ground,
                sway: ((time * 30.).sin() * plant.shake * 3.).round(),
                floats: plant.floats(),
                time,
            };
            sketch.move_to(root);
            self.gallery.flora.draw(&mut sketch, &look);
        }
        sketch.move_to(Vec2::default());
        for (number, liana) in world.land.lianas.iter().enumerate() {
            let x = liana.top.x * SIZE + SIZE / 2;
            let hangs = liana.top.y * SIZE..(liana.top.y + liana.len) * SIZE;
            if !across.contains(&x) || hangs.end < top || hangs.start > top + FRAME.1 {
                continue;
            }
            for (from, cells) in world.liana_runs(number) {
                let hook = Vec2::new(x.into(), ((liana.top.y + from) * SIZE).into());
                let flora = &self.gallery.flora;
                flora.vine(&mut sketch, hook, cells, number, time);
            }
        }
        let middle = |cell: i32| cell * SIZE + SIZE / 2;
        let mut built: Vec<usize> = (0..world.buildings.len())
            .filter(|&i| {
                let cell = world.buildings[i].cell;
                (left - TALL.0..left + FRAME.0 + TALL.0).contains(&middle(cell.x))
                    && (top - SIZE..top + FRAME.1 + TALL.1).contains(&middle(cell.y))
            })
            .collect();
        built.sort_by_key(|&i| machines::layer(world.buildings[i].kind));
        let place = |i: usize| {
            let cell = world.buildings[i].cell;
            let at = Vec2::new(middle(cell.x).into(), middle(cell.y).into());
            ((cell.x, cell.y), at)
        };
        for &i in &built {
            let (cell, at) = place(i);
            sketch.move_to(at);
            Pen::new(&mut sketch, cell, time).building(world, i, &self.gallery.album);
        }
        for drop in &world.drops.list {
            // Под конец срока вещь мигает.
            let fades = drop.is_fading() && (drop.age * 8.) as i64 % 2 == 0;
            sketch.move_to(drop.position);
            let Stack { item, count, .. } = drop.stack;
            let alpha = if fades { 0.4 } else { 0.95 };
            self.gallery.draw_thing(&mut sketch, item, count, alpha);
        }
        for loot in &world.loot {
            sketch.move_to(loot.drop.position);
            let item = loot.drop.stack.item;
            self.gallery.draw_thing(&mut sketch, item, 1, 0.95);
        }
        sketch.move_to(Vec2::default());
        let hero = &world.hero;
        let feet = hero.position.offset(0., hero::SIZE.y() * 0.5);
        shadow::draw(&mut sketch, &space, feet, hero.on_ground, shadow::CAT);
        sketch.move_to(hero.position);
        cat::draw(
            &mut sketch,
            self.look,
            &self.gait.pose(hero),
            &self.gait.mood(),
            &Outfit::of(biome),
        );
        for &i in &built {
            if world.buildings[i].kind == Machine::CatBed {
                let (cell, at) = place(i);
                sketch.move_to(at);
                Pen::new(&mut sketch, cell, time).cat_bed_front();
            }
        }
        sketch.move_to(Vec2::default());
        let solid = |[x, y]: [i32; 2]| space.def(x, y).solid;
        let view =
            [(left, top), (left + FRAME.0, top + FRAME.1)].map(|(x, y)| [x / SIZE, y / SIZE]);
        machines::rays(&mut sketch, &world.beams, solid, view, ZOOM);
        self.sketch = sketch;
    }

    pub fn draw(&self, pixels: &mut [u32], pressed: impl Fn(Action) -> bool) {
        let mut canvas = Canvas(pixels);
        let (high, low) = sky(self.world.land.biome);
        for y in 0..FRAME.1 {
            canvas.rect(0, y, FRAME.0, 1, blend(high, low, y * 256 / FRAME.1));
        }
        let corner = self.corner();
        self.draw_tiles(&mut canvas, corner);
        canvas.play(&self.sketch.list, corner);
        self.draw_hud(&mut canvas);
        for (action, x, y) in BUTTONS {
            let color = match action {
                Action::Dig if self.tool == Tool::Dig => GOLD,
                Action::Place if self.tool == Tool::Build => MINT,
                Action::Dig | Action::Place | Action::Left | Action::Right | Action::Jump => IVORY,
                Action::Atlas => MINT,
                _ => continue,
            };
            canvas.button(x, y, action, pressed(action), color, None);
        }
    }

    fn draw_tiles(&self, canvas: &mut Canvas, (left, top): (i32, i32)) {
        let Gallery { tiles, backs, .. } = &*self.gallery;
        let world = &self.world;
        for y in top / SIZE..=(top + FRAME.1 - 1) / SIZE {
            for x in left / SIZE..=(left + FRAME.0 - 1) / SIZE {
                let (column, row) = (x as usize, y as usize);
                let at = (x * SIZE - left, y * SIZE - top);
                if y >= i32::from(world.walls[column]) {
                    // Задняя стена пещер — та же порода в глубокой тени.
                    let ground = self.view.ground_at(column, row);
                    let texture = (column ^ row) & (TEXTURES - 1);
                    let wall = tiles.slot(tile::STONE, variant(ground, texture, 0));
                    canvas.tile(tiles, wall, at, 72);
                }
                let back = usize::from(world.backs[row * terrain::WIDTH + column]);
                if let Some(back) = back.checked_sub(1).and_then(|code| backs.get(code)) {
                    canvas.block(back, at, 256);
                }
                let slot = self.view.slot(tiles, &world.cells, column, row);
                canvas.tile(tiles, slot, at, 256);
            }
        }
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

/// Видеокарта красит точку, если её середина внутри фигуры.
fn edge(place: f32, corner: i32) -> i32 {
    (place - 0.5).ceil() as i32 - corner
}

/// Непрозрачность 0..=255 в долях `blend`.
fn share(alpha: u8) -> i32 {
    (i32::from(alpha) * 256 + 127) / 255
}

fn bytes(color: Rgba) -> [u8; 4] {
    [color.r, color.g, color.b, color.a].map(|part| (part * 255.).round() as u8)
}

impl Canvas<'_> {
    /// Тайл по номеру картинки в атласе. Воздуха там нет.
    fn tile(&mut self, atlas: &Atlas, slot: u16, at: (i32, i32), light: i32) {
        if let Some(picture) = atlas.tiles.get(usize::from(slot)) {
            self.block(picture, at, light);
        }
    }

    /// Картинка клетки поверх кадра. `light` меньше 256 уводит её в тень.
    fn block(&mut self, picture: &Picture, (x, y): (i32, i32), light: i32) {
        for (v, row) in (y..).zip(picture.0.chunks(SIZE as usize)) {
            if !(0..FRAME.1).contains(&v) {
                continue;
            }
            for (u, &[r, g, b, a]) in (x..).zip(row) {
                if a == 0 || !(0..FRAME.0).contains(&u) {
                    continue;
                }
                let color = u32::from_be_bytes([0, r, g, b]);
                self.dab(u, v, blend(0x100a18, color, light), a);
            }
        }
    }

    /// Точка с непрозрачностью. Место уже внутри кадра.
    fn dab(&mut self, x: i32, y: i32, color: u32, alpha: u8) {
        let pixel = &mut self.0[y as usize * WIDTH + x as usize];
        *pixel = 0xff000000 | blend(*pixel, color, share(alpha));
    }

    /// Команды холста в точках мира. `corner` — левый верхний угол кадра.
    fn play(&mut self, list: &[Draw], corner: (i32, i32)) {
        for draw in list {
            match draw {
                Draw::Rect(rect, color) => self.fill(*rect, bytes(*color), corner),
                Draw::Picture {
                    image,
                    to,
                    from,
                    tint,
                } => self.picture(image, *to, *from, bytes(*tint), corner),
                _ => self.shape(draw, corner),
            }
        }
    }

    /// Линия, круг, треугольник: точку красим, если внутри её середина.
    fn shape(&mut self, draw: &Draw, (left, top): (i32, i32)) {
        let area = draw.bounds();
        for v in edge(area.y, top).max(0)..edge(area.bottom(), top).min(FRAME.1) {
            for u in edge(area.x, left).max(0)..edge(area.right(), left).min(FRAME.0) {
                let middle = |place: i32| place as f32 + 0.5;
                if let Some(ink) = draw.ink(middle(u + left), middle(v + top)) {
                    let [r, g, b, a] = bytes(ink);
                    self.dab(u, v, u32::from_be_bytes([0, r, g, b]), a);
                }
            }
        }
    }

    pub(super) fn fill(&mut self, rect: Rect, [r, g, b, a]: [u8; 4], (left, top): (i32, i32)) {
        let (x, right) = (edge(rect.x, left), edge(rect.right(), left));
        let (y, bottom) = (edge(rect.y, top), edge(rect.bottom(), top));
        let ink = u32::from_be_bytes([0, r, g, b]);
        if a == 255 {
            self.rect(x, y, right - x, bottom - y, ink);
            return;
        }
        for v in y.max(0)..bottom.min(FRAME.1) {
            for u in x.max(0)..right.min(FRAME.0) {
                self.dab(u, v, ink, a);
            }
        }
    }

    /// Кусок картинки без сглаживания, цвет умножается на оттенок.
    pub(super) fn picture(
        &mut self,
        image: &Image,
        to: Rect,
        from: Rect,
        tint: [u8; 4],
        (left, top): (i32, i32),
    ) {
        let texel = |place: i32, to: f32, from: f32, scale: f32| {
            (from + (place as f32 + 0.5 - to) * scale) as i32
        };
        let (wide, tall) = (from.w / to.w, from.h / to.h);
        let tinted = |part: u8, tint: u8| (u16::from(part) * u16::from(tint) / 255) as u8;
        for v in edge(to.y, top).max(0)..edge(to.bottom(), top).min(FRAME.1) {
            let row = texel(v + top, to.y, from.y, tall) * image.width;
            for u in edge(to.x, left).max(0)..edge(to.right(), left).min(FRAME.0) {
                let column = texel(u + left, to.x, from.x, wide);
                let [r, g, b, a] = image.pixels[(row + column) as usize];
                if a != 0 {
                    let [tr, tg, tb, ta] = tint;
                    let color = [0, tinted(r, tr), tinted(g, tg), tinted(b, tb)];
                    self.dab(u, v, u32::from_be_bytes(color), tinted(a, ta));
                }
            }
        }
    }
}
