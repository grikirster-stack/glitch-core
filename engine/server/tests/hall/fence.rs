//! Край сломался посреди хода: он поднимается из последней записи, а в остальных играют дальше.
use super::{
    universe::{launchpad, Universe},
    *,
};
use mur_server::{Fall, RAISED};
use std::panic::{catch_unwind, AssertUnwindSafe};

const MURA: i64 = 77;
const PUSHOK: i64 = 78;

/// Записать мир и дальше чинить края отсюда, как `main.rs`.
fn keep(all: &mut Universe, folder: &Path) {
    let path = folder.join("Мурград.mgw");
    let file = save::encode(&all.hall.save().finish());
    std::fs::write(&path, file).unwrap();
    all.hall.keep_spare(move |land| Vault::spare(&path, land));
}

fn falls(all: &mut Universe) -> Vec<Fall> {
    let news = std::mem::take(&mut all.news).into_iter();
    let falls = news.filter_map(|news| match news {
        News::Fell(fall) => Some(*fall),
        News::Left(..) | News::Joined(..) => panic!("никто не выходил: {news:?}"),
        _ => None,
    });
    falls.collect()
}

fn heard(cat: &mut Cat) -> bool {
    let said = std::mem::take(&mut cat.said);
    said.iter().any(|line| line == RAISED)
}

/// Выбросить одну вещь из первой ячейки.
fn throw(all: &mut Universe, cats: &mut [&mut Cat], who: usize) {
    let deed = Command::ThrowFrom(Slot::Bag(0), 1);
    cats[who].step(Input::default(), vec![deed]);
    all.live(cats, Input::default(), 60);
}

#[test]
fn a_broken_land_stands_up_again_and_the_others_play_on() {
    let folder = folder("fence");
    let (mut all, _) = Universe::raise(launchpad(), NOON);
    let mut mura = Cat::new(&all.ether, 2, MURA, "Мура");
    let mut pushok = Cat::new(&all.ether, 3, PUSHOK, "Пушок");
    let still = Input::default();
    all.live(&mut [&mut mura, &mut pushok], still, 120);
    all.board(&mut [&mut mura, &mut pushok]);
    all.live(&mut [&mut mura, &mut pushok], still, 14 * 60);
    assert_eq!(mura.world().land.biome, Biome::Snow);
    keep(&mut all, &folder);

    // Мир записан, а Пушок успел выбросить вещь. Дом ломается — рюкзак у него такой, какой был в этот миг.
    throw(&mut all, &mut [&mut mura, &mut pushok], 1);
    let (bag, at) = (pushok.world().bag.clone(), pushok.world().hero.position);
    let day = pushok.world().clock.time;
    falls_and_words(&mut all, &mut [&mut mura, &mut pushok]);
    all.hall.break_land(0, 1);
    all.live(&mut [&mut mura, &mut pushok], still, 60);
    let fall = falls(&mut all);
    assert_eq!(
        (fall.len(), &*fall[0].land, fall[0].players),
        (1, "Мурград", 1)
    );
    for words in ["край: meadow, сид 31337", "котиков: 1", "с этим ходом: "]
    {
        assert!(fall[0].story.contains(words), "{}", fall[0].story);
    }
    assert!(heard(&mut pushok) && !heard(&mut mura));
    let world = pushok.world();
    assert_eq!(world.bag, bag);
    assert!(world.hero.position.distance_to(at) < 32. && world.clock.time > day);
    assert!(world.drops.list.is_empty(), "вещь упала уже после записи");
    let statuses = [&mura, &pushok].map(|cat| cat.visit.status());
    assert_eq!(statuses, [Status::Playing; 2]);

    // Сломался Снег — теперь дома ничего не заметили.
    all.hall.break_land(1, 1);
    all.live(&mut [&mut mura, &mut pushok], still, 60);
    let fall = falls(&mut all);
    assert_eq!((fall.len(), &*fall[0].land), (1, "Снег"));
    assert!(heard(&mut mura) && !heard(&mut pushok));
    assert_eq!(mura.world().land.biome, Biome::Snow);

    // Дальше миры у всех те же, что на сервере, и строят их вместе.
    let right = Input {
        keys: Keys {
            right: true,
            ..Keys::default()
        },
        ..still
    };
    all.live(&mut [&mut mura, &mut pushok], right, 1300);
    assert_eq!((all.hall.repairs(), all.hall.players()), (0, 2));
    std::fs::remove_dir_all(folder).unwrap();
}

/// Край открыли уже после записи, и в файле его ещё нет: он строится заново, а котик в нём остаётся.
#[test]
fn a_land_too_young_for_the_file_is_built_anew() {
    let folder = folder("fence-young");
    let (mut all, _) = Universe::raise(launchpad(), NOON);
    let mut mura = Cat::new(&all.ether, 2, MURA, "Мура");
    let still = Input::default();
    all.live(&mut [&mut mura], still, 120);
    keep(&mut all, &folder);
    all.board(&mut [&mut mura]);
    all.live(&mut [&mut mura], still, 14 * 60);
    assert_eq!(mura.world().land.biome, Biome::Snow);
    let (seed, bag) = (mura.world().land.seed, mura.world().bag.clone());
    falls_and_words(&mut all, &mut [&mut mura]);

    all.hall.break_land(1, 1);
    all.live(&mut [&mut mura], still, 1300);
    let fall = falls(&mut all);
    assert_eq!((fall.len(), &*fall[0].land), (1, "Снег"));
    assert!(heard(&mut mura) && mura.visit.status() == Status::Playing);
    let world = mura.world();
    assert_eq!((world.land.seed, &world.bag), (seed, &bag));
    assert!(world.voyage.rocket.is_some(), "домой улететь можно");
    assert_eq!(all.hall.repairs(), 0);
    std::fs::remove_dir_all(folder).unwrap();
}

fn falls_and_words(all: &mut Universe, cats: &mut [&mut Cat]) {
    all.news.clear();
    cats.iter_mut().for_each(|cat| cat.said.clear());
}

/// Край ломается снова и снова. Со второго раза и котики из записи: вдруг дело в ком-то из них. А на четвёртый раз сервер
/// начинает сначала сам.
#[test]
fn a_land_that_breaks_again_takes_the_cats_from_the_file_too() {
    let folder = folder("fence-again");
    let (mut all, _) = Universe::raise(launchpad(), NOON);
    let mut mura = Cat::new(&all.ether, 2, MURA, "Мура");
    let still = Input::default();
    all.live(&mut [&mut mura], still, 120);
    let whole = mura.world().bag.clone();
    keep(&mut all, &folder);
    throw(&mut all, &mut [&mut mura], 0);
    assert_ne!(mura.world().bag, whole);
    // Клёпа пришла уже после записи.
    let mut klepa = Cat::new(&all.ether, 4, 79, "Клёпа");
    all.live(&mut [&mut mura, &mut klepa], still, 120);
    let kit = klepa.world().bag.clone();
    all.news.clear();

    all.hall.break_land(0, 2);
    all.live(&mut [&mut mura, &mut klepa], still, 60);
    assert_eq!(falls(&mut all).len(), 2);
    assert_eq!(mura.world().bag, whole);
    assert_eq!(
        (klepa.world().bag.clone(), klepa.world().players()),
        (kit, 2)
    );
    all.live(&mut [&mut mura, &mut klepa], still, 1300);
    assert_eq!((all.hall.repairs(), all.hall.players()), (0, 2));

    all.hall.break_land(0, 2);
    let play = AssertUnwindSafe(|| all.live(&mut [&mut mura, &mut klepa], still, 60));
    assert!(catch_unwind(play).is_err(), "дальше решает main.rs");
    std::fs::remove_dir_all(folder).unwrap();
}

/// Записи ещё нет — чинить не из чего.
#[test]
fn a_land_without_a_file_takes_the_server_with_it() {
    let (mut all, _) = Universe::raise(launchpad(), NOON);
    let mut mura = Cat::new(&all.ether, 2, MURA, "Мура");
    all.live(&mut [&mut mura], Input::default(), 120);
    for has_spare in [false, true] {
        if has_spare {
            all.hall
                .keep_spare(|land| Vault::spare(Path::new("нет-такого-файла.mgw"), land));
        }
        all.hall.break_land(0, 1);
        let play = AssertUnwindSafe(|| all.live(&mut [&mut mura], Input::default(), 1));
        assert!(catch_unwind(play).is_err());
    }
}
