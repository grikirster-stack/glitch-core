//! Покадровая сверка белки и её ветвей по tools/squirrel_reference.gd.
mod common;

use common::Recording;
use mur_glitch_core::{canvas::Canvas, flora::Squirrel, math::Vec2};
use std::collections::BTreeSet;

fn main() {
    let mut recording = Recording::open();
    let mut canvas = Canvas::default();
    let trees = recording.u16();
    let frames = recording.u16();
    let mut forms = BTreeSet::new();
    let mut commands = 0;
    for _ in 0..trees {
        let number = usize::from(recording.u16());
        let form = recording.text();
        assert_eq!(number % 4, 1, "На ели {number} нет белки");
        let mut squirrel = Squirrel::new(number);
        let mut alone = 0.;
        let mut nearby = BTreeSet::new();
        let mut boundary = false;
        for frame in 0..frames {
            let time = recording.f64();
            let dt = recording.f64();
            let sway = recording.f64();
            let hero = (recording.u8() != 0).then(|| Vec2 {
                x: recording.f32(),
                y: recording.f32(),
            });
            let cone = hero.is_some() && recording.u8() != 0;
            if let Some(at) = hero {
                boundary |= at.length() == 80.;
                if at.length() < 80. && at.x != 0. {
                    nearby.insert((at.x > 0., cone));
                }
            } else if nearby.is_empty() {
                alone += dt;
            }
            squirrel.step(time, hero, cone, dt);
            canvas.clear();
            squirrel.draw(&mut canvas, sway);
            let at = (&form, number, frame, time, dt, hero, cone, sway);
            let count = recording.check(&canvas, at);
            assert!(count > 0, "{at:?}, нет команд рисования");
            commands += count;
        }
        assert!(alone >= 18., "{form}, нет полного цикла без героя");
        assert!(boundary, "{form}, нет проверки на расстоянии 80");
        assert_eq!(nearby.len(), 4, "{form}, подходы с шишкой и без");
        forms.insert(form);
    }
    recording.finish();
    assert_eq!(forms.len(), 3, "Проверены не все формы елей: {forms:?}");
    println!("Белки: деревьев {trees}, кадров на дерево {frames}, команд {commands}");
}
