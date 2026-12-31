use super::*;
use mur_glitch_core::world::{petal, Card};
use std::{
    fs,
    path::PathBuf,
    time::{SystemTime, UNIX_EPOCH},
};

fn folder() -> PathBuf {
    let now = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap()
        .as_nanos();
    let dir = std::env::temp_dir().join(format!("mur-thread-{}-{now}", std::process::id()));
    fs::create_dir(&dir).unwrap();
    dir
}

fn petals() -> Scene {
    let mut scene = terrace();
    scene.world.bag.slots[0] = Stack::new(petal(1), 4);
    scene.world.bag.slots[13] = Stack::new(petal(1), 3);
    scene
}

fn click(scene: &mut Scene, x: i32, down: bool, save: impl FnOnce(u8) -> std::io::Result<u8>) {
    let (left, top) = scene.corner();
    let at = (x * SIZE + 8 - left, 13 * SIZE + 8 - top);
    scene.step_game(
        |_| false,
        Press {
            at,
            second: down,
            ..Press::default()
        },
        save,
    );
}

#[test]
fn thread_uses_two_fresh_presses_at_any_distance_but_first_turns_the_machine() {
    let mut scene = petals();
    for (device, word) in [
        (Device::Keys, "ПКМ"),
        (Device::Gamepad, "LT"),
        (Device::Touch, "строить"),
    ] {
        scene.play_with(device);
        let hint = scene.plate().unwrap().1.join(" ");
        assert!(hint.contains(word), "{hint}");
    }
    scene.play_with(Device::Keys);
    scene
        .world
        .build(Machine::Mirror, Cell { x: 102, y: 13 })
        .unwrap();
    click(&mut scene, 102, true, |_| panic!());
    assert!(scene.sewing.question().is_none());
    assert!(scene
        .world
        .paws
        .events
        .iter()
        .any(|e| matches!(e, mur_glitch_core::paws::Event::Turned { .. })));
    click(&mut scene, 102, false, |_| panic!());
    for _ in 0..45 {
        click(&mut scene, 113, true, |_| panic!());
    }
    assert!(scene.sewing.question().is_some());
    click(&mut scene, 113, false, |_| panic!());
    click(&mut scene, 113, true, |bit| {
        assert_eq!(bit, 1);
        Ok(0)
    });
    assert_eq!(scene.world.bag.count_of(petal(1)), 1);
    assert_eq!(scene.sewn.light, 1);
    assert!(scene.cues.iter().any(|c| c.sound == Sound::Fanfare));
    assert!(scene.thread_hint().is_none());
    assert!(!scene
        .notes
        .notes()
        .iter()
        .any(|n| n.original().starts_with("Вшить в нашивку")));
}

/// С лепестком в лапе котик ходит к озеру и ищет, кто стучит. Пока на нитку лепестков мало, плашка повторяет совет
/// карточки, а «у тебя 4» говорит, когда больше не о чем. Хватает — это уже дело, и оно первое.
#[test]
fn a_few_petals_do_not_hide_the_advice_of_the_card() {
    let mut scene = petals();
    let says = |scene: &mut Scene, advice: Option<&str>| {
        let card = scene.world.now(false).unwrap();
        scene.now.card = advice.map(|detail| Card {
            detail: detail.into(),
            ..card
        });
        scene.plate().unwrap().1.join(" ")
    };
    let more = std::mem::take(&mut scene.world.bag.slots[13]);
    assert_eq!(says(&mut scene, Some("Иди к озеру")), "Иди к озеру");
    assert!(says(&mut scene, None).contains("у тебя 4"));
    scene.world.bag.slots[13] = more;
    assert!(says(&mut scene, Some("Иди к озеру")).starts_with("ПКМ"));
}

#[test]
fn thread_prompt_is_visible_on_a_phone_and_expires_without_removing_other_news() {
    let mut scene = petals();
    scene.say("Старая записка");
    click(&mut scene, 113, true, |_| panic!());
    click(&mut scene, 113, false, |_| panic!());
    let (_, until) = scene.sewing.question().unwrap();
    scene.play_with(Device::Touch);
    assert!(scene.thread_hint().unwrap().starts_with("Повтори тап"));
    scene.play_with(Device::Keys);
    scene.world.clock.seconds = until;
    click(&mut scene, 113, false, |_| panic!());
    assert!(scene.thread_hint().unwrap().contains("Ещё раз ПКМ"));
    click(&mut scene, 113, false, |_| panic!());
    assert!(scene.sewing.question().is_none());
    assert!(scene
        .notes
        .notes()
        .iter()
        .any(|n| n.original() == "Старая записка"));
    assert!(!scene
        .notes
        .notes()
        .iter()
        .any(|n| n.original().starts_with("Вшить в нашивку")));
}

#[test]
fn thread_is_paid_once_and_a_broken_profile_never_costs_petals() {
    let dir = folder();
    let mut scene = petals();
    let mut second = petals();
    let save = |bit| worlds::grant_thread(&dir, None, bit);
    let path = dir.join("threads.txt");
    let draft = dir.join("threads-1234567890abcdef.new");
    fs::write(&draft, b"broken").unwrap();
    let lock = fs::File::create(dir.join("threads.lock")).unwrap();
    lock.try_lock().unwrap();
    assert!(save(1).is_err());
    drop(lock);
    let before = scene.world.bag.slots;
    let settings = dir.join("settings.cfg");
    for block in [&settings, &path] {
        let broken = b"[atelier]\nlight=\"broken";
        fs::write(block, broken).unwrap();
        for down in [true, false, true, false] {
            click(&mut scene, 102, down, save)
        }
        assert_eq!(fs::read(block).unwrap(), broken);
        assert_eq!(scene.sewn.light, 0);
        assert_eq!(scene.world.bag.slots, before);
        assert!(scene.sewing.question().is_none());
        assert!(!scene.cues.iter().any(|c| c.sound == Sound::Fanfare));
        fs::remove_file(block).unwrap();
    }
    for s in [&mut scene, &mut second] {
        for down in [true, false, true, false] {
            click(s, 102, down, save)
        }
        assert_eq!(s.sewn.light, 1);
        assert!(s.sewing.question().is_none());
    }
    assert_eq!(scene.world.bag.count_of(petal(1)), 1);
    assert_eq!(second.world.bag.slots, before);
    assert!(!second.cues.iter().any(|c| c.sound == Sound::Fanfare));
    assert_eq!(worlds::profile(&dir, None).light_threads, 1);
    assert_eq!(fs::read(&draft).unwrap(), b"broken");
    fs::remove_dir_all(dir).unwrap();
}

#[test]
fn thread_combines_both_profiles_and_rust_purchases_without_writing_to_godot() {
    let dir = folder();
    let godot = dir.join("Мур-Глитч");
    fs::create_dir(&godot).unwrap();
    let path = godot.join("profile.cfg");
    let profile = "[atelier]\nlight=2\n";
    fs::create_dir(&path).unwrap();
    assert!(worlds::grant_thread(&dir, Some(&dir), 2).is_err());
    assert!(!dir.join("threads.txt").exists());
    fs::remove_dir(&path).unwrap();
    fs::write(&path, profile).unwrap();
    fs::write(dir.join("settings.cfg"), "[atelier]\nlight=4\n").unwrap();
    let grant = |bit| worlds::grant_thread(&dir, Some(&dir), bit).unwrap();
    assert_eq!(grant(1), 6);
    assert_eq!(grant(2), 7);
    assert_eq!(grant(128), 7);
    assert_eq!(worlds::profile(&dir, Some(&dir)).light_threads, 135);
    assert_eq!(worlds::profile(&dir, None).light_threads, 133);
    assert_eq!(fs::read_to_string(path).unwrap(), profile);
    fs::remove_dir_all(dir).unwrap();
}
