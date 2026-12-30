//! Свои схемы: запомнили, назвали, отправили другу и вставили обратно, удалили и показали всему миру.
use super::*;
use crate::{
    scene::{
        name::Name,
        party::tests::{Duo, Player},
    },
    App,
};
use mur_glitch_core::{
    chat::Mode,
    scheme::{
        blocks,
        mine::{Kept, MINE},
    },
};

/// Котик собрал первую схему тетради целиком: он в мастерской, и блоки там даром.
fn builder(device: Device) -> Scene {
    let mut scene = terrace();
    scene.world.clock.pace = mur_glitch_core::world::Pace::Workshop;
    if device == Device::Touch {
        let (screen, _) = screens()[2];
        scene.fit(screen.frame(), device);
    }
    scene.world.sower.nick = "Рыжик".into();
    scene.ask(Command::StartGhost(Draft::Page(0)));
    live(&mut scene, 0.3);
    scene.world.fulfil(Command::DropGhost);
    scene.choose(Action::Schemes);
    scene
}

fn code_of(scene: &mut Scene) -> String {
    match tap(scene, Key::Code) {
        Some(Wish::Share(code)) => code,
        wish => panic!("код уходит в буфер обмена, а не {wish:?}"),
    }
}

#[test]
fn a_built_scheme_is_remembered_named_and_sent_to_a_friend() {
    for device in [Device::Keys, Device::Touch] {
        let mut scene = builder(device);
        if device == Device::Touch {
            tap(&mut scene, Key::List);
        }
        tap(&mut scene, Key::Capture);
        assert_eq!(scene.scheme_page, Page::Own(0));
        let count = blocks(PAGES[0].parts.len());
        let said = format!("Запомнила: «Моя схема 1», {count}. Нажми на название — дай ей имя.");
        assert_eq!(told(&scene), said);
        let scheme = &scene.own_schemes[0];
        let items = |scheme: &Scheme| -> Vec<_> {
            let mut items: Vec<_> = scheme.parts.iter().map(|part| part.item).collect();
            items.sort_unstable_by_key(|item| item.0);
            items
        };
        assert_eq!(items(scheme), items(&PAGES[0].scheme()));
        assert_eq!(scheme.by, "Рыжик");
        check(&scene);

        // Имя пишут в окошке, и грубое слово в нём, как и в чате, не остаётся.
        tap(&mut scene, Key::Rename);
        assert!(scene.is_naming());
        let name = |scene: &mut Scene, words: &str| {
            let new = Name::new(words, ["", ""], Default::default());
            scene.schemes.as_mut().unwrap().name = Some(new);
        };
        name(&mut scene, " Дверь Рыжика ");
        scene.finish_scheme_name(true);
        assert!(!scene.is_naming());
        assert_eq!(scene.own_schemes[0].title, "Дверь Рыжика");
        assert_eq!(head(&sheet(&scene))[0].rows, ["Дверь Рыжика"]);
        name(&mut scene, "Другая");
        scene.finish_scheme_name(false);
        assert_eq!(scene.own_schemes[0].title, "Дверь Рыжика", "«как есть»");
        name(&mut scene, "Дебил");
        scene.finish_scheme_name(true);
        assert!(!scene.own_schemes[0].title.contains("ебил"));

        let code = code_of(&mut scene);
        assert!(told(&scene).starts_with("Код скопирован."));
        scene.shared(true);
        assert!(told(&scene).starts_with("Код скопирован."));
        scene.shared(false);
        assert_eq!(told(&scene), "Не скопировалось. Нажми ещё раз.");
        assert_eq!(
            Scheme::decode(&code).as_ref(),
            Ok(&scene.own_schemes[0]),
            "друг получит то же самое"
        );
    }
}

#[test]
fn far_from_blocks_there_is_nothing_to_remember() {
    let mut scene = desk();
    tap(&mut scene, Key::Capture);
    assert!(told(&scene).starts_with("Рядом нет блоков логики."));
    assert!(scene.own_schemes.is_empty() && scene.scheme_page == Page::Ready(0));
}

#[test]
fn a_friend_code_becomes_an_own_page_once() {
    let mut scene = desk();
    tap(&mut scene, Key::Page(Page::Ready(4)));
    let code = code_of(&mut scene);
    assert_eq!(tap(&mut scene, Key::Paste), Some(Wish::Paste));
    scene.paste(" \n");
    assert!(told(&scene).starts_with("Буфер обмена пуст."));
    scene.paste("привет");
    let why = "Схема не вставилась: это не код схемы — он начинается с «murschema1:».";
    assert_eq!(told(&scene), why);

    scene.paste(&format!("Лови: {code} — это дверь"));
    assert_eq!(scene.scheme_page, Page::Own(0));
    assert_eq!(scene.own_schemes, [PAGES[4].scheme()]);
    assert!(told(&scene).starts_with("Схема в тетради: "));
    scene.show_scheme(Page::Ready(0));
    scene.paste(&code);
    assert_eq!(told(&scene), "Такая схема уже есть — открыла её.");
    assert_eq!(
        (scene.scheme_page, scene.own_schemes.len()),
        (Page::Own(0), 1)
    );

    // Призрак своей схемы встаёт так же, как у готовой.
    tap(&mut scene, Key::Build);
    let ghost = scene.world.ghost_of(0).unwrap();
    assert_eq!(ghost.title, PAGES[4].title);
    scene.choose(Action::Schemes);

    // Удалили — открывается соседняя.
    tap(&mut scene, Key::Delete);
    assert_eq!(told(&scene), "Схема удалена.");
    assert!(scene.own_schemes.is_empty());
    assert_eq!(scene.scheme_page, Page::Ready(PAGES.len() - 1));

    for number in 0..MINE {
        let title = format!("Дверь {number}");
        let scheme = Scheme {
            title,
            ..PAGES[0].scheme()
        };
        let kept = mur_glitch_core::scheme::mine::put(&mut scene.own_schemes, scheme);
        assert_eq!(kept, Kept::New(number));
    }
    scene.paste(&code);
    assert!(told(&scene).starts_with("В тетради уже 40 своих схем"));
}

#[test]
fn every_answer_fits_the_foot_of_the_window_and_the_phone() {
    // Самые длинные ответы: дальше строка внизу окна обрезала бы слова.
    let long = Scheme {
        title: "Моя схема 99".into(),
        ..PAGES[0].scheme()
    };
    let words = [
        format!(
            "Запомнила: «{}», 64 блока. Нажми на название — дай ей имя.",
            long.title
        ),
        "Код скопирован. Отправь его другу: у него «+ Вставить схему по коду».".into(),
        "Буфер обмена пуст. Скопируй код схемы — он начинается с «murschema1:».".into(),
        "Схема не вставилась: в коде нет блоков, которые знает эта версия игры.".into(),
        "Схема в тетради: 64 блока. «Поставить схему» — и она встанет рядом целиком.".into(),
        "Новое имя записано. Его увидят и друг по коду, и мир по кнопке «В мир».".into(),
    ];
    for (screen, device) in screens() {
        for words in &words {
            assert_eq!(&text::cut(words, 86), words);
            if device == Device::Touch {
                let (Area(x, y, wide, tall), rows) =
                    layout::toast(screen.frame(), words, crate::tr::Lang::default());
                let across = rows.rows.iter().map(|row| text::width(row, 2)).max();
                assert!(across.unwrap() <= wide - 8 && rows.tall() <= tall - 6);
                assert!(x >= 0 && y > tall, "{screen:?}: {words}");
            }
        }
    }
}

#[test]
fn own_schemes_wait_in_the_profile_after_a_restart() {
    let dir = std::env::temp_dir().join(format!("mur-schemes-{}", std::process::id()));
    let mut app = App::open(&dir).unwrap();
    let mut scene = terrace();
    let named = |page: usize, title: &str| Scheme {
        title: title.into(),
        by: "Рыжик".into(),
        ..PAGES[page].scheme()
    };
    scene.own_schemes = vec![named(0, "Дверь «Ниточка»"), named(12, "Мелодия\\2")];
    let schemes = scene.own_schemes.clone();
    app.scene = Some(Box::new(scene));
    app.advance(17);
    assert_eq!(App::open(&dir).unwrap().profile.schemes, schemes);

    // Удалили последнюю — и на диске её больше нет.
    app.scene.as_mut().unwrap().own_schemes.clear();
    app.advance(17);
    assert!(App::open(&dir).unwrap().profile.schemes.is_empty());
    let _ = std::fs::remove_dir_all(&dir);
}

fn press(player: &mut Player, key: Key) {
    let (x, y) = area(player.scene(), key).middle();
    player.app.pointer(0, x, y, true);
    player.app.pointer(0, x, y, false);
}

#[test]
fn friends_see_the_world_book_and_its_words_only_where_chat_allows() {
    let mut duo = Duo::new("world-schemes");
    let named = |page: usize, title: &str| Scheme {
        title: title.into(),
        ..PAGES[page].scheme()
    };
    duo.host.scene().own_schemes = vec![named(0, "Замок Муры"), named(1, "Моя схема 2")];
    duo.guest.press(Action::Schemes);
    duo.host.press(Action::Schemes);
    for number in [0, 1] {
        duo.host.scene().show_scheme(Page::Own(number));
        press(&mut duo.host, Key::Share);
        duo.live(24);
    }
    let titles = |player: &mut Player| -> Vec<String> {
        let schemes = player.scene().world.schemes.iter();
        schemes.map(|scheme| scheme.title.clone()).collect()
    };
    assert_eq!(titles(&mut duo.host), ["Замок Муры", "Моя схема 2"]);
    assert_eq!(titles(&mut duo.guest), titles(&mut duo.host));

    let guest = duo.guest.scene();
    guest.show_scheme(Page::Shared(0));
    let words = |scene: &Scene| -> Vec<String> {
        let sheet = sheet(scene);
        let rows = head(&sheet).iter().map(|words| words.rows.join(" "));
        rows.collect()
    };
    assert_eq!(
        words(guest),
        ["Замок Муры", "Схема котика Мура — из тетради этого мира."]
    );

    // Старая схема ушла, а открытая страница осталась открытой.
    guest.show_scheme(Page::Shared(1));
    let kept = guest.world.schemes[1].clone();
    guest.world.schemes = vec![kept];
    guest.follow_scheme();
    assert_eq!(guest.scheme_page, Page::Shared(0));
    assert_eq!(words(guest)[0], "Моя схема 2");
    guest.world.schemes.clear();
    guest.follow_scheme();
    assert_eq!(guest.scheme_page, Page::Ready(PAGES.len() - 1));

    // Кому свой текст закрыт, тот видит слова тетради.
    guest.world.schemes = vec![named(0, "Замок Муры"), named(1, "Моя схема 2")];
    guest.chat = Mode::Phrases;
    let count = blocks(PAGES[0].parts.len());
    let shown = [Page::Shared(0), Page::Shared(1)].map(|page| guest.scheme_title(page));
    assert_eq!(shown, [format!("Схема на {count}"), "Моя схема 2".into()]);
    guest.show_scheme(Page::Shared(0));
    assert_eq!(words(guest)[0], format!("Схема на {count}"));
    assert_eq!(guest.shown_words("Замок Муры", 3), "Схема на 3 блока");
}
