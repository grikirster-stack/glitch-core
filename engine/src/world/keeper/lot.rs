//! Постройка жребием: восемь заготовок случайных размеров из тех блоков, которых хватает (tools/server/keeper_head.py). По ним
//! сосед строит, когда придумать за него некому.

use super::head::{check, Plan};
use crate::rng::Rng;
use alloc::{string::String, vec, vec::Vec};

/// Из чего заготовка: стены, украшения и верх.
const PARTS: [char; 3] = ['A', 'B', 'C'];

/// Клетки заготовки, ряд за рядом.
struct Grid {
    wide: i32,
    tall: i32,
    cells: Vec<char>,
}

impl Grid {
    fn new(wide: i32, tall: i32) -> Self {
        Self {
            wide,
            tall,
            cells: vec!['.'; (wide * tall) as usize],
        }
    }

    fn put(&mut self, x: i32, y: i32, part: char) {
        if (0..self.wide).contains(&x) && (0..self.tall).contains(&y) {
            self.cells[(y * self.wide + x) as usize] = part;
        }
    }

    fn row(&mut self, y: i32, part: char) {
        (0..self.wide).for_each(|x| self.put(x, y, part));
    }

    /// Две стены по краям, от этого ряда до земли.
    fn walls(&mut self, top: i32, part: char) {
        for y in top..self.tall {
            self.put(0, y, part);
            self.put(self.wide - 1, y, part);
        }
    }

    fn count(&self, part: char) -> u32 {
        self.cells.iter().filter(|&&cell| cell == part).count() as u32
    }

    fn rows(&self) -> Vec<String> {
        let rows = self.cells.chunks(self.wide as usize);
        rows.map(|row| row.iter().collect()).collect()
    }
}

/// Число от `least` до `most`, но не больше, чем помещается.
fn side(rng: &mut Rng, least: i32, most: i32, fits: i32) -> i32 {
    rng.int(least.min(fits), most.min(fits))
}

type Template = fn(&mut Rng, i32, i32) -> Grid;

const TEMPLATES: [(&str, Template); 8] = [
    ("Башня", tower),
    ("Мост", bridge),
    ("Пирамида", pyramid),
    ("Домик", house),
    ("Арка", gate),
    ("Крепостная стена", rampart),
    ("Дерево", tree),
    ("Лестница", stairs),
];

/// Название заготовки или её повтора: «Мост», «Мост 2». Его придумали мы, а не модель, и читать его можно всем.
pub(in crate::world) fn is_template(name: &str) -> bool {
    let name = name.trim_end_matches(|sign: char| sign.is_ascii_digit());
    TEMPLATES.iter().any(|(known, _)| *known == name.trim_end())
}

impl Plan {
    /// Как зовут постройки по заготовкам.
    pub fn templates() -> impl Iterator<Item = &'static str> {
        TEMPLATES.iter().map(|&(name, _)| name)
    }
}

fn tower(rng: &mut Rng, wide: i32, tall: i32) -> Grid {
    let wide = if wide >= 5 && rng.chance(0.5) { 5 } else { 3 };
    let mut grid = Grid::new(wide, side(rng, 5, 10, tall));
    grid.walls(1, 'A');
    grid.row(0, 'C');
    grid.row(grid.tall - 1, 'A');
    if grid.tall >= 6 {
        grid.row(grid.tall / 2, 'A');
    }
    grid.put(wide / 2, 1, 'B');
    grid
}

fn bridge(rng: &mut Rng, wide: i32, tall: i32) -> Grid {
    let wide = side(rng, 7, 14, wide);
    let mut grid = Grid::new(wide, side(rng, 4, 6, tall));
    grid.walls(1, 'A');
    grid.row(1, 'B');
    grid.put(0, 0, 'C');
    grid.put(wide - 1, 0, 'C');
    if wide >= 11 {
        (1..grid.tall).for_each(|y| grid.put(wide / 2, y, 'A'));
    }
    grid
}

fn pyramid(rng: &mut Rng, wide: i32, tall: i32) -> Grid {
    let levels = side(rng, 3, 6, tall.min((wide + 1) / 2));
    let mut grid = Grid::new(levels * 2 - 1, levels);
    for level in 0..levels {
        let part = if level % 2 == 0 { 'A' } else { 'B' };
        for x in level..grid.wide - level {
            grid.put(x, levels - 1 - level, part);
        }
    }
    grid.put(levels - 1, 0, 'C');
    grid
}

fn house(rng: &mut Rng, wide: i32, tall: i32) -> Grid {
    let wide = side(rng, 3, 5, (wide - 1) / 2) * 2 + 1;
    let walls = if tall >= 6 { 4 } else { 3 };
    let roof = ((wide + 1) / 2).min(tall - walls).max(1);
    let mut grid = Grid::new(wide, walls + roof);
    // Нижний ряд крыши — во всю ширину, каждый следующий уже на клетку с каждой стороны.
    for level in 0..roof {
        for x in level..wide - level {
            grid.put(x, roof - 1 - level, 'C');
        }
    }
    grid.walls(roof, 'A');
    grid.row(grid.tall - 1, 'A');
    // Окно в левой стене, а в правой — проём: стена над ним висит на крыше.
    grid.put(0, roof, 'B');
    for y in grid.tall - 3..grid.tall - 1 {
        grid.put(wide - 1, y, '.');
    }
    grid
}

fn gate(rng: &mut Rng, wide: i32, tall: i32) -> Grid {
    let wide = side(rng, 7, 12, wide);
    let mut grid = Grid::new(wide, side(rng, 5, 7, tall));
    for y in 1..grid.tall {
        for x in [0, 1, wide - 2, wide - 1] {
            grid.put(x, y, 'A');
        }
    }
    grid.row(1, 'B');
    grid.put(0, 0, 'C');
    grid.put(wide - 1, 0, 'C');
    grid
}

fn rampart(rng: &mut Rng, wide: i32, tall: i32) -> Grid {
    let wide = side(rng, 8, 14, wide);
    let mut grid = Grid::new(wide, side(rng, 4, 5, tall));
    (1..grid.tall).for_each(|y| grid.row(y, 'A'));
    (0..wide).step_by(2).for_each(|x| grid.put(x, 0, 'C'));
    // Проход, а над ним — украшение.
    let door = wide / 2;
    (grid.tall - 3..grid.tall).for_each(|y| grid.put(door, y, '.'));
    if grid.tall >= 5 {
        grid.put(door, 1, 'B');
    }
    grid
}

fn tree(rng: &mut Rng, wide: i32, tall: i32) -> Grid {
    let wide = if wide >= 7 && rng.chance(0.5) { 7 } else { 5 };
    let mut grid = Grid::new(wide, 3 + side(rng, 2, 4, tall - 3));
    (1..wide - 1).for_each(|x| grid.put(x, 0, 'C'));
    grid.row(1, 'C');
    grid.row(2, 'C');
    grid.put(wide / 2, 1, 'B');
    (3..grid.tall).for_each(|y| grid.put(wide / 2, y, 'A'));
    grid
}

fn stairs(rng: &mut Rng, wide: i32, tall: i32) -> Grid {
    let steps = side(rng, 4, 8, wide.min(tall));
    let mut grid = Grid::new(steps, steps);
    for step in 0..steps {
        let y = steps - 1 - step;
        (step..steps).for_each(|x| grid.put(x, y, 'A'));
        grid.put(step, y, 'B');
    }
    grid.put(steps - 1, 0, 'C');
    grid
}

/// Собрать постройку из этих блоков. Сперва заготовки во всю площадку, потом поменьше: на большую блоков может и не
/// хватить (`lottery_build`). Прежние названия — `known`, последнее в конце: строить то же самое подряд он не станет. `None` —
/// не хватает ни на какую.
pub(super) fn invent(
    rng: &mut Rng,
    (wide, tall): (i32, i32),
    blocks: &[(String, Option<u32>)],
    known: &[String],
) -> Option<Plan> {
    let last_built = |name: &str| known.iter().rposition(|old| old.starts_with(name));
    let small = (6, 4);
    let middle = ((wide * 2 / 3).max(small.0), (tall * 2 / 3).max(small.1));
    for (wide_now, tall_now) in [(wide, tall), middle, small] {
        let mut order = TEMPLATES;
        rng.shuffle(&mut order);
        order.sort_by_key(|(name, _)| last_built(name));
        for (name, template) in order {
            let grid = template(rng, wide_now, tall_now);
            let Some(legend) = share(rng, &grid, blocks) else {
                continue;
            };
            let plan = Plan {
                seq: 0,
                name: name.into(),
                rows: grid.rows(),
                legend,
            };
            if let Ok(plan) = check(&plan, (wide, tall), blocks) {
                return Some(plan);
            }
        }
    }
    None
}

/// Какой блок пойдёт на какую часть: любой, которого хватит. `None` — такого нет.
fn share(
    rng: &mut Rng,
    grid: &Grid,
    blocks: &[(String, Option<u32>)],
) -> Option<Vec<(String, String)>> {
    let mut left: Vec<Option<u32>> = blocks.iter().map(|&(_, count)| count).collect();
    let mut legend = Vec::new();
    for part in PARTS {
        let need = grid.count(part);
        if need == 0 {
            continue;
        }
        let fits = |&i: &usize| left[i].is_none_or(|count| count >= need);
        let fits: Vec<usize> = (0..blocks.len()).filter(fits).collect();
        if fits.is_empty() {
            return None;
        }
        let pick = fits[rng.pick(fits.len())];
        left[pick] = left[pick].map(|count| count - need);
        legend.push((part.into(), blocks[pick].0.clone()));
    }
    Some(legend)
}

#[cfg(test)]
mod tests {
    use super::*;
    use alloc::collections::BTreeSet;

    fn blocks(counts: [Option<u32>; 3]) -> Vec<(String, Option<u32>)> {
        let names = ["STONE", "LOG", "GLASS"];
        let blocks = names.into_iter().zip(counts);
        blocks.map(|(name, count)| (name.into(), count)).collect()
    }

    /// Любая заготовка проходит ту же проверку, что и чужой рисунок, и на площадках любого размера.
    #[test]
    fn every_template_stands_on_every_site() {
        let blocks = blocks([None; 3]);
        for (wide, tall) in [(6, 4), (8, 6), (16, 10), (24, 16), (6, 16), (24, 4)] {
            for (name, template) in TEMPLATES {
                for seed in 0..40 {
                    let rng = &mut Rng::new(seed);
                    let grid = template(rng, wide, tall);
                    let plan = Plan {
                        seq: 0,
                        name: name.into(),
                        rows: grid.rows(),
                        legend: share(rng, &grid, &blocks).unwrap(),
                    };
                    let checked = check(&plan, (wide, tall), &blocks);
                    assert!(
                        checked.is_ok(),
                        "{name} {wide}×{tall}: {checked:?}\n{}",
                        plan.rows.join("\n")
                    );
                }
            }
        }
    }

    #[test]
    fn a_lot_builds_from_what_there_is_and_takes_turns() {
        let site = (16, 10);
        let mut known: Vec<String> = Vec::new();
        for round in 0..3 {
            for seed in 0..8 {
                let rng = &mut Rng::new(round * 8 + seed);
                let plan = invent(rng, site, &blocks([None; 3]), &known).unwrap();
                known.push(plan.name);
            }
            let names: BTreeSet<_> = known[known.len() - 8..].iter().collect();
            assert_eq!(names.len(), 8, "по разу каждая: {known:?}");
        }
        // Блоков в обрез — постройка меньше, но она будет.
        for seed in 0..60 {
            let few = blocks([Some(12), Some(3), Some(2)]);
            let plan = invent(&mut Rng::new(seed), site, &few, &[]).unwrap();
            assert!(check(&plan, site, &few).is_ok());
        }
        let none = blocks([Some(2), Some(1), Some(1)]);
        assert_eq!(invent(&mut Rng::new(1), site, &none, &[]), None);
    }
}
