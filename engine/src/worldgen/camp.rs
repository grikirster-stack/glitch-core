//! Шаг 9: ровная площадка лагеря с полом, терминалами и стартовым сундуком.

use super::{Cell, Machine, Terminal, World, CAMP, H, W};
use crate::catalog::Item;
use crate::inventory::Stack;
use crate::terrain::tile::*;

const HALF: i32 = 17;

impl World {
    pub(super) fn place_camp(&mut self) {
        self.flatten(CAMP, HALF, None);
        let base = self.top(CAMP);
        for x in CAMP - 12..=CAMP + 12 {
            self.set(x, base, STEEL);
            self.set(x, base + 1, STEEL);
        }
        let y = base - 1;
        self.camp = Cell { x: CAMP, y };
        self.set(CAMP, y, AIR);
        let chest = Cell { x: CAMP - 10, y };
        self.set(chest.x, y, AIR);
        // Радужное ядро лежит в сундуке, игрок сам решает, куда его поставить.
        let kit = [(Item::LAMP, 3), (Item::COAL, 8), (Item::RAINBOW_CORE, 1)];
        let kit = kit.map(|(item, count)| Stack::new(item, count));
        let kit = Machine::Chest {
            items: kit.to_vec(),
            permanent: true,
        };
        self.place_machine(chest, kit);
        for (chapter, x) in [CAMP - 6, CAMP + 6].into_iter().enumerate() {
            self.set(x, y, TERMINAL);
            self.terminals.push(Terminal {
                cell: Cell { x, y },
                chapter: Some(chapter as u8),
            });
        }
        for dx in [3, 11] {
            self.set(CAMP - dx, y, LIGHT_CRYSTAL);
            self.set(CAMP + dx, y, LIGHT_CRYSTAL);
        }
        for dx in [2, 5, 9] {
            self.set(CAMP - dx, y, PANEL);
            self.set(CAMP + dx, y, PANEL);
        }
        self.vents.push(Cell { x: CAMP - 13, y });
    }

    /// Ровный грунт и открытое небо над ним. Пол — на заданной высоте, а без неё —
    /// по самой высокой траве площадки.
    pub(super) fn flatten(&mut self, cx: i32, half: i32, floor: Option<i32>) {
        let columns = (cx - half).max(0)..=(cx + half).min(W - 1);
        let highest = columns.clone().map(|x| self.top(x)).min().unwrap();
        let base = floor.unwrap_or(highest);
        for x in columns {
            // Если площадку срезали глубже прежней травы, засыпаем и её.
            let bottom = (base + 16).max(floor.map_or(0, |_| self.top(x) + 1));
            self.surface[x as usize] = base as u8;
            for y in 0..bottom.min(H) {
                let material = match y - base {
                    ..0 => AIR,
                    0 => GRASS,
                    1..=3 => DIRT,
                    _ => STONE,
                };
                self.set(x, y, material);
            }
        }
    }
}
