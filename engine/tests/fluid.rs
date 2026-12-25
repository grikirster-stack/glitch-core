//! Игровые свойства воды и лавы из tools/scenarios — fluid, fluid_pools, lava, lava_quench.
//! Стенды стоят в пустом мире, рельеф на результат не влияет.
use mur_glitch_core::{
    catalog::Catalog,
    cells::{Cells, LAVA_FULL, WATER_FULL},
    terrain::{tile::*, Biome, HEIGHT, WIDTH},
};

const FLOOR: i32 = 100;
const LEFT: i32 = 200;

fn catalog() -> Catalog {
    Catalog::new(Biome::Meadow)
}

fn empty() -> Cells {
    Cells::new(&catalog(), vec![AIR; WIDTH * HEIGHT].into())
}

fn fill(cells: &mut Cells, x: std::ops::Range<i32>, y: std::ops::Range<i32>, tile: u8) {
    for row in y {
        for column in x.clone() {
            cells.set_tile(column, row, tile);
        }
    }
}

/// Яма между двумя стенками: внутри `width` клеток, пол на ряду `FLOOR`.
fn pit(width: i32, depth: i32) -> Cells {
    let mut cells = empty();
    fill(
        &mut cells,
        LEFT - 1..LEFT + width + 1,
        FLOOR - depth..FLOOR + 1,
        STONE,
    );
    fill(&mut cells, LEFT..LEFT + width, FLOOR - depth..FLOOR, AIR);
    cells
}

fn seconds(cells: &mut Cells, time: f64) {
    for _ in 0..(time * 60.0) as u32 {
        cells.step();
    }
}

fn row(cells: &Cells, width: i32, y: i32) -> Vec<u8> {
    (LEFT..LEFT + width).map(|x| cells.water_at(x, y)).collect()
}

fn all_water(cells: &Cells) -> u32 {
    cells.water().iter().map(|&level| u32::from(level)).sum()
}

fn all_lava(cells: &Cells) -> u32 {
    cells.lava().iter().map(|&level| u32::from(level)).sum()
}

#[test]
fn water_stays_put_on_flat_ground() {
    let mut cells = empty();
    fill(&mut cells, LEFT..LEFT + 48, FLOOR..FLOOR + 1, STONE);
    cells.set_tile(LEFT + 21, FLOOR - 1, STONE);
    cells.set_water(LEFT + 24, FLOOR - 1, WATER_FULL);
    seconds(&mut cells, 2.0);
    assert_eq!(all_water(&cells), 8);
    assert_eq!(
        cells.water_at(LEFT + 24, FLOOR - 1),
        8,
        "ровная земля держит столбик"
    );

    // Ямка через клетку от воды: по ровному месту она до неё не доползает.
    cells.set_tile(LEFT + 26, FLOOR + 1, STONE);
    cells.set_tile(LEFT + 26, FLOOR, AIR);
    seconds(&mut cells, 2.0);
    assert_eq!(cells.water_at(LEFT + 24, FLOOR - 1), 8);
}

#[test]
fn water_on_the_rim_flows_into_a_dip_dug_beside_it() {
    let rim = LEFT + 24;
    for dip in [rim - 1, rim + 1] {
        let mut cells = empty();
        fill(&mut cells, LEFT..LEFT + 48, FLOOR..FLOOR + 3, STONE);
        cells.set_water(rim, FLOOR - 1, WATER_FULL);
        seconds(&mut cells, 1.0);
        assert_eq!(cells.water_at(rim, FLOOR - 1), 8);

        // Ямка от воды наискосок снизу, среди четырёх соседей её нет.
        cells.set_tile(dip, FLOOR, AIR);
        seconds(&mut cells, 2.0);
        assert_eq!(cells.water_at(rim, FLOOR - 1), 0);
        assert_eq!(cells.water_at(dip, FLOOR), 8);

        // Полная ямка больше не берёт. Углубили — ушло и то, что ждало сверху.
        cells.set_water(rim, FLOOR - 1, WATER_FULL);
        seconds(&mut cells, 1.0);
        assert_eq!(row(&cells, 48, FLOOR - 1).iter().sum::<u8>(), 8);
        cells.set_tile(dip, FLOOR + 1, AIR);
        seconds(&mut cells, 2.0);
        assert_eq!(cells.water_at(dip, FLOOR), 8);
        assert_eq!(cells.water_at(dip, FLOOR + 1), 8);
        assert_eq!(all_water(&cells), 16);
    }
}

#[test]
fn pits_up_to_the_search_limit_fill_to_the_far_wall() {
    for width in [12, 16, 24, 32, 48] {
        let mut cells = pit(width, 2);
        // Как в fluid_pools.gd: две порции на клетку дна, новое ведро — сразу за прежним.
        for _ in 0..width / 4 {
            while cells.water_at(LEFT, FLOOR - 2) > 0 {
                cells.step();
            }
            cells.set_water(LEFT, FLOOR - 2, WATER_FULL);
        }
        seconds(&mut cells, 4.0 + 0.4 * f64::from(width));
        let levels = row(&cells, width, FLOOR - 1);
        assert!(!levels.contains(&0), "яма {width}: {levels:?}");
        assert_eq!(all_water(&cells), (width / 4 * 8) as u32, "яма {width}");
    }
}

#[test]
fn small_amount_in_a_wide_pit_is_a_visible_puddle_not_a_film() {
    for amount in [2, 8] {
        let mut cells = pit(27, 2);
        cells.pour(LEFT + 13, FLOOR - 1, amount);
        seconds(&mut cells, 3.0);
        let wet: Vec<u8> = row(&cells, 27, FLOOR - 1)
            .into_iter()
            .filter(|&level| level > 0)
            .collect();
        assert!(wet.iter().all(|&level| level >= 2), "{wet:?}");
        assert!(wet.len() as i32 <= amount / 2, "{wet:?}");
        assert_eq!(all_water(&cells), amount as u32);
    }
}

#[test]
fn one_portion_is_an_invisible_film() {
    let mut cells = pit(3, 1);
    for (level, tile) in [(5, WATER), (1, AIR), (2, WATER), (0, AIR)] {
        cells.set_water(LEFT, FLOOR - 1, level);
        assert_eq!(cells.tile(LEFT, FLOOR - 1), tile, "уровень {level}");
    }
}

#[test]
fn block_pushes_water_up_and_bucket_takes_it_from_the_surface() {
    let mut cells = pit(9, 5);
    fill(&mut cells, LEFT..LEFT + 9, FLOOR - 4..FLOOR, WATER);
    let full = 9 * 4 * 8;
    cells.set_tile(LEFT + 4, FLOOR - 1, STONE);
    assert_eq!(all_water(&cells), full, "вода из-под блока не пропала");
    seconds(&mut cells, 3.0);
    let top = row(&cells, 9, FLOOR - 5);
    assert_eq!(top.iter().sum::<u8>(), 8);
    assert!(
        top.iter().all(|&level| level <= 1),
        "горб разошёлся: {top:?}"
    );

    assert_eq!(cells.scoop(LEFT, FLOOR - 4, 8), 8);
    assert_eq!(all_water(&cells), full - 8);
    // Воды меньше, чем просит ведро, — не берём ничего.
    let mut puddle = pit(3, 1);
    puddle.pour(LEFT, FLOOR - 1, 5);
    assert_eq!(puddle.scoop(LEFT, FLOOR - 1, 8), 0);
    assert_eq!(all_water(&puddle), 5);
}

#[test]
fn water_vanishes_only_when_it_has_nowhere_to_go() {
    let mut cells = empty();
    fill(&mut cells, LEFT..LEFT + 5, FLOOR..FLOOR + 5, STONE);
    cells.set_tile(LEFT + 2, FLOOR + 2, WATER);
    assert_eq!(all_water(&cells), 8);
    cells.set_tile(LEFT + 2, FLOOR + 2, STONE);
    assert_eq!(all_water(&cells), 0);
}

#[test]
fn lava_falls_and_spreads_thickly_without_losing_volume() {
    let mut cells = pit(11, 9);
    cells.set_tile(LEFT + 5, FLOOR - 9, LAVA);
    cells.set_tile(LEFT + 6, FLOOR - 9, LAVA);
    seconds(&mut cells, 4.0);
    assert_eq!(all_lava(&cells), 2 * u32::from(LAVA_FULL));
    assert_eq!(cells.tile(LEFT + 5, FLOOR - 9), AIR);
    let width = (LEFT..LEFT + 11)
        .filter(|&x| cells.tile(x, FLOOR - 1) == LAVA)
        .count();
    assert!((2..=6).contains(&width), "лава растеклась на {width}");
}

#[test]
fn bucket_on_lava_makes_four_stones_and_turns_to_steam() {
    let mut cells = pit(26, 7);
    fill(&mut cells, LEFT..LEFT + 26, FLOOR - 2..FLOOR, LAVA);
    cells.pour(LEFT + 1, FLOOR - 3, i32::from(WATER_FULL));
    let top: Vec<u8> = (LEFT..LEFT + 5).map(|x| cells.tile(x, FLOOR - 2)).collect();
    assert_eq!(top, [STONE, STONE, STONE, STONE, LAVA]);
    assert_eq!((cells.stats.cooled, cells.stats.boiled), (4, 8));
    seconds(&mut cells, 2.0);
    assert_eq!((cells.stats.cooled, all_water(&cells)), (4, 0));

    // Лавы на одну клетку: лишняя вода остаётся лужей.
    let mut cells = pit(3, 3);
    cells.set_tile(LEFT + 1, FLOOR, LAVA);
    cells.pour(LEFT + 1, FLOOR - 1, i32::from(WATER_FULL));
    assert_eq!(cells.tile(LEFT + 1, FLOOR), STONE);
    assert_eq!((cells.stats.boiled, all_water(&cells)), (2, 6));
}

#[test]
fn reloaded_world_flows_exactly_as_if_it_was_never_closed() {
    for before in [1, 7, 20] {
        let mut cells = pit(40, 12);
        fill(&mut cells, LEFT..LEFT + 9, FLOOR - 12..FLOOR - 4, WATER);
        for _ in 0..before {
            cells.step();
        }
        let mut loaded = Cells::restore(
            &catalog(),
            cells.tiles().into(),
            cells.water().into(),
            cells.water_queue(),
            f64::from(before % 3) / 60.0,
        );
        for step in 0..240 {
            loaded.step();
            cells.step();
            assert!(loaded.water() == cells.water(), "{before} + {step}");
        }
        assert_eq!(all_water(&cells), 9 * 8 * 8);
    }
}
