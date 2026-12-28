//! Player.edit_use из tools/editor_switch_reference.gd. Время между
//! отдельными нажатиями не идёт. В лапе у редактора всегда пусто.
use mur_glitch_core::{
    beams::Device,
    godot::Variant,
    legacy_save::LegacySave,
    skills::Skills,
    sound::Sound,
    world::{GameWorld, Player, Reply},
    worldgen::Cell,
};

fn main() {
    let default = concat!(env!("CARGO_MANIFEST_DIR"), "/target/editor_switch.bin");
    let path = std::env::args().nth(1).unwrap_or_else(|| default.into());
    let file = std::fs::read(path).expect("Сначала запустите tools/editor_switch_reference.gd");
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
        world.ear.cues.clear();
        let reply = world.editor_switch(cell);
        assert!(step.flag("used", false));
        assert!(
            matches!(reply,Some(Reply::Switched(c)) if c==cell),
            "{title}"
        );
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
        assert_eq!(emitting, step.flag("emitting", !emitting), "{title}, свет");
        assert_eq!(carry, step.flag("carry", !carry), "{title}, перенос");
        let cues = step.list("sounds");
        assert_eq!(world.ear.cues.len(), cues.len(), "{title}");
        for (cue, row) in world.ear.cues.iter().zip(cues) {
            let [name, volume, pitch] = row.as_array().unwrap() else {
                panic!("Звук, {title}")
            };
            let sound = match cue.sound {
                Sound::Place => "place",
                Sound::Power => "power",
                Sound::Pickup => "pickup",
                other => panic!("Лишний звук {other:?}, {title}"),
            };
            assert_eq!(Some(sound), name.as_str(), "{title}");
            assert_eq!(cue.at.is_none(), cue.sound == Sound::Pickup, "{title}");
            assert_eq!(cue.volume, volume.as_float().unwrap() as f32, "{title}");
            let pitch = pitch.as_float().unwrap() as f32;
            assert_eq!((cue.pitch.low, cue.pitch.high), (pitch, pitch), "{title}");
            sounds += 1;
        }
    }
    assert_eq!(
        (steps.len(), machines.len(), kinds.len(), sounds),
        (47, 11, 7, 94)
    );
    println!(
        "Шагов {}, построек {}, видов {}, звуков {}",
        steps.len(),
        machines.len(),
        kinds.len(),
        sounds
    );
}
