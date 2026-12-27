//! Прокат на площадке над лагерем и на готовом курорте (сценарий ski_rental).
use mur_glitch_core::{
    body::center,
    catalog::{Item, Machine, Tile},
    inventory::Stack,
    skills::Skills,
    terrain::Biome,
    world::{save, Deed, Denial, GameWorld, Input, Notice, Player, Rental, Reply, Slot},
    worldgen::Cell,
};

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};
const BOOTH: Cell = Cell { x: 101, y: 9 };
const OTHER: Cell = Cell { x: 98, y: 9 };

fn snow(workshop: bool) -> GameWorld {
    let mut w = if workshop {
        GameWorld::new_workshop(31337, Biome::Meadow, PLAYER, 1)
    } else {
        GameWorld::new(31337, Biome::Meadow, PLAYER)
    };
    for x in 96..106 {
        w.set_tile(x, 10, Tile::SNOW.0);
    }
    w.hero.position = center((100, 9)).offset(0., -3.);
    w.bag.slots.fill(Stack::EMPTY);
    w.bag.selected = 0;
    w
}

fn press(w: &mut GameWorld, expected: Rental) {
    assert_eq!(w.target(BOOTH).unwrap().deed, Deed::Rent);
    assert_eq!(w.touch(BOOTH, true), Some(Reply::Rental(expected)));
    assert_eq!(w.touch(BOOTH, false), None);
}

#[test]
fn a_booth_needs_three_clear_cells_and_room_under_the_limit() {
    for workshop in [false, true] {
        let mut w = snow(workshop);
        w.bag.slots[0] = Stack::new(Item::SKI_RENTAL, 2);
        w.set_rental_rules(0, 10);
        assert_eq!(w.build_held(BOOTH), Err(Denial::RentalLimit(0)));
        w.set_rental_rules(1, 10);
        w.set_tile(101, 7, Tile::STONE.0);
        assert_eq!(w.build_held(BOOTH), Err(Denial::Cramped));
        w.set_tile(101, 7, Tile::AIR.0);
        let above = Cell { y: 8, ..OTHER };
        w.build(Machine::Chest, above).unwrap();
        assert_eq!(w.build_held(OTHER), Err(Denial::Cramped));
        w.pick_up(w.building_at(above).unwrap()).unwrap();
        w.bag.hold(Item::SKI_RENTAL);
        w.build_held(BOOTH).unwrap();
        let i = w.building_at(BOOTH).unwrap();
        assert!(w.owns_rental(i));
        assert_eq!(w.build_held(OTHER), Err(Denial::RentalLimit(1)));
        assert_eq!(
            w.bag.count_of(Item::SKI_RENTAL),
            if workshop { 2 } else { 1 }
        );
        w.set_rental_rules(2, 10);
        w.build_held(OTHER).unwrap();
        assert!(w.building_at(OTHER).is_some());
        w.purse.fish = Some(7);
        press(&mut w, Rental::Taken(Item::SLED));
        assert_eq!(w.purse.fish, Some(7));
        assert_eq!(w.bag.selected_stack().item, Item::RENT_SLED);
    }
}

#[test]
fn a_resort_booth_counts_towards_the_limit_and_needs_claiming_first() {
    let mut w = GameWorld::new(31337, Biome::Snow, PLAYER);
    let i = w
        .buildings
        .iter()
        .position(|b| b.kind == Machine::SkiRental)
        .unwrap();
    assert_eq!(
        w.build(Machine::SkiRental, BOOTH),
        Err(Denial::RentalLimit(1))
    );
    assert!(!w.owns_rental(i));
    assert_eq!(w.rental_hint(i, true), "[E] — занять прокат");
    let Cell { x, y } = w.buildings[i].cell;
    w.hero.position = center((x, y)).offset(40., 0.);
    assert_eq!(w.rent(i), Rental::Far);
    w.hero.position = center((x, y));
    assert_eq!(w.rent(i), Rental::Claimed);
    assert!(w.owns_rental(i));
    assert_eq!(w.bag.count_of(Item::RENT_SLED), 0);
    assert_eq!(
        w.rental_hint(i, false),
        "[E] — санки бесплатно · ПКМ — выбрать"
    );
    assert_eq!(w.rental_hint(i, true), "[E] — санки бесплатно");
    assert_eq!(w.rent(i), Rental::Taken(Item::SLED));
}

#[test]
fn turning_changes_the_offer_and_holding_e_never_dismantles_it() {
    let mut w = snow(false);
    w.build(Machine::SkiRental, BOOTH).unwrap();
    let i = w.building_at(BOOTH).unwrap();
    for gear in [Item::SLED, Item::SKIS, Item::SNOWBOARD] {
        assert_eq!(w.rental_gear(i), gear);
        press(&mut w, Rental::Taken(gear));
        w.play(Input::default());
        assert_eq!(w.hero.gear, Some(gear));
        assert_eq!(w.bag.count_of(gear), 0);
        w.turn(i).unwrap();
    }
    assert_eq!(w.rental_gear(i), Item::SLED);
    let early = Rental::TooEarly(Item::SLED);
    assert_eq!(w.touch(BOOTH, true), Some(Reply::Rental(early)));
    for _ in 0..65 {
        assert_eq!(w.touch(BOOTH, true), None);
    }
    assert_eq!(w.building_at(BOOTH), Some(i));
    w.pick_up(i).unwrap();
    assert_eq!(w.bag.count_of(Item::SKI_RENTAL), 1);
}

#[test]
fn the_owner_offer_and_remaining_seconds_survive_reopening() {
    let mut w = snow(false);
    w.build(Machine::SkiRental, BOOTH).unwrap();
    w.turn(w.building_at(BOOTH).unwrap()).unwrap();
    press(&mut w, Rental::Taken(Item::SKIS));
    w.tick_rent(299.75);
    // В файле Godot в первой колонке лежит ID самих лыж, не прокатной копии.
    let tree = w.save();
    let terms = tree.get("player").unwrap().list("rent");
    assert_eq!(terms.len(), 1);
    let row = terms[0].as_array().unwrap();
    assert_eq!(row[0].as_int(), Some(Item::SKIS.0.into()));
    assert_eq!(row[1].as_float(), Some(300.25));
    let file = save::encode(&tree);
    let mut w = GameWorld::open(save::decode(&file).unwrap(), PLAYER).unwrap();
    let i = w.building_at(BOOTH).unwrap();
    assert!(w.owns_rental(i));
    assert_eq!(w.rental_gear(i), Item::SKIS);
    assert_eq!(w.rent_seconds(Item::SKIS), 300.25);
    press(&mut w, Rental::TooEarly(Item::SKIS));
    // В Player.rent_extend_denial ровно половины срока уже достаточно.
    w.tick_rent(0.25);
    press(&mut w, Rental::Taken(Item::SKIS));
    assert_eq!(w.rent_seconds(Item::SKIS), 900.);
    assert_eq!(w.bag.count_of(Item::RENT_SKIS), 1);
}

#[test]
fn last_minute_warns_once_and_a_jump_only_buys_twenty_seconds() {
    let mut w = snow(false);
    w.rent_take(Item::SLED).unwrap();
    w.bag.hold(Item::RENT_SLED);
    w.tick_rent(540.);
    w.tick_rent(1.);
    let warnings = w.said.iter().filter(|s| s.contains("осталась минута"));
    assert_eq!(warnings.count(), 1);
    w.hero.on_ground = false;
    w.tick_rent(59.);
    w.tick_rent(19.75);
    assert_eq!(w.rent_seconds(Item::SLED), 0.);
    assert_eq!(w.bag.count_of(Item::RENT_SLED), 1);
    w.tick_rent(0.25);
    assert_eq!(w.bag.count_of(Item::RENT_SLED), 0);
    w.set_rental_rules(1, 1);
    w.rent_take(Item::SLED).unwrap();
    w.bag.hold(Item::RENT_SLED);
    w.tick_rent(61.);
    assert_eq!(w.bag.count_of(Item::RENT_SLED), 1);
    w.hero.on_ground = true;
    w.tick_rent(0.1);
    assert_eq!(w.bag.count_of(Item::RENT_SLED), 0);
}

#[test]
fn at_expiry_the_current_slot_decides_which_gear_can_coast() {
    let mut w = snow(false);
    w.rent_take(Item::SLED).unwrap();
    w.rent_take(Item::SKIS).unwrap();
    w.hero.gear = Some(Item::SLED);
    w.hero.velocity = mur_glitch_core::math::Vec2::new(61., 0.);
    w.hero.on_ground = true;
    w.bag.hold(Item::RENT_SKIS);
    w.tick_rent(600.);
    assert_eq!(w.bag.count_of(Item::RENT_SLED), 0);
    assert_eq!(w.bag.count_of(Item::RENT_SKIS), 1);
    w.bag.selected = 0;
    w.tick_rent(0.1);
    assert_eq!(w.bag.count_of(Item::RENT_SKIS), 0);
}

#[test]
fn borrowed_gear_cannot_be_stored_and_throwing_it_ends_the_term() {
    let mut w = snow(false);
    w.bag.slots.fill(Stack::new(Item::STONE, 99));
    assert_eq!(w.rent_take(Item::STONE), Err(Rental::Unknown));
    assert_eq!(w.rent_take(Item::SKIS), Err(Rental::Full));
    assert_eq!(w.rent_seconds(Item::SKIS), 0.);
    w.bag.slots.fill(Stack::EMPTY);
    w.bag.slots[0] = Stack::new(Item::SKIS, 1);
    w.bag.slots[1] = Stack::new(Item::RENT_SKIS, 1);
    w.tick_rent(1.1);
    assert_eq!(w.bag.count_of(Item::RENT_SKIS), 0);
    assert_eq!(w.bag.count_of(Item::SKIS), 1);
    w.build(Machine::Chest, OTHER).unwrap();
    w.rent_take(Item::SNOWBOARD).unwrap();
    w.bag.hold(Item::RENT_SNOWBOARD);
    let slot = Slot::Bag(w.bag.selected);
    w.open_bag(Some(OTHER));
    assert_eq!(w.quick(slot), Some(Notice::Rented));
    assert_eq!(
        w.throw_from(slot, 1),
        Some(Notice::Returned(Item::SNOWBOARD))
    );
    assert_eq!(w.bag.count_of(Item::RENT_SNOWBOARD), 0);
    assert_eq!(w.rent_seconds(Item::SNOWBOARD), 0.);
    assert!(w.drops.list.is_empty());
}

#[test]
fn death_frees_all_booths_and_only_personal_gear_falls_into_the_sack() {
    let mut w = snow(false);
    w.sower.nick = "Мурзик".into();
    w.set_rental_rules(2, 10);
    for c in [BOOTH, OTHER] {
        w.build(Machine::SkiRental, c).unwrap();
    }
    let own = Stack::new(Item::SLED, 1);
    w.bag.slots[0] = own;
    press(&mut w, Rental::Taken(Item::SLED));
    w.hero.hp = 0.;
    w.play(Input::default());
    assert_eq!(w.bag.count_of(Item::RENT_SLED), 0);
    assert_eq!(w.rent_seconds(Item::SLED), 0.);
    assert_eq!(w.loot.last().unwrap().bag, [own]);
    let freed = w
        .said
        .iter()
        .filter(|s| s.starts_with("Мурзик отдыхает — прокат теперь ничей"));
    assert_eq!(freed.count(), 1);
    for c in [BOOTH, OTHER] {
        assert!(!w.owns_rental(w.building_at(c).unwrap()));
    }
    w.wake_home();
    w.hero.position = center((100, 9));
    press(&mut w, Rental::Claimed);
    assert_eq!(w.bag.count_of(Item::RENT_SLED), 0);
    press(&mut w, Rental::Taken(Item::SLED));
}
