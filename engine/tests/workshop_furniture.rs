//! Постройки под кистью и ластиком мастерской (MapEditor, ADR-011).
use mur_glitch_core::{
    body::center,
    catalog::{Item, Machine, Tile},
    editor::{
        palette::{Brush, Palette, Tools},
        stroke::History,
    },
    godot::Variant,
    inventory::Stack,
    skills::Skills,
    terrain::Biome,
    world::{GameWorld, Player},
    worldgen::Cell,
};

fn at(dx: i32) -> Cell {
    Cell { x: 100 + dx, y: 8 }
}

fn workshop(item: Item) -> (GameWorld, Tools, History) {
    let player = Player {
        hotbar: 6,
        skills: Skills(0),
        auto_step: false,
    };
    let mut w = GameWorld::new_workshop(31337, Biome::Meadow, player, 1);
    w.bag.slots[w.bag.selected] = Stack::new(item, 1);
    let palette = Palette::new(&w.catalog, vec![]);
    let mut tools = Tools::open(&palette, &Variant::Nil);
    tools.pick(&palette, Brush::Item(item));
    assert_eq!(tools.brush(), Some(Brush::Item(item)));
    (w, tools, History::default())
}

fn slot(w: &mut GameWorld, dx: i32) -> &mut Stack {
    let i = w.building_at(at(dx)).unwrap();
    &mut w.buildings[i].chest.as_mut().unwrap().slots[0]
}

#[test]
fn a_row_skips_the_mirror_stone_and_water_silently_in_one_stroke() {
    let (mut w, mut tools, mut h) = workshop(Item::CHEST);
    w.build(Machine::Mirror, at(3)).unwrap();
    w.set_tile(at(5).x, at(5).y, Tile::STONE.0);
    let wet = at(6);
    w.cells.set_water(wet.x, wet.y, 8);
    let bag = w.bag.slots;
    let count = w.buildings.len();
    tools.step_size(4);
    assert_eq!(h.stroke_to(&mut w, &tools, at(0), false, true), None);
    assert_eq!(h.stroke_to(&mut w, &tools, at(7), false, false), None);
    assert!(h.finish(&w));
    assert_eq!((h.painted, h.strokes, h.undo_len()), (5, 1, 1));
    let row = |w: &GameWorld| {
        for dx in [0, 1, 2, 4, 7] {
            let i = w.building_at(at(dx)).unwrap();
            assert_eq!(w.buildings[i].kind, Machine::Chest);
        }
        assert_eq!(w.buildings.len(), count + 5);
        let mirror = w.building_at(at(3)).unwrap();
        assert_eq!(w.buildings[mirror].kind, Machine::Mirror);
        assert_eq!(w.beams.placed()[mirror].dir, 0);
        assert_eq!(w.cells.tile(at(5).x, at(5).y), Tile::STONE.0);
        assert_eq!(w.cells.water_at(wet.x, wet.y), 8);
    };
    row(&w);
    assert!(h.undo(&mut w));
    assert_eq!(w.buildings.len(), count);
    assert!(w.building_at(at(3)).is_some());
    // Отдельное нажатие в воде объясняет отказ и не отнимает повтор.
    let why = h.stroke_to(&mut w, &tools, wet, false, true);
    assert!(why.is_some_and(|s| s.contains("В воде")));
    assert!(!h.finish(&w));
    assert!(h.redo(&mut w));
    row(&w);
    assert_eq!(w.bag.slots, bag);
    assert!(w.drops.list.is_empty());
}

#[test]
fn each_undo_keeps_the_latest_contents_and_the_eraser_spills_nothing() {
    let (mut w, tools, mut h) = workshop(Item::CHEST);
    let bag = w.bag.slots;
    h.stroke_to(&mut w, &tools, at(0), false, true);
    assert!(h.finish(&w));
    let last = Stack::new(Item::GLASS, 7);
    for stack in [Stack::new(Item::COAL, 12), last] {
        *slot(&mut w, 0) = stack;
        assert!(h.undo(&mut w));
        assert!(w.building_at(at(0)).is_none());
        assert!(h.redo(&mut w));
        assert_eq!(*slot(&mut w, 0), stack);
    }
    h.stroke_to(&mut w, &tools, at(0), true, true);
    assert!(h.finish(&w));
    assert!(w.building_at(at(0)).is_none());
    assert!(h.undo(&mut w));
    assert_eq!(*slot(&mut w, 0), last);
    assert_eq!(w.bag.slots, bag);
    assert!(w.drops.list.is_empty());
}

#[test]
fn a_foreign_chest_blocks_the_whole_row_until_the_site_is_free() {
    let (mut w, tools, mut h) = workshop(Item::CHEST);
    h.stroke_to(&mut w, &tools, at(0), false, true);
    h.stroke_to(&mut w, &tools, at(2), false, false);
    assert!(h.finish(&w));
    let original = Stack::new(Item::COAL, 12);
    *slot(&mut w, 1) = original;
    assert!(h.undo(&mut w));
    // На той же клетке стоит такая же постройка, но из другой правки.
    w.build(Machine::Chest, at(1)).unwrap();
    let foreign = Stack::new(Item::STONE, 37);
    *slot(&mut w, 1) = foreign;
    assert!(!h.redo(&mut w));
    assert_eq!((h.undo_len(), h.redo_len()), (0, 1));
    assert_eq!(*slot(&mut w, 1), foreign);
    assert!(w.building_at(at(0)).is_none() && w.building_at(at(2)).is_none());
    let mut other = History::default();
    other.stroke_to(&mut w, &tools, at(1), true, true);
    assert!(other.finish(&w));
    assert!(h.redo(&mut w));
    assert_eq!(*slot(&mut w, 1), original);
    assert!(w.building_at(at(0)).is_some() && w.building_at(at(2)).is_some());
}

#[test]
fn undo_leaves_a_replacement_chest_on_the_same_cell_alone() {
    let (mut w, tools, mut h) = workshop(Item::CHEST);
    h.stroke_to(&mut w, &tools, at(0), false, true);
    assert!(h.finish(&w));
    let i = w.building_at(at(0)).unwrap();
    w.pick_up(i).unwrap();
    w.build(Machine::Chest, at(0)).unwrap();
    let foreign = Stack::new(Item::GLASS, 13);
    *slot(&mut w, 0) = foreign;
    assert!(!h.undo(&mut w));
    assert_eq!((h.undo_len(), h.redo_len()), (1, 0));
    assert_eq!(*slot(&mut w, 0), foreign);
    assert!(w.drops.list.is_empty());
}

#[test]
fn erasing_the_only_basket_and_restoring_it_keeps_one_worker() {
    let (mut w, tools, mut h) = workshop(Item::WORK_BASKET);
    let c = at(0);
    w.build(Machine::Basket, c).unwrap();
    let i = w.building_at(c).unwrap();
    assert_eq!(w.hire(center((c.x, c.y))).0, Some(i));
    let worker = w.workplace(i).unwrap().worker.unwrap();
    let check = |w: &GameWorld, waiting: bool| {
        let saved = w.save();
        let queues = saved.get("game").unwrap().get("workers_waiting").unwrap();
        let queues = &queues.as_dictionary().unwrap().0;
        if waiting {
            assert!(w.building_at(c).is_none());
            assert_eq!(queues.len(), 1);
            assert_eq!(queues[0].0.as_int(), Some(0));
            let rows = queues[0].1.as_array().unwrap();
            assert_eq!(rows.len(), 1);
            let name = rows[0].as_array().unwrap()[0].as_int();
            assert_eq!(name, Some(i64::from(worker.name)));
        } else {
            assert!(queues.is_empty());
            let i = w.building_at(c).unwrap();
            assert_eq!(w.workplace(i).unwrap().worker, Some(worker));
        }
    };
    h.stroke_to(&mut w, &tools, c, true, true);
    assert!(h.finish(&w));
    check(&w, true);
    assert!(h.undo(&mut w));
    check(&w, false);
    assert!(h.redo(&mut w));
    check(&w, true);
    assert!(h.undo(&mut w));
    check(&w, false);
    h.stroke_to(&mut w, &tools, c, true, true);
    check(&w, true);
    h.cancel(&mut w);
    check(&w, false);
    assert_eq!((h.undo_len(), h.redo_len()), (0, 1));
}

#[test]
fn a_block_and_a_chest_cannot_be_restored_into_each_other_after_a_walk() {
    let (mut w, tools, mut h) = workshop(Item::CHEST);
    let c = at(0);
    w.build(Machine::Chest, c).unwrap();
    *slot(&mut w, 0) = Stack::new(Item::STONE, 6);
    h.stroke_to(&mut w, &tools, c, true, true);
    assert!(h.finish(&w));
    w.set_tile(c.x, c.y, Tile::STONE.0);
    assert!(!h.undo(&mut w));
    assert!(w.building_at(c).is_none());
    assert_eq!(w.cells.tile(c.x, c.y), Tile::STONE.0);
    let mut other = History::default();
    other.stroke_to(&mut w, &tools, c, true, true);
    assert!(other.finish(&w));
    assert!(h.undo(&mut w));
    assert!(!other.undo(&mut w));
    assert_eq!(*slot(&mut w, 0), Stack::new(Item::STONE, 6));
    assert_eq!(w.cells.tile(c.x, c.y), Tile::AIR.0);
    assert!(h.redo(&mut w));
    assert!(other.undo(&mut w));
    assert_eq!(w.cells.tile(c.x, c.y), Tile::STONE.0);
}

#[test]
fn a_hoop_cannot_turn_or_turn_back_through_stone() {
    let (mut w, _, mut h) = workshop(Item::CHEST);
    let c = at(0);
    w.build(Machine::Hoop, c).unwrap();
    let i = w.building_at(c).unwrap();
    w.set_tile(c.x - 1, c.y - 2, Tile::STONE.0);
    assert!(h.turn(&mut w, c));
    assert_eq!(
        h.take_turn_note(),
        Some("Кольцу некуда повернуться: с той стороны наверху занято")
    );
    assert_eq!((w.beams.placed()[i].dir, h.undo_len()), (0, 0));
    w.set_tile(c.x - 1, c.y - 2, Tile::AIR.0);
    assert!(h.turn(&mut w, c));
    assert_eq!(h.take_turn_note(), None);
    w.set_tile(c.x + 1, c.y - 3, Tile::STONE.0);
    assert!(!h.undo(&mut w));
    assert_eq!((w.beams.placed()[i].dir, h.undo_len()), (1, 1));
    w.set_tile(c.x + 1, c.y - 3, Tile::AIR.0);
    assert!(h.undo(&mut w));
    assert_eq!(w.beams.placed()[i].dir, 0);
}

#[test]
fn turning_a_mirror_is_a_separate_step_from_placing_it() {
    let (mut w, tools, mut h) = workshop(Item::MIRROR);
    let dir = |w: &GameWorld| w.beams.placed()[w.building_at(at(0)).unwrap()].dir;
    h.stroke_to(&mut w, &tools, at(0), false, true);
    assert!(h.finish(&w));
    assert_eq!(dir(&w), 0);
    assert!(h.turn(&mut w, at(0)));
    assert_eq!(dir(&w), 1);
    assert!(h.undo(&mut w));
    assert_eq!(dir(&w), 0);
    assert!(h.redo(&mut w));
    assert_eq!(dir(&w), 1);
    assert!(h.undo(&mut w) && h.undo(&mut w));
    assert!(w.building_at(at(0)).is_none());
    assert!(h.redo(&mut w));
    assert_eq!(dir(&w), 0);
    // Если зеркало крутили на прогулке, повтор постановки вернёт новый угол.
    let i = w.building_at(at(0)).unwrap();
    w.turn(i).unwrap();
    assert!(h.undo(&mut w) && h.redo(&mut w));
    assert_eq!(dir(&w), 1);
}

#[test]
fn a_busy_bench_returns_its_ingredients_once_after_redo_undo_and_quick_save() {
    use mur_glitch_core::world::save;

    let (mut w, tools, mut h) = workshop(Item::WORKBENCH);
    w.clock.set_clock(2);
    let c = at(2);
    w.build(Machine::Chest, at(0)).unwrap();
    w.build(Machine::Bench, c).unwrap();
    let i = w.building_at(c).unwrap();
    let sand = Stack::new(Item::SAND, 2);
    *slot(&mut w, 0) = sand;
    w.bag.seen.insert(Item::SAND);
    w.choose_sample(i, Item::GLASS);
    assert_eq!(w.hire(center((c.x, c.y))).0, Some(i));
    for _ in 0..90 {
        w.step();
    }
    assert_eq!(*slot(&mut w, 0), Stack::EMPTY);
    let check_parts = |w: &GameWorld| {
        let bench = w.bench(w.building_at(c).unwrap()).unwrap();
        assert_eq!(bench.numbers().last(), Some(&2));
        assert!(w.drops.list.is_empty());
    };
    check_parts(&w);
    h.stroke_to(&mut w, &tools, c, true, true);
    assert!(h.finish(&w));
    assert!(h.undo(&mut w));
    check_parts(&w);
    assert!(h.redo(&mut w));
    assert!(w.building_at(c).is_none());
    assert!(h.undo(&mut w));
    // Сохраняем до первого шага, пока взятый песок ещё у мастера.
    let file = save::encode(&w.save());
    let player = Player {
        hotbar: 6,
        skills: Skills(0),
        auto_step: false,
    };
    let mut w = GameWorld::open(save::decode(&file).unwrap(), player).unwrap();
    check_parts(&w);
    // Снимаем образец, иначе мастер тут же начнёт следующее стекло.
    let i = w.building_at(c).unwrap();
    w.choose_sample(i, Item::NONE);
    for _ in 0..2 {
        w.step();
        assert_eq!(*slot(&mut w, 0), sand);
        assert_eq!(w.bench(i).unwrap().numbers().last(), Some(&0));
        assert!(w.drops.list.is_empty());
    }
}

#[test]
fn claiming_an_old_basket_does_not_consume_a_worker_waiting_for_a_new_one() {
    use mur_glitch_core::world::Work;

    let (mut w, mut tools, mut h) = workshop(Item::WORK_BASKET);
    let first = at(0);
    let old = at(4);
    w.build(Machine::Basket, first).unwrap();
    w.build(Machine::Basket, old).unwrap();
    let i = w.building_at(old).unwrap();
    let Work::Place(place) = &mut w.buildings[i].work else {
        unreachable!()
    };
    place.owner = None;
    w.sower.nick = "Пушинка".into();
    tools.pick(&Palette::new(&w.catalog, vec![]), Brush::Worker);
    let mut draw = |w: &mut GameWorld, cell: Cell, erase| {
        assert_eq!(h.stroke_to(w, &tools, cell, erase, true), None);
        assert_eq!(h.finish(w), erase);
    };
    draw(&mut w, first, false);
    let worker = |w: &GameWorld, c| {
        w.workplace(w.building_at(c).unwrap())
            .unwrap()
            .worker
            .unwrap()
    };
    let waiting = worker(&w, first);
    draw(&mut w, first, true);
    draw(&mut w, old, false);
    let claimed = w.workplace(w.building_at(old).unwrap()).unwrap();
    assert_eq!(claimed.owner, Some(w.uid));
    assert_eq!(claimed.nick, "Пушинка");
    assert_ne!(worker(&w, old).name, waiting.name);
    w.build(Machine::Basket, first).unwrap();
    assert_eq!(worker(&w, first), waiting);
}

#[test]
fn dismissing_the_worker_mid_job_keeps_the_bench_and_returns_supplies_only_once() {
    use mur_glitch_core::world::{save, Omen};

    let (mut w, mut tools, mut h) = workshop(Item::WORKBENCH);
    w.clock.set_clock(2);
    let cell = at(2);
    w.build(Machine::Chest, at(0)).unwrap();
    w.build(Machine::Bench, cell).unwrap();
    let i = w.building_at(cell).unwrap();
    let sand = Stack::new(Item::SAND, 2);
    *slot(&mut w, 0) = sand;
    w.bag.seen.insert(Item::SAND);
    w.choose_sample(i, Item::GLASS);
    tools.pick(&Palette::new(&w.catalog, vec![]), Brush::Worker);
    let mut click = |w: &mut GameWorld| {
        assert_eq!(h.stroke_to(w, &tools, cell, false, true), None);
        assert!(!h.finish(w));
        let at = center((cell.x, cell.y));
        assert!(w.omens.contains(&Omen::Puff { at }));
    };
    click(&mut w);
    for _ in 0..90 {
        w.step();
    }
    assert_eq!(*slot(&mut w, 0), Stack::EMPTY);
    assert_eq!(w.bench(i).unwrap().numbers().last(), Some(&2));
    click(&mut w);
    assert!(w.workplace(i).unwrap().worker.is_none());
    assert_eq!((h.painted, h.strokes, h.undo_len()), (2, 0, 0));
    // F5 прежде, чем верстак успеет вернуть песок в сундук.
    let bytes = save::encode(&w.save());
    let player = Player {
        hotbar: 6,
        skills: Skills(0),
        auto_step: false,
    };
    let mut w = GameWorld::open(save::decode(&bytes).unwrap(), player).unwrap();
    for _ in 0..3 {
        w.step();
        let i = w.building_at(cell).unwrap();
        assert!(w.workplace(i).unwrap().worker.is_none());
        assert_eq!(w.bench(i).unwrap().numbers().last(), Some(&0));
        assert_eq!(*slot(&mut w, 0), sand);
        assert!(w.drops.list.is_empty());
    }
}
