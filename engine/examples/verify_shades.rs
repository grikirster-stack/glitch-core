//! Сверка рисунка теней с Godot по свежей выгрузке tools/shades_reference.gd.
mod common;

use common::Recording;
use mur_glitch_core::{
    body::Space,
    canvas::Canvas,
    cat::{Look, Pose, Stance},
    catalog::Catalog,
    math::Vec2,
    night::Shadow,
    shades::{self, Shade},
    terrain::{Biome, HEIGHT, WIDTH},
    world::Bot,
};

fn main() {
    let mut recording = Recording::open();
    let mut canvas = Canvas::default();
    let mut commands = 0;
    let catalog = Catalog::new(Biome::Meadow);
    let tiles = recording.bytes::<{ WIDTH * HEIGHT }>();
    let space = Space {
        catalog: &catalog,
        tiles: &tiles,
    };
    let count = recording.u16();
    for _ in 0..count {
        let biome = Biome::ALL[usize::from(recording.u8())];
        let kind = Shadow::ALL[usize::from(recording.u8())];
        let [chases, right, stunned, frozen, grounded, steals, hero_right, air, called] =
            std::array::from_fn(|_| recording.u8() == 1);
        let spy = usize::from(recording.u8());
        let side = |right| if right { 1 } else { -1 };
        let look = Look(recording.u16());
        let at = Vec2 {
            x: recording.f32(),
            y: recording.f32(),
        };
        let walks = recording.f32().abs() > 10.;
        let [phase, life, walk, breath, speed] = std::array::from_fn(|_| recording.f64());
        let shade = Shade {
            kind,
            chases,
            facing: side(right),
            walks,
            stunned,
            frozen,
            phase,
            life,
            called,
            listens: false,
            scarf: spy.checked_sub(1).map(|spy| Bot::ALL[spy].scarf()),
        };
        let pose = Pose {
            facing: side(hero_right),
            walk,
            breath,
            speed,
            air,
            work: false,
            crouch: false,
            stance: Stance::Free,
        };
        for calm in [false, true] {
            canvas.clear();
            shades::ground(&mut canvas, &space, kind, at, grounded);
            canvas.move_to(Vec2::default());
            shades::draw_with_calm(&mut canvas, &shade, biome, (look, &pose, None), calm);
            commands += recording.check(&canvas, (shade, biome, look, pose, calm));
        }
        if steals || shade.scarf.is_some() {
            canvas.clear();
            shades::signs(&mut canvas, &shade, steals);
            commands += recording.check(&canvas, ("рыбка в лапах и шарф", shade, steals));
        }
    }
    recording.finish();
    println!("Godot и Rust совпали. Теней {count} в двух режимах, команд рисования {commands}");
}
