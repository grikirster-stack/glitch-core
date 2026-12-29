//! Котёнок звезды глазами игрока: буква E и плашка, облачко, круги стука сквозь землю и глаза в темноте.
use super::*;
use crate::{scene::Trip, screen::Device, worlds, Action};
use mur_glitch_core::{
    afar::{temper, Name, ROUND},
    body::center,
    canvas::Draw,
    catalog::Tile,
    godot::Variant,
    hero::Keys,
    legacy_save::LegacySave,
    paws::Hands,
    terrain::Biome,
    world::{GameWorld, Input, KnockStage, Player},
    worldgen::Cell,
};

const EVERYWHERE: Rect = Rect::new(-1e5, -1e5, 2e5, 2e5);
const HOME: i64 = 31337;

/// Звезда, на которую котолёт только что сел. Живёт на ней котёнок такого нрава.
pub(in crate::scene) fn landed(name: Name, wanted: Temper, player: Player) -> GameWorld {
    let mut world = GameWorld::new(HOME, Biome::Meadow, player);
    world.knock.stage = KnockStage::Done;
    let number = (0..ROUND).find(|&i| temper(HOME, i) == wanted).unwrap();
    world.befriend_star(name);
    let Cell { x, y } = world.land.camp;
    let pad = x + 30;
    for x in pad - 2..=pad + 2 {
        (0..=y).for_each(|y| world.set_tile(x, y, Tile::AIR.0));
        world.set_tile(x, y + 1, Tile::STONE.0);
    }
    let mut data = world.save();
    let afar = data.get_mut("game").unwrap().get_mut("afar").unwrap();
    afar.set("phase", 3);
    afar.set("friends", (0..number as i64).collect::<Variant>());
    let voyage = data.get_mut("voyage").unwrap();
    voyage.set("rocket_cell", Cell { x: pad, y });
    voyage.set("rocket_build", 1.);
    voyage.set("fuel", 1.);
    let port = format!("star/{}", name.number());
    voyage.set("loaded_for", port.as_str());
    voyage.set("target", port.as_str());
    let mut world = GameWorld::open(LegacySave { data }, player).unwrap();
    let press = |world: &mut GameWorld, at: Vec2| {
        world.hero.teleport(at);
        let hands = Hands {
            at,
            ..Hands::default()
        };
        world.play(Input {
            hands,
            touch: true,
            ..Input::default()
        });
        world.play(Input::default());
    };
    press(&mut world, center((pad, y)));
    let corner = world.room().expect("котик в кабине").corner;
    press(&mut world, corner.offset(168., -11.));
    assert!(world.voyage.countdown.is_some(), "красная кнопка нажата");
    for _ in 0..990 {
        world.hero.hp = world.traits.max_hp;
        world.play(Input::default());
    }
    assert_eq!(world.star_name(), Some(name), "котолёт сел");
    // Всё, что говорили в пути, уже прочитали.
    world.said.clear();
    world.voyage.events.clear();
    world.ear.cues.clear();
    world
}

pub(in crate::scene) fn star() -> Name {
    Name::new([4, 3, 0]).unwrap()
}

/// Котик стоит рядом с котёнком звезды.
pub(in crate::scene) fn visit(name: &str, home: Device, code: &str, wanted: Temper) -> Trip {
    let mut trip = Trip::new(name, home);
    trip.app.profile.language = code.into();
    let player = worlds::player(&trip.app.profile, home);
    let mut world = landed(star(), wanted, player);
    let at = world.pal.as_ref().unwrap().at;
    world.hero.teleport(at.offset(-9., -13.));
    if wanted == Temper::Climber {
        // Падает сверху, и с зажатым «вверх» лапы цепляются за площадку когтеточки.
        world.hero.teleport(at.offset(-9., -40.));
        for i in 0..120 {
            let keys = Keys {
                up: i > 12 && world.hero.ledge.is_none(),
                ..Keys::default()
            };
            world.play(Input {
                keys,
                ..Input::default()
            });
        }
        assert!(world.hero.ledge.is_some(), "котик наверху");
    }
    trip.app.start_world(world, None);
    trip.live(0.4);
    trip
}

fn bubbles(scene: &Scene) -> Vec<Draw> {
    let mut sketch = Canvas::default();
    scene.draw_pal_speech(&mut sketch, EVERYWHERE);
    sketch.list
}

fn lights(scene: &Scene) -> usize {
    let mut shine = Canvas::default();
    scene.draw_pal_lights(&mut shine, EVERYWHERE);
    shine.list.len()
}

fn is_drawn(scene: &Scene) -> bool {
    let mut sketch = Canvas::default();
    scene.draw_pal(&mut sketch, EVERYWHERE);
    !sketch.list.is_empty()
}

#[test]
fn a_plate_says_what_the_key_does() {
    for (wanted, plate) in [
        (Temper::Digger, "E - познакомиться"),
        (Temper::Climber, "E - познакомиться"),
        (Temper::Sweet, "E - угостить"),
        (Temper::Homebody, "E - поговорить"),
        (Temper::Singer, "E - спеть имя"),
        (Temper::Silent, "E - поговорить"),
    ] {
        let mut trip = visit(&format!("pal-{wanted:?}"), Device::Keys, "ru", wanted);
        let scene = trip.scene();
        let (words, is_button) = scene.plate_words().expect("котёнок рядом");
        assert_eq!(words, [plate], "{wanted:?}");
        assert!(is_button, "на телефоне плашка — кнопка");
        assert_eq!(scene.marked().unwrap().0.deed, Deed::Pal);
    }
}

/// Нажали E — подружились, а облачко с первой радостью висит над ним и его не закрывает.
#[test]
fn the_key_makes_friends_and_he_speaks_above_his_head() {
    for home in [Device::Keys, Device::Touch] {
        let mut trip = visit(&format!("pal-{home:?}"), home, "ru", Temper::Digger);
        let scene = trip.scene();
        let speech = scene.world.pal.as_ref().unwrap().speech().unwrap();
        assert_eq!(speech.text, Temper::Digger.plea(), "услышал и позвал сам");
        trip.live(0.4);
        trip.press(Action::Use);
        trip.live(0.1);
        let scene = trip.scene();
        let pal = scene.world.pal.as_ref().unwrap();
        assert!(pal.is_friend);
        assert_eq!(pal.speech().unwrap().text, Temper::Digger.joy());
        let at = pal.at;
        let [Draw::Rect(edge, _), ..] = bubbles(scene)[..] else {
            panic!("облачко есть");
        };
        assert!(edge.x < at.x && at.x < edge.right() && edge.bottom() < at.y - 12.);
        assert!(is_drawn(scene));
        // Дальше E листает облачка.
        trip.live(0.5);
        trip.press(Action::Use);
        trip.live(0.1);
        let pal = trip.scene().world.pal.as_ref().unwrap();
        assert_ne!(pal.speech().unwrap().text, Temper::Digger.joy());
    }
}

/// Стук светится сквозь землю и туман, а сам котёнок — только там, где уже видно.
#[test]
fn rings_shine_through_the_fog() {
    let mut trip = visit("pal-fog", Device::Keys, "ru", Temper::Digger);
    let scene = trip.scene();
    scene.world.pal.as_mut().unwrap().struck = 0.3;
    let near = lights(scene);
    scene.world.explored.fill(0);
    let far = lights(scene);
    assert!(near > far && far > 0, "{near} и {far}");
    scene.world.pal.as_mut().unwrap().struck = 5.;
    assert_eq!(lights(scene), 0, "не стучит — и не светится");
    scene.world.hero.indoors = true;
    assert!(
        !is_drawn(scene) && bubbles(scene).is_empty(),
        "из кабины его не видно"
    );
}

/// У молчуна видно одни глаза, пока рядом не посветили.
#[test]
fn a_silent_one_is_only_eyes_until_there_is_light() {
    let mut trip = visit("pal-eyes", Device::Keys, "ru", Temper::Silent);
    let scene = trip.scene();
    assert!(!is_drawn(scene) && lights(scene) > 0);
    assert!(scene.portrait(scene.world.pal.as_ref().unwrap()).hides());
    scene.world.pal.as_mut().unwrap().is_friend = true;
    assert!(is_drawn(scene));
}

/// Кадры для глаз человека: `MUR_FRAMES=папка cargo test pal_frames -- --ignored`.
#[test]
#[ignore = "пишет кадры на диск для глаз человека"]
fn pal_frames() {
    let folder = std::path::PathBuf::from(std::env::var("MUR_FRAMES").expect("MUR_FRAMES"));
    std::fs::create_dir_all(&folder).unwrap();
    for (home, code) in [(Device::Keys, "ru"), (Device::Touch, "ru")] {
        for wanted in Temper::ALL {
            let mut trip = visit(
                &format!("pal-frames-{home:?}-{wanted:?}"),
                home,
                code,
                wanted,
            );
            let save = |trip: &mut Trip, name: &str| {
                let (wide, tall) = trip.app.frame.size;
                let mut pixels = vec![0u32; (wide * tall) as usize];
                trip.app.render(&mut pixels);
                let bytes: Vec<u8> = pixels.iter().flat_map(|dot| dot.to_le_bytes()).collect();
                let file = format!("{home:?}-{wanted:?}-{name}-{wide}x{tall}.bgra");
                std::fs::write(folder.join(file), bytes).unwrap();
            };
            trip.live(0.6);
            save(&mut trip, "01-meets");
            trip.press(Action::Use);
            trip.live(0.6);
            save(&mut trip, "02-key");
            trip.scene().world.pal.as_mut().unwrap().is_friend = true;
            trip.live(0.6);
            save(&mut trip, "03-friend");
        }
    }
}
