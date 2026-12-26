use mur_glitch_core::discovery::{Discovery, Mode};

#[test]
fn primary_colors_precede_mixtures_and_white_is_last() {
    let mut discovery = Discovery::default();
    let beams = [7, 6, 5, 4, 3, 2, 1, 1];
    for (i, color) in [1, 2, 4, 3, 6, 5, 7].into_iter().enumerate() {
        let dt = if i == 0 { 0. } else { 3.5 };
        assert_eq!(discovery.step(dt, Mode::Game, beams), Some(color));
        assert_eq!(discovery.count(), i as u32 + 1);
        assert_eq!(discovery.opacity(), 0.);
    }
    assert_eq!(discovery.step(0.15, Mode::Game, beams), None);
    assert!((discovery.opacity() - 0.5).abs() < 1e-12);
    assert_eq!(discovery.step(3.85, Mode::Game, beams), None);
    assert_eq!(discovery.opacity(), 0.);
    assert_eq!(discovery.seen, 0xfe);
}

#[test]
fn a_color_must_still_be_present_when_the_banner_is_free() {
    let mut discovery = Discovery::new(1 << 1);
    assert_eq!(discovery.step(0., Mode::Game, [0, 8, 1]), None);
    assert_eq!(discovery.step(0.5, Mode::Workshop, [2]), None);
    assert_eq!(discovery.step(0.5, Mode::Flight(3), [2]), None);
    assert_eq!(discovery.step(0.5, Mode::Flight(4), [2]), Some(2));
    assert_eq!(discovery.step(3., Mode::Game, [4]), None);
    assert_eq!(discovery.step(0.5, Mode::Game, [1, 2]), None);
    assert_eq!(discovery.step(0.5, Mode::Game, [11]), Some(3));
    assert_eq!(discovery.seen, 0b1110);
}
