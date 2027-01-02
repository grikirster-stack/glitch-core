//! Паспорт котика: штампы миров и звёздочки за помощь их соседям.
use mur_glitch_core::{
    catalog::Item,
    chat::Mode,
    godot::ConfigFile,
    passport::{arrival, delivered, line, remembered, thanks, Passport, SECTION},
    profile::Profile,
    skills::Skills,
    terrain::Biome,
    world::{Bulletin, GameWorld, Greets, Player, WorldFile, WorldId},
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
    assert_eq!(
        delivered("Мурград", 2, 4),
        "Сердечко в паспорт: сосед мира «Мурград» получил привет! Приветов: 2 из 4."
    );
    assert!(delivered("Мурград", 4, 4).ends_with("Он облетел все миры: 4 из 4."));
    assert!(line(0, 0, 0, 4).starts_with("Паспорт пуст"));
    assert_eq!(
        line(3, 2, 1, 4),
        "Паспорт: штампов 3 из 4. Облети все миры!"
    );
    assert!(line(4, 1, 1, 4).contains("Твоё имя поют миры: 1 из 4"));
    assert!(line(4, 4, 3, 4).contains("Приветы соседям: 3 из 4"));
    assert!(line(4, 4, 4, 4).contains("твой привет облетел все миры"));
}

/// Сосед получил привет — на штампе сердечко, а котик везёт уже его собственный. Мир без штампа паспорт не помнит, а второй раз о
/// том же не пишет.
#[test]
fn the_passport_follows_the_greetings() {
    let world = |id: &str| WorldId::named(id).unwrap();
    let mut own = Passport::default();
    assert!(own.stamp("murgrad", 100) && own.stamp("kosmosklon", 200));
    assert_eq!(own.greets(), Greets::default());
    let mut greets = Greets {
        from: Some(world("murgrad")),
        ..Greets::default()
    };
    assert_eq!(own.follow(&greets, 300), (Vec::new(), true));
    assert_eq!(own.follow(&greets, 301), (Vec::new(), false));
    greets.from = Some(world("kosmosklon"));
    greets.given = vec![world("kosmosklon"), world("nova")];
    let fresh = vec!["kosmosklon".to_owned()];
    assert_eq!(own.follow(&greets, 400), (fresh, true));
    assert!(own.has_heart("kosmosklon") && !own.has_heart("nova") && !own.has_heart("murgrad"));
    greets.is_sung = true;
    assert_eq!(own.follow(&greets, 500), (Vec::new(), true));
    assert_eq!(own.follow(&greets, 600), (Vec::new(), false));

    // В файле всё это лежит рядом со штампами.
    let mut config = ConfigFile::default();
    for (key, value) in own.fields() {
        config.set(SECTION, key, value);
    }
    let back = Passport::read(&config);
    assert_eq!(back, own);
    let brought = back.greets();
    assert_eq!((brought.from, brought.is_sung), (greets.from, true));
    assert_eq!(brought.given, [world("kosmosklon")]);

    // Котик играл в двух версиях: сердечки складываются, а везёт он то, что взял здесь.
    let mut other = Passport::default();
    assert!(other.stamp("murgrad", 50));
    let given = Greets {
        given: vec![world("murgrad")],
        ..Greets::default()
    };
    assert!(other.follow(&given, 60).1);
    other.join(own);
    assert!(other.has_heart("murgrad") && other.has_heart("kosmosklon"));
    assert_eq!(other.greets().from, Some(world("kosmosklon")));
    assert!(other.greets().is_sung);
}

/// О каждой новости соседа — одна открытка, и только котику, который у него гостил. А увидел сам — это уже не новость.
#[test]
fn the_passport_knows_which_news_are_new() {
    let built = |thing: &str| Bulletin {
        thing: thing.into(),
        lacks: None,
    };
    let (rink, wall) = (built("Ледовый каток"), built("Рисовальная стена"));
    let asks = Bulletin {
        lacks: Some((Item::SCREEN, 7)),
        ..wall.clone()
    };
    let mut own = Passport::default();
    assert!(own.stamp("kosmosklon", 100) && own.stamp("clockwork_yard", 200));
    assert!(!own.awaits_card("murgrad", &rink), "там он ещё не был");
    assert!(!own.tell("murgrad", &rink) && !own.see("murgrad", &rink));
    assert!(
        !own.is_news("kosmosklon", &Bulletin::default()),
        "рассказать нечего"
    );

    // Открытку прочли: второй не будет, но на доске новость ждёт, пока на неё не посмотрят.
    assert!(own.awaits_card("kosmosklon", &rink) && own.tell("kosmosklon", &rink));
    assert!(!own.awaits_card("kosmosklon", &rink) && own.is_news("kosmosklon", &rink));
    assert!(own.see("kosmosklon", &rink) && !own.see("kosmosklon", &rink));
    assert!(!own.is_news("kosmosklon", &rink));

    // Просил блоков, а потом построил — это две новости. Просит снова то же — уже не новость.
    assert!(own.tell("clockwork_yard", &asks) && own.awaits_card("clockwork_yard", &wall));
    assert!(own.see("clockwork_yard", &wall) && !own.awaits_card("clockwork_yard", &asks));

    let mut config = ConfigFile::default();
    for (key, value) in own.fields() {
        config.set(SECTION, key, value);
    }
    assert_eq!(passport(&config.text()), own);

    // Помнит он последние новости, а не все.
    for number in 2..40 {
        assert!(own.see("kosmosklon", &built(&format!("Башня {number}"))));
    }
    assert!(!own.is_news("kosmosklon", &built("Башня 39")));
    assert!(config_size(&own) < 4096);

    // Котик играл в двух версиях: что знает одна, знает и другая.
    let mut other = Passport::default();
    assert!(other.stamp("clockwork_yard", 50));
    other.join(own);
    assert!(!other.is_news("clockwork_yard", &wall));
    assert!(!other.awaits_card("clockwork_yard", &asks));
}

fn config_size(own: &Passport) -> usize {
    let mut config = ConfigFile::default();
    for (key, value) in own.fields() {
        config.set(SECTION, key, value);
    }
    config.text().len()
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
