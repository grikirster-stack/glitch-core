//! Вещь в лапе и лента: о деле говорит тот, чьё оно, а о том, чего вещь не умеет, лента молчит.
use super::*;
use mur_glitch_core::{
    body::center,
    catalog::Place,
    paws::Hands,
    world::{Input, LightThread},
    worldgen::PlantKind,
};

/// Правая кнопка с этой вещью в лапе: земля через клетку от котика, над ней пусто.
fn use_held(item: Item) -> Vec<String> {
    let mut scene = terrace();
    scene.world.bag.slots[scene.world.bag.selected] = Stack::new(item, 3);
    let (x, y) = cell_of(scene.world.hero.position);
    scene.world.set_tile(x + 2, y + 1, Tile::DIRT.0);
    let hands = Hands {
        at: center((x + 2, y)),
        place: true,
        ..Hands::default()
    };
    scene.world.play(Input {
        hands,
        ..Input::default()
    });
    scene.news()
}

/// Салют из лапы взлетает и без слов. А лента при каждом говорила «Это пока не работает» — и углю, и кирке, и лыжам.
#[test]
fn a_thing_that_cannot_be_placed_says_nothing() {
    let catalog = terrace().world.catalog;
    let is_mute = |item: &&Item| {
        let def = catalog.item(**item);
        let is_used = def.food > 0. || **item == Item::CURE_CANDY;
        let is_sown = PlantKind::from_seed(**item).is_some();
        let is_petal = LightThread::from_petal(**item).is_some();
        matches!(def.place, Place::None) && !is_used && !is_sown && !is_petal
    };
    let mute: Vec<Item> = Item::collection().iter().filter(is_mute).copied().collect();
    for item in [Item::COAL, Item::FIREWORK, Item::SKIS] {
        assert!(mute.contains(&item), "{}", catalog.item_name(item));
    }
    for item in mute {
        let said = use_held(item);
        assert!(said.is_empty(), "{}: {said:?}", catalog.item_name(item));
    }
}

/// О семечке лента говорит один раз: посажено или почему здесь не растёт.
#[test]
fn a_seed_is_told_about_once() {
    for item in Item::collection() {
        let Some(kind) = PlantKind::from_seed(*item) else {
            continue;
        };
        let said = use_held(*item);
        let words = if kind == PlantKind::Palm {
            "Пальма растёт только на песке"
        } else {
            "Посажено!"
        };
        assert!(said.len() == 1 && said[0].starts_with(words), "{said:?}");
    }
}
