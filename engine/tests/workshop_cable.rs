//! Канатка мастерской. После прогулки история видит уже другую карту.
use mur_glitch_core::{
    body::{cell_of, center},
    catalog::{Item, Machine, Tile},
    editor::{
        palette::{Brush, Palette, Tools},
        sketches::{mirror, Album},
        stroke::History,
    },
    godot::Variant,
    inventory::Stack,
    paws::Hands,
    skills::Skills,
    terrain::Biome,
    world::{GameWorld, Input, Lift, Player},
    worldgen::Cell,
};

const ROW: i32 = 9;

fn at(x: i32) -> Cell {
    Cell { x, y: ROW }
}

fn brush(w: &GameWorld, item: Item) -> Tools {
    let palette = Palette::new(&w.catalog, vec![]);
    let mut tools = Tools::open(&palette, &Variant::Nil);
    tools.pick(&palette, Brush::Item(item));
    assert_eq!(tools.brush(), Some(Brush::Item(item)));
    assert_eq!(tools.size(), 1);
    tools
}

fn click(h: &mut History, w: &mut GameWorld, tools: &Tools, c: Cell, erase: bool) {
    assert_eq!(h.stroke_to(w, tools, c, erase, true), None);
    assert!(h.pending_changes());
    assert!(h.finish(w));
}

/// Две опоры в небе. Никакого троса в рюкзаке нет.
fn pylons() -> (GameWorld, History, Tools) {
    let player = Player {
        hotbar: 10,
        skills: Skills(0),
        auto_step: false,
    };
    let mut w = GameWorld::new_workshop(31337, Biome::Meadow, player, 1);
    w.clock.set_clock(3);
    w.bag.slots.fill(Stack::EMPTY);
    w.bag.selected = 0;
    for x in 100..=215 {
        w.set_tile(x, ROW + 1, Tile::STONE.0);
    }
    w.begin_editing();
    let pylon = brush(&w, Item::PYLON);
    let mut h = History::default();
    assert_eq!(h.stroke_to(&mut w, &pylon, at(110), false, true), None);
    assert_eq!(h.stroke_to(&mut w, &pylon, at(120), false, false), None);
    assert!(h.finish(&w));
    assert!((111..=120).all(|x| w.building_at(at(x)).is_none()));
    click(&mut h, &mut w, &pylon, at(120), false);
    assert_eq!(w.cable.tied(at(110)), &[at(120)]);
    (w, h, pylon)
}

fn line() -> (GameWorld, History, Tools) {
    let (mut w, mut h, pylon) = pylons();
    let gondola = brush(&w, Item::GONDOLA);
    click(&mut h, &mut w, &gondola, at(110), false);
    assert!(w.cable.cabins[0].stands_at(at(110)));
    assert_eq!(h.undo_len(), 3);
    assert!(w.bag.slots.iter().all(|s| s.is_empty()));
    (w, h, pylon)
}

#[test]
fn erasing_the_cabin_or_middle_pylon_restores_what_hung_outside_the_brush() {
    let (mut w, mut h, tools) = line();
    assert!(h.undo(&mut w));
    assert!(w.cable.cabins.is_empty());
    assert!(h.redo(&mut w));
    let cabin = w.cable.cabins[0].clone();
    click(&mut h, &mut w, &tools, Cell { x: 110, y: ROW - 1 }, true);
    assert!(w.cable.cabins.is_empty());
    assert_eq!(w.cable.tied(at(110)), &[at(120)]);
    assert!(h.undo(&mut w));
    assert_eq!(w.cable.cabins, [cabin.clone()]);

    click(&mut h, &mut w, &tools, at(130), false);
    click(&mut h, &mut w, &tools, at(120), true);
    for pass in 0..2 {
        if pass == 1 {
            assert!(h.redo(&mut w));
        }
        assert!(w.building_at(at(120)).is_none());
        assert!([110, 130].iter().all(|&x| w.building_at(at(x)).is_some()));
        assert!(w.cable.cabins.is_empty());
        assert_eq!(w.cable.ropes().count(), 0);
        assert!(h.undo(&mut w));
        assert!(w.building_at(at(120)).is_some());
        assert_eq!(w.cable.tied(at(110)), &[at(120)]);
        assert_eq!(w.cable.tied(at(130)), &[at(120)]);
        assert_eq!(w.cable.tied(at(120)).len(), 2);
        assert_eq!(w.cable.cabins, [cabin.clone()]);
        assert!(w.drops.list.is_empty());
    }
}

/// В прогулке котик вызывает кабину к дальней опоре. Возвращаемся в редактор на ходу.
fn call(w: &mut GameWorld) {
    w.walk_from_editor(center((122, ROW)));
    w.play(Input::default());
    w.play(Input {
        hands: Hands {
            at: center((120, ROW)),
            ..Hands::default()
        },
        touch: true,
        ..Input::default()
    });
    assert_eq!(w.lift, Some(Lift::Called));
    for _ in 0..24 {
        w.play(Input::default());
    }
    w.begin_editing();
    assert!(w.cable.cabins[0].is_moving);
}

#[test]
fn undo_and_redo_never_rewind_a_surviving_cabin() {
    for end in [130, 210] {
        let (mut w, mut h, tools) = line();
        // Либо продлили ту же дорогу, либо натянули вторую вне досягаемости первой.
        if end == 210 {
            click(&mut h, &mut w, &tools, at(200), false);
        }
        click(&mut h, &mut w, &tools, at(end), false);
        assert_eq!(w.cable.tied(at(end)), &[at(end - 10)]);
        call(&mut w);
        let moving = w.cable.cabins[0].clone();
        assert!(h.undo(&mut w));
        assert!(w.building_at(at(end)).is_none());
        assert_eq!(w.cable.cabin(moving.id), Some(&moving));
        assert!(h.redo(&mut w));
        assert_eq!(w.cable.tied(at(end)), &[at(end - 10)]);
        assert_eq!(w.cable.cabin(moving.id), Some(&moving));
    }
}

#[test]
fn a_new_rope_on_a_walk_blocks_both_ways_of_removing_its_pylon() {
    for redo in [false, true] {
        let (mut w, mut h, tools) = pylons();
        if redo {
            click(&mut h, &mut w, &tools, at(120), true);
            assert!(h.undo(&mut w));
        }
        let counts = (h.undo_len(), h.redo_len());
        w.walk_from_editor(center((132, ROW)));
        w.bag.slots[0] = Stack::new(Item::PYLON, 1);
        w.bag.slots[1] = Stack::new(Item::CABLE, 1);
        w.play(Input::default());
        w.play(Input {
            hands: Hands {
                at: center((130, ROW)),
                place: true,
                ..Hands::default()
            },
            ..Input::default()
        });
        w.play(Input::default());
        w.begin_editing();
        assert_eq!(w.cable.tied(at(130)), &[at(120)]);
        let before = w.save();
        let changed = if redo { h.redo(&mut w) } else { h.undo(&mut w) };
        assert!(!changed);
        assert_eq!((h.undo_len(), h.redo_len()), counts);
        assert!(w.save() == before);
    }
}

#[test]
fn freight_is_safe_from_the_eraser_undo_and_paste() {
    let (mut w, mut h, tools) = line();
    w.build(Machine::Chest, at(107)).unwrap();
    w.build(Machine::OrderBox, at(123)).unwrap();
    let chest = w.building_at(at(107)).unwrap();
    w.buildings[chest].chest.as_mut().unwrap().slots[0] = Stack::new(Item::COAL, 40);
    w.choose_order(w.building_at(at(123)).unwrap(), 0, Item::COAL);
    call(&mut w);
    let cabin = &w.cable.cabins[0];
    assert!(cabin.cargo().eq([Stack::new(Item::COAL, 10)]));
    let (x, y) = cell_of(cabin.seat());
    assert_eq!(w.cable.cabin_near(center((x, y)), 0.), Some(cabin));
    let before = w.save();
    for c in [Cell { x, y }, at(120)] {
        assert!(h.stroke_to(&mut w, &tools, c, true, true).is_some());
        assert!(!h.finish(&w));
    }
    let piece = w.capture_sketch([107, ROW, 1, 1]).unwrap();
    assert!(h.place_sketch(&mut w, &piece, at(110)).is_err());
    assert!(!h.undo(&mut w));
    assert_eq!((h.undo_len(), h.redo_len()), (3, 0));
    assert!(w.save() == before);
}

#[test]
fn the_album_keeps_a_whole_line_and_mirrors_its_stop_without_touching_the_original() {
    let (mut w, mut h, _) = line();
    let cut = w.capture_sketch([110, ROW, 10, 1]).unwrap();
    assert!(cut.list("ropes").is_empty() && cut.list("cabins").is_empty());
    let mut album = Album::default();
    assert!(album.add(w.capture_sketch([110, ROW, 11, 1]).unwrap(), 1, 123));
    let album = Album::read(&album.encode()).unwrap();
    let sketch = album.find(1).unwrap();
    assert_eq!(sketch.list("ropes"), [Variant::from_iter([0, 0, 10, 0])]);
    assert_eq!(sketch.list("cabins"), [Variant::from_iter([0, 0])]);
    let flipped = mirror(sketch);
    let original = w.cable.cabins[0].clone();
    for (piece, stop) in [(sketch, 150), (&flipped, 160)] {
        assert_eq!(h.place_sketch(&mut w, piece, at(155)), Ok(4));
        assert_eq!(h.undo_len(), 4);
        assert_eq!(w.cable.tied(at(150)), &[at(160)]);
        assert!(w.cable.cabin_on_line(at(150)).unwrap().stands_at(at(stop)));
        assert_eq!(w.cable.ropes().count(), 2);
        assert_eq!(w.cable.cabin_on_line(at(110)), Some(&original));
        assert!(h.undo(&mut w));
        assert!(w.building_at(at(150)).is_none() && w.building_at(at(160)).is_none());
        assert!(w.cable.ropes().eq([(at(110), at(120))]));
        assert_eq!(w.cable.cabins, [original.clone()]);
    }
}

#[test]
fn redoing_two_cabins_after_a_walk_keeps_the_next_id_free() {
    let (mut w, mut h, _) = line();
    let one = w.capture_sketch([110, ROW, 11, 1]).unwrap();
    assert_eq!(h.place_sketch(&mut w, &one, at(135)), Ok(4));
    let two = w.capture_sketch([110, ROW, 31, 1]).unwrap();
    assert!(h.undo(&mut w));
    assert!(h.undo(&mut w));

    // У исходных опор гондолы нет. В другой части карты повесили две за один шаг.
    assert_eq!(h.place_sketch(&mut w, &two, at(185)), Ok(8));
    assert!(h.undo(&mut w));
    assert!(w.cable.cabins.is_empty());

    // На прогулке счётчик продвинулся лишь на один номер. Кабину забрали,
    // поэтому обе прежние линии можно вернуть, не задевая новых построек.
    w.walk_from_editor(center((112, ROW)));
    w.bag.slots[0] = Stack::new(Item::GONDOLA, 1);
    w.play(Input::default());
    w.play(Input {
        hands: Hands {
            at: center((110, ROW)),
            place: true,
            ..Hands::default()
        },
        ..Input::default()
    });
    assert_eq!(w.lift, Some(Lift::Hung(false)));
    w.play(Input::default());
    w.play(Input {
        hands: Hands {
            at: center((110, ROW - 1)),
            ..Hands::default()
        },
        take: true,
        ..Input::default()
    });
    w.play(Input::default());
    assert!(w.cable.cabins.is_empty());
    w.begin_editing();

    assert!(h.redo(&mut w));
    assert_eq!(w.cable.cabins.len(), 2);
    let gondola = brush(&w, Item::GONDOLA);
    click(&mut h, &mut w, &gondola, at(110), false);
    assert_eq!(w.cable.cabins.len(), 3);
    for cabin in &w.cable.cabins {
        assert_eq!(w.cable.cabin(cabin.id), Some(cabin));
    }
}

#[test]
fn an_eraser_across_two_routes_restores_the_original_station_and_cabin_order() {
    let (mut w, mut h, pylon) = line();
    let one = w.capture_sketch([110, ROW, 11, 1]).unwrap();
    assert_eq!(h.place_sketch(&mut w, &one, at(135)), Ok(4));
    let before = w.cable.clone();
    for x in [110, 130] {
        assert_eq!(h.stroke_to(&mut w, &pylon, at(x), true, true), None);
    }
    assert!(h.finish(&w));
    assert!(w.cable.cabins.is_empty());
    assert!(h.undo(&mut w));
    assert_eq!(
        w.cable.ropes().collect::<Vec<_>>(),
        before.ropes().collect::<Vec<_>>()
    );
    assert_eq!(w.cable.cabins, before.cabins);
}
