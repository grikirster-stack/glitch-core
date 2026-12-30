use super::*;
use crate::{
    scene::{
        tests::{live, terrace},
        Press,
    },
    screen::{Device, Screen},
    Action,
};
use mur_glitch_core::{art::SIZE, catalog::Machine};

const FIRST: Cell = Cell { x: 101, y: 13 };
const LAST: Cell = Cell { x: 103, y: 13 };
fn lab() -> Scene {
    let mut scene = terrace();
    for x in FIRST.x..=LAST.x {
        scene
            .world
            .build(Machine::Screen, Cell { x, y: FIRST.y })
            .unwrap();
    }
    live(&mut scene, 0.2);
    let (left, top) = scene.corner();
    let at = (FIRST.x * SIZE + 8 - left, FIRST.y * SIZE + 8 - top);
    scene.touched = false;
    scene.step(
        |a| a == Action::Use,
        Press {
            at,
            ..Press::default()
        },
    );
    assert!(scene.has_window() && scene.display.is_some());
    scene
}

fn press(scene: &mut Scene, want: Button) {
    let layout = scene.display_layout().unwrap();
    let r = layout
        .buttons()
        .into_iter()
        .find(|&(key, _)| key == want)
        .unwrap()
        .1;
    scene.press_window(r.middle(), false, false);
    scene.release_window();
}

fn write(scene: &mut Scene, ch: char) {
    press(scene, Button::Letter(Display::index_of(ch).unwrap()));
}

#[test]
fn writing_advances_but_replaces_the_last_letter() {
    let mut s = lab();
    assert_eq!(s.display_layout().unwrap().place, 0);
    press(&mut s, Button::Color(2));
    write(&mut s, 'М');
    write(&mut s, 'Я');
    write(&mut s, 'У');
    write(&mut s, '!');
    let group = s.world.displays(FIRST);
    let word: String = group.iter().map(|d| d.letter().unwrap()).collect();
    assert_eq!(word, "МЯ!");
    assert!(group.iter().all(|d| d.color == 2));
    assert_eq!(group[0].cursor, 3);
    assert_eq!(s.display_layout().unwrap().place, 2);
    press(&mut s, Button::Erase);
    press(&mut s, Button::Erase);
    assert_eq!(s.display_layout().unwrap().place, 1);
    assert_eq!(s.world.display(FIRST).unwrap().cursor, 1);
    press(&mut s, Button::Alphabet);
    write(&mut s, 'Z');
    press(&mut s, Button::Color(4));
    press(&mut s, Button::Paint);
    let group = s.world.displays(FIRST);
    assert!(group.iter().all(|d| d.color == 4 && d.abc == 1));
    assert_eq!(group[1].letter(), Some('Z'));
    press(&mut s, Button::Clear);
    assert!(s.touched);
    assert_eq!(s.world.display(FIRST).unwrap().cursor, 0);
    assert!(s.world.displays(FIRST).iter().all(|d| d.dots == [0; 8]));
    press(&mut s, Button::Close);
    assert!(!s.has_window());
}

#[test]
fn a_stroke_can_cross_cells_but_keeps_its_first_value() {
    let mut s = lab();
    for size in [(2400, 1080), (1080, 2400)] {
        s.fit(
            Screen {
                size,
                dpi: 420,
                insets: [24, 48, 20, 20],
            }
            .frame(),
            Device::Touch,
        );
        press(&mut s, Button::Draw(true));
        let layout = s.display_layout().unwrap();
        let Area(a, b, w, _) = layout.visible(0).unwrap();
        let Area(x, y, _, _) = layout.visible(2).unwrap();
        let other = (x + w - 1, y + w - 1);
        for on in [true, false] {
            s.press_window((a, b), false, false);
            s.slide_window(other);
            s.slide_window((a, b));
            s.release_window();
            s.slide_window((x, y));
            let group = s.world.displays(FIRST);
            assert_eq!(group[0].has_dot(0), on);
            assert_eq!(group[2].has_dot(63), on);
            assert!(!group[2].has_dot(0));
            assert_eq!(group[1].dots, [0; 8]);
            assert_eq!(s.display_layout().unwrap().place, 0);
        }
        let at = layout.key(19).middle();
        s.press_window(at, false, false);
        s.release_window();
        assert!(s.world.display(FIRST).unwrap().has_dot(19));
        press(&mut s, Button::Clear);
    }
}

#[test]
fn the_window_follows_the_original_screen_and_clamps_the_selection() {
    let mut s = lab();
    let last = s.display_layout().unwrap().visible(2).unwrap();
    s.press_window(last.middle(), false, false);
    s.release_window();
    assert_eq!(s.world.display(FIRST).unwrap().cursor, 2);
    s.world.pick_up(s.world.building_at(LAST).unwrap()).unwrap();
    assert_eq!(s.display_layout().unwrap().place, 1);
    s.world
        .pick_up(s.world.building_at(FIRST).unwrap())
        .unwrap();
    s.step_display();
    assert!(!s.has_window());
}

#[test]
fn the_keyboard_writes_unicode_and_controls_only_the_sign() {
    let mut scene = lab();
    assert!(scene.writing_sign());
    scene.type_sign('ё');
    scene.type_sign('ç');
    scene.type_sign('♥');
    let group = scene.world.displays(FIRST);
    for (d, ch) in group.iter().zip(['Ё', 'C', '♥']) {
        assert_eq!(d.dots, Display::glyph(Display::index_of(ch).unwrap()));
    }
    scene.sign_arrow(-1, 0);
    scene.type_sign('\u{7f}');
    assert_eq!(scene.world.displays(FIRST)[1].dots, [0; 8]);
    scene.type_sign('\t');
    assert!(scene.display_layout().unwrap().drawing);
    scene.type_sign('☃');
    assert!(scene.display.as_ref().unwrap().note > 0.);
    scene.choose(Action::Close);
    assert!(!scene.writing_sign());
    let before = scene.world.displays(FIRST);
    scene.type_sign('К');
    assert_eq!(scene.world.displays(FIRST), before);
}

#[test]
fn every_letter_and_pixel_stays_inside_each_window() {
    let mut scene = lab();
    for size in [(1280, 720), (2400, 1080), (1080, 2400)] {
        scene.fit(
            Screen {
                size,
                dpi: 420,
                insets: [20, 60, 8, 12],
            }
            .frame(),
            Device::Touch,
        );
        for dots in [false, true] {
            press(&mut scene, Button::Draw(dots));
            let layout = scene.display_layout().unwrap();
            let keys = layout.buttons();
            for (i, &(_, Area(x, y, w, h))) in keys.iter().enumerate() {
                assert!(layout.frame.holds((x, y)));
                assert!(layout.frame.holds((x + w - 1, y + h - 1)));
                for &(_, Area(a, b, u, v)) in &keys[..i] {
                    assert!(x + w <= a || a + u <= x || y + h <= b || b + v <= y);
                }
            }
            if dots {
                for i in 0..64 {
                    assert_eq!(layout.dot_at(layout.key(i).middle()), Some((0, i)));
                }
            }
            let size = scene.shape.size;
            let mut pixels = vec![0; (size.0 * size.1) as usize];
            scene.draw_display(&mut crate::render::Canvas::new(&mut pixels, size));
            assert!(pixels.iter().any(|&pixel| pixel != 0));
        }
    }
}

#[test]
fn gamepad_can_move_between_the_board_tools_and_every_key() {
    let mut scene = lab();
    for size in [(1280, 720), (1080, 2400)] {
        scene.fit(
            Screen {
                size,
                ..Screen::default()
            }
            .frame(),
            Device::Gamepad,
        );
        for dots in [false, true] {
            press(&mut scene, Button::Draw(dots));
            let layout = scene.display_layout().unwrap();
            let count = layout.buttons().len() + layout.group.len() + if dots { 64 } else { 0 };
            scene.window.steered = false;
            scene.steer((1, 0));
            let mut seen = vec![scene.pointer];
            for i in 0..count {
                let Some(&from) = seen.get(i) else { break };
                for &way in &mur_glitch_core::beams::STEPS[..4] {
                    scene.pointer = from;
                    scene.steer(way);
                    if !seen.contains(&scene.pointer) {
                        seen.push(scene.pointer);
                    }
                }
            }
            assert_eq!(seen.len(), count, "{size:?}, точки {dots}");
            scene.pointer = seen[0];
            scene.press_steered(false, false);
            let d = scene.world.display(FIRST).unwrap();
            if dots {
                assert!(d.has_dot(0));
            } else {
                assert_eq!(d.letter(), Some('А'));
            }
            press(&mut scene, Button::Clear);
        }
    }
}

#[test]
fn rotating_cancels_the_old_button_and_stroke_but_remembers_the_tool() {
    let mut scene = lab();
    write(&mut scene, 'Ж');
    let wall = scene.world.displays(FIRST);
    scene.window.steered = true;
    scene.pointer = scene.display_layout().unwrap().key(41).middle();
    scene.fit(
        Screen {
            size: (1080, 2400),
            ..Screen::default()
        }
        .frame(),
        Device::Gamepad,
    );
    scene.press_steered(false, false);
    assert_eq!(scene.world.displays(FIRST), wall);

    press(&mut scene, Button::Draw(true));
    let point = scene.display_layout().unwrap().key(0).middle();
    scene.press_window(point, false, false);
    let stroke = scene.world.displays(FIRST);
    scene.fit(
        Screen {
            size: (1280, 720),
            ..Screen::default()
        }
        .frame(),
        Device::Touch,
    );
    scene.slide_window(scene.display_layout().unwrap().key(1).middle());
    scene.release_window();
    assert_eq!(scene.world.displays(FIRST), stroke);
    press(&mut scene, Button::Close);
    scene.open_display(FIRST);
    assert!(scene.display_layout().unwrap().drawing);
}

/// Кнопки табло и его ответы — на языке игрока, а буквы на клавишах остаются буквами.
#[test]
fn the_panel_speaks_every_language() {
    use crate::scene::tests::proof::{proofread, Proof};
    let buttons = [
        Button::Color(2),
        Button::Paint,
        Button::Alphabet,
        Button::Draw(true),
        Button::Clear,
        Button::Draw(false),
        Button::Erase,
    ];
    proofread(Proof::new("display"), lab, |scene, look| {
        look(scene, "open");
        for (number, button) in buttons.into_iter().enumerate() {
            press(scene, button);
            look(scene, &format!("button{number}"));
        }
        scene.type_sign('§');
        look(scene, "unknown");
    });
}
