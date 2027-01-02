//! Журнал: полки на мониторе и на телефоне, рамка, колесо, палец и всё, чем его закрывают.
mod yard;

use super::*;
use crate::{
    scene::{bag::Wish, tests::terrace},
    screen::Screen,
    worlds, Action,
};
use mur_glitch_core::{
    catalog::balance::BLUEPRINT_ORDER,
    chat::Mode,
    godot::{ConfigFile, Variant},
    inventory::Stack,
    profile::Profile,
    world::{
        save::{decode, encode},
        KnockStage, WorldFile,
    },
};

/// Котик с этими страницами и записками в журнале. Чертежей у него столько же, сколько страниц.
pub(super) fn reader(pages: &[Page], notes: i64, device: Device) -> Scene {
    let mut scene = terrace();
    let mut file = decode(&encode(&scene.world.save())).unwrap();
    let tales = scene.world.tales();
    let notes = (0..notes).map(|seed| Variant::from(tales.signed_note(seed).as_str()));
    let pages: Vec<i64> = pages.iter().map(|page| page.number()).collect();
    let plans = BLUEPRINT_ORDER.into_iter().take(pages.len());
    let mut diary = Variant::Nil;
    diary.set("read_chapters", Variant::from_iter(pages));
    diary.set("fragments", notes.collect::<Variant>());
    file.data.set("tech", diary);
    let player = worlds::player(&Profile::read(&ConfigFile::default()), device);
    scene.world = GameWorld::open(file, player).unwrap();
    for plan in plans {
        scene.world.team.blueprints.insert(plan);
    }
    let screen = match device {
        Device::Touch => Screen {
            size: (2400, 1080),
            dpi: 420,
            insets: [96, 0, 0, 0],
        },
        _ => Screen::default(),
    };
    scene.fit(screen.frame(), device);
    scene
}

pub(super) fn journal(scene: &Scene) -> &Journal {
    scene.journal.as_ref().unwrap()
}

/// Нажать посередине и отпустить.
pub(super) fn click(scene: &mut Scene, area: Area) {
    let ((left, top), (x, y)) = (scene.shape.stage(), area.middle());
    assert_eq!(scene.press_window((left + x, top + y), false, false), None);
    scene.release_window();
}

pub(super) fn place(scene: &Scene, wanted: Spot) -> Option<Area> {
    let mut spots = scene.journal_spots(journal(scene)).into_iter();
    spots
        .find(|(spot, _)| *spot == wanted)
        .map(|(_, area)| area)
}

/// Всё внутри окна, ничто ни на что не налезает, слова влезают в свои места.
pub(super) fn check(scene: &Scene) {
    let (plan, journal) = (scene.shelves(), journal(scene));
    let spots = scene.journal_spots(journal);
    let Area(left, top, across, down) = plan.frame;
    for (i, &(spot, Area(x, y, wide, tall))) in spots.iter().enumerate() {
        let inside = x >= left && y >= top && x + wide <= left + across && y + tall <= top + down;
        assert!(inside, "{spot:?}");
        for &(other, Area(u, v, w, h)) in &spots[..i] {
            let apart = x + wide <= u || u + w <= x || y + tall <= v || v + h <= y;
            assert!(apart, "{spot:?} и {other:?}");
        }
    }
    let known = |words: &str| {
        let mut letters = words.chars().filter(|&letter| letter != ' ');
        assert!(letters.all(text::knows), "{words}");
    };
    // Длинное имя обрывается между словами: целиком оно стоит на самой странице.
    for Row { words: name, .. } in scene.journal_rows(journal) {
        let shown = text::cut_words(&name, plan.letters());
        let rest = name.strip_prefix(shown.trim_end_matches('…')).unwrap();
        assert!(rest.is_empty() || rest.starts_with(' '), "{shown}");
        known(&shown);
    }
    let (Area(_, y, wide, tall), lines, shown) = scene.journal_page(journal);
    for line in &lines {
        let ink = line.inset + text::width(&line.words, plan.big) - plan.big;
        let wide = match line.part {
            Some(Part::Row { .. }) => wide - text::width(" ", plan.big) * farm::INDENT as i32,
            _ => wide,
        };
        assert!(ink <= wide, "{}", line.words);
        known(&line.words);
    }
    if let (Shelf::Finds, Some(find)) = (journal.shelf, journal.row) {
        // Имя и как вещь ставят стоят сбоку от значка.
        let room = plan.card.2 - scene.find_head() - 8;
        let name = scene.find_name(Item::collection()[find], room);
        assert!(name.len() as i32 * plan.line() <= scene.find_head() + 4);
        for (words, _) in name {
            assert!(text::width(&words, plan.big) - plan.big <= room, "{words}");
            known(&words);
        }
    }
    let turn = spots.iter().find(|(spot, _)| *spot == Spot::Turn);
    let floor = turn.map_or(y + tall, |(_, area)| area.1);
    let rows = shown.min(lines.len()) as i32;
    assert!(y + rows * plan.line() - 4 <= floor);
    assert_eq!(turn.is_some(), lines.len() > shown);
}

/// До каждого места можно дойти стрелками.
fn reach(scene: &mut Scene) {
    let spots = scene.journal_spots(journal(scene));
    let mut seen = vec![spots[0]];
    let mut i = 0;
    while i < seen.len() {
        for way in [(0, -1), (0, 1), (-1, 0), (1, 0)] {
            scene.point_to(seen[i].1);
            scene.steer(way);
            let at = scene.cursor();
            let next = spots.iter().find(|(_, area)| area.holds(at)).unwrap();
            if !seen.contains(next) {
                seen.push(*next);
            }
        }
        i += 1;
    }
    let lost = spots.iter().filter(|spot| !seen.contains(spot));
    assert_eq!(lost.collect::<Vec<_>>(), Vec::<&(Spot, Area)>::new());
}

#[test]
fn every_shelf_fits_and_the_frame_walks_all_over_it() {
    let few = [Page::Chapter(4), Page::Letter { land: 2, part: 1 }];
    let all: Vec<Page> = Page::all().collect();
    for device in [Device::Keys, Device::Touch] {
        for (pages, notes) in [(&[][..], 0), (&few, 2), (&all, 40)] {
            let mut scene = reader(pages, notes, device);
            scene.choose(Action::Journal);
            for shelf in Shelf::ALL
                .into_iter()
                .filter(|&shelf| shelf != Shelf::Finds)
            {
                scene.open_shelf(shelf);
                check(&scene);
                reach(&mut scene);
                for Row { id, .. } in scene.journal_rows(journal(&scene)) {
                    if let Some(area) = place(&scene, Spot::Row(id)) {
                        click(&mut scene, area);
                        assert_eq!(journal(&scene).row, Some(id));
                        check(&scene);
                    }
                }
            }
            // LB и RB перебирают полки по кругу.
            let shelf = journal(&scene).shelf;
            for _ in Shelf::ALL {
                scene.turn_section(1);
            }
            assert_eq!(journal(&scene).shelf, shelf);
            scene.turn_section(-1);
            assert_eq!(journal(&scene).shelf, Shelf::Farm);
        }
    }
}

#[test]
fn whoever_answered_the_core_has_a_star_in_the_list_of_letters() {
    // Письмо из Леса ещё не сложено, поэтому лётчица молчит.
    let found = Page::all().filter(|&page| {
        let is_lost = page == Page::Letter { land: 0, part: 2 };
        matches!(page, Page::Letter { .. }) && !is_lost
    });
    let pages: Vec<Page> = found.collect();
    for device in [Device::Keys, Device::Touch] {
        let mut scene = reader(&pages, 0, device);
        scene.choose(Action::Journal);
        scene.open_shelf(Shelf::Letters);
        let words =
            |scene: &Scene, row: usize| scene.journal_rows(journal(scene))[row].words.clone();
        assert_eq!(words(&scene, 6), format!("{} · 3/3", letter_land(6)));
        let before = scene.shot();
        scene.world.rainbow.sends = 1;
        let after = scene.shot();
        check(&scene);
        reach(&mut scene);
        assert_eq!(words(&scene, 0), format!("{} · 2/3", letter_land(0)));
        let (plan, (left, top)) = (scene.shelves(), scene.shape.stage());
        for row in 0..CREW {
            let Area(x, y, wide, tall) = plan.row(row, CREW + 1);
            let middle = (x + wide - STAR.0 * plan.big, y + tall / 2);
            let dot = ((top + middle.1) * scene.shape.size.0 + left + middle.0) as usize;
            let is_lit = row > 0;
            assert_eq!(after[dot] == 0xffffffff, is_lit, "{device:?}: строка {row}");
            assert_eq!(before[dot] == after[dot], !is_lit);
            if is_lit {
                let name = words(&scene, row);
                assert_eq!(name, letter_land(row as u8));
                let star = middle.0 - (STAR.1 + 1) * plan.big;
                assert!(x + 6 + text::width(&name, plan.big) <= star, "{name}");
            }
        }
    }
}

/// Котик, который держал в лапах каждую `step`-ю вещь.
fn finder(step: usize, device: Device) -> Scene {
    let mut scene = reader(&[], 0, device);
    for &item in Item::collection().iter().step_by(step) {
        scene.world.bag.seen.insert(item);
    }
    scene.choose(Action::Journal);
    scene.open_shelf(Shelf::Finds);
    scene
}

#[test]
fn every_find_has_a_card_and_the_frame_walks_over_them_all() {
    let count = Item::collection().len();
    for device in [Device::Keys, Device::Touch] {
        for step in [1, 3] {
            let mut scene = finder(step, device);
            let mut seen = vec![0];
            let mut others = Vec::new();
            let mut i = 0;
            while i < seen.len() {
                scene.choose_find(seen[i]);
                check(&scene);
                for way in [(0, -1), (0, 1), (-1, 0), (1, 0)] {
                    scene.choose_find(seen[i]);
                    scene.point_to_find();
                    scene.steer(way);
                    match scene.journal_spot(journal(&scene)).unwrap() {
                        // Рамка на вещи — и карточка о ней же.
                        Spot::Row(find) => {
                            assert_eq!(journal(&scene).row, Some(find));
                            if !seen.contains(&find) {
                                seen.push(find);
                            }
                        }
                        other if !others.contains(&other) => others.push(other),
                        _ => (),
                    }
                }
                i += 1;
            }
            assert_eq!(seen.len(), count);
            let to_shelves = others.iter().any(|spot| matches!(spot, Spot::Shelf(_)));
            // На мониторе карточки влезают целиком, и листать нечего.
            let to_turn = others.contains(&Spot::Turn) || device == Device::Keys;
            assert!(to_shelves && to_turn, "{others:?}");
        }
    }
}

#[test]
fn finds_open_on_the_thing_in_the_paw_and_hide_what_is_not_known() {
    let mut scene = finder(3, Device::Keys);
    let place = |item: Item| Item::collection().iter().position(|&other| other == item);
    assert_eq!(journal(&scene).row, Some(0), "в лапе пусто");
    let held = Item::LAMP;
    scene.world.bag.slots[0] = Stack::new(held, 3);
    scene.world.bag.seen.insert(held);
    scene.open_shelf(Shelf::Finds);
    assert_eq!(journal(&scene).row, place(held));
    assert_eq!(scene.find_name(held, 300)[0].0, "Фонарь");

    // Не видел — не назовём, а прочитал чертёж — уже можно.
    let maker = Item::PHAROS;
    scene.world.bag.seen = [held].into_iter().collect();
    assert_eq!(scene.find_name(maker, 300)[0].0, LOCKED);
    let words = |scene: &Scene| scene.journal_leaf(journal(scene), 200)[0].words.clone();
    scene.choose_find(place(maker).unwrap());
    assert_eq!(words(&scene), "Ещё не найдено. Подсказка — ниже.");
    scene.world.team.blueprints.insert(maker);
    assert_eq!(scene.find_name(maker, 300)[0].0, "Маяк");
    assert_eq!(words(&scene), maker.note().about);
    let all = Item::collection().len();
    let plans = BLUEPRINT_ORDER.len();
    assert_eq!(
        scene.journal_count(journal(&scene)),
        format!("Найдено 1 из {all} · чертежей 1 из {plans}")
    );
}

#[test]
fn a_finger_leafs_through_the_finds_and_a_tap_chooses_one() {
    let mut scene = finder(1, Device::Touch);
    let step = scene.shelves().cells.step;
    let cell = scene.find_cells(journal(&scene))[9].1;
    let ((left, top), (x, y)) = (scene.shape.stage(), cell.middle());
    let at = |rows: i32| (left + x, top + y - rows * step);
    assert_eq!(scene.press_window(at(0), false, false), None);
    for (rows, first) in [(3, 3), (1, 1), (-2, 0), (2, 4)] {
        scene.slide_window(at(rows));
        assert_eq!(journal(&scene).top, first);
    }
    scene.release_window();
    assert_eq!(journal(&scene).row, Some(0), "листали, а не выбирали");
    click(&mut scene, cell);
    assert_eq!(journal(&scene).row, Some(4 * 7 + 9));

    // Колесо листает то, над чем стоит мышь.
    let mut scene = finder(1, Device::Keys);
    scene.choose_find(
        Item::collection()
            .iter()
            .position(|&item| item == Item::BURNER)
            .unwrap(),
    );
    for (area, moved) in [(scene.find_grid(), (2, 0)), (scene.shelves().card, (2, 0))] {
        let ((left, top), (x, y)) = (scene.shape.stage(), area.middle());
        scene.pointer = (left + x, top + y);
        scene.scroll_window(2);
        let journal = journal(&scene);
        assert_eq!(
            (journal.top, journal.first),
            moved,
            "карточка горелки влезла целиком"
        );
    }
    scene.scroll_window(99);
    scene.pointer = (0, 0);
    let grid = scene.find_grid();
    let ((left, top), (x, y)) = (scene.shape.stage(), grid.middle());
    scene.pointer = (left + x, top + y);
    scene.scroll_window(99);
    let cells = scene.find_cells(journal(&scene));
    assert_eq!(cells.last().unwrap().0, Item::collection().len() - 1);
}

#[test]
fn the_world_page_tells_the_news_and_leafs_down_to_the_first_day() {
    for device in [Device::Keys, Device::Touch] {
        let mut scene = reader(&[], 0, device);
        scene.choose(Action::Journal);
        scene.open_shelf(Shelf::World);
        let lines = |scene: &Scene| -> Vec<String> {
            let leaf = scene.journal_leaf(journal(scene), 200).into_iter();
            leaf.map(|line| line.words).collect()
        };
        let blank = "Записей пока нет. Первая появится, когда в мире что-нибудь случится.";
        assert_eq!(lines(&scene).last().unwrap(), blank);
        let chronicle = &mut scene.world.chronicle;
        for day in 1..=20 {
            for (news, what) in [
                ("jump", ""),
                ("signal", ""),
                ("kitten", "Вареник"),
                ("letter", letter_title(2)),
                ("grove", ""),
            ] {
                chronicle.note(day, [news, "Мурзик", what], 32);
            }
            chronicle.close(day);
        }
        let told = lines(&scene);
        let first = told.iter().position(|words| words == "Хроника").unwrap() + 1;
        assert_eq!(
            told[first..first + 6],
            [
                "День 20",
                "  Рекорд прыжка: 32 м — Мурзик",
                "  К звёздам ушёл сигнал №32",
                "  Котёнок Вареник снят с крыши — герой дня: Мурзик",
                "  Сложено: «Письмо из Города котиков»",
                "  За озером выросла роща «Ра-ра»",
            ]
        );
        check(&scene);
        // Колесо и палец доходят до первого дня.
        scene.scroll_window(99);
        check(&scene);
        let (_, page, shown) = scene.journal_page(journal(&scene));
        assert_eq!(journal(&scene).first + shown, page.len());

        // Журнал откроется на той же полке.
        scene.choose(Action::Journal);
        scene.choose(Action::Journal);
        assert_eq!(journal(&scene).shelf, Shelf::World);
    }
}

#[test]
fn it_opens_on_the_last_page_and_any_way_closes_it() {
    let letter = Page::Letter { land: 3, part: 0 };
    let mut scene = reader(&[letter, Page::Chapter(2)], 0, Device::Keys);
    scene.choose(Action::Journal);
    assert_eq!(journal(&scene).shelf, Shelf::Diary);
    assert_eq!(journal(&scene).row, Some(2));
    // Непрочитанную главу не открыть, а на соседней полке ждёт письмо. Над главами стоит история.
    let locked = scene.shelves().row(1, 1 + TALE);
    click(&mut scene, locked);
    assert_eq!(journal(&scene).row, Some(2));
    let letters = place(&scene, Spot::Shelf(Shelf::Letters)).unwrap();
    click(&mut scene, letters);
    assert_eq!(journal(&scene).row, Some(3));

    scene.choose(Action::Journal);
    assert!(!scene.has_window());
    for close in [Action::Close, Action::Bag] {
        scene.choose(Action::Journal);
        scene.choose(close);
        assert!(!scene.has_window(), "{close:?}");
    }
    // Из рюкзака журнал открывается вместо него.
    scene.choose(Action::Bag);
    scene.choose(Action::Journal);
    assert!(!scene.window.open && scene.journal.is_some());
    let cross = scene.shelves().close;
    click(&mut scene, cross);
    assert!(!scene.has_window());
    scene.choose(Action::Journal);
    click(&mut scene, Area(0, 0, 9, 9));
    assert!(!scene.has_window(), "щёлкнули мимо окна");

    // На телефоне вокруг окна поля экрана: палец на них журнала не закрывает.
    let mut scene = reader(&[letter], 0, Device::Touch);
    scene.choose(Action::Journal);
    assert_eq!(journal(&scene).shelf, Shelf::Letters);
    click(&mut scene, Area(-60, 90, 9, 9));
    assert!(scene.has_window());
    let button = scene.shelves().close;
    click(&mut scene, button);
    assert!(!scene.has_window());

    // Клавиши N на телефоне нет: тетрадь схем открывают отсюда.
    scene.choose(Action::Journal);
    let schemes = place(&scene, Spot::Schemes).unwrap();
    click(&mut scene, schemes);
    assert!(scene.journal.is_none() && scene.schemes.is_some());
}

#[test]
fn a_long_page_is_turned_with_the_button_the_wheel_and_the_finger() {
    let mut scene = reader(&[], 40, Device::Touch);
    scene.choose(Action::Journal);
    let notes = place(&scene, Spot::Shelf(Shelf::Notes)).unwrap();
    click(&mut scene, notes);
    let (page, lines, shown) = scene.journal_page(journal(&scene));
    let last = lines.len() - shown;
    let turn = place(&scene, Spot::Turn).unwrap();
    // Кнопка листает по странице до самого конца, а с него — в начало.
    let mut stops = vec![0];
    while journal(&scene).first < last {
        click(&mut scene, turn);
        stops.push(journal(&scene).first);
    }
    let steps = stops.windows(2).map(|pair| pair[1] - pair[0]);
    assert!(
        steps.clone().all(|step| (1..shown).contains(&step)),
        "{stops:?}"
    );
    assert_eq!(stops.len(), 1 + last.div_ceil(shown - 1));
    click(&mut scene, turn);
    assert_eq!(journal(&scene).first, 0);

    scene.scroll_window(1);
    assert_eq!(journal(&scene).first, 3);
    scene.scroll_window(-9);
    assert_eq!(journal(&scene).first, 0);

    // Палец ведёт страницу за собой, а поднятый уже нет.
    let line = scene.shelves().line();
    let ((left, top), (x, y)) = (scene.shape.stage(), page.middle());
    let at = |rows: i32| (left + x, top + y - rows * line);
    assert_eq!(scene.press_window(at(0), false, false), None);
    scene.slide_window((at(0).0, at(0).1 - SWIPE / 2));
    assert_eq!(journal(&scene).first, 0, "палец дрогнул");
    for (rows, first) in [(5, 5), (2, 2), (-3, 0)] {
        scene.slide_window(at(rows));
        assert_eq!(journal(&scene).first, first);
    }
    scene.release_window();
    scene.slide_window(at(6));
    assert_eq!(journal(&scene).first, 0);
}

#[test]
fn a_letter_shows_its_parts_and_where_the_rest_is() {
    let parts = [0, 2].map(|part| Page::Letter { land: 0, part });
    let mut scene = reader(&parts, 0, Device::Keys);
    scene.choose(Action::Journal);
    let leaf = |scene: &Scene| scene.journal_leaf(journal(scene), 200);
    let lines = leaf(&scene);
    // Слова на бумаге, а над ними на ней же лежат картинки.
    let is_written = |line: &&Line| line.is_sheet && !line.words.is_empty();
    let sheet = |lines: &[Line]| lines.iter().filter(is_written).count();
    assert_eq!(sheet(&lines), 2);
    let hint = "Этот кусочек — в терминале края «СНЕГ».";
    let words: Vec<_> = lines.iter().map(|line| &line.words).collect();
    assert!(words.contains(&&hint.to_string()), "{words:?}");

    // С сервера в Снег не летают: журнал не зовёт туда, где не побывать.
    scene.world.open_to_guests(Mode::Phrases);
    let lines = leaf(&scene);
    let hint = "Это письмо само залетит в окно котолёта. Собери груз и лети!";
    let told = lines.iter().map(|line| line.words.as_str());
    assert_eq!(told.collect::<Vec<_>>().join(" ").matches(hint).count(), 1);
    assert!(!lines.iter().any(|line| line.words.contains("терминале")));

    // Сложенное письмо подписано, а в шапке его считают.
    let all = [0, 2, 1].map(|part| Page::Letter { land: 0, part });
    let mut scene = reader(&all, 0, Device::Keys);
    scene.choose(Action::Journal);
    let lines = leaf(&scene);
    assert_eq!(sheet(&lines), 3);
    let tales = scene.world.tales();
    assert!(lines.iter().any(|line| line.words == tales.letter_sign(0)));
    assert_eq!(scene.journal_count(journal(&scene)), "Глав 0/9 · писем 1/7");
}

#[test]
fn the_selected_letter_has_the_same_mint_marker_with_a_mouse_and_a_finger() {
    for device in [Device::Keys, Device::Touch] {
        let letter = Page::Letter { land: 3, part: 0 };
        let mut scene = reader(&[letter], 0, device);
        scene.choose(Action::Journal);
        let letters = place(&scene, Spot::Shelf(Shelf::Letters)).unwrap();
        click(&mut scene, letters);
        let crew = scene.shelves().row(CREW, CREW + 1);
        click(&mut scene, crew);
        assert_eq!(journal(&scene).row, Some(CREW));

        let mut pixels = vec![0; 640 * 360];
        let mut canvas = Canvas::new(&mut pixels, (640, 360));
        scene.draw_journal(&mut canvas, journal(&scene));
        let color = |Area(x, y, ..): Area, offset| pixels[(y * 640 + x + offset) as usize];
        let size = scene.shelves().big;
        let mint = 0xff000000 | crate::title::MINT;
        assert_eq!(color(crew, 2 * size - 1), mint);
        assert_eq!(color(crew, 2 * size), 0xff000000 | crate::title::CHOSEN);
        assert_ne!(color(scene.shelves().row(3, CREW + 1), 0), mint);
    }
}

/// Дневник, письма и записки семёрки на языке игрока: тексты собирает ядро на нём, а шапку, полки,
/// подсказки и пустые страницы переводит словарь. И всё влезает в свои места.
#[test]
fn the_diary_letters_and_notes_speak_every_language() {
    use crate::{render::Canvas, tr::Lang};
    let russian = |words: &str| {
        words
            .chars()
            .any(|letter| matches!(letter, 'А'..='я' | 'Ё' | 'ё'))
    };
    let mut pages = vec![Page::Chapter(0), Page::Chapter(1), Page::Chapter(5)];
    pages.extend((0..PARTS).map(|part| Page::Letter { land: 0, part }));
    pages.push(Page::Letter { land: 3, part: 1 });
    for code in ["en", "es", "pt", "id", "tr"] {
        for device in [Device::Keys, Device::Touch, Device::Gamepad] {
            let mut scene = reader(&pages, 3, device);
            scene.lang = Lang::from_code(code);
            scene.open_journal();
            for shelf in [Shelf::Diary, Shelf::Letters, Shelf::Notes, Shelf::World] {
                scene.open_shelf(shelf);
                let rows = scene.journal_rows(journal(&scene)).len().max(1);
                for row in 0..rows {
                    if shelf != Shelf::Notes && shelf != Shelf::World {
                        scene.journal.as_mut().unwrap().row = Some(row);
                    }
                    let journal = journal(&scene);
                    let (_, lines, _) = scene.journal_page(journal);
                    let lines = lines.iter().map(|line| line.words.as_str());
                    let left: Vec<_> = lines.filter(|words| russian(words)).collect();
                    assert!(
                        left.is_empty(),
                        "{code} {device:?} {shelf:?} {row}: {left:?}"
                    );
                    check(&scene);
                    let mut pixels = vec![0; (STAGE.size.0 * STAGE.size.1) as usize];
                    let mut canvas = Canvas::new(&mut pixels, STAGE.size);
                    canvas.lang = scene.lang;
                    let drawn = text::shown(|| scene.draw_journal(&mut canvas, journal));
                    let left: Vec<_> = drawn.iter().filter(|words| russian(words)).collect();
                    assert!(
                        left.is_empty(),
                        "{code} {device:?} {shelf:?} {row}: {left:?}"
                    );
                }
            }
        }
    }
}

/// Просили читать вслух — открытая страница звучит сама, письмо — нотой своего автора, а приписка — голосом тени.
#[test]
fn an_open_page_is_read_aloud_and_the_next_one_starts_anew() {
    use crate::{
        narrator::{Line, Rank},
        scene::{
            aloud::{seat_tone, TWIN},
            tests::live,
        },
    };
    let mut pages = vec![Page::Chapter(0), Page::Chapter(1)];
    pages.extend((0..PARTS).map(|part| Page::Letter { land: 2, part }));
    let mut scene = reader(&pages, 0, Device::Keys);
    let mut profile = Profile::read(&ConfigFile::default());
    profile.aloud = true;
    scene.obey(&profile);
    let told = |scene: &mut Scene| -> Vec<Line> {
        live(scene, 1.);
        scene.take_aloud()
    };
    told(&mut scene);
    scene.choose(Action::Journal);
    let letter = told(&mut scene);
    let is_whole = |lines: &[Line]| {
        let (first, rest) = lines.split_first().unwrap();
        first.rank == Rank::Page && rest.iter().all(|line| line.rank == Rank::Letter)
    };
    assert!(is_whole(&letter), "{letter:?}");
    let tales = scene.world.tales();
    let voiced = |text: String| letter.iter().find(|line| line.text == text).unwrap().tone;
    for part in 0..PARTS {
        assert_eq!(voiced(tales.letter_part(2, part).into()), seat_tone(2));
    }
    if let Some(twin) = tales.letter_twin(2) {
        assert_eq!(voiced(twin.into()), TWIN);
    }
    assert_eq!(told(&mut scene), [], "второй раз не читает");

    // Листают быстро: звучит та глава, на которой остановились.
    scene.open_shelf(Shelf::Diary);
    for row in [1, 0] {
        live(&mut scene, 0.2);
        scene.journal.as_mut().unwrap().row = Some(row);
    }
    let chapter = told(&mut scene);
    assert!(is_whole(&chapter));
    let words: Vec<_> = chapter.iter().map(|line| line.text.as_str()).collect();
    let text = tales.chapters[0].text.split_whitespace();
    assert!(words.contains(&text.collect::<Vec<_>>().join(" ").as_str()));
    assert!(chapter.iter().all(|line| line.tone == 0));
    // На полке с вещами слушать нечего.
    scene.open_shelf(Shelf::Finds);
    assert_eq!(told(&mut scene), []);
}

/// Динамик стоит под каждой страницей, которую читают. Нажал — её читают вслух, ещё раз — молчат. У вещей, хозяйства и мира слушать нечего, а
/// «Кто есть кто» занимают котики.
#[test]
fn the_speaker_stands_under_every_page_with_words() {
    let pages = [Page::Chapter(0), Page::Letter { land: 0, part: 0 }];
    for device in [Device::Keys, Device::Touch] {
        for (shelf, row, is_told) in [
            (Shelf::Diary, Some(TALE), true),
            (Shelf::Diary, Some(0), true),
            (Shelf::Letters, Some(0), true),
            (Shelf::Letters, Some(CREW), false),
            (Shelf::Notes, None, true),
            (Shelf::Finds, Some(0), false),
            (Shelf::Farm, None, false),
            (Shelf::World, None, false),
        ] {
            let mut scene = reader(&pages, 3, device);
            scene.open_journal();
            scene.open_shelf(shelf);
            scene.journal.as_mut().unwrap().row = row;
            check(&scene);
            let voice = place(&scene, Spot::Voice);
            assert_eq!(voice.is_some(), is_told, "{device:?} {shelf:?} {row:?}");
            let Some(voice) = voice else { continue };
            for was_on in [false, true] {
                scene.reads_aloud = was_on;
                click(&mut scene, voice);
                let asked = scene.learnt.take();
                let Some(Wish::Set("access", "aloud", Variant::Bool(on))) = asked else {
                    panic!("{shelf:?}: динамик молчит");
                };
                assert_eq!(on, !was_on);
                assert_eq!(journal(&scene).row, row, "страница та же");
            }
        }
    }
}

/// У каждого дела на странице истории слева картинка, и слова её не задевают. Вслух читают одни слова.
#[test]
fn every_deed_of_the_story_has_its_picture() {
    for device in [Device::Keys, Device::Touch] {
        for code in ["ru", "en", "es", "pt", "id", "tr"] {
            let mut scene = reader(&[], 0, device);
            scene.lang = Lang::from_code(code);
            scene.world.knock.stage = KnockStage::Answered;
            scene.open_tale();
            check(&scene);
            let acts = scene.world.story_page().into_iter();
            let todos: Vec<_> = acts.flat_map(|act| act.todos).collect();
            assert!(todos.len() > 2, "{todos:?}");
            let (_, lines, _) = scene.journal_page(journal(&scene));
            let tokens: Vec<_> = lines.iter().filter_map(|line| line.token).collect();
            assert_eq!(tokens, Vec::from_iter(todos.iter().map(|todo| todo.token)));
            let side = Heading::CELLS * scene.shelves().big;
            let beside = lines.iter().filter(|line| [STEP, FACT].contains(&line.ink));
            assert!(beside.clone().count() >= 2 * todos.len());
            assert!(beside.into_iter().all(|line| line.inset > side));
            let told = scene.journal_words().into_iter().map(|(words, _)| words);
            assert!(told
                .into_iter()
                .any(|words| words == scene.tell(&todos[0].text)));
        }
    }
}

/// Журнал на каждом языке для вычитки: `MUR_FRAMES=папка cargo test journal_frames -- --ignored`.
#[test]
#[ignore = "пишет кадры на диск для глаз человека"]
fn journal_frames_for_proofreading() {
    use crate::{render::Canvas, tr::Lang};
    let folder = std::path::PathBuf::from(std::env::var("MUR_FRAMES").expect("MUR_FRAMES"));
    std::fs::create_dir_all(&folder).unwrap();
    let mut pages = vec![Page::Chapter(0), Page::Chapter(1)];
    pages.extend((0..PARTS).map(|part| Page::Letter { land: 0, part }));
    for code in ["ru", "en", "es", "pt", "id", "tr"] {
        for device in [Device::Keys, Device::Touch] {
            for (shelf, row, name) in [
                (Shelf::Diary, Some(TALE), "story"),
                (Shelf::Diary, Some(0), "diary"),
                (Shelf::Letters, Some(0), "letter"),
                (Shelf::Letters, Some(CREW), "crew"),
                (Shelf::Notes, None, "notes"),
                (Shelf::Letters, None, "no-letters"),
                (Shelf::Notes, None, "no-notes"),
            ] {
                let mut scene = match name.strip_prefix("no-") {
                    Some(_) => reader(&[], 0, device),
                    None => reader(&pages, 9, device),
                };
                scene.lang = Lang::from_code(code);
                scene.world.knock.stage = KnockStage::Answered;
                scene.open_journal();
                scene.open_shelf(shelf);
                let journal_now = scene.journal.as_mut().unwrap();
                if row.is_some() {
                    // Одного из семёрки только что тронули.
                    (journal_now.row, journal_now.called) = (row, Some((3, 0.)));
                }
                journal_now.age = 0.4;
                let (wide, tall) = STAGE.size;
                let mut pixels = vec![0u32; (wide * tall) as usize];
                let mut canvas = Canvas::new(&mut pixels, STAGE.size);
                canvas.lang = scene.lang;
                scene.draw_journal(&mut canvas, journal(&scene));
                let bytes: Vec<u8> = pixels.iter().flat_map(|dot| dot.to_le_bytes()).collect();
                let file = format!("journal-{code}-{device:?}-{name}-{wide}x{tall}.bgra");
                std::fs::write(folder.join(file), bytes).unwrap();
            }
        }
    }
}

/// Полка находок на языке игрока: названия, как вещь ставят и рассказ о каждой.
#[test]
fn the_finds_speak_every_language() {
    use crate::{
        scene::tests::{
            language::LANGUAGES,
            proof::{seats, Proof},
        },
        tr::Lang,
    };
    let mut proof = Proof::new("finds");
    for code in ["ru"].into_iter().chain(LANGUAGES) {
        // Находок много: каждую читаем на одном экране, следующую — на соседнем.
        let mut scenes = seats().map(|(screen, home, device)| {
            let mut scene = reader(&[], 0, home);
            for item in Item::collection() {
                scene.world.bag.seen.insert(*item);
            }
            scene.fit(screen.frame(), home);
            scene.play_with(device);
            scene.lang = Lang::from_code(code);
            scene.open_journal();
            scene.open_shelf(Shelf::Finds);
            proof.read(&mut scene, "open");
            scene
        });
        for find in 0..Item::collection().len() {
            let scene = &mut scenes[find % scenes.len()];
            scene.journal.as_mut().unwrap().row = Some(find);
            proof.read(scene, &format!("find{find:03}"));
        }
    }
    proof.done();
}

/// Прибавились страницы — журнал откроется на новой. А нового нет — на истории: по ней видно, что делать дальше.
#[test]
fn it_opens_on_the_story_when_there_is_nothing_new_to_read() {
    let open = |scene: &mut Scene| {
        scene.choose(Action::Journal);
        let journal = journal(scene);
        (journal.shelf, journal.row)
    };
    let lines = |scene: &Scene| -> Vec<String> {
        let leaf = scene.journal_leaf(journal(scene), 200).into_iter();
        leaf.map(|line| line.words).collect()
    };
    for device in [Device::Keys, Device::Touch] {
        let mut scene = reader(&[], 0, device);
        assert_eq!(open(&mut scene), (Shelf::Diary, Some(TALE)));
        assert_eq!(
            lines(&scene)[..4],
            ["История «Отзовись!»", "", "Кто стучит?", "Дождись вечера"]
        );
        let rows = scene.journal_rows(journal(&scene));
        assert_eq!((rows.len(), rows[0].words.as_str()), (10, "История"));
        check(&scene);
        reach(&mut scene);

        let mut scene = reader(&[Page::Chapter(2)], 0, device);
        assert_eq!(open(&mut scene), (Shelf::Diary, Some(2)));
        scene.close_window();
        assert_eq!(open(&mut scene), (Shelf::Diary, Some(TALE)));
        // До главы — одно нажатие, и обратно тоже.
        for row in [2, TALE] {
            let area = place(&scene, Spot::Row(row)).unwrap();
            click(&mut scene, area);
            assert_eq!(journal(&scene).row, Some(row));
        }
    }

    // В мастерской истории нет, и журнал там прежний.
    let mut scene = reader(&[], 0, Device::Keys);
    let player = worlds::player(&Profile::read(&ConfigFile::default()), Device::Keys);
    scene.world = GameWorld::new_workshop(31337, Biome::Meadow, player, 1);
    assert_eq!(open(&mut scene), (Shelf::Diary, None));
    assert_eq!(lines(&scene)[0], "Страниц пока нет");
    assert_eq!(scene.journal_rows(journal(&scene)).len(), 9);
}

/// Писем и стука у мира с именем нет, и журнал за ними зовёт в свой мир. А на странице «История» — чем живёт этот.
#[test]
fn a_named_world_does_not_promise_letters() {
    use crate::{
        scene::tests::language::{is_russian, LANGUAGES},
        tr::Lang,
    };
    let file = include_str!("../../../../../../worlds/murgrad.json");
    let player = worlds::player(&Profile::read(&ConfigFile::default()), Device::Keys);
    let mut scene = reader(&[], 0, Device::Keys);
    scene.world = WorldFile::read(file).unwrap().found(31337, player);
    let page = |scene: &mut Scene, shelf: Shelf| -> String {
        scene.choose(Action::Journal);
        scene.open_shelf(shelf);
        check(scene);
        let words = scene.journal_words().into_iter().map(|(words, _)| words);
        let words = words.collect::<Vec<_>>().join(" ");
        scene.choose(Action::Close);
        words.replace('\u{a0}', " ")
    };
    let letters = page(&mut scene, Shelf::Letters);
    assert!(letters.starts_with("Здесь писем нет"), "{letters}");
    assert!(letters.contains("«Свободную игру»"), "{letters}");
    let story = page(&mut scene, Shelf::Diary);
    for words in [
        "Мир, который поёт",
        "Пончик живёт у таблички",
        "Дождись вечера",
    ] {
        assert!(story.contains(words), "{words}: {story}");
    }
    for code in LANGUAGES {
        scene.lang = Lang::from_code(code);
        for shelf in [Shelf::Letters, Shelf::Diary] {
            let words = page(&mut scene, shelf);
            assert!(!is_russian(&words), "{code}: {words}");
        }
    }
}

/// Всё, что умеет сказать страница истории, есть в словаре каждого языка. Слова со вставками проверяет соседний тест.
#[test]
fn every_word_of_the_story_is_translated() {
    use crate::{
        scene::tests::language::{is_russian, LANGUAGES},
        tr::Lang,
    };
    let source = include_str!("../../../../../src/world/now/farm/story/page.rs");
    let code = source
        .lines()
        .filter(|line| !line.trim_start().starts_with("//"));
    let words = code.flat_map(|line| line.split('"').skip(1).step_by(2));
    let words: Vec<_> = words
        .filter(|words| is_russian(words) && !words.contains('{'))
        .collect();
    assert!(words.len() > 30, "{}", words.len());
    for code in LANGUAGES {
        let lang = Lang::from_code(code);
        let left = words.iter().filter(|words| is_russian(&lang.shown(words)));
        let left: Vec<_> = left.collect();
        assert!(left.is_empty(), "{code}: {left:?}");
    }
}

/// Страница истории на каждом языке и за каждым экраном: от первого утра до звёзд.
#[test]
fn the_story_speaks_every_language() {
    use crate::scene::tests::proof::{proofread, Proof};
    use mur_glitch_core::{
        afar::Name,
        echo::song::{Shape, Song, SCALE},
        world::{petal, KnockStage, PawShore, StarPhase},
        worldgen::Cell,
    };
    fn sing(world: &mut GameWorld, names: usize) {
        let mut song = Song::default();
        (song.color, song.beats) = (SCALE[0], 2);
        (song.awake, song.fallen) = (true, true);
        for (i, shape) in Shape::ALL.into_iter().enumerate().take(names + 1).skip(1) {
            song.remember(shape);
            assert!(song.learn(shape, SCALE[i], &[SCALE[i], SCALE[0], SCALE[i]]));
        }
        world.echo.song = song;
    }
    fn light(world: &mut GameWorld) {
        world.rainbow.cell = Some(world.land.camp);
        world.rainbow.arcs = 0x3f;
    }
    fn flood(world: &mut GameWorld) {
        let bank = world.land.camp;
        let palm = Cell {
            x: bank.x + 2,
            ..bank
        };
        world.echo.shore = Some(PawShore { bank, palm });
    }
    fn pick(world: &mut GameWorld) {
        world.bag.slots[0] = Stack::new(petal(SCALE[1]), 1);
    }
    type Step = (&'static str, fn(&mut GameWorld));
    // Первый день: журнал ещё пустой.
    let dawn: [Step; 1] = [("dawn", |_| ())];
    // Сложено одно письмо, и впереди почти всё.
    let morning: [Step; 10] = [
        ("first", |_| ()),
        ("called", |world| world.knock.stage = KnockStage::Called),
        ("taken", |world| {
            world.knock.stage = KnockStage::Done;
            world.bag.slots.fill(Stack::EMPTY);
        }),
        ("bloomed", |world| world.echo.song.awake = true),
        ("grove", |world| sing(world, 0)),
        ("lake", flood),
        ("deed", pick),
        ("petal", |world| {
            assert!(world.echo.song.remember(Shape::Lake))
        }),
        ("shut", |world| world.voyage.visited.push(Biome::Snow)),
        ("signal", light),
    ];
    // Сложены три письма из семи, лепесток в лапках, и ядро ждёт сигнала.
    let noon: [Step; 1] = [("noon", |world| {
        world.knock.stage = KnockStage::Done;
        world.voyage.visited.extend([Biome::Snow, Biome::Mushroom]);
        sing(world, 0);
        flood(world);
        pick(world);
        light(world);
        assert!(world.echo.song.remember(Shape::Lake));
    })];
    // Сложены все письма, и семеро уже отозвались.
    let evening: [Step; 4] = [
        ("names", |world| {
            world.knock.stage = KnockStage::Done;
            sing(world, 0);
            light(world);
            (world.rainbow.sends, world.rainbow.heard) = (1, 0x7f);
        }),
        ("meeting", |world| {
            sing(world, 6);
            world.rainbow.heard = 0xff;
        }),
        ("stars", |world| assert!(world.echo.song.plant(SCALE[2]))),
        ("named", |world| {
            world.befriend_star(Name::numbered(77).unwrap());
            world.afar.phase = StarPhase::Named;
        }),
    ];
    let one: Vec<Page> = (0..PARTS)
        .map(|part| Page::Letter { land: 0, part })
        .collect();
    let all: Vec<Page> = Page::all().collect();
    let is_known = |page: &&Page| {
        !matches!(
            page,
            Page::Letter {
                land: 2..=4 | 6,
                ..
            }
        )
    };
    let some: Vec<Page> = all.iter().filter(is_known).copied().collect();
    let days = [
        (Vec::new(), &dawn[..]),
        (one, &morning[..]),
        (some, &noon[..]),
        (all, &evening[..]),
    ];
    for (pages, steps) in days {
        let begin = || reader(&pages, 0, Device::Keys);
        proofread(Proof::new("story"), begin, |scene, look| {
            for (name, change) in steps {
                change(&mut scene.world);
                scene.open_tale();
                look(scene, name);
            }
        });
    }
}
