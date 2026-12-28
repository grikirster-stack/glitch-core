//! Стук у Большого дерева глазами игрока: что качается, что светится и что написано на плашке.
use super::*;
use crate::{scene::Trip, screen::Device, worlds, Action};
use mur_glitch_core::{
    body::center,
    canvas::Rect,
    catalog::{balance::NIGHT_END, Item},
    inventory::Stack,
    terrain::Biome,
    world::{GameWorld, KnockStage},
};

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
