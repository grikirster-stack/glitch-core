//! Слово, которое дома повторил хор, котик приносит с собой в гости (engine/src/world/word.rs).
use super::{hop::found, *};
use crate::{screen::Screen, tr::Lang, worlds};
use mur_glitch_core::{
    afar::Name,
    catalog::balance::DUSK_START,
    chat::Mode,
    echo::{
        lumin::words,
        song::{Shape, Song, SCALE},
    },
    world::{Guest, KeeperPart, SkyWord, STEP},
};

const FOREST: &str = include_str!("../../../../../../worlds/rubber_forest.json");
const MURGRAD: &str = include_str!("../../../../../../worlds/murgrad.json");
const SPACE: &str = include_str!("../../../../../../worlds/kosmosklon.json");

fn word(steps: [u8; 3]) -> Name {
    Name::new(steps).unwrap()
}

/// Своя роща, где имена есть у всех мест, и слово, которое там спели последним.
fn grove(word: Name) -> Song {
    let mut song = Song::default();
    (song.color, song.beats) = (SCALE[0], 2);
    (song.awake, song.fallen) = (true, true);
    for (i, shape) in Shape::ALL.into_iter().enumerate().take(7).skip(1) {
        song.remember(shape);
        assert!(song.learn(shape, SCALE[i], &[SCALE[i], SCALE[0], SCALE[i]]));
    }
    song.said.spread(word, 3);
    song
}

/// Пушок дома уже пел с хором. Он в гостях у Муры, темнеет — и его слово видят оба, а открытка ложится только к нему.
#[test]
fn a_word_sung_at_home_lights_up_at_a_friends_place() {
    let own = word([0, 1, 3]);
    let mut duo = Duo::with_guest("word", |host, guest| {
        guest.app.profile.grove = grove(own);
        guest.app.profile.grove_home = true;
        host.open_yard(|world| world.clock.time = DUSK_START - 0.004);
    });
    // Новость живёт в ленте недолго: запоминаем всё, что в ней было.
    let mut heard: [Vec<String>; 2] = Default::default();
    for _ in 0..50 {
        duo.live(30);
        for (player, heard) in [&mut duo.host, &mut duo.guest].into_iter().zip(&mut heard) {
            let notes = player.scene().notes.notes().iter();
            heard.extend(notes.map(|note| note.original().to_owned()));
        }
    }
    // Себя Пушок узнаёт и так, а Муре картинку подписали.
    for (player, nick) in [(&mut duo.host, "Пушок"), (&mut duo.guest, "")] {
        let lit = SkyWord {
            word: own,
            drawn: 1.,
            nick: nick.into(),
        };
        assert_eq!(player.scene().world.sky_words(), [lit]);
    }
    let [host, guest] = heard;
    assert!(guest.contains(&words::arrived(own)), "{guest:?}");
    assert!(host.contains(&words::brought("Пушок", own)), "{host:?}");
    assert!(!host.contains(&words::arrived(own)));
    let pages = |player: &mut Player| {
        let mut album = player.app.album.borrow_mut();
        let pages = (0..album.count()).map(|page| album.snap(page).unwrap().words.clone());
        pages.collect::<Vec<_>>()
    };
    let caption = "Моё слово долетело и сюда: «Лу-на-ра»";
    assert!(pages(&mut duo.guest).contains(&caption.to_owned()));
    assert!(!pages(&mut duo.host).contains(&caption.to_owned()));
    assert_eq!(duo.repairs(), 0, "миры у обоих одинаковые до бита");
}

/// Рощу друга котик помнит, пока своей нет, а слово при этом не его.
#[test]
fn a_word_is_brought_only_from_the_own_grove() {
    let mut cat = Player::new("word-own", "Мура");
    assert_eq!(cat.app.me().word, None);
    cat.app.profile.grove = grove(word([2, 2, 2]));
    assert_eq!(cat.app.me().word, None, "это роща друга");
    cat.app.profile.grove_home = true;
    assert_eq!(cat.app.me().word, Some(word([2, 2, 2])));
}

#[test]
fn a_word_from_afar_speaks_every_language() {
    let word = word([4, 6, 0]);
    let name = word.title();
    let keepsakes = (0..7).map(|step| words::arrived(Name::new([4, 6, step]).unwrap()));
    let mut lines: Vec<String> = keepsakes.collect();
    lines.push(words::brought("Mia", word));
    lines.push(words::left(&["Mia", "Leo", "Zoe"]));
    lines.push(format!("Моё слово долетело и сюда: «{name}»"));
    lines.push(format!("В небе загорелось слово «{name}»"));
    lines.push(format!("В небе загорелось слово «{name}» — Mia"));
    let is_russian = |line: &str| line.chars().any(|ch| matches!(ch, 'А'..='я' | 'Ё' | 'ё'));
    for code in ["en", "es", "pt", "id", "tr"] {
        let lang = Lang::from_code(code);
        for line in &lines {
            let shown = lang.shown(line).into_owned();
            assert!(!is_russian(&shown), "{code}: {line} → {shown}");
        }
        // Сосед мира ставит слово в строку сам: слоги там тоже на языке игрока.
        let world = found(MURGRAD, "Мурград");
        let asks = KeeperPart::Word.words(world.charter().unwrap()).to_owned();
        assert!(!is_russian(lang.text(&asks)) && lang.text(&asks).contains("{thing}"));
        assert!(!is_russian(&lang.song(&name).unwrap()), "{code}");
    }
}

/// Кадры для глаз человека: `MUR_FRAMES=папка cargo test word_frames -- --ignored`.
#[test]
#[ignore = "пишет кадры на диск для глаз человека"]
fn word_frames() {
    let folder = std::path::PathBuf::from(std::env::var("MUR_FRAMES").expect("MUR_FRAMES"));
    std::fs::create_dir_all(&folder).unwrap();
    let own = word([0, 1, 3]);
    let guests = [
        ("Пушок", [5, 2, 6]),
        ("Рыжик", [3, 3, 0]),
        ("Дымка", [4, 6, 2]),
        ("Клёпа", [1, 1, 1]),
    ];
    for (title, text, size) in [
        ("forest", FOREST, (1280, 720)),
        ("murgrad", MURGRAD, (1600, 720)),
        ("space", SPACE, (1280, 720)),
    ] {
        // Вчера здесь пели четверо и ушли: сегодня их слова загорятся сами.
        let mut world = found(text, title);
        world.open_to_guests(Mode::Text);
        let sower = Player::new("word-frames-sower", "Пушок");
        for (uid, (nick, steps)) in (71..).zip(guests) {
            let mut sower = worlds::sower(&sower.app.profile);
            sower.nick = nick.into();
            world.join(Guest {
                uid,
                sower,
                word: Name::new(steps),
                ..world.guest()
            });
        }
        world.clock.time = DUSK_START + 0.004;
        for _ in 0..(40. / STEP) as usize {
            world.play_turn(&[]);
        }
        for uid in 71..75 {
            world.part(uid);
        }
        (world.clock.day, world.clock.time) = (world.clock.day + 1, 0.3);
        world.play_turn(&[]);
        world.explored.fill(1);
        world.clock.time = DUSK_START + 0.004;
        // У кого есть слово, у того и роща большая: в гостях она видна у края неба.
        let name = format!("word-frames-{title}");
        let mut served = Served::in_world(&name, world, &["Мура"], |cat| {
            cat.app.fit(Screen {
                size,
                ..Screen::default()
            });
            cat.app.profile.grove = grove(own);
            cat.app.profile.grove_home = true;
        });
        let mut lived = 0;
        for second in [6, 12, 20, 40] {
            served.live((second - lived) * 60);
            lived = second;
            let app = &mut served.cats[0].app;
            let (wide, tall) = app.frame.size;
            let mut pixels = vec![0u32; (wide * tall) as usize];
            app.render(&mut pixels);
            let bytes: Vec<u8> = pixels.iter().flat_map(|dot| dot.to_le_bytes()).collect();
            let file = format!("{title}-{second:02}-{wide}x{tall}.bgra");
            std::fs::write(folder.join(file), bytes).unwrap();
        }
        assert_eq!(served.cats[0].scene().world.sky_words().len(), 5);
    }
}
