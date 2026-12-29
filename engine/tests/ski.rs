//! Санки, лыжи и сноуборд глазами игрока. Покадрово езду сверяют examples/verify_hero.rs
//! и verify_ski.rs, а по снежным крышам — verify_climb.rs.
use mur_glitch_core::{
    canvas::{Canvas, Draw},
    cat::{Look, Mood, Outfit, Pose, Stance},
    catalog::{
        balance::{FALL_SAFE_TILES, SKI_GEAR},
        Item, Machine, Tile,
    },
    godot::Variant,
    hero::{Hero, Keys, SPEED},
    houses::Ledges,
    inventory::Stack,
    legacy_save::LegacySave,
    math::Vec2,
    nap::{self, Doze, Kit},
    skills::Skills,
    skis::{Ride, Stand},
    sound::Sound,
    terrain::Biome,
    world::{save, Best, GameWorld, Input, Player, Run, STEP},
    worldgen::Cell,
};

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};
/// Трасса в небе: площадка, спуск в десять клеток, выкат, трамплин, пропасть и пол под ней.
const START: i32 = 104;
const TOP: i32 = 20;
const SLOPE: i32 = 10;
const LIP: i32 = 121;
const FLOOR: i32 = 45;
const NOTHING: Keys = Keys {
    left: false,
    right: false,
    up: false,
    down: false,
    jump: false,
    sprint: false,
};
const PUSH: Keys = Keys {
    right: true,
    ..NOTHING
};
const BRAKE: Keys = Keys {
    down: true,
    ..NOTHING
};

/// Столбец с этой клеткой наверху, а под ней снег.
fn column(world: &mut GameWorld, x: i32, top: i32, cap: Tile) {
    for y in top..FLOOR + 3 {
        world.set_tile(x, y, if y == top { cap } else { Tile::SNOW }.0);
    }
}

fn piste() -> GameWorld {
    let mut world = GameWorld::new(31337, Biome::Meadow, PLAYER);
    // Сначала пусто: снег вытеснил бы воду озера наверх, на трассу.
    for y in 2..FLOOR + 3 {
        (98..220).for_each(|x| world.set_tile(x, y, Tile::AIR.0));
    }
    for x in 98..220 {
        let is_edge = x == 98 || x == 219;
        column(&mut world, x, if is_edge { 2 } else { FLOOR }, Tile::SNOW);
    }
    let bottom = TOP + SLOPE;
    for x in 100..=START {
        column(&mut world, x, TOP, Tile::SNOW);
    }
    for step in 0..SLOPE {
        column(&mut world, START + 1 + step, TOP + step, Tile::SNOW_RAMP_L);
    }
    for x in START + SLOPE + 1..LIP - 1 {
        column(&mut world, x, bottom, Tile::SNOW);
    }
    column(&mut world, LIP - 1, bottom - 1, Tile::SNOW_RAMP_R);
    column(&mut world, LIP, bottom - 2, Tile::SNOW_RAMP_R);
    world
}

fn hold(world: &mut GameWorld, item: Item) {
    world.bag.selected = 0;
    world.bag.slots[0] = match item {
        Item::NONE => Stack::EMPTY,
        item => Stack::new(item, 1),
    };
}

/// Поставить котика на верх клетки.
fn stand(world: &mut GameWorld, x: i32, top: i32) {
    world.hero.position = Vec2::new(f64::from(x * 16 + 8), f64::from(top * 16) - 11.01);
    world.hero.velocity = Vec2::default();
    world.play(Input::default());
}

fn play(world: &mut GameWorld, keys: Keys) {
    world.play(Input {
        keys,
        ..Input::default()
    });
}

/// Ехать с этими клавишами, пока не случится. Не случилось за десять секунд — это провал.
fn until(world: &mut GameWorld, keys: Keys, done: impl Fn(&GameWorld) -> bool) {
    for _ in 0..600 {
        play(world, keys);
        if done(world) {
            return;
        }
    }
    panic!("не дождались: {:?}", world.hero);
}

fn speed(world: &GameWorld) -> f64 {
    world.hero.velocity.x()
}

#[test]
fn sled_runs_down_by_itself_and_brakes() {
    let mut world = piste();
    hold(&mut world, Item::SLED);
    stand(&mut world, START + 2, TOP + 1);
    until(&mut world, NOTHING, |world| speed(world) > SPEED * 1.5);
    assert_eq!(world.hero.gear, Some(Item::SLED));
    until(&mut world, NOTHING, |world| {
        world.hero.position.x > ((START + SLOPE + 2) * 16) as f32
    });
    // По ровному катится, а «вниз» останавливает за полсекунды.
    let rolls = speed(&world);
    play(&mut world, NOTHING);
    assert!(speed(&world) < rolls && speed(&world) > rolls - 3.);
    for _ in 0..30 {
        play(&mut world, BRAKE);
    }
    assert_eq!(speed(&world), 0.);
}

/// С горы на санках в стену — над головой звёздочки. А пешком, хоть и бегом, в неё просто упираются.
#[test]
fn a_wall_under_the_hill_makes_the_head_spin() {
    let wall = START + SLOPE + 3;
    let mut world = piste();
    for y in TOP..TOP + SLOPE {
        world.set_tile(wall, y, Tile::STONE.0);
    }
    hold(&mut world, Item::SLED);
    stand(&mut world, START + 2, TOP + 1);
    until(&mut world, NOTHING, |world| world.hero.feats.crashed);
    for _ in 0..60 {
        play(&mut world, PUSH);
        assert!(!world.hero.feats.crashed, "один удар — один раз");
    }
    hold(&mut world, Item::NONE);
    stand(&mut world, START + SLOPE - 6, TOP + SLOPE - 7);
    let run = Keys {
        sprint: true,
        ..PUSH
    };
    for _ in 0..120 {
        play(&mut world, run);
        assert!(!world.hero.feats.crashed);
    }
    assert!(
        world.hero.position.x() > f64::from((wall - 1) * 16),
        "добежал"
    );
}

#[test]
fn cat_without_gear_or_snow_goes_on_foot() {
    let mut world = piste();
    hold(&mut world, Item::NONE);
    stand(&mut world, START + 2, TOP + 1);
    for _ in 0..60 {
        play(&mut world, NOTHING);
    }
    assert_eq!((speed(&world), world.hero.gear), (0., None));
    // С санками на камне — тоже пешком, и в прыжке с него он на них не садится.
    for x in 100..=START {
        world.set_tile(x, TOP, Tile::STONE.0);
    }
    hold(&mut world, Item::SLED);
    stand(&mut world, 101, TOP);
    let hop = Keys {
        jump: true,
        ..NOTHING
    };
    for _ in 0..10 {
        play(&mut world, hop);
        assert_eq!(world.hero.gear, None);
    }
    assert!(!world.hero.on_ground);
    // А прыжок со снега санки из-под него не уносит.
    world.set_tile(101, TOP, Tile::SNOW.0);
    stand(&mut world, 101, TOP);
    until(&mut world, NOTHING, |world| world.hero.on_ground);
    until(&mut world, hop, |world| !world.hero.on_ground);
    assert_eq!(world.hero.gear, Some(Item::SLED));
}

#[test]
fn trampoline_throws_every_gear_in_its_own_way() {
    for (gear, row) in &SKI_GEAR {
        let mut world = piste();
        hold(&mut world, *gear);
        stand(&mut world, START + 1, TOP);
        until(&mut world, PUSH, |world| world.hero.feats.launched);
        let hero = &world.hero;
        let up = -hero.velocity.y() / row.launch;
        assert!(up > SPEED && up <= row.max, "{gear:?} подбросило на {up}");
        // Трюк начинается сразу и кончается раньше полёта над высокой пропастью.
        let mut turns = 0;
        while world.hero.trick().is_some() {
            assert_eq!(world.hero.gear, Some(*gear));
            play(&mut world, NOTHING);
            turns += 1;
        }
        assert!((41..=43).contains(&turns), "трюк длился {turns} шагов");
        assert!(!world.hero.on_ground);
        assert!(speed(&world) > SPEED, "в полёте разгон не гаснет");
    }
}

#[test]
fn slope_ahead_is_soft_and_flat_snow_is_not() {
    // С такой высоты ушибаются. Навстречу склону котик пролетает на пять клеток меньше.
    let high = FALL_SAFE_TILES as i32 + 10;
    let drop = |shape: &dyn Fn(i32) -> (i32, Tile), gear: Item| {
        let mut world = piste();
        for x in 140..180 {
            let (top, cap) = shape(x - 140);
            column(&mut world, x, top, cap);
        }
        hold(&mut world, gear);
        stand(&mut world, 145, shape(5).0 - high);
        until(&mut world, PUSH, |world| world.hero.on_ground);
        let is_whole = world.hero.hp == world.traits.max_hp;
        assert_eq!(is_whole, world.hero.feats.eased.is_some());
        is_whole
    };
    let flat = |_: i32| (40, Tile::SNOW);
    let down = |x: i32| (25 + x / 2, Tile::SNOW);
    let ramp = |x: i32| match x {
        0..20 => (24 + x, Tile::SNOW_RAMP_L),
        _ => (44, Tile::SNOW),
    };
    let up = |x: i32| match x {
        0..16 => (40 - x, Tile::SNOW_RAMP_R),
        _ => (25, Tile::SNOW),
    };
    assert!(drop(&ramp, Item::SLED), "склон вниз по ходу");
    assert!(drop(&down, Item::SKIS), "лесенка из снежных клеток");
    assert!(!drop(&flat, Item::SLED), "ровный снег");
    assert!(!drop(&up, Item::SLED), "склон навстречу");
    assert!(!drop(&ramp, Item::STONE), "без снаряжения");
}

#[test]
fn snowy_roof_is_a_slope_too() {
    let mut world = GameWorld::new(31337, Biome::Snow, PLAYER);
    let ledges = Ledges::of(&world.land);
    let roofs = ledges.iter().flat_map(|house| &house.list);
    let ridge = |line: &[Vec2]| (line.len() == 3).then(|| (line[0], line[1], line[2]));
    let mut roofs = roofs.filter(|ledge| ledge.snowy);
    let (left, top, right) = roofs.find_map(|ledge| ridge(&ledge.line)).unwrap();
    hold(&mut world, Item::SLED);
    // Соскользнул с конька и слетел со свеса на санках.
    world.hero.position = top.offset(3., -11.5);
    until(&mut world, NOTHING, |world| {
        world.hero.gear.is_some() && speed(world) > 40.
    });
    assert_eq!(world.hero.snowy_roof().map(|slope| slope > 0.), Some(true));
    // «Вниз» здесь — тормоз, а не прыжок с уступа.
    let brakes = Keys {
        right: true,
        ..BRAKE
    };
    for _ in 0..20 {
        play(&mut world, brakes);
        assert!(world.hero.ledge.is_some());
    }
    until(&mut world, NOTHING, |world| world.hero.ledge.is_none());
    assert!(world.hero.position.x() > right.x() && world.hero.gear.is_some());

    // Упал с неба на скат по ходу — мягко, навстречу — больно. Пока падает, пролетает вперёд
    // шесть клеток.
    let high = (FALL_SAFE_TILES + 4.) * 16.;
    for (x, is_soft) in [(top.x() + 25., true), (left.x() + 30., false)] {
        world.hero = Hero::new(Vec2::new(x - 100., top.y() - high));
        until(&mut world, PUSH, |world| world.hero.on_ground);
        assert!(world.hero.ledge.is_some_and(|ledge| ledge.is_snowy));
        assert_eq!(world.hero.feats.eased.is_some(), is_soft);
        assert_eq!(world.hero.hp == world.traits.max_hp, is_soft);
    }
}

/// События этой смены в хронике мира.
fn events(world: &GameWorld) -> Vec<Variant> {
    let tree = world.save();
    let pages = tree.get("game").and_then(|game| game.get("chronicle"));
    let pages = pages.map_or(&[][..], |pages| pages.list("list"));
    pages
        .last()
        .map_or(Vec::new(), |page| page.list("ev").to_vec())
}

fn event(kind: &str, nick: &str, count: i32) -> Variant {
    Variant::Array(vec![
        kind.into(),
        nick.into(),
        "".into(),
        i64::from(count).into(),
    ])
}

/// Съехать, прыгнуть с трамплина и остановиться.
fn ride(world: &mut GameWorld) -> Vec<Best> {
    let mut bests = Vec::new();
    stand(world, START + 1, TOP);
    while !world.hero.feats.launched {
        play(world, PUSH);
    }
    while world.hero.feats.raced.is_none() && !world.hero.is_dead() {
        play(world, if world.hero.on_ground { BRAKE } else { NOTHING });
        bests.append(&mut world.bests.clone());
    }
    bests
}

#[test]
fn board_and_chronicle_remember_the_best_ride() {
    let mut world = piste();
    // Мягкие подушечки, чтобы в пропасти не ушибиться.
    world.traits.safe_fall = 100.;
    world.sower.nick = "Длинноногий Кот".into();
    hold(&mut world, Item::SLED);
    let bests = ride(&mut world);
    let &[Best::Jump(tiles), Best::Speed(speed)] = &bests[..] else {
        panic!("{bests:?}")
    };
    let nick = "Длинноноги";
    assert!((10..40).contains(&tiles) && (60..=86).contains(&speed));
    let kept = (&world.records.jump.1[..], &world.records.speed);
    assert_eq!(kept, (nick, &(speed, nick.into())));
    // Рекорд прыжка только что поставлен, и конец заезда его с табло не стирает.
    assert!(matches!(&world.records.last, Some((Run::Jump(_), who)) if who == nick));
    assert!(world.records.is_fresh(world.clock.seconds));
    let noted = [event("jump", nick, tiles), event("speed", nick, speed)];
    assert_eq!(events(&world), noted);

    // Лыжи быстрее: рекорды новые, а в хронике остаются по одному.
    hold(&mut world, Item::SKIS);
    let bests = ride(&mut world);
    let &[Best::Jump(farther), Best::Speed(faster)] = &bests[..] else {
        panic!("{bests:?}")
    };
    assert!(farther > tiles && faster > speed);
    let noted = [event("jump", nick, farther), event("speed", nick, faster)];
    assert_eq!(events(&world), noted);

    // Файл помнит табло вместе с миганием.
    let LegacySave { data } = save::decode(&save::encode(&world.save())).unwrap();
    let opened = GameWorld::open(LegacySave { data }, PLAYER).unwrap();
    assert_eq!(opened.records, world.records);

    // На санках рекорда не побить, но последний заезд виден.
    for _ in 0..(9. / STEP) as i32 {
        play(&mut world, NOTHING);
    }
    assert!(!world.records.is_fresh(world.clock.seconds));
    hold(&mut world, Item::SLED);
    let (jump, speed) = (world.records.jump.clone(), world.records.speed.clone());
    assert_eq!(ride(&mut world), []);
    assert_eq!((&world.records.jump, &world.records.speed), (&jump, &speed));
    assert!(matches!(world.records.last, Some((Run::Speed(_), _))));
}

#[test]
fn fanfare_sounds_at_every_board_and_a_crash_is_no_record() {
    let mut world = piste();
    let boards = [(115, 15), (117, 12)].map(|(x, y)| Cell { x, y });
    for board in boards {
        world.build(Machine::Scoreboard, board).unwrap();
    }
    hold(&mut world, Item::SKIS);
    stand(&mut world, START + 1, TOP);
    // С этой высоты на ровный снег с одной жизнью не садятся.
    until(&mut world, PUSH, |world| world.hero.feats.launched);
    world.hero.hp = 1.;
    until(&mut world, NOTHING, |world| world.hero.is_dead());
    assert!(matches!(world.records.last, Some((Run::Crash(_), _))));
    assert_eq!(world.records.jump.0, 0.);
    assert!(events(&world).is_empty());
    until(&mut world, NOTHING, |world| !world.hero.is_dead());
    world.traits.safe_fall = 100.;
    hold(&mut world, Item::SKIS);
    stand(&mut world, START + 1, TOP);
    until(&mut world, PUSH, |world| !world.bests.is_empty());
    let cues = world.ear.cues.iter();
    let heard = cues.filter(|cue| cue.sound == Sound::Fanfare);
    let heard: Vec<_> = heard.filter_map(|cue| cue.at).collect();
    let over =
        boards.map(|Cell { x, y }| Vec2::new(f64::from(x * 16 + 8), f64::from(y * 16 + 8 - 24)));
    assert_eq!(heard, over);
}

#[test]
fn board_turns_the_cat_head_over_heels() {
    let world = piste();
    let pose = |stance| Pose {
        facing: 1,
        walk: 0.,
        breath: 0.,
        speed: 0.,
        air: false,
        work: false,
        crouch: false,
        stance,
    };
    let head = |trick: Option<f64>| {
        let stand = Stand {
            gear: Some(Item::SNOWBOARD),
            facing: 1,
            trick,
            ..Stand::default()
        };
        let ride = Ride::new(&stand, &world.catalog);
        let mut canvas = Canvas::default();
        let (mood, outfit) = (Mood::default(), Outfit::default());
        let drawing = (&pose(ride.stance), &mood, &outfit);
        let body = (&Doze::default(), &Kit::from(ride));
        nap::draw(&mut canvas, Vec2::default(), body, Look(0), drawing);
        // Самое высокое на рисунке: ушки или доска.
        let tops = canvas.list.iter().map(|draw| match draw {
            Draw::Rect(rect, _) => (rect.y, rect.h),
            draw => (draw.bounds().y, 0.),
        });
        let top = tops.map(|(y, _)| y).fold(f32::INFINITY, f32::min);
        (ride.stance, top)
    };
    let (standing, ears) = head(None);
    let (grab, board) = head(Some(0.5));
    assert_eq!((standing, grab), (Stance::Board, Stance::Grab));
    assert!(ears < -17. && board > -15., "{ears} {board}");
}
