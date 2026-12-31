//! Первые часы новичка, который только слушается карточки «Сейчас»: от первого дерева через все края и домой, а в мире дня —
//! ещё и к его заданию. Историю так же проходит котик из tests/story.rs, а световую мастерскую — из tests/light_guide.rs.
mod daily;
mod newbie;

use mur_glitch_core::{
    catalog::Machine,
    terrain::Biome,
    world::{GameWorld, Purse},
};
use newbie::{Newbie, DEEDS};

/// Кругом планеты: восемь рейсов, и только по словам карточки. Возвращает дела, которые новичок бросил.
fn go_round(seed: i64, pace: f64) -> Vec<String> {
    let mut newbie = Newbie::new(seed, pace);
    for _ in Biome::ALL {
        newbie.fly();
    }
    assert_eq!(newbie.world.land.biome, Biome::Meadow, "и домой");
    std::mem::take(&mut newbie.dropped)
}

/// В этих мирах карточка водила по кругу: у ядра не было места второй горелке или двор вокруг него залило, жила у пещеры
/// Мурграда гоняла по колодцу вверх и вниз, E у дерева доставалась жителю или двери.
#[test]
fn newbies_come_home_where_the_card_used_to_lead_nowhere() {
    let flights = [(7, 0.), (12, 0.), (13, 0.), (16, 150.), (17, 0.)];
    std::thread::scope(|scope| {
        for (seed, pace) in flights {
            scope.spawn(move || go_round(seed, pace));
        }
    });
}

/// Домосед никуда не летит, а двор строит, как велит карточка: от удочки до радужного памятника.
#[test]
fn a_homebody_builds_the_whole_yard_by_the_card_alone() {
    let mut newbie = Newbie::new(3, 60.);
    let purse = Purse {
        fish: Some(0),
        ..Purse::default()
    };
    newbie.world.take_purse(purse, 7);
    let is_rainbow = |world: &GameWorld| {
        let mut statues = (0..world.buildings.len()).filter_map(|i| world.statue(i));
        statues.any(|statue| statue.level == 4)
    };
    // На памятник двор копит долго.
    for _ in 0..3 * DEEDS {
        let card = newbie.look();
        let is_flight = |name: &&str| card.title.starts_with(*name);
        if ["Котолёт → ", "Маршрут в "].iter().any(is_flight) {
            newbie.same = 0;
            newbie.pass(61.);
            continue;
        }
        newbie.obey(&card);
        newbie.pass(newbie.pace);
        if is_rainbow(&newbie.world) {
            break;
        }
    }
    assert!(is_rainbow(&newbie.world), "памятник ещё не радужный");
    let kinds = [
        Machine::Rod,
        Machine::Stall,
        Machine::Mail,
        Machine::Pail,
        Machine::Basket,
    ];
    let stands = |kind| {
        let mut buildings = newbie.world.buildings.iter();
        buildings.any(|building| building.kind == kind)
    };
    assert_eq!(kinds.map(stands), [true; 5], "{kinds:?}");
    assert!(newbie.dropped.is_empty(), "{:?}", newbie.dropped);
}

/// Много миров подряд, по одному новичку на поток: `SEEDS=2..40 cargo test --test first_flight -- --ignored --nocapture`.
/// В конце — кто не долетел и какие дела бросали чаще всего, а полные дневники застрявших — в папке `FLIGHT_LOGS`.
#[test]
#[ignore = "долго"]
fn newbies_go_round_in_many_worlds() {
    let seeds = std::env::var("SEEDS").unwrap_or("2..12".into());
    let (from, to) = seeds.split_once("..").expect("SEEDS=2..40");
    let mut flights = Vec::new();
    for seed in from.parse::<i64>().unwrap()..to.parse().unwrap() {
        flights.extend([(seed, 0.), (seed, 150.)]);
    }
    let next = std::sync::atomic::AtomicUsize::new(0);
    let told = std::sync::Mutex::new((Vec::new(), std::collections::BTreeMap::new()));
    std::thread::scope(|scope| {
        for _ in 0..4 {
            scope.spawn(|| loop {
                let number = next.fetch_add(1, std::sync::atomic::Ordering::Relaxed);
                let Some(&(seed, pace)) = flights.get(number) else {
                    return;
                };
                let flight = std::panic::catch_unwind(|| go_round(seed, pace));
                let (stuck, dropped) = &mut *told.lock().unwrap();
                match flight {
                    Ok(deeds) => deeds
                        .into_iter()
                        .for_each(|deed| *dropped.entry(deed).or_insert(0) += 1),
                    Err(_) => stuck.push((seed, pace)),
                }
            });
        }
    });
    let (mut stuck, dropped) = told.into_inner().unwrap();
    let mut dropped: Vec<(String, usize)> = dropped.into_iter().collect();
    dropped.sort_by_key(|(_, count)| std::cmp::Reverse(*count));
    for (deed, count) in dropped.iter().take(60) {
        println!("{count:4}  {deed}");
    }
    stuck.sort_by(|a, b| a.partial_cmp(b).unwrap());
    assert!(stuck.is_empty(), "не долетели: {stuck:?}");
}

#[test]
fn a_quick_newbie_goes_round_the_planet_by_the_card_alone() {
    go_round(0, 0.);
}

/// Этот не спешит, и рядом с рейсом карточка зовёт его ко двору, к письмам и к жителям.
#[test]
fn a_slow_newbie_goes_round_the_planet_too() {
    go_round(1, 150.);
}
