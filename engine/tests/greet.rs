//! Привет от соседа: мир ответил гостю, и сосед передаёт с ним привет в остальные «Наши миры» (engine/src/world/greet.rs).
use mur_glitch_core::{
    body::center,
    catalog::balance::DUSK_START,
    chat::Mode,
    math::Vec2,
    skills::Skills,
    sky::{Label, Sky},
    terrain::{Biome, Lands},
    world::{
        save::{decode, encode},
        GameWorld, Greets, Guest, Input, KeeperLine, KeeperPart, Moment, Player, Purse, Sister,
        Sower, Trade, WorldFile, WorldId, STEP,
    },
    worldgen::Cell,
};

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};
const MURA: i64 = 77;
const PUSHOK: i64 = 78;
const NOON: f64 = 0.3;
/// Все миры в том порядке, в каком их звёзды стоят в небе: имя, название, сосед и файл.
const WORLDS: [(&str, &str, &str, &str); 4] = [
    (
        "clockwork_yard",
        "Заводной двор",
        "Винтик",
        include_str!("../../worlds/clockwork_yard.json"),
    ),
    (
        "kosmosklon",
        "Космосклон",
        "Иней",
        include_str!("../../worlds/kosmosklon.json"),
    ),
    (
        "murgrad",
        "Мурград",
        "Пончик",
        include_str!("../../worlds/murgrad.json"),
    ),
    (
        "rubber_forest",
        "Резиновый лес",
        "Попрыгун",
        include_str!("../../worlds/rubber_forest.json"),
    ),
];
const MURGRAD: usize = 2;
const CARRY: &str = "Полетишь к другим соседям — передай им от меня привет!";
const ROUND: &str = "Твой привет облетел все наши миры! Слышишь? Они поют вместе!";

fn id(world: usize) -> WorldId {
    WorldId::named(WORLDS[world].0).unwrap()
}

/// Каким этот мир видят соседи.
fn sister(world: usize) -> Sister {
    let (_, name, keeper, pack) = WORLDS[world];
    let file = WorldFile::read(pack).unwrap();
    Sister {
        id: id(world),
        name: name.into(),
        biome: file.found(1, PLAYER).land.biome,
        hosts: Vec::new(),
        port: 24642,
        players: 0,
        seats: 40,
        rests: None,
        trade: Trade {
            keeper: keeper.into(),
            ..Trade::default()
        },
        news: Default::default(),
    }
}

/// Мир на сервере, каким он живёт без гостей.
fn open(world: usize) -> GameWorld {
    let file = WorldFile::read(WORLDS[world].3).unwrap();
    let mut open = file.found(31337, PLAYER);
    open.open_to_guests(Mode::Text);
    open.clock.time = NOON;
    let others = (0..WORLDS.len()).filter(|&other| other != world);
    open.sisters = others.map(sister).collect();
    open
}

fn guest(uid: i64, nick: &str, greets: Greets) -> Guest {
    Guest {
        uid,
        player: PLAYER,
        purse: Purse::default(),
        book: Lands::default(),
        album: Lands::default(),
        laurels: Default::default(),
        sower: Sower {
            nick: nick.into(),
            ..Sower::default()
        },
        look: None,
        sewn: Default::default(),
        word: None,
        greets,
    }
}

/// Мура летает из мира в мир, а миры ждут её такими, какими она их оставила.
struct Tour {
    worlds: [Option<GameWorld>; 4],
    here: usize,
    greets: Greets,
    /// Что говорил сосед и что писала лента Муры.
    tale: Vec<String>,
    said: Vec<String>,
    salutes: Vec<Vec2>,
    /// Какими нотами пела земля.
    notes: Vec<u8>,
}

impl Tour {
    fn new(world: usize) -> Self {
        let mut tour = Self {
            worlds: [const { None }; 4],
            here: world,
            greets: Greets::default(),
            tale: Vec::new(),
            said: Vec::new(),
            salutes: Vec::new(),
            notes: Vec::new(),
        };
        tour.land(world);
        tour
    }

    fn world(&mut self) -> &mut GameWorld {
        self.worlds[self.here].as_mut().unwrap()
    }

    /// Что видит и знает сама Мура.
    fn own<T>(&mut self, look: impl FnOnce(&mut GameWorld) -> T) -> T {
        let world = self.world();
        world.pass_turn(world.seat_of(MURA).unwrap());
        let seen = look(world);
        world.share_turn();
        seen
    }

    fn post(&mut self) -> Cell {
        let world = self.world();
        let mut cells = world.buildings.iter().map(|building| building.cell);
        cells.find(|&cell| world.is_keeper_post(cell)).unwrap()
    }

    /// Прилететь и сесть рядом с соседом.
    fn land(&mut self, world: usize) {
        self.here = world;
        let greets = self.greets.clone();
        let there = self.worlds[world].get_or_insert_with(|| open(world));
        there.join(guest(MURA, "Мура", greets));
        // Кто не трогал своих вещей, того мир не запомнит.
        let Cell { x, y } = self.post();
        self.own(|world| world.hero.teleport(center((x - 2, y))));
        self.forget();
    }

    /// Улететь в другой мир. Что котик везёт, помнит паспорт.
    fn fly(&mut self, world: usize) {
        self.greets = self.own(|world| world.greets().clone());
        self.world().part(MURA);
        self.land(world);
    }

    fn forget(&mut self) {
        (self.tale, self.said) = Default::default();
        (self.salutes, self.notes) = Default::default();
    }

    fn step(&mut self, input: Input) {
        let world = self.worlds[self.here].as_mut().unwrap();
        world.play_turn(&[input]);
        self.salutes.extend(
            world
                .fireworks
                .iter()
                .filter_map(|shot| shot.salute())
                .map(|(at, _)| at),
        );
        let hits = world.knock.strikes.iter().filter(|hit| hit.knocks);
        self.notes.extend(hits.map(|hit| hit.note));
        world.pass_turn(world.seat_of(MURA).unwrap());
        self.said.append(&mut world.said);
        world.share_turn();
        let (keeper, charter) = (world.keeper().unwrap(), world.charter().unwrap());
        let voice = keeper.voice();
        let speech = voice.speech(voice.words(charter));
        let speech = speech.filter(|speech| speech.age < 0.5 * STEP);
        self.tale.extend(speech.map(|speech| speech.text));
    }

    fn live(&mut self, seconds: f64) {
        for _ in 0..(seconds / STEP).round() as usize {
            self.step(Input::default());
        }
    }

    /// Дослушать рассказ, дождаться вечера и постучать: теперь этот мир знает Муру.
    fn befriend(&mut self) {
        self.live(50.);
        self.world().clock.time = DUSK_START - 0.05;
        self.live(6.);
        let spot = self
            .own(|world| world.knock_spot())
            .expect("земля светится");
        let Cell { x, y } = spot;
        self.own(|world| world.hero.teleport(center((x, y))));
        let touch = Input {
            touch: true,
            ..Input::default()
        };
        self.step(touch);
        self.live(30.);
    }

    fn has_heard(&self, line: &str) -> bool {
        self.tale.iter().any(|said| said == line)
    }

    /// Дождаться, пока сосед это скажет: он мог быть в шахте и ради гостя идёт домой.
    fn listen(&mut self, is_it: impl Fn(&str) -> bool) -> usize {
        for _ in 0..(90. / STEP) as usize {
            if let Some(at) = self.tale.iter().position(|line| is_it(line)) {
                return at;
            }
            self.step(Input::default());
        }
        panic!("не дождались: {:?}", self.tale);
    }

    /// Какие звёзды горят у Муры в небе.
    fn lit(&mut self) -> Vec<String> {
        let stars = self.own(|world| world.world_stars());
        let lit = stars.into_iter().filter(|star| star.is_lit);
        lit.map(|star| star.name).collect()
    }
}

/// Утром рядом с соседом, который Муру уже знает: что он скажет первым делом.
fn next_morning(tour: &mut Tour) {
    let world = tour.world();
    (world.clock.day, world.clock.time) = (world.clock.day + 1, NOON);
    tour.live(0.5);
}

#[test]
fn a_greeting_goes_round_all_the_worlds_and_they_sing_together() {
    let mut tour = Tour::new(MURGRAD);
    tour.live(50.);
    assert!(!tour.has_heard(CARRY), "сперва знакомятся: {:?}", tour.tale);
    tour.befriend();
    assert!(tour.has_heard(CARRY), "{:?}", tour.tale);
    let asks =
        "Ты везёшь привет! Его ждут в мирах: «Заводной двор», «Космосклон», «Резиновый лес».";
    assert!(tour.said.iter().any(|line| line == asks), "{:?}", tour.said);
    assert_eq!(tour.own(|world| world.greets().from), Some(id(MURGRAD)));
    assert!(tour.lit().is_empty());

    // В каждом новом мире Муру встречают приветом, а рассказ — следом. Дальше он летит уже от нового соседа.
    let mut from = MURGRAD;
    for (count, to) in [0, 1, 3].into_iter().enumerate() {
        tour.fly(to);
        assert!(tour.own(|world| world.waits_for_greeting(id(MURGRAD))));
        let (_, title, keeper, _) = WORLDS[from];
        let thanks = tour.listen(|line| line.contains(title) && line.contains(keeper));
        let first = tour.world().charter().unwrap().tale()[0].to_owned();
        let told = tour.listen(|line| line == first);
        assert_eq!(told, thanks + 1, "{:?}", tour.tale);
        tour.live(40.);
        assert!(!tour.has_heard(ROUND) && !tour.has_heard(CARRY));
        assert_eq!(tour.lit().len(), count + 1);
        assert_eq!(tour.own(|world| world.greets().from), Some(id(to)));
        from = to;
    }
    // Обратно к первому соседу: о привете напомнит карточка, а когда он дошёл, миры поют по очереди.
    tour.fly(MURGRAD);
    let card = tour.own(|world| world.now(false)).unwrap();
    assert_eq!(card.text, "Передай привет соседу");
    tour.listen(|line| line.contains("Попрыгун"));
    tour.notes.clear();
    tour.listen(|line| line == ROUND);
    tour.live(15.);
    assert_eq!(tour.salutes.len(), 4, "над каждым именем — салют");
    // «Двор», «склон», «Мурград» и «лес»: у песни каждого имени столько нот, сколько в нём гласных.
    assert_eq!(tour.notes.len(), 4 + 3 + 2 + 5);
    assert!(tour.own(|world| world.greets().is_sung));
    assert!(tour.own(|world| world.moments().contains(&Moment::Round)));
    let names = WORLDS.map(|(_, name, _, _)| name.to_owned());
    assert_eq!(tour.lit(), names);
    let pages = tour.world().chronicle.pages("", false);
    let lines: Vec<String> = pages.flat_map(|(_, lines)| lines).collect();
    for line in [
        "Привет из мира «Резиновый лес» — Мура",
        "Привет облетел все миры — Мура",
    ] {
        assert!(lines.iter().any(|known| known == line), "{lines:?}");
    }

    // Второй раз песни нет, и просить больше не о чем. А привет соседи передают и дальше.
    next_morning(&mut tour);
    tour.forget();
    tour.live(30.);
    assert!(!tour.has_heard(ROUND) && !tour.has_heard(CARRY));
    tour.fly(0);
    tour.listen(|line| line.contains("Пончик"));
    tour.live(20.);
    assert!(!tour.has_heard(ROUND) && !tour.has_heard(CARRY));
    assert!(tour.salutes.is_empty());
}

/// Убежал посреди рассказа, когда привет уже отдан, — песню услышит, когда сядет рядом снова, хоть и назавтра.
#[test]
fn the_song_waits_for_the_one_who_ran_away() {
    let all = (0..4).filter(|&world| world != MURGRAD).map(id);
    let mut tour = Tour::new(MURGRAD);
    tour.befriend();
    tour.greets = Greets {
        from: Some(id(0)),
        given: all.collect(),
        ..Greets::default()
    };
    tour.world().part(MURA);
    tour.land(MURGRAD);
    for _ in 0..(20. / STEP) as usize {
        tour.step(Input::default());
        if tour.own(|world| world.greets().given.len()) == 4 {
            break;
        }
    }
    let Cell { x, y } = tour.post();
    tour.own(|world| world.hero.teleport(center((x + 60, y - 3))));
    tour.live(5.);
    assert!(!tour.has_heard(ROUND) && !tour.own(|world| world.greets().is_sung));
    tour.own(|world| world.hero.teleport(center((x - 2, y))));
    tour.listen(|line| line == ROUND);
    assert!(tour.own(|world| world.greets().is_sung));
}

/// Кого мир знал и раньше, того сосед просит, когда он присядет рядом. Один раз: пока привет у котика, просить незачем.
#[test]
fn an_old_friend_is_asked_too() {
    let mut tour = Tour::new(MURGRAD);
    tour.world().sisters.clear();
    tour.befriend();
    assert!(
        !tour.has_heard(CARRY),
        "один мир без соседей: возить некуда"
    );
    assert!(tour.own(|world| world.world_stars()).is_empty());
    next_morning(&mut tour);
    tour.world().sisters = vec![sister(0), sister(1), sister(3)];
    let Cell { x, y } = tour.post();
    tour.own(|world| world.hero.teleport(center((x - 2, y))));
    tour.forget();
    tour.listen(|line| line == CARRY);
    tour.live(40.);
    assert_eq!(tour.tale.iter().filter(|line| *line == CARRY).count(), 1);

    // Мир, откуда котик вёз привет, из созвездия пропал: сосед даст свой.
    let gone = Greets {
        from: WorldId::named("star_garden"),
        ..Greets::default()
    };
    tour.world().part(MURA);
    tour.greets = gone;
    tour.land(MURGRAD);
    tour.listen(|line| line == CARRY);
    assert_eq!(tour.own(|world| world.greets().from), Some(id(MURGRAD)));
}

/// В небе — созвездие: у каждого мира своя звезда. Чей сосед привета ещё не получил, та еле видна и без имени, а играют там котики —
/// мигает, и имя с числом видно и так.
#[test]
fn the_worlds_are_stars_in_the_sky() {
    let mut tour = Tour::new(MURGRAD);
    tour.world().part(MURA);
    tour.greets.given = vec![id(0), id(1)];
    tour.land(MURGRAD);
    tour.world().sisters[2].players = 3;
    let size = (640, 360);
    let labels = |tour: &mut Tour, time: f64| {
        tour.world().clock.time = time;
        tour.own(|world| {
            let mut sky = Sky::new(Biome::Meadow, None, size, &world.clock);
            sky.grow(world, None, &[]);
            let shown = std::cell::RefCell::new(Vec::new());
            sky.sign(world, |label| {
                if let Label::World(name, cats) = label {
                    shown.borrow_mut().push((name.to_owned(), cats));
                }
                (vec![(0, 0)], 1)
            });
            shown.into_inner()
        })
    };
    let seen = |name: &str, cats| (name.to_owned(), cats);
    assert!(labels(&mut tour, NOON).is_empty(), "днём звёзд не видно");
    let night = labels(&mut tour, 0.8);
    assert_eq!(
        night,
        [
            seen("Заводной двор", 0),
            seen("Космосклон", 0),
            seen("Резиновый лес", 3)
        ]
    );
}

/// Двое рядом: привет привёз один, а спасибо слышат оба. У того, кто вошёл посреди песни, мир такой же до бита, и в файле всё цело.
#[test]
fn friends_hear_the_song_together() {
    let mut tour = Tour::new(MURGRAD);
    tour.befriend();
    tour.greets = Greets {
        from: Some(id(0)),
        given: [0, 1, 3].map(id).into(),
        ..Greets::default()
    };
    tour.world().part(MURA);
    tour.land(MURGRAD);
    let Cell { x, y } = tour.post();
    let world = tour.world();
    let friend = world.join(guest(PUSHOK, "Пушок", Greets::default()));
    world.pass_turn(friend);
    world.hero.teleport(center((x + 2, y)));
    world.share_turn();
    for _ in 0..(60. / STEP) as usize {
        tour.step(Input::default());
        if !tour.salutes.is_empty() {
            break;
        }
    }
    let world = tour.world();
    let mut twin = GameWorld::from_snapshot(&world.snapshot()).expect("снимок читается");
    for _ in 0..(12. / STEP) as usize {
        world.play_turn(&[]);
        twin.play_turn(&[]);
    }
    assert_eq!(world.digest(), twin.digest());
    world.pass_turn(friend);
    assert!(!world.greets().is_sung && world.greets().given.is_empty());
    world.share_turn();
    let file = encode(&world.save());
    assert!(GameWorld::open(decode(&file).unwrap(), PLAYER).is_ok());
}

/// Строчки короткие и без рода: сосед не знает, мальчик котик или девочка. А имена миров и соседей стоят на своих местах.
#[test]
fn nobody_talks_too_long() {
    let charter = open(MURGRAD);
    let charter = charter.charter().unwrap();
    for part in KeeperPart::AFTER {
        let words = part.words(charter);
        assert!(words.chars().count() <= 76, "{words}");
        let thanks = matches!(part, KeeperPart::Thanks(_));
        assert_eq!(words.contains("{nick}"), thanks, "{words}");
        let _ = KeeperLine::Recalls(part);
    }
}

/// Прилетела из дома не с пустыми лапами: сосед радуется гостинцу раньше всего остального, и один раз.
#[test]
fn a_neighbour_thanks_for_a_treat_from_home() {
    const TREAT: &str = "Гостинец из дома? Спасибо! Полетишь назад — и я кое-что положу в кабину!";
    let mut tour = Tour::new(MURGRAD);
    tour.world().part(MURA);
    tour.greets.has_treat = true;
    let pad = tour.world().voyage.rocket.as_ref().unwrap().cell;
    let greets = tour.greets.clone();
    let who = tour.world().join(guest(MURA, "Мура", greets));
    let at = tour.world().cat(who).position;
    let door = center((pad.x, pad.y)).offset(0., -4.);
    assert!(at.distance_to(door) < 8., "она выходит из котолёта");
    tour.world().part(MURA);
    tour.land(MURGRAD);
    let thanks = tour.listen(|line| line == TREAT);
    assert!(
        !tour.own(|world| world.greets().has_treat),
        "гостинец у него"
    );
    // Новенькой рассказ о стуке — следом.
    tour.live(50.);
    assert!(tour.tale.len() > thanks + 2, "{:?}", tour.tale);
    assert_eq!(tour.tale.iter().filter(|line| *line == TREAT).count(), 1);

    // В следующий раз тоже: сосед её уже знает, но такому гостю рад.
    tour.world().part(MURA);
    tour.greets.has_treat = true;
    tour.land(MURGRAD);
    assert!(tour.listen(|line| line == TREAT) <= 1, "{:?}", tour.tale);
    tour.live(20.);
    assert_eq!(tour.tale.iter().filter(|line| *line == TREAT).count(), 1);
}
