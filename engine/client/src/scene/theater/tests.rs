//! Кукольный театр глазами игрока: вывеска, гости, облачка, плашка и туман.
use super::*;
use crate::{
    scene::{knock::tests::starry_yard, pages::tests::poke, Trip},
    screen::Device,
    tr::Lang,
    worlds, Action,
};
use mur_glitch_core::{
    afar::{
        tales::{tale, TALES},
        ROUND,
    },
    cat::{self, Stance},
    catalog::{balance::NIGHT_START, Item},
    inventory::Stack,
    legacy_save::LegacySave,
    theater,
    world::GameWorld,
};

const EVERYWHERE: Rect = Rect::new(-1e5, -1e5, 2e5, 2e5);
const LANGUAGES: [&str; 6] = ["ru", "en", "es", "pt", "id", "tr"];
/// Столько точек от мачты до места рядом с Киром.
const BESIDE: f64 = 44.;

/// Двор в день премьеры этой сказки: на дереве все семь её колокольчиков, прежние сказки уже видели, а котик стоит в
/// стольких точках от мачты.
pub(in crate::scene) fn premiere(name: &str, home: Device, round: usize, right: f64) -> Trip {
    let friends = (round + 1) * ROUND;
    let mut trip = starry_yard(name, home, friends as i64, None);
    let mut data = trip.scene().world.save();
    let game = data.get_mut("game").unwrap();
    game.get_mut("afar").unwrap().set("tales", round as i64);
    // Гость во сне прилетал раньше: театр он не заслонит.
    game.get_mut("star_echo").unwrap().set("dream", 7);
    let player = worlds::player(&trip.app.profile, home);
    let world = GameWorld::open(LegacySave { data }, player).unwrap();
    trip.app.start_world(world, None);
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
        let mut trip = premiere(&format!("theater-key-{home:?}"), home, 0, 150.);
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

/// Куклы видны всегда: облачка не закрывают сцену, не вылезают с экрана и не прячутся под карточку, какую бы сказку и на
/// каком бы языке ни рассказывали.
#[test]
fn no_bubble_covers_the_stage() {
    for (home, round) in (0..TALES.len()).flat_map(|i| [(Device::Keys, i), (Device::Touch, i)]) {
        let name = format!("theater-bubbles-{home:?}-{round}");
        let mut trip = premiere(&name, home, round, BESIDE);
        listen(&mut trip);
        let site = site(&mut trip);
        let half = theater::HALF as f32;
        let roof = roof(site);
        let booth = Rect::new(roof.x - half, roof.y, half * 2., ROOF as f32);
        for (step, code) in (0..ROUND + 3).flat_map(|step| LANGUAGES.map(|code| (step, code))) {
            let scene = trip.scene();
            scene.lang = Lang::from_code(code);
            let frame = scene.frame();
            let (at, bubble, room) = scene.theater_bubble(site, frame).unwrap();
            let place = bubble.place(at, room).grow(1.);
            let shown = format!("{home:?} {round} {code} {step}: {place:?}");
            assert!(!place.intersects(booth), "{shown}");
            assert!(frame.encloses(place), "{shown} в {frame:?}");
            let is_above = (place.x..place.right()).contains(&at.x);
            assert!(is_above, "{shown}: хвостик не над тем, кто говорит");
            if let Some(card) = scene.card_area() {
                let [x, y, wide, tall] = card.map(|part| part as f32);
                let card = Rect::new(frame.x + x, frame.y + y, wide, tall);
                assert!(!place.intersects(card), "{shown} под карточкой {card:?}");
            }
            if code == LANGUAGES[LANGUAGES.len() - 1] {
                trip.press(Action::Use);
                trip.live(0.6);
            }
        }
    }
}

/// С места с краю видна вся сцена, а с места среди гостей — тоже: туда садятся, когда рядом холм или обрыв. Котик
/// сидит к ней лицом, а E листает и отсюда. Пошёл — и он на лапах.
#[test]
fn the_seat_is_beside_the_stage() {
    watch_from("theater-seat", theater::SEAT);
    watch_from("theater-inner", theater::INNER);
}

fn watch_from(room: &str, seat: f64) {
    let mut trip = premiere(room, Device::Touch, 0, seat);
    listen(&mut trip);
    assert_eq!(plate(&mut trip), "E - дальше");
    let roof = roof(site(&mut trip));
    let half = theater::HALF as f32;
    let booth = Rect::new(roof.x - half, roof.y, half * 2., ROOF as f32);
    let pose = |trip: &mut Trip| trip.scene().draw_hero(&mut Canvas::default(), |_, _| ());
    let sits = pose(&mut trip);
    assert_eq!((sits.stance, sits.facing), (Stance::Sit, 1));
    let at = trip.scene().world.hero.position;
    let body = cat::frame(&sits);
    let body = Rect::new(body.x + at.x, body.y + at.y, body.w, body.h);
    assert!(!body.intersects(booth), "{body:?} и сцена {booth:?}");

    trip.app.key(Action::Left, true);
    trip.live(0.2);
    assert_eq!(pose(&mut trip).stance, Stance::Free);
    trip.app.key(Action::Left, false);
}

/// Читают облачко — в него и нажимают: палец листает сказку от названия до конца. А с блоком в лапе он строит, хоть и
/// сквозь облачко.
#[test]
fn a_finger_on_the_bubble_turns_the_page() {
    let mut trip = premiere("theater-bubble-tap", Device::Touch, 0, theater::SEAT);
    listen(&mut trip);
    let words = |trip: &mut Trip| {
        let theater = &trip.scene().world.afar.theater;
        theater.speech().map(|(_, speech)| speech.text)
    };
    let title = words(&mut trip);
    assert_eq!(title.as_deref(), Some(tale(0).title));
    for line in tale(0).lines {
        poke(&mut trip);
        assert_eq!(words(&mut trip).as_deref(), Some(line));
        trip.live(0.6);
    }

    let scene = trip.scene();
    scene.world.bag.slots[0] = Stack::new(Item::STONE, 5);
    scene.world.bag.hold(Item::STONE);
    scene.suit_tool();
    trip.live(0.1);
    poke(&mut trip);
    assert_eq!(words(&mut trip).as_deref(), Some(tale(0).lines[ROUND - 1]));
}

/// Антенны под балаганчиком не видно, а назавтра всё как было.
#[test]
fn tomorrow_there_is_an_aerial_again() {
    let mut trip = premiere("theater-morning", Device::Keys, 0, BESIDE);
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
    let mut trip = premiere("theater-fog", Device::Keys, 0, BESIDE);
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
    let mut trip = premiere("theater-calm", Device::Keys, 0, 150.);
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
    for (home, code, round) in [
        (Device::Keys, "ru", 0),
        (Device::Touch, "ru", 1),
        (Device::Keys, "en", 2),
        (Device::Keys, "ru", 3),
        (Device::Touch, "ru", 4),
    ] {
        let mut trip = premiere(&format!("theater-frames-{round}"), home, round, 150.);
        trip.scene().lang = Lang::from_code(code);
        let save = |trip: &mut Trip, name: &str| {
            let (wide, tall) = trip.app.frame.size;
            let mut pixels = vec![0u32; (wide * tall) as usize];
            trip.app.render(&mut pixels);
            let bytes: Vec<u8> = pixels.iter().flat_map(|dot| dot.to_le_bytes()).collect();
            let file = format!("{round}-{code}-{home:?}-{name}-{wide}x{tall}.bgra");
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
            if step == 8 && round % 2 == 0 {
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
