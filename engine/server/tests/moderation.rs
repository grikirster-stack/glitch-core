//! Модератор рядом с сервером: окно разговора, решения службы и сроки мурчания живут в файлах, как у Godot.
use mur_glitch_core::{
    chat::{purr, Line, Note},
    godot::Variant,
    world::Crossing,
};
use mur_server::moderation::{Deeds, Mode, Moderation, NOTE_PARDON, NOTE_PURR_10};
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

/// Шаг модератора. Часы сервера идут вместе с часами на стене.
fn step(watch: &mut Moderation, players: &[(i64, String)], now: i64) -> Deeds {
    watch.step(players, now, (now - NOON) as f64)
}

/// Котик сказал это своими словами. Что из этого вышло на том же шаге.
fn say(
    watch: &mut Moderation,
    players: &[(i64, String)],
    uid: i64,
    words: &str,
    now: i64,
) -> Vec<Crossing> {
    watch.ask(uid, &Line::new(words), now, (now - NOON) as f64);
    step(watch, players, now).crossings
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
    step(&mut watch, &players, NOON + 1);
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
    step(&mut again, &players, NOON + 9);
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
    step(&mut watch, &players, NOON);
    verdict(&watch, 1, &watch.tag(11), "purr10");
    let deeds = step(&mut watch, &players, NOON + 3);
    assert!(same(
        &deeds.crossings,
        &[Crossing::Tell(11, NOTE_PURR_10.into())]
    ));
    // Дальше его свой текст мурчит, а другого слышно словами.
    let words = "а давай лучше копать";
    let purring = [
        Crossing::Tell(11, Note::Purrs.words().into()),
        Crossing::Say(11, 0, purr(words)),
    ];
    assert!(same(
        &say(&mut watch, &players, 11, words, NOON + 4),
        &purring
    ));
    let heard = say(&mut watch, &players, 12, words, NOON + 5);
    assert!(same(&heard, &[Crossing::Say(12, 1, words.into())]));
    assert!(deeds
        .said
        .iter()
        .any(|line| line.contains("Мура") && line.contains("травля")));
    // Тот же номер решения второй раз не исполняется.
    assert!(step(&mut watch, &players, NOON + 6).crossings.is_empty());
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
    let deeds = step(&mut again, &[(12, "Пушок".into())], NOON + 300);
    assert!(deeds.crossings.is_empty());
    assert!(same(
        &say(&mut again, &players, 11, words, NOON + 303),
        &purring
    ));
    // Владелец снял срок, убрав запись: мир замечает без перезапуска.
    fs::write(
        again.folder().join("sanctions.json"),
        r#"{"version":1,"purr":{}}"#,
    )
    .unwrap();
    let deeds = step(&mut again, &players, NOON + 310);
    assert!(same(
        &deeds.crossings,
        &[Crossing::Tell(11, NOTE_PARDON.into())]
    ));
    let heard = say(&mut again, &players, 11, "ура, снова слышно", NOON + 311);
    assert!(same(
        &heard,
        &[Crossing::Say(11, 2, "ура, снова слышно".into())]
    ));
    fs::remove_dir_all(root).unwrap();
}

#[test]
fn an_advising_moderator_only_writes_the_log() {
    let root = folder("advise");
    let mut watch = Moderation::open(Mode::Advise, &root, "Мурград", NOON).unwrap();
    let players = vec![(11, "Мура".to_string())];
    verdict(&watch, 7, &watch.tag(11), "purr_day");
    let deeds = step(&mut watch, &players, NOON + 3);
    assert!(deeds.crossings.is_empty());
    assert!(deeds
        .said
        .iter()
        .any(|line| line.starts_with("МОДЕРАТОР: совет — Мура")));
    assert!(!watch.folder().join("sanctions.json").exists());
    let mut off = Moderation::open(Mode::Off, &root, "Дом", NOON).unwrap();
    off.heard(11, false, "привет", NOON);
    assert!(step(&mut off, &players, NOON + 5).said.is_empty());
    assert!(!off.folder().join("window.json").exists());
    fs::remove_dir_all(root).unwrap();
}

#[test]
fn a_report_goes_into_the_window_at_once_and_into_the_reports_file_with_the_words() {
    use mur_glitch_net::Reason;
    let root = folder("report");
    let mut watch = Moderation::open(Mode::Act, &root, "Мурград", NOON).unwrap();
    let players = vec![(11, "Мура".to_string()), (12, "Пушок".to_string())];
    watch.heard(12, false, "отдай кирку", NOON);
    step(&mut watch, &players, NOON);
    watch
        .report(11, 12, Reason::Rude, Some((0, "отдай кирку")), NOON + 1)
        .unwrap();
    watch.report(11, 13, Reason::Other, None, NOON + 1).unwrap();
    // Окно только что писали, но жалоба ждать не может: служба читает разговор сразу.
    step(&mut watch, &players, NOON + 1);
    let window = json(&watch.folder().join("window.json"));
    let reports = window.get("reports").and_then(Variant::as_array).unwrap();
    let seen: Vec<_> = reports
        .iter()
        .map(|report| {
            (
                report.text("from", ""),
                report.text("on", ""),
                report.text("reason", ""),
                report.int("n", -1),
            )
        })
        .collect();
    let (mura, pushok, stranger) = (watch.tag(11), watch.tag(12), watch.tag(13));
    assert_eq!(
        seen,
        [
            (mura.as_str(), pushok.as_str(), "rude", 1),
            (mura.as_str(), stranger.as_str(), "other", 0),
        ]
    );
    let file = fs::read_to_string(watch.folder().join("reports.jsonl")).unwrap();
    let rows: Vec<Variant> = file
        .lines()
        .map(|row| Variant::from_json(row).unwrap())
        .collect();
    assert_eq!(rows.len(), 2);
    assert_eq!(rows[0].text("text", ""), "отдай кирку");
    // Для владельца — метка, по которой он закроет вход. В окне её нет.
    assert_eq!(rows[0].text("tag", ""), watch.ban_tag(12));
    let window = fs::read_to_string(watch.folder().join("window.json")).unwrap();
    assert!(!window.contains(&watch.ban_tag(12)));
    assert_eq!(rows[1].text("text", "?"), "");
    assert!(!file.contains("Мура") && !file.contains("Пушок"), "{file}");

    // После перезапуска жалобы в окне на месте, через двадцать минут уходят из него, а файл хранит их месяц.
    drop(watch);
    let mut again = Moderation::open(Mode::Act, &root, "Мурград", NOON + 5).unwrap();
    again.heard(11, false, "ещё", NOON + 6);
    step(&mut again, &players, NOON + 9);
    let count = |watch: &Moderation| {
        let window = json(&watch.folder().join("window.json"));
        window
            .get("reports")
            .and_then(Variant::as_array)
            .unwrap()
            .len()
    };
    assert_eq!(count(&again), 2);
    step(&mut again, &players, NOON + 1300);
    assert_eq!(count(&again), 0);
    drop(again);
    let month = Moderation::open(Mode::Act, &root, "Мурград", NOON + 31 * 86_400).unwrap();
    let file = fs::read_to_string(month.folder().join("reports.jsonl")).unwrap();
    assert!(file.is_empty(), "{file}");
    fs::remove_dir_all(root).unwrap();
}
