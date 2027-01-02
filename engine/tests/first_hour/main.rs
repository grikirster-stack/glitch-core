//! Первый час новичка: ходит он своими лапами, ничего не перескакивает, а что делать, узнаёт только с карточки «Сейчас». Тот,
//! что в tests/first_flight, проверяет, доведёт ли она вокруг планеты, а этот — чем занят ребёнок по минутам: не молчит ли
//! история, не гоняет ли его карточка зря, не погибает ли он раз за разом в одном месте.
//!
//! Темп многих миров — `SEEDS=1..9 cargo test --test first_hour -- --ignored --nocapture`, а с `DIARY=папка` — ещё и дневники.
mod kid;
mod road;

use kid::{Beat, Kid};
use mur_glitch_core::{
    hero::Hurt,
    terrain::Biome,
    world::{GameWorld, Heading},
};

/// К этой минуте история уже позвала: колокольчик звонит в сумерках первого дня.
const DUSK: f64 = 4.2;
/// Столько минут хватает, чтобы ответить, и столько — чтобы первый котолёт стоял у доски.
const ANSWER: f64 = 2.;
const ROCKET: f64 = 45.;
/// Чаще стольких раз за первый час груз к доске не носят.
const TRIPS: usize = 16;
/// Чаще стольких раз за десять секунд дел не меняют: карточка мечется.
const TURNS: usize = 12;

fn has_rocket(world: &GameWorld) -> bool {
    world.voyage.rocket.is_some()
}

fn says(words: &str) -> impl Fn(&Beat) -> bool + '_ {
    move |beat| matches!(beat, Beat::Said(line) if line.contains(words))
}

fn asks(words: &str) -> impl Fn(&Beat) -> bool + '_ {
    move |beat| matches!(beat, Beat::Card(_, text, _) if text.starts_with(words))
}

fn opens(heading: Heading) -> impl Fn(&Beat) -> bool {
    move |beat| *beat == Beat::Heading(heading)
}

/// Сколько раз, самое большее, карточка сменила дело за десять секунд подряд и на какой секунде это началось.
fn flicker(kid: &Kid) -> (usize, f64) {
    let cards = kid.diary.iter();
    let cards = cards.filter(|(_, beat)| matches!(beat, Beat::Card(..)));
    let times: Vec<f64> = cards.map(|(at, _)| *at).collect();
    let often = times.iter().map(|&from| {
        let soon = times.iter().filter(|&&at| (from..from + 10.).contains(&at));
        (soon.count(), from)
    });
    often.max_by_key(|&(times, _)| times).unwrap_or_default()
}

/// Копал он в первый вечер, носил брёвна или сидел дома — стук его найдёт, и до утра он успеет ответить. А груз на рейс
/// собирается без лишней беготни.
#[test]
fn the_first_hour_never_leaves_a_newbie_alone() {
    std::thread::scope(|scope| {
        for seed in [31337, 7, 12] {
            scope.spawn(move || {
                let mut kid = Kid::new(seed, Biome::Meadow);
                kid.play(ROCKET, has_rocket);
                let knock = kid.minute(opens(Heading::Knock)).expect("стук");
                assert!(knock < DUSK, "{seed}: стучат на {knock:.1} минуте");
                let heard = kid.minute(says("Тебя услышали!")).expect("ответ");
                assert!(heard < knock + ANSWER, "{seed}: {knock:.1}, {heard:.1}");
                let gift = kid.minute(says("росток света!"));
                assert!(gift.is_some(), "{seed}: подарок не нашёлся");
                assert!(has_rocket(&kid.world), "{seed}: котолёта нет");
                let trips = kid.count(asks("Неси груз"));
                assert!(trips <= TRIPS, "{seed}: к доске ходил {trips} раз");
                let bites = kid.count(|beat| *beat == Beat::Fell(Some(Hurt::Worm)));
                let days = kid.world.clock.day as usize;
                assert!(bites <= days, "{seed}: червь прогнал его {bites} раз");
                let (times, since) = flicker(&kid);
                let since = since / kid::MINUTE;
                assert!(times <= TURNS, "{seed}: мечется на {since:.1} минуте");
            });
        }
    });
}

/// Таблица: на какой минуте что случилось и где новичок спотыкался. Дневники, если просят, лягут в папку `DIARY`.
#[test]
#[ignore = "долго"]
fn the_pace_of_many_first_hours() {
    let asked = |name: &str| std::env::var(name).ok();
    let seeds = asked("SEEDS").unwrap_or("1..9".into());
    let (from, to) = seeds.split_once("..").expect("SEEDS=1..9");
    let seeds = from.parse::<i64>().unwrap()..to.parse().unwrap();
    let minutes = asked("MINUTES").map_or(60., |minutes| minutes.parse().unwrap());
    let diaries = asked("DIARY");
    let next = std::sync::Mutex::new(seeds);
    println!("мир | стук | ответ | подарок | лапа | роща | котолёт | склад | гибель | заблудился | не понял | без нового | мечется");
    std::thread::scope(|scope| {
        for _ in 0..4 {
            scope.spawn(|| loop {
                let Some(seed) = next.lock().unwrap().next() else {
                    return;
                };
                let mut kid = Kid::new(seed, Biome::Meadow);
                let mut built = None;
                kid.play(minutes, has_rocket);
                if has_rocket(&kid.world) {
                    built = Some(kid.now() / kid::MINUTE);
                    kid.play(minutes, |_| false);
                }
                println!("{}", row(seed, &kid, built));
                if let Some(folder) = &diaries {
                    std::fs::write(format!("{folder}/{seed}.txt"), pages(&kid)).unwrap();
                }
            });
        }
    });
}

/// Дневник строками. Где заблудился — с рисунком места.
fn pages(kid: &Kid) -> String {
    let lines = kid.diary.iter().map(|(at, beat)| {
        let minute = at / kid::MINUTE;
        match beat {
            Beat::Lost(goal, place) => format!("{minute:6.2}  Lost({goal:?})\n{place}"),
            Beat::Puzzled(words) => format!("{minute:6.2}  Puzzled({words})"),
            _ => format!("{minute:6.2}  {beat:?}"),
        }
    });
    lines.collect::<Vec<_>>().join("\n")
}

/// Строка таблицы.
fn row(seed: i64, kid: &Kid, built: Option<f64>) -> String {
    let at = |minute: Option<f64>| minute.map_or("—".into(), |at| format!("{at:.1}"));
    let pairs = kid.diary.windows(2);
    let gap = pairs.map(|pair| pair[1].0 - pair[0].0).fold(0., f64::max);
    let (times, often) = flicker(kid);
    let cells = [
        seed.to_string(),
        at(kid.minute(opens(Heading::Knock))),
        at(kid.minute(says("Тебя услышали!"))),
        at(kid.minute(says("росток света!"))),
        at(kid.minute(opens(Heading::Paw))),
        at(kid.minute(opens(Heading::Voices))),
        at(built),
        kid.count(asks("Неси груз")).to_string(),
        kid.count(|beat| matches!(beat, Beat::Fell(_))).to_string(),
        kid.count(|beat| matches!(beat, Beat::Lost(..))).to_string(),
        kid.count(|beat| matches!(beat, Beat::Puzzled(_)))
            .to_string(),
        format!("{gap:.0} с"),
        format!("{times} ({:.1} мин)", often / kid::MINUTE),
    ];
    cells.join(" | ")
}
