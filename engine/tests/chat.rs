//! Чат без Godot: что из сообщения уберёт фильтр и что решит о нём мир.
use mur_glitch_core::{
    chat::{clean, is_name, purr, Line, Mode, Words, LONGEST, PHRASES},
    skills::Skills,
    terrain::Biome,
    world::{Command, GameWorld, Guest, Input, Outcome, Player, Sower},
};

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};

/// Мир, в котором играют Мура, хозяйка, и её друг Пушок.
fn meeting(chat: Mode) -> GameWorld {
    let mut world = GameWorld::new(31337, Biome::Meadow, PLAYER);
    world.open_to_friends(chat);
    world.sower.nick = "Мура".into();
    world.join(Guest {
        uid: 5,
        player: PLAYER,
        purse: Default::default(),
        book: Default::default(),
        album: Default::default(),
        laurels: Default::default(),
        sower: Sower {
            nick: "Пушок".into(),
            ..Sower::default()
        },
        look: None,
        sewn: Default::default(),
        word: None,
        greets: Default::default(),
    });
    world
}

fn say(world: &mut GameWorld, who: usize, words: Words) -> (Option<String>, Vec<String>) {
    world.pass_turn(who);
    let outcome = world.fulfil(Command::Say(words));
    let notes = std::mem::take(&mut world.said);
    world.share_turn();
    match outcome {
        Outcome::Heard(heard) => (heard, notes),
        other => panic!("{other:?}"),
    }
}

fn text(line: &str) -> Words {
    Words::Text(Line::new(line))
}

fn wait(world: &mut GameWorld, seconds: u32) {
    for _ in 0..seconds * 60 {
        world.play_turn(&[Input::default(); 2]);
    }
}

#[test]
fn a_rude_word_becomes_a_purr_and_the_rest_stays() {
    let clean = |line| clean(line, LONGEST);
    assert_eq!(
        clean("ну ты и дебил, иди сюда").text,
        "ну ты и фыр, иди сюда"
    );
    for line in [
        "сабля и рубль",
        "не психуй",
        "дай 10 угля",
        "ты откуда пришёл",
    ] {
        assert_eq!((clean(line).text.as_str(), clean(line).hits), (line, 0));
    }
    for line in ["су\u{200b}ка", "С У К А", "cyka", "п!зда", "fück"] {
        assert_eq!(clean(line).hits, 1, "{line}");
    }
    for line in [
        "8 916 123 45 67",
        "сколько тебе лет?",
        "vk.com/id1",
        "пиши в тг",
    ] {
        assert!(clean(line).is_private, "{line}");
    }
    assert_eq!(
        purr("Уходи, с тобой НИКТО не играет!"),
        "мур мрр фыр мяф мяу мур!"
    );
    assert!(is_name("Себастьян") && !is_name("Су_ка") && !is_name("89161234567"));
}

#[test]
fn friends_hear_words_but_not_bad_ones() {
    let mut world = meeting(Mode::Text);
    let (heard, notes) = say(&mut world, 1, Words::Phrase(0));
    assert_eq!((heard.as_deref(), notes.len()), (Some(PHRASES[0]), 0));
    let (heard, notes) = say(&mut world, 1, text("ты дебил"));
    assert_eq!(heard.as_deref(), Some("ты фыр"));
    assert!(notes[0].starts_with("Грубые слова"));
    // Замечание слышит только тот, кто сказал.
    assert!(world.said.is_empty());

    // Три подряд — и надо подождать, а повторить то же самое можно ещё позже.
    assert_eq!(say(&mut world, 1, text("а")).0.as_deref(), Some("а"));
    let (heard, notes) = say(&mut world, 1, text("б"));
    assert!(heard.is_none() && notes[0].starts_with("Не так быстро"));
    assert_eq!(say(&mut world, 0, text("б")).0.as_deref(), Some("б"));
    wait(&mut world, 3);
    let (heard, notes) = say(&mut world, 1, text("а"));
    assert!(heard.is_none() && notes[0].starts_with("Это уже было"));

    // Кто ругается, того пять минут слышно мурчанием, и вошедший гость помнит это так же.
    for line in ["дебил", "идиот", "урод"] {
        wait(&mut world, 3);
        say(&mut world, 1, text(line));
    }
    wait(&mut world, 3);
    let mut copy = GameWorld::from_snapshot(&world.snapshot()).unwrap();
    for world in [&mut world, &mut copy] {
        let (heard, notes) = say(world, 1, text("привет всем"));
        assert_eq!(heard.as_deref(), Some("мур мрр"));
        assert!(notes[0].contains("мурчанием"));
        wait(world, 3);
        assert_eq!(
            say(world, 1, Words::Phrase(5)).0.as_deref(),
            Some("Иди сюда!")
        );
    }
    assert_eq!(world.digest(), copy.digest());
}

#[test]
fn the_host_decides_how_to_talk_and_alone_there_is_no_chat() {
    let mut world = meeting(Mode::Phrases);
    let (heard, notes) = say(&mut world, 1, text("привет"));
    assert!(heard.is_none() && notes[0].contains("готовыми фразами"));
    assert!(say(&mut world, 1, Words::Phrase(6)).0.is_some());
    assert!(say(&mut world, 1, Words::Phrase(99)).0.is_none());
    world.close_to_friends();
    assert_eq!(world.chat_mode(), Mode::Off);
    let (heard, notes) = say(&mut world, 0, Words::Phrase(6));
    assert!(heard.is_none() && notes.is_empty());
}
