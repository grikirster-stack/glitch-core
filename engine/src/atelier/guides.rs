//! Канва из Atelier. Ключи схем сохраняют исходный порядок и русские имена.
use super::{Canvas, ConfigFile, Patch, Variant, SECTION};
use alloc::{string::String, vec::Vec};

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Guide {
    pub name: &'static str,
    rows: &'static [&'static str],
}

pub const CHEST: [Guide; 9] = [
    Guide {
        name: "сердечко",
        rows: &[
            ".44..44.", "41444444", "44444444", ".444444.", "..4444..", "...44...", "........",
        ],
    },
    Guide {
        name: "звезда",
        rows: &[
            "...66...", "...66...", "66666666", ".666666.", "..6666..", ".66..66.", "66....66",
        ],
    },
    Guide {
        name: "цветок",
        rows: &[
            "..dddd..", ".dd66dd.", ".dd66dd.", "..dddd..", "...88...", "..7887..", "...88...",
        ],
    },
    Guide {
        name: "рыбка",
        rows: &[
            "........", ".aaaa..a", "aa2aaaaa", "aaaaaaaa", ".aaaa..a", "........", "........",
        ],
    },
    Guide {
        name: "лапка",
        rows: &[
            "..d..d..", "d.d..d.d", "d......d", "..dddd..", ".dddddd.", ".dddddd.", "..dddd..",
        ],
    },
    Guide {
        name: "радуга",
        rows: &[
            "..4444..", ".455554.", "45666654", "456..654", "45....54", "........", "........",
        ],
    },
    Guide {
        name: "молния",
        rows: &[
            "....666.", "...666..", "..666...", ".666666.", "...666..", "..666...", ".666....",
        ],
    },
    Guide {
        name: "котик",
        rows: &[
            "5......5", "55....55", "55555555", "52555525", "555dd555", ".555555.", "..5555..",
        ],
    },
    Guide {
        name: "улыбка",
        rows: &[
            ".666666.", "66266266", "66666666", "66666666", "64666646", "66444466", ".666666.",
        ],
    },
];

pub const HATS: [Guide; 4] = [
    Guide {
        name: "корона",
        rows: &["6..66..6", "66.66.66", "66666666", "66466466"],
    },
    Guide {
        name: "бантик",
        rows: &["dd....dd", "ddd44ddd", "ddd44ddd", "dd....dd"],
    },
    Guide {
        name: "колпак",
        rows: &["...cc...", "..cc6c..", ".cccccc.", "cccccccc"],
    },
    Guide {
        name: "цветочек",
        rows: &["...11...", "..1661..", "...11...", "...88..."],
    },
];

pub const WORLDS: [(&str, Guide); 8] = [
    (
        "meadow",
        Guide {
            name: "домик",
            rows: &[
                "...44...", "..4444..", ".444444.", "44444444", ".1a11a1.", ".111e11.", ".111e11.",
            ],
        },
    ),
    (
        "snow",
        Guide {
            name: "снежинка",
            rows: &[
                "a..aa..a", ".a.aa.a.", "..aaaa..", "aaa11aaa", "..aaaa..", ".a.aa.a.", "a..aa..a",
            ],
        },
    ),
    (
        "mushroom",
        Guide {
            name: "грибок",
            rows: &[
                "..4444..", ".414414.", "44444444", "41444414", "..ffff..", "..ffff..", "..ffff..",
            ],
        },
    ),
    (
        "city",
        Guide {
            name: "часы",
            rows: &[
                "..3333..", ".311113.", "31121113", "31122213", "31111113", ".311113.", "..3333..",
            ],
        },
    ),
    (
        "mountains",
        Guide {
            name: "горы",
            rows: &[
                "...1....", "..131.1.", ".3333131", "33333333", "88333388", "88888888", "88888888",
            ],
        },
    ),
    (
        "hell",
        Guide {
            name: "огонёк",
            rows: &[
                "...4....", "..44.4..", ".4454.4.", ".455544.", "44566544", "45666654", ".456654.",
            ],
        },
    ),
    (
        "forest",
        Guide {
            name: "ёлочка",
            rows: &[
                "...88...", "..8888..", "...88...", ".888888.", "..8888..", "88888888", "...ee...",
            ],
        },
    ),
    (
        "bones",
        Guide {
            name: "косточка",
            rows: &[
                "........", "11....11", "11111111", "11111111", "11....11", "........", "........",
            ],
        },
    ),
];

/// Точка, прописная буква и любой знак вне 1..9, a..f оставляют клетку пустой.
pub fn cells_of_guide(rows: &[&str]) -> Patch {
    let mut result = [0; 56];
    for (row, cells) in rows.iter().zip(result.chunks_exact_mut(8)) {
        for (c, cell) in row.chars().zip(cells) {
            *cell = match c {
                '1'..='9' => c as u8 - b'0',
                'a'..='f' => c as u8 - b'a' + 10,
                _ => 0,
            };
        }
    }
    result
}

impl Guide {
    pub fn cells(&self) -> Vec<u8> {
        cells_of_guide(self.rows)[..8 * self.rows.len()].to_vec()
    }
}

/// Лишние стежки вне схемы не мешают. На клетке чужого цвета точка остаётся.
pub fn guide_left(cells: &[u8], guide: &[u8]) -> usize {
    if cells.len() != guide.len() || !matches!(cells.len(), 32 | 56) {
        return 0;
    }
    cells
        .iter()
        .zip(guide)
        .filter(|(have, want)| **want != 0 && have != want)
        .count()
}

/// Схемы за показ в Мурграде. В файле порядок произвольный, в меню всегда как в WORLDS.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct WorldGuides(u8);

impl WorldGuides {
    pub fn read(config: &ConfigFile) -> Self {
        let mut guides = Self::default();
        if let Some(Variant::Array(items)) = config.get(SECTION, "world_guides") {
            for item in items {
                if let Variant::String(name) = item {
                    guides.unlock(name);
                }
            }
        }
        guides
    }

    pub fn write(&self, config: &mut ConfigFile) {
        let items = self
            .biomes()
            .map(|name| Variant::String(String::from(name)))
            .collect();
        config.set(SECTION, "world_guides", Variant::Array(items));
    }

    pub fn unlock(&mut self, biome: &str) -> bool {
        let Some(i) = WORLDS.iter().position(|&(id, _)| id == biome) else {
            return false;
        };
        let was = self.0;
        self.0 |= 1 << i;
        was != self.0
    }

    fn unlocked(&self) -> impl Iterator<Item = (&'static str, Guide)> + '_ {
        WORLDS
            .into_iter()
            .enumerate()
            .filter_map(|(i, item)| (self.0 & (1 << i) != 0).then_some(item))
    }

    pub fn biomes(&self) -> impl Iterator<Item = &'static str> + '_ {
        self.unlocked().map(|(name, _)| name)
    }

    pub fn menu(&self) -> impl Iterator<Item = Guide> + '_ {
        CHEST
            .into_iter()
            .chain(self.unlocked().map(|(_, guide)| guide))
    }

    pub fn get(&self, canvas: Canvas, index: usize) -> Option<Guide> {
        match canvas {
            Canvas::Hat => HATS.get(index).copied(),
            Canvas::Chest => self.menu().nth(index),
        }
    }
}
