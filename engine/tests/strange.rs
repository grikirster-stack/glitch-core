//! Горные козы и странные существа глазами игрока: где живут, когда приходят и чего боятся. Как они ходят и
//! выглядят в каждом кадре, сверяет с Godot `verify_strange`.

use mur_glitch_core::{
    goats::Goats,
    math::Vec2,
    skills::Skills,
    strange::{Kind, Strange},
    terrain::Biome,
    world::{GameWorld, Player, STEP},
    worldgen::PlantKind,
};

const NOON: f64 = 0.3;
const MIDNIGHT: f64 = 0.9;

fn world(biome: Biome) -> GameWorld {
    let player = Player {
        hotbar: 10,
        skills: Skills::default(),
        auto_step: false,
    };
    let mut world = GameWorld::new(31337, biome, player);
    world.clock.time = NOON;
    world
}

/// Столько секунд мир стоит, а существа живут.
fn live(strange: &mut Strange, world: &GameWorld, seconds: f64) {
    let hero = Some(world.hero.position);
    let steps = (seconds / STEP).round() as usize;
    (0..steps).for_each(|_| strange.step(world, hero, STEP));
}

/// Сколько секунд прошло, пока не пришли гости. `None` — за четыре минуты никто.
fn wait(strange: &mut Strange, world: &GameWorld) -> Option<f64> {
    let came = (1..240).find(|_| {
        live(strange, world, 1.0);
        !strange.beings.is_empty()
    });
    came.map(f64::from)
}

#[test]
fn guests_come_by_day_and_watch_from_afar() {
    let world = world(Biome::Meadow);
    for luck in 0..8 {
        let mut strange = Strange::new(luck);
        let came = wait(&mut strange, &world).expect("днём придут");
        assert!((80.0..=165.0).contains(&came), "ждали {came} с");
        let gap = (strange.beings[0].at.x() - world.hero.position.x()).abs();
        assert!(
            (7.0 * 16.0..15.0 * 16.0).contains(&gap),
            "сели в {gap} точках"
        );
        // Насмотрелись — ушли.
        live(&mut strange, &world, 24.0);
        assert!(strange.beings.is_empty());
    }
}

#[test]
fn nobody_comes_at_night_or_to_a_house() {
    let mut night = world(Biome::Meadow);
    night.clock.time = MIDNIGHT;
    let mut home = world(Biome::Meadow);
    home.hero.indoors = true;
    for world in [night, home] {
        let mut strange = Strange::new(1);
        strange.hurry();
        assert_eq!(wait(&mut strange, &world), None);
    }
}

/// Гости с надувашкой: её номер среди них.
fn with_bloat(world: &GameWorld) -> (Strange, usize) {
    let mut lucks = 0..100;
    let found = lucks.find_map(|luck| {
        let mut strange = Strange::new(luck);
        strange.hurry();
        live(&mut strange, world, 0.1);
        let mut beings = strange.beings.iter();
        let bloat = beings.position(|being| matches!(being.kind, Kind::Mak | Kind::Roza))?;
        Some((strange, bloat))
    });
    found.expect("кто-нибудь придёт с надувашкой")
}

#[test]
fn puffers_blow_a_bloat_up() {
    let world = world(Biome::Meadow);
    let (mut strange, bloat) = with_bloat(&world);
    let air = |strange: &Strange| strange.beings[bloat].numbers()[7];
    assert_eq!(air(&strange), 0.0, "пришла сдутой");
    live(&mut strange, &world, 4.0);
    assert_eq!(air(&strange), 1.0);
}

/// Котик спугнул надувашку, когда пыхтун уже набирал воздух. Раньше она надувалась под землёй и не уходила
/// никогда, а новые гости её ждали.
#[test]
fn a_leaving_bloat_does_not_stay_underground() {
    let mut world = world(Biome::Meadow);
    let (mut strange, bloat) = with_bloat(&world);
    live(&mut strange, &world, 1.0);
    let away = world.hero.position;
    let side = (strange.beings[bloat].at.x() - away.x()).signum();
    // Ближе к ней, чем к пыхтунам: те сидят дальше.
    world.hero.position = strange.beings[bloat].at.offset(-side * 45.0, -11.0);
    live(&mut strange, &world, 0.2);
    world.hero.position = away;
    live(&mut strange, &world, 24.0);
    assert!(strange.beings.is_empty(), "{:?}", strange.beings);
}

#[test]
fn a_nest_has_a_guard_who_hides_from_the_cat_and_sleeps_at_night() {
    let mut world = world(Biome::City);
    let mut nests = world.plants.iter();
    let nest = nests.find(|plant| plant.kind == PlantKind::Nest && plant.alive);
    let nest = nest.expect("в городе есть гнёзда").root;
    let mut strange = Strange::new(1);
    let mut out = |world: &GameWorld| {
        live(&mut strange, world, 1.0);
        let is_near = |at: Vec2| at.distance_to(nest) < 40.0;
        let guard = strange.beings.iter().find(|being| is_near(being.at));
        guard.map(|guard| guard.numbers()[5])
    };
    world.hero.position = nest.offset(-200.0, -11.0);
    assert_eq!(out(&world), Some(1.0), "греет кладку");
    world.hero.position = nest.offset(-30.0, -11.0);
    assert_eq!(out(&world), Some(0.0), "нырнул");
    world.hero.position = nest.offset(-200.0, -11.0);
    world.clock.time = MIDNIGHT;
    assert_eq!(out(&world), Some(0.0), "ночью спит под землёй");
    world.hero.position = nest.offset(-900.0, -11.0);
    assert_eq!(out(&world), None, "отсюда гнезда не видно");
}

#[test]
fn goats_live_on_the_peaks_of_the_mountains() {
    for biome in Biome::ALL {
        let herd = Goats::new(&world(biome)).list.len();
        assert_eq!(herd > 0, biome == Biome::Mountains, "{}", biome.id());
    }
    let world = world(Biome::Mountains);
    let mut goats = Goats::new(&world);
    let space = world.space();
    for step in 0..3600 {
        goats.step(&world, None, STEP);
        for goat in &goats.list {
            let at = goat.at();
            let near = |peak: &&mur_glitch_core::worldgen::Cell| {
                (f64::from(peak.x) * 16.0 - at.x()).abs() <= 15.0 * 16.0
            };
            assert!(
                world.land.peaks.iter().any(|peak| near(&peak)),
                "ушла от вершины"
            );
            let stands = goat.numbers()[5] < 0.0;
            let ground = space.def_at(at.offset(0.0, 1.0)).solid;
            assert!(!stands || ground, "шаг {step}: висит в воздухе");
        }
    }
}

#[test]
fn a_goat_bleats_and_jumps_away_from_the_cat() {
    let world = world(Biome::Mountains);
    let mut goats = Goats::new(&world);
    let before = goats.list[0].at();
    let hero = before.offset(-30.0, -11.0);
    let cues = goats.step(&world, Some(hero), STEP);
    assert!(!cues.is_empty() && goats.list[0].bleats().is_some());
    (0..60).for_each(|_| {
        goats.step(&world, Some(hero), STEP);
    });
    assert!(goats.list[0].at().x > before.x);
}
