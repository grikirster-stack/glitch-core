//! Окно рюкзака под мышью: где нажать и что из этого выйдет. Что игра и ядро перекладывают вещи
//! одинаково, сверяет `verify_bag`.
use mur_episode::{Action, App, SECOND};
use std::{fs, path::PathBuf};

/// Ячейки рюкзака по номерам, строка списка и кнопки окна.
fn cell(i: i32) -> (i32, i32) {
    let past = (i - 10).max(0);
    let (row, column) = if i < 10 {
        (0, i)
    } else {
        (1 + past / 10, past % 10)
    };
    (
        72 + 22 * column,
        178 + 22 * row + if row > 0 { 3 } else { 0 },
    )
}
/// Первой в списке стоит доска склада: её просит карточка «Сейчас».
const CHEST_LINE: (i32, i32) = (350, 159);
const FIRST_IN_CHEST: (i32, i32) = (72, 54);
const TAKE_ALL: (i32, i32) = (100, 123);
/// Клетка над фонарём справа от котика: сюда встанет сундук.
const PLACE: (i32, i32) = (345, 160);

struct Player {
    app: App,
    dir: PathBuf,
}

impl Player {
    /// Новая игра на Мурре.
    fn start(name: &str) -> Self {
        let dir = std::env::temp_dir().join(format!("mur-bag-{name}-{}", std::process::id()));
        let app = App::open(&dir).unwrap();
        let mut player = Self { app, dir };
        player.press(Action::Atlas);
        player.press(Action::Enter);
        player.app.advance(250);
        player
    }

    /// Сделать сундук и поставить его рядом с котиком. Мышь остаётся на нём.
    fn place_chest(&mut self) {
        self.press(Action::Bag);
        self.click(0, CHEST_LINE);
        self.press(Action::Close);
        // Сундук лёг в восьмую ячейку.
        self.app.select(7);
        self.click(SECOND, PLACE);
        self.app.advance(100);
        self.app.hover(PLACE.0, PLACE.1);
    }

    fn press(&mut self, action: Action) {
        self.app.key(action, true);
        self.app.key(action, false);
    }

    fn click(&mut self, id: i32, (x, y): (i32, i32)) {
        self.app.pointer(id, x, y, true);
        self.app.pointer(id, x, y, false);
    }

    fn quick(&mut self, at: (i32, i32)) {
        self.app.key(Action::Shift, true);
        self.click(0, at);
        self.app.key(Action::Shift, false);
    }

    /// Держать E несколько шагов.
    fn hold_use(&mut self) {
        self.app.key(Action::Use, true);
        self.app.advance(100);
        self.app.key(Action::Use, false);
        self.app.advance(50);
    }

    /// Число из строки состояния.
    fn number(&self, name: &str) -> i32 {
        let summary = self.app.summary();
        let value = summary.split(' ').find_map(|part| part.strip_prefix(name));
        value.expect(&summary).parse().unwrap()
    }

    fn things(&self) -> (i32, i32) {
        (self.number("bag="), self.number("hand="))
    }
}

impl Drop for Player {
    fn drop(&mut self) {
        let _ = fs::remove_dir_all(&self.dir);
    }
}

#[test]
fn chest_made_by_hand_keeps_what_is_put_into_it() {
    let mut player = Player::start("chest");
    assert_eq!(player.things(), (47, 0));
    // Три медных слитка — сундук. На второй меди уже не хватит.
    player.press(Action::Bag);
    player.click(0, CHEST_LINE);
    assert_eq!(player.things(), (45, 0));
    player.click(0, CHEST_LINE);
    assert_eq!(player.things(), (45, 0));
    player.press(Action::Close);

    // Сундук лёг в восьмую ячейку. Ставим его и открываем клавишей E.
    player.app.select(7);
    player.click(SECOND, PLACE);
    player.app.advance(100);
    assert_eq!(player.things(), (44, 0));
    player.app.hover(PLACE.0, PLACE.1);
    player.hold_use();
    // Уголь — с Shift, половину камней — правой кнопкой.
    player.quick(cell(1));
    assert_eq!(player.things(), (38, 0));
    player.click(SECOND, cell(2));
    assert_eq!(player.things(), (36, 2));
    player.click(0, (FIRST_IN_CHEST.0 + 23, FIRST_IN_CHEST.1));
    assert_eq!(player.things(), (36, 0));

    // Мир записан вместе с сундуком.
    player.press(Action::Atlas);
    player.press(Action::Enter);
    player.app.advance(50);
    assert_eq!(player.things(), (36, 0));
    player.app.hover(PLACE.0, PLACE.1);
    player.hold_use();
    player.click(0, TAKE_ALL);
    assert_eq!(player.things(), (44, 0));
}

/// Закрытый сундук не открывается сам, а новое нажатие E открывает его снова.
#[test]
fn use_key_is_let_go() {
    let mut player = Player::start("use");
    player.place_chest();
    assert_eq!(player.things(), (44, 0));
    player.hold_use();
    player.quick(cell(1));
    assert_eq!(player.things(), (38, 0));
    player.press(Action::Close);
    player.app.advance(300);
    player.quick(cell(2));
    assert_eq!(player.things(), (38, 0), "окно закрыто");
    player.app.hover(PLACE.0, PLACE.1);
    player.hold_use();
    player.quick(cell(2));
    assert!(player.things().0 < 38, "окно открылось снова");
}

#[test]
fn stack_in_the_paw_is_never_lost() {
    let mut player = Player::start("paw");
    player.press(Action::Bag);
    player.click(0, cell(0));
    assert_eq!(player.things(), (44, 3));
    // Свернули игру: мир пишется, а окно ждёт, и стопка остаётся в лапе. В файле она уже в рюкзаке.
    player.app.pause().unwrap();
    assert_eq!(player.things(), (44, 3));
    player.press(Action::Atlas);
    player.press(Action::Enter);
    player.app.advance(50);
    assert_eq!(player.things(), (47, 0));

    // Стопку можно бросить: правой кнопкой мимо окна — одну вещь, клавишей Q — все.
    player.press(Action::Bag);
    player.click(0, cell(0));
    player.click(SECOND, (20, 200));
    assert_eq!(player.things(), (44, 2));
    player.press(Action::Place);
    assert_eq!(player.things(), (44, 0));
    // А из-под курсора Q бросает по одной.
    player.app.hover(cell(1).0, cell(1).1);
    player.app.advance(20);
    player.press(Action::Place);
    assert_eq!(player.things(), (43, 0));
}

#[test]
fn open_window_keeps_mouse_and_keys_from_the_world() {
    let mut player = Player::start("focus");
    // Игра начинается у терминала, а у него E держат. Уходим через фонарь справа.
    for is_down in [true, false] {
        player.app.key(Action::Jump, is_down);
        player.app.key(Action::Right, is_down);
        (0..10).for_each(|_| player.app.advance(50));
    }
    // Сразу за фонарём до колокольчика ещё 19 пикселей. Проходим дальше его радиуса (28).
    player.app.key(Action::Right, true);
    player.app.advance(150);
    player.app.key(Action::Right, false);
    // На ступеньки котик запрыгивает сам: даём ему встать.
    (0..4).for_each(|_| player.app.advance(250));
    // Под курсором небо, рядом с котиком трогать нечего: E открывает рюкзак. Пока её держат, окно
    // стоит, а нажатая снова — закрывает его.
    player.app.hover(320, 60);
    player.app.advance(20);
    let still = player.app.summary();
    player.app.key(Action::Use, true);
    player.app.advance(500);
    player.app.key(Action::Jump, true);
    player.app.pointer(0, 320, 205, true);
    player.app.advance(500);
    assert_eq!(player.app.summary(), still);
    player.app.key(Action::Use, false);
    player.app.advance(20);
    player.app.key(Action::Use, true);
    // Клавиша прыжка всё ещё зажата. Та же E окна больше не открывает.
    player.app.advance(100);
    let jumped = player.number("y=");
    assert_ne!(player.app.summary(), still);
    player.app.key(Action::Jump, false);
    player.app.advance(100);
    assert_ne!(player.number("y="), jumped);
}
