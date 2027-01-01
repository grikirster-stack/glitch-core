//! Сверка вида в телескоп с Godot по свежей выгрузке tools/telescope_reference.gd: Мурра точка
//! в точку, небо с огоньками семёрки, маршрут, метки и падающая звезда команда в команду.
mod common;

use common::Recording;
use mur_glitch_core::{
    canvas::Canvas,
    math::Vec2,
    telescope::{Choir, Lens, News, Shot, Telescope, View},
    terrain::Biome,
};

fn main() {
    let mut recording = Recording::open();
    let mut canvas = Canvas::default();
    let mut telescope = Telescope::default();
    let views = recording.u16();
    let mut commands = 0;
    for number in 0..views {
        let point = |recording: &mut Recording| Vec2 {
            x: recording.f32(),
            y: recording.f32(),
        };
        let lens = Lens {
            center: point(&mut recording),
            radius: recording.f64(),
        };
        let time = recording.f64();
        let [night, calm, chosen, here, target, visited, open, known, news, voices, newborn, planted, falls] =
            std::array::from_fn(|_| recording.u8());
        let bits = |bits: u8| std::array::from_fn(|i| bits >> i & 1 == 1);
        let land = |number: u8| Biome::ALL[usize::from(number)];
        let shot = (falls == 1).then(|| Shot {
            from: point(&mut recording),
            to: point(&mut recording),
            age: recording.f64(),
        });
        let view = View {
            time,
            is_night: night == 1,
            here: Some(land(here)),
            target: target.checked_sub(1).map(land),
            chosen: Some(land(chosen)),
            visited: bits(visited),
            known: bits(known),
            open: bits(open),
            news: News {
                breathes: news & 1 != 0,
                knocks: news & 2 != 0,
                is_cat: news & 4 != 0,
            },
            cradle: None,
            choir: Choir {
                voices,
                newborn: Some(newborn).filter(|&light| light > 0),
                planted: Some(planted).filter(|&light| light > 0),
            },
            is_calm: calm == 1,
            star: None,
            specks: [None; 8],
            shot,
            flick: None,
        };
        canvas.clear();
        telescope.draw(&mut canvas, lens, &view);
        commands += recording.check(&canvas, format!("вид {number}: {view:?}"));
    }
    recording.finish();
    println!("Godot и Rust нарисовали одинаково: видов {views}, команд {commands}");
}
