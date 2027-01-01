//! Атлас: края по сидам в разрезе до строительства и миры игрока. Клетка — один пиксель кадра.
mod chooser;
mod favorites;
pub(crate) use favorites::Order;
pub(crate) mod hearth;
pub(crate) mod history;
mod lights;
pub(crate) use lights::Lights;
pub(crate) mod marks;
pub(crate) mod parcel;
mod preview;
mod start;
pub(crate) use start::Start;
pub(crate) mod workshop;

use crate::render::{blend, Canvas};
use crate::{
    hearth::Server,
    title::{GOLD, INK, MINT, TEXT},
    tr::Lang,
    worlds, HEIGHT, WIDTH,
};
use mur_glitch_core::{
    catalog::{Catalog, Rgba, Tile},
    sky::Dome,
    terrain::{self, tile, Biome, Terrain},
    world::{GameWorld, Player},
};
use preview::Preview;
use std::{borrow::Cow, path::PathBuf};

const TOP: usize = (HEIGHT - terrain::HEIGHT) / 2;
pub(crate) const PLAY: (i32, i32, i32, i32) = (230, 297, 180, 44);
/// У нового мира включаем ярмарку, у записанного ставим звёздочку.
const CHOICE: (i32, i32, i32, i32) = (418, 297, 98, 44);
/// А по другую сторону от «Играть» у нового мира выбирают, одна ли жизнь у котика.
const LIFE: (i32, i32, i32, i32) = (124, 297, 98, 44);

pub(super) fn key_area(x: i32, y: i32) -> crate::title::Rect {
    (x - 22, y - 22, 44, 44)
}

pub(super) fn on_key(x: i32, y: i32, bx: i32, by: i32) -> bool {
    lights::holds(key_area(bx, by), (x, y))
}

pub(crate) fn on_choice(x: i32, y: i32) -> bool {
    lights::holds(CHOICE, (x, y))
}

pub(crate) fn on_life(x: i32, y: i32) -> bool {
    lights::holds(LIFE, (x, y))
}

/// Действие рядом со «Знаками» зависит от страницы атласа.
const FOG_OR_COPIES: [i32; 4] = [414, 36, 84, 46];

/// Мышь в координатах страницы. На телефоне и с геймпадом
/// подсветка не остаётся на месте последнего касания.
#[derive(Clone, Copy)]
pub(crate) struct Pointer<'a> {
    at: Option<(i32, i32)>,
    lights: &'a Lights,
}

impl crate::App {
    pub(crate) fn atlas_pointer(&self) -> Pointer<'_> {
        let (left, top) = self.frame.stage();
        let has_mouse = self.device == crate::Device::Keys;
        Pointer {
            at: has_mouse.then_some((self.cursor.0 - left, self.cursor.1 - top)),
            lights: &self.lights,
        }
    }
}

/// Отметки на карте мира игрока: неразведанная клетка, постройка и сам герой.
const FOG: u8 = 255;
const BUILT: u8 = 254;
const HERO: u8 = 253;

pub(crate) enum Page {
    /// Мир по сиду, ещё без жителей и вещей, и лупа тумана.
    New(Map, Option<Preview>),
    Own(Own),
}

/// Карта мира в разрезе и чем её красить.
pub(crate) struct Map {
    pub start: Start,
    pub land: Terrain,
    /// Цвет клетки по её номеру. У мира с файлом свои блоки, и цвет им дал автор.
    inks: Box<[u32; 256]>,
    /// Небо: верх и горизонт.
    sky: [u32; 2],
}

impl Map {
    fn new(start: Start, land: Terrain, catalog: &Catalog, dome: Option<Dome>) -> Self {
        let horizon = match land.biome {
            Biome::Snow | Biome::Mountains => 0xc3e6ff,
            Biome::Mushroom | Biome::City => 0xffa4c9,
            Biome::Hell => 0xfd7956,
            _ => 0xffbe87,
        };
        let sky = dome.map_or([0x694e8d, horizon], |dome| dome.hours[0].map(ink));
        let inks = std::array::from_fn(|id| {
            let id = id as u8;
            material(id).unwrap_or_else(|| ink(catalog.tile(Tile(id)).color))
        });
        Self {
            start,
            land,
            inks: inks.into(),
            sky,
        }
    }
}

/// Мир игрока.
pub(crate) struct Own {
    /// Номер файла по времени записи и его место среди страниц атласа.
    pub number: usize,
    pub place: usize,
    marked: bool,
    name: String,
    /// Мир без своего названия зовётся по месту, где стоит котик: «Мурград», «Звезда «Мур-ви-лу»».
    is_place: bool,
    day: i64,
    /// У котика здесь одна жизнь.
    one_life: bool,
    copies: usize,
    /// Дверь в него открыта: мир держит сервер, и здесь он такой, каким тот записал его последний раз.
    is_open: bool,
    /// Сохранение версии на Godot, в эту ещё не играли.
    godot: bool,
    /// Карта или почему мир не открылся.
    map: Result<Map, &'static str>,
}

impl Own {
    /// Как мир зовут на экране. Место переводим, а название, которое дал игрок, — нет.
    fn title(&self, lang: Lang) -> Cow<'_, str> {
        if self.is_place {
            lang.shown(&self.name)
        } else {
            self.name.as_str().into()
        }
    }
}

/// Где стоит котик: в краю Мурры, в саду, в новом мире или на звезде, которой дали имя.
fn whereabouts(world: &GameWorld) -> String {
    if world.is_cradle() {
        return "Новый мир".into();
    }
    match world.star_name() {
        Some(star) => format!("Звезда «{}»", star.title()),
        None => Start::of(world).key(),
    }
}

impl Page {
    pub fn new(seed: i64, start: impl Into<Start>) -> Self {
        Self::New(start.into().map(seed), None)
    }

    /// Мир игрока под номером `number` в списке.
    pub fn own(
        files: &[PathBuf],
        order: &Order,
        number: usize,
        player: Player,
        server: &Server,
    ) -> Self {
        let (place, marked) = order.find(number);
        let is_open = server.keeps(&files[number]);
        Self::Own(match worlds::open(&server.latest(&files[number]), player) {
            Ok(world) => Own {
                place,
                marked,
                number,
                name: match world.title.as_str() {
                    "" => whereabouts(&world),
                    title => title.to_owned(),
                },
                // Название от автора файла переводим вместе с остальными его словами.
                is_place: world.title.is_empty() || world.host_title() == Some(&world.title),
                day: world.clock.day,
                one_life: world.one_life().is_some(),
                copies: match is_open {
                    // Вернуть прежний день мог бы только сервер, а он сейчас играет.
                    true => 0,
                    false => worlds::history::count(&files[number]),
                },
                is_open,
                godot: !worlds::is_own(&files[number]),
                map: Ok(sketch(&world)),
            },
            Err(why) => Own {
                place,
                marked,
                number,
                name: worlds::name(&files[number]),
                is_place: false,
                day: 0,
                one_life: false,
                copies: 0,
                is_open,
                godot: !worlds::is_own(&files[number]),
                map: Err(why),
            },
        })
    }

    pub(crate) fn map(&self) -> Result<&Map, &'static str> {
        match self {
            Self::New(map, _) => Ok(map),
            Self::Own(own) => own.map.as_ref().map_err(|why| *why),
        }
    }

    pub fn summary(&self) -> String {
        let place = match self.map() {
            Ok(map) => format!("seed={} biome={}", map.land.seed, map.start.number()),
            Err(why) => why.to_owned(),
        };
        match self {
            Self::New(..) => place,
            Self::Own(own) => format!("own={} day={} {place}", own.place, own.day),
        }
    }
}

/// Карта мира игрока. Где он ещё не был, темно.
fn sketch(world: &GameWorld) -> Map {
    let mut tiles: Box<[u8]> = world.cells.tiles().into();
    let mut mark = |x: i32, y: i32, id| {
        let inside =
            (0..terrain::WIDTH as i32).contains(&x) && (0..terrain::HEIGHT as i32).contains(&y);
        if inside {
            tiles[y as usize * terrain::WIDTH + x as usize] = id;
        }
    };
    for building in &world.buildings {
        mark(building.cell.x, building.cell.y, BUILT);
    }
    if !world.is_workshop() {
        for (i, &seen) in world.explored.iter().enumerate() {
            if seen == 0 {
                mark(
                    (i % terrain::WIDTH) as i32,
                    (i / terrain::WIDTH) as i32,
                    FOG,
                );
            }
        }
    }
    let (x, y) = (
        world.hero.position.x as i32 / 16,
        world.hero.position.y as i32 / 16,
    );
    for (dx, dy) in [(0, -1), (-1, 0), (0, 0), (1, 0), (0, 1)] {
        mark(x + dx, y + dy, HERO);
    }
    let ground = Terrain {
        seed: world.land.seed,
        biome: world.land.biome,
        tiles,
        surface: world.land.surface,
        tree_spots: Vec::new(),
        rng_state: 0,
    };
    Map::new(Start::of(world), ground, &world.catalog, world.land.dome)
}

/// Ряд мира под точкой кадра, если она на карте.
pub(crate) fn row_at(y: i32) -> Option<i32> {
    let row = y - TOP as i32;
    (0..terrain::HEIGHT as i32).contains(&row).then_some(row)
}

/// Название края.
pub(crate) fn name(biome: Biome) -> &'static str {
    match biome {
        Biome::Meadow => "МУРГРАД",
        Biome::Snow => "СНЕГ",
        Biome::Mushroom => "ГРИБНОЙ ЛЕС",
        Biome::City => "ГОРОД КОТИКОВ",
        Biome::Mountains => "ГОРЫ",
        Biome::Hell => "АДСКИЙ КРАЙ",
        Biome::Forest => "ЁЛОЧНЫЙ ЛЕС",
        Biome::Bones => "КОСТЯНОЙ КРАЙ",
    }
}

pub(crate) use chooser::{draw, Rules};

fn material(id: u8) -> Option<u32> {
    Some(match id {
        tile::DIRT => 0xb96c54,
        tile::SAND => 0xf2cd85,
        tile::SANDSTONE => 0xc58a72,
        tile::COPPER_ORE => 0xff9958,
        tile::IRON_ORE => 0xe3e5ff,
        tile::CRYSTAL_ORE => 0x75ffd9,
        tile::COAL_ORE => 0x080514,
        tile::SCRAP_ORE => 0xd693ec,
        tile::WATER => 0x44bafa,
        tile::LAVA => 0xff495d,
        tile::BEDROCK => 0x312944,
        tile::MOSS => 0x9edb77,
        tile::SULFUR_ORE => 0xffe157,
        tile::FOSSIL => 0xffe8be,
        tile::OBSIDIAN => 0x432157,
        FOG => 0x0d0915,
        BUILT => MINT,
        HERO => GOLD,
        _ => return None,
    })
}

pub(crate) fn ink(color: Rgba) -> u32 {
    let part = |share: f32| (share * 255.).round() as u32;
    part(color.r) << 16 | part(color.g) << 8 | part(color.b)
}

impl Canvas<'_> {
    /// Значок края или сада, 7 × 7 клеток по `n` точек.
    pub(crate) fn emblem(&mut self, x: i32, y: i32, n: i32, start: impl Into<Start>) {
        let (color, mark) = start.into().emblem();
        for (j, row) in (0..).zip(mark.split(' ')) {
            for (i, ch) in (0..).zip(row.bytes()) {
                let color = match ch {
                    b'#' => color,
                    b'+' => blend(color, INK, 96),
                    b'*' => TEXT,
                    _ => continue,
                };
                self.rect(x + i * n, y + j * n, n, n, color);
            }
        }
    }

    fn map(&mut self, map: &Map) {
        let Map {
            land: map,
            inks,
            sky: [zenith, horizon],
            ..
        } = map;
        let (accent, _) = Start::from(map.biome).emblem();
        const { assert!(WIDTH == terrain::WIDTH) };
        let (rows, rest) = map.tiles.as_chunks::<WIDTH>();
        debug_assert!(rest.is_empty() && rows.len() == terrain::HEIGHT);
        for (y, row) in rows.iter().enumerate() {
            let line = self.row((TOP + y) as i32);
            let sky = blend(*zenith, *horizon, y as i32 * 5);
            let stone = blend(0x73658a, 0x44385f, y as i32 * 3 / 2);
            for (x, &id) in row.iter().enumerate() {
                let color = match id {
                    tile::AIR if y < map.surface[x] as usize => sky,
                    tile::AIR => 0x1d152c,
                    tile::STONE => stone,
                    tile::GRASS => accent,
                    _ => inks[usize::from(id)],
                };
                line[x] = 0xff000000 | color;
            }
        }
        // Только метки будущих деревьев в свободном воздухе. Породу и воду не закрываем.
        for &col in &map.tree_spots {
            let x = col as usize;
            let y = map.surface[x] as usize;
            for (dx, dy) in [(0, 1), (0, 2), (-1, 3), (1, 3)] {
                let u = x as i32 + dx;
                if (0..WIDTH as i32).contains(&u)
                    && y >= dy
                    && map.tiles[(y - dy) * WIDTH + u as usize] == tile::AIR
                {
                    self.rect(u, (TOP + y - dy) as i32, 1, 1, 0x28675f);
                }
            }
        }
    }
}
