//! Пальцы на телефоне: джойстик, кнопки, копка, стройка и тап по вещам.
use super::super::{
    letters::tests::terminal,
    tests::{ambush, live, pier, terrace},
    *,
};
use super::*;
use crate::{pad::Round, scene::Trip, screen::Screen, worlds, App, HEIGHT, WIDTH};
use mur_glitch_core::{
    beams::Device as Part,
    campaign::{Chapter, Station},
    catalog::{Item, Machine, Tile},
    godot::ConfigFile,
    inventory::Stack,
    night::Shadow,
    profile::Profile,
    world::{Building, Stop, ARCS},
};

/// Телефон 20:9 с вырезом слева.
const PHONE: Screen = Screen {
    size: (2400, 1080),
    dpi: 420,
    insets: [96, 0, 0, 0],
};

/// Котик на площадке в небе, в руках телефон.
fn phone() -> Scene {
    let mut scene = terrace();
    scene.fit(PHONE.frame(), Device::Touch);
    live(&mut scene, 0.2);
    scene
}

fn middle(Round { x, y, .. }: Round) -> (i32, i32) {
    (x, y)
}

/// Короткое касание между двумя шагами.
fn tap(scene: &mut Scene, at: (i32, i32)) {
    scene.put_finger(9, at);
    scene.lift_finger(9);
}

fn press(scene: &mut Scene, key: Key) {
    let at = middle(scene.pad.key(key));
    tap(scene, at);
}

/// Клетка столькими клетками правее и ниже той, где стоит котик.
fn beside(scene: &Scene, right: i32, down: i32) -> Cell {
    let (x, y) = cell_of(scene.world.hero.position);
    Cell {
        x: x + right,
        y: y + down,
    }
}

/// Середина клетки в кадре.
fn over(scene: &Scene, Cell { x, y }: Cell) -> (i32, i32) {
    let (left, top) = scene.corner();
    let half = SIZE / 2;
    (x * SIZE + half - left, y * SIZE + half - top)
}

fn plate(scene: &Scene) -> String {
    let words = scene.plate_words().map(|(lines, _)| lines.join("; "));
    words.unwrap_or_default()
}

#[test]
fn flight_button_toggles_once_and_leaves_the_stick_free() {
    let mut scene = phone();
    assert!(!scene.has_key(Key::Fly));
    scene.world.clock.pace = Pace::Workshop;
    assert!(scene.has_key(Key::Fly));
    let at = middle(scene.pad.key(Key::Fly));
    scene.put_finger(1, at);
    scene.move_finger(1, at);
    assert!(scene.look(Key::Fly).on);
    assert!(scene
        .notes
        .notes()
        .iter()
        .any(|note| note.text.contains("джойстиком")));
    let from = scene.world.hero.position;
    let (x, y) = middle(scene.pad.stick);
    scene.put_finger(2, (x, y - 50));
    live(&mut scene, 0.4);
    scene.lift_finger(1);
    scene.lift_finger(2);
    live(&mut scene, 0.2);
    let hero = &scene.world.hero;
    assert!(hero.flying && hero.position.y < from.y - 60.);
    assert_eq!(hero.velocity, Vec2::default());
    assert!(scene.look(Key::Fly).on);
    press(&mut scene, Key::Fly);
    assert!(!scene.look(Key::Fly).on);
    live(&mut scene, 1.);
    assert!(scene.world.hero.on_ground);
}

/// Кнопку палец закрывает, но чувствует: телефон отвечает толчком, один раз за касание. От джойстика, прыжка и лапы
/// он молчит: их не отпускают всю игру.
#[test]
fn a_finger_feels_the_buttons_and_not_the_jumps() {
    let folder = std::env::temp_dir().join(format!("mur-touch-feel-{}", std::process::id()));
    let _ = std::fs::remove_dir_all(&folder);
    let mut app = App::game(&folder)
        .unwrap()
        .with_device(Device::Touch)
        .at_menu();
    // «Миры» в меню.
    let (x, y) = (568, 300);
    assert!(app.touch(0, x, y, true));
    assert!(!app.touch(0, x + 1, y, true), "палец уже на кнопке");
    assert!(!app.touch(1, 430, 146, true), "второй здесь не жмёт");
    app.touch(1, 430, 146, false);
    assert!(!app.touch(0, x, y, false));
    // Атлас узнаёт свои кнопки, когда нарисован.
    app.render(&mut [0; WIDTH * HEIGHT]);
    assert!(!app.touch(0, 320, 354, true), "под «Играть» пусто");
    app.touch(0, 320, 354, false);
    let (x, y, wide, tall) = crate::atlas::PLAY;
    let play = (x + wide / 2, y + tall / 2);
    assert!(app.touch(0, play.0, play.1, true));
    app.touch(0, play.0, play.1, false);

    // Котик бежит, а второй палец жмёт кнопки.
    let place = |app: &App, key| middle(app.scene.as_ref().unwrap().pad.key(key));
    let stick = middle(app.scene.as_ref().unwrap().pad.stick);
    assert!(!app.touch(0, stick.0, stick.1, true));
    for (key, is_felt) in [
        (Key::Jump, false),
        (Key::Use, false),
        (Key::Pulse, false),
        (Key::Run, true),
        (Key::Build, true),
        (Key::Bag, true),
    ] {
        let (x, y) = place(&app, key);
        assert_eq!(app.touch(1, x, y, true), is_felt, "{key:?}");
        app.touch(1, x, y, false);
    }
    // Рюкзак открыт: теперь отвечают его клетки, а не пульт под ним.
    let scene = app.scene.as_mut().unwrap();
    assert!(scene.has_window());
    let mut dots = (0..HEIGHT as i32).flat_map(|y| (0..WIDTH as i32).map(move |x| (x, y)));
    let cell = dots.find(|&at| scene.on_button(at)).unwrap();
    assert!(app.touch(1, cell.0, cell.1, true));
    app.touch(1, cell.0, cell.1, false);
    assert!(!app.touch(1, 1, 1, true), "мимо окна");
    std::fs::remove_dir_all(folder).unwrap();
}

#[test]
fn stick_walks_and_a_short_tap_on_the_button_jumps() {
    let mut scene = phone();
    let from = scene.world.hero.position;
    let (x, y) = middle(scene.pad.stick);
    // Чуть сдвинутый джойстик котика не ведёт.
    scene.put_finger(1, (x + 10, y));
    live(&mut scene, 0.3);
    assert_eq!(scene.world.hero.position.x, from.x);
    // Палец съехал далеко за край круга, а джойстик его слушает.
    scene.move_finger(1, (x + 300, y));
    live(&mut scene, 0.5);
    let walked = scene.world.hero.position.x - from.x;
    assert!(walked > 30., "{walked}");
    // Вторым пальцем коснулись кнопки между двумя шагами.
    press(&mut scene, Key::Jump);
    live(&mut scene, 0.2);
    assert!(scene.world.hero.position.y < from.y - 10.);
    scene.lift_finger(1);
    live(&mut scene, 1.);
    let stopped = scene.world.hero.position.x;
    live(&mut scene, 0.2);
    assert_eq!(scene.world.hero.position.x, stopped);

    // «Бег» — защёлка: одно касание, и котик бежит, пока не коснутся ещё раз.
    press(&mut scene, Key::Run);
    scene.put_finger(1, (x - 60, y));
    live(&mut scene, 0.5);
    let ran = stopped - scene.world.hero.position.x;
    assert!(ran > walked * 1.2, "{ran} и {walked}");
    scene.drop_fingers();
    assert!(scene.fingers.runs && !scene.fingers.has(Hold::Stick));
    press(&mut scene, Key::Run);
    assert!(!scene.fingers.runs);
    // «Меню» ставит мир на паузу.
    press(&mut scene, Key::Menu);
    let time = scene.world.clock.seconds;
    live(&mut scene, 1.);
    assert!(scene.is_paused() && scene.world.clock.seconds == time);
    scene.step_back();
    live(&mut scene, 1.);
    assert!(!scene.is_paused() && scene.world.clock.seconds > time);
}

#[test]
fn stick_up_jumps_and_a_crooked_one_still_climbs_the_liana() {
    let mut scene = phone();
    let Round { x, y, r } = scene.pad.stick;
    let ground = scene.world.hero.position.y;
    scene.put_finger(1, (x, y - r));
    live(&mut scene, 0.2);
    assert!(scene.world.hero.position.y < ground - 10.);

    // В лагере Мурры котик встаёт у лианы. Палец ведёт больше вверх, чем вбок.
    let player = worlds::player(&Profile::read(&ConfigFile::default()), Device::Touch);
    let world = GameWorld::new(31337, Biome::Meadow, player);
    let mut scene = Scene::new(scene.gallery.clone(), world, Look(0), None);
    scene.fit(PHONE.frame(), Device::Touch);
    live(&mut scene, 0.2);
    assert!(scene.world.hero.is_by_liana(&scene.world));
    let from = scene.world.hero.position;
    scene.put_finger(1, (x + r / 2, y - r * 4 / 5));
    live(&mut scene, 1.);
    let at = scene.world.hero.position;
    assert!(
        scene.world.hero.on_liana && from.y - at.y > 40.,
        "{from:?} и {at:?}"
    );
    assert!((at.x - from.x).abs() < 8., "{from:?} и {at:?}");
    // Без пальца котик висит, а кнопка прыжка снимает его с лианы.
    scene.lift_finger(1);
    live(&mut scene, 0.5);
    assert!(scene.world.hero.on_liana);
    press(&mut scene, Key::Jump);
    live(&mut scene, 0.1);
    assert!(!scene.world.hero.on_liana);
}

#[test]
fn finger_digs_while_it_holds_and_waits_for_the_second_one() {
    let mut scene = phone();
    let near = beside(&scene, 2, 0);
    let far = beside(&scene, 3, 0);
    let tile = |scene: &Scene, Cell { x, y }: Cell| scene.world.cells.tile(x, y);
    for cell in [near, far] {
        scene.world.set_tile(cell.x, cell.y, Tile::DIRT.0);
    }
    // Щипок двумя пальцами ничего не копает, и тот, что остался, — тоже.
    let at = over(&scene, near);
    scene.put_finger(1, at);
    live(&mut scene, 0.05);
    scene.put_finger(2, over(&scene, beside(&scene, -3, -2)));
    live(&mut scene, 1.);
    scene.lift_finger(2);
    live(&mut scene, 1.);
    scene.lift_finger(1);
    assert_eq!(tile(&scene, near), Tile::DIRT.0);

    // Один палец копает, пока держит, и за первой клеткой идёт следующая под ним.
    scene.put_finger(1, at);
    live(&mut scene, 2.);
    assert_eq!(tile(&scene, near), Tile::AIR.0);
    assert_eq!(
        tile(&scene, far),
        Tile::DIRT.0,
        "соседку без спроса не трогает"
    );
    scene.move_finger(1, over(&scene, far));
    live(&mut scene, 2.);
    assert_eq!(tile(&scene, far), Tile::AIR.0);
    scene.lift_finger(1);
    // Отпустили — лапы стоят.
    scene.world.set_tile(far.x, far.y, Tile::DIRT.0);
    live(&mut scene, 2.);
    assert_eq!(tile(&scene, far), Tile::DIRT.0);
}

#[test]
fn two_fingers_bring_the_world_closer_and_farther() {
    let dir = std::env::temp_dir().join(format!("mur-pinch-{}", std::process::id()));
    let _ = std::fs::remove_dir_all(&dir);
    let mut app = App::open(&dir).unwrap().with_device(Device::Touch);
    app.scene = Some(Box::new(phone()));
    let frame = app.fit(PHONE);
    let scale = |app: &App| app.scene.as_ref().unwrap().scale();
    let (x, y) = {
        let scene = app.scene.as_ref().unwrap();
        over(scene, beside(scene, 0, -4))
    };
    // Палец слева и палец справа от этой точки, как их присылает телефон.
    let put = |app: &mut App, far: i32, down: bool| {
        app.pointer(0, x - far, y, down);
        app.pointer(1, x + far, y, down);
        app.advance(17);
    };
    let settle = |app: &mut App| (0..60).for_each(|_| app.advance(17));

    // Мир растёт вместе с пальцами, а дальше предела не идёт.
    let mut seen = Vec::new();
    for far in [40, 50, 64, 80, 120] {
        put(&mut app, far, true);
        seen.push(scale(&app));
    }
    assert_eq!(seen, [1., 1.25, 1.6, 2., 2.]);
    // Отпустили — камера доезжает до ближайшей ступени, где рисунок ровный.
    put(&mut app, 56, true);
    assert_eq!(scale(&app), 1.4);
    put(&mut app, 56, false);
    settle(&mut app);
    assert_eq!(scale(&app), 1.5);

    // Свели — двор целиком, и рисунок подробнее кадра. Кнопки при этом стоят где стояли.
    put(&mut app, 120, true);
    put(&mut app, 30, true);
    put(&mut app, 30, false);
    settle(&mut app);
    assert_eq!(scale(&app), 0.5);
    assert_eq!(app.canvas(), (frame.0 * 2, frame.1 * 2));
    let mut dots = vec![0; frame.0 * frame.1 * 4];
    app.render(&mut dots);
    let jump = middle(app.scene.as_ref().unwrap().pad.key(Key::Jump));
    app.pointer(0, jump.0, jump.1, true);
    app.pointer(0, jump.0, jump.1, false);
    app.advance(50);
    assert!(!app.scene.as_ref().unwrap().world.hero.on_ground);
    let kept = worlds::profile(&app.worlds, None).zoom;
    assert!((kept - 1.1).abs() < 1e-9, "выбор запомнился: {kept}");

    // Щипок оборвало окно: камера не застывает между ступенями.
    settle(&mut app);
    put(&mut app, 40, true);
    put(&mut app, 100, true);
    let scene = app.scene.as_mut().unwrap();
    scene.drop_fingers();
    put(&mut app, 100, false);
    settle(&mut app);
    assert_eq!(scale(&app), 1.5);
    let _ = std::fs::remove_dir_all(dir);
}

#[test]
fn slot_picks_the_tool_and_a_lifted_finger_builds_once() {
    let mut scene = phone();
    scene.world.bag.slots[0] = Stack::new(Item::COAL, 3);
    scene.world.bag.slots[1] = Stack::new(Item::STONE, 5);
    let slot = |scene: &Scene, number| {
        let (wide, tall) = scene.shape.size;
        let mut row = (0..wide).map(|x| (x, tall - 12));
        row.find(|&at| scene.slot_at(at) == Some(number)).unwrap()
    };
    // Блок — значит, строим, уголь — копаем.
    for (number, tool) in [(1, Tool::Build), (0, Tool::Dig), (1, Tool::Build)] {
        let at = slot(&scene, number);
        tap(&mut scene, at);
        assert!(scene.world.bag.selected == number && scene.tool == tool);
    }
    let cell = beside(&scene, 2, 0);
    let stones = |scene: &Scene| scene.world.bag.slots[1].count;
    let at = over(&scene, cell);
    scene.put_finger(1, at);
    live(&mut scene, 0.5);
    assert_eq!(stones(&scene), 5, "пока держат — только примеряем");
    scene.lift_finger(1);
    live(&mut scene, 0.5);
    assert_eq!(scene.world.cells.tile(cell.x, cell.y), Tile::STONE.0);
    assert_eq!(stones(&scene), 4);
    // Кнопка меняет лапы, и та же клетка теперь копается.
    press(&mut scene, Key::Build);
    assert!(scene.tool == Tool::Dig);
    scene.put_finger(1, at);
    live(&mut scene, 4.);
    assert_eq!(scene.world.cells.tile(cell.x, cell.y), Tile::AIR.0);
}

/// Вещь из лапы сюда не встаёт — лента говорит почему, а на клетке стоит крест. Раньше тап просто пропадал. Поставили
/// последнюю — палец снова копает, но не сразу: лишний тап не должен копнуть то, что только что встало.
#[test]
fn a_tap_that_puts_nothing_says_why_and_an_empty_paw_digs_again() {
    let mut scene = phone();
    scene.world.bag.slots[0] = Stack::new(Item::STONE, 1);
    scene.world.bag.selected = 0;
    scene.suit_tool();
    let said = |scene: &Scene, words: &str| {
        let mut notes = scene.notes.notes().iter();
        notes.any(|note| note.original() == words)
    };
    let wall = beside(&scene, 1, 0);
    scene.world.set_tile(wall.x, wall.y, Tile::STONE.0);
    let at = over(&scene, wall);
    tap(&mut scene, at);
    live(&mut scene, 0.1);
    assert!(said(&scene, "Занято") && !said(&scene, "Подойди ближе"));
    assert_eq!(scene.fingers.miss.unwrap().0, (wall.x, wall.y));
    let at = over(&scene, beside(&scene, 9, 0));
    tap(&mut scene, at);
    live(&mut scene, 0.1);
    assert!(said(&scene, "Подойди ближе"));
    live(&mut scene, 1.);
    assert!(scene.fingers.miss.is_none() && scene.tool == Tool::Build);

    let free = beside(&scene, -2, 0);
    let at = over(&scene, free);
    tap(&mut scene, at);
    live(&mut scene, 0.3);
    assert_eq!(
        scene.world.cells.tile(free.x, free.y),
        Tile::STONE.0,
        "последний камень встал"
    );
    assert!(scene.world.bag.selected_stack().is_empty() && scene.tool == Tool::Build);
    live(&mut scene, 1.);
    assert!(scene.tool == Tool::Dig);
    // Строить с пустой лапой можно и дальше, если кнопку нажал сам игрок.
    press(&mut scene, Key::Build);
    live(&mut scene, 1.);
    assert!(scene.tool == Tool::Build);
}

/// Горелку только что поставили, и палец ещё строит. Угля с собой нет — тап её поворачивает, как любую постройку. А
/// есть — растапливает: иначе луч уйдёт от того, во что смотрел. Второй тап вдогонку её тоже не повернёт.
#[test]
fn a_finger_kindles_an_empty_burner_before_it_turns_it() {
    let mut scene = phone();
    let cell = beside(&scene, 2, 0);
    scene.world.build(Machine::Burner, cell).unwrap();
    scene.tool = Tool::Build;
    let at = over(&scene, cell);
    let burner = |scene: &Scene| {
        let i = scene.world.building_at(cell).unwrap();
        let Work::Burner(burner) = &scene.world.buildings[i].work else {
            panic!("это горелка");
        };
        (burner.is_out(), scene.world.beams.placed()[i].dir)
    };
    tap(&mut scene, at);
    live(&mut scene, 0.3);
    let turned = burner(&scene);
    assert!(turned.0 && turned.1 != 0, "{turned:?}");

    scene.world.bag.slots[5] = Stack::new(Item::COAL, 3);
    live(&mut scene, 0.1);
    let words = "Горелка ждёт топлива; Забрать: Горелка. E - растопить";
    assert_eq!(plate(&scene), words);
    tap(&mut scene, at);
    live(&mut scene, 0.3);
    assert_eq!(burner(&scene), (false, turned.1));
    assert!(scene.tool == Tool::Dig);
}

/// Пустую горелку издали не растопить. Но и повернуть её невзначай не дадим: котика зовут подойти.
#[test]
fn a_finger_never_turns_an_empty_burner_from_afar() {
    let mut scene = phone();
    let cell = beside(&scene, 5, 0);
    scene.world.build(Machine::Burner, cell).unwrap();
    scene.world.bag.slots[5] = Stack::new(Item::COAL, 3);
    scene.tool = Tool::Build;
    let at = over(&scene, cell);
    tap(&mut scene, at);
    live(&mut scene, 0.3);
    let i = scene.world.building_at(cell).unwrap();
    assert_eq!(scene.world.beams.placed()[i].dir, 0);
    assert_eq!(scene.world.bag.count_of(Item::COAL), 3);
    let mut notes = scene.notes.notes().iter();
    assert!(notes.any(|note| note.original().contains("Подойди ближе")));
}

/// До горелки почты не дотянуться. Котика зовут подойти, а не говорят, что её не трогают.
#[test]
fn a_far_switch_of_the_base_calls_the_cat_closer() {
    let mut trip = Trip::new("switch", Device::Touch);
    trip.app.begin_flight(Chapter::Radio);
    let world = &mut trip.scene().world;
    let is_burner = |building: &&Building| matches!(building.work, Work::Burner(_));
    let cell = world.buildings.iter().find(is_burner).unwrap().cell;
    let beside = center((cell.x + 6, cell.y)).offset(0., -3.);
    world.hero.teleport(beside);
    trip.live(0.2);
    let at = over(trip.scene(), cell);
    tap(trip.scene(), at);
    trip.live(0.2);
    assert!(trip.said("Подойди ближе") && !trip.said("постройка базы"));
}

/// Первые минуты игры: ставню закрывают, тронув окно кузницы. Фонарь, который лежит в лапе, котик туда не вешает.
#[test]
fn a_finger_on_the_smithy_window_opens_the_shutter() {
    let mut trip = Trip::new("smithy", Device::Touch);
    trip.app.begin_flight(Chapter::Postcard);
    trip.skip_to(0, &[Station::Table]);
    trip.come(Station::Shutter);
    trip.live(0.5);
    let scene = trip.scene();
    assert!(scene.tool == Tool::Dig, "карточка ставить ничего не просит");
    let place = scene.world.stop_place(Stop::Station(Station::Shutter));
    let (x, y) = cell_of(place.unwrap());
    let window = over(scene, Cell { x, y: y - 1 });
    let lamps = scene.world.bag.count_of(Item::LAMP);
    tap(scene, window);
    live(scene, 0.2);
    assert!(scene.station.is_some());
    assert_eq!(scene.world.bag.count_of(Item::LAMP), lamps);
}

/// До Рыжика несколько шагов. Палец на нём зовёт подойти, а не копает и не строит у него под лапами.
#[test]
fn a_far_station_calls_the_cat_closer() {
    let mut trip = Trip::new("station", Device::Touch);
    trip.app.begin_flight(Chapter::Radio);
    let world = &mut trip.scene().world;
    world.bag.slots[0] = Stack::new(Item::STONE, 5);
    let at = world.stop_place(Stop::Station(Station::Ryzh)).unwrap();
    for (tool, away) in [(Tool::Dig, 64.), (Tool::Build, 64.), (Tool::Dig, 24.)] {
        let scene = trip.scene();
        scene.world.hero.teleport(at.offset(away, -3.));
        scene.tool = tool;
        live(scene, 0.2);
        let (x, y) = cell_of(at);
        let finger = over(scene, Cell { x, y });
        tap(scene, finger);
        live(scene, 0.2);
        let is_near = away < 48.;
        assert_eq!(scene.station.is_some(), is_near);
        assert_eq!(scene.world.bag.slots[0].count, 5);
    }
    assert!(trip.said("Подойди ближе"));
}

/// Карточка просит зеркало, а в лапе другое: палец в её рамке достаёт его из рюкзака и ставит.
#[test]
fn a_finger_in_the_frame_of_the_card_puts_what_it_asks_for() {
    use Station::{Eaves, Forge, Glass, Probe, Receive, Ryzh};
    let mut trip = Trip::new("frame", Device::Touch);
    trip.app.begin_flight(Chapter::Radio);
    trip.skip_to(1, &[Ryzh, Probe, Eaves, Glass, Forge]);
    let world = &mut trip.scene().world;
    let at = world.stop_place(Stop::Station(Receive)).unwrap();
    let (x, y) = cell_of(at);
    let socket = Cell { x, y };
    world.bag.slots[6] = Stack::new(Item::MIRROR, 1);
    world.hero.teleport(at.offset(-32., -3.));
    trip.live(0.5);
    let scene = trip.scene();
    assert!(scene.tool == Tool::Dig && scene.world.building_at(socket).is_none());
    let finger = over(scene, socket);
    tap(scene, finger);
    trip.live(0.3);
    let world = &trip.scene().world;
    let stands = world.building_at(socket).map(|i| world.buildings[i].kind);
    assert_eq!(stands, Some(Machine::Mirror));
}

/// До рамки лапа не достаёт, а в лапе камень: он не встаёт где-нибудь по дороге, котика зовут подойти. Встал он в саму
/// рамку — просят отойти.
#[test]
fn a_far_frame_calls_the_cat_closer_and_puts_nothing_on_the_way() {
    let mut scene = phone();
    let bag = &mut scene.world.bag;
    (bag.slots[0], bag.slots[6]) = (Stack::new(Item::STONE, 5), Stack::new(Item::PANEL, 1));
    bag.selected = 0;
    scene.suit_tool();
    let ask = |scene: &mut Scene, cell: Cell| {
        scene.now.card = Some(mur_glitch_core::world::Card {
            paw: Some(Item::PANEL),
            ..crate::scene::now::tests::task(Some(center((cell.x, cell.y))))
        });
        scene.now.look_later();
        let at = over(scene, cell);
        tap(scene, at);
        live(scene, 0.3);
    };
    let far = beside(&scene, 8, 0);
    ask(&mut scene, far);
    let said = |scene: &Scene, words: &str| {
        let mut notes = scene.notes.notes().iter();
        notes.any(|note| note.original() == words)
    };
    assert!(said(&scene, "Подойди ближе"));
    assert_eq!(scene.world.bag.selected_stack(), Stack::new(Item::STONE, 5));
    let own = beside(&scene, 0, 0);
    ask(&mut scene, own);
    assert!(said(&scene, "Тут стоит котик: отойди на шаг"));
    let near = beside(&scene, 2, 0);
    ask(&mut scene, near);
    assert_eq!(scene.world.cells.tile(near.x, near.y), Tile::ROOM_PANEL.0);
}

/// Цель карточки закрыла кнопка пульта. Рамки под ней не видно, и к цели ведёт стрелка.
#[test]
fn a_goal_under_a_button_is_not_seen() {
    let scene = phone();
    let covered = scene.under(middle(scene.pad.key(Key::Use)));
    assert_eq!(scene.seen_at(covered), None);
    assert!(scene.seen_at(scene.world.hero.position).is_some());
}

/// Тень подошла, а в лапе стена: палец на тени бьёт, а не строит.
#[test]
fn a_finger_strikes_a_shade_with_a_wall_in_the_paw() {
    let mut scene = phone();
    scene.world.bag.slots[0] = Stack::new(Item::STEEL_WALL, 5);
    scene.world.bag.selected = 0;
    scene.tool = Tool::Build;
    let cell = beside(&scene, 2, 0);
    scene.world.beckon(beside(&scene, 5, 0), Shadow::Echo);
    live(&mut scene, 2.1);
    let shade = &mut scene.world.phantoms[0];
    (shade.position, shade.stun) = (center((cell.x, cell.y)), 9.);
    let hp = shade.hp;
    let at = over(&scene, cell);
    scene.put_finger(1, at);
    live(&mut scene, 1.);
    scene.lift_finger(1);
    let shade = scene.world.phantoms.first();
    assert!(shade.is_none_or(|shade| shade.hp < hp));
    assert_eq!(scene.world.bag.slots[0].count, 5);
}

/// Крона заслонила зеркало. Палец крутит его, а дерево не рубит.
#[test]
fn a_mirror_behind_a_tree_still_turns() {
    let mut scene = phone();
    let cell = beside(&scene, 2, 0);
    scene.world.build(Machine::Mirror, cell).unwrap();
    scene.world.plants[0].root = center((cell.x, cell.y)).offset(0., 8.);
    let at = over(&scene, cell);
    let point = scene.under(at);
    assert!(scene.world.chop_target(point).is_some());
    assert_eq!(scene.direction(cell), Some(0));
    tap(&mut scene, at);
    live(&mut scene, 0.3);
    assert_eq!(scene.direction(cell), Some(1));
}

/// Волокно готово, а до грядки далеко: котика зовут подойти, а выход грядки остаётся там, где стоял.
#[test]
fn a_ready_bed_calls_the_cat_closer_and_does_not_turn() {
    let mut scene = phone();
    let cell = beside(&scene, 5, 0);
    scene.world.build(Machine::SporeBed, cell).unwrap();
    let ready = |scene: &mut Scene, tray: i32| {
        let i = scene.world.building_at(cell).unwrap();
        let Work::SporeBed(bed) = &mut scene.world.buildings[i].work else {
            panic!("это грядка");
        };
        std::mem::replace(&mut bed.tray, tray)
    };
    ready(&mut scene, 1);
    let at = over(&scene, cell);
    tap(&mut scene, at);
    live(&mut scene, 0.3);
    let mut notes = scene.notes.notes().iter();
    assert!(notes.any(|note| note.original() == "Подойди ближе"));
    assert_eq!((scene.direction(cell), ready(&mut scene, 1)), (Some(0), 1));
    scene.world.hero.position = center((cell.x - 1, cell.y)).offset(0., -3.);
    live(&mut scene, 0.3);
    let at = over(&scene, cell);
    tap(&mut scene, at);
    live(&mut scene, 0.3);
    assert_eq!((scene.direction(cell), ready(&mut scene, 0)), (Some(0), 0));
    assert_eq!(scene.world.bag.count_of(Item::SPORE_FIBER), 1);
}

/// Коллектор висит над грядкой, а путь лапы к нему задевает дверь. Палец лежит на коллекторе — его и крутит, а дверь
/// не копает.
#[test]
fn a_collector_behind_a_door_still_turns() {
    let mut scene = phone();
    let door = beside(&scene, 1, 0);
    scene.world.set_tile(door.x, door.y, Tile::DOOR.0);
    let cell = beside(&scene, 3, -1);
    scene.world.build(Machine::Collector, cell).unwrap();
    let at = over(&scene, cell);
    let first = scene.world.aim_to_dig(scene.under(at), true).unwrap();
    assert_eq!(first.cell, door, "дверь по дороге");
    tap(&mut scene, at);
    live(&mut scene, 0.3);
    assert_eq!(scene.direction(cell), Some(1));
    assert_eq!(scene.world.paws.progress, 0.);
}

#[test]
fn a_chest_opens_under_the_finger_and_goes_back_into_the_bag() {
    let mut scene = phone();
    let cell = beside(&scene, 2, 0);
    scene.world.build(Machine::Chest, cell).unwrap();
    live(&mut scene, 0.1);
    assert_eq!(plate(&scene), "Забрать: Сундук. E - открыть");
    let at = over(&scene, cell);
    scene.put_finger(1, at);
    live(&mut scene, 0.1);
    assert!(scene.has_window());
    // Окно закрыли, а тот же палец ещё лежит: мира он не трогает.
    scene.close_window();
    live(&mut scene, 1.);
    assert!(!scene.has_window());
    scene.lift_finger(1);

    // Полный сундук не забрать: кнопки нет, а плашка говорит, что делать.
    let chest = scene.world.building_at(cell).unwrap();
    let slots = &mut scene.world.buildings[chest].chest.as_mut().unwrap().slots;
    slots[0] = Stack::new(Item::COAL, 1);
    assert!(!scene.has_key(Key::Take));
    assert_eq!(plate(&scene), "Сундук. E - открыть. Пустой можно забрать");
    let slots = &mut scene.world.buildings[chest].chest.as_mut().unwrap().slots;
    slots[0] = Stack::default();
    assert!(scene.has_key(Key::Take));
    press(&mut scene, Key::Take);
    live(&mut scene, 0.1);
    assert_eq!(scene.world.building_at(cell), None);
    assert!(!scene.has_key(Key::Take));
    let bag = &scene.world.bag.slots;
    assert!(bag
        .iter()
        .any(|stack| Some(stack.item) == Machine::Chest.item()));
}

#[test]
fn a_plate_takes_the_building_and_the_letter_uses_it() {
    let mut scene = phone();
    let cell = beside(&scene, -2, 0);
    scene.world.build(Machine::Lever, cell).unwrap();
    live(&mut scene, 0.1);
    let is_on = |scene: &Scene| {
        let lever = scene.world.building_at(cell).unwrap();
        let device = scene.world.beams.placed()[lever].device;
        matches!(device, Part::Gate { open: true, .. })
    };
    let before = is_on(&scene);
    let (x, y) = over(&scene, cell);
    // Буква E висит над клеткой, и её касание — та же клавиша.
    assert!(scene.on_key((x, y - 15)));
    tap(&mut scene, (x, y - 15));
    live(&mut scene, 0.1);
    assert_ne!(is_on(&scene), before);
    // Кнопка E жмёт на ту же вещь.
    press(&mut scene, Key::Use);
    live(&mut scene, 0.1);
    assert_eq!(is_on(&scene), before);

    let ([left, top, wide, tall], _) = scene.plate().unwrap();
    tap(&mut scene, (left + wide / 2, top + tall / 2));
    live(&mut scene, 0.1);
    assert_eq!(scene.world.building_at(cell), None);
}

/// Помятый сундук справа, в лапе девять камней, и лапы готовы строить.
fn dented() -> (Scene, Cell) {
    let mut scene = phone();
    let cell = beside(&scene, 2, 0);
    scene.world.build(Machine::Chest, cell).unwrap();
    let i = scene.world.building_at(cell).unwrap();
    let chest = &mut scene.world.buildings[i];
    (chest.broken, chest.hp) = (true, 40.);
    scene.world.bag.slots[0] = Stack::new(Item::STONE, 9);
    scene.tool = Tool::Build;
    live(&mut scene, 0.1);
    (scene, cell)
}

/// Прочность сундука и сколько камней осталось.
fn left(scene: &Scene, cell: Cell) -> (f64, u32) {
    let i = scene.world.building_at(cell).unwrap();
    (
        scene.world.buildings[i].hp,
        scene.world.bag.count_of(Item::STONE),
    )
}

#[test]
fn a_stone_mends_under_the_finger_and_is_not_laid_as_a_block() {
    let wall = |scene: &Scene, cell| over(scene, cell);
    let cloud = |scene: &Scene, cell| {
        let (x, y) = over(scene, cell);
        (x, y - 21)
    };
    let letter = |scene: &Scene, _| {
        let (_, (x, y)) = scene.marked().unwrap();
        (x + 8, y + 8)
    };
    let spots: [fn(&Scene, Cell) -> (i32, i32); 3] = [wall, cloud, letter];
    for spot in spots {
        let (mut scene, cell) = dented();
        let at = spot(&scene, cell);
        scene.put_finger(1, at);
        live(&mut scene, 0.1);
        assert_eq!(left(&scene, cell), (60., 8));
        live(&mut scene, 1.5);
        scene.lift_finger(1);
        assert_eq!(left(&scene, cell), (100., 6), "палец держит E");
        // Лишний тап туда же не открывает сундук и не ставит камень.
        tap(&mut scene, at);
        live(&mut scene, 0.5);
        assert!(!scene.has_window());
        assert_eq!(left(&scene, cell), (100., 6));
    }
}

#[test]
fn the_plate_of_a_dented_chest_mends_it_and_takes_it_only_later() {
    let (mut scene, cell) = dented();
    assert_eq!(plate(&scene), "Сундук. E - чинить");
    let middle = |scene: &Scene| {
        let ([left, top, wide, tall], _) = scene.plate().unwrap();
        (left + wide / 2, top + tall / 2)
    };
    let at = middle(&scene);
    scene.put_finger(1, at);
    live(&mut scene, 1.5);
    scene.lift_finger(1);
    assert_eq!(left(&scene, cell), (100., 6));
    assert_eq!(plate(&scene), "Забрать: Сундук. E - открыть");
    let at = middle(&scene);
    tap(&mut scene, at);
    live(&mut scene, 1.1);
    assert_eq!(left(&scene, cell), (100., 6), "тап ещё о починке");
    tap(&mut scene, at);
    live(&mut scene, 0.1);
    assert_eq!(scene.world.building_at(cell), None);
}

#[test]
fn statue_button_casts_and_the_plate_returns_the_fish() {
    let mut scene = phone();
    let cell = beside(&scene, 2, 0);
    scene.world.purse.fish = Some(50);
    scene.world.build(Machine::Statue, cell).unwrap();
    let i = scene.world.building_at(cell).unwrap();
    assert!(plate(&scene).contains("40 рыбок"));
    press(&mut scene, Key::Use);
    live(&mut scene, 0.2);
    assert_eq!(scene.world.purse.fish, Some(10));
    assert_eq!(scene.world.statue(i).unwrap().level, 1);
    assert!(plate(&scene).starts_with("Забрать памятник"));
    let ([x, y, w, h], _) = scene.plate().unwrap();
    tap(&mut scene, (x + w / 2, y + h / 2));
    live(&mut scene, 0.2);
    assert_eq!(scene.world.building_at(cell), None);
    assert_eq!(scene.world.purse.fish, Some(50));
    assert_eq!(scene.world.bag.count_of(Item::STATUE), 1);
}

#[test]
fn a_plate_takes_a_cold_charge_and_puts_out_a_burning_one() {
    let mut scene = phone();
    let cell = beside(&scene, 2, 0);
    scene.world.build(Machine::Dynamite, cell).unwrap();
    let i = scene.world.building_at(cell).unwrap();
    assert!(plate(&scene).ends_with("Забрать: Динамит. E - поджечь"));
    press(&mut scene, Key::Use);
    live(&mut scene, 0.2);
    assert!(scene.world.is_fused(i));
    assert_eq!(plate(&scene), "Фитиль горит: 3 с; E - потушить");
    let tap_plate = |scene: &mut Scene| {
        let ([x, y, w, h], _) = scene.plate().unwrap();
        tap(scene, (x + w / 2, y + h / 2));
        live(scene, 0.2);
    };
    tap_plate(&mut scene);
    assert!(scene.world.building_at(cell) == Some(i) && !scene.world.is_fused(i));
    tap_plate(&mut scene);
    assert_eq!(scene.world.building_at(cell), None);
    assert_eq!(scene.world.bag.count_of(Item::DYNAMITE), 1);
}

#[test]
fn rental_tap_in_build_mode_selects_gear_and_the_plate_takes_the_shop() {
    let mut scene = phone();
    let cell = beside(&scene, 2, 0);
    scene.world.build(Machine::SkiRental, cell).unwrap();
    let i = scene.world.building_at(cell).unwrap();
    assert_eq!(plate(&scene), "Забрать прокат");
    press(&mut scene, Key::Build);
    let at = over(&scene, cell);
    tap(&mut scene, at);
    live(&mut scene, 0.2);
    assert_eq!(scene.world.rental_gear(i), Item::SKIS);
    assert_eq!(scene.world.rent_seconds(Item::SKIS), 0.);
    scene.world.buildings[i].permanent = true;
    assert_eq!(plate(&scene), "E - лыжи бесплатно");
    press(&mut scene, Key::Use);
    live(&mut scene, 0.2);
    assert_eq!(scene.world.bag.selected_stack().item, Item::RENT_SKIS);
    scene.world.buildings[i].permanent = false;
    let ([x, y, w, h], _) = scene.plate().unwrap();
    tap(&mut scene, (x + w / 2, y + h / 2));
    live(&mut scene, 0.2);
    assert_eq!(scene.world.building_at(cell), None);
}

/// Пока поплавок на воде, плашка не кнопка: случайный тап стоил бы рыбки. Клюёт — она тянет.
#[test]
fn a_plate_pulls_the_fish_when_it_bites() {
    let (mut scene, rod) = pier(8.5);
    scene.fit(PHONE.frame(), Device::Touch);
    live(&mut scene, 0.1);
    let cast = |scene: &Scene| scene.cast(rod);
    let tap_plate = |scene: &mut Scene| {
        let ([left, top, wide, tall], _) = scene.plate().unwrap();
        tap(scene, (left + wide / 2, top + tall / 2));
        live(scene, 0.1);
    };
    assert_eq!(
        plate(&scene),
        "Рыбы 8 из 9; Забрать: Удочка. E - закинуть удочку"
    );
    press(&mut scene, Key::Use);
    live(&mut scene, 0.1);
    assert_eq!(cast(&scene), Some(true));
    assert_eq!(plate(&scene), "Жди: поплавок нырнёт — тяни");
    assert!(!scene.has_key(Key::Take));
    tap_plate(&mut scene);
    assert_eq!(cast(&scene), Some(true));

    while cast(&scene) == Some(true) {
        live(&mut scene, 0.05);
    }
    assert_eq!(plate(&scene), "Клюёт!; E - тянуть");
    tap_plate(&mut scene);
    assert_eq!(cast(&scene), None);
    assert_eq!(scene.world.purse.fish, Some(3 + 1));
    assert!(scene.has_key(Key::Take));
}

#[test]
fn a_finger_on_the_core_holds_the_key() {
    let mut scene = phone();
    let cell = beside(&scene, 2, 0);
    scene.world.build(Machine::RainbowCore, cell).unwrap();
    live(&mut scene, 0.1);
    assert!(scene.has_key(Key::Take));
    scene.world.rainbow.arcs = (1 << ARCS.len()) - 1;
    assert!(!scene.has_key(Key::Take), "готовое ядро кнопка не снимет");
    assert!(plate(&scene).contains("Держи палец на ядре 3 с"));
    let at = over(&scene, cell);
    scene.put_finger(1, at);
    live(&mut scene, 2.9);
    assert_eq!(scene.world.rainbow.hold, None);
    // Палец сняли раньше времени — всё сначала.
    scene.lift_finger(1);
    live(&mut scene, 0.2);
    scene.put_finger(1, at);
    live(&mut scene, 2.9);
    assert_eq!(scene.world.rainbow.hold, None);
    live(&mut scene, 0.2);
    assert!(scene.world.rainbow.hold.is_some());
}

#[test]
fn a_terminal_is_read_by_a_finger_on_it_on_its_plate_and_on_the_key() {
    let mut scene = phone();
    let cell = terminal(&mut scene, 2);
    assert_eq!(plate(&scene), "Терминал. E - прочитать (держи)");
    let at = over(&scene, cell);
    // Мало коснуться, и поднятый раньше времени палец начинает сначала.
    tap(&mut scene, at);
    live(&mut scene, 2.5);
    for _ in 0..2 {
        scene.put_finger(1, at);
        live(&mut scene, 1.8);
        scene.lift_finger(1);
        live(&mut scene, 0.2);
    }
    assert_eq!(scene.world.land.terminals.len(), 1);
    scene.put_finger(1, at);
    live(&mut scene, 2.3);
    scene.lift_finger(1);
    assert!(scene.world.land.terminals.is_empty() && scene.paper.is_some());

    let middle_of = |[x, y, wide, tall]: Area| (x + wide / 2, y + tall / 2);
    for by_plate in [true, false] {
        terminal(&mut scene, -2);
        let at = if by_plate {
            middle_of(scene.plate().unwrap().0)
        } else {
            middle(scene.pad.key(Key::Use))
        };
        scene.put_finger(1, at);
        live(&mut scene, 2.3);
        scene.lift_finger(1);
        assert!(scene.world.land.terminals.is_empty(), "{by_plate}");
        live(&mut scene, 0.2);
    }

    // Кнопка «журнал» открывает его на странице, которую только что прочли.
    press(&mut scene, Key::Diary);
    assert!(scene.has_window() && scene.journal.is_some());
}

#[test]
fn a_fresh_tap_anywhere_parries_the_star_and_nothing_else() {
    let mut scene = phone();
    ambush(&mut scene, 8);
    scene.tool = Tool::Build;
    scene.world.bag.slots[0] = Stack::new(Item::STONE, 5);
    let at = over(&scene, beside(&scene, -2, 0));
    while scene.star_near(Vec2::default()).is_none() {
        live(&mut scene, STEP);
    }
    assert!(!scene.world.stars[0].golden);
    scene.put_finger(1, at);
    for _ in 0..PINCH + 2 {
        scene.step(|_| false, Press::default());
    }
    assert!(scene.world.stars[0].golden, "звёздочка летит обратно");
    // Этот палец землю и стройку уже не трогает.
    scene.world.stars.clear();
    scene.world.ninjas.clear();
    scene.lift_finger(1);
    live(&mut scene, 0.3);
    assert_eq!(scene.world.bag.slots[0].count, 5);
    tap(&mut scene, at);
    live(&mut scene, 0.3);
    assert_eq!(scene.world.bag.slots[0].count, 4);
}

#[test]
fn a_grave_is_lifted_with_the_button_and_put_down_with_a_tap() {
    let mut scene = phone();
    scene.world.bury();
    live(&mut scene, 0.1);
    assert_eq!(plate(&scene), "Забрать: могилка Игрок. E - прочитать");
    press(&mut scene, Key::Take);
    live(&mut scene, 0.1);
    assert_eq!(plate(&scene), words::carried(true));
    assert!(!scene.has_key(Key::Take));
    let at = over(&scene, beside(&scene, 3, 0));
    tap(&mut scene, at);
    live(&mut scene, 0.1);
    assert_eq!(scene.world.carried_grave(), None);
    assert!(scene.world.graves[0].at.x > scene.world.hero.position.x + 30.);
}

#[test]
fn pad_fades_when_nobody_touches_it_and_the_first_touch_already_works() {
    let mut scene = phone();
    let stick = middle(scene.pad.stick);
    scene.put_finger(1, stick);
    live(&mut scene, QUIET + 2.);
    assert_eq!(scene.fingers.shown(), 1., "палец лежит на джойстике");
    scene.lift_finger(1);
    live(&mut scene, QUIET - 0.1);
    assert_eq!(scene.fingers.shown(), 1.);
    live(&mut scene, 0.1 + FADE / 2.);
    assert!((0.1..0.9).contains(&scene.fingers.shown()));
    live(&mut scene, FADE);
    assert_eq!(scene.fingers.shown(), 0.);
    let ground = scene.world.hero.position.y;
    press(&mut scene, Key::Jump);
    assert_eq!(scene.fingers.shown(), 1.);
    live(&mut scene, 0.2);
    assert!(scene.world.hero.position.y < ground - 10.);
}

#[test]
fn a_dead_cat_and_an_open_window_let_the_fingers_go() {
    let mut scene = phone();
    let (x, y) = middle(scene.pad.stick);
    scene.put_finger(1, (x + 50, y));
    press(&mut scene, Key::Bag);
    assert!(scene.has_window());
    let from = scene.world.hero.position.x;
    live(&mut scene, 0.5);
    assert_eq!(scene.world.hero.position.x, from, "в окне котик стоит");
    scene.close_window();
    live(&mut scene, 0.5);
    assert_eq!(
        scene.world.hero.position.x, from,
        "тот палец ждёт, пока его поднимут"
    );
}

#[test]
fn a_tap_drinks_the_potion_and_a_mouse_has_no_paw_buttons() {
    let mut scene = phone();
    scene.world.bag.slots[1] = Stack::new(Item::MOUSE_POTION, 2);
    scene.world.bag.slots[2] = Stack::new(Item::FIREWORK, 1);
    scene
        .world
        .build(Machine::Chest, beside(&scene, 2, 0))
        .unwrap();
    live(&mut scene, 0.1);
    assert!(scene.has_key(Key::Take) && scene.has_key(Key::Rocket));
    let (wide, tall) = scene.shape.size;
    let mut row = (0..wide).map(|x| (x, tall - 12));
    let slot = row.find(|&at| scene.slot_at(at) == Some(1)).unwrap();
    tap(&mut scene, slot);
    assert_eq!(scene.look(Key::Build).words, "выпить");
    let empty = beside(&scene, -4, -3);
    let at = over(&scene, empty);
    tap(&mut scene, at);
    live(&mut scene, 0.2);
    assert_eq!(scene.world.bag.count_of(Item::MOUSE_POTION), 1);
    assert_eq!(plate(&scene), "Ты мышка — беги! Ещё 30 с");
    assert!(!scene.has_key(Key::Take) && !scene.has_key(Key::Rocket));
}

#[test]
fn a_cursed_mouse_eats_the_cure_wherever_the_finger_lands() {
    let mut scene = phone();
    scene.world.bag.slots[0] = Stack::new(Item::CURE_CANDY, 2);
    scene.world.bag.selected = 0;
    scene.tool = Tool::Build;
    live(&mut scene, 0.1);
    assert_eq!(scene.look(Key::Build).words, "строить");
    assert!(scene.world.douse(Form::Mouse, "Пушок"));
    assert_eq!(scene.look(Key::Build).words, "съесть");
    assert_eq!(plate(&scene), "Тапни — съесть «Расколдунчик»");
    let at = over(&scene, beside(&scene, -6, -3));
    tap(&mut scene, at);
    live(&mut scene, 0.2);
    assert!(!scene.world.hero.is_transformed());
    assert_eq!(scene.world.bag.count_of(Item::CURE_CANDY), 1);
}

#[test]
fn the_bell_icon_rings_with_an_apple_but_leaves_the_space_for_a_block() {
    use mur_glitch_core::{world::Deed, yard};
    let mut scene = phone();
    let camp = scene.world.land.camp;
    let at = yard::bell_center(camp);
    scene.world.hero.teleport(at.offset(0., -5.));
    scene.camera = scene.aim();
    live(&mut scene, 0.1);
    let cell = Cell {
        x: camp.x - 1,
        y: camp.y,
    };
    let (x, y) = over(&scene, cell);
    let key = (x, y - 15);
    assert!(scene.on_key(key));
    assert_eq!(scene.target().unwrap().deed, Deed::Bell);
    let slot = scene.world.bag.selected;
    let apples = Stack::new(Item::APPLE, 3);
    scene.world.bag.slots[slot] = apples;
    scene.tool = Tool::Build;
    scene.fingers.rest = Some(at.offset(-80., 0.));
    assert_eq!(plate(&scene), "Тапни — съесть");
    scene.fingers.rest = Some(at);
    assert!(plate(&scene).contains("позвонить"));
    tap(&mut scene, key);
    live(&mut scene, 0.12);
    assert_eq!(scene.world.neighbour.rings, 1);
    assert_eq!(scene.world.bag.slots[slot], apples);
    scene.world.bag.slots[slot] = Stack::new(Item::STONE, 1);
    assert!(scene.use_thing(key).is_none());
    tap(&mut scene, (x, y));
    live(&mut scene, 0.12);
    assert_eq!(scene.world.neighbour.rings, 2);
}

#[test]
fn the_neighbour_asks_on_a_tap_and_accepts_one_apple_on_the_action_button() {
    use mur_glitch_core::yard;
    let mut scene = phone();
    let seat = yard::home(scene.world.land.camp);
    let at = scene.world.neighbour.pos;
    scene.world.hero.teleport(at.offset(-16., 0.));
    scene.camera = scene.aim();
    scene.world.purse.fish = Some(0);
    scene.world.bag.slots[2] = Stack::new(Item::APPLE, 2);
    live(&mut scene, 0.3);
    assert_eq!(scene.sights.marker, "!");
    assert!(plate(&scene).contains(yard::NAME));
    let point = over(&scene, seat);
    tap(&mut scene, point);
    live(&mut scene, 0.35);
    assert_eq!(scene.sights.marker, "?");
    assert_eq!(scene.world.neighbour_state(), 1);
    assert_eq!(scene.world.bag.count_of(Item::APPLE), 2);
    assert_eq!(scene.world.purse.fish, Some(0));
    press(&mut scene, Key::Use);
    live(&mut scene, 0.35);
    assert_eq!(scene.sights.marker, "");
    assert_eq!(scene.world.neighbour_state(), 2);
    assert_eq!(scene.world.bag.count_of(Item::APPLE), 1);
    assert_eq!(scene.world.purse.fish, Some(3));
    tap(&mut scene, point);
    live(&mut scene, 0.15);
    assert!(scene.world.neighbour.say.starts_with("Ням!"));
    assert_eq!(scene.world.bag.count_of(Item::APPLE), 1);
    assert_eq!(scene.world.purse.fish, Some(3));
}

#[test]
fn the_pad_speaks_the_players_language() {
    let mut scene = phone();
    let is_russian = |words: &str| {
        words
            .chars()
            .any(|letter| matches!(letter, 'А'..='я' | 'Ё' | 'ё'))
    };
    for code in ["en", "es", "pt", "id", "tr"] {
        scene.lang = crate::tr::Lang::from_code(code);
        for key in Key::ALL {
            let words = scene.look(key).words;
            assert!(!is_russian(words), "{code}, {key:?}: {words}");
        }
        // Котика позвали — кнопка отвечает «я тут!».
        assert!(!is_russian(scene.lang.text("я тут!")), "{code}");
    }
}
