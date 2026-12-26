//! Подарки рассвета и навыки: повтор выгрузки tools/gift_reference.gd.
use mur_glitch_core::{
    catalog::balance::NIGHT_END,
    godot::Variant,
    hero::Traits,
    skills::{Perk, Skill, Skills},
    terrain::Biome,
    world::{GameWorld, GiftNews, Gifts, Player, Unready, NPCS},
};

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};
fn main() {
    let default = concat!(env!("CARGO_MANIFEST_DIR"), "/target/gift.bin");
    let path = std::env::args().nth(1).unwrap_or(default.into());
    let file = std::fs::read(&path).expect("Выгрузки нет, запустите tools/gift_reference.gd");
    let dump = Variant::decode(&file).expect("Выгрузка не читается");
    let list = |key: &str| dump.get(key).and_then(Variant::as_array).expect(key);
    let mut world = GameWorld::new(31337, Biome::Meadow, PLAYER);
    let mut failures = 0;
    let mut check = |what: String, godot: &str, rust: String| {
        if godot != rust {
            failures += 1;
            if failures <= 20 {
                eprintln!("{what}\n  Godot {godot}\n  Rust  {rust}");
            }
        }
    };

    let Some(Variant::PackedStringArray(told)) = dump.get("words") else {
        panic!("Нет слов");
    };
    let mut words: Vec<_> = Skill::ALL.into_iter().map(lesson).collect();
    words.extend(
        Perk::ALL.map(|perk| format!("{}, {}, {}", perk.name(), perk.effect(), perk.icon().0)),
    );
    assert_eq!(told.len(), words.len());
    for (godot, rust) in told.iter().zip(words) {
        check("Слова".into(), godot, rust);
    }

    for offer in list("offers") {
        world.land.seed = offer.int("seed", 0);
        let cards = offer.get("cards").and_then(Variant::as_array).unwrap();
        for (worn, godot) in cards.iter().enumerate() {
            world.gifts.worn.0 = worn as i64;
            let numbers = godot.as_array().unwrap().iter();
            let numbers: Vec<_> = numbers.map(|n| n.as_int().unwrap()).collect();
            let rust: Vec<_> = world.gift_cards().iter().map(|&perk| perk as i64).collect();
            let what = format!("Карточки, сид {}, подарки {worn}", world.land.seed);
            check(what, &format!("{numbers:?}"), format!("{rust:?}"));
        }
    }

    world.land.seed = 31337;
    for (i, case) in list("dawns").iter().enumerate() {
        let text = |key| case.text(key, "?");
        let time = case.float("time", 0.);
        world.gifts = Gifts::read(case.get("hero").unwrap());
        world.traits = Traits::of(Skills::default(), world.gifts.worn);
        world.hero.air = case.float("air", 0.);
        world.clock.time = time;
        check(format!("Котик {i}"), text("start"), gifts(&world));
        world.clock.time = NIGHT_END - 1e-9;
        world.step();
        world.clock.time = time;
        let news = world.gift_news.iter().filter_map(|news| match news {
            GiftNews::Last(perk) => Some(format!("0 {}", *perk as u8)),
            GiftNews::Gone(perk) => Some(format!("1 {}", *perk as u8)),
            GiftNews::Came | GiftNews::Waits => None,
        });
        let news: Vec<_> = news.collect();
        check(format!("Рассвет {i}"), text("dawn"), gifts(&world));
        check(
            format!("Рассвет {i}, строки"),
            text("news"),
            news.join("; "),
        );
        let card = Perk::ALL[case.int("card", 0) as usize];
        let taken = world.take_gift(card);
        let took = case.flag("took", false);
        check(
            format!("Выбор {i}"),
            &took.to_string(),
            taken.is_ok().to_string(),
        );
        check(format!("После выбора {i}"), text("taken"), gifts(&world));
        let gone = taken.ok().flatten();
        let gone = gone.map_or(String::new(), |perk| format!("2 {}", perk as u8));
        check(format!("Уступил место {i}"), text("gone"), gone);
    }

    for (i, case) in list("lessons").iter().enumerate() {
        world.skills = Skills(case.int("skills", 0));
        world.traits = Traits::of(world.skills, world.gifts.worn);
        world.bag.set_open(world.skills.bag_slots());
        world.purse.fish = Some(case.int("fish", 0));
        world.hero.hp = case.float("hp", 0.);
        let why = match world.learn(Skill::ALL[case.int("skill", 0) as usize]) {
            Ok(()) => String::new(),
            Err(Unready::Workshop) => "мастерская".into(),
            Err(Unready::Known) => "Уже выучено до конца".into(),
            Err(Unready::Trips { need, done }) => {
                format!("Сначала пусть твои черви сделают {need} рейсов: пока {done}")
            }
            Err(Unready::Poor { need, have }) => {
                format!("Не хватает рыбок: есть {have}, нужно {need}")
            }
        };
        check(format!("Урок {i}"), case.text("why", "?"), why);
        let after = format!(
            "{}, рыбок {}, здоровье {} из {}, ячеек {}, импульс {}",
            world.skills.0,
            world.purse.fish.unwrap(),
            bits(world.hero.hp),
            bits(world.traits.max_hp),
            world.skills.bag_slots(),
            bits(world.traits.pulse),
        );
        check(format!("После урока {i}"), case.text("after", "?"), after);
    }
    assert_eq!(failures, 0, "Количество расхождений");
    println!(
        "Подарки и навыки совпали: {} рассветов, {} уроков",
        list("dawns").len(),
        list("lessons").len()
    );
}

fn lesson(skill: Skill) -> String {
    let at = |level: u8| {
        let mut skills = Skills::default();
        skills.set(skill, level);
        skills.price(skill).unwrap_or(0)
    };
    let effects = [1, 2, 3].map(|level| skill.effect(level));
    let steps = [0, 1, 2].map(|level| skill.step(level));
    let (prices, trips) = (
        [0, 1, 2, 3].map(at),
        [0, 1, 2, 3].map(|level| skill.trips(level)),
    );
    let teacher = NPCS[skill.teacher()].name;
    let name = skill.name();
    format!("{name}, {teacher}, {effects:?}, {steps:?}, {prices:?}, {trips:?}")
}

fn bits(value: f64) -> i64 {
    value.to_bits() as i64
}

fn gifts(world: &GameWorld) -> String {
    let gifts = &world.gifts;
    let mut file = Variant::Nil;
    gifts.save(&mut file);
    let until = file.get("perk_until").and_then(Variant::as_array).unwrap();
    let until: Vec<_> = until.iter().map(|n| n.as_int().unwrap()).collect();
    let left = Perk::ALL.map(|perk| gifts.left(perk).unwrap_or(-1));
    format!(
        "{} {} {until:?} {} {} {}, осталось {left:?}, уйдёт {}, ждать {} до {}, воздух {}",
        gifts.worn.0,
        gifts.waits,
        file.int("gift_dawns", 0),
        bits(file.float("gift_clock", 0.)),
        bits(file.float("gift_at", 0.)),
        gifts.leaves().map_or(-1, |perk| perk as i64),
        bits(gifts.wait()),
        world.next_gift(),
        bits(world.hero.air),
    )
}
