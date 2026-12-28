use super::*;
use mur_glitch_core::{godot::zstd, skills::Skills, world::save};
use std::hash::{BuildHasher, RandomState};

const PLAYER: Player = Player {
    hotbar: 6,
    skills: Skills(0),
    auto_step: true,
};

fn files() -> PathBuf {
    let dir = std::env::temp_dir().join(format!("mur-flight-{}", RandomState::new().hash_one(())));
    fs::create_dir(&dir).unwrap();
    dir
}

/// Та же упаковка, что в Save.encode у FirstFlight._checkpoint.
fn godot(tree: &Variant) -> Vec<u8> {
    let raw = tree.encode();
    let mut bytes = b"GCSV".to_vec();
    bytes.extend(3_u32.to_le_bytes());
    bytes.extend((raw.len() as u32).to_le_bytes());
    bytes.extend(zstd::compress(&raw));
    bytes
}

#[test]
fn solo_and_host_keep_their_own_story_and_unknown_fields() {
    let root = files();
    let own = root.join("worlds");
    let chapter = Chapter::Postcard;
    let mut solo = GameWorld::begin_chapter(chapter, PLAYER, Cargo::Bridge, false).save();
    solo.set("deaths", 2);
    solo.set("future", "неизвестный раздел");
    let mut host = solo.clone();
    host.set("deaths", 5);
    host.get_mut("post")
        .unwrap()
        .set("ack", vec![Variant::Int(7)]);
    let originals = [
        (root.join("flight_solo_postcard.sav"), godot(&solo)),
        (root.join("flight_host_postcard.sav"), godot(&host)),
    ];
    for (file, bytes) in &originals {
        fs::write(file, bytes).unwrap();
    }

    import(&own, &root).unwrap();
    let kept = |file| save::decode(&fs::read(file).unwrap()).unwrap().data;
    assert!(kept(path(&own, chapter)) == solo);
    assert!(kept(own.join("flights/host/postcard.mgw")) == host);
    let (active, _) = resume(&own, chapter, PLAYER);
    assert_eq!(active.unwrap().deaths, 2);
    for (file, bytes) in originals {
        assert!(fs::read(file).unwrap() == bytes);
    }
    fs::remove_dir_all(root).unwrap();
}

#[test]
fn a_bad_chapter_does_not_replace_an_existing_journal_or_block_another() {
    let root = files();
    let own = root.join("worlds");
    let chapter = Chapter::Radio;
    let mut tree = GameWorld::begin_chapter(chapter, PLAYER, Cargo::Light, true).save();
    let original = godot(&tree);
    fs::write(root.join("flight_solo_postcard.sav"), b"GCSV").unwrap();
    fs::write(root.join("flight_solo_post_cargo.sav"), &original).unwrap();
    fs::write(root.join("flight_solo_post_radio.sav"), &original).unwrap();
    tree.set("post", Variant::Nil);
    fs::write(root.join("flight_host_post_radio.sav"), godot(&tree)).unwrap();
    import(&own, &root).unwrap();
    assert!(!path(&own, Chapter::Postcard).exists());
    assert!(!path(&own, Chapter::Cargo).exists());
    assert!(!own.join("flights/host/post_radio.mgw").exists());
    assert!(resume(&own, chapter, PLAYER).0.is_some());

    // Даже повреждённый местный журнал не заменяем при повторе переноса.
    let local = path(&own, chapter);
    fs::write(&local, b"local").unwrap();
    import(&own, &root).unwrap();
    assert_eq!(fs::read(local).unwrap(), b"local");
    assert_eq!(
        fs::read(root.join("flight_solo_postcard.sav")).unwrap(),
        b"GCSV"
    );
    fs::remove_dir_all(root).unwrap();
}
