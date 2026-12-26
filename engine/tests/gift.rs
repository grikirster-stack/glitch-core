//! Подарки рассвета и навыки за рыбки глазами игрока. Полная сверка с Godot —
//! examples/verify_gift.rs.
use mur_glitch_core::{
    catalog::balance::NIGHT_END,
    hero::{Hurt, MAX_HP},
    math::Vec2,
    skills::{Perk, Skill, Skills},
    terrain::Biome,
    world::{
        save::{decode, encode},
        GameWorld, GiftNews, Input, NoCard, Player, Plight, Unready, STEP,
    },
};

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};

fn meadow() -> GameWorld {
    let mut world = GameWorld::new(31337, Biome::Meadow, PLAYER);
    world.play(Input::default());
    world
}

/// Прожить столько секунд. Ответ — новости о подарках.
fn live(world: &mut GameWorld, seconds: f64) -> Vec<GiftNews> {
    let mut news = Vec::new();
    for _ in 0..(seconds / STEP) as usize {
        world.play(Input::default());
        news.append(&mut world.gift_news);
    }
    news
}

/// Дождаться рассвета: до него доли секунды.
fn dawn(world: &mut GameWorld) -> Vec<GiftNews> {
    let day = world.clock.day;
    world.clock.time = NIGHT_END - 1e-4;
    let news = live(world, 0.5);
    assert_eq!(world.clock.day, day + 1);
    news
}

/// Записать мир, поправить поле котика и открыть снова.
fn reopen(world: &GameWorld, field: &str, value: f64) -> GameWorld {
    let mut file = decode(&encode(&world.save())).unwrap();
    file.data.get_mut("player").unwrap().set(field, value);
    GameWorld::open(file, PLAYER).unwrap()
}

#[test]
fn a_night_on_his_paws_brings_one_gift_of_three() {
    let mut world = meadow();
    assert_eq!(world.next_gift(), 1);
    assert_eq!(dawn(&mut world), [GiftNews::Came]);
    let cards = world.gift_cards();
    assert_eq!(cards.len(), 3);
    // Перезагрузка других карточек не даст, а без подарка их не взять.
    let again = reopen(&world, "hp", 100.);
    assert!(again.gifts.waits && again.gift_cards() == cards);
    let absent = Perk::ALL.into_iter().find(|perk| !cards.contains(perk));
    assert_eq!(world.take_gift(absent.unwrap()), Err(NoCard));
    assert_eq!(world.take_gift(cards[0]), Ok(None));
    assert_eq!(world.take_gift(cards[1]), Err(NoCard));
    assert_eq!(world.gifts.left(cards[0]), Some(9));

    // Между подарками десять минут игры: этот рассвет приходит раньше.
    assert_eq!(dawn(&mut world), []);
    assert_eq!(world.gifts.left(cards[0]), Some(8));
    assert!(world.next_gift() > 1 && world.gifts.wait() > 590.);
}

#[test]
fn the_fourth_gift_takes_the_place_of_the_oldest() {
    let mut world = meadow();
    let mut worn = Vec::new();
    for clock in [1000., 2000., 3000., 4000.] {
        world = reopen(&world, "gift_clock", clock);
        assert_eq!(dawn(&mut world), [GiftNews::Came]);
        // Не взял — подарок подождёт и напомнит о себе.
        assert_eq!(dawn(&mut world), [GiftNews::Waits]);
        let perk = world.gift_cards()[0];
        let gone = (worn.len() == 3).then(|| worn.remove(0));
        assert_eq!(world.gifts.leaves(), gone);
        assert_eq!(world.take_gift(perk), Ok(gone));
        worn.push(perk);
    }
    let mut now: Vec<_> = world.gifts.worn.worn().collect();
    now.sort_by_key(|&perk| world.gifts.left(perk));
    assert_eq!(now, worn);
    let terms = worn.iter().map(|&perk| world.gifts.left(perk));
    assert_eq!(terms.collect::<Vec<_>>(), [Some(5), Some(7), Some(9)]);
}

#[test]
fn a_gift_says_goodbye_and_leaves_with_the_dawn() {
    let mut world = meadow();
    dawn(&mut world);
    let perk = world.gift_cards()[0];
    world.take_gift(perk).unwrap();
    let traits = world.traits;
    for left in (2..9).rev() {
        assert_eq!(dawn(&mut world), []);
        assert_eq!(world.gifts.left(perk), Some(left));
    }
    assert_eq!(dawn(&mut world), [GiftNews::Last(perk)]);
    assert_eq!(world.traits, traits);
    assert_eq!(dawn(&mut world), [GiftNews::Gone(perk)]);
    assert!(!world.gifts.worn.has(perk) && world.traits != traits);
}

#[test]
fn a_night_ended_by_death_neither_pays_nor_gives() {
    let mut world = meadow();
    world.purse.fish = Some(10);
    world.clock.time = 0.8;
    let day = world.clock.day;
    world.hero.invuln = 0.;
    assert!(world.hero.strike(500., Vec2::default(), Hurt::Shadow));
    world.play(Input::default());
    assert_eq!(world.plight, Some(Plight::Fell));
    assert_eq!(live(&mut world, 3.1), []);
    assert_eq!((world.clock.day, world.purse.fish), (day + 1, Some(10)));
    assert!(!world.gifts.waits);
    // А следующую ночь он встретил на лапах.
    assert_eq!(dawn(&mut world), [GiftNews::Came]);
    assert_eq!(world.purse.fish, Some(13));
}

#[test]
fn fish_teach_the_cat_and_the_workshop_does_not() {
    let mut world = meadow();
    assert_eq!(world.learn(Skill::Dig), Err(Unready::Workshop));
    world.purse.fish = Some(105);
    let slots = world.bag.open();
    assert_eq!(world.can_learn(Skill::Health), Ok(25));
    assert_eq!(world.learn(Skill::Health), Ok(()));
    assert_eq!(
        world.hero.hp,
        MAX_HP + 15.,
        "полное здоровье полным и остаётся"
    );
    world.hero.hp = 40.;
    assert_eq!(world.learn(Skill::Health), Ok(()));
    assert_eq!(world.hero.hp, 40.);
    assert_eq!(world.learn(Skill::Bag), Ok(()));
    assert_eq!(world.bag.open(), slots + 6);
    let poor = Unready::Poor { need: 20, have: 10 };
    assert_eq!(world.learn(Skill::Run), Err(poor));
    assert_eq!(world.purse.fish, Some(10));

    world.purse.fish = Some(1000);
    let trips = Unready::Trips { need: 40, done: 0 };
    assert_eq!(world.learn(Skill::Worms), Err(trips));
    assert_eq!(world.learn(Skill::Health), Ok(()));
    assert_eq!(world.learn(Skill::Health), Err(Unready::Known));
    assert_eq!(world.skills.level(Skill::Health), Skill::TOP);
}
