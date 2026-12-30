//! Замер, а не проверка: за сколько считается и рисуется кадр телефона и на что уходит время.
use super::*;
use crate::screen::Screen;
use mur_glitch_core::catalog::balance::DAY_LENGTH;
use std::time::{Duration, Instant};

/// Экран 20:9, как у нынешних телефонов.
const PHONE: Screen = Screen {
    size: (2400, 1080),
    dpi: 440,
    insets: [0; 4],
};

/// Части кадра по порядку.
const PARTS: [&str; 4] = ["шаг", "фигуры", "мир", "плашки"];

/// Откуда смотрят. В пути камера то отъезжает, то возвращается, как от щипка.
const VIEWS: [&str; 3] = ["вблизи", "издалека", "в пути"];

/// Столько кадров камера едет в одну сторону.
const WAY: usize = 20;

/// Рождение котика в таком краю. `zoom` — на сколько ступеней ближе обычного.
fn arrival(gallery: &Rc<Gallery>, biome: Biome, is_night: bool, zoom: f64) -> Scene {
    let player = worlds::player(&Profile::read(&ConfigFile::default()), Device::Touch);
    let mut world = GameWorld::new(31337, biome, player);
    if is_night {
        world.clock.seconds = DAY_LENGTH * 0.8;
    }
    let mut scene = Scene::new(Rc::clone(gallery), world, Look(0), None);
    scene.fit(PHONE.frame(), Device::Touch);
    scene.zoom_by(zoom);
    // Камера доедет, снег разлетится, и дальше все кадры похожи.
    for _ in 0..180 {
        scene.step(|_| false, Press::default());
        scene.step_effects(STEP);
    }
    scene
}

/// Обычное время каждой части в микросекундах (половина кадров быстрее, половина медленнее) и отпечаток всех
/// рисунков: быстрый код обязан рисовать то же самое.
#[inline(never)]
fn measure(scene: &mut Scene, frames: usize, travels: bool) -> ([u128; PARTS.len()], u64) {
    let (mut pixels, mut front) = (Vec::new(), Vec::new());
    let mut spent = [const { Vec::new() }; PARTS.len()];
    let mut print = 0u64;
    for frame in 0..frames {
        if travels && frame % WAY == 0 {
            scene.zoom_by(if frame / WAY % 2 == 0 { -1. } else { 1. });
        }
        let mut last = Instant::now();
        let mut lap = |part: usize| {
            let now = Instant::now();
            spent[part].push(now - std::mem::replace(&mut last, now));
        };
        scene.step(|_| false, Press::default());
        scene.step_effects(STEP);
        lap(0);
        scene.settle();
        lap(1);
        let grain = scene.grain();
        let size = (scene.shape.size.0 * grain, scene.shape.size.1 * grain);
        pixels.resize((size.0 * size.1) as usize, 0);
        let mut canvas = Paper::new(&mut pixels, size);
        scene.draw_land(&mut canvas);
        lap(2);
        if grain == 1 {
            scene.draw_front(&mut canvas);
        } else {
            canvas.draw_coarse(&mut front, |canvas| scene.draw_front(canvas));
        }
        lap(3);
        for &dot in &pixels {
            print = (print ^ u64::from(dot)).wrapping_mul(0x100_0000_01b3);
        }
    }
    let usual = spent.map(|mut times: Vec<Duration>| {
        times.sort_unstable();
        times[times.len() / 2].as_micros()
    });
    (usual, print)
}

/// Из `MUR_SPEED` берёт число кадров и, через двоеточие, место: «300:Forest ночь издалека».
#[test]
#[ignore = "замер, а не проверка"]
fn how_long_a_frame_takes() {
    let asked = std::env::var("MUR_SPEED").unwrap_or_default();
    let (frames, place) = asked.split_once(':').unwrap_or((&asked, ""));
    let frames = frames.parse().unwrap_or(120);
    let gallery = Rc::new(Gallery::new());
    println!(
        "{:26} {}",
        "мкс",
        PARTS.map(|part| format!("{part:>8}")).concat()
    );
    for view in VIEWS {
        for biome in Biome::ALL {
            for (is_night, hour) in [(false, "день"), (true, "ночь")] {
                let name = format!("{biome:?} {hour} {view}");
                if !place.is_empty() && name != place {
                    continue;
                }
                let zoom = if view == "издалека" { -1. } else { 0. };
                let mut scene = arrival(&gallery, biome, is_night, zoom);
                let (spent, print) = measure(&mut scene, frames, view == "в пути");
                let spent = spent.map(|time| format!("{time:>8}")).concat();
                println!("{name:26} {spent}  {print:016x}");
            }
        }
    }
}
