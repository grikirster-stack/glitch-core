//! Эталон настоящих нажатий Player._thread_press из tools/sew_thread_reference.gd.
use mur_glitch_core::{
    catalog::Item,
    godot::Variant,
    inventory::{Inventory, Stack},
    sound::Sound,
    world::{LightThread, Sewing},
};

fn stack(row: &Variant) -> Stack {
    let [id, count] = row.as_array().unwrap() else {
        panic!("Стопка {row:?}")
    };
    Stack::new(
        Item(u16::try_from(id.as_int().unwrap()).unwrap()),
        u32::try_from(count.as_int().unwrap()).unwrap(),
    )
}

fn check(state: &Variant, bag: &Inventory, sewing: &Sewing, owned: u8, profile: u8) {
    assert_eq!(i64::from(owned), state.int("threads", -1));
    assert_eq!(i64::from(profile), state.int("profile", -1));
    assert_eq!(i64::from(owned.count_ones()), state.int("sewn", -1));
    let slots: Vec<_> = state.list("inv").iter().map(stack).collect();
    assert_eq!(bag.slots.as_slice(), slots);
    if let Some((thread, until)) = sewing.question() {
        assert_eq!(i64::from(thread.color()), state.int("ask", -1));
        assert_eq!(until, state.float("until", -1.));
    } else {
        assert_eq!(state.int("ask", -1), 0);
    }
    let item = bag.selected_stack().item;
    for (key, touch) in [("hint", false), ("touch", true)] {
        let line = LightThread::from_petal(item)
            .and_then(|thread| thread.hint(owned, bag.count_of(item), touch));
        assert_eq!(
            line.as_deref().unwrap_or_default(),
            state.get(key).unwrap().as_str().unwrap()
        );
    }
}

fn main() {
    let path = std::env::args()
        .nth(1)
        .unwrap_or_else(|| format!("{}/target/sew_thread.bin", env!("CARGO_MANIFEST_DIR")));
    let data = Variant::decode(&std::fs::read(path).unwrap()).unwrap();
    let mut sewing = Sewing::default();
    let (mut bag, mut owned, mut disk) = (Inventory::new(10), 0, 0);
    let steps = data.list("steps");
    let mut sounds = 0;
    for (i, step) in steps.iter().enumerate() {
        let before = step.get("before").unwrap();
        for (slot, row) in bag.slots.iter_mut().zip(before.list("inv")) {
            *slot = stack(row)
        }
        bag.selected = step.int("selected", -1).try_into().unwrap();
        check(before, &bag, &sewing, owned, disk);
        let patch = step
            .get("chest")
            .unwrap()
            .as_bytes()
            .unwrap()
            .try_into()
            .unwrap();
        let reply = sewing
            .press(
                &mut bag,
                &mut owned,
                Some(patch),
                step.flag("creative", false),
                step.float("time", -1.),
                |bit| {
                    let prev = disk;
                    disk |= bit;
                    Ok::<_, ()>(prev)
                },
            )
            .unwrap()
            .unwrap();
        let notes = step.list("notes");
        assert_eq!(notes.len(), 1);
        assert_eq!(reply.words, notes[0].as_str().unwrap(), "Шаг {}", i + 1);
        let heard = step.list("sounds");
        assert_eq!(heard.len(), usize::from(reply.fanfare.is_some()));
        if let Some(cue) = reply.fanfare {
            let [id, volume, pitch] = heard[0].as_array().unwrap() else {
                panic!()
            };
            assert_eq!(cue.sound, Sound::Fanfare);
            assert_eq!(id.as_str(), Some("fanfare"));
            assert_eq!(cue.volume, volume.as_float().unwrap() as f32);
            assert_eq!(cue.pitch.low, pitch.as_float().unwrap() as f32);
            assert_eq!(cue.pitch.high, cue.pitch.low);
            sounds += 1;
        }
        check(step.get("after").unwrap(), &bag, &sewing, owned, disk);
    }
    assert_eq!((steps.len(), owned, sounds), (27, 255, 8));
    println!(
        "Нажатий {}, ниток {sounds}, подсказок {}",
        steps.len(),
        steps.len() * 4
    );
}
