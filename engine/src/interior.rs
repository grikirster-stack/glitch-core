//! Домик изнутри: обои, полы, лесенка с люками, дверь и мебель, а поверх — всё, что шевелится
//! (scripts/entities/house_interior.gd). Где что стоит, знает [`Room`].
//!
//! Место на рисунке считаем от левого края карты и от пола первого этажа, вверх — минус.

mod cards;
mod live;
mod things;
mod trim;

use crate::{
    canvas::{Canvas, Rect},
    catalog::Rgba,
    houses::{logs, Inside},
    machines::Album,
    math::Vec2,
    pixels::{Grid, Image, Sheet},
    room::{Fixture, Room, Shop, Spot, Thing, STOREY},
    terrain::Biome,
    world::{Clock, Errand, STEP},
    worldgen::house::{House, Kind},
};
use alloc::{rc::Rc, vec::Vec};
use core::f64::consts::{PI, TAU};
use trim::Trim;

const fn c(rgb: u32) -> Rgba {
    Rgba::opaque(rgb)
}

const OUT: Rgba = c(0x2A1E24);
const WOOD: Rgba = c(0xB08258);
const WOOD_D: Rgba = c(0x8E623E);
const WOOD_DD: Rgba = c(0x6A4030);
const GLOW: Rgba = c(0xFFF27A);
/// Жар в трещинах базальта.
const CRACK: Rgba = c(0xFF9A5C);
/// Обои жилых этажей городского дома, по кругу.
const TONES: [Rgba; 3] = [c(0xFFD8A8), c(0xBFE8D0), c(0xD8C8F0)];

/// Сторона клетки и высота комнаты.
const SIDE: i32 = 16;
const HIGH: i32 = (STOREY - 1) * SIDE;

/// Чем вещь отзывается на лапу.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
enum Answer {
    Bubbles,
    Chime,
    /// Жёлтый огонёк летит вверх.
    Dot,
    Drops,
    /// Вентилятор разогнался.
    Fan,
    /// Флагом помахали.
    Flag,
    /// Заводная мышка бегает по прилавку.
    Mouse,
    Puff,
    Sparkle,
    Sparks,
    Stamp,
    /// Клубок катится.
    Yarn,
    Zzz,
}

/// Отклик вещи: где он и сколько ещё секунд виден.
#[derive(Clone, Copy, Debug)]
struct Effect {
    answer: Answer,
    at: Vec2,
    left: f64,
}

/// Домик, готовый к показу: стены и мебель запечены, остальное рисуется каждый кадр.
pub struct Home {
    picture: Rc<Image>,
    corner: Vec2,
    room: Room,
    look: Inside,
    scenery: Vec<trim::Strip>,
    biome: Biome,
    /// Чей это дом: у Бабушки Мурлыки клубок красный.
    kind: Kind,
    /// Сколько секунд котик в гостях.
    pub time: f64,
    effects: Vec<Effect>,
    /// Цветы политы.
    blooms: bool,
    /// Под подушку уже заглянули.
    found: bool,
}

impl Home {
    pub fn new(house: &House, biome: Biome, room: &Room) -> Self {
        let look = Inside::new(house, biome);
        let trim = Trim::new(&look);
        let Sheet { image, corner, .. } = bake(house, biome, room, &look, &trim);
        Self {
            picture: Rc::new(image),
            corner: Vec2::new(corner.0.into(), corner.1.into()),
            room: room.clone(),
            look,
            scenery: trim.view(biome),
            biome,
            kind: house.kind,
            time: 0.0,
            effects: Vec::new(),
            blooms: false,
            found: false,
        }
    }

    pub fn step(&mut self) {
        self.time += STEP;
        self.effects.retain_mut(|effect| {
            effect.left -= STEP;
            effect.left > 0.0
        });
    }

    /// Вещь тронули. `works` — вышло ли: уснул ли котик на лежанке и были ли под подушкой рыбки.
    /// Остальные вещи отзываются всегда.
    pub fn touch(&mut self, thing: &Thing, works: bool) {
        let works = match thing.kind {
            Fixture::Bed => works,
            Fixture::Secret => works && !self.found,
            _ => true,
        };
        self.blooms |= thing.kind == Fixture::Pots;
        self.found |= thing.kind == Fixture::Secret;
        let answer = answer(thing.kind).filter(|_| works);
        if let Some((answer, (right, up), left)) = answer {
            let at = self.room.middle(thing).offset(right, -up);
            self.effects.push(Effect { answer, at, left });
        }
    }

    /// Начало координат холста — угол комнаты. `errand` — о чём сегодня просит город.
    pub fn draw(&self, canvas: &mut Canvas, clock: &Clock, errand: Option<Errand>, album: &Album) {
        canvas.picture(&self.picture, self.corner, Rgba::WHITE);
        self.draw_live(canvas, clock);
        self.draw_cards(canvas, clock.day, album);
        if let Some(errand) = errand {
            self.draw_errand(canvas, errand, album);
        }
    }
}

/// Чем вещь отвечает, насколько это правее и выше её середины и сколько секунд видно.
fn answer(thing: Fixture) -> Option<(Answer, (f64, f64), f64)> {
    let above = |answer, up: f64, seconds: f64| (answer, (0.0, up), seconds);
    Some(match thing {
        Fixture::Counter(Shop::Toys) => above(Answer::Mouse, 0.0, 1.6),
        Fixture::Counter(_) | Fixture::Crates => above(Answer::Sparkle, 44.0, 0.8),
        Fixture::Bed => above(Answer::Zzz, 14.0, 2.0),
        Fixture::Secret => above(Answer::Sparkle, 10.0, 1.4),
        Fixture::Shelf | Fixture::Board => above(Answer::Dot, 30.0, 1.2),
        Fixture::Yarn => above(Answer::Yarn, 0.0, 1.6),
        Fixture::Anvil => above(Answer::Sparks, 12.0, 0.7),
        Fixture::Forge => above(Answer::Sparks, 16.0, 0.5),
        Fixture::Stove => above(Answer::Sparks, 14.0, 0.5),
        Fixture::Oven => above(Answer::Sparks, 14.0, 0.6),
        Fixture::Pots => above(Answer::Drops, 20.0, 1.0),
        Fixture::Barrel => above(Answer::Drops, 26.0, 0.8),
        Fixture::Console => above(Answer::Dot, 18.0, 1.0),
        Fixture::Telescope => above(Answer::Dot, 26.0, 1.0),
        Fixture::Globe => above(Answer::Dot, 16.0, 1.2),
        Fixture::Safe => above(Answer::Dot, 10.0, 1.0),
        Fixture::ToyShelf => above(Answer::Dot, 34.0, 1.0),
        Fixture::Fan => above(Answer::Fan, 0.0, 3.0),
        Fixture::Glowcaps => above(Answer::Sparkle, 8.0, 1.0),
        Fixture::Teller => above(Answer::Sparkle, 22.0, 1.0),
        Fixture::Coins => above(Answer::Sparkle, 14.0, 1.0),
        Fixture::Aquarium => above(Answer::Bubbles, 14.0, 1.6),
        Fixture::Flour => above(Answer::Puff, 16.0, 0.9),
        Fixture::Desk => (Answer::Stamp, (-9.0, 15.0), 1.2),
        Fixture::Flagpole => above(Answer::Flag, 0.0, 2.0),
        Fixture::Gears => above(Answer::Chime, 30.0, 1.4),
        _ => return None,
    })
}

// ---------------------------------------------------------------------- СТЕНЫ

fn bake(house: &House, biome: Biome, room: &Room, look: &Inside, trim: &Trim) -> Sheet {
    let mut sheet = Sheet::new(Rect::new(
        -4.0,
        ((1 - room.rows) * SIDE - 4) as f32,
        (room.columns * SIDE + 8) as f32,
        (room.rows * SIDE + 8) as f32,
    ));
    for (floor, &(from, to)) in (0..).zip(&room.spans) {
        let ground = Room::slab(floor) * SIDE;
        let (corner, wide) = ((from * SIDE, ground - HIGH), (to - from) * SIDE);
        if look.bar.is_some() {
            // Сруб: те же брёвна, что снаружи, но светлее.
            let tint = look.wall.lightened(0.2);
            sheet.fabric = Some(logs(tint));
            sheet.bars(corner, &[(0, 0, wide, HIGH, tint)]);
            sheet.fabric = None;
        } else if let Some(stone) = stone(biome) {
            native_wall(&mut sheet, biome, stone, corner, wide);
        } else {
            let is_top = floor as usize == room.spans.len() - 1;
            wallpaper(&mut sheet, house, look, (floor, is_top), corner, wide);
        }
        for column in from..to {
            trim.tile(&mut sheet, "[PANEL]", column * SIDE, corner.1);
        }
        let lamps = [from + 1, to - 2];
        let count = if to - from < 6 { 1 } else { 2 };
        for &column in &lamps[..count] {
            if room.ladder == Some(column) || (floor == 0 && room.door == column) {
                continue;
            }
            let x = (column * SIDE) as f32;
            let window = room.windows.iter().any(|wr| {
                wr.y == (corner.1 + 12) as f32
                    && x + 1.0 < wr.right() + 4.0
                    && x + 15.0 > wr.x - 4.0
            });
            if !window {
                trim.tile(&mut sheet, "[LAMP]", column * SIDE + 3, corner.1);
            }
        }
    }
    if biome == Biome::Snow {
        fur_rug(&mut sheet, room.columns * SIDE / 2 - 18);
    }
    masonry(&mut sheet, room, trim);
    let window = if look.bar.is_some() {
        "[ARCH_WINDOW]"
    } else {
        "[WINDOW]"
    };
    for wr in &room.windows {
        trim.tile(&mut sheet, window, wr.x as i32 - 3, wr.y as i32 - 7);
    }
    for (floor, &(from, to)) in (0..).zip(&room.spans) {
        let corner = (from * SIDE - 1, Room::slab(floor) * SIDE - HIGH - 1);
        border(&mut sheet, corner, ((to - from) * SIDE + 2, HIGH + 2), 2);
    }
    if let Some((from, to)) = room.store {
        let x = if from == 1 { to } else { from } * SIDE;
        arch(&mut sheet, x);
        trim.tile(&mut sheet, "[ARCH]", x - 8, -HIGH);
    }
    if let Some(ladder) = room.ladder {
        rungs(&mut sheet, ladder * SIDE, room.spans.len() as i32, trim);
    }
    let door = room.door * SIDE;
    trim.tile(&mut sheet, "[DOOR]", door - 7, -52);
    trim.tile(&mut sheet, badge(house), door + 1, -HIGH);
    for thing in &room.things {
        things::paint(&mut sheet, thing, room, trim);
    }
    sheet
}

/// Тёмная рамка в `thick` точек внутри прямоугольника.
fn border(sheet: &mut Sheet, corner: (i32, i32), (wide, tall): (i32, i32), thick: i32) {
    let (right, bottom) = (wide - thick, tall - thick);
    let between = tall - 2 * thick;
    let bars = [
        (0, 0, wide, thick, OUT),
        (0, bottom, wide, thick, OUT),
        (0, thick, thick, between, OUT),
        (right, thick, thick, between, OUT),
    ];
    sheet.bars(corner, &bars);
}

/// Обои с полосками. Жилые этажи городского дома — каждый в свой тон, а комната часов в башне
/// ратуши — голая кладка.
fn wallpaper(
    sheet: &mut Sheet,
    house: &House,
    look: &Inside,
    (floor, is_top): (i32, bool),
    corner: (i32, i32),
    wide: i32,
) {
    let paper = look.wall.lightened(0.35);
    let (tone, line) = if floor > 0 && house.is_town() {
        let tone = if house.kind == Kind::Hall && is_top {
            look.wall.lightened(0.12)
        } else {
            paper.lerp(TONES[(floor - 1) as usize % TONES.len()], 0.35)
        };
        (tone, tone.darkened(0.08))
    } else {
        (paper, look.wall.lightened(0.18))
    };
    sheet.bars(corner, &[(0, 0, wide, HIGH, tone)]);
    for x in (4..wide - 2).step_by(10) {
        sheet.bars(corner, &[(x, 2, 2, HIGH - 8, line)]);
    }
}

/// Стена и швы на ней там, где обоев не клеят.
fn stone(biome: Biome) -> Option<(Rgba, Rgba)> {
    Some(match biome {
        Biome::Snow => (c(0xC08A5A), c(0x8E5E3A)),
        Biome::Mountains => (c(0xA8A6B0), c(0x7E7C88)),
        Biome::Hell => (c(0x5A3A40), c(0x3A2228)),
        Biome::Mushroom => (c(0xE6D6F2), c(0xC8B0E0)),
        Biome::Forest => (c(0xB48A5E), c(0x82603E)),
        Biome::Bones => (c(0xD8B88A), c(0xAE8A5C)),
        Biome::Meadow | Biome::City => return None,
    })
}

/// Брёвна, каменная кладка, базальт с огненными трещинками или обои в пятнышках.
fn native_wall(
    sheet: &mut Sheet,
    biome: Biome,
    (base, line): (Rgba, Rgba),
    corner: (i32, i32),
    wide: i32,
) {
    sheet.bars(corner, &[(0, 0, wide, HIGH, base)]);
    match biome {
        Biome::Snow | Biome::Forest => {
            for y in (7..HIGH).step_by(8) {
                let log = [
                    (0, y, wide, 1, line),
                    (0, y - 6, wide, 1, base.lightened(0.12)),
                ];
                sheet.bars(corner, &log);
            }
        }
        Biome::Mushroom => {
            for (k, x) in (0..).zip((6..wide - 4).step_by(13)) {
                sheet.bars(corner, &[(x, 8 + k * 11 % 36, 3, 2, line)]);
            }
        }
        _ => {
            for (row, y) in (0..).zip((0..HIGH).step_by(8)) {
                sheet.bars(corner, &[(0, y, wide, 1, line)]);
                for x in (row % 2 * 8..wide).step_by(16) {
                    sheet.bars(corner, &[(x, y, 1, 8, line)]);
                }
            }
        }
    }
    if biome == Biome::Hell {
        for (k, x) in (0..).zip((10..wide - 8).step_by(37)) {
            let y = 10 + k * 13 % 30;
            sheet.bars(corner, &[(x, y, 3, 1, CRACK), (x + 2, y + 1, 1, 3, CRACK)]);
        }
    }
}

/// Белая шкура на полу избы.
fn fur_rug(sheet: &mut Sheet, x: i32) {
    const FUR: Rgba = c(0xF2EEE8);
    sheet.bars((x, 0), &[(0, -3, 36, 3, FUR), (2, -4, 32, 1, FUR)]);
    sheet.bars((x, 0), &[5, 13, 21, 29].map(|x| (x, -3, 3, 1, c(0xB8B4B0))));
}

/// Крыша, столбы и основание снаружи, настил и балки внутри.
fn masonry(sheet: &mut Sheet, room: &Room, trim: &Trim) {
    // У пустоты над крышей стена наружная, даже если она под комнатой башни.
    let outside = |column: i32, row: i32| {
        let mut around = (-1..=1).flat_map(|down| (-1..=1).map(move |right| (right, down)));
        around.any(|(right, down)| room.spot(column + right, row + down) == Spot::Void)
    };
    for row in 1 - room.rows..=0 {
        for column in 0..room.columns {
            if room.spot(column, row) != Spot::Wall {
                continue;
            }
            let edge = row == 1 - room.rows || column == 0 || column == room.columns - 1;
            let tile = if !edge && !outside(column, row) {
                if column % 2 == 0 {
                    "[FLOOR]"
                } else {
                    "[JOIST]"
                }
            } else if row == 1 - room.rows {
                if column == 0 || room.spot(column - 1, row) == Spot::Void {
                    "[LEFT_CAP]"
                } else if column == room.columns - 1 || room.spot(column + 1, row) == Spot::Void {
                    "[RIGHT_CAP]"
                } else {
                    "[ROOF]"
                }
            } else if row == 0 {
                "[BASE]"
            } else {
                "[POST]"
            };
            trim.tile(sheet, tile, column * SIDE, row * SIDE);
        }
    }
}

/// Арка в кладовку.
fn arch(sheet: &mut Sheet, x: i32) {
    sheet.bars((x, 0), &[(-3, -44, 6, 44, WOOD_D)]);
    border(sheet, (x - 3, -44), (6, 44), 1);
    let top = Vec2::new(x.into(), -44.0);
    sheet.arc(top, 10.0, (PI, TAU), 10, WOOD_D, 3);
    sheet.bars((x, 0), &[(-6, -64, 12, 6, WOOD_D)]);
}

/// Лесенка: с каждого этажа, кроме верхнего, — ступеньки до люка над ним.
fn rungs(sheet: &mut Sheet, x: i32, storeys: i32, trim: &Trim) {
    for floor in 1..storeys {
        let top = Room::slab(floor) * SIDE;
        for k in 1..STOREY {
            trim.tile(sheet, "[RUNG]", x, top + k * SIDE);
        }
        trim.tile(sheet, "[HATCH]", x, top - 2);
    }
}

/// Вывеска над дверью. В городе номер навеса соответствует VillageHouse.SHOP_TRADES.
fn badge(house: &House) -> &'static str {
    match house.kind {
        Kind::Elder => "[ELDER]",
        Kind::Smith => "[SMITH]",
        Kind::Hero => "[HERO]",
        Kind::Garden => "[GARDEN]",
        Kind::Alien => "[ALIEN]",
        Kind::Scout => "[SCOUT]",
        Kind::Stars => "[STARS]",
        Kind::Hall => "[HALL]",
        Kind::Bakery => "[BAKERY]",
        Kind::Town => match house.awning {
            Some(0) => "[FISH]",
            Some(1) => "[GREEN]",
            Some(2) => "[BANK]",
            Some(3) => "[TOYS]",
            _ => "[HOME]",
        },
    }
}
