//! Ярмарка соседей: дворы Снежка и Ириски, смены, вражда, лазутчик и чужой сундук. Покадрово её сверяет
//! examples/verify_fair.rs.
use mur_glitch_core::{
    body::{cell_of, center},
    catalog::{Item, Machine},
    fair::{Outcome, Phase, Yard, ANGLER, MERCHANT},
    godot::Variant,
    inventory::Stack,
    legacy_save::LegacySave,
    skills::Skills,
    terrain::{Biome, Lands},
    world::{
        work::Deal, Bot, Command, FairAct, FairRule, GameWorld, Guest, Input, Notice,
        Outcome as Reply, Player, Purse, Slot, Sower, Work, STEP,
    },
    worldgen::Cell,
};

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};

fn attend(world: &mut GameWorld, act: FairAct) -> Result<String, String> {
    match world.fulfil(Command::Trade(Deal::Fair(act))) {
        Reply::Trade(Some(answer)) => answer,
        other => panic!("{other:?}"),
    }
}

/// Утро второго дня, двор только что вступил.
fn joined() -> GameWorld {
    let mut world = GameWorld::new(4242, Biome::Meadow, PLAYER);
    (world.clock.day, world.clock.time) = (2, 0.2);
    world.set_fair_rule(FairRule::Fair);
    attend(&mut world, FairAct::Join).expect("место дворам есть");
    world
}

/// Дожить до рассвета. Возвращает, что сказали по дороге.
fn dawn(world: &mut GameWorld) -> Vec<String> {
    let day = world.clock.day;
    world.clock.time = 0.0399;
    let mut said = Vec::new();
    for _ in 0..600 {
        world.play(Input::default());
        said.append(&mut world.said);
        if world.clock.day > day {
            return said;
        }
    }
    panic!("рассвета нет")
}

fn open(file: Variant) -> GameWorld {
    GameWorld::open(LegacySave { data: file }, PLAYER).unwrap()
}

/// Тот же мир, но в книге котика эти поля другие.
fn with_book(world: &GameWorld, fields: &[(&str, Variant)]) -> GameWorld {
    let mut file = world.save();
    let fair = file.get_mut("game").unwrap().get_mut("neighbor_fair");
    let Some(Variant::Array(yards)) = fair.unwrap().get_mut("yards") else {
        panic!("дворов нет")
    };
    for (key, value) in fields {
        yards[2].set(key, value.clone());
    }
    open(file)
}

fn numbers(numbers: &[i64]) -> Variant {
    numbers.iter().copied().collect()
}

fn mine(world: &GameWorld) -> &Yard {
    world.my_yard().expect("двор на ярмарке")
}

fn door(world: &GameWorld) -> Option<String> {
    world.farm_board().door.map(|row| row.title().into())
}

#[test]
fn joining_founds_two_yards_and_the_shifts_count_from_the_next_dawn() {
    let mut world = GameWorld::new(4242, Biome::Meadow, PLAYER);
    (world.clock.day, world.clock.time) = (2, 0.2);
    assert_eq!(door(&world).as_deref(), Some("Включить ярмарку"));
    world.set_fair_rule(FairRule::Off);
    assert_eq!(door(&world), None);
    assert!(attend(&mut world, FairAct::Join).is_err() && world.fair.is_empty());

    let mut world = joined();
    assert_eq!(door(&world), None);
    assert!(
        attend(&mut world, FairAct::Join).is_err(),
        "второй раз не вступить"
    );
    let ids: Vec<u32> = world.fair.yards().map(|yard| yard.id).collect();
    assert_eq!(ids, [ANGLER, MERCHANT, 3]);
    for bot in Bot::ALL {
        let bank = world.yard_cell(bot).unwrap();
        assert_eq!(
            (world.yard_at(bank), world.sign_at(bank)),
            (Some(bot), Some(bot))
        );
        assert!(matches!(
            world.buildings[world.building_at(bank).unwrap()].work,
            Work::Pail(_)
        ));
    }
    let ranks = world.fair_ranks();
    let names: Vec<&str> = ranks.iter().map(|rank| rank.name.as_str()).collect();
    assert_eq!(names, ["Снежок", "Ириска", "Ты"]);

    // Разминка: до первого рассвета рыбки в счёт не идут.
    let mut world = with_book(&world, &[("cash", numbers(&[6, 6, 0, 0]))]);
    dawn(&mut world);
    assert!(mine(&world).is_ready && mine(&world).history.is_empty());

    // Пять рыбок без одной зарплаты и бонус прилавка.
    let book = [
        ("cash", numbers(&[2, 3, 0, 1])),
        ("focus", 1.into()),
        ("next", 1.into()),
    ];
    let mut world = with_book(&world, &book);
    dawn(&mut world);
    assert_eq!(mine(&world).history, [4 * 3 + 6]);
    assert_eq!(
        world.fair_ranks().iter().filter(|rank| rank.is_own).count(),
        1
    );
}

#[test]
fn a_shift_played_again_gives_the_first_result() {
    let mut world = joined();
    dawn(&mut world);
    let morning = world;
    let mut world = with_book(&morning, &[("cash", numbers(&[0, 2, 0, 0]))]);
    assert_eq!(world.fair_reminder(), None);
    dawn(&mut world);
    assert_eq!(mine(&world).history, [6]);
    assert!(world.fair.first.is_new, "профиль пора записать");

    // Вернулись к утру и заработали втрое больше.
    let mut again = with_book(&morning, &[("cash", numbers(&[0, 6, 0, 0]))]);
    again.fair.first = world.fair.first.clone();
    let reminder = again.fair_reminder().expect("смену уже играли");
    assert!(reminder.contains("6 очк"), "{reminder}");
    dawn(&mut again);
    assert_eq!(mine(&again).history, [6]);
    // Следующую смену здесь ещё не играли.
    assert_eq!(again.fair_reminder(), None);
}

#[test]
fn two_rounds_win_a_flag_and_surrender_gives_it_away() {
    let feud = [
        ("phase", 4.into()),
        ("target", i64::from(MERCHANT).into()),
        ("rounds", 1.into()),
        ("wins", 1.into()),
        ("losses", 0.into()),
        ("sum", numbers(&[24, 9])),
        ("history", numbers(&[24])),
        ("cash", numbers(&[6, 6, 0, 0])),
    ];
    let mut world = joined();
    dawn(&mut world);
    let mut world = with_book(&world, &feud);
    assert_eq!(mine(&world).feud.phase, Phase::Play);
    let said = dawn(&mut world);
    let yard = mine(&world);
    assert_eq!(
        (yard.flags, yard.feud.phase, yard.feud.result),
        (1, Phase::Free, Some(Outcome::Won)),
        "{said:?}"
    );
    assert_eq!(world.fair.flags_of(0), 1);

    // Раунд проигран, и мир теперь — сдача.
    let lost = [("wins", 0.into()), ("losses", 1.into())];
    let mut world = with_book(&with_book(&world, &feud), &lost);
    attend(&mut world, FairAct::Peace(MERCHANT)).unwrap();
    let yard = mine(&world);
    assert_eq!(
        (yard.feud.phase, yard.feud.result),
        (Phase::Free, Some(Outcome::Lost))
    );
    assert_eq!(world.fair.yard(MERCHANT).unwrap().flags, 1);
}

/// Имя друга приходит по сети и бывает пустым. На ярмарке он «Игрок», как в меню: обезьянка услышала « вызывает тебя на
/// вражду!» без имени.
#[test]
fn a_friend_without_a_name_is_called_a_player() {
    let mut world = joined();
    let own = mine(&world).id;
    world.join(Guest {
        uid: 77,
        player: PLAYER,
        purse: Purse::default(),
        book: Lands::default(),
        album: Lands::default(),
        laurels: Default::default(),
        sower: Sower::default(),
        look: None,
        sewn: Default::default(),
        word: None,
        greets: Default::default(),
    });
    let mut said = Vec::new();
    for act in [FairAct::Join, FairAct::Invite(own)] {
        world.pass_turn(1);
        attend(&mut world, act).expect("друг вступил и вызвал");
        world.share_turn();
        world.pass_turn(0);
        said.append(&mut world.said);
        world.share_turn();
    }
    let call = "Игрок вызывает тебя на вражду!";
    assert!(said.iter().any(|line| line.starts_with(call)), "{said:?}");
}

#[test]
fn one_wrong_number_spoils_the_whole_book() {
    let world = joined();
    assert_eq!(open(world.save()).fair, world.fair);
    for (key, value) in [
        ("flags", Variant::Int(-1)),
        ("history", numbers(&[1, 2, 3, 4])),
        ("target", i64::from(MERCHANT).into()),
        ("id", 1.into()),
    ] {
        assert!(with_book(&world, &[(key, value)]).fair.is_empty(), "{key}");
    }
}

#[test]
fn the_neighbors_chest_only_shows_what_is_inside() {
    let mut world = joined();
    let is_hers = |world: &GameWorld, cell: Cell| world.yard_at(cell) == Some(Bot::Merchant);
    let chest = (0..world.buildings.len()).find(|&i| {
        world.buildings[i].kind == Machine::Chest && is_hers(&world, world.buildings[i].cell)
    });
    let chest = chest.expect("у Ириски есть сундук");
    let slots = &mut world.buildings[chest].chest.as_mut().unwrap().slots;
    slots[0] = Stack::new(Item::APPLE, 3);
    let cell = world.buildings[chest].cell;
    world.hero.teleport(center((cell.x, cell.y)));
    let before = world.bag.clone();
    world.open_bag(Some(cell));
    assert!(world.opens_foreign());
    let locked = [
        world.click(Slot::Chest(0), false),
        world.click(Slot::Chest(0), true),
        world.quick(Slot::Chest(0)),
        world.empty_chest(),
    ];
    assert!(locked.iter().all(|notice| *notice == Some(Notice::Locked)));
    assert!(world.bag == before && world.hand.is_empty());
}

/// Сосед подсылает тень за рыбкой. Поймал её — рыбка на месте, а сосед откупился.
#[test]
fn a_caught_spy_returns_the_fish_and_the_neighbor_pays() {
    let mut world = joined();
    dawn(&mut world);
    let feud = [
        ("phase", 4.into()),
        ("target", i64::from(MERCHANT).into()),
        ("rounds", 0.into()),
        ("wins", 0.into()),
        ("losses", 0.into()),
    ];
    let mut world = with_book(&world, &feud);
    (world.clock.day, world.clock.time) = (5, 0.66);
    let camp = world.land.camp;
    let spot = (4..40).find_map(|right| {
        let x = camp.x + right;
        let cell = Cell {
            x,
            y: i32::from(world.land.surface[x as usize]) - 1,
        };
        world.build(Machine::Pail, cell).ok().map(|()| cell)
    });
    let bank = world.building_at(spot.unwrap()).unwrap();
    let fish = |world: &GameWorld| world.pail(bank).unwrap().fish;
    let Work::Pail(pail) = &mut world.buildings[bank].work else {
        panic!("это копилка")
    };
    pail.fish = 10;
    let (mut said, mut frights) = (Vec::new(), 0);
    for _ in 0..(90.0 / STEP) as usize {
        world.hero.hp = world.traits.max_hp;
        world.play(Input::default());
        said.append(&mut world.said);
        frights += usize::from(world.hero.feats.startled);
        // Рыбка у него в лапах — значит, он бежит.
        let [spies, _] = world.feud_night();
        if spies.get(2) == Some(&1.0) {
            assert_eq!(fish(&world), 9);
            let shade = world
                .phantoms
                .iter()
                .find(|shade| shade.shade().scarf.is_some());
            let at = shade.expect("тень с шарфом").position;
            world.hero.teleport(at);
            break;
        }
    }
    for _ in 0..30 {
        world.play(Input::default());
        said.append(&mut world.said);
    }
    let night = mine(&world).night;
    assert_eq!((night.spies, frights), (Some([1, 0]), 1), "{said:?}");
    assert_eq!(fish(&world), 10);
    assert!(world.purse.fish.is_none() || world.purse.fish > Some(0));
    let _ = cell_of(world.hero.position);
}
