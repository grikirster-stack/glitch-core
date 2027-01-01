//! Меню паузы: мир под ним стоит, настройки слушаются сразу и остаются на диске, а каждая страница
//! влезает в кадр и слушается рамки.
mod cats;
mod home;
mod language;
mod save_as;

use super::*;
use crate::{
    narrator::{Order, Report},
    scene::{paint::Gallery, tests::terrace, Press},
    screen::{Frame, Screen},
    tr::Lang,
    worlds, Action, App, Button as PadButton, Gamepad,
};
use mur_glitch_core::{
    skills::Skills,
    terrain::Biome,
    world::{GameWorld, GiftNews, Pace},
};
use mur_glitch_net::{
    ether::{Air, Ether},
    Door, Gate, Passage, PORT,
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
        self.tap(words, |button| button.2.starts_with(words));
    }

    /// Щёлкнуть карточку: слова на ней нарисованы поверх.
    fn pick(&mut self, card: Button) {
        self.tap("", |button| button.0 == card);
    }

    fn tap(&mut self, words: &str, wanted: impl Fn(&&(Button, Area, String)) -> bool) {
        let scene = self.scene();
        let buttons = scene.pause_sheet().buttons;
        let Some((_, area, _)) = buttons.iter().find(wanted) else {
            panic!("Нет кнопки «{words}»: {buttons:?}");
        };
        let ((left, top), (x, y)) = (scene.shape.stage(), area.middle());
        self.app.pointer(0, left + x, top + y, true);
        self.app.pointer(0, left + x, top + y, false);
    }

    /// Прожить столько четвертей секунды.
    fn live(&mut self, quarters: usize) {
        (0..quarters).for_each(|_| self.app.advance(250));
    }

    /// Последнее, что сказала лента.
    fn news(&mut self) -> String {
        let notes = self.scene().notes.notes();
        notes.last().map_or(String::new(), |note| note.text.clone())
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
    for _ in 0..2 {
        player.push(PadButton::Down);
    }
    player.push(PadButton::A);
    assert_eq!(player.page(), Some(Page::Help(0)));
    player.push(PadButton::B);
    assert_eq!(player.page(), Some(Page::Menu));
    player.push(PadButton::Start);
    assert!(player.page().is_none());

    // Своей кнопки у журнала на геймпаде нет: он в меню. B закрывает его в игру.
    player.push(PadButton::Start);
    player.push(PadButton::Down);
    player.push(PadButton::A);
    assert!(player.page().is_none() && player.scene().journal.is_some());
    player.push(PadButton::B);
    assert!(!player.scene().has_window());

    player.press(Action::Close);
    player.click("Выход из игры");
    assert!(player.app.asks_quit() && !player.app.asks_quit());
    player.click("В меню");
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
    player.scene().shake = 0.1;
    player.click("Меньше глитча и мерцания: нет");
    assert!(player.scene().less_glitch);
    assert_eq!(player.scene().shake, 0.);
    player.click("Ступеньки: сам");
    assert!(!player.scene().world.tires && !player.scene().world.traits.auto_step);
    assert!(player.app.back());
    player.click("Управление");
    let words = player.scene().pause_sheet().words;
    assert!(words.iter().any(|word| word.1 == help::JUMPED));
    let profile = App::open(&player.dir).unwrap().profile;
    assert!(profile.less_glitch);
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

/// С клавиатурой котик перешагивает сам, как и на телефоне: новая игра начинается между фонарём и терминалом, и ни A,
/// ни D иначе никуда бы не вели. Не нравится — «Ступеньки: кнопкой».
#[test]
fn a_cat_on_the_keys_steps_over_the_lanterns() {
    let mut player = Player::start("steps", Device::Keys);
    let cat = worlds::player(&player.app.profile, Device::Keys);
    let world = GameWorld::new(31337, Biome::Meadow, cat);
    let start = world.hero.position;
    player.app.begin(world, None);
    let taught = "A и D — идти, пробел — прыжок, E — действие";
    let mut said = player.scene().notes.notes().iter();
    assert!(said.any(|note| note.original() == taught));

    let walk = |player: &mut Player, way: Action| {
        player.scene().world.hero.teleport(start);
        player.live(2);
        player.app.key(way, true);
        player.live(12);
        player.app.key(way, false);
        (player.scene().world.hero.position.x() - start.x()).abs()
    };
    for way in [Action::Left, Action::Right] {
        let away = walk(&mut player, way);
        assert!(away > 100., "{way:?}: {away}");
    }
    player.press(Action::Close);
    player.click("Настройки");
    player.click("Ступеньки: сам");
    player.press(Action::Close);
    player.click("Управление");
    let words = player.scene().pause_sheet().words;
    assert!(!words.iter().any(|word| word.1 == help::STEPS_UP));
    player.press(Action::Close);
    player.press(Action::Close);
    assert_eq!(player.page(), None);
    for way in [Action::Left, Action::Right] {
        let away = walk(&mut player, way);
        assert!(away < 20., "{way:?}: {away}");
    }
    assert!(!App::open(&player.dir).unwrap().profile.auto_step);
}

#[test]
fn calm_can_override_the_godot_profile_in_both_directions() {
    let mut player = Player::start("calm", Device::Keys);
    let godot = player.dir.join("godot");
    let path = godot.join("Мур-Глитч/profile.cfg");
    std::fs::create_dir_all(path.parent().unwrap()).unwrap();
    let original = "[access]\nless_glitch=true\n";
    std::fs::write(&path, original).unwrap();
    player.app.saves = Some(godot.clone());
    player.app.find_worlds();
    player.app.scene.as_mut().unwrap().obey(&player.app.profile);
    assert!(player.scene().less_glitch);

    player.push(PadButton::Start);
    for button in [Button::Turn(Page::Settings), Button::Calm] {
        let sheet = player.scene().pause_sheet();
        let at = sheet.buttons.iter().position(|b| b.0 == button).unwrap();
        // «Звук» и «Вслух» стоят в одном ряду.
        let mut rows: Vec<_> = sheet.buttons[..at].iter().map(|b| b.1 .1).collect();
        rows.dedup();
        for _ in rows {
            player.push(PadButton::Down);
        }
        player.push(PadButton::A);
    }
    assert_eq!(player.page(), Some(Page::Settings));
    assert!(!player.scene().less_glitch);
    let mut again = App::open(&player.dir).unwrap().with_saves(godot);
    again.find_worlds();
    assert!(!again.profile.less_glitch);

    player.click("Меньше глитча и мерцания: нет");
    assert!(player.scene().less_glitch);
    assert!(App::open(&player.dir).unwrap().profile.less_glitch);
    assert_eq!(std::fs::read_to_string(path).unwrap(), original);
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
fn fish_buy_skills_at_once_and_for_good() {
    let mut player = Player::start("skills", Device::Keys);
    player.scene().world.purse.fish = Some(57);
    let open = player.scene().world.bag.open();
    let before = player.seconds();
    // Клавиша открывает страницу прямо из мира и она же закрывает.
    player.press(Action::Skills);
    assert_eq!(player.page(), Some(Page::Skills(0)));
    player.press(Action::Skills);
    assert_eq!(player.page(), None);
    player.press(Action::Skills);
    player.pick(Button::Learn(Skill::Bag));
    assert_eq!(player.told(), "Выучено: рюкзак +6 ячеек!");
    player.pick(Button::Learn(Skill::Dig));
    player.pick(Button::Learn(Skill::Run));
    assert_eq!(player.told(), "Не хватает рыбок: есть 17, нужно 20");
    player.pick(Button::Learn(Skill::Worms));
    assert_eq!(player.told(), "Сначала твои черви: рейсов 0 из 40");
    assert_eq!(player.seconds(), before);
    let world = &player.scene().world;
    assert_eq!((world.bag.open(), world.purse.fish), (open + 6, Some(17)));
    assert_eq!(world.traits.dig, 1.15);

    // Навыки и кошелёк уже на диске, и в другом мире котик их помнит.
    let again = App::open(&player.dir).unwrap();
    let skills = Skills(again.profile.skills);
    let levels = [Skill::Bag, Skill::Dig, Skill::Run].map(|skill| skills.level(skill));
    assert_eq!(levels, [1, 1, 0]);
    let purse = crate::worlds::purse(&again.worlds, &again.profile);
    assert_eq!(purse.fish, Some(17));
    player.press(Action::Close);
    assert_eq!(player.page(), None);

    // Из меню «Назад» возвращает в меню. В мастерской рыбок нет, и навыкам не учат.
    player.press(Action::Close);
    player.click("Навыки котика (рыбок: 17)");
    player.click("Назад");
    assert_eq!(player.page(), Some(Page::Menu));
    player.press(Action::Close);
    player.scene().world.purse.fish = None;
    player.press(Action::Skills);
    assert_eq!(player.page(), None);

    // Заработал на новый уровень — об этом говорят, но не чаще раза в день.
    let hint = "Рыбок хватает на навык котика! K — навыки котика";
    player.scene().world.purse.fish = Some(20);
    for day in [3, 3, 4] {
        player.scene().world.clock.day = day;
        player.scene().hint_skill();
    }
    let notes = player.scene().notes.notes();
    let hints = notes.iter().filter(|note| note.text == hint);
    assert_eq!(hints.count(), 2);
}

#[test]
fn both_versions_of_the_game_share_fish_and_skills() {
    let mut player = Player::start("two-games", Device::Keys);
    let games = player.dir.join("godot");
    let profile = games.join("Мур-Глитч").join("profile.cfg");
    std::fs::create_dir_all(profile.parent().unwrap()).unwrap();
    let catch = |fish: i64| {
        let file = format!("[wallet]\n\nfish={fish}\n\n[skills]\n\nlevels=2\n");
        std::fs::write(&profile, file).unwrap();
    };
    let known = |app: &mut App| {
        app.saves = Some(games.clone());
        app.find_worlds();
        crate::worlds::purse(&app.worlds, &app.profile)
    };
    catch(50);
    player.scene().world.purse = known(&mut player.app);
    // Мир открыт, а в игре на Godot тем временем поймали ещё тридцать.
    catch(80);
    player.press(Action::Skills);
    player.pick(Button::Learn(Skill::Health));
    let mut again = App::open(&player.dir).unwrap();
    assert_eq!(known(&mut again).fish, Some(80 - 25));
    let skills = Skills(again.profile.skills);
    let levels = [Skill::Dig, Skill::Health].map(|skill| skills.level(skill));
    assert_eq!(levels, [2, 1]);
}

#[test]
fn a_dawn_gift_waits_for_a_calm_paw_and_a_clear_choice() {
    let mut player = Player::start("gift", Device::Keys);
    player.live(4);
    let came = |player: &mut Player| {
        player.scene().world.gifts.waits = true;
        player.scene().world.gift_news.push(GiftNews::Came);
        player.scene().hear_gifts();
    };
    came(&mut player);
    assert_eq!(
        player.news(),
        "Подарок рассвета ждёт! Нажми P и выбери одно из трёх"
    );
    // Открыт рюкзак — подарок ждёт, пока его закроют.
    player.press(Action::Bag);
    player.live(12);
    assert!(player.scene().window.open);
    player.press(Action::Close);
    player.live(9);
    assert_eq!(player.page(), None);
    // Кнопку мыши держали, пока окно не открылось. Подарка она не выберет, как ни веди.
    let card = player.scene().world.gift_cards()[1];
    player.app.pointer(0, 300, 180, true);
    player.live(2);
    assert_eq!(player.page(), Some(Page::Gift));
    player.live(4);
    for y in [180, 210, 150] {
        player.app.pointer(0, 320, y, true);
    }
    player.app.pointer(0, 320, 180, false);
    assert!(player.scene().world.gifts.waits);
    player.pick(Button::Take(card));
    assert_eq!(player.page(), None);
    let worn: Vec<_> = player.scene().world.gifts.worn.worn().collect();
    assert_eq!(worn, [card]);
    let words = format!("Подарок рассвета: «{}» — {}", card.name(), card.effect());
    assert_eq!(player.news(), words);
    assert!(player.scene().touched);

    // «Потом» — значит, окно само больше не откроется. Его зовут клавишей или щелчком по полоске.
    came(&mut player);
    player.live(11);
    player.click("Потом");
    assert_eq!(player.page(), Some(Page::Gift), "щёлкнули слишком рано");
    player.live(4);
    player.click("Потом");
    player.live(16);
    assert_eq!(player.page(), None);
    player.press(Action::Gift);
    assert_eq!(player.page(), Some(Page::Gift));
    player.press(Action::Close);
    let (x, y) = (120, 12);
    assert!(player.scene().on_gifts((x, y)));
    player.app.pointer(0, x, y, true);
    player.app.pointer(0, x, y, false);
    assert_eq!(player.page(), Some(Page::Gift));
    player.press(Action::Close);

    // В мастерской подарков нет вовсе.
    player.scene().world.clock.pace = Pace::Workshop;
    player.press(Action::Gift);
    assert!(player.page().is_none() && !player.scene().on_gifts((x, y)));
}

/// Справка говорит, что геймпад можно просто подключить, а тому, кто им уже играет, — нет. И на компьютере она остаётся
/// одной страницей на любом языке.
#[test]
fn help_offers_a_gamepad_and_keeps_to_one_page() {
    let is_offered = |device| {
        let mut rows = help::rows(device, (true, false), false, false);
        rows.any(|(key, _)| key == "Геймпад")
    };
    let homes = [Device::Keys, Device::Touch, Device::Gamepad];
    assert_eq!(homes.map(is_offered), [true, true, false]);
    for code in ["ru", "en", "es", "pt", "id", "tr"] {
        let mut scene = terrace();
        scene.lang = Lang::from_code(code);
        scene.fit(shape(Device::Keys), Device::Keys);
        scene.open_pause();
        scene.turn_pause(Page::Help(0));
        let sheet = scene.pause_sheet();
        let mut buttons = sheet.buttons.iter();
        let is_split = buttons.any(|(button, ..)| matches!(button, Button::Turn(Page::Help(_))));
        assert!(!is_split, "{code}");
    }
}

#[test]
fn clock_key_and_help_belong_to_the_workshop() {
    let rows = [
        (Device::Keys, "T", "K, P"),
        (Device::Touch, "Солнце или месяц", "Коробочка вверху"),
    ];
    for (device, clock, gifts) in rows {
        for workshop in [false, true] {
            let shown = |key| {
                help::rows(device, (true, false), workshop, false).any(|(label, _)| label == key)
            };
            assert_eq!((shown(clock), shown(gifts)), (workshop, !workshop));
        }
    }
    let mut player = Player::start("clock", Device::Keys);
    player.press(Action::Close);
    player.click("Управление");
    player.click("Клавиши");
    let sheet = player.scene().pause_sheet();
    let known = |key: &str| sheet.buttons.iter().any(|button| button.2 == key);
    assert!(known("T") && known("K") && known("P"));
    // С друзьями T — чат, а в мастерской их не бывает, и там это часы.
    let names = |sheet: &Sheet, name| sheet.words.iter().any(|(_, words, _)| words == name);
    assert!(names(&sheet, "Чат с друзьями") && !names(&sheet, "Часы мастерской"));
    player.scene().world.clock.pace = Pace::Workshop;
    let sheet = player.scene().pause_sheet();
    assert!(!names(&sheet, "Чат с друзьями") && names(&sheet, "Часы мастерской"));
    check(&sheet, player.scene().sizes().big);
    player.click("T");
    assert!(player.app.take_key(b'R'));
    assert_eq!(player.app.logical(b'R'), Some(b'T'));
    assert_eq!(player.scene().labels().key("T"), "R");
    assert_eq!(App::open(&player.dir).unwrap().logical(b'R'), Some(b'T'));
}

#[test]
fn every_page_fits_the_frame_and_listens_to_the_frame() {
    // Подарок ждёт, а котик носит уже три. Потом — все сразу, из старого мира.
    let states = [(true, Perk::ALL[..3].to_vec()), (false, Perk::ALL.to_vec())];
    let homes = [Device::Keys, Device::Touch];
    for (home, (waits, worn)) in homes.into_iter().flat_map(|home| {
        let states = states.clone().into_iter();
        states.map(move |state| (home, state))
    }) {
        for device in [home, Device::Gamepad] {
            let mut scene = terrace();
            scene.world.purse.fish = Some(99_999);
            scene.world.gifts.waits = waits;
            for &perk in &worn {
                scene.world.gifts.worn.set(perk, true);
            }
            scene.fit(shape(home), home);
            scene.play_with(device);
            scene.open_pause();
            let mut pages = vec![Page::Menu, Page::Rules, Page::Exit, Page::Purse];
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
            assert!(pages.contains(&Page::Gift));
            let skills = pages.iter().filter(|page| matches!(page, Page::Skills(_)));
            assert_eq!(skills.count(), if scene.phone { 2 } else { 1 });
        }
    }
}

/// Дверь на роутере: из интернета мир видно по этому адресу.
fn gate() -> Gate {
    Gate {
        at: "93.184.216.34:24663".parse().unwrap(),
        router: [192, 168, 1, 1].into(),
    }
}

#[test]
fn a_page_for_far_friends_fits_whatever_the_router_says() {
    for (home, device) in [
        (Device::Keys, Device::Keys),
        (Device::Keys, Device::Gamepad),
        (Device::Touch, Device::Touch),
    ] {
        let mut scene = terrace();
        scene.fit(shape(home), home);
        scene.play_with(device);
        scene.invite(Ether::new(Air::default()).wire(1), PORT);
        scene.pretend_friends(&["Пушок", "Снежок", "Котик-Великолепн"]);
        scene.open_pause();
        for passage in [
            Passage::Asking,
            Passage::Open(gate()),
            Passage::Shut(Trouble::Silent),
            Passage::Shut(Trouble::Refused),
            Passage::Shut(Trouble::Shared),
        ] {
            scene.open_door(|_| Door::known(passage));
            for page in [Page::Friends, Page::Far, Page::Manual, Page::Settings] {
                scene.turn_pause(page);
                let sheet = scene.pause_sheet();
                check(&sheet, scene.sizes().big);
                reach(&mut scene, &sheet);
                let is_code = page == Page::Far && passage == Passage::Open(gate());
                assert_eq!(sheet.code.is_some(), is_code);
            }
        }
    }
}

#[test]
fn a_friend_in_another_home_gets_a_code() {
    let mut player = Player::start("far", Device::Keys);
    let scene = player.scene();
    scene.invite(Ether::new(Air::default()).wire(1), PORT);
    scene.open_pause();
    scene.turn_pause(Page::Friends);
    // Роутер просим только по кнопке. Настоящего в тестах не трогаем.
    let press = |scene: &mut Scene, button: Button| {
        let buttons = scene.pause_sheet().buttons;
        let area = buttons.iter().find(|place| place.0 == button).unwrap().1;
        scene.point_to(area);
        scene.press_pause()
    };
    assert_eq!(press(scene, Button::Turn(Page::Far)), Some(Wish::Door));
    scene.open_door(|port| {
        assert_eq!(port, PORT);
        Door::known(Passage::Shut(Trouble::Silent))
    });
    assert_eq!(press(scene, Button::Door), Some(Wish::Door));
    scene.open_door(|_| Door::known(Passage::Open(gate())));
    let code = scene.pause_sheet().code.unwrap().2;
    // Со страницы и обратно: второй раз роутер не спрашиваем, и код прежний.
    player.press(Action::Close);
    assert_eq!(player.page(), Some(Page::Friends));
    player.click("Друг в другом доме");
    assert_eq!(player.scene().pause_sheet().code.unwrap().2, code);
    player.click(SHARE);
    let letter = player.app.asks_share().unwrap();
    assert_eq!(player.app.asks_share(), None);
    for (done, words) in [(false, "Не скопировалось"), (true, "Скопировано")]
    {
        player.app.shared(done);
        assert!(player.told().starts_with(words));
    }
    let invite = Invite::find(&letter).unwrap();
    assert_eq!(Invite::spell(&invite.code()), code);
    assert_eq!(invite.address(), gate().at.into());
    // Порт открыли вручную: адрес нужен внешний, и код из него такой же, с тем же ключом.
    player
        .scene()
        .open_door(|_| Door::known(Passage::Shut(Trouble::Silent)));
    player.click("Вручную");
    player.click("Вставить адрес");
    assert!(player.app.asks_paste());
    for (text, words) in [
        ("привет", "Адреса тут нет"),
        ("192.168.1.5", "Это домашний"),
    ] {
        player.app.paste(text);
        assert!(player.told().starts_with(words) && player.page() == Some(Page::Manual));
    }
    player.app.paste("Ваш IP: 93.184.216.35");
    assert_eq!(player.page(), Some(Page::Far));
    player.click(SHARE);
    let by_hand = Invite::find(&player.app.asks_share().unwrap()).unwrap();
    let at = format!("93.184.216.35:{PORT}").parse().unwrap();
    assert_eq!((by_hand.address(), by_hand.key), (at, invite.key));
    // Закрытый мир роутер больше не показывает, а у нового и ключ новый.
    player.click("Назад");
    player.click("Закрыть мир");
    assert!(player.scene().party.is_none());
    let scene = player.scene();
    scene.open_door(|_| panic!("мир закрыт"));
    scene.invite(Ether::new(Air::default()).wire(1), PORT);
    scene.open_door(|_| Door::known(Passage::Open(gate())));
    scene.turn_pause(Page::Far);
    assert_ne!(scene.pause_sheet().code.unwrap().2, code);
}

#[test]
fn a_problem_report_names_the_build_and_the_world_but_not_the_player() {
    let mut player = Player::start("report", Device::Keys);
    player.scene().say("Котик нашёл яблоко");
    player.press(Action::Close);
    player.click("Настройки");
    player.click("Нашёл ошибку?");
    assert!(player.app.asks_share().is_none());
    let report = player.app.asks_report().expect("отчёт ждёт буфера обмена");
    assert!(report.starts_with("Мур-Глитч на Rust · "), "{report}");
    assert!(report.contains("Мир: свободная игра"), "{report}");
    assert!(report.contains("Лента: Котик нашёл яблоко"), "{report}");
    assert!(report.ends_with("Что случилось? Напиши здесь:"), "{report}");
    let title = player.scene().world.title.clone();
    assert!(title.is_empty() || !report.contains(&title), "{report}");
    player.app.reported(true);
    assert!(player.told().starts_with("Отчёт скопирован"));
    assert_eq!(player.page(), Some(Page::Settings));
    // Отчёт не мешает коду для друга: его ответ — прежний.
    player.app.shared(false);
    assert!(player.told().starts_with("Не скопировалось"));
}

/// «Читать вслух» здоровается сразу, помнит выбор и честно говорит, почему молчит.
#[test]
fn reading_aloud_greets_the_player_and_admits_why_it_is_silent() {
    fn orders(player: &mut Player) -> Vec<Order> {
        player.app.advance(17);
        std::iter::from_fn(|| player.app.asks_voice()).collect()
    }
    fn hear(player: &mut Player, is_busy: bool, is_missing: bool) {
        player.app.hear_voice(Report {
            is_busy,
            is_missing,
        });
    }
    let mut player = Player::start("aloud", Device::Touch);
    assert!(player.app.back());
    player.click("Настройки");
    assert_eq!(orders(&mut player), [], "без просьбы не читает");
    player.click("Вслух: нет");
    let told = orders(&mut player);
    let [Order::Say(speech)] = &told[..] else {
        panic!("{told:?}");
    };
    assert_eq!(speech.text, "Мяу! Теперь я читаю вслух.");
    assert_eq!((speech.lang, speech.loud), ("ru", 100));
    assert!(App::open(&player.dir).unwrap().profile.aloud);
    // Под голос звуки игры отходят на ступень, а самые тихие остаются.
    let level = |player: &mut Player, sound: u8| {
        player.app.profile.sound = sound;
        player.app.loudness()
    };
    assert_eq!(
        [3, 2, 1, 0].map(|sound| level(&mut player, sound)),
        [2, 1, 1, 0]
    );
    player.app.profile.sound = 3;

    // Окно закрыли — то, что в нём звучало, дослушивать незачем.
    hear(&mut player, true, false);
    assert!(player.app.back() && player.app.back());
    assert_eq!(player.page(), None);
    assert_eq!(orders(&mut player), [Order::Hush]);
    assert_eq!(player.app.loudness(), 3);

    // Русского голоса в телефоне нет. Включили ещё раз — вдруг его уже поставили.
    assert!(player.app.back());
    player.click("Настройки");
    for _ in 0..2 {
        hear(&mut player, false, false);
        player.click("Вслух: да");
        player.click("Вслух: нет");
        assert!(!orders(&mut player).is_empty());
        assert_eq!(player.told(), "");
        hear(&mut player, false, true);
        assert_eq!(
            player.told(),
            "На этом устройстве нет голоса для твоего языка"
        );
    }

    // Без звука молчит и голос.
    for _ in 0..3 {
        player.click("Звук");
    }
    player.click("Вслух: да");
    orders(&mut player);
    player.click("Вслух: нет");
    assert_eq!(player.told(), "Звук выключен, и голос молчит");
    assert_eq!(orders(&mut player), []);
}

/// «Вибрация» выключается одним нажатием, выбор помнит профиль, а включили снова — телефон тут же мурлычет. На компьютере
/// мотора нет, и кнопки тоже.
#[test]
fn one_press_turns_the_vibration_off() {
    let mut player = Player::start("vibration", Device::Touch);
    assert!(player.app.back());
    player.click("Настройки");
    player.click("Вибрация: да");
    assert_eq!(player.app.asks_buzz(), None);
    assert!(!App::open(&player.dir).unwrap().profile.vibration);
    player.click("Вибрация: нет");
    let purr = player.app.asks_buzz().expect("телефон мурлычет");
    assert!(purr.len() > 20 && player.app.asks_buzz().is_none());
    assert!(App::open(&player.dir).unwrap().profile.vibration);

    let mut player = Player::start("vibration-keys", Device::Keys);
    player.press(Action::Close);
    player.click("Настройки");
    let sheet = player.scene().pause_sheet();
    let mut words = sheet.buttons.iter().map(|(_, _, words)| words);
    assert!(!words.any(|words| words.starts_with("Вибрация")));
}

/// Надписи и кнопки внутри окна и не налезают друг на друга.
fn check(sheet: &Sheet, big: i32) {
    check_small(sheet, big, big);
}

/// То же, но подписи кнопок и строка под названием могут быть мельче, до `least`: так рисуют перевод,
/// которому под пальцем тесно.
fn check_small(sheet: &Sheet, big: i32, least: i32) {
    let Area(left, top, wide, tall) = sheet.frame.unwrap();
    assert!(left >= 0 && top >= 0 && wide <= STAGE.size.0 && tall <= STAGE.size.1);
    let inside = |Area(x, y, w, h): Area| {
        x >= left && y >= top && x + w <= left + wide && y + h <= top + tall
    };
    let ink = |words: &str, big: i32| text::width(words, big) - big;
    assert!(ink(&sheet.lead, least) < wide - 8, "{}", sheet.lead);
    let mut areas: Vec<(Area, &str)> = Vec::new();
    for (_, area, words) in &sheet.buttons {
        assert!(ink(words, least) < area.2 - 4, "{words}");
        areas.push((*area, words));
    }
    for ((x, y), words, _) in &sheet.words {
        areas.push((Area(*x, *y, ink(words, big), 7 * big), words));
    }
    for (area, words) in sheet.notes.iter().chain(&sheet.speech) {
        assert!(ink(words, big) < area.2 - 8, "{words}");
        areas.push((*area, words));
    }
    for row in &sheet.cats {
        assert!(ink(&row.2, least) < row.0 .2 - 36, "{}", row.2);
        areas.push((row.0, &row.2));
    }
    if let Some((area, size, code)) = &sheet.code {
        assert!(ink(code, *size) < area.2 - 8 && 7 * size <= area.3);
        areas.push((*area, code));
    }
    let leaf = sheet.aside.iter();
    let leaf = leaf.flat_map(|(area, lines)| lines.iter().map(move |line| (area.2 - 16, 1, line)));
    let news = sheet.news.iter();
    let news = news.flat_map(|(area, _, big, lines)| {
        let room = area.2 - 24;
        lines.iter().map(move |line| (room, *big, line))
    });
    let asks = sheet.asks.iter();
    let asks = asks.flat_map(|(area, big, lines)| {
        let room = area.2 + 1;
        lines.iter().map(move |line| (room, *big, line))
    });
    for (room, big, line) in leaf.chain(news).chain(asks) {
        assert!(ink(line, big) < room, "{line}");
        assert!(line.chars().all(|c| c == ' ' || text::knows(c)), "{line}");
    }
    areas.extend(
        sheet
            .news
            .iter()
            .map(|(area, .., lines)| (*area, &*lines[0])),
    );
    areas.extend(
        sheet
            .asks
            .iter()
            .map(|(area, _, lines)| (*area, &*lines[0])),
    );
    if let Some((area, lines)) = &sheet.aside {
        let Area(x, y, w, h) = *area;
        if x > 0 {
            // Листок лежит рядом с окном, в кадре.
            assert!(x >= left + wide && x + w <= STAGE.size.0 && y + h <= STAGE.size.1);
        } else {
            areas.push((*area, &lines[0]));
        }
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
    let live = |button: &&(Button, Area, String)| button.0 != Button::Nothing;
    let mut seen = vec![sheet.buttons.iter().find(live).unwrap().1];
    let mut i = 0;
    while i < seen.len() {
        for way in [(0, -1), (0, 1), (-1, 0), (1, 0)] {
            scene.point_to(seen[i]);
            scene.steer(way);
            let at = scene.cursor();
            let mut places = sheet.buttons.iter().filter(live).map(|button| button.1);
            let place = places.find(|area| area.holds(at)).unwrap();
            if !seen.contains(&place) {
                seen.push(place);
            }
        }
        i += 1;
    }
    let count = sheet.buttons.iter().filter(live).count();
    assert_eq!(seen.len(), count, "{:?}", sheet.title);
}

#[test]
fn play_map_keeps_the_workshop_and_opens_a_named_survival_game() {
    use mur_glitch_core::world::save;
    for home in [Device::Keys, Device::Touch] {
        let mut p = Player::start("play", home);
        p.app.scene = None;
        p.press(Action::Atlas);
        p.press(Action::WorkshopClock);
        p.press(Action::Use);
        p.press(Action::Enter);
        assert!(p.app.editing());
        p.press(Action::WorkshopClock); // С постоянного дня на ночь.
        let original = p.app.file.clone();
        p.press(Action::Close);
        let sheet = p.scene().pause_sheet();
        check(&sheet, p.scene().sizes().big);
        reach(p.scene(), &sheet);
        assert!(!sheet
            .buttons
            .iter()
            .any(|b| matches!(b.0, Button::Turn(Page::Skills(_)))));
        p.click("Играть на этой карте");
        assert!(p.page().is_none());
        assert!(!p.scene().world.is_workshop());
        let map = p.app.worlds.join("s_Моя_карта.mgw");
        assert_eq!(p.app.file, map);
        let open = |path| save::decode(&std::fs::read(path).unwrap()).unwrap();
        let workshop = open(&original);
        let saved = open(&map);
        assert!(workshop.summary().creative);
        assert_eq!(workshop.data.get("game").unwrap().int("clock_mode", -1), 3);
        assert!(!saved.summary().creative);
        assert_eq!(saved.summary().title, "Моя карта");
        assert_eq!(saved.data.get("game").unwrap().int("clock_mode", -1), 0);
        assert_eq!(
            saved.data.text("world_pack", ""),
            workshop.data.text("world_pack", "")
        );
        let before = std::fs::read(&original).unwrap();
        p.press(Action::Close);
        let menu = p.scene().pause_sheet();
        assert!(menu
            .buttons
            .iter()
            .any(|b| matches!(b.0, Button::Turn(Page::Skills(_)))));
        assert!(!menu.buttons.iter().any(|b| b.0 == Button::PlayMap));
        p.app.grant(Some(Wish::PlayMap));
        assert!(!p.app.worlds.join("s_Моя_карта_2.mgw").exists());
        p.click("В меню");
        p.press(Action::Enter);
        assert_eq!(p.app.file, map);
        assert_eq!(std::fs::read(&original).unwrap(), before);
    }
}

#[test]
fn play_map_never_replaces_a_file_claimed_while_the_workshop_was_open() {
    let mut p = Player::start("play-collision", Device::Keys);
    p.app.scene = None;
    p.press(Action::Atlas);
    p.press(Action::WorkshopClock);
    p.press(Action::Enter);
    // Как при открытии из папки Godot: имя копии выбрано, но файл ещё не создан.
    p.app.file = p.app.worlds.join("s_Вторая.mgw");
    p.app.first_write = true;
    let reserved = p.app.file.clone();
    std::fs::write(&reserved, b"other").unwrap();
    p.push(PadButton::Start);
    for _ in 0..4 {
        p.push(PadButton::Down);
    }
    p.push(PadButton::A);
    assert!(!p.scene().world.is_workshop());
    assert_eq!(std::fs::read(&reserved).unwrap(), b"other");
    assert!(p.app.worlds.join("s_Вторая_2.mgw").exists());
    assert_eq!(p.app.file, p.app.worlds.join("s_Моя_карта.mgw"));
}

#[test]
fn handmade_stars_go_to_the_map_and_skills_use_the_profile() {
    let mut p = Player::start("map-fish", Device::Keys);
    let godot = p.dir.join("godot");
    let path = godot.join("Мур-Глитч/profile.cfg");
    std::fs::create_dir_all(path.parent().unwrap()).unwrap();
    let profile = "[wallet]\nfish=60\nmap_123=12\nmap_456=20\n";
    std::fs::write(&path, profile).unwrap();
    p.app.saves = Some(godot);
    p.app.scene = None;
    p.press(Action::Atlas);
    p.press(Action::WorkshopClock);
    p.press(Action::Enter);
    p.scene()
        .world
        .rest
        .get_mut("game")
        .unwrap()
        .set("fish_run", "123");
    p.press(Action::Close);
    p.click("Играть на этой карте");
    let balance = |p: &mut Player| {
        let purse = &p.scene().world.purse;
        (purse.fish.unwrap(), purse.skill_fish().unwrap())
    };
    assert_eq!(balance(&mut p), (12, 60));
    assert!(p.scene().world.wish());
    p.app.keep_purse();
    p.press(Action::Skills);
    p.pick(Button::Learn(Skill::Health));
    assert_eq!(balance(&mut p), (13, 35));
    p.press(Action::Close);
    p.press(Action::Atlas);
    let file = crate::worlds::purse(&p.app.worlds, &p.app.profile);
    assert_eq!(file.fish, Some(35));
    assert_eq!((file.maps["map_123"], file.maps["map_456"]), (13, 20));
    p.press(Action::Enter);
    assert_eq!(balance(&mut p), (13, 35));
    assert!(!p.scene().world.wish(), "звезда уже оплачена");
    assert_eq!(std::fs::read_to_string(path).unwrap(), profile);
}

#[test]
fn play_map_stays_in_pause_if_the_workshop_did_not_save() {
    let mut p = Player::start("play-failed", Device::Keys);
    p.app.scene = None;
    p.press(Action::Atlas);
    p.press(Action::WorkshopClock);
    p.press(Action::Enter);
    let original = p.app.file.clone();
    // У файла сохранения дочерней папки быть не может.
    p.app.file = original.join("s_ошибка.mgw");
    p.press(Action::Close);
    p.click("Играть на этой карте");
    assert_eq!(p.told(), "Мастерская не записалась");
    assert!(p.scene().world.is_workshop());
    assert!(!p.app.worlds.join("s_Моя_карта.mgw").exists());
    p.app.file = original;
    p.click("Играть на этой карте");
    assert!(!p.scene().world.is_workshop());
}

#[test]
fn returning_from_an_unsaved_trial_restores_the_original_even_after_changes() {
    for home in [Device::Keys, Device::Touch] {
        let mut p = playing_map("trial", home);
        let copy = p.app.file.clone();
        let source = p.app.worlds.join("s_Мастерская_1.mgw");
        let before = std::fs::read(&source).unwrap();
        p.scene().world.clock.day = 8;
        p.scene().touched = true;
        p.press(Action::Close);
        p.click("Настройки");
        p.click("Звук");
        p.press(Action::Close);
        p.app.lost_focus().unwrap();
        // Самое длинное меню. Кнопки не должны уйти за край.
        p.scene().world.gifts.waits = true;
        let sheet = p.scene().pause_sheet();
        assert!(sheet.lead.contains("проба исчезнет"));
        check(&sheet, p.scene().sizes().big);
        reach(p.scene(), &sheet);
        p.click("В мастерскую");
        assert_eq!(p.app.file, source);
        assert!(p.scene().world.is_workshop());
        assert_eq!(p.scene().world.clock.day, 1);
        assert_eq!(p.scene().world.clock.time, 0.85);
        assert_eq!(std::fs::read(&source).unwrap(), before);
        assert!(!copy.exists());
        p.press(Action::Close);
        p.click("Играть на этой карте");
        assert_eq!(p.app.file, copy, "имя снова свободно");
    }
}

#[test]
fn trial_started_at_the_slot_returns_to_the_editor_and_only_keeps_saved_copies() {
    let mut p = Player::start("slot-play", Device::Keys);
    p.app.scene = None;
    for action in [
        Action::Atlas,
        Action::WorkshopClock,
        Action::Enter,
        Action::WorkshopClock,
    ] {
        p.press(action);
    }
    let source = p.app.file.clone();
    for save in [false, true] {
        p.press(Action::Atlas);
        p.press(Action::WorkshopClock);
        p.press(Action::Place);
        assert!(p.scene().map_start.as_ref().unwrap().trial);
        let copy = p.app.file.clone();
        let original = std::fs::read(&source).unwrap();
        assert_ne!(copy, source);
        assert!(copy.exists());
        if save {
            p.app.quick_save();
        }
        p.press(Action::Close);
        p.click("В мастерскую");
        assert_eq!(p.app.file, source);
        assert!(p.app.editing());
        assert_eq!(p.scene().world.clock.time, 0.85);
        assert_eq!(std::fs::read(&source).unwrap(), original);
        assert_eq!(copy.exists(), save);
    }
}

fn playing_map(name: &str, home: Device) -> Player {
    let mut p = Player::start(name, home);
    p.app.scene = None;
    for action in [
        Action::Atlas,
        Action::WorkshopClock,
        Action::Use,
        Action::Enter,
        Action::WorkshopClock,
        Action::Close,
    ] {
        p.press(action);
    }
    p.click("Играть на этой карте");
    assert!(p.scene().map_start.as_ref().unwrap().trial);
    p
}

#[test]
fn saving_a_trial_keeps_it_and_return_updates_the_saved_game() {
    for how in ["pause", "f5", "android", "dawn"] {
        let mut p = playing_map(
            how,
            if how == "android" {
                Device::Touch
            } else {
                Device::Keys
            },
        );
        let copy = p.app.file.clone();
        match how {
            "f5" => p.app.quick_save(),
            "pause" => {
                p.press(Action::Close);
                p.app.quick_save();
                assert!(p.scene().map_start.as_ref().unwrap().trial);
                p.click("Сохранить");
                assert_eq!(p.told(), "Игра сохранена");
                assert!(!p.scene().pause_sheet().lead.contains("проба"));
            }
            "android" => p.app.pause().unwrap(),
            _ => {
                p.scene().world.clock.day += 1;
                p.app.advance(17);
            }
        }
        assert!(!p.scene().map_start.as_ref().unwrap().trial, "{how}");
        p.scene().world.clock.day = 7;
        if !p.scene().is_paused() {
            p.press(Action::Close);
        }
        p.click("В мастерскую");
        assert!(p.scene().world.is_workshop());
        let read = std::fs::read(&copy).unwrap();
        let saved = mur_glitch_core::world::save::decode(&read).unwrap();
        assert_eq!(saved.summary().day, 7);
        p.press(Action::Close);
        p.click("Играть на этой карте");
        assert_eq!(p.scene().world.title, "Моя карта 2");
        assert_eq!(std::fs::read(&copy).unwrap(), read);
    }
}

#[test]
fn another_window_cannot_lose_its_progress_on_save_or_return() {
    let mut p = playing_map("conflict", Device::Keys);
    let first = p.app.file.clone();
    let taken = p.app.worlds.join("s_Моя_карта_2.mgw");
    std::fs::write(&taken, b"other game").unwrap();
    std::fs::write(&first, b"another window").unwrap();
    p.app.quick_save();
    let second = p.app.file.clone();
    assert_eq!(p.scene().world.title, "Моя карта 3");
    assert_eq!(second, p.app.worlds.join("s_Моя_карта_3.mgw"));
    std::fs::write(&second, b"more progress").unwrap();
    p.scene().world.clock.day = 9;
    p.press(Action::Close);
    p.click("В мастерскую");
    assert!(p.scene().world.is_workshop());
    let last = p.app.worlds.join("s_Моя_карта_4.mgw");
    let saved = mur_glitch_core::world::save::decode(&std::fs::read(last).unwrap()).unwrap();
    assert_eq!(saved.summary().day, 9);
    assert_eq!(saved.summary().title, "Моя карта 4");
    assert_eq!(std::fs::read(first).unwrap(), b"another window");
    assert_eq!(std::fs::read(taken).unwrap(), b"other game");
    assert_eq!(std::fs::read(second).unwrap(), b"more progress");
}

#[test]
fn an_exit_after_a_failed_write_always_retries_before_closing() {
    let mut p = Player::start("retry-exit", Device::Keys);
    p.app.scene = None;
    p.press(Action::Atlas);
    p.press(Action::Enter);
    p.app.quick_save();
    let file = p.app.file.clone();
    let original = std::fs::read(&file).unwrap();
    let busy = file.with_extension("tmp");
    std::fs::create_dir(&busy).unwrap();
    p.scene().world.clock.day = 8;
    p.press(Action::Close);
    for button in ["В меню", "В меню", "Выход из игры"] {
        p.click(button);
        assert!(p.scene().is_paused() && !p.app.asks_quit());
        assert!(p.told().contains("Ошибка записи"));
        assert_eq!(p.scene().world.clock.day, 8);
        assert!(std::fs::read(&file).unwrap() == original);
    }
    p.click("Продолжить");
    p.scene().world.clock.day = 9;
    p.press(Action::Close);
    p.click("В меню");
    assert!(p.scene().is_paused());
    std::fs::remove_dir(&busy).unwrap();
    p.click("Выход из игры");
    assert!(p.app.asks_quit());
    let saved = mur_glitch_core::world::save::decode(&std::fs::read(&file).unwrap()).unwrap();
    assert_eq!(saved.summary().day, 9);
    p.click("В меню");
    assert!(p.app.scene.is_none());
}

#[test]
fn exit_titles_and_buttons_fit_the_same_frame_on_each_device() {
    for device in [Device::Keys, Device::Touch] {
        let mut p = Player::start("exit-sizes", device);
        let scene = p.scene();
        scene.open_pause();
        for page in [
            Page::Exit,
            Page::Paid,
            Page::Result,
            Page::Purse,
            Page::Close,
        ] {
            scene.turn_pause(page);
            let sheet = scene.pause_sheet();
            let big = scene.sizes().big;
            check(&sheet, big);
            let frame = sheet.frame.unwrap();
            assert!(
                text::width(sheet.title, big + 1) <= frame.2 - 2 * SIDE,
                "{}",
                sheet.title
            );
        }
    }
}

#[test]
fn the_window_stays_open_until_the_player_saves_or_explicitly_discards() {
    for abandon in [false, true] {
        let mut p = Player::start(
            if abandon {
                "close-discard"
            } else {
                "close-retry"
            },
            Device::Keys,
        );
        p.app.scene = None;
        p.press(Action::Atlas);
        p.press(Action::Enter);
        p.app.quick_save();
        let file = p.app.file.clone();
        let saved = std::fs::read(&file).unwrap();
        let busy = file.with_extension("tmp");
        std::fs::create_dir(&busy).unwrap();
        p.scene().world.clock.day = 8;
        p.app.lost_focus().unwrap();
        assert_eq!(p.page(), Some(Page::Menu));
        assert!(p.told().contains("Не удалось сохранить"));
        p.click("Продолжить");
        for _ in 0..2 {
            assert!(!p.app.close_requested().unwrap());
            assert_eq!(p.page(), Some(Page::Close));
            let sheet = p.scene().pause_sheet();
            check(&sheet, p.scene().sizes().big);
            assert_eq!(sheet.buttons[0].2, "Назад");
            assert!(std::fs::read(&file).unwrap() == saved);
        }
        p.click("Повторить запись");
        assert!(!p.app.asks_quit());
        assert_eq!(p.scene().world.clock.day, 8);
        if abandon {
            p.click("Выйти без записи");
            assert!(p.app.asks_quit() && p.app.scene.is_none());
            assert!(p.app.close_requested().unwrap());
            assert!(std::fs::read(&file).unwrap() == saved);
        } else {
            p.click("Назад");
            assert_eq!(p.page(), Some(Page::Menu));
            std::fs::remove_dir(&busy).unwrap();
            assert!(p.app.close_requested().unwrap());
            let world =
                mur_glitch_core::world::save::decode(&std::fs::read(&file).unwrap()).unwrap();
            assert_eq!(world.summary().day, 8);
        }
    }
}

#[test]
fn resting_keeps_a_pending_payment_until_the_wallet_is_written() {
    let mut p = Player::start("rest-wallet", Device::Keys);
    p.scene().world.hero.hp = 0.;
    p.scene().world.purse.fish = Some(61);
    let own = p.app.worlds.clone();
    std::fs::create_dir_all(&own).unwrap();
    let busy = std::fs::File::create(own.join("purse.lock")).unwrap();
    busy.try_lock().unwrap();
    p.app.keep_purse();
    assert!(p.app.purse_pending);
    p.press(Action::Close);
    p.click("В меню");
    p.click("Выйти без сохранения");
    assert_eq!(p.page(), Some(Page::Exit));
    assert!(p.app.purse_pending && p.told().contains("Кошелёк"));
    drop(busy);
    p.click("Выйти без сохранения");
    assert!(p.app.scene.is_none() && !p.app.purse_pending);
    assert_eq!(crate::worlds::purse(&own, &p.app.profile).fish, Some(61));
}

#[test]
fn leaving_while_resting_needs_a_separate_choice() {
    for device in [Device::Keys, Device::Touch] {
        let mut p = Player::start("rest-exit", device);
        p.scene().world.hero.hp = 0.;
        p.scene().touched = true;
        p.press(Action::Close);
        p.click("В меню");
        assert_eq!(p.page(), Some(Page::Exit));
        let sheet = p.scene().pause_sheet();
        check(&sheet, p.scene().sizes().big);
        assert!(sheet.lead.contains("не сохранится"));
        assert_eq!(sheet.buttons[0].2, "Назад");
        p.press(Action::Close);
        assert_eq!(p.page(), Some(Page::Menu));

        let point = |p: &mut Player, label| {
            let origin = p.scene().shape.stage();
            let at = p.scene().pause_button(label);
            (origin.0 + at.0, origin.1 + at.1)
        };
        let (x, y) = point(&mut p, "В меню");
        p.app.pointer(0, x, y, true);
        let (a, b) = point(&mut p, "Выйти без сохранения");
        p.app.pointer(1, a, b, true);
        p.app.pointer(1, a, b, false);
        assert_eq!(p.page(), Some(Page::Exit));
        p.app.pointer(0, x, y, false);
        p.press(Action::Close);
        let area = p
            .scene()
            .pause_sheet()
            .buttons
            .into_iter()
            .find(|b| b.0 == Button::Leave)
            .unwrap()
            .1;
        p.scene().point_to(area);
        p.push(PadButton::A);
        assert_eq!(p.page(), Some(Page::Exit));
        p.push(PadButton::A);
        assert_eq!(
            p.page(),
            Some(Page::Menu),
            "по умолчанию выбран безопасный ответ"
        );
        p.click("В меню");
        p.click("Выйти без сохранения");
        assert!(p.app.scene.is_none());
        assert!(!p.app.file.is_file());
    }
}

#[test]
fn a_failed_write_leaves_the_trial_and_the_option_to_try_again() {
    let mut p = playing_map("write-failure", Device::Touch);
    let copy = p.app.file.clone();
    let temp = copy.with_extension("tmp");
    std::fs::create_dir(&temp).unwrap();
    p.press(Action::Close);
    p.click("Сохранить");
    assert!(p.told().contains("Ошибка записи"));
    assert!(p.scene().map_start.as_ref().unwrap().trial);
    p.click("В меню");
    assert!(p.told().contains("Ошибка записи"));
    p.click("В меню");
    assert!(p.scene().is_paused());
    assert!(p.scene().map_start.as_ref().unwrap().trial);
    std::fs::remove_dir(&temp).unwrap();
    p.click("Сохранить");
    assert_eq!(p.told(), "Игра сохранена");
    assert!(!p.scene().map_start.as_ref().unwrap().trial);
    std::fs::create_dir(&temp).unwrap();
    p.click("В мастерскую");
    assert!(p.told().contains("Ошибка записи"));
    assert_eq!(p.app.file, copy);
    p.click("В меню");
    assert!(p.told().contains("ещё раз"));
    assert!(p.scene().is_paused());
    std::fs::remove_dir(&temp).unwrap();
    p.click("В мастерскую");
    assert!(p.scene().world.is_workshop() && copy.is_file());
}

#[test]
fn a_broken_origin_or_replaced_copy_does_not_cost_a_file() {
    let mut p = playing_map("return-fail", Device::Keys);
    let source = p.app.worlds.join("s_Мастерская_1.mgw");
    let original = std::fs::read(&source).unwrap();
    let copy = p.app.file.clone();
    p.press(Action::Close);
    std::fs::write(&source, b"corrupt").unwrap();
    p.click("В мастерскую");
    assert!(!p.told().is_empty());
    assert_eq!(p.app.file, copy);
    assert!(copy.exists() && p.scene().map_start.as_ref().unwrap().trial);
    let mut other = Player::start("replacement", Device::Keys);
    other.app.scene = None;
    for action in [Action::Atlas, Action::WorkshopClock, Action::Enter] {
        other.press(action);
    }
    assert!(other.scene().world.is_workshop());
    std::fs::copy(&other.app.file, &source).unwrap();
    p.click("В мастерскую");
    assert!(p.told().contains("изменилась"));
    assert!(copy.exists() && p.scene().map_start.as_ref().unwrap().trial);
    std::fs::write(&source, &original).unwrap();
    std::fs::write(&copy, b"from another window").unwrap();
    p.click("В мастерскую");
    assert!(p.scene().world.is_workshop());
    assert_eq!(std::fs::read(&copy).unwrap(), b"from another window");
}

#[test]
fn only_the_current_run_knows_the_way_back_to_the_workshop() {
    let mut p = playing_map("fresh", Device::Keys);
    let file = p.app.file.clone();
    p.press(Action::Atlas);
    p.press(Action::Enter);
    assert_eq!(p.app.file, file);
    p.press(Action::Close);
    assert!(!p
        .scene()
        .pause_sheet()
        .buttons
        .iter()
        .any(|b| b.0 == Button::Return));
    p.app.grant(Some(Wish::Return));
    assert!(file.is_file());
    assert!(!p.scene().world.is_workshop());
}

/// Палец закрывает строку под названием, и о записи говорит сама кнопка.
#[test]
fn the_save_button_says_that_the_world_is_kept() {
    let mut p = playing_map("kept", Device::Touch);
    let label = |p: &mut Player| {
        let mut buttons = p.scene().pause_sheet().buttons.into_iter();
        buttons.find(|button| button.0 == Button::Save).unwrap().2
    };
    p.press(Action::Close);
    assert_eq!(label(&mut p), "Сохранить");
    p.click("Сохранить");
    assert_eq!(label(&mut p), "Сохранено ✓");
    p.live(8);
    assert_eq!(label(&mut p), "Сохранено ✓");
    p.live(4);
    assert_eq!(label(&mut p), "Сохранить");
    // Записать некуда, и кнопка этого не обещает.
    p.click("Сохранить");
    let temp = p.app.file.with_extension("tmp");
    std::fs::create_dir(&temp).unwrap();
    p.click("Сохранено");
    assert!(p.told().contains("Ошибка записи"));
    assert_eq!(label(&mut p), "Сохранить");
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

#[test]
fn a_paid_statue_stays_on_the_map_when_leaving_a_trial() {
    use mur_glitch_core::{
        body::center,
        catalog::Machine,
        world::{Reply, StatueReply},
        worldgen::Cell,
    };
    use std::fs;

    let at = Cell { x: 101, y: 9 };
    for (name, blocked, dead) in [
        ("paid-return", false, false),
        ("paid-retry", true, false),
        ("paid-rest", false, true),
    ] {
        let mut p = playing_map(name, Device::Keys);
        let copy = p.app.file.clone();
        let before = fs::read(&copy).unwrap();
        let world = p.scene().map_to_save();
        let account = world.purse.map.as_ref().unwrap().0.clone();
        world.purse.fish = Some(50);
        world.hero.position = center((100, 9)).offset(0., -3.);
        world.build(Machine::Statue, at).unwrap();
        assert!(matches!(
            world.touch(at, true),
            Some(Reply::Statue(_, StatueReply::Cast(1)))
        ));
        assert_eq!(world.purse.fish, Some(10));
        p.scene().touched = true;
        let busy = blocked.then(|| {
            let file = fs::File::create(p.app.worlds.join("purse.lock")).unwrap();
            file.try_lock().unwrap();
            file
        });
        p.app.keep_purse();
        assert_eq!(
            (p.app.purse_pending, p.app.purse_ahead),
            (blocked, !blocked)
        );
        if dead {
            p.scene().world.hero.hp = 0.;
        }
        p.press(Action::Close);
        if blocked {
            p.click("В мастерскую");
            assert!(p.scene().map_start.as_ref().unwrap().trial);
            assert!(p.app.purse_pending && p.scene().is_paused());
            assert_eq!(p.app.file, copy);
            assert!(fs::read(&copy).unwrap() == before);
        }
        drop(busy);
        if dead {
            p.click("В меню");
            p.pick(Button::ConfirmExit);
            assert!(p.app.scene.is_none());
        } else {
            p.click("В мастерскую");
            assert!(p.scene().world.is_workshop());
        }
        let purse = crate::worlds::purse(&p.app.worlds, &p.app.profile);
        assert_eq!(purse.maps[&account], 10);
        let player = crate::worlds::player(&p.app.profile, Device::Keys);
        let (saved, _) = crate::worlds::open_file(&copy, player, None).unwrap();
        let statue = saved.statue(saved.building_at(at).unwrap()).unwrap();
        assert_eq!((statue.level, statue.paid), (1, 40));
    }
}
