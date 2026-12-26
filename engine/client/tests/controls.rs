use mur_episode::{Action, App, HEIGHT, SECOND, WIDTH};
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
fn cat_walks_digs_and_builds_in_a_world_opened_from_the_map() {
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
    // Палец, открывший мир, в нём не копает. Котик встаёт рядом с клеткой карты (400, 60).
    app.pointer(0, 400, 90 + 60, true);
    let (x, y) = (number(&app, "x="), number(&app, "y="));
    assert!(
        (x - 6408).abs() < 200 && (y - 968).abs() < 200,
        "({x}, {y})"
    );
    let mut before = vec![0; WIDTH * HEIGHT];
    app.advance(500);
    app.render(&mut before);
    app.pointer(0, 0, 0, false);

    // Держим землю под лапами: котик роет, падает в яму и подбирает, что накопал.
    // Клавиша Q тут не при чём.
    app.key(Action::Place, true);
    app.key(Action::Place, false);
    let floor = number(&app, "y=");
    let kit = number(&app, "bag=");
    assert_eq!(kit, 47, "стартовый набор");
    app.pointer(0, 320, 200, true);
    (0..16).for_each(|_| app.advance(250));
    app.pointer(0, 0, 0, false);
    assert!(number(&app, "y=") > floor + 8);
    let bag = number(&app, "bag=");
    assert!(bag > kit);
    let mut frame = before.clone();
    app.render(&mut frame);
    assert!(frame != before);

    // В первой ячейке фонарь. Правая кнопка ставит его над головой, даже если щёлкнули между
    // кадрами. Пустая ячейка ничего не ставит.
    let click = |app: &mut App| {
        app.pointer(SECOND, 320, 150, true);
        app.pointer(SECOND, 320, 150, false);
        app.advance(100);
    };
    app.select(9);
    click(&mut app);
    assert_eq!(number(&app, "bag="), bag);
    app.scroll(1);
    click(&mut app);
    assert_eq!(number(&app, "bag="), bag - 1);

    // Мир записался: теперь это карта мира игрока, и всё в нём на своих местах.
    let left = app.summary();
    tap(&mut app, 545, 29);
    assert_eq!(app.summary(), "own=0 day=1 seed=31337 biome=0");
    let enter = |app: &mut App| {
        app.key(Action::Enter, true);
        app.key(Action::Enter, false);
    };
    enter(&mut app);
    assert_eq!(app.summary(), left);

    // Свернули игру и закрыли её. Открыли снова — мир ждёт в атласе первым.
    app.pause().unwrap();
    let mut again = App::open(&dir).unwrap();
    tap(&mut again, 545, 29);
    enter(&mut again);
    assert_eq!(again.summary(), left);

    // Край, где только гуляют, в список не попадает. Идём в лагерь: вправо, потом прыгаем.
    tap(&mut app, 545, 29);
    tap(&mut app, 542, 325);
    assert_eq!(app.summary(), "seed=31337 biome=0");
    enter(&mut app);
    app.advance(250);
    let (x, y) = (number(&app, "x="), number(&app, "y="));
    app.pointer(1, 98, 325, true);
    app.pointer(2, 602, 325, true);
    app.advance(250);
    assert!(number(&app, "x=") > x + 10 && number(&app, "y=") < y - 10);
    app.pointer(1, 0, 0, false);
    app.pointer(2, 0, 0, false);

    // Эпизод всё это время стоял на паузе.
    tap(&mut app, 545, 29);
    assert_eq!(app.summary(), "seed=31337 biome=0");
    tap(&mut app, 602, 325);
    assert_eq!(app.world(), &game);
    let files = fs::read_dir(dir.join("worlds")).unwrap().count();
    assert_eq!(files, 2, "мир и кошелёк");
    fs::remove_dir_all(dir).unwrap();
}

#[test]
fn atlas_fog_reveals_visits_and_turns_without_changing_the_episode() {
    let dir = std::env::temp_dir().join(format!("mur-fog-{}", std::process::id()));
    let mut app = App::open(&dir).unwrap();
    let before = app.world().clone();
    let mut frame = vec![0; WIDTH * HEIGHT];
    app.key(Action::Atlas, true);
    app.render(&mut frame);
    let clear = frame.clone();
    let tap = |app: &mut App, x, y| {
        app.pointer(0, x, y, true);
        app.pointer(0, x, y, false);
    };
    tap(&mut app, 470, 44);
    let center = 230 * WIDTH + 400;
    let black = 0xff000000;
    app.render(&mut frame);
    assert_eq!(frame[center], black);
    tap(&mut app, 400, 230);
    app.render(&mut frame);
    assert_eq!(frame[center + 12], clear[center + 12]);
    assert_eq!(frame[center - 12], black);
    assert_eq!(frame[center + 15], black);
    // Второе касание в той же клетке поворачивает фонарь, старый луч темнеет.
    tap(&mut app, 400, 230);
    app.render(&mut frame);
    assert_eq!(frame[center - 12], clear[center - 12]);
    assert_ne!(frame[center + 12], black);
    assert_ne!(frame[center + 12], clear[center + 12]);
    app.key(Action::Use, true);
    app.render(&mut frame);
    assert_eq!(frame, clear);
    tap(&mut app, 470, 44);
    app.render(&mut frame);
    assert_eq!(frame[center], black);
    app.pointer(2, 300, 230, true);
    app.pointer(3, 500, 230, true);
    app.pointer(2, 301, 230, true);
    app.pointer(3, 501, 230, true);
    app.pointer(3, 501, 230, false);
    app.render(&mut frame);
    assert_eq!(frame[center], black);
    app.pointer(2, 500, 230, true);
    app.pointer(2, 602, 325, true);
    app.render(&mut frame);
    assert_ne!(frame[center], black);
    assert_eq!(app.summary(), "seed=31337 biome=0");
    tap(&mut app, 470, 44);
    tap(&mut app, 470, 44);
    app.pointer(2, 400, 230, true);
    app.pointer(2, 400, 230, false);
    app.render(&mut frame);
    assert_eq!(frame[center], black);
    app.key(Action::Jump, true);
    assert_eq!(app.world(), &before);
    fs::remove_dir(dir).unwrap();
}
