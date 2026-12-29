//! Живые кнопки: нажатая светится и гаснет, а новая страница, прокрутка и чужая кнопка её не зажигают.
use super::*;
use crate::{
    scene::tests::{live, terrace},
    screen::{Device, Screen},
    Action,
};
use mur_glitch_core::{catalog::Machine, worldgen::Cell};

/// Котик на телефоне: кадр шире обычного, и окна стоят посередине.
fn phone() -> Scene {
    let screen = Screen {
        size: (2400, 1080),
        dpi: 420,
        insets: [96, 0, 0, 0],
    };
    let mut scene = terrace();
    scene.fit(screen.frame(), Device::Touch);
    scene
}

/// Где в кадре эта кнопка. Ищем, как палец: по точкам.
fn place(scene: &mut Scene, which: &str) -> Area {
    let (wide, tall) = scene.shape.size;
    let points = (0..tall * wide / 16).map(|i| (i * 4 % wide, i * 4 / wide * 4));
    let mut seen: Vec<Button> = Vec::new();
    for at in points {
        scene.pointer = at;
        if let Some(button) = scene.button_under() {
            if button.1 == which {
                return button.0;
            }
            if !seen.contains(&button) {
                seen.push(button);
            }
        }
    }
    panic!("нет кнопки {which}: {seen:?}");
}

/// Цвет края кнопки и её угла, куда слова не заходят.
fn seen(scene: &mut Scene, Area(x, y, wide, tall): Area) -> [u32; 2] {
    let dots = scene.shot();
    let dot = |x: i32, y: i32| dots[(y * scene.shape.size.0 + x) as usize];
    [dot(x + wide / 2, y + tall - 1), dot(x + 4, y + tall - 4)]
}

fn shines(scene: &Scene) -> bool {
    scene.pressed.is_some()
}

#[test]
fn a_pressed_button_shines_in_any_window_and_then_fades() {
    type Open = fn(&mut Scene);
    const DESK: Cell = Cell { x: 101, y: 13 };
    let windows: [(&str, Option<Machine>, Open); 7] = [
        ("Cell(Bag(9))", None, |scene| scene.open_window(None)),
        ("Cell(Chest(5))", Some(Machine::Chest), |scene| {
            scene.open_window(Some(DESK));
        }),
        ("Shelf(Letters)", None, |scene| {
            scene.choose(Action::Journal)
        }),
        ("Some(Teach(true))", Some(Machine::Neuron), |scene| {
            scene.open_neuron(DESK);
        }),
        ("Slow", Some(Machine::Clockwork), |scene| {
            scene.open_clockwork(DESK);
        }),
        ("Color(2)", Some(Machine::Screen), |scene| {
            scene.open_display(DESK);
        }),
        ("Sound", None, |scene| {
            scene.open_pause();
            let settings = place(scene, "Turn(Settings)");
            scene.press_window(settings.middle(), false, false);
            scene.release_window();
        }),
    ];
    for (which, machine, open) in windows {
        let mut scene = phone();
        if let Some(machine) = machine {
            scene.world.build(machine, DESK).unwrap();
        }
        live(&mut scene, 0.2);
        open(&mut scene);
        let area = place(&mut scene, which);
        let before = seen(&mut scene, area);
        scene.press_window(area.middle(), false, false);
        let held = seen(&mut scene, area);
        assert!(held[0] != before[0] && held[1] != before[1], "{which}");
        // Пока палец на кнопке, она светится сколько угодно, а без него — ещё миг.
        live(&mut scene, 1.);
        assert!(scene.pressed.as_ref().unwrap().age == 0., "{which}");
        scene.release_window();
        live(&mut scene, FADES / 2.);
        let fading = seen(&mut scene, area);
        assert!(fading[0] != held[0] && fading[0] != before[0], "{which}");
        live(&mut scene, FADES);
        assert!(!shines(&scene), "{which}");
    }
}

#[test]
fn a_new_page_or_a_closed_window_is_not_lit() {
    let mut scene = phone();
    scene.open_pause();
    let settings = place(&mut scene, "Turn(Settings)");
    scene.press_window(settings.middle(), false, false);
    assert!(!shines(&scene), "на новой странице этой кнопки нет");
    scene.release_window();
    scene.step_back();
    let resume = place(&mut scene, "Resume");
    scene.press_window(resume.middle(), false, false);
    assert!(!scene.has_window() && !shines(&scene));
}

#[test]
fn a_leafed_list_goes_dark_and_a_lost_finger_does_not_stick() {
    let mut scene = phone();
    scene.open_window(None);
    let (x, y) = place(&mut scene, "Line(0)").middle();
    scene.press_window((x, y), false, false);
    // Палец дрожит, но это ещё нажатие.
    scene.slide_window((x + SWIPE / 2, y));
    assert!(shines(&scene));
    scene.slide_window((x, y - 3 * SWIPE));
    assert!(!shines(&scene), "список уже листают");
    scene.release_window();
    assert!(!shines(&scene));

    // Касание отменила система: отпускания не будет.
    let cell = place(&mut scene, "Cell(Bag(9))");
    scene.press_window(cell.middle(), false, false);
    scene.drop_fingers();
    live(&mut scene, FADES);
    assert!(!shines(&scene));
    // Мимо кнопок светиться нечему.
    scene.press_window((1, 1), false, false);
    assert!(!shines(&scene));
}

#[test]
fn a_gamepad_lights_the_button_in_its_frame() {
    let mut scene = terrace();
    scene.play_with(Device::Gamepad);
    scene.open_window(None);
    scene.steer((0, 1));
    assert!(scene.is_steered());
    let area = scene.button_under().unwrap().0;
    let before = seen(&mut scene, area);
    scene.press_steered(false, false);
    assert!(seen(&mut scene, area) != before);
    live(&mut scene, 2. * FADES);
    assert!(!shines(&scene));
}
