//! Один проход сеятеля из MapEditor. Все проходы до отпускания кнопки
//! составляют один мазок, но у генератора случайных чисел свой ход.
use super::{area::PLANT_TIER, Brush, History, Tools};
use crate::{catalog::Tile, paws, rng::Rng, world::GameWorld, worldgen::Cell};

const SEED: i64 = 20261210;

/// Круг под кистью в порядке обхода MapEditor.sow_cells. Край карты
/// не обрезаем: семечко тратит попытку даже за пределами мира.
pub fn sow_cells(center: Cell, size: i64) -> impl Iterator<Item = Cell> {
    let n = size.clamp(1, 9) as i32;
    let half = n / 2;
    (-half..n - half).flat_map(move |dy| {
        (-half..n - half)
            .filter(move |&dx| 4 * (dx * dx + dy * dy) <= n * n)
            .map(move |dx| Cell {
                x: center.x.wrapping_add(dx),
                y: center.y.wrapping_add(dy),
            })
    })
}

impl History {
    /// Состояние для сверки с Godot. Отмена и повтор его не перематывают.
    pub fn sow_state(&self) -> i64 {
        self.seed_rng
            .as_ref()
            .map_or_else(|| Rng::new(SEED).state(), Rng::state)
    }

    /// Один импульс без соединительной линии. Возвращает число изменений
    /// и объяснение отказа. Закрывает мазок обычный History::finish.
    pub fn sow(
        &mut self,
        world: &mut GameWorld,
        tools: &Tools,
        center: Cell,
        remove: bool,
    ) -> (usize, Option<&'static str>) {
        self.fragments.clear();
        if !world.is_workshop() {
            return (0, None);
        }
        let Some(brush) = tools.brush() else {
            return (
                0,
                Some("Сеятель пуст: выбери в палитре руду или другой блок."),
            );
        };
        let cells = sow_cells(center, tools.size());
        let chance = tools.seed_chance();
        let mut roll = |p| {
            self.seed_rng
                .get_or_insert_with(|| Rng::new(SEED))
                .chance(p)
        };
        let denied = self.active.denied;
        let mut n = 0;
        match (brush, brush.seed_kind()) {
            // Обратный проход семечком работает как обычный ластик.
            (_, Some(_)) if remove => {
                for c in cells {
                    if paws::inside((c.x, c.y))
                        && self
                            .active
                            .erase(world, c, &mut self.garden, &mut self.fragments)
                    {
                        n += 1;
                    }
                }
                self.erased += n as u64;
            }
            (_, Some(kind)) => {
                let signed = matches!(brush, Brush::SeedDna(_));
                for c in cells {
                    if !roll(chance * 2.)
                        || world.check_grove(kind, c, PLANT_TIER).is_err()
                        || world.building_at(c).is_some()
                    {
                        continue;
                    }
                    if let Ok(i) = world.paint_plant(c, kind, signed) {
                        self.active.step.planted.push(i);
                        n += 1;
                    }
                }
                self.seeded += n as u64;
            }
            (Brush::Tile(tile), _) if world.cells.solid(tile.0) => {
                for c in cells {
                    if !paws::inside((c.x, c.y))
                        || world.building_at(c).is_some()
                        || world.land.terminals.iter().any(|t| t.cell == c)
                    {
                        continue;
                    }
                    let old = Tile(world.cells.tile(c.x, c.y));
                    // Для руды бросок нужен только на подходящей породе.
                    let changed = if remove {
                        old == tile && tile != Tile::STONE && self.active.set(world, c, Tile::STONE)
                    } else {
                        old != tile
                            && matches!(
                                old,
                                Tile::STONE | Tile::DIRT | Tile::SAND | Tile::SANDSTONE
                            )
                            && roll(chance)
                            && self.active.set(world, c, tile)
                    };
                    if changed {
                        n += 1;
                    }
                }
                self.seeded += n as u64;
            }
            _ => self
                .active
                .deny("Сеют твёрдые блоки и семечки: постройки, воду и лаву кладёт кисть."),
        }
        (
            n,
            if denied.is_none() {
                self.active.denied
            } else {
                None
            },
        )
    }
}

#[test]
fn circle_includes_cells_outside_the_map_in_row_order() {
    let corner = Cell { x: 0, y: 0 };
    for (size, count) in [(1, 1), (3, 9), (5, 21), (7, 37), (9, 69)] {
        assert_eq!(sow_cells(corner, size).count(), count);
    }
    assert!(sow_cells(corner, 5).take(4).map(|c| (c.x, c.y)).eq([
        (-1, -2),
        (0, -2),
        (1, -2),
        (-2, -1)
    ]));
}
