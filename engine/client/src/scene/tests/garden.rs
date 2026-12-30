//! «Звёздный сад» глазами игрока: вступление, рецепты и главы, которые написал автор мира, — на языке игрока.
use super::{
    proof::{proofread, Proof},
    *,
};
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
