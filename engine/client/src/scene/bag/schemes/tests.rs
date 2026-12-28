use super::*;
use crate::{
    scene::{
        tests::{live, terrace},
        Press, Tool,
    },
    screen::Screen,
    text, Action,
};
use mur_glitch_core::{art::SIZE, catalog::Item, inventory::Stack, worldgen::Cell};

/// Монитор, телефон с вырезом, квадратный телефон, планшет и телефон стоя.
fn screens() -> Vec<(Screen, Device)> {
    let phone = |size, insets| Screen {
        size,
        dpi: 420,
        insets,
    };
    vec![
        (Screen::default(), Device::Keys),
        (phone((2400, 1080), [0; 4]), Device::Keys),
        (phone((2400, 1080), [96, 0, 0, 0]), Device::Touch),
        (phone((1920, 1080), [0; 4]), Device::Touch),
        (phone((2048, 1536), [0; 4]), Device::Touch),
        (phone((1080, 2400), [0, 80, 0, 0]), Device::Touch),
    ]
}

fn open(screen: Screen, device: Device) -> Scene {
    let mut scene = terrace();
    scene.fit(screen.frame(), device);
    scene.choose(Action::Schemes);
    assert!(scene.has_window() && scene.schemes.is_some());
    scene
}

fn desk() -> Scene {
    open(Screen::default(), Device::Keys)
}

fn phone() -> Scene {
    let (screen, device) = screens()[2];
    open(screen, device)
}

fn sheet(scene: &Scene) -> Sheet {
    scene.scheme_sheet(scene.schemes.as_ref().unwrap())
}

fn area(scene: &Scene, key: Key) -> Area {
    let area = sheet(scene).area(key);
    area.unwrap_or_else(|| panic!("нет кнопки {key:?}"))
}

fn tap(scene: &mut Scene, key: Key) {
    let at = area(scene, key).middle();
    assert_eq!(scene.press_window(at, false, false), None);
    scene.release_window();
}

/// Места всех строк, значков и кнопок.
fn places(sheet: &Sheet) -> Vec<(String, Area)> {
    let mut places: Vec<_> = sheet
        .keys
        .iter()
        .map(|&(key, area)| (format!("{key:?}"), area))
        .collect();
    for words in &sheet.words {
        let step = 7 * words.big + 4;
        for (i, row) in (0..).zip(&words.rows) {
            let (x, y) = words.at;
            let wide = text::width(row, words.big) - words.big;
            let area = Area(x, y + i * step, wide, 7 * words.big);
            places.push((row.clone(), area));
        }
    }
    for need in &sheet.needs {
        let Area(x, y, side, tall) = need.icon;
        let count = match need.label {
            layout::Label::Beside(big) => text::width("×2", big) - big + 1,
            layout::Label::Over => 1,
        };
        places.push((format!("{:?}", need.item), Area(x, y, side + count, tall)));
    }
    places.extend(sheet.plan.map(|plan| ("чертёж".into(), plan)));
    places
}

/// Всё внутри окна, ничто ни на что не налезает, а буквы есть в шрифте.
fn check(scene: &Scene) {
    let sheet = sheet(scene);
    let title = &scene.schemes.as_ref().unwrap().scheme.title;
    let (Area(left, top, across, down), places) = (sheet.frame, places(&sheet));
    for (i, (name, Area(x, y, wide, tall))) in places.iter().enumerate() {
        let (right, low) = (x + wide, y + tall);
        let is_inside = *x >= left && *y >= top && right <= left + across && low <= top + down;
        assert!(is_inside, "«{title}», {name}: {x} {y} {wide} {tall}");
        for (other, Area(u, v, w, h)) in &places[..i] {
            let is_apart = right <= *u || u + w <= *x || low <= *v || v + h <= *y;
            assert!(is_apart, "«{title}», {name} и {other}");
        }
    }
    for row in sheet.words.iter().flat_map(|words| &words.rows) {
        let mut letters = row.chars().filter(|&letter| letter != ' ');
        assert!(letters.all(text::knows), "«{title}», {row}");
    }
}

#[test]
fn every_page_fits_every_screen() {
    for (screen, device) in screens() {
        let mut scene = open(screen, device);
        for (is_asked, has_ghost) in [(false, false), (true, true)] {
            scene.world.lock_quest = is_asked.into();
            if has_ghost {
                scene.world.fulfil(Command::StartGhost(0));
            }
            for page in 0..PAGES.len() {
                scene.show_scheme(page);
                check(&scene);
                let sheet = sheet(&scene);
                let is_small = |words: &layout::Words| words.big == 1;
                if device == Device::Touch {
                    // Пальцу всё написано крупно.
                    let small = sheet.words.iter().filter(|words| is_small(words));
                    assert_eq!(small.count(), 0, "{screen:?}, {}", PAGES[page].title);
                }
                let steps = PAGES[page].steps.len();
                let numbers = |words: &&layout::Words| words.ink == layout::STAR;
                assert_eq!(sheet.words.iter().filter(numbers).count(), steps);
            }
            if device == Device::Touch {
                tap(&mut scene, Key::List);
                check(&scene);
                tap(&mut scene, Key::List);
            }
        }
    }
}

#[test]
fn the_book_opens_where_it_was_closed_and_on_the_order_while_it_waits() {
    let mut scene = desk();
    assert_eq!(scene.scheme_page, 0);
    tap(&mut scene, Key::Page(4));
    tap(&mut scene, Key::Close);
    assert!(!scene.has_window());
    scene.choose(Action::Schemes);
    assert_eq!(scene.scheme_page, 4);
    scene.choose(Action::Schemes);
    assert!(!scene.has_window(), "N закрывает то, что открыла");

    scene.world.lock_quest = 1;
    scene.choose(Action::Schemes);
    assert_eq!(PAGES[scene.scheme_page].title, "Кодовый замок");
    assert_eq!(scene.scheme_title(scene.scheme_page), "3. Кодовый замок ★");
    let line = &sheet(&scene).words[1].rows;
    assert_eq!(
        line[0],
        "★ Задание Звездочёта: собери у обсерватории. Дверь"
    );
    // Задание сдано — тетрадь снова помнит страницу.
    scene.world.lock_quest = 2;
    tap(&mut scene, Key::Page(6));
    scene.choose(Action::Close);
    scene.choose(Action::Schemes);
    assert_eq!(scene.scheme_page, 6);
    assert_eq!(scene.scheme_title(2), "3. Кодовый замок ✓");

    // Из тетради — в журнал и обратно: открыто что-то одно.
    tap(&mut scene, Key::Journal);
    assert!(scene.journal.is_some() && scene.schemes.is_none());
    scene.choose(Action::Schemes);
    assert!(scene.journal.is_none() && scene.schemes.is_some());
    scene.choose(Action::Journal);
    assert!(scene.journal.is_some() && scene.schemes.is_none());
}

#[test]
fn a_page_says_what_it_needs_and_where_to_take_the_first_missing_block() {
    let mut scene = desk();
    scene.world.bag.slots.fill(Stack::EMPTY);
    scene.world.bag.slots[0] = Stack::new(Item::EMBER, 1);
    let needs = |scene: &Scene| -> Vec<(Item, u32, bool)> {
        let sheet = sheet(scene);
        let needs = sheet.needs.iter();
        needs.map(|n| (n.item, n.count, n.is_enough)).collect()
    };
    assert_eq!(
        needs(&scene),
        [
            (Item::EMBER, 1, true),
            (Item::BUTTON, 1, false),
            (Item::LIGHT_DOOR, 2, false)
        ]
    );
    let tip = |scene: &Scene| {
        let sheet = sheet(scene);
        let tip = sheet.words.into_iter().find(|w| w.ink == layout::LACK);
        tip.map(|words| words.rows.join(" "))
    };
    assert!(tip(&scene).unwrap().starts_with("Кнопка: "));
    scene.world.bag.slots[1] = Stack::new(Item::BUTTON, 1);
    assert!(tip(&scene).unwrap().starts_with("Дверь на луче: "));
    scene.world.bag.slots[2] = Stack::new(Item::LIGHT_DOOR, 2);
    assert_eq!(tip(&scene), None);
}

#[test]
fn building_closes_the_book_and_the_ghost_is_dropped_from_it() {
    let mut scene = desk();
    scene.touched = false;
    tap(&mut scene, Key::Build);
    assert!(!scene.has_window() && scene.touched);
    let ghost = scene.world.ghost_of(0).unwrap();
    assert_eq!((ghost.title.as_str(), ghost.pending()), ("Автодверь", 4));
    let mut said = scene.notes.notes().iter().map(|note| note.original());
    assert!(said.any(|line| line.starts_with("Призрак схемы «Автодверь»")));

    scene.choose(Action::Schemes);
    tap(&mut scene, Key::Drop);
    assert!(scene.has_window() && scene.world.ghost_of(0).is_none());
    let told = |scene: &Scene| scene.schemes.as_ref().unwrap().told.clone();
    assert_eq!(told(&scene).unwrap().0, "Призрак убран.");
    assert_eq!(sheet(&scene).area(Key::Drop), None);
    live(&mut scene, TOLD + 0.1);
    assert_eq!(told(&scene), None);
}

#[test]
fn arrows_turn_the_pages_and_the_frame_reaches_every_button() {
    let mut scene = desk();
    scene.world.fulfil(Command::StartGhost(0));
    scene.steer((0, 1));
    assert_eq!(scene.scheme_page, 0, "сначала рамка встаёт на открытую");
    for page in 1..PAGES.len() {
        scene.steer((0, 1));
        assert_eq!(scene.scheme_page, page);
        assert_eq!(scene.pointer, area(&scene, Key::Page(page)).middle());
    }
    scene.steer((0, 1));
    assert_eq!(scene.scheme_page, PAGES.len() - 1);
    scene.turn_section(-1);
    assert_eq!(scene.scheme_page, PAGES.len() - 2);

    let mut seen = Vec::new();
    for way in [(1, 0), (1, 0), (0, -1), (1, 0), (-1, 0), (0, 1)] {
        scene.steer(way);
        seen.push(scene.scheme_key().unwrap().0);
    }
    for key in [Key::Build, Key::Drop, Key::Journal, Key::Close] {
        assert!(seen.contains(&key), "{key:?}: {seen:?}");
    }
    // Влево — снова на открытую страницу, где бы она ни стояла в списке.
    while !matches!(scene.scheme_key(), Some((Key::Page(_), _))) {
        scene.steer((-1, 0));
    }
    assert_eq!(scene.scheme_page, PAGES.len() - 2);
    scene.press_steered(false, false);
    assert!(scene.schemes.is_some());
}

#[test]
fn the_wheel_scrolls_the_list_and_turns_the_pages_aside_from_it() {
    let mut scene = desk();
    scene.pointer = area(&scene, Key::Page(3)).middle();
    scene.scroll(2);
    let first = |scene: &Scene| scene.schemes.as_ref().unwrap().first;
    assert_eq!((first(&scene), scene.scheme_page), (2, 0));
    scene.scroll(99);
    let list = sheet(&scene).list.unwrap();
    assert_eq!(first(&scene), list.all - list.shown);
    scene.pointer = area(&scene, Key::Build).middle();
    scene.scroll(1);
    assert_eq!((first(&scene), scene.scheme_page), (1, 1), "страницу видно");
}

#[test]
fn a_finger_taps_turns_and_scrolls() {
    let mut scene = phone();
    tap(&mut scene, Key::Next);
    tap(&mut scene, Key::Next);
    tap(&mut scene, Key::Back);
    assert_eq!(scene.scheme_page, 1);
    // Провели вбок по чертежу — страница перевернулась.
    let slide = |scene: &mut Scene, (right, down): (i32, i32)| {
        let (x, y) = sheet(scene).frame.middle();
        scene.press_window((x, y), false, false);
        for part in 1..=4 {
            scene.slide_window((x + right * part / 4, y + down * part / 4));
        }
        scene.release_window();
    };
    slide(&mut scene, (-80, 6));
    assert_eq!(scene.scheme_page, 2);
    slide(&mut scene, (80, -6));
    slide(&mut scene, (20, 60));
    assert_eq!(scene.scheme_page, 1);

    tap(&mut scene, Key::List);
    assert!(scene.is_listing());
    slide(&mut scene, (0, -90));
    let first = scene.schemes.as_ref().unwrap().first;
    assert_eq!(
        (first, scene.scheme_page),
        (2, 1),
        "список листали, а не нажимали"
    );
    tap(&mut scene, Key::Page(9));
    assert!(!scene.is_listing());
    assert_eq!(scene.scheme_page, 9);
    tap(&mut scene, Key::List);
    scene.step_back();
    assert!(scene.has_window(), "«назад» закрывает сначала список");
    scene.step_back();
    assert!(!scene.has_window());
}

/// Котик на террасе, а справа от него — призрак «Автодвери». Клетки, которые ждут блока.
fn haunted(device: Device) -> (Scene, Vec<Cell>) {
    let mut scene = terrace();
    if device == Device::Touch {
        let (screen, _) = screens()[2];
        scene.fit(screen.frame(), device);
    }
    scene.world.bag.slots.fill(Stack::EMPTY);
    scene.world.bag.slots[3] = Stack::new(Item::EMBER, 2);
    scene.world.bag.slots[4] = Stack::new(Item::BUTTON, 1);
    scene.ask(Command::StartGhost(0));
    live(&mut scene, 0.2);
    let ghost = scene.world.ghost_of(0).unwrap();
    let cells = ghost.cells.iter().map(|spot| spot.cell).collect();
    (scene, cells)
}

/// Точка кадра над серединой клетки.
fn over(scene: &Scene, Cell { x, y }: Cell) -> (i32, i32) {
    let (left, top) = scene.corner();
    (x * SIZE + SIZE / 2 - left, y * SIZE + SIZE / 2 - top)
}

#[test]
fn a_click_on_the_ghost_puts_its_own_block() {
    let (mut scene, cells) = haunted(Device::Keys);
    let at = over(&scene, cells[0]);
    let press = |second| Press {
        at,
        second,
        ..Press::default()
    };
    scene.step(|_| false, press(false));
    let plate = scene.plate_words().unwrap().0;
    assert_eq!(plate, ["ПКМ — поставить по схеме: Огонёк"]);
    assert!(!scene.click(at, true), "нажатие достаётся лапам");
    scene.step(|_| false, press(true));
    live(&mut scene, 0.3);
    let ghost = scene.world.ghost_of(0).unwrap();
    assert!(ghost.cells[0].is_done);
    assert_eq!(scene.world.bag.count_of(Item::EMBER), 1);
}

#[test]
fn a_finger_on_the_ghost_builds_and_digs_again_when_the_paw_is_empty() {
    let (mut scene, cells) = haunted(Device::Touch);
    let plate = scene.plate_words().unwrap().0;
    assert!(plate[0].starts_with("Тапни призрак: "), "{plate:?}");
    let touch = |scene: &mut Scene, cell| {
        let at = over(scene, cell);
        scene.put_finger(0, at);
        live(scene, 0.05);
        scene.lift_finger(0);
        live(scene, 0.4);
    };
    assert!(scene.tool == Tool::Dig);
    touch(&mut scene, cells[1]);
    let done = |scene: &Scene| scene.world.ghost_of(0).unwrap().cells[1].is_done;
    assert!(done(&scene), "кнопка встала сама");
    assert!(
        scene.tool == Tool::Dig,
        "кнопок больше нет, и палец снова копает"
    );
    touch(&mut scene, cells[0]);
    assert!(scene.world.ghost_of(0).unwrap().cells[0].is_done);
    assert!(scene.tool == Tool::Build, "в лапе остался огонёк");
}

#[test]
fn the_ghost_is_drawn_until_it_is_built() {
    let (mut scene, cells) = haunted(Device::Keys);
    let count = |scene: &Scene| {
        let mut sketch = mur_glitch_core::canvas::Canvas::default();
        scene.draw_ghosts(&mut sketch, scene.frame());
        sketch.list.len()
    };
    let whole = count(&scene);
    assert!(whole > 0);
    scene.world.fulfil(Command::DropGhost);
    assert_eq!(count(&scene), 0);
    let _ = cells;
}
