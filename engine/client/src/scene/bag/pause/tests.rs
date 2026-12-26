//! Меню паузы: мир под ним стоит, настройки слушаются сразу и остаются на диске, а каждая страница
//! влезает в кадр и слушается рамки.
use super::*;
use crate::{
    scene::{paint::Gallery, tests::terrace, Press},
    screen::{Frame, Screen},
    Action, App, Button as PadButton, Gamepad,
};
use std::{path::PathBuf, rc::Rc};

const PHONE: Screen = Screen {
    size: (2400, 1080),
    dpi: 420,
    insets: [96, 0, 0, 0],
};

/// Игра на площадке в небе.
struct Player {
    app: App,
    dir: PathBuf,
}

impl Player {
    fn start(name: &str, home: Device) -> Self {
        let dir = std::env::temp_dir().join(format!("mur-pause-{name}-{}", std::process::id()));
        let mut app = App::open(&dir).unwrap().with_device(home);
        app.gallery = Some(Rc::new(Gallery::new()));
        let mut scene = terrace();
        scene.fit(shape(home), home);
        scene.obey(&app.profile);
        app.frame = scene.shape;
        app.scene = Some(Box::new(scene));
        Self { app, dir }
    }

    fn scene(&mut self) -> &mut Scene {
        self.app.scene.as_mut().unwrap()
    }

    fn press(&mut self, action: Action) {
        self.app.key(action, true);
        self.app.key(action, false);
    }

    fn push(&mut self, button: PadButton) {
        let held = Gamepad {
            buttons: button.bit(),
            ..Gamepad::default()
        };
        for pad in [held, Gamepad::default()] {
            self.app.gamepad(pad);
            self.app.advance(17);
        }
    }

    /// Щёлкнуть кнопку с этими словами.
    fn click(&mut self, words: &str) {
        let scene = self.scene();
        let buttons = scene.pause_sheet().buttons;
        let button = buttons.iter().find(|button| button.2.starts_with(words));
        let Some((_, area, _)) = button else {
            panic!("Нет кнопки «{words}»: {buttons:?}");
        };
        let ((left, top), (x, y)) = (scene.shape.stage(), area.middle());
        self.app.pointer(0, left + x, top + y, true);
        self.app.pointer(0, left + x, top + y, false);
    }

    fn seconds(&mut self) -> f64 {
        self.scene().world.clock.seconds
    }

    fn told(&mut self) -> String {
        self.scene().pause.as_ref().unwrap().told.0.clone()
    }

    fn page(&mut self) -> Option<Page> {
        self.scene().pause.as_ref().map(|pause| pause.page)
    }
}

impl Drop for Player {
    fn drop(&mut self) {
        let _ = std::fs::remove_dir_all(&self.dir);
    }
}

fn shape(home: Device) -> Frame {
    match home {
        Device::Touch => PHONE.frame(),
        _ => STAGE,
    }
}

#[test]
fn the_world_waits_under_the_menu() {
    let mut player = Player::start("wait", Device::Keys);
    player.app.advance(250);
    let before = player.seconds();
    // Esc сначала закрывает рюкзак, а без окна ставит паузу.
    player.press(Action::Bag);
    player.press(Action::Close);
    assert!(!player.scene().has_window());
    player.press(Action::Close);
    player.app.advance(250);
    assert_eq!(
        (player.page(), player.seconds()),
        (Some(Page::Menu), before)
    );
    // Со страницы Esc возвращает в меню, а из меню — в игру.
    player.click("Настройки");
    assert_eq!(player.page(), Some(Page::Settings));
    player.press(Action::Close);
    assert_eq!(player.page(), Some(Page::Menu));
    player.press(Action::Close);
    player.app.advance(250);
    assert!(player.page().is_none() && player.seconds() > before);

    // На геймпаде рамка сразу стоит на «Продолжить», а A не достаётся котику.
    player.push(PadButton::Start);
    assert!(player.scene().is_steered());
    let y = player.scene().world.hero.position.y;
    player.push(PadButton::A);
    player.app.advance(100);
    assert_eq!(player.page(), None);
    assert_eq!(player.scene().world.hero.position.y, y);
    player.push(PadButton::Start);
    player.push(PadButton::Down);
    player.push(PadButton::A);
    assert_eq!(player.page(), Some(Page::Help(0)));
    player.push(PadButton::B);
    assert_eq!(player.page(), Some(Page::Menu));
    player.push(PadButton::Start);
    assert!(player.page().is_none());

    player.press(Action::Close);
    player.click("Выход из игры");
    assert!(player.app.asks_quit() && !player.app.asks_quit());
    player.click("К мирам");
    assert!(player.app.scene.is_none());
}

#[test]
fn settings_are_obeyed_at_once_and_remembered() {
    let mut player = Player::start("settings", Device::Touch);
    // «Назад» телефона: пауза, со страницы — меню, из меню — игра.
    assert!(player.app.back());
    player.click("Настройки");
    for level in ["Звук: средне", "Звук: тихо", "Звук: выключен"] {
        player.click("Звук");
        assert_eq!(player.scene().pause_sheet().buttons[0].2, level);
    }
    assert!(player.scene().world.tires && player.scene().world.traits.auto_step);
    player.click("Усталость и сон: да");
    player.click("Знаки цвета на лучах: нет");
    assert!(player.scene().color_marks);
    player.click("Ступеньки: сам");
    assert!(!player.scene().world.tires && !player.scene().world.traits.auto_step);
    assert!(player.app.back());
    player.click("Управление");
    let words = player.scene().pause_sheet().words;
    assert!(words.iter().any(|word| word.1 == help::JUMPED));
    let profile = App::open(&player.dir).unwrap().profile;
    assert_eq!(
        (profile.sound, profile.fatigue, profile.auto_step),
        (0, false, false)
    );

    // Свернули игру — она ждёт в меню, страница остаётся.
    player.app.pause().unwrap();
    assert_eq!(player.page(), Some(Page::Help(0)));
    player.scene().resume();
    player.app.pause().unwrap();
    assert_eq!(player.page(), Some(Page::Menu));
}

#[test]
fn a_moved_key_works_at_once_and_is_remembered() {
    let mut player = Player::start("keys", Device::Keys);
    player.press(Action::Close);
    player.click("Управление");
    player.click("Клавиши");
    // Никто не ждёт: клавиша делает своё обычное дело.
    assert!(!player.app.take_key(b'R'));
    player.click("E");
    assert!(player.told().contains("«Действие рядом»"));
    assert!(player.app.take_key(b'R'));
    assert_eq!(player.told(), "«Действие рядом» — R.");
    assert_eq!(b"RE".map(|key| player.app.logical(key)), [Some(b'E'), None]);
    // Занятая меняется местами, Esc передумывает, а Tab занять нельзя.
    player.click("Q");
    assert!(player.app.take_key(b'R'));
    let words = "«Импульс» — R, а «Действие рядом» теперь — Q.";
    assert_eq!(player.told(), words);
    player.click("Q");
    assert!(player.app.take_key(0x1b));
    assert!(player.told().is_empty() && player.page() == Some(Page::Keys));
    player.click("Q");
    assert!(player.app.take_key(b'\t'));
    assert!(player.told().starts_with("Эту клавишу занять нельзя"));
    assert_eq!(player.app.logical(b'Q'), Some(b'E'));
    let kept = App::open(&player.dir).unwrap();
    assert_eq!(kept.logical(b'R'), Some(b'Q'));
    // Справка и подсказки называют новую клавишу.
    player.press(Action::Close);
    let words = player.scene().pause_sheet().words;
    assert!(words.iter().any(|word| word.1 == "Q — держи"));
    player.click("Клавиши");
    player.click("Как было");
    assert_eq!(player.app.logical(b'E'), Some(b'E'));
}

#[test]
fn clock_key_and_help_belong_to_the_workshop() {
    use mur_glitch_core::world::Pace;
    for (device, key) in [(Device::Keys, "T"), (Device::Touch, "Солнце или месяц")] {
        for workshop in [false, true] {
            let shown = help::rows(device, true, workshop).any(|(label, _)| label == key);
            assert_eq!(shown, workshop);
        }
    }
    let mut player = Player::start("clock", Device::Keys);
    player.press(Action::Close);
    player.click("Управление");
    player.click("Клавиши");
    let sheet = player.scene().pause_sheet();
    assert!(!sheet.buttons.iter().any(|button| button.2 == "T"));
    player.scene().world.clock.pace = Pace::Workshop;
    check(&player.scene().pause_sheet(), player.scene().sizes().big);
    player.click("T");
    assert!(player.app.take_key(b'R'));
    assert_eq!(player.app.logical(b'R'), Some(b'T'));
    assert_eq!(player.scene().labels().key("T"), "R");
    assert_eq!(App::open(&player.dir).unwrap().logical(b'R'), Some(b'T'));
}

#[test]
fn every_page_fits_the_frame_and_listens_to_the_frame() {
    for home in [Device::Keys, Device::Touch] {
        for device in [home, Device::Gamepad] {
            let mut scene = terrace();
            scene.fit(shape(home), home);
            scene.play_with(device);
            scene.open_pause();
            let mut pages = vec![Page::Menu];
            let mut i = 0;
            while i < pages.len() {
                let page = pages[i];
                scene.turn_pause(page);
                let sheet = scene.pause_sheet();
                check(&sheet, scene.sizes().big);
                reach(&mut scene, &sheet);
                for (button, ..) in &sheet.buttons {
                    if let Button::Turn(next) = button {
                        if !pages.contains(next) {
                            pages.push(*next);
                        }
                    }
                }
                i += 1;
            }
            let keys = pages.contains(&Page::Keys);
            assert_eq!(keys, device == Device::Keys, "{home:?} {device:?}");
        }
    }
}

/// Надписи и кнопки внутри окна и не налезают друг на друга.
fn check(sheet: &Sheet, big: i32) {
    let Area(left, top, wide, tall) = sheet.frame.unwrap();
    assert!(left >= 0 && top >= 0 && wide <= STAGE.size.0 && tall <= STAGE.size.1);
    let inside = |Area(x, y, w, h): Area| {
        x >= left && y >= top && x + w <= left + wide && y + h <= top + tall
    };
    let ink = |words: &str, big: i32| text::width(words, big) - big;
    assert!(ink(&sheet.lead, big) < wide - 8, "{}", sheet.lead);
    let mut areas: Vec<(Area, &str)> = Vec::new();
    for (_, area, words) in &sheet.buttons {
        assert!(ink(words, big) < area.2 - 4, "{words}");
        areas.push((*area, words));
    }
    for ((x, y), words, _) in &sheet.words {
        areas.push((Area(*x, *y, ink(words, big), 7 * big), words));
    }
    for (i, (area, words)) in areas.iter().enumerate() {
        assert!(inside(*area), "{words}: {area:?}");
        for (other, others) in &areas[..i] {
            let apart = |a: i32, long: i32, b: i32, size: i32| a + long <= b || b + size <= a;
            let across = apart(area.0, area.2, other.0, other.2);
            assert!(
                across || apart(area.1, area.3, other.1, other.3),
                "«{words}» и «{others}»"
            );
        }
        for letter in words.chars().filter(|letter| *letter != ' ') {
            assert!(text::knows(letter), "Нет буквы «{letter}»");
        }
    }
}

/// До каждой кнопки можно дойти крестовиной.
fn reach(scene: &mut Scene, sheet: &Sheet) {
    let mut seen = vec![sheet.buttons[0].1];
    let mut i = 0;
    while i < seen.len() {
        for way in [(0, -1), (0, 1), (-1, 0), (1, 0)] {
            scene.point_to(seen[i]);
            scene.steer(way);
            let at = scene.cursor();
            let mut places = sheet.buttons.iter().map(|button| button.1);
            let place = places.find(|area| area.holds(at)).unwrap();
            if !seen.contains(&place) {
                seen.push(place);
            }
        }
        i += 1;
    }
    assert_eq!(seen.len(), sheet.buttons.len(), "{:?}", sheet.title);
}

#[test]
fn a_lost_setting_is_told_in_the_menu() {
    let mut player = Player::start("lost", Device::Keys);
    player.press(Action::Close);
    player.click("Настройки");
    // На месте папки миров — файл: записать некуда.
    let worlds = player.app.worlds.clone();
    let _ = std::fs::remove_dir_all(&worlds);
    std::fs::write(&worlds, b"").unwrap();
    player.click("Звук: громко");
    assert_eq!(player.told(), "Не записалось: мало места");
    assert_eq!(player.scene().sound, 3);
    player.scene().step(|_| false, Press::default());
}
