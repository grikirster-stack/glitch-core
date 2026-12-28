use mur_episode::{Action, App, Button, Gamepad, HEIGHT, WIDTH};
use std::fs;

fn tap(app: &mut App, x: i32, y: i32) {
    app.pointer(0, x, y, true);
    app.pointer(0, x, y, false);
}

fn picture(app: &App) -> Vec<u32> {
    let mut px = vec![0; WIDTH * HEIGHT];
    app.render(&mut px);
    px
}

#[test]
fn title_ignores_the_old_gate_and_returns_from_the_atlas() {
    let dir = std::env::temp_dir().join(format!("mur-main-title-{}", std::process::id()));
    fs::create_dir_all(&dir).unwrap();
    let gate = dir.join("episode.sav");
    fs::write(&gate, b"old gate").unwrap();
    let mut app = App::game(&dir).unwrap().at_menu();
    let menu = app.summary();
    assert!(menu.starts_with("menu=1"));
    let first = picture(&app);
    app.advance(200);
    assert_ne!(first, picture(&app));
    tap(&mut app, 568, 300);
    assert!(app.summary().starts_with("seed=31337 biome=0"));
    tap(&mut app, 602, 325);
    assert_eq!(app.summary(), menu);
    tap(&mut app, 568, 300);
    tap(&mut app, 320, 320);
    assert!(app.summary().starts_with("world=31337 biome=0"));
    app.quick_save();
    app.pause().unwrap();
    assert_eq!(fs::read(gate).unwrap(), b"old gate");
    let mut next = App::game(&dir).unwrap().at_menu();
    tap(&mut next, 372, 300);
    assert!(next.summary().starts_with("world=31337 biome=0"));
    fs::remove_dir_all(dir).unwrap();
}

#[test]
fn name_and_look_belong_to_this_profile() {
    let dir = std::env::temp_dir().join(format!("mur-main-look-{}", std::process::id()));
    let mut app = App::game(&dir).unwrap().at_menu();
    let title = picture(&app);
    tap(&mut app, 285, 225);
    let dressed = picture(&app);
    assert_ne!(title, dressed);
    tap(&mut app, 430, 118);
    assert!(app.naming());
    for c in "Луна\r".chars() {
        app.type_name(c);
    }
    assert!(!app.naming());
    let mut next = App::game(&dir).unwrap().at_menu();
    let after = picture(&next);
    assert_ne!(after, dressed);
    assert!(fs::read_to_string(dir.join("worlds/settings.cfg"))
        .unwrap()
        .contains("Луна"));
    tap(&mut next, 430, 118);
    assert!(next.back());
    tap(&mut next, 568, 300);
    assert!(next.back());
    next.gamepad(Gamepad {
        buttons: 1 << Button::A as u16,
        ..Gamepad::default()
    });
    assert!(
        next.summary().starts_with("world=31337 biome=0"),
        "{}",
        next.summary()
    );
    let in_world = next.summary();
    assert_eq!(next.logical(b'M'), None);
    for _ in 0..2 {
        next.key(Action::Atlas, true);
        next.key(Action::Atlas, false);
        assert_eq!(next.summary(), in_world);
    }
    assert!(next.back()); // Esc открывает паузу, не выгружая мир.
    assert!(next.summary().starts_with("world=31337 "));
    fs::remove_dir_all(dir).unwrap();
}

#[test]
fn mouse_only_highlights_the_actual_button_and_commits_on_release() {
    let dir = std::env::temp_dir().join(format!("mur-main-hover-{}", std::process::id()));
    let mut app = App::game(&dir).unwrap().at_menu();
    let title = picture(&app);
    let unchanged = |app: &App| assert!(picture(app) == title);
    app.hover(213, 225);
    unchanged(&app);
    tap(&mut app, 213, 225);
    unchanged(&app);
    app.hover(136, 225);
    let hovered = picture(&app);
    let changes = |base: &[u32], frame: &[u32]| {
        base.iter()
            .zip(frame)
            .enumerate()
            .filter_map(|(i, (a, b))| (a != b).then_some((i % WIDTH, i / WIDTH)))
            .collect::<Vec<_>>()
    };
    let pixels = changes(&title, &hovered);
    assert!(!pixels.is_empty());
    assert!(pixels
        .iter()
        .all(|(x, y)| (123..149).contains(x) && (212..238).contains(y)));
    app.pointer(0, 136, 225, true);
    assert!(picture(&app) != hovered);
    app.pointer(0, 285, 225, true);
    app.pointer(0, 285, 225, false);
    app.hover(5, 5);
    unchanged(&app);
    app.pointer(0, 430, 146, true);
    assert!(app.summary().starts_with("menu=1"));
    app.pointer(0, 430, 305, false);
    assert!(!app.asks_quit());
    app.pointer(0, 430, 146, true);
    app.cancel_pointer(0);
    assert!(app.summary().starts_with("menu=1"));
    tap(&mut app, 430, 118);
    assert!(app.naming());
    // На месте поля с именем теперь клавиша с цифрой. Уводим курсор с неё.
    app.hover(3, 3);
    let keys = picture(&app);
    app.hover(40, 117);
    let on = picture(&app);
    assert!(keys != on);
    app.hover(3, 3);
    assert!(keys == picture(&app));
    fs::remove_dir_all(dir).unwrap();
}
