//! Главы «Первого рейса» глазами игрока: как их проходят, за что дают звёзды, что помнит путевой журнал и как в
//! главе играют вдвоём. Покадрово главы сверяет examples/verify_campaign.rs, рисунки — verify_flight_art.rs.
use mur_glitch_core::{
    body::{cell_of, center},
    campaign::{
        props::{self, Prop, Style},
        Cargo, Chapter, Device, Dial, Station,
    },
    canvas::Canvas,
    catalog::{Item, Tile},
    godot::ConfigFile,
    hero::Keys,
    inventory::Stack,
    math::Vec2,
    profile::Profile,
    skills::Skills,
    terrain::{Biome, Lands},
    world::{
        save::{decode, encode},
        Command, Deed, GameWorld, Guest, Input, Mission, Outcome, Player, Purse, Reply, Sower,
        Stop, Work, STEP,
    },
    worldgen::Cell,
};
use std::collections::{BTreeSet, VecDeque};

mod letters;
mod mine;
mod newbie;

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};
const FRIEND: i64 = 77;
/// Бабушка, Рыжик и Уголёк среди жителей Мурграда.
const ELDER: usize = 0;
const SMITH: usize = 1;
const SCOUT: usize = 2;

/// Какие кнопки доведут прибор до дела: самая короткая дорога от того, что на нём сейчас.
fn solution(device: Device, from: Dial) -> Vec<usize> {
    let mut seen = BTreeSet::from([format!("{:?}", from.hands)]);
    let mut ways = VecDeque::from([(from, Vec::new())]);
    while let Some((dial, way)) = ways.pop_front() {
        for button in 0..device.options().len() {
            let (mut next, mut way) = (dial.clone(), way.clone());
            way.push(button);
            if next.press(device, button) {
                return way;
            }
            if seen.insert(format!("{:?}", next.hands)) {
                ways.push_back((next, way));
            }
        }
    }
    panic!("прибор {device:?} не решается");
}

/// Глава и всё, что в ней успели сказать.
struct Flight {
    world: GameWorld,
    said: Vec<String>,
}

impl Flight {
    fn begin(chapter: Chapter) -> Self {
        Self::of(GameWorld::begin_chapter(
            chapter,
            PLAYER,
            Cargo::Bridge,
            false,
        ))
    }

    fn of(mut world: GameWorld) -> Self {
        world.purse.fish = Some(0);
        let said = std::mem::take(&mut world.said);
        Self { world, said }
    }

    fn mission(&self) -> &Mission {
        self.world.mission.as_ref().expect("идёт глава")
    }

    fn mission_mut(&mut self) -> &mut Mission {
        self.world.mission.as_mut().expect("идёт глава")
    }

    fn live(&mut self, seconds: f64) {
        for _ in 0..(seconds / STEP).ceil() as usize {
            self.world.play(Input::default());
            self.said.append(&mut self.world.said);
        }
    }

    /// Прийти к остановке. Сани в пути — рядом.
    fn come(&mut self, stop: Stop) {
        let at = self.world.stop_place(stop).expect("остановка есть");
        self.world.hero.teleport(at.offset(0., -3.));
        if self.mission().chapter == Chapter::Cargo {
            if let Some(sled) = self.mission_mut().party.first_mut() {
                *sled = at;
            }
        }
        self.live(STEP);
    }

    /// Нажать кнопку прибора. `true` — дело сделано.
    fn push(&mut self, stop: Stop, button: usize) -> bool {
        let mission = self.mission();
        let command = Command::Operate {
            stop,
            button,
            version: mission.version(stop),
            stage: mission.stage,
        };
        let done = self.world.fulfil(command) == Outcome::Is(true);
        self.said.append(&mut self.world.said);
        done
    }

    /// Сделать дело на станции.
    fn visit(&mut self, station: Station) {
        let stop = Stop::Station(station);
        self.come(stop);
        let mission = self.mission();
        let dial = mission.dial(stop).cloned().unwrap_or_default();
        let way = solution(mission.device(stop), dial);
        let (last, before) = way.split_last().unwrap();
        for &button in before {
            assert!(!self.push(stop, button), "{station:?}");
        }
        assert!(self.push(stop, *last), "{station:?}");
        self.live(0.3);
    }

    /// Станции, где ещё есть дело. Выбранный ящик тоже открыт: его можно поменять.
    fn open(&self) -> Vec<Station> {
        let mission = self.mission();
        let spots = mission.chapter.book().spots.iter();
        let stations = spots.map(|spot| spot.station);
        let waits = |&station: &Station| mission.is_open(station) && !mission.has(station);
        stations.filter(waits).collect()
    }

    /// Пройти главу до конца. Лучи, дорогу домой и полёт сверяет verify_campaign, здесь они делаются сами.
    fn pass(&mut self) {
        while self.mission().is_running() {
            let station = *self.open().first().expect("в главе есть что делать");
            match station {
                Station::Eaves | Station::Workshop | Station::Receive => {
                    self.mission_mut().found.push(station);
                }
                Station::Forge => {
                    let mirror = Stack::new(Item::MIRROR, 1);
                    self.world.bag.add(&self.world.catalog, mirror);
                }
                Station::Home => {
                    let home = self.mission().place(station).unwrap();
                    self.mission_mut().party.fill(home);
                }
                station => self.visit(station),
            }
            self.live(0.3);
        }
    }

    /// Из столбца этой клетки держать в одну сторону и прыгать, пока не выйдет. Стоит котик сначала на самой клетке.
    /// Сколько клеток прошёл и насколько близко подошёл к цели.
    fn run(&mut self, floor: Cell, side: i32, goal: Vec2) -> (f64, f64) {
        let world = &mut self.world;
        let from = Vec2::new(
            f64::from(floor.x) * 16. + 8.,
            f64::from(floor.y) * 16. - 14.,
        );
        world.hero.teleport(from);
        let (mut far, mut near) = (0_f64, f64::MAX);
        for step in 0..900 {
            let keys = Keys {
                right: side > 0,
                left: side < 0,
                jump: step % 40 < 24,
                ..Keys::default()
            };
            world.play(Input {
                keys,
                ..Input::default()
            });
            let here = world.hero.position;
            far = far.max((here.x() - from.x()) * f64::from(side) / 16.);
            near = near.min(here.distance_to(goal) / 16.);
        }
        (far, near)
    }

    fn stars(&self) -> usize {
        let marks = self.world.star_marks();
        marks.into_iter().filter(|&mark| mark).count()
    }
}

fn guest(nick: &str) -> Guest {
    Guest {
        uid: FRIEND,
        player: PLAYER,
        purse: Purse {
            fish: Some(100),
            ..Purse::default()
        },
        book: Lands::default(),
        album: Lands::default(),
        laurels: [2, 0, 0, 0, 0, 0],
        sower: Sower {
            nick: nick.into(),
            ..Sower::default()
        },
        look: None,
        sewn: Default::default(),
        word: None,
        greets: Default::default(),
    }
}

#[test]
fn four_chapters_are_passed_station_by_station() {
    for chapter in [
        Chapter::Postcard,
        Chapter::Radio,
        Chapter::Cargo,
        Chapter::Snow,
    ] {
        let mut flight = Flight::begin(chapter);
        flight.pass();
        let episodes = chapter.book().episodes;
        assert_eq!(flight.mission().stage, episodes.len(), "{chapter:?}");
        // Рассказчик открыл каждый этап и сказал, чем кончилось каждое дело.
        for episode in episodes {
            assert!(flight.said.iter().any(|line| line == episode.line));
        }
        assert_eq!(flight.stars(), 3, "{chapter:?}");
        assert_eq!(flight.world.purse.fish, Some(15));
        assert!(flight.world.tasks().is_empty());
    }
}

#[test]
fn stars_pay_once_and_only_for_the_better_result() {
    // Прошлый результат — одна звезда. Котик один раз отдыхал, поэтому теперь их две.
    let mut flight = Flight::begin(Chapter::Postcard);
    flight.world.laurels[0] = 1;
    flight.world.deaths = 1;
    flight.pass();
    assert_eq!(flight.world.star_marks(), [true, false, true]);
    assert_eq!(
        (flight.world.laurels[0], flight.world.purse.fish),
        (2, Some(5))
    );

    // Долго шли и отдыхали: звезда одна, а рекорд остаётся прежним.
    let mut flight = Flight::begin(Chapter::Postcard);
    flight.world.laurels[0] = 3;
    flight.world.deaths = 2;
    flight.world.clock.seconds += flight.mission().par() + 1.;
    flight.pass();
    assert_eq!(flight.world.star_marks(), [true, false, false]);
    assert_eq!(
        (flight.world.laurels[0], flight.world.purse.fish),
        (3, Some(0))
    );
}

#[test]
fn the_journal_brings_the_chapter_back_where_it_was_left() {
    let mut flight = Flight::begin(Chapter::Cargo);
    while flight.mission().stage < 2 {
        let station = flight.open()[0];
        flight.visit(station);
    }
    flight.world.deaths = 1;
    flight.live(1.);
    // На пульте уже что-то набрано, но дело ещё не сделано.
    let station = flight.open()[0];
    let stop = Stop::Station(station);
    flight.come(stop);
    let before = flight.mission().clone();
    let bag = flight.world.bag.slots.clone();

    let file = encode(&flight.world.save());
    let world = GameWorld::open(decode(&file).unwrap(), PLAYER).unwrap();
    let mut flight = Flight::of(world);
    let after = flight.mission();
    assert_eq!(after.chapter, Chapter::Cargo);
    assert_eq!((after.stage, &after.found), (before.stage, &before.found));
    assert_eq!((after.cargo, after.braked), (before.cargo, before.braked));
    assert_eq!(after.party.len(), 1);
    assert_eq!(flight.world.bag.slots, bag);
    assert!(flight
        .said
        .iter()
        .any(|line| line.starts_with("Продолжаем")));
    flight.pass();
    assert_eq!(flight.world.star_marks(), [true, false, true]);
}

#[test]
fn a_dial_answers_only_to_the_cat_who_sees_it() {
    let mut flight = Flight::begin(Chapter::Postcard);
    let stop = Stop::Station(Station::Table);
    let button = 0;
    let old = Command::Operate {
        stop,
        button,
        version: 0,
        stage: 0,
    };
    // Издалека не достать, а станция, чей черёд не пришёл, закрыта.
    let camp = flight.world.stop_place(stop).unwrap();
    flight.world.hero.teleport(camp.offset(200., -3.));
    assert_eq!(flight.world.fulfil(old.clone()), Outcome::Is(false));
    assert!(!flight.mission().is_open(Station::Puddle));
    flight.come(stop);
    assert_eq!(flight.world.fulfil(old.clone()), Outcome::Is(true));
    assert!(flight.mission().has(Station::Table));
    assert_eq!(flight.world.fulfil(old), Outcome::Is(false));

    // Пока команда шла, друг успел нажать первым.
    flight.visit(Station::Shutter);
    let stop = Stop::Station(Station::Puddle);
    flight.come(stop);
    let late = Command::Operate {
        stop,
        button,
        version: flight.mission().version(stop),
        stage: 0,
    };
    assert!(!flight.push(stop, 1));
    let dial = flight.mission().dial(stop).cloned();
    assert_eq!(flight.world.fulfil(late), Outcome::Is(false));
    assert_eq!(flight.mission().dial(stop), dial.as_ref());
}

#[test]
fn the_key_opens_the_station_and_the_card_leads_to_it() {
    let mut flight = Flight::begin(Chapter::Postcard);
    let stop = Stop::Station(Station::Table);
    let card = flight.world.now(false).expect("глава ведёт");
    assert_eq!(card.text, "Поговори с Бабушкой Мурлыкой");
    assert_eq!(card.at, flight.world.stop_place(stop));
    flight.come(stop);
    let (x, y) = cell_of(flight.world.stop_place(stop).unwrap());
    let target = flight
        .world
        .target(Cell { x, y })
        .expect("у станции есть дело");
    assert_eq!(target.deed, Deed::Operate(stop));
    flight.world.play(Input {
        touch: true,
        ..Input::default()
    });
    assert_eq!(flight.world.reply, Some(Reply::Station(stop)));

    // Подсказка идёт за делами, а в конце зовёт дальше.
    flight.visit(Station::Table);
    let card = flight.world.now(false).unwrap();
    assert_eq!(card.text, "Закрой ставню кузницы");
    flight.pass();
    let card = flight.world.now(false).unwrap();
    assert_eq!(card.text, "Дальше — глава 2");
}

#[test]
fn villagers_wait_at_their_stations_and_the_scout_is_away() {
    let flight = Flight::begin(Chapter::Postcard);
    let table = flight.mission().place(Station::Table).unwrap();
    let elder = &flight.world.villagers[ELDER];
    assert!(
        elder.body.at.distance_to(table) < 16.,
        "{:?}",
        elder.body.at
    );
    assert!(!elder.is_gone);
    assert!(flight.world.villagers[SCOUT].is_gone);
    // В обычной игре Уголёк дома.
    let world = GameWorld::new(31337, Biome::Meadow, PLAYER);
    assert!(!world.villagers[SCOUT].is_gone);
    assert!(!world.is_story());
}

/// У каждой станции своя вещь, и по ней видно, о чём говорит карточка. Одинаковы только трубы, в которые смотрят вдаль.
#[test]
fn every_station_has_a_thing_of_its_own() {
    use Station::{Creek, East, Reply, Ridge, Roof, Scope, Stair, West};
    let is_lookout = |station| {
        let known = [Creek, East, Reply, Ridge, Roof, Scope, Stair, West];
        known.contains(&station)
    };
    for chapter in Chapter::ALL {
        let mut known: Vec<(Station, Canvas)> = Vec::new();
        for spot in chapter.book().spots {
            let station = spot.station;
            // Дела под открытым небом и дворы с зеркалами видно и без вещи.
            let is_yard = chapter == Chapter::Radio && spot.device.is_ray();
            let is_bare = matches!(
                spot.device,
                Device::Arcs | Device::Fuel | Device::Land | Device::Defend | Device::Escort
            );
            if is_yard || is_bare || is_lookout(station) {
                continue;
            }
            let mut canvas = Canvas::default();
            let prop = Prop {
                chapter,
                station,
                device: spot.device,
                found: &[],
                age: 0.1,
            };
            prop.draw(&mut canvas, Style::Ours);
            let twin = known
                .iter()
                .find(|(_, other)| !canvas.list.is_empty() && other.list == canvas.list);
            assert!(
                twin.is_none(),
                "{station:?} и {:?}",
                twin.map(|twin| twin.0)
            );
            known.push((station, canvas));
        }
    }
}

/// На карточке и на стрелке нарисовано само дело, а не один фонарь на всю кампанию.
#[test]
fn the_card_shows_what_the_deed_is_about() {
    for chapter in Chapter::ALL {
        let mut flight = Flight::begin(chapter);
        let mut seen = BTreeSet::new();
        for (stage, episode) in chapter.book().episodes.iter().enumerate() {
            for (i, task) in episode.tasks.iter().enumerate() {
                let mission = flight.mission_mut();
                mission.stage = stage;
                mission.found = episode.tasks[..i].iter().map(|task| task[0]).collect();
                let card = flight.world.now(true).expect("глава ведёт");
                let is_lamp = card.letter.is_none() && card.icon == Item::LAMP;
                assert!(!is_lamp || task[0] == Station::Ryzh, "{task:?}");
                seen.insert((card.letter.is_some(), card.icon.0));
            }
        }
        assert!(seen.len() >= 4, "{chapter:?}: {seen:?}");
    }
}

/// Печка загудела — и все трое бегут к ней греть лапы.
#[test]
fn the_three_cats_run_to_the_warm_stove() {
    use Station::{Cross1, Cross2, Ember, Home, Stove};
    let mut flight = Flight::begin(Chapter::Snow);
    let mission = flight.mission_mut();
    (mission.stage, mission.found) = (2, vec![Cross1, Cross2, Ember, Home]);
    let [home, stove] = [Home, Stove].map(|station| mission.place(station).unwrap());
    mission.party = vec![home; 3];
    flight.live(1.);
    assert!(flight.mission().party.iter().all(|&at| at == home));
    flight.visit(Stove);
    flight.live(3.);
    let party = flight.mission().party.iter();
    let places: Vec<f64> = party.map(|at| at.x() - stove.x()).collect();
    assert_eq!(places, props::WARM);
}

/// Рыжик рассказал о лампах и ушёл к себе: второго такого же у почты не остаётся.
#[test]
fn a_villager_who_went_home_leaves_no_double() {
    let doubles = |flight: &Flight| {
        let cats = props::draw(&mut Canvas::default(), &flight.world, 0., Style::Ours);
        cats.iter().any(|cat| cat.station == Station::Ryzh)
    };
    let mut flight = Flight::begin(Chapter::Radio);
    assert!(!doubles(&flight), "у почты стоит сам Рыжик");
    flight.visit(Station::Ryzh);
    flight.world.villagers[SMITH].body.at.x += 300.;
    assert!(!doubles(&flight), "Рыжик уже в другом месте");
}

/// Новичок не спешит: пока лампа не зажглась, горелка её двора горит. А если он её выключил, карточка просит
/// включить: без луча зеркала не настроить.
#[test]
fn a_mail_burner_waits_for_its_lamp() {
    let mut flight = Flight::begin(Chapter::Radio);
    flight.visit(Station::Ryzh);
    flight.visit(Station::Probe);
    let (x, y) = cell_of(flight.mission().place(Station::Workshop).unwrap());
    let cell = Cell { x: x - 3, y };
    let burner = flight.world.building_at(cell).expect("горелка двора");
    // Угля, который в неё положили сначала, хватает на три минуты.
    flight.live(200.);
    let work = &flight.world.buildings[burner].work;
    assert!(matches!(work, Work::Burner(burner) if burner.left > 0.));
    flight.come(Stop::Station(Station::Workshop));
    let hint = flight.world.story_hint();
    assert!(hint.starts_with("Щёлкни по зеркалу"), "{hint}");

    flight.world.bag.selected = 9;
    flight.world.hero.teleport(center((cell.x, cell.y)));
    flight.world.play(Input {
        touch: true,
        ..Input::default()
    });
    assert_eq!(flight.world.reply, Some(Reply::Switched(cell)));
    let hint = flight.world.story_hint();
    assert_eq!(hint, "Горелка выключена. Подойди к ней и нажми E.");
}

/// Открытку взяли на островке, и к телескопу по лиане больше не зовут. А если её читали внизу, в кладовой, лезть
/// ещё предстоит.
#[test]
fn the_telescope_is_near_for_the_cat_on_its_island() {
    let mut flight = Flight::begin(Chapter::Postcard);
    let mission = flight.mission_mut();
    (mission.stage, mission.found) = (3, vec![Station::Vine, Station::Card]);
    let [card, scope] =
        [Station::Card, Station::Scope].map(|station| mission.place(station).unwrap());
    let ground = flight.world.land.surface[cell_of(scope).0 as usize];
    let below = Vec2::new(scope.x(), f64::from(ground) * 16. - 14.);
    for (at, words) in [
        (card, "Телескоп рядом"),
        (below, "Телескоп стоит на островке в небе"),
    ] {
        flight.world.hero.teleport(at);
        let hint = flight.world.story_hint();
        assert!(hint.starts_with(words), "{hint}");
    }
}

/// Лезут к нему по лиане: снизу стрелка ведёт к ней, у самой лианы — вверх, а на островке — к телескопу.
#[test]
fn the_arrow_to_the_telescope_goes_by_the_liana() {
    let mut flight = Flight::begin(Chapter::Postcard);
    let mission = flight.mission_mut();
    (mission.stage, mission.found) = (3, vec![Station::Vine, Station::Card]);
    let scope = mission.place(Station::Scope).unwrap();
    let way = |flight: &mut Flight, at: Vec2| {
        flight.world.hero.teleport(at);
        flight.world.now(true).unwrap().at.unwrap()
    };
    let spawn = flight.world.spawn;
    let foot = way(&mut flight, spawn);
    let (x, y) = cell_of(foot);
    let mut lianas = flight.world.land.lianas.iter();
    let liana = lianas.find(|liana| liana.top.x == x);
    let bottom = liana.map(|liana| liana.top.y + liana.len - 1);
    assert_eq!(bottom, Some(y), "внизу стрелка ведёт к концу лианы");
    let top = way(&mut flight, foot);
    assert!(top.x() == foot.x() && top.y() < foot.y() - 100.);
    assert_eq!(way(&mut flight, scope), scope);
}

/// На телефоне карточка сама даёт нужную вещь: рецепт зеркала, потом само зеркало, а у котолёта — стену.
#[test]
fn the_card_hands_over_what_the_task_needs() {
    let card = |flight: &mut Flight| {
        let card = flight.world.now(true).unwrap();
        (card.make, card.paw, card.at.is_some())
    };
    let give = |flight: &mut Flight, item: Item, count: u32| {
        let world = &mut flight.world;
        assert!(world
            .bag
            .add(&world.catalog, Stack::new(item, count))
            .is_empty());
    };
    let mut flight = Flight::begin(Chapter::Radio);
    let mission = flight.mission_mut();
    mission.found = vec![
        Station::Ryzh,
        Station::Probe,
        Station::Eaves,
        Station::Glass,
    ];
    mission.stage = 1;
    // Меди с собой нет: сначала к сундуку почты.
    let known = [
        Item::COPPER_ORE,
        Item::COPPER_INGOT,
        Item::MIRROR,
        Item::GLASS,
    ];
    for item in known {
        let count = flight.world.bag.count_of(item);
        flight.world.bag.remove(item, count);
    }
    assert_eq!(card(&mut flight), (None, None, true));
    give(&mut flight, Item::GLASS, 1);
    give(&mut flight, Item::COPPER_ORE, 4);
    assert_eq!(card(&mut flight), (Some(Item::COPPER_INGOT), None, false));
    give(&mut flight, Item::COPPER_INGOT, 2);
    assert_eq!(card(&mut flight), (Some(Item::MIRROR), None, false));
    give(&mut flight, Item::MIRROR, 1);
    flight.live(0.3);
    assert!(flight.mission().has(Station::Forge));
    assert_eq!(card(&mut flight), (None, Some(Item::MIRROR), true));

    let mut flight = Flight::begin(Chapter::Launch);
    flight.mission_mut().stage = 1;
    give(&mut flight, Item::STEEL_WALL, 2);
    assert_eq!(card(&mut flight).1, Some(Item::STEEL_WALL));
}

/// Горелку у ядра котик заправляет сам, и как раз тем, чего ждёт дуга. А рубильник там слушается и занятой лапы.
#[test]
fn a_burner_of_the_core_takes_the_fuel_of_the_next_arc() {
    let mut flight = Flight::begin(Chapter::Launch);
    flight.mission_mut().stage = 2;
    let core = flight.world.rainbow.cell.unwrap();
    let burners = [(-4, 0), (6, 0)].map(|(right, down)| Cell {
        x: core.x + right,
        y: core.y + down,
    });
    let bag = &mut flight.world.bag;
    bag.slots.fill(Stack::EMPTY);
    let stacks = [
        (Item::STEEL_WALL, 5),
        (Item::COAL, 9),
        (Item::COPPER_ORE, 9),
    ];
    for (slot, (item, count)) in bag.slots.iter_mut().zip(stacks) {
        *slot = Stack::new(item, count);
    }
    bag.selected = 0;
    let touch = |flight: &mut Flight, cell: Cell| {
        flight.world.hero.teleport(center((cell.x, cell.y)));
        flight.world.play(Input {
            touch: true,
            ..Input::default()
        });
        let reply = flight.world.reply.take();
        flight.world.play(Input::default());
        reply
    };
    let [red, green] = burners;
    assert_eq!(touch(&mut flight, red), Some(Reply::Loaded(red)));
    assert_eq!(flight.world.bag.count_of(Item::COAL), 0);
    for _ in 0..2 {
        assert_eq!(touch(&mut flight, red), Some(Reply::Switched(red)));
    }
    // Красная дуга зажглась. Зелёной нужна медь.
    flight.world.rainbow.arcs = 1;
    assert_eq!(flight.world.now(true).unwrap().paw, Some(Item::COPPER_ORE));
    assert_eq!(touch(&mut flight, green), Some(Reply::Loaded(green)));
    assert_eq!(flight.world.bag.count_of(Item::COPPER_ORE), 0);
}

/// Сани идут следом за котиком, и E у метки достаёт раньше, чем они подъедут.
#[test]
fn a_sled_beside_the_cat_is_loaded() {
    let mut flight = Flight::begin(Chapter::Cargo);
    let stop = loop {
        let station = flight.open()[0];
        let stop = Stop::Station(station);
        if flight.mission().device(stop) == Device::Load {
            break stop;
        }
        flight.visit(station);
    };
    let at = flight.world.stop_place(stop).unwrap();
    flight.world.hero.teleport(at.offset(0., -3.));
    for (away, is_loaded) in [(90., false), (60., true)] {
        flight.mission_mut().party[0] = at.offset(away, 0.);
        assert_eq!(flight.push(stop, 0), is_loaded, "{away}");
    }
}

/// На лагерь встала стартовая площадка. Терминалов под ней не видно, и E о них молчит.
#[test]
fn the_launch_pad_leaves_no_terminal_of_the_camp() {
    let world = &mut Flight::begin(Chapter::Launch).world;
    let mut covered = 0;
    for terminal in world.land.terminals.clone() {
        let cell @ Cell { x, y } = terminal.cell;
        if world.space().tile(x, y) == Tile::TERMINAL {
            continue;
        }
        covered += 1;
        world.hero.teleport(center((x, y)));
        let target = world.target(cell);
        assert!(target.is_none_or(|target| target.deed != Deed::Read));
    }
    assert!(covered > 0);
}

/// Сундук лагеря стоит в четвёртой главе у самой дверцы котолёта. Пока глава в котолёт не зовёт, E открывает сундук, а
/// с полным баком — дверцу. И второй ночи с тенями бак не ждёт.
#[test]
fn a_fueled_rocket_opens_its_hatch_and_not_the_chest_beside_it() {
    let mut flight = Flight::begin(Chapter::Launch);
    let rocket = flight.world.voyage.rocket.as_ref().expect("котолёт").cell;
    let deeds = |flight: &mut Flight| {
        [-34., 0., 34.].map(|aside| {
            let at = center((rocket.x, rocket.y)).offset(aside, -4.);
            flight.world.hero.teleport(at);
            flight.world.target(rocket).map(|target| target.deed)
        })
    };
    assert_eq!(deeds(&mut flight)[1], Some(Deed::Open));
    flight.mission_mut().stage = 3;
    flight.world.voyage.rocket.as_mut().expect("котолёт").fuel = 1.;
    flight.world.clock.time = 0.3;
    flight.live(200.);
    assert!((flight.world.clock.time - 0.32).abs() < 0.01);
    assert_eq!(deeds(&mut flight), [Some(Deed::Enter); 3]);
}

#[test]
fn the_sun_waits_and_nothing_else_calls() {
    let mut flight = Flight::begin(Chapter::Postcard);
    let morning = flight.world.clock.time;
    flight.live(20.);
    assert!((flight.world.clock.time - morning).abs() < 0.01);
    assert!(!flight.world.has_gifts() && !flight.world.has_fair());
    assert_eq!(flight.world.away_promise(), "");
}

#[test]
fn a_wall_and_a_shade_teach_to_defend_the_rocket() {
    let mut flight = Flight::begin(Chapter::Launch);
    while flight.mission().stage == 0 {
        let station = flight.open()[0];
        flight.visit(station);
    }
    assert!(!flight.mission().has(Station::Defend));
    let rocket = flight.world.voyage.rocket.as_ref().unwrap().cell;
    // Стена у котолёта — и защита готова.
    let Cell { x, y } = rocket;
    let free = |x: &i32| flight.world.space().tile(*x, y - 2) == Tile::AIR;
    let column = (x - 12..x - 4).find(free).unwrap();
    flight.world.set_tile(column, y - 2, Tile::STEEL_WALL.0);
    flight.live(0.3);
    assert!(flight.mission().has(Station::Defend));

    // Пробную тень зовут сами. Она приходит, о ней предупреждают, и за полминуты она уходит.
    flight.visit(Station::Trial);
    assert_eq!(flight.world.phantoms.len(), 1);
    let warning = flight.mission().warning.as_ref().expect("плашка");
    assert!(warning.is_shown());
    assert!(!flight.mission().has(Station::Trial));
    flight.world.hero.position = flight.world.spawn.offset(0., -400.);
    flight.world.phantoms.clear();
    flight.live(0.3);
    assert!(flight.mission().has(Station::Trial));
    assert!(flight
        .said
        .iter()
        .any(|line| line.contains("Защита держит")));
}

#[test]
fn a_friend_works_at_another_station_and_gets_own_stars() {
    let mut flight = Flight::begin(Chapter::Postcard);
    flight.world.uid = 1;
    assert_eq!(flight.world.join(guest("Пушок")), 1);
    let as_friend = |flight: &mut Flight, act: &dyn Fn(&mut Flight)| {
        flight.world.pass_turn(1);
        act(flight);
        flight.world.share_turn();
    };
    let lamps = |flight: &mut Flight| {
        assert_eq!(flight.world.bag.count_of(Item::LAMP), 3);
        assert_eq!(flight.world.bag.count_of(Item::STONE), 16);
    };
    lamps(&mut flight);
    as_friend(&mut flight, &lamps);

    // Хозяин у стола, друг у ставни: глава одна на двоих.
    let press = |flight: &mut Flight, station: Station| {
        let stop = Stop::Station(station);
        let at = flight.world.stop_place(stop).unwrap();
        flight.world.hero.teleport(at.offset(0., -3.));
        let device = flight.mission().device(stop);
        let way = solution(device, Dial::default());
        assert!(way.into_iter().any(|button| flight.push(stop, button)));
    };
    press(&mut flight, Station::Table);
    as_friend(&mut flight, &|flight| press(flight, Station::Shutter));
    assert!(flight.mission().has(Station::Table) && flight.mission().has(Station::Shutter));

    // Друг один раз отдыхал. Две звезды у него уже были, поэтому рыбок не прибавилось.
    as_friend(&mut flight, &|flight| flight.world.deaths = 1);
    flight.pass();
    assert_eq!(
        (flight.world.laurels[0], flight.world.purse.fish),
        (3, Some(15))
    );
    as_friend(&mut flight, &|flight| {
        assert_eq!(flight.stars(), 2);
        let paid = (flight.world.laurels[0], flight.world.purse.fish);
        assert_eq!(paid, (2, Some(100)));
    });
}

#[test]
fn the_profile_opens_chapters_one_by_one() {
    let read = |text: &str| Profile::read(&ConfigFile::parse(text.as_bytes()).unwrap());
    let mut profile = read("");
    assert_eq!(profile.next_chapter(), Some(Chapter::Postcard));
    assert_eq!((profile.laurels(), profile.cargo), ([0; 6], Cargo::Bridge));
    profile.pass(Chapter::Postcard, 2);
    profile.pass(Chapter::Postcard, 1);
    assert_eq!(profile.laurels(), [2, 0, 0, 0, 0, 0]);
    assert_eq!(profile.next_chapter(), Some(Chapter::Radio));
    assert!(!Chapter::Cargo.is_open(&profile.campaign_done));

    // В игре на Godot прошли больше и лучше. Сложенные вместе, результаты только растут.
    let other = read(
        "[campaign]\ndone=PackedStringArray(\"postcard\", \"post_radio\")\nstars={\"postcard\": 3, \
         \"post_radio\": 1}\n[post_route]\ncargo=\"light\"\n",
    );
    assert_eq!(other.cargo, Cargo::Light);
    profile.add_chapters(&other);
    assert_eq!(profile.laurels(), [3, 1, 0, 0, 0, 0]);
    assert_eq!(profile.campaign_done, ["postcard", "post_radio"]);
    assert_eq!(profile.next_chapter(), Some(Chapter::Cargo));
    for chapter in Chapter::ALL {
        profile.pass(chapter, 0);
    }
    assert_eq!(profile.next_chapter(), None);
    assert!(profile.has_passed(Chapter::Snow));
}

/// Оступился — и из ямы на дороге выбираются в обе стороны, шагом и прыжком.
#[test]
fn a_pit_on_the_road_lets_the_cat_out() {
    for chapter in [Chapter::Cargo, Chapter::Snow] {
        for pit in 0..2 {
            for side in [-1, 1] {
                let mut flight = Flight::begin(chapter);
                let x = flight.mission().pits()[pit];
                let top = i32::from(flight.world.land.surface[x as usize]);
                let mut rows = (top..top + 6).rev();
                let is_open = |&y: &i32| !flight.world.space().def(x, y).solid;
                let y = rows.find(is_open).expect("яма") + 1;
                let (far, _) = flight.run(Cell { x, y }, side, Vec2::default());
                assert!(far >= 4., "{chapter:?}, яма {pit}, {side}: {far:.1}");
            }
        }
    }
}

/// Переход достроили, пока друг сидел в яме. Он стоит на досках, а не под ними.
#[test]
fn a_road_over_the_pit_lifts_the_cat_who_fell_into_it() {
    for (chapter, stations) in [
        (Chapter::Cargo, &[Station::Bridge][..]),
        (Chapter::Snow, &[Station::Cross1, Station::Cross2]),
    ] {
        for cargo in [Cargo::Bridge, Cargo::Light] {
            let world = GameWorld::begin_chapter(chapter, PLAYER, cargo, false);
            let mut flight = Flight::of(world);
            flight.world.uid = 1;
            assert_eq!(flight.world.join(guest("Пушок")), 1);
            while !flight.mission().is_open(stations[0]) {
                let station = flight.open()[0];
                flight.visit(station);
            }
            let pits = flight.mission().pits();
            for (&station, x) in stations.iter().zip(pits) {
                let top = i32::from(flight.world.land.surface[x as usize]);
                let is_open = |&y: &i32| !flight.world.space().def(x, y).solid;
                let bottom = (top..top + 6).rev().find(is_open).expect("яма");
                flight.world.pass_turn(1);
                flight
                    .world
                    .hero
                    .teleport(center((x, bottom)).offset(0., -3.));
                flight.world.share_turn();
                flight.visit(station);
                flight.world.pass_turn(1);
                let (x, y) = cell_of(flight.world.hero.position);
                let space = flight.world.space();
                assert!(space.def(x, y + 1).solid, "{chapter:?} {cargo:?}");
                assert!((y - 6..=y).all(|y| !space.def(x, y).solid), "{station:?}");
                flight.world.share_turn();
            }
        }
    }
}

/// Котолёт стоит посреди лагеря. Чего за его стабилизаторами не видно, во что котик и не упрётся.
#[test]
fn nothing_hides_behind_the_rocket() {
    let world = Flight::begin(Chapter::Snow).world;
    let Cell { x, y } = world.voyage.rocket.as_ref().expect("котолёт").cell;
    for x in x - 2..=x + 2 {
        assert!(!world.space().def(x, y).solid, "{x}");
        assert!(world.space().def(x, y + 1).solid, "{x}");
    }
}

/// Из-под лестницы выходят к началу главы шагом и прыжком, копать не надо. И по ней самой забираются так же.
#[test]
fn nobody_is_locked_under_the_stairs() {
    /// То же самое от земли в этом столбце.
    fn run(flight: &mut Flight, column: i32, side: i32, goal: Vec2) -> (f64, f64) {
        let row = i32::from(flight.world.land.surface[column as usize]);
        flight.run(Cell { x: column, y: row }, side, goal)
    }

    let mut wrong = Vec::new();
    for chapter in Chapter::ALL {
        let mut flight = Flight::begin(chapter);
        let book = chapter.book();
        if chapter == Chapter::Snow {
            // Последние лестницы вырастают, когда до них дошло дело.
            for stage in 0..book.episodes.len() {
                flight.mission_mut().stage = stage;
                flight.live(0.1);
            }
        }
        let start = flight.mission().place(book.spots[0].station).unwrap();
        for spot in book.spots.iter().filter(|spot| spot.height > 0) {
            // К островку звезды ведёт само Большое дерево.
            if matches!(spot.station, Station::Vine | Station::Card | Station::Scope) {
                continue;
            }
            let place = flight.mission().place(spot.station).unwrap();
            let (column, _) = cell_of(place);
            let side = if place.x() < start.x() { 1 } else { -1 };
            for shift in [-3, 0, 3] {
                let (far, _) = run(&mut flight, column + shift, side, place);
                if far < 20. {
                    wrong.push(format!(
                        "{:?} под ней от {shift}: вышел на {far:.1}",
                        spot.station
                    ));
                }
            }
            // Нижняя ступень этих двух лежит прямо на земле, и бревно над подходом к ней снято.
            if matches!(spot.station, Station::Roof | Station::Eaves) {
                let foot = column + side * (spot.height * 3 / 2 + 10);
                let (_, near) = run(&mut flight, foot, -side, place);
                if near > 3. {
                    wrong.push(format!("{:?}: до станции осталось {near:.1}", spot.station));
                }
            }
        }
    }
    assert!(wrong.is_empty(), "{wrong:#?}");
}
