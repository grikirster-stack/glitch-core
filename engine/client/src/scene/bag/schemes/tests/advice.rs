//! «Сейчас пригодится»: советы двору в тетради и строка о них в ленте.
use super::*;
use mur_glitch_core::{
    body::cell_of,
    catalog::{balance::PAIL_CAP, Machine},
    world::{Advice, Work},
};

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

/// Прожить столько секунд ленты.
fn wait(scene: &mut Scene, seconds: u32) {
    for _ in 0..seconds {
        scene.advise(1.);
    }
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
    let said = |scene: &Scene| {
        feed(scene)
            .iter()
            .any(|said| said.contains("Поможет схема"))
    };
    scene.choose(Action::Schemes);
    wait(&mut scene, 200);
    assert!(!said(&scene));
    scene.choose(Action::Close);
    scene.world.fulfil(Command::StartGhost(Draft::Page(0)));
    wait(&mut scene, 200);
    assert!(!said(&scene));
    // Призрак убран — совет держится двадцать секунд, и лента о нём говорит.
    scene.world.fulfil(Command::DropGhost);
    wait(&mut scene, 30);
    assert!(said(&scene));
}
