//! Голоса и микшер на слух игрока. Полная сверка с Godot — examples/verify_sound.rs.
use mur_glitch_core::{
    math::Vec2,
    sound::{
        mixer::{Hum, Mixer, HEARING, STEP},
        Cue, Sound,
    },
};

const EAR: Vec2 = Vec2 {
    x: 1000.0,
    y: 300.0,
};

fn mixer() -> Mixer {
    let mut mixer = Mixer::new(44_100.0);
    mixer.listen(EAR, 640.0);
    mixer
}

fn cue(sound: Sound, right: Option<f64>) -> Cue {
    Cue {
        sound,
        at: right.map(|right| EAR.offset(right, 0.0)),
        volume: 0.0,
        pitch: 1.0.into(),
    }
}

/// Самое громкое за столько шагов в левом и правом ухе.
fn loudest(mixer: &mut Mixer, steps: usize) -> [f32; 2] {
    let pairs = (0..steps).flat_map(|_| mixer.mix());
    pairs.fold([0.0; 2], |most, pair| {
        [0, 1].map(|ear| most[ear].max(pair[ear].abs()))
    })
}

#[test]
fn a_sound_comes_from_its_side_and_fades_with_distance() {
    let mut mixer = mixer();
    assert!(mixer.play(cue(Sound::Hit, None), 0));
    let [plain, same] = loudest(&mut mixer, 30);
    assert!(plain > 0.2 && plain == same);

    assert!(mixer.play(cue(Sound::Hit, Some(300.0)), 0));
    let [left, right] = loudest(&mut mixer, 30);
    assert!(right > left && right < plain);

    assert!(mixer.play(cue(Sound::Hit, Some(600.0)), 0));
    let [_, far] = loudest(&mut mixer, 30);
    assert!(far < right && far > 0.0);
    assert!(mixer.play(cue(Sound::Hit, Some(HEARING)), 0));
    assert!(!mixer.play(cue(Sound::Hit, Some(HEARING + 1.0)), 0));
    assert_eq!(loudest(&mut mixer, 30), [0.0; 2]);
}

/// Стая не забивает голоса своим стрёкотом, а мяу тому же промежутку не помеха.
#[test]
fn a_repeat_waits_for_its_gap() {
    let mut mixer = mixer();
    assert!(mixer.play(cue(Sound::Swarm, None), 1000));
    assert!(!mixer.play(cue(Sound::Swarm, None), 1119));
    assert!(mixer.play(cue(Sound::CatMeow, None), 1119));
    assert!(mixer.play(cue(Sound::Swarm, None), 1120));
    // Звук за краем слышимости промежутка не тратит.
    assert!(!mixer.play(cue(Sound::Swarm, Some(900.0)), 1300));
    assert!(mixer.play(cue(Sound::Swarm, None), 1301));
}

/// Аккорд из трёх мяу-пианино звучит весь, а повтор той же ноты ждёт своего промежутка.
#[test]
fn a_chord_of_meows_sounds_whole() {
    let mut mixer = mixer();
    let note = |semitones: f64| Cue {
        pitch: 2.0_f64.powf(semitones / 12.0).into(),
        ..cue(Sound::CatMeow, None)
    };
    for semitones in [0.0, 4.0, 7.0] {
        assert!(mixer.play(note(semitones), 1000));
    }
    assert!(!mixer.play(note(4.0), 1089));
    assert!(mixer.play(note(4.0), 1090));
}

/// Голосов без места двенадцать. Тринадцатый звук обрывает самый старый из них, а звук с места — нет.
#[test]
fn a_new_sound_takes_the_oldest_voice_of_its_kind() {
    let quiet = Cue {
        volume: -100.0,
        ..cue(Sound::Hit, None)
    };
    let survives = |place: Option<f64>, others: usize| {
        let mut mixer = mixer();
        mixer.play(cue(Sound::Alarm, place), 0);
        for _ in 0..others {
            mixer.play(quiet, 0);
        }
        mixer.mix();
        loudest(&mut mixer, 9)[0] > 0.01
    };
    assert!(survives(None, 11) && !survives(None, 12));
    assert!(survives(Some(0.0), 30));
}

/// Гудят четыре ближайшие вентиляции, а затихший голос достаётся следующей.
#[test]
fn the_nearest_vents_hum() {
    let hum = |id: u32, right: f64| Hum {
        id,
        at: EAR.offset(right, 0.0),
        volume: 0.0,
    };
    let quiet = {
        let mut mixer = mixer();
        mixer.set_hums(&[1, 2, 3, 4].map(|id| hum(id, 100.0)));
        loudest(&mut mixer, 90)
    };
    let mut crowded = mixer();
    let mut hums = [1, 2, 3, 4].map(|id| hum(id, 100.0)).to_vec();
    hums.insert(0, hum(5, 200.0));
    crowded.set_hums(&hums);
    assert_eq!(loudest(&mut crowded, 90), quiet);

    crowded.set_hums(&hums[..1]);
    crowded.mix();
    let [left, right] = loudest(&mut crowded, 90);
    assert!(0.0 < left && left < right && right < quiet[1]);
    crowded.set_hums(&[]);
    crowded.mix();
    assert_eq!(loudest(&mut crowded, 90), [0.0; 2]);
}

/// Начали читать вслух — звуки отходят в сторону, замолчал голос — возвращаются. И то и другое без щелчка.
#[test]
fn a_new_level_comes_within_a_step() {
    let play = |levels: [u8; 3]| {
        let mut mixer = mixer();
        mixer.set_hums(&[Hum {
            id: 1,
            at: EAR,
            volume: 0.0,
        }]);
        levels.map(|level| {
            mixer.set_level(level);
            mixer.mix()
        })
    };
    let ([_, full, _], [_, down, _]) = (play([3, 3, 3]), play([3, 1, 1]));
    let quiet = 10_f32.powf(-18.0 / 20.0);
    assert!(full.iter().any(|pair| pair[0].abs() > 1e-3));
    for (i, (full, down)) in full.iter().zip(down).enumerate() {
        let loud = 1.0 + (quiet - 1.0) * i as f32 / STEP as f32;
        assert!((down[0] - full[0] * loud).abs() < 1e-6, "{i}");
    }
}

#[test]
fn the_setting_mutes_and_softens() {
    let [muted, soft, medium, loud, odd] = [0, 1, 2, 3, 9].map(|level| {
        let mut mixer = mixer();
        mixer.set_level(level);
        mixer.play(cue(Sound::Alarm, None), 0);
        f64::from(loudest(&mut mixer, 30)[0])
    });
    let quieter = |decibels: f64| loud * 10_f64.powf(-decibels / 20.0);
    assert_eq!((muted, odd), (0.0, loud));
    assert!((soft - quieter(18.0)).abs() < 1e-5, "{soft}");
    assert!((medium - quieter(8.0)).abs() < 1e-5, "{medium}");
}
