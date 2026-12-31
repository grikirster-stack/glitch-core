//! Котик вернулся на сервер, где у него двор: карточка «С возвращением!» на его экране и на его языке.
use super::{
    hop::{camera, found, Server},
    *,
};
use crate::{scene::party::story::gone, text, tr::Lang, Screen};
use mur_glitch_core::{chat::Mode, legacy_save::LegacySave, skills::Skills, world::Work};

const FOREST: &str = include_str!("../../../../../../worlds/rubber_forest.json");
const NOW: i64 = 1_900_000_000;
const DAY: i64 = 86_400;
const HOME: u8 = 1;
/// Что было в мире за эти сутки.
const CHRONICLE: &str = r#"{"v": 1, "base": {}, "list": [
    {"a": 1, "b": 4, "who": ["Тим", "Кира"], "n": {"fix": 125, "dig": 40, "fuel": 7},
     "ev": [["lib", "Беседка", "", 1], ["own", "", "", 2]]}]}"#;

/// Ближайшее к дому место, где встанет эта постройка.
pub(super) fn place(world: &mut GameWorld, kind: Machine) {
    let home = mur_glitch_core::body::cell_of(world.spawn);
    let columns = (3..60).flat_map(|far| [home.0 + far, home.0 - far]);
    let mut cells = columns.flat_map(|x| (home.1 - 9..home.1 + 9).map(move |y| Cell { x, y }));
    let stands = cells.any(|cell| {
        let under = Tile(world.cells.tile(cell.x, cell.y + 1));
        world.catalog.tile(under).solid && world.build(kind, cell).is_ok()
    });
    assert!(stands, "{kind:?} не поставить");
}

/// «Резиновый лес», где котик `me` построил двор и ушёл, каким он стал через столько дней.
fn forest(me: mur_glitch_core::world::Guest, days: i64) -> GameWorld {
    let player = me.player;
    let uid = me.uid;
    let mut world = found(FOREST, "Резиновый лес");
    world.unix = NOW - days * DAY;
    world.open_to_guests(Mode::Text);
    let who = world.join(me);
    world.pass_turn(who);
    for kind in [
        Machine::Chest,
        Machine::Pail,
        Machine::WormBurrow,
        Machine::RequestBox,
    ] {
        place(&mut world, kind);
    }
    // Кто не сходил с места, того мир не помнит.
    world.hero.position = world.spawn.offset(48., 0.);
    world.part(uid);
    let mut data = world.save();
    let Some(Variant::Array(machines)) = data.get_mut("machines") else {
        panic!("построек нет");
    };
    let own = machines
        .iter_mut()
        .filter(|machine| machine.int("owner_uid", 0) == uid);
    for machine in own {
        match machine.text("kind", "") {
            "Chest" => {
                let slots = [[Item::PLANKS.0, 40], [Item::APPLE.0, 24]].map(Variant::from_iter);
                machine.set("slots", Variant::from_iter(slots));
            }
            "Pail" => machine.set("fish", 9),
            "WormBurrow" => {
                let mut worm = Variant::Nil;
                worm.set("name", 2);
                worm.set("trips", 12);
                machine.set("worm", worm);
            }
            _ => (),
        }
    }
    let chronicle = Variant::from_json(CHRONICLE).unwrap();
    data.get_mut("game").unwrap().set("chronicle", chronicle);
    let mut world = GameWorld::open(LegacySave { data }, player).unwrap();
    world.title = "Резиновый лес".into();
    world.unix = NOW;
    world.open_to_guests(Mode::Text);
    world.come_back((days * DAY) as f64, false).unwrap();
    world
}

/// Сервер и котик, который на него вернулся.
pub(super) struct Return {
    ether: Ether,
    pub server: Server,
    pub cat: Player,
}

impl Return {
    fn new(name: &str) -> Self {
        Self::with(name, 1, |_| ())
    }

    /// Он вернулся через столько дней.
    fn with(name: &str, days: i64, set_up: impl FnOnce(&mut App)) -> Self {
        let mut cat = Player::new(name, "Мура");
        set_up(&mut cat.app);
        let world = forest(cat.app.me(), days);
        Self::to(world, cat)
    }

    /// Этот котик вошёл в этот мир.
    pub fn to(world: GameWorld, mut cat: Player) -> Self {
        let ether = Ether::new(Air::default());
        let server = Server::new(&ether, HOME, world);
        cat.app.knock_over(ether.wire(2), Ether::address(HOME));
        let mut all = Self { ether, server, cat };
        all.live(120);
        all
    }

    fn live(&mut self, steps: u32) {
        for _ in 0..steps {
            self.server.step();
            self.cat.app.advance(17);
            self.ether.tick();
        }
    }

    /// Надписи на экране.
    pub fn shown(&mut self) -> Vec<String> {
        let (wide, tall) = self.cat.app.frame.size;
        let mut pixels = vec![0; (wide * tall) as usize];
        self.cat.scene().settle();
        text::shown(|| self.cat.app.render(&mut pixels))
    }
}

#[test]
fn a_cat_back_on_a_server_reads_what_happened_without_it() {
    let mut all = Return::new("welcome");
    let scene = all.cat.scene();
    assert!(scene.is_paused());
    let hello = "С возвращением! Тебя не было 1 дн.";
    assert!(scene.notes.notes().iter().any(|note| note.text == hello));
    let label = all.shown().join(" ");
    for words in [
        "Тебя не было 1 дн.",
        "В сундуках прибавилось: доски × 40, яблоко × 24.",
        "сходил в рейсы: 12.",
        "В копилках было рыбок: 0, стало: 9.",
        "Зовёт ",
        "Попрыгун за это время",
    ] {
        assert!(label.contains(words), "{words}: {label}");
    }
    // Мир под карточкой идёт, а закрыли её — второй раз она не откроется.
    let before = all.server.world.clock.seconds;
    all.live(60);
    assert!(all.server.world.clock.seconds > before + 0.5);
    all.cat.press(Action::Close);
    all.live(60);
    assert!(!all.cat.scene().is_paused());
    let farm = all.server.world.buildings.iter();
    let pails = farm.filter(|building| matches!(building.work, Work::Pail(_)));
    assert_eq!(pails.count(), 1);
}

#[test]
fn the_card_speaks_the_language_of_the_one_who_came_back() {
    let desk = Screen {
        size: (1280, 720),
        dpi: 96,
        insets: [0; 4],
    };
    let phone = Screen {
        size: (2400, 1080),
        dpi: 420,
        insets: [90, 0, 0, 0],
    };
    let screens = [(Device::Keys, desk), (Device::Touch, phone)];
    let languages = ["en", "es", "pt", "id", "tr"].into_iter();
    // Через день — о том, что наработал двор, а через сто один — о том, что он стал общим.
    let farms = [(1, "125"), (101, "100")];
    let looks = languages.zip(screens.into_iter().cycle());
    for ((code, (device, screen)), (days, number)) in
        looks.flat_map(|look| farms.map(|farm| (look, farm)))
    {
        let mut all = Return::with("welcome-words", days, |app| {
            app.profile.language = code.into();
            app.home = device;
            app.fit(screen);
            app.play_with(device);
        });
        let hello = gone(Lang::from_code(code), days * DAY);
        let shown = all.shown();
        // Карточка рисуется поверх игры, поэтому её строки — последние.
        let card = shown.iter().rposition(|line| hello.contains(line.as_str()));
        let card = shown[card.expect("приветствие")..].join(" ");
        let is_russian = |letter: char| matches!(letter, 'А'..='я' | 'Ё' | 'ё');
        assert!(!card.contains(is_russian), "{code} {device:?}: {card}");
        assert!(card.contains(number), "{code}: {card}");
    }
}

#[test]
fn a_cat_back_too_late_reads_that_its_farm_is_everyones_now() {
    let mut all = Return::with("welcome-late", 101, |_| ());
    let label = all.shown().join(" ");
    for words in [
        "Тебя не было 101 дн.",
        "твоё хозяйство стало общим",
        "Герой и рюкзак — на месте.",
    ] {
        assert!(label.contains(words), "{words}: {label}");
    }
    assert!(!label.contains("В сундуках прибавилось"), "{label}");
    if let Some(save) = camera() {
        save(&mut all.cat, "welcome-late");
    }
}

#[test]
fn frames_of_the_return() {
    let Some(save) = camera() else {
        return;
    };
    let mut all = Return::new("welcome-shot");
    all.live(60);
    save(&mut all.cat, "welcome");
    all.cat.scene().phone = true;
    save(&mut all.cat, "welcome-phone");
}

/// Мастерство тут ни при чём: такой же котик, каким он построил двор.
#[test]
fn a_newcomer_on_the_same_server_sees_no_card() {
    let ether = Ether::new(Air::default());
    let mut owner = Player::new("welcome-owner", "Мура");
    let world = forest(owner.app.me(), 1);
    let mut server = Server::new(&ether, HOME, world);
    let mut cat = Player::new("welcome-new", "Пушок");
    assert_eq!(cat.app.me().player.skills, Skills(0));
    cat.app.knock_over(ether.wire(2), Ether::address(HOME));
    for _ in 0..120 {
        server.step();
        cat.app.advance(17);
        ether.tick();
    }
    assert!(!cat.scene().is_paused());
}
