use mur_glitch_core::{
    catalog::Item,
    hero::Nap,
    inventory::Stack,
    math::Vec2,
    skills::Skills,
    terrain::{Biome, HEIGHT, WIDTH},
    world::{
        explore::{radius_at, Survey},
        GameWorld, Player,
    },
    worldgen::Area,
};

#[test]
fn depth_uses_nearest_column_and_night_eyes_only_underground() {
    let mut surface = [40; WIDTH];
    surface[0] = 30;
    surface[WIDTH - 1] = 50;
    assert_eq!(radius_at(&surface, (1, 43), 4), 16);
    assert_eq!(radius_at(&surface, (1, 44), 0), 8);
    assert_eq!(radius_at(&surface, (1, 44), 4), 12);
    assert_eq!(radius_at(&surface, (-1, 34), 0), 8);
    assert_eq!(radius_at(&surface, (WIDTH as i32, 53), 4), 16);
}

#[test]
fn clipped_circle_reports_only_new_cells_in_row_order() {
    let mut fog = Survey::default();
    assert_eq!(fog.mask().len(), WIDTH * HEIGHT);
    let w = WIDTH;
    fog.reveal_around((0, 0), 2);
    assert_eq!(fog.opened(), &[0, 1, 2, w, w + 1, w + 2, 2 * w, 2 * w + 1]);
    fog.reveal_around((0, 0), 2);
    assert!(fog.bounds().is_none());
    fog.reveal_around((1, 0), 2);
    assert_eq!(fog.opened(), &[3, w + 3, 2 * w + 2]);
    assert_eq!(
        fog.bounds(),
        Some(Area {
            x: 2,
            y: 0,
            w: 2,
            h: 3
        })
    );
    assert_eq!(fog.total(), 11);
}

#[test]
fn beacon_preserves_list_order_and_skips_duplicates_and_invalid_cells() {
    let mut fog = Survey::default();
    let cells = [(5, 1), (-1, 1), (5, 1), (WIDTH as i32, 0), (3, 0)];
    fog.reveal_cells(&cells);
    assert_eq!(fog.opened(), &[WIDTH + 5, 3]);
    fog.reveal_cells(&[]);
    assert!(fog.opened().is_empty());
    fog.reveal_cells(&cells);
    assert!(fog.bounds().is_none());
    assert_eq!(fog.total(), 2);
}

#[test]
fn flashlight_includes_origin_and_clips_by_angle_and_rounded_reach() {
    let mut fog = Survey::default();
    fog.beam_tick(&[40; WIDTH], (40, 100), 0);
    for (x, y) in [(40, 100), (50, 95), (54, 103)] {
        assert_eq!(fog.mask()[y * WIDTH + x], 1, "{x}, {y}");
    }
    for (x, y) in [(39, 100), (50, 94), (54, 104), (55, 100)] {
        assert_eq!(fog.mask()[y * WIDTH + x], 0, "{x}, {y}");
    }
}

#[test]
fn visit_opens_beam_before_circle_and_only_beam_on_turn() {
    let mut fog = Survey::default();
    let surface = [40; WIDTH];
    fog.visit(&surface, (40, 100), 1);
    let mut separate = Survey::default();
    separate.beam_tick(&surface, (40, 100), 1);
    let mut expected = separate.opened().to_vec();
    separate.reveal_around((40, 100), 8);
    expected.extend_from_slice(separate.opened());
    assert_eq!(fog.opened(), expected);
    fog.visit(&surface, (40, 100), 1);
    assert!(fog.opened().is_empty());
    fog.visit(&surface, (40, 100), -1);
    separate.beam_tick(&surface, (40, 100), -1);
    assert!(!fog.opened().is_empty());
    assert_eq!(fog.opened(), separate.opened());
}

#[test]
fn sleeping_hero_does_not_light_the_cave_and_zero_facing_means_right() {
    let mut world = GameWorld::new(
        31337,
        Biome::Snow,
        Player {
            hotbar: 10,
            skills: Skills::default(),
            auto_step: false,
        },
    );
    world.bag.slots[0] = Stack::new(Item::FLASHLIGHT, 1);
    world.hero.position = Vec2::new(1608., 1608.);
    world.hero.facing = 0;
    world.hero.sleep(Nap::Bed);
    assert_eq!(world.flashlight(), None);
    world.hero.nap = None;
    assert_eq!(world.flashlight(), Some(1));
    world.hero.facing = -1;
    assert_eq!(world.flashlight(), Some(-1));
}
