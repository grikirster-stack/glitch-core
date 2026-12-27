//! Ящик червя в мире: лапы, окно, датчики и сохранённая нора.
use mur_glitch_core::{
    beams::Device,
    body::center,
    catalog::{Item, Machine},
    godot::Variant,
    inventory::Stack,
    skills::Skills,
    terrain::Biome,
    world::{save, Command, Deed, Denial, GameWorld, Outcome, Player, Reply, RequestOp},
    worldgen::Cell,
};

const PLAYER: Player = Player {
    hotbar: 6,
    skills: Skills(0),
    auto_step: false,
};
const BOX: Cell = Cell { x: 200, y: 12 };

fn world() -> GameWorld {
    let mut w = GameWorld::new(4242, Biome::Meadow, PLAYER);
    w.bag.selected = 0;
    w.bag.slots[0] = Stack::new(Item::REQUEST_BOX, 1);
    w.build_held(BOX).unwrap();
    assert!(w.bag.slots[0].is_empty());
    w
}

fn edit(w: &mut GameWorld, op: RequestOp) -> String {
    let Outcome::Words(note) = w.fulfil(Command::Request { cell: BOX, op }) else {
        panic!("Ящик должен ответить строкой")
    };
    note
}

fn reopen(data: &Variant) -> GameWorld {
    let file = save::encode(data);
    GameWorld::open(save::decode(&file).unwrap(), PLAYER).unwrap()
}

#[test]
fn open_the_box_and_take_it_only_after_unloading() {
    let mut w = world();
    let i = w.building_at(BOX).unwrap();
    w.hero.position = center((BOX.x, BOX.y - 1));
    assert_eq!(w.target(BOX).unwrap().deed, Deed::Open);
    assert_eq!(w.touch(BOX, true), Some(Reply::Foreign(BOX)));
    w.fulfil(Command::OpenBag(Some(BOX)));
    assert_eq!(w.opened(), Some(i));
    assert!(!w.can_lock());
    let before = w.bag.count_of(Item::COAL);
    assert_eq!(w.put_request(BOX, Item::COAL, 4), 0);
    assert_eq!(w.pick_up(i), Err(Denial::NotEmpty));
    w.fulfil(Command::EmptyChest);
    w.fulfil(Command::CloseBag);
    assert_eq!(w.bag.count_of(Item::COAL), before + 4);
    assert_eq!(w.pick_up(i).unwrap().item, Item::REQUEST_BOX);
    // Опоздавшая команда не должна поменять обычный сундук на том же месте.
    w.build(Machine::Chest, BOX).unwrap();
    assert!(edit(&mut w, RequestOp::Ask(2)).is_empty());
    assert!(w.request_box(BOX).is_none());
    assert_eq!(w.put_request(BOX, Item::COAL, 4), 4);
}

#[test]
fn breaking_the_box_spills_its_cargo() {
    let mut w = world();
    w.put_request(BOX, Item::COPPER_ORE, 3);
    let i = w.building_at(BOX).unwrap();
    assert!(w.damage(i, 120.0, 0.0));
    let drops = w.drops.list.iter().map(|d| d.stack).collect::<Vec<_>>();
    assert_eq!(
        drops,
        [
            Stack::new(Item::COPPER_ORE, 3),
            Stack::new(Item::REQUEST_BOX, 1)
        ]
    );
}

#[test]
fn turning_replaces_the_order_but_keeps_limits_and_cargo() {
    let mut w = world();
    assert!(edit(&mut w, RequestOp::Ask(usize::MAX)).is_empty());
    assert!(edit(&mut w, RequestOp::Ask(2)).contains("По очереди"));
    let limit = RequestOp::Keep { cargo: 2, up: true };
    assert!(edit(&mut w, limit).contains("меньше 10"));
    w.put_request(BOX, Item::STONE, 6);
    assert_eq!(
        w.request_box(BOX).unwrap().ask_ids(),
        [Item::COAL, Item::STONE]
    );
    w.turn(w.building_at(BOX).unwrap()).unwrap();
    let w = reopen(&w.save());
    let b = w.request_box(BOX).unwrap();
    assert_eq!(b.ask_ids(), [Item::COPPER_ORE]);
    assert_eq!(b.keep_of(2), 10);
    assert_eq!(b.count_of(Item::STONE), 6);
}

#[test]
fn legacy_limit_rounds_only_when_reloading_individual_limits() {
    let w = world();
    let mut data = w.save();
    let Some(Variant::Array(list)) = data.get_mut("machines") else {
        panic!("Нет построек")
    };
    let record = &mut list[w.building_at(BOX).unwrap()];
    record.set("keep", 17);
    record.set_or_drop("keeps", None::<Variant>);
    let w = reopen(&data);
    assert_eq!(w.request_box(BOX).unwrap().keeps, [17; 8]);
    let data = w.save();
    let record = &data.list("machines")[w.building_at(BOX).unwrap()];
    assert!(record.get("keep").is_none());
    assert_eq!(record.get("keeps"), Some(&Variant::from_iter([17; 8])));
    let w = reopen(&data);
    assert_eq!(w.request_box(BOX).unwrap().keeps, [10; 8]);
}

#[test]
fn sensors_watch_the_selected_limits() {
    let mut w = world();
    let sensors = [(-1, 3), (1, 5)].map(|(dx, turns)| {
        let at = Cell {
            x: BOX.x + dx,
            ..BOX
        };
        w.build(Machine::Sensor, at).unwrap();
        let i = w.building_at(at).unwrap();
        for _ in 0..turns {
            w.turn(i).unwrap();
        }
        i
    });
    let read = |w: &mut GameWorld| {
        for _ in 0..20 {
            w.step();
        }
        sensors.map(|i| match w.beams.placed()[i].device {
            Device::Gate { open, .. } => open,
            _ => panic!("Нет датчика"),
        })
    };
    edit(&mut w, RequestOp::Keep { cargo: 0, up: true });
    w.put_request(BOX, Item::COAL, 9);
    assert_eq!(read(&mut w), [false, true], "уголь есть, но его мало");
    w.put_request(BOX, Item::COAL, 1);
    assert_eq!(read(&mut w), [true, false], "достигнут предел заказа");
    edit(&mut w, RequestOp::Ask(2));
    assert_eq!(read(&mut w), [false, false], "камень без предела");
    edit(&mut w, RequestOp::Keep { cargo: 2, up: true });
    assert_eq!(read(&mut w), [false, true], "не хватает камня");
}

/// Нору пока читаем только из файла. От неё до ящика две клетки.
fn with_worm(gear: i32, trips: i32) -> GameWorld {
    let mut data = world().save();
    let Some(Variant::Array(list)) = data.get_mut("machines") else {
        panic!("Нет построек")
    };
    let mut worm = Variant::Nil;
    worm.set("name", 1);
    worm.set("gear", gear);
    worm.set("trips", trips);
    let mut home = Variant::Nil;
    home.set("kind", "WormBurrow");
    home.set(
        "cell",
        Cell {
            x: BOX.x - 2,
            ..BOX
        },
    );
    home.set("worm", worm);
    list.push(home);
    reopen(&data)
}

#[test]
fn the_worm_provides_gear_only_to_its_linked_box() {
    let mut w = with_worm(1, 59);
    assert_eq!(w.request_box(BOX).unwrap().gear, Some(1));
    edit(&mut w, RequestOp::Ask(5));
    assert!(w.request_box(BOX).unwrap().asked(5), "зуб открывает железо");
    let note = edit(&mut w, RequestOp::Ask(6));
    assert!(note.contains("Шнурок подрастёт через 1 рейс"), "{note}");
    assert!(!w.request_box(BOX).unwrap().asked(6));

    // При равном расстоянии выигрывает левый ящик, хотя его поставили позже.
    let left = Cell {
        x: BOX.x - 4,
        ..BOX
    };
    w.build(Machine::RequestBox, left).unwrap();
    assert_eq!(w.request_box(left).unwrap().gear, Some(1));
    assert_eq!(w.request_box(BOX).unwrap().gear, None);
    w.pick_up(w.building_at(left).unwrap()).unwrap();
    assert_eq!(w.request_box(BOX).unwrap().gear, Some(1));

    let mut w = with_worm(2, 60);
    edit(&mut w, RequestOp::Ask(6));
    edit(&mut w, RequestOp::Ask(7));
    let b = w.request_box(BOX).unwrap();
    assert_eq!(b.ask_ids(), [Item::COAL, Item::CRYSTAL, Item::SULFUR]);
    w.advance_request(BOX);
    assert!(w.request_turned_note(BOX)[0].contains("Шнурок принесёт за рейс 3."));
}

#[test]
fn undo_turn_restores_the_cargo_list_but_keeps_new_deliveries() {
    use mur_glitch_core::editor::stroke::History;
    let mut w = GameWorld::new_workshop(31337, Biome::Meadow, PLAYER, 1);
    let mut history = History::default();
    w.build(Machine::RequestBox, BOX).unwrap();
    edit(&mut w, RequestOp::Ask(2));
    assert!(history.turn(&mut w, BOX));
    assert_eq!(w.request_box(BOX).unwrap().asks, 2);
    edit(&mut w, RequestOp::Keep { cargo: 1, up: true });
    assert_eq!(w.put_request(BOX, Item::COPPER_ORE, 3), 0);
    assert!(history.undo(&mut w));
    let b = w.request_box(BOX).unwrap();
    assert_eq!((b.dir, b.asks, b.keeps[1]), (0, 5, 10));
    assert_eq!(b.count_of(Item::COPPER_ORE), 3);
    assert!(history.redo(&mut w));
    let b = w.request_box(BOX).unwrap();
    assert_eq!((b.dir, b.asks, b.keeps[1]), (1, 2, 10));
    assert_eq!(b.count_of(Item::COPPER_ORE), 3);
    // Пока гуляли, выбрали ещё один груз. Нельзя стереть его старой отменой.
    edit(&mut w, RequestOp::Ask(3));
    assert!(!history.undo(&mut w));
    assert_eq!(w.request_box(BOX).unwrap().asks, 10);
    edit(&mut w, RequestOp::Ask(3));
    assert!(history.undo(&mut w));
    edit(&mut w, RequestOp::Ask(4));
    assert!(!history.redo(&mut w));
    assert_eq!(w.request_box(BOX).unwrap().asks, 21);
}
