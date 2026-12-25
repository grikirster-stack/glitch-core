use mur_episode::{Action, App, HEIGHT, WIDTH};
use std::fs;

#[test]
fn touch_and_keys_repeat_across_pause_at_different_frame_rates() {
    let dir = std::env::temp_dir().join(format!("mur-controls-{}", std::process::id()));
    fs::create_dir(&dir).unwrap();
    let mut keys = App::open(&dir).unwrap();
    let mut touch = App::open(&dir).unwrap();
    // Одно касание клетки, включая повторные сообщения при движении пальца.
    touch.pointer(0, 230, 230, true);
    touch.pointer(0, 231, 231, true);
    touch.pointer(0, 0, 0, false);
    keys.key(Action::Dig, true);
    keys.key(Action::Dig, false);
    assert_eq!(touch.world().blocks, 1);
    for _ in 0..50 {
        touch.advance(20);
    }
    for _ in 0..10 {
        keys.advance(100);
    }
    assert_eq!(keys.world(), touch.world());
    assert_eq!(touch.world().water(10, 13), 4);

    touch.pointer(1, 542, 325, true);
    touch.pointer(1, 0, 0, false);
    keys.key(Action::Place, true);
    assert_eq!(touch.world().blocks, 0);
    touch.pointer(2, 38, 325, true);
    touch.pointer(3, 602, 325, true);
    keys.key(Action::Left, true);
    keys.key(Action::Jump, true);
    touch.advance(100);
    keys.advance(100);
    assert!(touch.world().x < 190 && touch.world().y < 240);
    assert_eq!(keys.world(), touch.world());
    touch.pause().unwrap();
    keys.key(Action::Left, false);
    keys.key(Action::Jump, false);
    let mut restarted = App::open(&dir).unwrap();
    restarted.advance(0);
    assert_eq!(restarted.world(), keys.world());
    for _ in 0..10 {
        for app in [&mut restarted, &mut keys, &mut touch] {
            app.advance(100);
        }
    }
    assert_eq!(restarted.world(), keys.world());
    assert_eq!(touch.world(), keys.world());
    let mut a = vec![0; WIDTH * HEIGHT];
    let mut b = a.clone();
    touch.render(&mut a);
    restarted.render(&mut b);
    assert_eq!(a, b);
    // Ошибка чтения не должна приводить к замене старого слота новой игрой.
    let slot = dir.join("episode.sav");
    fs::write(&slot, b"bad").unwrap();
    assert!(App::open(&dir).is_err());
    assert_eq!(fs::read(&slot).unwrap(), b"bad");
    fs::remove_file(slot).unwrap();
    fs::remove_dir(dir).unwrap();
}
