//! Мурград, деревня котиков: улица, нора разведчика и островок звездочёта.

use super::hidden::{Place, CAVE, HALF, ISLAND};
use super::house::{House, Kind};
use super::{Area, Cell, Sign, World, H, W};
use crate::cells::Cells;
use crate::math::Vec2;
use crate::rng::Rng;
use crate::state::State;
use crate::terrain::tile::*;
use alloc::{string::ToString, vec::Vec};

const SALT: i64 = 0x6d75_7267;
/// Улица — от -34 до 38 клеток от середины деревни.
pub(crate) const STREET: (i32, i32) = (-34, 38);
/// Фонарь висит на столько рядов выше земли.
pub(crate) const LANTERN: i32 = 3;

#[derive(State)]
pub struct Village {
    pub place: Place,
    /// Середина улицы, ряд травы.
    pub cell: Cell,
    /// Где стоят жители по порядку Village.NPCS.
    pub homes: [Cell; 6],
    /// Левый край островка звездочёта, ряд его травы.
    pub star: Cell,
    /// Пол норы разведчика.
    pub burrow: Area,
}

impl Village {
    /// Фонтан на площади под островком звездочёта: клетка у середины чаши, ряд травы.
    pub fn fountain(&self) -> Cell {
        Cell {
            x: self.cell.x - 48,
            y: self.cell.y,
        }
    }

    /// Левая из двух клеток крышки над колодцем в нору, вровень с улицей.
    pub fn lid(&self) -> Cell {
        Cell {
            x: self.burrow.x + 11,
            y: self.cell.y,
        }
    }

    /// Стоит ли улица на этих клетках: под ней твёрдый пол, над полом место котику. Хватит трёх пятых
    /// улицы, остальное могли перекопать (`World.village_fits`).
    pub(crate) fn fits(&self, cells: &Cells) -> bool {
        let Cell { x, y } = self.cell;
        let solid = |x, y| cells.solid(cells.tile(x, y));
        let street = (x + STREET.0).max(0)..=(x + STREET.1).min(W - 1);
        let all = street.clone().count();
        let good = street.filter(|&x| solid(x, y) && !solid(x, y - 1) && !solid(x, y - 2));
        good.count() * 5 >= all * 3
    }
}

/// Дом на своём месте. cell — левый нижний угол корпуса, ряд пола.
#[derive(State)]
pub struct Lot {
    pub cell: Cell,
    pub house: House,
}

impl Lot {
    /// Левый нижний угол корпуса, пиксели мира.
    pub(crate) fn floor(&self) -> Vec2 {
        Vec2::new(f64::from(self.cell.x * 16), f64::from(self.cell.y * 16))
    }

    /// Середина дверного проёма, на клетку выше пола.
    pub(crate) fn door(&self) -> Vec2 {
        let left = f64::from(self.cell.x * 16);
        let middle = left + (self.house.door + 11.0);
        Vec2::new(middle, f64::from(self.cell.y * 16 - 16))
    }

    /// Шапка трубы: выше неё на дом не залезть. У норы дом под землёй, и трубы там нет.
    pub(crate) fn chimney_top(&self) -> Option<f64> {
        let chimney = self.house.chimney.as_ref();
        let chimney = chimney.filter(|_| self.house.kind != Kind::Scout)?;
        Some(self.floor().y() + chimney.top - 5.0)
    }
}

/// Столбик фонаря стоит на земле, кронштейн смотрит вправо (1) или влево (-1).
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub struct Lamp {
    pub post: Cell,
    pub side: i32,
    /// Сколько домов поставлено раньше него.
    pub houses: usize,
}

/// Лиана свисает на len клеток вниз от верхней.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub struct Liana {
    pub top: Cell,
    pub len: i32,
    /// Растение, с кроны которого она свисает. Без него держится за потолок.
    pub anchor: Option<usize>,
}

/// Порядок первых лиан деревни: к звездочёту, два корешка, в нору.
pub(super) const STAR_LIANA: usize = 0;
pub(super) const BURROW_LIANA: usize = 3;

impl World {
    pub(super) fn place_village(&mut self) {
        let Some(mut place) = self.refuge else {
            return;
        };
        let mut site = None;
        // Не нашлось места — на ступень проще: небо, глубина, трава.
        if place == Place::Sky {
            site = self.sky_site();
            match site {
                Some(site) => self.raise_island(site),
                None => place = Place::Deep,
            }
        }
        if place == Place::Deep {
            site = self.deep_site();
            match site {
                Some(site) => self.carve_cave(site),
                None => place = Place::Surface,
            }
        }
        if place == Place::Surface {
            if let Some(cx) = self.meadow_site() {
                self.flatten(cx, HALF, None);
                site = Some(Cell {
                    x: cx,
                    y: self.top(cx),
                });
            } else {
                site = self.valley_site(false).or_else(|| self.valley_site(true));
                if let Some(site) = site {
                    self.flatten(site.x, HALF, Some(site.y));
                }
            }
        }
        let Some(cell) = site else {
            return;
        };
        let (cx, floor) = (cell.x, cell.y);
        let mut homes = [cell; 6];
        self.protect(cx - HALF, floor, 2 * HALF - 8, 3);
        self.place_street(cell, &mut homes);

        // Нора: комната в породе и колодец к ней с края улицы. На острове она в его толще.
        let depth = if place == Place::Sky { 9 } else { 14 };
        let (well, bottom) = (cx + 44, floor + depth);
        for x in well - 12..=well {
            for y in bottom - 6..bottom {
                self.set(x, y, AIR);
            }
            self.set(x, bottom, STONE);
        }
        for y in floor..bottom {
            self.set(well, y, AIR);
            self.set(well - 1, y, AIR);
        }
        self.set(well - 11, bottom - 1, LIGHT_CRYSTAL);
        self.protect(well - 12, bottom, 11, 3);
        self.place_house(5, well - 10, bottom, 12);
        homes[2] = Cell {
            x: well - 2,
            y: bottom,
        };

        // Островок звездочёта. Над пещерой он висит над травой: звёзды из-под свода не видно.
        let star = {
            let x = cx - HALF;
            let ground = match place {
                Place::Deep => (x..x + 16).map(|x| self.top(x)).min().unwrap(),
                _ => floor,
            };
            let lift = if place == Place::Sky { 13 } else { 21 };
            Cell {
                x,
                y: (ground - lift).max(3),
            }
        };
        for x in star.x..star.x + 15 {
            for y in star.y - 12..star.y {
                self.set(x, y, AIR);
            }
        }
        for x in star.x..star.x + 12 {
            self.set(x, star.y, GRASS);
            self.set(x, star.y + 1, DIRT);
        }
        // Каменный конус снизу кончается светокристаллом.
        for k in 0..5 {
            let (left, right) = (star.x + 1 + k, star.x + 10 - k);
            let material = [DIRT, STONE, STONE, STONE, LIGHT_CRYSTAL][k as usize];
            for x in left..=right {
                self.set(x, star.y + 2 + k, material);
            }
        }
        self.protect(star.x, star.y, 12, 7);
        // Лиана с кроны сакуры на краю островка и два корешка под ним.
        let edge = star.x + 13;
        let ground = match place {
            Place::Deep => self.top(edge),
            _ => floor,
        };
        self.hang(edge, star.y - 4, ground);
        self.hang(star.x + 1, star.y + 3, star.y + 6);
        self.hang(star.x + 10, star.y + 3, star.y + 5);
        self.place_house(6, star.x + 1, star.y, 9);
        homes[4] = Cell {
            x: star.x + 10,
            y: star.y,
        };
        self.hang(well, floor - 4, bottom);
        self.signs.push(Sign {
            cell: Cell {
                x: cx + 48,
                y: floor - 1,
            },
            title: "Мурград".to_string(),
            notice: "Деревня котиков «Мурград»".to_string(),
        });
        self.village = Some(Village {
            place,
            cell,
            homes,
            star,
            burrow: Area {
                x: well - 12,
                y: bottom,
                w: 13,
                h: 1,
            },
        });
    }

    /// Участки разной ширины, между ними фонари на столбиках.
    fn place_street(&mut self, cell: Cell, homes: &mut [Cell; 6]) {
        let mut rng = Rng::new(self.seed ^ SALT);
        let span = STREET.1 - STREET.0;
        let mut lots = [9; 5];
        let mut pool = span - 4 - 45;
        for _ in 0..200 {
            if pool == 0 {
                break;
            }
            let lot = &mut lots[rng.int(0, 4) as usize];
            if *lot < 18 {
                *lot += 1;
                pool -= 1;
            }
        }
        // Стили VillageHouse.STYLES от нулевого по порядку.
        let houses: Vec<House> = (0..)
            .zip(lots)
            .map(|(style, budget)| {
                House::draft(style, false, i64::from(rng.word()), budget, self.biome)
            })
            .collect();
        let used: i32 = houses
            .iter()
            .map(|house| {
                let (left, right) = house.footprint();
                right - left
            })
            .sum();
        // Остаток делим между зазорами, лишние клетки — внутренним.
        let free = (span - used).max(0);
        let mut gaps = [free / 6; 6];
        for i in 0..free as usize % 6 {
            gaps[1 + i % 4] += 1;
        }
        let mut x = cell.x + STREET.0 + gaps[0];
        for (i, house) in houses.into_iter().enumerate() {
            let (left, right) = house.footprint();
            let corner = Cell {
                x: x - left,
                y: cell.y,
            };
            // Третий дом — героя, у него жителя нет.
            if let Some(owner) = [Some(0), Some(1), None, Some(3), Some(5)][i] {
                homes[owner] = Cell {
                    x: corner.x + house.owner_col(),
                    y: cell.y,
                };
            }
            self.houses.push(Lot {
                cell: corner,
                house,
            });
            x += right - left;
            if i < 4 {
                let post = x + gaps[i + 1] / 2;
                let free = |side: i32| {
                    let (x, y) = (post + side, cell.y - LANTERN);
                    self.tile(x, y) == AIR && !self.is_protected(x, y)
                };
                let side = if free(1) { 1 } else { -1 };
                self.place_lamp(Cell { x: post, y: cell.y }, side);
            }
            x += gaps[i + 1];
        }
    }

    /// Сам фонарь — обычная клетка, его можно забрать и повесить обратно.
    pub(super) fn place_lamp(&mut self, post: Cell, side: i32) {
        self.lamps.push(Lamp {
            post,
            side,
            houses: self.houses.len(),
        });
        if self.tile(post.x + side, post.y - LANTERN) == AIR {
            self.set(post.x + side, post.y - LANTERN, LIGHT_CRYSTAL);
        }
    }

    fn place_house(&mut self, style: u8, x: i32, y: i32, budget: i32) {
        let seed = self.seed ^ (SALT + i64::from(style) * 7919);
        self.houses.push(Lot {
            cell: Cell { x, y },
            house: House::draft(style, false, seed, budget, self.biome),
        });
    }

    /// Летучий остров: дёрн, земля и камень, к краям тоньше, снизу светокристаллы.
    fn raise_island(&mut self, site: Cell) {
        let (left, right) = (site.x - HALF - 2, site.x + HALF + 2);
        let (depth, belly, gap) = ISLAND;
        let ground = site.y + depth + belly + gap;
        for x in left..=right {
            for y in (site.y - CAVE - 4).max(1)..site.y {
                self.set(x, y, AIR);
            }
            let edge = (x - left).min(right - x);
            let slab = (depth - (6 - edge.min(6)) * 2).max(2);
            let u = f64::from(x - site.x) / f64::from(HALF + 2);
            let depth = slab + (f64::from(belly) * (1.0 - u * u) + 0.5) as i32;
            // Земля под островом опускается, будто он поднялся из неё.
            if self.top(x) < ground {
                for y in self.top(x)..ground {
                    self.set(x, y, AIR);
                }
                self.set(x, ground, GRASS);
                for y in ground + 1..ground + 4 {
                    if matches!(self.tile(x, y), AIR | STONE) {
                        self.set(x, y, DIRT);
                    }
                }
                self.surface[x as usize] = ground as u8;
            }
            for k in 0..depth {
                let material = match k {
                    0 => GRASS,
                    1..=3 => DIRT,
                    _ => STONE,
                };
                self.set(x, site.y + k, material);
            }
            if edge >= 3 && (x - left) % 9 == 4 {
                self.set(x, site.y + depth, LIGHT_CRYSTAL);
            }
        }
        self.protect(left, site.y, right - left + 1, depth + belly);
    }

    /// Свод к краям ниже, вокруг — камень вместо воды и лавы, на своде фонари.
    fn carve_cave(&mut self, site: Cell) {
        let (left, right) = (site.x - HALF - 2, site.x + HALF + 2);
        let top = site.y - CAVE;
        for x in (left - 3).max(1)..=(right + 3).min(W - 2) {
            for y in (top - 3).max(1)..=(site.y + 3).min(H - 4) {
                if matches!(self.tile(x, y), WATER | LAVA) {
                    self.set(x, y, STONE);
                }
            }
        }
        for x in left..=right {
            let edge = (x - left).min(right - x);
            let roof = top + (4 - edge / 2).max(0);
            for y in roof..site.y {
                self.set(x, y, AIR);
            }
            self.set(x, site.y, GRASS);
            for y in site.y + 1..site.y + 4 {
                self.set(x, y, DIRT);
            }
            if edge >= 4 && (x - left) % 8 == 4 {
                self.set(x, roof, LIGHT_CRYSTAL);
            }
        }
        self.protect(left, site.y, right - left + 1, 3);
    }

    /// Ближе gap столбцов к площадке деревни, к дому того, кто стучит на звезде, или к островку нового мира.
    pub(crate) fn beside_village(&self, x: i32, gap: i32) -> bool {
        self.village
            .as_ref()
            .is_some_and(|village| (x - village.cell.x).abs() < HALF + gap)
            || self.beside_den(x, gap)
            || self.under_isle(x, gap)
    }

    /// Лиана от верхней клетки до ряда bottom, не включая его.
    pub(super) fn hang(&mut self, x: i32, top: i32, bottom: i32) {
        self.village_lianas.push(Liana {
            top: Cell { x, y: top },
            len: bottom - top,
            anchor: None,
        });
    }
}
