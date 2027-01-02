//! Котёнок на крыше глазами игрока. Покадрово его сверяет examples/verify_kitten.rs.
use mur_glitch_core::{
    catalog::balance::{KITTEN_BYE, KITTEN_FROM_DAY},
    math::Vec2,
    skills::Skills,
    terrain::{Biome, Lands},
    world::{
        save::{decode, encode},
        GameWorld, Guest, Input, Kitten, Omen, Player, Purse, Sower, Trouble, STEP,
    },
};

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};
const MURA: i64 = 77;

fn kitten(world: &GameWorld) -> &Kitten {
    world.kitten.as_ref().expect("малыш на крыше")
}

/// Утро смены с таким номером.
fn morning(world: &mut GameWorld, day: i64) {
    (world.clock.day, world.clock.time) = (day, 0.3);
    world.play_turn(&[]);
}

/// Утро первой смены, в которую на крыше кто-то сидит. Котик пока в лагере.
fn rooftop() -> GameWorld {
    let mut world = GameWorld::new(31337, Biome::Meadow, PLAYER);
    world.sower.nick = "Кира".into();
    let mut days = i64::from(KITTEN_FROM_DAY)..40;
    let day = days.find(|&day| {
        morning(&mut world, day);
        world.kitten.is_some()
    });
    day.expect("за сорок смен кто-нибудь залезет");
    world
}

/// Где хозяин ждёт малыша и как того зовут.
fn home(world: &GameWorld) -> (Vec2, &'static str) {
    let kitten = kitten(world);
    let owner = kitten.numbers()[0] as usize;
    (world.villagers[owner].home, kitten.name())
}

fn as_cat<T>(world: &mut GameWorld, who: usize, act: impl FnOnce(&mut GameWorld) -> T) -> T {
    world.pass_turn(who);
    let done = act(world);
    world.share_turn();
    done
}

/// Котик на этом месте оказался здесь. Ответ — что ему сказали за эту секунду.
fn stand(world: &mut GameWorld, who: usize, at: Vec2) -> Vec<String> {
    as_cat(world, who, |world| world.hero.teleport(at));
    let mut said = Vec::new();
    for _ in 0..60 {
        world.play_turn(&[]);
        said.extend(as_cat(world, who, |world| world.said.clone()));
    }
    said
}

fn wait(world: &mut GameWorld, seconds: f64) {
    for _ in 0..(seconds / STEP).round() as usize {
        world.play_turn(&[]);
    }
}

fn heard(said: &[String], words: &str) -> bool {
    said.iter().any(|line| line.contains(words))
}

#[test]
fn the_same_day_puts_the_same_kitten_on_the_same_roof() {
    let mut worlds = [0, 1].map(|_| GameWorld::new(31337, Biome::Meadow, PLAYER));
    let days = 60;
    let mut busy = 0;
    for day in 1..=days {
        let seats = worlds.each_mut().map(|world| {
            world.kitten = None;
            morning(world, day);
            world.kitten.as_ref().map(|kitten| kitten.numbers())
        });
        assert_eq!(seats[0], seats[1], "смена {day}");
        if let Some([owner, _, x, y, ..]) = seats[0] {
            busy += 1;
            let world = &worlds[0];
            let mut lots = world.land.houses.iter();
            let is_above = lots.any(|lot| {
                let left = f64::from(lot.cell.x * 16);
                let across = left - 24.0..left + f64::from(lot.house.cols * 16) + 24.0;
                across.contains(&x) && y < f64::from(lot.cell.y * 16) - 40.0
            });
            assert!(is_above, "малыш жителя {owner} не на крыше: {x}, {y}");
        }
    }
    // Две смены из пяти, а в первую котята дома.
    assert!((14..=34).contains(&busy), "{busy}");
    let mut first = GameWorld::new(31337, Biome::Meadow, PLAYER);
    morning(&mut first, 1);
    assert!(first.kitten.is_none());
}

#[test]
fn no_kitten_climbs_at_night_or_in_the_workshop() {
    let world = rooftop();
    let day = world.clock.day;
    let mut night = GameWorld::new(31337, Biome::Meadow, PLAYER);
    (night.clock.day, night.clock.time) = (day, 0.8);
    wait(&mut night, 1.0);
    assert!(night.kitten.is_none());
    let mut workshop = GameWorld::new_workshop(31337, Biome::Meadow, PLAYER, 1);
    morning(&mut workshop, day);
    assert!(workshop.kitten.is_none());
}

#[test]
fn a_cat_takes_a_kitten_home_and_gets_a_thank_you() {
    let mut world = rooftop();
    let (door, name) = home(&world);
    let at = kitten(&world).body.position;

    // Сначала малыша слышно, а хозяин внизу просит помочь.
    let said = stand(&mut world, 0, door);
    assert!(heard(&said, &format!("Мяу-мяу! {name}")), "{said:?}");
    let owner = kitten(&world).numbers()[0] as usize;
    let speech = world.villagers[owner].body.speech.as_ref();
    assert!(speech.is_some_and(|speech| speech.text.contains(name)));
    let card = |world: &GameWorld, words: &str| {
        let mut card = world.world_card().into_iter();
        card.any(|(_, line)| line.contains(words))
    };
    assert!(card(&world, "просит его снять"));

    let said = stand(&mut world, 0, at.offset(4.0, -7.0));
    assert!(heard(&said, "прыгнул к тебе на спину!"), "{said:?}");
    assert_eq!(kitten(&world).trouble, Trouble::Rides(0));
    let gap = kitten(&world)
        .body
        .position
        .distance_to(world.hero.position);
    assert!(gap < 20.0, "{gap}");

    world.hero.teleport(door);
    let glad = (0..60).find(|_| {
        world.play_turn(&[]);
        world.hero.feats.cheered
    });
    let said = &world.said;
    assert!(heard(said, "дома! Котят спасено: 1."), "{glad:?}, {said:?}");
    wait(&mut world, 0.5);
    assert!(matches!(kitten(&world).trouble, Trouble::Home(_)));
    let speech = world.villagers[owner].body.speech.as_ref();
    let thanks = speech.map(|speech| speech.text.to_lowercase());
    assert!(thanks.is_some_and(|words| words.contains("спасибо")));
    let (_, today) = world
        .chronicle
        .pages("", true)
        .next()
        .expect("смена записана");
    assert!(
        heard(&today, &format!("{name} снят с крыши — герой дня: Кира")),
        "{today:?}"
    );

    // Скрылся за дверью, и сегодня на крышу больше никто не полезет, даже если игру открыть заново.
    wait(&mut world, KITTEN_BYE);
    assert!(world.kitten.is_none() && card(&world, "Котят спасено: 1"));
    let file = decode(&encode(&world.save())).expect("файл читается");
    let mut world = GameWorld::open(file, PLAYER).expect("мир открывается");
    wait(&mut world, 1.0);
    assert!(world.kitten.is_none() && card(&world, "Котят спасено: 1"));
}

#[test]
fn a_kitten_waits_at_the_door_while_its_carrier_is_in() {
    let mut world = rooftop();
    let at = kitten(&world).body.position;
    stand(&mut world, 0, at.offset(4.0, -7.0));
    let owner = kitten(&world).numbers()[0] as usize;
    // Дверь чужого дома: у своего хозяин ждёт рядом.
    let mut homes = world.villagers.iter().enumerate();
    let far = homes.find(|(npc, _)| npc.abs_diff(owner) > 1 && *npc != 2);
    let far = far.expect("в деревне шестеро").1.home;
    let doors = world.land.houses.iter().map(|lot| {
        let left = f64::from(lot.cell.x * 16) + lot.house.door + 11.0;
        Vec2::new(left, f64::from(lot.cell.y * 16 - 12))
    });
    let door = doors.min_by(|a, b| a.distance_to(far).total_cmp(&b.distance_to(far)));
    let door = door.expect("дома на месте");
    world.hero.teleport(door);
    let press = |world: &mut GameWorld| {
        let touch = Input {
            touch: true,
            ..Input::default()
        };
        world.play(touch);
        world.play(Input::default());
    };
    press(&mut world);
    assert!(world.hero.indoors, "вошёл");
    wait(&mut world, 0.5);
    assert_eq!(kitten(&world).trouble, Trouble::Waits);
    let gap = kitten(&world).body.position.distance_to(door);
    assert!(gap < 24.0, "ждёт у двери: {gap}");
    press(&mut world);
    assert!(!world.hero.indoors, "вышел");
    wait(&mut world, 0.2);
    assert_eq!(kitten(&world).trouble, Trouble::Rides(0));
}

#[test]
fn a_kitten_climbs_down_at_dusk_unless_it_already_rides() {
    let mut world = rooftop();
    let mut riding = rooftop();
    let at = kitten(&riding).body.position;
    stand(&mut riding, 0, at.offset(4.0, -7.0));
    for world in [&mut world, &mut riding] {
        world.clock.time = 0.75;
        world.play(Input::default());
    }
    assert!(
        world.kitten.is_none() && world.said.is_empty(),
        "без упрёков"
    );
    let puffs = world.omens.iter();
    let puffs = puffs.filter(|omen| matches!(omen, Omen::Puff { at: puff } if *puff == at));
    assert_eq!(puffs.count(), 1);
    assert_eq!(kitten(&riding).trouble, Trouble::Rides(0));
    // На следующий день событие решают заново, а в этот — уже нет.
    world.clock.time = 0.3;
    wait(&mut world, 0.5);
    assert!(world.kitten.is_none());
}

#[test]
fn a_kitten_rides_the_one_who_came_and_stays_when_he_leaves() {
    let mut world = rooftop();
    let guest = Guest {
        uid: MURA,
        player: PLAYER,
        purse: Purse::default(),
        book: Lands::default(),
        album: Lands::default(),
        laurels: Default::default(),
        sower: Sower {
            nick: "Мура".into(),
            ..Sower::default()
        },
        look: None,
        sewn: Default::default(),
        word: None,
        greets: Default::default(),
    };
    world.join(guest);
    let (door, name) = home(&world);
    let at = kitten(&world).body.position;
    let said = stand(&mut world, 1, at.offset(4.0, -7.0));
    assert!(heard(&said, "прыгнул к тебе на спину!"), "{said:?}");
    assert_eq!(kitten(&world).trouble, Trouble::Rides(MURA));

    let mut left = GameWorld::from_snapshot(&world.snapshot()).expect("снимок читается");
    left.part(MURA);
    left.play_turn(&[]);
    assert_eq!(kitten(&left).trouble, Trouble::Waits);

    let said = stand(&mut world, 1, door);
    assert!(heard(&said, "Котят спасено: 1."), "{said:?}");
    let (_, today) = world
        .chronicle
        .pages("", true)
        .next()
        .expect("смена записана");
    let words = format!("{name} снят с крыши — герой дня: Мура");
    assert!(heard(&today, &words), "{today:?}");
}
