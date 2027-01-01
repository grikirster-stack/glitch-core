//! Почта Снега глазами игрока: дом и котики видны, сценка идёт по E и по касанию облачка, а слова переведены.
use super::*;
use crate::{
    scene::{pages::tests::poke, Trip},
    screen::Device,
    tr::Lang,
    worlds, Action,
};
use mur_glitch_core::{
    body::cell_of,
    campaign::Chapter,
    canvas::Draw,
    catalog::{Rgba, Tile},
    snow_post::{skit, Line, Skit, MAIL},
    terrain::Biome,
    world::GameWorld,
};

const EVERYWHERE: Rect = Rect::new(-1e5, -1e5, 2e5, 2e5);
const LANGUAGES: [&str; 5] = ["en", "es", "pt", "id", "tr"];

/// Котик прилетел в Снег и подошёл к этому котику. `stars` — сколько звёзд у него за пятую главу.
fn visit(name: &str, home: Device, code: &str, who: Voice, stars: u8) -> Trip {
    let mut trip = Trip::new(name, home);
    trip.app.profile.language = code.into();
    let player = worlds::player(&trip.app.profile, home);
    let mut world = GameWorld::new(31337, Biome::Snow, player);
    world.clock.time = 0.4;
    world.laurels[Chapter::Snow as usize] = stars;
    world.step();
    let at = world.post.site.expect("почта стоит").seat(who);
    world
        .hero
        .teleport(at.offset(if who == Voice::Iva { -18. } else { 12. }, -1.));
    trip.app.start_world(world, None);
    trip.scene().world.laurels[Chapter::Snow as usize] = stars;
    trip.live(0.7);
    trip
}

fn line(trip: &mut Trip) -> Option<Line> {
    trip.scene().world.post.line().map(|(line, _)| *line)
}

fn count(draw: impl FnOnce(&mut Canvas)) -> usize {
    let mut sketch = Canvas::default();
    draw(&mut sketch);
    sketch.list.len()
}

#[test]
fn the_talk_starts_by_itself_and_the_key_goes_on() {
    for home in [Device::Keys, Device::Touch] {
        let mut trip = visit(&format!("post-{home:?}"), home, "ru", Voice::Iva, 3);
        let reunion = skit(Skit::Reunion);
        assert_eq!(line(&mut trip).unwrap().words, reunion[0].words, "узнали");
        assert!(trip.said("почта Снега"));
        let scene = trip.scene();
        let (plate, is_button) = scene.plate_words().unwrap();
        assert_eq!(plate, ["Ива и Тиша. E - поговорить"]);
        assert!(is_button, "на телефоне плашка — кнопка");
        assert_eq!(scene.marked().unwrap().0.deed, Deed::Post);
        trip.press(Action::Use);
        trip.live(0.6);
        assert_eq!(line(&mut trip).unwrap().words, reunion[1].words);
        // Облачко стоит над Ивой, и Тишу за ним видно.
        let scene = trip.scene();
        let site = scene.world.post.site.unwrap();
        let mut sketch = Canvas::default();
        scene.draw_post_speech(&mut sketch, scene.frame());
        let [Draw::Rect(edge, _), ..] = sketch.list[..] else {
            panic!("облачко есть");
        };
        let (iva, tisha) = (site.seat(Voice::Iva), site.seat(Voice::Tisha));
        assert!(edge.x < iva.x && iva.x < edge.right() && edge.bottom() < iva.y);
        assert!(edge.right() < tisha.x, "{edge:?}");
        // Читают облачко — его и касаются.
        poke(&mut trip);
        assert_eq!(line(&mut trip).unwrap().words, reunion[2].words);
    }
}

/// Дом рисуется за клетками, а котики — перед ним. Из комнаты почты не видно.
#[test]
fn the_house_is_behind_and_the_cats_are_in_front() {
    let mut trip = visit("post-house", Device::Keys, "ru", Voice::Tisha, 0);
    let scene = trip.scene();
    let house = count(|sketch| scene.draw_post_house(sketch, EVERYWHERE));
    let porch = count(|sketch| scene.draw_post(sketch, EVERYWHERE));
    assert!(house > 20 && porch > 20, "{house} {porch}");
    scene.world.hero.indoors = true;
    assert_eq!(count(|sketch| scene.draw_post_house(sketch, EVERYWHERE)), 0);
    assert_eq!(count(|sketch| scene.draw_post(sketch, EVERYWHERE)), 0);
    assert!(scene.post_bubble(EVERYWHERE).is_none());
}

/// Ночью дом темнеет, а его окна греют, как днём. Заслонили окно досками — света за ними нет.
#[test]
fn the_windows_are_warm_at_night() {
    let mut trip = visit("post-night", Device::Keys, "ru", Voice::Tisha, 0);
    let scene = trip.scene();
    let mut panes = Canvas::default();
    scene.draw_post_windows(&mut panes, EVERYWHERE, 0.);
    let glass = Rgba::opaque(0xffcf6e);
    let window = panes.list.iter().find_map(|draw| match draw {
        Draw::Rect(rect, color) if *color == glass => Some(*rect),
        _ => None,
    });
    let window = window.expect("стекло есть");
    // Насколько ярок кусочек кадра на стольких точках вправо от края окна.
    let bright = |scene: &mut Scene, time: f64, aside: f32| {
        scene.world.clock.time = time;
        let dots = scene.shot();
        let (left, top) = scene.corner();
        let (x, y) = ((window.x + aside) as i32 - left, window.y as i32 + 3 - top);
        let spots = (0..25).map(|i| (y + i / 5) * scene.shape.size.0 + x + i % 5);
        let lights = spots.map(|spot| {
            let [_, red, green, _] = dots[spot as usize].to_be_bytes();
            u32::from(red) + u32::from(green)
        });
        lights.sum::<u32>() / 50
    };
    let (noon, night) = (0.5, 0.9);
    for time in [noon, night] {
        assert!(bright(scene, time, 3.) > 180, "{time}");
    }
    assert!(bright(scene, night, -14.) < 70, "стена ночью темнеет");
    let (x, y) = cell_of(Vec2::new(window.x.into(), window.y.into()));
    for (x, y) in (0..4).map(|i| (x + i % 2, y + i / 2)) {
        scene.world.set_tile(x, y, Tile::PLANKS.0);
    }
    assert!(bright(scene, night, 3.) < 100, "за досками окна не видно");
}

/// Над Ивой прыгает голубой конверт, и плашка зовёт взять письмо. Взяли — конверт стоит над тем, кому оно, вместо метки о
/// задании, и E отдаёт письмо.
#[test]
fn a_blue_envelope_goes_from_iva_to_the_village() {
    let mut trip = visit("post-mail", Device::Keys, "ru", Voice::Iva, 3);
    let over_iva = |scene: &Scene| count(|sketch| scene.draw_mail(sketch, EVERYWHERE));
    let over_cat = |scene: &Scene| count(|sketch| scene.draw_addressee(sketch, EVERYWHERE));
    assert_eq!(over_iva(trip.scene()), 0, "сперва встреча");
    let waits = |scene: &Scene| scene.world.post_has_mail() && scene.world.post.line().is_none();
    for _ in 0..120 {
        if waits(trip.scene()) {
            break;
        }
        trip.live(0.5);
    }
    let scene = trip.scene();
    assert!(over_iva(scene) > 0 && over_cat(scene) == 0);
    assert_eq!(
        scene.plate_words().unwrap().0,
        ["Ива и Тиша. E - взять письмо"]
    );
    trip.press(Action::Use);
    trip.live(0.1);
    assert_eq!(over_iva(trip.scene()), 0, "облачку конверт не мешает");
    for _ in 0..40 {
        if trip.scene().world.mail_to().is_some() {
            break;
        }
        trip.live(0.5);
    }
    let scene = trip.scene();
    let to = scene.world.mail_to().expect("письмо взяли");
    assert!(over_iva(scene) == 0 && over_cat(scene) > 0);
    let at = scene.world.villagers[to].body.at;
    scene.world.hero.teleport(at.offset(12., -1.));
    trip.live(0.1);
    let scene = trip.scene();
    let plate = scene.plate_words().unwrap().0.join(" ");
    assert_eq!(plate, "Бабушка Мурлыка. E - отдать письмо");
    trip.press(Action::Use);
    trip.live(0.2);
    let scene = trip.scene();
    assert!(scene.world.mail_to().is_none() && over_cat(scene) == 0);
    let speech = scene.world.villagers[to].body.speech.as_ref().unwrap();
    assert_eq!(speech.text, MAIL[0].words);
}

/// Голубой ящик у крыльца: E — и окно открытки, а почта попадает на снимок. Терминал рядом свою E не отдаёт.
#[test]
fn the_blue_box_takes_postcards() {
    for home in [Device::Keys, Device::Touch] {
        let mut trip = visit(&format!("post-box-{home:?}"), home, "ru", Voice::Iva, 3);
        let scene = trip.scene();
        let at = scene.world.post.site.unwrap().postbox();
        scene.world.hero.teleport(at.offset(4., -3.));
        trip.live(0.1);
        let scene = trip.scene();
        assert_eq!(scene.marked().unwrap().0.deed, Deed::Postbox);
        let plate = scene.plate_words().unwrap().0.join(" ");
        assert_eq!(plate, "Почтовый ящик. E - послать открытку");
        trip.press(Action::Use);
        trip.live(0.1);
        assert!(trip.scene().postcard.is_some());
        trip.scene().postcard = None;
        trip.scene().world.hero.teleport(at.offset(-26., -3.));
        trip.live(0.1);
        assert_eq!(trip.scene().marked().unwrap().0.deed, Deed::Read);
    }
}

/// Каждая реплика переведена, и ни в одном переводе не осталось русских букв.
#[test]
fn every_line_speaks_every_language() {
    let words = Skit::all().flat_map(skit).map(|line| line.words);
    let words = words.chain(MAIL.iter().map(|mail| mail.words));
    for key in words.chain([NAMES, IVA_NAME, TISHA_NAME]) {
        for code in LANGUAGES {
            let shown = Lang::from_code(code).text(key);
            let is_russian =
                |letter: char| ('а'..='я').contains(&letter.to_lowercase().next().unwrap());
            assert!(!shown.chars().any(is_russian), "{code}: {key}");
        }
    }
}

/// На каждом языке облачко любой реплики помещается в кадр телефона, а котика, который говорит, не закрывает.
#[test]
fn every_bubble_fits_the_phone() {
    for code in ["ru"].into_iter().chain(LANGUAGES) {
        let mut trip = visit(
            &format!("post-fit-{code}"),
            Device::Touch,
            code,
            Voice::Iva,
            3,
        );
        for _ in 0..14 {
            trip.press(Action::Use);
            trip.live(0.5);
            let scene = trip.scene();
            let frame = scene.frame();
            let Some((feet, bubble, room)) = scene.post_bubble(frame) else {
                continue;
            };
            let place = bubble.place(feet, room);
            assert!(
                place.y >= frame.y && place.x >= frame.x,
                "{code}: {place:?}"
            );
            assert!(place.right() <= frame.right(), "{code}: {place:?}");
            assert!(place.bottom() <= feet.y - 12., "{code}: {place:?}");
        }
    }
}
