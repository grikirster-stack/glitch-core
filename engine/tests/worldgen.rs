//! Свойства мира после руин, лагеря и вентиляции. Полная сверка с Godot — verify_world.
use mur_glitch_core::lore::{Lore, ROLES};
use mur_glitch_core::terrain::{tile::*, Biome, WIDTH};
use mur_glitch_core::worldgen::World;
use std::collections::HashSet;
use std::sync::OnceLock;

const SEEDS: [i64; 4] = [31337, 4242, 12345, -5];
const ELYTRA: u16 = 55;

/// Общие для всех тестов миры, генератор в отладочной сборке небыстрый.
fn worlds() -> &'static [World] {
    static WORLDS: OnceLock<Vec<World>> = OnceLock::new();
    WORLDS.get_or_init(|| {
        SEEDS
            .into_iter()
            .flat_map(|seed| Biome::ALL.map(|biome| World::generate(seed, biome)))
            .collect()
    })
}

fn top(world: &World, x: i32) -> i32 {
    i32::from(world.surface[x as usize])
}

#[test]
fn stations_are_intact_and_deep() {
    // ruin_intact.gd, до деревни, озёр и курорта.
    for world in worlds() {
        let place = format!("{} {}", world.seed, world.biome.id());
        assert_eq!(world.ruins.len(), 7, "{place}");
        for (i, ruin) in world.ruins.iter().enumerate() {
            let room = ruin.cx - ruin.half + 1..ruin.cx + ruin.half;
            for x in ruin.cx - ruin.half..=ruin.cx + ruin.half {
                assert_eq!(world.tile(x, ruin.floor - 5), PANEL, "{place}, потолок");
                assert_eq!(world.tile(x, ruin.floor), STEEL, "{place}, пол");
                assert!(ruin.floor - top(world, x) >= 9, "{place}, руина {i}");
            }
            for x in room.clone() {
                assert_eq!(world.tile(x, ruin.floor - 4), AIR, "{place}, комната");
            }
            // В комнате есть сундук, табличка и место встать у сундука.
            for cell in [ruin.chest, ruin.sign] {
                assert!(room.contains(&cell.x) && cell.y == ruin.floor - 1);
                assert_eq!(world.tile(cell.x, cell.y), AIR);
            }
            let near = [-1, 1].map(|dx| world.tile(ruin.chest.x + dx, ruin.chest.y));
            assert!(near.contains(&AIR), "{place}, руина {i}");
            let desk = world.terminals[i];
            assert_eq!(world.tile(desk.cell.x, desk.cell.y), TERMINAL);
            assert_eq!(usize::from(desk.chapter), i + 2);
            assert!((desk.cell.x - ruin.chest.x).abs() >= 2);
        }
    }
}

#[test]
fn caches_hold_three_to_six_kinds_and_a_rare_find() {
    // ruin_cache.gd. Редкие элитры лежат сверх обычного набора.
    let mut elytra = 0;
    for world in worlds() {
        for ruin in &world.ruins {
            let chest = world.chests.iter().find(|c| c.cell == ruin.chest).unwrap();
            let rare = chest.items.iter().any(|s| s.item == ELYTRA);
            let kinds: HashSet<_> = chest.items.iter().map(|s| s.item).collect();
            assert_eq!(kinds.len(), chest.items.len());
            assert!((3..=6).contains(&(kinds.len() - usize::from(rare))));
            assert!(chest.items.iter().all(|s| s.count > 0));
            elytra += usize::from(rare);
        }
    }
    // Содержимое зависит от сида, а не от биома. Из четырёх сидов элитры есть только
    // на 31337, в «Ангаре 6-Г».
    assert_eq!(elytra, Biome::ALL.len());
}

#[test]
fn camp_is_flat_and_keeps_the_starting_kit() {
    for world in worlds() {
        let camp = world.camp;
        let row = top(world, camp.x);
        assert_eq!(camp.y, row - 1);
        for x in camp.x - 17..=camp.x + 17 {
            assert_eq!(top(world, x), row);
            assert!((0..row - 1).all(|y| world.tile(x, y) == AIR));
        }
        let chest = world.chests.last().unwrap();
        let kit: Vec<_> = chest.items.iter().map(|s| (s.item, s.count)).collect();
        // Фонари, уголь и Радужное ядро.
        assert_eq!(kit, [(24, 3), (4, 8), (48, 1)]);
        let base = &world.terminals[7..];
        assert_eq!(base.iter().map(|t| t.chapter).collect::<Vec<_>>(), [0, 1]);
    }
}

#[test]
fn vents_stand_on_cave_floors_apart_from_each_other() {
    for world in worlds() {
        let place = format!("{} {}", world.seed, world.biome.id());
        assert_eq!(world.vents.len(), 15, "{place}");
        for (i, a) in world.vents.iter().enumerate().skip(1) {
            assert!(world.tile(a.x, a.y) == AIR && solid(world.tile(a.x, a.y + 1)));
            assert!(a.y > top(world, a.x) + 5, "{place}, у травы");
            for b in &world.vents[..i] {
                assert!(
                    (a.x - b.x).abs() >= 16 || (a.y - b.y).abs() >= 16,
                    "{place}"
                );
            }
        }
    }
}

#[test]
fn seven_cats_share_seven_workshops() {
    // На сиде 31337 идёт кампания. Имена сняты в Godot 4.7.2.
    let lore = Lore::generate(31337);
    assert_eq!(
        lore.crew.map(|cat| cat.full_name()),
        [
            "Дуня Лапкина",
            "Буся Мышкина",
            "Соня Фонарёва",
            "Чижик Подушкин",
            "Зорька Фыркина",
            "Шкипер Вишнёв",
            "Фиалка Сливкина",
        ]
    );
    assert_eq!(
        lore.ruins,
        [
            "Травяная 6-В",
            "Сторожка 7-Г",
            "Ангар 6-Г",
            "Мастерская Буси",
            "Звонница 9-В",
            "Фонарная 7-Д",
            "Кладовая 2-Б",
        ]
    );
    for seed in 0..200 {
        let lore = Lore::generate(seed);
        let owners: HashSet<_> = lore.ruin_owner.into_iter().collect();
        assert_eq!(owners.len(), ROLES.len());
        let cats: HashSet<_> = lore.crew.iter().map(|cat| cat.name).collect();
        assert_eq!(cats.len(), ROLES.len());
        assert_eq!(HashSet::from(lore.tunnels).len(), 4);
    }
}

#[test]
fn far_coordinates_are_rock_and_sky() {
    let world = World::generate(4242, Biome::Meadow);
    assert_eq!(world.tile(-1, 20), BEDROCK);
    assert_eq!(world.tile(WIDTH as i32, 20), BEDROCK);
    assert_eq!(world.tile(5, 180), BEDROCK);
    assert_eq!(world.tile(5, -1), AIR);
}
