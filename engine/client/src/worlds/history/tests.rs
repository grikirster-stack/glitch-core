use super::{dawn, directory, entry};
use mur_glitch_core::{
    godot::Variant,
    skills::Skills,
    terrain::Biome,
    world::{save, GameWorld, Player},
};
use std::{
    fs,
    path::{Path, PathBuf},
    time::{Duration, UNIX_EPOCH},
};

fn sample(tag: &str) -> (PathBuf, PathBuf, PathBuf, Variant) {
    let own = std::env::temp_dir().join(format!("mur-history-{tag}-{}", std::process::id()));
    let _ = fs::remove_dir_all(&own);
    fs::create_dir_all(&own).unwrap();
    let path = own.join("s_Имя.mgw");
    let copies = own.join("history/s_Имя.mgw");
    let player = Player {
        hotbar: 10,
        skills: Skills(0),
        auto_step: false,
    };
    let mut world = GameWorld::new(4242, Biome::Meadow, player);
    world.title = "Имя".into();
    (own, path, copies, world.save())
}

fn written(path: &Path, tree: &mut Variant, day: i64) -> Vec<u8> {
    tree.get_mut("game").unwrap().set("day_number", day);
    let bytes = save::encode(tree);
    fs::write(path, &bytes).unwrap();
    bytes
}

#[test]
fn entry_is_unique_and_skips_an_identical_dawn() {
    let (own, path, copies, mut tree) = sample("entry");
    let one = written(&path, &mut tree, 1);
    entry(&own, &path, 1, &one).unwrap();
    entry(&own, &path, 1, &one).unwrap();
    assert!(fs::read(copies.join("e1.mgw")).unwrap() == one);
    let two = written(&path, &mut tree, 2);
    dawn(&own, &path, 2, &two).unwrap();
    entry(&own, &path, 2, &two).unwrap();
    assert!(!copies.join("e1.mgw").exists());
    assert!(!copies.join("e2.mgw").exists());

    // В тот же день игра продолжалась. Совпадения номера дня мало.
    tree.get_mut("game").unwrap().set("time_of_day", 0.75);
    let later = written(&path, &mut tree, 2);
    entry(&own, &path, 2, &later).unwrap();
    assert!(fs::read(copies.join("e2.mgw")).unwrap() == later);
    assert!(fs::read(copies.join("d2.mgw")).unwrap() == two);
    let three = written(&path, &mut tree, 3);
    entry(&own, &path, 3, &three).unwrap();
    assert!(!copies.join("e2.mgw").exists());
    assert!(fs::read(copies.join("e3.mgw")).unwrap() == three);
    fs::remove_dir_all(own).unwrap();
}

#[test]
fn thinning_keeps_three_recent_and_three_older_fifths_even_after_rewind() {
    let (own, path, copies, mut tree) = sample("thin");
    let first = written(&path, &mut tree, 1);
    entry(&own, &path, 1, &first).unwrap();
    fs::write(copies.join("d01.mgw"), b"other").unwrap();
    let check = |days: [i64; 6]| {
        assert_eq!(fs::read_dir(&copies).unwrap().count(), days.len() + 2);
        for day in days {
            assert!(copies.join(format!("d{day}.mgw")).is_file(), "день {day}");
        }
    };
    // У дней 21–23 одинаковая метка времени. При возврате первым выбывает 21-й.
    for (i, day) in [5, 10, 15, 20, 21, 22, 23, 6, 7, 8].into_iter().enumerate() {
        let bytes = written(&path, &mut tree, day);
        dawn(&own, &path, day, &bytes).unwrap();
        let copy = copies.join(format!("d{day}.mgw"));
        let tick = if (21..=23).contains(&day) {
            4
        } else {
            i as u64
        };
        let file = fs::File::options().write(true).open(copy).unwrap();
        file.set_modified(UNIX_EPOCH + Duration::from_secs(1_600_000_000 + tick * 4))
            .unwrap();
        match day {
            23 => check([23, 22, 21, 20, 15, 10]),
            6 => check([6, 23, 22, 20, 15, 10]),
            _ => (),
        }
    }
    check([8, 7, 6, 20, 15, 10]);
    assert_eq!(fs::read(copies.join("d01.mgw")).unwrap(), b"other");
    assert!(fs::read(copies.join("e1.mgw")).unwrap() == first);
    fs::remove_dir_all(own).unwrap();
}

#[test]
fn a_replaced_slot_or_foreign_path_cannot_change_history() {
    let (own, path, copies, mut tree) = sample("changed");
    let one = written(&path, &mut tree, 1);
    entry(&own, &path, 1, &one).unwrap();
    let stale = written(&path, &mut tree, 2);
    tree.get_mut("game").unwrap().set("time_of_day", 0.8);
    let current = written(&path, &mut tree, 2);
    assert!(entry(&own, &path, 2, &stale).is_err());
    assert!(dawn(&own, &path, 2, &stale).is_err());
    let elsewhere = own.join("other");
    fs::create_dir(&elsewhere).unwrap();
    for other in [elsewhere.join("s_Имя.mgw"), own.join("save_s_Имя.sav")] {
        fs::write(&other, &current).unwrap();
        assert!(entry(&own, &other, 2, &current).is_err());
        assert!(dawn(&own, &other, 2, &current).is_err());
        assert!(fs::read(other).unwrap() == current);
    }
    assert!(fs::read(path).unwrap() == current);
    assert!(fs::read(copies.join("e1.mgw")).unwrap() == one);
    assert_eq!(fs::read_dir(copies).unwrap().count(), 1);
    fs::remove_dir_all(own).unwrap();
}

#[cfg(unix)]
#[test]
fn history_does_not_follow_links_to_another_world() {
    use std::os::unix::fs::symlink;
    let (own, path, copies, mut tree) = sample("links");
    let bytes = written(&path, &mut tree, 2);
    let other = own.join("other");
    fs::create_dir(&other).unwrap();
    fs::create_dir(own.join("history")).unwrap();
    symlink(&other, &copies).unwrap();
    assert!(entry(&own, &path, 2, &bytes).is_err());
    assert_eq!(fs::read_dir(&other).unwrap().count(), 0);
    fs::remove_file(&copies).unwrap();
    fs::create_dir(&copies).unwrap();
    let target = other.join("mine.mgw");
    fs::write(&target, b"other").unwrap();
    let link = copies.join("d2.mgw");
    symlink(&target, &link).unwrap();
    assert!(dawn(&own, &path, 2, &bytes).is_err());
    assert_eq!(fs::read_link(link).unwrap(), target);
    assert_eq!(fs::read(target).unwrap(), b"other");
    fs::remove_dir_all(own).unwrap();
}

#[test]
fn the_directory_lookup_creates_nothing_and_a_failed_write_keeps_the_entry() {
    let (own, path, copies, mut tree) = sample("blocked");
    let one = written(&path, &mut tree, 1);
    assert_eq!(directory(&own, &path).unwrap(), copies);
    assert!(!own.join("history").exists());
    assert!(entry(&own, &path, 2, &one).is_err());
    assert!(!copies.exists());
    entry(&own, &path, 1, &one).unwrap();
    let two = written(&path, &mut tree, 2);
    let temp = copies.join(format!("e2.{}.tmp", std::process::id()));
    fs::write(&temp, b"busy").unwrap();
    assert!(entry(&own, &path, 2, &two).is_err());
    assert!(fs::read(copies.join("e1.mgw")).unwrap() == one);
    assert!(!copies.join("e2.mgw").exists());
    assert_eq!(fs::read(temp).unwrap(), b"busy");
    fs::remove_dir_all(own).unwrap();
}

#[test]
fn foreign_bytes_dont_replace_a_dawn_and_undo_also_counts_as_a_copy() {
    let (own, path, copies, mut tree) = sample("undo");
    let one = written(&path, &mut tree, 1);
    dawn(&own, &path, 1, &one).unwrap();
    let other = include_bytes!("../../../../../tools/fixtures/saves/v0.93.4.sav");
    fs::write(&path, other).unwrap();
    assert!(dawn(&own, &path, 1, other).is_err());
    assert!(fs::read(copies.join("d1.mgw")).unwrap() == one);

    let two = written(&path, &mut tree, 2);
    fs::write(copies.join("u2.mgw"), &two).unwrap();
    entry(&own, &path, 2, &two).unwrap();
    assert!(!copies.join("e2.mgw").exists());
    assert!(fs::read(copies.join("u2.mgw")).unwrap() == two);
    fs::remove_dir_all(own).unwrap();
}
