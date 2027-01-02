//! Несколько котиков в одном мире (ADR-041). Покадрово двух котиков сверяет examples/verify_mates.rs.
use mur_glitch_core::{
    body::center,
    catalog::{
        balance::{MP_BAG_OWNER_LOCK, MP_RESPAWN_DELAY, NIGHT_END, RESPAWN_DELAY},
        Form, Item, Machine, Tile,
    },
    godot::Variant,
    hero::{Hurt, Keys},
    inventory::Stack,
    legacy_save::LegacySave,
    math::Vec2,
    night::Shadow,
    paws::Hands,
    skills::Skills,
    terrain::{Biome, Lands},
    world::{
        save::{decode, encode},
        Command, GameWorld, Guest, Input, Omen, Player, Potion, Purse, RaidStage, Rental, Reply,
        Slot, Sower, StatueReply, VoyageEvent, STEP,
    },
    worldgen::Cell,
};

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};
/// Ряд пола и середина двора.
const FLOOR: i32 = 24;
const HOME: i32 = 100;
/// Номера профилей друзей.
const PUSHOK: i64 = 77;
const MURA: i64 = 78;

fn guest(uid: i64, nick: &str) -> Guest {
    Guest {
        uid,
        player: PLAYER,
        purse: Purse {
            fish: Some(100),
            ..Purse::default()
        },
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
        greets: Default::default(),
    }
}

/// Клетка над полом, столько клеток вправо от середины двора.
fn at(right: i32) -> Cell {
    Cell {
        x: HOME + right,
        y: FLOOR - 1,
    }
}

/// Где в этой клетке стоит котик.
fn spot(right: i32) -> Vec2 {
    Vec2::new(center((HOME + right, 0)).x(), f64::from(FLOOR * 16 - 11))
}

/// Утро, ровный двор в небе. Хозяин мира стоит слева от середины, Пушок — справа.
fn yard() -> GameWorld {
    let mut world = GameWorld::new(4242, Biome::Meadow, PLAYER);
    for x in HOME - 40..=HOME + 40 {
        for y in 0..FLOOR {
            world.set_tile(x, y, Tile::AIR.0);
        }
        world.set_tile(x, FLOOR, Tile::STEEL.0);
    }
    world.clock.time = 0.3;
    world.purse.fish = Some(100);
    world.hero.teleport(spot(-5));
    assert_eq!(world.join(guest(PUSHOK, "Пушок")), 1);
    as_cat(&mut world, 1, |world| world.hero.teleport(spot(5)));
    world
}

/// Дать ход котику на этом месте.
fn as_cat<T>(world: &mut GameWorld, who: usize, act: impl FnOnce(&mut GameWorld) -> T) -> T {
    world.pass_turn(who);
    let done = act(world);
    world.share_turn();
    done
}

fn both<T>(world: &mut GameWorld, act: impl Fn(&mut GameWorld) -> T) -> [T; 2] {
    [0, 1].map(|who| as_cat(world, who, &act))
}

fn live(world: &mut GameWorld, inputs: &[Input], seconds: f64) {
    for _ in 0..(seconds / STEP).round() as usize {
        world.play_turn(inputs);
    }
}

fn walk(right: bool) -> Input {
    let keys = Keys {
        left: !right,
        right,
        ..Keys::default()
    };
    Input {
        keys,
        ..Input::default()
    }
}

/// Котик на этом месте нажимает E, показывая на клетку.
fn press(world: &mut GameWorld, who: usize, cell: Cell) -> Option<Reply> {
    let mut inputs = [Input::default(); 2];
    world.play_turn(&inputs);
    inputs[who].hands.at = center((cell.x, cell.y));
    inputs[who].touch = true;
    world.play_turn(&inputs);
    as_cat(world, who, |world| world.reply)
}

#[test]
fn a_flask_pranks_a_friend_and_spares_the_one_who_threw_it() {
    let mut world = yard();
    world.sower.nick = "Мура".into();
    let throw = |world: &mut GameWorld, to: Vec2| {
        world.bag.selected = 0;
        world.bag.slots[0] = Stack::new(Item::FLASK_MOUSE, 1);
        let hands = Hands {
            at: to,
            place: true,
            ..Hands::default()
        };
        world.play_turn(&[Input {
            hands,
            ..Input::default()
        }]);
        let mut told = [Vec::new(), Vec::new()];
        for _ in 0..60 {
            world.play_turn(&[]);
            let news = both(world, |world| world.potions.clone());
            for (told, news) in told.iter_mut().zip(news) {
                told.extend(news);
            }
        }
        assert!(world.flasks.is_empty());
        told
    };
    let own = throw(&mut world, spot(-5).offset(0., 30.));
    assert!(own.iter().all(Vec::is_empty), "{own:?}");
    let [own, friend] = throw(&mut world, spot(5));
    let prank = Potion::Pranked {
        body: Form::Mouse,
        head: None,
        by: "Мура".into(),
    };
    assert!(own.is_empty() && friend[0] == prank, "{friend:?}");
    let curses = both(&mut world, |world| world.hero.shape.curse.is_some());
    assert_eq!(curses, [false, true]);
}

#[test]
fn a_roll_call_lights_a_lamp_on_everyone_who_answers() {
    let mut world = yard();
    world.sower.nick = "Мура".into();
    let call = |world: &mut GameWorld, who| {
        as_cat(world, who, |world| world.fulfil(Command::RollCall));
        both(world, |world| world.said.join("; "))
    };
    let lamps = |world: &mut GameWorld| both(world, |world| world.lamp());
    assert_eq!(lamps(&mut world), [None, None]);
    let words = "Мура: перекличка! G - ответить";
    assert_eq!(call(&mut world, 0), [words, words]);
    assert_eq!(lamps(&mut world), [Some(true), Some(false)]);
    live(&mut world, &[], 2.0);
    assert_eq!(call(&mut world, 1), ["", ""]);
    assert_eq!(lamps(&mut world), [Some(true), Some(true)]);
    // Перекличка кончилась, а огонёк Пушка погаснет через шесть секунд после ответа.
    live(&mut world, &[], 4.1);
    assert_eq!(lamps(&mut world), [None, Some(true)]);
    // Муре звать ещё рано, а Пушок пока не звал.
    assert_eq!(call(&mut world, 0), ["Перекличка — через 14 с", ""]);
    live(&mut world, &[], 0.1);
    assert!(call(&mut world, 1)[0].starts_with("Пушок: перекличка!"));
    assert_eq!(lamps(&mut world), [Some(false), Some(true)]);
    perish(&mut world, 0);
    call(&mut world, 0);
    assert_eq!(lamps(&mut world), [None, Some(true)]);

    let mut alone = GameWorld::new(4242, Biome::Meadow, PLAYER);
    alone.fulfil(Command::RollCall);
    assert!(alone.said.is_empty() && alone.lamp().is_none());
}

#[test]
fn a_swipe_at_a_friend_only_costs_time() {
    let mut world = yard();
    as_cat(&mut world, 1, |world| world.hero.teleport(spot(-3)));
    live(&mut world, &[], 0.1);
    let health = world.cat(1).hp;
    let hands = Hands {
        at: world.cat(1).position.offset(8.0, -10.0),
        dig: true,
        ..Hands::default()
    };
    let swipe = Input {
        hands,
        ..Input::default()
    };
    let mut said = 0;
    for _ in 0..(2.5 / STEP) as usize {
        world.play_turn(&[swipe]);
        said += world
            .said
            .iter()
            .filter(|words| *words == "Свой: Пушок")
            .count();
    }
    // Лапа отдыхает по секунде.
    assert_eq!((said, world.cat(1).hp), (3, health));
    // Не дотянулся — и бить некого.
    as_cat(&mut world, 1, |world| world.hero.teleport(spot(9)));
    live(&mut world, &[], 1.1);
    let hands = Hands {
        at: spot(9),
        ..hands
    };
    world.play_turn(&[Input { hands, ..swipe }]);
    assert!(world.said.is_empty() && world.hero.claws == 0.0);
    // Друга без имени зовут просто котиком.
    as_cat(&mut world, 1, |world| {
        world.hero.teleport(spot(-3));
        world.sower.nick.clear();
    });
    world.play_turn(&[swipe]);
    assert_eq!(world.said, ["Свой: Котик"]);
}

fn perish(world: &mut GameWorld, who: usize) {
    as_cat(world, who, |world| {
        world.hero.invuln = 0.0;
        assert!(world.hero.strike(500.0, Vec2::default(), Hurt::Shadow));
    });
    world.play_turn(&[]);
}

fn reopen(world: &GameWorld) -> GameWorld {
    let file = encode(&world.save());
    GameWorld::open(decode(&file).unwrap(), PLAYER).unwrap()
}

// ------------------------------------------------------------------ СВОЁ И ОБЩЕЕ

#[test]
fn everyone_walks_on_their_own_paws() {
    let mut world = yard();
    live(&mut world, &[walk(false), walk(true)], 1.0);
    let places = |world: &GameWorld| world.cats().map(|cat| cat.position.x()).collect::<Vec<_>>();
    let before = places(&world);
    assert!(before[0] < spot(-6).x() && before[1] > spot(6).x());

    // Кто ничего не нажал, тот стоит.
    live(&mut world, &[], 1.0);
    let before = places(&world);
    world.play(walk(true));
    live(&mut world, &[walk(true)], 0.5);
    let after = places(&world);
    assert!(after[0] > before[0] + 16.0 && after[1] == before[1]);
}

#[test]
fn a_thing_goes_to_the_nearest_cat() {
    let mut world = yard();
    world.drops.toss(Stack::new(Item::CRYSTAL, 3), spot(4));
    let mut picked = [0, 0];
    for _ in 0..120 {
        world.play_turn(&[]);
        let new = both(&mut world, |world| {
            let things = world.picked().map(|stack| stack.count);
            things.sum::<u32>()
        });
        picked = [picked[0] + new[0], picked[1] + new[1]];
    }
    let held = both(&mut world, |world| world.bag.count_of(Item::CRYSTAL));
    assert_eq!((picked, held), ([0, 3], [0, 3]));
}

#[test]
fn news_of_one_cat_reaches_the_other() {
    let mut world = yard();
    // Пушок прочёл терминал: страница в общем журнале, чертёж — у команды.
    let desk = world.land.terminals[0].cell;
    let near = center((desk.x, desk.y)).offset(10.0, -3.0);
    as_cat(&mut world, 1, |world| world.hero.teleport(near));
    let hands = Hands {
        at: center((desk.x, desk.y)),
        ..Hands::default()
    };
    let hold = Input {
        hands,
        touch: true,
        ..Input::default()
    };
    let mut told = Vec::new();
    for _ in 0..140 {
        world.play_turn(&[Input::default(), hold]);
        told.append(&mut world.said);
    }
    assert!(told[0].starts_with("Журнал: глава «"), "{told:?}");
    assert!(
        told[1].starts_with("Пушок: терминал «") && told[1].contains("» прочитан — глава журнала")
    );
    assert_eq!(world.diary.pages().count(), 1);

    // Памятник отливает и хвалится хозяин, а нос трут гости.
    as_cat(&mut world, 1, |world| {
        world.hero.teleport(spot(5));
        world.build(Machine::Statue, at(6)).unwrap();
    });
    let cast = press(&mut world, 1, at(6));
    assert!(matches!(cast, Some(Reply::Statue(_, StatueReply::Cast(1)))));
    assert_eq!(world.said, ["У котика Пушок теперь бронзовый памятник"]);
    world.sower.nick = "Мурзик".into();
    world.hero.teleport(spot(6));
    let rub = press(&mut world, 0, at(6));
    assert!(matches!(
        rub,
        Some(Reply::Statue(_, StatueReply::Rubbed(_)))
    ));
    let said = as_cat(&mut world, 1, |world| world.said.clone());
    let words = "Мурзик трёт нос твоему памятнику — на удачу. Уже 1!";
    assert_eq!(said, [words]);
}

#[test]
fn a_friend_pays_for_the_rental_and_its_owner_gets_the_fish() {
    let mut world = yard();
    for right in 0..4 {
        world.set_tile(HOME + right, FLOOR, Tile::SNOW.0);
    }
    world.build(Machine::SkiRental, at(1)).unwrap();
    for who in 0..2 {
        as_cat(&mut world, who, |world| {
            world.hero.teleport(spot(1));
            world.bag.slots.fill(Stack::EMPTY);
        });
    }
    // Без рыбок друга в прокат не пустят.
    as_cat(&mut world, 1, |world| world.purse.fish = Some(0));
    let poor = press(&mut world, 1, at(1));
    assert!(matches!(
        poor,
        Some(Reply::Rental(Rental::Poor { have: 0, .. }))
    ));
    as_cat(&mut world, 1, |world| world.purse.fish = Some(100));
    let Some(Reply::Rental(Rental::Paid(Item::SLED, price))) = press(&mut world, 1, at(1)) else {
        panic!("Пушок не взял санки");
    };
    let price = i64::from(price);
    assert!(price > 0);
    assert_eq!(world.said, ["Твой прокат: Пушок берёт санки"]);
    let fish = both(&mut world, |world| world.purse.fish);
    assert_eq!(fish, [Some(100 + price), Some(100 - price)]);
    // Хозяину его снаряжение даром.
    let own = press(&mut world, 0, at(1));
    assert_eq!(own, Some(Reply::Rental(Rental::Taken(Item::SLED))));
}

/// Кто встретил рассвет в этом мире, тот уже гость новой смены.
#[test]
fn the_chronicle_names_who_met_the_dawn() {
    let mut world = yard();
    let page = |world: &GameWorld| {
        world
            .chronicle
            .pages("", true)
            .next()
            .map(|(title, _)| title)
    };
    live(&mut world, &[], 20.0);
    assert_eq!(page(&world), None, "заглянул на минутку");
    live(&mut world, &[], 20.0);
    assert_eq!(page(&world).unwrap(), "День 1 · играли: Пушок");
    world.clock.time = NIGHT_END - 0.001;
    while world.clock.day == 1 {
        world.play_turn(&[]);
    }
    assert_eq!(page(&world).unwrap(), "День 2 · играли: Пушок");
}

// ------------------------------------------------------------------ ОПАСНОСТИ

/// Мышку не замечают ни тени, ни ниндзя. Пушок выпил зелье, и охота перешла к хозяину мира, хотя мышка
/// ближе.
#[test]
fn a_mouse_slips_by_while_the_cat_is_hunted() {
    fn is_bitten(world: &mut GameWorld, who: usize) -> bool {
        let hp = world.cat(who).hp;
        (0..30 * 60).any(|_| {
            world.play_turn(&[]);
            world.cat(who).hp < hp
        })
    }
    let mut world = yard();
    world.hero.teleport(spot(0));
    world.beckon(at(9), Shadow::Burrower);
    assert!(is_bitten(&mut world, 1));
    as_cat(&mut world, 1, |world| {
        (world.hero.shape.body, world.hero.shape.left) = (Some(Form::Mouse), 90.0);
    });
    let hp = world.cat(1).hp;
    assert!(is_bitten(&mut world, 0) && world.cat(1).hp >= hp);

    (world.clock.day, world.clock.time) = (2, 0.7);
    world.send_squad(7);
    world.ninjas.truncate(1);
    world.ninjas[0].position = spot(3);
    world.hero.teleport(spot(-5));
    world.play_turn(&[]);
    assert_eq!(world.ninjas[0].figure().facing, -1);
}

/// Волна от динамита достаёт до каждого, кто стоит рядом.
#[test]
fn a_blast_tosses_everyone_nearby() {
    let mut world = yard();
    world.build(Machine::Dynamite, at(0)).unwrap();
    for (who, place) in [(0, spot(-2)), (1, spot(2))] {
        as_cat(&mut world, who, |world| world.hero.teleport(place));
    }
    assert_eq!(press(&mut world, 1, at(0)), Some(Reply::Fused(at(0))));
    let is_blown = |omen: &Omen| matches!(omen, Omen::Blast { .. });
    while !world.omens.iter().any(is_blown) {
        world.play_turn(&[]);
    }
    let speed: Vec<_> = world.cats().map(|cat| cat.velocity).collect();
    assert!(speed[0].x() < 0.0 && speed[0].y() < 0.0, "{speed:?}");
    assert!(speed[1].x() > 0.0 && speed[1].y() < 0.0, "{speed:?}");
}

/// Знакомится с вулканом каждый сам, а просыпается он для всех: ближнего трясёт, дальний слышит гул
/// тише.
#[test]
fn everyone_meets_the_volcano_on_their_own() {
    let seeds = [31337, 4242, 12345].into_iter();
    let mut worlds = seeds.map(|seed| GameWorld::new(seed, Biome::Hell, PLAYER));
    let mut world = worlds.find(|world| world.land.volcano.is_some()).unwrap();
    let volcano = world.land.volcano.unwrap();
    let far = if volcano.x > 320 { -200 } else { 200 };
    world.purse.fish = Some(100);
    world.join(guest(PUSHOK, "Пушок"));
    let place = |right: i32| center((volcano.x + right, volcano.peak - 5));
    world.hero.teleport(place(far));
    as_cat(&mut world, 1, |world| world.hero.teleport(place(5)));
    world.step_volcano(0.5, false);
    let met = both(&mut world, |world| {
        let news = core::mem::take(&mut world.said).len();
        (world.volcano_visited(), news, world.purse.fish)
    });
    assert_eq!(met, [(false, 0, Some(100)), (true, 1, Some(105))]);

    let crater = Cell {
        x: volcano.x,
        y: volcano.peak + 1,
    };
    world.volcano_blast(crater, 4, false);
    world.step_volcano(0.1, false);
    let words = "Вулкан разбужен! Беги вниз — сейчас рванёт!";
    let said = both(&mut world, |world| world.said.clone());
    assert_eq!(said, [[words], [words]]);
    assert_eq!(both(&mut world, |world| world.quake()), [0.0, 0.7]);
    let volume = both(&mut world, |world| world.ear.cues.last().unwrap().volume);
    assert!(volume[0] < volume[1], "{volume:?}");
}

// ------------------------------------------------------------------ ГИБЕЛЬ

/// Могилку друга читают, украшают, но не уносят. Друг ушёл — мир снова свой, и убрать её с дороги можно.
#[test]
fn everyone_carries_only_their_own_grave() {
    let mut world = yard();
    world.sower.nick = "Мура".into();
    both(&mut world, |world| world.bury());
    let carry = |world: &mut GameWorld, who: usize, cell: Cell| {
        let mut inputs = vec![Input::default(); world.players()];
        world.play_turn(&inputs);
        inputs[who].hands.at = center((cell.x, cell.y));
        inputs[who].take = true;
        world.play_turn(&inputs);
        as_cat(world, who, |world| world.reply)
    };
    let friend = world.graves.iter().position(|grave| grave.nick == "Пушок");
    let friend = friend.unwrap();
    as_cat(&mut world, 0, |world| world.hero.teleport(spot(6)));
    assert_eq!(press(&mut world, 0, at(5)), Some(Reply::Epitaph(friend)));
    assert_eq!(carry(&mut world, 0, at(5)), Some(Reply::Mourned));
    assert!(!world.graves[friend].carried);
    assert_eq!(carry(&mut world, 1, at(5)), Some(Reply::Lifted(friend)));
    assert_eq!(carry(&mut world, 1, at(4)), Some(Reply::Settled(friend)));

    world.part(PUSHOK);
    assert_eq!(carry(&mut world, 0, at(4)), Some(Reply::Lifted(friend)));
}

#[test]
fn a_sack_waits_for_its_owner_two_minutes() {
    let mut world = yard();
    as_cat(&mut world, 1, |world| {
        world.bag.slots.fill(Stack::EMPTY);
        world.bag.slots[0] = Stack::new(Item::CRYSTAL, 3);
    });
    perish(&mut world, 1);
    assert_eq!(world.loot[0].bag_owner, Some(PUSHOK));
    // Пушок проснётся в лагере, далеко отсюда, а хозяин мира стоит над его мешком.
    world.hero.teleport(spot(5));
    live(&mut world, &[], MP_BAG_OWNER_LOCK - 1.0);
    assert_eq!(
        (world.bag.count_of(Item::CRYSTAL), world.loot.len()),
        (0, 1)
    );
    live(&mut world, &[], 3.0);
    assert_eq!(
        (world.bag.count_of(Item::CRYSTAL), world.loot.len()),
        (3, 0)
    );
}

#[test]
fn one_lost_cat_waits_longer_and_all_the_lost_wake_after_the_night() {
    let mut world = yard();
    (world.clock.day, world.clock.time) = (1, 0.7);
    let sleeps = |world: &mut GameWorld| both(world, |world| world.sleeps_for());
    perish(&mut world, 1);
    assert_eq!(sleeps(&mut world), [None, Some(MP_RESPAWN_DELAY - STEP)]);
    live(&mut world, &[], 1.0);
    // Погиб и хозяин: ждать некого, просыпаются вместе.
    perish(&mut world, 0);
    assert_eq!(sleeps(&mut world), [Some(RESPAWN_DELAY - STEP); 2]);
    live(&mut world, &[], RESPAWN_DELAY - STEP * 2.0);
    assert!(world.clock.is_night());
    live(&mut world, &[], STEP * 2.0);
    assert_eq!(sleeps(&mut world), [None, None]);
    assert_eq!((world.clock.day, world.clock.is_night()), (2, false));
    let awake = both(&mut world, |world| {
        let away = world.hero.position.distance_to(world.spawn);
        world.hero.hp == world.traits.max_hp && away < 32.0
    });
    assert_eq!(awake, [true, true]);
}

/// Одна жизнь бывает у котика, который играет сам: общий мир за всех закончить некому.
#[test]
fn a_shared_world_never_ends_with_one_cat() {
    let mut world = yard();
    world.set_one_life();
    perish(&mut world, 0);
    perish(&mut world, 1);
    assert!(world.one_life().is_none() && !world.is_over());
    live(&mut world, &[], RESPAWN_DELAY + 0.1);
    let awake = both(&mut world, |world| !world.hero.is_dead());
    assert_eq!(awake, [true, true]);
}

// ------------------------------------------------------------------ ОБЩИЕ ДЕЛА

#[test]
fn a_signal_stands_still_while_nobody_is_near_the_core() {
    let mut world = yard();
    world.build(Machine::RainbowCore, at(0)).unwrap();
    world.rainbow.hold = Some(60.0);
    live(&mut world, &[], 1.0);
    assert!(world.rainbow.hold.unwrap() < 59.1);
    world.hero.teleport(spot(-30));
    as_cat(&mut world, 1, |world| world.hero.teleport(spot(30)));
    world.play_turn(&[]);
    let said = both(&mut world, |world| world.said.clone());
    let alone = "Сигнал без присмотра: у ядра никого — отсчёт стоит.";
    assert_eq!(said, [[alone], [alone]]);
    let left = world.rainbow.hold;
    live(&mut world, &[], 1.0);
    assert_eq!(world.rainbow.hold, left);
    as_cat(&mut world, 1, |world| world.hero.teleport(spot(3)));
    world.play_turn(&[]);
    assert_eq!(world.said, ["Сигнал снова под присмотром — отсчёт идёт."]);
    assert!(world.rainbow.hold < left);
}

/// Посреди двора готовый котолёт: бак полон, груз в трюме. Оба котика у дверцы.
fn launchpad() -> GameWorld {
    let mut world = yard();
    let mut file = world.save();
    let voyage = file.get_mut("voyage").unwrap();
    voyage.set("rocket_cell", at(0));
    voyage.set("rocket_build", 1.0);
    voyage.set("fuel", 1.0);
    voyage.set("loaded_for", Biome::Snow.id());
    world = GameWorld::open(LegacySave { data: file }, PLAYER).unwrap();
    assert_eq!(world.join(guest(PUSHOK, "Пушок")), 1);
    let hatch = center((at(0).x, at(0).y));
    for who in 0..2 {
        as_cat(&mut world, who, |world| world.hero.teleport(hatch));
    }
    world
}

/// Подойти к красной кнопке и нажать её.
fn push_the_button(world: &mut GameWorld, who: usize) {
    let hatch = center((at(0).x, at(0).y));
    as_cat(world, who, |world| {
        let corner = world.room().expect("котик в кабине").corner;
        world.hero.teleport(corner.offset(10.5 * 16.0, -11.0));
    });
    let mut inputs = [Input::default(); 2];
    world.play_turn(&inputs);
    inputs[who].hands.at = hatch;
    inputs[who].touch = true;
    world.play_turn(&inputs);
}

#[test]
fn a_rocket_waits_for_everyone_and_brings_them_together() {
    let mut world = launchpad();
    as_cat(&mut world, 1, |world| {
        world.bag.slots[20] = Stack::new(Item::LAMP, 7);
    });
    press(&mut world, 0, at(0));
    push_the_button(&mut world, 0);
    assert_eq!(world.said, ["На борту 1 из 2 — ждём: Пушок."]);
    assert_eq!(world.voyage.countdown, None);

    press(&mut world, 1, at(0));
    let door = world.cat(1).position;
    push_the_button(&mut world, 1);
    assert!(world.voyage.countdown.is_some());
    // Кто-то выскочил — отсчёт прерван.
    as_cat(&mut world, 1, |world| world.hero.teleport(door));
    press(&mut world, 1, at(0));
    assert_eq!(world.voyage.countdown, None);
    assert!(world.voyage.events.contains(&VoyageEvent::Bailed));

    press(&mut world, 1, at(0));
    push_the_button(&mut world, 0);
    live(&mut world, &[], 17.0);
    assert_eq!((world.land.biome, world.players()), (Biome::Snow, 2));
    assert!(world.voyage.flight.is_none());
    let hatch = world.voyage.rocket.as_ref().unwrap().cell;
    let beside = both(&mut world, |world| {
        let away = world.hero.position.distance_to(center((hatch.x, hatch.y)));
        !world.hero.indoors && away < 32.0
    });
    assert_eq!(beside, [true, true]);
    let lamps = both(&mut world, |world| (world.uid, world.bag.slots[20].count));
    assert_eq!(lamps, [(0, 0), (PUSHOK, 7)]);
}

/// Дома дела найдутся всегда. Но если друг уже в кабине, ждут только второго, и карточка зовёт его к котолёту, пока
/// он не сядет.
#[test]
fn a_friend_in_the_cabin_waits_for_the_last_one() {
    let mut world = launchpad();
    let later = |world: &mut GameWorld, seconds: f64| {
        world.clock.seconds += seconds;
        as_cat(world, 1, |world| world.now(false).unwrap().text)
    };
    let aboard = "Садись в котолёт";
    assert_eq!(later(&mut world, 0.0), aboard);
    assert_ne!(later(&mut world, 301.0), aboard);
    press(&mut world, 0, at(0));
    assert!(world.is_aboard(0));
    for _ in 0..3 {
        assert_eq!(later(&mut world, 301.0), aboard);
    }
}

/// Оба садятся в котолёт и летят, пока край не сменится.
fn fly(world: &mut GameWorld, to: Biome) {
    let rocket = world.voyage.rocket.as_mut().unwrap();
    (rocket.fuel, rocket.hold) = (1.0, Some(to.into()));
    let cell = rocket.cell;
    for who in 0..2 {
        as_cat(world, who, |world| {
            world.hero.teleport(center((cell.x, cell.y)))
        });
        press(world, who, cell);
    }
    push_the_button(world, 0);
    for _ in 0..20 * 60 {
        if world.land.biome == to {
            return;
        }
        world.play_turn(&[]);
    }
    panic!("не долетели до края {to:?}");
}

/// Налёт застал край без котиков. Вернулись — он идёт дальше, и вентиляцию, откуда выйдет тень, слышат оба.
#[test]
fn a_raid_left_behind_hums_to_both() {
    let mut world = launchpad();
    fly(&mut world, Biome::Snow);
    live(&mut world, &[], 6.0);
    let mut parks = world.rest.take("parks");
    let home = parks.get("meadow").and_then(Variant::as_bytes).unwrap();
    let mut home = decode(home).unwrap().data;
    let game = home.get_mut("game").unwrap();
    game.set("raid_phase", RaidStage::On as i64);
    game.set("raid_target", at(-20));
    game.set("raid_remain", 60.0);
    let night = home.get_mut("threat").unwrap();
    night.set("raid_entrance", at(20));
    let mut shade = Variant::Nil;
    shade.set("delay", 1.0);
    night.set("raid_unit", shade);
    parks.set("meadow", encode(&home));
    world.rest.set("parks", parks);

    world.set_course(Biome::Meadow);
    fly(&mut world, Biome::Meadow);
    let hums = |world: &mut GameWorld| both(world, |world| world.ear.hums().len());
    assert_eq!(hums(&mut world), [1, 1]);
    live(&mut world, &[], 1.1);
    assert_eq!((hums(&mut world), world.phantoms.len()), ([0, 0], 1));
}

// ------------------------------------------------------------------ ВХОД И ВЫХОД

/// Что лежит в рюкзаке у нового котика.
fn starter_kit() -> Vec<Stack> {
    let mut world = GameWorld::new(4242, Biome::Meadow, PLAYER);
    world.give_kit();
    world.bag.slots.to_vec()
}

#[test]
fn a_friend_comes_back_to_everything_he_left() {
    let mut world = yard();
    as_cat(&mut world, 1, |world| {
        world.bag.slots[3] = Stack::new(Item::CRYSTAL, 3);
        world.hero.hp = 70.0;
        // Стопка в лапах при выходе ложится в рюкзак.
        world.click(Slot::Bag(3), false);
        assert!(!world.hand.is_empty());
    });
    world.part(PUSHOK);
    assert_eq!((world.players(), world.seat_of(PUSHOK)), (1, None));
    assert!(world.is_open_to_friends());

    // Мир закрыли и открыли, а Пушок всё ждёт. Друг с другим номером его не заберёт.
    let mut world = reopen(&world);
    assert!(!world.is_open_to_friends());
    assert_eq!(world.join(guest(MURA, "Мура")), 1);
    assert_eq!(world.join(guest(PUSHOK, "Пушок")), 2);
    assert_eq!(world.join(guest(PUSHOK, "Пушок")), 2, "второй раз не войти");
    let (hp, crystals, place) = as_cat(&mut world, 2, |world| {
        let crystals = world.bag.count_of(Item::CRYSTAL);
        (world.hero.hp, crystals, world.hero.position)
    });
    assert_eq!((hp, crystals), (70.0, 3));
    assert!(place.distance_to(spot(5)) < 8.0);

    // Мура получила стартовый набор и ушла, ничего не сделав: такую мир не хранит.
    let kit = as_cat(&mut world, 1, |world| world.bag.slots.to_vec());
    assert_eq!(kit, starter_kit());
    world.part(MURA);
    assert_eq!((world.seat_of(PUSHOK), world.players()), (Some(1), 2));
    let file = world.save();
    let players = file
        .get("players")
        .and_then(|players| players.as_dictionary());
    let known = players.unwrap().0.iter().map(|(uid, _)| uid.as_int());
    assert_eq!(known.collect::<Vec<_>>(), [Some(PUSHOK)]);

    world.close_to_friends();
    assert_eq!((world.players(), world.is_open_to_friends()), (1, false));
    assert!(world.save().get("players").is_some());
}

#[test]
fn a_friend_who_left_perished_comes_back_alive_in_the_camp() {
    let mut world = yard();
    perish(&mut world, 1);
    world.part(PUSHOK);
    let mut world = reopen(&world);
    let who = world.join(guest(PUSHOK, "Пушок"));
    let (hp, away) = as_cat(&mut world, who, |world| {
        let away = world.hero.position.distance_to(world.spawn);
        (world.hero.hp, away)
    });
    assert!(hp > 0.0 && away < 32.0);
}

/// Кто вышел и остался в прежнем краю, ждёт там, где сейчас играют.
#[test]
fn a_waiting_friend_flies_with_the_others() {
    let mut world = launchpad();
    as_cat(&mut world, 1, |world| {
        world.bag.slots[20] = Stack::new(Item::LAMP, 7);
    });
    world.part(PUSHOK);
    press(&mut world, 0, at(0));
    push_the_button(&mut world, 0);
    live(&mut world, &[], 17.0);
    assert_eq!(world.land.biome, Biome::Snow);
    let who = world.join(guest(PUSHOK, "Пушок"));
    let lamps = as_cat(&mut world, who, |world| world.bag.slots[20].count);
    assert_eq!(lamps, 7);
}

// ------------------------------------------------------------------ ПОВТОР ДО БИТА

/// Ночь пятого дня, трое котиков бродят, прыгают и копают, каждый по-своему.
fn night_of_three() -> GameWorld {
    let mut world = GameWorld::new(31337, Biome::Meadow, PLAYER);
    world.give_kit();
    (world.clock.day, world.clock.time) = (5, 0.66);
    world.join(guest(PUSHOK, "Пушок"));
    world.join(guest(MURA, "Мура"));
    world
}

fn wander(world: &GameWorld, step: u32) -> [Input; 3] {
    [0, 1, 2].map(|who| {
        let pace = 90 + 40 * who as u32;
        let mut input = walk(step / pace % 2 == 0);
        input.keys.jump = (step + 10 * who as u32) % 50 < 10;
        input.hands.at = world.cat(who).position.offset(20.0, 12.0);
        input.hands.dig = step / 200 % 3 == who as u32;
        input.pulse = step % 700 == 100 * who as u32;
        input
    })
}

/// Команды из окон второго и третьего котика.
fn order(world: &mut GameWorld, step: u32) {
    match step % 300 {
        20 => as_cat(world, 1, |world| drop(world.fulfil(Command::Select(3)))),
        40 => as_cat(world, 2, |world| drop(world.fulfil(Command::ThrowHand(1)))),
        60 => as_cat(world, 1, |world| drop(world.fulfil(Command::Select(0)))),
        _ => {}
    }
}

/// Сколько ночных гостей вышло за это время. Котики тут не гибнут.
fn play(world: &mut GameWorld, steps: std::ops::Range<u32>) -> usize {
    let mut foes = 0;
    for step in steps {
        for who in 0..3 {
            as_cat(world, who, |world| world.hero.hp = world.traits.max_hp);
        }
        order(world, step);
        let inputs = wander(world, step);
        world.play_turn(&inputs);
        foes = foes.max(world.phantoms.len() + world.ninjas.len());
    }
    foes
}

#[test]
fn a_record_of_three_repeats_bit_by_bit_from_any_moment() {
    let mut world = night_of_three();
    let mut foes = 0;
    for start in [0, 900, 1800] {
        foes = foes.max(play(&mut world, start..start + 600));
        let bytes = world.snapshot();
        let mut guest = GameWorld::from_snapshot(&bytes).unwrap();
        assert!(guest.snapshot() == bytes, "снимок с себя");
        play(&mut world, start + 600..start + 900);
        play(&mut guest, start + 600..start + 900);
        assert!(guest.snapshot() == world.snapshot(), "с шага {start}");
    }
    assert!(foes > 0, "ночь пуста");
}

/// Экран каждого котика спрашивает мир о своём: подсказках, зовах, целях. Сам мир от этого не меняется.
#[test]
fn looking_changes_nothing() {
    let mut world = night_of_three();
    play(&mut world, 0..300);
    let before = world.digest();
    for who in 0..3 {
        as_cat(&mut world, who, |world| {
            world.now(who == 1);
            world.target(at(0));
        });
    }
    assert_eq!(world.digest(), before);
}
