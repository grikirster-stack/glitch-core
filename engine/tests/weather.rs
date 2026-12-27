//! Погода над поверхностью и под HUD (scripts/ui/snow_fx.gd).
use mur_glitch_core::{
    body::center,
    canvas::Rect,
    catalog::Rgba,
    math::Vec2,
    terrain::Biome,
    weather::{wanted, Mode, Weather},
};

fn frame(w: &Weather, daylight: f64, heat: f64) -> Vec<(Rect, Rgba)> {
    let mut out = Vec::new();
    w.draw(Vec2::new(640., 360.), daylight, heat, |r, c| {
        out.push((r, c))
    });
    out
}

fn sky(mode: Mode) -> Weather {
    let mut w = Weather::default();
    w.step(1., mode, true, 0.);
    w
}

#[test]
fn only_three_weather_overrides_replace_the_biome() {
    let modes = Biome::ALL.map(|b| Mode::of(b, "").id());
    assert_eq!(
        modes,
        ["", "snow", "spores", "", "flurry", "embers", "needles", "dust"]
    );
    assert_eq!(Mode::of(Biome::Hell, "snow").id(), "snow");
    assert_eq!(Mode::of(Biome::City, "spores").id(), "spores");
    assert_eq!(Mode::of(Biome::Forest, "none").id(), "");
    assert_eq!(Mode::of(Biome::Snow, "dust").id(), "snow");
}

#[test]
fn the_eighth_cell_below_the_surface_and_the_house_hide_weather() {
    let land = [20, 40];
    let outside = |x, y| wanted(&land, Some(center((x, y))));
    assert!(outside(0, 27) && !outside(0, 28));
    assert!(outside(1, 28) && outside(1, -1));
    assert!(!wanted(&land, None));
    assert!(!wanted(&land, Some(Vec2::new(-0.1, 0.))));
    assert!(!outside(2, 0));

    let mut w = sky(Mode::Snow);
    assert_eq!(w.fade(), 1.);
    w.step(0.25, Mode::Snow, false, 0.);
    assert_eq!(w.fade(), 0.625);
    assert!(!frame(&w, 1., 0.).is_empty());
    w.step(0.5, Mode::Snow, false, 0.);
    assert_eq!(w.fade(), 0.);
    assert!(frame(&w, 1., 0.).is_empty());
    w.step(1., Mode::Snow, true, 0.);
    w.step(0.25, Mode::Dust, true, 0.);
    assert_eq!(w.fade(), 0.375, "новая погода проявляется с нуля");
    w.step(1., Mode::Clear, true, 0.);
    assert_eq!(w.fade(), 0.);
}

#[test]
fn mountains_keep_every_third_flake_and_redrawing_does_not_move_them() {
    let w = sky(Mode::Snow);
    let snow = frame(&w, 1., 0.);
    // Между кадрами телефон повернули и вернули обратно.
    let mut portrait = 0;
    w.draw(Vec2::new(360., 640.), 1., 0., |_, _| portrait += 1);
    assert_eq!(portrait, snow.len());
    assert!(snow == frame(&w, 1., 0.));
    // У крупных снежинок есть дополнительная перекладина.
    let squares = |(r, _): &&(Rect, Rgba)| r.w == r.h;
    let flakes = snow.iter().filter(squares);
    assert_eq!(flakes.clone().count(), 120);
    assert!(snow.iter().any(|(r, _)| (r.w, r.h) == (10., 2.)));
    let mountain = frame(&sky(Mode::Flurry), 0., 0.);
    assert!(flakes.step_by(3).eq(mountain.iter().filter(squares)));
}

#[test]
fn twilight_lights_the_fireflies_but_night_hides_forest_motes() {
    let spores = sky(Mode::Spores);
    let day = frame(&spores, 0.6, 0.);
    let night = frame(&spores, 0., 0.);
    assert_eq!(day.len(), 70);
    assert!(day.iter().all(|(_, c)| c.a == 0.35));
    assert!(night[..70].iter().all(|(_, c)| c.a == 0.7));
    assert!(frame(&spores, 0.4, 0.).len() > 70);
    assert!((72..=122).contains(&night.len()));
    for pair in night[70..].chunks_exact(2) {
        let (halo, dot) = (pair[0].0, pair[1].0);
        assert_eq!(halo, Rect::new(dot.x - 3., dot.y - 3., 8., 8.));
        assert_eq!((dot.w, dot.h), (2., 2.));
    }

    let forest = sky(Mode::Needles);
    let dark = frame(&forest, 0., 0.);
    let light = frame(&forest, 1., 0.);
    assert_eq!((dark.len(), light.len()), (30, 100));
    assert!(light.starts_with(&dark));
    assert!(dark.iter().all(|(r, _)| r.w * r.h == 3.));
    assert!(light[30..].iter().all(|(r, _)| (r.w, r.h) == (2., 2.)));
}

#[test]
fn wind_carries_alternating_sand_streaks() {
    let dust = frame(&sky(Mode::Dust), 1., 0.);
    assert_eq!(dust.len(), 60);
    for (i, (r, c)) in dust.iter().enumerate() {
        assert!(r.h == 1. && (3.0..=5.).contains(&r.w));
        let rgb = if i % 2 == 0 { 0xE8C890 } else { 0xC8A070 };
        assert_eq!(c.alpha(1.), Rgba::opaque(rgb));
    }
}

#[test]
fn volcanic_heat_makes_embers_larger_and_lifts_them_faster() {
    let cold = frame(&sky(Mode::Embers), 1., 0.);
    let mut eruption = Weather::default();
    eruption.step(1., Mode::Embers, true, 1.);
    let hot = frame(&eruption, 1., 1.);
    assert_eq!((cold.len(), hot.len()), (70, 70));
    assert!(hot
        .iter()
        .any(|(_, c)| c.alpha(1.) == Rgba::opaque(0x8A7E7A)));
    for ((a, tint), (b, color)) in cold.iter().zip(hot) {
        assert_eq!((b.x, b.w, b.h, color), (a.x, a.w + 2., a.h + 2., *tint));
        // За секунду разница равна двум скоростям споры, с переходом через край.
        assert!((7.0..=26.).contains(&(a.y - b.y).rem_euclid(360.)));
    }
}
