//! Вселенная: один сервер, одна дверь и все края сразу. Связь у котика одна, в каком бы краю он ни был.
use super::*;
use mur_glitch_core::{
    lore::{Page, PARTS},
    world::Park,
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
fn launchpad() -> GameWorld {
    let mut world = GameWorld::new(31337, Biome::Meadow, PLAYER);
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
struct Universe {
    ether: Ether,
    hall: Hall,
    steps: u32,
    news: Vec<News>,
}

impl Universe {
    /// Поднять сервер из этого мира. Второе — какие края в нём открылись.
    fn raise(world: GameWorld, since: i64) -> (Self, Vec<String>) {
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

    fn live(&mut self, cats: &mut [&mut Cat], input: Input, steps: u32) {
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
    fn board(&mut self, cats: &mut [&mut Cat]) {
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
    home.forget_twin(MURA, SNOW);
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
