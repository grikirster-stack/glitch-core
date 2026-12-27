//! Погода по tools/weather_reference.gd. Сравниваем каждый прямоугольник
//! SnowFx, включая полупрозрачные перекладины снежинок и свет светлячков.
mod common;

use common::Recording;
use mur_glitch_core::{
    canvas::Rect,
    catalog::Rgba,
    math::Vec2,
    terrain::Biome,
    weather::{wanted, Mode, Weather},
};
use std::collections::BTreeSet;

fn main() {
    let mut recording = Recording::open();
    let surface: Vec<_> = (0..recording.u16()).map(|_| recording.u8()).collect();
    let mut weather = Weather::default();
    let frames = recording.u16();
    let mut skies = BTreeSet::new();
    let mut heats = BTreeSet::new();
    let mut sizes = BTreeSet::new();
    let mut total = 0;
    for frame in 0..frames {
        let name = recording.text();
        let biome = Biome::ALL.into_iter().find(|b| b.id() == name).unwrap();
        let setting = recording.text();
        let dt = recording.f64();
        let daylight = recording.f64();
        let heat = recording.f64();
        let eye = (recording.u8() != 0).then(|| Vec2 {
            x: recording.f32(),
            y: recording.f32(),
        });
        let size = Vec2 {
            x: recording.f32(),
            y: recording.f32(),
        };
        let mode = Mode::of(biome, &setting);
        let outside = wanted(&surface, eye);
        let at = (frame, biome, setting, dt, eye, size, daylight, heat);
        assert_eq!(mode.id(), recording.text(), "Погода {at:?}");
        assert_eq!(
            outside && mode != Mode::Clear,
            recording.u8() != 0,
            "Видимость {at:?}"
        );
        weather.step(dt, mode, outside, heat);
        let fade = recording.f64();
        assert!(
            (weather.fade() - fade).abs() < 1e-10,
            "{at:?}, видимость в Godot {fade}, в Rust {}",
            weather.fade()
        );
        let count = usize::from(recording.u16());
        let mut drawn = 0;
        weather.draw(size, daylight, heat, |rect, color| {
            assert!(drawn < count, "{at:?}, лишняя команда {drawn}");
            assert_eq!(recording.u8(), 0, "{at:?}, ожидался прямоугольник");
            let [x, y, w, h] = std::array::from_fn(|_| recording.f32());
            let expected = Rect::new(x, y, w, h);
            assert_eq!(rect, expected, "{at:?}, прямоугольник {drawn}");
            let ink = recording.color();
            assert!(
                same_color(color, ink),
                "{at:?}, цвет {drawn} в Godot {ink:?}, в Rust {color:?}"
            );
            drawn += 1;
        });
        assert_eq!(drawn, count, "{at:?}, число прямоугольников");
        total += drawn;
        if drawn > 0 {
            sizes.insert((size.x.to_bits(), size.y.to_bits()));
            skies.insert((mode.id(), daylight < 0.2));
            if mode == Mode::Embers {
                heats.insert((heat * 4.).round() as u8);
            }
        }
    }
    recording.finish();
    assert_eq!(sizes.len(), 16, "Четыре экрана при четырёх масштабах HUD");
    assert_eq!(skies.len(), 12, "Шесть видов погоды днём и ночью {skies:?}");
    assert_eq!(heats.len(), 5, "Жар вулкана от 0 до 1 {heats:?}");
    println!("Погода совпала — кадров {frames}, прямоугольников {total}");
}

fn same_color(a: Rgba, b: Rgba) -> bool {
    [a.r - b.r, a.g - b.g, a.b - b.b, a.a - b.a]
        .iter()
        .all(|d| d.abs() <= 1. / 255.)
}
