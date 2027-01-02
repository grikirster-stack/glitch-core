//! Первые ночи новичка в давнем мире сервера: пока он осваивается, тени, ниндзя и дикие черви его не замечают.
//! Дальше он живёт как все.
use mur_glitch_core::{
    body::center,
    catalog::{
        balance::{NIGHT_END, NIGHT_START},
        Tile,
    },
    chat::Mode,
    hero::Hurt,
    math::Vec2,
    night::Shadow,
    skills::Skills,
    terrain::{Biome, Lands},
    world::{
        save::{decode, encode},
        GameWorld, Guest, Player, Purse, Sower, STEP,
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
/// Номера профилей: Мура живёт тут с первого дня, Пушок пришёл только что.
const MURA: i64 = 77;
const PUSHOK: i64 = 78;
/// Столько дней миру, в который пришёл Пушок.
const LATE: i64 = 1138;

fn guest(uid: i64, nick: &str) -> Guest {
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
        greets: Default::default(),
    }
}

/// Клетка над полом, столько клеток вправо от середины двора.
fn cell(right: i32) -> Cell {
    Cell {
        x: HOME + right,
        y: FLOOR - 1,
    }
}

/// Где в этой клетке стоит котик.
fn spot(right: i32) -> Vec2 {
    Vec2::new(center((HOME + right, 0)).x(), f64::from(FLOOR * 16 - 11))
}

fn as_cat<T>(world: &mut GameWorld, uid: i64, act: impl FnOnce(&mut GameWorld) -> T) -> T {
    world.pass_turn(world.seat_of(uid).unwrap());
    let done = act(world);
    world.share_turn();
    done
}

fn place(world: &mut GameWorld, uid: i64, right: i32) {
    as_cat(world, uid, |world| world.hero.teleport(spot(right)));
}

fn quiet(world: &GameWorld, uid: i64) -> u8 {
    world.cat(world.seat_of(uid).unwrap()).quiet
}

fn hp(world: &GameWorld, uid: i64) -> f64 {
    world.cat(world.seat_of(uid).unwrap()).hp
}

/// Мир сервера: ровный двор в небе, и Мура пришла в него в первый день.
fn young() -> GameWorld {
    let mut world = GameWorld::new(4242, Biome::Meadow, PLAYER);
    for x in HOME - 40..=HOME + 40 {
        for y in 0..FLOOR {
            world.set_tile(x, y, Tile::AIR.0);
        }
        world.set_tile(x, FLOOR, Tile::STEEL.0);
    }
    world.open_to_guests(Mode::Text);
    world.clock.time = 0.3;
    world.join(guest(MURA, "Мура"));
    place(&mut world, MURA, 0);
    world
}

/// Тот же мир через три года, и к Муре пришёл Пушок.
fn old() -> GameWorld {
    let mut world = young();
    world.clock.day = LATE;
    world.join(guest(PUSHOK, "Пушок"));
    world
}

fn live(world: &mut GameWorld, seconds: f64) {
    for _ in 0..(seconds / STEP).round() as usize {
        world.play_turn(&[]);
    }
}

fn meet_dawn(world: &mut GameWorld) {
    let day = world.clock.day;
    world.clock.time = NIGHT_END - 0.0001;
    live(world, 1.0);
    assert!(!world.clock.is_night() && world.clock.day == day + 1);
}

fn reopen(world: &GameWorld) -> GameWorld {
    let file = encode(&world.save());
    let mut world = GameWorld::open(decode(&file).unwrap(), PLAYER).unwrap();
    world.open_to_guests(Mode::Text);
    world
}

/// Тень вышла прямо к новичку, а пошла к той, что стоит дальше.
#[test]
fn shadows_pass_the_newcomer_by() {
    let mut world = old();
    place(&mut world, PUSHOK, 10);
    world.beckon(cell(12), Shadow::Burrower);
    let (full, whole) = (hp(&world, MURA), hp(&world, PUSHOK));
    let is_bitten = (0..40 * 60).any(|_| {
        world.play_turn(&[]);
        hp(&world, MURA) < full
    });
    assert!(is_bitten, "за Мурой тень охотится");
    assert_eq!(hp(&world, PUSHOK), whole);
}

/// Новичок в мире один. Тени бродят сами по себе: к нему их ночь не зовёт, и ни одна не кусает.
#[test]
fn shadows_wander_when_there_is_only_a_newcomer() {
    for kind in [
        Shadow::Echo,
        Shadow::Burrower,
        Shadow::Shade,
        Shadow::Doppel,
    ] {
        let mut world = old();
        world.part(MURA);
        place(&mut world, PUSHOK, 0);
        world.clock.time = NIGHT_START + 0.02;
        world.beckon(cell(9), kind);
        let whole = hp(&world, PUSHOK);
        let mut near = 0;
        for _ in 0..40 * 60 {
            world.play_turn(&[]);
            let at = world.cat(0).position;
            let gaps = world
                .phantoms
                .iter()
                .map(|shade| shade.position.distance_to(at));
            near += i32::from(gaps.fold(f64::INFINITY, f64::min) < 24.0);
        }
        assert_eq!(hp(&world, PUSHOK), whole, "{kind:?}");
        assert!(near < 20 * 60, "{kind:?} стоит над новичком {near} шагов");
    }
}

/// Отряд ниндзя метит в Муру, а звёздочки пролетают сквозь новичка, который встал у неё на дороге.
#[test]
fn ninja_stars_fly_past_the_newcomer() {
    fn hurts(is_new: bool) -> [bool; 2] {
        let mut world = old();
        if !is_new {
            as_cat(&mut world, PUSHOK, |world| world.hero.quiet = 0);
        }
        world.clock.time = NIGHT_START + 0.02;
        world.send_squad(7);
        world.ninjas.truncate(1);
        world.ninjas[0].position = spot(9);
        let mut hurt = [false; 2];
        for _ in 0..20 * 60 {
            // Оба стоят на месте: толчок от звёздочки никого не сдвинет.
            place(&mut world, MURA, 0);
            place(&mut world, PUSHOK, 1);
            for (hurt, uid) in hurt.iter_mut().zip([MURA, PUSHOK]) {
                let full = world.traits.max_hp;
                *hurt |= hp(&world, uid) < full - 1.0;
            }
            world.play_turn(&[]);
        }
        hurt
    }
    assert_eq!(hurts(true), [true, false]);
    assert!(hurts(false)[1], "своего ниндзя замечают");
}

/// Ради новичка ночь не тяжелеет, и отряд идёт не к нему.
#[test]
fn the_night_is_as_hard_as_without_the_newcomer() {
    let squad = |world: &mut GameWorld| {
        world.clock.time = NIGHT_START + 0.02;
        world.send_squad(11);
        let posts = world.ninjas.iter().map(|ninja| ninja.position);
        posts.collect::<Vec<_>>()
    };
    let mut alone = young();
    alone.clock.day = LATE;
    let mut world = old();
    place(&mut world, PUSHOK, 30);
    let (expected, seen) = (squad(&mut alone), squad(&mut world));
    assert!(!expected.is_empty());
    assert_eq!(seen, expected);
    // Остался один новичок — отряд всё же выйдет, но стоит себе в стороне.
    world.ninjas.clear();
    world.part(MURA);
    assert_eq!(squad(&mut world).len(), expected.len());
    let whole = hp(&world, PUSHOK);
    live(&mut world, 20.0);
    assert_eq!(hp(&world, PUSHOK), whole);
}

/// Две ночи прошли — и он тут уже не новенький. Ночь, посреди которой он пришёл, не в счёт.
#[test]
fn a_newcomer_is_no_longer_new_after_two_nights() {
    let mut world = old();
    assert_eq!((quiet(&world, MURA), quiet(&world, PUSHOK)), (0, 2));
    assert!(world.is_newcomer(PUSHOK) && !world.is_newcomer(MURA) && !world.is_newcomer(5));
    for left in [1, 0] {
        world.clock.time = NIGHT_START;
        live(&mut world, 1.0);
        assert!(world.is_newcomer(PUSHOK), "{left}");
        meet_dawn(&mut world);
        assert_eq!(quiet(&world, PUSHOK), left);
    }
    assert!(!world.is_newcomer(PUSHOK));
    meet_dawn(&mut world);
    assert_eq!(quiet(&world, PUSHOK), 0);

    let mut world = young();
    (world.clock.day, world.clock.time) = (LATE, NIGHT_START + 0.1);
    world.join(guest(PUSHOK, "Пушок"));
    assert_eq!(quiet(&world, PUSHOK), 3);
}

/// Вышел, вернулся, мир перезапустили, погиб от падения — он всё ещё новенький.
#[test]
fn a_newcomer_stays_new_until_his_nights_are_over() {
    let mut world = old();
    meet_dawn(&mut world);
    place(&mut world, PUSHOK, 30);
    live(&mut world, 1.0);
    world.part(PUSHOK);
    meet_dawn(&mut world);
    let mut world = reopen(&world);
    world.join(guest(PUSHOK, "Пушок"));
    assert_eq!(
        quiet(&world, PUSHOK),
        1,
        "пока его не было, ночи не считали"
    );
    as_cat(&mut world, PUSHOK, |world| {
        world.hero.invuln = 0.0;
        assert!(world.hero.strike(500.0, Vec2::default(), Hurt::Lava));
    });
    world.play_turn(&[]);
    assert!(world.cats().any(|cat| cat.is_dead()));
    as_cat(&mut world, PUSHOK, |world| world.wake_home());
    assert_eq!(quiet(&world, PUSHOK), 1);
}

/// В первый день тихие ночи общие. У хозяина дома, в мастерской и там, где некого бояться, новеньких нет.
#[test]
fn only_an_old_scary_world_spares_a_newcomer() {
    let mut world = young();
    world.join(guest(PUSHOK, "Пушок"));
    assert_eq!(quiet(&world, PUSHOK), 0);

    let mut home = GameWorld::new(4242, Biome::Meadow, PLAYER);
    home.clock.day = LATE;
    home.open_to_friends(Mode::Text);
    home.join(guest(PUSHOK, "Пушок"));
    assert_eq!(quiet(&home, PUSHOK), 0);

    // Со второго дня общей остаётся одна ночь, и у новичка счёт уже свой.
    let mut world = young();
    world.clock.day = 2;
    world.join(guest(PUSHOK, "Пушок"));
    assert_eq!(quiet(&world, PUSHOK), 2);
}
