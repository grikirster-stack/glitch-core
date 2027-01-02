//! Пока на сервере никого, его сосед строит новое, и об этом узнают те, кто только спрашивает, кто тут играет.
use super::*;
use mur_glitch_core::world::{Bulletin, KeeperSolo};
use mur_glitch_net::{Answer, Place, Probe};
use mur_server::LONELY;

const MURA: i64 = 77;
/// Сервер просыпается двадцать раз в секунду: столько шагов — это час.
const WAKES: i64 = 20 * 3600;

fn served() -> GameWorld {
    let mut world = found(MURGRAD);
    world.open_to_guests(Chat::Text);
    world
}

/// Спящий сервер живёт столько своих шагов. Что случилось.
fn sleep(hall: &mut Hall, ether: &Ether, from: i64, wakes: i64) -> Vec<News> {
    let mut news = Vec::new();
    for wake in 0..wakes {
        news.extend(hall.step(from + wake / 20));
        ether.tick();
    }
    news
}

/// Что об этом мире отвечают тому, кто спросил.
fn ask(hall: &mut Hall, ether: &Ether, now: i64) -> Bulletin {
    let mut card = Probe::new(ether.wire(9), Place::At(Ether::address(1)));
    for _ in 0..120 {
        card.step();
        hall.step(now);
        ether.tick();
        if let Answer::Here(found) = card.answer() {
            return found.about.clone().unwrap().news;
        }
    }
    panic!("сервер молчит");
}

#[test]
fn the_neighbor_builds_while_the_server_sleeps_and_the_news_get_out() {
    let ether = Ether::new(Air::default());
    let mut hall = hall(&ether, served(), NOON);
    let clock = hall.world().clock;
    assert_eq!(sleep(&mut hall, &ether, NOON + LONELY - 60, 600), []);
    assert_eq!(
        ask(&mut hall, &ether, NOON + LONELY - 30),
        Bulletin::default()
    );
    assert!(!hall.is_dirty(), "пока он ничего не делал");

    let now = NOON + LONELY;
    let news = (0..WAKES).find_map(|wake| {
        let news = hall.step(now + wake / 20);
        (!news.is_empty()).then_some(news)
    });
    let news = news.expect("за час он что-нибудь построит");
    let [News::Alone(who, KeeperSolo::Built(thing)), News::Save(_)] = &news[..] else {
        panic!("{news:?}");
    };
    assert_eq!(who, "Пончик");
    assert!(!thing.is_empty() && hall.is_asleep() && hall.is_dirty());
    assert_eq!(hall.world().clock, clock, "ни ночей, ни смен");
    assert_eq!(&ask(&mut hall, &ether, now + 3600).thing, thing);

    // Одна постройка на сон: и после перезапуска он ждёт гостей.
    let tree = hall.save().finish();
    assert_eq!(sleep(&mut hall, &ether, now + 7200, 3000), []);
    let ether = Ether::new(Air::default());
    let mut world = GameWorld::open(LegacySave { data: tree }, PLAYER).unwrap();
    world.open_to_guests(Chat::Text);
    let mut hall = super::hall(&ether, world, NOON);
    assert_eq!(&ask(&mut hall, &ether, now + 7300).thing, thing);
    assert_eq!(sleep(&mut hall, &ether, now + 7300, 3000), []);

    // Пришёл гость: мир у него тот же, что на сервере, и новость в нём та же.
    let mut mura = Cat::new(&ether, 2, MURA, "Мура");
    let news = live(&ether, &mut hall, &mut [&mut mura], 1500, now + 9000);
    assert!(matches!(news[0], News::Woke { .. }), "{news:?}");
    assert_eq!(&mura.world().bulletin().thing, thing);
    assert_eq!(hall.repairs(), 0);
}

/// Сломался мир, пока сосед трудился один, — его берут из файла, а сосед отдыхает, пока сервер не начнут заново.
#[test]
fn a_neighbor_who_breaks_the_world_rests() {
    let folder = folder("alone");
    let ether = Ether::new(Air::default());
    let mut hall = hall(&ether, served(), NOON);
    let path = folder.join("Мурград.mgw");
    std::fs::write(&path, save::encode(&hall.save().finish())).unwrap();
    hall.keep_spare(move |land| Vault::spare(&path, land));
    hall.break_land(0, 1);
    let news = sleep(&mut hall, &ether, NOON + LONELY, 20);
    let [News::Fell(fall)] = &news[..] else {
        panic!("{news:?}");
    };
    assert_eq!(
        (&*fall.land, fall.players, fall.is_whole),
        ("Мурград", 0, false)
    );
    assert!(fall.story.contains("котиков: 0"), "{}", fall.story);
    assert_eq!(sleep(&mut hall, &ether, NOON + LONELY + 60, WAKES / 2), []);
    assert!(hall.is_asleep());

    let mut mura = Cat::new(&ether, 2, MURA, "Мура");
    live(&ether, &mut hall, &mut [&mut mura], 600, NOON + 2 * LONELY);
    assert_eq!((hall.players(), hall.repairs()), (1, 0));
    std::fs::remove_dir_all(folder).unwrap();
}
