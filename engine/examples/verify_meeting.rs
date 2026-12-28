//! Проверка «Точки сбора» на записях настоящей MeetingPlace: ядро выбирает, идёт, поёт и слушает.
use mur_glitch_core::{
    echo::song::Song, godot::Variant, sound::Sound, telescope::meeting::Meeting,
};
use std::{env, fs};

fn main() {
    let path = env::args_os()
        .nth(1)
        .expect("Укажите файл посещений из Godot");
    let bytes = fs::read(path).unwrap();
    let tree = Variant::decode(&bytes).unwrap();
    let visits = tree.as_array().unwrap();
    assert_eq!(visits.len(), 14);
    let (mut steps, mut sounds, mut replies) = (0, 0, 0);
    for (i, visit) in visits.iter().enumerate() {
        let mut song = Song::read(visit.get("song"), false);
        let calm = visit.flag("calm", false);
        let mut m = Meeting::new(&song, calm, false, false);
        for (j, step) in visit.list("steps").iter().enumerate() {
            let [op, value, whole, floats, cues] = step.as_array().unwrap() else {
                panic!("шаг {i}:{j}")
            };
            let mut heard = Vec::new();
            match op.as_str().unwrap() {
                "open" => heard.push(Meeting::opening_sound()),
                "tick" => m.tick(value.as_float().unwrap(), &song, calm, &mut heard),
                "key" => m.walk(Some(value.as_int().unwrap() as usize), &song),
                "act" => assert!(m.act(&song).is_none()),
                "sow" => {
                    let mask = m
                        .act(&song)
                        .expect("подтверждение требуется только у грядки");
                    assert!(song.plant(mask));
                    m.sown(&song);
                }
                _ => panic!("незнакомый шаг"),
            }
            let seat = |s: Option<usize>| s.map_or(-1, |n| n as i64);
            let got = [
                seat(m.spot),
                seat(m.chosen),
                m.arrived.into(),
                m.duet.into(),
                m.knocks as i64,
                m.heard.into(),
                song.gift.into(),
            ];
            let want: Vec<_> = whole
                .as_array()
                .unwrap()
                .iter()
                .map(|n| n.as_int().unwrap())
                .collect();
            assert_eq!(got.as_slice(), want, "место и песня {i}:{j}");
            let expected = floats.as_array().unwrap();
            let actual = [m.x, m.landing, m.bloom, m.voice, m.reply];
            assert_eq!(actual.len(), expected.len());
            for (real, from_file) in actual.into_iter().zip(expected) {
                assert!(
                    (real - from_file.as_float().unwrap()).abs() < 1e-5,
                    "движение {i}:{j}"
                );
            }
            let cues = cues.as_array().unwrap();
            assert_eq!(heard.len(), cues.len(), "число звуков {i}:{j}");
            for (cue, want) in heard.iter().zip(cues) {
                let [name, db, pitch] = want.as_array().unwrap() else {
                    panic!("звук")
                };
                let name_here = match cue.sound {
                    Sound::KnockDing => "knock_ding",
                    Sound::CatMeow => "cat_meow",
                    Sound::KnockPurr => "knock_purr",
                    Sound::KnockDeep => "knock_deep",
                    _ => panic!("не тот голос"),
                };
                assert_eq!(Some(name_here), name.as_str(), "инструмент {i}:{j}");
                assert_eq!(f64::from(cue.volume), db.as_float().unwrap());
                assert!((f64::from(cue.pitch.low) - pitch.as_float().unwrap()).abs() < 1e-5);
                sounds += 1;
            }
            steps += 1;
        }
        assert!(m.heard);
        replies += 1;
    }
    println!("С Godot совпали {replies} посещений, {steps} шагов и {sounds} звуков.");
}
