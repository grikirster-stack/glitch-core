//! Запрет входа: владелец пишет метку в `moderation/bans.json`, сервер узнаёт её по номеру профиля.
use mur_server::{moderation::Mode, Bans, Moderation};
use std::{fs, path::PathBuf};

const NOON: i64 = 1_800_000_000;
/// Срок, который не кончится, пока живы эти проверки: дверь смотрит на настоящие часы.
const LATER: i64 = 4_000_000_000;

fn folder(name: &str) -> PathBuf {
    let folder = std::env::temp_dir().join(format!("mur-bans-{name}-{}", std::process::id()));
    let _ = fs::remove_dir_all(&folder);
    folder
}

#[test]
fn the_owner_closes_the_door_by_tag_and_the_term_ends_by_itself() {
    let root = folder("door");
    let mut bans = Bans::open(&root).unwrap();
    assert!(!bans.reload(NOON) && bans.is_empty());
    let tag = bans.tag(78);
    assert_eq!(tag.len(), 12);
    assert!(tag
        .bytes()
        .all(|b| b.is_ascii_hexdigit() && !b.is_ascii_uppercase()));
    // Тайна лежит в папке: после перезапуска метка та же, и в модераторе для жалоб — тоже она.
    assert_eq!(Bans::open(&root).unwrap().tag(78), tag);
    let watch = Moderation::open(Mode::Act, &root, "Мурград", NOON).unwrap();
    assert_eq!(watch.ban_tag(78), tag);
    assert_ne!(watch.tag(78), tag, "в окне разговора у игрока другая метка");

    let file = format!(
        r#"{{"version":1,"bans":{{
            "{tag}":{{"until":{},"why":"травля","t":{NOON}}},
            "{}":{{"until":{LATER},"why":"","t":{NOON}}},
            "{}":{{"until":{},"why":"срок вышел","t":{NOON}}},
            "ПУШОК":{{"until":{LATER}}}
        }}}}"#,
        NOON + 100,
        bans.tag(79),
        bans.tag(80),
        NOON - 1,
    );
    fs::write(bans.path(), file).unwrap();
    assert!(bans.reload(NOON));
    assert_eq!(bans.len(), 2);
    assert!(bans.is_barred(78, NOON) && bans.is_barred(79, NOON));
    assert!(!bans.is_barred(77, NOON) && !bans.is_barred(80, NOON) && !bans.is_barred(0, NOON));
    assert!(!bans.is_barred(78, NOON + 100), "срок кончился");
    let door = bans.door();
    assert!(door(79) && !door(77) && !door(0));
    // Тот же файл заново не читаем, а без файла запретов нет.
    assert!(!bans.reload(NOON));
    fs::remove_file(bans.path()).unwrap();
    assert!(bans.reload(NOON) && bans.is_empty());
    // Испорченный файл не снимает прежние запреты.
    fs::write(
        bans.path(),
        format!(r#"{{"bans":{{"{}":{{"until":{LATER}}}}}}}"#, bans.tag(79)),
    )
    .unwrap();
    assert!(bans.reload(NOON) && bans.is_barred(79, NOON));
    std::thread::sleep(std::time::Duration::from_millis(1100));
    fs::write(bans.path(), "{не json").unwrap();
    assert!(!bans.reload(NOON) && bans.is_barred(79, NOON));
    fs::remove_dir_all(root).unwrap();
}
