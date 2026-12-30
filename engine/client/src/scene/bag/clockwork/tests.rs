use super::*;
use crate::{
    scene::{
        tests::{live, terrace},
        Press,
    },
    screen::{Device, Screen},
    Action, App,
};
use mur_glitch_core::{
    art::SIZE,
    beams::STEPS,
    catalog::Machine,
    clockwork::{
        cards::{self, Card},
        tasks::Task,
        Tape, Why,
    },
    inventory::Stack,
    world::Phase,
};
use Cmd::{Else, End, If, Repeat, Step, Take, Turn};

/// Клетка пульта рядом с котиком на террасе.
const DESK_AT: Cell = Cell { x: 101, y: 13 };

/// Котик подошёл к пульту и нажал E.
fn desk() -> Scene {
    let mut scene = terrace();
    scene.world.build(Machine::Clockwork, DESK_AT).unwrap();
    live(&mut scene, 0.2);
    call(&mut scene);
    assert!(scene.has_window() && scene.clockwork.is_some() && !scene.window.open);
    scene
}

fn call(scene: &mut Scene) {
    let (left, top) = scene.corner();
    let at = (DESK_AT.x * SIZE + 8 - left, DESK_AT.y * SIZE + 8 - top);
    let press = Press {
        at,
        ..Press::default()
    };
    scene.step(|_| false, press);
    scene.step(|a| a == Action::Use, press);
}

fn area(scene: &Scene, key: Key) -> Area {
    let (keys, _) = scene.clockwork_keys().unwrap();
    let found = keys.iter().find(|(known, _)| *known == key);
    found.unwrap_or_else(|| panic!("нет кнопки {key:?}")).1
}

fn press(scene: &mut Scene, key: Key) -> Option<Wish> {
    let at = area(scene, key).middle();
    let wish = scene.press_window(at, false, false);
    scene.release_window();
    wish
}

fn tape(scene: &Scene) -> String {
    scene.console(DESK_AT).unwrap().tape.text()
}

fn note(scene: &Scene) -> &str {
    &scene.clockwork.as_ref().unwrap().note
}

fn caret(scene: &Scene) -> usize {
    scene.clockwork.as_ref().unwrap().caret
}

#[test]
fn a_tape_is_built_by_pressing_and_the_run_closes_the_window() {
    let mut scene = desk();
    scene.touched = false;
    press(&mut scene, Key::Cmd(Repeat(FEWEST)));
    press(&mut scene, Key::Cmd(Step));
    assert_eq!(
        (tape(&scene).as_str(), caret(&scene)),
        ("повтори 2, шаг, конец", 2)
    );
    assert!(scene.touched, "лента изменилась, и мир пора записать");
    assert_eq!(note(&scene), Step.help());

    // Второе нажатие на «повтори» — кругов больше, а сначала курсор встаёт за ним.
    press(&mut scene, Key::Slot(0));
    assert_eq!(
        (caret(&scene), note(&scene)),
        (1, Repeat(2).help().as_str())
    );
    press(&mut scene, Key::Slot(0));
    press(&mut scene, Key::Slot(0));
    assert_eq!(tape(&scene), "повтори 4, шаг, конец");
    assert!(note(&scene).starts_with("Повторов — 4."));
    for _ in 0..6 {
        press(&mut scene, Key::Slot(0));
    }
    assert_eq!(
        tape(&scene),
        "повтори 2, шаг, конец",
        "после девяти снова два"
    );

    // Правая кнопка и левая половина клетки ставят курсор перед ней.
    let middle = area(&scene, Key::Slot(1)).middle();
    scene.press_window((middle.0 - 9, middle.1), false, false);
    assert_eq!(caret(&scene), 1);
    scene.press_window(area(&scene, Key::Slot(0)).middle(), true, false);
    assert_eq!(caret(&scene), 0);

    press(&mut scene, Key::Slot(2));
    press(&mut scene, Key::Cmd(Else));
    assert!(note(&scene).starts_with("«Иначе» ставят внутри «если»"));
    press(&mut scene, Key::Erase);
    assert_eq!(
        (tape(&scene).as_str(), caret(&scene)),
        ("шаг", 1),
        "«конец» уходит вместе с заголовком, курсор остаётся у своего места"
    );
    press(&mut scene, Key::Slow);
    assert!(scene.console(DESK_AT).unwrap().slow);
    press(&mut scene, Key::Run);
    assert!(!scene.has_window(), "котика видно в мире");
    assert_eq!(scene.console(DESK_AT).unwrap().phase, Phase::Runs);
    live(&mut scene, 3.);
    assert_eq!(scene.console(DESK_AT).unwrap().phase, Phase::Done);
}

#[test]
fn an_empty_tape_does_not_run_and_the_reason_stays_for_six_seconds() {
    let mut scene = desk();
    press(&mut scene, Key::Run);
    assert!(scene.has_window());
    assert_eq!(note(&scene), "Лента пуста: сначала собери команды.");
    live(&mut scene, 5.9);
    assert!(!note(&scene).is_empty());
    live(&mut scene, 0.2);
    assert!(note(&scene).is_empty());
    press(&mut scene, Key::Cmd(Step));
    press(&mut scene, Key::Clear);
    assert_eq!((tape(&scene).as_str(), caret(&scene)), ("", 0));
    scene.choose(Action::Use);
    assert!(!scene.has_window(), "E закрывает то, что открыла");
}

#[test]
fn the_cat_is_shown_a_thing_from_the_bag() {
    let mut scene = desk();
    scene.world.bag.slots.fill(Stack::EMPTY);
    scene.world.bag.slots[3] = Stack::new(Item::COAL, 5);
    scene.world.bag.slots[4] = Stack::new(Item::COAL, 5);
    press(&mut scene, Key::Things);
    let things: Vec<Key> = scene
        .clockwork_keys()
        .unwrap()
        .0
        .iter()
        .map(|(key, _)| *key)
        .collect();
    assert_eq!(things, [Key::Thing(Item::NONE), Key::Thing(Item::COAL)]);
    press(&mut scene, Key::Thing(Item::COAL));
    assert_eq!(scene.console(DESK_AT).unwrap().want, Item::COAL);
    assert_eq!(note(&scene), "Котик берёт только: уголь.");
    assert_eq!(
        scene.world.bag.count_of(Item::COAL),
        10,
        "вещь остаётся у героя"
    );

    // Угля больше нет, а котик о нём помнит. Мимо списка — он закрылся, окно на месте.
    scene.world.bag.slots.fill(Stack::EMPTY);
    press(&mut scene, Key::Things);
    press(&mut scene, Key::Thing(Item::COAL));
    assert_eq!(scene.console(DESK_AT).unwrap().want, Item::COAL);
    press(&mut scene, Key::Things);
    scene.press_window((2, 2), false, false);
    assert!(scene.has_window() && scene.clockwork.as_ref().unwrap().over == Over::Nothing);
    press(&mut scene, Key::Things);
    scene.step_back();
    assert!(scene.has_window(), "«Назад» закрывает сначала список");
    press(&mut scene, Key::Things);
    press(&mut scene, Key::Thing(Item::NONE));
    assert_eq!(scene.console(DESK_AT).unwrap().want, Item::NONE);
}

#[test]
fn a_card_keeps_the_tape_and_goes_to_the_world_and_to_a_friend() {
    let mut scene = desk();
    press(&mut scene, Key::Cards);
    press(&mut scene, Key::Save);
    assert_eq!(note(&scene), "Лента пуста: записывать нечего.");
    press(&mut scene, Key::Fold);
    for cmd in [If, Turn, Else, Step] {
        press(&mut scene, Key::Cmd(cmd));
    }
    scene.world.sower.nick = "Рыжик".into();
    press(&mut scene, Key::Cards);
    press(&mut scene, Key::Save);
    assert_eq!(note(&scene), "Лента записана на карту 1.");
    assert_eq!(
        (scene.cards.len(), scene.cards[0].by.as_str()),
        (1, "Рыжик")
    );
    assert!(scene.solved.has(Task::Card));

    press(&mut scene, Key::Share);
    assert_eq!(scene.world.cards, scene.cards);
    let Some(Wish::Share(code)) = press(&mut scene, Key::Code) else {
        panic!("код уходит в буфер обмена");
    };
    scene.shared(true);
    assert!(note(&scene).starts_with("Код карты скопирован."));
    scene.shared(false);
    assert_eq!(note(&scene), "Не скопировалось. Нажми ещё раз.");
    press(&mut scene, Key::Delete);
    assert!(scene.cards.is_empty());
    press(&mut scene, Key::World);
    press(&mut scene, Key::Card(0));
    press(&mut scene, Key::Share);
    assert_eq!(
        note(&scene),
        "«Карта 1» теперь и в твоих картах — под номером 1."
    );
    scene.cards.clear();

    assert_eq!(press(&mut scene, Key::Paste), Some(Wish::Paste));
    scene.paste("  ");
    assert!(note(&scene).starts_with("Буфер обмена пуст."));
    scene.paste("murcard1:!");
    assert_eq!(
        note(&scene),
        "Карта не вставилась: код оборван — скопируй его целиком."
    );
    scene.paste(&format!("Лови: {code}"));
    assert_eq!(
        note(&scene),
        "Карта вставлена — под номером 1: если, кругом, иначе, шаг, конец."
    );

    press(&mut scene, Key::Fold);
    press(&mut scene, Key::Clear);
    press(&mut scene, Key::Cards);
    press(&mut scene, Key::Card(0));
    press(&mut scene, Key::Load);
    assert_eq!(tape(&scene), "если, кругом, иначе, шаг, конец");
    assert_eq!(
        (caret(&scene), scene.clockwork.as_ref().unwrap().over),
        (5, Over::Nothing)
    );
}

#[test]
fn the_oldest_card_leaves_only_for_a_new_one() {
    let mut scene = desk();
    for steps in 1..=cards::MINE {
        let card = Card::new(&Tape::new(vec![Step; steps]), "Мурка").unwrap();
        cards::put(&mut scene.cards, card, cards::MINE);
    }
    press(&mut scene, Key::Cmd(Step));
    press(&mut scene, Key::Cards);
    press(&mut scene, Key::Save);
    assert_eq!(note(&scene), "Лента записана на карту 12.");
    press(&mut scene, Key::Fold);
    press(&mut scene, Key::Cmd(Turn));
    press(&mut scene, Key::Cards);
    press(&mut scene, Key::Save);
    assert_eq!(
        note(&scene),
        "Лента записана на карту 12. Самая старая карта ушла: их не больше 12."
    );
    assert_eq!(scene.cards.len(), cards::MINE);
}

#[test]
fn cards_and_tasks_wait_in_the_profile_after_a_restart() {
    let dir = std::env::temp_dir().join(format!("mur-cards-{}", std::process::id()));
    let mut app = App::open(&dir).unwrap();
    let mut scene = terrace();
    for rounds in 2..=9 {
        let tape = Tape::new([Repeat(rounds), Step, End]);
        let card = Card::new(&tape, "Мурка «Ниточка»").unwrap();
        cards::put(&mut scene.cards, card, cards::MINE);
    }
    let cards = scene.cards.clone();
    scene.hear_clockwork(Solved::just(Task::First));
    app.scene = Some(Box::new(scene));
    app.advance(17);
    let again = App::open(&dir).unwrap().profile;
    assert_eq!(again.cards, cards);
    assert!(again.solved.has(Task::First) && again.solved.count() == 1);
    let _ = std::fs::remove_dir_all(&dir);
}

#[test]
fn a_stuck_cat_says_why_in_the_window_and_over_his_head() {
    let mut scene = desk();
    press(&mut scene, Key::Cmd(Take));
    press(&mut scene, Key::Run);
    live(&mut scene, 1.);
    let console = scene.console(DESK_AT).unwrap();
    assert_eq!(console.why(), Some(Why::NoBox));
    let hint = crate::scene::words::status(&scene.world, DESK_AT).unwrap();
    assert_eq!(hint, "Пульт: не могу — нет сундука");
    call(&mut scene);
    assert!(scene.has_window());
    let story = scene
        .console(DESK_AT)
        .unwrap()
        .story(&scene.world.catalog, 1);
    assert_eq!(
        story,
        "Не могу: нет сундука (команда 1 — «возьми»). Котик остановился: поправь ленту и нажми «пуск»."
    );
}

#[test]
fn the_window_closes_when_the_hero_leaves_or_the_console_is_gone() {
    let mut scene = desk();
    let mut at = center((DESK_AT.x, DESK_AT.y));
    at.x += 90.;
    scene.world.hero.position = at;
    scene.step_clockwork();
    assert!(scene.has_window());
    scene.world.hero.position.x += 0.125;
    scene.step_clockwork();
    assert!(!scene.has_window());
    scene.world.hero.position = at;
    scene.open_clockwork(DESK_AT);
    let i = scene.world.building_at(DESK_AT).unwrap();
    scene.world.pick_up(i).unwrap();
    scene.step_clockwork();
    assert!(!scene.has_window());
}

#[test]
fn every_button_is_on_the_frame_and_the_pad_reaches_it() {
    let mut scene = desk();
    for item in 1..40 {
        scene.world.bag.slots[item % 20] = Stack::new(Item(item as u16), 1);
    }
    for rounds in 2..=9 {
        let tape = Tape::new([Repeat(rounds), Step, End]);
        let card = Card::new(&tape, "Мурка").unwrap();
        cards::put(&mut scene.cards, card, cards::MINE);
    }
    let phone = |size| Screen {
        size,
        dpi: 420,
        insets: [38, 62, 18, 24],
    };
    let screens = [Screen::default(), phone((2400, 1080)), phone((1080, 2400))];
    for screen in screens {
        scene.fit(screen.frame(), Device::Gamepad);
        for over in [
            Over::Nothing,
            Over::Things,
            Over::Cards {
                world: false,
                chosen: Some(1),
            },
        ] {
            scene.clockwork.as_mut().unwrap().over = over;
            let (keys, sheet) = scene.clockwork_keys().unwrap();
            let frame = sheet.unwrap_or(Layout::new(scene.shape).frame);
            for (index, &(key, area)) in keys.iter().enumerate() {
                let Area(x, y, w, h) = area;
                assert!(
                    frame.holds((x, y)) && frame.holds((x + w - 1, y + h - 1)),
                    "{key:?} вылезла"
                );
                for &(other, Area(a, b, u, v)) in &keys[..index] {
                    let apart = x + w <= a || a + u <= x || y + h <= b || b + v <= y;
                    assert!(apart, "{key:?} и {other:?} пересеклись");
                }
            }
            let mut seen = vec![keys[0].1.middle()];
            let mut next = 0;
            while let Some(&from) = seen.get(next) {
                next += 1;
                for &way in &STEPS[..4] {
                    scene.window.steered = true;
                    scene.pointer = from;
                    scene.steer(way);
                    if !seen.contains(&scene.pointer) {
                        seen.push(scene.pointer);
                    }
                }
            }
            let lost = keys
                .iter()
                .filter(|(_, area)| !seen.contains(&area.middle()));
            let lost: Vec<_> = lost.map(|(key, _)| key).collect();
            assert!(lost.is_empty(), "{:?} {over:?}: {lost:?}", scene.shape.size);

            let mut pixels = vec![0; (scene.shape.size.0 * scene.shape.size.1) as usize];
            let mut canvas = crate::render::Canvas::new(&mut pixels, scene.shape.size);
            scene.draw_clockwork(&mut canvas, scene.clockwork.as_ref().unwrap());
        }
    }
}

/// Пульт говорит на языке игрока: команды, ответы, образцы груза, карты и то, как котик идёт по ленте.
#[test]
fn the_console_speaks_every_language() {
    use crate::scene::tests::proof::{proofread, Proof};
    let begin = || {
        let mut scene = desk();
        scene.world.bag.slots[3] = Stack::new(Item::COAL, 5);
        scene.world.bag.slots[4] = Stack::new(Item::COPPER_INGOT, 5);
        scene
    };
    proofread(
        Proof::typed("clockwork", &["Рыжик"]),
        begin,
        |scene, look| {
            scene.world.sower.nick = "Рыжик".into();
            look(scene, "open");
            press(scene, Key::Run);
            look(scene, "empty");
            press(scene, Key::Cards);
            press(scene, Key::Save);
            look(scene, "nothing-to-save");
            press(scene, Key::Fold);
            for (number, cmd) in Cmd::DEEDS.into_iter().chain(Cmd::BLOCKS).enumerate() {
                press(scene, Key::Cmd(cmd));
                look(scene, &format!("cmd{number}"));
            }
            press(scene, Key::Clear);
            for cmd in [Else, Repeat(FEWEST), Step, If, Turn, Else, Take] {
                press(scene, Key::Cmd(cmd));
            }
            look(scene, "tape");
            press(scene, Key::Slot(0));
            press(scene, Key::Slot(0));
            look(scene, "rounds");
            press(scene, Key::Things);
            look(scene, "things");
            press(scene, Key::Thing(Item::COAL));
            look(scene, "thing");
            press(scene, Key::Cards);
            look(scene, "no-cards");
            press(scene, Key::Save);
            look(scene, "saved");
            press(scene, Key::Code);
            scene.shared(true);
            look(scene, "code");
            scene.shared(false);
            look(scene, "no-code");
            press(scene, Key::Share);
            look(scene, "shared");
            press(scene, Key::World);
            press(scene, Key::Card(0));
            look(scene, "world");
            press(scene, Key::Share);
            look(scene, "mine");
            press(scene, Key::Mine);
            press(scene, Key::Card(0));
            press(scene, Key::Delete);
            look(scene, "erased");
            press(scene, Key::World);
            press(scene, Key::Card(0));
            press(scene, Key::Load);
            look(scene, "loaded");
            press(scene, Key::Slow);
            press(scene, Key::Run);
            live(scene, 0.5);
            call(scene);
            look(scene, "runs");
            press(scene, Key::Stop);
            look(scene, "stopped");
            press(scene, Key::Home);
            look(scene, "home");
        },
    );
}
