//! Мир уходит другу целым и без чужих котиков, а удаляется только со второго раза и вместе с копиями.
use super::*;
use crate::{scene::Trip, tr::Lang};
use mur_glitch_core::{
    afar::Name,
    godot::{Dictionary, Variant},
    legacy_save::LegacySave,
    world::{save, GameWorld},
};

/// Кнопки главного меню.
const FREE: (i32, i32) = (384, 268);
const CHOOSE: (i32, i32) = (567, 300);

fn middle([x, y, w, h]: Area) -> (i32, i32) {
    (x + w / 2, y + h / 2)
}

/// Игра, где сохранён один мир, а «Выбрать мир» открыт на нём.
fn atlas(name: &str, device: Device) -> Trip {
    let mut trip = Trip::new(&format!("parcel-{name}"), device);
    trip.tap(FREE);
    trip.app.save_world();
    trip.app.leave();
    trip.tap(CHOOSE);
    assert!(trip.app.offers_parcel());
    trip
}

fn files(trip: &Trip) -> usize {
    worlds::list(&trip.app.worlds, None).len()
}

#[test]
fn a_friend_gets_the_same_world_under_a_clear_name() {
    for device in [Device::Keys, Device::Touch] {
        let mut trip = atlas(&format!("send-{device:?}"), device);
        trip.tap(middle(OPEN));
        trip.tap(middle(SEND));
        let path = trip.app.asks_parcel().expect("посылка собрана");
        assert_eq!(trip.app.asks_parcel(), None);
        assert_eq!(path.file_name().unwrap(), "Мурград, день 1.mgw");
        trip.app.parcel_sent(true);
        let sent = fs::read(&path).unwrap();
        trip.app.receive(&sent, "Мурград, день 1.mgw");
        assert_eq!(files(&trip), 2, "у друга это новый мир");
        let Some(Page::Own(own)) = &trip.app.page else {
            panic!("принятый мир на экране")
        };
        assert_eq!((own.name.as_str(), own.day), ("Мурград, день 1", 1));
    }
}

/// Мир, который сохранили в гостях у звезды, зовётся её именем, пока у него нет своего.
#[test]
fn a_world_left_on_a_star_is_called_after_it() {
    let mut trip = atlas("star", Device::Keys);
    let path = trip.app.own[0].clone();
    let mut tree = save::decode(&fs::read(&path).unwrap()).unwrap().data;
    let mut pal = Variant::Nil;
    pal.set("name", 250_i64);
    tree.get_mut("game").unwrap().set("pal", pal);
    let mut label = |trip: &mut Trip, tree: &Variant, language: &str| {
        fs::write(&path, save::encode(tree)).unwrap();
        trip.app.profile.language = language.into();
        trip.app.page = Some(trip.app.own_page(0));
        trip.app.open_parcel();
        trip.app.parcel.take().unwrap().label
    };
    let star = Name::numbered(250).unwrap().title();
    let russian = label(&mut trip, &tree, "ru");
    assert_eq!(russian, format!("Звезда «{star}», день 1"));
    let english = label(&mut trip, &tree, "en");
    let song = Lang::from_code("en").song(&star).unwrap();
    assert_eq!(english, format!("Star “{song}”, day 1"));
    // Название, которое дал игрок, не переводят и на имя звезды не меняют.
    tree.set("title", "Звезда");
    let own = label(&mut trip, &tree, "en");
    assert_eq!(own, "Звезда, day 1");
}

#[test]
fn friends_who_played_here_stay_out_of_the_parcel() {
    let trip = atlas("guests", Device::Keys);
    let player = worlds::player(&trip.app.profile, Device::Keys);
    let dictionary =
        |key: Variant, value: Variant| Variant::Dictionary(Dictionary(vec![(key, value)]));
    let mut tree = save::decode(&fs::read(&trip.app.own[0]).unwrap())
        .unwrap()
        .data;
    let friend = dictionary("nick".into(), "Пушок".into());
    tree.set("players", dictionary(77.into(), friend));
    // Друзья были и в краю, откуда улетел котолёт.
    let park = save::encode(&tree);
    tree.set("parks", dictionary("snow".into(), park.into()));
    let world = GameWorld::open(LegacySave { data: tree }, player).unwrap();
    let before = world.save();
    assert!(before.get("players").is_some());

    let sent = parcel::pack(&trip.app.worlds, &world, "Дом: у друга?").unwrap();
    assert_eq!(sent.file_name().unwrap(), "Дом_ у друга_.mgw");
    let copy = save::decode(&fs::read(sent).unwrap()).unwrap().data;
    assert_eq!(copy.get("players"), None);
    assert_eq!(copy.get("machines"), before.get("machines"));
    let park = copy.get("parks").unwrap().get("snow").unwrap();
    let park = save::decode(park.as_bytes().unwrap()).unwrap().data;
    assert_eq!(park.get("players"), None);
    assert_eq!(park.get("seed"), copy.get("seed"));
}

#[test]
fn a_world_is_deleted_only_when_asked_twice_and_takes_its_copies_along() {
    let mut trip = atlas("remove", Device::Touch);
    let path = trip.app.own[0].clone();
    let bytes = fs::read(&path).unwrap();
    worlds::history::entry(&trip.app.worlds, &path, 1, &bytes).unwrap();
    trip.app.toggle_favorite();
    let copies = trip
        .app
        .worlds
        .join("history")
        .join(path.file_name().unwrap());
    assert!(copies.is_dir());
    trip.tap(middle(OPEN));
    // Двойное нажатие по одному месту мир не стирает.
    trip.tap(middle(REMOVE));
    trip.tap(middle(REMOVE));
    assert!(path.exists() && trip.app.parcel.as_ref().is_some_and(|card| !card.armed));
    trip.tap(middle(REMOVE));
    trip.tap(middle(SURE));
    assert!(!path.exists() && !copies.exists());
    assert!(trip.app.parcel.is_none());
    assert!(
        matches!(trip.app.page, Some(Page::New(..))),
        "миров не осталось"
    );
    assert!(!worlds::Favorites::read(&trip.app.worlds, None).has(&path));
}

#[test]
fn another_window_saves_the_world_from_being_deleted() {
    let mut trip = atlas("window", Device::Keys);
    let path = trip.app.own[0].clone();
    trip.app.key(Action::Rocket, true);
    trip.app.key(Action::Take, true);
    trip.app.key(Action::Take, false);
    // Пока игрок думал, другое окно записало мир ещё раз.
    let bytes = fs::read(&path).unwrap();
    let mut world = save::decode(&bytes).unwrap().data;
    world.set("title", "Новее");
    fs::write(&path, save::encode(&world)).unwrap();
    trip.app.key(Action::Take, true);
    assert!(path.exists());
    let notice = trip.app.parcel.as_ref().and_then(|card| card.notice);
    assert_eq!(notice, Some("Мир не удалился. Открой его заново"));
}

#[test]
fn a_broken_world_can_only_be_deleted_and_a_godot_one_only_sent() {
    let mut trip = atlas("broken", Device::Keys);
    let path = trip.app.own[0].clone();
    fs::write(&path, b"MGRW?").unwrap();
    trip.app.find_worlds();
    trip.app.page = Some(trip.app.own_page(0));
    trip.app.key(Action::Rocket, true);
    trip.app.key(Action::Enter, true);
    assert_eq!(trip.app.asks_parcel(), None);
    let card = trip.app.parcel.as_ref().unwrap();
    assert!(!card.can_send && card.can_remove);
    trip.app.key(Action::Take, true);
    trip.app.key(Action::Take, false);
    trip.app.key(Action::Take, true);
    assert!(!path.exists());

    let mut trip = atlas("godot", Device::Keys);
    let godot = trip.folder.join("godot");
    let old = godot.join("Мур-Глитч/save_s_Замок.sav");
    fs::create_dir_all(old.parent().unwrap()).unwrap();
    fs::copy("../../tools/fixtures/saves/v0.93.4.sav", &old).unwrap();
    trip.app.saves = Some(godot);
    trip.app.find_worlds();
    let number = trip.app.own.iter().position(|path| *path == old).unwrap();
    trip.app.page = Some(trip.app.own_page(number));
    trip.app.key(Action::Rocket, true);
    trip.app.key(Action::Take, true);
    trip.app.key(Action::Enter, true);
    assert!(trip.app.asks_parcel().unwrap().is_file());
    assert!(old.exists());
}

#[test]
fn keys_and_the_gamepad_reach_everything_and_back_only_closes_the_page() {
    let mut trip = atlas("keys", Device::Gamepad);
    use crate::gamepad::Button;
    trip.push(Button::Down);
    assert!(trip.app.parcel.is_some());
    trip.push(Button::Y);
    assert!(trip.app.parcel.as_ref().unwrap().armed);
    trip.push(Button::B);
    assert!(trip.app.parcel.as_ref().is_some_and(|card| !card.armed));
    trip.push(Button::A);
    assert!(trip.app.asks_parcel().is_some());
    trip.push(Button::B);
    assert!(trip.app.parcel.is_none() && trip.app.page.is_some());
    trip.push(Button::Down);
    assert!(trip.app.back());
    assert!(trip.app.parcel.is_none() && trip.app.page.is_some());
    assert_eq!(files(&trip), 1);
}

#[test]
fn a_file_dropped_on_an_open_world_waits_for_the_menu() {
    let mut trip = atlas("drop", Device::Keys);
    let file = fs::read(&trip.app.own[0]).unwrap();
    trip.app.leave();
    trip.app.drop_file(&file, "Снег.mgw");
    assert_eq!(files(&trip), 2);
    let mut trip = atlas("drop-in-world", Device::Keys);
    trip.app.key(Action::Enter, true);
    assert!(trip.app.scene.is_some());
    trip.app.drop_file(&file, "Снег.mgw");
    assert!(trip.app.scene.is_some());
    assert_eq!(files(&trip), 1);
}

#[test]
fn every_word_fits_and_speaks_the_language() {
    let is_russian = |line: &str| line.chars().any(|ch| matches!(ch, 'А'..='я' | 'Ё' | 'ё'));
    for code in ["en", "es", "pt", "id", "tr"] {
        let lang = Lang::from_code(code);
        for (words, size) in [
            ("Файл мира", 1),
            ("Отправить другу", 2),
            ("Удалить мир", 2),
            ("Оставить", 2),
            ("Удалить насовсем", 2),
            ("Удалить этот мир?", 2),
            ("Он исчезнет насовсем вместе со своими копиями.", 1),
            (
                "Файл с этим миром уйдёт в чат, который ты выберешь. Твой мир останется.",
                1,
            ),
            (
                "Файл с этим миром ляжет в буфер обмена. Твой мир останется.",
                1,
            ),
            ("Этот файл не читается. Его можно только удалить.", 1),
            ("Мир исчезнет насовсем вместе со своими копиями.", 1),
            (
                "Этот мир лежит у версии на Godot. Удалить его можно только в ней.",
                1,
            ),
            ("Друг нажмёт на файл и выберет «Мур-Глитч»", 1),
            (
                "Файл скопирован. Вставь его в чат другу или в папку: Ctrl+V",
                1,
            ),
            ("Не получилось. Попробуй ещё раз", 1),
            ("Мир не удалился. Открой его заново", 1),
            ("Файл не собрался. Проверь, есть ли место", 1),
            ("Чтобы принять мир друга, выйди в меню", 1),
        ] {
            let shown = lang.text(words);
            assert!(!is_russian(shown), "{code}: {shown}");
            let room = if words == "Файл мира" {
                OPEN[2]
            } else {
                536
            };
            assert!(text::width(shown, size) <= room, "{code}: {shown}");
        }
    }
}
