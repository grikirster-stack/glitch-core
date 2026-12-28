//! Воспроизвести действия из tools/answer_back_reference.gd и сравнить каждый ответ и звук.
use mur_glitch_core::{
    echo::song::Song,
    godot::Variant,
    sound::Sound,
    telescope::answer::{Conversation, Voices},
};
use std::{env, fs};

fn main() {
    let path = env::args_os()
        .nth(1)
        .expect("Укажите файл разговоров из Godot");
    let data = Variant::decode(&fs::read(path).expect("Нет выгрузки")).expect("Ответы не читаются");
    let dialogs = data.as_array().unwrap();
    assert_eq!(dialogs.len(), 20);
    let (mut steps, mut sounds, mut waves) = (0, 0, 0);
    for (i, case) in dialogs.iter().enumerate() {
        let song = Song::read(case.get("song"), false);
        let voices = Voices {
            song: &song,
            letters: case.int("letters", 0) as u8,
            heard: case.int("heard", 0) as u8,
            together: case.flag("together", false),
            one_planet: false,
        };
        let mut dialog = Conversation::default();
        for (j, action) in case.list("actions").iter().enumerate() {
            let [op, value, state, cue] = action.as_array().unwrap() else {
                panic!("не шаг")
            };
            let value = value.as_float().unwrap();
            let sound = match op.as_int().unwrap() {
                0 | 6 => dialog.press(value as usize, &voices),
                1 => dialog.tick(value),
                2 => {
                    dialog.move_cursor(-1, voices.heard);
                    None
                }
                3 => {
                    dialog.move_cursor(1, voices.heard);
                    None
                }
                4 => dialog.confirm(&voices),
                5 => {
                    dialog.focus_first(voices.heard);
                    None
                }
                _ => panic!("незнакомое действие"),
            };
            let values = state.as_array().unwrap();
            let seat = |k: Option<usize>| k.map_or(-1, |i| i as i64);
            let actual = [
                seat(dialog.selected),
                seat(dialog.cursor),
                seat(dialog.expected),
                i64::from(dialog.completed),
                dialog.shape.map_or(-1, |s| s as i64),
                i64::from(dialog.waving),
                seat(dialog.sounding),
            ];
            let expected: Vec<_> = values[..7].iter().map(|n| n.as_int().unwrap()).collect();
            assert_eq!(expected.as_slice(), actual, "разговор {i}, шаг {j}");
            assert!(
                (values[7].as_float().unwrap() - dialog.pulse).abs() < 1e-5,
                "вспышка {i}:{j}"
            );
            let phrase: Vec<_> = values[8]
                .as_array()
                .unwrap()
                .iter()
                .map(|v| v.as_int().unwrap() as u8)
                .collect();
            assert_eq!(dialog.phrase(), phrase, "слоги {i}:{j}");
            let cue = cue.as_array().unwrap();
            if let Some(sound) = sound {
                let [id, db, pitch] = cue else {
                    panic!("лишний звук {i}:{j}: {sound:?}")
                };
                let name = match sound.sound {
                    Sound::KnockDing => "knock_ding",
                    Sound::CatMeow => "cat_meow",
                    Sound::KnockPurr => {
                        waves += 1;
                        "knock_purr"
                    }
                    _ => panic!("чужой инструмент"),
                };
                assert_eq!(id.as_str(), Some(name), "звук {i}:{j}");
                assert_eq!(db.as_float().unwrap(), f64::from(sound.volume));
                assert!(
                    (pitch.as_float().unwrap() - f64::from(sound.pitch.low)).abs() < 1e-5,
                    "высота {i}:{j}"
                );
                sounds += 1;
            } else {
                assert!(cue.is_empty(), "Не прозвучал {cue:?} в {i}:{j}");
            }
            steps += 1;
        }
    }
    assert!(waves > 0);
    println!(
        "С Godot совпали {} разговоров: {steps} шагов, {sounds} звуков, из них приветствий {waves}",
        dialogs.len()
    );
}
