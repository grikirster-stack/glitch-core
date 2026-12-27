//! Сверка палитры и быстрого ряда с tools/editor_palette_reference.gd.
//! Из Godot берём альбом и нажатия. Состав вкладок и состояние после каждого
//! шага, включая повторное открытие, Rust получает самостоятельно.
use mur_glitch_core::{
    catalog::Catalog,
    editor::palette::{Palette, Sketch, Tools},
    godot::Variant,
    terrain::Biome,
};
use std::collections::BTreeSet;

fn main() {
    let default = concat!(env!("CARGO_MANIFEST_DIR"), "/target/editor_palette.bin");
    let path = std::env::args().nth(1).unwrap_or(default.into());
    let file = std::fs::read(path)
        .expect("Выгрузки нет, сначала запустите tools/editor_palette_reference.gd");
    let dump = Variant::decode(&file).expect("Выгрузка не читается");
    let lands = dump.as_array().unwrap();
    assert_eq!(lands.len(), Biome::ALL.len());
    let mut seen = BTreeSet::new();
    let (mut empty, mut album) = (false, false);
    let (mut tabs, mut brushes, mut cases, mut steps) = (0, 0, 0, 0);
    for land in lands {
        let number = field(land, "biome").as_int().unwrap();
        let biome = Biome::ALL[usize::try_from(number).unwrap()];
        assert!(seen.insert(biome.id()), "Повторяется край {}", biome.id());
        let catalog = Catalog::new(biome);
        let sketches = field(land, "sketches").as_array().unwrap();
        empty |= sketches.is_empty();
        album |= sketches.len() > 1;
        let sketches = sketches
            .iter()
            .map(|s| Sketch {
                id: field(s, "id").as_int().unwrap(),
                title: field(s, "title").as_str().unwrap().to_owned(),
            })
            .collect();
        let pal = Palette::new(&catalog, sketches);
        brushes += check_tabs(&pal, &catalog, land.list("tabs"));
        tabs += pal.tabs().len();
        cases += land.list("cases").len();
        steps += replay(&pal, biome.id(), land.list("cases"));
    }
    assert!(empty && album, "Нужны пустой альбом и несколько набросков");
    println!(
        "Палитра: краёв {}, вкладок {tabs}, кистей {brushes}, сценариев {cases}, шагов {steps}",
        seen.len()
    );
}

fn field<'a>(row: &'a Variant, key: &str) -> &'a Variant {
    row.get(key).expect(key)
}

fn check_tabs(pal: &Palette, catalog: &Catalog, tabs: &[Variant]) -> usize {
    let land = catalog.biome.id();
    assert!(!tabs.is_empty(), "{land}: нет вкладок");
    assert_eq!(pal.tabs().len(), tabs.len(), "{land}: вкладки");
    let mut count = 0;
    for (tab, row) in pal.tabs().iter().zip(tabs) {
        let title = format!("{land}, вкладка {}", tab.id);
        for (key, value) in [
            ("id", tab.id.as_str()),
            ("name", tab.name),
            ("about", tab.about),
        ] {
            assert_eq!(Some(value), field(row, key).as_str(), "{title}, {key}");
        }
        assert_eq!(&tab.icon.pair(), field(row, "icon"), "{title}, значок");
        let expected = field(row, "brushes").as_array().unwrap();
        assert_eq!(tab.brushes.len(), expected.len(), "{title}, число кистей");
        for (i, (&brush, entry)) in tab.brushes.iter().zip(expected).enumerate() {
            assert_eq!(
                pal.from_pair(field(entry, "pair")),
                Some(brush),
                "{title}, чтение кисти {i}"
            );
            for (key, actual) in [
                ("pair", brush.pair()),
                ("name", Variant::String(pal.name(catalog, brush))),
                ("seed", brush.is_seed().into()),
                ("sheath", brush.sheath(catalog).into()),
                ("machine", brush.is_machine(catalog).into()),
            ] {
                assert_eq!(&actual, field(entry, key), "{title}, кисть {i}, {key}");
            }
            count += 1;
        }
    }
    assert!(count > 0, "{land}: нет кистей");
    count
}

fn replay(pal: &Palette, land: &str, cases: &[Variant]) -> usize {
    let mut done = BTreeSet::new();
    let mut picked = Vec::new();
    let mut rejected = false;
    let mut count = 0;
    for (i, case) in cases.iter().enumerate() {
        let saved = field(case, "saved");
        assert!(
            saved.as_dictionary().is_some(),
            "{land}, сценарий {i}: нет сохранения"
        );
        let mut tools = Tools::open(pal, saved);
        let steps = case.list("steps");
        assert!(!steps.is_empty(), "{land}, сценарий {i}: нет шагов");
        let mut state = Variant::Nil;
        for (j, step) in steps.iter().enumerate() {
            let (name, args) = step.list("op").split_first().expect("Нет команды");
            let op = name.as_str().unwrap();
            let title = format!("{land}, сценарий {i}, шаг {j}, {op}");
            assert_eq!(op == "open", j == 0, "{title}: сначала нужна open");
            match (op, args) {
                ("open", []) => {}
                ("pick", [pair]) => {
                    if let Some(brush) = pal.from_pair(pair) {
                        picked.push(brush);
                        tools.pick(pal, brush);
                    } else {
                        rejected = true;
                    }
                }
                ("select", [Variant::Int(n)]) => tools.select(pal, *n),
                ("tool", [Variant::Int(n)]) => tools.set_tool(*n),
                ("size", [Variant::Int(n)]) => tools.step_size(*n),
                ("density", []) => tools.step_density(),
                ("restore", []) => tools = Tools::open(pal, &state),
                _ => panic!("{title}: неизвестная команда или аргументы {args:?}"),
            }
            // Сравниваем по именам, не полагаясь на порядок полей в словаре.
            state = Variant::Nil;
            tools.write(&mut state);
            let expected = field(step, "state");
            for key in ["quick", "sel", "tool", "sizes", "density"] {
                assert_eq!(field(&state, key), field(expected, key), "{title}, {key}");
            }
            assert_eq!(
                Some(tools.tool().name()),
                field(step, "tool_name").as_str(),
                "{title}"
            );
            assert_eq!(Some(tools.size()), field(step, "size").as_int(), "{title}");
            assert_eq!(
                Some(tools.seed_chance()),
                field(step, "chance").as_float(),
                "{title}"
            );
            done.insert(op);
            count += 1;
        }
    }
    for op in [
        "open", "pick", "select", "tool", "size", "density", "restore",
    ] {
        assert!(done.contains(op), "{land}: не проверена команда {op}");
    }
    assert!(rejected, "{land}: нет отказа при выборе неверной кисти");
    for brush in pal.tabs().iter().flat_map(|tab| &tab.brushes) {
        assert!(picked.contains(brush), "{land}: не выбирали {brush:?}");
    }
    count
}
