//! Чужое на сервере (scripts/net/net_lapse.gd): чью постройку не снять и в чей сундук лапа не залезет. Дома этих правил
//! нет.
mod friends;
mod ponds;
mod waits;

use mur_glitch_core::{
    body::center,
    catalog::{Item, Machine, Tile},
    chat::Mode,
    godot::Variant,
    inventory::Stack,
    math::Vec2,
    skills::Skills,
    terrain::{Biome, Lands},
    world::{
        save::{decode, encode},
        Command, Denial, GameWorld, Guest, Haven, LockNews, Notice, Outcome, Padlock, Player,
        Purse, Reply, Sign, Signs, Slot, Sower, STEP,
    },
    worldgen::Cell,
};

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};
const FLOOR: i32 = 24;
const HOME: i32 = 100;
/// Места за столом и номера профилей.
const MURA: usize = 0;
const PUSHOK: usize = 1;
const UIDS: [i64; 2] = [78, 77];
const NICKS: [&str; 2] = ["Мура", "Пушок"];
const SECRET: Signs = [Sign::Fish, Sign::Moon, Sign::Paw];

fn guest(who: usize) -> Guest {
    Guest {
        uid: UIDS[who],
        player: PLAYER,
        purse: Purse::default(),
        book: Lands::default(),
        album: Lands::default(),
        laurels: Default::default(),
        sower: Sower {
            nick: NICKS[who].into(),
            ..Sower::default()
        },
        look: None,
        sewn: Default::default(),
        word: None,
        greets: Default::default(),
    }
}

fn at(right: i32) -> Cell {
    Cell {
        x: HOME + right,
        y: FLOOR - 1,
    }
}

/// Ровный двор в небе утром. Котиков ещё нет.
fn yard() -> GameWorld {
    let mut world = GameWorld::new(4242, Biome::Meadow, PLAYER);
    for x in HOME - 40..=HOME + 40 {
        for y in 0..FLOOR {
            world.set_tile(x, y, Tile::AIR.0);
        }
        world.set_tile(x, FLOOR, Tile::STEEL.0);
    }
    world.clock.time = 0.3;
    world
}

/// Мура и Пушок в мире на сервере.
fn served() -> GameWorld {
    let mut world = yard();
    world.open_to_guests(Mode::Text);
    arrive(&mut world);
    world
}

fn arrive(world: &mut GameWorld) {
    for who in [MURA, PUSHOK] {
        assert_eq!(world.join(guest(who)), who);
        let right = HOME - 3 + 6 * who as i32;
        let spot = Vec2::new(center((right, 0)).x(), f64::from(FLOOR * 16 - 11));
        as_cat(world, who, |world| world.hero.teleport(spot));
    }
}

fn as_cat<T>(world: &mut GameWorld, who: usize, act: impl FnOnce(&mut GameWorld) -> T) -> T {
    world.pass_turn(who);
    let done = act(world);
    world.share_turn();
    done
}

fn build(world: &mut GameWorld, who: usize, kind: Machine, cell: Cell) -> usize {
    as_cat(world, who, |world| world.build(kind, cell).unwrap());
    world.building_at(cell).unwrap()
}

fn live(world: &mut GameWorld, seconds: f64) {
    for _ in 0..(seconds / STEP).round() as usize {
        world.play_turn(&[]);
    }
}

/// Котик открыл сундук и сделал это в его окне.
fn at_chest(world: &mut GameWorld, who: usize, cell: Cell, command: Command) -> Option<Notice> {
    as_cat(world, who, |world| {
        world.fulfil(Command::OpenBag(Some(cell)));
        let Outcome::Notice(notice) = world.fulfil(command) else {
            unreachable!()
        };
        world.fulfil(Command::CloseBag);
        notice
    })
}

fn slots(world: &mut GameWorld, cell: Cell) -> &mut [Stack] {
    let i = world.building_at(cell).unwrap();
    &mut world.buildings[i].chest.as_mut().unwrap().slots
}

/// Что котику сказали с начала шага.
fn said(world: &mut GameWorld, who: usize) -> Vec<String> {
    as_cat(world, who, |world| world.said.clone())
}

/// Прожить столько секунд. В ответе — всё, что за это время сказали котику.
fn hear(world: &mut GameWorld, who: usize, seconds: f64) -> Vec<String> {
    let mut told = Vec::new();
    for _ in 0..(seconds / STEP).round() as usize {
        world.play_turn(&[]);
        told.extend(said(world, who));
    }
    told
}

#[test]
fn a_strangers_building_stays_where_it_stands() {
    let mut world = served();
    let kinds = [
        Machine::Burner,
        Machine::Bench,
        Machine::Chest,
        Machine::Pail,
    ];
    let cells: Vec<Cell> = (0..)
        .step_by(3)
        .map(|i| at(i - 12))
        .take(kinds.len())
        .collect();
    for (&kind, &cell) in kinds.iter().zip(&cells) {
        build(&mut world, MURA, kind, cell);
    }
    let takes = |world: &mut GameWorld, who: usize, cell: Cell| {
        let i = world.building_at(cell).unwrap();
        as_cat(world, who, |world| world.pick_up(i))
    };
    for &cell in &cells[..3] {
        assert_eq!(
            takes(&mut world, PUSHOK, cell).unwrap_err(),
            Denial::Barred(UIDS[MURA])
        );
    }
    let i = world.building_at(cells[0]).unwrap();
    assert!(as_cat(&mut world, PUSHOK, |world| !world.can_take(i)));
    let barred = "Это постройка котика Мура: забрать её может только он.";
    assert_eq!(world.barred_words(UIDS[MURA]), barred);

    // Мура вышла, а её ферма стоит как стояла. Кого гость винит, видно и без неё.
    world.part(UIDS[MURA]);
    assert_eq!(world.seat_of(UIDS[PUSHOK]), Some(0));
    assert_eq!(
        takes(&mut world, 0, cells[0]).unwrap_err(),
        Denial::Barred(UIDS[MURA])
    );
    assert_eq!(world.barred_words(UIDS[MURA]), barred);
    // Вернулась — снимает всё сама. Своё Пушок тоже снимает.
    let mura = world.join(guest(MURA));
    for &cell in &cells {
        assert!(takes(&mut world, mura, cell).is_ok());
    }
    build(&mut world, 0, Machine::Burner, at(0));
    assert_eq!(
        takes(&mut world, mura, at(0)).unwrap_err(),
        Denial::Barred(UIDS[PUSHOK])
    );
    assert!(takes(&mut world, 0, at(0)).is_ok());

    // Дома договорятся сами.
    let mut home = yard();
    home.open_to_friends(Mode::Text);
    let pushok = home.join(guest(PUSHOK));
    build(&mut home, pushok, Machine::Burner, at(0));
    assert!(takes(&mut home, 0, at(0)).is_ok());
}

#[test]
fn signs_shut_a_chest_until_someone_guesses_them() {
    let mut world = served();
    let cell = at(0);
    build(&mut world, MURA, Machine::Chest, cell);
    // Новый сундук открыт всем, и хозяину сказали, где поставить замок.
    assert!(said(&mut world, MURA)[0].contains("нажми «Значки»"));
    slots(&mut world, cell)[0] = Stack::new(Item::COAL, 9);
    slots(&mut world, cell)[1] = Stack::new(Item::COPPER_ORE, 5);
    let quick = Command::Quick(Slot::Chest(1));
    let took = at_chest(&mut world, PUSHOK, cell, quick.clone());
    assert_eq!(took, Some(Notice::Grabbed(Item::COPPER_ORE, 5)));

    let hang = |signs| Command::HangSigns(signs);
    let news = |news| Some(Notice::Signs(news));
    let foreign = at_chest(&mut world, PUSHOK, cell, hang(Some(SECRET)));
    assert_eq!(foreign, news(LockNews::Foreign));
    let hung = at_chest(&mut world, MURA, cell, hang(Some(SECRET)));
    assert_eq!(hung, news(LockNews::Hung));

    // Взять нельзя никак, а положить можно.
    let slot = Slot::Chest(0);
    for command in [
        Command::Click {
            slot,
            second: false,
        },
        Command::Quick(slot),
        Command::EmptyChest,
        Command::ThrowFrom(slot, 1),
    ] {
        let refused = at_chest(&mut world, PUSHOK, cell, command);
        assert_eq!(refused, Some(Notice::Locked));
    }
    assert_eq!(slots(&mut world, cell)[0].count, 9);
    let words = as_cat(&mut world, PUSHOK, |world| {
        world.fulfil(Command::OpenBag(Some(cell)));
        assert!(world.must_guess() && world.known_signs().is_none() && !world.can_hang_signs());
        let words = Notice::Locked.words(world);
        world.fulfil(Command::CloseBag);
        words
    });
    let shut = "На сундуке котика Мура замок: угадай три значка — и он откроется.";
    assert_eq!(words, shut);
    let put = as_cat(&mut world, PUSHOK, |world| {
        let wood = world
            .bag
            .slots
            .iter()
            .position(|slot| slot.item == Item::COPPER_ORE);
        Command::Quick(Slot::Bag(wood.unwrap()))
    });
    let moved = at_chest(&mut world, PUSHOK, cell, put);
    assert!(matches!(moved, Some(Notice::Moved(Item::COPPER_ORE, 5, _))));

    // Замок щёлкает секунду, поэтому перебрать всё разом не выйдет.
    let guess =
        |world: &mut GameWorld, signs| at_chest(world, PUSHOK, cell, Command::TrySigns(signs));
    assert_eq!(guess(&mut world, [Sign::Paw; 3]), news(LockNews::Wrong));
    assert_eq!(guess(&mut world, SECRET), news(LockNews::Slow));
    live(&mut world, 1.1);
    assert_eq!(guess(&mut world, SECRET), news(LockNews::Right));
    let told = said(&mut world, MURA);
    assert!(
        told.iter()
            .any(|words| words.contains("Котик Пушок угадал значки")),
        "{told:?}"
    );
    live(&mut world, 1.1);
    assert_eq!(guess(&mut world, SECRET), news(LockNews::Free));
    assert_eq!(
        at_chest(&mut world, PUSHOK, cell, Command::Quick(slot)),
        Some(Notice::Grabbed(Item::COAL, 9))
    );
    // Хозяйка видит, кто угадал. Сменила значки — угадывать заново, сняла замок — открыто всем.
    as_cat(&mut world, MURA, |world| {
        world.fulfil(Command::OpenBag(Some(cell)));
        assert_eq!(
            (world.solvers(), world.known_signs()),
            (vec!["Пушок"], Some(SECRET))
        );
        world.fulfil(hang(Some([Sign::Star; 3])));
        assert!(world.solvers().is_empty());
        world.fulfil(Command::CloseBag);
    });
    slots(&mut world, cell)[0] = Stack::new(Item::COAL, 9);
    let again = at_chest(&mut world, PUSHOK, cell, Command::EmptyChest);
    assert_eq!(again, Some(Notice::Locked));
    assert_eq!(
        at_chest(&mut world, MURA, cell, hang(None)),
        news(LockNews::Removed)
    );
    let taken = at_chest(&mut world, PUSHOK, cell, Command::EmptyChest);
    assert!(matches!(taken, Some(Notice::Emptied(_))));
    // Открытым сундуком пользуются все, но сам он — Мурин.
    let i = world.building_at(cell).unwrap();
    let denied = as_cat(&mut world, PUSHOK, |world| world.pick_up(i));
    assert_eq!(denied.unwrap_err(), Denial::Barred(UIDS[MURA]));
}

#[test]
fn a_locked_chest_feeds_only_the_machines_of_its_owner() {
    let mut world = served();
    let [chest, foreign, own] = [0, 1, -1].map(at);
    build(&mut world, MURA, Machine::Chest, chest);
    at_chest(&mut world, MURA, chest, Command::HangSigns(Some(SECRET)));
    slots(&mut world, chest)[0] = Stack::new(Item::COAL, 9);
    build(&mut world, PUSHOK, Machine::Burner, foreign);
    let told = hear(&mut world, PUSHOK, 5.);
    assert_eq!(slots(&mut world, chest)[0].count, 9);
    let about = told
        .iter()
        .filter(|words| words.contains("на сундуке рядом замок"));
    assert_eq!(about.count(), 1, "говорят один раз: {told:?}");

    build(&mut world, MURA, Machine::Burner, own);
    live(&mut world, 5.);
    assert!(slots(&mut world, chest)[0].count < 9);
    // Угадал значки — служит и его постройкам.
    let left = slots(&mut world, chest)[0].count;
    let i = world.building_at(own).unwrap();
    as_cat(&mut world, MURA, |world| world.pick_up(i)).unwrap();
    let guess = Command::TrySigns(SECRET);
    let right = at_chest(&mut world, PUSHOK, chest, guess);
    assert_eq!(right, Some(Notice::Signs(LockNews::Right)));
    live(&mut world, 5.);
    assert!(slots(&mut world, chest)[0].count < left);
}

#[test]
fn nobody_blasts_beside_a_strangers_farm() {
    let mut world = served();
    build(&mut world, MURA, Machine::Burner, at(0));
    // Справа от двора стоят дома: рядом с ними не взрывает никто, поэтому заряды слева.
    let charge = |world: &mut GameWorld, who: usize, right: i32| {
        as_cat(world, who, |world| {
            world.build(Machine::Dynamite, at(right))
        })
    };
    let beside = Err(Denial::Blast(Haven::Farm(UIDS[MURA])));
    assert_eq!(charge(&mut world, PUSHOK, -8), beside);
    assert!(charge(&mut world, PUSHOK, -20).is_ok());
    // Своё можно и рядом. А чужая лапа и такой заряд не подожжёт.
    assert!(charge(&mut world, MURA, -8).is_ok());
    let i = world.building_at(at(-8)).unwrap();
    let light = |world: &mut GameWorld, who| as_cat(world, who, |world| world.tend_fuse(i));
    let refused = Some(Reply::Unsafe(Haven::Farm(UIDS[MURA])));
    assert_eq!(light(&mut world, PUSHOK), refused);
    assert_eq!(light(&mut world, MURA), Some(Reply::Fused(at(-8))));
}

#[test]
fn a_box_listens_to_its_owner() {
    let mut world = served();
    let [orders, worm] = [-2, 2].map(at);
    build(&mut world, MURA, Machine::OrderBox, orders);
    let i = build(&mut world, MURA, Machine::RequestBox, worm);
    let order = Command::ChooseOrder {
        chest: orders,
        row: 0,
        item: Item::COAL,
    };
    let answer = as_cat(&mut world, PUSHOK, |world| world.fulfil(order.clone()));
    let why = "Это ящик котика Мура: настройки меняет только он.";
    assert_eq!(answer, Outcome::Words(why.into()));
    assert_eq!(
        as_cat(&mut world, PUSHOK, |world| world.turn(i)),
        Err(Denial::Settings(UIDS[MURA]))
    );
    assert!(as_cat(&mut world, MURA, |world| world.turn(i)).is_ok());
    let own = as_cat(&mut world, MURA, |world| world.fulfil(order));
    assert_ne!(own, Outcome::Words(why.into()));
    // Груз из ящика червя чужой не заберёт, хотя замка на нём нет.
    slots(&mut world, worm)[0] = Stack::new(Item::COAL, 3);
    let taken = at_chest(&mut world, PUSHOK, worm, Command::EmptyChest);
    assert_eq!(taken, Some(Notice::Locked));
    let hung = at_chest(&mut world, MURA, worm, Command::HangSigns(Some(SECRET)));
    assert_eq!(hung, Some(Notice::Signs(LockNews::Fixed)));
}

fn padlocks(world: &GameWorld) -> Vec<Padlock> {
    let chests = world
        .buildings
        .iter()
        .filter(|b| b.kind == Machine::Chest && !b.permanent);
    let mine = chests.filter_map(|b| b.chest.as_ref().filter(|chest| chest.owner.is_some()));
    mine.map(|chest| chest.padlock).collect()
}

#[test]
fn padlocks_live_in_the_world_file() {
    let mut world = served();
    for (right, signs) in [(0, Some(SECRET)), (3, None)] {
        build(&mut world, MURA, Machine::Chest, at(right));
        at_chest(&mut world, MURA, at(right), Command::HangSigns(signs));
    }
    at_chest(&mut world, PUSHOK, at(0), Command::TrySigns(SECRET));
    let known = [Padlock::On(SECRET), Padlock::Off];
    let reopen = |file: &Variant| {
        let file = encode(file);
        let mut world = GameWorld::open(decode(&file).unwrap(), PLAYER).unwrap();
        world.open_to_guests(Mode::Text);
        arrive(&mut world);
        world
    };
    let file = world.save();
    let mut again = reopen(&file);
    assert_eq!(padlocks(&again), known);
    slots(&mut again, at(0))[0] = Stack::new(Item::COAL, 9);
    let taken = at_chest(&mut again, PUSHOK, at(0), Command::EmptyChest);
    assert!(
        matches!(taken, Some(Notice::Emptied(_))),
        "угадавшего помнят: {taken:?}"
    );

    // Файл старше замков: на сундуки игроков сервер вешает замок наугад, а хозяин его видит и снимет.
    let mut old = yard();
    old.open_to_friends(Mode::Text);
    arrive_as_friends(&mut old);
    assert_eq!(padlocks(&old), [Padlock::Unset]);
    let old = reopen(&old.save());
    assert!(matches!(padlocks(&old)[..], [Padlock::On(_)]));
}

/// Дома Мура ставит сундук: замков здесь не бывает.
fn arrive_as_friends(world: &mut GameWorld) {
    let mura = world.join(guest(MURA));
    build(world, mura, Machine::Chest, at(0));
    let none = at_chest(world, mura, at(0), Command::HangSigns(Some(SECRET)));
    assert_eq!(none, Some(Notice::Signs(LockNews::Fixed)));
}
