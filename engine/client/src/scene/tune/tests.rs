//! Музыка имён глазами игрока: когда она начинается, кто при этом светится и чему она уступает.
use super::*;
use crate::{
    scene::{
        cradle::tests::landed,
        knock::tests::starry_yard,
        pal::tests::{star, visit},
        Trip,
    },
    screen::Device,
    worlds,
};
use mur_glitch_core::{
    afar::Temper,
    body::cell_of,
    echo::song::{Shape, Song as Names, SCALE},
    godot::Variant,
    night::Shadow,
    sound::tune::Voice,
    world::{Player, WorldFile},
    worldgen::Cell,
};

const TICK: f64 = 1. / 30.;

/// Что сказали оркестру за столько секунд.
fn hear(scene: &mut Scene, seconds: f64) -> Vec<Order> {
    let ticks = (seconds / TICK).round() as usize;
    let orders = (0..ticks).flat_map(|_| scene.step_music(TICK, true));
    orders.collect()
}

/// Сколько песен начали.
fn songs(orders: &[Order]) -> usize {
    let starts = |order: &&Order| matches!(order, Order::Sing(notes) if !notes.is_empty());
    orders.iter().filter(starts).count()
}

/// Двор, где у семи мест есть имена, а на дереве звенят трое друзей.
fn yard(name: &str) -> Trip {
    let mut trip = starry_yard(name, Device::Keys, 3, None);
    trip.scene().cues.clear();
    trip
}

/// Мурград, который уже спел своё имя этим гостям.
pub(in crate::scene) fn sung_world(player: Player, guests: &[(i64, &str)]) -> GameWorld {
    let pack = include_str!("../../../../../worlds/murgrad.json");
    let world = WorldFile::read(pack).unwrap().found(31337, player);
    let known = guests.iter().map(|&(uid, nick)| {
        let known = [Variant::Int(uid), Variant::Int(3), nick.into()];
        known.into_iter().collect::<Variant>()
    });
    let mut data = world.save();
    let known: Variant = known.collect();
    data.get_mut("game").unwrap().set("named", known);
    let save = mur_glitch_core::legacy_save::LegacySave { data };
    let mut world = GameWorld::open(save, player).unwrap();
    world.clock.time = 0.3;
    world
}

/// «Наш мир» сперва поёт себя и соседа, потом — всех, кто стучал у таблички. Котик тут — нотка светится над ним самим, ушёл — у
/// таблички всплывает его ник.
#[test]
fn the_world_sings_those_who_knocked() {
    let mut trip = Trip::new("tune-world", Device::Keys);
    let player = worlds::player(&trip.app.profile, Device::Keys);
    trip.app
        .start_world(sung_world(player, &[(77, "Пушок")]), None);
    let scene = trip.scene();
    let me = scene.world.uid_of(0);
    let world = sung_world(player, &[(77, "Пушок"), (me, "Мурзик")]);
    trip.app.start_world(world, None);
    let scene = trip.scene();
    assert_eq!(songs(&hear(scene, HELLO + 1.)), 1);
    let who = &scene.music.song.as_ref().unwrap().who;
    let who: Vec<Sung> = who.iter().map(|(who, _)| *who).collect();
    assert_eq!(
        who,
        [Sung::World(0), Sung::Keeper, Sung::Cat(77), Sung::Cat(me)]
    );

    let (mut nicks, mut own, mut sketch) = (Vec::new(), 0, Canvas::default());
    while scene.music.song.is_some() {
        hear(scene, TICK);
        nicks.extend(scene.music.absent.iter().map(|(nick, ..)| nick.clone()));
        let hero = scene.world.hero.position;
        let is_mine = |ring: &&(Vec2, u8, f64)| ring.0.distance_to(hero) < 40.;
        own += scene.music.rings.iter().filter(is_mine).count();
        if scene.music.absent.is_some() {
            scene.draw_sung(&mut sketch, Rect::new(-1e5, -1e5, 2e5, 2e5));
        }
    }
    nicks.dedup();
    assert_eq!(nicks, ["Пушок"], "сам котик своего ника не видит");
    assert!(own > 20 && !sketch.list.is_empty());
}

fn cue(sound: Sound, pitch: std::ops::RangeInclusive<f64>) -> Cue {
    Cue {
        sound,
        at: None,
        volume: -6.,
        pitch: pitch.into(),
    }
}

/// Сперва тихо, потом звучит песня о местах за озером, и они светятся одно за другим. Следующая — о друзьях со звёзд, и
/// качаются уже их колокольчики.
#[test]
fn the_names_sing_by_themselves_and_light_up_one_by_one() {
    let mut trip = yard("tune-yard");
    let scene = trip.scene();
    assert_eq!(songs(&hear(scene, HELLO - 2.)), 0);
    assert_eq!(songs(&hear(scene, 3.)), 1);
    let mut lit = Vec::new();
    while scene.music.song.is_some() {
        hear(scene, TICK);
        let shape = scene.music.glow().last().map(|lit| lit.shape);
        if shape.is_some() && lit.last() != shape.as_ref() {
            lit.extend(shape);
        }
    }
    let song = &scene.world.echo.song;
    let places = song.words.iter().map(|word| word.shape);
    let places: Vec<Shape> = [Shape::Grove].into_iter().chain(places).collect();
    assert_eq!(lit[..7], places);

    let still = scene.sights.street.chimes;
    assert_eq!(songs(&hear(scene, REST - 5.)), 0);
    assert_eq!(songs(&hear(scene, 10.)), 1);
    assert_ne!(scene.sights.street.chimes, still, "колокольчики качнулись");
    assert_eq!(scene.music.glow(), []);
}

/// Нет имён — нет и музыки. Дали первое — его поют почти сразу, а новое поют первым.
#[test]
fn a_name_just_given_is_sung_at_once() {
    let mut trip = yard("tune-first");
    let scene = trip.scene();
    scene.world.echo.song = Names::default();
    let mut data = scene.world.save();
    data.get_mut("game")
        .unwrap()
        .set_or_drop("afar", None::<mur_glitch_core::godot::Variant>);
    let player = worlds::player(&trip.app.profile, Device::Keys);
    let save = mur_glitch_core::legacy_save::LegacySave { data };
    let bare = GameWorld::open(save, player).unwrap();
    trip.app.start_world(bare, None);
    let scene = trip.scene();
    assert_eq!(songs(&hear(scene, 3. * HELLO)), 0, "петь не о ком");

    let song = &mut scene.world.echo.song;
    (song.awake, song.fallen) = (true, true);
    (song.color, song.beats) = (SCALE[0], 2);
    assert_eq!(songs(&hear(scene, NEWS + 1.)), 1);
    while scene.music.song.is_some() {
        hear(scene, 1.);
    }
    let song = &mut scene.world.echo.song;
    song.remember(Shape::Lake);
    assert!(song.learn(Shape::Lake, SCALE[1], &[SCALE[1], SCALE[0]]));
    hear(scene, NEWS + 1.);
    let song = scene.music.song.as_ref().expect("новое имя уже поют");
    assert_eq!(song.who[1].0, Sung::Far(Shape::Lake));
    hear(scene, 2.5);
    assert_eq!(scene.music.glow().last().unwrap().shape, Shape::Lake);
}

/// Перед тревогой, под пианино и на паузе песня смолкает и возвращается не сразу, перед стуком — отступает, а шагов и монет
/// не замечает.
#[test]
fn the_song_gives_way_to_what_matters() {
    let begun = |name: &str| {
        let mut trip = yard(name);
        assert_eq!(songs(&hear(trip.scene(), HELLO + 1.)), 1);
        trip
    };
    let mut trip = begun("tune-manners");
    let mut play = |sound, pitch| {
        trip.scene().cues.push(cue(sound, pitch));
        let orders = trip.scene().step_music(TICK, true);
        trip.scene().cues.clear();
        orders
    };
    assert_eq!(play(Sound::Step, 1. ..=1.1), []);
    assert_eq!(play(Sound::CatMeow, 1.5..=1.7), [], "просто мяу");
    assert_eq!(play(Sound::KnockDeep, 1. ..=1.), [Order::Yield(2.5)]);
    assert_eq!(play(Sound::CatMeow, 1.26..=1.26), [Order::Sing(vec![])]);
    let scene = trip.scene();
    assert!(scene.music.song.is_none());
    assert_eq!(songs(&hear(scene, AFTER - 2.)), 0);

    // Далёкую тревогу не слышно, и песня идёт дальше.
    let mut trip = begun("tune-far");
    let far = trip.scene().middle().offset(HEARING + 50., 0.);
    let siren = Cue {
        at: Some(far),
        ..cue(Sound::Siren, 1. ..=1.)
    };
    trip.scene().cues.push(siren);
    assert_eq!(trip.scene().step_music(TICK, true), []);
    trip.scene().cues[0].at = None;
    assert_eq!(trip.scene().step_music(TICK, true), [Order::Sing(vec![])]);

    let mut trip = begun("tune-off");
    assert_eq!(trip.scene().step_music(TICK, false), [Order::Sing(vec![])]);
    let mut trip = begun("tune-pause");
    trip.press(crate::Action::Close);
    let scene = trip.scene();
    scene.step_music(TICK, true);
    assert!(scene.is_paused() && scene.music.song.is_none());
}

/// Снизу стучат, а рядом тень: тут не до песен.
#[test]
fn the_world_asks_for_silence() {
    let mut trip = yard("tune-shade");
    let scene = trip.scene();
    assert!(scene.world.welcomes_music());
    let (x, y) = cell_of(scene.world.hero.position);
    scene.world.beckon(Cell { x: x + 6, y }, Shadow::Doppel);
    trip.live(2.1);
    let scene = trip.scene();
    assert!(!scene.world.welcomes_music());
    scene.world.phantoms[0].position.x += 900.;
    assert!(scene.world.welcomes_music(), "далеко — не страшно");
    scene.world.phantoms.clear();
    // Сумерки: стучит звезда.
    trip.scene().world.clock.time = 0.66;
    trip.live(1.);
    assert!(!trip.scene().world.welcomes_music());
}

/// В новом мире поют островки: от кубиков расходятся круги.
#[test]
fn the_isles_of_the_new_world_answer_with_rings() {
    let mut trip = Trip::new("tune-cradle", Device::Keys);
    let player = worlds::player(&trip.app.profile, Device::Keys);
    trip.app.start_world(landed(player), None);
    let scene = trip.scene();
    assert_eq!(songs(&hear(scene, CRADLE.0 + 1.)), 1);
    hear(scene, 3.);
    let rings = &scene.music.rings;
    assert!(!rings.is_empty());
    // От кубика на островке — и от того из семёрки, чей это голос.
    let isles = &scene.world.land.isles;
    let (cube, voice, _) = rings[rings.len() - 2];
    let (x, y) = cell_of(cube);
    assert!(isles
        .iter()
        .any(|isle| isle.slots().contains(&Cell { x, y })));
    let seat = SCALE.iter().position(|&own| own == voice).unwrap();
    let host = scene.world.host_place(Host::Seat(seat as u8));
    assert_eq!(rings[rings.len() - 1].0, host.offset(0., CROWN));
    assert_eq!(scene.music.voice().0, voice);
    let mut sketch = Canvas::default();
    scene.draw_sung(&mut sketch, Rect::new(-1e5, -1e5, 2e5, 2e5));
    assert!(!sketch.list.is_empty());
}

/// Стемнело в новом мире — песня скоро зазвучит снова, уже колыбельной: под неё мурлычет котёнок.
#[test]
fn an_evening_in_the_new_world_brings_a_lullaby() {
    let mut trip = Trip::new("tune-evening", Device::Keys);
    let player = worlds::player(&trip.app.profile, Device::Keys);
    trip.app.start_world(landed(player), None);
    let scene = trip.scene();
    hear(scene, CRADLE.0 + 1.);
    while scene.music.song.is_some() {
        hear(scene, 1.);
    }
    assert!(!scene.world.tune_mood().is_night);
    scene.world.clock.held = Some(0.9);
    let orders = hear(scene, NEWS + 2. * LOOK);
    assert_eq!(songs(&orders), 1);
    assert!(scene.world.tune_mood().is_night);
}

/// На звезде тихо, пока котёнка ищут на слух. Подружились — и первым поют его имя.
#[test]
fn a_star_sings_only_when_its_kitten_is_a_friend() {
    let mut trip = visit("tune-star", Device::Keys, "ru", Temper::Rascal);
    let scene = trip.scene();
    assert!(scene.world.songbook(None).is_empty());
    scene.world.befriend_star(star());
    let book = scene.world.songbook(None);
    assert_eq!(book.len(), 1);
    assert_eq!(book[0][0].1.voices(), star().notes());
}

/// Ночью под песню мурлычет Мурра, а в задумчивых краях она кончается на другой ноте.
#[test]
fn the_song_knows_the_hour_and_the_land() {
    let mut trip = yard("tune-mood");
    let scene = trip.scene();
    let day = scene.world.tune_mood();
    scene.world.clock.time = 0.9;
    let night = scene.world.tune_mood();
    assert!(!day.is_night && night.is_night && night.beat > day.beat);
    let names: Vec<_> = scene.world.songbook(None)[0]
        .iter()
        .map(|it| it.1.clone())
        .collect();
    let purrs = |mood| {
        let notes = Tune::of(&names, mood, 0).unwrap().notes;
        notes
            .iter()
            .filter(|note| note.voice == Voice::Purr)
            .count()
    };
    assert!(purrs(day) == 0 && purrs(night) > 5);
}

/// Кадры для глаз человека: `MUR_FRAMES=папка cargo test frames_of_the_world_song -- --ignored`.
#[test]
#[ignore = "пишет кадры на диск для глаз человека"]
fn frames_of_the_world_song() {
    let folder = std::path::PathBuf::from(std::env::var("MUR_FRAMES").expect("MUR_FRAMES"));
    for (name, home) in [("phone", Device::Touch), ("desk", Device::Keys)] {
        let mut trip = Trip::new(&format!("world-song-{name}"), home);
        let player = worlds::player(&trip.app.profile, home);
        let guests = [(77, "Пушок"), (78, "Кира"), (79, "Тим"), (0, "Мурзик")];
        trip.app.start_world(sung_world(player, &guests), None);
        let scene = trip.scene();
        let sign = scene.world.sung_above(Sung::World(0)).unwrap();
        scene.world.hero.teleport(sign.offset(56., 0.));
        scene.world.clock.time = 0.3;
        trip.live(0.5);
        let mut number = 0;
        let mut keep = |trip: &mut Trip, label: &str| {
            let (wide, tall) = trip.app.frame.size;
            let mut dots = vec![0u32; (wide * tall) as usize];
            trip.app.render(&mut dots);
            let bytes: Vec<u8> = dots.iter().flat_map(|dot| dot.to_le_bytes()).collect();
            let file = format!("{name}_{number:02}_{label}-{wide}x{tall}.bgra");
            number += 1;
            std::fs::write(folder.join(file), bytes).unwrap();
        };
        trip.scene().open_tale();
        keep(&mut trip, "tale");
        trip.scene().open_score();
        keep(&mut trip, "score");
        trip.scene().close_window();
        for (hour, label) in [(0.3, "day"), (0.8, "night")] {
            trip.scene().world.clock.time = hour;
            trip.scene().sing_now(0);
            while trip.scene().music.song.is_some() {
                trip.live(0.4);
                if !trip.scene().music.rings.is_empty() {
                    keep(&mut trip, label);
                }
            }
        }
    }
}
