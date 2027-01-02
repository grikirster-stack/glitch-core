//! Перекличка у ядра глазами игрока. Время каждого удара сверяется отдельно с Godot (verify_seven).
use mur_glitch_core::{
    body::center,
    catalog::{balance::DUSK_START, Item, Machine, Rgba, Tile},
    echo::{
        song::{Shape, SCALE},
        tone,
    },
    godot::Variant,
    inventory::Stack,
    legacy_save::LegacySave,
    lore::{Page, LETTER_COUNT, PARTS},
    night::Shadow,
    paws::Hands,
    skills::Skills,
    sound::Sound,
    terrain::{Biome, Lands},
    world::{Act, GameWorld, Guest, Input, KnockStage as Stage, Omen, Player, Purse, Sower, STEP},
    worldgen::Cell,
};

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};

/// Файл обычного мира с письмами указанных краёв. Посреди игры тот же файл открывает GameWorld::open.
fn letters(world: &GameWorld, lands: &[Biome]) -> GameWorld {
    let mut tree = world.save();
    let pages = lands.iter().flat_map(|&from| {
        (0..PARTS).map(move |part| {
            Page::Letter {
                land: from as u8 - 1,
                part,
            }
            .number()
        })
    });
    let mut tech = Variant::Nil;
    tech.set("read_chapters", Variant::from_iter(pages));
    tree.set("tech", tech);
    GameWorld::open(LegacySave { data: tree }, PLAYER).unwrap()
}

fn yard(lands: &[Biome]) -> GameWorld {
    let mut world = GameWorld::new(31337, Biome::Meadow, PLAYER);
    world.clock.time = 0.39;
    let camp = world.land.camp.x;
    let cell = (4..65)
        .map(|distance| camp + distance)
        .find_map(|x| {
            let cell = Cell {
                x,
                y: i32::from(world.land.surface[x as usize]) - 1,
            };
            world.build(Machine::RainbowCore, cell).ok().map(|_| cell)
        })
        .expect("на берегу нашлось свободное место для ядра");
    world.rainbow.arcs = 0x3f;
    world
        .hero
        .teleport(center((cell.x, cell.y)).offset(-18., 0.));
    letters(&world, lands)
}

/// Реальный последний шаг отсчёта: как держать E и получить отсчёт, проверяет tests/rainbow.rs.
fn signal(world: &mut GameWorld) {
    world.rainbow.hold = Some(STEP * 0.5);
    world.play(Input::default());
    assert!(world.rainbow.hold.is_none());
}

fn finish(world: &mut GameWorld) -> Vec<String> {
    let mut heard = world.said.clone();
    for _ in 0..2400 {
        world.play(Input::default());
        heard.append(&mut world.said);
        if world.rainbow.concert.is_none() {
            return heard;
        }
    }
    panic!("За 40 секунд огоньки не улетели");
}

/// Сколько из этих строк в ленте светятся цветом переклички.
fn golden(world: &GameWorld, lines: &[String]) -> usize {
    let gold = Some(Rgba::rgb(1.0, 0.92, 0.62));
    let is_golden = |line: &&String| world.paw_ink(line) == gold;
    lines.iter().filter(is_golden).count()
}

fn kit_song(world: &mut GameWorld) {
    let song = &mut world.echo.song;
    (song.awake, song.color, song.beats) = (true, 2, 3);
    for (shape, color) in Shape::ALL[1..]
        .iter()
        .zip(SCALE.into_iter().filter(|&color| color != 2))
    {
        song.remember(*shape);
        assert!(song.learn(*shape, color, &[color, 2, color]));
    }
    assert!(song.is_whole());
}

#[test]
fn only_a_new_answer_calls_the_player_back_to_the_core() {
    let mut world = yard(&[Biome::Snow]);
    let bit = 1 << 6; // белый огонёк фонарщика из Снега — в конце гаммы
    assert_eq!(world.seven_answers(), bit);
    assert_eq!(world.fresh_voices(), bit);
    assert_eq!(world.heard_voices(), 0);
    world.now(false);
    world.clock.seconds += 61.;
    let card = world.now(false).unwrap();
    assert_eq!(
        (card.title.as_str(), card.text.as_str(), card.icon),
        ("Кто отзовётся?", "Пошли сигнал", Item::RAINBOW_CORE)
    );
    assert!(
        card.detail
            .contains("Держи E у Радужного ядра — отзовётся «"),
        "{}",
        card.detail
    );
    let here = world.rainbow.cell.unwrap();
    assert_eq!(card.at, Some(center((here.x, here.y))));
    let stars = |world: &GameWorld| -> Vec<_> {
        let lit = (0..LETTER_COUNT).map(|land| (land, world.letter_star(land)));
        lit.filter_map(|(land, star)| Some((land, star?))).collect()
    };
    assert!(
        stars(&world).is_empty(),
        "письмо сложено, но сигнала ещё не было"
    );
    signal(&mut world);
    let snow = Biome::Snow as u8 - 1;
    assert_eq!(stars(&world), [(snow, tone(SCALE[6]))]);
    assert_eq!(world.rainbow.concert.as_ref().unwrap().voices, bit);
    assert_eq!((world.heard_voices(), world.fresh_voices()), (bit, 0));
    let first = finish(&mut world);
    assert_eq!(
        golden(&world, &first),
        2,
        "итог и приглашение, но не Зелёнчик: {first:?}"
    );
    assert!(first.iter().any(|line| line.contains("1 из 7")));
    assert!(first
        .iter()
        .any(|line| line.starts_with("Теперь твоя очередь!")));
    signal(&mut world);
    assert!(!finish(&mut world)
        .iter()
        .any(|line| line.starts_with("Теперь твоя очередь!")));

    let later = letters(&world, &[Biome::Snow, Biome::Hell]);
    assert_eq!(
        later.fresh_voices(),
        1,
        "письмо звонаря сложили уже после прошлого круга"
    );
    assert_eq!(later.heard_voices(), bit, "сигнал ещё не послали вновь");
    assert!(later.rainbow.concert.is_none());
}

#[test]
fn seven_letters_wait_for_a_seventh_name_and_a_new_call() {
    let mut world = yard(&Biome::ALL[1..]);
    signal(&mut world);
    let lines = finish(&mut world);
    assert!(lines
        .iter()
        .any(|line| line.starts_with("Вся Первая семёрка на связи!")));
    assert_eq!(golden(&world, &lines), 2, "{lines:?}");
    assert_eq!(world.heard_voices(), 127);
    assert!(!world.heard_eighth());
    kit_song(&mut world);
    assert_eq!(world.fresh_voices(), 128);
    assert!(
        !world.heard_eighth(),
        "седьмое имя ещё не прозвучало у ядра"
    );
    world.sower.nick = "Кнопа".into();
    let friend = world.join(Guest {
        uid: 52,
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
    signal(&mut world);
    assert!(world.heard_eighth());
    let mut fanfares = 0;
    let mut solo = 0;
    let mut welcomed = [false; 2];
    let mut invited = false;
    let mut told = Vec::new();
    for _ in 0..2400 {
        world.play(Input::default());
        for (i, &seat) in [0, friend].iter().enumerate() {
            world.pass_turn(seat);
            if i == 0 {
                fanfares += world
                    .ear
                    .cues
                    .iter()
                    .filter(|cue| cue.sound == Sound::Fanfare)
                    .count();
                solo += world
                    .ear
                    .cues
                    .iter()
                    .filter(|cue| cue.sound == Sound::CatMeow && cue.volume == -4.)
                    .count();
                told.extend(world.said.iter().cloned());
            }
            welcomed[i] |= world.said.iter().any(|line| line.contains("Кнопа, Пушок!"));
            invited |= world
                .said
                .iter()
                .any(|line| line.starts_with("Мы ждём тебя у рощи «На-на-на»!"));
        }
        world.share_turn();
        if world.rainbow.concert.is_none() {
            break;
        }
    }
    assert_eq!((fanfares, solo, welcomed, invited), (1, 3, [true; 2], true));
    assert_eq!(
        golden(&world, &told),
        3,
        "песня, «А кто восьмой?» и приглашение: {told:?}"
    );
    let loaded = GameWorld::open(LegacySave { data: world.save() }, PLAYER).unwrap();
    assert!(loaded.heard_eighth());
    assert_eq!(loaded.fresh_voices(), 0);
}

/// Двойник повторял чужое имя, потому что своего не было. Дали — и он отзывается сам, своим голосом.
#[test]
fn the_twin_answers_with_his_own_name() {
    let bubbles = |world: &mut GameWorld| {
        signal(world);
        let mut said: Vec<String> = Vec::new();
        while let Some(show) = &world.rainbow.concert {
            said.extend(show.speech().map(|(words, ..)| words.to_owned()));
            said.dedup();
            world.play(Input::default());
        }
        said
    };
    let mut world = yard(&Biome::ALL[1..]);
    kit_song(&mut world);
    let before = bubbles(&mut world);
    let echo = before.iter().filter(|line| line.starts_with('…'));
    assert_eq!(echo.count(), 1, "{before:?}");

    world.echo.song.visited = true;
    assert!(world.echo.song.name_twin(&[SCALE[5], SCALE[4]]));
    let after = bubbles(&mut world);
    assert!(!after.iter().any(|line| line.starts_with('…')), "{after:?}");
    let own = after.iter().position(|line| line == "А я — Ля-мур!");
    let own = own.unwrap_or_else(|| panic!("{after:?}"));
    assert!(
        after[own - 1].starts_with("Я — "),
        "сразу за тем, за кем он повторял"
    );
}

#[test]
fn a_guest_who_arrives_mid_song_keeps_the_same_beat_and_light() {
    let mut host = yard(&[Biome::Hell, Biome::Snow]);
    signal(&mut host);
    for _ in 0..270 {
        host.play(Input::default());
    }
    let snapshot = host.snapshot();
    let mut guest = GameWorld::from_snapshot(&snapshot).unwrap();
    assert!(guest.rainbow.concert.is_some());
    assert!(guest.snapshot() == snapshot);
    let ordinary = GameWorld::open(LegacySave { data: host.save() }, PLAYER).unwrap();
    assert!(
        ordinary.rainbow.concert.is_none(),
        "обычный файл не переигрывает незаконченный номер"
    );
    assert_eq!(ordinary.heard_voices(), host.heard_voices());
    for _ in 0..1800 {
        host.play(Input::default());
        guest.play(Input::default());
        assert_eq!(host.ear.cues, guest.ear.cues);
        assert_eq!(host.said, guest.said);
        if host.rainbow.concert.is_none() {
            break;
        }
    }
    assert!(host.rainbow.concert.is_none() && guest.rainbow.concert.is_none());
    assert!(host.snapshot() == guest.snapshot());
}

#[test]
fn the_bell_and_the_lamp_wait_until_the_song_is_over() {
    let mut world = yard(&Biome::ALL[1..]);
    let camp = world.land.camp;
    let at = |right| Cell {
        x: camp.x + 40 + right,
        y: 20,
    };
    let row = [Machine::Ember, Machine::Lever, Machine::SignalLamp];
    for (right, machine) in (0..).zip(row) {
        world.build(machine, at(right)).unwrap();
    }
    let perch = center((camp.x + 41, 19));
    let live = |world: &mut GameWorld, seconds: f64| {
        for _ in 0..(seconds / STEP) as usize {
            world.hero.teleport(perch);
            world.play(Input::default());
        }
    };
    // Огонёк — на угле: вечером солнца ему не хватит.
    world.hero.teleport(perch);
    world.hero.safe = true;
    world.bag.slots[0] = Stack::new(Item::COAL, 10);
    world.bag.selected = 0;
    world.touch(at(0), true);
    world.touch(at(0), false);
    let call = |world: &mut GameWorld| {
        for seconds in [0.5, 0.5, 0.5, 0.5, 1.2, 0.5] {
            let lever = world.building_at(at(1)).unwrap();
            world.flip(lever);
            live(world, seconds);
        }
        live(world, 1.);
    };

    signal(&mut world);
    world.clock.time = DUSK_START;
    live(&mut world, 5.);
    assert!(world.rainbow.concert.is_some());
    assert_eq!(world.knock.stage, Stage::Quiet, "семёрку не перебивают");
    finish(&mut world);
    live(&mut world, 3.);
    assert_eq!(world.knock.stage, Stage::Called, "спели — и зазвонило");

    signal(&mut world);
    call(&mut world);
    assert!(world.rainbow.concert.is_some());
    assert_eq!(world.knock.stage, Stage::Called, "внизу слушают песню");
    finish(&mut world);
    call(&mut world);
    assert_eq!(world.knock.stage, Stage::Answered);
}

#[test]
fn an_empty_free_world_is_answered_from_below_but_a_foreign_start_is_quiet() {
    let mut world = yard(&[]);
    signal(&mut world);
    assert!(finish(&mut world)
        .iter()
        .any(|line| line.starts_with("Пока тихо. Письма")));
    assert_eq!(world.rainbow.heard, 0);
    let mut other = GameWorld::new(31337, Biome::Snow, PLAYER);
    signal(&mut other);
    assert!(other.rainbow.concert.is_none());
    assert_eq!(other.rainbow.sends, 1, "сам обычный сигнал всё же дошёл");
}

/// Ночь на площадке в небе: котик у ядра, а с обеих сторон подошли тени и отряд ниндзя.
fn siege(lands: &[Biome]) -> GameWorld {
    let mut world = GameWorld::new(31337, Biome::Meadow, PLAYER);
    let (home, floor) = (world.land.camp.x + 90, 20);
    for x in home - 40..=home + 40 {
        for y in 0..floor {
            world.set_tile(x, y, Tile::AIR.0);
        }
        world.set_tile(x, floor, Tile::STEEL.0);
    }
    let at = |right| Cell {
        x: home + right,
        y: floor - 1,
    };
    let stand = |right| center((home + right, floor - 1)).offset(0., -3.);
    world.build(Machine::RainbowCore, at(0)).unwrap();
    world.rainbow.arcs = 0x3f;
    world.hero.teleport(stand(-1));
    let mut world = letters(&world, lands);
    (world.clock.day, world.clock.time) = (6, 0.7);
    for (right, kind) in [(-7, Shadow::Echo), (7, Shadow::Shade), (10, Shadow::Swarm)] {
        world.beckon(at(right), kind);
    }
    for _ in 0..150 {
        world.play(Input::default());
    }
    world.ninjas.clear();
    world.send_squad(7);
    for (ninja, right) in world.ninjas.iter_mut().zip([-9, 8, 11]) {
        ninja.position = stand(right);
    }
    assert!(world.phantoms.len() > 2 && world.ninjas.len() > 1);
    world.hero.hp = 60.;
    world
}

/// Прослушать песню до конца: что сказали и сколько здоровья осталось в худшую минуту.
fn listen(world: &mut GameWorld) -> (Vec<String>, f64, Vec<Omen>) {
    signal(world);
    let (mut said, mut worst, mut omens) = (world.said.clone(), world.hero.hp, Vec::new());
    while world.rainbow.concert.is_some() {
        world.play(Input::default());
        said.append(&mut world.said);
        omens.append(&mut world.omens.clone());
        worst = worst.min(world.hero.hp);
    }
    (said, worst, omens)
}

/// Тени — сны того же котёнка: пока поют, они стоят и слушают, а допели — тают. Ниндзя услышали чужие имена и
/// вспомнили свои.
#[test]
fn shadows_and_ninjas_listen_to_the_song_and_nobody_is_hurt() {
    let is_attack = |omen: &Omen| {
        matches!(
            omen,
            Omen::Bite { .. } | Omen::WindUp { .. } | Omen::Threw { .. } | Omen::Pricked { .. }
        )
    };
    let mut world = siege(&Biome::ALL[1..]);
    let squad = world.ninjas.len();
    let (said, worst, omens) = listen(&mut world);
    assert!(worst >= 60. && !omens.iter().any(is_attack), "{worst}");
    let freed = omens.iter();
    let freed = freed.filter(|omen| matches!(omen, Omen::Freed { credit: None, .. }));
    assert_eq!(freed.count(), squad);
    let place = |words: &str| said.iter().position(|line| line.starts_with(words));
    let names = place("Ниндзя послушали семёрку — и вспомнили свои имена!");
    let call = place("Теперь твоя очередь!");
    assert!(names.is_some() && names < call, "{said:?}");
    assert!(world.phantoms.is_empty());
    assert!(world.ninjas.iter().all(|ninja| ninja.act == Act::Freed));

    // В Godot ночь идёт своим чередом, и до конца песни котик без защиты не дотянет.
    let mut world = siege(&Biome::ALL[1..]);
    world.bell_only = true;
    let (_, worst, omens) = listen(&mut world);
    assert!(worst < 60. && omens.iter().any(is_attack));

    // Никто не отозвался: имён не звучало, и ниндзя просто уходят.
    let mut world = siege(&[]);
    let (said, worst, _) = listen(&mut world);
    assert!(worst >= 60. && world.ninjas.is_empty() && world.phantoms.is_empty());
    assert!(!said.iter().any(|line| line.contains("вспомнили")));
}

/// Пока поют, E у ядра молчит: новый отсчёт позовёт теней посреди песни.
#[test]
fn the_core_waits_for_the_end_of_the_song() {
    let mut world = yard(&[Biome::Snow]);
    signal(&mut world);
    let core = world.rainbow.cell.unwrap();
    let press = Input {
        hands: Hands {
            at: center((core.x, core.y)),
            ..Hands::default()
        },
        touch: true,
        ..Input::default()
    };
    assert!(!world.core_waits());
    for _ in 0..240 {
        world.play(press);
        assert!(world.rainbow.hold.is_none() && world.key.progress() == 0.);
    }
    assert!(world.rainbow.concert.is_some());
    finish(&mut world);
    assert!(world.core_waits());
    for _ in 0..240 {
        world.play(press);
    }
    assert!(world.rainbow.hold.is_some() && !world.core_waits());
}
