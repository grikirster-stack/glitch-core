//! Атлас: края по сидам в разрезе до строительства и миры игрока. Клетка — один пиксель кадра.
pub(crate) mod marks;
mod preview;
pub(crate) mod workshop;

use crate::render::{blend, Canvas};
use crate::{text, worlds, HEIGHT, WIDTH};
use mur_glitch_core::{
    catalog::{Catalog, Rgba, Tile},
    terrain::{self, tile, Biome, Terrain},
    world::{GameWorld, Player},
};
use preview::Preview;
use std::path::PathBuf;

const TOP: usize = (HEIGHT - terrain::HEIGHT) / 2;
const INK: u32 = 0x221b36;
const IVORY: u32 = 0xfff4d0;
const GOLD: u32 = 0xffc767;
const MINT: u32 = 0x76f1cf;

/// Отметки на карте мира игрока: неразведанная клетка, постройка и сам герой.
const FOG: u8 = 255;
const BUILT: u8 = 254;
const HERO: u8 = 253;

pub(crate) enum Page {
    /// Край по сиду, ещё без домов и построек.
    New(Terrain, Option<Preview>),
    Own(Own),
}

/// Мир игрока.
pub(crate) struct Own {
    /// Место в списке.
    pub number: usize,
    name: String,
    day: i64,
    /// Сохранение версии на Godot, в эту ещё не играли.
    godot: bool,
    /// Карта или почему мир не открылся.
    map: Result<Terrain, &'static str>,
}

impl Page {
    pub fn new(seed: i64, biome: Biome) -> Self {
        Self::New(Terrain::generate(seed, biome), None)
    }

    /// Мир игрока под номером `number` в списке.
    pub fn own(files: &[PathBuf], number: usize, player: Player) -> Self {
        Self::Own(match worlds::open(&files[number], player) {
            Ok(world) => Own {
                number,
                name: match world.title.as_str() {
                    "" => look(world.land.biome).0.to_owned(),
                    title => title.to_owned(),
                },
                day: world.clock.day,
                godot: !worlds::is_own(&files[number]),
                map: Ok(sketch(&world)),
            },
            Err(why) => Own {
                number,
                name: worlds::name(&files[number]),
                day: 0,
                godot: !worlds::is_own(&files[number]),
                map: Err(why),
            },
        })
    }

    fn map(&self) -> Result<&Terrain, &'static str> {
        match self {
            Self::New(map, _) => Ok(map),
            Self::Own(own) => own.map.as_ref().map_err(|why| *why),
        }
    }

    pub fn summary(&self) -> String {
        let place = match self.map() {
            Ok(map) => format!("seed={} biome={}", map.seed, map.biome as usize),
            Err(why) => why.to_owned(),
        };
        match self {
            Self::New(..) => place,
            Self::Own(own) => format!("own={} day={} {place}", own.number, own.day),
        }
    }
}

/// Карта мира игрока. Где он ещё не был, темно.
fn sketch(world: &GameWorld) -> Terrain {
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
    Terrain {
        seed: world.land.seed,
        biome: world.land.biome,
        tiles,
        surface: world.land.surface,
        tree_spots: Vec::new(),
        rng_state: 0,
    }
}

/// Ряд мира под точкой кадра, если она на карте.
pub(crate) fn row_at(y: i32) -> Option<i32> {
    let row = y - TOP as i32;
    (0..terrain::HEIGHT as i32).contains(&row).then_some(row)
}

/// Название, цвет и значок края с карты котолёта (Biomes.COLORS и Biomes.MARKS).
#[rustfmt::skip]
fn look(biome: Biome) -> (&'static str, u32, &'static str) {
    match biome {
        Biome::Meadow    => ("МУРГРАД",       0x7ed957, "..###.. .#####. ####### .#####. ..###.. ...+... ..+++.."),
        Biome::Snow      => ("СНЕГ",          0xe8f4ff, "...#... .#.#.#. ..###.. ####### ..###.. .#.#.#. ...#..."),
        Biome::Mushroom  => ("ГРИБНОЙ ЛЕС",   0xc78cf0, "..###.. .#*###. #*##### ####### ..+++.. ..+++.. ..+++.."),
        Biome::City      => ("ГОРОД КОТИКОВ", 0xf2b866, "...#... ..###.. .#####. ####### .#+#+#. .#####. .##+##."),
        Biome::Mountains => ("ГОРЫ",          0x9aa4b4, "....... ..*.... .*#*... .###.*. #####*# ####### #######"),
        Biome::Hell      => ("АДСКИЙ КРАЙ",   0xf0603a, "...#... ..##... ..###.# .#####. ##*#### #**###. .#####."),
        Biome::Forest    => ("ЁЛОЧНЫЙ ЛЕС",   0x3e8a5a, "...#... ..###.. .#*###. ..###.. .#*###. ####### ...+..."),
        Biome::Bones     => ("КОСТЯНОЙ КРАЙ", 0xe2b878, "##..... #*#.... .###... ..###.. ...###. ....#*# .....##"),
    }
}

/// Название края.
pub(crate) fn name(biome: Biome) -> &'static str {
    look(biome).0
}

/// `count` — сколько у игрока своих миров, `refusal` — почему не открылся файл, который
/// он принёс, `phone` — экран в руках, `gamepad` — листают геймпадом.
pub(crate) fn draw(
    c: &mut Canvas,
    page: &Page,
    count: usize,
    refusal: Option<&str>,
    (phone, gamepad): (bool, bool),
) {
    for y in 0..TOP {
        let sky = blend(INK, 0x694e8d, (y * 256 / TOP) as i32);
        c.rect(0, y as i32, WIDTH as i32, 1, sky);
    }
    for i in 0..53 {
        let x = (i * 163 + 89) % 640;
        let y = (i * i * 11 + i * 47 + 13) % 85;
        c.rect(x, y, 1, 1, 0x966b9a);
    }
    for (x, y) in [(12, 24), (72, 70), (275, 20), (461, 51), (495, 14)] {
        c.spark(x, y, 0xeaabd1);
    }
    let call = if gamepad {
        "A - ИГРАТЬ"
    } else {
        "КОСНИСЬ КАРТЫ"
    };
    c.header(page, count, call);
    c.rect(0, 270, 640, 90, INK);
    c.rect(0, 270, 640, 2, 0x815b83);
    match page.map() {
        Ok(map) => c.map(map),
        Err(why) => {
            c.rect(
                0,
                TOP as i32,
                WIDTH as i32,
                terrain::HEIGHT as i32,
                0x1d152c,
            );
            let x = (WIDTH as i32 - text::width(why, 2)) / 2;
            c.label(x, HEIGHT as i32 / 2 - 7, 2, why, GOLD);
        }
    }
    if let Page::New(map, Some(view)) = page {
        view.draw(c, map);
    } else {
        legend(c);
    }
    if let Some(why) = refusal {
        let middle = |words: &str| (WIDTH as i32 - text::width(words, 2)) / 2;
        let x = middle(why).min(middle("ФАЙЛ НЕ ОТКРЫЛСЯ")) - 14;
        c.panel(x, 152, WIDTH as i32 - 2 * x, 56, INK);
        c.label(middle("ФАЙЛ НЕ ОТКРЫЛСЯ"), 162, 2, "ФАЙЛ НЕ ОТКРЫЛСЯ", GOLD);
        c.label(middle(why), 184, 2, why, IVORY);
    }
    if phone {
        // Стрелка в лоток: принять файл мира.
        c.keycap(606, 240, GOLD);
        c.symbol(596, 230, 3, &[28, 28, 127, 62, 28, 73, 127], 7, GOLD);
    }

    match page {
        Page::New(..) => c.label(45, 279, 2, "БИОМ", MINT),
        Page::Own(_) => c.label(51, 279, 2, "МИР", MINT),
    }
    c.label(525, 279, 2, "СИД", GOLD);
    c.label(579, 279, 2, "ИГРА", IVORY);
    for (x, color, symbol) in [
        (38, MINT, [8, 24, 48, 127, 48, 24, 8]),
        (98, MINT, [8, 12, 6, 127, 6, 12, 8]),
        (542, GOLD, [62, 127, 93, 119, 93, 127, 62]),
        (602, IVORY, [99, 119, 62, 28, 62, 119, 99]),
    ] {
        c.keycap(x, 325, color);
        c.symbol(x - 10, 315, 3, &symbol, 7, color);
    }
    if gamepad {
        // Какая кнопка геймпада здесь работает. Стрелки понятны и так.
        let fog = matches!(page, Page::New(..)).then_some((488, 77, "X"));
        for (x, y, key) in [(558, 341, "Y"), (618, 341, "B")].into_iter().chain(fog) {
            c.panel(x - 8, y - 8, 17, 17, INK);
            c.label(x - 4, y - 6, 2, key, IVORY);
        }
    }
}

fn legend(c: &mut Canvas<'_>) {
    for (i, (id, label)) in [
        (tile::COPPER_ORE, "МЕДЬ"),
        (tile::IRON_ORE, "ЖЕЛЕЗО"),
        (tile::COAL_ORE, "УГОЛЬ"),
        (tile::WATER, "ВОДА"),
        (tile::SCRAP_ORE, "ЛОМ"),
        (tile::CRYSTAL_ORE, "КРИСТАЛЛ"),
        (tile::SULFUR_ORE, "СЕРА"),
        (tile::LAVA, "ЛАВА"),
    ]
    .into_iter()
    .enumerate()
    {
        let x = [141, 220, 344, 435][i % 4];
        let y = 291 + (i / 4) as i32 * 33;
        c.rect(x - 1, y - 1, 14, 16, 0x735985);
        c.rect(x, y, 12, 14, material(id).unwrap_or(INK));
        c.label(x + 18, y, 2, label, IVORY);
    }
}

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

fn ink(color: Rgba) -> u32 {
    let part = |share: f32| (share * 255.).round() as u32;
    part(color.r) << 16 | part(color.g) << 8 | part(color.b)
}

impl Canvas<'_> {
    /// Значок края, название мира и число справа.
    fn header(&mut self, page: &Page, count: usize, call: &str) {
        marks::panel(self, workshop::OPEN, 0x735985, INK);
        if let Ok(map) = page.map() {
            let (_, accent, mark) = look(map.biome);
            for (r, color) in [(15i32, accent), (13, INK)] {
                for dy in -r..=r {
                    let w = (r * (r + 1) - dy * dy).isqrt() * 2;
                    self.rect(46 - w, 37 + dy * 2, 2 * w + 2, 2, color);
                }
            }
            for (j, row) in mark.split(' ').enumerate() {
                for (i, ch) in row.bytes().enumerate() {
                    let color = match ch {
                        b'#' => accent,
                        b'+' => blend(accent, INK, 96),
                        b'*' => IVORY,
                        _ => continue,
                    };
                    self.rect(29 + i as i32 * 5, 20 + j as i32 * 5, 5, 5, color);
                }
            }
            match page {
                Page::New(_, view) => preview::header(self, view.as_ref(), call),
                Page::Own(_) => self.label(326, 16, 2, call, GOLD),
            }
        }
        let (caption, name, label, number) = match page {
            Page::New(map, _) => {
                let seed = map.seed.unsigned_abs();
                ("АТЛАС МИРОВ".to_owned(), look(map.biome).0, "СИД", seed)
            }
            Page::Own(own) => {
                let whose = if own.godot {
                    "ИЗ ИГРЫ"
                } else {
                    "МОЙ МИР"
                };
                let caption = format!("{whose} {} ИЗ {count}", own.number + 1);
                (caption, own.name.as_str(), "ДЕНЬ", own.day.unsigned_abs())
            }
        };
        self.label(94, 16, 2, &caption, MINT);
        let digits = number.to_string();
        let right = 624 - text::width(&digits, 4);
        // Мир, который не открылся, своего дня не называет.
        if number > 0 {
            self.label(right + 4, 39, 4, &digits, IVORY);
            self.label(626 - text::width(label, 2), 16, 2, label, GOLD);
        }
        // Между названием и числом теперь есть кнопка знаков.
        let space = marks::LEFT - 6 - 94;
        let mut short;
        let name = if text::width(name, 1) > space {
            short = name
                .chars()
                .flat_map(char::to_uppercase)
                .take(text::fit(space) - 3)
                .collect::<String>();
            short.push_str("...");
            &short
        } else {
            name
        };
        let fits = |&size: &i32| text::width(name, size) <= space;
        let size = (1..=4).rev().find(fits).unwrap_or(1);
        self.label(94, 39 + (4 - size) * 4, size, name, IVORY);
    }

    fn map(&mut self, map: &Terrain) {
        let (_, accent, _) = look(map.biome);
        let horizon = match map.biome {
            Biome::Snow | Biome::Mountains => 0xc3e6ff,
            Biome::Mushroom | Biome::City => 0xffa4c9,
            Biome::Hell => 0xfd7956,
            _ => 0xffbe87,
        };
        let catalog = Catalog::new(map.biome);
        let inks: [u32; 256] = std::array::from_fn(|id| {
            let id = id as u8;
            material(id).unwrap_or_else(|| ink(catalog.tile(Tile(id)).color))
        });
        const { assert!(WIDTH == terrain::WIDTH) };
        let (rows, rest) = map.tiles.as_chunks::<WIDTH>();
        debug_assert!(rest.is_empty() && rows.len() == terrain::HEIGHT);
        for (y, row) in rows.iter().enumerate() {
            let line = self.row((TOP + y) as i32);
            let sky = blend(0x694e8d, horizon, y as i32 * 5);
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

    fn keycap(&mut self, x: i32, y: i32, color: u32) {
        self.panel(x - 22, y - 22, 44, 44, 0x161328);
        self.panel(x - 21, y - 21, 42, 42, blend(color, INK, 90));
        self.panel(x - 19, y - 19, 38, 38, 0x443657);
    }
}
