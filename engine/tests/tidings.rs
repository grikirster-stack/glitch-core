//! Деревня говорит о том, что случилось в истории (docs/adr/0039-answer-me.md, пятьдесят третий проход): назавтра, каждый житель
//! по разу и по-своему.
use mur_glitch_core::{
    afar::Name,
    catalog::balance::NIGHT_END,
    echo::song::{title, SCALE},
    godot::Variant,
    skills::Skills,
    terrain::Biome,
    world::{
        save::{decode, encode},
        GameWorld, Memo, Player, StoryStep, Tiding, NPCS, STEP,
    },
};

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};
const HOUR: f64 = 0.3;

/// Утро пятого дня дома. Роща за озером уже выросла, если `has_grove`.
fn village(has_grove: bool) -> GameWorld {
    let mut world = GameWorld::new(31337, Biome::Meadow, PLAYER);
    if has_grove {
        let song = &mut world.echo.song;
        (song.awake, song.fallen) = (true, true);
        (song.color, song.beats) = (SCALE[0], 2);
    }
    (world.clock.day, world.clock.time) = (5, HOUR);
    world
}

/// Подойти к каждому жителю и постоять рядом. Ответ — кто что сказал.
fn walk_around(world: &mut GameWorld) -> Vec<(usize, String)> {
    let mut said = Vec::new();
    for npc in 0..NPCS.len() {
        let at = world.villagers[npc].body.at;
        world.hero.teleport(at.offset(24., -2.));
        for _ in 0..(9. / STEP) as usize {
            world.clock.time = HOUR;
            world.step();
            let speeches = world.villagers.iter().enumerate();
            let fresh = speeches.filter_map(|(npc, villager)| {
                let speech = villager.body.speech.as_ref()?;
                (speech.age < 1.5 * STEP).then(|| (npc, speech.text.clone()))
            });
            said.extend(fresh);
        }
    }
    said.dedup();
    said
}

/// Кто что говорит об этой новости.
fn lines(tiding: Tiding, name: &str) -> Vec<(usize, String)> {
    let lines = tiding.lines().map(|line| line.replace("{name}", name));
    lines.into_iter().enumerate().collect()
}

/// Что из сказанного — об этой новости, по порядку жителей.
fn about(said: &[(usize, String)], tiding: Tiding, name: &str) -> Vec<(usize, String)> {
    let lines = lines(tiding, name);
    let mut own: Vec<_> = said
        .iter()
        .filter(|said| lines.contains(said))
        .cloned()
        .collect();
    own.sort();
    own
}

fn reopen(world: &GameWorld) -> GameWorld {
    let saved = decode(&encode(&world.save())).unwrap();
    GameWorld::open(saved, PLAYER).unwrap()
}

/// Дружить с этими звёздами: их колокольчики уже на дереве.
fn with_stars(world: &GameWorld, count: i64) -> GameWorld {
    let names = (0..count).map(|i| Variant::Int(i * 41 % Name::COUNT));
    let mut afar = Variant::Nil;
    afar.set("friends", names.collect::<Variant>());
    let mut data = world.save();
    data.get_mut("game").unwrap().set("afar", afar);
    GameWorld::open(decode(&encode(&data)).unwrap(), PLAYER).unwrap()
}

#[test]
fn tomorrow_every_villager_speaks_of_the_grove_once() {
    let mut world = village(false);
    let said = walk_around(&mut world);
    let all: Vec<&str> = Tiding::ALL.into_iter().flat_map(Tiding::lines).collect();
    let is_news = |(_, words): &&(usize, String)| all.contains(&words.as_str());
    assert!(!said.iter().any(|said| is_news(&said)), "{said:?}");

    let mut world = village(true);
    let song = &world.echo.song;
    let name = title(&song.tune(song.color));
    let said = walk_around(&mut world);
    assert_eq!(
        about(&said, Tiding::Grove, &name),
        [],
        "сегодня ещё не знают"
    );
    world.clock.day += 1;
    let mut world = reopen(&world);
    world.take_memos();
    let said = walk_around(&mut world);
    assert_eq!(
        about(&said, Tiding::Grove, &name),
        lines(Tiding::Grove, &name),
        "{said:?}"
    );
    let steps = world.take_memos().into_iter();
    let heard = steps.filter(|&memo| memo == Memo::Story(StoryStep::TownNews));
    assert_eq!(heard.count(), 1, "«Запись прогона» помнит и это");
    for _ in 0..2 {
        world.clock.day += 1;
        world = reopen(&world);
        let said = walk_around(&mut world);
        assert_eq!(
            about(&said, Tiding::Grove, &name),
            [],
            "один раз — и хватит"
        );
    }
}

/// В старой записи случилось уже многое — говорят о последнем. О второй звезде расскажет кто-то один, о третьей — другой.
#[test]
fn the_latest_news_comes_first_and_a_new_star_finds_its_teller() {
    let mut world = with_stars(&village(true), 1);
    walk_around(&mut world);
    world.clock.day += 1;
    let said = walk_around(&mut world);
    let name = Name::numbered(0).unwrap().title();
    assert_eq!(
        about(&said, Tiding::Star, &name),
        lines(Tiding::Star, &name)
    );
    let song = &world.echo.song;
    let grove = title(&song.tune(song.color));
    assert_eq!(about(&said, Tiding::Grove, &grove), []);

    let mut tellers = Vec::new();
    for stars in 2..=3 {
        world = with_stars(&world, stars);
        walk_around(&mut world);
        world.clock.day += 1;
        let said = walk_around(&mut world);
        let name = Name::numbered((stars - 1) * 41).unwrap().title();
        let told = about(&said, Tiding::Star, &name);
        assert_eq!(told.len(), 1, "{said:?}");
        tellers.push(told[0].0);
    }
    assert_eq!(tellers, [1, 2]);
}

/// Слово, которое хор спел на все миры, назавтра повторяет вся деревня. А о том, что шепнули лапе, никто не узнает.
#[test]
fn the_word_of_the_choir_is_news_and_a_whisper_is_not() {
    for is_whisper in [false, true] {
        let mut world = village(false);
        let word = Name::numbered(41);
        let said = &mut world.echo.song.said;
        if is_whisper {
            said.secret = word;
        } else {
            said.word = word;
        }
        walk_around(&mut world);
        world.clock.day += 1;
        let said = walk_around(&mut world);
        let name = word.unwrap().title();
        let news = lines(Tiding::Luminara, &name);
        let news = if is_whisper { Vec::new() } else { news };
        assert_eq!(about(&said, Tiding::Luminara, &name), news, "{said:?}");
    }
}

/// Снизу вернули мешок — назавтра вся деревня гадает, кто там такой добрый. Говорят об этом один раз, и роща важнее.
#[test]
fn a_sack_from_below_is_the_talk_of_the_village() {
    let with_sack = |has_grove: bool| {
        let mut data = village(has_grove).save();
        let game = data.get_mut("game").unwrap();
        game.set("sack_returned", 1_i64);
        GameWorld::open(decode(&encode(&data)).unwrap(), PLAYER).unwrap()
    };
    let mut world = with_sack(false);
    let said = walk_around(&mut world);
    assert_eq!(about(&said, Tiding::Sack, ""), [], "сегодня ещё не знают");
    for news in [lines(Tiding::Sack, ""), Vec::new()] {
        world.clock.day += 1;
        world = reopen(&world);
        let said = walk_around(&mut world);
        assert_eq!(about(&said, Tiding::Sack, ""), news, "{said:?}");
    }

    let mut world = with_sack(true);
    let told = (0..4).map(|_| {
        let said = walk_around(&mut world);
        world.clock.day += 1;
        about(&said, Tiding::Sack, "").len()
    });
    let told: Vec<usize> = told.collect();
    assert_eq!(told, [0, 0, 0, NPCS.len()], "сперва о роще");
}

/// Ночью при тенях, в Godot и в мире, где истории нет, о новостях молчат.
#[test]
fn nobody_gossips_when_it_is_not_the_time() {
    let mut world = village(true);
    world.bell_only = true;
    walk_around(&mut world);
    world.clock.day += 1;
    let song = &world.echo.song;
    let name = title(&song.tune(song.color));
    let said = walk_around(&mut world);
    assert_eq!(about(&said, Tiding::Grove, &name), []);
    assert_eq!(world.save().get("town_news"), None);

    let mut world = village(true);
    walk_around(&mut world);
    world.clock.time = NIGHT_END - 1e-6;
    for _ in 0..30 {
        world.step();
    }
    assert!(world.clock.day > 5);
    let at = world.villagers[2].body.at;
    world.hero.teleport(at.offset(600., 0.));
    for _ in 0..600 {
        world.step();
    }
    assert!(
        world.villagers[2].body.speech.is_none(),
        "издалека не кричат"
    );
}

/// У каждой новости у каждого жителя свои слова, коротких и длинных не бывает, а имя в них называют, где оно есть.
#[test]
fn every_line_is_its_own_and_reads_at_a_glance() {
    let mut all: Vec<&str> = Vec::new();
    for tiding in Tiding::ALL {
        let named = tiding
            .lines()
            .iter()
            .filter(|line| line.contains("{name}"))
            .count();
        let has_name = matches!(
            tiding,
            Tiding::Grove | Tiding::Star | Tiding::OwnTale | Tiding::Luminara
        );
        assert!(if has_name { named >= 4 } else { named == 0 }, "{tiding:?}");
        for line in tiding.lines() {
            let letters = line.chars().count();
            assert!((40..=100).contains(&letters), "{letters}: {line}");
            assert!(!all.contains(&line), "{line}");
            all.push(line);
        }
    }
}
