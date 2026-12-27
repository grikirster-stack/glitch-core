//! Сверка событий и каждого кадра GlitchFx по tools/glitch_reference.gd.
mod common;

use common::Recording;
use mur_glitch_core::{
    glitch::{Frame, Glitch, Kind, View},
    math::Vec2,
};
use std::collections::BTreeSet;

fn main() {
    let mut recording = Recording::open();
    let seeds = recording.u8();
    let mut total = 0;
    for _ in 0..seeds {
        let seed = u64::from(recording.u16());
        let mut glitch = Glitch::new(seed);
        let mut shaders = BTreeSet::new();
        let mut flashes = BTreeSet::new();
        let mut stats = [0_u16; 3];
        for i in 0.. {
            let op = recording.u8();
            if op == 0 {
                break;
            }
            let view = View {
                size: point(&mut recording),
                origin: point(&mut recording),
                zoom: recording.f32(),
            };
            let at = format!("Сид {seed}, действие {i}");
            match op {
                1 => {
                    let kind = Kind::ALL[usize::from(recording.u8())];
                    let pos = point(&mut recording);
                    let now = recording.f64();
                    let calm = recording.u8() != 0;
                    let fired = glitch.fire(kind, pos, now, calm, view);
                    assert_eq!(
                        fired,
                        recording.u8() != 0,
                        "{at}, {} в {pos:?}, время {now}, спокойно {calm}",
                        kind.id()
                    );
                    if !fired {
                        stats[2] += 1;
                    } else if calm {
                        stats[1] += 1;
                        flashes.insert(kind.id());
                    } else {
                        stats[0] += 1;
                        shaders.insert(kind.id());
                    }
                }
                2 => glitch.step(recording.f64()),
                3 => glitch.stop(),
                4 => glitch.reset(),
                _ => panic!("{at}, неизвестное действие {op}"),
            }
            check(&mut recording, glitch.frame(view), &at);
            total += 1;
        }
        let expected: [u16; 3] = std::array::from_fn(|_| recording.u16());
        assert_eq!(stats, expected, "Сид {seed}, шейдер, вспышка и отказы");
        assert_eq!(shaders.len(), Kind::ALL.len(), "Мало эффектов {shaders:?}");
        assert_eq!(flashes.len(), 2, "Спокойные вспышки {flashes:?}");
        assert!(stats[2] > 0, "Не было отказов");
    }
    recording.finish();
    assert_eq!(seeds, 3);
    println!("Глитч совпал — сидов {seeds}, состояний {total}");
}

fn point(recording: &mut Recording) -> Vec2 {
    Vec2 {
        x: recording.f32(),
        y: recording.f32(),
    }
}

fn check(recording: &mut Recording, frame: Option<Frame>, at: &str) {
    let name = recording.text();
    let Some(frame) = frame else {
        assert!(name.is_empty(), "{at}, нет эффекта {name}");
        return;
    };
    assert_eq!(frame.kind.id(), name, "{at}, вид эффекта");
    assert_eq!(frame.calm, recording.u8() != 0, "{at}, спокойная вспышка");
    let near = |field, got: f32, expected: f32| {
        assert!(
            (got - expected).abs() <= 1e-6,
            "{at}, {name}, {field} в Godot {expected}, в Rust {got}"
        );
    };
    if frame.calm {
        let color = frame.tint();
        let ink = recording.color();
        near("красный", color.r, ink.r);
        near("зелёный", color.g, ink.g);
        near("синий", color.b, ink.b);
        near("альфа", frame.alpha(), ink.a);
        return;
    }
    assert_eq!(frame.seed, u32::from(recording.u16()), "{at}, {name}, узор");
    assert_eq!(frame.center, point(recording), "{at}, {name}, центр");
    near("strength", frame.strength, recording.f32());
    near("blocks", frame.blocks, recording.f32());
    near("tear", frame.tear, recording.f32());
    near("px", frame.px, recording.f32());
    near("radius", frame.radius, recording.f32());
}
