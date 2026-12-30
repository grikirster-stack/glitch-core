//! «Звёздный сад» глазами игрока: где его выбирают, как он зовётся в списке миров и что о нём рассказал автор — на
//! языке игрока.
use super::{
    language::{is_russian, LANGUAGES},
    proof::{keep, proofread, Proof},
    *,
};
use crate::{scene::Trip, text};
use mur_glitch_core::{
    godot::Variant,
    world::{
        save::{decode, encode},
        WorldFile,
    },
};

/// Котик впервые в саду, рядом с настоятельницей. В рюкзаке всего понемногу, а в журнале две главы.
fn garden() -> Scene {
    let player = worlds::player(&Profile::read(&ConfigFile::default()), Device::Keys);
    let file = WorldFile::read(include_str!("../../../../../worlds/star_garden.json")).unwrap();
    let mut world = file.found(31337, player);
    world.give_kit();
    let goods = [
        Item::SAND,
        Item::GLASS,
        Item::FLOWER,
        Item::CUSTOM_5,
        Item::CUSTOM_6,
    ];
    for item in goods {
        let left = world.bag.add(&world.catalog, Stack::new(item, 12));
        assert!(left.is_empty());
    }
    world.explored.fill(1);
    world.hero.position = world.villagers[0].home.offset(-26., 0.);
    let mut saved = decode(&encode(&world.save())).unwrap();
    let mut diary = Variant::Nil;
    diary.set("read_chapters", Variant::from_iter([0i64, 3]));
    saved.data.set("tech", diary);
    let world = GameWorld::open(saved, player).unwrap();
    let gallery = Gallery::of(&world.catalog, &mut None);
    Scene::new(gallery, world, Look(0), None)
}

/// Что лента скажет тому, кто здесь впервые.
fn welcome(scene: &mut Scene) -> Vec<String> {
    scene.introduce(vec!["Мир дня 30 декабря".into()]);
    let notes = scene.notes.notes().iter();
    notes.map(|note| note.original().to_owned()).collect()
}

#[test]
fn the_author_tells_about_his_world_instead_of_the_usual_story() {
    let mut scene = garden();
    let told = welcome(&mut scene);
    assert_eq!((told.len(), told[0].as_str()), (5, "Мир «Звёздный сад»"));
    assert!(told[1].starts_with("Звёздный сад — остров среди планет"));
    assert!(told[4].ends_with("подойди и нажми E."), "{told:?}");
    scene.play_with(Device::Gamepad);
    proof::hush(&mut scene);
    let told = welcome(&mut scene);
    assert!(told[4].ends_with("подойди и нажми X."), "{told:?}");

    let told = welcome(&mut terrace());
    assert_eq!(told[0], "Мир дня 30 декабря");
    assert!(told[1].starts_with("Мурра, планета котиков."));
}

#[test]
fn the_garden_speaks_the_players_language() {
    proofread(Proof::new("garden"), garden, |scene, look| {
        welcome(scene);
        look(scene, "intro");
        proof::hush(scene);
        scene.choose(Action::Journal);
        look(scene, "journal");
        scene.choose(Action::Journal);
        scene.choose(Action::Bag);
        look(scene, "bag");
    });
}

/// Страница сада на карте нового мира: за последним краем, то есть сразу слева от первого.
fn page(name: &str, home: Device) -> Trip {
    let mut trip = Trip::new(name, home);
    trip.app.toggle_atlas();
    trip.press(Action::Left);
    assert_eq!(trip.app.summary(), "seed=31337 biome=8");
    trip
}

#[test]
fn the_garden_stands_after_the_eight_lands() {
    let mut trip = page("garden-page", Device::Keys);
    trip.press(Action::Left);
    assert_eq!(trip.app.summary(), "seed=31337 biome=7");
    trip.press(Action::Right);
    trip.press(Action::Right);
    assert_eq!(trip.app.summary(), "seed=31337 biome=0");
    trip.press(Action::Left);
    // «Номер» меняет мир, а сад остаётся садом.
    trip.press(Action::Place);
    assert_eq!(trip.app.summary(), "seed=4242 biome=8");
    trip.press(Action::Enter);
    trip.live(0.1);
    assert!(trip.said("Мир «Звёздный сад»") && !trip.said("Мурра, планета котиков"));
    let world = &trip.scene().world;
    assert_eq!((world.land.seed, world.land.biome), (4242, Biome::Meadow));
    assert!(world.rules().gravity < 1. && world.host_title() == Some(&world.title));

    // И записан он садом, и среди своих миров его видно.
    trip.scene().touched = true;
    trip.app.leave();
    trip.app.toggle_atlas();
    assert_eq!(trip.app.summary(), "own=0 day=1 seed=4242 biome=8");
    assert!(trip.app.own[0].ends_with("s_Звёздный_сад.mgw"));
    trip.press(Action::Enter);
    trip.live(0.1);
    assert!(trip.said("Забег загружен") && trip.scene().world.rules().gravity < 1.);
}

#[test]
fn the_pages_of_new_worlds_read_and_fit_in_every_language() {
    let mut wrong = Vec::new();
    for home in [Device::Keys, Device::Touch, Device::Gamepad] {
        for code in ["ru"].into_iter().chain(LANGUAGES) {
            let mut read = |trip: &Trip, page: &str| {
                let place = format!("page-{page}-{code}-{home:?}");
                let size @ (wide, tall) = trip.app.frame.size;
                let mut dots = vec![0; (wide * tall) as usize];
                let start = dots.as_ptr() as usize;
                let labels = text::labels(|| trip.app.render(&mut dots));
                keep(&place, &dots, size);
                let clashes = text::clashes(&labels, start, size).into_iter();
                wrong.extend(clashes.map(|clash| format!("{place}: {clash}")));
                let words: Vec<_> = labels.into_iter().map(|label| label.words).collect();
                let left = words.iter().filter(|line| is_russian(line) && code != "ru");
                wrong.extend(left.map(|line| format!("{place}: по-русски «{line}»")));
                words
            };
            let mut trip = Trip::new(&format!("garden-pages-{code}-{home:?}"), home);
            let own = trip.app.worlds.clone();
            worlds::set(&own, "ui", "language", Variant::String(code.into())).unwrap();
            // Над «Играть» сказано, где начинается история.
            trip.app.toggle_atlas();
            let lang = crate::tr::Lang::from_code(code);
            for (name, tale) in [
                ("meadow", "История начинается здесь"),
                ("snow", "История ждёт в Мурграде"),
            ] {
                let words = read(&trip, name);
                let tale = lang.text(tale);
                assert!(words.iter().any(|line| line == tale), "{words:?}");
                trip.press(Action::Right);
            }
            trip.app.toggle_atlas();
            trip.app.toggle_atlas();
            trip.press(Action::Left);
            for seed in ["31337", "4242", "12345"] {
                let words = read(&trip, seed);
                assert!(words.iter().any(|line| line == seed), "{words:?}");
                trip.press(Action::Place);
            }
            trip.press(Action::Enter);
            trip.live(0.1);
            trip.scene().touched = true;
            trip.app.leave();
            trip.app.toggle_atlas();
            read(&trip, "own");
        }
    }
    assert!(wrong.is_empty(), "\n{}", wrong.join("\n"));
}
