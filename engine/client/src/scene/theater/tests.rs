//! Кукольный театр глазами игрока: вывеска, гости, облачка, плашка и туман.
use super::*;
use crate::{
    scene::{knock::tests::starry_yard, Trip},
    screen::Device,
    tr::Lang,
    Action,
};
use mur_glitch_core::{
    afar::{tales::tale, ROUND},
    catalog::balance::NIGHT_START,
    theater,
};

const EVERYWHERE: Rect = Rect::new(-1e5, -1e5, 2e5, 2e5);
const LANGUAGES: [&str; 6] = ["ru", "en", "es", "pt", "id", "tr"];
/// Столько точек от мачты до места рядом с Киром.
const BESIDE: f64 = 44.;

/// Двор в день премьеры: на дереве все семь колокольчиков, и котик стоит в стольких точках от мачты.
fn premiere(name: &str, home: Device, right: f64) -> Trip {
    let mut trip = starry_yard(name, home, ROUND as i64, None);
    trip.live(1.);
    stand(&mut trip, right);
    trip
}

fn stand(trip: &mut Trip, right: f64) {
    let grass = site(trip).root().offset(right, -14.);
    trip.scene().world.hero.teleport(grass);
    trip.live(0.1);
}

fn site(trip: &mut Trip) -> Site {
    trip.scene().world.aerial.site.expect("театр приехал")
}

/// Сколько команд рисует это в кадре.
fn count(draw: impl FnOnce(&mut Canvas)) -> usize {
    let mut sketch = Canvas::default();
    draw(&mut sketch);
    sketch.list.len()
}

fn stage(scene: &Scene) -> usize {
    count(|sketch| scene.draw_stage(sketch, EVERYWHERE))
}

fn lights(scene: &Scene) -> usize {
    count(|shine| scene.draw_aerial_lights(shine, EVERYWHERE))
}

fn plate(trip: &mut Trip) -> String {
    let (lines, is_button) = trip.scene().plate_words().expect("котик у театра");
    assert!(is_button, "на телефоне плашка — кнопка");
    lines.join(" ")
}

/// Дождаться, пока кто-то заговорит, и дать облачку вырасти.
fn listen(trip: &mut Trip) {
    while trip.scene().world.afar.theater.speech().is_none() {
        trip.live(0.1);
    }
    trip.live(0.5);
}

/// Издалека видно, что это театр. Подошёл — гости слетелись, а плашка говорит, что сделает E.
#[test]
fn a_sign_invites_and_the_key_turns_the_page() {
    for home in [Device::Keys, Device::Touch] {
        let mut trip = premiere(&format!("theater-key-{home:?}"), home, 150.);
        let far = stage(trip.scene());
        stand(&mut trip, 104.);
        assert!(stage(trip.scene()) > far, "вывеску видно, когда подошёл");
        stand(&mut trip, BESIDE);
        assert_eq!(plate(&mut trip), "E - дальше");
        listen(&mut trip);
        assert_eq!(trip.scene().world.theater_guests().count(), ROUND);
        for _ in 0..ROUND + 3 {
            assert!(trip.scene().world.afar.theater.is_on());
            assert_eq!(plate(&mut trip), "E - дальше");
            trip.press(Action::Use);
            trip.live(0.6);
        }
        assert!(!trip.scene().world.afar.theater.is_on());
        assert!(trip.said("Земля тихонько мурлычет"));
        assert_eq!(plate(&mut trip), "E - смотреть сказку");
        trip.press(Action::Use);
        let (_, speech) = trip.scene().world.afar.theater.speech().unwrap();
        assert_eq!(speech.text, tale(0).title);
    }
}

/// Куклы видны всегда: облачка сцену не закрывают и с экрана не вылезают, на каком бы языке ни говорили.
#[test]
fn no_bubble_covers_the_stage() {
    for home in [Device::Keys, Device::Touch] {
        let mut trip = premiere(&format!("theater-bubbles-{home:?}"), home, BESIDE);
        listen(&mut trip);
        let site = site(&mut trip);
        let half = theater::HALF as f32;
        let middle = roof(site).offset(0., 0.);
        let booth = Rect::new(middle.x - half, middle.y, half * 2., ROOF as f32);
        for step in 0..ROUND + 3 {
            for code in LANGUAGES {
                let scene = trip.scene();
                scene.lang = Lang::from_code(code);
                let frame = scene.frame();
                let (at, bubble, room) = scene.theater_bubble(site, frame).unwrap();
                let place = bubble.place(at, room);
                let grown = place.grow(1.);
                assert!(!grown.intersects(booth), "{code} {step}: {place:?}");
                assert!(
                    frame.encloses(grown),
                    "{code} {step}: {place:?} в {frame:?}"
                );
                assert!(
                    (place.x..place.right()).contains(&at.x),
                    "{code} {step}: хвостик не над тем, кто говорит"
                );
            }
            trip.press(Action::Use);
            trip.live(0.6);
        }
    }
}

/// Антенны под балаганчиком не видно, а назавтра всё как было.
#[test]
fn tomorrow_there_is_an_aerial_again() {
    let mut trip = premiere("theater-morning", Device::Keys, BESIDE);
    listen(&mut trip);
    for _ in 0..ROUND + 3 {
        trip.press(Action::Use);
        trip.live(0.6);
    }
    assert!(stage(trip.scene()) > 0);
    trip.scene().world.clock.day += 1;
    trip.live(1.);
    let scene = trip.scene();
    assert_eq!(stage(scene), 0);
    assert_eq!(scene.theater_words(), None);
    assert_eq!(scene.world.theater_guests().count(), 0);
    assert_eq!(plate(&mut trip), "Тим и Кир. E - поговорить");
}

/// Рампа и гости светятся ночью, но не сквозь туман, а из домика театра не видно.
#[test]
fn the_fog_and_the_walls_hide_the_theater() {
    let mut trip = premiere("theater-fog", Device::Keys, BESIDE);
    listen(&mut trip);
    let scene = trip.scene();
    assert!(lights(scene) > 5, "огоньки рампы и гости");
    scene.world.explored.fill(0);
    assert_eq!(lights(scene), 0);
    scene.world.hero.indoors = true;
    let speech = count(|sketch| scene.draw_aerial_speech(sketch, EVERYWHERE));
    assert_eq!((stage(scene), speech), (0, 0));
}

/// «Меньше глитча»: гости не падают с неба, а сразу сидят на траве.
#[test]
fn calm_guests_do_not_fall_from_the_sky() {
    let mut trip = premiere("theater-calm", Device::Keys, 150.);
    let grass = site(&mut trip).root().offset(BESIDE, -14.);
    trip.scene().world.hero.teleport(grass);
    trip.live(0.05);
    let scene = trip.scene();
    let guest = scene.world.theater_guests().next().unwrap();
    assert!(guest.age > 0. && guest.age < LANDS);
    let height = |scene: &Scene| {
        let (at, _) = scene.spectators().next().unwrap();
        guest.at.y() + NEARER - at.y()
    };
    assert!(height(scene) > 1.);
    scene.less_glitch = true;
    assert_eq!(height(scene), 0.);
}

/// Кадры для глаз человека: `MUR_FRAMES=папка cargo test theater_frames -- --ignored`.
#[test]
#[ignore = "пишет кадры на диск для глаз человека"]
fn theater_frames() {
    let folder = std::path::PathBuf::from(std::env::var("MUR_FRAMES").expect("MUR_FRAMES"));
    std::fs::create_dir_all(&folder).unwrap();
    for (home, code) in [
        (Device::Keys, "ru"),
        (Device::Touch, "ru"),
        (Device::Keys, "en"),
    ] {
        let mut trip = premiere(&format!("theater-frames-{home:?}-{code}"), home, 150.);
        trip.scene().lang = Lang::from_code(code);
        let save = |trip: &mut Trip, name: &str| {
            let (wide, tall) = trip.app.frame.size;
            let mut pixels = vec![0u32; (wide * tall) as usize];
            trip.app.render(&mut pixels);
            let bytes: Vec<u8> = pixels.iter().flat_map(|dot| dot.to_le_bytes()).collect();
            let file = format!("{code}-{home:?}-{name}-{wide}x{tall}.bgra");
            std::fs::write(folder.join(file), bytes).unwrap();
        };
        stand(&mut trip, 104.);
        trip.live(1.);
        save(&mut trip, "00-waits");
        stand(&mut trip, BESIDE);
        trip.live(1.2);
        save(&mut trip, "01-guests");
        for step in 2..=11 {
            listen(&mut trip);
            trip.live(0.5);
            if step == 8 {
                trip.scene().world.clock.time = NIGHT_START + 0.1;
                trip.live(0.1);
            }
            save(&mut trip, &format!("{step:02}-act"));
            trip.press(Action::Use);
        }
        trip.live(1.);
        save(&mut trip, "12-after");
    }
}
