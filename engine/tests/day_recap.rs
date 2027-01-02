//! Итоги смены в живом мире. Строки карточки сверяет examples/verify_day_recap.rs.
use mur_glitch_core::{
    catalog::balance::NIGHT_END,
    hero::Hurt,
    math::Vec2,
    skills::{Skill, Skills},
    terrain::{Biome, Lands},
    world::{
        save::{decode, encode},
        GameWorld, Guest, Player, Purse, Sower,
    },
};

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};

fn meadow(fish: i64) -> GameWorld {
    let mut world = GameWorld::new(31337, Biome::Meadow, PLAYER);
    world.take_purse(
        Purse {
            fish: Some(fish),
            ..Purse::default()
        },
        42,
    );
    world.play_turn(&[]);
    world
}

fn dawn(world: &mut GameWorld) {
    let day = world.clock.day;
    world.clock.time = NIGHT_END - 0.000001;
    world.play_turn(&[]);
    assert_eq!(world.clock.day, day + 1);
}

#[test]
fn spent_income_and_the_dawn_bonus_count_once() {
    let mut world = meadow(24);
    assert!(world.wish());
    assert!(!world.wish());
    world.learn(Skill::Health).unwrap();
    assert_eq!(world.purse.fish, Some(0));
    world.play_turn(&[]);
    assert!(world.day_report().is_none());
    dawn(&mut world);
    let first = world.day_report().unwrap();
    assert_eq!((first.day, first.bonus, first.counts.fish), (1, 3, 4));
    assert_eq!(world.purse.fish, Some(3));
    assert_eq!(first.facts()[0], "Рыбок за день +4");
    // В начале следующего шага кошелёк ещё помнит выплату за прошлую ночь.
    dawn(&mut world);
    let second = world.day_report().unwrap();
    assert_eq!((second.day, second.bonus, second.counts.fish), (2, 3, 3));
    assert_eq!(world.purse.fish, Some(6));
    assert!(world.wish());
    dawn(&mut world);
    assert_eq!(world.day_report().unwrap().counts.fish, 4);
}

#[test]
fn reopening_after_a_payout_discards_the_report_and_respects_the_receipt() {
    let mut world = meadow(0);
    dawn(&mut world);
    assert!(world.day_report().is_some());
    assert!(world.wish());
    let checkpoint = encode(&world.save());
    dawn(&mut world);
    assert_eq!(world.purse.fish, Some(7));

    // Файл мира прежний, а кошелёк и расписки профиля сегодняшние.
    let mut reopened = GameWorld::open(decode(&checkpoint).unwrap(), PLAYER).unwrap();
    reopened.take_purse(world.purse.clone(), 42);
    assert!(reopened.day_report().is_none());
    let known = |w: &GameWorld| w.explored.iter().filter(|&&c| c == 1).count() as i64;
    let before = known(&reopened);
    assert!(before > 0);
    dawn(&mut reopened);
    let report = reopened.day_report().unwrap();
    assert_eq!((report.day, report.bonus, report.counts.fish), (2, 0, 0));
    assert_eq!(report.counts.explored, known(&reopened) - before);
    assert_eq!(reopened.purse.fish, Some(7));
}

#[test]
fn the_guest_and_the_host_have_separate_earnings() {
    let mut world = meadow(0);
    let guest = world.join(Guest {
        uid: 77,
        player: PLAYER,
        purse: Purse {
            fish: Some(0),
            ..Purse::default()
        },
        book: Lands::default(),
        album: Lands::default(),
        sower: Sower {
            nick: "Пушок".into(),
            ..Sower::default()
        },
        look: None,
        laurels: Default::default(),
        sewn: Default::default(),
        word: None,
        greets: Default::default(),
    });
    assert_eq!(guest, 1);
    world.pass_turn(guest);
    assert!(world.wish());
    world.share_turn();
    dawn(&mut world);
    let host = world.day_report().unwrap();
    world.pass_turn(guest);
    let friend = world.day_report().unwrap();
    world.share_turn();
    assert_eq!((host.bonus, host.counts.fish), (3, 3));
    assert_eq!((friend.bonus, friend.counts.fish), (3, 4));
    assert_eq!(host.counts.explored, friend.counts.explored);
    assert_eq!(world.day_report(), Some(host));
}

#[test]
fn losing_the_night_keeps_the_days_work_but_gives_no_dawn_bonus() {
    let mut world = meadow(0);
    world.clock.time = 0.85;
    assert!(world.wish());
    world.hero.invuln = 0.;
    assert!(world.hero.strike(500., Vec2::default(), Hurt::Shadow));
    world.play_turn(&[]);
    assert!(world.sleeps_for().is_some());
    world.wake_home();
    assert_eq!(world.clock.day, 2);
    let report = world.day_report().unwrap();
    assert_eq!((report.day, report.bonus, report.counts.fish), (1, 0, 1));
    assert_eq!(world.purse.fish, Some(1));
    dawn(&mut world);
    let next = world.day_report().unwrap();
    assert_eq!((next.day, next.bonus, next.counts.fish), (2, 3, 3));
}

#[test]
fn the_last_step_before_joining_is_not_new_income() {
    let mut world = meadow(0);
    dawn(&mut world);
    let mut joined = GameWorld::from_snapshot(&world.snapshot()).unwrap();
    assert_eq!(joined.digest(), world.digest());
    assert!(joined.day_report().is_none());
    dawn(&mut joined);
    let report = joined.day_report().unwrap();
    assert_eq!((report.bonus, report.counts.fish), (3, 3));
    assert_eq!(joined.purse.fish, Some(6));
}

#[test]
fn a_running_workshop_clock_never_shows_a_day_report() {
    let mut world = GameWorld::new_workshop(31337, Biome::Meadow, PLAYER, 1);
    world.clock.set_clock(0);
    dawn(&mut world);
    assert!(world.day_report().is_none());
    assert_eq!(world.purse.fish, None);
}
