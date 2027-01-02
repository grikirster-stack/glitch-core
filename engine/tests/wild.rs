//! Дикий червь в пещере глубоко под землёй: охота, приручение и ночной набег. Покадрово с игрой его
//! сверяет examples/verify_wild.rs, а рисунок — examples/verify_breeds.rs.
use mur_glitch_core::{
    body::center,
    catalog::{balance::*, Item, Machine, Tile},
    hero::Hurt,
    inventory::Stack,
    math::Vec2,
    paws::Hands,
    skills::{Skill, Skills},
    terrain::{Biome, Lands},
    world::{wild::Doing, GameWorld, Guest, Input, Omen, Player, Purse, Sower, Work, Worm, STEP},
    worldgen::Cell,
};

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};
/// Столбец, где стоит котик, и сколько клеток пола под поверхностью.
const HOME: i32 = 200;
const DEPTH: i32 = 45;

/// Пещера с каменным полом, вокруг неё глина. Котик стоит посередине, и рядом пока никого.
fn cave(biome: Biome) -> GameWorld {
    let mut world = GameWorld::new(4242, biome, PLAYER);
    let floor = ground(&world);
    for x in HOME - 40..=HOME + 40 {
        for y in floor - 24..=floor + 10 {
            let is_open = (x - HOME).abs() <= 8 && (floor - 4..floor).contains(&y);
            let tile = match y {
                _ if is_open => Tile::AIR,
                _ if y == floor => Tile::STONE,
                _ => Tile::DIRT,
            };
            world.set_tile(x, y, tile.0);
        }
    }
    world.clock.time = 0.3;
    // Первые дни червь стесняется.
    world.clock.day = 3;
    world.hero.teleport(stand(&world, 0));
    world
}

fn ground(world: &GameWorld) -> i32 {
    i32::from(world.land.surface[HOME as usize]) + DEPTH
}

/// Клетка над полом, столько клеток вправо от котика.
fn at(world: &GameWorld, right: i32) -> Cell {
    Cell {
        x: HOME + right,
        y: ground(world) - 1,
    }
}

fn stand(world: &GameWorld, right: i32) -> Vec2 {
    let Cell { x, y } = at(world, right);
    center((x, y)).offset(0.0, -3.0)
}

/// Котик поднимается на землю.
fn rise(world: &mut GameWorld) {
    let up = f64::from(ground(world) - DEPTH) * 16.0 - 11.0;
    let up = Vec2::new(center((HOME, 0)).x(), up);
    world.hero.teleport(up);
}

/// Пещера, а в ней червь, который пришёл к котику и встал в стольких клетках справа.
fn meeting(biome: Biome, right: i32) -> GameWorld {
    let mut world = cave(biome);
    assert!(world.send_wild(0, Some(7)));
    world.wilds[0].position = stand(&world, right);
    world
}

/// Прожить столько секунд и собрать всё, что игра сказала.
fn live(world: &mut GameWorld, seconds: f64, input: Input) -> Vec<String> {
    let mut said = Vec::new();
    for _ in 0..(seconds / STEP).round() as usize {
        world.play(input);
        said.append(&mut world.said);
    }
    said
}

fn idle(world: &mut GameWorld, seconds: f64) -> Vec<String> {
    live(world, seconds, Input::default())
}

/// Котик шумит, пока не случится то, чего ждём. Ответ — сколько прошло секунд.
fn shout_until(world: &mut GameWorld, what: impl Fn(&GameWorld) -> bool) -> f64 {
    for step in 1..60 * 40 {
        world.hero.noise = 60.0;
        world.play(Input::default());
        if what(world) {
            return f64::from(step) * STEP;
        }
    }
    panic!("за сорок секунд этого не случилось");
}

fn slash(at: Vec2) -> Input {
    let hands = Hands {
        at,
        dig: true,
        place: false,
    };
    Input {
        hands,
        ..Input::default()
    }
}

/// Взять в лапу и один раз нажать E. Ответ — что сказал червь.
fn treat(world: &mut GameWorld, item: Item) -> String {
    world.bag.slots[world.bag.selected] = Stack::new(item, 5);
    let press = Input {
        touch: true,
        ..Input::default()
    };
    world.play(press);
    let said = std::mem::take(&mut world.said).join(" ");
    world.play(Input::default());
    said
}

// ------------------------------------------------------------------ ОХОТА

#[test]
fn a_worm_comes_to_the_deep_and_bites_the_one_who_makes_noise() {
    let mut world = cave(Biome::Meadow);
    world.play(Input::default());
    assert_eq!(world.wilds.len(), 1);
    assert!(world.said[0].starts_with("Земля дрожит… рядом Большой червь!"));
    let far = |world: &GameWorld| world.wilds[0].position.distance_to(world.hero.position);
    assert!((230.0..390.0).contains(&far(&world)), "{}", far(&world));
    // Издали он слышит только шумного.
    idle(&mut world, 1.0);
    assert_eq!(world.wilds[0].doing, Doing::Wanders);
    let came = shout_until(&mut world, |world| world.wilds[0].doing == Doing::Bites);
    assert!(
        came > 3.0 && far(&world) < 18.0,
        "ползёт он медленно: {came} с"
    );
    assert_eq!(world.worm_threat().map(|gap| gap < 18.0), Some(true));

    let hurt = shout_until(&mut world, |world| world.hero.hp < 100.0);
    assert!(
        (0.1..=WORM_BITE_WINDUP).contains(&hurt),
        "замах виден: {hurt} с"
    );
    assert_eq!(world.hero.hp, 100.0 - WORM_BITE);
    assert_eq!(world.hero.hurt, Some(Hurt::Worm));

    // Отчего котик прилёг, написано на могилке.
    world.hero.hp = 1.0;
    shout_until(&mut world, |world| world.hero.is_dead());
    let grave = world.graves.last().unwrap();
    assert_eq!(grave.cause, "worm");
    assert!(grave.epitaph()[1].contains("черв"), "{:?}", grave.epitaph());
}

/// Червь прогнал котика домой и до рассвета спит: за мешком спускаются спокойно. В Godot он ждал у мешка, и новичок погибал
/// там раз за разом.
#[test]
fn a_worm_that_won_sleeps_till_dawn() {
    let lose = |world: &mut GameWorld| {
        idle(world, 1.0);
        assert_eq!(world.wilds.len(), 1);
        world.hero.hp = 1.0;
        let mut said = Vec::new();
        for _ in 0..60 * 40 {
            world.hero.noise = 60.0;
            said.append(&mut live(world, STEP, Input::default()));
            if world.hero.is_dead() {
                return said;
            }
        }
        panic!("не укусил");
    };
    let mut world = cave(Biome::Meadow);
    let sack = world.hero.position;
    let said = lose(&mut world);
    let words = "Большой червь уполз спать до рассвета: за мешком можно идти спокойно.";
    assert_eq!(said[0], words, "{said:?}");
    assert!(said[1].starts_with("Червя можно приручить!"), "{said:?}");
    idle(&mut world, 5.0);
    world.hero.teleport(sack);
    idle(&mut world, 6.0);
    assert!(world.wilds.is_empty(), "котик вернулся за мешком");
    world.clock.day += 1;
    idle(&mut world, 3.0);
    assert_eq!(world.wilds.len(), 1, "а назавтра червь снова тут");

    let mut godot = cave(Biome::Meadow);
    godot.bell_only = true;
    lose(&mut godot);
    idle(&mut godot, 1.0);
    assert_eq!(godot.wilds.len(), 1);
}

/// В первые два дня он только пробует котика на зуб: куснул — и спит до рассвета. В Godot новичок знакомился с ним на пятой
/// минуте и тут же погибал.
#[test]
fn in_the_first_days_a_worm_bites_once_and_leaves() {
    let mut world = cave(Biome::Meadow);
    for (day, hp, left) in [(1, 100.0, 100.0 - WORM_BITE), (2, 5.0, 1.0)] {
        world.clock.day = day;
        idle(&mut world, 3.0);
        assert_eq!(world.wilds.len(), 1, "день {day}");
        world.hero.hurt = None;
        let mut said = Vec::new();
        for _ in 0..60 * 40 {
            (world.hero.hp, world.hero.noise) = (hp, 60.0);
            said.append(&mut live(&mut world, STEP, Input::default()));
            if world.hero.hurt.is_some() {
                break;
            }
        }
        assert_eq!(world.hero.hp, left, "день {day}: {said:?}");
        let words = "Большой червь куснул и сам испугался!";
        assert!(said[0].starts_with(words), "{said:?}");
        idle(&mut world, 6.0);
        assert!(world.wilds.is_empty(), "до рассвета он не вернётся");
    }
}

#[test]
fn it_waits_for_a_while_and_leaves_an_empty_cave() {
    let mut world = cave(Biome::Meadow);
    idle(&mut world, 1.0);
    assert_eq!(world.wilds.len(), 1);
    rise(&mut world);
    idle(&mut world, 38.0);
    assert_eq!(world.wilds.len(), 1, "вдруг котик ещё вернётся");
    let said = idle(&mut world, 6.0);
    assert!(world.wilds.is_empty());
    assert!(said[0].starts_with("Червя можно приручить!"), "{said:?}");
}

#[test]
fn every_third_blow_makes_it_snap_and_the_beaten_one_leaves_an_ore_ball() {
    let mut world = meeting(Biome::Meadow, 3);
    let mut answers = Vec::new();
    while world.wilds[0].doing != Doing::Sinks {
        let (at, hp) = (stand(&world, 3), world.wilds[0].hp);
        (world.wilds[0].position, world.wilds[0].doing) = (at, Doing::Wanders);
        world.hero.hp = 100.0;
        world.play(slash(at));
        if world.wilds[0].hp < hp {
            answers.push(world.wilds[0].doing);
        }
        assert!(answers.len() < 9, "{answers:?}");
    }
    let [away, snap, gone] = [Doing::Recoils, Doing::Bites, Doing::Sinks];
    assert_eq!(answers, [away, away, snap, away, away, snap, away, gone]);
    let won = "Большой червь уполз в глубину и оставил рудный клубок!";
    assert!(world.said.contains(&won.into()), "{:?}", world.said);
    let ores: Vec<Stack> = world.drops.list.iter().map(|drop| drop.stack).collect();
    let ball = [(Item::COAL, 4), (Item::COPPER_ORE, 4), (Item::IRON_ORE, 3)];
    assert_eq!(ores[..3], ball.map(|(item, count)| Stack::new(item, count)));

    // До рассвета новый не придёт.
    idle(&mut world, 5.0);
    assert!(world.wilds.is_empty());
    world.clock.day += 1;
    idle(&mut world, 3.0);
    assert_eq!(world.wilds.len(), 1);
}

#[test]
fn light_scares_it_and_only_a_stone_worm_gnaws_stone() {
    let mut world = meeting(Biome::Meadow, 7);
    let lamp = at(&world, 1);
    world.set_tile(lamp.x, lamp.y - 3, Tile::LIGHT_CRYSTAL.0);
    let mut said = Vec::new();
    for _ in 0..60 * 20 {
        world.hero.noise = 60.0;
        world.play(Input::default());
        said.append(&mut world.said);
    }
    let scared = "Большой червь щурится от света и уползает! Фонари его отпугивают.";
    let times = said.iter().filter(|words| *words == scared).count();
    assert_eq!((times, world.hero.hp), (1, 100.0), "говорит он об этом раз");
    assert_eq!(world.worm_threat(), None, "в свету червь не страшен");

    let reaches = |biome| {
        let mut world = cave(biome);
        let floor = ground(&world);
        for y in floor - 4..=floor {
            for x in HOME - 2..=HOME + 2 {
                let is_open = (x - HOME).abs() < 2 && (floor - 3..floor).contains(&y);
                let tile = if is_open { Tile::AIR } else { Tile::STONE };
                world.set_tile(x, y, tile.0);
            }
        }
        assert!(world.send_wild(0, Some(7)));
        for _ in 0..60 * 30 {
            world.hero.noise = 60.0;
            world.play(Input::default());
        }
        world.hero.hp < 100.0
    };
    assert_eq!(
        [Biome::Meadow, Biome::Mountains].map(reaches),
        [false, true]
    );
}

#[test]
fn a_crowd_meets_a_stronger_worm() {
    let mut world = cave(Biome::Meadow);
    let who = world.join(Guest {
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
    world.pass_turn(who);
    let beside = stand(&world, 2);
    world.hero.teleport(beside);
    world.share_turn();
    assert!(world.send_wild(0, Some(7)));
    assert_eq!(world.wilds[0].hp, WORM_HP * (1.0 + WORM_PARTY_HP));
}

// ------------------------------------------------------------------ ДРУЖБА

/// Как зовут жильца норы.
fn lodger(world: &GameWorld) -> Option<&'static str> {
    let mut homes = (0..world.buildings.len()).filter_map(|i| world.burrow(i));
    homes.find_map(|home| Some(home.worm.as_ref()?.nick()))
}

#[test]
fn three_treats_make_a_friend_and_the_favourite_counts_twice() {
    let mut world = meeting(Biome::Meadow, 2);
    let said = treat(&mut world, Item::CHERRY);
    assert!(said.starts_with("Червя можно приручить!"), "{said}");
    assert!(
        said.ends_with("Ням! Сердечко 1 из 3. Угости ещё!"),
        "{said}"
    );
    assert_eq!(world.bag.selected_stack().count, 4);
    assert_eq!(world.wilds[0].hearts, 1);
    let said = treat(&mut world, Item::CHERRY);
    assert_eq!(said, "Большой червь ещё жуёт. Подожди!");

    // Последнее угощение он не берёт, пока ему негде жить.
    idle(&mut world, PET_EAT_TIME);
    world.wilds[0].position = stand(&world, 2);
    let said = treat(&mut world, Item::APPLE);
    assert!(said.contains("ему негде жить"), "{said}");
    assert_eq!(world.bag.selected_stack().count, 5);
    let home = at(&world, -4);
    world.build(Machine::WormBurrow, home).unwrap();
    let said = treat(&mut world, Item::APPLE);
    let sweet =
        "Ням-ням! Любимое лакомство — сразу два сердечка! Три сердечка — Большой червь теперь \
                 твой друг!";
    assert_eq!(said, sweet);
    let said = idle(&mut world, PET_EAT_TIME + 0.1);
    let nick = lodger(&world).expect("червь поселился в норе");
    let moved = format!("Большой червь уполз в твою нору. Теперь его зовут {nick}! ");
    assert!(
        said.iter().any(|words| words.starts_with(&moved)),
        "{said:?}"
    );
    assert_eq!(world.wilds[0].doing, Doing::Sinks);

    // Второго червя разрешает навык.
    idle(&mut world, 2.0);
    assert!(world.wilds.is_empty() && world.send_wild(0, Some(9)));
    world.wilds[0].position = stand(&world, 2);
    let said = treat(&mut world, Item::APPLE);
    let enough =
        format!("У тебя уже есть ручной червь — {nick}. Второго разрешит навык «Мастер червей».");
    assert!(said.starts_with(&enough), "{said}");
    world.skills.set(Skill::Worms, 1);
    assert!(treat(&mut world, Item::APPLE).starts_with("Ням-ням!"));
}

#[test]
fn it_waits_for_a_treat_politely_but_not_for_long() {
    let mut world = meeting(Biome::Meadow, 6);
    world.bag.slots[world.bag.selected] = Stack::new(Item::APPLE, 1);
    let said = idle(&mut world, PET_SNIFF - 1.0);
    assert!(said
        .contains(&"Большой червь принюхивается к лакомству! Подойди и нажми E — угости.".into()));
    assert_eq!((world.hero.hp, world.worm_threat()), (100.0, None));
    // Щелчок с лакомством в лапе его не бьёт.
    let input = slash(world.wilds[0].position);
    world.play(input);
    assert_eq!(world.wilds[0].hp, WORM_HP);
    let said = idle(&mut world, 1.5);
    assert_eq!(said, ["Большой червь не дождался угощения и сердится!"]);
    idle(&mut world, 3.0);
    assert!(world.hero.hp < 100.0, "и снова кусает");
}

#[test]
fn a_blow_and_light_take_a_heart_away() {
    let mut world = meeting(Biome::Meadow, 2);
    treat(&mut world, Item::APPLE);
    assert_eq!(world.wilds[0].hearts, 2);
    world.bag.slots[world.bag.selected] = Stack::EMPTY;
    let at = stand(&world, 2);
    world.wilds[0].position = at;
    world.play(slash(at));
    assert_eq!(world.wilds[0].hearts, 1);
    let lamp = self::at(&world, 2);
    world.set_tile(lamp.x, lamp.y - 1, Tile::LIGHT_CRYSTAL.0);
    idle(&mut world, 3.0);
    assert_eq!(world.wilds[0].hearts, 0);
}

// ------------------------------------------------------------------ НАБЕГ

/// Где в пещере нора ручного червя и ящик.
const BURROW: i32 = -6;
const BOX: i32 = -1;

/// Пещера с норой, жильцом и ящиком, в котором лежат уголь и глина. Котик наверху: спустится — и к нему
/// самому кто-нибудь приползёт.
fn yard() -> GameWorld {
    let mut world = cave(Biome::Meadow);
    let cells = [BURROW, BOX].map(|right| at(&world, right));
    for (kind, cell) in [Machine::WormBurrow, Machine::RequestBox]
        .into_iter()
        .zip(cells)
    {
        world.build(kind, cell).unwrap();
    }
    for building in &mut world.buildings {
        if let Work::Burrow(home) = &mut building.work {
            (home.owner, home.worm) = (Some(world.uid), Some(Worm::new(0)));
        }
    }
    let cell = at(&world, BOX);
    let i = world.building_at(cell).unwrap();
    let slots = &mut world.buildings[i].chest.as_mut().unwrap().slots;
    slots[0] = Stack::new(Item::COAL, 9);
    slots[3] = Stack::new(Item::CLAY, 1);
    rise(&mut world);
    world.raid_box(cell, 0.0);
    world
}

/// Подождать, пока у ящика вылезет червь. Не вылез — что сказала игра.
fn raided(world: &mut GameWorld) -> Vec<String> {
    let mut said = Vec::new();
    while world.wilds.is_empty() && said.len() < 60 * 6 {
        world.play(Input::default());
        said.push(std::mem::take(&mut world.said).join(" "));
    }
    said.retain(|words| !words.is_empty());
    said
}

const TREMOR: &str =
    "Земля дрожит у ящика червя! Ползёт дикий червь: поставь рядом фонарь или прогони его.";
const DAZZLED: &str =
    "Большой червь подкрался к ящику червя, но испугался света и уполз. Фонарь бережёт груз!";

#[test]
fn a_raider_eats_half_and_tips_the_box() {
    let mut world = yard();
    world.play(Input::default());
    assert_eq!(world.said.last().unwrap(), TREMOR);
    world.play(Input::default());
    let is_tremor = |omen: &Omen| matches!(omen, Omen::Rumble { .. });
    assert!(world.omens.iter().any(is_tremor));
    raided(&mut world);
    assert_eq!(world.wilds.len(), 1);
    let said = idle(&mut world, PET_RAID_TIME + 0.1);
    let eaten =
        "Большой червь съел из ящика червя 6 шт. и опрокинул его! Поставь у ящика фонарь — света \
                 он боится.";
    assert!(said.contains(&eaten.into()), "{said:?}");
    assert!(world.building_at(at(&world, BOX)).is_none());
    let left = world.drops.list.iter();
    let left: Vec<_> = left
        .map(|drop| (drop.stack.item, drop.stack.count, drop.keeps))
        .collect();
    assert_eq!(left, [(Item::COAL, 4, true), (Item::REQUEST_BOX, 1, true)]);
}

#[test]
fn a_lamp_a_wall_and_a_fed_friend_keep_the_box() {
    let guard = |protect: fn(&mut GameWorld, Cell)| {
        let mut world = yard();
        let cell = at(&world, BOX);
        protect(&mut world, cell);
        let said = raided(&mut world);
        assert!(world.wilds.is_empty() && world.building_at(cell).is_some());
        said
    };
    let lamp = guard(|world, Cell { x, y }| world.set_tile(x, y - 1, Tile::LIGHT_CRYSTAL.0));
    assert!(lamp.contains(&DAZZLED.into()), "{lamp:?}");
    let wall = guard(|world, Cell { x, y }| {
        for (dx, dy) in [(-1, 0), (1, 0), (0, -1)] {
            world.set_tile(x + dx, y + dy, Tile::STONE.0);
        }
    });
    let words = "Большой червь не смог прогрызть стену вокруг ящика червя и уполз.";
    assert!(wall.contains(&words.into()), "{wall:?}");
    let friend = guard(|world, _| {
        for building in &mut world.buildings {
            if let Work::Burrow(home) = &mut building.work {
                home.worm.as_mut().unwrap().boost = 1;
            }
        }
    });
    let words = "Большой червь подкрался к ящику червя, но твой червь его прогнал!";
    assert!(friend.contains(&words.into()), "{friend:?}");
}

#[test]
fn a_blow_a_treat_or_a_lamp_drive_the_raider_away() {
    let drive = |act: fn(&mut GameWorld) -> Vec<String>| {
        let mut world = yard();
        raided(&mut world);
        let beside = stand(&world, BOX - 2);
        world.hero.teleport(beside);
        let said = act(&mut world);
        assert_eq!(world.wilds[0].doing, Doing::Sinks, "{said:?}");
        assert!(world.building_at(at(&world, BOX)).is_some());
        said.join(" ")
    };
    let blow = drive(|world| {
        let input = slash(world.wilds[0].position);
        world.play(input);
        std::mem::take(&mut world.said)
    });
    let fled = "Дикий червь удирает! Ящик цел. Фонарь у ящика — и он не придёт.";
    assert!(blow.contains(fled), "{blow}");
    let sweet = drive(|world| vec![treat(world, Item::MUSHROOM)]);
    let full = "Большой червь взял угощение вместо груза и уполз довольный. Ящик цел!";
    assert!(sweet.contains(full), "{sweet}");
    let lamp = drive(|world| {
        let Cell { x, y } = at(world, BOX);
        world.set_tile(x, y - 1, Tile::LIGHT_CRYSTAL.0);
        idle(world, 0.5)
    });
    assert!(lamp.contains(DAZZLED), "{lamp}");
}
