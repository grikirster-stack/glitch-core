//! Паспорт котика, который летает по «Нашим мирам»: штамп за прилёт и звёздочка за помощь соседу.
use super::*;
use crate::{scene::keeper::tests::chest, worlds};
use mur_glitch_core::{body::center, passport::Passport};

/// Паспорт, каким его прочтут в следующий раз.
fn kept(cat: &Player) -> Passport {
    worlds::profile(&cat.app.worlds, None).passport
}

#[test]
fn every_new_world_leaves_its_stamp_once() {
    let mut all = Constellation::new("stamps");
    assert!(said(
        &mut all.cat,
        "Штамп мира «Мурград» — в паспорте! Штампов: 1 из 4. Облети все миры!"
    ));
    let first = kept(&all.cat);
    assert!(first.stamp_of("murgrad").is_some() && !first.has_star("murgrad"));

    all.press_the_button();
    all.live(13 * 60 + 60);
    assert_eq!(all.cat.scene().world.title, "Космосклон");
    assert!(said(
        &mut all.cat,
        "Штамп мира «Космосклон» — в паспорте! Штампов: 2 из 4."
    ));
    assert_eq!(kept(&all.cat).count(["murgrad", "kosmosklon"]), 2);

    // Второй прилёт штампа не добавляет.
    all.cat.app.exit_scene();
    all.live(60);
    all.cat
        .app
        .knock_over(all.ether.wire(40), Ether::address(HOME));
    all.live(200);
    assert_eq!(all.cat.scene().world.title, "Мурград");
    assert!(!said(&mut all.cat, "в паспорте!"));
    assert_eq!(
        kept(&all.cat).stamp_of("murgrad"),
        first.stamp_of("murgrad")
    );
}

/// Рейс не удался, и котик вернулся туда, где был: нового штампа нет.
#[test]
fn a_flight_that_came_back_brings_no_stamp() {
    let mut all = Constellation::new("stamps-back");
    all.press_the_button();
    all.live(10 * 60);
    all.ether.cut(SNOW, true);
    all.live(11 * 60);
    assert_eq!(all.cat.scene().world.title, "Мурград");
    assert_eq!(kept(&all.cat).count(["murgrad", "kosmosklon"]), 1);
}

/// Котик сложил соседу в сундук то, из чего тот строит, — и на штампе звёздочка. Одна, сколько бы он ни помогал.
#[test]
fn helping_the_neighbour_puts_a_star_on_the_stamp() {
    let mut home = served(found(MURGRAD, "Мурград"));
    let chest = chest(&home);
    home.spawn = center((chest.x - 2, chest.y)).offset(0., -4.);
    let mut all = Constellation::at("stamps-star", home);
    assert!(!kept(&all.cat).has_star("murgrad"));

    all.cat.scene().ask(Command::OpenBag(Some(chest)));
    all.live(30);
    let bag = all.cat.scene().world.bag.slots.clone();
    for slot in (0..bag.len()).filter(|&slot| bag[slot].count > 1) {
        all.cat.scene().ask(Command::Quick(Slot::Bag(slot)));
        all.live(20);
    }
    assert!(all.home.world.chronicle.pages("", true).next().is_some());
    assert!(said(
        &mut all.cat,
        "Звёздочка в паспорт: помощь соседу мира «Мурград»"
    ));
    assert!(kept(&all.cat).has_star("murgrad"));
    assert_eq!(all.home.host.repairs(), 0);
}

/// Мир друга — не из «Наших»: штампа за него нет.
#[test]
fn a_friends_world_gives_no_stamp() {
    let mut duo = Duo::new("stamps-friend");
    duo.live(60);
    for cat in [&duo.host, &duo.guest] {
        assert_eq!(cat.app.profile.passport, Passport::default());
    }
}

/// Котик постучал вечером у таблички соседа, и мир запомнил его имя: на штампе нотка. Одна, и до стука её нет.
#[test]
fn a_world_that_learned_the_name_puts_a_note_on_the_stamp() {
    let mut home = served(found(MURGRAD, "Мурград"));
    home.clock.time = 0.57;
    let spot = home.knock_spot().expect("земля светится");
    home.spawn = center((spot.x, spot.y)).offset(0., -4.);
    let mut all = Constellation::at("stamps-note", home);
    assert!(!kept(&all.cat).has_note("murgrad"));
    for _ in 0..3 {
        all.tap(Action::Use);
    }
    all.live(8 * 60);
    assert!(said(
        &mut all.cat,
        "Нотка в паспорт: мир «Мурград» теперь поёт и твоё имя!"
    ));
    assert!(kept(&all.cat).has_note("murgrad"));
    assert!(all.cat.scene().world.sings_me());
    assert_eq!(all.home.host.repairs(), 0);
}

/// Дождаться этих слов в ленте: висят они недолго.
fn listen(all: &mut Constellation, words: &str) {
    for _ in 0..60 {
        if said(&mut all.cat, words) {
            return;
        }
        all.live(60);
    }
    panic!("не дождались: {words}");
}

/// Мир запомнил имя котика, и сосед передал с ним привет. В Космосклоне сосед его получил: на штампе сердечко, а дальше котик везёт
/// уже привет Инея. Всё это помнит профиль, и с другого устройства котик прилетел бы с тем же.
#[test]
fn a_greeting_flies_with_the_cat() {
    let mut home = served(found(MURGRAD, "Мурград"));
    home.clock.time = 0.57;
    let spot = home.knock_spot().expect("земля светится");
    home.spawn = center((spot.x, spot.y)).offset(0., -4.);
    let mut all = Constellation::at("stamps-heart", home);
    for _ in 0..3 {
        all.tap(Action::Use);
    }
    listen(
        &mut all,
        "Ты везёшь привет! Его ждут в мирах: «Космосклон».",
    );
    let id = |name: &str| WorldId::named(name);
    assert_eq!(kept(&all.cat).greets().from, id("murgrad"));
    assert!(!kept(&all.cat).has_heart("murgrad") && !kept(&all.cat).has_heart("kosmosklon"));

    let snow = &mut all.snow.world;
    let mut posts = snow.buildings.iter().map(|building| building.cell);
    let post = posts.find(|&cell| snow.is_keeper_post(cell)).unwrap();
    snow.spawn = center((post.x - 2, post.y)).offset(0., -4.);
    all.cat.app.exit_scene();
    all.live(60);
    all.cat
        .app
        .knock_over(all.ether.wire(40), Ether::address(SNOW));
    all.live(200);
    assert_eq!(all.cat.scene().world.title, "Космосклон");
    listen(
        &mut all,
        "Сердечко в паспорт: сосед мира «Космосклон» получил привет! Приветов: 1 из 4.",
    );
    assert!(kept(&all.cat).has_heart("kosmosklon"));
    assert_eq!(kept(&all.cat).greets().from, id("kosmosklon"));
    assert_eq!((all.home.host.repairs(), all.snow.host.repairs()), (0, 0));
}
