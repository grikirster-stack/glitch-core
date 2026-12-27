//! Домики деревни и города снаружи: scripts/entities/village_house.gd. Чертёж ([`House`]) строит
//! генератор мира, здесь — краски, наряд и картинка. Фасад печётся один раз на пиксельном
//! холсте, поверх него каждый кадр рисуется то, что шевелится: дымок, блики, стрелки часов.
//!
//! Место на рисунке считаем от левого нижнего угла корпуса, вверх — минус.

mod around;
mod front;
mod ivy;
mod ledges;
mod live;
mod look;
mod props;
mod roof;
mod snow;

pub use around::{lamp_post, well_lid};
pub(crate) use front::draw_arch;
pub(crate) use ledges::{height as ledge_height, RISE as LEDGE_RISE};
pub use ledges::{Ledge, Ledges};
pub use live::Moment;
pub(crate) use look::{roofs, Inside};

use crate::{
    art::{pal::id, variant, Atlas},
    canvas::{Canvas, Rect},
    catalog::Rgba,
    math::Vec2,
    pixels::{edge, material, Grid, Image, Sheet},
    terrain::Biome,
    worldgen::house::{Block, House, Kind, Roof},
};
use alloc::{rc::Rc, vec, vec::Vec};
use look::{Fabric, Look, Season, Wing};

const fn c(rgb: u32) -> Rgba {
    Rgba::opaque(rgb)
}

/// Ширина двери.
const DOOR: f64 = 22.;
/// Мелкие тёмные детали: сливовые, а не чёрные.
const OUT: Rgba = c(0x4A3A44);
const FRAME: Rgba = c(0x6A4E44);
const WINDOW: Rgba = c(0xFFE9A0);
const SNOW: Rgba = c(0xF6FAFF);
const SNOW_SHADE: Rgba = c(0xBFD3EA);
const STONE: Rgba = c(0x8E8A94);

/// Домик, готовый к показу.
pub struct Facade {
    house: House,
    look: Look,
    picture: Rc<Image>,
    corner: Vec2,
}

impl Facade {
    pub fn new(house: &House, biome: Biome, atlas: &Atlas) -> Self {
        let look = Look::new(house, biome);
        let mut painter = Painter {
            house,
            look: &look,
            atlas,
            sheet: Sheet::new(bounds(house)),
        };
        painter.facade();
        let Sheet { image, corner, .. } = painter.sheet;
        Self {
            house: house.clone(),
            picture: Rc::new(image),
            corner: Vec2::new(corner.0.into(), corner.1.into()),
            look,
        }
    }

    /// Рамка дома со всем, что торчит, вместе с дымком над трубой.
    pub fn bounds(&self) -> Rect {
        bounds(&self.house).grow(40.)
    }

    /// Уступы, на которых стоит котик.
    pub fn ledges(&self) -> Vec<Ledge> {
        ledges::ledges(&self.house, &self.look)
    }

    /// Дом целиком. Начало координат холста — левый нижний угол корпуса.
    pub fn draw(&self, canvas: &mut Canvas, moment: Moment) {
        canvas.picture(&self.picture, self.corner, Rgba::WHITE);
        self.draw_live(canvas, moment);
    }

    /// Перила балкончика, поверх горожанина. Начало координат — угол балкончика.
    pub fn draw_rail(&self, canvas: &mut Canvas) {
        for bar in rail() {
            let [x, y, w, h] = bar.map(|side| side as f32);
            canvas.rect(Rect::new(x, y, w, h), self.look.iron());
        }
    }
}

/// Перила городского балкончика: перекладина и прутья, место, ширина и высота.
fn rail() -> impl Iterator<Item = [i32; 4]> {
    let posts = (0..34).step_by(3).chain([33]);
    let posts = posts.map(|post| [post, 0, 1, 7]);
    [[0, 0, 34, 1]].into_iter().chain(posts)
}

/// Кисть фасада.
struct Painter<'a> {
    house: &'a House,
    look: &'a Look,
    atlas: &'a Atlas,
    sheet: Sheet,
}

impl Grid for Painter<'_> {
    fn block(&mut self, from: (i32, i32), to: (i32, i32), color: Rgba) {
        self.sheet.block(from, to, color);
    }
}

impl Painter<'_> {
    fn facade(&mut self) {
        let (house, look) = (self.house, self.look);
        if house.kind == Kind::Scout {
            self.burrow();
            return;
        }
        self.garden();
        if let Some(chimney) = &house.chimney {
            self.chimney(chimney);
        }
        for block in &house.blocks {
            if matches!(block.roof, Roof::Dome | Roof::Observatory) {
                self.dome(block);
            }
            match &look.cabin {
                Some(cabin) if block.wing && cabin.wing == Some(Wing::Greenhouse) => {
                    self.greenhouse(block);
                }
                cabin => {
                    self.shape(&wall(block), look.wall, Some(look.fabric));
                    if cabin.is_some() {
                        self.log_ends(block);
                    }
                }
            }
        }
        if look.season() == Some(Season::Alpine) {
            self.plinth();
        }
        for block in &house.blocks {
            self.roof(block);
        }
        self.front();
        self.surroundings();
    }

    /// Многоугольник с обводкой на тон темнее.
    fn shape(&mut self, points: &[Vec2], fill: Rgba, fabric: Option<Fabric>) {
        self.sheet.fabric = fabric.map(|fabric| self.fabric(fabric, fill));
        self.polygon(points, fill);
        self.sheet.fabric = None;
        self.outline(points, edge(fill));
    }

    fn outline(&mut self, points: &[Vec2], color: Rgba) {
        self.polyline(points, color);
        self.line(points[points.len() - 1], points[0], color, 1);
    }

    /// Фактура тайла в этом цвете.
    fn fabric(&self, fabric: Fabric, tint: Rgba) -> Image {
        let tile = match fabric {
            Fabric::Brick => id::SANDSTONE,
            Fabric::Plank | Fabric::Shingle => id::LOG,
            Fabric::Panel => id::STEEL,
            Fabric::Leaf => id::LEAVES,
            Fabric::Stalk => id::TREE,
            Fabric::Stone => id::STONE,
            Fabric::Logs => return logs(tint),
        };
        let slot = self.atlas.slot(tile, variant(0, 1, 0));
        let mut image = Image::from(&self.atlas.tiles[usize::from(slot)]);
        if fabric == Fabric::Shingle {
            image = image.turned();
        }
        material(&image, tint)
    }
}

/// Брёвна рядами по 8 точек: светлый верх, волокна и сучки, тёмный паз снизу.
pub(crate) fn logs(tint: Rgba) -> Image {
    const WIDTH: i32 = 48;
    let mut image = Image::new(WIDTH, 8);
    let rows = [
        tint.lightened(0.22),
        tint.lightened(0.08),
        tint,
        tint,
        tint.darkened(0.04),
        tint.darkened(0.1),
        tint.darkened(0.24),
        tint.darkened(0.46),
    ];
    for (y, color) in (0..).zip(rows) {
        for x in 0..WIDTH {
            image.set(x, y, color);
        }
    }
    for x in 0..WIDTH {
        if (x * 5 + 3) % 11 < 3 {
            image.set(x, 3, tint.darkened(0.12));
        }
        if (x * 7 + 1) % 13 < 2 {
            image.set(x, 4, tint.darkened(0.16));
        }
    }
    for x in [9, 31] {
        image.set(x, 3, tint.darkened(0.32));
        image.set(x + 1, 3, tint.darkened(0.2));
        image.set(x, 2, tint.lightened(0.1));
    }
    image
}

/// Свес крыши блока слева и справа.
fn overhang(house: &House, block: &Block) -> (f64, f64) {
    if house.is_town() {
        (4., 4.)
    } else if !block.wing {
        (16., 12.)
    } else if block.cols.0 == 0 {
        (10., 0.)
    } else {
        (0., 10.)
    }
}

/// Насколько карниз между этажами выступает за стену.
fn cornice(house: &House) -> f64 {
    if house.is_town() {
        2.
    } else {
        8.
    }
}

/// Линия ската со свесами: у двускатной крыши три точки, у односкатной две, у прочих её нет.
fn roof_line(house: &House, block: &Block) -> Vec<Vec2> {
    let wall = block.area();
    let [start, end, top] = [wall.x, wall.right(), wall.y].map(f64::from);
    let (left, right) = overhang(house, block);
    let rise = block.rise;
    let slope = rise / (end - start).max(1.);
    match block.roof {
        Roof::Gable | Roof::Steep => {
            let middle = (start + end) * 0.5;
            let slope = rise / (middle - start).max(1.);
            vec![
                Vec2::new(start - left, top + left * slope),
                Vec2::new(middle, top - rise),
                Vec2::new(end + right, top + right * slope),
            ]
        }
        Roof::ShedLeft => vec![
            Vec2::new(start - left, top - rise - left * slope),
            Vec2::new(end + right, top + right * slope),
        ],
        Roof::ShedRight => vec![
            Vec2::new(start - left, top + left * slope),
            Vec2::new(end + right, top - rise - right * slope),
        ],
        _ => Vec::new(),
    }
}

/// Стена блока вместе с фронтоном.
fn wall(block: &Block) -> Vec<Vec2> {
    let area = block.area();
    let [start, end, top, bottom] = [area.x, area.right(), area.y, area.bottom()].map(f64::from);
    let (mut left, mut right) = (top, top);
    let mut peak = None;
    match block.roof {
        Roof::Gable | Roof::Steep => {
            peak = Some(Vec2::new((start + end) * 0.5, top - block.rise));
        }
        Roof::ShedLeft => left -= block.rise,
        Roof::ShedRight => right -= block.rise,
        _ => (),
    }
    let mut points = vec![Vec2::new(start, bottom), Vec2::new(start, left)];
    points.extend(peak);
    points.extend([Vec2::new(end, right), Vec2::new(end, bottom)]);
    points
}

/// Рамка фасада со всем, что торчит: свесами, трубой, куполом, садом и кустом.
fn bounds(house: &House) -> Rect {
    if house.kind == Kind::Scout {
        return Rect::new(-28., -96., house.width() as f32 + 56., 100.);
    }
    let above = house.blocks.iter().map(|block| {
        let up = match block.roof {
            Roof::Dome | Roof::Observatory => block.width() * 0.5 + 30.,
            _ => block.rise + 24.,
        };
        f64::from(block.area().y) - up
    });
    let chimney = house.chimney.iter().map(|chimney| chimney.top - 12.);
    let mut top = above.chain(chimney).fold(-60., f64::min);
    if house.kind == Kind::Hall {
        top -= 24.; // Флажок над шпилем.
    }
    let top = f64::from(crate::math::floor(top));
    let (left, right) = house.footprint();
    let side = |col: i32| f64::from(col * 16);
    let (left, right) = (side(left - 1) - 8., side(right + 1) + 8.);
    let [x, y, w, h] = [left, top, right - left, 6. - top].map(|side| side as f32);
    Rect::new(x, y, w, h)
}
