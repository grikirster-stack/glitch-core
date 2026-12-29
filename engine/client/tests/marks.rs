//! Знаки цвета в атласе. Выбор общий для миров, профиль игры на Godot остаётся прежним.
use mur_episode::{Action, App, Button, Device, Gamepad, Screen, HEIGHT, WIDTH};
use mur_glitch_core::godot::{ConfigFile, Variant};
use std::{fs, path::Path};

fn check_saved(dir: &Path, enabled: bool) {
    let file = fs::read(dir.join("worlds/settings.cfg")).unwrap();
    let settings = ConfigFile::parse(&file).unwrap();
    assert_eq!(
        settings.get("access", "color_marks"),
        Some(&Variant::Bool(enabled))
    );
}

fn press(app: &mut App, action: Action) {
    app.key(action, true);
    app.key(action, false);
}

#[test]
fn keyboard_can_turn_off_profile_marks_across_restarts() {
    let dir = std::env::temp_dir().join(format!("mur-marks-keys-{}", std::process::id()));
    let saves = dir.join("app_userdata");
    let folder = saves.join("Мур-Глитч");
    fs::create_dir_all(&folder).unwrap();
    let profile = folder.join("profile.cfg");
    let original = b"[access]\ncolor_marks=true\nsound=2\n";
    fs::write(&profile, original).unwrap();

    // Сначала берём «да» из профиля. При втором входе своё «нет» важнее.
    for enabled in [false, true] {
        let mut app = App::open(&dir).unwrap().with_saves(saves.clone());
        press(&mut app, Action::Atlas);
        press(&mut app, Action::Right);
        let page = app.summary();
        press(&mut app, Action::Bag);
        assert_eq!(app.summary(), page);
        press(&mut app, Action::Enter);
        assert_eq!(app.summary(), page);
        check_saved(&dir, enabled);
        let mut frame = vec![0; WIDTH * HEIGHT];
        app.render(&mut frame);
        let card = frame.clone();
        press(&mut app, Action::Close);
        app.render(&mut frame);
        assert!(frame != card, "Esc не закрыл карточку");
        assert_eq!(app.summary(), page);
        check_saved(&dir, enabled);
        assert_eq!(fs::read(&profile).unwrap(), original.as_slice());
    }
    fs::remove_dir_all(dir).unwrap();
}

#[test]
fn gamepad_keeps_the_fog_route_and_never_toggles_twice_on_hold() {
    let dir = std::env::temp_dir().join(format!("mur-marks-pad-{}", std::process::id()));
    let mut app = App::open(&dir).unwrap();
    press(&mut app, Action::Atlas);
    press(&mut app, Action::Use);
    app.pointer(0, 360, 132, true);
    app.pointer(0, 360, 132, false);
    let page = app.summary();
    let mut before = vec![0; WIDTH * HEIGHT];
    app.render(&mut before);
    let push = |app: &mut App, b: Button| {
        let pad = Gamepad {
            buttons: b.bit(),
            ..Gamepad::default()
        };
        app.gamepad(pad);
        app.gamepad(pad);
        app.gamepad(Gamepad::default());
    };
    push(&mut app, Button::RightStick);
    push(&mut app, Button::Right);
    push(&mut app, Button::X);
    push(&mut app, Button::A);
    check_saved(&dir, true);
    // В ту же долю секунды нажали «назад», «туман» и «вправо». До карты
    // не должно дойти ни одно из нажатий этого кадра.
    app.gamepad(Gamepad {
        buttons: Button::B.bit() | Button::X.bit() | Button::Right.bit(),
        ..Gamepad::default()
    });
    app.gamepad(Gamepad::default());
    assert_eq!(app.summary(), page);
    let mut after = vec![0; WIDTH * HEIGHT];
    app.render(&mut after);
    // Проверяем саму карту между заголовком и подписью «Принять файл»: у клавиш в подписи есть
    // буква, у геймпада нет. Без тумана сид был бы тем же.
    let map = 90 * WIDTH..200 * WIDTH;
    assert!(before[map.clone()] == after[map]);
    press(&mut app, Action::Bag);
    assert!(app.back());
    assert_eq!(app.summary(), page);
    fs::remove_dir_all(dir).unwrap();
}

#[test]
fn a_failed_write_leaves_the_previous_setting_in_force() {
    let dir = std::env::temp_dir().join(format!("mur-marks-write-{}", std::process::id()));
    let mut app = App::open(&dir).unwrap();
    press(&mut app, Action::Atlas);
    press(&mut app, Action::Bag);
    let blocked = dir.join("worlds/settings.cfg");
    fs::create_dir_all(&blocked).unwrap();
    let mut before = vec![0; WIDTH * HEIGHT];
    app.render(&mut before);
    press(&mut app, Action::Enter);
    assert!(blocked.is_dir());
    let mut failed = vec![0; WIDTH * HEIGHT];
    app.render(&mut failed);
    let switch = 245 * WIDTH..295 * WIDTH;
    assert!(failed != before);
    assert!(before[switch.clone()] == failed[switch]);
    fs::remove_dir(&blocked).unwrap();
    // Файл оборвался или содержит незнакомый для записи тип. Не теряем чужие поля.
    for original in ["[access]\nsound=1\nkeys={", "[new]\nextra=Vector2(1, 2)\n"] {
        fs::write(&blocked, original).unwrap();
        press(&mut app, Action::Enter);
        assert_eq!(fs::read_to_string(&blocked).unwrap(), original);
    }
    // Чтение прошло, но создать временный файл не удалось. На диске остаётся
    // прежний текст. После повторной попытки соседняя настройка сохраняется.
    let original = "[access]\nsound=2\n";
    fs::write(&blocked, original).unwrap();
    let temp = blocked.with_extension("tmp");
    fs::create_dir(&temp).unwrap();
    press(&mut app, Action::Enter);
    assert_eq!(fs::read_to_string(&blocked).unwrap(), original);
    fs::remove_dir(&temp).unwrap();
    press(&mut app, Action::Enter);
    check_saved(&dir, true);
    let settings = ConfigFile::parse(&fs::read(&blocked).unwrap()).unwrap();
    assert_eq!(settings.get("access", "sound"), Some(&Variant::Int(2)));
    fs::remove_dir_all(dir).unwrap();
}

#[test]
fn touch_opens_marks_once_and_keeps_the_map() {
    let dir = std::env::temp_dir().join(format!("mur-marks-touch-{}", std::process::id()));
    for enabled in [true, false] {
        let mut app = App::open(&dir).unwrap().with_device(Device::Touch);
        let (wide, tall) = app.fit(Screen {
            size: (2400, 1080),
            dpi: 420,
            insets: [96, 0, 0, 0],
        });
        assert_eq!((wide, tall), (800, 360));
        // Атлас посередине широкого кадра.
        let tap = |app: &mut App, x, y| {
            app.pointer(0, 80 + x, y, true);
            app.pointer(0, 80 + x, y, false);
        };
        tap(&mut app, 545, 29);
        let page = app.summary();
        let mut frame = vec![0; wide * tall];
        app.render(&mut frame);
        let atlas = frame.clone();

        // Палец, открывший карточку, не выбирает мир и не нажимает кнопку на пути.
        for (x, y) in [(359, 58), (359, 58), (320, 160), (409, 270)] {
            app.pointer(0, 80 + x, y, true);
        }
        app.pointer(0, 80 + 409, 270, false);
        assert_eq!(app.summary(), page);
        app.render(&mut frame);
        assert!(frame != atlas, "Карточка не открылась");
        tap(&mut app, 198, 270);
        app.render(&mut frame);
        assert!(frame == atlas, "После закрытия изменился атлас");

        tap(&mut app, 359, 58);
        tap(&mut app, 409, 270);
        assert_eq!(app.summary(), page);
        check_saved(&dir, enabled);
        tap(&mut app, 198, 270);
        assert_eq!(app.summary(), page);
        check_saved(&dir, enabled);
    }
    fs::remove_dir_all(dir).unwrap();
}
