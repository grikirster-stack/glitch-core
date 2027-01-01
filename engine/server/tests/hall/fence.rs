//! Край сломался посреди хода: он тут же поднимается, а в остальных играют дальше.
use super::{
    universe::{launchpad, Universe},
    *,
};
use mur_server::{Fall, RAISED, STUMBLED};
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

/// Какие края с прошлого раза ломались. Никто при этом не выходил.
fn falls(all: &mut Universe) -> Vec<Fall> {
    let news = std::mem::take(&mut all.news).into_iter();
    let falls = news.filter_map(|news| match news {
        News::Fell(fall) => Some(*fall),
        News::Left(..) | News::Joined(..) => panic!("никто не выходил: {news:?}"),
        _ => None,
    });
    falls.collect()
}

fn heard(cat: &mut Cat, words: &str) -> bool {
    let said = std::mem::take(&mut cat.said);
    said.iter().any(|line| line == words)
}

fn forget(all: &mut Universe, cats: &mut [&mut Cat]) {
    all.news.clear();
    cats.iter_mut().for_each(|cat| cat.said.clear());
}

/// Выбросить одну вещь из первой ячейки.
fn throw(all: &mut Universe, cats: &mut [&mut Cat], who: usize) {
    let deed = Command::ThrowFrom(Slot::Bag(0), 1);
    cats[who].step(Input::default(), vec![deed]);
    all.live(cats, Input::default(), 60);
}

/// Сколько вещей лежит на земле.
fn lying(cat: &mut Cat) -> usize {
    cat.world().drops.list.len()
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

    // Мир записан, а Пушок успел выбросить вещь. Дом ломается и поднимается сам: и рюкзак, и вещь на месте.
    throw(&mut all, &mut [&mut mura, &mut pushok], 1);
    let (bag, at) = (pushok.world().bag.clone(), pushok.world().hero.position);
    let time = pushok.world().clock.time;
    let left = lying(&mut pushok);
    assert!(left > 0);
    forget(&mut all, &mut [&mut mura, &mut pushok]);
    all.hall.break_land(0, 1);
    all.live(&mut [&mut mura, &mut pushok], still, 60);
    let fall = falls(&mut all);
    assert_eq!((fall.len(), &*fall[0].land), (1, "Мурград"));
    assert!(fall[0].is_whole && fall[0].players == 1);
    for words in ["край: meadow, сид 31337", "котиков: 1", "с этим ходом: "]
    {
        assert!(fall[0].story.contains(words), "{}", fall[0].story);
    }
    assert!(heard(&mut pushok, STUMBLED) && !heard(&mut mura, STUMBLED));
    assert_eq!((lying(&mut pushok), &pushok.world().bag), (left, &bag));
    let world = pushok.world();
    assert!(world.hero.position.distance_to(at) < 32. && world.clock.time > time);
    let statuses = [&mura, &pushok].map(|cat| cat.visit.status());
    assert_eq!(statuses, [Status::Playing; 2]);

    // Сломался Снег — теперь дома ничего не заметили.
    all.hall.break_land(1, 1);
    all.live(&mut [&mut mura, &mut pushok], still, 60);
    let fall = falls(&mut all);
    assert_eq!((fall.len(), &*fall[0].land), (1, "Снег"));
    assert!(heard(&mut mura, STUMBLED) && !heard(&mut pushok, STUMBLED));
    assert_eq!(mura.world().land.biome, Biome::Snow);

    // Дальше миры у всех те же, что на сервере.
    let right = Input {
        keys: Keys {
            right: true,
            ..Keys::default()
        },
        ..still
    };
    all.live(&mut [&mut mura, &mut pushok], right, 1300);
    assert_eq!((all.hall.repairs(), all.hall.players()), (0, 2));

    // Ошибка обычно в самом ходе, а он у всех один: мир ломается и у игры. Она ждёт его заново и никуда не уходит.
    all.hall.break_land(1, 1);
    mura.visit = mura.visit.lose_world().expect("она играла");
    all.live(&mut [&mut mura, &mut pushok], still, 60);
    assert_eq!(mura.visit.status(), Status::Playing);
    assert_eq!((falls(&mut all).len(), all.hall.repairs()), (1, 0));
    std::fs::remove_dir_all(folder).unwrap();
}

/// Край ломается снова и снова. Со второго раза он из файла, с третьего из файла и котики: вдруг дело в ком-то из них. А на
/// четвёртый сервер начинает сначала сам.
#[test]
fn a_land_that_breaks_again_is_taken_from_the_file() {
    let folder = folder("fence-again");
    let (mut all, _) = Universe::raise(launchpad(), NOON);
    let mut mura = Cat::new(&all.ether, 2, MURA, "Мура");
    let still = Input::default();
    all.live(&mut [&mut mura], still, 120);
    let whole = mura.world().bag.clone();
    keep(&mut all, &folder);
    throw(&mut all, &mut [&mut mura], 0);
    let bag = mura.world().bag.clone();
    assert!(bag != whole && lying(&mut mura) == 1);
    // Клёпа пришла уже после записи.
    let mut klepa = Cat::new(&all.ether, 4, 79, "Клёпа");
    all.live(&mut [&mut mura, &mut klepa], still, 120);
    let kit = klepa.world().bag.clone();
    forget(&mut all, &mut [&mut mura, &mut klepa]);

    // Рюкзак — какой был, а земля прежняя: вещь на неё ещё не бросали.
    all.hall.break_land(0, 2);
    all.live(&mut [&mut mura, &mut klepa], still, 60);
    let fall: Vec<bool> = falls(&mut all).iter().map(|fall| fall.is_whole).collect();
    assert_eq!(fall, [true, false]);
    assert!(heard(&mut mura, RAISED));
    assert_eq!((lying(&mut mura), &mura.world().bag), (0, &bag));

    all.hall.break_land(0, 1);
    all.live(&mut [&mut mura, &mut klepa], still, 60);
    assert!(!falls(&mut all)[0].is_whole);
    assert_eq!(mura.world().bag, whole);
    assert_eq!(
        (klepa.world().bag.clone(), klepa.world().players()),
        (kit, 2)
    );
    all.live(&mut [&mut mura, &mut klepa], still, 1300);
    assert_eq!((all.hall.repairs(), all.hall.players()), (0, 2));

    all.hall.break_land(0, 1);
    let play = AssertUnwindSafe(|| all.live(&mut [&mut mura, &mut klepa], still, 60));
    assert!(catch_unwind(play).is_err(), "дальше решает main.rs");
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
    forget(&mut all, &mut [&mut mura]);

    all.hall.break_land(1, 2);
    all.live(&mut [&mut mura], still, 1300);
    let fall = falls(&mut all);
    assert_eq!((fall.len(), &*fall[1].land), (2, "Снег"));
    assert!(!fall[1].is_whole && heard(&mut mura, RAISED));
    assert_eq!(mura.visit.status(), Status::Playing);
    let world = mura.world();
    assert_eq!((world.land.seed, &world.bag), (seed, &bag));
    assert!(world.voyage.rocket.is_some(), "домой улететь можно");
    assert_eq!(all.hall.repairs(), 0);
    std::fs::remove_dir_all(folder).unwrap();
}

/// Файла нет, и во второй раз поднимать край не из чего. А пока сервер не сказал, где файл, он за край и не берётся.
#[test]
fn a_land_without_a_file_takes_the_server_with_it() {
    let still = Input::default();
    for has_spare in [false, true] {
        let (mut all, _) = Universe::raise(launchpad(), NOON);
        let mut mura = Cat::new(&all.ether, 2, MURA, "Мура");
        all.live(&mut [&mut mura], still, 120);
        if has_spare {
            let file = Path::new("нет-такого-файла.mgw");
            all.hall.keep_spare(|land| Vault::spare(file, land));
            all.hall.break_land(0, 1);
            all.live(&mut [&mut mura], still, 60);
            assert_eq!(mura.visit.status(), Status::Playing);
        }
        all.hall.break_land(0, 1);
        let play = AssertUnwindSafe(|| all.live(&mut [&mut mura], still, 1));
        assert!(catch_unwind(play).is_err());
    }
}
