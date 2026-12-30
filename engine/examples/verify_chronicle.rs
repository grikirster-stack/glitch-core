//! Повтор tools/chronicle_reference.gd: хроника мира, его карточка и находка скелета мурозавра.
use mur_glitch_core::{
    godot::Variant,
    legacy_save::LegacySave,
    math::Vec2,
    skills::Skills,
    sound::Sound,
    world::{Chronicle, GameWorld, Player},
};

#[path = "common/sounds.rs"]
mod sounds;

/// Сколько событий и рассветов между сверками.
const CHECK: usize = 8;
/// Столько шагов игра даёт себе, чтобы заметить котика.
const LOOK: usize = 31;

fn main() {
    let default = format!("{}/target/chronicle.bin", env!("CARGO_MANIFEST_DIR"));
    let path = std::env::args().nth(1).unwrap_or(default);
    let file = std::fs::read(path).expect("Сначала запустите tools/chronicle_reference.gd");
    let dump = Variant::decode(&file).expect("Выгрузка не читается");
    let [stories, worlds, walks] = ["stories", "worlds", "walks"].map(|key| dump.list(key));
    let checks: usize = stories.iter().map(live).sum();
    for (number, case) in worlds.iter().enumerate() {
        let world = open(case);
        let title = format!("Карточка {number}, {}", world.land.biome.id());
        let card = world.world_card().into_iter();
        // Название мира игра пишет большими буквами.
        let card = card.enumerate().map(|(i, (tone, words))| match i {
            0 => (words.to_uppercase(), tone as i64),
            _ => (words, tone as i64),
        });
        let godot: Vec<_> = case.list("card").iter().map(asked).collect();
        assert_eq!(card.collect::<Vec<_>>(), godot, "{title}");
        assert_eq!(lines(&world.chronicle), told(case), "{title}");
    }
    let finds = walks.iter().filter(|walk| visit(walk)).count();
    println!(
        "Страницы «Мир» Godot и Rust совпали: историй {}, сверок {checks}, карточек {}, дорог к \
         скелету {}, находок {finds}",
        stories.len(),
        worlds.len(),
        walks.len()
    );
}

fn open(case: &Variant) -> GameWorld {
    let file = case.get("file").and_then(Variant::as_bytes).unwrap();
    let save = LegacySave::read(file).expect("файл читается");
    let player = Player {
        hotbar: 10,
        skills: Skills(0),
        auto_step: false,
    };
    GameWorld::open(save, player).expect("мир открывается")
}

/// Прожить историю события за событием. Возвращает, сколько раз сверили хронику.
fn live(story: &Variant) -> usize {
    let mut chronicle = Chronicle::read(story.get("file"));
    let mut day = story.int("day", 0);
    let mut checks = story.list("checks").iter();
    for (i, act) in story.list("acts").iter().enumerate() {
        match act.as_array().unwrap() {
            [dawn] => {
                day = dawn.as_int().unwrap();
                chronicle.close(day - 1);
            }
            [kind, who, what, count] => {
                let event = [kind, who, what].map(|words| words.as_str().unwrap());
                chronicle.note(day, event, count.as_int().unwrap());
            }
            act => panic!("не событие: {act:?}"),
        }
        if i % CHECK == CHECK - 1 {
            let check = checks.next().unwrap();
            assert_eq!(Some(&chronicle.save()), check.get("file"), "Шаг {i}");
            assert_eq!(lines(&chronicle), told(check), "Шаг {i}");
        }
    }
    story.list("checks").len()
}

/// Страница: дни и что в них было.
fn lines(chronicle: &Chronicle) -> Vec<Vec<String>> {
    let pages = chronicle.pages("", true);
    let pages = pages.map(|(title, events)| [vec![title], events].concat());
    pages.collect()
}

fn told(case: &Variant) -> Vec<Vec<String>> {
    let words = |words: &Variant| words.as_str().unwrap().to_owned();
    let pages = case.list("lines").iter();
    let pages = pages.map(|page| page.as_array().unwrap().iter().map(words).collect());
    pages.collect()
}

fn asked(row: &Variant) -> (String, i64) {
    let [words, tone] = row.as_array().unwrap() else {
        panic!("не строка: {row:?}");
    };
    (words.as_str().unwrap().into(), tone.as_int().unwrap())
}

/// Дорога к скелету. Возвращает, заметила ли игра котика.
fn visit(walk: &Variant) -> bool {
    let mut world = open(walk);
    world.sower.nick = walk.text("nick", "").into();
    if walk.flag("dead", false) {
        world.hero.hp = 0.0;
    }
    let mut heard = sounds::Heard::default();
    let mut is_seen = false;
    for stop in walk.list("stops") {
        world.hero.position = point(stop.get("at"));
        let (mut said, mut rockets, mut cues) = (Vec::new(), Vec::new(), Vec::new());
        for _ in 0..LOOK {
            world.step();
            said.extend(
                world
                    .said
                    .iter()
                    .filter(|words| words.contains("мурозавр"))
                    .cloned(),
            );
            // Ракета появляется чуть выше места, откуда её пустили.
            let shots = world.fireworks.iter().filter_map(|shot| shot.salute());
            rockets.extend(shots.map(|(at, look)| (at.offset(0.0, -6.0), look.unwrap())));
            let fanfares = world
                .ear
                .cues
                .iter()
                .filter(|cue| cue.sound == Sound::Fanfare);
            cues.extend(fanfares.cloned());
        }
        let godot = stop
            .list("heard")
            .iter()
            .map(|words| words.as_str().unwrap());
        assert_eq!(said, godot.collect::<Vec<_>>());
        is_seen |= !said.is_empty();
        let godot = stop.list("rockets").iter().map(|rocket| {
            let rocket = rocket.as_array().unwrap();
            (point(rocket.first()), rocket[1].as_int().unwrap())
        });
        assert_eq!(rockets, godot.collect::<Vec<_>>());
        let noise = heard.compare(&cues, sounds::rows(stop.get("sounds").unwrap()));
        assert_eq!(noise, None);
    }
    let save = world.save();
    let game = save.get("game").unwrap();
    for (key, name) in [
        ("found", "muro_found"),
        ("by", "muro_by"),
        ("seen", "muro_seen"),
    ] {
        assert_eq!(game.get(name), walk.get(key), "{name}");
    }
    assert_eq!(game.get("chronicle"), walk.get("chronicle"));
    is_seen
}

fn point(saved: Option<&Variant>) -> Vec2 {
    let Some(&Variant::Vector2([x, y])) = saved else {
        panic!("не точка: {saved:?}");
    };
    Vec2 { x, y }
}
