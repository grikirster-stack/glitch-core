//! Сводка мира, построенного по файлу, и его карта (scripts/world/pack_report.gd): рельеф, вода, пещеры, руды, свои блоки,
//! растения, жители, постройки и сосед. По ним автор видит, что вышло из его чисел, не заходя в игру.

use super::{
    super::{
        keeper::report::{place, table},
        GameWorld, NPCS,
    },
    cut, Variant, WorldFile,
};
use crate::{
    body::cell_of,
    catalog::{Rgba, Tile},
    pixels::Image,
    png::png,
    terrain::{HEIGHT, SEA_LEVEL, WIDTH},
    worldgen::{Area, CAMP},
};
use alloc::{format, vec::Vec};

const WIDE: i32 = WIDTH as i32;
const TALL: i32 = HEIGHT as i32;
/// Сколько в мире такого, автор видит сразу: руды, лава, вода и фонари.
const COUNTED: [Tile; 9] = [
    Tile::COAL_ORE,
    Tile::COPPER_ORE,
    Tile::IRON_ORE,
    Tile::CRYSTAL_ORE,
    Tile::SCRAP_ORE,
    Tile::SULFUR_ORE,
    Tile::LAVA,
    Tile::WATER,
    Tile::LIGHT_CRYSTAL,
];
/// Кто эти жители, если автор не сказал.
pub(super) const ROLES: [&str; NPCS.len()] = [
    "старейшина",
    "кузнец",
    "разведчик",
    "садовница",
    "звездочёт",
    "гость со звёзд",
];
/// Клетка на карте — квадрат из стольких точек.
const SIDE: i32 = 2;
/// Краски карты: небо, пещера, вода, лава, растения, дома, постройки, площадки соседа и лагерь.
const TOP: Rgba = Rgba::opaque(0xD8B6A8);
const LOW: Rgba = Rgba::opaque(0xF3E2C8);
const CAVE: Rgba = Rgba::opaque(0x2A2230);
const WATER: Rgba = Rgba::opaque(0x4A8FD0);
const LAVA: Rgba = Rgba::opaque(0xFF7A30);
const PLANT: Rgba = Rgba::opaque(0x3FA34A);
const HOUSE: Rgba = Rgba::opaque(0xFFD866);
const BUILD: Rgba = Rgba::opaque(0xFF3A6A);
const YARD: Rgba = Rgba::opaque(0x3AC6FF);
const ABSENT: Rgba = Rgba::opaque(0xFF0000);
const CAMPSITE: Rgba = Rgba::opaque(0xFFFFFF);

/// Целая часть от ста долей.
fn percent(part: usize, whole: usize) -> Variant {
    ((100.0 * part as f64 / whole.max(1) as f64) as i64).into()
}

fn count(items: usize) -> Variant {
    (items as i64).into()
}

fn fill(image: &mut Image, Area { x, y, w, h }: Area, ink: Rgba) {
    for row in y..y + h {
        (x..x + w).for_each(|column| image.set(column, row, ink));
    }
}

/// Рамка толщиной в точку вокруг этих клеток.
fn frame(image: &mut Image, cells: Area, ink: Rgba) {
    let [x, y] = [cells.x, cells.y].map(|n| n * SIDE - 1);
    let [w, h] = [cells.w, cells.h].map(|n| n * SIDE + 2);
    for (dx, dy, w, h) in [
        (0, 0, w, 1),
        (0, h - 1, w, 1),
        (0, 0, 1, h),
        (w - 1, 0, 1, h),
    ] {
        let line = Area {
            x: x + dx,
            y: y + dy,
            w,
            h,
        };
        fill(image, line, ink);
    }
}

impl WorldFile {
    /// Сводка мира, который по этому файлу построили (`PackReport.stats`). Столбцы считают от лагеря, как в самом файле.
    pub fn report(&self, world: &mut GameWorld) -> Variant {
        let mut counts = [0; 256];
        let (mut hollow, mut under, mut wet) = (0, 0, 0);
        let surface: Vec<i32> = world.land.surface.iter().map(|&top| top.into()).collect();
        for (&top, x) in surface.iter().zip(0..) {
            for y in 0..TALL {
                let tile = world.cells.tile(x, y);
                counts[usize::from(tile)] += 1;
                if y > top + 3 && y < TALL - 3 {
                    under += 1;
                    hollow += usize::from(tile == Tile::AIR.0);
                }
            }
            let is_wet = |y| world.cells.tile(x, y) == Tile::WATER.0;
            wet += usize::from(is_wet(top - 1) || is_wet(top));
        }
        let number = |tile: Tile| count(counts[usize::from(tile.0)]);
        let mut tiles = table([]);
        for tile in COUNTED {
            tiles.set(tile.key(), number(tile));
        }
        let mut custom = table([]);
        for (block, slot) in self.town.shape.blocks.iter().zip(Tile::CUSTOM_0.0..) {
            custom.set(&block.key, number(Tile(slot)));
        }
        let mut plants = table([]);
        for plant in &world.plants {
            let name = plant.kind.breed().name;
            plants.set(name, plants.int(name, 0) + 1);
        }
        let file = Variant::from_json(&self.text).unwrap_or(Variant::Nil);
        let role = |npc: usize| {
            let own = file.list("npcs").iter().rev();
            let mut own = own.filter(|saved| saved.int("i", -1) == npc as i64);
            let own = own.find_map(|saved| saved.get("role")?.as_str());
            own.map_or(ROLES[npc].into(), |role| cut(role, 160))
        };
        let villagers = (0..world.villagers.len())
            .map(|npc| Variant::String(format!("{} ({})", world.npc_name(npc), role(npc))));
        let builds = world.land.accounts().into_iter().map(|build| {
            table([
                ("name", build.name.into()),
                ("ok", build.is_built.into()),
                ("why", Variant::String(build.why)),
                ("rect", place(build.area)),
            ])
        });
        let closed = world.land.closed().into_iter();
        let closed = closed
            .map(|(from, to)| -> Variant { [from, to].map(|x| x - CAMP).into_iter().collect() });
        let sum: i32 = surface.iter().sum();
        let edge = |found: Option<&i32>| Variant::from(i64::from(found.copied().unwrap_or(0)));
        let mut report = table([
            (
                "surface",
                table([
                    ("min", edge(surface.iter().min())),
                    ("avg", i64::from(sum / WIDE).into()),
                    ("max", edge(surface.iter().max())),
                    ("sea_level", count(SEA_LEVEL)),
                    ("water_columns_pct", percent(wet, WIDTH)),
                ]),
            ),
            ("caves_pct", percent(hollow, under)),
            ("tiles", tiles),
            ("custom_blocks", custom),
            ("plants", plants),
            ("lakes", count(world.land.lakes.len())),
            ("village", world.land.village.is_some().into()),
            ("villagers", villagers.collect()),
            ("structures", builds.collect()),
            ("keepout", closed.collect()),
            ("chapters", count(world.host_chapters().len())),
        ]);
        report.set("keeper", world.keeper_report());
        report
    }

    /// Карта мира файлом PNG (`PackReport.preview`), клетка — две точки: небо, порода цветами блоков, вода, лава, растения
    /// чёрточками, дома деревни, постройки файла в рамках, площадки соседа и белая метка лагеря.
    pub fn map(&self, world: &mut GameWorld) -> Vec<u8> {
        png(&self.picture(world)).unwrap_or_default()
    }

    /// Та же карта точками.
    pub fn picture(&self, world: &mut GameWorld) -> Image {
        let mut image = Image::new(WIDE * SIDE, TALL * SIDE);
        let [top, low] = match self.town.shape.dome {
            Some(dome) => dome.hours[0],
            None => [TOP, LOW],
        };
        for x in 0..WIDE {
            for y in 0..TALL {
                let ink = match Tile(world.cells.tile(x, y)) {
                    Tile::AIR if y < i32::from(world.land.surface[x as usize]) => {
                        top.lerp(low, (f64::from(y) / SEA_LEVEL as f64).min(1.0))
                    }
                    Tile::AIR => CAVE,
                    Tile::WATER => WATER,
                    Tile::LAVA => LAVA,
                    tile => world.catalog.tile(tile).color,
                };
                let cell = Area {
                    x: x * SIDE,
                    y: y * SIDE,
                    w: SIDE,
                    h: SIDE,
                };
                fill(&mut image, cell, ink);
            }
        }
        for plant in &world.plants {
            let (x, y) = plant.stands();
            let stem = Area {
                x: x * SIDE - 1,
                y: (y - 4) * SIDE,
                w: 3,
                h: 4 * SIDE,
            };
            fill(&mut image, stem, PLANT);
        }
        for lot in &world.land.houses {
            let house = Area {
                x: lot.cell.x * SIDE,
                y: (lot.cell.y - 5) * SIDE,
                w: 6 * SIDE,
                h: 5 * SIDE,
            };
            fill(&mut image, house, HOUSE);
        }
        for build in world.land.accounts() {
            let ink = if build.is_built { BUILD } else { ABSENT };
            frame(&mut image, build.area, ink);
        }
        for (yard, is_free) in world.keeper_yards() {
            frame(&mut image, yard, if is_free { YARD } else { ABSENT });
        }
        let (x, y) = cell_of(world.spawn);
        let camp = Area {
            x: x * SIDE - 2,
            y: (y - 3) * SIDE,
            w: 5,
            h: 6,
        };
        fill(&mut image, camp, CAMPSITE);
        image
    }
}
