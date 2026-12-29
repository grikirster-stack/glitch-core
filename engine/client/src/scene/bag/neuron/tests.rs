use super::*;
use crate::{
    scene::{
        tests::{live, terrace},
        Press,
    },
    screen::Screen,
    Action,
};
use mur_glitch_core::{art::SIZE, catalog::Machine, sound::Sound};

const CELL_AT: Cell = Cell { x: 101, y: 13 };

fn lab() -> Scene {
    let mut scene = terrace();
    scene.world.build(Machine::Neuron, CELL_AT).unwrap();
    live(&mut scene, 0.2);
    let (left, top) = scene.corner();
    let at = (CELL_AT.x * SIZE + 8 - left, CELL_AT.y * SIZE + 8 - top);
    scene.step(
        |a| a == Action::Use,
        Press {
            at,
            ..Press::default()
        },
    );
    assert!(scene.has_window() && scene.neuron.is_some() && !scene.window.open);
    scene
}

fn press(scene: &mut Scene, op: Option<NeuronOp>) {
    let (_, n, layout) = scene.neuron_layout().unwrap();
    let (_, area) = layout
        .buttons(&n)
        .into_iter()
        .find(|&(key, _)| key == op)
        .unwrap();
    scene.press_window(area.middle(), false, false);
    scene.release_window();
}

#[test]
fn lesson_keeps_the_world_running_but_takes_the_controls() {
    let mut scene = lab();
    let x = scene.world.hero.position.x;
    scene.touched = false;
    press(&mut scene, Some(Teach(true)));
    assert!(scene.touched);
    assert!(scene.world.neuron(CELL_AT).unwrap().firing);
    let cue = scene.cues.last().unwrap();
    assert_eq!((cue.sound, cue.volume), (Sound::Pickup, -10.));
    // Правая кнопка не должна стереть урок.
    let (_, n, layout) = scene.neuron_layout().unwrap();
    let reset = layout
        .buttons(&n)
        .into_iter()
        .find(|&(key, _)| key == Some(Reset))
        .unwrap()
        .1;
    scene.press_window(reset.middle(), true, false);
    scene.release_window();
    assert_eq!(scene.world.neuron(CELL_AT), Some(n));
    let note = scene.neuron.as_ref().unwrap().note.clone();
    assert!(note.contains("Входы тёмные"));
    for _ in 0..180 {
        scene.step(|a| a == Action::Right, Press::default());
    }
    assert_eq!(scene.world.hero.position.x, x);
    press(&mut scene, Some(Threshold(1)));
    assert!(!scene.world.neuron(CELL_AT).unwrap().firing);
    live(&mut scene, 2.9);
    assert_eq!(scene.neuron.as_ref().unwrap().note, note);
    live(&mut scene, 0.2);
    assert!(scene.neuron.as_ref().unwrap().note.is_empty());
    scene.choose(Action::Use);
    assert!(!scene.has_window());
    scene.step(|a| a == Action::Use, Press::default());
    assert!(!scene.has_window());
}

#[test]
fn turning_the_phone_preserves_the_lesson_and_the_pad_can_reset() {
    let mut scene = lab();
    for size in [(2400, 1080), (1080, 2400)] {
        let screen = Screen {
            size,
            dpi: 420,
            insets: [38, 62, 18, 24],
        };
        scene.fit(screen.frame(), Device::Touch);
        press(&mut scene, Some(Weight(2, 1)));
        let mut pixels = vec![0; (scene.shape.size.0 * scene.shape.size.1) as usize];
        scene.draw_neuron(
            &mut Canvas::new(&mut pixels, scene.shape.size),
            scene.neuron.as_ref().unwrap(),
        );
        assert!(pixels.contains(&(GOOD | 0xff000000)));
    }
    assert_eq!(scene.world.neuron(CELL_AT).unwrap().weights[2], 2);
    scene.play_with(Device::Gamepad);
    scene.steer((0, 1));
    scene.press_steered(false, false);
    assert_eq!(scene.world.neuron(CELL_AT).unwrap().lessons, 1);
    scene.steer((0, 1));
    scene.steer((0, 1));
    scene.press_steered(false, false);
    let n = scene.world.neuron(CELL_AT).unwrap();
    assert_eq!((n.weights, n.lessons), ([0; 4], 0));
    press(&mut scene, None);
    assert!(!scene.has_window());
}

#[test]
fn moving_beyond_ninety_or_removing_the_machine_closes_the_panel() {
    let mut scene = lab();
    let mut p = center((CELL_AT.x, CELL_AT.y));
    p.x += 90.;
    scene.world.hero.position = p;
    scene.step_neuron();
    assert!(scene.has_window());
    scene.world.hero.position.x += 0.125;
    scene.step_neuron();
    assert!(!scene.has_window());
    scene.world.hero.position = p;
    scene.open_neuron(CELL_AT);
    assert!(scene.neuron.as_ref().unwrap().note.is_empty());
    scene
        .world
        .pick_up(scene.world.building_at(CELL_AT).unwrap())
        .unwrap();
    scene.step_neuron();
    assert!(!scene.has_window());
}

#[test]
fn every_button_can_be_reached_from_every_other_after_rotation() {
    let mut scene = lab();
    for _ in 0..4 {
        for size in [(1280, 720), (2400, 1080), (1080, 2400)] {
            scene.fit(
                Screen {
                    size,
                    ..Screen::default()
                }
                .frame(),
                Device::Gamepad,
            );
            let (_, n, layout) = scene.neuron_layout().unwrap();
            let keys = layout.buttons(&n);
            assert_eq!(keys.len(), 12);
            for (index, &(_, area)) in keys.iter().enumerate() {
                let Area(x, y, w, h) = area;
                for &(_, Area(a, b, u, v)) in &keys[..index] {
                    assert!(
                        x + w <= a || a + u <= x || y + h <= b || b + v <= y,
                        "Кнопки пересекаются в кадре {size:?}, выход {}",
                        n.dir
                    );
                }
                let mut seen = vec![area.middle()];
                for i in 0..keys.len() {
                    let Some(&from) = seen.get(i) else { break };
                    for &way in &STEPS[..4] {
                        scene.window.steered = true;
                        scene.pointer = from;
                        scene.steer(way);
                        if !seen.contains(&scene.pointer) {
                            seen.push(scene.pointer);
                        }
                    }
                }
                assert_eq!(
                    seen.len(),
                    keys.len(),
                    "{size:?} из {area:?}, выход {}",
                    n.dir
                );
            }
        }
        scene
            .world
            .turn(scene.world.building_at(CELL_AT).unwrap())
            .unwrap();
    }
}

/// Уроки, веса, порог и ответы нейрона — на языке игрока.
#[test]
fn the_lesson_speaks_every_language() {
    use crate::scene::tests::proof::{proofread, Proof};
    let ops = [
        Teach(true),
        Teach(false),
        Threshold(1),
        Weight(2, 1),
        Weight(2, -1),
        Reset,
    ];
    proofread(Proof::new("neuron"), lab, |scene, look| {
        look(scene, "open");
        for (number, op) in ops.into_iter().enumerate() {
            press(scene, Some(op));
            look(scene, &format!("op{number}"));
        }
    });
}
