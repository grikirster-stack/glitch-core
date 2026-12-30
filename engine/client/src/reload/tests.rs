use super::*;
use crate::{Action, Device};
use mur_glitch_core::campaign::Chapter;
use std::{fs, path::PathBuf};

struct Home(PathBuf);

impl Home {
    fn new(name: &str) -> Self {
        Self(std::env::temp_dir().join(format!("mur-f9-{name}-{}", std::process::id())))
    }

    fn app(&self) -> App {
        let mut app = App::open(&self.0)
            .unwrap()
            .with_device(Device::Keys)
            .with_saves(self.0.join("godot"));
        app.toggle_atlas();
        app
    }
}

impl Drop for Home {
    fn drop(&mut self) {
        let _ = fs::remove_dir_all(&self.0);
    }
}

fn press(app: &mut App, at: Instant) {
    for down in [true, false] {
        app.reload_at(down, at);
    }
}

fn day(app: &App) -> i64 {
    app.scene.as_ref().unwrap().world().clock.day
}

fn next_day(app: &mut App) {
    app.scene.as_mut().unwrap().map_to_save().clock.day += 1;
}

#[test]
fn two_fresh_presses_at_most_four_seconds_apart_reload_without_an_entry() {
    let home = Home::new("prompt");
    let mut app = home.app();
    app.enter(None);
    let at = Instant::now();
    press(&mut app, at);
    assert!(app.reload.asked.is_none());
    app.quick_save();
    let before = fs::read(&app.file).unwrap();
    let old = day(&app);
    next_day(&mut app);
    app.reload_at(true, at);
    app.reload_at(true, at);
    app.reload_at(false, at);
    assert_eq!(day(&app), old + 1);
    let late = at + CONFIRM + Duration::from_millis(1);
    press(&mut app, late);
    assert_eq!(day(&app), old + 1);
    press(&mut app, late + CONFIRM);
    assert_eq!(day(&app), old);
    assert!(fs::read(&app.file).unwrap() == before);
    assert!(!app.worlds.join("history").exists());
    assert!(app.reload.asked.is_none());
    assert!(app.version.as_ref().unwrap().unchanged(&app.file));
}

#[test]
fn a_new_save_focus_loss_and_a_changed_file_cancel_the_question() {
    let home = Home::new("changed");
    let mut app = home.app();
    app.enter(None);
    app.quick_save();
    let at = Instant::now();
    press(&mut app, at);
    app.quick_save();
    assert!(app.reload.asked.is_none());
    press(&mut app, at);
    app.lost_focus().unwrap();
    assert!(app.reload.asked.is_none());
    next_day(&mut app);
    let live = day(&app);
    press(&mut app, at);
    fs::write(&app.file, b"other").unwrap();
    press(&mut app, at);
    assert_eq!(day(&app), live);
    assert_eq!(fs::read(&app.file).unwrap(), b"other");
    assert!(app.reload.asked.is_none());
}

#[test]
fn the_wallet_and_the_world_must_agree_before_reloading() {
    let home = Home::new("wallet");
    let mut app = home.app();
    app.enter(None);
    app.quick_save();
    let at = Instant::now();
    let saved = day(&app);
    next_day(&mut app);
    press(&mut app, at);
    assert!(app.reload.asked.is_some());
    app.purse_ahead = true;
    press(&mut app, at);
    assert!(app.reload.asked.is_none());
    assert_eq!(day(&app), saved + 1);
    app.purse_ahead = false;
    app.purse_pending = true;
    press(&mut app, at);
    assert!(app.reload.asked.is_none());
}

#[test]
fn a_hidden_question_never_reloads_a_world() {
    let home = Home::new("hidden");
    let mut app = home.app();
    app.enter(None);
    app.quick_save();
    let at = Instant::now();
    for action in [Action::Bag, Action::Journal, Action::Close] {
        next_day(&mut app);
        let live = day(&app);
        press(&mut app, at);
        assert!(app.reload.asked.is_some());
        app.key(action, true);
        app.key(action, false);
        assert!(app.scene.as_ref().unwrap().has_window());
        assert!(app.reload.asked.is_none());
        for _ in 0..2 {
            press(&mut app, at);
            assert!(app.reload.asked.is_none());
            assert_eq!(day(&app), live);
        }
        app.back();
        assert!(!app.scene.as_ref().unwrap().has_window());
    }
}

#[test]
fn the_question_protects_the_map_under_the_pointer() {
    let home = Home::new("cover");
    let mut app = home.app();
    app.choose_workshop(Action::WorkshopClock);
    app.choose_workshop(Action::Enter);
    app.quick_save();
    let start = app.summary();
    press(&mut app, Instant::now());
    assert!(app.reload.asked.is_some());
    let (x, y, w, h) = Key::rect(app.frame.size.0 / 2, true);
    assert!(y > 126);
    app.pointer(0, x + w / 2, y + h / 2, true);
    assert!(app.reload.asked.is_none());
    assert!(app.touches.get(&0) == Some(&crate::Touch::Blocked));
    app.pointer(0, 320, 220, true);
    app.pointer(0, 320, 220, false);
    assert_eq!(app.summary(), start);
}

#[test]
fn the_whole_warning_fits_and_the_timer_disappears() {
    for (line, size) in [(QUESTION, 2), (LOSS, 1), (AGAIN, 1)] {
        assert!(crate::text::width(line, size) <= WIDTH - 16, "{line}");
    }
    let at = Instant::now();
    let key = Key {
        asked: Some(at),
        down: false,
    };
    let frame = |now| {
        let mut pixels = vec![0; crate::WIDTH * crate::HEIGHT];
        let mut canvas = Canvas::new(&mut pixels, (crate::WIDTH as i32, crate::HEIGHT as i32));
        key.draw(&mut canvas, crate::WIDTH as i32 / 2, false, now);
        pixels
    };
    let start = frame(at);
    assert!(start.contains(&(0xff000000 | title::GOLD)));
    assert_ne!(start, frame(at + CONFIRM / 2));
    assert!(frame(at + CONFIRM + Duration::from_millis(1))
        .iter()
        .all(|pixel| *pixel == 0));
}

#[test]
fn the_pause_and_the_chapter_never_ask_for_a_reload() {
    let home = Home::new("pause");
    let mut app = home.app();
    app.enter(None);
    app.quick_save();
    let at = Instant::now();
    app.scene.as_mut().unwrap().open_pause();
    press(&mut app, at);
    assert!(app.reload.asked.is_none());
    app.begin_flight(Chapter::Postcard);
    app.quick_save();
    assert!(app.file.is_file());
    press(&mut app, at);
    assert!(app.reload.asked.is_none());
}

#[test]
fn return_from_the_trial_survives_reload_and_the_editor_keeps_its_mode() {
    let home = Home::new("editor");
    let mut app = home.app();
    app.choose_workshop(Action::WorkshopClock);
    app.choose_workshop(Action::Enter);
    let at = Instant::now();
    app.quick_save();
    let old = day(&app);
    for overview in [true, false] {
        assert_eq!(app.editing(), overview);
        next_day(&mut app);
        for _ in 0..2 {
            press(&mut app, at);
        }
        assert_eq!(day(&app), old);
        assert_eq!(app.editing(), overview);
        if overview {
            assert!(app.scene.as_mut().unwrap().toggle_editor());
        }
    }
    app.play_map().unwrap();
    let trial = app.file.clone();
    let start = day(&app);
    next_day(&mut app);
    for _ in 0..2 {
        press(&mut app, at);
    }
    assert_eq!(day(&app), start);
    app.return_to_workshop().unwrap();
    assert!(app.editing());
    assert!(!trial.exists());
}

#[test]
fn the_host_cannot_reload_over_a_payment_after_closing_the_party() {
    use mur_glitch_net::{
        ether::{Air, Ether},
        PORT,
    };

    let home = Home::new("host-payment");
    let mut app = home.app();
    app.enter(None);
    app.scene.as_mut().unwrap().map_to_save().purse.fish = Some(54);
    app.quick_save();
    let at = Instant::now();
    let ether = Ether::new(Air {
        delay: 1,
        jitter: 0,
        loss: 0,
    });
    app.scene.as_mut().unwrap().invite(ether.wire(1), PORT);
    press(&mut app, at);
    assert!(app.reload.asked.is_none());
    next_day(&mut app);
    let live = day(&app);
    app.scene.as_mut().unwrap().map_to_save().purse.fish = Some(12);
    app.keep_purse();
    assert!(!app.purse_pending && app.purse_ahead);
    app.scene.as_mut().unwrap().part();
    assert!(!app.scene.as_ref().unwrap().is_shared());
    press(&mut app, at);
    press(&mut app, at);
    assert!(app.reload.asked.is_none());
    assert_eq!(day(&app), live);
    app.quick_save();
    next_day(&mut app);
    press(&mut app, at);
    press(&mut app, at);
    assert_eq!(day(&app), live);
    assert_eq!(app.scene.as_ref().unwrap().world().purse.fish, Some(12));
}

#[test]
fn the_trial_and_the_saved_copy_never_reload_over_a_purchase() {
    let home = Home::new("trial-purchase");
    let mut app = home.app();
    app.choose_workshop(Action::WorkshopClock);
    app.choose_workshop(Action::Enter);
    app.play_map().unwrap();
    let at = Instant::now();
    for trial in [true, false] {
        assert_eq!(
            app.scene
                .as_ref()
                .unwrap()
                .map_start
                .as_ref()
                .unwrap()
                .trial,
            trial
        );
        let before = day(&app);
        next_day(&mut app);
        let purse = &mut app.scene.as_mut().unwrap().map_to_save().purse;
        purse.fish = Some(if trial { 31 } else { 23 });
        app.keep_purse();
        assert!(!app.purse_pending && app.purse_ahead);
        press(&mut app, at);
        press(&mut app, at);
        assert!(app.reload.asked.is_none());
        assert_eq!(day(&app), before + 1);
        app.quick_save();
        assert!(!app.purse_ahead);
        next_day(&mut app);
        press(&mut app, at);
        press(&mut app, at);
        assert_eq!(day(&app), before + 1);
    }
}

/// О потере несохранённого спрашивают на языке игрока, и вопрос не выходит за плашку.
#[test]
fn the_warning_speaks_every_language() {
    let at = Instant::now();
    let key = Key {
        asked: Some(at),
        down: false,
    };
    let size @ (wide, tall) = (crate::WIDTH as i32, crate::HEIGHT as i32);
    let mut dots = vec![0; (wide * tall) as usize];
    let start = dots.as_ptr() as usize;
    for code in ["en", "es", "pt", "id", "tr"] {
        let mut canvas = Canvas::new(&mut dots, size);
        canvas.lang = crate::tr::Lang::from_code(code);
        let labels = text::labels(|| key.draw(&mut canvas, wide / 2, false, at));
        let written = || labels.iter().filter(|label| !label.words.is_empty());
        assert_eq!(written().count(), 3);
        for label in written() {
            let is_russian = label
                .words
                .chars()
                .any(|letter| matches!(letter, 'А'..='я' | 'Ё' | 'ё'));
            assert!(!is_russian, "{code}: {}", label.words);
            let (x, _, w, _) = label.place(start).unwrap();
            let (left, _, width, _) = Key::rect(wide / 2, false);
            assert!(x > left && x + w < left + width, "{code}: {}", label.words);
        }
        assert!(text::clashes(&labels, start, size).is_empty(), "{code}");
    }
}
