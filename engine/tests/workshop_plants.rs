//! Живые растения под кистью и ластиком мастерской (MapEditor.plant, ADR-011).
use mur_glitch_core::{
    catalog::{Item, Tile},
    dna,
    editor::{
        palette::{Brush, Palette, Tools},
        stroke::History,
    },
    godot::Variant,
    inventory::Stack,
    skills::Skills,
    terrain::Biome,
    world::{save, GameWorld, Picked, Player, Sower, GROWN},
    worldgen::{Cell, PlantKind},
};

const PLAYER: Player = Player {
    hotbar: 6,
    skills: Skills(0),
    auto_step: false,
};
const APPLE: Brush = Brush::Item(Item::SEED_APPLE);
const SIGNED: Brush = Brush::SeedDna(Item::SEED_APPLE);

fn at(x: i32) -> Cell {
    Cell { x, y: 9 }
}

fn workshop(biome: Biome, brush: Brush) -> (GameWorld, Tools, History) {
    let mut w = GameWorld::new_workshop(4242, biome, PLAYER, 1);
    for x in 96..=108 {
        w.set_tile(x, 10, Tile::GRASS.0);
        for y in 6..=9 {
            w.set_tile(x, y, Tile::AIR.0);
        }
    }
    let palette = Palette::new(&w.catalog, vec![]);
    let mut tools = Tools::open(&palette, &Variant::Nil);
    tools.pick(&palette, brush);
    assert_eq!(tools.brush(), Some(brush));
    w.sower = Sower {
        dna: dna::of(&[4; 56], 2),
        coat: 2,
        nick: "Мурзик".into(),
    };
    (w, tools, History::default())
}

#[test]
fn wide_brush_plants_one_full_tree_without_using_the_selected_seed() {
    let (mut w, mut tools, mut h) = workshop(Biome::Meadow, APPLE);
    tools.step_size(4);
    assert_eq!(tools.size(), 9);
    w.bag.slots[w.bag.selected] = Stack::with_dna(Item::SEED_APPLE, 3, w.sower.dna);
    let bag = w.bag.slots;
    let n = w.plants.len();
    assert_eq!(h.stroke_to(&mut w, &tools, at(100), false, true), None);
    assert!(h.finish(&w));
    assert_eq!((h.painted, w.plants.len()), (1, n + 1));
    let tree = &w.plants[n];
    assert_eq!(tree.ground, Cell { x: 100, y: 10 });
    assert_eq!(
        (tree.kind, tree.born, tree.fruit),
        (PlantKind::Apple, GROWN, 4)
    );
    assert!(tree.is_grown(w.clock.seconds));
    assert_eq!((tree.dna, tree.by.as_str()), (0, ""));
    assert_eq!(w.bag.slots, bag);
    assert!(!h.take_dna_hint());
}

#[test]
fn signed_tree_grows_native_and_keeps_its_author_in_the_file_and_trial() {
    let (mut w, tools, mut h) = workshop(Biome::Snow, SIGNED);
    let n = w.plants.len();
    h.stroke_to(&mut w, &tools, at(100), false, true);
    assert!(h.finish(&w) && !h.take_dna_hint());
    let tree = &w.plants[n];
    assert_eq!((tree.kind, tree.fruit), (PlantKind::Spruce, 3));
    assert_ne!(tree.dna, 0);
    assert_eq!((tree.dna, tree.by.as_str()), (w.sower.dna, "Мурзик"));
    let file = save::encode(&w.save());
    let loaded = GameWorld::open(save::decode(&file).unwrap(), PLAYER).unwrap();
    assert_eq!(&loaded.plants[n], tree);
    let game = loaded.play_map(PLAYER).unwrap();
    assert_eq!(&game.plants[n], tree);
}

#[test]
fn only_a_successful_fresh_press_hints_once_about_the_missing_patch() {
    let (mut w, tools, mut h) = workshop(Biome::Meadow, SIGNED);
    w.sower.dna = 0;
    w.set_tile(100, 10, Tile::STONE.0);
    let n = w.plants.len();
    assert_eq!(
        h.stroke_to(&mut w, &tools, at(100), false, true),
        Some("Сажают на траву или землю")
    );
    assert!(!h.finish(&w) && !h.take_dna_hint());
    assert_eq!(w.plants.len(), n);
    for (x, fresh, hint) in [(101, false, false), (103, true, true), (105, true, false)] {
        assert_eq!(h.stroke_to(&mut w, &tools, at(x), false, fresh), None);
        assert!(h.finish(&w));
        assert_eq!(h.take_dna_hint(), hint);
        assert!(!h.take_dna_hint());
        let tree = w.plants.last().unwrap();
        assert_eq!((tree.dna, tree.by.as_str()), (0, "Мурзик"));
    }
    assert_eq!(w.plants.len(), n + 3);
}

#[test]
fn undo_and_redo_never_replenish_picked_apples_or_drop_wood() {
    let (mut w, tools, mut h) = workshop(Biome::Meadow, APPLE);
    let n = w.plants.len();
    h.stroke_to(&mut w, &tools, at(100), false, true);
    assert!(h.finish(&w));
    let pair = Picked::Fruit(Stack::new(Item::APPLE, 2));
    assert_eq!(w.pick_plant(n), pair);
    assert!(h.undo(&mut w));
    assert!(!w.plants[n].alive && w.plants[n].fruit == 0);
    assert!(h.redo(&mut w));
    assert!(w.plants[n].alive && w.plants[n].fruit == 2);
    // Удаляем по верхней клетке ствола. Между отменой и повтором сняли остаток.
    h.stroke_to(&mut w, &tools, Cell { x: 100, y: 8 }, true, true);
    assert!(h.finish(&w) && !w.plants[n].alive);
    assert!(h.undo(&mut w));
    assert_eq!(w.pick_plant(n), pair);
    assert!(h.redo(&mut w) && h.undo(&mut w));
    assert_eq!(w.plants.len(), n + 1);
    assert!(w.plants[n].alive && w.plants[n].fruit == 0);
    assert_eq!(w.drops.list.len(), 4);
}

#[test]
fn eraser_spares_a_cow_and_a_tree_supporting_a_vine() {
    let (mut w, tools, mut h) = workshop(Biome::Meadow, APPLE);
    let cow = w
        .plants
        .iter()
        .position(|p| p.kind == PlantKind::Cow)
        .unwrap();
    let tree = w.plants.len();
    h.stroke_to(&mut w, &tools, at(100), false, true);
    assert!(h.finish(&w));
    w.plants[tree].anchor = true;
    for i in [cow, tree] {
        let before = w.plants[i].clone();
        let Cell { x, y } = before.ground;
        let why = h.stroke_to(&mut w, &tools, Cell { x, y: y - 1 }, true, true);
        assert!(why.is_some_and(|s| s.contains("редактор не стирает")));
        assert!(!h.finish(&w));
        assert_eq!(w.plants[i], before);
    }
    assert_eq!((h.erased, h.undo_len()), (0, 1));
}
