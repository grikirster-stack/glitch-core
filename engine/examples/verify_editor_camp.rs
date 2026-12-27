//! Ластик в лагере по tools/editor_camp_reference.gd. Из Godot берём исходные
//! постройки и действия, в том числе пополнение сундука между отменой и повтором.
use mur_glitch_core::{
    catalog::Item,
    editor::{palette::Palette, stroke::History},
    godot::Variant,
    inventory::{stow, Stack},
    legacy_save::LegacySave,
    skills::Skills,
    terrain::Biome,
    world::{GameWorld, Player},
    worldgen::Cell,
};
use std::collections::BTreeSet;

const PLAYER: Player = Player {
    hotbar: 6,
    skills: Skills(0),
    auto_step: false,
};
const SITES: [&str; 3] = ["chest", "bed", "cache"];

fn main() {
    use Variant::Int;

    let default = concat!(env!("CARGO_MANIFEST_DIR"), "/target/editor_camp.bin");
    let path = std::env::args().nth(1).unwrap_or(default.into());
    let file = std::fs::read(path)
        .expect("Выгрузки нет, сначала запустите tools/editor_camp_reference.gd");
    let dump = Variant::decode(&file).expect("Выгрузка не читается");
    let mut world = open(&dump);
    let bag = world.bag.slots;
    let palette = Palette::new(&world.catalog, vec![]);
    let tools = world.open_editor_tools(&palette);
    assert_eq!(tools.size(), 1);
    let mut history = History::default();
    let mut done = BTreeSet::new();
    let mut refusals = 0;
    let steps = dump.list("steps");
    for (i, step) in steps.iter().enumerate() {
        let (name, args) = step.list("op").split_first().expect("Нет команды");
        let op = name.as_str().unwrap();
        let title = format!("Шаг {i}, {op} {args:?}");
        let mut denied = None;
        match (op, args) {
            ("to", [Int(x), Int(y)]) => {
                let at = Cell {
                    x: i32::try_from(*x).unwrap(),
                    y: i32::try_from(*y).unwrap(),
                };
                denied = history.stroke_to(&mut world, &tools, at, true, true);
            }
            ("put", [Int(id), Int(count)]) => {
                let at = world.camp_chest().expect("Пропал сундук лагеря");
                let index = world.building_at(at).unwrap();
                let chest = world.buildings[index].chest.as_mut().unwrap();
                let item = Item(u16::try_from(*id).unwrap());
                let stack = Stack::new(item, u32::try_from(*count).unwrap());
                assert!(stow(&world.catalog, &mut chest.slots, stack).is_empty());
            }
            ("finish", []) => {
                history.finish(&world);
            }
            ("cancel", []) => {
                history.cancel(&mut world);
            }
            ("undo", []) => {
                history.undo(&mut world);
            }
            ("redo", []) => {
                history.redo(&mut world);
            }
            _ => panic!("{title}: неизвестная команда или аргументы"),
        }
        done.insert(op);
        if denied.is_some() {
            refusals += 1;
        }
        let file = world.save();
        assert_eq!(world.bag.slots, bag, "{title}, вещи в рюкзаке");
        assert_eq!(world.buildings.len(), world.beams.placed().len(), "{title}");
        let marker = world.camp_chest().map_or([-1, -1], |c| [c.x, c.y]);
        for (key, actual) in [
            ("camp", Variant::Vector2i(marker)),
            ("drops", Int(file.list("items").len() as i64)),
            ("undo", Int(history.undo_len() as i64)),
            ("redo", Int(history.redo_len() as i64)),
            ("strokes", Int(history.strokes as i64)),
            ("erased", Int(history.erased as i64)),
            ("denied", denied.unwrap_or_default().into()),
        ] {
            assert_eq!(step.get(key), Some(&actual), "{title}, {key}");
        }
        for key in SITES {
            let at = dump.get(key).unwrap().get("cell").unwrap();
            let mut here = file
                .list("machines")
                .iter()
                .filter(|m| m.get("cell") == Some(at));
            let actual = here.next();
            assert!(here.next().is_none(), "{title}, две постройки в {at:?}");
            let expected = step.get(key).unwrap().as_dictionary().unwrap();
            if expected.0.is_empty() {
                assert!(actual.is_none(), "{title}, осталась постройка {key}");
                continue;
            }
            let building = actual.unwrap_or_else(|| panic!("{title}, пропала постройка {key}"));
            let fields = building.as_dictionary().unwrap();
            assert_eq!(fields.0.len(), expected.0.len(), "{title}, поля {key}");
            for (field, value) in &expected.0 {
                let field = field.as_str().unwrap();
                assert_eq!(building.get(field), Some(value), "{title}, {key}.{field}");
            }
        }
    }
    for op in ["to", "put", "finish", "cancel", "undo", "redo"] {
        assert!(done.contains(op), "Не проверена команда {op}");
    }
    assert!(history.erased > 0 && refusals > 0);
    println!(
        "Лагерь: шагов {}, стёрто {}, отказов {refusals}",
        steps.len(),
        history.erased
    );
}

fn open(dump: &Variant) -> GameWorld {
    let seed = dump.get("seed").unwrap().as_int().unwrap();
    let mut data = GameWorld::new_workshop(seed, Biome::Meadow, PLAYER, 1).save();
    let Some(Variant::Array(buildings)) = data.get_mut("machines") else {
        panic!("Мир без списка построек");
    };
    for key in SITES {
        let source = dump.get(key).expect(key);
        let cell = source.get("cell").unwrap();
        buildings.retain(|b| b.get("cell") != Some(cell));
        buildings.push(source.clone());
    }
    GameWorld::open(LegacySave { data }, PLAYER).unwrap()
}
