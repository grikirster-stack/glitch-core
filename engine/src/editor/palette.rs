//! Кисти и быстрый ряд мастерской (scripts/core/editor_palette.gd).
//! Вода, порода и другие блоки берутся прямо из мира. Постройки, фоны
//! и семена идут в том же порядке, что в каталоге мастерской.

mod tools;
pub use tools::{Tool, Tools};

use alloc::{format, string::String, vec, vec::Vec};

use crate::{
    catalog::{Catalog, Item, ItemSet, Place, Section, Tile},
    craft::Book,
    godot::Variant,
    worldgen::PlantKind,
};

const GROUND: &[Tile] = &[
    Tile::STONE,
    Tile::DIRT,
    Tile::GRASS,
    Tile::MOSS,
    Tile::SAND,
    Tile::SANDSTONE,
    Tile::SNOW,
    Tile::SNOW_RAMP_R,
    Tile::SNOW_RAMP_L,
    Tile::SNOW_HALF,
    Tile::ICE,
    Tile::MUSH_CAP,
    Tile::TREE,
    Tile::LEAVES,
    Tile::WATER,
    Tile::LAVA,
    Tile::BEDROCK,
];
const ORES: &[Tile] = &[
    Tile::COAL_ORE,
    Tile::COPPER_ORE,
    Tile::IRON_ORE,
    Tile::CRYSTAL_ORE,
    Tile::SULFUR_ORE,
    Tile::SCRAP_ORE,
];
const BLOCKS: &[Tile] = &[
    Tile::LOG,
    Tile::GLASS,
    Tile::ROOM_PANEL,
    Tile::DOOR,
    Tile::STEEL_WALL,
    Tile::OBSIDIAN,
    Tile::ATOM_GLASS,
    Tile::LIGHT_CRYSTAL,
    Tile::RUBBER,
    Tile::COPPER_BLOCK,
    Tile::IRON_BLOCK,
    Tile::CRYSTAL_BLOCK,
    Tile::STEEL,
    Tile::PANEL,
    Tile::LIGHT_DOOR,
    Tile::VENT_GRATE,
    Tile::PLANKS,
    Tile::ROOF,
    Tile::BARK,
    Tile::FOLIAGE,
    Tile::GARLAND,
];

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Brush {
    Tile(Tile),
    Item(Item),
    SeedDna(Item),
    Start,
    Worker,
    Sketch(i64),
}

impl Brush {
    pub fn pair(self) -> Variant {
        let (kind, id) = match self {
            Self::Tile(t) => ("tile", i64::from(t.0)),
            Self::Item(i) => ("item", i64::from(i.0)),
            Self::SeedDna(i) => ("seed_dna", i64::from(i.0)),
            Self::Start => ("mark", 1),
            Self::Worker => ("mark", 2),
            Self::Sketch(id) => ("sketch", id),
        };
        Variant::Array(vec![kind.into(), id.into()])
    }

    pub fn is_seed(self) -> bool {
        self.seed_kind().is_some()
    }

    pub fn seed_kind(self) -> Option<PlantKind> {
        match self {
            Self::Item(item) | Self::SeedDna(item) => PlantKind::from_seed(item),
            _ => None,
        }
    }

    pub fn sheath(self, catalog: &Catalog) -> u8 {
        if let Self::Item(i) = self {
            if let Place::Sheath(code) = catalog.item(i).place {
                return code.max(1);
            }
        }
        0
    }

    pub fn is_machine(self, catalog: &Catalog) -> bool {
        matches!(self, Self::Item(i) if matches!(catalog.item(i).place, Place::Machine(_)))
    }
}

/// Сведения из альбома игрока. Содержимое набросков в файл мира не входит.
#[derive(Clone, Debug)]
pub struct Sketch {
    pub id: i64,
    pub title: String,
}

#[derive(Clone, Debug)]
pub struct Tab {
    pub id: String,
    pub name: &'static str,
    pub about: &'static str,
    pub icon: Brush,
    pub brushes: Vec<Brush>,
}

#[derive(Clone, Debug)]
pub struct Palette {
    tabs: Vec<Tab>,
    items: ItemSet,
    sketches: Vec<Sketch>,
}

impl Palette {
    /// Наброски хранятся от старых к новым, а в палитре новые видны первыми.
    pub fn new(catalog: &Catalog, sketches: Vec<Sketch>) -> Self {
        let tiles = |list: &[Tile]| list.iter().copied().map(Brush::Tile).collect::<Vec<_>>();
        let mut ground = tiles(GROUND);
        ground.push(Brush::Start);
        let mut blocks = tiles(BLOCKS);
        for slot in 0..Tile::CUSTOM_SLOTS {
            if !catalog
                .item(Item(Item::CUSTOM_0.0 + u16::from(slot)))
                .legacy
            {
                blocks.push(Brush::Tile(Tile(Tile::CUSTOM_0.0 + slot)));
            }
        }

        let mut items = ItemSet::default();
        let mut plants = Vec::new();
        let mut sections = Section::ALL.map(|_| Vec::new());
        for line in Book::workshop(catalog).listed(catalog, None) {
            let item = line.output(catalog).0;
            let brush = Brush::Item(item);
            match catalog.item(item).place {
                Place::Machine(_) | Place::Gondola => {
                    // Дополнительные разделы рецепта здесь не участвуют.
                    let section = Section::of(item).unwrap_or(Section::Base);
                    sections[section as usize].push(brush);
                }
                Place::Sheath(_) => blocks.push(brush),
                _ => {
                    let Some(kind) = PlantKind::from_seed(item) else {
                        continue;
                    };
                    plants.push(brush);
                    if kind.takes_dna() {
                        plants.push(Brush::SeedDna(item));
                    }
                }
            }
            items.insert(item);
        }
        sections[Section::Farm as usize].push(Brush::Worker);

        let mut tabs = vec![
            Tab {
                id: "ground".into(),
                name: "Земля",
                about: "Порода, снег, вода и лава — из чего сделан мир",
                icon: Brush::Tile(Tile::GRASS),
                brushes: ground,
            },
            Tab {
                id: "ore".into(),
                name: "Руда",
                about: "Ресурсы: уголь, медь, железо, кристалл, сера, хлам",
                icon: Brush::Tile(Tile::COAL_ORE),
                brushes: tiles(ORES),
            },
            Tab {
                id: "blocks".into(),
                name: "Блоки",
                about: "Из чего строят: стекло, панели, двери, фонари",
                icon: Brush::Tile(Tile::GLASS),
                brushes: blocks,
            },
        ];
        for (section, brushes) in Section::ALL.into_iter().zip(sections) {
            if section == Section::Raw || brushes.is_empty() {
                continue;
            }
            let def = section.def();
            tabs.push(Tab {
                id: format!("cat{}", section as usize + 1),
                name: def.name,
                about: def.about,
                icon: Brush::Item(def.icon),
                brushes,
            });
        }
        tabs.push(Tab {
            id: "plants".into(),
            name: "Растения",
            about: "Семечки: посадишь — и дерево уже выросло",
            icon: Brush::Item(Item::SEED_APPLE),
            brushes: plants,
        });
        tabs.push(Tab {
            id: "sketches".into(),
            name: "Наброски",
            about: "Свои кусочки карты: выдели рамкой и нажми «В наброски»",
            icon: Brush::Sketch(0),
            brushes: sketches.iter().rev().map(|s| Brush::Sketch(s.id)).collect(),
        });
        Self {
            tabs,
            items,
            sketches,
        }
    }

    pub fn tabs(&self) -> &[Tab] {
        &self.tabs
    }

    pub fn tab_of(&self, brush: Brush) -> Option<&Tab> {
        self.tabs.iter().find(|t| t.brushes.contains(&brush))
    }

    /// Пипеткой можно взять и блок, которого на вкладках нет.
    pub fn valid(&self, brush: Brush) -> bool {
        match brush {
            Brush::Tile(t) => t != Tile::AIR && usize::from(t.0) < Tile::COUNT,
            Brush::Item(i) => self.items.contains(i),
            Brush::SeedDna(i) => {
                self.items.contains(i) && PlantKind::from_seed(i).is_some_and(PlantKind::takes_dna)
            }
            Brush::Start | Brush::Worker => true,
            Brush::Sketch(id) => id > 0 && self.sketches.iter().any(|s| s.id == id),
        }
    }

    pub fn from_pair(&self, pair: &Variant) -> Option<Brush> {
        let [kind, id, ..] = pair.as_array()? else {
            return None;
        };
        let id = id.as_int()?;
        let brush = match (kind.as_str()?, id) {
            ("tile", _) => Brush::Tile(Tile(id.try_into().ok()?)),
            ("item", _) => Brush::Item(Item(id.try_into().ok()?)),
            ("seed_dna", _) => Brush::SeedDna(Item(id.try_into().ok()?)),
            ("mark", 1) => Brush::Start,
            ("mark", 2) => Brush::Worker,
            ("sketch", _) => Brush::Sketch(id),
            _ => return None,
        };
        self.valid(brush).then_some(brush)
    }

    pub fn name(&self, catalog: &Catalog, brush: Brush) -> String {
        match brush {
            Brush::Tile(t) => catalog.tile_name(t).into(),
            Brush::Item(i) => catalog.item_name(i).into(),
            Brush::SeedDna(i) => format!("{} — с твоей ДНК", catalog.item_name(i)),
            Brush::Start => "Старт".into(),
            Brush::Worker => "Котик-работник".into(),
            Brush::Sketch(id) => match self.sketches.iter().find(|s| s.id == id) {
                Some(s) => format!("Набросок «{}»", s.title),
                None => "Наброски".into(),
            },
        }
    }
}
