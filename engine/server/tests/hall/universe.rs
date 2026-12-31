//! Вселенная: один сервер, одна дверь и все края сразу. Связь у котика одна, в каком бы краю он ни был.
use super::*;
use mur_glitch_core::{
    afar::Name,
    cradle::toy,
    echo::song::{Shape, SCALE},
    lore::{Page, PARTS},
    world::{Host, Park, Port},
};

const SNOW: Biome = Biome::Snow;
const MURA: i64 = 77;
const PUSHOK: i64 = 78;

fn open(tree: &Variant) -> GameWorld {
    let file = save::decode(&save::encode(tree)).unwrap();
    let mut world = GameWorld::open(file, PLAYER).unwrap();
    world.unix = NOON;
    world.take_purse(Purse::default(), 7);
    world.open_to_guests(Chat::Text);
    world
}

/// Мурград, где новички появляются у готового котолёта: бак полон, в трюме груз для Снега.
pub fn launchpad() -> GameWorld {
    ready(GameWorld::new(31337, Biome::Meadow, PLAYER), SNOW.into())
}

/// То же, но звезде уже дали имя, и в трюме гостинцы для неё.
fn star_pad(name: Name) -> GameWorld {
    let mut file = GameWorld::new(31337, Biome::Meadow, PLAYER).save();
    let mut afar = Variant::Nil;
    afar.set("phase", 3);
    afar.set("name", name.number());
    file.get_mut("game").unwrap().set("afar", afar);
    let file = save::decode(&save::encode(&file)).unwrap();
    ready(GameWorld::open(file, PLAYER).unwrap(), Port::Star(name))
}

/// Построить здесь котолёт для этого рейса.
fn ready(mut world: GameWorld, to: Port) -> GameWorld {
    world.unix = NOON;
    world.take_purse(Purse::default(), 7);
    let home = world.land.camp.x - 60;
    let floor = i32::from(world.land.surface[home as usize]);
    for x in home - 20..=home + 20 {
        for y in 0..floor {
            world.set_tile(x, y, Tile::AIR.0);
        }
        world.set_tile(x, floor, Tile::STEEL.0);
    }
    let ground = |x| Cell { x, y: floor - 1 };
    world.build(Machine::Storage, ground(home)).unwrap();
    world.build(Machine::Chest, ground(home + 1)).unwrap();
    let _ = world.set_course(to);
    world.count_cargo();
    let chest = world.building_at(ground(home + 1)).unwrap();
    let slots = &mut world.buildings[chest].chest.as_mut().unwrap().slots;
    for (slot, line) in slots.iter_mut().zip(&world.voyage.cargo) {
        *slot = Stack::new(line.item, line.need);
    }
    world.count_cargo();
    assert_eq!(world.build_rocket(), None);
    (0..250).for_each(|_| world.play(Input::default()));
    let rocket = world.voyage.rocket.as_mut().unwrap();
    rocket.fuel = 1.;
    let pad = rocket.cell;
    world.spawn = center((pad.x, pad.y)).offset(0., -4.);
    world.open_to_guests(Chat::Text);
    world
}

/// Сервер-вселенная и её котики. Время идёт само.
pub struct Universe {
    pub ether: Ether,
    pub hall: Hall,
    steps: u32,
    pub news: Vec<News>,
}

impl Universe {
    /// Поднять сервер из этого мира. Второе — какие края в нём открылись.
    pub fn raise(world: GameWorld, since: i64) -> (Self, Vec<String>) {
        let ether = Ether::new(Air::default());
        let mut hall = hall(&ether, world, since);
        let lands = hall.open_universe().unwrap();
        let universe = Self {
            ether,
            hall,
            steps: 0,
            news: Vec::new(),
        };
        (universe, lands)
    }

    pub fn live(&mut self, cats: &mut [&mut Cat], input: Input, steps: u32) {
        for _ in 0..steps {
            self.steps += 1;
            let news = self.hall.step(NOON + i64::from(self.steps / 60));
            self.news.extend(news);
            for (who, cat) in cats.iter_mut().enumerate() {
                let input = if who == 0 { input } else { Input::default() };
                cat.step(input, Vec::new());
            }
            self.ether.tick();
        }
    }

    /// Первый из котиков садится в котолёт, у которого стоит, и жмёт красную кнопку.
    pub fn board(&mut self, cats: &mut [&mut Cat]) {
        let still = Input::default();
        let touch = Input {
            touch: true,
            ..still
        };
        let right = Input {
            keys: Keys {
                right: true,
                ..Keys::default()
            },
            ..still
        };
        self.live(cats, touch, 6);
        self.live(cats, still, 30);
        for _ in 0..400 {
            let world = cats[0].world();
            let (room, at) = (world.room().expect("он в кабине"), world.hero.position);
            let thing = room.thing_near(at).filter(|_| !room.leads_out(at));
            if thing.is_some_and(|(thing, _)| thing.kind == Fixture::Button) {
                break;
            }
            self.live(cats, right, 1);
        }
        self.live(cats, still, 20);
        self.live(cats, touch, 6);
    }

    /// Котик заглянул на две секунды и вышел. В какой край он попал и что случилось.
    fn visit(&mut self, uid: i64, nick: &str, unix: i64) -> (Biome, Vec<News>) {
        let mut cat = Cat::new(&self.ether, 9, uid, nick);
        let news = live(&self.ether, &mut self.hall, &mut [&mut cat], 120, unix);
        let land = cat.world().land.biome;
        cat.visit.leave();
        live(&self.ether, &mut self.hall, &mut [], 60, unix + 2);
        (land, news)
    }

    /// Строки журнала о краях.
    fn journal(&mut self) -> Vec<String> {
        let news = std::mem::take(&mut self.news).into_iter();
        let lines = news.filter_map(|news| match news {
            News::Universe(line) => Some(line),
            _ => None,
        });
        lines.collect()
    }
}

fn entry(tree: &Variant, uid: i64) -> Option<&Variant> {
    let players = tree.get("players")?.as_dictionary()?;
    let mut rows = players.0.iter();
    let row = rows.find(|(key, _)| key.as_int() == Some(uid));
    row.map(|(_, entry)| entry)
}

/// Котик улетает в Снег, а его друг остаётся дома. Стучаться заново не пришлось никому, рюкзак летит с котиком и записан
/// ровно в одном краю.
#[test]
fn a_cat_flies_to_another_land_over_the_same_wire() {
    let (mut all, lands) = Universe::raise(launchpad(), NOON);
    assert_eq!(lands, ["Мурград"]);
    let mut mura = Cat::new(&all.ether, 2, MURA, "Мура");
    let mut pushok = Cat::new(&all.ether, 3, PUSHOK, "Пушок");
    let still = Input::default();
    all.live(&mut [&mut mura, &mut pushok], still, 120);
    // Одну стопку Мура выбросила: такой рюкзак есть только у неё.
    let slot = Slot::Bag(0);
    mura.step(still, vec![Command::ThrowFrom(slot, 1000)]);
    pushok.step(still, Vec::new());
    all.live(&mut [&mut mura, &mut pushok], still, 60);
    let bag = mura.world().bag.clone();
    assert_eq!(bag.slots[0], Stack::EMPTY);

    all.board(&mut [&mut mura, &mut pushok]);
    all.journal();
    all.live(&mut [&mut mura, &mut pushok], still, 14 * 60);
    assert_eq!(
        (mura.visit.status(), mura.world().land.biome),
        (Status::Playing, SNOW)
    );
    assert_eq!((mura.world().players(), &mura.world().bag), (1, &bag));
    assert!(
        mura.world().voyage.rocket.is_some(),
        "котолёт прилетел с ней"
    );
    assert_eq!(pushok.world().land.biome, Biome::Meadow);
    assert!(pushok.world().players() == 1 && pushok.world().voyage.rocket.is_none());
    let left = all.news.iter().any(|news| matches!(news, News::Left(..)));
    assert!(!left && all.hall.players() == 2, "она не выходила");
    let seed = SNOW.seed(31337);
    let journal = [
        format!("новый край «Снег», сид {seed}"),
        "Мура летит в край «Снег»".into(),
        "край «Снег» спал 0 мин, из них прожил 0".into(),
    ];
    assert_eq!(all.journal(), journal);

    // Оба играют дальше, каждый в своём краю, и миры у них те же, что на сервере.
    let right = Input {
        keys: Keys {
            right: true,
            ..Keys::default()
        },
        ..still
    };
    all.live(&mut [&mut mura, &mut pushok], right, 1300);
    assert_eq!(all.hall.repairs(), 0);

    // В файле один рюкзак: дома помнят только, куда она улетела.
    let file = all.hall.save().finish();
    let home = entry(&file, MURA).unwrap();
    assert!(home.get("state").is_none() && home.text("flown", "") == "snow");
    assert!(entry(&file, PUSHOK).unwrap().get("state").is_some());
    let snow = file.get("parks").unwrap().get("snow").unwrap();
    let snow = save::decode(snow.as_bytes().unwrap()).unwrap().data;
    assert!(entry(&snow, MURA).unwrap().get("state").is_some());
    assert!(entry(&snow, PUSHOK).is_none());

    // Мура вышла и вернулась: она сразу в Снегу, где и была.
    all.news.clear();
    mura.visit.leave();
    all.live(&mut [&mut pushok], still, 60);
    assert_eq!(
        all.journal(),
        ["в крае «Снег» никого, он стоит до первого котика"]
    );
    let mut mura = Cat::new(&all.ether, 4, MURA, "Мура");
    all.live(&mut [&mut mura, &mut pushok], still, 120);
    assert_eq!((mura.world().land.biome, &mura.world().bag), (SNOW, &bag));

    // Сервер перезапустили: края те же, и каждый котик в своём.
    let file = all.hall.save().finish();
    let (mut all, lands) = Universe::raise(open(&file), NOON);
    assert_eq!(lands, ["Мурград", "Снег"]);
    let mut mura = Cat::new(&all.ether, 2, MURA, "Мура");
    let mut pushok = Cat::new(&all.ether, 3, PUSHOK, "Пушок");
    all.live(&mut [&mut mura, &mut pushok], still, 120);
    assert_eq!((mura.world().land.biome, &mura.world().bag), (SNOW, &bag));
    assert_eq!(pushok.world().land.biome, Biome::Meadow);
    // Новичок начинает дома.
    let mut klyopa = Cat::new(&all.ether, 4, 79, "Клёпа");
    all.live(&mut [&mut klyopa, &mut mura, &mut pushok], still, 120);
    assert_eq!(klyopa.world().land.biome, Biome::Meadow);
    assert_eq!((all.hall.players(), all.hall.repairs()), (3, 0));
}

/// Мура в Снегу, Пушок дома: каждый знает, где другой, и слышит его — и готовую фразу, и свои слова. Кто пришёл позже, тот
/// узнаёт это сразу.
#[test]
fn friends_hear_each_other_from_land_to_land() {
    let (mut all, _) = Universe::raise(launchpad(), NOON);
    let mut mura = Cat::new(&all.ether, 2, MURA, "Мура");
    let mut pushok = Cat::new(&all.ether, 3, PUSHOK, "Пушок");
    let still = Input::default();
    let far = |cat: &mut Cat| -> Vec<(String, Port)> {
        let friends = cat.world().far_friends.iter();
        friends.map(|far| (far.nick.clone(), far.place)).collect()
    };
    let (home, snow) = (Port::Land(Biome::Meadow), Port::Land(SNOW));
    all.live(&mut [&mut mura, &mut pushok], still, 120);
    assert!(far(&mut mura).is_empty() && far(&mut pushok).is_empty());
    all.board(&mut [&mut mura, &mut pushok]);
    all.live(&mut [&mut mura, &mut pushok], still, 60);
    assert_eq!(all.hall.sites(), 1, "отсчёт идёт, и Снег уже строится");
    all.live(&mut [&mut mura, &mut pushok], still, 13 * 60);
    assert_eq!(all.hall.sites(), 0);
    assert_eq!(far(&mut mura), [("Пушок".into(), home)]);
    assert_eq!(far(&mut pushok), [("Мура".into(), snow)]);

    // Дома фраза идёт командой, а в Снег её слова доносит сервер.
    let say = |words: Words| vec![Command::Say(words)];
    pushok.step(still, say(Words::Phrase(3)));
    mura.step(still, say(Words::Text(Line::new("тут ёлки"))));
    all.live(&mut [&mut mura, &mut pushok], still, 60);
    assert_eq!(mura.heard, [(PUSHOK, PHRASES[3].into())]);
    assert_eq!(pushok.heard, [(MURA, "тут ёлки".into())]);

    // Свой текст решает модератор: в обоих краях слышат одно, и поправку тоже.
    all.hall.keep_text();
    mura.step(still, say(Words::Text(Line::new("как там дома"))));
    pushok.step(still, Vec::new());
    all.live(&mut [&mut mura, &mut pushok], still, 60);
    assert_eq!(pushok.heard.len(), 1, "пока он думает, не слышит никто");
    let heard = Crossing::Say(MURA, 5, "как там дома".into());
    all.hall.obey(vec![heard], false);
    all.live(&mut [&mut mura, &mut pushok], still, 60);
    for cat in [&mut mura, &mut pushok] {
        assert_eq!(cat.heard.last(), Some(&(MURA, "как там дома".into())));
    }
    all.news.clear();
    pushok.visit.report(&Report {
        on: MURA,
        reason: Reason::Other,
        words: "как там дома".into(),
    });
    all.live(&mut [&mut mura, &mut pushok], still, 60);
    let complaint = all.news.iter().find_map(|news| match news {
        News::Report(complaint) => Some(complaint),
        _ => None,
    });
    let said = complaint.and_then(|complaint| complaint.said.clone());
    assert_eq!(said, Some((5, "как там дома".into())));

    let mut klyopa = Cat::new(&all.ether, 4, 79, "Клёпа");
    all.live(&mut [&mut klyopa, &mut mura, &mut pushok], still, 120);
    assert_eq!(far(&mut klyopa), [("Мура".into(), snow)]);
    assert_eq!(
        far(&mut mura),
        [("Пушок".into(), home), ("Клёпа".into(), home)]
    );
    pushok.visit.leave();
    all.live(&mut [&mut klyopa, &mut mura], still, 60);
    assert_eq!(far(&mut mura), [("Клёпа".into(), home)]);
    assert_eq!(all.hall.repairs(), 0);
}

/// К звезде улетают по той же связи, что и в край. Кто на ней вышел из игры, тот и после перезапуска проснётся там, а
/// пустая звезда ждёт гостей в файле.
#[test]
fn a_star_is_open_while_someone_is_there() {
    let name = Name::numbered(6).unwrap();
    let title = name.title();
    let (mut all, lands) = Universe::raise(star_pad(name), NOON);
    assert_eq!(lands, ["Мурград"]);
    let mut mura = Cat::new(&all.ether, 2, MURA, "Мура");
    let mut pushok = Cat::new(&all.ether, 3, PUSHOK, "Пушок");
    let still = Input::default();
    all.live(&mut [&mut mura, &mut pushok], still, 120);
    all.board(&mut [&mut mura, &mut pushok]);
    all.journal();
    all.live(&mut [&mut mura, &mut pushok], still, 14 * 60);
    assert_eq!(mura.world().star_name(), Some(name));
    assert_eq!(pushok.world().star_name(), None);
    let journal = [
        format!("новая звезда «{title}», сид {}", name.seed()),
        format!("Мура летит к звезде «{title}»"),
        format!("звезда «{title}» спала 0 мин, из них прожила 0"),
    ];
    assert_eq!(all.journal(), journal);
    all.live(&mut [&mut mura, &mut pushok], still, 1300);
    assert_eq!(all.hall.repairs(), 0);
    mura.visit.leave();
    all.live(&mut [&mut pushok], still, 60);
    let sleeps = format!("на звезде «{title}» никого, она ждёт первого котика");
    assert_eq!(all.journal(), [sleeps]);

    // Перезапуск: Мура на звезде, и звезда открыта.
    let file = all.hall.save().finish();
    assert_eq!(entry(&file, MURA).unwrap().text("flown", ""), "star/6");
    let (mut all, lands) = Universe::raise(open(&file), NOON);
    assert_eq!(lands, ["Мурград", &title]);
    let mut mura = Cat::new(&all.ether, 2, MURA, "Мура");
    let mut pushok = Cat::new(&all.ether, 3, PUSHOK, "Пушок");
    all.live(&mut [&mut mura, &mut pushok], still, 120);
    assert_eq!(mura.world().star_name(), Some(name));

    // Домой — тем же котолётом: он там всегда заправлен.
    all.board(&mut [&mut mura, &mut pushok]);
    all.live(&mut [&mut mura, &mut pushok], still, 14 * 60);
    assert_eq!(mura.world().star_name(), None);
    assert_eq!(mura.world().land.biome, Biome::Meadow);
    assert_eq!((mura.world().players(), all.hall.repairs()), (2, 0));

    // Больше на звезде никого: после перезапуска она лежит в файле, а не в памяти.
    let file = all.hall.save().finish();
    let (mut all, lands) = Universe::raise(open(&file), NOON);
    assert_eq!(lands, ["Мурград"]);
    let file = all.hall.save().finish();
    assert!(file.get("parks").unwrap().get("star/6").is_some());
}

/// Мурград, где семечко уже посажено, а в трюме готового котолёта — гостинцы в новый мир.
fn cradle_pad() -> GameWorld {
    let mut world = GameWorld::new(31337, Biome::Meadow, PLAYER);
    let song = &mut world.echo.song;
    (song.color, song.beats) = (SCALE[0], 2);
    for (shape, color) in Shape::ALL.into_iter().skip(1).zip(&SCALE[1..]) {
        song.remember(shape);
        assert!(song.learn(shape, *color, &[*color, SCALE[0], *color]));
    }
    assert!(song.plant(SCALE[2]));
    ready(world, Port::Cradle)
}

/// В новый мир котёнка улетают по той же связи. Кубик подарили на сервере, а видит его и клиент: миры у них те же.
#[test]
fn a_cat_visits_the_new_world_over_the_same_wire() {
    let (mut all, lands) = Universe::raise(cradle_pad(), NOON);
    assert_eq!(lands, ["Мурград"]);
    let mut mura = Cat::new(&all.ether, 2, MURA, "Мура");
    let mut pushok = Cat::new(&all.ether, 3, PUSHOK, "Пушок");
    let still = Input::default();
    all.live(&mut [&mut mura, &mut pushok], still, 120);
    all.board(&mut [&mut mura, &mut pushok]);
    all.journal();
    all.live(&mut [&mut mura, &mut pushok], still, 14 * 60);
    assert!(mura.world().is_cradle() && !pushok.world().is_cradle());
    let journal = all.journal();
    assert!(journal[0].starts_with("впервые летят в «Новый мир», сид "));
    assert_eq!(journal[1], "Мура летит в новый мир");
    assert_eq!(journal[2], "новый мир спал 0 мин, из них прожил 0");

    // Она идёт по поляне до того из семёрки, кто стоит за котёнком, и нажимает E.
    let right = Input {
        keys: Keys {
            right: true,
            ..Keys::default()
        },
        ..still
    };
    let host = Host::Seat(3);
    let is_near = |cat: &mut Cat| {
        let nearest = cat.world().host_at_hand();
        nearest.is_some_and(|(who, _)| who == host)
    };
    for _ in 0..400 {
        if is_near(&mut mura) {
            break;
        }
        all.live(&mut [&mut mura, &mut pushok], right, 1);
    }
    all.live(&mut [&mut mura, &mut pushok], still, 20);
    assert!(is_near(&mut mura));
    let touch = Input {
        touch: true,
        ..still
    };
    all.live(&mut [&mut mura, &mut pushok], touch, 6);
    all.live(&mut [&mut mura, &mut pushok], still, 600);
    assert_eq!(mura.world().bag.count_of(toy(3)), 1);
    assert_eq!(all.hall.repairs(), 0);

    // Вышла — и новый мир ждёт в файле.
    mura.visit.leave();
    all.live(&mut [&mut pushok], still, 60);
    assert_eq!(
        all.journal(),
        ["в новом мире никого, он ждёт первого котика"]
    );
    let file = all.hall.save().finish();
    assert_eq!(entry(&file, MURA).unwrap().text("flown", ""), "cradle");
    let (mut all, lands) = Universe::raise(open(&file), NOON);
    assert_eq!(lands, ["Мурград", "Новый мир"]);
    let mut mura = Cat::new(&all.ether, 2, MURA, "Мура");
    all.live(&mut [&mut mura], still, 120);
    assert!(mura.world().is_cradle());
    assert_eq!(all.hall.repairs(), 0);
}

/// Дома стоит домик, а в новом мире имена есть у всего: к возвращению котика котёнок повторил домик на своём островке. Новый
/// островок видят и сервер, и клиент.
#[test]
fn the_kitten_repeats_a_house_over_the_same_wire() {
    let mut home = cradle_pad();
    home.join_universe();
    home.echo.song.visited = true;
    let left = home.land.camp.x - 60;
    let y = i32::from(home.land.surface[left as usize]) - 12;
    for (x, down) in (0..7).flat_map(|x| (0..4).map(move |down| (x, down))) {
        let tile = if down == 0 { Tile::ROOF } else { Tile::PLANKS };
        home.set_tile(left + x, y + down, tile.0);
    }
    let mut cradle = home.open_land(Port::Cradle, None).unwrap().save();
    let game = cradle.get_mut("game").unwrap();
    let Some(Variant::Array(places)) = game.get_mut("cradle").unwrap().get_mut("places") else {
        panic!("в новом мире нет мест");
    };
    for (n, place) in (3..).zip(places) {
        if place.list("notes").is_empty() {
            let notes = [SCALE[6], SCALE[n % 6]].map(i64::from).map(Variant::from);
            place.set("notes", notes.into_iter().collect::<Variant>());
        }
    }
    let park = Park {
        id: "cradle".into(),
        file: save::encode(&cradle),
        left: NOON,
    };
    let mut file = home.save();
    Park::stow([park], &mut file);

    let (mut all, _) = Universe::raise(open(&file), NOON);
    let mut mura = Cat::new(&all.ether, 2, MURA, "Мура");
    let mut pushok = Cat::new(&all.ether, 3, PUSHOK, "Пушок");
    let still = Input::default();
    all.live(&mut [&mut mura, &mut pushok], still, 120);
    all.board(&mut [&mut mura, &mut pushok]);
    all.live(&mut [&mut mura, &mut pushok], still, 14 * 60);
    let world = mura.world();
    assert!(world.is_cradle());
    let places = world.cradle.as_ref().unwrap().places();
    assert_eq!((places.len(), world.land.isles.len()), (10, 10));
    assert_eq!(places[9].model.name(), "Уголок");
    let camp = f64::from(world.land.camp.x) * 16.;
    let kitten = f64::from(world.host_place(Host::Kitten).x);
    assert!((kitten - camp).abs() > 150. * 16., "котёнок ждёт у рисунка");
    // Дома знают, что этот домик уже повторили.
    all.live(&mut [&mut mura, &mut pushok], still, 1300);
    assert_eq!(all.hall.repairs(), 0);
    assert_eq!(pushok.world().echo.song.drawn.len(), 1);
}

/// Игру записали на звезде: новичок всё равно начинает дома.
#[test]
fn a_game_saved_on_a_star_opens_at_home() {
    let name = Name::numbered(6).unwrap();
    let mut home = star_pad(name);
    home.join_universe();
    let star = home.open_land(Port::Star(name), None).unwrap();
    let park = Park {
        id: "meadow".into(),
        file: save::encode(&home.save()),
        left: NOON,
    };
    let mut file = star.save();
    Park::stow([park], &mut file);
    let (mut all, lands) = Universe::raise(open(&file), NOON);
    assert_eq!(lands, ["Мурград", &name.title()]);
    let (land, _) = all.visit(PUSHOK, "Пушок", NOON);
    assert_eq!(land, Biome::Meadow);
    assert!(!all.hall.world().is_star());
}

/// Хозяйка записала свою игру на звезде и отнесла её на сервер. Рюкзак ждёт её там, и начинает она оттуда, а кто придёт
/// после неё, начинает дома.
#[test]
fn the_owner_of_a_game_saved_on_a_star_starts_from_the_star() {
    let name = Name::numbered(6).unwrap();
    let mut home = star_pad(name);
    home.join_universe();
    let mut star = home.open_land(Port::Star(name), None).unwrap();
    let park = Park {
        id: "meadow".into(),
        file: save::encode(&home.save()),
        left: NOON,
    };
    // Дома сроков хозяев не ведут.
    star.bag.slots[4] = Stack::new(Item::BUTTON, 5);
    let mut file = star.save();
    file.set_or_drop("lapse", None::<Variant>);
    Park::stow([park], &mut file);
    let file = save::decode(&save::encode(&file)).unwrap();
    let mut world = GameWorld::open(file, PLAYER).unwrap();
    world.unix = NOON;
    assert!(world.await_settler(NOON - HOUR));
    world.take_purse(Purse::default(), 7);
    world.open_to_guests(Chat::Text);

    let (mut all, _) = Universe::raise(world, NOON);
    let mut mura = Cat::new(&all.ether, 2, MURA, "Мура");
    let still = Input::default();
    all.live(&mut [&mut mura], still, 120);
    assert_eq!(mura.world().star_name(), Some(name));
    assert_eq!(mura.world().bag.count_of(Item::BUTTON), 5);
    assert!(all.news.contains(&News::Settled("Мура".into())));
    let mut pushok = Cat::new(&all.ether, 3, PUSHOK, "Пушок");
    all.live(&mut [&mut mura, &mut pushok], still, 1300);
    assert_eq!(pushok.world().land.biome, Biome::Meadow);
    assert_eq!(pushok.world().star_name(), None);
    assert_eq!(pushok.world().bag.count_of(Item::BUTTON), 0);
    assert_eq!(all.hall.repairs(), 0);
}

/// Обычный сервер в другие края не возит, но говорит владельцу, какие ждут в файле.
#[test]
fn a_usual_server_names_the_lands_it_leaves_closed() {
    let mut home = launchpad();
    home.join_universe();
    let park = |world: &GameWorld, id: &str| Park {
        id: id.into(),
        file: save::encode(&world.save()),
        left: NOON,
    };
    let snow = home.open_land(SNOW, None).unwrap();
    let mut file = home.save();
    // Дом, из которого улетали, лежит и среди прежних краёв.
    Park::stow([park(&home, "meadow"), park(&snow, "snow")], &mut file);
    let ether = Ether::new(Air::default());
    let hall = hall(&ether, open(&file), NOON);
    assert_eq!(hall.closed_lands(), ["Снег"]);
}

/// История у вселенной одна: последний кусочек письма нашли в Снегу, а сложено оно и дома.
#[test]
fn a_letter_folded_in_one_land_is_folded_in_all() {
    let mut home = launchpad();
    home.join_universe();
    let mut snow = home.open_land(SNOW, None).unwrap();
    // Пушок остановился у терминала, на котором ждёт последний кусочек.
    snow.join(guest(PUSHOK, "Пушок"));
    let at = center({
        let Cell { x, y } = snow.land.terminals[0].cell;
        (x, y)
    });
    let who = snow.seat_of(PUSHOK).unwrap();
    snow.pass_turn(who);
    snow.hero.teleport(at.offset(10., -3.));
    snow.part(PUSHOK);
    snow.share_turn();
    let mut tree = snow.save();
    let pages = (0..PARTS - 1).map(|part| Page::Letter { land: 0, part }.number());
    let mut tech = Variant::Nil;
    tech.set("read_chapters", Variant::from_iter(pages));
    tree.set("tech", tech);
    let park = Park {
        id: "snow".into(),
        file: save::encode(&tree),
        left: NOON,
    };
    let mut file = home.save();
    Park::stow([park], &mut file);

    let (mut all, lands) = Universe::raise(open(&file), NOON);
    assert_eq!(lands, ["Мурград", "Снег"]);
    let mut pushok = Cat::new(&all.ether, 2, PUSHOK, "Пушок");
    let mut mura = Cat::new(&all.ether, 3, MURA, "Мура");
    let still = Input::default();
    all.live(&mut [&mut pushok, &mut mura], still, 120);
    assert_eq!(pushok.world().land.biome, SNOW);
    assert_eq!(mura.world().land.biome, Biome::Meadow);
    // Два кусочка из файла Снега дома уже знают.
    assert_eq!(
        (mura.world().diary.parts(0), pushok.world().diary.parts(0)),
        (2, 2)
    );

    let read = Input {
        hands: Hands {
            at,
            ..Hands::default()
        },
        touch: true,
        ..still
    };
    all.live(&mut [&mut pushok, &mut mura], read, 150);
    assert!(pushok.world().diary.is_whole(0), "Пушок дочитал");
    all.live(&mut [&mut pushok, &mut mura], still, 90);
    assert!(mura.world().diary.is_whole(0));
    let folded = mura.said.iter().filter(|line| line.contains("сложено!"));
    assert_eq!(folded.count(), 1, "{:?}", mura.said);
    all.live(&mut [&mut pushok, &mut mura], still, 700);
    assert_eq!(all.hall.repairs(), 0);
}

/// Хозяйка сто дней играет в Снегу, а домой не заглядывает. Двор её дома не заброшен: она во вселенной каждый день.
#[test]
fn a_farm_waits_while_its_cat_lives_in_another_land() {
    let mut home = launchpad();
    home.join_universe();
    let who = home.join(guest(MURA, "Мура"));
    home.pass_turn(who);
    let (x, y) = cell_of(home.hero.position);
    let mut lots = (2..40).map(|right| Cell { x: x + right, y });
    let cell = lots.find(|&lot| home.build(Machine::Chest, lot).is_ok());
    let cell = cell.expect("рядом есть место для сундука");
    home.hero.position = home.hero.position.offset(64., 0.);
    home.part(MURA);
    home.forget_twin(MURA, SNOW.into());
    let mut snow = home.open_land(SNOW, None).unwrap();
    let who = snow.join(guest(MURA, "Мура"));
    snow.pass_turn(who);
    snow.hero.position = snow.hero.position.offset(64., 0.);
    snow.part(MURA);
    let park = Park {
        id: "snow".into(),
        file: save::encode(&snow.save()),
        left: NOON,
    };
    let mut file = home.save();
    Park::stow([park], &mut file);

    let (mut all, _) = Universe::raise(open(&file), NOON);
    let day = 24 * HOUR;
    for days in [50, 99, 150] {
        assert_eq!(all.visit(MURA, "Мура", NOON + days * day).0, SNOW);
    }
    let (land, news) = all.visit(PUSHOK, "Пушок", NOON + 151 * day);
    assert_eq!(land, Biome::Meadow);
    let is_freed = |news: &News| matches!(news, News::Freed(..));
    assert!(!news.iter().any(is_freed), "{news:?}");

    // А теперь её и правда не было сто дней.
    let (_, news) = all.visit(PUSHOK, "Пушок", NOON + 251 * day);
    assert!(news.contains(&News::Freed("Мура".into(), 1)), "{news:?}");
    assert!(all.hall.world().building_at(cell).is_some());
}

/// Испорченный край не строится заново: сервер не поднимется, пока файл не починят.
#[test]
fn a_broken_land_stops_the_server() {
    let mut file = launchpad().save();
    let park = Park {
        id: "snow".into(),
        file: b"MGRW".to_vec(),
        left: NOON,
    };
    Park::stow([park], &mut file);
    let mut hall = hall(&Ether::new(Air::default()), open(&file), NOON);
    assert_eq!(
        hall.open_universe(),
        Err("край «Снег»: файл повреждён".into())
    );
}
