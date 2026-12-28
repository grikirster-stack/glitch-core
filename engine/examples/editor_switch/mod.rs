//! Player.edit_use. Пока время стоит, щелчок меняет устройство и подаёт звук,
//! а в рюкзаке не исчезает даже тот предмет, который держали перед входом.
use mur_glitch_core::{
    beams::Device,
    godot::Variant,
    inventory::Stack,
    legacy_save::LegacySave,
    skills::Skills,
    sound::Sound,
    world::{GameWorld, Player, Reply},
    worldgen::Cell,
};

pub fn check(example: &str, count: (usize, usize, usize, usize)) {
    let path = std::env::args()
        .nth(1)
        .unwrap_or_else(|| format!("{}/target/{example}.bin", env!("CARGO_MANIFEST_DIR")));
    let file = std::fs::read(path)
        .unwrap_or_else(|_| panic!("Сначала запустите tools/{example}_reference.gd"));
    let dump = Variant::decode(&file).expect("Не удалось прочитать эталон");
    assert_eq!(dump.int("seed", -1), 31337);
    let save = LegacySave::read(dump.get("save").unwrap().as_bytes().unwrap()).unwrap();
    let player = Player {
        hotbar: 6,
        skills: Skills(0),
        auto_step: false,
    };
    let mut world = GameWorld::open(save, player).expect("Не удалось открыть карту Godot");
    assert!(world.is_workshop());
    world.begin_editing();
    let steps = dump.list("steps");
    let mut machines = std::collections::BTreeSet::new();
    let mut kinds = std::collections::BTreeSet::new();
    let mut sounds = 0;
    let first_drop = world.drops.list.len();
    for (n, step) in steps.iter().enumerate() {
        let kind = step.text("kind", "");
        let title = format!("Шаг {n}, {kind}");
        let Some(&Variant::Vector2i([x, y])) = step.get("cell") else {
            panic!("Нет клетки, {title}");
        };
        let cell = Cell { x, y };
        let i = world.building_at(cell).expect("Постройка");
        assert_eq!(format!("{:?}", world.buildings[i].kind), kind, "{title}");
        machines.insert(i);
        kinds.insert(kind);
        let selected = step.int("selected", -1);
        world.bag.selected = usize::try_from(selected).unwrap();
        if step.flag("empty", false) {
            world.bag.slots.fill(Stack::EMPTY);
        }
        world.ear.cues.clear();
        let interact = example == "editor_interact";
        world.said.clear();
        let used = step.flag("used", false);
        if interact {
            let threads = u8::try_from(dump.int("threads", -1)).unwrap();
            assert_eq!(world.editor_use_fixture(i, threads), used, "{title}");
            let words: Vec<_> = step
                .list("notes")
                .iter()
                .map(|note| note.as_str().unwrap())
                .collect();
            assert_eq!(world.said, words, "{title}");
            check_drops(&world, step, first_drop, &title);
        } else {
            let reply = world.editor_switch(cell);
            assert_eq!(reply.is_some(), used, "{title}, сработало");
            if example == "editor_output" {
                check_output(&world, step, first_drop, reply, &title);
            } else if let Some(reply) = reply {
                assert!(
                    matches!(reply, Reply::Switched(c) | Reply::Status(c) if c==cell),
                    "{title}, {reply:?}"
                );
            }
        }
        let file = world.save();
        let bag = file.get("player").unwrap();
        assert_eq!(bag.int("selected", -1), selected, "{title}, выбрано");
        assert_eq!(bag.list("inv"), step.list("inv"), "{title}, рюкзак");
        let mut got = file.list("machines")[i].clone();
        got.set_or_drop("beam_memory", None::<Variant>);
        let expected = step.get("state").unwrap();
        if got.get("output").is_none() && expected.get("output").is_some() {
            got.set("output", Variant::Dictionary(Default::default()));
        }
        let fields = &expected.as_dictionary().unwrap().0;
        for (key, value) in fields {
            let key = key.as_str().unwrap();
            assert_eq!(got.get(key), Some(value), "{title}, {key}");
        }
        assert_eq!(
            got.as_dictionary().unwrap().0.len(),
            fields.len(),
            "{title}, {got:?}"
        );
        let device = world.beams.placed()[i].device;
        let emitting = matches!(device, Device::Accumulator(a) if a.emitting);
        let carry = matches!(device, Device::Counter { carry: Some(_), .. });
        if example == "editor_switch" {
            assert_eq!(emitting, step.flag("emitting", !emitting), "{title}, свет");
            assert_eq!(carry, step.flag("carry", !carry), "{title}, перенос");
        } else if example == "editor_controls" {
            let plays = world
                .ear
                .cues
                .iter()
                .filter(|c| c.sound == Sound::CatMeow)
                .count();
            assert_eq!(plays as i64, step.int("plays", -1), "{title}, ноты");
        }
        let cues = step.list("sounds");
        assert_eq!(world.ear.cues.len(), cues.len(), "{title}");
        for (n, (cue, row)) in world.ear.cues.iter().zip(cues).enumerate() {
            let [name, volume, pitch] = row.as_array().unwrap() else {
                panic!("Звук, {title}")
            };
            let sound = match cue.sound {
                Sound::Place => "place",
                Sound::Power => "power",
                Sound::Pickup => "pickup",
                Sound::CatMeow => "cat_meow",
                Sound::Siren => "siren",
                other => panic!("Лишний звук {other:?}, {title}"),
            };
            assert_eq!(Some(sound), name.as_str(), "{title}");
            assert_eq!(
                cue.at.is_none(),
                cue.sound == Sound::Pickup && n + 1 == cues.len(),
                "{title}"
            );
            assert_eq!(cue.volume, volume.as_float().unwrap() as f32, "{title}");
            let pitch = pitch.as_float().unwrap() as f32;
            assert_eq!((cue.pitch.low, cue.pitch.high), (pitch, pitch), "{title}");
            sounds += 1;
        }
    }
    assert_eq!((steps.len(), machines.len(), kinds.len(), sounds), count);
    println!(
        "Шагов {}, построек {}, видов {}, звуков {}",
        steps.len(),
        machines.len(),
        kinds.len(),
        sounds
    );
}

/// При полном рюкзаке часть остаётся под машиной. Пока мир не тикает,
/// сравниваем координаты выдачи, а не случайную скорость подброса.
fn check_output(
    world: &GameWorld,
    step: &Variant,
    first: usize,
    reply: Option<Reply>,
    title: &str,
) {
    let notes = step.list("notes");
    if let Some(reply) = reply {
        let Reply::Collected(stack) = reply else {
            panic!("{title} {reply:?}")
        };
        let item = world.catalog.item_name(stack.item);
        let said = format!("Забрано: {item} ×{}", stack.count);
        assert_eq!(notes.len(), 1, "{title}");
        assert_eq!(notes[0].as_str(), Some(said.as_str()), "{title}");
    } else {
        assert!(notes.is_empty(), "{title}");
    }
    check_drops(world, step, first, title);
}
fn check_drops(world: &GameWorld, step: &Variant, first: usize, title: &str) {
    let drops = step.list("drops");
    let actual = &world.drops.list[first..];
    assert_eq!(actual.len(), drops.len(), "{title}");
    for (drop, row) in actual.iter().zip(drops) {
        let [item, count, position] = row.as_array().unwrap() else {
            panic!("{title}")
        };
        assert_eq!(Some(i64::from(drop.stack.item.0)), item.as_int(), "{title}");
        assert_eq!(Some(i64::from(drop.stack.count)), count.as_int(), "{title}");
        assert_eq!(Variant::from(drop.position), *position, "{title}");
    }
}
