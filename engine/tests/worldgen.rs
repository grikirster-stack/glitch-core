//! Свойства готового мира из tools/scenarios. Полная сверка с Godot — verify_world.
use mur_glitch_core::catalog::Item;
use mur_glitch_core::inventory::Stack;
use mur_glitch_core::lore::{Lore, ROLES};
use mur_glitch_core::terrain::{tile::*, Biome, WIDTH};
use mur_glitch_core::worldgen::house::Kind;
use mur_glitch_core::worldgen::{Cell, Machine, Place, PlantKind, World};
use std::collections::HashSet;
use std::sync::OnceLock;

const SEEDS: [i64; 4] = [31337, 4242, 12345, -5];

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

fn chest(world: &World, cell: Cell) -> &[Stack] {
    match world.machine(cell) {
        Some(Machine::Chest { items, .. }) => items,
        other => panic!("{cell:?}: вместо сундука {other:?}"),
    }
}

fn top(world: &World, x: i32) -> i32 {
    i32::from(world.surface[x as usize])
}

#[test]
fn stations_are_intact_and_deep() {
    // ruin_intact.gd: ни деревня, ни озёра, ни курорт не режут потолок комнаты.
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
            for cell in [ruin.chest, ruin.sign.unwrap()] {
                assert!(room.contains(&cell.x) && cell.y == ruin.floor - 1);
                assert_eq!(world.tile(cell.x, cell.y), AIR);
            }
            let near = [-1, 1].map(|dx| world.tile(ruin.chest.x + dx, ruin.chest.y));
            assert!(near.contains(&AIR), "{place}, руина {i}");
            let desk = world.terminals[i];
            assert_eq!(world.tile(desk.cell.x, desk.cell.y), TERMINAL);
            assert_eq!(desk.chapter, Some(i as u8 + 2));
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
            let items = chest(world, ruin.chest);
            let rare = items.iter().any(|s| s.item == Item::ELYTRA);
            let kinds: HashSet<_> = items.iter().map(|s| s.item).collect();
            assert_eq!(kinds.len(), items.len());
            assert!((3..=6).contains(&(kinds.len() - usize::from(rare))));
            assert!(items.iter().all(|s| s.count > 0));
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
        assert!((camp.x - 17..=camp.x + 17).all(|x| top(world, x) == row));
        // Место ядра свободно и под Большим деревом.
        assert!((camp.y - 4..=camp.y).all(|y| world.tile(camp.x, y) == AIR));
        assert_eq!(world.has_yard, world.biome == Biome::Meadow);
        let kit = chest(
            world,
            Cell {
                x: camp.x - 10,
                ..camp
            },
        );
        let kit: Vec<_> = kit.iter().map(|s| (s.item, s.count)).collect();
        assert_eq!(
            kit,
            [(Item::LAMP, 3), (Item::COAL, 8), (Item::RAINBOW_CORE, 1)]
        );
        let base = &world.terminals[7..];
        assert!(base.iter().map(|desk| desk.chapter).eq([Some(0), Some(1)]));
    }
}

#[test]
fn vents_stand_on_cave_floors_apart_from_each_other() {
    for world in worlds() {
        let place = format!("{} {}", world.seed, world.biome.id());
        assert!((10..=15).contains(&world.vents.len()), "{place}");
        for (i, a) in world.vents.iter().enumerate().skip(1) {
            assert!(world.tile(a.x, a.y) == AIR && solid(world.tile(a.x, a.y + 1)));
            assert!(a.y > top(world, a.x) + 5, "{place}, у травы");
            assert!(!world.vents[..i].contains(a), "{place}, дважды");
        }
    }
}

#[test]
fn villagers_have_houses_and_a_floor_under_their_paws() {
    // hidden_village.gd. На этих сидах встречаются и трава, и остров, и пещера.
    let mut places = HashSet::new();
    for world in worlds() {
        let village = world
            .village
            .as_ref()
            .expect("деревня встаёт на всех сидах");
        places.insert(village.place as u8);
        for home in village.homes {
            assert!(solid(world.tile(home.x, home.y)), "{} {home:?}", world.seed);
            assert_eq!(world.tile(home.x, home.y - 1), AIR);
        }
        let kinds: Vec<_> = world.houses[..7].iter().map(|lot| lot.house.kind).collect();
        use Kind::*;
        assert_eq!(kinds, [Elder, Smith, Hero, Garden, Alien, Scout, Stars]);
        // Участки улицы идут слева направо и не налезают друг на друга.
        let mut edge = village.cell.x - 34;
        for lot in &world.houses[..5] {
            let (left, right) = lot.house.footprint();
            assert!(lot.cell.x + left >= edge);
            edge = lot.cell.x + right;
        }
        assert!(edge <= village.cell.x + 38);
        // На остров ведёт лиана, в пещеру — колодец: без них деревню не найти.
        match village.place {
            Place::Surface => assert!(world.way.trees.is_empty()),
            Place::Sky => assert!(!world.way.lianas.is_empty()),
            Place::Deep => assert!(world.way.well.is_some()),
        }
        for (_, tree) in &world.way.lianas {
            assert!(world.plants[world.way.plants[*tree]].anchor);
        }
    }
    assert_eq!(places.len(), 3);
}

#[test]
fn city_has_a_hall_a_bakery_and_every_shop() {
    // city_biome.gd.
    for world in worlds().iter().filter(|world| world.biome == Biome::City) {
        let city = world.city.as_ref().unwrap();
        assert_eq!(world.houses[city.hall.unwrap()].house.kind, Kind::Hall);
        assert_eq!(world.houses[city.bakery.unwrap()].house.kind, Kind::Bakery);
        assert!(city.lots.len() >= 21, "домов {}", city.lots.len());
        let shops: HashSet<_> = world.houses.iter().filter_map(|l| l.house.awning).collect();
        assert_eq!(shops.len(), 4);
        // Мостовая ровная или со ступенькой в клетку, прыгать не надо.
        for x in city.span.0..city.span.1 {
            let step = (top(world, x) - top(world, x + 1)).abs();
            assert!(step <= 1, "{} ступенька {step} у {x}", world.seed);
        }
        let mut lots = city.lots.clone();
        lots.sort_unstable();
        assert!(lots.windows(2).all(|pair| pair[0].1 <= pair[1].0));
    }
}

#[test]
fn every_land_has_its_wonder() {
    for world in worlds() {
        let place = format!("{} {}", world.seed, world.biome.id());
        let biome = world.biome;
        assert_eq!(world.murosaur.is_some(), biome == Biome::Bones, "{place}");
        assert_eq!(world.resort.is_some(), biome == Biome::Snow, "{place}");
        assert_eq!(world.volcano.is_some(), biome == Biome::Hell, "{place}");
        assert_eq!(
            !world.peaks.is_empty(),
            biome == Biome::Mountains,
            "{place}"
        );
        // На крутых склонах озеру места нет, а в Адском краю вместо воды лава.
        assert!(biome != Biome::Hell || world.lakes.is_empty(), "{place}");
        assert_eq!(world.tiles.contains(&ICE), biome == Biome::Snow, "{place}");
        // Вода в озёрах не висит: под ней вода, песок или дно.
        for lake in &world.lakes {
            for x in lake.x..lake.x + lake.w {
                let bottom = (lake.y..).find(|&y| world.tile(x, y) != WATER).unwrap();
                assert!(solid(world.tile(x, bottom)) || world.tile(x, bottom) == ICE);
            }
        }
        // sand_near_camp.gd: песка у лагеря хватает на первые задания.
        let sand = (240..400).flat_map(|x| (0..180).map(move |y| (x, y)));
        let sand = sand.filter(|&(x, y)| world.tile(x, y) == SAND).count();
        assert!(sand >= 20, "{place}, песка {sand}");
    }
}

#[test]
fn volcano_can_be_climbed_and_holds_its_lava() {
    // volcano.gd.
    for world in worlds() {
        let Some(volcano) = world.volcano else {
            continue;
        };
        assert!(volcano.base - volcano.peak >= 16);
        assert!((volcano.x - world.camp.x).abs() >= 66, "у лагеря");
        for x in volcano.x - 34..volcano.x + 34 {
            if (volcano.x - 7..volcano.x + 7).contains(&x) {
                continue;
            }
            // Уступ не выше трёх клеток, его берут прыжком.
            assert!((top(world, x) - top(world, x + 1)).abs() <= 3, "{x}");
            assert!(solid(world.tile(x, top(world, x))));
        }
        for Cell { x, y } in volcano.pool() {
            assert_eq!(world.tile(x, y), LAVA);
            // Лава не вытечет: по бокам и снизу она сама или обсидиан.
            for near in [(x - 1, y), (x + 1, y), (x, y + 1)] {
                assert!(matches!(world.tile(near.0, near.1), LAVA | OBSIDIAN));
            }
        }
        assert!(world.signs.iter().any(|sign| sign.title.contains("Вулкан")));
    }
}

#[test]
fn plants_grow_on_soil_and_give_enough_wood() {
    use PlantKind::*;
    for world in worlds() {
        let place = format!("{} {}", world.seed, world.biome.id());
        for plant in &world.plants {
            let Cell { x, y } = plant.ground;
            assert!(solid(world.tile(x, y)), "{place}, {plant:?}");
        }
        let count = |kinds: &[PlantKind]| {
            let plants = world.plants.iter();
            plants.filter(|p| kinds.contains(&p.kind)).count()
        };
        assert!(count(&[Wheat]) >= 4 && count(&[Nest]) >= 2 && count(&[Cow]) >= 2);
        match world.biome {
            // forest.gd: частокол по всему краю.
            Biome::Forest => assert!(count(&[Spruce]) >= 40 && count(&[Boletus]) >= 8),
            Biome::Meadow => assert!(count(&[Sakura, Apple, Palm]) >= 22, "{place}"),
            Biome::Snow => assert!(count(&[Spruce]) >= 22, "{place}"),
            _ => (),
        }
        // Дикие лианы держатся за потолок, остальные — за живое растение.
        for liana in &world.lianas[..world.lianas.len() - 1] {
            let above = world.tile(liana.top.x, liana.top.y - 1);
            assert!(liana.anchor.is_some() || solid(above), "{place}, {liana:?}");
        }
    }
}

#[test]
fn sky_cache_always_holds_a_lens() {
    for world in worlds() {
        let cache = world.sky_cache.unwrap();
        assert!(solid(world.tile(cache.chest.x, cache.floor)));
        let items = chest(world, cache.chest);
        assert_eq!(
            items.last().map(|s| (s.item, s.count)),
            Some((Item::LENS, 1))
        );
        // Допрыгнуть нельзя, только достроиться.
        let ground = (cache.floor + 3..180).find(|&y| solid(world.tile(cache.left, y)));
        assert!(ground.unwrap() - cache.floor >= 9);
    }
}

#[test]
fn seven_cats_share_seven_workshops() {
    // На сиде 31337 идёт кампания. Имена сняты в Godot 4.7.2.
    let lore = Lore::generate(31337, 31337);
    assert_eq!(
        lore.crew.map(|cat| cat.full_name()),
        [
            "Дуня Лапкина",
            "Оливка Мышкина",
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
            "Мастерская Оливки",
            "Звонница 9-В",
            "Фонарная 7-Д",
            "Кладовая 2-Б",
        ]
    );
    for seed in 0..200 {
        let lore = Lore::generate(seed, seed);
        let owners: HashSet<_> = lore.ruin_owner.into_iter().collect();
        assert_eq!(owners.len(), ROLES.len());
        let cats: HashSet<_> = lore.crew.iter().map(|cat| cat.name).collect();
        assert_eq!(cats.len(), ROLES.len());
        assert_eq!(HashSet::from(lore.tunnels).len(), 4);
    }
}

#[test]
fn the_seven_stay_the_same_in_every_land() {
    let home = Lore::generate(31337, 31337);
    let land = Lore::generate(31337, 4242);
    assert_eq!(land.crew, home.crew);
    assert_eq!(land.impostor, home.impostor);
    // Хозяева мастерских, а с ними тайники — от сида края, какими и были.
    assert_eq!(land.ruin_owner, Lore::generate(4242, 4242).ruin_owner);
    // В названиях клички наших котиков, а не тех, что были бы у края своими.
    let names: Vec<_> = home.crew.iter().map(|cat| cat.genitive()).collect();
    let owned = land.ruins.iter().filter(|ruin| !ruin.contains('-'));
    assert!(owned
        .clone()
        .all(|ruin| names.iter().any(|name| ruin.ends_with(name.as_str()))));
    assert!(owned.count() > 0);
    // Мурград — дом, откуда бы ни прилетели.
    let meadow = World::visit(5, 4242, Biome::Meadow);
    assert_eq!(meadow.lore.crew, Lore::generate(4242, 4242).crew);
}

#[test]
fn far_coordinates_are_rock_and_sky() {
    let world = World::generate(4242, Biome::Meadow);
    assert_eq!(world.tile(-1, 20), BEDROCK);
    assert_eq!(world.tile(WIDTH as i32, 20), BEDROCK);
    assert_eq!(world.tile(5, 180), BEDROCK);
    assert_eq!(world.tile(5, -1), AIR);
}
