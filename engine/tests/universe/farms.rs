//! Хозяйство делят сразу во всех краях (engine/src/world/owners/friends.rs): друг откроет сундук и там, куда они с хозяином
//! ещё не летали.
use super::*;
use mur_glitch_core::world::{FarFriend, Outcome};

const KLEPA: i64 = 13;

fn share(world: &mut GameWorld, with: i64, shares: bool) -> Result<String, String> {
    let command = Command::ShareFarm { with, shares };
    match as_cat(world, MURA, |world| world.fulfil(command)) {
        Outcome::Shared(answer) => answer,
        other => unreachable!("{other:?}"),
    }
}

/// Раз в секунду сервер рассказывает краям, что у них общее. В ответе — что услышали в них котики.
fn tell(worlds: [&mut GameWorld; 2]) -> Vec<String> {
    let mut all = Common::default();
    worlds.iter().for_each(|world| all.absorb(&world.common()));
    let mut heard = Vec::new();
    for world in worlds {
        let news = Crossing::Common(all.clone().into());
        let news = Vec::from_iter(world.common().lacks(&all).then_some(news));
        heard.extend(turn(world, news, &[]).concat());
        assert!(!world.common().lacks(&all), "края договорились");
    }
    heard
}

/// С кем Мура делит хозяйство в этом краю. Она прилетает сюда ненадолго.
fn friends(world: &mut GameWorld) -> Vec<i64> {
    let is_here = world.seat_of(MURA).is_some();
    if !is_here {
        let guests = vec![join(world, MURA, "Мура")];
        turn(world, guests, &[]);
    }
    let friends = as_cat(world, MURA, |world| world.farm_friends().to_vec());
    if !is_here {
        turn(world, vec![Crossing::Part(MURA)], &[]);
    }
    friends
}

/// Мура и Пушок в Мурграде, а Клёпа в Снегу.
fn apart() -> (GameWorld, GameWorld) {
    let mut home = town();
    let mut snow = home.open_land(SNOW, None).unwrap();
    let guests = vec![join(&snow, KLEPA, "Клёпа")];
    turn(&mut snow, guests, &[]);
    home.far_friends = vec![FarFriend {
        uid: KLEPA,
        nick: "Клёпа".into(),
        face: 0,
        place: SNOW.into(),
    }];
    (home, snow)
}

/// Поднять край из файла. Первым в него приходит этот котик: пустой край спит и ничего не узнаёт.
fn open(file: &[u8], uid: i64, nick: &str) -> GameWorld {
    let mut world = GameWorld::open(decode(file).unwrap(), PLAYER).unwrap();
    world.unix = NOW;
    world.open_to_guests(Mode::Text);
    world.join_universe();
    let guests = vec![join(&world, uid, nick)];
    turn(&mut world, guests, &[]);
    world
}

#[test]
fn a_farm_shared_at_home_is_shared_in_every_land() {
    let (mut home, mut snow) = apart();
    // Поделиться можно и с тем, кто сейчас далеко. Услышит он об этом у себя.
    let words = share(&mut home, KLEPA, true).unwrap();
    assert!(
        words.starts_with("Хозяйство общее с котиком Клёпа:"),
        "{words}"
    );
    share(&mut home, PUSHOK, true).unwrap();
    let shares = "Котик Мура делит с тобой хозяйство: бери из его сундуков.";
    let heard = tell([&mut home, &mut snow]);
    assert_eq!(
        heard.iter().filter(|line| *line == shares).count(),
        1,
        "{heard:?}"
    );
    assert!(tell([&mut home, &mut snow]).is_empty(), "дважды не говорят");
    // Мура и Пушок в Снегу не бывали, а имена их там уже знают.
    assert_eq!(friends(&mut snow), [KLEPA, PUSHOK]);
    assert_eq!(
        (snow.nick_by(MURA), snow.nick_by(PUSHOK)),
        ("Мура", "Пушок")
    );

    share(&mut home, KLEPA, false).unwrap();
    let over = "Котик Мура больше не делит с тобой хозяйство.";
    let heard = tell([&mut home, &mut snow]);
    assert!(heard.iter().any(|line| line == over), "{heard:?}");
    assert_eq!(friends(&mut snow), [PUSHOK]);
}

/// Край спал в файле и о последнем слове хозяйки ещё не слышал. Верят не ему.
#[test]
fn a_land_that_slept_believes_the_last_word_of_the_owner() {
    let (mut home, mut snow) = apart();
    share(&mut home, KLEPA, true).unwrap();
    tell([&mut home, &mut snow]);
    let slept = encode(&snow.save());
    share(&mut home, KLEPA, false).unwrap();
    let mut home = open(&encode(&home.save()), PUSHOK, "Пушок");
    let mut snow = open(&slept, KLEPA, "Клёпа");
    assert_eq!(
        (friends(&mut home), friends(&mut snow)),
        (vec![], vec![KLEPA])
    );
    tell([&mut home, &mut snow]);
    assert_eq!((friends(&mut home), friends(&mut snow)), (vec![], vec![]));
}

/// Раньше у каждого края были свои друзья хозяйства. Теперь они складываются: никого не потеряли.
#[test]
fn friends_of_old_files_come_together() {
    let (mut home, mut snow) = apart();
    share(&mut home, PUSHOK, true).unwrap();
    let guests = vec![join(&snow, MURA, "Мура")];
    turn(&mut snow, guests, &[]);
    share(&mut snow, KLEPA, true).unwrap();
    let old = |world: &mut GameWorld| {
        world.is_universe = false;
        let tree = world.save();
        let lapse = tree.get("lapse").expect("друзья записаны");
        assert!(lapse.get("friends").is_some() && lapse.get("friend_turns").is_none());
        encode(&tree)
    };
    let mut home = open(&old(&mut home), PUSHOK, "Пушок");
    let mut snow = open(&old(&mut snow), KLEPA, "Клёпа");
    tell([&mut home, &mut snow]);
    for world in [&mut home, &mut snow] {
        let mut all = friends(world);
        all.sort_unstable();
        assert_eq!(all, [PUSHOK, KLEPA]);
    }
}
