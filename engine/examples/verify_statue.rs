//! Памятник самому себе по tools/statue_reference.gd. При откате возвращаем
//! запись мира, а кошелёк с распиской о переплавке остаётся у игрока.
use mur_glitch_core::{
    body::center,
    catalog::{balance::STATUE_COST, Item, Tile},
    godot::Variant,
    inventory::{Inventory, Stack},
    legacy_save::LegacySave,
    skills::Skills,
    terrain::Biome,
    world::{Deed, Denial, GameWorld, Player, Purse, Reply, StatueReply, Target},
    worldgen::Cell,
};

const PLAYER: Player = Player {
    hotbar: 6,
    skills: Skills(0),
    auto_step: false,
};

fn main() {
    use Variant::{Bool, Float, Int, Vector2i};

    let path = std::env::args_os().nth(1).expect("Укажите файл statue.bin");
    let bytes = std::fs::read(path).expect("Не удалось прочитать эталон");
    let data = Variant::decode(&bytes).expect("Не удалось разобрать эталон");
    let seed = data.get("seed").unwrap().as_int().unwrap();
    let mut world = GameWorld::new(seed, Biome::Meadow, PLAYER);
    world.sower.nick = data.text("nick", "").into();
    world.statue_look = Some(u16::try_from(data.int("look", -1)).unwrap());
    world.bag = Inventory::new(6);
    let purse = Purse {
        fish: Some(0),
        ..Purse::default()
    };
    world.take_purse(purse, seed);
    let lines: Vec<_> = data
        .list("rub_lines")
        .iter()
        .map(|s| s.as_str().unwrap())
        .collect();
    let mut saved = None;
    let mut casts = Vec::new();
    let (mut rubs, mut denied, mut cooling, mut short) = (0, 0, 0, 0);
    let steps = data.list("steps");
    for (n, frame) in steps.iter().enumerate() {
        let (op, args) = frame.list("op").split_first().expect("Нет команды");
        let op = op.as_str().unwrap();
        let title = format!("Шаг {n}, {op} {args:?}");
        let &Vector2i([x, y]) = frame.get("cell").unwrap() else {
            panic!("{title}, нет клетки");
        };
        let cell = Cell { x, y };
        let at = center((x, y));
        match (op, args) {
            ("place", [Int(column), Int(dx), Bool(blocked)]) => {
                assert_eq!(*column, i64::from(x));
                let tile = if *blocked { Tile::STONE } else { Tile::AIR };
                world.set_tile(x, y - 3, tile.0);
                world.hero.position = at.offset(*dx as f64, 0.);
                world.bag.selected = 0;
                world.bag.slots[0] = Stack::new(Item::STATUE, 1);
                let placed = world.build_held(cell);
                let expected = if *blocked {
                    Err(Denial::Cramped)
                } else {
                    Ok(())
                };
                assert_eq!(placed, expected, "{title}");
            }
            ("wallet", [Int(fish)]) => world.purse.fish = Some(*fish),
            ("wear", [Int(look)]) => world.statue_look = Some(u16::try_from(*look).unwrap()),
            ("tick", [Float(dt)]) => world.tick_statues(*dt),
            ("use", []) => {
                let target = Target {
                    cell,
                    deed: Deed::Statue,
                };
                assert_eq!(world.target(cell), Some(target), "{title}, цель E");
                let Some(Reply::Statue(i, reply)) = world.touch(cell, true) else {
                    panic!("{title}, нет ответа памятника");
                };
                assert_eq!(world.building_at(cell), Some(i), "{title}");
                assert_eq!(world.touch(cell, false), None, "{title}, отпускание E");
                let words = world.statue_words(i, reply);
                let said = frame.text("words", "");
                if matches!(reply, StatueReply::Rubbed(_)) {
                    assert!(lines.contains(&said), "{title}, Godot: {said}");
                    assert!(lines.contains(&words.as_str()), "{title}, Rust: {words}");
                    rubs += 1;
                } else {
                    assert_eq!(words, said, "{title}, {reply:?}");
                    match reply {
                        StatueReply::Cast(level) => casts.push(level),
                        StatueReply::Cooling => cooling += 1,
                        StatueReply::Short { .. } => short += 1,
                        _ => {}
                    }
                }
            }
            ("save", []) => saved = Some(world.save()),
            ("rollback", []) => restore(&mut world, saved.take().unwrap(), seed),
            ("load", [record]) => {
                let mut file = world.save();
                let Some(Variant::Array(buildings)) = file.get_mut("machines") else {
                    panic!("{title}, нет списка построек");
                };
                buildings.push(record.clone());
                restore(&mut world, file, seed);
                world.hero.position = at.offset(24., 0.);
            }
            ("take", []) => {
                let i = world.building_at(cell).expect("Памятник пропал до снятия");
                let result = world.pick_up(i);
                if frame.get("state").unwrap().get("kind").is_some() {
                    assert_eq!(result, Err(Denial::Foreign), "{title}");
                    denied += 1;
                } else {
                    assert_eq!(result.unwrap().item, Item::STATUE, "{title}");
                }
            }
            _ => panic!("{title}, неизвестная команда или аргументы"),
        }
        check(&world, cell, frame, &title);
    }
    assert!(casts.starts_with(&[1, 2, 3, 4]), "Ступени: {casts:?}");
    assert!(rubs > 0 && denied > 0 && cooling > 0 && short > 0);
    println!(
        "Памятник: шагов {}, отливок {}, потираний {rubs}, отказов в снятии {denied}",
        steps.len(),
        casts.len()
    );
}

fn restore(world: &mut GameWorld, data: Variant, seed: i64) {
    let mut opened = GameWorld::open(LegacySave { data }, PLAYER).unwrap();
    opened.sower = world.sower.clone();
    opened.statue_look = world.statue_look;
    opened.take_purse(std::mem::take(&mut world.purse), seed);
    *world = opened;
}

fn check(world: &GameWorld, cell: Cell, frame: &Variant, title: &str) {
    assert_eq!(
        world.purse.fish,
        Some(frame.int("wallet", -1)),
        "{title}, кошелёк"
    );
    let items = world.bag.count_of(Item::STATUE);
    assert_eq!(i64::from(items), frame.int("items", -1), "{title}, рюкзак");
    let state = frame.get("state").unwrap();
    let Some(i) = world.building_at(cell) else {
        assert!(
            state.as_dictionary().unwrap().0.is_empty(),
            "{title}, нет памятника"
        );
        return;
    };
    let s = world.statue(i).expect("Ожидался памятник");
    assert_eq!(
        world.statue_hint(i),
        frame.text("hint", ""),
        "{title}, подсказка"
    );
    assert_eq!(
        world.can_take(i),
        frame.flag("can_take", false),
        "{title}, снятие"
    );
    let price = STATUE_COST.get(usize::from(s.level)).copied().unwrap_or(0);
    assert_eq!(i64::from(price), frame.int("price", -1), "{title}, цена");
    let file = world.save();
    let saved = &file.list("machines")[i];
    for key in [
        "kind",
        "cell",
        "dir",
        "level",
        "look",
        "owner_uid",
        "owner_nick",
        "statue_paid",
        "rubs",
    ] {
        assert_eq!(saved.get(key), state.get(key), "{title}, запись {key}");
    }
    assert_eq!(
        i64::from(s.level),
        state.int("level", -1),
        "{title}, ступень"
    );
    assert_eq!(i64::from(s.look), state.int("look", -1), "{title}, вид");
    assert_eq!(s.owner_uid, state.int("owner_uid", -1), "{title}, хозяин");
    assert_eq!(s.owner_nick, state.text("owner_nick", ""), "{title}, ник");
    assert_eq!(
        i64::from(s.paid),
        state.int("statue_paid", 0),
        "{title}, вложено"
    );
    assert_eq!(i64::from(s.rubs), state.int("rubs", 0), "{title}, гости");
}
