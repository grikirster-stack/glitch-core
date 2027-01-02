//! Мир на сервере: хозяина в нём нет, все приходят в гости. Первый гость занимает место, где у хозяина сидит он
//! сам, поэтому мир живёт так же, как у хозяина с друзьями, а котик из файла мира только сторожит его.
use mur_glitch_core::{
    catalog::Item,
    chat::{Line, Mode, Words},
    godot::Variant,
    hero::Keys,
    inventory::Stack,
    math::Vec2,
    paws::Hands,
    skills::Skills,
    terrain::{Biome, Lands},
    world::{
        save, Command, Crossing, GameWorld, Guest, Input, Outcome, Player, Purse, Sower, Turn,
    },
};

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};

fn guest(uid: i64, nick: &str) -> Guest {
    Guest {
        uid,
        player: PLAYER,
        purse: Purse::default(),
        book: Lands::default(),
        album: Lands::default(),
        laurels: Default::default(),
        sower: Sower {
            nick: nick.into(),
            ..Sower::default()
        },
        look: None,
        sewn: Default::default(),
        word: None,
        greets: Default::default(),
    }
}

/// Новый мир, где котик уже получил свой набор.
fn fresh() -> GameWorld {
    let mut world = GameWorld::new(31337, Biome::Meadow, PLAYER);
    world.give_kit();
    world
}

fn served() -> GameWorld {
    let mut world = fresh();
    world.open_to_guests(Mode::Text);
    world
}

/// Что делает котик на этом шаге: ходит, прыгает, копает и машет лапой. У каждого свой случай.
fn act(world: &GameWorld, who: usize, step: u32) -> Input {
    let roll = |of: u32, salt: u32| {
        let mix = (step / 40 + salt).wrapping_mul(2_654_435_761) ^ (who as u32 + 1) * 40_503;
        (mix >> 13) % of
    };
    let at = world.cat(who).position;
    let aim = (f64::from(roll(60, 1)) - 30., f64::from(roll(50, 2)) - 20.);
    Input {
        keys: Keys {
            left: roll(3, 3) == 0,
            right: roll(3, 4) == 1,
            jump: roll(3, 5) == 0,
            sprint: roll(4, 6) == 0,
            ..Keys::default()
        },
        hands: Hands {
            at: Vec2::new(at.x() + aim.0, at.y() + aim.1),
            dig: roll(2, 7) == 0,
            ..Hands::default()
        },
        ..Input::default()
    }
}

/// Сыграть ход: кто пришёл и вышел и что держал каждый.
fn play(world: &mut GameWorld, crossings: Vec<Crossing>, step: u32) {
    let count = crossings
        .iter()
        .fold(world.players(), |count, crossing| match crossing {
            Crossing::Join(_) if world.is_served() && world.uid_of(0) == 0 => 1,
            Crossing::Join(_) => count + 1,
            Crossing::Part(_) => count - 1,
            _ => count,
        });
    let turn = Turn {
        unix: 1_800_000_000,
        inputs: (0..count)
            .map(|who| act(world, who.min(world.players() - 1), step))
            .collect(),
        crossings,
        deeds: Vec::new(),
    };
    world.take_turn(&turn);
    world.share_turn();
}

fn join(uid: i64, nick: &str) -> Vec<Crossing> {
    vec![Crossing::Join(guest(uid, nick).into())]
}

/// Что видно со стороны: котики, тени, вещи, часы и клетки.
fn sight(world: &GameWorld) -> (Vec<(Vec2, f64)>, Vec<Vec2>, usize, i64, f64, Vec<u8>) {
    let cats = world.cats().map(|cat| (cat.position, f64::from(cat.hp)));
    let phantoms = world.phantoms.iter().map(|phantom| phantom.position);
    (
        cats.collect(),
        phantoms.collect(),
        world.drops.list.len(),
        world.clock.day,
        world.clock.time,
        world.cells.tiles().to_vec(),
    )
}

#[test]
fn a_served_world_lives_like_the_one_with_a_host() {
    let mut hosted = fresh();
    hosted.open_to_friends(Mode::Text);
    let mut served = served();
    play(&mut served, join(11, "Мура"), 0);
    play(&mut hosted, Vec::new(), 0);
    for world in [&mut hosted, &mut served] {
        play(world, join(12, "Пушок"), 1);
        (world.clock.day, world.clock.time) = (6, 0.62);
    }
    let mut most = 0;
    for step in 2..16_000 {
        play(&mut hosted, Vec::new(), step);
        play(&mut served, Vec::new(), step);
        most = most.max(served.phantoms.len());
        if step % 60 == 0 {
            assert!(sight(&hosted) == sight(&served), "шаг {step}");
        }
    }
    let day = served.clock.day;
    assert!(most > 3 && day == 7, "теней было {most}, смена {day}");
    assert_eq!((hosted.uid_of(0), served.uid_of(0)), (0, 11));
}

/// Запись этого котика из файла мира.
fn entry(file: &Variant, uid: i64) -> Option<&Variant> {
    let players = file.get("players")?.as_dictionary()?;
    let mut players = players.0.iter();
    let known = players.find(|(key, _)| key.as_int() == Some(uid));
    known.map(|(_, entry)| entry)
}

#[test]
fn guests_come_and_go_in_any_order_and_the_warden_keeps_his_things() {
    let mut world = served();
    world.bag.slots[0] = Stack::new(Item::BUTTON, 37);
    let home = world.hero.position;
    assert!(world.is_served() && world.players() == 1 && world.uid_of(0) == 0);

    play(&mut world, join(11, "Мура"), 0);
    assert_eq!((world.players(), world.uid_of(0)), (1, 11));
    assert_ne!(world.bag.slots[0], Stack::new(Item::BUTTON, 37));
    play(&mut world, join(12, "Пушок"), 1);
    play(&mut world, join(13, "Клёпа"), 2);
    let nicks = |world: &GameWorld| -> Vec<String> {
        let seats = 0..world.players();
        seats.map(|who| world.nick_of(who).into()).collect()
    };
    assert_eq!(nicks(&world), ["Мура", "Пушок", "Клёпа"]);

    // У каждого своё, и место первого занимает второй.
    for (uid, count) in [(11, 31), (12, 32), (13, 33)] {
        world.pass_turn(world.seat_of(uid).unwrap());
        world.bag.slots[20] = Stack::new(Item::BUTTON, count);
    }
    world.share_turn();
    play(&mut world, vec![Crossing::Part(11)], 3);
    assert_eq!(nicks(&world), ["Пушок", "Клёпа"]);
    assert_eq!(world.bag.slots[20], Stack::new(Item::BUTTON, 32));

    // В файле — сторож, кто играет и кто вышел.
    let file = world.save();
    let slot = |state: &Variant, slot: usize| {
        let bag = state.get("inv").unwrap();
        bag.as_array().unwrap()[slot].clone()
    };
    let same = |one: Variant, other: Stack| {
        assert_eq!(
            one.as_array().unwrap(),
            &[Variant::from(other.item.0), Variant::from(other.count)]
        );
    };
    same(
        slot(file.get("player").unwrap(), 0),
        Stack::new(Item::BUTTON, 37),
    );
    for (uid, count) in [(11, 31), (12, 32), (13, 33)] {
        let state = entry(&file, uid).unwrap().get("state").unwrap();
        same(slot(state, 20), Stack::new(Item::BUTTON, count));
    }

    // Последний вышел — сторож снова один, и всё при нём.
    play(&mut world, vec![Crossing::Part(13)], 4);
    let last_time = world.clock.seconds;
    play(&mut world, vec![Crossing::Part(12)], 5);
    assert_eq!(world.clock.seconds, last_time);
    assert_eq!((world.players(), world.uid_of(0)), (1, 0));
    assert_eq!(world.bag.slots[0], Stack::new(Item::BUTTON, 37));
    assert_eq!(world.hero.position, home);

    // Мир из файла помнит всех, и котик возвращается к своим вещам.
    let file = save::encode(&world.save());
    let mut world = GameWorld::open(save::decode(&file).unwrap(), PLAYER).unwrap();
    world.open_to_guests(Mode::Text);
    assert_eq!(world.bag.slots[0], Stack::new(Item::BUTTON, 37));
    play(&mut world, join(12, "Пушок"), 6);
    assert_eq!(world.bag.slots[20], Stack::new(Item::BUTTON, 32));
    assert!(entry(&world.save(), 11).is_some());

    // Снимок такого мира читается, а гость в нём тот же.
    let snapshot = world.snapshot();
    let again = GameWorld::from_snapshot(&snapshot).unwrap();
    assert!(again.is_served() && again.uid_of(0) == 12);
    assert_eq!(again.digest(), world.digest());
}

#[test]
fn an_autosave_does_not_empty_the_paw_and_the_item_comes_back_just_once() {
    let mut world = served();
    world.join(guest(11, "Мура"));
    world.join(guest(12, "Пушок"));
    let held = Stack::new(Item::BUTTON, 7);
    world.pass_turn(1);
    world.hand = held;
    world.share_turn();
    let file = world.save();
    world.pass_turn(1);
    assert_eq!(world.hand, held, "автозапись не трогает открытую руку");
    let count = |world: &GameWorld| -> u32 {
        world
            .bag
            .slots
            .iter()
            .filter(|stack| stack.item == Item::BUTTON)
            .map(|stack| stack.count)
            .sum()
    };
    let before = count(&world);
    let mut world = GameWorld::open(save::decode(&save::encode(&file)).unwrap(), PLAYER).unwrap();
    world.open_to_guests(Mode::Text);
    for _ in 0..2 {
        world.join(guest(12, "Пушок"));
        assert_eq!(world.hand, Stack::EMPTY);
        assert_eq!(count(&world), before + held.count);
        world.close_to_friends();
        assert!(!world.is_served() && world.uid_of(0) == 0);
        world.open_to_guests(Mode::Text);
    }
}

/// Сказать своим текстом от котика на этом месте. В ответе — что услышали все.
fn say(world: &mut GameWorld, who: usize, words: &str) -> Option<String> {
    speak(world, who, Words::Text(Line::new(words)))
}

/// То же готовой фразой.
fn phrase(world: &mut GameWorld, who: usize, number: u8) -> Option<String> {
    speak(world, who, Words::Phrase(number))
}

fn speak(world: &mut GameWorld, who: usize, words: Words) -> Option<String> {
    let turn = Turn {
        unix: 1_800_000_000,
        inputs: vec![Input::default(); world.players()],
        crossings: Vec::new(),
        deeds: vec![(who, Command::Say(words))],
    };
    let done = world.take_turn(&turn);
    world.share_turn();
    done.into_iter().find_map(|(_, _, outcome)| match outcome {
        Outcome::Heard(heard) => heard,
        _ => None,
    })
}

/// Что сейчас сказано котику на этом месте.
fn notes_of(world: &mut GameWorld, who: usize) -> Vec<String> {
    world.pass_turn(who);
    let notes = world.said.clone();
    world.share_turn();
    notes
}

#[test]
fn a_resting_censor_closes_own_words_in_every_world_and_one_cat_is_told_alone() {
    let mut worlds = [served(), served()];
    for world in &mut worlds {
        play(world, join(11, "Мура"), 0);
        play(world, join(12, "Пушок"), 1);
        for step in 2..200 {
            play(world, Vec::new(), step);
        }
    }
    let [one, two] = &mut worlds;
    let (mura, pushok) = (one.seat_of(11).unwrap(), one.seat_of(12).unwrap());
    let words = "пойдём строить дом";
    assert_eq!(say(one, mura, words).as_deref(), Some(words));
    assert_eq!(say(two, mura, words).as_deref(), Some(words));

    // Цензор замолчал. Свой текст закрыт у всех, а что сказано одному, остальные не слышат.
    let note = "Так говорить в игре не надо: котики тут дружат";
    for world in [&mut *one, &mut *two] {
        let told = Crossing::Tell(11, note.into());
        play(world, vec![Crossing::Rest(true), told], 200);
        assert!(world.is_text_resting());
    }
    assert!(notes_of(one, mura).iter().any(|said| said == note));
    assert!(!notes_of(one, pushok).iter().any(|said| said == note));
    for step in 201..500 {
        for world in [&mut *one, &mut *two] {
            play(world, Vec::new(), step);
        }
    }
    for world in [&mut *one, &mut *two] {
        assert_eq!(say(world, mura, "а давай лучше копать"), None);
        let rest = "Кот-цензор отдыхает. Пока говори готовыми фразами";
        assert!(notes_of(world, mura).iter().any(|said| said == rest));
        assert_eq!(phrase(world, pushok, 0).as_deref(), Some("Привет!"));
    }
    assert_eq!(one.digest(), two.digest());
    // Кто войдёт сейчас, узнает об этом из снимка.
    let late = GameWorld::from_snapshot(&one.snapshot()).unwrap();
    assert!(late.is_text_resting());

    // Вернулся — и слова снова слышны.
    for world in [&mut *one, &mut *two] {
        play(world, vec![Crossing::Rest(false)], 900);
        assert_eq!(
            say(world, mura, "ура снова слышно").as_deref(),
            Some("ура снова слышно")
        );
    }
    assert_eq!(one.digest(), two.digest());
}

#[test]
fn what_the_server_let_through_leaves_no_trace_in_the_world() {
    let mut worlds = [served(), served()];
    for world in &mut worlds {
        play(world, join(11, "Мура"), 0);
    }
    let [one, two] = &mut worlds;
    let words = vec![
        Crossing::Say(11, 7, "пойдём копать".into()),
        Crossing::Mend(7, "мур мрр".into()),
        Crossing::Say(99, 8, "его тут нет".into()),
    ];
    play(one, words, 1);
    play(two, Vec::new(), 1);
    assert_eq!(one.digest(), two.digest());
}
