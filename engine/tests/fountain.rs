//! Фонтан желаний глазами игрока: раз в день из него пьют, а за цветок крылатая кошка дарит
//! подарок. Какой именно, сверяет с Godot examples/verify_fountain.rs.
use mur_glitch_core::{
    body::cell_of,
    catalog::{
        balance::{FOUNTAIN_DRINK_FATIGUE, FOUNTAIN_DRINK_HEAL},
        Item,
    },
    inventory::Stack,
    math::Vec2,
    paws::Hands,
    skills::Skills,
    terrain::{Biome, Lands},
    world::{
        save::{decode, encode},
        Deed, FountainReply, GameWorld, Guest, Input, Player, Present, Purse, Reply, Sower, Tap,
    },
    worldgen::Cell,
};

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};
/// Номер профиля друга.
const PUSHOK: i64 = 77;

/// Утро, котик с пустым рюкзаком и пустым кошельком у чаши.
fn square() -> GameWorld {
    let mut world = GameWorld::new(4242, Biome::Meadow, PLAYER);
    world.clock.time = 0.3;
    ready(&mut world);
    world
}

fn ready(world: &mut GameWorld) {
    world.bag.slots.fill(Stack::EMPTY);
    world.purse.fish = Some(0);
    let beside = pool(world).offset(16.0, -3.0);
    world.hero.teleport(beside);
}

fn pool(world: &GameWorld) -> Vec2 {
    world.fountain().expect("в Мурграде есть фонтан")
}

fn hold(world: &mut GameWorld, flowers: u32) {
    world.bag.slots[world.bag.selected] = Stack::new(Item::FLOWER, flowers);
}

/// Котик на этом месте нажимает E у чаши.
fn press(world: &mut GameWorld, who: usize) -> FountainReply {
    let mut inputs = [Input::default(); 2];
    world.play_turn(&inputs);
    inputs[who].touch = true;
    inputs[who].hands = Hands {
        at: pool(world),
        ..Hands::default()
    };
    world.play_turn(&inputs);
    match as_cat(world, who, |world| world.reply) {
        Some(Reply::Fountain(wish)) => wish,
        other => panic!("у фонтана ответили {other:?}"),
    }
}

/// Дать ход котику на этом месте.
fn as_cat<T>(world: &mut GameWorld, who: usize, act: impl FnOnce(&mut GameWorld) -> T) -> T {
    if who == 0 && !world.is_open_to_friends() {
        return act(world);
    }
    world.pass_turn(who);
    let done = act(world);
    world.share_turn();
    done
}

fn reopen(world: &GameWorld) -> GameWorld {
    GameWorld::open(decode(&encode(&world.save())).unwrap(), PLAYER).unwrap()
}

#[test]
fn a_drink_cheers_the_cat_up_once_a_day() {
    let mut world = square();
    world.tires = true;
    let (x, y) = cell_of(pool(&world));
    let target = world.target(Cell { x, y }).unwrap();
    assert_eq!(target.deed, Deed::Fountain);
    // Пальцем по чаше — то же самое.
    assert_eq!(world.tap(pool(&world), false), Some(Tap::Use));

    let drink = |world: &mut GameWorld, fatigue, hp| {
        (world.hero.fatigue, world.hero.hp) = (fatigue, hp);
        let reply = press(world, 0);
        let hero = &world.hero;
        let change = [hero.fatigue - fatigue, hero.hp - hp];
        (reply, change.map(|change| change.round()))
    };
    let help = [-FOUNTAIN_DRINK_FATIGUE, FOUNTAIN_DRINK_HEAL];
    let (first, second) = (FountainReply::Drank, FountainReply::Splashed);
    assert_eq!(drink(&mut world, 60.0, 50.0), (first, help));
    assert_eq!(drink(&mut world, 60.0, 50.0), (second, [0.0; 2]));
    world.clock.day += 1;
    // Бодрому и здоровому котику больше некуда.
    let most = world.traits.max_hp;
    assert_eq!(drink(&mut world, 0.0, most), (first, [0.0; 2]));
}

#[test]
fn a_flower_buys_one_wish_a_day() {
    let mut world = square();
    for day in 1..=8 {
        world.bag.slots.fill(Stack::EMPTY);
        world.purse.fish = Some(0);
        hold(&mut world, 2);
        let FountainReply::Granted(present) = press(&mut world, 0) else {
            panic!("день {day}: кошка ничего не подарила");
        };
        let fish = world.purse.fish.unwrap();
        match present {
            Present::Fish(count) => assert_eq!(fish, count.into()),
            Present::Thing(item, count) => {
                assert_eq!((world.bag.count_of(item), fish), (count, 0));
            }
        }
        // Второе желание ждёт утра, и цветок остаётся в лапе.
        assert_eq!(press(&mut world, 0), FountainReply::Waits);
        assert_eq!(world.bag.count_of(Item::FLOWER), 1);
        assert_eq!(world.fountain_flowers, day.min(6));
        world.clock.day += 1;
    }
}

#[test]
fn the_first_villager_on_the_way_is_glad_about_the_wish() {
    let mut world = square();
    // Котик подошёл к жителю и ждёт две секунды.
    let is_glad = |world: &mut GameWorld, npc: usize| {
        let beside = world.villagers[npc].body.at.offset(-30.0, 0.0);
        world.hero.teleport(beside);
        (0..120).any(|_| {
            world.play_turn(&[Input::default()]);
            let speech = world.villagers[npc].body.speech.as_ref();
            let words = speech.map_or("", |speech| &speech.text);
            words.contains("Желание") || words.contains("радуга")
        })
    };
    press(&mut world, 0);
    assert!(!is_glad(&mut world, 0), "котик только попил");
    ready(&mut world);
    hold(&mut world, 1);
    press(&mut world, 0);
    assert!(is_glad(&mut world, 0));
    assert!(!is_glad(&mut world, 1), "порадоваться хватит и одного");
}

#[test]
fn friends_drink_and_wish_each_for_himself() {
    let mut world = square();
    world.sower.nick = "Мура".into();
    let guest = |world: &mut GameWorld| {
        let who = world.join(Guest {
            uid: PUSHOK,
            player: PLAYER,
            purse: Purse::default(),
            book: Lands::default(),
            album: Lands::default(),
            laurels: Default::default(),
            sower: Sower {
                nick: "Пушок".into(),
                ..Sower::default()
            },
            look: None,
            sewn: Default::default(),
            word: None,
            greets: Default::default(),
        });
        as_cat(world, who, ready);
    };
    guest(&mut world);
    let both = |world: &mut GameWorld| [0, 1].map(|who| press(world, who));
    assert_eq!(both(&mut world), [FountainReply::Drank; 2]);
    // Подарок зависит от котика: за десять дней хоть раз достанутся разные.
    let mut presents = [Vec::new(), Vec::new()];
    for _ in 0..10 {
        for who in 0..2 {
            as_cat(&mut world, who, |world| hold(world, 1));
            presents[who].push(press(&mut world, who));
        }
        world.clock.day += 1;
    }
    assert_ne!(presents[0], presents[1]);
    assert_eq!(world.fountain_flowers, 6, "чаша у них одна");

    // Вышел и вернулся в тот же день — кошка его помнит.
    let last = both(&mut world);
    assert_eq!(last, [FountainReply::Drank; 2]);
    world.part(PUSHOK);
    guest(&mut world);
    assert_eq!(press(&mut world, 1), FountainReply::Splashed);
}

#[test]
fn the_bowl_and_the_day_live_through_the_file() {
    let mut world = square();
    press(&mut world, 0);
    hold(&mut world, 1);
    press(&mut world, 0);
    let mut world = reopen(&world);
    assert_eq!(world.fountain_flowers, 1);
    ready(&mut world);
    assert_eq!(press(&mut world, 0), FountainReply::Splashed);
    hold(&mut world, 1);
    assert_eq!(press(&mut world, 0), FountainReply::Waits);

    // Испорченный файл цветами чашу не завалит.
    let mut file = decode(&encode(&world.save())).unwrap();
    let land = file.data.get_mut("world").unwrap();
    land.set("fountain_flowers", 99);
    let world = GameWorld::open(file, PLAYER).unwrap();
    assert_eq!(world.fountain_flowers, 6);
}
