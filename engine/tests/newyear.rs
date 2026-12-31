//! Новый год: ждёт сумерек и того, кто выйдет из шахты, бьёт двенадцать, пишет год в небе и второй раз не начинается.
use mur_glitch_core::{
    canvas::{Canvas, Draw},
    catalog::balance::{DUSK_START, NIGHT_END},
    daily::Date,
    legacy_save::LegacySave,
    skills::Skills,
    terrain::{Biome, Lands},
    world::{Command, GameWorld, Guest, KnockStage, Outcome, Player, Purse, Sower},
};

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};
const YEAR: i64 = 2027;
/// Шесть ударов по одной ракете, шесть по две и семь — вместе с годом.
const ROCKETS: usize = 6 + 6 * 2 + 7;

/// Что случилось, пока жили столько секунд.
#[derive(Default)]
struct Seen {
    said: Vec<String>,
    rockets: usize,
    /// Удары колокольчика двора и удары снизу.
    bells: usize,
    below: usize,
}

impl Seen {
    fn heard(&self, words: &str) -> usize {
        self.said.iter().filter(|line| line.contains(words)).count()
    }
}

fn live(world: &mut GameWorld, seconds: f64) -> Seen {
    let mut seen = Seen::default();
    for _ in 0..(seconds * 60.0) as usize {
        world.step();
        seen.said.append(&mut world.said);
        seen.rockets += world.fireworks.len();
        let strikes = &world.knock.strikes;
        seen.bells += strikes
            .iter()
            .filter(|hit| hit.rings && hit.bell == 0)
            .count();
        seen.below += strikes.iter().filter(|hit| hit.knocks).count();
    }
    seen
}

/// Утро в мире, где на стук уже ответили.
fn yard(stage: KnockStage) -> GameWorld {
    let mut world = GameWorld::new(31337, Biome::Meadow, PLAYER);
    world.clock.time = NIGHT_END + 0.05;
    world.knock.stage = stage;
    world
}

fn call(world: &mut GameWorld, year: i64) -> bool {
    world.fulfil(Command::NewYear(year)) == Outcome::Is(true)
}

/// Сколько клеток цифр светится в небе.
fn sky(world: &GameWorld) -> usize {
    let mut canvas = Canvas::default();
    world.draw_new_year(&mut canvas, true);
    let is_cell = |draw: &&Draw| matches!(draw, Draw::Rect(..));
    canvas.list.iter().filter(is_cell).count()
}

#[test]
fn the_yard_waits_for_dusk_and_meets_the_year_once() {
    let mut world = yard(KnockStage::Done);
    assert!(world.awaits_year(YEAR) && call(&mut world, YEAR));
    assert_eq!(world.said.len(), 1, "днём обещают салют вечером");
    // Клиент спросит ещё раз, а праздник уже ждут.
    assert!(!world.awaits_year(YEAR) && !call(&mut world, YEAR));
    let day = live(&mut world, 5.0);
    assert_eq!((day.rockets, day.heard("Бьёт двенадцать")), (0, 0));

    world.clock.time = DUSK_START;
    let start = live(&mut world, 14.0);
    assert_eq!(start.heard("Бьёт двенадцать"), 1);
    assert_eq!(start.bells, 12);
    assert!(world.song_at().is_some(), "тени стоят и слушают");
    let end = live(&mut world, 12.0);
    assert_eq!(start.rockets + end.rockets, ROCKETS);
    assert_eq!((end.below, end.heard("Снизу ответили")), (3, 1));
    // Обычный вечерний звон подождал, пока отпразднуют.
    assert_eq!(live(&mut world, 10.0).below, 3);
    assert!(world.song_at().is_none() && !world.awaits_year(YEAR));

    // И после загрузки, и в другой вечер — тот же год уже позади, а следующий придёт.
    let mut world = GameWorld::open(LegacySave { data: world.save() }, PLAYER).unwrap();
    assert!(!call(&mut world, YEAR) && world.awaits_year(YEAR + 1));
    world.clock.time = DUSK_START;
    assert_eq!(live(&mut world, 40.0).rockets, 0);
}

#[test]
fn the_year_stands_in_the_sky() {
    let mut world = yard(KnockStage::Done);
    call(&mut world, YEAR);
    world.clock.time = DUSK_START;
    let mut most = 0;
    let mut bells = 0;
    for _ in 0..90 {
        bells += live(&mut world, 0.5).bells;
        most = most.max(sky(&world));
    }
    // Клетки цифр 2, 0, 2 и 7.
    assert_eq!(most, 14 + 19 + 14 + 11);
    assert!(bells >= 12);
    assert_eq!(sky(&world), 0, "год погас");
}

/// На стук ещё не отвечали — о том, кто живёт внизу, праздник не проболтается.
#[test]
fn the_secret_below_is_kept() {
    let mut world = yard(KnockStage::Quiet);
    call(&mut world, YEAR);
    world.clock.time = DUSK_START;
    let seen = live(&mut world, 45.0);
    assert_eq!(seen.rockets, ROCKETS);
    assert_eq!(seen.heard("Снизу ответили"), 0);
}

#[test]
fn nobody_misses_it_in_a_mine_or_with_friends() {
    let mut world = yard(KnockStage::Done);
    let camp = world.hero.position;
    world.hero.teleport(camp.offset(0.0, 24.0 * 60.0));
    call(&mut world, YEAR);
    world.clock.time = DUSK_START;
    assert_eq!(live(&mut world, 30.0).rockets, 0);
    assert!(!world.awaits_year(YEAR), "ждёт, пока котик поднимется");
    world.hero.teleport(camp);
    assert_eq!(live(&mut world, 40.0).rockets, ROCKETS);

    // Праздник один на всех, и слова слышит каждый.
    let mut world = yard(KnockStage::Done);
    let friend = world.join(Guest {
        uid: 52,
        player: PLAYER,
        purse: Purse::default(),
        book: Lands::default(),
        album: Lands::default(),
        laurels: [0; 5],
        sower: Sower::default(),
        look: None,
        sewn: Default::default(),
    });
    world.pass_turn(friend);
    assert!(call(&mut world, YEAR));
    world.pass_turn(0);
    assert!(!call(&mut world, YEAR));
    world.share_turn();
    world.clock.time = DUSK_START;
    let mut heard = [0; 2];
    for _ in 0..45 * 60 {
        world.step();
        for (seat, count) in [0, friend].into_iter().zip(&mut heard) {
            world.pass_turn(seat);
            *count += world
                .said
                .drain(..)
                .filter(|line| line.contains("Бьёт двенадцать"))
                .count();
        }
        world.share_turn();
    }
    assert_eq!(heard, [1, 1]);
}

#[test]
fn the_calendar_knows_the_holiday() {
    let year = |number| Date::of_world(number).unwrap().new_year();
    assert_eq!(year(2026_12_30), None);
    assert_eq!(year(2026_12_31), Some(2027));
    assert_eq!(year(2027_01_01), Some(2027));
    assert_eq!(year(2027_01_14), Some(2027));
    assert_eq!(year(2027_01_15), None);
}

#[test]
fn a_workshop_has_no_holidays() {
    let world = GameWorld::new_workshop(31337, Biome::Meadow, PLAYER, 1);
    assert!(!world.awaits_year(YEAR));
}
