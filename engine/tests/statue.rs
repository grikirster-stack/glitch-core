//! Памятник самому себе, от пустой плиты до возврата рыбок (сценарий cat_statue).
use mur_glitch_core::{
    body::center,
    catalog::{Item, Machine, Tile},
    godot::Variant,
    inventory::Stack,
    paws::Hands,
    skills::Skills,
    terrain::{Biome, WIDTH},
    world::{save, Deed, Denial, GameWorld, Input, Player, Purse, Reply, StatueReply},
    worldgen::Cell,
};

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};
const AT: Cell = Cell { x: 101, y: 9 };

fn yard(workshop: bool) -> GameWorld {
    let mut w = if workshop {
        GameWorld::new_workshop(31337, Biome::Meadow, PLAYER, 1)
    } else {
        GameWorld::new(31337, Biome::Meadow, PLAYER)
    };
    let purse = Purse {
        fish: Some(39),
        ..Purse::default()
    };
    w.take_purse(purse, 7);
    w.sower.nick = "Мурка".into();
    w.statue_look = Some(0x1234);
    w.hero.position = center((100, 9)).offset(0., -3.);
    w.set_tile(100, 10, Tile::GRASS.0);
    w.bag.slots.fill(Stack::EMPTY);
    w
}

fn press(w: &mut GameWorld) -> StatueReply {
    assert_eq!(w.target(AT).unwrap().deed, Deed::Statue);
    let Some(Reply::Statue(i, result)) = w.touch(AT, true) else {
        panic!("памятник не ответил на E")
    };
    assert_eq!(w.building_at(AT), Some(i));
    assert_eq!(w.touch(AT, false), None);
    result
}

fn reopen(tree: &Variant, purse: Purse) -> GameWorld {
    let bytes = save::encode(tree);
    let mut w = GameWorld::open(save::decode(&bytes).unwrap(), PLAYER).unwrap();
    w.take_purse(purse, 8);
    w
}

#[test]
fn four_clear_cells_are_needed_even_for_the_breakable_base() {
    let mut w = yard(false);
    w.bag.slots[w.bag.selected] = Stack::new(Item::STATUE, 1);
    w.set_tile(AT.x, AT.y - 3, Tile::STONE.0);
    assert_eq!(w.build_held(AT), Err(Denial::Cramped));
    assert_eq!(w.bag.count_of(Item::STATUE), 1);
    w.set_tile(AT.x, AT.y - 3, Tile::AIR.0);
    w.build_held(AT).unwrap();
    let i = w.building_at(AT).unwrap();
    let s = w.statue(i).unwrap();
    assert_eq!((s.level, s.paid, s.owner_uid), (0, 0, 0));
    assert_eq!(s.owner_nick, "Мурка");
    assert_eq!(s.look, 0x1234);
    assert_eq!(w.bag.count_of(Item::STATUE), 0);
    assert_eq!(press(&mut w), StatueReply::Short { need: 40, have: 39 });
    assert_eq!(w.purse.fish, Some(39));
    assert!(w.damage(i, 1e6, 1.));
    assert!(w.building_at(AT).is_none());
}

#[test]
fn cooling_does_not_advance_the_machine_clock_from_an_old_save() {
    let mut w = yard(false);
    w.purse.fish = Some(120);
    w.build(Machine::Statue, AT).unwrap();
    let i = w.building_at(AT).unwrap();
    w.buildings[i].work_time = 421.625;
    let mut w = reopen(&w.save(), w.purse);
    let i = w.building_at(AT).unwrap();
    let original = w.buildings[i].work_time;
    assert_eq!(original, 421.625);
    assert_eq!(press(&mut w), StatueReply::Cast(1));
    for _ in 0..60 {
        w.step();
    }
    assert_eq!(press(&mut w), StatueReply::Cooling);
    for _ in 0..31 {
        w.step();
    }
    assert_eq!(press(&mut w), StatueReply::Cast(2));
    assert_eq!(w.buildings[i].work_time, original);
    assert_eq!(
        w.save().list("machines")[i].float("work_time", -1.),
        original
    );
}

#[test]
fn a_loaded_figure_keeps_its_look_until_the_profile_is_known() {
    let mut w = yard(false);
    w.purse.fish = Some(120);
    w.build(Machine::Statue, AT).unwrap();
    assert_eq!(press(&mut w), StatueReply::Cast(1));
    let mut w = reopen(&w.save(), w.purse);
    let i = w.building_at(AT).unwrap();
    w.step();
    assert_eq!(w.statue(i).unwrap().look, 0x1234);
    assert_eq!(press(&mut w), StatueReply::Cast(2));
    assert_eq!(w.save().list("machines")[i].int("look", -1), 0x1234);
    w.statue_look = Some(0);
    for _ in 0..61 {
        w.step();
    }
    assert_eq!(w.statue(i).unwrap().look, 0);
}

#[test]
fn casting_charges_each_metal_once_and_x_refunds_even_after_reopening() {
    let mut w = yard(false);
    w.purse.fish = Some(580);
    w.build(Machine::Statue, AT).unwrap();
    let i = w.building_at(AT).unwrap();
    let mut paid = 0;
    for (level, price) in [(1, 40), (2, 80), (3, 150), (4, 300)] {
        assert_eq!(press(&mut w), StatueReply::Cast(level));
        paid += price;
        if level == 1 {
            w.tick_statues(1.25);
            assert_eq!(press(&mut w), StatueReply::Cooling);
            w.tick_statues(0.25);
        } else {
            w.tick_statues(1.5);
        }
        let s = w.statue(i).unwrap();
        assert_eq!((s.level, s.paid), (level, paid));
        assert_eq!(w.purse.fish, Some(580 - i64::from(paid)));
        assert!(!w.damage(i, 1e6, 1.));
    }
    w.statue_look = Some(0x5678);
    w.tick_statues(1.);
    assert_eq!(w.statue(i).unwrap().look, 0x5678);
    assert!(matches!(press(&mut w), StatueReply::Rubbed(_)));
    assert_eq!(w.statue(i).unwrap().rubs, 0);
    assert_eq!(w.purse.fish, Some(10));

    let before = w.save();
    let record = &before.list("machines")[i];
    assert_eq!(record.int("dir", -1), 2, "смотрит на хозяина слева");
    assert_eq!(record.int("look", -1), 0x5678);
    assert_eq!(record.int("statue_paid", -1), 570);
    let mut w = reopen(&before, w.purse);
    let s = w.statue(w.building_at(AT).unwrap()).unwrap();
    assert_eq!((s.level, s.paid, s.owner_uid), (4, 570, 0));
    w.play(Input {
        hands: Hands {
            at: center((AT.x, AT.y)),
            ..Hands::default()
        },
        take: true,
        ..Input::default()
    });
    assert!(w.building_at(AT).is_none());
    assert_eq!(w.bag.count_of(Item::STATUE), 1);
    assert_eq!(w.purse.fish, Some(580));

    // У мира старая запись, у кошелька уже есть расписка о переплавке.
    let mut old = reopen(&before, w.purse);
    let i = old.building_at(AT).unwrap();
    assert_eq!(old.statue(i).unwrap().paid, 0);
    let key = format!("statue_{}", AT.y as usize * WIDTH + AT.x as usize);
    let tree = old.save();
    let draws = tree.get("game").unwrap().get("fish_draws").unwrap();
    assert_eq!(draws.int(&key, 0), 570);
    old.pick_up(i).unwrap();
    assert_eq!(old.purse.fish, Some(580));
}

#[test]
fn the_workshop_casts_for_free_and_never_credits_the_wallet() {
    let mut w = yard(true);
    w.build(Machine::Statue, AT).unwrap();
    for level in 1..=4 {
        assert_eq!(press(&mut w), StatueReply::Cast(level));
        w.tick_statues(1.5);
    }
    let i = w.building_at(AT).unwrap();
    assert_eq!(w.statue(i).unwrap().paid, 0);
    assert!(w.save().list("machines")[i].get("statue_paid").is_none());
    w.pick_up(i).unwrap();
    assert_eq!(w.purse.fish, None);
    assert!(w.purse.paid.is_empty());
}

/// Постройка из чужого мира или со старого сервера.
fn imported(change: impl FnOnce(&mut Variant)) -> GameWorld {
    let mut w = yard(false);
    w.build(Machine::Statue, AT).unwrap();
    let mut tree = w.save();
    let Some(Variant::Array(rows)) = tree.get_mut("machines") else {
        panic!("в записи нет построек")
    };
    let s = &mut rows[w.building_at(AT).unwrap()];
    s.set("owner_uid", 77);
    s.set("owner_nick", "Боря");
    change(s);
    reopen(&tree, w.purse)
}

#[test]
fn only_visitors_count_and_only_once_per_three_seconds() {
    let mut w = imported(|_| {});
    assert_eq!(press(&mut w), StatueReply::Empty);
    let i = w.building_at(AT).unwrap();
    assert_eq!(w.pick_up(i), Err(Denial::Foreign));
    let mut w = imported(|s| {
        s.set("level", 1);
        s.set("statue_paid", 40);
        s.set("rubs", 7);
    });
    let i = w.building_at(AT).unwrap();
    for (dt, count) in [(0., 8), (2.75, 8), (0.25, 9)] {
        w.tick_statues(dt);
        assert!(matches!(press(&mut w), StatueReply::Rubbed(_)));
        assert_eq!(w.statue(i).unwrap().rubs, count);
    }
    assert_eq!(w.pick_up(i), Err(Denial::Foreign));
    let s = w.statue(i).unwrap();
    assert_eq!((s.owner_uid, s.level, s.paid), (77, 1, 40));
    assert_eq!(s.owner_nick, "Боря");
    assert_eq!(w.purse.fish, Some(39));
}

#[test]
fn an_unclaimed_statue_refunds_the_taker_but_never_more_than_all_four_metals() {
    let mut w = imported(|s| {
        s.set_or_drop("owner_uid", None::<Variant>);
        s.set("level", 99);
        s.set("statue_paid", 1 << 30);
        s.set("rubs", -4);
        s.set("look", -1);
    });
    let i = w.building_at(AT).unwrap();
    let s = w.statue(i).unwrap();
    assert_eq!(
        (s.owner_uid, s.level, s.paid, s.rubs, s.look),
        (-1, 4, 570, 0, 0xffff)
    );
    w.pick_up(i).unwrap();
    assert_eq!(w.purse.fish, Some(609));
}
