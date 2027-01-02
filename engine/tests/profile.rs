//! Профиль, который записала сама игра на Godot (полный пример из tools/save_reference.gd).
use mur_glitch_core::{
    chat::Mode,
    clockwork::{
        cards::{self, Card},
        tasks::{Solved, Task},
        Cmd, Tape,
    },
    godot::{ConfigFile, Variant},
    keymap::{is_free, Keymap, SHIFT},
    profile::Profile,
    scheme::mine::MINE,
    terrain::Lands,
};

const FILE: &[u8] = include_bytes!("profile.cfg");

fn strings(items: &[&str]) -> Vec<String> {
    items.iter().map(|&item| item.into()).collect()
}

#[test]
fn profile_written_by_godot_opens_completely() {
    let config = ConfigFile::parse(FILE).unwrap();
    let expected = Profile {
        uid: 1834935737693341378,
        // Тайны профиля у игры на Godot нет: её придумывает версия на Rust к первому стуку.
        secret: 0,
        nick: Some("Мурзик 7".into()),
        look: 0x1347,
        chest: None,
        crew_patch: None,
        hat: None,
        light_threads: 0,
        shiny_threads: 0,
        recent_ips: strings(&["10.0.0.7", "192.168.1.5:24643"]),
        port: 24642,
        knows_rules: false,
        chat: Mode::Text,
        muted: Default::default(),
        drawings: true,
        hidden: Default::default(),
        less_glitch: true,
        aloud: false,
        vibration: true,
        music: true,
        ui_scale: 1.1,
        hotbar: 6,
        sound: 1,
        fatigue: false,
        auto_step: false,
        wheel_zoom: true,
        color_marks: true,
        playtest: true,
        rentals: 1,
        keys: Keymap::default(),
        language: "pt_BR".into(),
        news: None,
        zoom: 1.25,
        fish: 1237,
        maps: Default::default(),
        paid: [("dawn_31337_0".into(), 7)].into(),
        skills: 0x123456789,
        owned: strings(&["1:3", "2:4"]),
        campaign_done: strings(&["shaft", "city"]),
        stars: vec![("city".into(), 3), ("shaft".into(), 2)],
        cargo: Default::default(),
        jump_best: 77,
        one_life_best: 0,
        colors_seen: 0b1011010,
        book: Lands(0b100010),
        album: Lands(0b1000001),
        cards: Vec::new(),
        solved: Solved::default(),
        // В примере у схемы клетка не такая, какую пишет тетрадь.
        schemes: Vec::new(),
        shifts: Default::default(),
        grove: Default::default(),
        grove_home: false,
        passport: Default::default(),
        tale: Default::default(),
        knows_knocker: false,
        letters: Default::default(),
        lately: 0,
        met_seven: false,
    };
    assert_eq!(Profile::read(&config), expected);
}

/// У половины профилей, которые завела игра на Godot, номер меньше нуля. Здесь он без знака — и свой, и тех, кого не слушаем
/// и чьих рисунков не видим.
#[test]
fn a_number_below_zero_loses_its_sign() {
    let read = |uid: &str| {
        let text = format!(
            "[profile]\n\nuid={uid}\n\n[chat]\n\nmuted={{\n{uid}: \"Пушок\"\n}}\n\n\
             [access]\n\nhidden={{\n{uid}: \"Пушок\"\n}}\n"
        );
        Profile::read(&ConfigFile::parse(text.as_bytes()).unwrap())
    };
    for (saved, uid) in [
        ("-1234567890123456789", 7_988_804_146_731_319_019),
        ("1834935737693341378", 1_834_935_737_693_341_378),
        ("0", 0),
    ] {
        let profile = read(saved);
        assert_eq!(profile.uid, uid, "{saved}");
        let pushok = [(uid, "Пушок".to_string())].into();
        assert_eq!((&profile.muted, &profile.hidden), (&pushok, &pushok));
    }
    // А сосед мира живёт под своим номером: он и должен быть меньше нуля.
    for resident in [-1, -5, -4_294_967_296] {
        let muted = read(&resident.to_string()).muted;
        assert_eq!(muted.into_keys().collect::<Vec<_>>(), [resident]);
    }
}

/// Чужие рисунки: все сразу и по одному. Игра на Godot помнит котика по метке сервера, а не по номеру.
#[test]
fn hidden_drawings_come_from_the_profile() {
    let file = "[access]\n\npatterns=false\nhidden={\n\"5f2a\": \"Снежок\",\n77: \"Пушок\"\n}\n\n\
                [atelier]\n\nlight=1\nshine=2\n";
    let profile = Profile::read(&ConfigFile::parse(file.as_bytes()).unwrap());
    assert!(!profile.drawings);
    assert_eq!(profile.hidden, [(77, "Пушок".into())].into());
    let sewn = profile.sewn();
    assert_eq!((sewn.light, sewn.shine), (1, 2));
    assert!(!sewn.is_any(), "ниток мало, нужен рисунок");
}

/// Свои схемы, как их пишет тетрадь. Вторая — копия для игры в одиночку, и её здесь не показать, а в третьей пусто.
#[test]
fn own_schemes_come_from_the_profile() {
    let file = r#"[schemes]

mine=[{
"beams": [[0, 0, 1, 0, 2]],
"by": "Мурка",
"cells": [[0, 0, 57, "", 0, 2], [1, 0, 56, "", -1, -1]],
"line": "Схема котика Мурка: 2 блока.",
"steps": ["Огоньку нужен уголь или солнце."],
"title": "Ночник"
}, {
"cells": [[0, 0, 57, "", 0, 2]],
"offline_copy": "ab12",
"title": "Копия"
}, {
"cells": [],
"title": "Пусто"
}]
"#;
    let mut config = ConfigFile::parse(file.as_bytes()).unwrap();
    let schemes = Profile::read(&config).schemes;
    let [scheme] = &*schemes else {
        panic!("схемы: {schemes:?}");
    };
    assert_eq!((&*scheme.title, &*scheme.by), ("Ночник", "Мурка"));
    assert_eq!(
        (scheme.parts.len(), scheme.beams.len(), scheme.steps.len()),
        (2, 1, 1)
    );

    // Записанная нами читается такой же, а лишние остаются в файле.
    let many = (0..50).map(|_| scheme.save()).collect();
    config.set("schemes", "mine", many);
    let again = Profile::read(&config).schemes;
    assert_eq!((again.len(), &again[0]), (MINE, scheme));
}

/// Карты заводного котика, как их пишет игра: у одной лента, которую он не поймёт.
#[test]
fn cards_and_solved_tasks_come_from_the_profile() {
    let file = r#"[clockwork]

cards=[{
"by": "Мурка",
"name": "",
"tape": [72, 1, 12]
}, {
"by": "Чужой",
"name": "",
"tape": [12]
}]

[cat_tasks]

first=true
if_else=true
goal=false
unknown=true
"#;
    let profile = Profile::read(&ConfigFile::parse(file.as_bytes()).unwrap());
    let tape = Tape::new([Cmd::Repeat(4), Cmd::Step, Cmd::End]);
    assert_eq!(profile.cards, [Card::new(&tape, "Мурка").unwrap()]);
    assert_eq!(profile.solved.count(), 2);
    assert!(profile.solved.has(Task::First) && profile.solved.has(Task::Fork));

    // Своих карт не больше двенадцати, и из файла с лишними берут первые.
    let many = (1..=20).map(|_| profile.cards[0].save()).collect();
    let mut config = ConfigFile::default();
    config.set("clockwork", "cards", many);
    assert_eq!(Profile::read(&config).cards.len(), cards::MINE);
}

#[test]
fn thread_masks_only_use_the_low_bits_of_an_integer() {
    for (value, mask) in [
        ("257", 1),
        ("-1", 255),
        ("128", 128),
        ("\"1\"", 0),
        ("1.0", 0),
    ] {
        let text = format!("[atelier]\nlight={value}\nshine={value}\n");
        let profile = Profile::read(&ConfigFile::parse(text.as_bytes()).unwrap());
        assert_eq!(profile.light_threads, mask, "{value}");
        assert_eq!(profile.shiny_threads, mask & 31, "{value}");
    }
}

#[test]
fn rental_choice_only_accepts_whole_numbers_from_the_settings_menu() {
    let read = |value: &str| {
        let text = format!("[world]\nrentals={value}\n");
        Profile::read(&ConfigFile::parse(text.as_bytes()).unwrap()).rentals
    };
    for n in [1, 2, 3, 5] {
        assert_eq!(read(&n.to_string()), n);
    }
    for other in ["4", "0", "2.0", "\"3\"", "-1", "4294967298"] {
        assert_eq!(read(other), 1);
    }
}

#[test]
fn the_last_friend_comes_first_and_the_file_keeps_him() {
    let config = ConfigFile::parse(FILE).unwrap();
    let mut profile = Profile::read(&config);
    profile.remember_ip("192.168.1.5:24643".into());
    assert_eq!(
        profile.recent_ips,
        strings(&["192.168.1.5:24643", "10.0.0.7"])
    );
    for last in 0..20 {
        profile.remember_ip(format!("10.0.1.{last}"));
    }
    assert_eq!(
        (profile.recent_ips.len(), &*profile.recent_ips[0]),
        (8, "10.0.1.19")
    );
    let mut config = ConfigFile::default();
    let friends = Variant::PackedStringArray(profile.recent_ips.clone());
    config.set("net", "recent_ips", friends);
    config.set(
        "net",
        "odd",
        Variant::PackedStringArray(strings(&["а \"б\" \\", ""])),
    );
    config.set("net", "none", Variant::PackedStringArray(Vec::new()));
    assert_eq!(ConfigFile::parse(config.text().as_bytes()), Ok(config));
}

#[test]
fn torn_file_keeps_everything_before_the_break() {
    let full = ConfigFile::parse(FILE).unwrap();
    for cut in 0..FILE.len() {
        let torn = ConfigFile::parse(&FILE[..cut]).unwrap_or_else(|partial| partial);
        let kept = torn.values.len();
        // Последнее число могло оборваться посередине, поля до него обязаны совпасть.
        assert!(kept <= full.values.len(), "обрыв на {cut}");
        let sure = kept.saturating_sub(1);
        assert_eq!(torn.values[..sure], full.values[..sure], "обрыв на {cut}");
    }
}

#[test]
fn suit_from_before_cats_gets_a_cat_head() {
    let look = |fields: &str| {
        let text = format!("[profile]\n{fields}\n");
        Profile::read(&ConfigFile::parse(text.as_bytes()).unwrap()).look
    };
    assert_eq!(look(""), 0x0240);
    assert_eq!(look("look=0"), 0x0240);
    assert_eq!(look("look=291"), 0x0143); // 0x0123, скафандр с визором 2
    assert_eq!(look("look=339"), 0x0153);
    assert_eq!(look("look=291\ncats=true"), 0x0123);
}

#[test]
fn moved_keys_swap_and_the_empty_one_is_silent() {
    let read = |keys: &str| {
        let text = format!("[access]\nkeys={keys}\n");
        Profile::read(&ConfigFile::parse(text.as_bytes()).unwrap()).keys
    };
    // Действие уехало на R, а прыжок с бегом поменялись местами.
    let keys = read("{\"use\": 82, \"jump\": 4194325, \"run\": 32}");
    assert_eq!(keys.logical(b'R'), Some(b'E'));
    assert_eq!(keys.logical(b'E'), None, "с неё ушли и никто не занял");
    assert_eq!(keys.logical(b' '), Some(SHIFT));
    assert_eq!(keys.logical(SHIFT), Some(b' '));
    assert_eq!(keys.logical(b'M'), Some(b'M'), "она и так ничья");
    assert_eq!(b"E X".map(|key| keys.physical(key)), [b'R', SHIFT, b'X']);
    // Экран «Клавиши»: занятая меняется местами, запрещённую не взять, запись читается обратно.
    let mut keys = Keymap::default();
    assert_eq!(keys.assign(b'E', b'R'), None);
    assert_eq!(keys.assign(b'Q', b'R'), Some(b'E'));
    assert_eq!(b"EQ".map(|key| keys.physical(key)), *b"QR");
    let before = keys;
    assert_eq!(keys.assign(b'Q', 0x1b), None);
    assert_eq!((keys, is_free(0x1b), is_free(SHIFT)), (before, false, true));
    assert_eq!(Keymap::read(Some(&keys.save())), keys);
    // Esc занять нельзя, а две клавиши на одно возвращают всё как было.
    for spoiled in [
        "{\"use\": 4194305}",
        "{\"use\": 81}",
        "{\"use\": \"R\"}",
        "7",
    ] {
        assert_eq!(read(spoiled), Keymap::default(), "{spoiled}");
    }
}

#[test]
fn a_chat_is_cut_down_and_the_muted_are_remembered_by_number() {
    let read = |text: &str| Profile::read(&ConfigFile::parse(text.as_bytes()).unwrap());
    let quiet = "[net]\nrules_seen=true\n[access]\nchat=\" Phrases\"\n\
                 [chat]\nmuted={\n7: \"Борис\",\n\"a1b2\": \"Аня\"\n}\n";
    let quiet = read(quiet);
    assert!(quiet.knows_rules && quiet.chat == Mode::Phrases);
    assert_eq!(quiet.muted, [(7, "Борис".into())].into());
    let odd = read("[access]\nchat=\"громко\"\n");
    assert!(!odd.knows_rules && odd.chat == Mode::Text && odd.muted.is_empty());
}

#[test]
fn the_embroidered_hat_has_four_rows_and_an_empty_one_does_not_hide_the_ears() {
    let hat = |value: &str| {
        let cfg = ConfigFile::parse(format!("[atelier]\nhat={value}\n").as_bytes()).unwrap();
        Profile::read(&cfg).hat
    };
    for bad in [
        "1234",
        "\"\"",
        "\"00000000000000000000000000000000\"",
        "\"FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFG\"",
        "\"FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFF\"",
        "\"FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFF\"",
    ] {
        assert_eq!(hat(bad), None);
    }
    let cells = hat("\"000000000000000000000000000000Af\"").unwrap();
    assert_eq!(&cells[30..], &[10, 15]);
}

#[test]
fn the_crew_can_wear_another_unlocked_outfit() {
    let read = |crew: i32| {
        let text = format!(
            "[atelier]\noutfits=2\noutfit=0\ncrew={crew}\nchest=\"{}\"\nwardrobe=[\"\", \"{}\"]\n",
            "1".repeat(56),
            "2".repeat(56),
        );
        Profile::read(&ConfigFile::parse(text.as_bytes()).unwrap()).crew_patch
    };
    assert_eq!(read(0), None);
    assert_eq!(read(1), Some([1; 56]));
    assert_eq!(read(2), Some([2; 56]));
    assert_eq!(read(3), None);
}
