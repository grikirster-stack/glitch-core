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
    tap(&mut app, Clear);
    assert!(ed(&app).confirm);
    let mut pixels = vec![0; 640 * 360];
    for x in [60, 300] {
        app.hover(x, 320);
        app.render(&mut pixels);
        assert_eq!(pixels[308 * 640 + 28], 0xff000000 | crate::title::CONFIRM);
    }
    assert!(app.back());
    assert!(!ed(&app).confirm);
    assert_eq!(ed(&app).state.chest()[25], 4);
    tap(&mut app, Clear);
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
fn closing_the_window_or_receiving_a_file_preserves_a_failed_stitch() {
    let run = Run::new();
    let mut app = run.enter();
    let path = app.worlds.join("atelier.cfg");
    fs::create_dir_all(&path).unwrap();
    point(&mut app, 0, Cell(9), true);
    app.lost_focus().unwrap();
    assert!(app.stitch_failed());
    assert!(!app.close_requested().unwrap());
    app.receive(b"???", "Мир.mgw");
    assert!(app.stitch_failed());
    assert_eq!(ed(&app).state.chest()[9], 4);
    assert!(!app.asks_quit());
    fs::remove_dir(path).unwrap();
    assert!(app.close_requested().unwrap());
    assert_eq!(run.enter().profile.chest.unwrap()[9], 4);
}

#[test]
fn every_spot_is_reachable_with_the_d_pad() {
    let profile = Profile::read(&Default::default());
    let mut ed = Editor::new(
        Atelier::read(&Default::default()),
        &profile,
        WorldGuides::default(),
        0,
    );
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

#[test]
fn the_armed_thread_survives_a_swatch_in_its_group_only() {
    let run = Run::new();
    let own = run.0.join("worlds");
    fs::create_dir_all(&own).unwrap();
    fs::write(own.join("settings.cfg"), "[wallet]\nfish=160\n").unwrap();
    let mut app = run.enter();
    tap(&mut app, Spool);
    assert_eq!((ed(&app).state.free(), ed(&app).fish), (16, 150));
    tap(&mut app, Shine);
    assert_eq!(ed(&app).armed, Some(Purchase::Shine(3)));
    tap(&mut app, Swatch(6));
    assert_eq!(ed(&app).armed, None);
    tap(&mut app, Shine);
    tap(&mut app, Swatch(14));
    assert_eq!(ed(&app).armed, Some(Purchase::Shine(1)));
    tap(&mut app, Shine);
    tap(&mut app, Shine);
    assert_eq!(app.profile.shiny_threads, 1);
    assert_eq!(ed(&app).fish, 100);
    tap(&mut app, Cell(9));
    tap(&mut app, Wear(1));
    assert_eq!(ed(&app).state.outfit(), 0);
    tap(&mut app, Wear(1));
    assert_eq!(ed(&app).state.outfit(), 1);
    assert_eq!(ed(&app).fish, 0);
    assert_eq!(app.profile.chest, None);
    tap(&mut app, Back);
    let mut reopened = run.enter();
    assert_eq!((ed(&reopened).fish, ed(&reopened).state.outfit()), (0, 1));
    tap(&mut reopened, Wear(0));
    assert_eq!(reopened.profile.chest.unwrap()[9], 14);
    tap(&mut reopened, Spool);
    assert_eq!(ed(&reopened).state.threads(), 16);
    assert_eq!(ed(&reopened).fish, 0);
}

#[test]
fn a_second_window_cannot_repeat_the_confirmed_purchase() {
    let run = Run::new();
    let own = run.0.join("worlds");
    fs::create_dir_all(&own).unwrap();
    fs::write(own.join("settings.cfg"), "[wallet]\nfish=500\n").unwrap();
    let mut a = run.enter();
    let mut b = run.enter();
    tap(&mut a, Wear(1));
    tap(&mut b, Wear(1));
    tap(&mut a, Wear(1));
    tap(&mut b, Wear(1));
    assert_eq!(ed(&b).state.outfits(), 1);
    assert!(ed(&b).note.contains("изменились"));
    let c = run.enter();
    assert_eq!((ed(&c).fish, ed(&c).state.outfits()), (400, 2));
}

#[test]
fn the_next_world_uses_the_balance_read_at_checkout() {
    let run = Run::new();
    let own = run.0.join("worlds");
    fs::create_dir_all(&own).unwrap();
    let cfg = own.join("settings.cfg");
    fs::write(&cfg, "[wallet]\nfish=100\n").unwrap();
    let mut app = run.enter();
    fs::write(&cfg, "[wallet]\nfish=20\n").unwrap();
    tap(&mut app, Spool);
    assert_eq!(ed(&app).fish, 10);
    tap(&mut app, Back);
    assert_eq!(crate::worlds::purse(&own, &app.profile).fish, Some(10));
}

#[test]
fn guides_are_hints_not_drawings() {
    let run = Run::new();
    let own = run.0.join("worlds");
    fs::create_dir_all(&own).unwrap();
    let text = "[atelier]\nspools=1\nworld_guides=[\"bones\", \"meadow\", \"bones\"]\n";
    fs::write(own.join("settings.cfg"), text).unwrap();
    let mut app = run.enter();
    let guide = |app: &App| ed(app).guide.as_ref().map(|(name, _)| *name);
    assert_eq!(guide(&app), None);
    tap(&mut app, Guide);
    assert_eq!(guide(&app), Some("сердечко"));
    assert_eq!(
        ed(&app).guide_note().as_deref(),
        Some("Вышивай по точкам: осталось 32.")
    );
    tap(&mut app, Tab(Chest));
    assert_eq!(guide(&app), Some("сердечко"));
    for _ in 0..9 {
        tap(&mut app, Guide);
    }
    assert_eq!(guide(&app), Some("домик"));
    tap(&mut app, Guide);
    assert_eq!(guide(&app), Some("косточка"));
    tap(&mut app, Guide);
    assert_eq!(guide(&app), None);
    tap(&mut app, Guide);
    tap(&mut app, Tab(Hat));
    assert_eq!(guide(&app), None);
    for name in ["корона", "бантик", "колпак", "цветочек"] {
        tap(&mut app, Guide);
        assert_eq!(guide(&app), Some(name));
    }
    assert_eq!(ed(&app).state.free(), 16);
    assert!(!own.join("atelier.cfg").exists());
    assert!(!own.join("purse.txt").exists());
    let cells = ed(&app).guide.as_ref().unwrap().1.clone();
    tap(&mut app, Cell(3));
    assert_eq!(
        ed(&app).guide_note().as_deref(),
        Some("Вышивай по точкам: осталось 10.")
    );
    for (i, &color) in cells.iter().enumerate().filter(|(_, c)| **c > 0) {
        tap(&mut app, Swatch(color));
        tap(&mut app, Cell(i));
    }
    assert_eq!(
        ed(&app).guide_note().as_deref(),
        Some("Схема «цветочек» вышита!")
    );
    tap(&mut app, Guide);
    assert_eq!(guide(&app), None);
    tap(&mut app, Guide);
    tap(&mut app, Back);
    let reopened = run.enter();
    assert_eq!(guide(&reopened), None);
    assert_eq!(ed(&reopened).state.hat().as_slice(), cells);
    assert_eq!(fs::read_to_string(own.join("settings.cfg")).unwrap(), text);
}

#[test]
fn the_crew_keeps_its_own_outfit_while_the_player_changes_clothes() {
    let run = Run::new();
    let own = run.0.join("worlds");
    fs::create_dir_all(&own).unwrap();
    fs::write(own.join("settings.cfg"), "[atelier]\noutfits=2\n").unwrap();
    let mut a = run.enter();
    let mut b = run.enter();
    tap(&mut a, Crew);
    assert_eq!(ed(&a).crew, 1);
    assert!(ed(&a).note.contains("пустой"));
    tap(&mut b, Crew);
    assert_eq!(ed(&b).crew, 0);
    assert!(ed(&b).note.contains("Не удалось"));
    tap(&mut a, Cell(9));
    tap(&mut a, Wear(1));
    tap(&mut a, Cell(8));
    assert_eq!(a.profile.crew_patch.unwrap()[9], 4);
    assert_eq!(a.profile.chest.unwrap()[9], 0);
    tap(&mut a, Back);
    let mut opened = run.enter();
    assert_eq!(ed(&opened).crew, 1);
    assert_eq!(opened.profile.crew_patch.unwrap()[9], 4);
    tap(&mut opened, Crew);
    assert_eq!(opened.profile.crew_patch, opened.profile.chest);
    tap(&mut opened, Crew);
    assert!(opened.profile.crew_patch.is_none());
    assert_eq!(ed(&opened).state.free(), 6);
    assert!(!own.join("purse.txt").exists());
    assert_eq!(ed(&run.enter()).crew, 0);
}

#[test]
fn the_atelier_reads_the_viewer_count_and_the_new_pattern_together() {
    let run = Run::new();
    let own = run.0.join("worlds");
    fs::create_dir_all(&own).unwrap();
    fs::write(
        own.join("settings.cfg"),
        "[wallet]\nfish=80\n[atelier]\nthanks=2\n",
    )
    .unwrap();
    let mut gain = mur_glitch_core::atelier::show::Score::default();
    gain.add(6);
    gain.award("forest");
    crate::worlds::show::record(&own, None, gain).unwrap();
    let mut app = run.enter();
    assert_eq!(ed(&app).thanks, 8);
    for _ in 0..10 {
        tap(&mut app, Guide);
    }
    assert_eq!(ed(&app).guide.as_ref().unwrap().0, "ёлочка");
}

/// Ателье на каждом языке: грудка и шапка, все цвета палитры, «распороть?» и выбор схемы.
#[test]
fn the_atelier_speaks_every_language() {
    use crate::title::languages::{drawn, russian, LANGUAGES};
    for code in LANGUAGES {
        let run = Run::new();
        let mut app = run.enter();
        app.profile.language = code.into();
        let mut left = std::collections::BTreeSet::new();
        let mut look = |app: &App, place: &str| {
            for line in drawn(app).into_iter().filter(|line| russian(line)) {
                left.insert(format!("{place}: {line}"));
            }
        };
        look(&app, "грудка");
        for i in 0..16 {
            tap(&mut app, Swatch(i));
            look(&app, "палитра");
        }
        tap(&mut app, Cell(0));
        look(&app, "стежок");
        tap(&mut app, Tab(Hat));
        look(&app, "шапка");
        tap(&mut app, Clear);
        look(&app, "распороть?");
        tap(&mut app, Tab(Chest));
        tap(&mut app, Guide);
        look(&app, "схема");
        assert!(left.is_empty(), "{code}: {left:#?}");
    }
}
