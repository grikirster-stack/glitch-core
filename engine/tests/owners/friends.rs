//! Друзья хозяйства и хозяйство, которое работает без хозяина.
use super::*;
use mur_glitch_core::{
    beams::RED,
    body::center,
    world::{
        work::{links::Flow, Job, Why},
        Work,
    },
};

pub(super) fn share(
    world: &mut GameWorld,
    who: usize,
    with: usize,
    shares: bool,
) -> Result<String, String> {
    let command = Command::ShareFarm {
        with: UIDS[with],
        shares,
    };
    match as_cat(world, who, |world| world.fulfil(command)) {
        Outcome::Shared(answer) => answer,
        other => unreachable!("{other:?}"),
    }
}

/// Куда кладёт и откуда берёт постройка в этой клетке: столбцы справа от дома.
fn ties(world: &GameWorld, right: i32) -> (Vec<i32>, Vec<i32>) {
    let links = world.links(world.building_at(at(right)).unwrap());
    let of = |flow| {
        let lines = links.lines.iter().filter(move |line| line.2 == flow);
        let mut ends: Vec<i32> = lines
            .map(|&(from, into, _)| if flow == Flow::Puts { into } else { from })
            .map(|cell| cell.x - HOME)
            .collect();
        ends.sort_unstable();
        ends
    };
    (of(Flow::Puts), of(Flow::Takes))
}

/// Котик-ниндзя идёт работать к Муре. Возвращает его место.
fn hire(world: &mut GameWorld) -> usize {
    as_cat(world, MURA, |world| {
        let (place, words) = world.hire(world.hero.position);
        place.expect(&words)
    })
}

/// Подойти с вещью в лапе и нажать E.
pub(super) fn press_e(world: &mut GameWorld, who: usize, cell: Cell, item: Item) -> Option<Reply> {
    as_cat(world, who, |world| {
        world
            .hero
            .teleport(center((cell.x - 1, cell.y)).offset(0., -3.));
        world.bag.slots[world.bag.selected] = Stack::new(item, 1);
        world.touch(cell, false);
        world.touch(cell, true)
    })
}

#[test]
fn a_friend_uses_the_farm_as_his_own() {
    let mut world = served();
    let [chest, boxed, burner, own] = [0, 3, 5, 1].map(at);
    build(&mut world, MURA, Machine::Chest, chest);
    at_chest(&mut world, MURA, chest, Command::HangSigns(Some(SECRET)));
    let requests = build(&mut world, MURA, Machine::RequestBox, boxed);
    build(&mut world, MURA, Machine::Burner, burner);
    slots(&mut world, chest)[0] = Stack::new(Item::COAL, 9);
    let empty = |world: &mut GameWorld| at_chest(world, PUSHOK, chest, Command::EmptyChest);
    let turn = |world: &mut GameWorld| as_cat(world, PUSHOK, |world| world.turn(requests));
    assert_eq!(empty(&mut world), Some(Notice::Locked));
    said(&mut world, PUSHOK);

    let words = share(&mut world, MURA, PUSHOK, true).unwrap();
    assert!(
        words.starts_with("Хозяйство общее с котиком Пушок:"),
        "{words}"
    );
    let told = said(&mut world, PUSHOK);
    let shares = "Котик Мура делит с тобой хозяйство: бери из его сундуков.";
    assert_eq!(told.last().map(String::as_str), Some(shares));
    // Сказать ещё раз можно, но друг об этом не узнает: ничего не изменилось.
    assert!(share(&mut world, MURA, PUSHOK, true).is_ok());
    assert_eq!(said(&mut world, PUSHOK), told);

    // Берёт, настраивает и снимает, а его горелка топится из её сундука.
    let took = at_chest(&mut world, PUSHOK, chest, Command::Quick(Slot::Chest(0)));
    assert_eq!(took, Some(Notice::Grabbed(Item::COAL, 9)));
    assert!(turn(&mut world).is_ok());
    slots(&mut world, chest)[0] = Stack::new(Item::COAL, 9);
    build(&mut world, PUSHOK, Machine::Burner, own);
    live(&mut world, 2.);
    assert!(slots(&mut world, chest)[0].count < 9);
    let i = world.building_at(burner).unwrap();
    assert!(as_cat(&mut world, PUSHOK, |world| world.pick_up(i)).is_ok());

    // Делят в одну сторону: Пушкова горелка Муре не даётся.
    let i = world.building_at(own).unwrap();
    let denied = as_cat(&mut world, MURA, |world| world.pick_up(i));
    assert_eq!(denied.unwrap_err(), Denial::Barred(UIDS[PUSHOK]));

    // Передумала — замок сразу на месте.
    let words = share(&mut world, MURA, PUSHOK, false).unwrap();
    assert_eq!(words, "Хозяйство больше не общее с котиком Пушок.");
    let told = said(&mut world, PUSHOK);
    let over = "Котик Мура больше не делит с тобой хозяйство.";
    assert_eq!(told.last().map(String::as_str), Some(over));
    assert_eq!(empty(&mut world), Some(Notice::Locked));
    assert_eq!(turn(&mut world), Err(Denial::Settings(UIDS[MURA])));
}

#[test]
fn only_a_kitty_who_is_here_becomes_a_friend() {
    let mut world = served();
    let myself = share(&mut world, MURA, MURA, true);
    assert_eq!(myself, Err("Своё хозяйство и так твоё.".into()));
    let nobody = as_cat(&mut world, MURA, |world| {
        world.fulfil(Command::ShareFarm {
            with: 500,
            shares: true,
        })
    });
    let absent = Err("Этого котика сейчас нет в игре.".into());
    assert_eq!(nobody, Outcome::Shared(absent));

    // Друзей не больше восьми. Кто вышел, другом остаётся, и убрать его можно.
    let crowd: Vec<i64> = (0..9).map(|n| 100 + n).collect();
    for &uid in &crowd {
        let mut kitty = guest(PUSHOK);
        (kitty.uid, kitty.sower.nick) = (uid, format!("Гость {uid}"));
        world.join(kitty);
    }
    let set = |world: &mut GameWorld, with, shares| {
        as_cat(world, MURA, |world| {
            world.fulfil(Command::ShareFarm { with, shares })
        })
    };
    for &uid in &crowd[..8] {
        assert!(matches!(set(&mut world, uid, true), Outcome::Shared(Ok(_))));
    }
    let many = Err("Делить хозяйство можно не больше чем с 8 котиками.".into());
    assert_eq!(set(&mut world, crowd[8], true), Outcome::Shared(many));
    world.part(crowd[0]);
    let friends =
        |world: &mut GameWorld| as_cat(world, MURA, |world| world.farm_friends().to_vec());
    assert_eq!(friends(&mut world), crowd[..8]);
    assert_eq!(
        world.nick_by(crowd[0]),
        "Гость 100",
        "и ничего не успел, а помним"
    );
    assert!(matches!(
        set(&mut world, crowd[0], false),
        Outcome::Shared(Ok(_))
    ));
    assert_eq!(friends(&mut world), crowd[1..8]);

    // Дома делить нечего.
    let mut home = yard();
    home.open_to_friends(Mode::Text);
    home.join(guest(PUSHOK));
    let why = "Делить хозяйство можно только в мире на сервере.";
    assert_eq!(share(&mut home, 0, PUSHOK, true), Err(why.into()));
}

#[test]
fn friends_live_in_the_world_file() {
    let mut world = served();
    build(&mut world, MURA, Machine::Chest, at(0));
    at_chest(&mut world, MURA, at(0), Command::HangSigns(Some(SECRET)));
    share(&mut world, MURA, PUSHOK, true).unwrap();
    let file = encode(&world.save());
    let mut world = GameWorld::open(decode(&file).unwrap(), PLAYER).unwrap();
    world.open_to_guests(Mode::Text);
    arrive(&mut world);
    slots(&mut world, at(0))[0] = Stack::new(Item::COAL, 9);
    let taken = at_chest(&mut world, PUSHOK, at(0), Command::EmptyChest);
    assert!(matches!(taken, Some(Notice::Emptied(_))), "{taken:?}");
    // Поделили и передумали: в файле снова ничего.
    share(&mut world, MURA, PUSHOK, false).unwrap();
    let saved = world.save();
    assert_eq!(
        saved.get("lapse").and_then(|lapse| lapse.get("friends")),
        None
    );
}

#[test]
fn a_farm_without_its_owner_works_for_him_alone() {
    let mut world = served();
    let (bench, own, foreign) = (0, 4, 1);
    let i = build(&mut world, MURA, Machine::Bench, at(bench));
    assert_eq!(hire(&mut world), i);
    build(&mut world, MURA, Machine::Chest, at(own));
    build(&mut world, PUSHOK, Machine::Chest, at(foreign));
    build(&mut world, MURA, Machine::Oven, at(-4));
    build(&mut world, PUSHOK, Machine::Chest, at(-3));
    // Мура в мире — её мастер кладёт и в чужой сундук: договорятся сами.
    assert_eq!(ties(&world, bench).0, [-3, foreign, own]);
    world.part(UIDS[MURA]);
    let puts = |world: &GameWorld, right| ties(world, right).0;
    assert_eq!(ties(&world, bench), (vec![own], vec![own]));
    assert_eq!(puts(&world, -4), []);
    let told = hear(&mut world, 0, 5.);
    let skipped = "Верстак котика Мура работает только с его постройками, пока его нет в мире. Твоя постройка рядом \
                   (сундук) не в счёт.";
    let skipped = told.iter().filter(|words| *words == skipped);
    assert_eq!(
        skipped.count(),
        2,
        "по разу о каждом из двух сундуков: {told:?}"
    );

    // Вернулась — всё как раньше, а друга её хозяйство знает и без неё.
    let mura = world.join(guest(MURA));
    assert_eq!(puts(&world, bench), [-3, foreign, own]);
    let command = Command::ShareFarm {
        with: UIDS[PUSHOK],
        shares: true,
    };
    let shared = as_cat(&mut world, mura, |world| world.fulfil(command));
    assert!(matches!(shared, Outcome::Shared(Ok(_))));
    world.part(UIDS[MURA]);
    assert_eq!(puts(&world, bench), [-3, foreign, own]);
    assert_eq!(puts(&world, -4), [-3, foreign]);
}

/// Тележка Муры возит уголь из её запертого сундука. Без неё чужой сундук на пути она проезжает.
#[test]
fn cargo_of_an_absent_owner_goes_only_to_his_buildings() {
    let mut world = served();
    let [source, cart, foreign, own] = [0, 1, 2, 4].map(at);
    build(&mut world, MURA, Machine::Chest, source);
    at_chest(&mut world, MURA, source, Command::HangSigns(Some(SECRET)));
    let i = build(&mut world, MURA, Machine::Cart, cart);
    build(&mut world, PUSHOK, Machine::Chest, foreign);
    build(&mut world, MURA, Machine::Chest, own);
    assert_eq!(hire(&mut world), i);
    slots(&mut world, source)[0] = Stack::new(Item::COAL, 4);
    live(&mut world, 12.);
    assert_eq!(
        slots(&mut world, foreign)[0].count,
        4,
        "при хозяйке — в первый на пути"
    );

    world.part(UIDS[MURA]);
    slots(&mut world, source)[0] = Stack::new(Item::COAL, 4);
    live(&mut world, 12.);
    let counts = [foreign, own].map(|cell| slots(&mut world, cell)[0].count);
    assert_eq!(counts, [4, 4]);
    let place = world.workplace(i).unwrap();
    assert!(matches!(place.job, Job::Cart(_)) && place.why == Some(Why::Nothing));
}

#[test]
fn a_flower_and_a_trap_obey_the_owner_and_his_friends() {
    let mut world = served();
    let dispenser = at(3);
    build(&mut world, MURA, Machine::Dispenser, dispenser);
    let tie = |world: &mut GameWorld, who| press_e(world, who, dispenser, Item::FLOWER);
    assert_eq!(tie(&mut world, PUSHOK), Some(Reply::Untied(UIDS[MURA])));
    assert_eq!(tie(&mut world, MURA), Some(Reply::Tied(true)));

    // Луч Муриной горелки поджигает её заряд. Пушку его не потушить, пока он не друг.
    let trap = at(-20);
    let charge = build(&mut world, MURA, Machine::Dynamite, trap);
    let burner = build(&mut world, MURA, Machine::Burner, at(-23));
    let Work::Burner(flame) = &mut world.buildings[burner].work else {
        unreachable!()
    };
    (flame.color, flame.left) = (RED, 60.);
    live(&mut world, 0.5);
    assert!(world.is_fused(charge));
    let snuff = |world: &mut GameWorld| as_cat(world, PUSHOK, |world| world.tend_fuse(charge));
    assert_eq!(snuff(&mut world), Some(Reply::Trap));
    share(&mut world, MURA, PUSHOK, true).unwrap();
    assert_eq!(snuff(&mut world), Some(Reply::Snuffed(trap)));
    assert_eq!(tie(&mut world, PUSHOK), Some(Reply::Tied(false)));
}
