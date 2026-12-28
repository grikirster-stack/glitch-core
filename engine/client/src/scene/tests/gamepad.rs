//! Геймпад: котик слушается стиков, курков и кнопок, окно — рамки, а подсказки называют кнопки.
use super::*;
use crate::{Button, Gamepad};
use mur_glitch_core::craft::Line;

/// Игра на площадке в небе, геймпад ещё не тронули.
struct Player {
    app: App,
    dir: std::path::PathBuf,
}

impl Player {
    fn start(name: &str) -> Self {
        let dir = std::env::temp_dir().join(format!("mur-pad-{name}-{}", std::process::id()));
        let mut app = App::open(&dir).unwrap();
        app.gallery = Some(Rc::new(Gallery::new()));
        app.scene = Some(Box::new(terrace()));
        let mut player = Self { app, dir };
        player.hold(Gamepad::default(), 0.2);
        assert_eq!(player.scene().device, Device::Keys, "геймпада не касались");
        player
    }

    fn scene(&mut self) -> &mut Scene {
        self.app.scene.as_mut().unwrap()
    }

    fn hero(&mut self) -> Vec2 {
        self.scene().world.hero.position
    }

    /// Столько секунд держать всё это.
    fn hold(&mut self, pad: Gamepad, seconds: f64) {
        for _ in 0..(seconds * 60.) as usize {
            self.app.gamepad(pad);
            self.app.advance(17);
        }
    }

    /// Нажать и отпустить.
    fn press(&mut self, button: Button) {
        self.hold(buttons(&[button]), 0.05);
        self.hold(Gamepad::default(), 0.05);
    }

    fn plate(&mut self) -> String {
        let plate = self.scene().plate().map(|(_, lines)| lines.join("; "));
        plate.unwrap_or_default()
    }

    fn beside(&mut self, right: i32) -> Cell {
        let (x, y) = cell_of(self.hero());
        Cell { x: x + right, y }
    }

    /// Которым в списке рюкзака стоит рецепт этой постройки, считая с нуля.
    fn row_of(&mut self, kind: Machine) -> usize {
        let scene = self.scene();
        let makes = |line: &Line| Some(line.output(&scene.world.catalog).0) == kind.item();
        scene.listed().iter().position(makes).unwrap()
    }
}

impl Drop for Player {
    fn drop(&mut self) {
        let _ = std::fs::remove_dir_all(&self.dir);
    }
}

fn buttons(held: &[Button]) -> Gamepad {
    Gamepad {
        buttons: held.iter().fold(0, |all, button| all | button.bit()),
        ..Gamepad::default()
    }
}

/// Правый стик смотрит сюда, курки — левый и правый.
fn aim(right: [f32; 2], triggers: [f32; 2]) -> Gamepad {
    Gamepad {
        right,
        triggers,
        ..Gamepad::default()
    }
}

#[test]
fn two_a_presses_and_the_left_stick_fly_in_the_workshop() {
    let mut player = Player::start("fly");
    player.scene().world.clock.pace = Pace::Workshop;
    player.press(Button::A);
    player.press(Button::A);
    assert!(player.scene().world.hero.flying);
    let notes = player.scene().notes.notes();
    assert!(notes.iter().any(|note| note.text.contains("левым стиком")));
    let before = player.hero();
    let steer = |y| Gamepad {
        left: [0., y],
        ..Gamepad::default()
    };
    player.hold(steer(-1.), 0.35);
    assert!(player.hero().y < before.y - 60.);
    player.hold(steer(1.), 1.);
    assert!(player.scene().world.hero.on_ground);
    assert!(!player.scene().world.hero.flying);
}

#[test]
fn sticks_and_buttons_lead_the_cat() {
    let mut player = Player::start("walk");
    let from = player.hero();
    let right = Gamepad {
        left: [1., 0.],
        ..Gamepad::default()
    };
    player.hold(right, 0.5);
    let walked = player.hero().x - from.x;
    assert!(walked > 30. && player.scene().device == Device::Gamepad);
    player.press(Button::A);
    player.hold(Gamepad::default(), 0.05);
    assert!(player.hero().y < from.y - 5.);
    player.hold(Gamepad::default(), 1.);

    // Нажатый стик — бег, крестовина ведёт не хуже стика.
    let start = player.hero().x;
    let mut left = buttons(&[Button::LeftStick, Button::Left]);
    player.hold(left, 0.1);
    left.buttons = Button::Left.bit();
    player.hold(left, 0.4);
    assert!(start - player.hero().x > walked * 1.2);
    player.hold(Gamepad::default(), 1.);

    // B — импульс, LB и RB перебирают быстрый ряд, Start ставит паузу.
    player.press(Button::B);
    assert!(player.scene().world.charge() < 0.2);
    player.press(Button::RightShoulder);
    assert_eq!(player.scene().world.bag.selected, 1);
    player.press(Button::LeftShoulder);
    player.press(Button::LeftShoulder);
    assert_eq!(player.scene().world.bag.selected, 9);
    player.press(Button::Start);
    assert!(player.scene().is_paused());
}

#[test]
fn triggers_dig_and_build_where_the_stick_looks() {
    let mut player = Player::start("dig");
    let cell = player.beside(2);
    let tile = |player: &mut Player| player.scene().world.cells.tile(cell.x, cell.y);
    player.scene().world.set_tile(cell.x, cell.y, Tile::DIRT.0);
    // Крестик далеко за клеткой, а копается первая на пути. Нажатый не до конца курок молчит.
    player.hold(aim([1., 0.], [0., 0.4]), 2.);
    assert_eq!(tile(&mut player), Tile::DIRT.0);
    player.hold(aim([1., 0.], [0., 1.]), 2.);
    assert_eq!(tile(&mut player), Tile::AIR.0);

    // Чуть наклонённый стик показывает рядом: туда и встанет камень.
    player.scene().world.bag.slots[0] = Stack::new(Item::STONE, 5);
    let near = aim([0.45, 0.], [0., 0.]);
    player.hold(near, 0.1);
    let at = player.scene().aimed();
    let place = cell_of(at);
    assert_eq!(place, (cell.x, cell.y));
    player.hold(aim([0.45, 0.], [1., 0.]), 0.5);
    assert_eq!(tile(&mut player), Tile::STONE.0);
    assert_eq!(player.scene().world.bag.slots[0].count, 4);
    // Стик отпустили — прицел на клетке перед котиком.
    player.hold(Gamepad::default(), 0.1);
    let (at, hero) = (player.scene().aimed(), player.hero());
    assert!((at.x - hero.x).abs() == 16. && at.y == hero.y);
}

#[test]
fn a_terminal_is_read_while_the_button_or_the_trigger_is_held() {
    use crate::scene::letters::tests::terminal;
    let mut player = Player::start("terminal");
    let look = [0.45, 0.];
    for held in [buttons(&[Button::X]), aim(look, [1., 0.])] {
        terminal(player.scene(), 2);
        player.hold(aim(look, [0., 0.]), 0.1);
        assert_eq!(player.plate(), "Терминал. X - прочитать (держи)");
        player.hold(held, 1.8);
        player.hold(aim(look, [0., 0.]), 0.1);
        player.hold(held, 1.8);
        let left = |player: &mut Player| player.scene().world.land.terminals.len();
        assert_eq!(left(&mut player), 1, "отпустили — всё сначала");
        player.hold(held, 0.6);
        assert_eq!(left(&mut player), 0);
        player.hold(Gamepad::default(), 0.2);
    }
}

#[test]
fn a_trigger_mends_a_dented_chest_and_does_not_open_it() {
    let mut player = Player::start("mend");
    let cell = player.beside(2);
    let world = &mut player.scene().world;
    world.build(Machine::Chest, cell).unwrap();
    let i = world.building_at(cell).unwrap();
    (world.buildings[i].broken, world.buildings[i].hp) = (true, 40.);
    world.bag.slots[0] = Stack::new(Item::STONE, 9);
    let look = [0.45, 0.];
    player.hold(aim(look, [0., 0.]), 0.1);
    assert_eq!(player.plate(), "Сундук. X - чинить, R3 - забрать");
    player.hold(aim(look, [1., 0.]), 2.);
    let scene = player.scene();
    assert_eq!(scene.world.buildings[i].hp, 100.);
    assert_eq!(scene.world.bag.slots[0].count, 6);
    assert!(!scene.has_window());
}

#[test]
fn hints_name_the_buttons_of_the_thing_in_hand() {
    let mut player = Player::start("words");
    let cell = player.beside(2);
    player.scene().world.build(Machine::Chest, cell).unwrap();
    let look = aim([0.45, 0.], [0., 0.]);
    player.hold(look, 0.1);
    assert_eq!(player.plate(), "Сундук. X - открыть, R3 - забрать");
    player.scene().say("Возьми трос в лапу и нажми E");
    let said = |player: &mut Player| {
        let notes = player.scene().notes.notes();
        notes.last().unwrap().text.clone()
    };
    assert_eq!(said(&mut player), "Возьми трос в лапу и нажми X");

    // Дрожь мыши на столе геймпад не перебивает, а сдвиг — да.
    let (x, y) = player.app.cursor;
    player.app.hover(x + 2, y);
    assert_eq!(player.scene().device, Device::Gamepad);
    player.app.hover(x + 40, y);
    assert_eq!(player.scene().device, Device::Keys);
    player.scene().say("Возьми трос в лапу и нажми E");
    assert_eq!(said(&mut player), "Возьми трос в лапу и нажми E");

    // Нажатый правый стик забирает сундук, а X сначала открывает его и закрывает.
    player.hold(look, 0.1);
    let mut open = buttons(&[Button::X]);
    open.right = look.right;
    player.hold(open, 0.3);
    assert!(player.scene().has_window(), "зажатая X окна не закрывает");
    player.hold(look, 0.1);
    player.hold(open, 0.3);
    assert!(!player.scene().has_window(), "и заново не открывает");
    player.hold(look, 0.1);
    // Левый курок открывает его так же.
    player.hold(aim(look.right, [1., 0.]), 0.3);
    assert!(player.scene().has_window());
    player.press(Button::B);
    let mut take = buttons(&[Button::RightStick]);
    take.right = look.right;
    player.hold(look, 0.1);
    player.hold(take, 0.1);
    assert_eq!(player.scene().world.building_at(cell), None);
}

#[test]
fn back_shows_the_goal_of_the_card() {
    let mut player = Player::start("goal");
    let before = player.scene().camera;
    let at = player.scene().now.card.clone().unwrap().at;
    player.press(Button::Back);
    player.hold(Gamepad::default(), 0.8);
    let (scene, goal) = (player.scene(), at.unwrap());
    assert!(scene.camera != before);
    let middle = scene.middle();
    assert!(goal.distance_to(middle) < goal.distance_to(scene.world.hero.position));
}

#[test]
fn a_phone_with_a_gamepad_keeps_its_big_windows() {
    let mut player = Player::start("phone");
    let screen = crate::Screen {
        size: (2400, 1080),
        dpi: 420,
        insets: [0; 4],
    };
    player.app.home = Device::Touch;
    player.app.play_with(Device::Touch);
    player.app.fit(screen);
    let row = |player: &mut Player| player.scene().slot_at((400, 350)).is_some();
    player.press(Button::RightShoulder);
    assert!(
        row(&mut player),
        "быстрый ряд встал посередине, пульта на экране нет"
    );
    player.press(Button::Y);
    // На телефоне раздел «всё» стоит ниже, чем в окне под мышь.
    player.press(Button::Up);
    assert_eq!(player.scene().pointed_at(), (80 + 240 + 196, 84 + 17));
    player.press(Button::B);
    assert!(!player.scene().has_window());
    // Коснулись экрана — пульт вернулся.
    player.app.pointer(0, 400, 100, true);
    player.app.pointer(0, 400, 100, false);
    assert_eq!(player.scene().device, Device::Touch);
}

#[test]
fn a_frame_walks_over_the_bag_and_the_buttons_click_it() {
    let mut player = Player::start("frame");
    player.scene().world.give_kit();
    let charge = player.scene().world.charge();
    let stands = player.hero();
    player.press(Button::Y);
    assert!(player.scene().has_window() && !player.scene().is_steered());
    // Вниз — верхний рецепт, ещё вниз — следующий. Рамка у нижнего края листает список.
    let row = |player: &mut Player| {
        let scene = player.scene();
        let at = scene.pointed_at().1 - 80;
        (at / 23, scene.first_line())
    };
    player.press(Button::Down);
    assert_eq!(row(&mut player), (0, 0));
    player.press(Button::Down);
    assert_eq!(row(&mut player), (1, 0));
    for _ in 0..10 {
        player.press(Button::Down);
    }
    assert_eq!(row(&mut player), (9, 2));
    for _ in 0..11 {
        player.press(Button::Up);
    }
    assert_eq!(row(&mut player), (0, 0));
    // A мастерит то, на чём рамка: сундук из трёх слитков меди.
    for _ in 0..player.row_of(Machine::Chest) {
        player.press(Button::Down);
    }
    player.press(Button::A);
    let chest = Machine::Chest.item().unwrap();
    assert_eq!(player.scene().world.bag.count_of(chest), 1);

    // Влево — к ячейкам: A берёт стопку и кладёт, X делит пополам, Y перекладывает.
    player.press(Button::Left);
    assert!(player.scene().is_on_cell());
    while player.scene().pointed_at().0 > 80 {
        player.press(Button::Left);
    }
    while player.scene().pointed_at().1 > 185 {
        player.press(Button::Up);
    }
    let slot = |player: &mut Player, i: usize| player.scene().world.bag.slots[i];
    let lamps = slot(&mut player, 0);
    player.press(Button::X);
    let half = player.scene().world.hand.count;
    assert_eq!(half, lamps.count.div_ceil(2));
    // Со стопкой в лапе Y ничего не роняет и окна не закрывает.
    player.press(Button::Y);
    assert!(player.scene().has_window() && player.scene().world.hand.count == half);
    player.press(Button::A);
    assert_eq!(slot(&mut player, 0), lamps);
    player.press(Button::Y);
    assert!(slot(&mut player, 0).is_empty());

    // Мышь сдвинули — рамка погасла. B закрывает окно, и котик этого нажатия не слышит.
    player.app.hover(300, 300);
    assert!(!player.scene().is_steered());
    player.hold(buttons(&[Button::B]), 0.3);
    assert!(!player.scene().has_window());
    assert_eq!(player.scene().world.charge(), charge);
    assert_eq!(player.hero().x, stands.x);
}

#[test]
fn arrows_and_enter_do_the_same_without_a_gamepad() {
    let mut player = Player::start("arrows");
    player.scene().world.give_kit();
    let press = |player: &mut Player, action: Action| {
        player.app.key(action, true);
        player.app.key(action, false);
        player.app.advance(17);
    };
    press(&mut player, Action::Bag);
    // Enter без рамки сначала ставит её на рецепт и ничего не мастерит.
    let before = player.scene().world.bag.clone();
    press(&mut player, Action::Enter);
    assert!(player.scene().is_steered() && player.scene().world.bag == before);
    for _ in 0..player.row_of(Machine::Chest) {
        press(&mut player, Action::Down);
    }
    press(&mut player, Action::Enter);
    let chest = Machine::Chest.item().unwrap();
    assert_eq!(player.scene().world.bag.count_of(chest), 1);
    // Shift и Enter перекладывают стопку из ячейки.
    press(&mut player, Action::Left);
    let spot = player.scene().pointed_at();
    assert!(player.scene().is_on_cell(), "{spot:?}");
    player.app.key(Action::Shift, true);
    press(&mut player, Action::Enter);
    player.app.key(Action::Shift, false);
    assert!(player.scene().world.bag != before && player.scene().world.hand.is_empty());
    assert_eq!(player.scene().device, Device::Keys);
}

#[test]
fn the_storage_board_listens_to_the_frame_too() {
    let mut player = Player::start("board");
    let cell = player.beside(2);
    let store = player.beside(4);
    player.scene().world.build(Machine::Storage, cell).unwrap();
    player.scene().world.build(Machine::Chest, store).unwrap();
    player.scene().world.voyage.visited = Biome::ALL.to_vec();
    let look = aim([0.45, 0.], [0., 0.]);
    player.hold(look, 0.1);
    let words = "Склад: груз для котолёта 0/7; X - открыть, R3 - забрать";
    assert_eq!(player.plate(), words);
    let mut open = buttons(&[Button::X]);
    open.right = look.right;
    player.hold(open, 0.1);
    player.hold(Gamepad::default(), 0.1);
    assert!(player.scene().has_window());

    // Первый шаг ставит рамку на большую кнопку, над ней — стрелки края.
    let first = player.scene().world.destination();
    player.press(Button::Up);
    player.press(Button::Up);
    player.press(Button::A);
    assert_ne!(player.scene().world.destination(), first);
    player.press(Button::Right);
    player.press(Button::A);
    assert_eq!(player.scene().world.destination(), first);
    // Влево от стрелок — ценники: первое нажатие спрашивает, второе покупает.
    player.scene().world.purse.fish = Some(500);
    player.press(Button::Left);
    player.press(Button::Left);
    player.press(Button::A);
    assert_eq!(player.scene().world.purse.fish, Some(500));
    player.press(Button::A);
    assert!(player.scene().world.purse.fish < Some(500));
    for _ in 0..3 {
        player.press(Button::Right);
    }
    player.press(Button::Up);
    player.press(Button::A);
    assert!(!player.scene().has_window(), "крестик");
}

#[test]
fn a_chest_is_steered_row_by_row() {
    let mut player = Player::start("chest");
    let cell = player.beside(1);
    player.scene().world.build(Machine::Chest, cell).unwrap();
    let i = player.scene().world.building_at(cell).unwrap();
    let slots = &mut player.scene().world.buildings[i]
        .chest
        .as_mut()
        .unwrap()
        .slots;
    slots[9] = Stack::new(Item::COAL, 7);
    player.hold(Gamepad::default(), 0.1);
    player.press(Button::X);
    assert!(player.scene().has_window());
    // Первое «влево» — первая ячейка сундука, потом вправо и вниз: девятая — под второй.
    for way in [Button::Left, Button::Right, Button::Down] {
        player.press(way);
    }
    player.press(Button::Y);
    let bag = &player.scene().world.bag;
    assert_eq!(bag.count_of(Item::COAL), 7);
    // Рамка стоит на краю окна и за него не выходит.
    for _ in 0..30 {
        player.press(Button::Left);
    }
    let left = player.scene().pointed_at();
    player.press(Button::Left);
    assert_eq!(player.scene().pointed_at(), left);
}
