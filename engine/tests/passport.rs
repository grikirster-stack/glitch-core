//! Паспорт котика: штампы миров и звёздочки за помощь их соседям.
use mur_glitch_core::{
    chat::Mode,
    godot::ConfigFile,
    passport::{arrival, line, remembered, thanks, Passport, SECTION},
    profile::Profile,
    skills::Skills,
    terrain::Biome,
    world::{GameWorld, Player, WorldFile},
};

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};
const NOW: i64 = 1_798_600_000;

fn passport(file: &str) -> Passport {
    Profile::read(&ConfigFile::parse(file.as_bytes()).unwrap()).passport
}

/// Паспорт из версии на Godot: кривые записи пропускаем, а без штампа и звёздочке негде быть.
#[test]
fn stamps_come_from_the_profile_and_go_back() {
    let file = r#"[passport]

stamps={
"": 5,
"kosmosklon": 1766000000.0,
"murgrad": 1765000000,
"rubber_forest": "вчера",
"star_garden": -7
}
helped={
"kosmosklon": 1767000000,
"rubber_forest": 1767000000
}
sung={
"murgrad": 1768000000,
"clockwork_yard": 1768000000
}
"#;
    let mut own = passport(file);
    let worlds = ["murgrad", "kosmosklon", "rubber_forest", "clockwork_yard"];
    assert_eq!(own.count(worlds), 2);
    assert_eq!(own.stamp_of("murgrad"), Some(1_765_000_000));
    assert_eq!(own.stamp_of("kosmosklon"), Some(1_766_000_000));
    assert!(own.has_star("kosmosklon") && !own.has_star("rubber_forest"));
    assert!(own.has_note("murgrad") && !own.has_note("clockwork_yard"));

    // Штамп ставят один раз, и о первом прилёте он помнит.
    assert!(!own.stamp("murgrad", NOW) && !own.stamp("", NOW));
    assert!(!own.help("rubber_forest", NOW), "сперва прилети");
    assert!(own.stamp("rubber_forest", NOW) && own.help("rubber_forest", NOW));
    assert!(!own.help("rubber_forest", NOW + 9));
    assert!(!own.sing("murgrad", NOW) && !own.sing("clockwork_yard", NOW));
    assert!(own.sing("rubber_forest", NOW) && own.has_note("rubber_forest"));

    let mut config = ConfigFile::default();
    for (key, value) in own.fields() {
        config.set(SECTION, key, value);
    }
    assert_eq!(passport(&config.text()), own);
    for broken in ["", "[passport]\nstamps=7\nhelped=[1, 2]\nsung=\"да\"\n"] {
        assert_eq!(passport(broken), Passport::default());
    }
}

/// Котик играл в обеих версиях: штампы складываются, а дата остаётся от первого прилёта.
#[test]
fn passports_of_both_versions_become_one() {
    let mut own = Passport::default();
    assert!(own.stamp("murgrad", 300) && own.stamp("kosmosklon", 100) && own.help("murgrad", 310));
    let mut old = Passport::default();
    assert!(old.stamp("murgrad", 200) && old.stamp("clockwork_yard", 250));
    assert!(old.sing("clockwork_yard", 260));
    own.join(old);
    let dates = ["murgrad", "kosmosklon", "clockwork_yard"].map(|world| own.stamp_of(world));
    assert_eq!(dates, [Some(200), Some(100), Some(250)]);
    assert!(own.has_star("murgrad") && !own.has_star("clockwork_yard"));
    assert!(own.has_note("clockwork_yard") && !own.has_note("murgrad"));
}

#[test]
fn the_ribbon_counts_the_stamps() {
    assert_eq!(
        arrival("Космосклон", 2, 4),
        "Штамп мира «Космосклон» — в паспорте! Штампов: 2 из 4. Облети все миры!"
    );
    assert!(arrival("Мурград", 4, 4).ends_with("Паспорт полон: штампы всех миров — 4 из 4."));
    assert_eq!(
        thanks("Мурград"),
        "Звёздочка в паспорт: помощь соседу мира «Мурград»"
    );
    assert_eq!(
        remembered("Мурград"),
        "Нотка в паспорт: мир «Мурград» теперь поёт и твоё имя!"
    );
    assert!(line(0, 0, 4).starts_with("Паспорт пуст"));
    assert_eq!(line(3, 2, 4), "Паспорт: штампов 3 из 4. Облети все миры!");
    assert!(line(4, 1, 4).contains("Твоё имя поют миры: 1 из 4"));
    assert!(line(4, 4, 4).contains("твоё имя поют все миры"));
}

/// Имя для штампа есть только у мира на сервере: свой и мир друга штампа не дают.
#[test]
fn only_a_world_on_a_server_has_a_name_for_the_stamp() {
    let file = include_str!("../../worlds/kosmosklon.json");
    let mut world = WorldFile::read(file).unwrap().found(31337, PLAYER);
    assert_eq!(world.pack_id(), None);
    world.open_to_guests(Mode::Text);
    assert_eq!(world.pack_id().as_deref(), Some("kosmosklon"));

    let mut plain = GameWorld::new(31337, Biome::Meadow, PLAYER);
    plain.open_to_guests(Mode::Text);
    assert_eq!(plain.pack_id(), None);
}
