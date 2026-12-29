//! Часы мира после загрузки, нажатий и кадров из tools/clock_reference.gd.
#[path = "common/world.rs"]
mod look;

use mur_glitch_core::{
    godot::Variant,
    legacy_save::LegacySave,
    world::{GameWorld, Pace},
};

fn main() {
    let path = std::env::args_os().nth(1).expect("Укажите файл clock.bin");
    let bytes = std::fs::read(path).expect("Не удалось прочитать эталон");
    let data = Variant::decode(&bytes).expect("Не удалось разобрать эталон");
    let worlds = data.list("worlds");
    let (mut steps, mut stopped, mut dawns) = (0, 0, 0);
    for case in worlds {
        let file = case.get("file").and_then(Variant::as_bytes).unwrap();
        let save = LegacySave::read(file).expect("Файл Godot читается");
        let player = look::player(case);
        let mut world = GameWorld::open(save, player).expect("Мир открывается");
        let seed = case.int("seed", 0);
        let creative = case.flag("creative", false);
        for (i, step) in case.list("steps").iter().enumerate() {
            let op = step.text("op", "");
            let at = format!("Сид {seed}, мастерская {creative}, шаг {i} ({op})");
            match op {
                "start" => (),
                "set" => world.clock.set_clock(step.int("arg", 0)),
                "cycle" => {
                    let changed = world.clock.cycle_clock();
                    assert_eq!(changed, step.flag("changed", false), "{at}");
                }
                "reload" => {
                    let save = LegacySave { data: world.save() };
                    world = GameWorld::open(save, player).expect("Повторная загрузка");
                }
                "tick" => {
                    let before = world.clock;
                    let dawn = world.clock.step();
                    assert_eq!(dawn, step.int("day", 0) > before.day, "{at} — рассвет");
                    dawns += i32::from(dawn);
                    if step.flag("stopped", false) {
                        assert_eq!(world.clock.time, before.time, "{at} — часы стоят");
                        assert!(world.clock.seconds > before.seconds, "{at} — игра идёт");
                        stopped += 1;
                    }
                }
                _ => panic!("{at} — неизвестное действие"),
            }
            let clock = world.clock;
            let mode = step.int("mode", -1);
            assert_eq!(clock.pace, Pace::from_file(creative, mode), "{at}");
            assert_eq!(clock.pace.clock_mode(), mode, "{at} — кнопка");
            let frozen = matches!(clock.pace, Pace::Stopped(_));
            assert_eq!(frozen, step.flag("stopped", false), "{at}");
            assert_eq!(clock.day, step.int("day", 0), "{at} — день");
            assert_eq!(clock.time, step.float("time", -1.), "{at} — доля суток");
            assert_eq!(clock.seconds, step.float("seconds", -1.), "{at} — секунды");
            let waits = [clock.until_dawn(), clock.until_night(), clock.cycle()];
            for (wait, key) in waits.into_iter().zip(["dawn", "night", "cycle"]) {
                assert_eq!(wait, step.float(key, -1.), "{at} — {key}");
            }
            steps += 1;
        }
    }
    assert!(stopped > 0 && dawns > 0, "Не проверены остановка и рассвет");
    println!("Часы совпали. Шагов {steps}, кадров с остановкой {stopped}, рассветов {dawns}");
}
