//! Из дома в гости к соседям и обратно (engine/client/src/scene/party/visit.rs).
use super::{
    hop::{found, served, sister, Server},
    *,
};
use crate::{
    screen::{Device, Screen},
    title,
    tr::Lang,
};
use mur_glitch_core::{
    body::center,
    room::Fixture,
    terrain::Biome,
    world::{Port, WorldId},
};

const SPACE: &str = include_str!("../../../../../../worlds/kosmosklon.json");
const SNOW: u8 = 9;
/// Доска склада во дворе Муры, а сундук — рядом.
const BOARD: Cell = Cell { x: 104, y: 13 };

/// Мура дома, а в эфире «Космосклон». Там может никого и не быть.
struct Outing {
    ether: Ether,
    snow: Option<Server>,
    cat: Player,
}

impl Outing {
    fn new(name: &str, is_there: bool) -> Self {
        let ether = Ether::new(Air {
            delay: 1,
            jitter: 1,
            loss: 2,
        });
        let snow = is_there.then(|| {
            let mut world = served(found(SPACE, "Космосклон"));
            world.sisters = vec![sister("murgrad", "Мурград", Biome::Meadow, 1)];
            Server::new(&ether, SNOW, world)
        });
        let mut cat = Player::new(name, "Мура");
        // Где этот мир, игра помнит из файла канала.
        let mut row = Variant::Nil;
        row.set("id", "kosmosklon");
        row.set("addr", Ether::address(SNOW).to_string().as_str());
        title::remember_worlds(&cat.app.worlds, &[row]).unwrap();
        cat.app.profile.knows_rules = true;
        cat.app.visits.hush();
        cat.open_yard(|world| {
            world.build(Machine::Storage, BOARD).unwrap();
            let chest = Cell {
                x: BOARD.x + 1,
                ..BOARD
            };
            world.build(Machine::Chest, chest).unwrap();
            world.bag.slots.fill(Stack::EMPTY);
            world.count_cargo();
        });
        let wires = ether.clone();
        let mut number = 20;
        cat.scene().wires = Box::new(move || {
            number += 1;
            Some(wires.wire(number))
        });
        let mut all = Self { ether, snow, cat };
        all.live(5);
        all
    }

    fn live(&mut self, steps: u32) {
        for _ in 0..steps {
            if let Some(snow) = &mut self.snow {
                snow.step();
            }
            self.cat.app.advance(17);
            self.ether.tick();
        }
    }

    fn click(&mut self, (x, y): (i32, i32)) {
        for is_down in [true, false] {
            self.cat.app.pointer(0, x, y, is_down);
            self.live(5);
        }
    }

    fn tap(&mut self, action: Action) {
        self.cat.hold(action, true);
        self.live(4);
        self.cat.hold(action, false);
        self.live(12);
    }

    /// Выбрать мир на доске, собрать гостинец и загрузить котолёт.
    fn pack_a_treat(&mut self) {
        let to = WorldId::named("kosmosklon").unwrap();
        let world = &mut self.cat.scene().world;
        world.set_course(to);
        let chest = world.store_chests()[0];
        let line = world.voyage.cargo[0];
        world.buildings[chest].chest.as_mut().unwrap().slots[0] = Stack::new(line.item, line.need);
        assert_eq!(world.build_rocket(), None);
        self.live(5 * 60);
        assert!(self.cat.scene().world.is_loaded());
    }

    /// Войти в котолёт, который тут стоит, и нажать красную кнопку. В гостях котик и так у его дверцы.
    fn launch(&mut self) {
        if !self.cat.scene().is_visiting() {
            let world = &mut self.cat.scene().world;
            let pad = world.voyage.rocket.as_ref().unwrap().cell;
            world.hero.teleport(center((pad.x, pad.y)).offset(0., -8.));
            self.live(20);
        }
        self.tap(Action::Use);
        self.cat.hold(Action::Right, true);
        for _ in 0..400 {
            let world = &self.cat.scene().world;
            let at = world.hero.position;
            let thing = world.room().and_then(|room| room.thing_near(at));
            if thing.is_some_and(|(thing, _)| thing.kind == Fixture::Button) {
                break;
            }
            self.live(1);
        }
        self.cat.hold(Action::Right, false);
        self.live(10);
        self.tap(Action::Use);
        assert!(self.cat.scene().world.voyage.countdown.is_some());
    }
}

#[test]
fn a_cat_visits_a_neighbour_and_flies_home_with_a_present() {
    let mut all = Outing::new("visit", true);
    let home = all.cat.scene().world.land.seed;
    assert!(all.cat.scene().world.visits_worlds());
    all.pack_a_treat();
    all.launch();
    assert!(said(&mut all.cat, "Летим в мир «Космосклон»! 10… 9… 8…"));
    // Десять секунд отсчёта и три — до середины полёта. Дальше игра стучится к соседу, а дом стоит под звёздами.
    all.live(13 * 60);
    assert_eq!(
        all.cat.scene().hop_words().as_deref(),
        Some("Летим в мир «Космосклон»…")
    );
    all.live(90);
    let scene = all.cat.scene();
    assert!(scene.is_visiting());
    assert_eq!(scene.world.title, "Космосклон");
    assert!(said(&mut all.cat, "Посадка! Это мир «Космосклон»."));
    let uid = all.cat.scene().world.uid;
    let snow = &mut all.snow.as_mut().unwrap().world;
    snow.pass_turn(snow.seat_of(uid).unwrap());
    assert!(snow.greets().has_treat, "гостинец приехал с ней");
    snow.share_turn();
    assert!(all.cat.app.awaits.is_some(), "дом ждёт");

    // Из порта тот же котолёт летит домой.
    all.live(120);
    all.cat.scene().ask(Command::SetCourse(Port::Home));
    all.live(30);
    all.launch();
    all.live(13 * 60 + 60);
    let scene = all.cat.scene();
    assert!(!scene.is_visiting() && scene.party.is_none());
    assert_eq!(scene.world.land.seed, home);
    assert!(scene.world.voyage.rocket.is_some(), "котолёт на площадке");
    assert_eq!(scene.world.bag.count_of(Item::ICE), 6);
    assert!(said(&mut all.cat, "Посадка! Мы дома."));
    let present = "В кабине гостинец! Иней из мира «Космосклон» передал: Лёд ×6!";
    assert!(said(&mut all.cat, present));
    let snow = &all.snow.as_ref().unwrap().world;
    assert!(snow.seat_of(uid).is_none(), "там её больше нет");
    assert!(all.cat.app.awaits.is_none());
}

/// Там никого: котолёт возвращается, дом цел, и гостинец тоже.
#[test]
fn a_silent_world_brings_the_cat_back_home() {
    let mut all = Outing::new("visit-silent", false);
    all.pack_a_treat();
    all.launch();
    all.live(13 * 60);
    assert!(all.cat.scene().hop_words().is_some());
    for _ in 0..40 {
        all.live(60);
        if all.cat.scene().outing.is_none() {
            break;
        }
    }
    let scene = all.cat.scene();
    assert!(scene.outing.is_none() && scene.party.is_none());
    assert!(scene.world.flown.is_none() && scene.world.voyage.flight.is_none());
    assert!(scene.world.is_loaded() && !scene.world.hero.indoors);
    let words = "Мир «Космосклон» сейчас не отвечает — котолёт вернулся домой. Гостинец цел.";
    assert!(said(&mut all.cat, words));
    all.live(120);
    assert!(all.cat.scene().descent.is_none());
}

/// В гости без правил игры по сети не летают: доска сперва даёт их прочитать.
#[test]
fn the_board_asks_to_read_the_rules_first() {
    let mut all = Outing::new("visit-rules", false);
    all.cat.app.profile.knows_rules = false;
    all.cat.scene().knows_rules = false;
    let to = WorldId::named("kosmosklon").unwrap();
    let scene = all.cat.scene();
    assert!(!scene.owes_rules(), "в край — можно");
    scene.world.set_course(to);
    assert!(scene.owes_rules());
    scene.world.hero.teleport(center((BOARD.x, BOARD.y)));
    all.live(10);
    all.cat.scene().open_board();
    all.live(5);
    // Большая кнопка доски — справа внизу.
    all.click((470, 282));
    let scene = all.cat.scene();
    assert!(scene.is_paused() && scene.board.is_none());
    let agree = scene.pause_button("Понятно");
    all.click(agree);
    assert!(all.cat.app.profile.knows_rules);
    let scene = all.cat.scene();
    assert!(!scene.is_paused() && scene.board.is_some() && !scene.owes_rules());
}

#[test]
fn a_visit_speaks_every_language() {
    let mut all = Outing::new("visit-languages", false);
    let world = &mut all.cat.scene().world;
    let to = WorldId::named("kosmosklon").unwrap();
    let mut lines: Vec<String> = Vec::new();
    lines.push(world.set_course(to).words(world));
    lines.extend(world.course_words());
    world.sisters[0].players = 3;
    lines.extend(world.course_words());
    world.sisters[0].trade = Default::default();
    world.sisters[0].players = 0;
    lines.extend(world.course_words());
    let hitch = |world: &GameWorld| world.launch_hitch().unwrap().words(world);
    lines.push(hitch(world));
    for why in [
        mur_glitch_core::world::Shut::Silent,
        mur_glitch_core::world::Shut::Updating,
    ] {
        lines.push(VoyageEvent::Turned(to.into(), why).words(world));
    }
    lines.push(VoyageEvent::Built.words(world));
    lines.push(VoyageEvent::Loaded(to.into()).words(world));
    let home = [
        Biome::Meadow,
        Biome::Snow,
        Biome::Mushroom,
        Biome::Mountains,
        Biome::City,
    ];
    for land in home {
        world.leave_for(to);
        lines.extend(world.come_from(land, "Иней", "Космосклон"));
        world.leave_for(to);
        lines.extend(world.come_from(land, "", "Космосклон"));
    }
    all.pack_a_treat();
    let world = &mut all.cat.scene().world;
    let (caption, hint, _) = world.board_button();
    lines.extend([caption.to_owned(), hint]);
    let fixed = [
        "ПРОЧИТАТЬ ПРАВИЛА",
        "Гостинец — то, что в списке. Клади его в сундук рядом с доской.",
        "в кабине",
        "В «Наших мирах» играют и другие котики. Прежде чем лететь, прочти, как играть по сети.",
        "Посадка! Мы дома.",
        "Гостинец из дома? Спасибо! Полетишь назад — и я кое-что положу в кабину!",
        "Летим домой, каждый к себе! Билет не нужен.",
        "Котолёт отвезёт домой: каждого — к себе. Твой двор ждёт там, где ты его оставил.",
        "Садись в кабину — и красная кнопка.",
        "Домой",
        "Летим домой…",
        "Рейс домой! Кто в кабине — летит. 10… 9… 8…",
        "[E] — красная кнопка: летим домой!",
        "Mia летит домой.",
        "Mia прилетает из дома!",
    ];
    lines.extend(fixed.map(str::to_owned));
    let is_russian = |line: &str| line.chars().any(|ch| matches!(ch, 'А'..='я' | 'Ё' | 'ё'));
    let mut missing = Vec::new();
    for code in ["en", "es", "pt", "id", "tr"] {
        let lang = Lang::from_code(code);
        for line in &lines {
            let shown = lang.shown(line).into_owned();
            if is_russian(&shown) {
                missing.push(format!("{code}: {line} → {shown}"));
            }
        }
    }
    assert!(missing.is_empty(), "{}", missing.join("\n"));
}

/// Кадры для глаз человека: `MUR_FRAMES=папка cargo test visit_frames -- --ignored`.
#[test]
#[ignore = "пишет кадры на диск для глаз человека"]
fn visit_frames() {
    let folder = PathBuf::from(std::env::var("MUR_FRAMES").expect("MUR_FRAMES"));
    fs::create_dir_all(&folder).unwrap();
    let save = |title: &str, all: &mut Outing| {
        let app = &mut all.cat.app;
        let (wide, tall) = app.frame.size;
        let mut pixels = vec![0u32; (wide * tall) as usize];
        app.render(&mut pixels);
        let bytes: Vec<u8> = pixels.iter().flat_map(|dot| dot.to_le_bytes()).collect();
        fs::write(folder.join(format!("{title}-{wide}x{tall}.bgra")), bytes).unwrap();
    };
    let mut all = Outing::new("visit-frames", true);
    let to = WorldId::named("kosmosklon").unwrap();
    let scene = all.cat.scene();
    scene.world.explored.fill(1);
    scene.world.hero.teleport(center((BOARD.x - 1, BOARD.y)));
    scene.world.set_course(to);
    all.live(30);
    all.cat.scene().open_board();
    all.live(5);
    save("1-board", &mut all);
    (
        all.cat.scene().world.sisters[0].players,
        all.cat.scene().world.sisters[0].seats,
    ) = (2, 40);
    all.live(5);
    save("1-board-crowd", &mut all);
    all.cat.scene().world.set_course(Biome::Snow);
    save("1-board-snow", &mut all);
    all.cat.scene().world.set_course(to);
    let desk = all.cat.app.frame;
    all.cat.app.fit(Screen {
        size: (2400, 1080),
        dpi: 420,
        insets: [96, 0, 0, 0],
    });
    let phone = all.cat.app.frame;
    all.cat.scene().fit(phone, Device::Touch);
    save("1-board-phone", &mut all);
    all.cat.app.frame = desk;
    all.cat.scene().fit(desk, Device::Keys);
    all.cat.scene().world.sisters[0].players = 0;
    all.cat.scene().knows_rules = false;
    save("1-board-rules", &mut all);
    all.cat.scene().knows_rules = true;
    all.pack_a_treat();
    all.cat.scene().open_board();
    all.live(5);
    save("2-treat", &mut all);
    all.cat.scene().board = None;
    all.launch();
    all.live(200);
    save("3-cabin", &mut all);
    all.live(13 * 60 - 200);
    save("4-stars", &mut all);
    for second in 0..8 {
        all.live(60);
        save(&format!("5-there-{second}"), &mut all);
    }
    // К соседу ведут несколько шагов от порта: ставим её рядом с табличкой, и мир приезжает заново.
    let uid = all.cat.scene().world.uid;
    let snow = &mut all.snow.as_mut().unwrap().world;
    let mut posts = snow.buildings.iter().map(|building| building.cell);
    let post = posts.find(|&cell| snow.is_keeper_post(cell)).unwrap();
    let rocket = snow.voyage.rocket.as_ref().unwrap().cell;
    snow.pass_turn(snow.seat_of(uid).unwrap());
    snow.hero.teleport(center((post.x - 2, post.y)));
    snow.share_turn();
    for second in 0..14 {
        all.live(60);
        save(&format!("6-thanks-{second:02}"), &mut all);
    }
    let snow = &mut all.snow.as_mut().unwrap().world;
    snow.pass_turn(snow.seat_of(uid).unwrap());
    snow.hero.teleport(center((rocket.x, rocket.y)));
    snow.share_turn();
    all.live(700);
    all.cat.scene().ask(Command::SetCourse(Port::Home));
    all.live(30);
    all.cat.scene().open_board();
    all.live(10);
    save("7-port", &mut all);
    all.cat.scene().board = None;
    all.launch();
    all.live(13 * 60 + 20);
    for part in 0..8 {
        all.live(40);
        save(&format!("8-home-{part}"), &mut all);
    }
}
