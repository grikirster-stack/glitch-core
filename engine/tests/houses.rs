//! Домики без Godot: отпечаток сверенных фасадов и то, чем живёт улица.
//! Сотни домов с настоящим рисунком игры сверяет examples/verify_houses.rs.
use mur_glitch_core::{
    art::{Atlas, Style},
    canvas::{Canvas, Draw},
    houses::{Facade, Moment},
    terrain::Biome,
    worldgen::{
        house::{House, Kind},
        World,
    },
};

const BAKERY: u8 = 10;

fn atlas() -> Atlas {
    Atlas::new(&[Style::default(); 8])
}

fn drawn(facade: &Facade, time: f64) -> Vec<Draw> {
    let mut canvas = Canvas::default();
    let moment = Moment {
        time,
        ..Moment::default()
    };
    facade.draw(&mut canvas, moment);
    canvas.list
}

#[test]
fn facades_keep_the_bytes_checked_against_godot() {
    // Отпечаток снят, когда verify_houses совпал с игрой. Изменили рисунок намеренно —
    // сначала снова сверьте его с Godot, потом обновите число.
    let atlas = atlas();
    let mut hash = 0xcbf2_9ce4_8422_2325_u64;
    for biome in Biome::ALL {
        for style in 0..=BAKERY {
            let house = House::draft(style, style == 8, 31337 + i64::from(style), 14, biome);
            let list = drawn(&Facade::new(&house, biome, &atlas), 0.);
            let Some(Draw::Picture { image, .. }) = list.first() else {
                panic!("первым рисуется фасад");
            };
            for byte in image.pixels.iter().flatten() {
                hash = (hash ^ u64::from(*byte)).wrapping_mul(0x0100_0000_01b3);
            }
        }
    }
    assert_eq!(hash, 0xd639_5882_fcb6_ca0b);
}

#[test]
fn every_village_roof_can_be_reached() {
    // Прыжок котика с подтягиванием берёт 54 точки, по уступу он идёт до самого верха.
    let atlas = atlas();
    for biome in Biome::ALL {
        let land = World::generate(31337, biome);
        for lot in &land.houses {
            let house = &lot.house;
            if matches!(house.kind, Kind::Scout | Kind::Town | Kind::Hall) {
                continue;
            }
            let ledges = Facade::new(house, biome, &atlas).ledges();
            let mut spans: Vec<(f32, f32)> = ledges
                .iter()
                .map(|ledge| {
                    let heights = ledge.line.iter().map(|point| -point.y);
                    let low = heights.clone().fold(f32::INFINITY, f32::min);
                    (low, heights.fold(0., f32::max))
                })
                .collect();
            spans.sort_by(|a, b| a.0.total_cmp(&b.0));
            let climbed = spans.iter().fold(0_f32, |height, &(low, high)| {
                if low <= height + 54.5 {
                    height.max(high)
                } else {
                    height
                }
            });
            let top = house.blocks.iter().map(|block| block.rows.1).max().unwrap();
            let name = format!("{:?}, {}", house.kind, biome.id());
            assert!(climbed >= (top * 16) as f32, "{name}: {climbed}");
        }
    }
}

#[test]
fn smoke_rises_and_only_windows_burn_at_night() {
    let atlas = atlas();
    let house = House::draft(1, false, 31337, 14, Biome::Meadow);
    let facade = Facade::new(&house, Biome::Meadow, &atlas);
    let (first, later) = (drawn(&facade, 0.), drawn(&facade, 0.4));
    assert_eq!(first[0], later[0], "фасад один и тот же");
    assert_ne!(first[1..], later[1..], "дымок и блики шевелятся");

    let mut canvas = Canvas::default();
    facade.draw_lit(&mut canvas, Moment::default());
    let windows: Vec<_> = house
        .windows
        .iter()
        .map(|w| (w.x, w.y, w.size as f32))
        .collect();
    for draw in &canvas.list {
        let area = draw.bounds();
        let (x, y) = (area.x + area.w / 2., area.y + area.h / 2.);
        let inside = windows.iter().any(|&(left, top, size)| {
            (left - size..=left + size).contains(&x) && (top - size..=top + size).contains(&y)
        });
        assert!(inside, "ночью светится не окно: {area:?}");
    }
    assert!(canvas.list.len() > windows.len());
}
