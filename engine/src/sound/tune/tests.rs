use super::{band::Band, *};
use crate::{echo::song::SCALE, sound::mixer::STEP};
use alloc::collections::BTreeSet;

const DAY: Mood = Mood {
    beat: 0.72,
    is_minor: false,
    is_night: false,
};
const RATE: f64 = 44_100.0;

/// Семь имён, как у тех, кто живёт за озером: каждое начинается своим слогом.
fn names(count: usize) -> Vec<Name> {
    let name = |i: usize| {
        let second = SCALE[(3 * i + 1) % 7];
        let notes = [SCALE[i % 7], second, SCALE[i % 7]];
        Name::sung(&notes[..2 + i % 2]).unwrap()
    };
    (0..count).map(name).collect()
}

/// Все отсчёты песни и отзвук после неё.
fn heard(tune: &Tune) -> Vec<[f32; 2]> {
    let mut band = Band::new(RATE);
    band.play(tune.notes.clone());
    let steps = ((tune.long + 1.0) * RATE) as usize / STEP;
    let block = |_| {
        let mut out = [[0.0; 2]; STEP];
        band.mix(&mut out);
        out
    };
    (0..steps).flat_map(block).collect()
}

fn loudness(sound: &[[f32; 2]]) -> f64 {
    let power: f64 = sound.iter().flatten().map(|&it| f64::from(it * it)).sum();
    crate::math::sqrt(power / (2 * sound.len()) as f64)
}

/// Пока имён нет, мир молчит. С каждым именем музыки больше, а к седьмому играют все.
#[test]
fn every_name_adds_its_bar_and_a_quiet_layer() {
    assert_eq!(Tune::of(&[], DAY, 0), None);
    let mut before = 0;
    let voices = |count: usize| {
        let tune = Tune::of(&names(count), DAY, 0).unwrap();
        let sung: BTreeSet<usize> = tune.beats.iter().map(|beat| beat.name).collect();
        assert_eq!(sung.len(), count, "спели все имена");
        let voices = tune.notes.iter().map(|note| note.voice as usize);
        (voices.collect::<BTreeSet<_>>(), tune.notes.len(), tune.long)
    };
    for count in 1..=9 {
        let (_, notes, long) = voices(count);
        assert!(notes > before, "{count}: {notes} не больше {before}");
        assert!((8.0..90.0).contains(&long), "{count}: {long}");
        before = notes;
    }
    let who = [1, 2, 3, 4].map(|count| voices(count).0.len());
    assert_eq!(who, [1, 2, 3, 4], "колокольчик, подклад, бас и арфа");
}

/// Клавиша рояля, на которой звучит нота.
fn key(note: &Note) -> f64 {
    69.0 + 12.0 * (note.pitch / 440.0).log2()
}

/// Ноты этого голоса, что вступают вместе с этим слогом.
fn with_beat(tune: &Tune, beat: Beat, voice: Voice) -> impl Iterator<Item = &Note> {
    let now = beat.at - 0.05..beat.at + 0.05;
    let notes = tune.notes.iter();
    notes.filter(move |note| note.voice == voice && note.side == 0.0 && now.contains(&note.at))
}

/// Имя в песне узнают: слоги идут по порядку, и каждый звучит своей нотой ровно тогда, когда светится.
#[test]
fn a_name_sounds_in_the_tune_the_way_it_was_given() {
    let names = names(7);
    let tune = Tune::of(&names, DAY, 0).unwrap();
    for pair in tune.beats.windows(2) {
        let is_next = pair[1].name == pair[0].name && pair[1].syllable == pair[0].syllable + 1;
        assert!(pair[0].at < pair[1].at && (is_next || pair[1].syllable == 0));
    }
    for &beat in &tune.beats {
        let sung: Vec<&Note> = with_beat(&tune, beat, Voice::Bell).collect();
        assert_eq!(sung.len(), 1, "{beat:?}");
        let Name(steps) = &names[beat.name];
        let apart = (key(sung[0]) - SONG - SEMITONES[steps[beat.syllable].0]) % 12.0;
        assert!(apart.abs() < 1e-6, "{beat:?}: {apart}");
    }
    // Каждая следующая песня начинается со следующего имени.
    let first = |salt| Tune::of(&names, DAY, salt).unwrap().beats[0].name;
    assert_eq!([0, 1, 6, 7].map(first), [0, 1, 6, 0]);
}

/// Имён больше, чем влезает в круг: песня не длиннее, а поют в следующий раз тех, кто не успел.
#[test]
fn a_crowd_of_names_takes_turns() {
    let many: Vec<Name> = names(7).into_iter().cycle().take(16).collect();
    let sung = |salt| {
        let tune = Tune::of(&many, DAY, salt).unwrap();
        assert!(tune.long < 75.0, "{}", tune.long);
        tune.beats
            .iter()
            .map(|beat| beat.name)
            .collect::<BTreeSet<_>>()
    };
    assert_eq!((sung(0).len(), sung(5).contains(&15)), (11, true));
}

/// Какие бы имена ни дали, долгий аккорд не спорит с ними полутоном.
#[test]
fn the_long_chords_never_grate_against_a_name() {
    for number in 0..400 {
        let step = |i: usize| SCALE[(number / 7_usize.pow(i as u32 % 4) + i * i) % 7];
        let name = |i: usize| Name::sung(&[step(i), step(i + 1)]).unwrap();
        let names: Vec<Name> = (0..7).map(name).collect();
        let is_minor = number % 2 == 1;
        let tune = Tune::of(&names, Mood { is_minor, ..DAY }, number).unwrap();
        for pair in tune.beats.windows(2).filter(|pair| pair[0].syllable == 0) {
            let chord: Vec<f64> = with_beat(&tune, pair[0], Voice::Pad).map(key).collect();
            assert!(chord.len() >= 2, "{number}: от аккорда ничего не осталось");
            let sung = pair.iter().take_while(|beat| beat.name == pair[0].name);
            for sung in sung.flat_map(|&beat| with_beat(&tune, beat, Voice::Bell)) {
                let grates = chord
                    .iter()
                    .any(|&low| grate(key(sung).round(), low.round()));
                assert!(!grates, "{number}: {chord:?} и {}", key(sung));
            }
        }
    }
}

/// Песня тихая: рядом с ударом колокольчика её едва слышно, и ни одна нота не щёлкает и не хрипит.
#[test]
fn the_band_plays_softly_and_smoothly() {
    for (count, is_night) in [(1, false), (4, false), (7, false), (9, true)] {
        let tune = Tune::of(&names(count), Mood { is_night, ..DAY }, 0).unwrap();
        let sound = heard(&tune);
        let loud = loudness(&sound);
        let top = sound
            .iter()
            .flatten()
            .fold(0.0_f32, |top, it| top.max(it.abs()));
        assert!((0.01..0.04).contains(&loud), "{count}: {loud}");
        assert!(top < 0.25, "{count}: {top}");
        let jump = sound.windows(2).map(|pair| (pair[1][0] - pair[0][0]).abs());
        assert!(jump.fold(0.0, f32::max) < 0.035, "{count}: щёлкает");
        let tail = &sound[sound.len() - STEP..];
        assert!(loudness(tail) < 1e-3, "{count}: песня не кончилась");
    }
}

/// Перед стуком снизу песня смолкает меньше чем за секунду, перед фанфарами — отступает и возвращается.
#[test]
fn the_song_gives_way() {
    let tune = Tune::of(&names(7), DAY, 0).unwrap();
    let mut band = Band::new(RATE);
    let hear = |band: &mut Band, seconds: f64| {
        let blocks = (seconds * RATE) as usize / STEP;
        let sound = (0..blocks).flat_map(|_| {
            let mut out = [[0.0; 2]; STEP];
            band.mix(&mut out);
            out
        });
        loudness(&sound.collect::<Vec<_>>())
    };
    assert_eq!(hear(&mut band, 0.5), 0.0, "ещё ничего не начинали");
    band.play(tune.notes.clone());
    hear(&mut band, 20.0);
    let usual = hear(&mut band, 4.0);
    band.yield_for(3.0);
    hear(&mut band, 0.5);
    let under = hear(&mut band, 2.0);
    assert!(under < 0.45 * usual, "{under} и {usual}");
    hear(&mut band, 3.0);
    assert!(hear(&mut band, 4.0) > 0.6 * usual);
    band.hush();
    hear(&mut band, 1.0);
    assert_eq!(hear(&mut band, 0.5), 0.0);
    // И новую песню после этого слышно с начала.
    band.play(tune.notes);
    assert!(hear(&mut band, 6.0) > 0.1 * usual);
}

/// Три ноты истории: две одинаковые зовут, третья выше и дольше. Слышно их не хуже песни, а потом снова тихо.
#[test]
fn the_story_knocks_with_three_notes() {
    for mood in [
        DAY,
        Mood {
            is_minor: true,
            ..DAY
        },
    ] {
        let notes = motif(mood);
        assert!(notes.windows(2).all(|pair| pair[0].at <= pair[1].at));
        let [first, second, third] = [0, 1, 2].map(|i| (notes[i].at, key(&notes[i]).round()));
        assert!(first.1 == second.1 && third.1 == first.1 + 5.0);
        assert_eq!([first.0, second.0, third.0], [0.0, KNOCK, 2.0 * KNOCK]);
        let knock = Tune {
            notes,
            beats: Vec::new(),
            long: 6.0,
        };
        let sound = heard(&knock);
        let (start, end) = sound.split_at(3 * RATE as usize);
        let song = Tune::of(&names(7), mood, 0).unwrap();
        let usual = loudness(&heard(&song));
        assert!(
            (0.7 * usual..2.0 * usual).contains(&loudness(start)),
            "{} рядом с {usual}",
            loudness(start)
        );
        assert!(loudness(&end[end.len() - RATE as usize..]) < 0.05 * usual);
    }
}

/// Имя, которое дали не слогами, поют по гласным: на такт — два слога или три, и ни один не потерялся.
#[test]
fn a_usual_name_takes_as_many_bars_as_it_needs() {
    let sung = |name: &str| -> Vec<usize> {
        let bars = Name::called(name);
        let whole: Vec<u8> = bars.iter().flat_map(Name::voices).collect();
        let notes = crate::knock::name_notes(name);
        match notes[..] {
            [only] => assert_eq!(whole, [only; 2], "{name}"),
            _ => assert_eq!(whole, notes, "{name}"),
        }
        let eighths = |bar: &Name| bar.steps().iter().map(|&(_, long)| long).sum::<u8>();
        assert!(bars.iter().all(|bar| eighths(bar) == BAR), "{name}");
        bars.iter().map(|bar| bar.steps().len()).collect()
    };
    assert_eq!(sung("Мурград"), [2]);
    assert_eq!(sung("Космосклон"), [3]);
    assert_eq!(sung("Заводной двор"), [2, 2]);
    assert_eq!(sung("Резиновый лес"), [3, 2]);
    assert_eq!(sung("Поляна Попрыгуна"), [3, 2, 2]);
    assert_eq!(sung("Кот"), [2]);
    assert_eq!(sung("KUKOREKEN"), [2, 2]);
    assert_eq!(sung("Мрр 7"), [2]);
}
