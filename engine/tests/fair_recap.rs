//! Строка ярмарки на карточке рассвета (tools/scenarios/fair_recap.gd).
use mur_glitch_core::{
    catalog::balance::NIGHT_END,
    fair::{Yard, ANGLER, MERCHANT},
    godot::Variant,
    legacy_save::LegacySave,
    skills::Skills,
    terrain::Biome,
    world::{work::Deal, Command, FairAct, FairRule, GameWorld, Input, Outcome, Player},
};

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};
const LEAD: &str = "Ярмарка: место 1 из 3 · за смену 18 очк.";

fn act(world: &mut GameWorld, act: FairAct) {
    let reply = world.fulfil(Command::Trade(Deal::Fair(act)));
    assert!(matches!(reply, Outcome::Trade(Some(Ok(_)))), "{reply:?}");
}

fn joined() -> GameWorld {
    let mut world = GameWorld::new(4242, Biome::Meadow, PLAYER);
    (world.clock.day, world.clock.time) = (2, 0.2);
    world.set_fair_rule(FairRule::Fair);
    assert!(world.fair_recap().is_empty());
    act(&mut world, FairAct::Join);
    world
}

/// Меняем книгу в сохранении. Места, раунды и вызовы считает сам мир.
fn book(world: &mut GameWorld, edit: impl Fn(&mut Yard)) {
    let mut data = world.save();
    let game = data.get_mut("game").unwrap();
    let fair = game.get_mut("neighbor_fair").unwrap();
    let Some(Variant::Array(rows)) = fair.get_mut("yards") else {
        panic!("нет таблицы дворов");
    };
    for row in rows {
        let mut yard = Yard::read(row).unwrap();
        edit(&mut yard);
        *row = yard.save();
    }
    *world = GameWorld::open(LegacySave { data }, PLAYER).unwrap();
    assert!(world.my_yard().is_some());
}

fn ready() -> GameWorld {
    let mut world = joined();
    book(&mut world, |yard| {
        yard.is_ready = true;
        yard.history = vec![if yard.id == MERCHANT { 15 } else { 18 }; 3];
    });
    world
}

/// Снежок заработал 18 очков. Дела и зарплаты — как в PAY сценария.
fn shift(world: &mut GameWorld, ours: i32) -> String {
    book(world, |yard| {
        let points = match yard.id {
            ANGLER => 18,
            MERCHANT => return,
            _ => ours,
        };
        yard.cash.income = match points {
            15 => [4, 0, 0],
            18 => [5, 0, 0],
            30 => [6, 3, 0],
            _ => unreachable!(),
        };
        yard.cash.wages = 1;
    });
    let day = world.clock.day;
    world.clock.time = NIGHT_END - 0.00001;
    world.play(Input::default());
    assert_eq!(world.clock.day, day + 1);
    world.fair_recap()
}

#[test]
fn rank_uses_the_average_but_shows_the_last_shift_and_counts_newcomers() {
    let mut world = joined();
    assert!(world.fair_recap().is_empty());
    book(&mut world, |yard| {
        if !yard.is_neighbor() {
            yard.history = vec![18];
        }
    });
    assert!(world.fair_recap().is_empty(), "один двор не занимает места");
    book(&mut world, |yard| {
        if yard.id == ANGLER {
            yard.history = vec![18; 3];
        }
    });
    assert_eq!(world.fair_recap(), LEAD);
    book(&mut world, |yard| {
        if !yard.is_neighbor() {
            yard.history = vec![0, 0, 30];
        }
    });
    assert_eq!(
        world.fair_recap(),
        "Ярмарка: место 2 из 3 · за смену 30 очк."
    );
    world.set_fair_rule(FairRule::Off);
    assert!(world.fair_recap().is_empty());
}

#[test]
fn only_the_neighbors_own_challenge_replaces_the_rank() {
    let mut world = ready();
    assert_eq!(
        shift(&mut world, 18),
        "Снежок вызывает тебя на вражду — ответь в журнале"
    );
    assert_eq!(shift(&mut world, 18), LEAD, "вызов без ответа истёк");
    act(&mut world, FairAct::Invite(ANGLER));
    assert_eq!(world.fair_recap(), LEAD);
}

fn feud() -> GameWorld {
    let mut world = ready();
    act(&mut world, FairAct::Invite(ANGLER));
    act(&mut world, FairAct::Accept(ANGLER));
    assert_eq!(world.fair_recap(), LEAD);
    assert_eq!(
        shift(&mut world, 18),
        "Вражда началась · Снежок. Сегодня первый раунд"
    );
    world
}

#[test]
fn the_round_then_the_final_result_then_the_rank() {
    let mut world = feud();
    assert_eq!(
        shift(&mut world, 30),
        "Вражда · Снежок: очки 30–18, победы 1–0"
    );
    assert_eq!(shift(&mut world, 30), "Вражда выиграна! Победы 2–0");
    assert_eq!(
        shift(&mut world, 30),
        "Ярмарка: место 1 из 3 · за смену 30 очк."
    );
}

#[test]
fn a_loss_is_not_replayed_when_the_book_is_older_than_the_world() {
    let mut world = feud();
    assert_eq!(
        shift(&mut world, 15),
        "Вражда · Снежок: очки 15–18, победы 0–1"
    );
    assert_eq!(shift(&mut world, 15), "Вражда проиграна: победы 0–2");
    // В другом краю прошли ещё четыре дня, а книга осталась прежней.
    world.clock.day += 4;
    book(&mut world, |_| {});
    assert_eq!(
        world.fair_recap(),
        "Ярмарка: место 2 из 3 · за смену 15 очк."
    );
}

#[test]
fn tied_wins_use_the_outcome_including_the_points_tiebreaker() {
    let mut world = feud();
    shift(&mut world, 30);
    shift(&mut world, 15);
    assert_eq!(shift(&mut world, 18), "Вражда выиграна! Победы 1–1");

    let mut world = feud();
    shift(&mut world, 18);
    shift(&mut world, 18);
    assert_eq!(shift(&mut world, 18), "Вражда вничью: победы 0–0");
}
