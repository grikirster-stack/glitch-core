//! Проверки игровых свойств из tools/scenarios до расстановки руин и лагеря.
use mur_glitch_core::terrain::{tile::*, Biome, Terrain, HEIGHT, WIDTH};

const SEED: i64 = 31337;

fn count(map: &Terrain, tile: u8) -> usize {
    map.tiles.iter().filter(|&&t| t == tile).count()
}

fn spread(map: &Terrain) -> f64 {
    let rows = map.surface.map(f64::from);
    let mean = rows.iter().sum::<f64>() / WIDTH as f64;
    (rows.iter().map(|y| (y - mean).powi(2)).sum::<f64>() / WIDTH as f64).sqrt()
}

#[test]
fn mountains_are_steeper_and_richer_in_iron_city_is_flatter() {
    // biomes_three.gd сравнивает края на одном сиде.
    let meadow = Terrain::generate(SEED, Biome::Meadow);
    let mountains = Terrain::generate(SEED, Biome::Mountains);
    let city = Terrain::generate(SEED, Biome::City);
    let base = spread(&meadow);
    assert!(spread(&mountains) > 1.6 * base);
    assert!(spread(&city) < 0.6 * base);
    assert!(count(&mountains, IRON_ORE) * 5 > count(&meadow, IRON_ORE) * 6);
    let bare = (0..WIDTH)
        .filter(|&x| mountains.tiles[usize::from(mountains.surface[x]) * WIDTH + x] == STONE)
        .count();
    assert!(bare >= 3);
}

#[test]
fn low_mountains_keep_six_rows_of_bare_peaks() {
    // world.gd, PEAKS_BARE. На сиде 7331 фиксированная линия не оставляла ни одной скалы.
    let map = Terrain::generate(7331, Biome::Mountains);
    let highest = *map.surface.iter().min().unwrap();
    assert!(highest >= 30, "верхний ряд {highest}");
    for (x, &y) in map.surface.iter().enumerate() {
        let tile = map.tiles[usize::from(y) * WIDTH + x];
        assert_eq!(tile == STONE, y < highest + 6, "вершина ({x}, {y})");
    }
}

#[test]
fn hell_has_lava_instead_of_water_and_no_moss() {
    let meadow = Terrain::generate(SEED, Biome::Meadow);
    let hell = Terrain::generate(SEED, Biome::Hell);
    assert!(count(&hell, LAVA) > count(&meadow, LAVA));
    assert!(!hell.tiles.contains(&WATER));
    assert!(!hell.tiles.contains(&MOSS));
    assert!(hell.tiles.contains(&OBSIDIAN));
}

#[test]
fn forest_has_more_moss_above_ground_than_meadow() {
    // forest.gd считает только кочки непосредственно над поверхностью.
    let moss = |biome| {
        let map = Terrain::generate(SEED, biome);
        (0..WIDTH)
            .filter(|&x| map.tiles[(usize::from(map.surface[x]) - 1) * WIDTH + x] == MOSS)
            .count()
    };
    assert!(moss(Biome::Forest) > moss(Biome::Meadow));
}

#[test]
fn bones_has_sandstone_terraces_with_exposed_fossils() {
    // bones.gd, _ground и _fossils. Кость должна быть видна с тропы без копания.
    let map = Terrain::generate(SEED, Biome::Bones);
    let top = |x: usize| usize::from(map.surface[x]);
    let tile = |x: usize, y: usize| map.tiles[y * WIDTH + x];
    let columns = 8..WIDTH - 9;
    let mut steps = 0;
    let mut terraces = 0;
    let mut bands = 0;
    for x in columns.clone() {
        let y = top(x);
        let rise = y.abs_diff(top(x + 1));
        steps += usize::from(rise == 3);
        terraces += usize::from(matches!(rise, 0 | 3));
        let sandstone = (y + 1..=y + 6)
            .filter(|&row| matches!(tile(x, row), SANDSTONE | FOSSIL))
            .count();
        bands += usize::from(tile(x, y) == GRASS && sandstone >= 4);
    }
    assert!(steps >= 20 && terraces * 100 > columns.len() * 85);
    assert!(bands > columns.len() / 2);
    assert!(!map.tiles.contains(&MOSS));

    let mut fossils = 0;
    let mut exposed = 0;
    for x in 1..WIDTH - 1 {
        for y in top(x)..(top(x) + 40).min(HEIGHT - 4) {
            if tile(x, y) == FOSSIL {
                fossils += 1;
                if [x - 1, x + 1]
                    .into_iter()
                    .any(|c| y < top(c) && tile(c, y) == AIR)
                {
                    exposed += 1;
                }
            }
        }
    }
    assert!(
        fossils >= 150 && exposed >= 5,
        "костей {fossils}, видно {exposed}"
    );
}
