//! Починка щелчком: правая кнопка с камнем в лапе чинит помятый сундук, а не открывает его.
use super::*;
use crate::scene::{
    crew::tests::{at, dent, look, yard},
    Press,
};
use mur_glitch_core::{
    art::SIZE,
    catalog::Machine,
    inventory::Stack,
    world::{Building, STEP},
};

/// На сколько точек середина облачка с камнем и молотком выше середины самой постройки.
const CLOUD: i32 = 21;

fn chest(scene: &mut Scene) -> &mut Building {
    let i = scene.world.building_at(at(2)).unwrap();
    &mut scene.world.buildings[i]
}

/// Двор с помятым сундуком в двух клетках справа. В лапе уголь, в соседней ячейке столько камней.
fn dented(hp: f64, stones: u32) -> Scene {
    let mut scene = yard(&[(Machine::Chest, 2)]);
    scene.world.bag.slots[0] = Stack::new(Item::COAL, 1);
    scene.world.bag.slots[1] = Stack::new(Item::STONE, stones);
    dent(&mut scene, 2);
    chest(&mut scene).hp = hp;
    look(&mut scene, 2, 0.1, &[]);
    scene
}

/// Щелчок на столько точек выше середины сундука: кнопку держат столько секунд, а потом отпускают.
fn click(scene: &mut Scene, up: i32, seconds: f64) {
    let (left, top) = scene.corner();
    let Cell { x, y } = at(2);
    let middle = |cell: i32| cell * SIZE + SIZE / 2;
    let at = (middle(x) - left, middle(y) - up - top);
    assert!(scene.click(at, true), "это дело клавиши E");
    let hold = scene.is_holding();
    for _ in 0..(seconds / STEP).ceil() as usize {
        let press = Press {
            at,
            hold,
            ..Press::default()
        };
        scene.step(|_| false, press);
    }
    look(scene, 2, 0.05, &[]);
}

/// Прочность сундука и сколько камней осталось.
fn left(scene: &mut Scene) -> (f64, u32) {
    (chest(scene).hp, scene.world.bag.count_of(Item::STONE))
}

fn says(scene: &Scene, words: &str) -> bool {
    let notes = scene.notes.notes();
    notes.iter().any(|note| note.text.contains(words))
}

#[test]
fn a_held_button_mends_the_whole_chest_and_does_not_open_it() {
    let mut scene = dented(20., 9);
    scene.select(1);
    click(&mut scene, 0, 0.1);
    assert_eq!(left(&mut scene), (40., 8), "первый камень ложится сразу");
    assert!(!chest(&mut scene).broken);
    click(&mut scene, 0, 3.);
    assert_eq!(left(&mut scene), (100., 5));
    assert!(!scene.has_window());

    // Щёлкнули вдогонку — это ещё о починке, а через секунду сундук снова просто сундук.
    click(&mut scene, 0, 0.1);
    assert!(!scene.has_window() && !scene.is_holding());
    look(&mut scene, 2, 1.1, &[]);
    click(&mut scene, 0, 0.1);
    assert!(scene.has_window());
    assert_eq!(left(&mut scene), (100., 5));
}

#[test]
fn every_click_lays_a_stone_until_they_run_out() {
    let mut scene = dented(20., 2);
    scene.select(1);
    for (hp, stones) in [(40., 1), (60., 0), (60., 0)] {
        click(&mut scene, 0, 0.05);
        look(&mut scene, 2, 0.3, &[]);
        assert_eq!(left(&mut scene), (hp, stones));
    }
    assert!(!scene.has_window(), "щёлкали очередью");
}

#[test]
fn a_click_on_the_cloud_takes_a_stone_wherever_it_lies() {
    // Камень рядом, потом в глубине рюкзака: оттуда он меняется местами с углём.
    for (slot, paw) in [(1, 1), (14, 0)] {
        let mut scene = dented(20., 5);
        scene.world.bag.slots.swap(1, slot);
        click(&mut scene, CLOUD, 0.1);
        assert_eq!(left(&mut scene), (40., 4));
        let bag = &scene.world.bag;
        assert_eq!(bag.selected, paw);
        assert_eq!(bag.selected_stack().item, Item::STONE);
        assert_eq!(bag.count_of(Item::COAL), 1);
        assert!(!scene.has_window());
    }
}

#[test]
fn without_a_stone_the_cloud_says_what_mends_and_the_chest_still_opens() {
    let mut scene = dented(20., 0);
    click(&mut scene, CLOUD, 0.1);
    assert!(says(&scene, "Чинят камнем или хламом"));
    assert!(!scene.has_window() && !scene.is_holding());
    click(&mut scene, 0, 0.1);
    assert!(scene.has_window());
    assert_eq!(left(&mut scene), (20., 0));
}

#[test]
fn from_afar_the_cat_is_asked_to_come_closer() {
    let mut scene = dented(20., 5);
    scene.select(1);
    let afar = at(-2);
    scene.world.hero.position = center((afar.x, afar.y)).offset(0., -3.);
    look(&mut scene, 2, 0.1, &[]);
    for up in [0, CLOUD] {
        click(&mut scene, up, 0.5);
    }
    assert!(says(&scene, "Подойди ближе"));
    assert_eq!(left(&mut scene), (20., 5));
}
