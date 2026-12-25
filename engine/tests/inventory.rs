//! Рюкзак глазами игрока. Случайные партии сверяет examples/verify_inventory.rs.
use mur_glitch_core::{
    catalog::{Catalog, Item, Known},
    inventory::{stow, transfer, CraftCheck, Inventory, Stack},
    terrain::Biome,
};

fn meadow() -> Catalog {
    Catalog::new(Biome::Meadow)
}

fn bag_with(world: &Catalog, items: &[(Item, u32)]) -> Inventory {
    let mut bag = Inventory::new(10);
    for &(item, count) in items {
        assert!(bag.add(world, Stack::new(item, count)).is_empty());
    }
    bag
}

#[test]
fn door_is_made_from_three_logs() {
    // recipe_reveal.gd: «дверь делается лапками из трёх брёвен».
    let world = meadow();
    let door = *world.recipe_for(Item::DOOR).unwrap();
    let mut bag = Inventory::new(10);
    let team = Known::default();
    assert_eq!(bag.check_craft(&world, &door, &team), CraftCheck::Locked);
    bag.add(&world, Stack::new(Item::LOG, 1));
    assert_eq!(bag.check_craft(&world, &door, &team), CraftCheck::Missing);
    bag.add(&world, Stack::new(Item::LOG, 4));
    assert_eq!(bag.check_craft(&world, &door, &team), CraftCheck::Ready);
    assert!(bag.craft(&world, &door).is_empty());
    assert_eq!([Item::LOG, Item::DOOR].map(|i| bag.count_of(i)), [2, 1]);
}

#[test]
fn full_bag_drops_the_crafted_thing_instead_of_losing_it() {
    let world = meadow();
    let mut bag = bag_with(&world, &[(Item::LOG, 6)]);
    for slot in bag.slots.iter_mut().filter(|slot| slot.is_empty()) {
        *slot = Stack::new(Item::STONE, 99);
    }
    let door = *world.recipe_for(Item::DOOR).unwrap();
    assert_eq!(bag.craft(&world, &door), Stack::new(Item::DOOR, 1));
    assert_eq!(bag.count_of(Item::LOG), 3);
    // Находкой считается то, что попало в рюкзак.
    assert!(!bag.seen.contains(Item::DOOR));
}

#[test]
fn seeds_remember_their_tree() {
    let world = meadow();
    let mut bag = Inventory::new(10);
    for dna in [0, 7, 9] {
        bag.add(&world, Stack::with_dna(Item::SEED_APPLE, 2, dna));
    }
    assert_eq!(bag.slots.iter().filter(|slot| !slot.is_empty()).count(), 3);
    // На задание уходят обычные, запомнившие дерево остаются.
    assert!(bag.remove(Item::SEED_APPLE, 3));
    assert_eq!(bag.slots[0], Stack::EMPTY);
    assert_eq!(
        [bag.slots[1], bag.slots[2]].map(|s| (s.count, s.dna)),
        [(1, 7), (2, 9)]
    );
    assert!(!bag.remove(Item::SEED_APPLE, 4));
    assert_eq!(bag.count_of(Item::SEED_APPLE), 3);
}

#[test]
fn locked_cells_give_back_but_do_not_accept() {
    // Навык «Большой рюкзак»: старое сохранение могло оставить вещи в запертых ячейках.
    let world = meadow();
    let mut bag = Inventory::new(6);
    bag.slots[30] = Stack::new(Item::COAL, 5);
    bag.set_open(18);
    bag.swap(30, 20);
    assert_eq!(bag.slots[30].count, 5, "из запертой в запертую");
    bag.swap(30, 7);
    assert_eq!((bag.slots[7].count, bag.slots[30]), (5, Stack::EMPTY));
    bag.swap(7, 30);
    assert_eq!(bag.slots[7].count, 5, "обратно не положить");
    for _ in 0..18 {
        bag.add(&world, Stack::new(Item::ELYTRA, 1));
    }
    assert!(bag.is_full() && bag.slots[18..].iter().all(Stack::is_empty));
    assert_eq!(bag.add(&world, Stack::new(Item::ELYTRA, 1)).count, 1);
}

#[test]
fn phone_hotbar_moves_the_rest_to_the_bag() {
    // hotbar_test.gd, сужение 10 → 6: ничего не пропадает.
    let world = meadow();
    let mut bag = Inventory::new(10);
    for (slot, count) in bag.slots.iter_mut().take(10).zip(1..) {
        *slot = Stack::new(Item::STONE, count);
    }
    for slot in &mut bag.slots[10..35] {
        *slot = Stack::new(Item::COAL, 99);
    }
    bag.selected = 9;
    let spilled = bag.set_hotbar(&world, 6);
    assert_eq!((bag.hotbar(), bag.selected), (6, 5));
    assert_eq!(bag.slots[35], Stack::new(Item::STONE, 34));
    assert!(spilled.is_empty());
    // Свободной ячейки не осталось — лишнее падает под ноги.
    bag.set_hotbar(&world, 10);
    bag.slots[8] = Stack::new(Item::LOG, 3);
    assert_eq!(bag.set_hotbar(&world, 6), [Stack::new(Item::LOG, 3)]);
}

#[test]
fn rented_gear_never_goes_into_a_chest() {
    let world = meadow();
    let mut bag = bag_with(&world, &[(Item::RENT_SLED, 1), (Item::COAL, 7)]);
    bag.swap(0, 12);
    bag.swap(1, 13);
    let mut chest = [Stack::EMPTY; 24];
    assert_eq!(bag.put(&world, 12, &mut chest), None);
    let moved = bag.put_all(&world, &mut chest);
    assert_eq!((moved.count, moved.left), (7, 0));
    assert_eq!(bag.count_of(Item::RENT_SLED), 1);
}

#[test]
fn harvest_mark_stays_in_the_chest() {
    let world = meadow();
    let mut chest = [Stack::EMPTY; 2];
    let picked = Stack {
        crop: 6,
        ..Stack::new(Item::APPLE, 6)
    };
    assert!(stow(&world, &mut chest, picked).is_empty());
    stow(&world, &mut chest, Stack::new(Item::APPLE, 4));
    assert_eq!((chest[0].count, chest[0].crop), (10, 6));

    let mut paw = Stack::EMPTY;
    assert_eq!(transfer(&world, &mut chest[0], &mut paw, 3, false), 3);
    assert_eq!((paw.crop, chest[0].crop), (0, 3));
    // Обмен целых стопок отметку тоже не выносит.
    let mut coal = Stack::new(Item::COAL, 1);
    assert_eq!(transfer(&world, &mut chest[0], &mut coal, 99, true), 7);
    assert_eq!(
        (coal, chest[0]),
        (Stack::new(Item::APPLE, 7), Stack::new(Item::COAL, 1))
    );
}
