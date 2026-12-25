use mur_glitch_core::episode::{World, AIR, COLS, DIRT, ROWS, STONE};

fn volume(world: &World) -> u32 {
    (0..ROWS)
        .map(|y| (0..COLS).map(|x| u32::from(world.water(x, y))).sum::<u32>())
        .sum()
}

#[test]
fn gate_matches_godot_at_five_checkpoints() {
    let mut w = World::start();
    assert_eq!((w.x, w.y, w.blocks, w.target()), (190, 240, 0, (11, 11)));
    assert_eq!((w.tile(11, 11), volume(&w)), (DIRT, 64));
    assert!(w.dig(11, 11));
    assert_eq!((w.tile(11, 11), w.blocks), (AIR, 1));
    let mut rows = include_str!("../fixtures/flow.txt").lines();
    for step in [1, 3, 10, 30, 60] {
        while w.tick < step * 3 {
            w.step(0, false);
        }
        let mut levels = String::new();
        for y in 11..14 {
            for x in 0..COLS {
                levels.push(char::from(b'0' + w.water(x, y)));
            }
        }
        assert_eq!(format!("{step} {levels}"), rows.next().unwrap());
        assert_eq!(volume(&w), 64);
    }
    assert!(rows.next().is_none());
    assert!(w.place(11, 11));
    assert_eq!((w.blocks, w.tile(11, 11), w.water(11, 11)), (0, DIRT, 0));
    assert_eq!(volume(&w), 64);
}

#[test]
fn save_in_midair_and_continue_identically() {
    let mut w = World::start();
    assert!(w.dig(11, 11));
    for n in 0..10 {
        w.step(-1, n == 4);
    }
    assert!(w.x < 190 && w.y < 240 && !w.grounded);
    let mut loaded = World::decode(&w.encode()).unwrap();
    assert_eq!(loaded, w);
    for tick in 0..180 {
        let dx = if tick < 30 { 1 } else { 0 };
        loaded.step(dx, false);
        w.step(dx, false);
        assert_eq!(w, loaded, "шаг {tick}");
    }
    assert!(loaded.grounded);
    assert_eq!(volume(&loaded), 64);
}

#[test]
fn walls_inventory_and_invalid_commands() {
    let mut w = World::start();
    let before = w.clone();
    assert!(!w.place(10, 11));
    assert!(!w.dig(20, 11));
    assert!(!w.dig(-1, 11));
    assert!(!w.dig(9, 14));
    assert_eq!(w.tile(9, 14), STONE);
    assert_eq!(w, before);
    assert!(w.dig(11, 11));
    assert!(!w.place(9, 11));
    assert!(w.place(11, 11));
    assert_eq!(w, before);
    for _ in 0..60 {
        w.step(1, false);
    }
    // Упираемся в стенку шлюза и падаем в узкий канал на два ряда ниже.
    assert_eq!((w.x, w.y), (212, 280));
    w.step(0, true);
    let mut held = w.clone();
    for _ in 0..10 {
        w.step(0, false);
        held.step(0, true);
    }
    assert_eq!(w, held);
}

#[test]
fn invalid_saves_are_rejected() {
    let data = World::start().encode();
    for i in [0, 3, 8, 57, data.len() - 1] {
        assert!(World::decode(&data[..i]).is_none());
        let mut broken = data;
        broken[i] ^= 1;
        assert!(World::decode(&broken).is_none());
    }
}
