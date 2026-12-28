use super::*;
use std::{
    fs,
    hash::{BuildHasher, RandomState},
    path::PathBuf,
};

struct Run(PathBuf);
impl Run {
    fn new() -> Self {
        let id = RandomState::new().hash_one(std::process::id());
        let root = std::env::temp_dir().join(format!("mur-stitch-{id:016x}"));
        fs::create_dir(&root).unwrap();
        Self(root)
    }
    fn enter(&self) -> App {
        let mut app = App::game(&self.0).unwrap().at_menu();
        for down in [true, false] {
            app.pointer(0, 142, 125, down);
        }
        assert!(app.menu.as_ref().unwrap().atelier.is_some());
        app
    }
}
impl Drop for Run {
    fn drop(&mut self) {
        fs::remove_dir_all(&self.0).unwrap();
    }
}

fn ed(app: &App) -> &Editor {
    app.menu.as_ref().unwrap().atelier.as_ref().unwrap()
}

fn point(app: &mut App, id: i32, spot: Spot, down: bool) {
    let (x, y, w, h) = draw::rect(spot);
    app.pointer(id, x + w / 2, y + h / 2, down);
}

fn tap(app: &mut App, spot: Spot) {
    for down in [true, false] {
        point(app, 0, spot, down);
    }
}

fn key(app: &mut App, action: Action) {
    for down in [true, false] {
        app.key(action, down);
    }
}

#[test]
fn the_stroke_follows_only_its_finger_and_stops_at_the_edge() {
    let run = Run::new();
    let mut app = run.enter();
    point(&mut app, 3, Cell(0), true);
    point(&mut app, 3, Cell(4), true);
    tap(&mut app, Tab(Hat));
    tap(&mut app, Cell(5));
    assert_eq!(ed(&app).canvas, Chest);
    assert_eq!(&ed(&app).state.chest()[..6], &[4, 4, 4, 4, 4, 0]);
    assert!(!app.worlds.join("atelier.cfg").exists());
    app.pointer(3, -1, -1, true);
    point(&mut app, 3, Cell(55), true);
    point(&mut app, 3, Cell(55), false);
    assert_eq!(ed(&app).state.free(), 2);
    assert_eq!(run.enter().profile.chest.unwrap()[55], 4);
    for down in [true, false] {
        point(&mut app, crate::SECOND, Cell(4), down);
    }
    assert_eq!(ed(&app).state.free(), 3);
    tap(&mut app, Tab(Hat));
    tap(&mut app, Swatch(12));
    point(&mut app, 1, Cell(30), true);
    point(&mut app, 1, Cell(31), true);
    app.lost_focus().unwrap();
    let saved = run.enter();
    assert_eq!(&saved.profile.hat.unwrap()[30..], &[12, 12]);
    assert_eq!(saved.profile.chest.unwrap()[4], 0);
    assert_eq!(ed(&saved).state.free(), 1);
}

#[test]
fn a_double_press_clears_only_the_visible_canvas() {
    let run = Run::new();
    let mut app = run.enter();
    key(&mut app, Action::Right);
    key(&mut app, Action::Enter);
    assert_eq!(app.profile.chest.unwrap()[1], 4);
    tap(&mut app, Tab(Hat));
    tap(&mut app, Cell(9));
    tap(&mut app, Clear);
    assert!(ed(&app).confirm);
    tap(&mut app, Swatch(0));
    assert!(!ed(&app).confirm);
    tap(&mut app, Clear);
    assert!(app.profile.hat.is_some());
    tap(&mut app, Clear);
    assert!(app.profile.hat.is_none());
    assert!(app.back());
    assert!(app.in_menu() && app.menu.as_ref().unwrap().atelier.is_none());
    assert_eq!(run.enter().profile.chest.unwrap()[1], 4);
}

#[test]
fn failed_save_keeps_the_stroke_and_never_replaces_another_windows_work() {
    let run = Run::new();
    let mut app = run.enter();
    let file = app.worlds.join("atelier.cfg");
    fs::create_dir_all(&file).unwrap();
    tap(&mut app, Cell(25));
    assert!(ed(&app).failed);
    assert_eq!(ed(&app).state.chest()[25], 4);
    assert!(app.profile.chest.is_none());
    fs::remove_dir(file).unwrap();
    tap(&mut app, Back);
    assert_eq!(app.profile.chest.unwrap()[25], 4);
    let mut a = run.enter();
    let mut b = run.enter();
    tap(&mut a, Cell(17));
    tap(&mut b, Cell(16));
    assert!(ed(&b).failed);
    tap(&mut b, Clear);
    tap(&mut b, Clear);
    assert_eq!(b.profile.chest.unwrap()[17], 4);
    assert_eq!(run.enter().profile.chest.unwrap()[16], 0);
}

#[test]
fn every_spot_is_reachable_with_the_d_pad() {
    let profile = Profile::read(&Default::default());
    let mut ed = Editor::new(Atelier::read(&Default::default()), &profile);
    for canvas in [Chest, Hat] {
        ed.canvas = canvas;
        let mut found = vec![Cell(0)];
        let mut i = 0;
        while i < found.len() {
            for (dx, dy) in [(0, 1), (0, -1), (1, 0), (-1, 0)] {
                ed.focus = found[i];
                ed.steer(dx, dy);
                if !found.contains(&ed.focus) {
                    found.push(ed.focus);
                }
            }
            i += 1;
        }
        let missing: Vec<_> = ed.spots().filter(|s| !found.contains(s)).collect();
        assert!(missing.is_empty(), "{canvas:?}: {missing:?}");
    }
}
