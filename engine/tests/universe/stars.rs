//! Звёзды стучат и во вселенной: одна на всех, а летят к ней те, кто сел в котолёт (docs/adr/0039-answer-me.md, глава 6).
//! Дорогу одного котика от стука до дерева проверяет `afar.rs`, дружбу с котёнком — `star.rs`.
use super::*;
use mur_glitch_core::{
    afar::Quirk,
    catalog::balance::DUSK_START,
    echo::song::Song,
    math::Vec2,
    paws::Hands,
    world::{Outcome, StarPhase as Phase},
    yard,
};

const KLYOPA: i64 = 13;
const TIM: i64 = 14;

/// Звезда, на которой прыгают выше.
fn star() -> Name {
    let mut names = (0..).map_while(Name::numbered);
    let found = names.find(|name| name.quirk() == Quirk::Springy);
    found.expect("такая есть")
}

/// Котёнок Мурры знает все семь имён, а в новом мире растёт семечко: дальше стучат звёзды.
pub fn whole_song() -> Song {
    let mut song = Song::default();
    (song.color, song.beats) = (SCALE[0], 2);
    (song.awake, song.fallen) = (true, true);
    for (i, shape) in Shape::ALL.into_iter().enumerate().take(7).skip(1) {
        song.remember(shape);
        assert!(song.learn(shape, SCALE[i], &[SCALE[i], SCALE[0], SCALE[i]]));
    }
    assert!(song.plant(SCALE[2]));
    // Хор своё слово уже услышал: вечера свободны для звёзд.
    song.said.word = mur_glitch_core::afar::Name::numbered(0);
    song
}

/// Мурград, где ждут звёзд, и Снег, где играет Клёпа.
fn sky() -> [GameWorld; 2] {
    let mut home = town();
    home.knock.stage = KnockStage::Done;
    home.echo.song = whole_song();
    let mut snow = home.open_land(SNOW, None).unwrap();
    let guests = vec![join(&snow, KLYOPA, "Клёпа")];
    turn(&mut snow, guests, &[]);
    [home, snow]
}

/// Раз в секунду сервер рассказывает каждому, что нашли в остальных краях.
#[track_caller]
fn share<const N: usize>(worlds: [&mut GameWorld; N]) {
    let mut all = Common::default();
    for world in &worlds {
        all.absorb(&world.common());
    }
    for world in worlds {
        if world.uid_of(0) == 0 {
            // Здесь никого: край узнает об этом, когда проснётся.
            world.share_common(&all);
        } else if world.common().lacks(&all) {
            turn(world, vec![Crossing::Common(all.clone().into())], &[]);
        }
        let known = world.common();
        assert!(!known.lacks(&all), "{known:?}\n{all:?}");
    }
}

/// Нажать E там, куда этот котик показывает.
fn press(world: &mut GameWorld, uid: i64, at: Vec2) {
    let who = world.seat_of(uid).unwrap();
    let mut inputs = vec![Input::default(); world.players()];
    inputs[who].touch = true;
    inputs[who].hands = Hands {
        at,
        ..Hands::default()
    };
    world.take_turn(&Turn {
        unix: NOW,
        crossings: Vec::new(),
        inputs,
        deeds: Vec::new(),
    });
    world.share_turn();
    turn(world, Vec::new(), &[]);
}

/// Подойти к колокольчику двора и нажать E.
fn ring(world: &mut GameWorld, uid: i64) {
    let bell = yard::bell_center(world.land.camp);
    as_cat(world, uid, |world| {
        world.hero.teleport(bell.offset(-6., 0.));
    });
    turn(world, Vec::new(), &[]);
    press(world, uid, bell);
}

/// Подходить к котёнку и делать то, чего он ждёт, пока он не подружится.
fn befriend(world: &mut GameWorld, uid: i64) {
    for _ in 0..20 {
        let at = world.pal.as_ref().unwrap().at.offset(10., -11.);
        as_cat(world, uid, |world| {
            world.bag.slots[0] = Stack::new(Item::APPLE, 3);
            world.hero.teleport(at);
        });
        turn(world, Vec::new(), &[]);
        let body = world.pal.as_ref().unwrap().body();
        press(world, uid, body);
        if world.pal.as_ref().unwrap().is_friend {
            return;
        }
        live(world, 1.5);
    }
    panic!("не подружились: {:?}", world.pal);
}

fn jump(world: &mut GameWorld, uid: i64) -> f64 {
    as_cat(world, uid, |world| world.traits.world_jump)
}

/// Что этому котику советует карточка «Сейчас».
fn card(world: &mut GameWorld, uid: i64) -> String {
    let card = as_cat(world, uid, |world| world.now(false));
    card.map(|card| card.text).unwrap_or_default()
}

#[test]
fn a_star_is_one_for_all_and_a_rider_brings_its_bell_home() {
    let [mut home, mut snow] = sky();
    let name = star();

    // Сумерки. Стучит она над Мурградом, а знают о ней везде.
    home.clock.time = DUSK_START;
    let said = live(&mut home, 5.);
    let calls = said
        .iter()
        .filter(|line| line.contains("в небе мигает звезда"));
    assert_eq!(calls.count(), 2, "{said:?}");
    share([&mut home, &mut snow]);
    assert_eq!(
        (home.afar.phase, snow.afar.phase),
        (Phase::Calls, Phase::Calls)
    );
    assert!(snow.sees_round() && !snow.sees_star(), "ей ещё не ответили");
    assert_eq!(card(&mut home, PUSHOK), "Ответь звезде");

    // Отвечает ей Пушок, а имя даёт Клёпа: в Снегу звезду видно с карты в кабине.
    ring(&mut home, PUSHOK);
    live(&mut home, 6.);
    share([&mut home, &mut snow]);
    load(&mut snow, HOME);
    enter(&mut snow, KLYOPA);
    let is_named = as_cat(&mut snow, KLYOPA, |world| {
        world.fulfil(Command::NameStar(name))
    });
    assert_eq!(is_named, Outcome::Is(true));
    share([&mut home, &mut snow]);
    assert_eq!(
        (home.afar.phase, home.afar.name()),
        (Phase::Named, Some(name))
    );
    assert!(home.can_fly(Port::Star(name)) && !snow.can_fly(Port::Star(name)));

    // Летит Мура, а Пушок остаётся дома.
    load(&mut home, Port::Star(name));
    let said = launch(&mut home, MURA);
    let start = format!(
        "Рейс к звезде «{}»! Кто в кабине — летит. 10… 9… 8…",
        name.title()
    );
    assert!(said.contains(&start), "{said:?}");
    let (to, mura) = home.traveler(MURA).expect("она летит");
    assert_eq!((to, mura.from), (Port::Star(name), HOME));
    turn(&mut home, vec![Crossing::Part(MURA)], &[]);
    live(&mut home, 4.);
    assert!(home.voyage.rocket.is_none() && !home.voyage.visited.contains(&name.land()));
    let mut far = home.open_land(to, None).unwrap();
    assert!(far.is_star() && far.is_served() && far.is_universe);
    assert_eq!(far.voyage.visited, home.voyage.visited, "звезда — не край");
    turn(&mut far, vec![Crossing::Land(mura.into())], &[]);
    let rocket = far.voyage.rocket.as_ref().unwrap();
    assert_eq!(
        (rocket.fuel, rocket.hold),
        (1., Some(HOME)),
        "домой — когда захочет"
    );
    let chests = far
        .buildings
        .iter()
        .filter_map(|building| building.chest.as_ref());
    let treats: u32 = chests
        .flat_map(|chest| &chest.slots)
        .map(|slot| slot.count)
        .sum();
    assert_eq!(treats, 12 + 2 + 4, "гостинцы ждут у котолёта");
    assert!(jump(&mut far, MURA) > 1.4, "причуда звезды");
    live(&mut far, 1.);
    assert_eq!(card(&mut far, MURA), "Возьми гостинцы с собой");

    // Подружились. Колокольчик у Муры, и дома о нём ещё не знают.
    let guests = vec![join(&far, TIM, "Тим")];
    turn(&mut far, guests, &[]);
    befriend(&mut far, MURA);
    share([&mut home, &mut snow, &mut far]);
    assert_eq!(
        (home.afar.phase, far.afar.phase),
        (Phase::Named, Phase::Found)
    );

    // Она улетает, а Тиму остаётся такой же котолёт.
    launch(&mut far, MURA);
    let (to, mura) = far.traveler(MURA).unwrap();
    assert_eq!((to, mura.from), (HOME, Port::Star(name)));
    turn(&mut far, vec![Crossing::Part(MURA)], &[]);
    assert_ne!(card(&mut far, TIM), "Котолёт в полёте", "летит не он");
    let age = far.pal.as_ref().unwrap().time;
    let said = live(&mut far, 3.2);
    let age = far.pal.as_ref().unwrap().time - age;
    assert!(age > 3., "котёнок с Тимом не замирает: {age}");
    assert!(
        !said.iter().any(|line| line.contains("Посадка")),
        "{said:?}"
    );
    let said = turn(&mut home, vec![Crossing::Land(mura.into())], &[]);
    let lands = format!("Мура прилетает со звезды «{}»!", name.title());
    assert_eq!(said[0], [lands]);
    assert_eq!(jump(&mut home, MURA), 1., "причуда осталась на звезде");
    assert_eq!(home.afar.phase, Phase::Found);

    // Вешает его Пушок, а второй такой же, у Тима, дереву уже не нужен.
    for uid in [MURA, PUSHOK] {
        assert_eq!(card(&mut home, uid), "Повесь колокольчик на дерево");
    }
    ring(&mut home, PUSHOK);
    assert_eq!((home.afar.count(), home.afar.phase), (1, Phase::Quiet));
    launch(&mut far, TIM);
    let (_, tim) = far.traveler(TIM).unwrap();
    turn(&mut far, vec![Crossing::Part(TIM)], &[]);
    turn(&mut home, vec![Crossing::Land(tim.into())], &[]);
    assert_eq!((home.afar.count(), home.afar.phase), (1, Phase::Quiet));
    share([&mut home, &mut snow, &mut far]);
    for world in [&snow, &far] {
        assert_eq!((world.afar.count(), world.afar.phase), (1, Phase::Quiet));
    }

    // Звезда ждёт в файле вселенной, и котёнок помнит друзей.
    let far = home.open_land(Port::Star(name), Some(&encode(&far.save())));
    assert!(far.unwrap().pal.unwrap().is_friend);
}

/// Котик вышел из игры прямо на звезде. Дома помнят, куда он улетел, а рюкзак его там.
#[test]
fn a_cat_may_sleep_on_a_star() {
    let [mut home, _] = sky();
    let name = star();
    home.befriend_star(name);
    let mut file = home.save();
    let game = file.get_mut("game").unwrap();
    game.get_mut("afar").unwrap().set("phase", 3);
    let mut home = GameWorld::open(decode(&encode(&file)).unwrap(), PLAYER).unwrap();
    home.unix = NOW;
    home.open_to_guests(Mode::Text);
    home.join_universe();
    let guests = vec![join(&home, MURA, "Мура")];
    turn(&mut home, guests, &[]);
    load(&mut home, Port::Star(name));
    launch(&mut home, MURA);
    let (to, mura) = home.traveler(MURA).unwrap();
    let mut far = home.open_land(to, None).unwrap();
    turn(&mut home, vec![Crossing::Part(MURA)], &[]);
    turn(&mut far, vec![Crossing::Land(mura.into())], &[]);
    turn(&mut far, vec![Crossing::Part(MURA)], &[]);
    assert_eq!(
        (far.residents(), home.residents()),
        (vec![MURA], vec![PUSHOK])
    );
    let mut far = home.open_land(to, Some(&encode(&far.save()))).unwrap();
    assert_eq!(far.residents(), [MURA]);
    let guests = vec![join(&far, MURA, "Мура")];
    turn(&mut far, guests, &[]);
    assert!(jump(&mut far, MURA) > 1.4);
    launch(&mut far, MURA);
    assert_eq!(far.traveler(MURA).unwrap().0, HOME);
}

/// В двух краях звезду назвали в одну и ту же секунду. Имя у неё будет одно, и у всех одно и то же.
#[test]
fn two_names_in_one_second_become_one() {
    let [mut home, mut snow] = sky();
    home.clock.time = DUSK_START;
    live(&mut home, 5.);
    ring(&mut home, PUSHOK);
    share([&mut home, &mut snow]);
    load(&mut snow, HOME);
    load(&mut home, SNOW);
    enter(&mut snow, KLYOPA);
    enter(&mut home, MURA);
    let names = [40, 7].map(|number| Name::numbered(number).unwrap());
    let is_named = |world: &mut GameWorld, uid, name| {
        let done = as_cat(world, uid, |world| world.fulfil(Command::NameStar(name)));
        assert_eq!(done, Outcome::Is(true));
    };
    is_named(&mut snow, KLYOPA, names[0]);
    is_named(&mut home, MURA, names[1]);
    share([&mut home, &mut snow]);
    assert_eq!(home.afar.name(), snow.afar.name());
    assert!(names.contains(&home.afar.name().unwrap()));
}
