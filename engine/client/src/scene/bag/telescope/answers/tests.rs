//! Реальный экран линзы: свежие/старые письма, песня до рассвета, курс корабля, новый тап после поворота.
use super::*;
use crate::{
    scene::{rocket::tests::PLAYER, Trip},
    tr::Lang,
    Action, Button, Gamepad, Screen,
};
use mur_glitch_core::{
    echo::song::{Shape, SCALE},
    godot::Variant,
    legacy_save::LegacySave,
    lore::{Page, PARTS},
    terrain::Biome,
    world::{GameWorld, Guide, SightSpot},
};

pub(in crate::scene::bag::telescope) const PORTRAIT: Screen = Screen {
    size: (1280, 2844),
    dpi: 420,
    insets: [0, 100, 0, 60],
};

pub(in crate::scene::bag::telescope) fn lens(
    name: &str,
    device: Device,
    time: f64,
    heard: u8,
) -> Trip {
    let mut trip = Trip::new(name, device);
    let mut scene = super::super::tests::by_the_map(time);
    // Те же листы, что пришли бы в файле мира. Котик уже стоит у карты в кабине.
    let mut tree = scene.world.save();
    let mut tech = Variant::Nil;
    let numbers =
        (0..7).flat_map(|land| (0..PARTS).map(move |part| Page::Letter { land, part }.number()));
    tech.set("read_chapters", Variant::from_iter(numbers));
    tree.set("tech", tech);
    scene.world.diary = GameWorld::open(LegacySave { data: tree }, PLAYER)
        .unwrap()
        .diary;
    (scene.world.rainbow.sends, scene.world.rainbow.heard) = (1, heard);
    scene.world.voyage.visited = Biome::ALL[..4].to_vec();
    scene.world.sower.nick = "Кнопа".into();
    scene.world.bag.selected = 6;
    let song = &mut scene.world.echo.song;
    (song.awake, song.color, song.beats) = (true, 1, 2);
    for i in 1..7 {
        let shape = Shape::ALL[i];
        song.remember(shape);
        assert!(song.learn(shape, SCALE[i], &[SCALE[i], SCALE[i - 1], SCALE[i]]));
    }
    scene.fit(trip.app.frame, device);
    scene.open_telescope(Guide::Computer);
    trip.app.scene = Some(Box::new(scene));
    trip
}

fn song(trip: &mut Trip) -> &Conversation {
    &trip
        .scene()
        .lookout
        .as_ref()
        .unwrap()
        .answers
        .as_ref()
        .unwrap()
        .song
}
fn map(trip: &mut Trip) -> SightSpot {
    trip.scene().lookout.as_ref().unwrap().chosen
}
pub(in crate::scene::bag::telescope) fn tap(trip: &mut Trip, id: i32, point: (i32, i32)) {
    trip.app.pointer(id, point.0, point.1, true);
    trip.app.pointer(id, point.0, point.1, false);
}
pub(in crate::scene::bag::telescope) fn entry(trip: &mut Trip) -> (i32, i32) {
    let scene = trip.scene();
    let (x, y) = scene.answer_entry().middle();
    let (dx, dy) = scene.shape.stage();
    (x + dx, y + dy)
}
fn spot(trip: &mut Trip, i: usize) -> (i32, i32) {
    let at = Layout::new(trip.scene().shape).orbit.spot(i);
    (at.x as i32, at.y as i32)
}
fn touch_voice(trip: &mut Trip, i: usize) {
    let at = spot(trip, i);
    tap(trip, 0, at);
}
fn shoot(trip: &mut Trip, name: &str) {
    trip.scene().settle();
    let (w, h) = trip.app.frame.size;
    let mut pixels = vec![0; (w * h) as usize];
    trip.app.render(&mut pixels);
    assert!(pixels.iter().any(|dot| dot & 0xffffff == title::MINT));
    let Some(dir) = std::env::var_os("MUR_ANSWER_SHOTS") else {
        return;
    };
    let mut bytes = Vec::with_capacity(pixels.len() * 3 + 8);
    bytes.extend((w as u32).to_le_bytes());
    bytes.extend((h as u32).to_le_bytes());
    for dot in pixels {
        bytes.extend_from_slice(&dot.to_be_bytes()[1..]);
    }
    std::fs::write(
        std::path::Path::new(&dir).join(format!("{name}.rgb")),
        bytes,
    )
    .unwrap();
}

#[test]
fn a_mouse_can_talk_without_choosing_a_destination_or_a_slot() {
    let mut trip = lens("answer-keys", Device::Keys, 0.85, 2);
    let chosen = map(&mut trip);
    let route = trip.scene().world.destination();
    let bag = trip.scene().world.bag.slots.clone();
    let saved = trip.scene().world.echo.song.clone();
    shoot(&mut trip, "01-map");
    let open = entry(&mut trip);
    tap(&mut trip, 0, open);
    let second = spot(&mut trip, 1);
    trip.app.hover(second.0, second.1);
    assert!(song(&mut trip).selected.is_none(), "наведение — не выбор");
    tap(&mut trip, 0, second);
    assert_eq!(song(&mut trip).expected, Some(0));
    trip.scene().world.clock.time = 0.3;
    trip.scene().world.purse.fish = Some(3);
    trip.live(2.);
    assert_eq!(song(&mut trip).expected, Some(0), "рассвет имени не помеха");
    trip.app.select(0);
    trip.app.select(1);
    assert_eq!(song(&mut trip).completed, 2);
    assert_eq!(song(&mut trip).line, Line::Place(Shape::Lake));
    assert_eq!(map(&mut trip), chosen);
    let x = trip.scene();
    assert_eq!(x.world.destination(), route);
    assert_eq!(x.world.bag.selected, 6);
    assert_eq!(x.world.bag.slots, bag);
    assert_eq!(x.world.echo.song, saved);
    assert_eq!((x.world.rainbow.sends, x.world.rainbow.heard), (1, 2));
    assert_eq!(x.world.purse.fish, Some(3));
    trip.press(Action::Close);
    assert_eq!(trip.scene().lens_layer(), Some(false));
    assert_eq!(map(&mut trip), chosen);
    assert!(trip.app.answer_key());
    assert_eq!(
        trip.scene().lens_layer(),
        Some(false),
        "днём новый разговор не начинается"
    );
    trip.press(Action::Use);
    assert!(trip.scene().lookout.is_none());
}

#[test]
fn a_phone_can_finish_seven_names_after_rotating_without_overlapping_targets() {
    let mut trip = lens("answer-touch", Device::Touch, 0.85, 255);
    let at = entry(&mut trip);
    trip.app.pointer(0, at.0, at.1, true);
    let other = spot(&mut trip, 1);
    tap(&mut trip, 1, other);
    trip.app.pointer(0, at.0, at.1, false);
    assert!(
        song(&mut trip).selected.is_none(),
        "второй палец не поёт за первый"
    );
    touch_voice(&mut trip, 1);
    assert_eq!(song(&mut trip).expected, Some(0));
    shoot(&mut trip, "02-phone");
    trip.app.fit(PORTRAIT);
    assert_eq!(song(&mut trip).expected, Some(0));
    let scene = trip.scene();
    let layout = Layout::new(scene.shape);
    let radius = layout.orbit.touch_radius();
    for i in 0..7 {
        let point = layout.orbit.spot(i);
        for dx in [-radius + 1., 0., radius - 1.] {
            let u = point.offset(dx, 0.);
            assert_eq!(layout.orbit.hit(u), Some(i));
            let at = (u.x as i32, u.y as i32);
            assert!(layout.room.holds(at) && !layout.back.holds(at) && !layout.close.holds(at));
        }
        assert!(layout.orbit.spot((i + 1) % 7).distance_to(point) > 2. * radius);
    }
    touch_voice(&mut trip, 0);
    touch_voice(&mut trip, 1);
    assert_eq!(song(&mut trip).completed, 2);
    shoot(&mut trip, "03-portrait");
    for i in [0, 2, 3, 4, 5, 6] {
        touch_voice(&mut trip, i);
        if i > 0 {
            touch_voice(&mut trip, i - 1);
        }
        touch_voice(&mut trip, i);
    }
    trip.live(2.3);
    assert_eq!(
        (song(&mut trip).completed, song(&mut trip).waving),
        (127, true)
    );
    shoot(&mut trip, "04-wave");
    let at = Layout::new(trip.scene().shape).back.middle();
    tap(&mut trip, 0, at);
    assert_eq!(trip.scene().lens_layer(), Some(false));
    let at = entry(&mut trip);
    tap(&mut trip, 0, at);
    assert_eq!(
        song(&mut trip).completed,
        0,
        "новый разговор, но голоса у ядра не забыты"
    );
    let at = Layout::new(trip.scene().shape).close.middle();
    tap(&mut trip, 0, at);
    assert!(trip.scene().lookout.is_none());
}

/// Рядом со словами стоит тот, с кем говорят: начинает имя — поёт, допел ты — радуется. Пока никого не тронули и у того, кого ещё не
/// слышали, место пустое.
#[test]
fn whoever_speaks_stands_beside_the_words() {
    const ROOM: Area = Area(0, 0, 200, 130);
    let mut trip = lens("answer-face", Device::Keys, 0.85, 0b10);
    let open = entry(&mut trip);
    tap(&mut trip, 0, open);
    let home = trip.scene().world.home;
    let seen = |trip: &mut Trip| {
        let scene = trip.scene();
        let panel = scene.lookout.as_ref().unwrap().answers.as_ref().unwrap();
        scene.speaker(&panel.song, ROOM)
    };
    assert_eq!(seen(&mut trip), None);
    let quiet = spot(&mut trip, 4);
    tap(&mut trip, 0, quiet);
    assert_eq!(seen(&mut trip), None, "этого голоса ещё не слышали");
    trip.app.select(1);
    let friend = Friend::at_seat(home, 1);
    assert_eq!(seen(&mut trip), Some((friend, Act::Sings, 3)));
    trip.live(1.);
    assert_eq!(seen(&mut trip), Some((friend, Act::Stands, 3)));
    trip.app.select(0);
    trip.app.select(1);
    trip.live(3.);
    assert_eq!(song(&mut trip).line, Line::Place(Shape::Lake));
    assert_eq!(seen(&mut trip), Some((friend, Act::Smiles, 3)));
    // Места мало — он меньше, а совсем нет — слова важнее.
    let scene = trip.scene();
    let panel = scene.lookout.as_ref().unwrap().answers.as_ref().unwrap();
    let zoom = |tall| {
        scene
            .speaker(&panel.song, Area(0, 0, 200, tall))
            .map(|(.., zoom)| zoom)
    };
    assert_eq!([400, 60, 40].map(zoom), [Some(4), Some(1), None]);
}

#[test]
fn gamepad_focus_starts_on_the_first_heard_voice_and_requires_a_new_confirm() {
    let mut trip = lens("answer-pad", Device::Gamepad, 0.85, 2);
    trip.scene().lookout.as_mut().unwrap().chosen = Biome::Mushroom.into();
    let route = trip.scene().world.destination();
    trip.app.gamepad(Gamepad {
        buttons: Button::Up.bit() | Button::A.bit(),
        ..Gamepad::default()
    });
    trip.live(0.09);
    assert_eq!(trip.scene().world.destination(), route);
    assert!(song(&mut trip).selected.is_none());
    assert_eq!(song(&mut trip).cursor, Some(1));
    trip.app.gamepad(Gamepad::default());
    trip.live(0.05);
    trip.push(Button::A);
    trip.push(Button::Left);
    assert_eq!(song(&mut trip).expected, Some(0));
    trip.scene().lang = Lang::from_code("en");
    let scene = trip.scene();
    let panel = scene.lookout.as_ref().unwrap().answers.as_ref().unwrap();
    let (_, hint) = scene.answer_words(&panel.song);
    assert!(hint.contains("press A") && !hint.contains("tap"), "{hint}");
    shoot(&mut trip, "05-gamepad");
    trip.push(Button::A);
    trip.push(Button::Right);
    trip.push(Button::A);
    assert_eq!(song(&mut trip).completed, 2);
    trip.push(Button::B);
    assert_eq!(map(&mut trip), Biome::Mushroom.into());
    trip.push(Button::B);
    assert!(trip.scene().lookout.is_none());
}

#[test]
fn old_saves_are_prompted_to_send_a_signal_and_an_unnamed_voice_waits_for_a_petal() {
    let mut trip = lens("answer-before", Device::Keys, 0.85, 0);
    let scene = trip.scene();
    assert_eq!(scene.world.answer_gate(), Gate::SendAgain);
    scene.try_answers(false);
    assert_eq!(scene.lookout.as_ref().unwrap().told(), Some(RESEND));
    scene.world.rainbow.sends = 0;
    assert_eq!(scene.world.answer_gate(), Gate::Closed);
    scene.world.rainbow.sends = 1;
    scene.world.rainbow.heard = 1;
    scene.world.echo.song = Default::default();
    scene.try_answers(false);
    scene.pick_voice_in_lens(0);
    assert_eq!(song(&mut trip).line, Line::Unnamed);
    trip.press(Action::Use);
    assert!(trip.scene().lookout.is_none());
}
