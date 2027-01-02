//! Налёты игроков друг на друга и ловушки у копилок (ADR-034, «Налёт» и «Ловушка»). Сверки с игрой у налётов нет:
//! игра считает их только на хосте сети, поэтому правила из scripts/world/neighbor_fair.gd проверяют здесь.
use mur_glitch_core::{
    body::center,
    catalog::{Machine, Tile},
    chat::Mode,
    fair::{Phase, RaidMode},
    godot::Variant,
    legacy_save::LegacySave,
    math::Vec2,
    skills::Skills,
    terrain::{Biome, Lands},
    world::{
        work::{Deal, Row},
        Command, FairAct, FairRule, GameWorld, Guest, Input, Outcome, Player, Purse, Sower, Work,
        STEP,
    },
    worldgen::Cell,
};

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};
/// Ряд пола и середина двора: в небе, в стороне от лагеря и домов.
const FLOOR: i32 = 24;
const HOME: i32 = 450;
/// Номера профилей друзей.
const PUSHOK: i64 = 77;
const MURA: i64 = 78;
/// Копилки хозяина мира и Пушка.
const OWN_PAIL: i32 = -20;
const HIS_PAIL: i32 = 20;
const CHANGED: &str = "Ярмарка изменилась. Загляни в журнал.";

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

fn as_cat<T>(world: &mut GameWorld, who: usize, act: impl FnOnce(&mut GameWorld) -> T) -> T {
    world.pass_turn(who);
    let done = act(world);
    world.share_turn();
    done
}

fn attend(world: &mut GameWorld, act: FairAct) -> Result<String, String> {
    match world.fulfil(Command::Trade(Deal::Fair(act))) {
        Outcome::Trade(Some(answer)) => answer,
        other => panic!("{other:?}"),
    }
}

/// Прожить столько секунд. Ответ — что котик, чей ход, услышал о налётах и ловушках: ночь говорит и о своём.
fn live(world: &mut GameWorld, seconds: f64) -> Vec<String> {
    const OURS: [&str; 4] = [
        "Налёт удался",
        "Налёт сорвался",
        "Ловушка",
        "Свои постройки",
    ];
    let mut said = Vec::new();
    for _ in 0..(seconds / STEP).round() as usize {
        let inputs = vec![Input::default(); world.players()];
        world.play_turn(&inputs);
        said.append(&mut world.said);
    }
    said.retain(|line| OURS.iter().any(|ours| line.starts_with(ours)));
    said
}

/// Дожить до рассвета.
fn dawn(world: &mut GameWorld) {
    let day = world.clock.day;
    world.clock.time = 0.0399;
    for _ in 0..600 {
        live(world, STEP);
        if world.clock.day > day {
            return;
        }
    }
    panic!("рассвета нет")
}

fn pail(world: &mut GameWorld, right: i32, fish: i32) -> usize {
    world
        .build(Machine::Pail, at(right))
        .expect("место свободно");
    let i = world.building_at(at(right)).unwrap();
    let Work::Pail(pail) = &mut world.buildings[i].work else {
        panic!("это копилка")
    };
    pail.fish = fish;
    i
}

fn fish(world: &GameWorld, i: usize) -> i32 {
    world.pail(i).unwrap().fish
}

/// Строки раздела ярмарки: название и слова.
fn fair_rows(world: &GameWorld) -> Vec<Row> {
    let board = world.farm_board();
    let fair = board
        .sections
        .into_iter()
        .find(|section| section.title == "ЯРМАРКА");
    fair.expect("раздел ярмарки").rows
}

fn has_text(rows: &[Row], text: &str) -> bool {
    rows.iter().any(|row| row.text == text)
}

/// Двор в небе. Хозяин мира Мура и Пушок на ярмарке, у каждого своя копилка, у Пушка в ней 10 рыбок. Оба разрешили
/// налёты, рассвет их включил, и Пушок ушёл. Ночь, Мура стоит у копилки Пушка.
struct Raid {
    world: GameWorld,
    own: usize,
    his: usize,
}

fn yard(seed: i64) -> GameWorld {
    let mut world = GameWorld::new(seed, Biome::Meadow, PLAYER);
    for x in HOME - 40..=HOME + 40 {
        for y in 0..FLOOR {
            world.set_tile(x, y, Tile::AIR.0);
        }
        world.set_tile(x, FLOOR, Tile::STEEL.0);
    }
    (world.clock.day, world.clock.time) = (2, 0.3);
    world.set_fair_rule(FairRule::Fair);
    world
}

fn ready(his_fish: i32) -> Raid {
    let mut world = yard(4242);
    world.sower.nick = "Мура".into();
    world.hero.teleport(spot(-10));
    attend(&mut world, FairAct::Join).expect("место дворам есть");
    assert_eq!(world.join(guest(PUSHOK, "Пушок")), 1);
    let his = as_cat(&mut world, 1, |world| {
        world.hero.teleport(spot(10));
        attend(world, FairAct::Join).expect("второй двор");
        pail(world, HIS_PAIL, his_fish)
    });
    let own = pail(&mut world, OWN_PAIL, 0);
    for who in [0, 1] {
        let allowed = as_cat(&mut world, who, |world| {
            attend(world, FairAct::AllowRaids(true))
        });
        assert_eq!(allowed, Ok(String::new()));
    }
    dawn(&mut world);
    world.part(PUSHOK);
    world.clock.time = 0.9;
    world.hero.teleport(spot(HIS_PAIL - 2));
    Raid { world, own, his }
}

fn his_yard(world: &GameWorld) -> u32 {
    world.fair.id_of(PUSHOK).expect("двор Пушка")
}

#[test]
fn raids_open_after_the_next_dawn_and_close_at_once() {
    let mut world = yard(4242);
    attend(&mut world, FairAct::Join).unwrap();
    // Одному в мире налёты ни к чему.
    assert_eq!(
        attend(&mut world, FairAct::AllowRaids(true)),
        Err(CHANGED.into())
    );
    assert!(!has_text(
        &fair_rows(&world),
        "Налёты включатся после сыгранного рассвета."
    ));

    world.join(guest(PUSHOK, "Пушок"));
    let rows = fair_rows(&world);
    let allow = rows
        .iter()
        .find(|row| row.name == "Разрешить налёты")
        .expect("кнопка");
    assert_eq!(
        allow.text,
        "Сейчас выключены. По согласию обеих сторон: до 3 рыбок ночью, пока хозяина нет."
    );
    assert_eq!(allow.deal, Some(Deal::Fair(FairAct::AllowRaids(true))));
    assert_eq!(
        attend(&mut world, FairAct::AllowRaids(true)),
        Ok(String::new())
    );
    assert_eq!(world.my_yard().unwrap().raid.mode, RaidMode::Queued);
    let rows = fair_rows(&world);
    assert!(rows.iter().any(|row| row.name == "Отменить"));
    assert_eq!(
        attend(&mut world, FairAct::AllowRaids(true)),
        Err(CHANGED.into())
    );
    // Передумал до рассвета — и снова решился.
    assert_eq!(
        attend(&mut world, FairAct::AllowRaids(false)),
        Ok(String::new())
    );
    assert_eq!(world.my_yard().unwrap().raid.mode, RaidMode::Safe);
    attend(&mut world, FairAct::AllowRaids(true)).unwrap();

    dawn(&mut world);
    assert_eq!(world.my_yard().unwrap().raid.mode, RaidMode::On);
    let rows = fair_rows(&world);
    let forbid = rows
        .iter()
        .find(|row| row.name == "Запретить налёты")
        .expect("кнопка");
    assert_eq!(
        forbid.text,
        "Запрет действует сразу и не завершает вражду. Оплаченный сторож защищает копилку."
    );
    for tip in [
        "Для налёта нужна своя копилка со свободным местом.",
        "Защитит и ловушка — схема «Охрана двора» в тетради схем: волна срывает налёт до рассвета.",
        "Красный луч на копилке — замок: налётчик унесёт одну рыбку, а не три.",
    ] {
        assert!(has_text(&rows, tip), "{tip}");
    }
    assert_eq!(
        attend(&mut world, FairAct::AllowRaids(false)),
        Ok(String::new())
    );
    assert_eq!(world.my_yard().unwrap().raid.mode, RaidMode::Safe);
}

#[test]
fn seven_seconds_at_the_pail_carry_three_fish_and_start_a_feud() {
    let Raid {
        mut world,
        own,
        his,
    } = ready(10);
    let target = his_yard(&world);
    let host = world.fair.id_of(0).unwrap();
    // Таблица ведёт к его копилке и зовёт в налёт.
    let rows = fair_rows(&world);
    let route = rows
        .iter()
        .find(|row| row.name == "Пушок (нет в сети)")
        .expect("строка Пушка");
    assert_eq!(route.cell, Some(at(HIS_PAIL)));
    let raid = rows
        .iter()
        .find(|row| row.name == "Налёт")
        .expect("кнопка налёта");
    assert_eq!(raid.text, "Ночью у копилки котика Пушок · 7 с · вражда");
    assert_eq!(raid.deal, Some(Deal::Fair(FairAct::Raid(target))));

    world.clock.time = 0.5;
    assert_eq!(
        attend(&mut world, FairAct::Raid(target)),
        Err("Для налёта дождись ночи.".into())
    );
    world.clock.time = 0.9;
    assert_eq!(
        attend(&mut world, FairAct::Raid(target)),
        Ok("Налёт! Оставайся у копилки 7 секунд.".into())
    );
    assert_eq!(
        attend(&mut world, FairAct::Raid(target)),
        Err(CHANGED.into()),
        "уже идёт"
    );
    assert!(live(&mut world, 6.9).is_empty());
    assert_eq!(fish(&world, his), 10);
    assert_eq!(live(&mut world, 0.2), ["Налёт удался! В твоей копилке +3."]);
    assert_eq!((fish(&world, his), fish(&world, own)), (7, 3));

    let victim = world.fair.yard(target).unwrap();
    assert_eq!(
        (victim.raid.taken, victim.raid.raider.as_str()),
        (3, "Мура")
    );
    assert_eq!(victim.raid.day, world.clock.day);
    assert!(victim.raid.rests && victim.raid.is_news);
    assert_eq!((victim.feud.phase, victim.feud.rival), (Phase::Ready, host));
    let mine = world.my_yard().unwrap();
    assert_eq!((mine.feud.phase, mine.feud.rival), (Phase::Ready, target));
    assert_eq!(mine.raid.own, world.clock.day);
    assert!(world.fair.has_invited(0));

    // Второй раз за смену нельзя, а запретить налёты — только через рассвет.
    world.hero.teleport(spot(HIS_PAIL - 2));
    assert_eq!(
        attend(&mut world, FairAct::Raid(target)),
        Err(CHANGED.into())
    );
    let rows = fair_rows(&world);
    assert!(has_text(
        &rows,
        "Налёты разрешены. Ты ходил в налёт — запретить их можно через рассвет."
    ));
    assert!(!rows.iter().any(|row| row.name == "Налёт"));
    assert_eq!(
        attend(&mut world, FairAct::AllowRaids(false)),
        Err("Был налёт — теперь очередь соседа. Запретить налёты можно через рассвет.".into())
    );

    // Пушок вернулся: строка о налёте одна, и журнал о нём помнит.
    let who = world.join(guest(PUSHOK, "Пушок"));
    let said = as_cat(&mut world, who, |world| core::mem::take(&mut world.said));
    let news = "Пока тебя не было — налёт · Мура · из копилки унесено 3. Идёт вражда — выбери дело на завтра в журнале \
                хозяйства.";
    assert_eq!(
        said.iter().filter(|line| line.as_str() == news).count(),
        1,
        "{said:?}"
    );
    let rows = as_cat(&mut world, who, |world| fair_rows(world));
    let last = format!(
        "Последний налёт · день {} · Мура · из копилки унесено 3.",
        world.clock.day
    );
    assert!(has_text(&rows, &last), "{rows:?}");
    assert!(has_text(
        &rows,
        "Передышка после налёта: копилки под защитой до конца полной смены."
    ));
}

#[test]
fn a_raid_fails_when_the_raider_steps_away() {
    let Raid { mut world, his, .. } = ready(10);
    let target = his_yard(&world);
    attend(&mut world, FairAct::Raid(target)).unwrap();
    live(&mut world, 3.0);
    world.hero.teleport(spot(0));
    assert_eq!(live(&mut world, 0.1), ["Налёт сорвался."]);
    assert!(live(&mut world, 8.0).is_empty());
    assert_eq!(fish(&world, his), 10);
    // Неудачный налёт не в счёт: можно снова.
    world.hero.teleport(spot(HIS_PAIL + 2));
    assert!(attend(&mut world, FairAct::Raid(target)).is_ok());
}

#[test]
fn wages_stay_and_a_red_beam_locks_two_fish_of_three() {
    let Raid { mut world, his, .. } = ready(3);
    let target = his_yard(&world);
    assert_eq!(
        attend(&mut world, FairAct::Raid(target)),
        Err("Свободных рыбок нет. Запас на зарплаты защищён.".into())
    );
    assert!(!fair_rows(&world).iter().any(|row| row.name == "Налёт"));
    world.hero.teleport(spot(0));
    assert_eq!(
        attend(&mut world, FairAct::Raid(target)),
        Err("Подойди к чужой копилке на три клетки.".into())
    );

    // Красный луч на копилке — замок: одна рыбка.
    let Work::Pail(bank) = &mut world.buildings[his].work else {
        panic!("копилка")
    };
    bank.fish = 10;
    world.build(Machine::Burner, at(HIS_PAIL - 3)).unwrap();
    let burner = world.building_at(at(HIS_PAIL - 3)).unwrap();
    let Work::Burner(flame) = &mut world.buildings[burner].work else {
        panic!("горелка")
    };
    (flame.color, flame.left) = (mur_glitch_core::beams::RED, 60.0);
    live(&mut world, 0.5);
    assert!(world.is_pail_locked(his));
    world.hero.teleport(spot(HIS_PAIL + 2));
    assert_eq!(
        attend(&mut world, FairAct::Raid(target)),
        Ok("Копилка под замком: унесёшь не больше одной рыбки. Оставайся рядом 7 секунд.".into())
    );
    assert_eq!(live(&mut world, 7.1), ["Налёт удался! В твоей копилке +1."]);
    assert_eq!(fish(&world, his), 9);
}

#[test]
fn a_wave_at_his_pail_closes_the_yard_until_dawn() {
    let Raid { mut world, his, .. } = ready(10);
    let target = his_yard(&world);
    attend(&mut world, FairAct::Raid(target)).unwrap();
    // Заряд рядом: волна накрывает налётчика, налёт сорван.
    world.build(Machine::Dynamite, at(HIS_PAIL - 4)).unwrap();
    world.touch(at(HIS_PAIL - 4), false);
    world.touch(at(HIS_PAIL - 4), true);
    let said = live(&mut world, 3.5);
    let line = "Ловушка! Взрывная волна сорвала налёт. До рассвета этот двор для тебя закрыт.";
    assert_eq!(said, [line]);
    assert_eq!(fish(&world, his), 10);
    let victim = world.fair.yard(target).unwrap();
    assert_eq!(
        (victim.raid.trapped.as_str(), victim.raid.trap_day),
        ("Мура", world.clock.day)
    );
    assert!(victim.raid.is_trap_news);
    assert_eq!(victim.feud.phase, Phase::Free, "ловушка вражды не начинает");
    world.hero.teleport(spot(HIS_PAIL - 2));
    assert_eq!(
        attend(&mut world, FairAct::Raid(target)),
        Err("Ловушка тебя спугнула: к этому двору до рассвета не подойти.".into())
    );
    assert!(!fair_rows(&world).iter().any(|row| row.name == "Налёт"));

    // Книга помнит ловушку до рассвета.
    let file = world.save();
    let fair = file.get("game").unwrap().get("neighbor_fair").unwrap();
    let trapped = Variant::Dictionary(mur_glitch_core::godot::Dictionary(vec![(
        Variant::Int(0),
        [i64::from(target)].into_iter().collect(),
    )]));
    assert_eq!(fair.get("trapped"), Some(&trapped));
    let again = GameWorld::open(LegacySave { data: file.clone() }, PLAYER).unwrap();
    let saved = again.save();
    let fair = saved.get("game").unwrap().get("neighbor_fair").unwrap();
    assert_eq!(fair.get("trapped"), Some(&trapped));

    // Хозяин вернулся — строка о ловушке, а налётчику на рассвете двор снова открыт.
    let who = world.join(guest(PUSHOK, "Пушок"));
    let said = as_cat(&mut world, who, |world| core::mem::take(&mut world.said));
    let news = "Пока тебя не было — ловушка сработала · Мура · налёт сорван.";
    assert!(said.iter().any(|line| line == news), "{said:?}");
    dawn(&mut world);
    let file = world.save();
    let fair = file.get("game").unwrap().get("neighbor_fair").unwrap();
    assert_eq!(fair.get("trapped"), None);
}

#[test]
fn a_stranger_sensor_names_who_ran_from_the_fuse() {
    let mut world = yard(4242);
    world.sower.nick = "Мура".into();
    world.hero.teleport(spot(-10));
    attend(&mut world, FairAct::Join).unwrap();
    world.join(guest(PUSHOK, "Пушок"));
    // Пушок ставит у копилки «Охрану двора»: датчик «ЧУЖОЙ», горелку и заряд под её лучом.
    let (sensor, burner) = as_cat(&mut world, 1, |world| {
        world.hero.teleport(spot(10));
        attend(world, FairAct::Join).unwrap();
        pail(world, HIS_PAIL, 10);
        world.build(Machine::Sensor, at(HIS_PAIL + 1)).unwrap();
        let sensor = world.building_at(at(HIS_PAIL + 1)).unwrap();
        while world.beams.placed()[sensor].dir != 4 {
            world.turn(sensor).unwrap();
        }
        world.build(Machine::Burner, at(HIS_PAIL + 3)).unwrap();
        world.build(Machine::Dynamite, at(HIS_PAIL + 5)).unwrap();
        (sensor, world.building_at(at(HIS_PAIL + 3)).unwrap())
    });
    pail(&mut world, OWN_PAIL, 0);
    for who in [0, 1] {
        as_cat(&mut world, who, |world| {
            attend(world, FairAct::AllowRaids(true))
        })
        .unwrap();
    }
    dawn(&mut world);
    world.part(PUSHOK);
    world.clock.time = 0.9;
    let target = his_yard(&world);

    // Мура у копилки: датчик его видит. Луч зажёг фитиль, и Мура убежал далеко от волны.
    world.hero.teleport(spot(HIS_PAIL - 2));
    live(&mut world, 0.5);
    assert!(matches!(
        world.beams.placed()[sensor].device,
        mur_glitch_core::beams::Device::Gate { open: true, .. }
    ));
    let Work::Burner(flame) = &mut world.buildings[burner].work else {
        panic!("горелка")
    };
    (flame.color, flame.left) = (mur_glitch_core::beams::RED, 60.0);
    live(&mut world, 0.5);
    let fuse = world
        .building_at(at(HIS_PAIL + 5))
        .and_then(|i| world.charge_at(i))
        .unwrap();
    assert!(fuse.burns(), "луч зажёг фитиль");
    world.hero.teleport(spot(-30));
    let said = live(&mut world, 3.5);
    let line = "Ловушка! Тебя заметил датчик у чужой копилки, и заряд сработал. До рассвета этот двор для тебя закрыт.";
    assert_eq!(said, [line]);
    world.hero.teleport(spot(HIS_PAIL - 2));
    assert_eq!(
        attend(&mut world, FairAct::Raid(target)),
        Err("Ловушка тебя спугнула: к этому двору до рассвета не подойти.".into())
    );
}

#[test]
fn on_a_server_own_buildings_by_his_pail_close_the_yard() {
    let mut world = yard(31337);
    world.open_to_guests(Mode::Text);
    assert_eq!(world.join(guest(PUSHOK, "Пушок")), 0);
    assert_eq!(world.join(guest(MURA, "Мура")), 1);
    let his = as_cat(&mut world, 0, |world| {
        world.hero.teleport(spot(10));
        attend(world, FairAct::Join).unwrap();
        pail(world, HIS_PAIL, 10)
    });
    as_cat(&mut world, 1, |world| {
        world.hero.teleport(spot(-10));
        attend(world, FairAct::Join).unwrap();
        pail(world, OWN_PAIL, 0);
        // Свой сундук в 15 клетках от его копилки.
        world.build(Machine::Chest, at(HIS_PAIL - 15)).unwrap();
    });
    for who in [0, 1] {
        as_cat(&mut world, who, |world| {
            attend(world, FairAct::AllowRaids(true))
        })
        .unwrap();
    }
    dawn(&mut world);
    world.part(PUSHOK);
    world.clock.time = 0.9;
    let target = his_yard(&world);
    assert_eq!(world.players(), 1);
    world.hero.teleport(spot(HIS_PAIL - 2));
    assert_eq!(
        attend(&mut world, FairAct::Raid(target)),
        Err(String::new())
    );
    let line =
        "Свои постройки у чужой копилки мешают её защите. До рассвета этот двор для тебя закрыт.";
    assert_eq!(world.said, [line]);
    assert_eq!(
        attend(&mut world, FairAct::Raid(target)),
        Err("Ловушка тебя спугнула: к этому двору до рассвета не подойти.".into())
    );
    assert_eq!(fish(&world, his), 10);
    // Хозяину записи нет: ловушка не срабатывала.
    assert!(world.fair.yard(target).unwrap().raid.trapped.is_empty());
}
