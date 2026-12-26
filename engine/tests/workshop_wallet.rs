//! Кошельки карт из мастерской и общие рыбки профиля (`Game.fish_account`).
use mur_glitch_core::{
    body::center,
    catalog::Machine,
    inventory::Stack,
    skills::{Skill, Skills},
    terrain::Biome,
    world::{
        save::{decode, encode},
        GameWorld, Player, Purse, Unready,
    },
    worldgen::Cell,
};

const PLAYER: Player = Player {
    hotbar: 6,
    skills: Skills(0),
    auto_step: false,
};

fn profile(common: i64) -> Purse {
    Purse {
        fish: Some(common),
        maps: [("map_123".into(), 40), ("map_old_4242".into(), 7)].into(),
        ..Purse::default()
    }
}

#[test]
fn rewards_and_purchases_stay_on_the_map_and_cannot_pay_for_skills() {
    let mut shop = GameWorld::new_flat_workshop(4242, Biome::Meadow, PLAYER, 1);
    shop.take_purse(profile(19), 123);
    assert_eq!(shop.purse.skill_fish(), None);
    assert!(!shop.wish());
    assert_eq!(shop.learn(Skill::Run), Err(Unready::Workshop));

    let mut world = shop.play_map(PLAYER).unwrap();
    world.take_purse(profile(19), 999);
    assert_eq!(world.purse.map, Some(("map_123".into(), 19)));
    assert_eq!(world.purse.fish, Some(40));
    assert!(world.wish());
    assert_eq!(world.purse.fish, Some(41));
    let poor = Err(Unready::Poor { need: 20, have: 19 });
    assert_eq!(world.learn(Skill::Run), poor);

    let cell = Cell { x: 200, y: 10 };
    world.build(Machine::Pail, cell).unwrap();
    world.hero.position = center((cell.x, cell.y)).offset(16., -3.);
    world.bag.slots[0] = Stack::EMPTY;
    world.touch(cell, true);
    let i = world.building_at(cell).unwrap();
    assert_eq!(world.pail(i).unwrap().fish, 5);
    assert_eq!(world.purse.fish, Some(36));
    assert_eq!(world.purse.skill_fish(), Some(19));
    assert_eq!(world.skills, PLAYER.skills);

    // Повторное подключение не подменяет остаток карты старой суммой из профиля.
    world.take_purse(world.purse.clone(), 111);
    assert_eq!(world.purse.fish, Some(36));
    assert!(!world.wish());
    assert_eq!(world.learn(Skill::Run), poor);
    let mut ordinary = GameWorld::new(4242, Biome::Meadow, PLAYER);
    ordinary.take_purse(world.purse, 456);
    assert_eq!(ordinary.purse.map, None);
    assert_eq!(ordinary.purse.fish, Some(19));
    assert_eq!(ordinary.purse.maps["map_123"], 36);
    assert_eq!(ordinary.learn(Skill::Run), poor);
}

#[test]
fn an_empty_map_can_teach_a_skill_from_the_common_balance_only() {
    let mut shop = GameWorld::new_workshop(4242, Biome::Meadow, PLAYER, 1);
    shop.take_purse(profile(25), 321);
    let mut world = shop.play_map(PLAYER).unwrap();
    world.take_purse(profile(25), 123);
    assert_eq!(world.purse.fish, Some(0));
    assert_eq!(world.can_learn(Skill::Health), Ok(25));
    world.learn(Skill::Health).unwrap();
    assert_eq!(world.purse.skill_fish(), Some(0));
    assert_eq!(world.purse.fish, Some(0));
    assert!(world.wish());

    let mut other = GameWorld::new_workshop(4242, Biome::Meadow, PLAYER, 2);
    other.take_purse(profile(25), 123);
    let mut other = other.play_map(PLAYER).unwrap();
    other.take_purse(world.purse, 0);
    assert_eq!(other.purse.fish, Some(40));
    assert_eq!(other.purse.maps["map_321"], 1);
    assert_eq!(other.purse.skill_fish(), Some(0));
    let poor = Err(Unready::Poor { need: 20, have: 0 });
    assert_eq!(other.learn(Skill::Run), poor);
}

#[test]
fn a_legacy_map_keeps_its_account_after_a_flight_and_reload() {
    let shop = GameWorld::new_workshop(4242, Biome::Meadow, PLAYER, 1);
    let mut world = shop.play_map(PLAYER).unwrap();
    // У старых записей ещё нет fish_run. Его назначают по сиду при открытии.
    world.take_purse(profile(6), 123);
    assert_eq!(world.purse.map, Some(("map_old_4242".into(), 6)));
    assert_eq!(world.purse.fish, Some(7));
    assert!(world.wish());
    world.voyage.flight = Some(3.);
    world.step();
    assert_eq!(world.land.biome, Biome::Snow);
    assert_eq!(world.purse.fish, Some(8));
    assert_eq!(world.purse.skill_fish(), Some(6));

    let saved = decode(&encode(&world.save())).unwrap();
    let mut opened = GameWorld::open(saved, PLAYER).unwrap();
    opened.take_purse(world.purse, 456);
    assert_eq!(opened.purse.map, Some(("map_old_4242".into(), 6)));
    assert_eq!(opened.purse.fish, Some(8));
    assert!(!opened.wish());
}
