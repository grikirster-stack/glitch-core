//! Полка «Хозяйство»: доска на мониторе и на телефоне, дорога со строки, покупки и колокольчик.
use super::*;
use crate::{
    pad::{Key, Round},
    scene::tests::live,
};
use mur_glitch_core::{
    catalog::Machine,
    inventory::Stack,
    math::Vec2,
    sound::Sound,
    world::{
        work::{Deal, Mark, Row},
        Desk, FairAct, Work,
    },
    worldgen::Cell,
};

const FLOOR: i32 = 13;
/// Она дальше, чем видно котику.
const CART: Cell = Cell { x: 80, y: FLOOR };

/// Площадка, где у котика всего понемногу: работники, копилка, прилавок, почта и заказ. Зовёт
/// одна тележка: сундука за спиной у неё нет.
fn farmer(device: Device) -> Scene {
    let mut scene = reader(&[], 0, device);
    let world = &mut scene.world;
    world.hero.position = Vec2::new(1608., f64::from(FLOOR * 16 + 5));
    for (kind, x) in [
        (Machine::Cart, CART.x),
        (Machine::Chest, 96),
        (Machine::Basket, 97),
        (Machine::Bench, 122),
        (Machine::Pail, 104),
        (Machine::Stall, 108),
        (Machine::Mail, 112),
        (Machine::OrderBox, 118),
    ] {
        world.build(kind, Cell { x, y: FLOOR }).unwrap();
    }
    for building in &mut world.buildings {
        if let Work::Pail(pail) = &mut building.work {
            pail.fish = 30;
        }
    }
    world.bag.seen.insert(Item::COAL);
    let boxed = world.building_at(Cell { x: 118, y: FLOOR }).unwrap();
    world.choose_order(boxed, 0, Item::COAL);
    let chest = world.building_at(Cell { x: 96, y: FLOOR }).unwrap();
    let slots = &mut world.buildings[chest].chest.as_mut().unwrap().slots;
    slots[0] = Stack::new(Item::COAL, 7);
    for _ in 0..3 {
        let (place, words) = world.hire(world.hero.position);
        assert!(place.is_some(), "{words}");
    }
    live(&mut scene, 3.);
    scene
}

/// Номер первой строки, которая подходит.
fn find(scene: &Scene, fits: impl Fn(&Row) -> bool) -> usize {
    let rows = (0..).map_while(|number| scene.farm_row(number));
    let mut rows = rows.enumerate();
    rows.find(|(_, row)| fits(row)).unwrap().0
}

/// Долистать доску до строки и нажать на неё.
fn push(scene: &mut Scene, number: usize) -> Row {
    let row = scene.farm_row(number).unwrap().clone();
    scene.scroll_window(-99);
    while place(scene, Spot::Row(number)).is_none() {
        scene.scroll_window(1);
    }
    let area = place(scene, Spot::Row(number)).unwrap();
    click(scene, area);
    row
}

/// Кнопка журнала на экране.
fn tap_diary(scene: &mut Scene) {
    let Round { x, y, .. } = scene.pad.key(Key::Diary);
    scene.put_finger(9, (x, y));
    scene.lift_finger(9);
}

fn card(scene: &Scene) -> String {
    let card = scene.now.card.as_ref().unwrap();
    format!("{} | {}", card.text, card.title)
}

#[test]
fn a_busy_board_fits_and_the_frame_walks_all_over_it() {
    for device in [Device::Keys, Device::Touch] {
        let mut scene = farmer(device);
        scene.choose(Action::Journal);
        scene.open_shelf(Shelf::Farm);
        let (mut pages, mut seen) = (1, Vec::new());
        loop {
            check(&scene);
            reach(&mut scene);
            let spots = scene.journal_spots(journal(&scene)).into_iter();
            seen.extend(spots.filter_map(|(spot, _)| match spot {
                Spot::Row(row) => Some(row),
                _ => None,
            }));
            let first = journal(&scene).first;
            let turn = place(&scene, Spot::Turn).unwrap();
            click(&mut scene, turn);
            if journal(&scene).first < first {
                break;
            }
            pages += 1;
        }
        assert!(pages > 1, "двор умещается и так");
        let rows = (0..).map_while(|number| scene.farm_row(number));
        let live = rows.filter(|row| row.cell.is_some() || row.deal.is_some());
        seen.sort_unstable();
        seen.dedup();
        assert_eq!(seen.len(), live.count(), "до каких-то строк не долистать");
    }
}

#[test]
fn a_row_closes_the_journal_and_the_card_leads_to_the_building() {
    let mut scene = farmer(Device::Keys);
    scene.choose(Action::Journal);
    scene.open_shelf(Shelf::Farm);
    let asks = find(&scene, |row| row.mark == Mark::Asks);
    assert_eq!(scene.farm_row(asks).unwrap().cell, Some(CART));
    let row = push(&mut scene, asks);
    assert!(!scene.has_window());
    live(&mut scene, 0.1);
    assert_eq!(
        card(&scene),
        format!("Зовёт: {} | {}", row.title(), row.text)
    );

    // Журнал помнит, на чём его закрыли, и к постройке, которая не зовёт, тоже ведёт.
    scene.choose(Action::Journal);
    assert_eq!(journal(&scene).shelf, Shelf::Farm);
    let calm = find(&scene, |row| {
        row.mark != Mark::Asks && row.cell.is_some() && row.deal.is_none()
    });
    let row = push(&mut scene, calm);
    live(&mut scene, 0.1);
    assert!(card(&scene).starts_with(&format!("Дорога: {}", row.title())));
    live(&mut scene, 21.);
    assert!(
        !card(&scene).starts_with("Дорога"),
        "двадцать секунд прошли"
    );
}

#[test]
fn a_finger_that_scrolls_the_board_buys_nothing_and_a_tap_does() {
    let mut scene = farmer(Device::Touch);
    scene.choose(Action::Journal);
    scene.open_shelf(Shelf::Farm);
    let deal = find(&scene, |row| matches!(row.deal, Some(Deal::Lesson { .. })));
    let fish = |scene: &Scene| {
        let mut pails = scene.world.buildings.iter();
        let fish = pails.find_map(|building| match &building.work {
            Work::Pail(pail) => Some(pail.fish),
            _ => None,
        });
        fish.unwrap()
    };
    let before = fish(&scene);
    while place(&scene, Spot::Row(deal)).is_none() {
        scene.scroll_window(1);
    }
    let area = place(&scene, Spot::Row(deal)).unwrap();
    let ((left, top), (x, y)) = (scene.shape.stage(), area.middle());
    scene.press_window((left + x, top + y), false, false);
    scene.slide_window((left + x, top + y - 60));
    scene.release_window();
    assert_eq!(fish(&scene), before);

    let row = push(&mut scene, deal);
    assert!(row.name.starts_with("Научить"), "{}", row.name);
    assert!(fish(&scene) < before && scene.touched);
    let told = |scene: &Scene| journal(scene).told.clone().unwrap_or_default().0;
    assert!(told(&scene).contains("выучился"), "{}", told(&scene));
    live(&mut scene, 5.);
    assert_eq!(told(&scene), "");
}

#[test]
fn a_card_about_the_lesson_opens_the_board_on_it() {
    let lesson = |scene: &Scene| {
        find(scene, |row| {
            row.deal.is_some() && row.name.starts_with("Научить")
        })
    };
    for device in [Device::Keys, Device::Touch] {
        let mut scene = farmer(device);
        // За спиной у тележки встал сундук: котика зовут только на учёбу.
        let behind = Cell {
            x: CART.x - 1,
            ..CART
        };
        scene.world.build(Machine::Chest, behind).unwrap();
        live(&mut scene, 62.);
        assert_eq!(card(&scene), "Научи работника | Рыбок хватает на учёбу");
        let [text, caption] = scene.card_words().unwrap();
        assert_eq!(text, "Научи работника");
        assert_eq!(caption, "Нажми [J] или на карточку");

        let [x, y, ..] = scene.card_area().unwrap();
        assert!(scene.press_card((x + 9, y + 9)));
        assert_eq!(journal(&scene).shelf, Shelf::Farm);
        assert!(place(&scene, Spot::Row(lesson(&scene))).is_some());
        check(&scene);
        scene.close_window();

        // И клавишей журнала.
        scene.choose(Action::Journal);
        let area = place(&scene, Spot::Row(lesson(&scene))).unwrap();
        click(&mut scene, area);
        scene.choose(Action::Journal);
        live(&mut scene, 0.3);
        assert!(!card(&scene).starts_with("Научи"), "первый уже учён");
        scene.choose(Action::Journal);
        assert_eq!(journal(&scene).first, 0);
    }
}

#[test]
fn the_first_button_joins_the_fair_and_the_seats_appear() {
    for device in [Device::Keys, Device::Touch] {
        let mut scene = farmer(device);
        scene.open_desk(Desk::Fair);
        assert!(place(&scene, Spot::Row(0)).is_some(), "кнопку видно сразу");
        let row = push(&mut scene, 0);
        assert_eq!(row.deal, Some(Deal::Fair(FairAct::Join)));
        assert!(scene.world.my_yard().is_some() && scene.touched);
        let page = scene.journal_page(journal(&scene));
        let ranks = page
            .1
            .iter()
            .position(|line| matches!(line.part, Some(Part::Ranks)));
        assert!(
            ranks.is_some_and(|line| line < page.2),
            "места дворов на первой странице"
        );
        let is_join = |row: &Row| row.deal == Some(Deal::Fair(FairAct::Join));
        assert!(
            !is_join(scene.farm_row(0).unwrap()),
            "второй раз не вступают"
        );
        check(&scene);
        reach(&mut scene);
        scene.shot();
    }
}

#[test]
fn the_bell_rings_for_a_far_call_and_opens_the_board() {
    let mut scene = farmer(Device::Keys);
    assert!(scene.bell_area().is_some());
    let rings = |scene: &Scene| {
        let bells = scene.cues.iter();
        bells.filter(|cue| cue.sound == Sound::GondolaBell).count()
    };
    live(&mut scene, 6.);
    assert_eq!(rings(&scene), 0, "с этими зовами мир и открылся");
    // Котик ушёл, а рыбки кончились.
    scene.world.hero.position.x += 400.;
    for building in &mut scene.world.buildings {
        if let Work::Pail(pail) = &mut building.work {
            pail.fish = 0;
        }
    }
    live(&mut scene, 6.);
    assert_eq!(rings(&scene), 1);
    assert!(
        card(&scene).starts_with("Зовёт: Копилка | "),
        "{}",
        card(&scene)
    );

    let [x, y, wide, tall] = scene.bell_area().unwrap();
    assert!(!scene.press_bell((x - 1, y)));
    assert!(scene.press_bell((x + wide / 2, y + tall / 2)));
    assert_eq!(journal(&scene).shelf, Shelf::Farm);

    // На телефоне колокольчика нет, а кнопка журнала сразу открывает доску.
    let mut scene = farmer(Device::Touch);
    assert!(scene.bell_area().is_none());
    tap_diary(&mut scene);
    assert_eq!(journal(&scene).shelf, Shelf::Farm);

    // Никто не зовёт — журнал открывается на дневнике.
    let mut scene = reader(&[], 0, Device::Touch);
    live(&mut scene, 3.);
    tap_diary(&mut scene);
    assert_eq!(journal(&scene).shelf, Shelf::Diary);
}

/// Доска двора на языке игрока: работники, учёба, рыбки, ярмарка и ответы на покупки.
#[test]
fn the_board_speaks_every_language() {
    use crate::scene::tests::proof::{proofread, Proof};
    let begin = || farmer(Device::Keys);
    proofread(Proof::new("farm"), begin, |scene, look| {
        scene.open_desk(Desk::Fair);
        for page in 0.. {
            look(scene, &format!("page{page}"));
            let Some(turn) = place(scene, Spot::Turn) else {
                break;
            };
            let first = journal(scene).first;
            click(scene, turn);
            if journal(scene).first <= first {
                break;
            }
        }
        let lesson = find(scene, |row| matches!(row.deal, Some(Deal::Lesson { .. })));
        push(scene, lesson);
        look(scene, "lesson");
        let join = find(scene, |row| row.deal == Some(Deal::Fair(FairAct::Join)));
        push(scene, join);
        look(scene, "join");
        live(scene, 0.5);
        scene.open_desk(Desk::Fair);
        look(scene, "joined");
    });
}
