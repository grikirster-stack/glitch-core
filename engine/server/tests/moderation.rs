//! Модератор рядом с сервером: окно разговора, решения службы и сроки мурчания живут в файлах, как у Godot.
use mur_glitch_core::{godot::Variant, world::Crossing};
use mur_server::moderation::{Mode, Moderation, NOTE_PARDON, NOTE_PURR_10};
use std::{fs, path::PathBuf};

/// Сравнивать события хода по тексту: у них нет равенства, а порядок важен.
fn same(crossings: &[Crossing], expected: &[Crossing]) -> bool {
    format!("{crossings:?}") == format!("{expected:?}")
}

const NOON: i64 = 1_800_000_000;

fn folder(name: &str) -> PathBuf {
    let folder = std::env::temp_dir().join(format!("mur-moderation-{name}-{}", std::process::id()));
    let _ = fs::remove_dir_all(&folder);
    folder
}

fn json(path: &std::path::Path) -> Variant {
    Variant::from_json(&fs::read_to_string(path).unwrap()).unwrap()
}

fn verdict(watch: &Moderation, id: i64, who: &str, step: &str) {
    let text = format!(
        r#"{{"version":1,"id":{id},"t":{NOON},"n":3,"mode":"act","by":"model","verdicts":[
            {{"who":"{who}","category":"bullying","confidence":0.97,"why":"травля","step":"{step}","owner":false}},
            {{"who":"x","category":"bullying","confidence":0.9,"why":"","step":"ban_forever","owner":false}},
            {{"who":"{}","category":"rude","confidence":"высокая","why":"","step":"warn","owner":false}}
        ]}}"#,
        "z".repeat(30)
    );
    fs::write(watch.folder().join("verdict.json"), text).unwrap();
}

#[test]
fn the_window_holds_tags_instead_of_names_and_goes_on_after_a_restart() {
    let root = folder("window");
    let mut watch = Moderation::open(Mode::Act, &root, "Мурград", NOON).unwrap();
    let players = vec![(11, "Мура".to_string()), (12, "Пушок".to_string())];
    watch.heard(11, true, "Привет!", NOON);
    watch.heard(12, false, "пойдём копать", NOON + 1);
    watch.step(&players, NOON + 1);
    let window = fs::read_to_string(watch.folder().join("window.json")).unwrap();
    assert!(
        !window.contains("Мура") && !window.contains("Пушок") && !window.contains("\"11\""),
        "{window}"
    );
    let lines = json(&watch.folder().join("window.json"));
    let lines = lines.get("lines").and_then(Variant::as_array).unwrap();
    assert_eq!(lines.len(), 2);
    assert_eq!(lines[0].text("kind", ""), "phrase");
    assert_eq!(lines[1].text("who", ""), watch.tag(12));
    assert_eq!(watch.tag(12).len(), 12);
    assert_ne!(watch.tag(11), watch.tag(12));
    // Перезапуск: метки те же (тайна в папке), счёт реплик продолжается.
    let tag = watch.tag(12);
    drop(watch);
    let mut again = Moderation::open(Mode::Act, &root, "Мурград", NOON + 5).unwrap();
    assert_eq!(again.tag(12), tag);
    again.heard(11, false, "ещё", NOON + 6);
    again.step(&players, NOON + 9);
    let lines = json(&again.folder().join("window.json"));
    let numbers: Vec<_> = lines
        .get("lines")
        .and_then(Variant::as_array)
        .unwrap()
        .iter()
        .map(|l| l.int("n", 0))
        .collect();
    assert_eq!(numbers, [1, 2, 3]);
    fs::remove_dir_all(root).unwrap();
}

#[test]
fn a_verdict_purrs_only_the_named_cat_and_the_term_outlives_a_restart() {
    let root = folder("act");
    let mut watch = Moderation::open(Mode::Act, &root, "Мурград", NOON).unwrap();
    let players = vec![(11, "Мура".to_string()), (12, "Пушок".to_string())];
    watch.step(&players, NOON);
    verdict(&watch, 1, &watch.tag(11), "purr10");
    let deeds = watch.step(&players, NOON + 3);
    assert!(same(
        &deeds.crossings,
        &[
            Crossing::Purr(11, 600),
            Crossing::Tell(11, NOTE_PURR_10.into())
        ]
    ));
    assert!(deeds
        .said
        .iter()
        .any(|line| line.contains("Мура") && line.contains("травля")));
    // Тот же номер решения второй раз не исполняется.
    assert!(watch.step(&players, NOON + 6).crossings.is_empty());
    let sanctions = json(&watch.folder().join("sanctions.json"));
    assert_eq!(
        sanctions.get("purr").unwrap().int(&watch.tag(11), 0),
        NOON + 603
    );
    let log = fs::read_to_string(watch.folder().join("log.jsonl")).unwrap();
    assert!(log.contains("\"event\":\"act\"") && !log.contains("Мура"));
    drop(watch);
    // Сервер перезапустили, Мура пришла снова через пять минут: срок тот же, решение не повторяется.
    let mut again = Moderation::open(Mode::Act, &root, "Мурград", NOON + 300).unwrap();
    let deeds = again.step(&[(12, "Пушок".into())], NOON + 300);
    assert!(deeds.crossings.is_empty());
    let deeds = again.step(&players, NOON + 303);
    assert!(same(&deeds.crossings, &[Crossing::Purr(11, 300)]));
    // Владелец снял срок, убрав запись: мир замечает без перезапуска.
    fs::write(
        again.folder().join("sanctions.json"),
        r#"{"version":1,"purr":{}}"#,
    )
    .unwrap();
    let deeds = again.step(&players, NOON + 310);
    assert!(same(
        &deeds.crossings,
        &[
            Crossing::Purr(11, 0),
            Crossing::Tell(11, NOTE_PARDON.into())
        ]
    ));
    fs::remove_dir_all(root).unwrap();
}

#[test]
fn an_advising_moderator_only_writes_the_log() {
    let root = folder("advise");
    let mut watch = Moderation::open(Mode::Advise, &root, "Мурград", NOON).unwrap();
    let players = vec![(11, "Мура".to_string())];
    verdict(&watch, 7, &watch.tag(11), "purr_day");
    let deeds = watch.step(&players, NOON + 3);
    assert!(deeds.crossings.is_empty());
    assert!(deeds
        .said
        .iter()
        .any(|line| line.starts_with("МОДЕРАТОР: совет — Мура")));
    assert!(!watch.folder().join("sanctions.json").exists());
    let mut off = Moderation::open(Mode::Off, &root, "Дом", NOON).unwrap();
    off.heard(11, false, "привет", NOON);
    assert!(off.step(&players, NOON + 5).said.is_empty());
    assert!(!off.folder().join("window.json").exists());
    fs::remove_dir_all(root).unwrap();
}
