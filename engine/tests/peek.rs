//! Что видно над сундуком до открытия окна (tools/scenarios/chest_peek.gd).
use mur_glitch_core::{
    catalog::{Item, Machine},
    inventory::Stack,
    skills::Skills,
    terrain::Biome,
    world::{GameWorld, Player},
    worldgen::Cell,
};

const AT: Cell = Cell { x: 200, y: 12 };

fn with_chest() -> (GameWorld, usize) {
    let player = Player {
        hotbar: 10,
        skills: Skills(0),
        auto_step: false,
    };
    let mut world = GameWorld::new(4242, Biome::Meadow, player);
    world.build(Machine::Chest, AT).unwrap();
    let i = world.building_at(AT).unwrap();
    (world, i)
}

#[test]
fn peek_merges_stacks_and_breaks_ties_by_item_number() {
    let (mut world, i) = with_chest();
    let empty = world.chest_peek(AT).unwrap();
    assert!(empty.items().is_empty());
    assert_eq!(empty.more, 0);

    let slots = &mut world.buildings[i].chest.as_mut().unwrap().slots;
    slots[0] = Stack::new(Item::SAND, 30);
    slots[1] = Stack::new(Item::GLASS, 5);
    slots[2] = Stack::new(Item::SAND, 12);
    let peek = world.chest_peek(AT).unwrap();
    assert_eq!(peek.items(), &[(Item::SAND, 42), (Item::GLASS, 5)]);
    assert_eq!(peek.more, 0);

    // У шести видов поровну. Последние два по номеру остаются за краем плашки.
    let slots = &mut world.buildings[i].chest.as_mut().unwrap().slots;
    let kinds = [Item::CLAY, Item::APPLE, Item::STONE, Item::LOG, Item::COAL];
    for (slot, item) in slots[3..].iter_mut().zip(kinds) {
        *slot = Stack::new(item, 5);
    }
    let peek = world.chest_peek(AT).unwrap();
    assert_eq!(
        peek.items(),
        &[
            (Item::SAND, 42),
            (Item::COAL, 5),
            (Item::LOG, 5),
            (Item::STONE, 5),
            (Item::GLASS, 5),
        ]
    );
    assert_eq!(peek.more, 2);
}

#[test]
fn peek_distinguishes_an_unclaimed_chest_from_a_cache() {
    let (mut world, i) = with_chest();
    let chest = world.buildings[i].chest.as_mut().unwrap();
    chest.slots[0] = Stack::new(Item::GLASS, 5);
    chest.owner = Some(77);
    assert!(world.chest_peek(AT).is_none());
    world.buildings[i].chest.as_mut().unwrap().owner = None;
    assert_eq!(world.chest_peek(AT).unwrap().items(), &[(Item::GLASS, 5)]);
    world.buildings[i].kept = true;
    assert!(world.chest_peek(AT).is_none());

    let ruins = world.land.ruins.iter().map(|ruin| ruin.chest);
    let sky = world.land.sky_cache.iter().map(|cache| cache.chest);
    for cell in ruins.chain(sky) {
        let building = &world.buildings[world.building_at(cell).unwrap()];
        assert_eq!(building.kind, Machine::Chest);
        assert!(world.chest_peek(cell).is_none(), "{cell:?}");
    }
    assert!(world.chest_peek(Cell { x: -1, y: -1 }).is_none());
}
