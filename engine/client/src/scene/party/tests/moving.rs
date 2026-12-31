//! Свой мир уезжает на сервер, и хозяйка находит там всё своё. А потом возвращается домой.
use super::{
    hop::camera,
    welcome::{place, Return},
    *,
};
use crate::worlds::parcel;
use mur_glitch_core::{
    chat::Mode,
    skills::Skills,
    world::{save, Player as Warden, Purse},
};

const NOW: i64 = 1_900_000_000;
const HOUR: i64 = 3600;
const WARDEN: Warden = Warden {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};
/// Ячейка, где у хозяйки лежит то, чего в наборе новичка нет.
const POCKET: usize = 20;

/// Игру закрыли и открыли снова. Стоит меню.
fn restart(player: &mut Player) {
    player.app = App::game(&player.folder).unwrap().at_menu();
    player.app.profile.nick = Some("Мура".into());
}

/// Мура играет у себя: у дома сундук и копилка, в рюкзаке пять пуговиц. Мир она взяла кнопкой «Отправить другу», а сервер
/// подняли через три часа.
fn moved(mura: &mut Player) -> GameWorld {
    mura.app.page = Some(crate::Page::new(31337, Biome::Meadow));
    mura.app.enter(None);
    let world = &mut mura.scene().world;
    world.bag.slots[POCKET] = Stack::new(Item::BUTTON, 5);
    for kind in [Machine::Chest, Machine::Pail] {
        place(world, kind);
    }
    let folder = mura.app.worlds.clone();
    let file = parcel::pack(&folder, &mura.scene().world, "Лужок").unwrap();
    let file = save::read(&fs::read(file).unwrap()).unwrap();
    let mut world = GameWorld::open(file, WARDEN).unwrap();
    world.unix = NOW;
    assert!(world.await_settler(NOW - 3 * HOUR));
    world.take_purse(Purse::default(), 7);
    world.title = "Мурград".into();
    world.open_to_guests(Mode::Text);
    world
}

/// Чьи сундуки и копилки стоят в мире, кроме ничьих.
fn owners(world: &GameWorld) -> Vec<i64> {
    let files = world.save().list("machines").to_vec();
    let kinds = ["Chest", "Pail"];
    let own = files
        .iter()
        .filter(|file| kinds.contains(&file.text("kind", "")));
    own.filter_map(|file| file.get("owner_uid")?.as_int())
        .collect()
}

#[test]
fn a_game_moves_to_a_server_with_everything_its_owner_has_and_comes_back() {
    let mut mura = Player::new("moving", "Мура");
    let world = moved(&mut mura);
    restart(&mut mura);
    let mut all = Return::to(world, mura);
    let uid = all.cat.app.profile.uid;
    let world = &all.cat.scene().world;
    assert_eq!(world.bag.slots[POCKET], Stack::new(Item::BUTTON, 5));
    assert!(uid != 0 && owners(world) == [uid, uid], "{uid}");
    let label = all.shown().join(" ");
    for words in [
        "Тебя не было 3 ч.",
        "Твой мир переехал на сервер: рюкзак и хозяйство ждали тебя здесь.",
    ] {
        assert!(label.contains(words), "{words}: {label}");
    }

    // Мир забрали с сервера домой.
    let Return { server, cat, .. } = all;
    let (mut world, mut mura) = (server.world, cat);
    world.part(uid);
    let path = mura.app.worlds.join("s_Мурград.mgw");
    fs::write(&path, save::encode(&world.save())).unwrap();
    restart(&mut mura);
    assert_eq!(mura.app.profile.uid, uid);
    mura.app.find_worlds();
    let number = mura.app.own.iter().position(|own| *own == path).unwrap();
    assert!(mura.app.reopen(number));
    let world = &mura.scene().world;
    assert_eq!(world.bag.slots[POCKET], Stack::new(Item::BUTTON, 5));
    assert_eq!((world.uid, owners(world)), (0, vec![0, 0]));
}

#[test]
fn the_card_about_the_move_speaks_every_language() {
    for code in ["en", "es", "pt", "id", "tr"] {
        let mut mura = Player::new(&format!("moving-{code}"), "Мура");
        let world = moved(&mut mura);
        restart(&mut mura);
        mura.app.profile.language = code.into();
        let mut all = Return::to(world, mura);
        let shown = all.shown();
        let card = shown.iter().rposition(|line| line.contains('3'));
        let card = shown[card.expect("приветствие")..].join(" ");
        let is_russian = |letter: char| matches!(letter, 'А'..='я' | 'Ё' | 'ё');
        assert!(!card.contains(is_russian), "{code}: {card}");
        if let Some(save) = camera().filter(|_| code == "en") {
            save(&mut all.cat, "moving-en");
        }
    }
}

#[test]
fn frames_of_the_move() {
    let Some(save) = camera() else {
        return;
    };
    let mut mura = Player::new("moving-shot", "Мура");
    let world = moved(&mut mura);
    restart(&mut mura);
    let mut all = Return::to(world, mura);
    save(&mut all.cat, "moving");
    all.cat.scene().phone = true;
    save(&mut all.cat, "moving-phone");
}
