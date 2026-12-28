//! Сверка нажатий в обзоре мастерской. Котик остаётся на месте, в лапе нет предмета.
use mur_glitch_core::{
    godot::Variant,
    legacy_save::LegacySave,
    skills::Skills,
    sound::Sound,
    world::{GameWorld, Player, Purse},
    worldgen::Cell,
};

#[derive(Clone, Copy)]
enum Visit {
    Workers,
    Trade,
}

pub fn check(name: &str) {
    let (mode, expected_counts) = match name {
        "editor_workplaces" => (Visit::Workers, (26, 13, 6, 38, 38)),
        "editor_trade" => (Visit::Trade, (11, 3, 3, 13, 11)),
        _ => panic!("{name}"),
    };
    let default = format!("{}/target/{name}.bin", env!("CARGO_MANIFEST_DIR"));
    let path = std::env::args().nth(1).unwrap_or(default);
    let data = std::fs::read(path)
        .unwrap_or_else(|_| panic!("Сначала запустите tools/{name}_reference.gd"));
    let dump = Variant::decode(&data).unwrap();
    assert_eq!(dump.int("seed", -1), 31337, "сид");
    let save = LegacySave::read(dump.get("save").unwrap().as_bytes().unwrap()).unwrap();
    let player = Player {
        hotbar: 6,
        skills: Skills(0),
        auto_step: false,
    };
    let mut world = GameWorld::open(save, player).unwrap();
    assert!(world.is_workshop());
    world.begin_editing();

    if matches!(mode, Visit::Trade) {
        // Один кадр, чтобы прилавок увидел очередь, а на доске появились заказы.
        world.take_purse(
            Purse {
                fish: Some(93),
                ..Purse::default()
            },
            37,
        );
        world.step_editing(world.hero.position);
    }
    let before = world.save();
    let steps = dump.list("steps");
    let mut places = std::collections::BTreeSet::new();
    let mut kinds = std::collections::BTreeSet::new();
    let mut voices = 0;
    let mut notes = 0;
    for (n, step) in steps.iter().enumerate() {
        let Some(&Variant::Vector2i([x, y])) = step.get("cell") else {
            panic!()
        };
        let i = world.building_at(Cell { x, y }).unwrap();
        let kind = step.text("kind", "");
        let title = format!("Шаг {n}, {kind}");
        assert_eq!(format!("{:?}", world.buildings[i].kind), kind, "{title}");
        places.insert(i);
        kinds.insert(kind);
        let slot = step.int("selected", -1);
        world.bag.selected = usize::try_from(slot).unwrap();
        world.ear.cues.clear();
        world.said.clear();
        let used = world.editor_visit_place(i);
        assert_eq!(used, step.flag("used", !used), "{title}, ответ");
        let file = world.save();
        let hero = file.get("player").unwrap();
        assert_eq!(hero.list("inv"), step.list("inv"), "{title}, рюкзак");
        assert_eq!(hero.int("selected", -1), slot, "{title}, ячейка");

        let got = &file.list("machines")[i];
        match mode {
            Visit::Workers => {
                assert_eq!(
                    got,
                    &before.list("machines")[i],
                    "{title}, запись изменилась"
                );
                check_place(&world, i, step, &title);
            }
            Visit::Trade => check_trade(&world, &file, step, &title),
        }
        let expected: Vec<_> = step
            .list("notes")
            .iter()
            .map(|x| x.as_str().unwrap())
            .collect();
        assert_eq!(world.said, expected, "{title}, подсказки");
        notes += world.said.len();

        let state = step.get("state").unwrap();
        for (key, value) in &state.as_dictionary().unwrap().0 {
            let key = key.as_str().unwrap();
            assert_eq!(got.get(key), Some(value), "{title}, {key}");
        }
        let sounds = step.list("sounds");
        assert_eq!(world.ear.cues.len(), sounds.len(), "{title}, звуки");
        for (cue, row) in world.ear.cues.iter().zip(sounds) {
            let [name, volume, pitch] = row.as_array().unwrap() else {
                panic!()
            };
            let sound = match cue.sound {
                Sound::CatMeow => "cat_meow",
                Sound::Coin => "coin",
                Sound::Pickup => "pickup",
                other => panic!("{title}, {other:?}"),
            };
            assert_eq!(Some(sound), name.as_str(), "{title}");
            assert_eq!(cue.at.is_none(), cue.sound == Sound::Pickup, "{title}");
            assert_eq!(cue.volume, volume.as_float().unwrap() as f32, "{title}");
            let pitch = pitch.as_float().unwrap() as f32;
            assert_eq!((cue.pitch.low, cue.pitch.high), (pitch, pitch), "{title}");
            voices += 1;
        }
    }
    assert_eq!(
        (steps.len(), places.len(), kinds.len(), voices, notes),
        expected_counts,
        "охват"
    );
    println!(
        "Шагов {}, мест {}, видов {}, звуков {}, подсказок {notes}",
        steps.len(),
        places.len(),
        kinds.len(),
        voices
    );
}

fn check_trade(world: &GameWorld, file: &Variant, step: &Variant, title: &str) {
    let mail = world.building_at(Cell { x: 20, y: 9 }).unwrap();
    assert_eq!(world.purse.fish, None, "{title}, кошелёк");
    let farm = file
        .get("game")
        .unwrap()
        .get("farm")
        .unwrap()
        .as_dictionary()
        .unwrap();
    let data = &farm
        .0
        .iter()
        .find(|(owner, _)| owner.as_int() == Some(0))
        .unwrap()
        .1;
    assert_eq!(
        data.get("mail").unwrap().int("till", -2),
        step.int("till", -1),
        "{title}, сохранение кассы"
    );
    for key in ["sold", "hearts", "streak"] {
        assert_eq!(data.int(key, -2), step.int(key, -1), "{title}, {key}");
    }
    assert_eq!(
        world.mail_pad(mail).unwrap().till as i64,
        step.int("till", -1),
        "{title}, касса"
    );
}

fn check_place(world: &GameWorld, i: usize, step: &Variant, title: &str) {
    let place = world.workplace(i).unwrap();
    let numbers = place.numbers();
    for (field, index) in [("duty", 0), ("why", 1), ("sample", 20)] {
        assert_eq!(
            numbers[index] as i64,
            step.int(field, -1),
            "{title}, {field}"
        );
    }
    assert_eq!(
        place.joy as f32,
        step.float("joy", -1.) as f32,
        "{title}, сердечко"
    );
    assert_eq!(
        world.place_status(i),
        step.text("status", ""),
        "{title}, состояние"
    );
}
