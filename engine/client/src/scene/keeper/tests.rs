//! Сосед мира на экране: котик с ником и блоком, его слова в облачке, в ленте и в чате, табличка и дощечки помощников.
use super::*;
use crate::{
    scene::{
        bag::Shelf,
        party::tests::{said, Duo, Player},
        tests::live,
        Gallery, Press,
    },
    screen::Device,
    tr::Lang,
    worlds, Action,
};
use mur_glitch_core::{
    body::center,
    canvas::Draw,
    catalog::Item,
    godot::{ConfigFile, Dictionary, Variant},
    inventory::Stack,
    keeper::{Case, USUAL_TALE},
    profile::Profile,
    terrain::Biome,
    world::{
        save::{decode, encode},
        Chronicle, GameWorld, KeeperDuty, KeeperMemory, KeeperPart, KeeperPlan, KeeperWhen,
        WorldFile,
    },
    worldgen::Cell,
};
use std::rc::Rc;

const LANGUAGES: [&str; 5] = ["en", "es", "pt", "id", "tr"];
const GLADE: &str = include_str!("../../../../../worlds/keeper_glade.json");
/// Все миры, где живёт сосед.
const WORLDS: [&str; 5] = [
    GLADE,
    include_str!("../../../../../worlds/murgrad.json"),
    include_str!("../../../../../worlds/kosmosklon.json"),
    include_str!("../../../../../worlds/rubber_forest.json"),
    include_str!("../../../../../worlds/clockwork_yard.json"),
];
const HELLO: &str = "Привет, Пушок! Я Попрыгун. Батут — мой, прыгай сколько хочешь.";
/// Сосед без единой постройки: дел у него нет, и он всё время у таблички.
const IDLE: &str = r#"{"format": "glitch-world/1", "keeper": {"name": "Попрыгун", "phrases": {
    "hello": ["Привет, {nick}! Я Попрыгун. Батут — мой, прыгай сколько хочешь."]
}}}"#;

/// Клетка таблички на поляне.
fn post(world: &GameWorld) -> Cell {
    let mut cells = world.buildings.iter().map(|building| building.cell);
    let cell = cells.find(|&cell| world.is_keeper_post(cell));
    cell.expect("табличка на месте")
}

/// Сундук соседа.
pub(in crate::scene) fn chest(world: &GameWorld) -> Cell {
    let post = post(world);
    Cell {
        x: post.x + 1,
        ..post
    }
}

/// Поляна Попрыгуна: котик Пушок стоит у таблички, справа от неё сундук с запасом. Беседку с батутом сосед ещё не поставил,
/// а строить её помогали Тим и Кира.
fn glade() -> GameWorld {
    world(GLADE)
}

/// То же с этим файлом мира.
fn world(pack: &str) -> GameWorld {
    let player = || worlds::player(&Profile::read(&ConfigFile::default()), Device::Keys);
    let mut tree = GameWorld::new(31337, Biome::Meadow, player()).save();
    let world = tree.get("world").unwrap();
    let Some(Variant::PackedInt32Array(surface)) = world.get("surface") else {
        panic!("нет высот земли");
    };
    let at = Cell {
        x: 346,
        y: surface[346] - 1,
    };
    let machine = |kind: &str, right: i32| {
        let mut machine = Variant::Nil;
        machine.set("kind", kind);
        machine.set(
            "cell",
            Cell {
                x: at.x + right,
                ..at
            },
        );
        machine.set("permanent", true);
        machine
    };
    let mut sign = machine("KeeperPost", 0);
    let helpers: Variant = ["Тим", "Кира"].into_iter().collect();
    let plaques = vec![(Variant::from("Беседка"), helpers)];
    sign.set("plaques", Variant::Dictionary(Dictionary(plaques)));
    let mut machines = tree.list("machines").to_vec();
    machines.extend([sign, machine("Chest", 1)]);
    tree.set("machines", Variant::Array(machines));
    tree.set("world_pack", pack);
    let mut world = GameWorld::open(decode(&encode(&tree)).unwrap(), player()).unwrap();
    let i = world.building_at(chest(&world)).unwrap();
    let slots = &mut world.buildings[i].chest.as_mut().unwrap().slots;
    slots[0] = Stack::new(Item::STONE, 24);
    slots[1] = Stack::new(Item::GLASS, 24);
    world.sower.nick = "Пушок".into();
    world.hero.position = center((at.x - 1, at.y)).offset(0., -3.);
    // Снизу не стучат, как будто никого и нет.
    world.is_idle = true;
    world
}

pub(in crate::scene) fn scene() -> Scene {
    show(glade())
}

fn show(world: GameWorld) -> Scene {
    Scene::new(Rc::new(Gallery::new()), world, Look(0), None)
}

fn is_russian(words: &str) -> bool {
    words
        .chars()
        .any(|letter| matches!(letter, 'А'..='я' | 'Ё' | 'ё'))
}

fn colors(sketch: &Canvas) -> Vec<Rgba> {
    let color = |draw: &Draw| match draw {
        Draw::Rect(_, color) | Draw::Triangle(_, color) => Some(*color),
        _ => None,
    };
    sketch.list.iter().filter_map(color).collect()
}

fn feed(scene: &Scene) -> Vec<String> {
    let notes = scene.notes.notes().iter();
    notes.map(|note| note.text.clone()).collect()
}

#[test]
fn he_carries_a_block_of_the_color_he_puts() {
    let mut scene = scene();
    let (home, nick, look) = scene.resident_nick().unwrap();
    assert_eq!(
        (nick, look),
        ("Попрыгун", scene.world.charter().unwrap().look)
    );
    // В одиночной игре точка на карте одна — его.
    let beacons = scene.beacons();
    assert_eq!((beacons.len(), beacons[0].0), (1, home));

    let shown = |scene: &Scene| {
        let mut sketch = Canvas::default();
        scene.draw_resident(&mut sketch, scene.frame());
        colors(&sketch)
    };
    let block = |scene: &Scene| {
        let color = scene
            .world
            .catalog
            .tile(scene.world.keeper().unwrap().cargo);
        color.color.lightened(0.3)
    };
    assert!(!shown(&scene).is_empty());
    let mut seen = [false; 2];
    for _ in 0..200 {
        live(&mut scene, 0.1);
        let keeper = scene.world.keeper().unwrap();
        let carries = keeper.carries();
        let is_smoke = scene.resident().unwrap().stance.is_smoke;
        if carries && !is_smoke {
            assert!(shown(&scene).contains(&block(&scene)), "блок в лапках");
            seen[0] = true;
        }
        seen[1] |= keeper.duty == KeeperDuty::Returns;
        if seen == [true; 2] {
            break;
        }
    }
    assert_eq!(seen, [true; 2], "он сходил и вернулся");
    assert_ne!(scene.resident_nick().unwrap().0, home);
}

#[test]
fn he_greets_in_a_bubble_and_in_the_feed_unless_told_to_be_quiet() {
    let line = format!("Попрыгун: {HELLO}");
    for (chat, is_heard) in [
        (Mode::Text, true),
        (Mode::Phrases, true),
        (Mode::Off, false),
    ] {
        let mut scene = show(world(IDLE));
        scene.chat = chat;
        live(&mut scene, 4.);
        assert_eq!(feed(&scene).contains(&line), is_heard, "{chat:?}");
        assert!(scene.resident_bubble().is_some(), "облачко видно всегда");
    }
    let mut scene = show(world(IDLE));
    let ear = scene.world.charter().unwrap().ear();
    scene.unheard.insert(ear, "Попрыгун".into());
    live(&mut scene, 4.);
    assert!(!feed(&scene).contains(&line));
    assert!(scene.resident_bubble().is_none(), "его не слушают");
    assert!(scene.resident_nick().is_some());
}

#[test]
fn his_line_is_in_the_chat_of_every_friend() {
    let mut duo = Duo::with("resident", |host| {
        host.app.page = Some(crate::Page::new(31337, Biome::Meadow));
        host.app.enter(None);
        host.scene().world = world(IDLE);
    });
    duo.live(8 * 60);
    let history = |player: &mut Player| -> Vec<String> {
        let party = player.scene().party.as_ref().unwrap();
        let history = party.talks.history.iter();
        history
            .map(|message| format!("{}: {}", message.nick, message.text))
            .collect()
    };
    let (host, guest) = (history(&mut duo.host), history(&mut duo.guest));
    assert!(
        !guest.is_empty() && host.ends_with(&guest),
        "{host:?} / {guest:?}"
    );
    assert!(said(&mut duo.guest, guest.last().unwrap()));
    assert!(guest.iter().all(|line| line.starts_with("Попрыгун: ")));
    // Точка друга на карте рядом с точкой соседа.
    assert_eq!(duo.host.scene().beacons().len(), 2);
}

#[test]
fn e_at_his_sign_opens_the_chronicle() {
    let mut scene = scene();
    live(&mut scene, 0.1);
    let (lines, is_button) = scene.plate_words().unwrap();
    let words = "Попрыгун. E - хроника мира. Блоки — в сундук рядом";
    assert_eq!((&lines[..], is_button), (&[words.to_owned()][..], true));
    scene.step(|action| action == Action::Use, Press::default());
    assert!(scene.journal.is_some() && scene.shelf == Shelf::World);
}

#[test]
fn boards_with_the_nicks_of_helpers_hang_on_his_buildings() {
    let scene = scene();
    let plaques = scene.world.plaques();
    assert_eq!(plaques.len(), 1);
    let (at, nicks) = plaques[0];
    assert_eq!(scene.plaque_words(nicks), "Помогали строить: Тим, Кира");
    let board = |frame: Rect| {
        let mut sketch = Canvas::default();
        scene.draw_plaques(&mut sketch, frame);
        colors(&sketch)
    };
    let near = Rect::new(-20., -20., 40., 40.).moved(at);
    assert_eq!(board(near)[..2], [FRAME, BOARD]);
    assert!(board(near.moved(Vec2::new(900., 0.))).is_empty());
}

/// Необязательные кадры для документации — из штатного рендера. Без явного каталога тест не пишет файлы.
#[test]
fn frames_with_the_neighbour() {
    let Some(folder) = std::env::var_os("MUR_KEEPER_SHOTS") else {
        return;
    };
    let save = |scene: &mut Scene, label: &str| {
        let dots = scene.shot();
        let (w, h) = scene.shape.size;
        let mut data = [w as u32, h as u32].map(u32::to_le_bytes).concat();
        data.extend(
            dots.iter()
                .flat_map(|dot| dot.to_be_bytes().into_iter().skip(1)),
        );
        std::fs::write(
            std::path::Path::new(&folder).join(format!("{label}.rgb")),
            data,
        )
        .unwrap();
    };
    let mut scene = scene();
    let cell = chest(&scene.world);
    let i = scene.world.building_at(cell).unwrap();
    let slots = &mut scene.world.buildings[i].chest.as_mut().unwrap().slots;
    slots[2] = Stack::new(Item::LOG, 16);
    slots[3] = Stack::new(Item::RUBBER, 16);
    scene.world.clock.time = 0.3;
    for _ in 0..120 * 60 {
        scene.world.play(Default::default());
    }
    live(&mut scene, 4.);
    save(&mut scene, "hello");
    scene.world.bag.slots[0] = Stack::new(Item::APPLE, 5);
    scene.open_window(Some(cell));
    scene.ask(mur_glitch_core::world::Command::Quick(
        mur_glitch_core::world::Slot::Bag(0),
    ));
    live(&mut scene, 0.1);
    save(&mut scene, "chest");
    scene.choose(Action::Close);
    scene.shelf = Shelf::World;
    scene.open_journal();
    live(&mut scene, 0.1);
    save(&mut scene, "chronicle");
    scene.choose(Action::Close);

    // Крышу разобрали, и сосед идёт чинить.
    let glass = mur_glitch_core::catalog::Tile::GLASS;
    let mut roof = Vec::new();
    for y in 0..mur_glitch_core::terrain::HEIGHT as i32 {
        roof.extend(
            (350..370)
                .filter(|&x| scene.world.cells.tile(x, y) == glass.0)
                .map(|x| (x, y)),
        );
    }
    for &(x, y) in &roof[2..6] {
        scene.world.set_tile(x, y, 0);
    }
    scene.world.hero.position = scene.world.hero.position.offset(64., 0.);
    for shot in 0..12 {
        live(&mut scene, 0.5);
        save(&mut scene, &format!("work-{shot:02}"));
    }

    // Резиновый лес: на площадках слева от лагеря стоит то, что он придумал сам.
    let player = worlds::player(&Profile::read(&ConfigFile::default()), Device::Keys);
    let mut scene = show(WorldFile::read(WORLDS[3]).unwrap().found(7, player));
    let x = mur_glitch_core::terrain::WIDTH as i32 / 2 - 71;
    let ground = |&y: &i32| scene.world.cells.solid(scene.world.cells.tile(x, y));
    let y = (30..).find(ground).unwrap();
    let works = |scene: &Scene| scene.world.keeper().unwrap().duty == KeeperDuty::Works;
    for shot in 0..12 {
        (0..4 * 60 * 60).for_each(|_| scene.world.step_keeper());
        for _ in 0..3 * 60 * 60 {
            if !works(&scene) {
                scene.world.step_keeper();
            }
        }
        scene.world.hero.position = center((x, y - 1));
        scene.world.clock.time = 0.3;
        live(&mut scene, 1.);
        save(&mut scene, &format!("yard-{shot:02}"));
    }
}

/// Гость подошёл к табличке: сосед рассказывает облачками, строчка держится, пока её читают, и в чат не идёт. А вечером у
/// таблички светится земля, и плашка зовёт постучать.
#[test]
fn he_tells_how_he_answered_and_the_ground_glows_beside_him() {
    let mut scene = show(world(WORLDS[1]));
    scene.world.is_idle = false;
    let tale: Vec<String> = scene
        .world
        .charter()
        .unwrap()
        .tale()
        .into_iter()
        .map(Into::into)
        .collect();
    let mut heard: Vec<String> = Vec::new();
    for _ in 0..90 {
        live(&mut scene, 0.5);
        if let Some((_, speech)) = scene.resident_speech() {
            assert!(speech.age >= 0. && speech.left > 0., "{speech:?}");
            if heard.last() != Some(&speech.text) {
                heard.push(speech.text);
            }
        }
    }
    let at = heard.iter().position(|line| *line == tale[0]).unwrap();
    assert_eq!(heard[at..at + 3], tale, "{heard:?}");
    let feed = feed(&scene);
    assert!(!feed.iter().any(|line| line.contains("пирог")), "{feed:?}");

    scene.world.clock.time = mur_glitch_core::catalog::balance::DUSK_START;
    live(&mut scene, 5.);
    let spot = scene.world.knock_spot().expect("земля светится");
    scene.world.hero.teleport(center((spot.x, spot.y)));
    live(&mut scene, 0.5);
    let (lines, _) = scene.plate_words().unwrap();
    assert!(lines[0].contains("мир отзовётся"), "{lines:?}");
    let mut sketch = Canvas::default();
    scene.world.draw_knock_spot(&mut sketch, false);
    assert!(!sketch.list.is_empty());
}

/// Кадры для глаз человека: `MUR_FRAMES=папка cargo test frames_of_the_named_world -- --ignored`.
#[test]
#[ignore = "пишет кадры на диск для глаз человека"]
fn frames_of_the_named_world() {
    use crate::screen::Screen;
    let folder = std::path::PathBuf::from(std::env::var("MUR_FRAMES").expect("MUR_FRAMES"));
    for (name, home) in [("phone", Device::Touch), ("desk", Device::Keys)] {
        let player = || worlds::player(&Profile::read(&ConfigFile::default()), home);
        let mut number = 0;
        let mut keep = |scene: &mut Scene, label: &str| {
            let dots = scene.shot();
            let bytes: Vec<u8> = dots.iter().flat_map(|dot| dot.to_le_bytes()).collect();
            let (wide, tall) = scene.shape.size;
            let file = format!("{name}_{number:02}_{label}-{wide}x{tall}.bgra");
            number += 1;
            std::fs::write(folder.join(file), bytes).unwrap();
        };
        for (pack, title) in [(WORLDS[1], "murgrad"), (WORLDS[3], "forest")] {
            let world = WorldFile::read(pack).unwrap().found(31337, player());
            let mut scene = show(world);
            let screen = match home {
                Device::Touch => Screen {
                    size: (2400, 1080),
                    dpi: 420,
                    insets: [96, 0, 0, 0],
                },
                _ => Screen::default(),
            };
            scene.fit(screen.frame(), home);
            scene.world.sower.nick = "Мурзик".into();
            scene.world.clock.time = 0.35;
            live(&mut scene, 0.1);
            let Cell { x, y } = post(&scene.world);
            scene.world.hero.teleport(center((x - 3, y)));
            for shot in 0..24 {
                live(&mut scene, 1.25);
                if shot % 2 == 1 {
                    keep(&mut scene, &format!("{title}_tale"));
                }
            }
            scene.world.clock.time = 0.5495;
            live(&mut scene, 1.);
            for _ in 0..12 {
                live(&mut scene, 0.2);
                keep(&mut scene, &format!("{title}_song"));
            }
            live(&mut scene, 3.);
            let spot = scene.world.knock_spot().unwrap();
            scene.world.hero.teleport(center((spot.x, spot.y)));
            live(&mut scene, 0.5);
            keep(&mut scene, &format!("{title}_spot"));
            for _ in 0..3 {
                scene.step(|action| action == Action::Use, Press::default());
                live(&mut scene, 0.4);
            }
            for _ in 0..16 {
                live(&mut scene, 0.3);
                keep(&mut scene, &format!("{title}_answer"));
            }
            for _ in 0..5 {
                live(&mut scene, 1.5);
                keep(&mut scene, &format!("{title}_glad"));
            }
            // Назавтра сосед вспоминает, что тут было.
            let day = scene.world.clock.day + 1;
            (scene.world.clock.day, scene.world.clock.time) = (day, 0.3);
            let chronicle = &mut scene.world.chronicle;
            chronicle.meet(day - 1, "Пушок");
            chronicle.meet(day - 1, "Кира");
            chronicle.note(day - 1, ["lib", "Ёлка с огнями", ""], 1);
            scene.world.hero.teleport(center((x + 3, y)));
            for shot in 0..20 {
                live(&mut scene, 1.25);
                if shot % 2 == 1 {
                    keep(&mut scene, &format!("{title}_memory"));
                }
            }
            // А новенькому в сумерках обещает присмотреть за ним.
            let world = WorldFile::read(pack).unwrap().found(31337, player());
            let mut scene = show(world);
            scene.fit(screen.frame(), home);
            scene.world.sower.nick = "Мурзик".into();
            scene.world.hero.quiet = 2;
            scene.world.clock.time = mur_glitch_core::catalog::balance::DUSK_START;
            live(&mut scene, 0.1);
            scene.world.hero.teleport(center((x - 3, y)));
            for shot in 0..16 {
                live(&mut scene, 1.25);
                if shot % 2 == 1 {
                    keep(&mut scene, &format!("{title}_dusk"));
                }
            }
        }
    }
}

/// Всё, что он вспоминает старому знакомому, есть на каждом языке, и места для ника, дня и рекорда в строчке целы.
#[test]
fn he_remembers_in_the_players_language() {
    let stories = KeeperMemory::ALL.map(KeeperMemory::words);
    let days = KeeperWhen::ALL.map(KeeperWhen::word);
    for code in LANGUAGES {
        let lang = Lang::from_code(code);
        for words in stories.into_iter().chain(days) {
            let shown = lang.text(words);
            assert!(!is_russian(shown), "{code}: {words}");
            for mark in ["{when}", "{nick}", "{thing}", "{count}"] {
                let has = |line: &str| line.matches(mark).count();
                assert_eq!(has(shown), has(words), "{code}: {shown}");
            }
        }
    }

    // А вот так он вспоминает английскому игроку.
    let mut scene = show(world(WORLDS[1]));
    scene.lang = Lang::from_code("en");
    live(&mut scene, 45.);
    let day = scene.world.clock.day + 1;
    (scene.world.clock.day, scene.world.clock.time) = (day, 0.3);
    scene.world.chronicle.note(day - 1, ["gift", "Tim", ""], 12);
    let mut heard: Vec<String> = Vec::new();
    for _ in 0..60 {
        live(&mut scene, 0.5);
        heard.extend(scene.resident_speech().map(|(_, speech)| speech.text));
    }
    let thanks = "Yesterday, I was given some blocks. Thank you, Tim!";
    assert!(heard.iter().any(|line| line == thanks), "{heard:?}");
}

/// Всё, что сосед говорит и что о нём говорят, есть на каждом языке. Ники остаются как есть.
#[test]
fn he_speaks_the_players_language_in_every_world() {
    let mut keys: Vec<String> = Case::ALL
        .iter()
        .flat_map(|case| case.usual())
        .chain(["новую штуку"])
        .chain(KeeperPlan::templates())
        .chain(USUAL_TALE)
        .map(Into::into)
        .collect();
    let charter = glade().charter().unwrap().clone();
    keys.extend(KeeperPart::AFTER.map(|part| part.words(&charter).into()));
    for world in WORLDS {
        let world = Variant::from_json(world).unwrap();
        let keeper = world.get("keeper").unwrap();
        keys.push(keeper.text("name", "").into());
        let phrases = keeper.get("phrases").unwrap().as_dictionary().unwrap();
        let phrases = phrases
            .0
            .iter()
            .flat_map(|(_, lines)| lines.as_array().unwrap());
        let builds = keeper.list("library").iter();
        let tale = keeper.list("tale").iter();
        assert!((3..=4).contains(&tale.len()), "как он отозвался");
        let words = phrases.chain(builds).chain(tale);
        let words = words.map(|words| words.as_str().unwrap());
        keys.extend(words.map(Into::into));
    }
    let mut scene = show(world(IDLE));
    scene.world.sower.nick = "Tim".into();
    live(&mut scene, 4.);
    let mut said = vec![
        "Это табличка: тут живёт Пончик".to_owned(),
        "Эту табличку не забрать".into(),
        "Сундук соседа: положить можно, взять — только своё".into(),
        "В сундуке соседа лежит твоё: Яблоко × 5. Вернёт кнопка «Забрать своё».".into(),
        "Твоё из сундука соседа: Яблоко × 5, Глина × 2.".into(),
        "Твоё из сундука соседа: Яблоко × 5. Рюкзак полон — остальное подождёт.".into(),
        "Рюкзак полон: твоё подождёт в сундуке соседа.".into(),
        "Твоего тут нет: это запас соседа. Положить можно, взять — только своё.".into(),
        "Соседу это не пригодится — вернулось тебе в рюкзак: Яблоко × 5.".into(),
        "Соседу это не пригодится — лежит у его таблички: Яблоко × 5.".into(),
        "Твоё: 5 шт. Вернёт кнопка «Забрать своё».".into(),
        "Забрать своё".into(),
        "Забрать своё: положенное тобой, пока сосед не пустил это в дело, и твои блоки, которые он снял со своих построек."
            .into(),
        "Попрыгун ждёт: Стекло ×2, Резиновый блок ×12 — в сундук рядом".into(),
        "Соседу не хватает: Стекло ×2, Резиновый блок ×12".into(),
    ];
    said.extend(scene.world.keeper_plate());
    said.extend(scene.world.world_card().into_iter().map(|(_, words)| words));
    let works = [
        "копает в своей шахте",
        "рубит дерево",
        "засевает гелем пустоты своей шахты",
        "берёт блоки из ничьего сундука",
        "чинит и строит",
        "несёт находки в сундук",
        "ждёт блоки: нужных в сундуке нет",
        "следит за порядком",
    ];
    said.extend(works.map(|works| format!("Сосед: Пончик — {works}")));
    // День у соседа: всё, что умеет о нём хроника.
    let work = |count: i64| {
        let deeds =
            ["fix", "tidy", "dig", "chop", "fuel", "sow"].map(|deed| (deed.into(), count.into()));
        Variant::Dictionary(Dictionary(deeds.into()))
    };
    let event = |kind: &str, who: &str, count: i64| -> Variant {
        [kind.into(), who.into(), "".into(), Variant::from(count)]
            .into_iter()
            .collect()
    };
    let mut span = Variant::Nil;
    span.set("a", 1);
    span.set("n", work(7));
    let events = [
        event("lib", "Ёлка с огнями", 1),
        event("lib", "Фонарная аллея", 1),
        event("own", "Домик 2", 1),
        event("own", "Крепостная стена", 1),
        event("own", "", 2),
        event("mine", "", 2),
        event("gift", "Tim", 12),
        event("free", "Tim", 3),
        event("free", "", 3),
    ];
    span.set("ev", events.into_iter().collect::<Variant>());
    let mut file = Variant::Nil;
    file.set("list", [span].into_iter().collect::<Variant>());
    let chronicle = Chronicle::read(Some(&file));
    let pages: Vec<_> = chronicle.pages("Пончик", false).collect();
    assert_eq!(pages.len(), 1);
    assert_eq!(pages[0].1.len(), 7, "{pages:?}");
    said.extend(pages.into_iter().flat_map(|(_, events)| events));

    for code in LANGUAGES {
        scene.lang = Lang::from_code(code);
        for key in &keys {
            let shown = scene.lang.text(key);
            assert!(!is_russian(shown), "{code}: {key}");
        }
        for words in &said {
            let shown = scene.lang.shown(words);
            assert!(!is_russian(&shown), "{code}: {words} → {shown}");
        }
        let resident = scene.resident().unwrap();
        let words = scene.resident_words(&resident);
        assert!(
            words.contains("Tim") && !is_russian(&words),
            "{code}: {words}"
        );
        let plaque = scene.plaque_words(&["Tim".into()]);
        assert!(
            plaque.contains("Tim") && !is_russian(&plaque),
            "{code}: {plaque}"
        );
    }
}
