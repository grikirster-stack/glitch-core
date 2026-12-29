//! «Сейчас пригодится»: советы двору в тетради, строка о них в ленте и схемы на карточке «Сейчас».
use super::*;
use mur_glitch_core::{
    body::{cell_of, center},
    catalog::{balance::PAIL_CAP, Machine, Tile},
    world::{Advice, Card, GameWorld, Purse, Work},
};
use std::collections::BTreeSet;

/// Страница «Копилка полна».
fn full() -> usize {
    let mut pages = PAGES.iter();
    pages
        .position(|page| page.title == "Копилка полна")
        .unwrap()
}

/// Правее котика своя копилка, полная до краёв: тетрадь советует датчик, который скажет об этом.
fn fill_pail(scene: &mut Scene) {
    let (x, y) = cell_of(scene.world.hero.position);
    let cell = Cell { x: x + 4, y };
    scene.world.build(Machine::Pail, cell).unwrap();
    let i = scene.world.building_at(cell).unwrap();
    let Work::Pail(pail) = &mut scene.world.buildings[i].work else {
        panic!("копилка");
    };
    pail.fish = PAIL_CAP;
}

/// Строки всех слов листа этим цветом.
fn inked(sheet: &Sheet, ink: u32) -> Vec<String> {
    let words = sheet.words.iter().filter(|words| words.ink == ink);
    words.map(|words| words.rows.join(" ")).collect()
}

/// Что сказала лента.
fn feed(scene: &Scene) -> Vec<String> {
    let notes = scene.notes.notes().iter();
    notes.map(|note| note.original().to_owned()).collect()
}

/// Говорила ли она о какой-нибудь схеме.
fn has_told(scene: &Scene) -> bool {
    let told = feed(scene);
    told.iter().any(|said| said.contains("Поможет схема"))
}

/// Прожить столько секунд ленты.
fn wait(scene: &mut Scene, seconds: u32) {
    for _ in 0..seconds {
        scene.advise(1.);
    }
}

/// Котик ничего не делает, пока карточка «Сейчас» не позовёт на страницу тетради.
fn until_offer(scene: &mut Scene) -> usize {
    scene.world.clock.time = 0.3;
    for _ in 0..24 {
        live(scene, 0.3);
        let card = scene.now.card.as_ref();
        if let Some(page) = card.and_then(|card| card.scheme) {
            return page;
        }
        scene.world.clock.seconds += 301.;
    }
    panic!("не позвала: {:?}", scene.now.card)
}

#[test]
fn the_book_opens_on_the_advice_once_and_says_why() {
    let page = Page::Ready(full());
    for (screen, device) in screens() {
        let mut scene = terrace();
        scene.fit(screen.frame(), device);
        fill_pail(&mut scene);
        scene.choose(Action::Schemes);
        assert_eq!(scene.scheme_page, page, "{screen:?}");
        check(&scene);
        let why = "Копилка полна: новый улов класть некуда.";
        assert!(inked(&sheet(&scene), layout::STAR).contains(&why.into()));
        if device == Device::Touch {
            tap(&mut scene, Key::List);
            check(&scene);
        }
        // Список начинается с совета, за ним — все страницы.
        let sheet = sheet(&scene);
        let heads = inked(&sheet, crate::scene::bag::draw::HEAD);
        assert_eq!(heads[..2], ["Сейчас пригодится", "Все схемы"], "{screen:?}");
        let Area(_, advice, ..) = sheet.area(Key::Advice(full())).unwrap();
        let Area(_, first, ..) = sheet.area(Key::Page(Page::Ready(0))).unwrap();
        assert!(advice < first);

        // Сама она открывает совет один раз: дальше — там, где её закрыли.
        tap(&mut scene, Key::Advice(full()));
        assert_eq!(scene.scheme_page, page);
        scene.show_scheme(Page::Ready(0));
        scene.choose(Action::Close);
        scene.choose(Action::Schemes);
        assert_eq!(scene.scheme_page, Page::Ready(0));
    }
}

#[test]
fn a_ghost_keeps_the_book_where_it_was() {
    let mut scene = desk();
    scene.choose(Action::Close);
    fill_pail(&mut scene);
    scene.world.fulfil(Command::StartGhost(Draft::Page(0)));
    scene.choose(Action::Schemes);
    assert_eq!(scene.scheme_page, Page::Ready(0));
    // Совет в списке всё равно есть.
    tap(&mut scene, Key::Advice(full()));
    assert_eq!(scene.scheme_page, Page::Ready(full()));
}

#[test]
fn the_frame_starts_on_the_advice_and_comes_back_to_it() {
    let mut scene = terrace();
    scene.fit(Screen::default().frame(), Device::Keys);
    fill_pail(&mut scene);
    scene.choose(Action::Schemes);
    let now = |scene: &Scene| scene.scheme_key().unwrap().0;
    let advice = Key::Advice(full());
    // Страница открыта по совету — рамка встаёт на него.
    scene.steer((0, 1));
    assert_eq!(now(&scene), advice);
    // Ниже совета — первая из всех схем, выше неё — снова совет, и тетрадь листает к нему.
    scene.steer((0, 1));
    let first = Page::Ready(0);
    assert_eq!((now(&scene), scene.scheme_page), (Key::Page(first), first));
    scene.steer((0, -1));
    assert_eq!(
        (now(&scene), scene.scheme_page),
        (advice, Page::Ready(full()))
    );
    // Со страницы влево — на совет, а не на строку в «Все схемы».
    scene.frame_scheme(sheet(&scene).area(Key::Build));
    while !matches!(now(&scene), Key::Page(_) | Key::Advice(_)) {
        scene.steer((-1, 0));
    }
    assert_eq!(now(&scene), advice);
}

/// Самая длинная причина влезает на любую страницу любого экрана, а пальцу она написана крупно.
#[test]
fn the_longest_reason_fits_every_page() {
    let why = "Горелка жжёт топливо и днём. Луч огонька включит её на ночь.";
    for (screen, device) in screens() {
        let mut scene = open(screen, device);
        for page in 0..PAGES.len() {
            let advice = Advice {
                page,
                why: why.into(),
                cell: None,
                is_loud: true,
            };
            let others = (0..2).map(|i| Advice {
                page: (page + 1 + i) % PAGES.len(),
                ..advice.clone()
            });
            scene.schemes.as_mut().unwrap().advice =
                [advice.clone()].into_iter().chain(others).collect();
            scene.show_scheme(Page::Ready(page));
            check(&scene);
            let sheet = sheet(&scene);
            assert!(
                inked(&sheet, layout::STAR).contains(&why.into()),
                "{screen:?} {page}"
            );
            if device == Device::Touch {
                let small = sheet.words.iter().filter(|words| words.big == 1);
                assert_eq!(small.count(), 0, "{screen:?}, {page}");
                tap(&mut scene, Key::List);
                check(&scene);
                tap(&mut scene, Key::List);
            }
        }
    }
}

#[test]
fn the_feed_tells_the_advice_once_when_it_holds() {
    for (device, place) in [
        (Device::Keys, "N"),
        (Device::Gamepad, "Start → «Тетрадь схем»"),
        (Device::Touch, "«журнал» → «Схемы»"),
    ] {
        let mut scene = terrace();
        scene.fit(Screen::default().frame(), device);
        fill_pail(&mut scene);
        let line = format!(
            "Копилка полна: новый улов класть некуда. Поможет схема «Копилка полна» ({place})."
        );
        let told = |scene: &Scene| feed(scene).contains(&line);
        // Первую минуту игры советник молчит, потом совет должен продержаться двадцать секунд.
        wait(&mut scene, 80);
        assert!(!told(&scene));
        wait(&mut scene, 5);
        assert!(told(&scene), "{device:?}: {:?}", feed(&scene));
        // О той же странице второй раз не говорят.
        scene.notes.clear();
        wait(&mut scene, 600);
        assert!(!told(&scene));
    }
}

#[test]
fn the_feed_keeps_quiet_over_a_window_and_a_ghost() {
    let mut scene = terrace();
    fill_pail(&mut scene);
    scene.choose(Action::Schemes);
    wait(&mut scene, 200);
    assert!(!has_told(&scene));
    scene.choose(Action::Close);
    scene.world.fulfil(Command::StartGhost(Draft::Page(0)));
    wait(&mut scene, 200);
    assert!(!has_told(&scene));
    // Призрак убран — совет держится двадцать секунд, и лента о нём говорит.
    scene.world.fulfil(Command::DropGhost);
    wait(&mut scene, 30);
    assert!(has_told(&scene));
}

/// Карточка «Сейчас» называет схему и открывает её страницу. Лента о ней уже молчит.
#[test]
fn the_card_opens_the_page_it_offers() {
    for (screen, device) in screens() {
        let mut scene = terrace();
        scene.fit(screen.frame(), device);
        fill_pail(&mut scene);
        assert_eq!(until_offer(&mut scene), full());
        assert_eq!(
            scene.card_words().unwrap(),
            ["Схема «Копилка полна»", "Автоматика двора"],
            "{screen:?}"
        );
        let how = scene.advice().unwrap();
        assert!(how.starts_with("Открой схему на карточке"), "{how}");
        wait(&mut scene, 200);
        assert!(!has_told(&scene), "{:?}", feed(&scene));

        let [x, y, ..] = scene.card_area().unwrap();
        assert!(scene.press_card((x + 9, y + 9)));
        assert_eq!(scene.scheme_page, Page::Ready(full()));
        check(&scene);
        // Этот совет уже видели: сама тетрадь к нему больше не листает.
        scene.show_scheme(Page::Ready(0));
        scene.choose(Action::Close);
        scene.choose(Action::Schemes);
        assert_eq!(scene.scheme_page, Page::Ready(0));
    }
    let mut scene = terrace();
    scene.play_with(Device::Gamepad);
    fill_pail(&mut scene);
    until_offer(&mut scene);
    let how = scene.advice().unwrap();
    assert!(how.starts_with("Back - открыть схему"), "{how}");
}

/// Заказ у кузнеца виден на плашке, даже если остальное в неё не влезло, а нажатие ведёт к его кнопке.
#[test]
fn the_card_leads_to_the_order_at_the_smith() {
    for (screen, device) in screens() {
        let mut scene = terrace();
        scene.fit(screen.frame(), device);
        let purse = Purse {
            fish: Some(300),
            ..Purse::default()
        };
        scene.world.take_purse(purse, 7);
        scene.world.fulfil(Command::StartGhost(Draft::Page(full())));
        live(&mut scene, 0.3);
        let how = scene.advice().unwrap();
        let price = scene.world.kit_cost(&PAGES[full()].scheme());
        let order = format!("Открой схему на карточке · Детали за {price} рыб");
        assert!(how.starts_with(&order), "{screen:?}: {how}");
        scene.follow_card();
        assert_eq!(scene.scheme_page, Page::Ready(full()));
        assert!(sheet(&scene).area(Key::Kit).is_some());
    }
}

/// Что карточка говорит о деталях этой страницы: рецепт закрыт или открыт, рыбок нет или хватает, деталь в сундуке,
/// на земле, в рюкзаке, а её место занято. О деталях из `known` уже говорила.
fn part_cards(scene: &mut Scene, page: usize, known: &mut Vec<Item>) -> Vec<Card> {
    let home = scene.world.hero.position;
    let far = home.offset(-560., 0.);
    scene.world.fulfil(Command::StartGhost(Draft::Page(page)));
    let cells = scene.world.ghost_of(0).unwrap().cells.clone();
    let (x, y) = cell_of(home);
    let chest = Cell { x: x - 6, y };
    let mut cards = Vec::new();
    let mut ask = |world: &mut GameWorld| {
        cards.push(world.now(false).unwrap());
    };
    for spot in &cells {
        if known.contains(&spot.item) {
            continue;
        }
        known.push(spot.item);
        let world = &mut scene.world;
        // Всё, кроме этой детали, уже в рюкзаке, а сам котик далеко.
        world.bag.slots.fill(Stack::EMPTY);
        for other in cells.iter().filter(|other| other.item != spot.item) {
            world.bag.add(&world.catalog, Stack::new(other.item, 1));
        }
        world.hero.position = far;
        for fish in [0, 300] {
            world.purse.fish = Some(fish);
            ask(world);
        }
        let i = world.building_at(chest).unwrap();
        world.buildings[i].chest.as_mut().unwrap().slots[0] = Stack::new(spot.item, 1);
        ask(world);
        world.buildings[i].chest.as_mut().unwrap().slots[0] = Stack::EMPTY;
        world.drops.spill(Stack::new(spot.item, 1), far, false);
        ask(world);
        world.drops.list.clear();
        world.hero.position = center((spot.cell.x, spot.cell.y));
        world.bag.add(&world.catalog, Stack::new(spot.item, 1));
        ask(world);
        // Свободную клетку карточка нашла бы раньше занятой, поэтому камень стоит в каждой.
        let tiles = cells.iter().map(|spot| {
            let Cell { x, y } = spot.cell;
            (x, y, world.cells.tile(x, y))
        });
        let tiles: Vec<_> = tiles.collect();
        for &(x, y, _) in &tiles {
            world.set_tile(x, y, Tile::STONE.0);
        }
        ask(world);
        for (x, y, tile) in tiles {
            world.set_tile(x, y, tile);
        }
    }
    scene.world.hero.position = home;
    scene.world.fulfil(Command::DropGhost);
    cards
}

/// О схемах карточка говорит на языке игрока.
#[test]
fn the_cards_about_schemes_speak_every_language() {
    let is_russian = |words: &str| {
        words
            .chars()
            .any(|letter| matches!(letter, 'А'..='я' | 'Ё' | 'ё'))
    };
    let mut scene = terrace();
    fill_pail(&mut scene);
    until_offer(&mut scene);
    let mut cards = vec![scene.now.card.clone().unwrap()];
    // Издали она зовёт к постройке.
    let home = scene.world.hero.position;
    scene.world.hero.position = home.offset(-560., 0.);
    cards.push(scene.world.now(false).unwrap());
    scene.world.hero.position = home;
    let (x, y) = cell_of(home);
    let chest = Cell { x: x - 6, y };
    scene.world.build(Machine::Chest, chest).unwrap();
    for is_open in [false, true] {
        if is_open {
            for item in (1..Item::COUNT as u16).map(Item) {
                scene.world.bag.seen.insert(item);
            }
        }
        let mut known = Vec::new();
        for page in 0..PAGES.len() {
            cards.extend(part_cards(&mut scene, page, &mut known));
        }
    }
    let begins = |words: &str| cards.iter().any(|card| card.text.starts_with(words));
    for words in [
        "Деталь схемы",
        "Возьми из сундука",
        "Нажми на призрак",
        "Освободи место для схемы",
    ] {
        assert!(begins(words), "{words}");
    }
    let mut missed = BTreeSet::new();
    for code in ["en", "es", "pt", "id", "tr"] {
        scene.lang = crate::tr::Lang::from_code(code);
        for device in [Device::Keys, Device::Gamepad] {
            scene.play_with(device);
            for card in &cards {
                scene.now.card = Some(card.clone());
                let shown = scene.card_words().unwrap();
                let shown = shown.into_iter().chain([scene.tell(&card.detail)]);
                missed.extend(shown.filter(|words| is_russian(words)));
            }
        }
    }
    assert!(missed.is_empty(), "{missed:#?}");
}
