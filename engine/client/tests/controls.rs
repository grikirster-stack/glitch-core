use mur_episode::{Action, App, HEIGHT, WIDTH};
use std::fs;

#[test]
fn atlas_pauses_game_and_isolates_touches_until_release() {
    let dir = std::env::temp_dir().join(format!("mur-atlas-{}", std::process::id()));
    fs::create_dir(&dir).unwrap();
    let mut app = App::open(&dir).unwrap();
    let before = app.world().clone();
    let mut pixels = vec![0; WIDTH * HEIGHT];
    app.pointer(0, 98, 325, true);
    app.pointer(1, 545, 29, true);
    app.pointer(1, 545, 29, false);
    app.pointer(0, 98, 325, true);
    assert_eq!(app.summary(), "seed=31337 biome=0");
    app.render(&mut pixels);
    let meadow = pixels.clone();
    app.pointer(2, 230, 60, true);
    app.pointer(2, 230, 60, false);
    app.key(Action::Dig, true);
    app.key(Action::Left, true);
    assert_eq!(app.summary(), "seed=31337 biome=7");
    app.render(&mut pixels);
    assert_ne!(
        &pixels[90 * WIDTH..270 * WIDTH],
        &meadow[90 * WIDTH..270 * WIDTH]
    );
    app.key(Action::Right, true);
    app.render(&mut pixels);
    assert_eq!(pixels, meadow);
    for seed in [4242, 12345, 31337] {
        app.pointer(3, 542, 325, true);
        app.pointer(3, 542, 325, true);
        app.pointer(3, 542, 325, false);
        assert_eq!(app.summary(), format!("seed={seed} biome=0"));
        app.advance(250);
    }
    app.pointer(1, 602, 325, true);
    app.pointer(1, 482, 325, true);
    app.pointer(0, 98, 325, true);
    assert_eq!(app.world(), &before);
    app.advance(100);
    assert_eq!(app.world().x, before.x);
    assert_eq!(app.world().y, before.y);
    assert_eq!(app.world().tick, before.tick + 6);
    fs::remove_dir(dir).unwrap();
}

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

#[test]
fn world_opens_from_the_map_and_reacts_to_pick_bucket_and_drag() {
    let dir = std::env::temp_dir().join(format!("mur-world-{}", std::process::id()));
    fs::create_dir(&dir).unwrap();
    let mut app = App::open(&dir).unwrap();
    let game = app.world().clone();
    let number = |app: &App, name: &str| -> i32 {
        let summary = app.summary();
        let value = summary.split(' ').find_map(|p| p.strip_prefix(name));
        value.expect(&summary).parse().unwrap()
    };
    let tap = |app: &mut App, x: i32, y: i32| {
        app.pointer(0, x, y, true);
        app.pointer(0, x, y, false);
    };
    tap(&mut app, 545, 29);
    // Клетка карты (400, 60) встаёт в середину кадра. Палец, открывший мир, в нём не копает.
    app.pointer(0, 400, 90 + 60, true);
    assert_eq!((number(&app, "x="), number(&app, "y=")), (6080, 780));
    let water = number(&app, "water=");
    app.pointer(0, 300, 200, true);
    app.pointer(0, 300, 200, false);
    assert_eq!(number(&app, "x="), 6080);
    let mut before = vec![0; WIDTH * HEIGHT];
    app.render(&mut before);

    // Перетаскивание ведёт камеру за пальцем и не копает, второй палец не мешает.
    app.pointer(1, 300, 180, true);
    app.pointer(2, 100, 100, true);
    app.pointer(1, 260, 200, true);
    app.pointer(2, 500, 100, true);
    app.pointer(1, 0, 0, false);
    app.pointer(2, 0, 0, false);
    assert_eq!((number(&app, "x="), number(&app, "y=")), (6120, 760));
    app.pointer(1, 260, 200, true);
    app.pointer(1, 300, 180, true);
    app.pointer(1, 0, 0, false);
    let mut frame = before.clone();
    app.render(&mut frame);
    assert!(frame == before, "вернулись на место — тот же кадр");

    // Ведро выливает восемь порций, кирка меняет кадр. Мир живёт шагами по 1/60 секунды.
    tap(&mut app, 542, 325);
    tap(&mut app, 320, 20);
    let poured = number(&app, "water=") - water;
    assert!(poured == 8 || poured == 0, "налито {poured}");
    tap(&mut app, 482, 325);
    tap(&mut app, 320, 180);
    app.advance(500);
    app.render(&mut frame);
    assert!(frame != before);

    // Назад на ту же карту, потом в игру: эпизод стоял на паузе.
    tap(&mut app, 545, 29);
    assert_eq!(app.summary(), "seed=31337 biome=0");
    tap(&mut app, 602, 325);
    assert_eq!(app.world(), &game);
    fs::remove_dir(dir).unwrap();
}
