//! Прокаты снежных курортов по tools/rental_reference.gd.
use mur_glitch_core::{
    body::center,
    catalog::{balance::RENT_ITEM, Item, Machine},
    godot::Variant,
    inventory::{Inventory, Stack},
    math::Vec2,
    skills::Skills,
    terrain::Biome,
    world::{rental_clock, GameWorld, Player, Rental},
};

fn main() {
    let path = std::env::args_os().nth(1).expect("Укажите файл rental.bin");
    let bytes = std::fs::read(path).expect("Не удалось прочитать эталон");
    let data = Variant::decode(&bytes).expect("Не удалось разобрать эталон");
    let runs = data.as_array().unwrap();
    let seeds = [31337, 4242, 12345];
    assert_eq!(runs.len(), seeds.len());
    let mut steps = 0;
    for (run, seed) in runs.iter().zip(seeds) {
        assert_eq!(run.get("seed"), Some(&Variant::Int(seed)));
        steps += play(run, seed);
    }
    println!("Прокат: курортов {}, шагов {steps}", runs.len());
}

fn play(run: &Variant, seed: i64) -> usize {
    use Variant::{Bool, Float, Int};

    let player = Player {
        hotbar: 6,
        skills: Skills(0),
        auto_step: false,
    };
    let mut world = GameWorld::new(seed, Biome::Snow, player);
    world.bell_only = true;
    let minutes = i32::try_from(run.int("minutes", 0)).unwrap();
    world.set_rental_rules(1, minutes);
    world.sower.nick = run.text("nick", "").into();
    world.bag = Inventory::new(6);
    let stone = Stack::new(Item::STONE, 1);
    world.bag.slots[0] = stone;
    let index = world
        .buildings
        .iter()
        .position(|b| b.kind == Machine::SkiRental)
        .unwrap_or_else(|| panic!("Сид {seed}: нет проката"));
    let cell = world.buildings[index].cell;
    assert_eq!(run.get("cell"), Some(&cell.into()), "Сид {seed}");
    let shop = center((cell.x, cell.y));
    world.hero.position = shop;
    world.hero.on_ground = true;
    let steps = run.list("steps");
    let (mut claimed, mut taken, mut early, mut notes) = (0, 0, 0, 0);
    for (i, step) in steps.iter().enumerate() {
        let (op, args) = step.list("op").split_first().expect("Нет команды");
        let op = op.as_str().unwrap();
        let title = format!("Сид {seed}, шаг {i}, {op} {args:?}");
        world.said.clear();
        let outcome = match (op, args) {
            ("open", []) => None,
            ("turn", []) => {
                world.turn(index).unwrap();
                None
            }
            ("use", [Float(distance)]) => {
                world.hero.position = shop.offset(*distance, 0.);
                let result = world.rent(index);
                world.hero.position = shop;
                Some(result)
            }
            ("take", [Int(id)]) => world.rent_take(Item(u16::try_from(*id).unwrap())).err(),
            ("fill", [Bool(full)]) => {
                world.bag.slots[1..].fill(if *full { stone } else { Stack::EMPTY });
                None
            }
            ("select", [Int(slot)]) => {
                world.bag.selected = usize::try_from(*slot).unwrap();
                None
            }
            ("found", [Int(id)]) => {
                let copy = Stack::new(Item(u16::try_from(*id).unwrap()), 1);
                assert!(world.bag.add(&world.catalog, copy).is_empty(), "{title}");
                None
            }
            ("tick", [Float(dt), Float(speed), Bool(grounded)]) => {
                world.hero.velocity = Vec2::new(*speed, 0.);
                world.hero.on_ground = *grounded;
                world.tick_rent(*dt);
                notes += world.said.len();
                None
            }
            _ => panic!("{title}: неизвестная команда или аргументы"),
        };
        let said = if let Some(result) = outcome {
            match result {
                Rental::Claimed => claimed += 1,
                Rental::Taken(_) => taken += 1,
                Rental::TooEarly(_) => early += 1,
                _ => {}
            }
            vec![world.rental_words(result)]
        } else {
            std::mem::take(&mut world.said)
        };
        let expected: Vec<_> = step
            .list("said")
            .iter()
            .map(|s| s.as_str().unwrap())
            .collect();
        assert_eq!(said, expected, "{title}, сообщения");
        check(&world, index, step, &title);
    }
    assert_eq!(claimed, 1, "Сид {seed}, занятие проката");
    assert!(
        taken > 0 && early > 0 && notes > 0,
        "Сид {seed}, нет выдачи, отказа или возврата"
    );
    steps.len()
}

fn check(world: &GameWorld, index: usize, step: &Variant, title: &str) {
    let gear = world.rental_gear(index);
    assert_eq!(i64::from(gear.0), step.int("gear", -1), "{title}, витрина");
    assert_eq!(
        world.owns_rental(index),
        step.flag("mine", false),
        "{title}"
    );
    for (key, touch) in [("hint", false), ("touch", true)] {
        assert_eq!(
            world.rental_hint(index, touch),
            step.text(key, ""),
            "{title}, {key}"
        );
    }
    let left = step.list("left");
    let clocks = step.list("clocks");
    assert_eq!(left.len(), RENT_ITEM.len(), "{title}");
    assert_eq!(clocks.len(), RENT_ITEM.len(), "{title}");
    for (i, (gear, _)) in RENT_ITEM.into_iter().enumerate() {
        let seconds = world.rent_seconds(gear);
        assert_eq!(seconds, left[i].as_float().unwrap(), "{title}, {gear:?}");
        assert_eq!(
            rental_clock(seconds),
            clocks[i].as_str().unwrap(),
            "{title}, часы {gear:?}"
        );
    }
    let file = world.save();
    let shop = &file.list("machines")[index];
    assert_eq!(
        shop.int("owner_uid", -1),
        step.int("owner", -1),
        "{title}, хозяин"
    );
    assert_eq!(
        shop.text("owner_nick", ""),
        step.text("nick", ""),
        "{title}, ник"
    );
    let hero = file.get("player").unwrap();
    assert_eq!(hero.get("rent"), step.get("rent"), "{title}, сроки в файле");
    assert_eq!(hero.get("selected"), step.get("selected"), "{title}, выбор");
    assert_eq!(hero.get("inv"), step.get("slots"), "{title}, рюкзак");
}
