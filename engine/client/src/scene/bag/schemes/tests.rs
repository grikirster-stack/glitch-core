use super::*;
use crate::{
    scene::{
        tests::{live, terrace},
        Press, Tool,
    },
    screen::Screen,
    text, title, Action,
};
use mur_glitch_core::{art::SIZE, catalog::Item, inventory::Stack, worldgen::Cell};

mod advice;
mod own;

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

/// Нажать мышью или пальцем. Ответ — просьба окна, сразу или когда палец отпустят.
fn tap(scene: &mut Scene, key: Key) -> Option<Wish> {
    let at = area(scene, key).middle();
    let wish = scene.press_window(at, false, false);
    wish.or(scene.release_window())
}

/// Название страницы и строка под ним. Первыми в листе идут названия разделов списка.
fn head(sheet: &Sheet) -> &[layout::Words] {
    let mut words = sheet.words.iter();
    let from = words.position(|words| words.ink == title::MINT).unwrap();
    &sheet.words[from..from + 2]
}

/// Что ответила тетрадь.
fn told(scene: &Scene) -> &str {
    let told = scene.schemes.as_ref().unwrap().told.as_ref();
    told.map_or("", |(words, _)| words)
}

/// Места всех строк, значков и кнопок.
fn places(sheet: &Sheet) -> Vec<(String, Area)> {
    // Своё название стоит внутри своей кнопки.
    let keys = sheet.keys.iter().filter(|(key, _)| *key != Key::Rename);
    let mut places: Vec<_> = keys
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
            layout::Label::Beside(big) => text::width(&format!("×{}", need.count), big) - big + 1,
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
    let captions = sheet.captions.iter();
    for (key, words) in captions {
        let big = if scene.phone { 2 } else { 1 };
        let Area(_, _, wide, _) = sheet.area(*key).unwrap();
        assert!(text::width(words, big) < wide, "«{title}», {words}");
    }
    if let Some(Area(x, y, wide, tall)) = sheet.area(Key::Rename) {
        let name = &head(&sheet)[0];
        let across = text::width(&name.rows[0], name.big);
        assert_eq!(name.rows.len(), 1);
        assert!(x <= name.at.0 && name.at.0 + across + 9 * name.big <= x + wide);
        assert!(y <= name.at.1 && name.at.1 + 7 * name.big <= y + tall);
        for (other, Area(u, v, w, h)) in &places[..] {
            let is_apart = x + wide <= *u || u + w <= x || y + tall <= *v || v + h <= y;
            assert!(
                is_apart || *other == name.rows[0],
                "«{title}», имя и {other}"
            );
        }
    }
}

/// Своя схема с самыми длинными словами, какие бывают.
fn wordy(page: usize) -> Scheme {
    let long = |letters| "Щука ".repeat(40).chars().take(letters).collect::<String>();
    Scheme {
        title: long(mur_glitch_core::scheme::TITLE).trim().into(),
        line: long(120),
        by: long(24),
        ..PAGES[page].scheme()
    }
}

#[test]
fn every_page_fits_every_screen() {
    for (screen, device) in screens() {
        let mut scene = open(screen, device);
        // У последней — тридцать шесть одинаковых блоков.
        let many = PAGES[0].scheme().parts;
        let many = Scheme {
            parts: many.iter().cycle().take(36).cloned().collect(),
            ..wordy(0)
        };
        scene.own_schemes = vec![wordy(0), wordy(8), many];
        scene.world.schemes = vec![wordy(1), PAGES[2].scheme()];
        for (is_asked, has_ghost) in [(false, false), (true, true)] {
            scene.world.lock_quest = is_asked.into();
            if has_ghost {
                scene.world.fulfil(Command::StartGhost(Draft::Page(0)));
            }
            for page in scene.scheme_pages() {
                scene.show_scheme(page);
                check(&scene);
                let sheet = sheet(&scene);
                let is_small = |words: &layout::Words| words.big == 1;
                if let (Device::Touch, Page::Ready(_)) = (device, page) {
                    // Пальцу всё написано крупно.
                    let small = sheet.words.iter().filter(|words| is_small(words));
                    assert_eq!(small.count(), 0, "{screen:?}, {page:?}");
                }
                let steps = scene.schemes.as_ref().unwrap().scheme.steps.len();
                let numbers = |words: &&layout::Words| words.ink == layout::STAR;
                assert_eq!(sheet.words.iter().filter(numbers).count(), steps);
            }
            if device == Device::Touch {
                tap(&mut scene, Key::List);
                check(&scene);
                scene.scroll_scheme_list(-99);
                check(&scene);
                tap(&mut scene, Key::List);
            }
        }
    }
}

/// Подписи блоков читаются: соседние не налезают друг на друга и не вылезают из чертежа.
#[test]
fn block_captions_do_not_run_into_each_other() {
    let row = |tag: &str, x| mur_glitch_core::scheme::Part {
        x,
        y: 0,
        tag: tag.into(),
        ..PAGES[4].scheme().parts[0].clone()
    };
    let melody = [
        "ДО",
        "0,5 с",
        "СОЛЬ",
        "0,5 с",
        "0,8 с",
        "2,0 с",
        "ЛЯ",
        "осн. 10",
    ];
    let melody = Scheme {
        parts: (0..).zip(melody).map(|(x, tag)| row(tag, x)).collect(),
        beams: Vec::new(),
        ..PAGES[4].scheme()
    };
    let mut wrong = Vec::new();
    for (screen, device) in screens() {
        let mut scene = open(screen, device);
        scene.own_schemes = vec![melody.clone()];
        for page in scene.scheme_pages() {
            scene.show_scheme(page);
            let Some(frame @ Area(left, _, across, down)) = sheet(&scene).plan else {
                panic!("у страницы есть чертёж");
            };
            let scheme = &scene.schemes.as_ref().unwrap().scheme;
            let tags = draw::Drawing::new(frame, scheme).tags(scheme, scene.lang);
            for (i, ((x, y), tag)) in tags.iter().enumerate() {
                let (x, y) = (*x, *y);
                let right = x + text::width(tag, 1);
                let is_inside = x >= left && right <= left + across && y + 8 <= frame.1 + down;
                let mut others = tags[..i].iter();
                let is_apart = others.all(|((u, v), other)| {
                    *v != y || u + text::width(other, 1) <= x || right <= *u
                });
                if !is_inside || !is_apart {
                    wrong.push(format!("{:?} «{}»: {tag}", screen.size, scheme.title));
                }
            }
        }
    }
    assert!(wrong.is_empty(), "{wrong:#?}");
}

#[test]
fn the_book_opens_where_it_was_closed_and_on_the_order_while_it_waits() {
    let mut scene = desk();
    assert_eq!(scene.scheme_page, Page::Ready(0));
    tap(&mut scene, Key::Page(Page::Ready(4)));
    tap(&mut scene, Key::Close);
    assert!(!scene.has_window());
    scene.choose(Action::Schemes);
    assert_eq!(scene.scheme_page, Page::Ready(4));
    scene.choose(Action::Schemes);
    assert!(!scene.has_window(), "N закрывает то, что открыла");

    scene.world.lock_quest = 1;
    scene.choose(Action::Schemes);
    let order = Page::Ready(2);
    assert_eq!(scene.scheme_page, order);
    assert_eq!(scene.scheme_title(order), "3. Кодовый замок ★");
    assert_eq!(
        head(&sheet(&scene))[1].rows[0],
        "★ Задание Звездочёта: собери у обсерватории. Дверь"
    );
    // Задание сдано — тетрадь снова помнит страницу.
    scene.world.lock_quest = 2;
    tap(&mut scene, Key::Page(Page::Ready(6)));
    scene.choose(Action::Close);
    scene.choose(Action::Schemes);
    assert_eq!(scene.scheme_page, Page::Ready(6));
    assert_eq!(scene.scheme_title(order), "3. Кодовый замок ✓");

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
    assert_eq!(told(&scene), "Призрак убран.");
    assert_eq!(sheet(&scene).area(Key::Drop), None);
    live(&mut scene, TOLD + 0.1);
    assert_eq!(told(&scene), "");
}

/// Чего не хватает, Рыжик-кузнец присылает за рыбки: кнопка с ценой, книга закрывается, призрак встаёт, детали в рюкзаке.
#[test]
fn the_smith_sends_the_missing_parts_for_fish() {
    for (screen, device) in screens() {
        let mut scene = open(screen, device);
        let page = PAGES
            .iter()
            .position(|page| page.title == "Пруд дышит")
            .unwrap();
        for item in [Item::EMBER, Item::SENSOR] {
            let count = scene.world.bag.count_of(item);
            scene.world.bag.remove(item, count);
        }
        scene.world.purse.fish = Some(13);
        scene.leaf_schemes(Page::Ready(page));
        check(&scene);
        let page_sheet = sheet(&scene);
        let caption = page_sheet.captions.iter().find(|(key, _)| *key == Key::Kit);
        let caption = caption.map(|(_, words)| words.as_str());
        assert!(
            matches!(caption, Some("Детали за 8 рыбок" | "За 8 рыбок")),
            "{caption:?}"
        );
        tap(&mut scene, Key::Kit);
        assert!(!scene.has_window());
        let ghost = scene.world.ghost_of(0).unwrap();
        assert_eq!(ghost.title, "Пруд дышит");
        assert_eq!(scene.world.purse.fish, Some(5));
        let counts = [Item::EMBER, Item::SENSOR].map(|item| scene.world.bag.count_of(item));
        assert_eq!(counts, [1, 1]);
        let mut said = scene.notes.notes().iter().map(|note| note.original());
        assert!(said.any(|line| line == "Рыжик-кузнец прислал детали: огонёк, датчик"));

        // Всё есть — кнопки нет.
        scene.choose(Action::Schemes);
        assert_eq!(sheet(&scene).area(Key::Kit), None);
    }
}

/// Куда рамка доходит с этой кнопки, не меняя страницы.
fn reached(scene: &mut Scene) -> Vec<Key> {
    let page = scene.scheme_page;
    let mut seen = vec![scene.scheme_key().unwrap().0];
    let mut next = 0;
    while next < seen.len() {
        for way in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
            scene.frame_scheme(sheet(scene).area(seen[next]));
            scene.steer(way);
            let key = scene.scheme_key().unwrap().0;
            assert_eq!(scene.scheme_page, page);
            if !seen.contains(&key) {
                seen.push(key);
            }
        }
        next += 1;
        // По списку рамка листает страницы, и дальше него здесь не идём.
        while matches!(seen.get(next), Some(Key::Page(_))) {
            next += 1;
        }
    }
    seen
}

#[test]
fn the_pad_reaches_every_button_on_a_phone() {
    let mut scene = phone();
    scene.own_schemes = vec![PAGES[8].scheme()];
    scene.world.fulfil(Command::StartGhost(Draft::Page(0)));
    scene.show_scheme(Page::Own(0));
    scene.play_with(Device::Gamepad);
    scene.steer((0, 0));
    let seen = reached(&mut scene);
    for (key, _) in sheet(&scene).keys {
        assert!(seen.contains(&key), "{key:?}: {seen:?}");
    }
    // В списке страница открывается, когда её нажмут, и рамка встаёт на её главную кнопку.
    scene.frame_scheme(sheet(&scene).area(Key::List));
    scene.press_steered(false, false);
    assert_eq!(scene.scheme_key().unwrap().0, Key::Page(Page::Own(0)));
    scene.steer((0, -1));
    scene.steer((1, 0));
    let Key::Page(page) = scene.scheme_key().unwrap().0 else {
        panic!("рамка ушла из списка");
    };
    assert!(scene.is_listing() && scene.scheme_page != page);
    scene.press_steered(false, false);
    assert!(!scene.is_listing() && scene.scheme_page == page);
    assert_eq!(scene.scheme_key().unwrap().0, Key::Build);
}

#[test]
fn arrows_turn_the_pages_and_the_frame_reaches_every_button() {
    let mut scene = desk();
    scene.own_schemes = vec![PAGES[8].scheme(), PAGES[9].scheme()];
    scene.world.schemes = vec![PAGES[7].scheme()];
    scene.world.fulfil(Command::StartGhost(Draft::Page(0)));
    let now = |scene: &Scene| scene.scheme_key().unwrap().0;
    let pages = scene.scheme_pages();
    for &page in &pages {
        // Сначала рамка встаёт на открытую страницу, а названия разделов перешагивает.
        scene.steer((0, 1));
        assert_eq!(scene.scheme_page, page);
        assert_eq!(now(&scene), Key::Page(page));
    }
    scene.steer((0, 1));
    assert_eq!(scene.scheme_page, Page::Shared(0), "ниже ничего нет");
    scene.turn_section(-1);
    assert_eq!(scene.scheme_page, Page::Own(1));

    scene.steer((1, 0));
    assert_eq!(now(&scene), Key::Build);
    let seen = reached(&mut scene);
    let deeds = [Key::Build, Key::Drop, Key::Code, Key::Share, Key::Delete];
    for key in deeds
        .into_iter()
        .chain([Key::Rename, Key::Journal, Key::Close])
    {
        assert!(seen.contains(&key), "{key:?}: {seen:?}");
    }
    // Влево — снова на открытую страницу, где бы она ни стояла в списке.
    scene.frame_scheme(sheet(&scene).area(Key::Delete));
    while !matches!(now(&scene), Key::Page(_)) {
        scene.steer((-1, 0));
    }
    assert_eq!(scene.scheme_page, Page::Own(1));
    scene.press_steered(false, false);
    assert!(scene.schemes.is_some());

    // Выше первой страницы — «Вставить» и «Запомнить».
    while scene.scheme_page != Page::Ready(0) {
        scene.steer((0, -1));
    }
    for key in [Key::Paste, Key::Capture, Key::Capture] {
        scene.steer((0, -1));
        assert_eq!(now(&scene), key);
    }
    assert_eq!(scene.scheme_page, Page::Ready(0));
}

#[test]
fn the_wheel_scrolls_the_list_and_turns_the_pages_aside_from_it() {
    let mut scene = desk();
    scene.pointer = area(&scene, Key::Page(Page::Ready(3))).middle();
    scene.scroll(3);
    let first = |scene: &Scene| scene.schemes.as_ref().unwrap().first;
    assert_eq!((first(&scene), scene.scheme_page), (3, Page::Ready(0)));
    scene.scroll(99);
    let list = sheet(&scene).list.unwrap();
    assert_eq!(first(&scene), list.all - list.shown);
    scene.pointer = area(&scene, Key::Build).middle();
    scene.scroll(1);
    let page = Page::Ready(1);
    assert_eq!(scene.scheme_page, page);
    assert!(
        sheet(&scene).area(Key::Page(page)).is_some(),
        "страницу видно"
    );
}

#[test]
fn a_finger_taps_turns_and_scrolls() {
    let mut scene = phone();
    tap(&mut scene, Key::Next);
    tap(&mut scene, Key::Next);
    tap(&mut scene, Key::Back);
    assert_eq!(scene.scheme_page, Page::Ready(1));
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
    assert_eq!(scene.scheme_page, Page::Ready(2));
    slide(&mut scene, (80, -6));
    slide(&mut scene, (20, 60));
    assert_eq!(scene.scheme_page, Page::Ready(1));

    tap(&mut scene, Key::List);
    assert!(scene.is_listing());
    slide(&mut scene, (0, -90));
    let first = scene.schemes.as_ref().unwrap().first;
    assert_eq!(
        (first, scene.scheme_page),
        (2, Page::Ready(1)),
        "список листали, а не нажимали"
    );
    tap(&mut scene, Key::Page(Page::Ready(9)));
    assert!(!scene.is_listing());
    assert_eq!(scene.scheme_page, Page::Ready(9));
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
    scene.ask(Command::StartGhost(Draft::Page(0)));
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

/// Каждая страница тетради и её список — на языке игрока, с мышью, пальцем и геймпадом.
#[test]
fn every_page_of_the_book_speaks_every_language() {
    use crate::{render::Canvas, tr::Lang};
    let russian = |words: &str| {
        words
            .chars()
            .any(|letter| matches!(letter, 'А'..='я' | 'Ё' | 'ё'))
    };
    for code in ["en", "es", "pt", "id", "tr"] {
        for (screen, device) in screens() {
            let mut scene = open(screen, device);
            scene.lang = Lang::from_code(code);
            let mut wrong = Vec::new();
            for page in scene.scheme_pages() {
                scene.show_scheme(page);
                for listing in [false, true] {
                    scene.schemes.as_mut().unwrap().is_listing = listing && scene.phone;
                    let (wide, tall) = scene.shape.size;
                    let mut pixels = vec![0u32; (wide * tall) as usize];
                    let mut canvas = Canvas::new(&mut pixels, scene.shape.size);
                    canvas.lang = scene.lang;
                    let book = scene.schemes.as_ref().unwrap();
                    let drawn = text::shown(|| scene.draw_schemes(&mut canvas, book));
                    let left = drawn.into_iter().filter(|words| russian(words));
                    wrong.extend(left.map(|words| format!("{page:?}: {words}")));
                }
            }
            wrong.dedup();
            assert!(wrong.is_empty(), "{code} {device:?}: {wrong:#?}");
        }
    }
}

/// Тетрадь на каждом языке для вычитки: `MUR_FRAMES=папка cargo test schemes_frames -- --ignored`.
#[test]
#[ignore = "пишет кадры на диск для глаз человека"]
fn schemes_frames_for_proofreading() {
    use crate::{render::Canvas, tr::Lang};
    let folder = std::path::PathBuf::from(std::env::var("MUR_FRAMES").expect("MUR_FRAMES"));
    std::fs::create_dir_all(&folder).unwrap();
    for code in ["ru", "en", "es", "pt", "id", "tr"] {
        for (screen, device) in screens() {
            let mut scene = open(screen, device);
            scene.lang = Lang::from_code(code);
            for page in [Page::Ready(0), Page::Ready(2), Page::Ready(5)] {
                scene.show_scheme(page);
                let (wide, tall) = scene.shape.size;
                let mut pixels = vec![0u32; (wide * tall) as usize];
                let mut canvas = Canvas::new(&mut pixels, scene.shape.size);
                canvas.lang = scene.lang;
                let book = scene.schemes.as_ref().unwrap();
                scene.draw_schemes(&mut canvas, book);
                let bytes: Vec<u8> = pixels.iter().flat_map(|dot| dot.to_le_bytes()).collect();
                let file = format!("schemes-{code}-{device:?}-{page:?}-{wide}x{tall}.bgra");
                std::fs::write(folder.join(file), bytes).unwrap();
            }
        }
    }
}
