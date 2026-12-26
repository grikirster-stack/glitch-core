//! Сверка домиков со свежей выгрузкой tools/houses_reference.gd: фасад до байта, всё, что
//! шевелится поверх него, ночные окна и уступы, на которых стоит котик.
mod common;

use common::Recording;
use mur_glitch_core::{
    art::{Atlas, Style},
    canvas::{Canvas, Draw},
    houses::{lamp_post, well_lid, Facade, Moment},
    math::Vec2,
    pixels::Image,
    terrain::Biome,
    worldgen::house::{House, Kind},
};

fn main() {
    let mut recording = Recording::open();
    let atlas = Atlas::new(&[Style::default(); 8]);
    let count = usize::from(recording.u16());
    let (mut wrong, mut commands, mut ledges) = (0, 0, 0);
    for number in 0..count {
        let [biome, style, hall, budget, secret] = recording.bytes();
        let seed = i64::from_le_bytes(recording.bytes());
        let moment = Moment {
            time: recording.f64(),
            day: recording.f64(),
            has_secret: secret != 0,
        };
        let biome = Biome::ALL[usize::from(biome)];
        let house = House::draft(style, hall != 0, seed, budget.into(), biome);
        let name = format!(
            "дом {number}: {:?}, {}, сид {seed}, участок {budget}",
            house.kind,
            biome.id()
        );
        let facade = Facade::new(&house, biome, &atlas);
        let mut canvas = Canvas::default();
        facade.draw(&mut canvas, moment);
        if house.kind == Kind::Scout {
            canvas.move_to(Vec2::new(160., -96.));
            well_lid(&mut canvas);
        }
        let godot = recording.images[number].clone();
        if !same_picture(&name, &godot, &mut canvas) {
            wrong += 1;
        }
        commands += recording.check(&canvas, format!("{name}, живое"));
        let mut canvas = Canvas::default();
        facade.draw_lit(&mut canvas, moment);
        commands += recording.check(&canvas, format!("{name}, ночные окна"));
        ledges += same_ledges(&name, &mut recording, &facade);
    }
    for side in [1, -1] {
        let mut canvas = Canvas::default();
        lamp_post(&mut canvas, side);
        commands += recording.check(&canvas, format!("столбик фонаря, сторона {side}"));
    }
    recording.finish();
    assert_eq!(wrong, 0, "фасадов с расхождением");
    println!(
        "Домики Godot и Rust совпали: {count}, команд поверх фасада {commands}, уступов {ledges}"
    );
}

/// Сравнивает фасады точка за точкой. Разошлись — показывает, где, и кладёт на холст чужой,
/// чтобы проверить остальное.
fn same_picture(name: &str, godot: &Image, canvas: &mut Canvas) -> bool {
    let Some(Draw::Picture { image, .. }) = canvas.list.first_mut() else {
        panic!("{name}: первым рисуется не фасад")
    };
    let size = |image: &Image| (image.width, image.height);
    assert_eq!(size(godot), size(image), "{name}: размер фасада");
    let wrong: Vec<_> = (0..godot.pixels.len())
        .filter(|&i| godot.pixels[i] != image.pixels[i])
        .map(|i| (i as i32 % godot.width, i as i32 / godot.width, i))
        .collect();
    let Some(&(x, y, i)) = wrong.first() else {
        return true;
    };
    let last = wrong.iter().map(|&(x, _, _)| x).max().unwrap();
    let left = wrong.iter().map(|&(x, _, _)| x).min().unwrap();
    println!(
        "{name}: точек {} в столбцах {left}..{last}, рядах {y}..{}; ({x}, {y}) — Godot {:?}, Rust {:?}",
        wrong.len(),
        wrong[wrong.len() - 1].1,
        godot.pixels[i],
        image.pixels[i]
    );
    *image = godot.clone().into();
    false
}

fn same_ledges(name: &str, recording: &mut Recording, facade: &Facade) -> usize {
    let ledges = facade.ledges();
    assert_eq!(usize::from(recording.u8()), ledges.len(), "{name}: уступов");
    for (i, ledge) in ledges.iter().enumerate() {
        let snowy = recording.u8() != 0;
        let line: Vec<Vec2> = (0..recording.u8())
            .map(|_| Vec2 {
                x: recording.f32(),
                y: recording.f32(),
            })
            .collect();
        assert_eq!(
            (&line, snowy),
            (&ledge.line, ledge.snowy),
            "{name}: уступ {i}"
        );
    }
    ledges.len()
}
