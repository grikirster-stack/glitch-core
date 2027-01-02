//! Стук у Большого дерева глазами игрока: что качается, что светится и что написано на плашке.
use super::*;
use crate::{
    scene::{
        tests::{
            language::{is_russian, LANGUAGES},
            proof::keep,
        },
        Trip,
    },
    screen::Device,
    text,
    tr::Lang,
    worlds, Action,
};
use mur_glitch_core::{
    afar::Name,
    body::{cell_of, center},
    canvas::{Draw, Rect},
    catalog::{
        balance::{DYNAMITE_RADIUS, NIGHT_END},
        Item,
    },
    echo::song::{Shape, Song, SCALE},
    godot::Variant,
    inventory::Stack,
    legacy_save::LegacySave,
    terrain::Biome,
    world::{GameWorld, KnockStage},
    worldgen::Cell,
};

mod kitten;

const EVERYWHERE: Rect = Rect::new(-1e5, -1e5, 2e5, 2e5);
const DUSK: f64 = 0.66;
const DAY: f64 = 0.4;
/// Столько клеток от лагеря: колокольчика оттуда не видно.
const FAR: i32 = 130;

/// Новый мир, и котик стоит у колокольчика двора.
fn yard_at(time: f64, name: &str, home: Device) -> Trip {
    let mut trip = Trip::new(name, home);
    let player = worlds::player(&trip.app.profile, home);
    let mut world = GameWorld::new(31337, Biome::Meadow, player);
    let bell = yard::bell_center(world.land.camp);
    world.hero.teleport(bell.offset(0., -3.));
    world.clock.time = time;
    trip.app.start_world(world, None);
    trip
}

/// Уйти далеко от двора и дождаться там стука.
fn go_far(trip: &mut Trip) {
    let world = &mut trip.scene().world;
    let x = world.land.camp.x - FAR;
    let ground = f64::from(world.land.surface[x as usize]) * 16.;
    let grass = Vec2::new(f64::from(x * 16 + 8), ground - 11.);
    world.hero.teleport(grass);
    trip.live(6.);
}

fn plate(trip: &mut Trip) -> (String, bool) {
    let (lines, is_button) = trip.scene().plate_words().expect("котик у колокольчика");
    (lines.join(" "), is_button)
}

/// Из скольких пятен свет стука.
fn light(scene: &Scene) -> usize {
    let mut shine = Canvas::default();
    scene.draw_knock(&mut shine);
    shine.list.len()
}

#[test]
fn at_dusk_the_bell_swings_by_itself_and_light_pushes_from_below() {
    let mut trip = yard_at(DUSK, "knock-call", Device::Keys);
    assert_eq!(trip.scene().sights.street.swing.remaining(), 0.);
    trip.live(0.7);
    let scene = trip.scene();
    assert_eq!(scene.world.knock.stage, KnockStage::Called);
    assert!(scene.sights.street.swing.remaining() > 0.);
    let bright = light(scene);
    scene.less_glitch = true;
    let calm = light(scene);
    assert!(calm > 0 && calm < bright, "{calm} из {bright}");
    trip.live(4.);
    assert_eq!(light(trip.scene()), 0);
}

/// Телефон вздрагивает в такт: два коротких и длинный, похожий на мурлыканье. Без «Вибрации» он лежит спокойно.
#[test]
fn the_knock_is_felt_in_the_hands() {
    for is_on in [true, false] {
        let mut trip = yard_at(DUSK, &format!("knock-buzz-{is_on}"), Device::Touch);
        trip.app.profile.vibration = is_on;
        let mut felt = Vec::new();
        for _ in 0..80 {
            trip.live(0.05);
            felt.extend(trip.app.asks_buzz().map(|pulses| pulses.len()));
        }
        assert_eq!(trip.scene().world.knock.stage, KnockStage::Called);
        if is_on {
            assert_eq!(felt[..2], [1, 1]);
            assert!(felt[2] > 20 && felt.len() == 3, "{felt:?}");
        } else {
            assert_eq!(felt, [0; 0]);
        }
    }
}

#[test]
fn the_plate_tells_what_the_bell_waits_for() {
    for home in [Device::Keys, Device::Touch] {
        let mut trip = yard_at(DUSK, &format!("knock-plate-{home:?}"), home);
        trip.live(0.3);
        assert_eq!(plate(&mut trip), ("Тс-с… слушай!".into(), false));
        trip.live(4.);
        // Вишня в лапе ответу не мешает: съесть её можно и потом.
        trip.scene().world.bag.slots[0] = Stack::new(Item::CHERRY, 3);
        let answer = ("E - ответить на стук".to_owned(), true);
        assert_eq!(plate(&mut trip), answer);
        trip.press(Action::Use);
        assert_eq!(trip.scene().world.knock.stage, KnockStage::Answered);
        let more = "E - стучи ещё, в любом ритме!";
        assert_eq!(plate(&mut trip), (more.into(), true));
        assert!(trip.scene().sights.street.swing.remaining() > 0.);
        trip.live(1.2);
        assert_eq!(plate(&mut trip).0, "Тс-с… слушай!");
        trip.live(6.);
        assert!(trip.said("Тебя услышали!"));
        // Вечером повторят любой ритм, а днём колокольчик просто звонит.
        let hand = std::mem::take(&mut trip.scene().world.bag.slots[0]);
        assert_eq!(hand.count, 3);
        assert_eq!(plate(&mut trip).0, "E - позвонить: снизу повторят");
        trip.scene().world.clock.time = DAY;
        trip.live(0.1);
        assert_eq!(plate(&mut trip).0, "E - позвонить в колокольчик");
    }
}

/// Просили читать вслух: первый вечер понятен и тому, кто не читает. Пушка рядом слышно из облачка, строкой его не
/// повторяют.
#[test]
fn the_first_evening_is_read_aloud() {
    let mut trip = yard_at(DUSK, "knock-aloud", Device::Keys);
    trip.read_aloud();
    let hear = |trip: &mut Trip| {
        let words = trip.listen().into_iter().map(|speech| speech.text);
        words.collect::<Vec<_>>()
    };
    let has =
        |heard: &[String], words: &str| heard.iter().filter(|line| line.contains(words)).count();
    let call = hear(&mut trip);
    assert_eq!(has(&call, "Колокольчик у Большого дерева зазвонил сам"), 1);
    assert_eq!(has(&call, "Это не я звонил, честно!"), 1, "{call:?}");
    trip.live(2.);
    trip.press(Action::Use);
    trip.live(7.);
    let answer = hear(&mut trip);
    assert_eq!(has(&answer, "Тебя услышали!"), 1, "{answer:?}");
}

/// До колокольчика полмира, а в ответ стучат рядом, прямо по светящейся земле.
#[test]
fn far_from_the_yard_a_paw_knocks_where_the_ground_glows() {
    for home in [Device::Keys, Device::Touch] {
        let mut trip = yard_at(DUSK, &format!("knock-far-{home:?}"), home);
        go_far(&mut trip);
        assert!(trip.said("Постучи лапой там, где светится земля"));
        let scene = trip.scene();
        let spot = scene.world.knock_spot().expect("место рядом");
        assert!(light(scene) > 0);
        // Вода в лапе ответу не мешает: вылить её можно и потом.
        scene.world.bag.slots[0] = Stack::new(Item::BUCKET_WATER, 1);
        assert_eq!(plate(&mut trip), ("E - постучать в ответ".into(), true));
        if home == Device::Touch {
            // С пустой лапой хватит и тапа по самой земле.
            let hand = std::mem::take(&mut trip.scene().world.bag.slots[0]);
            let (left, top) = trip.scene().corner();
            let at = center((spot.x, spot.y)).offset(0., 6.);
            for is_down in [true, false] {
                let (x, y) = (at.x() as i32 - left, at.y() as i32 - top);
                trip.app.pointer(0, x, y, is_down);
                trip.live(0.1);
            }
            trip.scene().world.bag.slots[0] = hand;
        } else {
            trip.press(Action::Use);
        }
        assert_eq!(trip.scene().world.knock.stage, KnockStage::Answered);
        let more = "E - стучи ещё, в любом ритме!";
        assert_eq!(plate(&mut trip), (more.into(), true));
        assert_eq!(trip.scene().sights.street.swing.remaining(), 0.);
        trip.live(8.);
        assert!(trip.said("Тебя услышали!"));

        // Ответил — и вещь в лапе говорит первой, а место горит до рассвета.
        assert!(plate(&mut trip).0.ends_with("вылить воду"));
        trip.scene().world.bag.slots[0] = Stack::EMPTY;
        let again = "E - постучать: снизу повторят";
        assert_eq!(plate(&mut trip), (again.into(), true));
        trip.scene().world.clock.time = NIGHT_END;
        trip.live(1.);
        let scene = trip.scene();
        assert_eq!((light(scene), scene.knock_words()), (0, None));
    }
}

/// Игру начали в другом краю: под лапами толкается свет, в ответ стучат прямо по земле, а утром там же лежит росток. И
/// всё это сказано на языке игрока.
#[test]
fn another_land_knocks_from_the_ground_and_leaves_the_gift_there() {
    let mut wrong = Vec::new();
    for home in [Device::Keys, Device::Touch] {
        for code in ["ru"].into_iter().chain(LANGUAGES) {
            let name = format!("knock-bones-{code}-{home:?}");
            let mut trip = Trip::new(&name, home);
            let player = worlds::player(&trip.app.profile, home);
            let mut world = GameWorld::new(31337, Biome::Bones, player);
            world.clock.time = DUSK;
            trip.app.start_world(world, None);
            trip.app.profile.language = code.into();
            trip.scene().lang = Lang::from_code(code);
            let mut look = |trip: &mut Trip, step: &str| {
                let size @ (wide, tall) = trip.app.frame.size;
                let mut dots = vec![0; (wide * tall) as usize];
                let labels = text::labels(|| trip.app.render(&mut dots));
                keep(&format!("{name}-{step}"), &dots, size);
                let left = labels.iter().filter(|label| is_russian(&label.words));
                let left = left.filter(|_| code != "ru");
                wrong.extend(left.map(|label| format!("{code}, {step}: «{}»", label.words)));
            };
            trip.live(1.);
            assert!(light(trip.scene()) > 0);
            look(&mut trip, "call");
            trip.live(5.);
            let says = |trip: &mut Trip, words: &str| code != "ru" || trip.said(words);
            assert!(says(&mut trip, "Под лапами кто-то стучит"));
            assert!(says(&mut trip, "Постучи лапой там, где светится земля"));
            let answer = ("E - постучать в ответ".to_owned(), true);
            assert_eq!(plate(&mut trip), answer);
            look(&mut trip, "spot");
            trip.press(Action::Use);
            trip.live(8.);
            assert!(says(&mut trip, "Тебя услышали!"));
            assert!(says(&mut trip, "Про этот стук написано в дневнике"));
            look(&mut trip, "reply");

            trip.scene().world.clock.time = NIGHT_END - 0.0001;
            trip.live(1.);
            assert!(says(&mut trip, "Там, где вчера стучали, что-то светится"));
            let gift = ("E - взять подарок снизу".to_owned(), true);
            assert_eq!(plate(&mut trip), gift);
            let mut sketch = Canvas::default();
            let scene = trip.scene();
            scene.draw_knock_gift(&mut sketch, Thing::Bell.layer());
            assert!(!sketch.list.is_empty());
            look(&mut trip, "gift");
            trip.press(Action::Use);
            let world = &trip.scene().world;
            assert_eq!(world.knock.stage, KnockStage::Done);
            assert_eq!(world.bag.count_of(Item::LIGHT_BUD), 1);
            assert!(says(&mut trip, "А громче всего стучат у Большого дерева"));
            look(&mut trip, "taken");
        }
    }
    wrong.dedup();
    assert!(wrong.is_empty(), "\n{}", wrong.join("\n"));
}

/// На рассвете мир записывается сам. Дневник, который котик читает, при этом не закрывается, а стопка под курсором
/// остаётся в лапе: в рюкзак она ложится только в файле.
#[test]
fn the_dawn_closes_no_window() {
    let mut trip = yard_at(DAY, "dawn-window", Device::Keys);
    (trip.app.file, trip.app.first_write) = (trip.app.worlds.join("dawn.mgw"), true);
    let dawn = |trip: &mut Trip| {
        let scene = trip.scene();
        (scene.touched, scene.world.clock.time) = (true, NIGHT_END - 0.0001);
        trip.live(0.5);
        let player = worlds::player(&trip.app.profile, Device::Keys);
        let saved = worlds::open(&trip.app.file, player).unwrap();
        assert_eq!(saved.clock.day, trip.scene().world.clock.day);
        saved
    };
    trip.scene().open_journal();
    dawn(&mut trip);
    let scene = trip.scene();
    assert!(scene.journal.is_some());

    scene.close_window();
    scene.open_window(None);
    let held = Stack::new(Item::CRYSTAL, 7);
    scene.world.hand = held;
    let saved = dawn(&mut trip);
    let scene = trip.scene();
    assert!(scene.has_window() && scene.world.hand == held);
    assert_eq!(scene.world.bag.count_of(held.item), 0);
    assert_eq!(saved.bag.count_of(held.item), held.count);
}

/// Динамит — тоже ответ на стук: отгремело — и под лапами толкается свет, а в ленте написано, кто повторил «бум».
#[test]
fn a_boom_is_answered_under_the_paws() {
    let mut trip = yard_at(DUSK, "knock-boom", Device::Keys);
    trip.live(4.);
    let scene = trip.scene();
    let (x, y) = cell_of(scene.world.hero.position);
    assert_eq!(light(scene), 0);
    let below = Cell { x, y: y + 9 };
    scene.world.detonate(below, DYNAMITE_RADIUS, 0);
    trip.live(1.);
    assert_eq!(light(trip.scene()), 0, "ждут, пока отгремит");
    trip.live(1.2);
    assert!(light(trip.scene()) > 0);
    trip.live(5.);
    assert!(trip.said("Снизу повторили твой «бум»"));
    assert_eq!(trip.scene().world.knock.stage, KnockStage::Answered);
}

#[test]
fn a_light_bud_glows_under_the_bell_until_a_paw_takes_it() {
    let mut trip = yard_at(DAY, "knock-gift", Device::Keys);
    let drawn = |trip: &mut Trip| {
        let mut sketch = Canvas::default();
        let scene = trip.scene();
        scene.draw_street(&mut sketch, Thing::Bell.layer(), EVERYWHERE);
        sketch.list.len()
    };
    trip.live(0.1);
    let empty = drawn(&mut trip);
    trip.scene().world.knock.stage = KnockStage::Gift;
    assert!(drawn(&mut trip) > empty);
    assert_eq!(plate(&mut trip).0, "E - взять подарок снизу");
    trip.press(Action::Use);
    let world = &trip.scene().world;
    assert_eq!(world.knock.stage, KnockStage::Done);
    assert_eq!(world.bag.count_of(Item::LIGHT_BUD), 1);
    assert_eq!(drawn(&mut trip), empty);
    assert!(trip.said("Подарок снизу"));
}

#[test]
fn an_envelope_leads_to_the_diary_and_then_to_every_terminal() {
    let mut trip = yard_at(DUSK, "knock-diary", Device::Keys);
    let envelopes = |trip: &mut Trip| {
        let mut sketch = Canvas::default();
        trip.scene().draw_letters(&mut sketch, EVERYWHERE);
        // Край, бумага, пять пар точек клапана и печать.
        assert_eq!(sketch.list.len() % 13, 0);
        sketch.list.len() / 13
    };
    assert_eq!(envelopes(&mut trip), 0);
    trip.live(0.1);
    assert_eq!(envelopes(&mut trip), 1);
    let world = &mut trip.scene().world;
    let desk = world.diary_terminal().expect("терминал у лагеря");
    world.hero.teleport(center((desk.x, desk.y)));
    trip.app.key(Action::Use, true);
    trip.live(3.);
    trip.app.key(Action::Use, false);
    assert!(trip.scene().world.diary_terminal().is_none());
    let left = trip.scene().world.land.terminals.len();
    assert!(left > 0);
    assert_eq!(envelopes(&mut trip), left);
}

#[test]
fn nobody_at_the_game_and_the_knock_waits() {
    let mut trip = yard_at(DAY, "knock-idle", Device::Keys);
    trip.live(31.);
    trip.scene().world.clock.time = DUSK;
    trip.live(1.);
    assert_eq!(trip.scene().world.knock.stage, KnockStage::Quiet);
    trip.press(Action::Jump);
    trip.live(1.);
    assert_eq!(trip.scene().world.knock.stage, KnockStage::Called);
}

// ---------------------------------------------------------------- ЗВЁЗДЫ

/// Песня котёнка Мурры рассказана, и в новом мире растёт семечко: дальше стучат звёзды.
pub(in crate::scene) fn whole_song() -> Song {
    let mut song = Song::default();
    (song.color, song.beats) = (SCALE[0], 2);
    (song.awake, song.fallen) = (true, true);
    for (i, shape) in Shape::ALL.into_iter().enumerate().take(7).skip(1) {
        song.remember(shape);
        assert!(song.learn(shape, SCALE[i], &[SCALE[i], SCALE[0], SCALE[i]]));
    }
    assert!(song.plant(SCALE[2]));
    // Хор своё слово уже услышал: вечера свободны для звёзд.
    song.said.word = Name::numbered(0);
    song
}

pub(in crate::scene) fn star(number: i64) -> Name {
    Name::numbered(number * 47 % Name::COUNT).unwrap()
}

/// Двор, на дереве которого уже висят колокольчики стольких звёзд, а ещё один, если он есть, — в лапах.
pub(in crate::scene) fn starry_yard(
    name: &str,
    home: Device,
    friends: i64,
    held: Option<Name>,
) -> Trip {
    let mut trip = Trip::new(name, home);
    let player = worlds::player(&trip.app.profile, home);
    let mut world = GameWorld::new(31337, Biome::Meadow, player);
    world.knock.stage = KnockStage::Done;
    world.echo.song = whole_song();
    let mut data = world.save();
    let mut afar = Variant::Nil;
    afar.set("phase", if held.is_some() { 4 } else { 0 });
    afar.set("name", held.map_or(-1, Name::number));
    let numbers = (0..friends).map(|i| star(i).number());
    afar.set("friends", numbers.collect::<Variant>());
    data.get_mut("game").unwrap().set("afar", afar);
    let mut world = GameWorld::open(LegacySave { data }, player).unwrap();
    let bell = yard::bell_center(world.land.camp);
    world.hero.teleport(bell.offset(0., -3.));
    world.clock.time = DAY;
    trip.app.start_world(world, None);
    trip.live(0.2);
    trip
}

/// Какие колокольчики сейчас светятся от удара.
fn lit_bells(scene: &Scene) -> Vec<usize> {
    let bells = scene.world.star_bells();
    let mut shine = Canvas::default();
    scene.sights.street.chimes.shine(&mut shine, &bells);
    let is_lit = |at: Vec2| {
        shine.list.iter().any(
            |draw| matches!(draw, Draw::Glow(rect, _) if (rect.x + rect.w / 2. - at.x).abs() < 1.),
        )
    };
    (0..bells.len()).filter(|&i| is_lit(bells[i].at)).collect()
}

/// Вечером колокольчик двора звенит за новую звезду, а потом колокольчики друзей поют по одному, по порядку, и он уже
/// висит тихо.
#[test]
fn bells_of_friends_ring_one_by_one() {
    let mut trip = starry_yard("bells-ring", Device::Keys, 3, None);
    assert_eq!(trip.scene().world.star_bells().len(), 3);
    trip.scene().world.clock.time = DUSK;
    let mut order = Vec::new();
    for _ in 0..200 {
        trip.live(0.05);
        let scene = trip.scene();
        for bell in lit_bells(scene) {
            if order.last() != Some(&bell) {
                order.push(bell);
            }
        }
        if order.len() == 2 {
            assert_eq!(scene.sights.street.swing.remaining(), 0.);
        }
    }
    order.dedup();
    assert_eq!(order, [0, 1, 2]);
}

/// Привёз колокольчик домой: на ветке светится место, плашка зовёт повесить, а повесил — он висит и звенит.
#[test]
fn a_bell_from_a_star_is_hung_on_the_tree() {
    let mut trip = starry_yard("bells-hang", Device::Keys, 2, Some(star(2)));
    let bells = |trip: &mut Trip| {
        let bells = trip.scene().world.star_bells().into_iter();
        bells.map(|bell| bell.is_ghost).collect::<Vec<_>>()
    };
    assert_eq!(bells(&mut trip), [false, false, true]);
    assert_eq!(
        plate(&mut trip),
        ("E - повесить колокольчик звезды".into(), true)
    );
    trip.press(Action::Use);
    trip.live(0.1);
    assert_eq!(bells(&mut trip), [false; 3]);
    assert_eq!(lit_bells(trip.scene()), [2], "новый звенит первым");
    assert!(trip.said("висит на Большом дереве"));
}

/// Рассказанная сказка остаётся венком на стволе, а под кроной начинается новый хоровод.
#[test]
fn a_told_tale_becomes_a_wreath() {
    for (friends, wreaths, bells) in [(7, 0, 7), (8, 1, 1), (22, 3, 1)] {
        let name = format!("bells-wreath-{friends}");
        let mut trip = starry_yard(&name, Device::Keys, friends, None);
        let world = &trip.scene().world;
        assert_eq!(
            (world.star_wreaths().len(), world.star_bells().len()),
            (wreaths, bells),
            "{friends}"
        );
        for bell in world.star_bells() {
            assert!(bell.hook.y < bell.at.y - 16., "нитка спускается сверху");
        }
    }
}

/// Кадры для глаз человека: `MUR_FRAMES=папка cargo test bell_frames -- --ignored`.
#[test]
#[ignore = "пишет кадры на диск для глаз человека"]
fn bell_frames() {
    let folder = std::path::PathBuf::from(std::env::var("MUR_FRAMES").expect("MUR_FRAMES"));
    std::fs::create_dir_all(&folder).unwrap();
    for home in [Device::Keys, Device::Touch] {
        for (friends, held) in [(3, Some(star(3))), (7, None), (23, None)] {
            let name = format!("bell-frames-{home:?}-{friends}");
            let mut trip = starry_yard(&name, home, friends, held);
            let save = |trip: &mut Trip, name: &str| {
                let (wide, tall) = trip.app.frame.size;
                let mut pixels = vec![0u32; (wide * tall) as usize];
                trip.app.render(&mut pixels);
                let bytes: Vec<u8> = pixels.iter().flat_map(|dot| dot.to_le_bytes()).collect();
                let file = format!("{home:?}-{friends:02}-{name}-{wide}x{tall}.bgra");
                std::fs::write(folder.join(file), bytes).unwrap();
            };
            let camp = trip.scene().world.land.camp;
            let under = center((camp.x + 8, camp.y));
            trip.scene().world.hero.teleport(under.offset(0., -3.));
            trip.live(0.5);
            save(&mut trip, "01-day");
            trip.scene().world.clock.time = DUSK;
            trip.live(1.9);
            save(&mut trip, "02-dusk");
            trip.scene().world.clock.time = 0.86;
            trip.live(1.6);
            save(&mut trip, "03-night");
        }
    }
}

/// Мешок вернули снизу, для глаз человека.
/// `MUR_FRAMES=папка cargo test frames_of_the_sack -- --ignored`.
#[test]
#[ignore = "пишет кадры на диск для глаз человека"]
fn frames_of_the_sack() {
    use mur_glitch_core::{catalog::Tile, hero::Hurt, math::Vec2};
    let folder = std::path::PathBuf::from(std::env::var("MUR_FRAMES").expect("MUR_FRAMES"));
    std::fs::create_dir_all(&folder).unwrap();
    for (home, code, time) in [
        (Device::Keys, "ru", DAY),
        (Device::Keys, "ru", 0.64),
        (Device::Touch, "ru", DAY),
        (Device::Keys, "en", DAY),
    ] {
        let save = |trip: &mut Trip, name: &str| {
            let (wide, tall) = trip.app.frame.size;
            let mut pixels = vec![0u32; (wide * tall) as usize];
            trip.app.render(&mut pixels);
            let bytes: Vec<u8> = pixels.iter().flat_map(|dot| dot.to_le_bytes()).collect();
            let when = (time * 100.) as i32;
            let file = format!("{code}-{home:?}-{when}-{name}-{wide}x{tall}.bgra");
            std::fs::write(folder.join(file), bytes).unwrap();
        };
        let mut trip = Trip::new(&format!("sack-{home:?}-{code}-{time}"), home);
        trip.app.profile.language = code.into();
        let player = worlds::player(&trip.app.profile, home);
        let mut world = GameWorld::new(31337, Biome::Meadow, player);
        world.give_kit();
        world.knock.stage = KnockStage::Done;
        let x = world.land.camp.x - 60;
        let grass = i32::from(world.land.surface[x as usize]);
        world.hero.teleport(center((x, grass - 1)));
        world.clock.time = time;
        trip.app.start_world(world, None);
        trip.live(0.5);
        let _ = Tile::AIR;
        for round in 0..2 {
            let world = &mut trip.scene().world;
            world.hero.teleport(center((x, grass - 1)));
            world.bag.slots[0] = Stack::new(Item::COAL, 20);
            world.hero.invuln = 0.;
            assert!(world.hero.strike(500., Vec2::default(), Hurt::Fall));
            trip.live(3.1);
            if round == 0 {
                trip.live(1.);
                save(&mut trip, "1-card");
            }
        }
        for number in 0..16 {
            trip.live(0.15);
            save(&mut trip, &format!("2-sack-{number:02}"));
        }
        trip.live(1.5);
        save(&mut trip, "3-home");
    }
}
