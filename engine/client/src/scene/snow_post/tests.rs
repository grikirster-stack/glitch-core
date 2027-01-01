//! Почта Снега глазами игрока: дом и котики видны, сценка идёт по E и по касанию облачка, а слова переведены.
use super::*;
use crate::{
    scene::{pages::tests::poke, Trip},
    screen::Device,
    tr::Lang,
    worlds, Action,
};
use mur_glitch_core::{
    campaign::Chapter,
    canvas::Draw,
    snow_post::{skit, Line, Skit},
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

/// Каждая реплика переведена, и ни в одном переводе не осталось русских букв.
#[test]
fn every_line_speaks_every_language() {
    let words = Skit::all().flat_map(skit).map(|line| line.words);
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
