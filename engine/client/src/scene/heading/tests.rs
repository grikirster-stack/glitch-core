//! Заглавие истории глазами игрока: когда встаёт, чего ждёт и что на нём написано.
use super::*;
use crate::{
    scene::{knock::tests::starry_yard, tests::language::is_russian, Order, Trip},
    screen::Device,
    text::{clashes, labels},
    tr::Lang,
    worlds,
};
use mur_glitch_core::{
    afar::tales::TALES,
    echo::song::{compose, Shape, SCALE},
    terrain::Biome,
    world::{GameWorld, KnockStage},
    yard,
};

const LANGUAGES: [&str; 6] = ["ru", "en", "es", "pt", "id", "tr"];
const DUSK: f64 = 0.66;
const DAY: f64 = 0.4;

fn all() -> Vec<Heading> {
    use Heading::*;
    let tales = (0..TALES.len()).map(Tale);
    let parts = [
        Knock, Paw, Voices, Song, Letters, Answer, RollCall, Meeting, Reply, Stars,
    ];
    parts.into_iter().chain(tales).collect()
}

/// Новый мир, и котик стоит у колокольчика двора.
fn yard_at(time: f64, name: &str, home: Device) -> Trip {
    let mut trip = Trip::new(name, home);
    let player = worlds::player(&trip.app.profile, home);
    let mut world = GameWorld::new(31337, Biome::Meadow, player);
    let bell = yard::bell_center(world.land.camp);
    world.hero.teleport(bell.offset(0., -3.));
    world.clock.time = time;
    trip.app.start_world(world, None);
    trip
}

fn shown(trip: &mut Trip) -> Option<Heading> {
    trip.scene()
        .heading
        .shown
        .as_ref()
        .map(|shown| shown.heading)
}

/// Ждать заглавия не дольше стольких секунд. Ответ — сколько ждали.
fn wait(trip: &mut Trip, heading: Heading, seconds: u32) -> f64 {
    for step in 0..seconds * 10 {
        if shown(trip) == Some(heading) {
            return f64::from(step) / 10.;
        }
        trip.live(0.1);
    }
    panic!("{heading:?} не встало за {seconds} с");
}

/// Поставить заглавие сразу и дожить до его середины.
fn stand(trip: &mut Trip, heading: Heading) {
    assert!(
        trip.scene().show_heading(heading, LASTS / 2.),
        "{heading:?}"
    );
}

/// Слова кадра и то, чем они мешают друг другу.
fn read(trip: &mut Trip) -> (Vec<String>, Vec<String>) {
    let size = trip.app.frame.size;
    let mut dots = vec![0; (size.0 * size.1) as usize];
    let start = dots.as_ptr() as usize;
    let labels = labels(|| trip.app.render(&mut dots));
    let wrong = clashes(&labels, start, size);
    let words = labels.into_iter().map(|label| label.words);
    (words.filter(|words| !words.is_empty()).collect(), wrong)
}

/// Первый вечер: снизу постучали, и когда отзвучало, на экране встаёт «Кто стучит?». Второй раз оно не встанет.
#[test]
fn the_first_knock_opens_the_story() {
    for home in [Device::Keys, Device::Touch] {
        let mut trip = yard_at(DUSK, &format!("heading-knock-{home:?}"), home);
        let waited = wait(&mut trip, Heading::Knock, 15);
        assert!(waited > 2., "сперва слушают стук: {waited}");
        assert_eq!(trip.scene().world.knock.stage, KnockStage::Called);
        trip.live(SPELLS + 1.);
        let (words, _) = read(&mut trip);
        for line in ["Кто стучит?", "Тук, тук, ту-у-ук… Там, внизу, кто-то есть"]
        {
            assert!(words.iter().any(|words| words == line), "{words:?}");
        }
        trip.live(LASTS);
        assert_eq!(shown(&mut trip), None);
        for _ in 0..40 {
            trip.live(1.);
            assert_eq!(shown(&mut trip), None);
        }
    }
}

/// Открыли игру, где история уже идёт: что было, игрок видел. А новое имя за озером — новая часть.
#[test]
fn an_old_game_starts_without_headings() {
    let mut trip = starry_yard("heading-old", Device::Keys, 3, None);
    trip.scene().world.clock.time = DAY;
    for _ in 0..30 {
        trip.live(1.);
        assert_eq!(shown(&mut trip), None);
    }
    let mut trip = yard_at(DAY, "heading-name", Device::Keys);
    trip.live(3.);
    let song = &mut trip.scene().world.echo.song;
    (song.awake, song.fallen) = (true, true);
    (song.color, song.beats) = (SCALE[0], 2);
    wait(&mut trip, Heading::Voices, 30);
    // Семь имён — и часть позади: об этом своё заглавие, с галочкой.
    let song = &mut trip.scene().world.echo.song;
    for i in 1..7 {
        song.remember(Shape::ALL[i]);
        song.learn(Shape::ALL[i], SCALE[i], &compose(SCALE[i], SCALE[0], 2));
    }
    wait(&mut trip, Heading::Song, 30);
    trip.live(SPELLS + 0.5);
    let (words, _) = read(&mut trip);
    assert!(words.contains(&"Голоса за озером ✓".into()), "{words:?}");
}

/// Открыто окно — заглавие ждёт, и время его не идёт.
#[test]
fn it_waits_until_the_screen_is_free() {
    let mut trip = yard_at(DUSK, "heading-wait", Device::Keys);
    trip.live(2.);
    trip.scene().open_journal();
    trip.live(20.);
    assert!(shown(&mut trip).is_none());
    trip.scene().close_window();
    wait(&mut trip, Heading::Knock, 15);
    trip.live(1.);
    let time = |trip: &mut Trip| trip.scene().heading.shown.as_ref().unwrap().time;
    let before = time(&mut trip);
    trip.scene().open_journal();
    trip.live(20.);
    assert_eq!(trip.scene().heading_area(), None);
    trip.scene().close_window();
    assert_eq!(time(&mut trip), before);
}

/// Заглавие встаёт под три ноты. Музыку выключили — встаёт молча.
#[test]
fn three_notes_sound_with_it() {
    for is_on in [true, false] {
        let mut trip = yard_at(DUSK, &format!("heading-notes-{is_on}"), Device::Keys);
        trip.live(0.5);
        let scene = trip.scene();
        scene.music.knock();
        let orders = scene.step_music(0.05, is_on);
        let notes = orders.iter().filter_map(|order| match order {
            Order::Sing(notes) => Some(notes.len()),
            Order::Yield(_) => None,
        });
        assert_eq!(notes.sum::<usize>() > 5, is_on, "{orders:?}");
    }
}

/// Просили читать вслух — заглавие прочтут.
#[test]
fn it_is_read_aloud() {
    let mut trip = yard_at(DUSK, "heading-aloud", Device::Keys);
    trip.read_aloud();
    wait(&mut trip, Heading::Knock, 15);
    let heard: Vec<_> = (0..12)
        .flat_map(|_| {
            trip.live(1.);
            trip.listen()
        })
        .map(|speech| speech.text)
        .collect();
    let has = heard
        .iter()
        .any(|line| line.starts_with("Кто стучит? Тук, тук"));
    assert!(has, "{heard:?}");
}

/// Каждое заглавие помещается на экране, не ложится на плашки и кнопки и говорит на языке игрока.
#[test]
fn every_heading_fits_and_speaks_every_language() {
    for home in [Device::Keys, Device::Touch] {
        for code in LANGUAGES {
            let mut trip = yard_at(DAY, &format!("heading-{code}-{home:?}"), home);
            trip.app.profile.language = code.into();
            trip.scene().lang = Lang::from_code(code);
            trip.live(1.);
            for heading in all() {
                stand(&mut trip, heading);
                let (words, wrong) = read(&mut trip);
                assert!(wrong.is_empty(), "{code} {home:?} {heading:?}: {wrong:?}");
                let [name, line] = trip.scene().heading_words(heading);
                assert!(words.contains(&name) && words.contains(&line), "{words:?}");
                let is_strange = code != "ru" && (is_russian(&name) || is_russian(&line));
                assert!(!is_strange, "{code} {heading:?}: {name}, {line}");
                // И имя, и строка — крупно: их читают и те, кто ещё только учится.
                let shown = trip.scene().heading.shown.take().unwrap();
                let (big, small) = shown.plan.sizes;
                assert!(big >= 2 && small == 2, "{code} {home:?}: {line}");
            }
        }
    }
}

/// «Меньше глитча»: имя не бежит по буквам, картинка не падает.
#[test]
fn a_calm_screen_shows_it_at_once() {
    let mut trip = yard_at(DAY, "heading-calm", Device::Keys);
    trip.live(1.);
    assert!(trip.scene().show_heading(Heading::Paw, 0.1));
    let name = "Кто там, в озере?".to_owned();
    assert!(!read(&mut trip).0.contains(&name));
    trip.scene().less_glitch = true;
    assert!(read(&mut trip).0.contains(&name));
}

/// Заглавия для глаз: `MUR_FRAMES=папка cargo test frames_of_headings -- --ignored`.
#[test]
#[ignore = "пишет кадры на диск для глаз человека"]
fn frames_of_headings() {
    let folder = std::path::PathBuf::from(std::env::var("MUR_FRAMES").expect("MUR_FRAMES"));
    std::fs::create_dir_all(&folder).unwrap();
    for (home, name) in [(Device::Touch, "phone"), (Device::Keys, "desk")] {
        for code in LANGUAGES {
            let mut trip = starry_yard(&format!("heading-frames-{code}-{name}"), home, 3, None);
            trip.scene().world.clock.time = DAY;
            trip.app.profile.language = code.into();
            trip.scene().lang = Lang::from_code(code);
            trip.live(1.);
            for (i, heading) in all().into_iter().enumerate() {
                stand(&mut trip, heading);
                let (wide, tall) = trip.app.frame.size;
                let mut dots = vec![0u32; (wide * tall) as usize];
                trip.app.render(&mut dots);
                let bytes: Vec<u8> = dots.iter().flat_map(|dot| dot.to_le_bytes()).collect();
                let file = format!("{name}-{code}-{i:02}-{wide}x{tall}.bgra");
                std::fs::write(folder.join(file), bytes).unwrap();
            }
        }
    }
}
