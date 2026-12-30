//! Рисунок неба без Godot. Цвета и силуэты сверяет examples/verify_sky.rs, а сам рисунок
//! повторяет шейдер игры: видеокарты в CI нет, поэтому здесь его отпечаток.
use mur_glitch_core::{sky::Sky, terrain::Biome, world::Clock};

const DAY: f64 = 0.5;
const DUSK: f64 = 0.66;
const NIGHT: f64 = 0.95;
/// Под утро сонные окна города загораются снова.
const DAWN: f64 = 0.;

fn sky(biome: Biome, size: (i32, i32), time: f64) -> Sky {
    let clock = Clock {
        time,
        ..Clock::default()
    };
    Sky::new(biome, None, size, &clock)
}

fn picture(sky: &Sky, (width, height): (i32, i32), corner: (i32, i32)) -> Vec<u32> {
    let mut pixels = vec![0; (width * height) as usize];
    sky.draw(&mut pixels, height, corner, 77.5);
    pixels
}

#[test]
fn sky_keeps_the_picture_checked_against_the_game() {
    // Отпечаток снят, когда 224 кадра во всех краях и часах разошлись со снимком видеокарты
    // не больше чем на единицу цвета. Меняете рисунок — сначала снова сравните его с игрой.
    let mut hash = 0xcbf2_9ce4_8422_2325_u64;
    let mut add = |dots: &[u32]| {
        for byte in dots.iter().flat_map(|dot| dot.to_le_bytes()) {
            hash = (hash ^ u64::from(byte)).wrapping_mul(0x0100_0000_01b3);
        }
    };
    for (i, biome) in (0..).zip(Biome::ALL) {
        for time in [DAY, DUSK, NIGHT, DAWN] {
            let sky = sky(biome, (640, 360), time);
            add(&picture(&sky, (640, 360), (i * 977, 520 + i * 9)));
            for depth in 0..3 {
                add(&sky.wall((300 + i, 90), depth));
            }
        }
    }
    assert_eq!(hash, FINGERPRINT);
}

const FINGERPRINT: u64 = 0xa896_aa49_b65a_6f56;

#[test]
fn sky_fills_only_the_rows_it_was_asked_for() {
    let size = (640, 360);
    let sky = sky(Biome::Forest, size, DUSK);
    let whole = picture(&sky, size, (4000, 600));
    assert!(whole.iter().all(|dot| dot >> 24 == 255), "в небе дыра");
    let mut part = vec![7; whole.len()];
    sky.draw(&mut part, 200, (4000, 600), 77.5);
    let edge = 200 * 640;
    assert_eq!(part[..edge], whole[..edge]);
    assert!(part[edge..].iter().all(|&dot| dot == 7));
    sky.draw(&mut part, -40, (4000, 600), 77.5);
    assert_eq!(part[..edge], whole[..edge]);
}

#[test]
fn sky_fits_any_screen_and_any_corner_of_the_world() {
    // Телефон стоя, планшет, широкий экран и нечётная ширина. Маски короче кадра повторяются.
    for size in [(200, 433), (480, 360), (1001, 300)] {
        let sky = sky(Biome::City, size, NIGHT);
        for corner in [(0, 0), (9000, 0), (5000, 2600), (3, 700)] {
            let pixels = picture(&sky, size, corner);
            assert!(
                pixels.iter().all(|dot| dot >> 24 == 255),
                "{size:?} {corner:?}"
            );
        }
    }
}

#[test]
fn night_comes_and_goes_through_the_same_dusk() {
    let light = |time| sky(Biome::Meadow, (64, 36), time).hour().ambient.r;
    assert!(light(DAY) > light(DUSK) && light(DUSK) > light(NIGHT));
    // Одно и то же небо, пока время идёт, и новое, созданное сразу в этот час.
    let mut turned = sky(Biome::Hell, (320, 180), DAY);
    let mut clock = Clock::default();
    for time in [0.6, DUSK, 0.7, NIGHT, 0.1, 0.24, DAY, DUSK] {
        clock.time = time;
        turned.turn(&clock);
    }
    let fresh = sky(Biome::Hell, (320, 180), DUSK);
    let corner = (2000, 640);
    assert_eq!(turned.hour(), fresh.hour());
    assert_eq!(
        picture(&turned, (320, 180), corner),
        picture(&fresh, (320, 180), corner)
    );
    assert_eq!(turned.wall((40, 120), 1), fresh.wall((40, 120), 1));
}
