//! Свободная камера и возврат в мастерскую (MapEditor).
use mur_glitch_core::{
    editor::{Camera, Drag},
    godot::Variant,
    math::Vec2,
    skills::Skills,
    terrain::Biome,
    world::{save, Clock, GameWorld, Pace, Player},
};

const PLAYER: Player = Player {
    hotbar: 6,
    skills: Skills(0),
    auto_step: false,
};
const SIZE: Vec2 = Vec2 { x: 1280., y: 720. };
const HOME: Vec2 = Vec2 { x: 4096., y: 888. };
const ZERO: Vec2 = Vec2 { x: 0., y: 0. };

fn camera() -> Camera {
    Camera::open(SIZE, HOME, &Variant::Nil, &mut Clock::default())
}

#[test]
fn the_view_can_extend_beyond_all_four_sides() {
    let mut c = camera();
    assert_eq!(c.screen_to_world(SIZE * 0.5), HOME);
    c.jump_to(Vec2::new(-100., -1.));
    assert_eq!(c.center(), ZERO);
    assert_eq!(c.cell_at(ZERO), (-25, -15));
    assert_eq!(
        c.view_rect(),
        (Vec2::new(-400., -225.), Vec2::new(800., 450.))
    );
    c.jump_to(Vec2::new(20000., 5000.));
    assert_eq!(c.center(), Vec2::new(10240., 2880.));
    assert_eq!(c.cell_at(SIZE * 0.5), (640, 180));
    assert_eq!(c.world_to_screen(c.screen_to_world(SIZE)), SIZE);
}

#[test]
fn wheel_keeps_the_anchor_while_ctrl_and_a_window_block_walking() {
    let mut c = camera();
    let at = Vec2::new(320., 560.);
    let under = c.screen_to_world(at);
    c.zoom_by(2., Some(at));
    c.zoom_by(-1., Some(at));
    assert!((c.target() - 1.92).abs() < 1e-12);
    for _ in 0..50 {
        c.tick(1. / 60., Vec2::new(-1., 1.), true, true);
        assert!(c.screen_to_world(at).distance_to(under) < 0.001);
    }
    assert_eq!(c.zoom(), c.target());
    c.zoom_by(-40., None);
    assert_eq!(c.target(), 0.55);
    c.jump_to(HOME);
    c.tick(1. / 30., ZERO, false, false);
    assert_eq!(c.center(), HOME);
    let z = c.zoom();
    c.tick(1. / 30., Vec2::new(1., 1.), true, false);
    assert!(c.zoom() < z && c.zoom() > 0.55);
    assert_eq!(c.target(), c.zoom());
    let after = c.center();
    assert!((after.distance_to(HOME) - 60. / c.zoom()).abs() < 0.001);
    c.tick(1., ZERO, false, false);
    assert_eq!(c.center(), after);
}

#[test]
fn tiny_motion_is_a_click_and_the_first_pan_uses_only_the_latest_delta() {
    let mut c = camera();
    let start = Vec2::new(34., 72.);
    let mut hand = Drag::start(start);
    hand.update(&mut c, start.offset(6., 0.));
    assert_eq!(c.center(), HOME);
    assert_eq!(hand.click(), Some(start));
    c.zoom_by(1., None);
    hand.update(&mut c, start.offset(14., 0.));
    assert_eq!(c.center(), HOME.offset(-5., 0.));
    assert_eq!(c.target(), c.zoom());
    hand.update(&mut c, start);
    assert_eq!(hand.click(), None);
    c.pan(Vec2::new(-0.25, 1.));
    assert_eq!(c.center(), HOME.offset(-1.25, 20.));
    c.drag(Vec2::new(10240., 0.));
    assert!(c.center().x < 0.);
    c.tick(0., ZERO, false, false);
    assert_eq!(c.center().x, 0.);
}

#[test]
fn the_pinch_follows_the_moving_midpoint_and_cancels_the_wheel() {
    let mut c = camera();
    let at = SIZE * 0.5;
    c.zoom_by(4., None);
    c.begin_pinch(at, at);
    assert_eq!(c.target(), 1.6);
    c.pinch(at, at.offset(16., 0.));
    assert_eq!(c.zoom(), 3.2);
    assert_eq!(c.screen_to_world(at.offset(8., 0.)), HOME);
    c.pinch(at.offset(8., 0.), at.offset(80., 0.));
    assert_eq!(c.zoom(), 4.4);
    assert!(c.screen_to_world(at.offset(44., 0.)).distance_to(HOME) < 0.001);
    c.end_pinch();
    let last = c.center();
    c.pinch(at, at);
    assert_eq!(c.center(), last);
    assert_eq!(c.zoom(), 4.4);
}

#[test]
fn only_a_new_editor_stops_a_running_workshop() {
    for mode in 0..=3 {
        let mut clock = Clock {
            pace: Pace::Workshop,
            ..Clock::default()
        };
        clock.set_clock(mode);
        let mut saved = Variant::Dictionary(Default::default());
        let c = Camera::open(SIZE, HOME, &saved, &mut clock);
        assert_eq!(clock.pace.clock_mode(), if mode == 0 { 2 } else { mode });
        c.write(&mut saved);
        clock.set_clock(0);
        Camera::open(SIZE, HOME, &saved, &mut clock);
        assert_eq!(clock.pace, Pace::Workshop);
    }
    let mut partial = Variant::Nil;
    partial.set("x", 77);
    partial.set("zoom", 77.);
    let mut clock = Clock::default();
    let c = Camera::open(SIZE, HOME, &partial, &mut clock);
    assert_eq!(c.center(), Vec2::new(77., HOME.y()));
    assert_eq!(c.zoom(), 4.4);
    assert_eq!(clock.pace, Pace::Game);
}

#[test]
fn the_file_keeps_the_target_tools_and_hero_but_the_game_copy_has_no_editor() {
    let mut world = GameWorld::new_flat_workshop(4242, Biome::Snow, PLAYER, 1);
    world.hero.position = HOME;
    let mut c = world.open_editor_camera(SIZE).unwrap();
    assert_eq!(world.clock.pace.clock_mode(), 2);
    assert_eq!(c.center(), HOME);
    let editor = world
        .rest
        .get_mut("game")
        .unwrap()
        .get_mut("editor")
        .unwrap();
    editor.set("tool", 3);
    editor.set("quick", Variant::Array(vec![Variant::Vector2i([1, 4])]));
    world.clock.set_clock(0);
    c.jump_to(HOME.offset(500., 300.));
    c.zoom_by(2., Some(Vec2::new(400., 200.)));
    c.tick(1. / 60., ZERO, false, false);
    assert_ne!(c.zoom(), c.target());
    world.save_editor_camera(&c);
    let from_file = save::decode(&save::encode(&world.save())).unwrap();
    let mut copy = GameWorld::open(from_file, PLAYER).unwrap();
    let reopened = copy.open_editor_camera(Vec2::new(864., 1920.)).unwrap();
    assert_eq!(copy.hero.position, HOME);
    assert_eq!(copy.clock.pace, Pace::Workshop);
    assert_eq!(c.center(), reopened.center());
    assert_eq!(c.target(), reopened.zoom());
    let file = copy.save();
    let editor = file.get("game").unwrap().get("editor").unwrap();
    assert_eq!(editor.int("tool", 0), 3);
    assert_eq!(editor.list("quick"), [Variant::Vector2i([1, 4])]);
    let mut game = copy.play_map(PLAYER).unwrap();
    assert!(game.open_editor_camera(SIZE).is_none());
    game.save_editor_camera(&c);
    assert!(game.save().get("game").unwrap().get("editor").is_none());
}
