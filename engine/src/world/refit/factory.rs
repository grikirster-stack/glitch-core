//! Снятая фабрика (`Save.convert_legacy`, `Save.machine_refund`). До ноября 2026 котики строили буры,
//! плавильни и конвейеры. Теперь таких вещей в игре нет, и вместо них в старом мире лежит то, из чего их
//! можно было бы сделать.

use super::GameWorld;
use crate::{
    catalog::{Item, Tile},
    godot::Variant,
    inventory::Stack,
    math::Vec2,
    terrain::tile::STONE,
    world::{cell, place},
    worldgen::Cell,
};
use alloc::{vec, vec::Vec};

/// Что остаётся от одной снятой вещи, а от конвейера — от двух. Пусто — вещь в игре.
fn parts(item: Item) -> &'static [(Item, u32)] {
    match item {
        Item::COAL_GEN => &[(Item::BURNER, 1), (Item::SCRAP, 2)],
        Item::SOLAR => &[(Item::COLLECTOR, 1)],
        Item::TURRET | Item::FLOODLIGHT => &[(Item::PHAROS, 1)],
        Item::DRILL | Item::DEEP_DRILL | Item::ASSEMBLER | Item::ANALYZER | Item::INSERTER => {
            &[(Item::IRON_INGOT, 4)]
        }
        Item::BELT => &[(Item::IRON_INGOT, 1)],
        Item::SMELTER => &[(Item::STONE, 6)],
        Item::IRON_PLATE => &[(Item::IRON_INGOT, 2)],
        Item::COPPER_PLATE => &[(Item::COPPER_INGOT, 2)],
        Item::STEEL_PLATE => &[(Item::IRON_INGOT, 2), (Item::COAL, 1)],
        Item::CIRCUIT => &[(Item::COPPER_INGOT, 1), (Item::CRYSTAL, 2)],
        Item::POWER_CELL => &[(Item::IRON_INGOT, 1), (Item::CRYSTAL, 1)],
        Item::RELAY_ANTENNA => &[
            (Item::COPPER_INGOT, 6),
            (Item::GLASS, 4),
            (Item::CRYSTAL, 6),
        ],
        Item::AIRLOCK => &[
            (Item::IRON_INGOT, 4),
            (Item::COAL, 2),
            (Item::COPPER_INGOT, 1),
            (Item::CRYSTAL, 2),
        ],
        Item::COPPER_BLOCK => &[(Item::COPPER_INGOT, 4)],
        Item::IRON_BLOCK => &[(Item::IRON_INGOT, 4)],
        Item::CRYSTAL_BLOCK => &[(Item::CRYSTAL, 3)],
        _ => &[],
    }
}

/// Что лежит вместо этой стопки. Вещь, которая есть в игре, остаётся собой.
pub(in crate::world) fn recycle(stack: Stack) -> Vec<Stack> {
    let parts = parts(stack.item);
    if parts.is_empty() || stack.is_empty() {
        return vec![stack];
    }
    let count = match stack.item {
        Item::BELT => stack.count.div_ceil(2),
        _ => stack.count,
    };
    let parts = parts.iter();
    let parts = parts.map(|&(item, each)| Stack::new(item, count.saturating_mul(each)));
    parts.collect()
}

/// Вещи вместо построек, которых больше нет. Конвейер считаем весь сразу, иначе за каждую его клетку
/// давали бы по слитку.
pub(in crate::world) fn refund(records: &[Variant]) -> Vec<Stack> {
    let mut belts = 0;
    let mut refund = Vec::new();
    for record in records {
        let item = match record.text("kind", "") {
            _ if record.get("cell").and_then(cell).is_none() => continue,
            "Belt" => {
                belts += 1;
                continue;
            }
            "CoalGen" => Item::COAL_GEN,
            "Solar" => Item::SOLAR,
            "Turret" => Item::TURRET,
            "Floodlight" => Item::FLOODLIGHT,
            "Drill" => Item::DRILL,
            "DeepDrill" => Item::DEEP_DRILL,
            "Assembler" => Item::ASSEMBLER,
            "Analyzer" => Item::ANALYZER,
            "Inserter" => Item::INSERTER,
            "Smelter" => Item::SMELTER,
            _ => continue,
        };
        refund.extend(recycle(Stack::new(item, 1)));
    }
    if belts > 0 {
        refund.extend(recycle(Stack::new(Item::BELT, belts)));
    }
    refund
}

impl GameWorld {
    /// Шлюзы и блоки фабрики становятся камнем.
    pub(super) fn wall_up_factory(&mut self) {
        const GONE: [Tile; 5] = [
            Tile::AIRLOCK,
            Tile::AIRLOCK_OPEN,
            Tile::COPPER_BLOCK,
            Tile::IRON_BLOCK,
            Tile::CRYSTAL_BLOCK,
        ];
        for i in 0..self.cells.tiles().len() {
            if GONE.contains(&Tile(self.cells.tiles()[i])) {
                let Cell { x, y } = place(i);
                self.set_tile(x, y, STONE);
            }
        }
    }

    /// Снятые вещи в рюкзаке. Первая часть занимает ту же ячейку, остальным ищем место.
    pub(in crate::world) fn recycle_bag(&mut self) {
        let mut spare = Vec::new();
        for slot in &mut self.bag.slots {
            let mut parts = recycle(*slot).into_iter();
            *slot = parts.next().unwrap_or(Stack::EMPTY);
            spare.extend(parts);
        }
        for stack in spare {
            let left = self.bag.add(&self.catalog, stack);
            if !left.is_empty() {
                self.drops.toss(left, self.hero.position);
            }
        }
    }

    /// Вещи снятых построек — в ближний к лагерю сундук, а что не влезло — на землю у капсулы.
    pub(in crate::world) fn stash(&mut self, refund: Vec<Stack>) {
        let camp = self.land.camp;
        let chests = (0..self.buildings.len()).filter(|&i| self.buildings[i].chest.is_some());
        let chest = chests.min_by_key(|&i| {
            let Cell { x, y } = self.buildings[i].cell;
            (x - camp.x).abs() + (y - camp.y).abs()
        });
        let ground = Vec2::new(
            f64::from(camp.x * 16 + 8),
            f64::from(camp.y * 16 + 8) + 20.0,
        );
        for stack in refund {
            let mut left = stack.count;
            while let Some(i) = chest.filter(|_| left > 0) {
                if self.buildings[i].receive(&self.catalog, stack.item) != Some(true) {
                    break;
                }
                left -= 1;
            }
            if left > 0 {
                self.drops.toss(Stack::new(stack.item, left), ground);
            }
        }
    }
}
