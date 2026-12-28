//! Перекличка у ядра глазами игрока. Время каждого удара сверяется отдельно с Godot (verify_seven).
use mur_glitch_core::{
    body::center,
    catalog::{Item, Machine},
    echo::song::{Shape, SCALE},
    godot::Variant,
    legacy_save::LegacySave,
    lore::{Page, PARTS},
    skills::Skills,
    sound::Sound,
    terrain::{Biome, Lands},
    world::{GameWorld, Guest, Input, Player, Purse, Sower, STEP},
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
    signal(&mut world);
    assert_eq!(world.rainbow.concert.as_ref().unwrap().voices, bit);
    assert_eq!((world.heard_voices(), world.fresh_voices()), (bit, 0));
    let first = finish(&mut world);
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
        laurels: [0; 5],
        sower: Sower {
            nick: "Пушок".into(),
            ..Sower::default()
        },
        look: None,
    });
    signal(&mut world);
    assert!(world.heard_eighth());
    let mut fanfares = 0;
    let mut solo = 0;
    let mut welcomed = [false; 2];
    let mut invited = false;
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
    let loaded = GameWorld::open(LegacySave { data: world.save() }, PLAYER).unwrap();
    assert!(loaded.heard_eighth());
    assert_eq!(loaded.fresh_voices(), 0);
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
