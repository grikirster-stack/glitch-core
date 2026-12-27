#[test]
fn pasting_over_a_stall_restores_its_customers_and_exactly_one_seller() {
    use mur_glitch_core::{
        body::center,
        catalog::Machine,
        editor::stroke::History,
        skills::Skills,
        terrain::Biome,
        world::{work::Job, GameWorld, Player, Work},
        worldgen::Cell,
    };

    let player = Player {
        hotbar: 6,
        skills: Skills(0),
        auto_step: false,
    };
    let mut w = GameWorld::new_workshop(4242, Biome::Meadow, player, 1);
    let shop = Cell { x: 100, y: 8 };
    let chest = Cell { x: 102, y: 8 };
    let here = center((shop.x, shop.y));
    w.clock.set_clock(2);
    w.hero.teleport(here);
    w.build(Machine::Chest, chest).unwrap();
    w.build(Machine::Stall, shop).unwrap();
    let i = w.building_at(shop).unwrap();
    w.step();
    assert_eq!(w.hire(here).0, Some(i));
    let seller = w.workplace(i).unwrap().worker.unwrap();

    // Ускоряем только приход. Самого покупателя и его заказ создаёт прилавок.
    let Work::Place(place) = &mut w.buildings[i].work else {
        unreachable!()
    };
    let Job::Stall(stall) = &mut place.job else {
        unreachable!()
    };
    stall.next = 0.;
    w.step();
    assert!(w.stall(i).unwrap().waiting().is_some());
    let queue = w.save().list("machines")[i].list("queue").to_vec();
    assert_eq!(queue.len(), 1);

    let sketch = w.capture_sketch([chest.x, chest.y, 1, 1]).unwrap();
    let mut history = History::default();
    assert!(history.place_sketch(&mut w, &sketch, shop).unwrap() > 0);
    let check = |w: &GameWorld, restored: bool| {
        let i = w.building_at(shop).unwrap();
        let saved = w.save();
        let waiting = saved.get("game").unwrap().get("workers_waiting").unwrap();
        let waiting = &waiting.as_dictionary().unwrap().0;
        if restored {
            assert!(waiting.is_empty());
            assert_eq!(w.workplace(i).unwrap().worker, Some(seller));
            assert!(w.stall(i).unwrap().waiting().is_some());
            assert_eq!(saved.list("machines")[i].list("queue"), queue.as_slice());
        } else {
            assert_eq!(w.buildings[i].kind, Machine::Chest);
            assert_eq!(waiting.len(), 1);
            let rows = waiting[0].1.as_array().unwrap();
            assert_eq!(rows.len(), 1);
            assert_eq!(
                rows[0].as_array().unwrap()[0].as_int(),
                Some(seller.name.into())
            );
        }
    };
    check(&w, false);
    assert!(history.undo(&mut w));
    check(&w, true);
    assert!(history.redo(&mut w));
    check(&w, false);
    assert!(history.undo(&mut w));
    check(&w, true);
}

#[test]
fn refusal_before_removing_the_old_chest_preserves_the_map_and_redo() {
    use mur_glitch_core::{
        catalog::{Machine, Tile},
        editor::stroke::History,
        skills::Skills,
        terrain::Biome,
        world::{GameWorld, Player},
        worldgen::Cell,
    };

    let player = Player {
        hotbar: 6,
        skills: Skills(0),
        auto_step: false,
    };
    let mut w = GameWorld::new_workshop(31337, Biome::Meadow, player, 1);
    let at = Cell { x: 100, y: 8 };
    w.build(Machine::Chest, at).unwrap();
    let mut h = History::default();
    let mut piece = w.capture_sketch([at.x, at.y, 1, 1]).unwrap();
    let other = Cell { x: 102, y: 8 };
    assert_eq!(h.place_sketch(&mut w, &piece, other), Ok(1));
    assert!(h.undo(&mut w));
    let before = w.save();

    let mut machine = piece.list("machines")[0].clone();
    machine.set("kind", "Pylon");
    piece.set("machines", vec![machine]);
    assert!(h.place_sketch(&mut w, &piece, at).is_err());
    piece.set("tiles", vec![Tile::AIR.0; 2]);
    assert!(h.place_sketch(&mut w, &piece, at).is_err());
    assert_eq!(h.sketches_placed, 1);
    assert_eq!(h.undo_len(), 0);
    assert_eq!(h.redo_len(), 1);
    assert!(w.save() == before);
    assert!(h.redo(&mut w));
    assert_eq!(
        w.buildings[w.building_at(other).unwrap()].kind,
        Machine::Chest
    );
}
