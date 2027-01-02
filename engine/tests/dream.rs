//! Сны котика: снится то, что он уже узнал, а каждый третий раз — что дальше. Чего он ещё не знает, того и во сне нет.
use mur_glitch_core::{
    daily::Date,
    godot::Variant,
    legacy_save::LegacySave,
    lore::Page,
    skills::Skills,
    terrain::Biome,
    world::{Dream, GameWorld, KnockStage, Picto, Player, Token},
};
use std::collections::BTreeSet;

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};
const MORNING: f64 = 0.3;

fn world() -> GameWorld {
    let mut world = GameWorld::new(31337, Biome::Meadow, PLAYER);
    world.clock.time = MORNING;
    world
}

/// Тот же мир с правками в файле.
fn reopened(world: &GameWorld, edit: impl FnOnce(&mut Variant)) -> GameWorld {
    let mut data = world.save();
    edit(&mut data);
    GameWorld::open(LegacySave { data }, PLAYER).unwrap()
}

fn read(world: &GameWorld, pages: &[Page]) -> GameWorld {
    let pages = pages.iter().map(|page| page.number());
    reopened(world, |data| {
        let diary = data.get_mut("tech").unwrap();
        diary.set("read_chapters", Variant::from_iter(pages));
    })
}

#[test]
fn before_any_letter_he_dreams_of_the_one_who_knocks() {
    let mut world = world();
    let evening = Dream::Ahead(Token::Picto(Picto::Moon));
    let dreams: Vec<_> = (0..6).map(|number| world.dream(number).unwrap()).collect();
    let knocks = [Dream::Knock(1), Dream::Knock(2), evening];
    assert_eq!(dreams, [knocks, knocks].concat());
    // Снизу ответили — и снится уже другое: утро.
    world.knock.stage = KnockStage::Answered;
    assert_ne!(world.dream(2), Some(evening));
}

#[test]
fn he_dreams_only_of_what_he_has_read() {
    let known = [
        Page::Chapter(1),
        Page::Letter { land: 0, part: 0 },
        Page::Letter { land: 2, part: 1 },
    ];
    let mut world = read(&world(), &known);
    let mut seen = BTreeSet::new();
    for day in 1..5 {
        world.clock.day = day;
        for number in 0..12 {
            match world.dream(number).unwrap() {
                Dream::Page(page) => {
                    assert!(known.contains(&page), "{page:?}");
                    seen.insert(page.number());
                }
                dream => assert!(
                    matches!(dream, Dream::Ahead(_)) && number % 3 == 2,
                    "{number}: {dream:?}"
                ),
            }
        }
    }
    assert_eq!(seen.len(), known.len(), "приснилось всё");
    // Каждую ночь начинается с другого.
    let first = |world: &mut GameWorld, day| {
        world.clock.day = day;
        world.dream(0)
    };
    assert_ne!(first(&mut world, 1), first(&mut world, 2));
}

/// Строчка сказки снится та, что друг уже рассказал. Второй сказки ещё только две.
#[test]
fn friends_from_the_stars_tell_their_lines_again() {
    let world = reopened(&world(), |data| {
        let mut afar = Variant::Nil;
        afar.set("friends", (0..9).map(Variant::Int).collect::<Variant>());
        data.get_mut("game").unwrap().set("afar", afar);
    });
    let dreams = (0..60).filter_map(|number| world.dream(number));
    let told: BTreeSet<_> = dreams
        .filter_map(|dream| match dream {
            Dream::Tale(round, line) => Some((round, line)),
            _ => None,
        })
        .collect();
    let all = (0..7).map(|line| (0, line)).chain([(1, 0), (1, 1)]);
    assert_eq!(told, all.collect());
}

#[test]
fn where_there_is_no_story_he_sleeps_without_dreams() {
    let workshop = GameWorld::new_workshop(31337, Biome::Meadow, PLAYER, 1);
    let daily = GameWorld::of_day(Date::of_world(20_261_230).unwrap(), PLAYER);
    for world in [workshop, daily] {
        assert!((0..6).all(|number| world.dream(number).is_none()));
    }
}
