//! Альбом истории глазами игрока: новое игра снимает сама, прошлое — нет, а после перезапуска снимки на месте.
use super::*;
use crate::{
    scene::{cradle::tests::landed, knock::tests::starry_yard, Trip},
    screen::Device,
    worlds, Action, App,
};
use mur_glitch_core::{
    catalog::balance::DUSK_START,
    echo::song::{compose, Shape, SCALE},
    godot::Variant,
    hero::Hurt,
    legacy_save::LegacySave,
    lodge::{Voice, MAIL},
    math::Vec2,
    terrain::Biome,
    world::KnockStage,
    yard,
};
use std::time::Duration;

/// Утро у Большого дерева в новом мире: в истории ещё ничего не было.
fn fresh_yard(name: &str, home: Device) -> Trip {
    let mut trip = Trip::new(name, home);
    let player = worlds::player(&trip.app.profile, home);
    let mut world = GameWorld::new(31337, Biome::Meadow, player);
    let bell = yard::bell_center(world.land.camp);
    world.hero.teleport(bell.offset(0., -3.));
    world.clock.time = 0.35;
    trip.app.start_world(world, None);
    trip.live(0.5);
    trip
}

/// Роща получила имя.
fn name_the_grove(trip: &mut Trip) {
    let song = &mut trip.scene().world.echo.song;
    (song.color, song.beats, song.awake) = (SCALE[0], 2, true);
}

/// Подписи под снимками и дни на штемпелях.
fn pages(trip: &mut Trip) -> Vec<(String, i64)> {
    let mut album = trip.app.album.borrow_mut();
    let snaps = (0..album.count()).map(|page| album.snap(page).expect("снимок на месте"));
    snaps.map(|snap| (snap.words.clone(), snap.day)).collect()
}

/// Сколько раз лента сказала о первом снимке.
fn told(trip: &mut Trip) -> usize {
    let notes = trip.scene().notes.notes();
    notes.iter().filter(|note| note.text == FIRST).count()
}

/// Роща с именем и звёзды-друзья были ещё до того, как мир открыли: снимать там нечего.
#[test]
fn the_past_cannot_be_photographed() {
    let mut trip = starry_yard("album-past", Device::Keys, 3, None);
    assert!(trip.scene().world.moments().len() > 10);
    trip.live(8.);
    assert_eq!((pages(&mut trip), told(&mut trip)), (Vec::new(), 0));
}

/// Роще дали имя — и снимок сделан сам, когда она выросла. О первом говорит лента, о втором уже нет. Закрыли игру — альбом
/// на месте.
#[test]
fn a_new_moment_lands_in_the_album_by_itself() {
    let mut trip = fresh_yard("album-new", Device::Touch);
    name_the_grove(&mut trip);
    trip.live(3.);
    assert_eq!(pages(&mut trip), [], "роща ещё растёт");
    trip.live(1.5);
    let grove = ("У рощи есть имя: «Лу-лу»".to_owned(), 1);
    assert_eq!((pages(&mut trip), told(&mut trip)), (vec![grove], 1));
    {
        let snap = trip.app.album.borrow_mut().snap(0).unwrap();
        let colors: std::collections::BTreeSet<_> = snap.dots.iter().collect();
        let size = (snap.wide, snap.dots.len() / snap.wide);
        assert_eq!((size, snap.seed), ((414, 196), Some(31337)));
        assert!(colors.len() > 50, "{}", colors.len());
    }

    // Ответил вечером, а утром под колокольчиком уже светится подарок.
    let world = &mut trip.scene().world;
    (world.clock.day, world.knock.stage) = (2, KnockStage::Answered);
    trip.live(4.);
    let later = ["Мне постучали в ответ!", "Подарок от того, кто стучал"];
    let later = later.map(|words| (words.to_owned(), 2));
    assert_eq!(pages(&mut trip)[1..], later);
    assert_eq!(told(&mut trip), 1, "о втором лента молчит");

    for _ in 0..200 {
        let app = App::game(&trip.folder).unwrap();
        if app.album.borrow().count() == 3 {
            break;
        }
        std::thread::sleep(Duration::from_millis(20));
    }
    let app = App::game(&trip.folder).unwrap();
    let snap = app.album.borrow_mut().snap(1).expect("файл на месте");
    assert_eq!(snap.words, "Мне постучали в ответ!");
}

/// Прилетел в новый мир — снимок о нём один: что котик прожил раньше, там уже не новость. А разом переехавшую историю не
/// снимают вовсе.
#[test]
fn a_flight_brings_one_photo_and_a_moved_story_brings_none() {
    let mut trip = fresh_yard("album-flight", Device::Keys);
    let player = worlds::player(&trip.app.profile, Device::Keys);
    trip.scene().world = landed(player);
    trip.live(7.);
    let words: Vec<_> = pages(&mut trip)
        .into_iter()
        .map(|(words, _)| words)
        .collect();
    assert_eq!(words, ["Привет из нового мира!"]);

    let mut trip = fresh_yard("album-moved", Device::Keys);
    trip.scene().world.echo.song = crate::scene::cradle::tests::whole_song();
    trip.live(7.);
    assert_eq!(pages(&mut trip), []);
}

/// Котика свалили тени — минута подождёт, пока он очнётся, но не дольше.
#[test]
fn a_moment_waits_until_the_cat_is_on_his_paws() {
    let mut trip = fresh_yard("album-waits", Device::Keys);
    name_the_grove(&mut trip);
    trip.live(5.);
    let song = &mut trip.scene().world.echo.song;
    song.remember(Shape::Lake);
    assert!(song.learn(Shape::Lake, SCALE[1], &compose(SCALE[1], SCALE[0], 2)));
    trip.live(3.7);
    let hero = &mut trip.scene().world.hero;
    assert!(hero.strike(500., Vec2::default(), Hurt::Shadow));
    trip.live(1.);
    assert!(trip.scene().world.hero.is_dead());
    assert_eq!(pages(&mut trip).len(), 1, "пока он лежит, не снимают");
    for _ in 0..200 {
        trip.live(0.1);
        if !trip.scene().world.hero.is_dead() {
            break;
        }
    }
    trip.live(3.);
    let lake = pages(&mut trip).pop().unwrap().0;
    assert_eq!(lake, "Новое имя: Озеро «На-лу»");
}

/// Снег, домик почты и котик у печки: познакомились и договорили.
fn by_the_post(name: &str) -> Trip {
    let mut trip = Trip::new(name, Device::Touch);
    let player = worlds::player(&trip.app.profile, Device::Touch);
    let mut world = GameWorld::new(31337, Biome::Snow, player);
    world.clock.time = 0.4;
    let camp = world.hero.position;
    world.hero.teleport(camp.offset(-500., -40.));
    world.step();
    let site = world.lodge.site.expect("домик стоит");
    world.hero.teleport(site.hearth().offset(0., -1.));
    trip.app.start_world(world, None);
    trip.live(0.7);
    for _ in 0..8 {
        trip.press(Action::Use);
        trip.live(0.6);
    }
    trip.live(2.);
    trip
}

/// С хозяевами домика снимаются, пока они договаривают. А последнюю марку повесил друг, когда котик был далеко, — снимка нет, и
/// вернуться за ним нельзя.
#[test]
fn the_cats_of_a_lodge_are_photographed_from_beside() {
    let hosts = "Мои друзья: Ива и Тиша";
    let postman = "Я — почтальон Снега!";
    for is_near in [true, false] {
        let mut trip = by_the_post(&format!("album-lodge-{is_near}"));
        assert!(trip.scene().world.lodge.has_met());
        assert_eq!(pages(&mut trip), [(hosts.to_owned(), 1)]);
        let world = &mut trip.scene().world;
        let hearth = world.lodge.site.unwrap().hearth();
        if !is_near {
            world.hero.teleport(hearth.offset(-500., -40.));
        }
        world.lodge.bag.stamps = MAIL.len() as u8;
        trip.live(3.);
        trip.scene().world.hero.teleport(hearth.offset(0., -1.));
        trip.live(3.);
        let words = pages(&mut trip).into_iter().map(|(words, _)| words);
        let kept = words.filter(|words| words == postman).count();
        assert_eq!(kept, usize::from(is_near));
    }
}

/// Почта, где висят флажки всех шести краёв, и только что начался вечер друзей. Котик стоит у печки.
fn at_the_party(name: &str, home: Device) -> Trip {
    let mut trip = Trip::new(name, home);
    let player = worlds::player(&trip.app.profile, home);
    let world = GameWorld::new(31337, Biome::Snow, player);
    let mut data = world.save();
    let mut lodge = Variant::Nil;
    for (key, number) in [("x", 0), ("brought", 6), ("stamps", 6), ("days", 5)] {
        lodge.set(key, number);
    }
    lodge.set("met", true);
    lodge.set("invited", true);
    let game = data.get_mut("game").unwrap();
    game.set("lodge", lodge);
    game.set("far_mail", (1_i64 << 13) - 1);
    let mut world = GameWorld::open(LegacySave { data }, player).unwrap();
    // Снизу уже ответили: иначе вечером постучат и здесь, и E у печки ответит на стук.
    world.knock.stage = KnockStage::Done;
    let camp = world.hero.position;
    world.hero.teleport(camp.offset(-500., -40.));
    world.clock.time = DUSK_START + 0.01;
    for _ in 0..30 {
        world.step();
    }
    let site = world.lodge.site.expect("домик стоит");
    let aside = -18. * f64::from(site.way());
    world
        .hero
        .teleport(site.seat(Voice::First).offset(aside, -1.));
    trip.app.start_world(world, None);
    trip.live(0.7);
    let world = &trip.scene().world;
    assert!(world.lodge.evening.is_on && world.can_climb());
    trip
}

/// Первый вечер друзей снимают с крыши: котик забрался к ним и сел рядом.
#[test]
fn the_party_is_photographed_from_the_roof() {
    let mut trip = at_the_party("album-party", Device::Touch);
    let party = "Двенадцать друзей на крыше почты";
    let count = |trip: &mut Trip| {
        let pages = pages(trip).into_iter();
        pages.filter(|(words, _)| words == party).count()
    };
    trip.live(2.);
    assert_eq!(count(&mut trip), 0, "ещё внизу");
    for _ in 0..12 {
        if trip.scene().world.hero.is_perched() {
            break;
        }
        trip.press(Action::Use);
        trip.live(0.6);
    }
    assert!(trip.scene().world.hero.is_perched());
    trip.live(3.);
    assert_eq!(count(&mut trip), 1);
    trip.live(20.);
    assert_eq!(count(&mut trip), 1);
}

/// Он же для глаз человека: `MUR_FRAMES=папка cargo test frames_of_the_party -- --ignored`.
#[test]
#[ignore = "пишет кадры на диск для глаз человека"]
fn frames_of_the_party() {
    let folder = std::path::PathBuf::from(std::env::var("MUR_FRAMES").expect("MUR_FRAMES"));
    let mut trip = at_the_party("frames-party", Device::Keys);
    for _ in 0..12 {
        if trip.scene().world.hero.is_perched() {
            break;
        }
        trip.press(Action::Use);
        trip.live(0.6);
    }
    trip.live(3.);
    trip.scene().open_album();
    trip.live(0.2);
    let (dots, (wide, tall)) = (trip.scene().shot(), trip.scene().shape.size);
    let bytes: Vec<u8> = dots.iter().flat_map(|dot| dot.to_le_bytes()).collect();
    std::fs::write(folder.join(format!("party-{wide}x{tall}.bgra")), bytes).unwrap();
}

/// Снимки настоящих минут для глаз человека: `MUR_FRAMES=папка cargo test frames_of_the_album -- --ignored`. Каждую минуту
/// проживают в мире и ждут, пока игра снимет её сама.
#[test]
#[ignore = "пишет кадры на диск для глаз человека"]
fn frames_of_the_album() {
    use crate::scene::{
        cradle::tests::{
            evening::{stand_on_glade, village},
            homes::{await_friend, stand_by, with_friends},
        },
        echo::tests::{by_the_lake, hold},
        pal::tests::visit,
        seven::tests::at_the_core,
        theater::tests::premiere,
    };
    use mur_glitch_core::{afar::Temper, body::center, catalog::Tile};
    let folder = std::path::PathBuf::from(std::env::var("MUR_FRAMES").expect("MUR_FRAMES"));
    let save = |name: &str, (wide, tall): (i32, i32), dots: &[u32]| {
        let bytes: Vec<u8> = dots.iter().flat_map(|dot| dot.to_le_bytes()).collect();
        std::fs::write(folder.join(format!("{name}-{wide}x{tall}.bgra")), bytes).unwrap();
    };
    // Окно альбома на каждом снимке, с последнего.
    let keep = |trip: &mut Trip, name: &str| {
        let count = trip.app.album.borrow().count();
        trip.scene().open_album();
        for page in (0..count).rev() {
            trip.live(0.1);
            let scene = trip.scene();
            println!("{name}_{page}: {}", scene.album_words().unwrap());
            let (dots, size) = (scene.shot(), scene.shape.size);
            save(&format!("{name}_{page}"), size, &dots);
            scene.turn_postcard(-1);
        }
        trip.scene().close_window();
    };
    for home in [Device::Touch, Device::Keys] {
        let label = if home == Device::Touch {
            "phone"
        } else {
            "desk"
        };
        // Стук вечером, а утром — подарок.
        let mut trip = fresh_yard(&format!("frames-yard-{label}"), home);
        let world = &mut trip.scene().world;
        (world.clock.time, world.knock.stage) = (0.62, KnockStage::Answered);
        trip.live(3.);
        let world = &mut trip.scene().world;
        (world.clock.day, world.clock.time) = (2, 0.33);
        trip.live(4.);
        keep(&mut trip, &format!("{label}_yard"));
        // Имя рощи у озера.
        let mut trip = by_the_lake(&format!("frames-lake-{label}"), home);
        hold(&mut trip, SCALE[0]);
        for _ in 0..2 {
            trip.press(Action::Use);
            trip.live(1.);
        }
        trip.live(6.);
        keep(&mut trip, &format!("{label}_lake"));
        trip.scene().open_tale();
        trip.live(0.2);
        let (dots, size) = (trip.scene().shot(), trip.scene().shape.size);
        save(&format!("{label}_page"), size, &dots);
        trip.scene().close_window();
        // Перекличка у ядра.
        let mut trip = at_the_core(home);
        let core = trip.scene().world.rainbow.cell.unwrap();
        let (left, top) = trip.scene().corner();
        let (x, y) = (16 * core.x + 8 - left, 16 * core.y + 8 - top);
        if home == Device::Touch {
            trip.app.pointer(0, x, y, true);
            trip.live(3.4);
            trip.app.pointer(0, x, y, false);
        } else {
            trip.app.hover(x, y);
            trip.app.key(Action::Use, true);
            trip.live(3.4);
            trip.app.key(Action::Use, false);
        }
        trip.scene().world.rainbow.hold = Some(STEP * 0.5);
        trip.live(40.);
        keep(&mut trip, &format!("{label}_core"));
        // Новый мир, первая дача и первый вечер.
        let mut trip = fresh_yard(&format!("frames-cradle-{label}"), home);
        let player = worlds::player(&trip.app.profile, home);
        trip.scene().world = landed(player);
        trip.live(8.);
        keep(&mut trip, &format!("{label}_cradle"));
        let mut trip = Trip::new(&format!("frames-home-{label}"), home);
        let player = worlds::player(&trip.app.profile, home);
        let mut world = with_friends(player, 1);
        let house = await_friend(&mut world);
        stand_by(&mut world, &house, 2);
        trip.app.start_world(world, None);
        trip.live(0.6);
        for cell in house.walls().collect::<Vec<_>>() {
            let world = &mut trip.scene().world;
            world.set_tile(cell.x, cell.y, Tile::PLANKS.0);
        }
        trip.live(9.);
        keep(&mut trip, &format!("{label}_home"));
        let mut trip = Trip::new(&format!("frames-evening-{label}"), home);
        let player = worlds::player(&trip.app.profile, home);
        trip.app.start_world(village(player, 2), None);
        stand_on_glade(&mut trip.scene().world, 0);
        trip.live(1.5);
        trip.press(Action::Use);
        trip.live(30.);
        keep(&mut trip, &format!("{label}_evening"));
        // Друг со звезды и сказка в театре.
        for (i, temper) in [Temper::Digger, Temper::Climber].into_iter().enumerate() {
            let mut trip = visit(&format!("frames-star-{label}-{i}"), home, "ru", temper);
            trip.press(Action::Use);
            trip.live(4.);
            keep(&mut trip, &format!("{label}_star{i}"));
        }
        let mut trip = premiere(&format!("frames-theater-{label}"), home, 0, 44.);
        for _ in 0..14 {
            trip.live(1.);
            trip.press(Action::Use);
        }
        trip.live(3.);
        keep(&mut trip, &format!("{label}_theater"));
        // Письмо в краю, где его нашли.
        let mut trip = Trip::new(&format!("frames-letter-{label}"), home);
        let player = worlds::player(&trip.app.profile, home);
        let mut world = GameWorld::new(31337, Biome::Snow, player);
        world.clock.time = 0.4;
        let desk = world.land.terminals[1].cell;
        world
            .hero
            .teleport(center((desk.x - 1, desk.y)).offset(0., -3.));
        trip.app.start_world(world, None);
        trip.live(1.);
        let mut data = trip.scene().world.save();
        let pages = (0..mur_glitch_core::lore::PARTS).map(|part| {
            let page = mur_glitch_core::lore::Page::Letter { land: 0, part };
            page.number()
        });
        let pages = mur_glitch_core::godot::Variant::from_iter(pages);
        data.get_mut("tech").unwrap().set("read_chapters", pages);
        let data = mur_glitch_core::legacy_save::LegacySave { data };
        trip.scene().world = GameWorld::open(data, player).unwrap();
        trip.live(3.);
        keep(&mut trip, &format!("{label}_letter"));
    }
}

/// Прошёл главу — её последняя минута уже в альбоме, по снимку на главу. Прошёл ещё раз не лучше — второй такой же ни к
/// чему. А про журнал лента скажет, когда начнётся сама история: в главе он другой.
#[test]
fn a_chapter_leaves_one_picture() {
    use mur_glitch_core::campaign::Chapter;
    let mut trip = Trip::new("album-chapter", Device::Keys);
    for _ in 0..2 {
        trip.app.begin_flight(Chapter::Postcard);
        trip.live(0.5);
        assert!(trip.scene().world.moments().is_empty());
        trip.finish();
        trip.live(0.5);
        assert!(trip.scene().has_finale());
        assert_eq!(told(&mut trip), 0);
    }
    let first = "Глава 1. Огонёк на скатерти";
    let words: Vec<_> = pages(&mut trip)
        .into_iter()
        .map(|(words, _)| words)
        .collect();
    assert_eq!(words, [first]);
    assert_eq!(trip.app.album.borrow_mut().snap(0).unwrap().seed, None);

    let album = trip.app.album.clone();
    let mut trip = fresh_yard("album-after", Device::Keys);
    trip.app.album = album.clone();
    trip.scene().album = album;
    name_the_grove(&mut trip);
    trip.live(5.);
    assert_eq!((pages(&mut trip).len(), told(&mut trip)), (2, 1));
}
