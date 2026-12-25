//! Настоящие сохранения прошлых релизов. Рядом с каждым лежит опись мира, которую составила
//! та же старая версия игры сценарием tools/fixtures/saves/make_fixture.gd.
use mur_glitch_core::{
    godot::Variant,
    legacy_save::{Bundle, Error, LegacySave},
    terrain::Biome,
};
use std::collections::BTreeMap;

macro_rules! release {
    ($tag:literal) => {
        (
            $tag,
            include_bytes!(concat!("../../tools/fixtures/saves/", $tag, ".sav")).as_slice(),
            include_str!(concat!("../../tools/fixtures/saves/", $tag, ".expect")),
        )
    };
}

const RELEASES: [(&str, &[u8], &str); 3] = [
    release!("v0.20.0"),
    release!("v0.60.0"),
    release!("v0.93.4"),
];

fn list<'a>(data: &'a Variant, key: &str) -> &'a [Variant] {
    match data.get(key) {
        Some(Variant::Array(items)) => items,
        other => panic!("{key} — не список, а {other:?}"),
    }
}

/// Сколько каких предметов в ячейках `[номер, количество]`.
fn count<'a>(slots: impl IntoIterator<Item = &'a Variant>) -> String {
    let mut items = BTreeMap::new();
    for slot in slots {
        let Variant::Array(pair) = slot else {
            panic!("ячейка {slot:?}")
        };
        let [id, count] = [0, 1].map(|i| pair[i].as_int().unwrap());
        if count > 0 {
            *items.entry(id.to_string()).or_insert(0) += count;
        }
    }
    let rows: Vec<_> = items
        .iter()
        .map(|(id, n)| format!("\t\t\"{id}\": {n}"))
        .collect();
    rows.join(",\n")
}

/// Опись в том же виде, что у make_fixture.gd.
fn describe(tag: &str, save: &LegacySave) -> String {
    let data = &save.data;
    let machines = list(data, "machines");
    let kind = |machine: &Variant| machine.get("kind").unwrap().as_str().unwrap().to_owned();
    let mut places: Vec<_> = machines
        .iter()
        .map(|machine| {
            let Some(Variant::Vector2i([x, y])) = machine.get("cell") else {
                panic!("постройка без клетки")
            };
            format!("\t\t\"{}@{x},{y}\"", kind(machine))
        })
        .collect();
    places.sort();
    let chests = machines.iter().filter(|machine| kind(machine) == "Chest");
    let player = data.get("player").unwrap();
    let (Some(Variant::Vector2(at)), Some(Variant::Float(hp))) =
        (player.get("pos"), player.get("hp"))
    else {
        panic!("герой {player:?}")
    };
    let [x, y] = at.map(|v| (v / 16.0).floor());
    format!(
        "{{\n\t\"chests\": {{\n{}\n\t}},\n\t\"file_version\": {},\n\t\"hp\": {hp:?},\n\t\"inv\": {{\n{}\n\t}},\n\
         \t\"items_ground\": {},\n\t\"machines\": [\n{}\n\t],\n\t\"player\": [\n\t\t{x},\n\t\t{y}\n\t],\n\
         \t\"seed\": {},\n\t\"tag\": \"{tag}\"\n}}",
        count(chests.flat_map(|chest| list(chest, "slots"))),
        data.get("version").unwrap().as_int().unwrap(),
        count(list(player, "inv")),
        list(data, "items").len(),
        places.join(",\n"),
        save.summary().seed,
    )
}

#[test]
fn old_releases_open_with_everything_inside() {
    for (tag, file, expected) in RELEASES {
        let save = LegacySave::read(file).unwrap();
        let actual = describe(tag, &save);
        for (old, new) in expected.lines().zip(actual.lines()) {
            assert_eq!(old, new, "{tag}");
        }
        assert_eq!(expected.lines().count(), actual.lines().count(), "{tag}");

        let grid = save.grid().unwrap();
        assert!(grid.explored.contains(&1) && grid.tiles.contains(&1));
        let summary = save.summary();
        assert_eq!((summary.day, summary.home_seed), (1, 31337), "{tag}");
        assert_eq!(summary.biome, Biome::Meadow.id(), "{tag}");
        assert!(summary.nicks.is_empty() && !summary.creative, "{tag}");
    }
}

#[test]
fn broken_files_are_refused_without_panic() {
    let refuse = |file: &[u8]| LegacySave::read(file).err();
    let file = RELEASES[0].1;
    assert_eq!(refuse(b""), Some(Error::Foreign));
    assert_eq!(refuse(b"PNG, not a save"), Some(Error::Foreign));
    assert_eq!(refuse(&file[..11]), Some(Error::Foreign));
    for cut in (12..file.len()).step_by(997) {
        assert_eq!(refuse(&file[..cut]), Some(Error::Damaged), "обрыв на {cut}");
    }
    // Версия и размер распакованных данных — с 4-го и 8-го байта.
    for (at, value, error) in [
        (4, 4, Error::Newer),
        (8, 1000, Error::Damaged),
        (8, u32::MAX, Error::TooBig),
    ] {
        let mut changed = file.to_vec();
        changed[at..at + 4].copy_from_slice(&value.to_le_bytes());
        assert_eq!(refuse(&changed), Some(error));
    }
    for at in (12..file.len()).step_by(499) {
        let mut changed = file.to_vec();
        changed[at] ^= 0x55;
        let _ = LegacySave::read(&changed).map(|save| save.grid().is_ok());
    }
}

/// `Save.pack_bundle(" Для друга ", [1, 2, 3], {"snow": [4], "луна": [5]})` из Godot 4.7.2.
const BUNDLE: &str = "\
    4743504b010000001b0000000300000004000000050000007469746c65000000 \
    040000001300000020d094d0bbd18f20d0b4d180d183d0b3d0b0200004000000 \
    040000006d61696e1d000000030000000102030004000000050000007061726b \
    730000001b000000020000000400000004000000736e6f771d00000001000000 \
    040000000400000008000000d0bbd183d0bdd0b01d0000000100000005000000";

#[test]
fn friend_file_keeps_known_biomes_only() {
    let digits: Vec<_> = BUNDLE.bytes().filter(u8::is_ascii_hexdigit).collect();
    let pairs = digits
        .chunks(2)
        .map(|pair| std::str::from_utf8(pair).unwrap());
    let mut file: Vec<_> = pairs
        .map(|pair| u8::from_str_radix(pair, 16).unwrap())
        .collect();
    let bundle = Bundle::read(&file).unwrap();
    assert_eq!(bundle.title, "Для друга");
    assert_eq!(bundle.main, [1, 2, 3]);
    assert_eq!(bundle.parks, [(Biome::Snow, vec![4])]);

    for cut in 0..file.len() {
        assert!(Bundle::read(&file[..cut]).is_err(), "обрыв на {cut}");
    }
    assert_eq!(Bundle::read(RELEASES[0].1).err(), Some(Error::Foreign));
    file[4] = 2;
    assert_eq!(Bundle::read(&file).err(), Some(Error::Newer));
}
