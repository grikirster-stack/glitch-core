//! Ластик в лагере и обычная игра без сундука (editor_start, creative_editor).
use mur_glitch_core::{
    body::center,
    catalog::{Item, Machine},
    editor::{
        palette::{Palette, Tools},
        stroke::History,
    },
    godot::Variant,
    inventory::Stack,
    skills::Skills,
    terrain::Biome,
    world::{save, GameWorld, Player},
    worldgen::Cell,
};

const PLAYER: Player = Player {
    hotbar: 6,
    skills: Skills(0),
    auto_step: false,
};

fn workshop() -> (GameWorld, Tools, History) {
    let w = GameWorld::new_workshop(31337, Biome::Meadow, PLAYER, 1);
    let palette = Palette::new(&w.catalog, vec![]);
    let tools = Tools::open(&palette, &Variant::Nil);
    (w, tools, History::default())
}

fn reopen(tree: &Variant) -> GameWorld {
    let file = save::encode(tree);
    GameWorld::open(save::decode(&file).unwrap(), PLAYER).unwrap()
}

#[test]
fn missing_marker_means_the_old_camp_but_minus_one_frees_the_site() {
    let (w, tools, mut h) = workshop();
    let Cell { x, y } = w.land.camp;
    let at = Cell { x: x - 10, y };
    let mut tree = w.save();
    tree.get_mut("world")
        .unwrap()
        .set_or_drop("camp_chest_cell", None::<Variant>);
    let mut w = reopen(&tree);
    assert_eq!(w.camp_chest(), Some(at));
    w.open_bag(Some(at));
    assert!(!w.can_lock());
    w.close_bag();
    h.stroke_to(&mut w, &tools, at, true, true);
    assert!(h.finish(&w));
    let tree = w.save();
    let land = tree.get("world").unwrap();
    assert_eq!(
        land.get("camp_chest_cell"),
        Some(&Variant::Vector2i([-1, -1]))
    );
    let mut w = reopen(&tree);
    assert_eq!(w.camp_chest(), None);
    w.build(Machine::Chest, at).unwrap();
    w.open_bag(Some(at));
    assert!(w.can_lock() && w.switch_lock().is_some());
    w.close_bag();
    let w = reopen(&w.save());
    assert_eq!(w.camp_chest(), None);
    let chest = &w.buildings[w.building_at(at).unwrap()];
    assert!(chest.chest.as_ref().unwrap().locked && !chest.permanent);
}

#[test]
fn a_replacement_chest_blocks_the_whole_undo_without_entering_redo() {
    let (mut w, tools, mut h) = workshop();
    let at = w.camp_chest().unwrap();
    let original = w.buildings[w.building_at(at).unwrap()]
        .chest
        .as_ref()
        .unwrap()
        .slots;
    let term = *w
        .land
        .terminals
        .iter()
        .find(|t| t.chapter == Some(1))
        .unwrap();
    for cell in [at, term.cell] {
        h.stroke_to(&mut w, &tools, cell, true, true);
    }
    assert!(h.finish(&w));
    w.build(Machine::Chest, at).unwrap();
    let i = w.building_at(at).unwrap();
    w.buildings[i].chest.as_mut().unwrap().slots[0] = Stack::new(Item::STONE, 37);
    assert!(!h.undo(&mut w));
    assert!(!h.redo(&mut w));
    assert_eq!((h.undo_len(), h.redo_len()), (1, 0));
    assert!(!w.land.terminals.contains(&term));
    assert_eq!(w.camp_chest(), None);
    let new = &w.buildings[w.building_at(at).unwrap()];
    assert_eq!(
        new.chest.as_ref().unwrap().slots[0],
        Stack::new(Item::STONE, 37)
    );
    let mut other = History::default();
    other.stroke_to(&mut w, &tools, at, true, true);
    assert!(other.finish(&w));
    assert!(h.undo(&mut w));
    assert_eq!(w.camp_chest(), Some(at));
    assert!(w.land.terminals.contains(&term));
    assert_eq!(
        w.buildings[w.building_at(at).unwrap()]
            .chest
            .as_ref()
            .unwrap()
            .slots,
        original
    );
}

#[test]
fn redo_captures_the_changed_inventory_alongside_the_terminal() {
    let (mut w, tools, mut h) = workshop();
    let at = w.camp_chest().unwrap();
    let term = *w
        .land
        .terminals
        .iter()
        .find(|t| t.chapter == Some(1))
        .unwrap();
    let slots = |w: &GameWorld| {
        let b = &w.buildings[w.building_at(at).unwrap()];
        assert!(b.permanent);
        b.chest.as_ref().unwrap().slots
    };
    let mut expected = slots(&w);
    let count = w.buildings.len();
    let bag = w.bag.slots;
    for cell in [at, term.cell] {
        h.stroke_to(&mut w, &tools, cell, true, true);
    }
    assert!(h.finish(&w));
    assert_eq!((w.camp_chest(), w.building_at(at)), (None, None));
    assert!(!w.land.terminals.contains(&term));
    assert!(h.undo(&mut w));
    assert_eq!(slots(&w), expected);
    // Между отменой и повтором вместо ламп положили камень.
    expected[0] = Stack::new(Item::STONE, 37);
    let i = w.building_at(at).unwrap();
    w.buildings[i].chest.as_mut().unwrap().slots = expected;
    for _ in 0..2 {
        assert!(h.redo(&mut w));
        assert_eq!((w.camp_chest(), w.building_at(at)), (None, None));
        assert!(h.undo(&mut w));
        assert_eq!((w.camp_chest(), w.buildings.len()), (Some(at), count));
        assert_eq!(slots(&w), expected);
        assert_eq!(w.bag.slots, bag);
        assert!(w.drops.list.is_empty());
    }
    let w = reopen(&w.save());
    assert_eq!(w.camp_chest(), Some(at));
    assert_eq!(slots(&w), expected);
    assert!(w.land.terminals.contains(&term));
}

#[test]
fn cancel_restores_both_camp_machines_and_the_ruin_cache_stays_protected() {
    let (mut w, tools, mut h) = workshop();
    let chest = w.camp_chest().unwrap();
    let bed = Cell { x: 100, y: 8 };
    w.build(Machine::CatBed, bed).unwrap();
    let i = w.building_at(bed).unwrap();
    w.buildings[i].permanent = true;
    for at in [bed, chest] {
        h.stroke_to(&mut w, &tools, at, true, true);
        assert!(w.building_at(at).is_none());
    }
    h.cancel(&mut w);
    assert_eq!(w.camp_chest(), Some(chest));
    let bed = &w.buildings[w.building_at(bed).unwrap()];
    assert!(bed.permanent && bed.kind == Machine::CatBed);
    let cache = w.land.ruins[0].chest;
    let refusal = h.stroke_to(&mut w, &tools, cache, true, true);
    assert!(refusal.is_some_and(|s| s.contains("часть мира")));
    assert!(w.building_at(cache).is_some());
    assert!(!h.finish(&w));
    assert_eq!((h.undo_len(), h.redo_len()), (0, 0));
}

#[test]
fn without_the_chest_only_the_first_goal_falls_back_to_the_beacon() {
    let (mut w, tools, mut h) = workshop();
    let chest = w.camp_chest().unwrap();
    let beacon = w.land.camp;
    let marker = |w: &GameWorld, stage: i64| {
        let mut tree = w.play_map(PLAYER).unwrap().save();
        tree.get_mut("game").unwrap().set("objective_stage", stage);
        let mut game = reopen(&tree);
        game.voyage.visited = Biome::ALL.to_vec();
        game.bag.slots.fill(Stack::EMPTY);
        // Как в Godot: рамка на самой постройке, а не на свободной клетке рядом.
        game.bell_only = true;
        game.now(false).unwrap().at
    };
    for stage in [1, 4] {
        assert_eq!(marker(&w, stage), Some(center((chest.x, chest.y))));
    }
    h.stroke_to(&mut w, &tools, chest, true, true);
    assert!(h.finish(&w));
    assert_eq!(marker(&w, 1), Some(center((beacon.x, beacon.y))));
    assert_eq!(marker(&w, 4), None);
}

#[test]
fn the_eraser_scatters_sixteen_chips_once_even_on_redo() {
    use mur_glitch_core::{
        canvas::{Canvas, Rect},
        sparks::Sparks,
    };
    let (mut w, tools, mut h) = workshop();
    let chest = w.camp_chest().unwrap();
    let mut sparks = Sparks::new(0);
    h.stroke_to(&mut w, &tools, chest, true, true);
    let count = |sparks: &Sparks| {
        let mut canvas = Canvas::default();
        sparks.paint(
            &mut canvas,
            &[],
            None,
            &[],
            Rect::new(0., 0., 10240., 2880.),
        );
        canvas.list.len()
    };
    for pass in 0..2 {
        if pass == 1 {
            assert!(h.undo(&mut w));
            assert!(h.take_fragments().next().is_none());
            assert!(h.redo(&mut w));
        }
        let pieces = h.take_fragments().collect::<Vec<_>>();
        assert_eq!(pieces, [(chest, Machine::Chest)]);
        assert!(h.take_fragments().next().is_none());
        for (c, kind) in pieces {
            sparks.wreck(&w, c, kind);
        }
        assert_eq!(count(&sparks), 16);
        sparks.advance(0.6);
        assert_eq!(count(&sparks), 0);
    }
    assert!(w.drops.list.is_empty());
    assert!(w.omens.is_empty());
}
