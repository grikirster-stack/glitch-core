//! Два сервера одного созвездия и котик, который летает между ними.
mod stamps;

use super::*;
use crate::scene::Shelf;
use mur_glitch_core::{
    chat::Mode,
    room::Fixture,
    skills::Skills,
    world::{Arrival, Departure, Purse, Shut, Trade, WorldFile, WorldId},
};

const MURGRAD: &str = include_str!("../../../../../../worlds/murgrad.json");
const SPACE: &str = include_str!("../../../../../../worlds/kosmosklon.json");
const HOME: u8 = 1;
const SNOW: u8 = 9;

/// Тот же файл мира, но рейсы из его порта даром.
fn free(text: &str) -> String {
    let key = text.find("\"ticket\"").expect("в порту есть билет");
    let from = key + text[key..].find('[').unwrap();
    let mut depth = 0;
    let mut letters = text[from..].char_indices();
    let to = letters.find_map(|(at, letter)| {
        depth += match letter {
            '[' => 1,
            ']' => -1,
            _ => 0,
        };
        (depth == 0).then_some(from + at + 1)
    });
    format!("{}[]{}", &text[..from], &text[to.unwrap()..])
}

/// Мир по этому файлу, пока без гостей.
pub(super) fn found(text: &str, title: &str) -> GameWorld {
    let warden = mur_glitch_core::world::Player {
        hotbar: 10,
        skills: Skills(0),
        auto_step: false,
    };
    let mut world = WorldFile::read(text).unwrap().found(31337, warden);
    world.take_purse(Purse::default(), 7);
    world.title = title.into();
    world
}

/// Открыть мир гостям. Новички появляются у дверцы котолёта.
pub(super) fn served(mut world: GameWorld) -> GameWorld {
    world.open_to_guests(Mode::Text);
    let pad = world.voyage.rocket.as_ref().unwrap().cell;
    world.spawn = mur_glitch_core::body::center((pad.x, pad.y)).offset(0., -4.);
    world
}

/// Как зовутся соседи порта: по миру на край. Три последних закрыты — спит, обновляется и полон.
pub(in crate::scene) const WORLDS: [&str; 9] = [
    "Лужок",
    "Космосклон",
    "Грибочек",
    "Светлоград",
    "Шестерёнка",
    "Жаровня",
    "Ельник",
    "Косточка",
    "Вулкан",
];

/// Мурград, в котором играет один гость. Все эти миры видно с доски порта.
pub(in crate::scene) fn port(is_free: bool) -> GameWorld {
    let text = if is_free {
        free(MURGRAD)
    } else {
        MURGRAD.into()
    };
    let mut world = served(found(&text, "Мурград"));
    let lands = Biome::ALL.into_iter().cycle();
    let mut sisters: Vec<Sister> = WORLDS
        .into_iter()
        .zip(lands)
        .enumerate()
        .map(|(i, (title, land))| sister(&format!("world-{i}"), title, land, 30))
        .collect();
    let last = sisters.len() - 3;
    for (sister, why) in sisters[last..]
        .iter_mut()
        .zip([Shut::Asleep, Shut::Updating, Shut::Full])
    {
        sister.rests = Some(why);
    }
    let mut guest = world.guest();
    guest.uid = 7;
    world.take_turn(&Turn {
        unix: 1_800_000_000,
        crossings: vec![Crossing::Join(guest.into()), Crossing::Worlds(sisters)],
        inputs: vec![Input::default(); 2],
        deeds: Vec::new(),
    });
    world
}

pub(super) struct Server {
    pub world: GameWorld,
    host: Host,
    /// Который час у этого сервера, секунды Unix.
    unix: i64,
}

impl Server {
    pub fn new(ether: &Ether, number: u8, world: GameWorld) -> Self {
        let mut host = Host::serve(ether.wire(number), &world.title, 8);
        host.describe(&world);
        let unix = world.unix;
        Self { world, host, unix }
    }

    pub fn step(&mut self) {
        self.host.step(Input::default(), Vec::new(), self.unix);
        while let Some(Next::Turn(turn)) = self.host.due() {
            self.world.take_turn(&turn);
            self.world.share_turn();
            self.host.played(&mut self.world);
        }
    }
}

struct Constellation {
    ether: Ether,
    home: Server,
    snow: Server,
    cat: Player,
    /// Чей рейс записан и откуда: на настоящем сервере это файл в общей папке.
    flights: Vec<(i64, Arrival)>,
}

pub(super) fn sister(name: &str, title: &str, biome: Biome, number: u8) -> Sister {
    let keeper = match name {
        "murgrad" => "Пончик",
        "kosmosklon" => "Иней",
        _ => "",
    };
    Sister {
        id: WorldId::named(name).unwrap(),
        name: title.into(),
        biome,
        hosts: vec![spell(Ether::address(number))],
        port: 24652,
        players: 0,
        seats: 8,
        rests: None,
        trade: Trade {
            keeper: keeper.into(),
            ..Trade::default()
        },
        news: Default::default(),
    }
}

impl Constellation {
    /// Рейсы из Мурграда даром, чтобы не носить билет.
    fn new(name: &str) -> Self {
        Self::at(name, served(found(&free(MURGRAD), "Мурград")))
    }

    fn at(name: &str, home: GameWorld) -> Self {
        let ether = Ether::new(Air {
            delay: 1,
            jitter: 1,
            loss: 2,
        });
        let home = Server::new(&ether, HOME, home);
        let mut snow = Server::new(&ether, SNOW, served(found(SPACE, "Космосклон")));
        snow.host.hold_door();
        let mut cat = Player::new(name, "Мура");
        cat.app.knock_over(ether.wire(2), Ether::address(HOME));
        let mut all = Self {
            ether,
            home,
            snow,
            cat,
            flights: Vec::new(),
        };
        all.live(120);
        let snow = sister("kosmosklon", "Космосклон", Biome::Snow, SNOW);
        all.home.host.cross(Crossing::Worlds(vec![snow]));
        let home = sister("murgrad", "Мурград", Biome::Meadow, HOME);
        all.snow.world.sisters = vec![home];
        // У игры для каждого стука свой провод.
        let ether = all.ether.clone();
        let mut number = 20;
        all.cat.party().wires = Box::new(move || {
            number += 1;
            Some(ether.wire(number))
        });
        all.live(60);
        all
    }

    fn live(&mut self, steps: u32) {
        for _ in 0..steps {
            self.home.step();
            for guest in 0..self.home.world.players() {
                let flown = self.home.world.departure_of(guest);
                let uid = self.home.world.uid_of(guest);
                let flights = &mut self.flights;
                if let Some(Departure { is_paid, cargo, .. }) = flown.cloned() {
                    if flights.iter().all(|(who, _)| *who != uid) {
                        // Там сейчас никого, и груз ложится в трюм сразу.
                        self.snow.world.stow_cargo(uid, &cargo);
                        let from = WorldId::named("murgrad").unwrap();
                        let name = "Мурград".into();
                        flights.push((
                            uid,
                            Arrival {
                                from,
                                name,
                                is_paid,
                            },
                        ));
                    }
                }
            }
            self.snow.step();
            for caller in self.snow.host.take_callers() {
                let mut flights = self.flights.iter();
                let own = flights.position(|(who, _)| *who == caller.uid());
                let arrival = own.map(|own| self.flights.remove(own).1);
                self.snow.host.let_in(caller, arrival);
            }
            self.cat.app.advance(17);
            self.ether.tick();
        }
    }

    /// Дойти в кабине до этой вещи.
    fn walk_to(&mut self, kind: Fixture, way: Action) {
        let is_there = |cat: &mut Player| {
            let world = &cat.scene().world;
            let at = world.hero.position;
            let room = world.room().filter(|room| !room.leads_out(at));
            let thing = room.and_then(|room| room.thing_near(at));
            thing.is_some_and(|(thing, _)| thing.kind == kind)
        };
        self.cat.hold(way, true);
        for _ in 0..400 {
            if is_there(&mut self.cat) {
                break;
            }
            self.live(1);
        }
        self.cat.hold(way, false);
        self.live(10);
        assert!(is_there(&mut self.cat), "не дошёл до {kind:?}");
    }

    fn enter_the_cabin(&mut self) {
        if self.cat.scene().world.room().is_none() {
            self.tap(Action::Use);
        }
    }

    /// Дойти в кабине до красной кнопки и нажать.
    fn press_the_button(&mut self) {
        self.enter_the_cabin();
        self.walk_to(Fixture::Button, Action::Right);
        self.tap(Action::Use);
        assert!(self.cat.scene().world.voyage.countdown.is_some());
    }

    /// Сложить в трюм первые стопки рюкзака. В ответе — что уложили.
    fn load_the_hold(&mut self, stacks: usize) -> Vec<Stack> {
        self.enter_the_cabin();
        self.walk_to(Fixture::Hold, Action::Left);
        let bag = self.cat.scene().world.bag.slots[..10].iter().enumerate();
        let goods = bag.filter(|(_, stack)| stack.count > 1).take(stacks);
        let goods: Vec<(usize, Stack)> = goods.map(|(i, stack)| (i, *stack)).collect();
        for &(slot, _) in &goods {
            self.cat.scene().ask(Command::Select(slot));
            self.live(20);
            self.tap(Action::Use);
        }
        goods.into_iter().map(|(_, stack)| stack).collect()
    }

    fn tap(&mut self, action: Action) {
        self.cat.hold(action, true);
        self.live(4);
        self.cat.hold(action, false);
        self.live(12);
    }
}

#[test]
fn a_cat_flies_to_the_next_world_and_finds_itself_there() {
    let mut all = Constellation::new("hop");
    assert!(all.cat.scene().world.is_port());
    let uid = all.cat.scene().world.uid;
    let fish = all.cat.scene().world.purse.fish;
    let cargo = all.load_the_hold(2);
    assert_eq!(all.cat.scene().world.voyage.hold_of(uid), cargo);
    all.press_the_button();
    assert!(said(
        &mut all.cat,
        "Рейс в мир «Космосклон»! Кто в кабине — летит."
    ));
    // Десять секунд отсчёта и три — до середины полёта. Дальше игра летит одна.
    all.live(13 * 60);
    assert!(all.cat.scene().is_visiting());
    all.live(60);
    assert_eq!(all.cat.scene().world.title, "Космосклон");
    assert!(all.home.world.players() == 1 && all.home.world.seat_of(uid).is_none());
    assert!(all.snow.world.seat_of(uid).is_some());
    assert!(said(&mut all.cat, "Посадка! Это мир «Космосклон»."));
    assert!(said(&mut all.cat, "Старт на верхнем правом краю карты."));
    assert!(said(&mut all.cat, "Рюкзак тут свой"));
    // Остальным о ней сказал мир, а хроника это запомнила.
    let story = all.snow.world.chronicle.pages("", true).next().unwrap().1;
    assert_eq!(story, ["Рейс из мира «Мурград»: Мура"]);
    assert_eq!(all.cat.scene().world.purse.fish, fish);
    // Снежный мир играют по его правилам, и звёзды погасли.
    all.live(90);
    let scene = all.cat.scene();
    assert_eq!(scene.world.land.biome, Biome::Snow);
    assert!(scene.descent.is_none() && scene.farewell().is_none());
    let rocket = scene.world.voyage.rocket.as_ref().unwrap().cell;
    let away = (scene.world.hero.position.x() - f64::from(rocket.x * 16 + 8)).abs();
    assert!(away < 24., "котик у дверцы: {away}");
    // А груз ждёт её в трюме.
    assert_eq!(scene.world.voyage.hold_of(uid), cargo);
    all.live(60);
    assert!(said(&mut all.cat, "В трюме котолёта твой груз: 2 стопки."));
    assert_eq!(all.snow.host.repairs(), 0);
}

/// Прилетели туда, где котика уже знают: карточка ждёт, пока погаснут звёзды.
#[test]
fn a_cat_that_lands_where_it_is_known_hears_what_was_there_without_it() {
    const NOW: i64 = 1_900_000_000;
    let mut all = Constellation::new("hop-known");
    let me = all.cat.app.me();
    let uid = me.uid;
    let snow = &mut all.snow.world;
    snow.unix = NOW - 7200;
    let who = snow.join(me);
    snow.pass_turn(who);
    snow.hero.position = snow.spawn.offset(80., 0.);
    snow.part(uid);
    snow.chronicle.meet(snow.clock.day, "Тим");
    (snow.unix, all.snow.unix) = (NOW, NOW);
    all.press_the_button();
    all.live(13 * 60 + 60);
    let scene = all.cat.scene();
    assert_eq!(scene.world.title, "Космосклон");
    assert!(scene.descent.is_some() && !scene.is_paused());
    // Мир она знает: рассказ о нём не повторяют.
    assert!(said(&mut all.cat, "Посадка! Это мир «Космосклон»."));
    for heard in ["Старт на верхнем правом краю карты.", "Рюкзак тут свой"]
    {
        assert!(!said(&mut all.cat, heard), "{heard}");
    }
    all.live(90);
    let scene = all.cat.scene();
    assert!(scene.descent.is_none() && scene.is_paused());
    assert!(said(&mut all.cat, "С возвращением! Тебя не было 2 ч."));
    all.cat.press(Action::Close);
    all.live(30);
    assert!(!all.cat.scene().is_paused());
    assert_eq!(all.snow.host.repairs(), 0);
}

/// Вступление мира звучит один раз: кто вернулся, слышит, куда попал, и новости.
#[test]
fn a_world_tells_its_story_only_once() {
    let (title, intro) = ("Мир «Мурград»", "Это Мурград, дом созвездия.");
    let mut all = Constellation::new("hop-twice");
    assert!(said(&mut all.cat, title) && said(&mut all.cat, intro));
    assert!(!all.cat.scene().world.has_been_here());
    // Она прошлась, и мир её запомнил.
    all.cat.hold(Action::Right, true);
    all.live(60);
    all.cat.hold(Action::Right, false);
    all.cat.scene().open_pause();
    let (x, y) = all.cat.scene().pause_button("В меню");
    for down in [true, false] {
        all.cat.app.pointer(0, x, y, down);
    }
    all.live(30);
    assert!(all.cat.app.in_menu());

    let wire = all.ether.wire(3);
    all.cat.app.knock_over(wire, Ether::address(HOME));
    all.live(120);
    assert!(all.cat.scene().world.has_been_here());
    assert!(said(&mut all.cat, title) && !said(&mut all.cat, intro));
}

#[test]
fn a_silent_world_sends_the_rocket_back() {
    let mut all = Constellation::new("hop-back");
    all.press_the_button();
    all.live(10 * 60);
    all.ether.cut(SNOW, true);
    all.live(4 * 60);
    let scene = all.cat.scene();
    assert_eq!(scene.hop_words().unwrap(), "Летим в мир «Космосклон»…");
    assert!(scene.farewell().is_none() && scene.world.is_in_flight());
    all.live(7 * 60);
    assert_eq!(all.cat.scene().world.title, "Мурград");
    assert!(said(
        &mut all.cat,
        "Соседний мир не ответил — котолёт вернулся."
    ));
    let uid = all.cat.scene().world.uid;
    assert!(all.home.world.seat_of(uid).is_some());
}

#[test]
fn a_flight_with_no_worlds_left_ends_in_the_menu() {
    let mut all = Constellation::new("hop-lost");
    all.press_the_button();
    all.live(10 * 60);
    all.ether.cut(SNOW, true);
    all.live(4 * 60);
    all.ether.cut(HOME, true);
    all.live(14 * 60);
    assert!(all.cat.app.in_menu());
}

/// Необязательные кадры для документации — из штатного рендера. Без явного каталога тест не пишет файлы.
pub(super) fn camera() -> Option<impl Fn(&mut Player, &str)> {
    let folder = std::env::var_os("MUR_HOP_SHOTS")?;
    Some(move |cat: &mut Player, label: &str| {
        let dots = cat.scene().shot();
        let (w, h) = cat.scene().shape.size;
        let mut data = [w as u32, h as u32].map(u32::to_le_bytes).concat();
        let colors = dots
            .iter()
            .flat_map(|dot| dot.to_be_bytes().into_iter().skip(1));
        data.extend(colors);
        let path = std::path::Path::new(&folder).join(format!("{label}.rgb"));
        fs::write(path, data).unwrap();
    })
}

#[test]
fn frames_of_the_mail() {
    let Some(save) = camera() else {
        return;
    };
    let mut space = sister("kosmosklon", "Космосклон", Biome::Snow, SNOW);
    space.trade = Trade {
        keeper: "Иней".into(),
        asks: vec![(Item::EMBER, 4), (Item::LAMP, 5)],
        gives: vec![(Item::COAL, 30)],
    };
    let mut yard = sister("clockwork_yard", "Заводной двор", Biome::Mountains, 30);
    yard.trade = Trade {
        keeper: "Винтик".into(),
        asks: vec![(Item::PLATE, 14)],
        gives: Vec::new(),
    };
    // Площадка с сундуком у порта. Заказы на доске уже есть, один — от «Космосклона».
    let mut world = found(&free(MURGRAD), "Мурград");
    world.uid = 5;
    world.sisters = vec![space.clone()];
    world.clock.time = 0.3;
    let dock = world.voyage.rocket.as_ref().unwrap().cell;
    let mut place = |kind, from: i32| {
        let columns = (from..from + 40).map(|away| dock.x + away);
        let mut cells = columns.flat_map(|x| (dock.y - 9..dock.y + 9).map(move |y| Cell { x, y }));
        let mut fits = |cell: Cell| {
            let under = Tile(world.cells.tile(cell.x, cell.y + 1));
            world.catalog.tile(under).solid && world.build(kind, cell).is_ok()
        };
        cells.find(|&cell| fits(cell)).unwrap()
    };
    let pad = place(Machine::Mail, 6);
    place(Machine::Chest, pad.x - dock.x + 3);
    for _ in 0..60 {
        world.step();
    }
    world.uid = 0;
    let mut world = served(world);
    world.spawn = mur_glitch_core::body::center((pad.x - 1, pad.y)).offset(0., -4.);
    let mut all = Constellation::at("hop-mail", world);
    all.home.host.cross(Crossing::Worlds(vec![yard, space]));
    all.live(120);
    // О каждом заказе площадка рассказывает по нажатию, о дальнем — в последнюю очередь.
    for _ in 0..3 {
        all.tap(Action::Use);
        all.live(30);
    }
    save(&mut all.cat, "mail-pad");
    all.cat.scene().shelf = Shelf::World;
    all.cat.scene().open_journal();
    all.live(20);
    save(&mut all.cat, "mail-journal");
}

#[test]
fn frames_of_a_flight() {
    let Some(save) = camera() else {
        return;
    };
    let mut asleep = sister("rubber_forest", "Резиновый лес", Biome::Mushroom, 31);
    asleep.rests = Some(mur_glitch_core::world::Shut::Asleep);
    let worlds = vec![
        sister("clockwork_yard", "Заводной двор", Biome::Mountains, 30),
        sister("kosmosklon", "Космосклон", Biome::Snow, SNOW),
        asleep,
    ];
    for (label, home) in [("ticket", MURGRAD.to_owned()), ("free", free(MURGRAD))] {
        let home = served(found(&home, "Мурград"));
        let mut all = Constellation::at(&format!("hop-shot-{label}"), home);
        all.home.host.cross(Crossing::Worlds(worlds.clone()));
        all.live(60);
        save(&mut all.cat, &format!("{label}-port"));
        all.cat.scene().open_board();
        all.live(20);
        save(&mut all.cat, &format!("{label}-board"));
        for turn in 0..2 {
            let to = all.cat.scene().world.turn_course(1).unwrap();
            all.cat.scene().ask(Command::SetCourse(to));
            all.live(20);
            save(&mut all.cat, &format!("{label}-course-{turn}"));
        }
        let to = all.cat.scene().world.turn_course(1).unwrap();
        all.cat.scene().ask(Command::SetCourse(to));
        all.live(20);
        let to = all.cat.scene().world.turn_course(1).unwrap();
        all.cat.scene().ask(Command::SetCourse(to));
        all.live(300);
        save(&mut all.cat, &format!("{label}-board-late"));
        all.cat.scene().phone = true;
        save(&mut all.cat, &format!("{label}-board-phone"));
        all.cat.scene().phone = false;
        all.cat.press(Action::Close);
        all.live(10);
        if label == "ticket" {
            continue;
        }
        all.load_the_hold(1);
        save(&mut all.cat, "hold-one");
        all.load_the_hold(3);
        all.live(30);
        save(&mut all.cat, "hold");
        all.press_the_button();
        all.live(5 * 60);
        save(&mut all.cat, "cabin");
        all.live(8 * 60 + 10);
        save(&mut all.cat, "stars");
        for shot in 0..8 {
            all.live(20);
            save(&mut all.cat, &format!("landing-{shot}"));
        }
        all.live(240);
        save(&mut all.cat, "there");
        all.enter_the_cabin();
        all.walk_to(Fixture::Hold, Action::Left);
        save(&mut all.cat, "hold-there");
    }
}
