//! Земля нового мира (docs/adr/0039-answer-me.md, глава 5): поляна, где садится котолёт, и парящие островки, у каждого лиана
//! до самой травы. Что на островках стоит, нарисовано в [`crate::cradle`]. На Godot этого мира нет.

use super::{Area, Cell, Shape as Land, World, CAMP};
use crate::{
    art::SIZE,
    body::{center, TILE},
    canvas::Rect,
    catalog::Rgba,
    cradle::{blocks, cells, sunk, tall, Brick, WIDE},
    echo::song::{Shape, Word},
    math::Vec2,
    sky::Dome,
    state::State,
    terrain::{tile::*, Biome, Relief},
    weather::Mode,
};

/// Полуширина поляны: там стоят семеро, котёнок, грядка и котолёт.
const GLADE: i32 = 21;
/// Островки, от ближних к дальним: на сколько клеток в стороне от поляны и на сколько выше земли под собой.
const SPOTS: [(i32, i32); Shape::ALL.len()] = [
    (34, 8),
    (-34, 9),
    (69, 10),
    (-69, 11),
    (104, 9),
    (-104, 12),
    (139, 11),
    (-139, 9),
    (174, 10),
];
/// Полуширина островка.
const HALF: i32 = 13;
/// Столбцы от середины островка: дыра с лианой, камень, на котором стоит имя, и место, где всё растёт. Так справа от
/// поляны, а слева всё наоборот: лиана — с той стороны, откуда приходят.
const HOLE: i32 = -12;
const PLATE: i32 = -10;
const YARD: i32 = -6;
/// Столько слогов бывает в имени.
pub(crate) const SLOTS: i32 = 3;
/// Код дощатой стены позади (`World.SHEATH_*`).
pub(crate) const PLANK_BACK: u8 = 2;

/// Островок: что на нём стоит или вырастет.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub struct Isle {
    /// Клетка над травой посередине.
    pub cell: Cell,
    pub shape: Shape,
}

impl Isle {
    /// Столбец, с которого начинается то, что справа от поляны стоит со столбца `from` и шириной в `wide`.
    fn column(&self, from: i32, wide: i32) -> i32 {
        let from = if self.cell.x < CAMP {
            1 - from - wide
        } else {
            from
        };
        self.cell.x + from
    }

    /// Столбец, где висит лиана.
    pub fn hole(&self) -> i32 {
        self.column(HOLE, 1)
    }

    /// Весь островок вместе с тем, что на нём.
    pub fn area(&self) -> Area {
        let rise = tall(self.shape);
        Area {
            x: self.cell.x - HALF,
            y: self.cell.y - rise,
            w: HALF * 2 + 1,
            h: rise + 7,
        }
    }

    /// То же в точках мира, с именем над камнем.
    pub fn frame(&self) -> Rect {
        let Area { x, y, w, h } = self.area();
        let [x, y, w, h] = [x, y - 2, w, h + 2].map(|side| (side * SIZE) as f32);
        Rect::new(x, y, w, h)
    }

    /// Середина камня по верхнему краю, точка мира: над ней пишут имя.
    pub fn plate_top(&self) -> Vec2 {
        let plate = self.plate();
        center((plate.x + 1, plate.y)).offset(0.0, 0.5 * TILE)
    }

    /// Клетки над камнем, куда ставят имя, слева направо.
    pub fn slots(&self) -> [Cell; SLOTS as usize] {
        let plate = self.plate();
        [0, 1, 2].map(|i| Cell {
            x: plate.x + i,
            y: plate.y,
        })
    }

    /// Середина места, где всё растёт, по земле.
    pub fn yard(&self) -> Cell {
        Cell {
            x: self.column(YARD, WIDE) + WIDE / 2,
            y: self.cell.y,
        }
    }

    /// Из чего оно сложено и где.
    pub fn bricks(&self) -> impl Iterator<Item = (Cell, Brick)> {
        let left = self.column(YARD, WIDE);
        let top = self.cell.y + 1 - tall(self.shape) + sunk(self.shape);
        let place = move |right, down| Cell {
            x: left + right,
            y: top + down,
        };
        cells(self.shape).map(move |(right, down, brick)| (place(right, down), brick))
    }

    /// Камень и имя на нём.
    fn plate(&self) -> Area {
        Area {
            x: self.column(PLATE, SLOTS),
            y: self.cell.y,
            w: SLOTS,
            h: 2,
        }
    }
}

/// Земля пологая, пещер в ней нет, а небо — как в линзе: рассвет, который не кончается.
pub(super) fn land() -> Land {
    let pair = |top, low| [Rgba::opaque(top), Rgba::opaque(low)];
    Land {
        relief: Relief {
            hills: 0.3,
            caves: 0.,
            tunnels: 0,
            ..Biome::Meadow.relief()
        },
        dome: Some(Dome {
            hours: [
                pair(0x6f62a8, 0xf2b98f),
                pair(0x4a3f86, 0xf0a184),
                pair(0x1b1740, 0x584a86),
            ],
            far: pair(0xb0628f, 0x6b4a8c),
        }),
        weather: Some(Mode::Clear),
        blocks: blocks(),
        ..Land::default()
    }
}

impl World {
    /// `places` — что на каком островке и как оно зовётся. Без имени на островке пусто.
    pub(super) fn place_cradle(&mut self, places: &[Word]) {
        self.flatten(CAMP, GLADE, None);
        self.camp = Cell {
            x: CAMP,
            y: self.top(CAMP) - 1,
        };
        self.place_lakes(1.);
        for (place, (aside, up)) in places.iter().zip(SPOTS) {
            let x = CAMP + aside;
            let ground = (x - HALF..=x + HALF).map(|x| self.top(x)).min();
            self.isles.push(Isle {
                cell: Cell {
                    x,
                    y: ground.unwrap_or(0) - up - 1,
                },
                shape: place.shape,
            });
        }
        // Деревья под островками не растут: кроны упёрлись бы в них.
        self.place_plants(1., 0.6);
        for (i, place) in places.iter().take(self.isles.len()).enumerate() {
            self.raise_isle(self.isles[i], &place.notes);
        }
        self.place_lianas();
        // Поляну не раскопать: на ней грядка, котолёт и все, кто ждёт гостей.
        self.protect(CAMP - GLADE + 1, self.top(CAMP), GLADE * 2 - 1, 1);
    }

    fn raise_isle(&mut self, isle: Isle, notes: &[u8]) {
        let Cell { x: middle, y } = isle.cell;
        let grass = y + 1;
        for x in middle - HALF..=middle + HALF {
            // Снизу он обломан ступеньками, к середине толще.
            let edge = HALF - (x - middle).abs();
            let depth = 2 + edge.min(9) / 3;
            for down in 0..depth {
                let material = match down {
                    0 => GRASS,
                    1 | 2 => DIRT,
                    _ => STONE,
                };
                self.set(x, grass + down, material);
            }
            if edge == 6 {
                self.set(x, grass + depth, LIGHT_CRYSTAL);
            }
        }
        let hole = isle.hole();
        for y in grass..self.top(hole) {
            self.set(hole, y, AIR);
        }
        self.hang(hole, y - 1, self.top(hole));
        self.raise_post(&isle);
        for (slot, &color) in isle.slots().iter().zip(notes) {
            self.set(slot.x, slot.y, crate::cradle::cube(color).0);
        }
        for Cell { x, y } in isle.slots() {
            self.set(x, y + 1, STONE);
        }
        self.protect_name(&isle, !notes.is_empty());
        if notes.is_empty() {
            return;
        }
        for (Cell { x, y }, brick) in isle.bricks() {
            match brick.tile(notes) {
                Some(tile) => self.set(x, y, tile.0),
                None => self.backs.push((Cell { x, y }, PLANK_BACK)),
            }
        }
    }

    /// Деревце у края: на его листве держится лиана, поэтому его не раскопать.
    fn raise_post(&mut self, isle: &Isle) {
        let (y, trunk) = (isle.cell.y, isle.column(HOLE - 1, 1));
        self.set(trunk, y, TREE);
        self.set(trunk, y - 1, TREE);
        let crown = isle.column(HOLE - 1, 3);
        for x in crown..crown + 3 {
            self.set(x, y - 2, FOLIAGE);
        }
        let top = isle.column(HOLE - 1, 2);
        for x in top..top + 2 {
            self.set(x, y - 3, FOLIAGE);
        }
        self.protect(crown, y - 3, 3, 4);
    }

    /// Камень под именем не раскопать, а когда имя прочитано — и само имя.
    pub(crate) fn protect_name(&mut self, isle: &Isle, is_named: bool) {
        let mut plate = isle.plate();
        if !is_named {
            (plate.y, plate.h) = (plate.y + 1, 1);
        }
        self.protect(plate.x, plate.y, plate.w, plate.h);
    }

    /// Нависает ли тут островок.
    pub(crate) fn under_isle(&self, x: i32, gap: i32) -> bool {
        let mut isles = self.isles.iter();
        isles.any(|isle| (isle.cell.x - x).abs() <= HALF + gap)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{
        catalog::Tile,
        cradle::voice,
        worldgen::{Place, Plan, W},
    };
    use alloc::{format, vec, vec::Vec};

    /// Первые семь мест названы, у двух последних имени нет. Стоят они в том же порядке, что в игре.
    fn places() -> Vec<Word> {
        let word = |(i, shape)| {
            let color = i as u8 + 1;
            let notes = if i == 2 || i == 3 {
                vec![]
            } else {
                vec![color.min(7), 1]
            };
            Word {
                shape,
                color,
                notes,
            }
        };
        (0..).zip(Shape::ALL).map(word).collect()
    }

    fn cradle(home: i64, places: Vec<Word>) -> World {
        let plan = Plan::Cradle(places);
        World::planned(plan, home, home + 7, Biome::Meadow, Some(Place::Surface))
    }

    #[test]
    fn every_isle_hangs_free_and_a_liana_leads_to_it() {
        for home in 0..24 {
            let land = cradle(home, places());
            assert_eq!(land.isles.len(), 9);
            assert!(land.ruins.is_empty() && land.village.is_none() && land.terminals.is_empty());
            for (i, isle) in land.isles.iter().enumerate() {
                let at = format!("дом {home}, островок {i}");
                let Area { x, y, w, h } = isle.area();
                assert!(y > 6 && x > 8 && x + w < W - 8, "{at}: за краем");
                let grass = isle.cell.y + 1;
                // Под островком проходит котик.
                for x in x..x + w {
                    // Моховая кочка на траве не мешает.
                    let hangs = |&y: &i32| solid(land.tile(x, y)) && land.tile(x, y) != MOSS;
                    let below = (grass..land.top(x)).filter(hangs);
                    let bottom = below.max().unwrap_or(grass);
                    assert!(land.top(x) - bottom > 3, "{at}: столбец {x}");
                }
                assert!(y + h <= land.top(isle.cell.x) + 2, "{at}");
                let hole = isle.hole();
                let liana = land
                    .lianas
                    .iter()
                    .find(|liana| liana.top.x == hole)
                    .unwrap();
                let ends = (liana.top.y, liana.top.y + liana.len);
                assert_eq!(ends, (isle.cell.y - 1, land.top(hole)));
                assert_eq!(
                    land.tile(hole, liana.top.y - 1),
                    FOLIAGE,
                    "{at}: лиане не на чем висеть"
                );
                let is_clear = (ends.0..ends.1).all(|y| land.tile(hole, y) == AIR);
                assert!(is_clear, "{at}: лиана во что-то упёрлась");
            }
            // Над котолётом небо, а на поляне ровно.
            for x in CAMP - GLADE + 1..CAMP + GLADE {
                assert_eq!(land.top(x), land.camp.y + 1);
                assert!(
                    (0..land.camp.y).all(|y| land.tile(x, y) == AIR),
                    "{home}: {x}"
                );
            }
        }
    }

    #[test]
    fn a_name_stands_on_its_stone_and_a_nameless_isle_is_empty() {
        let places = places();
        let land = cradle(3, places.clone());
        for (isle, place) in land.isles.iter().zip(&places) {
            let sung: Vec<u8> = isle
                .slots()
                .iter()
                .filter_map(|slot| voice(Tile(land.tile(slot.x, slot.y))))
                .collect();
            assert_eq!(sung, place.notes, "{:?}", place.shape);
            assert!(isle
                .slots()
                .iter()
                .all(|slot| land.is_protected(slot.x, slot.y + 1)));
            let is_kept = land.is_protected(isle.slots()[0].x, isle.cell.y);
            assert_eq!(is_kept, !place.notes.is_empty());
            for (Cell { x, y }, brick) in isle.bricks() {
                let tile = land.tile(x, y);
                match brick.tile(&place.notes).filter(|_| !place.notes.is_empty()) {
                    Some(wanted) => assert_eq!(tile, wanted.0),
                    None if y <= isle.cell.y => assert_eq!(tile, AIR, "{:?}", place.shape),
                    None => {}
                }
            }
        }
        // Земля у мира одна и та же, какие бы имена ему ни дали.
        let bare = places.iter().map(|place| Word {
            notes: vec![],
            ..place.clone()
        });
        let bare = cradle(3, bare.collect());
        assert_eq!((bare.surface, &bare.isles), (land.surface, &land.isles));
        assert_eq!(bare.lianas, land.lianas);
    }
}
