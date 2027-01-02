//! Меню и главы: «Играть» ведёт в следующую, журнал возвращает в начатую, а страница «Главы» помещается и
//! слушается рамки.
use super::*;
use crate::{scene::Trip, title::beside, Device, Gamepad};
use mur_glitch_core::campaign::Station;
use std::collections::BTreeSet;

fn list(trip: &Trip) -> &List {
    let menu = trip.app.menu.as_ref().unwrap();
    menu.chapters.as_ref().expect("открыта страница «Главы»")
}

/// Рядом с Бабушкой нажать «Понятно!»: первое дело первой главы.
fn meet_grandma(trip: &mut Trip) {
    trip.come(Station::Table);
    trip.press(Action::Use);
    trip.live(0.1);
    trip.press(Action::Enter);
    trip.live(0.1);
    assert!(trip.has(Station::Table));
}

#[test]
fn play_leads_through_the_campaign_and_then_to_the_free_game() {
    let mut trip = Trip::new("play", Device::Keys);
    trip.press(Action::Enter);
    let state = trip.app.summary();
    assert!(state.starts_with("world=31337 biome=0 "), "{state}");
    assert!(state.ends_with(" chapter=1 stage=0 found=0"), "{state}");
    // Только погуляли — и журнала нет.
    trip.live(0.5);
    trip.app.leave();
    let own = trip.app.worlds.clone();
    let journal = flights::path(&own, Chapter::Postcard);
    assert!(trip.app.in_menu() && !journal.exists());

    for chapter in Chapter::ALL {
        flights::pass(&own, chapter, 1, None).unwrap();
    }
    trip.app.find_worlds();
    trip.press(Action::Enter);
    let state = trip.app.summary();
    assert!(
        !state.contains("chapter=") && state.contains(" bag="),
        "{state}"
    );
}

#[test]
fn the_journal_keeps_every_deed_and_is_not_a_world() {
    let mut trip = Trip::new("journal", Device::Keys);
    trip.play();
    meet_grandma(&mut trip);
    let own = trip.app.worlds.clone();
    let journal = flights::path(&own, Chapter::Postcard);
    assert!(journal.is_file(), "дело записано сразу");
    // Игру закрыли, не выходя в меню.
    let folder = trip.folder.clone();
    let mut next = App::game(&folder).unwrap().at_menu();
    assert_eq!(next.summary(), "menu=1 worlds=0");
    next.open_chapters();
    assert!(next.menu.as_ref().unwrap().chapters.as_ref().unwrap().rows[0].is_kept);
    next.begin_flight(Chapter::Postcard);
    assert!(next.summary().ends_with(" chapter=1 stage=0 found=1"));

    // Пауза обещает запомнить место, и оно вспоминается: котик там, где его оставили.
    let away = trip.scene().world().hero.position.offset(160., 0.);
    trip.app
        .scene
        .as_mut()
        .unwrap()
        .map_to_save()
        .hero
        .teleport(away);
    trip.scene().open_pause();
    trip.click("В меню");
    assert!(trip.scene().confirming_exit());
    trip.click("Назад");
    assert!(!trip.scene().confirming_exit() && trip.scene().is_paused());
    trip.click("В меню");
    trip.click("Выйти в меню");
    assert!(trip.app.in_menu() && journal.is_file());
    trip.press(Action::Enter);
    let back = trip.scene().world().hero.position;
    assert!(back.distance_to(away) < 24., "{back:?} {away:?}");

    // «Начать главу заново» спрашивает дважды.
    trip.scene().open_pause();
    trip.click("Начать главу заново");
    assert!(trip.has(Station::Table));
    assert!(trip.app.back());
    assert!(trip.scene().is_paused() && trip.has(Station::Table));
    trip.click("Начать главу заново");
    trip.click("Точно?");
    assert!(!trip.has(Station::Table) && !trip.scene().is_paused());
    assert!(!journal.exists());
}

#[test]
fn two_windows_do_not_replace_a_journal_or_add_it_to_world_history() {
    let mut trip = Trip::new("two-journals", Device::Keys);
    trip.play();
    let mut second = App::game(&trip.folder).unwrap().at_menu();
    second.begin_flight(Chapter::Postcard);
    meet_grandma(&mut trip);
    let own = trip.app.worlds.clone();
    let journal = flights::path(&own, Chapter::Postcard);
    let original = std::fs::read(&journal).unwrap();
    second.scene.as_mut().unwrap().touched = true;
    assert!(second.store().is_err());
    assert!(std::fs::read(&journal).unwrap() == original);

    second.begin_flight(Chapter::Postcard);
    assert!(second.summary().ends_with(" chapter=1 stage=0 found=1"));
    let mut menu = App::game(&trip.folder).unwrap().at_menu();
    menu.open_chapters();
    menu.heed_chapters(Some(Plea::Confirm(Chapter::Postcard)));
    second.scene.as_mut().unwrap().map_to_save().clock.day += 1;
    second.advance(100);
    let new = std::fs::read(&journal).unwrap();
    assert!(new != original);
    assert!(trip.app.store().is_err());
    trip.app
        .grant(Some(crate::Wish::Restart(Chapter::Postcard)));
    assert!(trip.has(Station::Table));
    assert!(std::fs::read(&journal).unwrap() == new);
    menu.heed_chapters(Some(Plea::Restart(Chapter::Postcard)));
    assert!(menu.in_menu());
    assert!(std::fs::read(&journal).unwrap() == new);
    assert!(!own.join("history").exists());
    assert!(trip.app.own.is_empty());
}

#[test]
fn the_page_chooses_continues_and_starts_over() {
    let mut trip = Trip::new("page", Device::Keys);
    let own = trip.app.worlds.clone();
    flights::pass(&own, Chapter::Postcard, 2, None).unwrap();
    trip.app.find_worlds();
    trip.play();
    trip.come(Station::Ryzh);
    trip.press(Action::Use);
    trip.live(0.1);
    trip.press(Action::Enter);
    trip.live(0.1);
    trip.app.leave();

    trip.app.open_chapters();
    assert_eq!(list(&trip).chosen, Chapter::Radio);
    assert_eq!(list(&trip).label(Spot::Go), "Продолжить");
    // Третья закрыта: рамка её пропускает, а палец узнаёт почему.
    trip.press(Action::Down);
    assert_eq!(list(&trip).focus, Spot::Go);
    let (_, (x, y, ..)) = list(&trip).spots()[2];
    trip.tap((x + 5, y + 5));
    assert_eq!(list(&trip).chosen, Chapter::Radio);
    assert_eq!(list(&trip).told, "Сначала пройди главу 2");
    // Пройденную можно пройти ещё раз.
    trip.press(Action::Up);
    trip.press(Action::Up);
    assert_eq!(list(&trip).chosen, Chapter::Postcard);
    assert_eq!(list(&trip).label(Spot::Go), "Ещё раз");
    trip.press(Action::Down);

    // «Сначала» спрашивает дважды, а любой другой шаг её отменяет.
    trip.press(Action::Right);
    trip.press(Action::Right);
    assert_eq!(list(&trip).focus, Spot::Anew);
    trip.press(Action::Enter);
    assert_eq!(list(&trip).label(Spot::Anew), "Точно?");
    // При наведении на подтверждение рамка меняется, но вопрос остаётся красным.
    for pointed in [Some(Spot::Anew), Some(Spot::Chapter(Chapter::Postcard))] {
        let mut pixels = vec![0; 640 * 360];
        let mut c = Canvas::new(&mut pixels, (640, 360));
        list(&trip).draw(&mut c, false, pointed, false);
        assert_eq!(pixels[316 * 640 + 284], 0xff000000 | CONFIRM);
        // Нижний край строки: у выбранной он мятный.
        let edge = |row: i32| pixels[((ROW.1 + STEP * row + ROW.3 - 2) * 640 + 68) as usize];
        assert_eq!(edge(1), 0xff000000 | crate::title::MINT);
        assert_ne!(edge(0), 0xff000000 | crate::title::MINT);
    }
    assert!(trip.app.back());
    assert_eq!(list(&trip).label(Spot::Anew), "Сначала");
    trip.press(Action::Enter);
    assert_eq!(list(&trip).label(Spot::Anew), "Точно?");
    trip.tap((BACK.0 + 8, BACK.1 + 8));
    assert_eq!(list(&trip).label(Spot::Anew), "Сначала");
    trip.press(Action::Enter);
    trip.press(Action::Left);
    trip.press(Action::Right);
    assert_eq!(list(&trip).label(Spot::Anew), "Сначала");
    trip.press(Action::Left);
    trip.press(Action::Enter);
    assert!(trip.has(Station::Ryzh), "продолжили");
    trip.app.leave();
    trip.app.open_chapters();
    for action in [Action::Right, Action::Right, Action::Enter, Action::Enter] {
        trip.press(action);
    }
    assert!(!trip.has(Station::Ryzh), "начали сначала");
    assert!(!trip.scene().has_opening(), "картинки уже видели");

    // B геймпада и «Назад» телефона закрывают страницу, а меню остаётся.
    trip.app.leave();
    for by_pad in [true, false] {
        trip.app.open_chapters();
        if by_pad {
            let buttons = crate::Button::B.bit();
            trip.app.gamepad(Gamepad {
                buttons,
                ..Gamepad::default()
            });
            trip.app.gamepad(Gamepad::default());
        } else {
            assert!(trip.app.back());
        }
        assert!(trip.app.in_menu() && trip.app.menu.as_ref().unwrap().chapters.is_none());
    }
}

/// Пройденную главу со страницы открывают вместе с картинками: пересмотреть их больше негде. А начатую — сразу с того места, где
/// котика оставили.
#[test]
fn the_pictures_of_a_passed_chapter_can_be_seen_again() {
    let mut trip = Trip::new("again", Device::Touch);
    flights::pass(&trip.app.worlds, Chapter::Postcard, 3, None).unwrap();
    trip.app.find_worlds();
    for has_pictures in [true, false] {
        trip.app.open_chapters();
        let (_, (x, y, ..)) = list(&trip).spots()[0];
        trip.tap((x + 5, y + 5));
        trip.tap((GO.0 + 8, GO.1 + 8));
        let mission = trip.scene().world().mission.as_ref().unwrap();
        assert_eq!(mission.chapter, Chapter::Postcard);
        assert_eq!(trip.scene().has_opening(), has_pictures);
        trip.app.back();
        trip.live(0.1);
        meet_grandma(&mut trip);
        trip.app.leave();
    }
}

#[test]
fn every_chapter_fits_the_page() {
    for chapter in Chapter::ALL {
        let book = chapter.book();
        assert!(wrap(book.brief, LETTERS.0).len() <= 3, "{chapter:?}");
        let teaches = format!("Чему учит: {}", book.teaches);
        assert!(teaches.chars().count() <= LETTERS.1, "{teaches}");
        // Слева от названия поле, справа — звёзды или слово.
        let title = format!("{}. {}", chapter.number(), book.title);
        assert!(text::width(&title, 2) < ROW.2 - 24 - 64 - 48, "{title}");
        // Под «Играть» в меню.
        let note = format!("«{}» · глава {} из 6", book.title, chapter.number());
        assert!(text::width(&note, 1) <= 292, "{note}");
    }
    let last = ROW.1 + STEP * (Chapter::ALL.len() as i32 - 1) + ROW.3;
    assert!(last < ABOUT.0 && ABOUT.0 + 3 * 18 + 10 < ABOUT.1 && ABOUT.1 + 7 < GO.1);
}

#[test]
fn a_frame_reaches_every_button_of_the_menu() {
    use crate::title::{Pick, ITEMS};
    let index = |pick: Pick| ITEMS.iter().position(|item| item.0 == pick).unwrap();
    // «Обновить» появляется, только когда вышла новая версия, а альбом — с первым снимком. Пока их нет, рамка на них не
    // наступает.
    let (corner, album) = (Pick::Update, Pick::Album);
    for hidden in [&[corner, album][..], &[corner], &[album], &[]] {
        let mut seen = BTreeSet::from([index(Pick::Play)]);
        let mut queue = vec![Pick::Play];
        while let Some(pick) = queue.pop() {
            for way in [(-1, 0), (1, 0), (0, -1), (0, 1)] {
                // На строке со стрелками влево и вправо листают её саму.
                let next = if pick.turns() && way.0 != 0 {
                    continue;
                } else {
                    beside(pick, way, hidden)
                };
                if seen.insert(index(next)) {
                    queue.push(next);
                }
            }
        }
        assert!(hidden.iter().all(|&pick| !seen.contains(&index(pick))));
        assert_eq!(seen.len(), ITEMS.len() - hidden.len());
    }
    let hidden = [corner, album];
    let down = |pick| beside(pick, (0, 1), &hidden);
    assert!(down(Pick::Play) == Pick::Daily && down(Pick::Daily) == Pick::Free);
    assert!(down(Pick::Free) == Pick::Resume);
    assert!(beside(Pick::Resume, (1, 0), &hidden) == Pick::Chapters);
}

#[test]
fn every_chapter_reads_and_fits_in_every_language() {
    use crate::title::languages::{drawn, russian, LANGUAGES};
    for code in LANGUAGES {
        let mut trip = Trip::new(&format!("chapters-{code}"), Device::Keys);
        trip.app.profile.language = code.into();
        trip.app.open_chapters();
        let lang = crate::tr::Lang::from_code(code);
        for chapter in Chapter::ALL {
            let list = trip.app.menu.as_mut().unwrap().chapters.as_mut().unwrap();
            list.chosen = chapter;
            list.told = "Журнал недоступен".into();
            let lines = drawn(&trip.app);
            let left: Vec<_> = lines.iter().filter(|line| russian(line)).collect();
            assert!(left.is_empty(), "{code} {chapter:?}: {left:?}");
            assert!(
                lines.iter().all(|line| text::width(line, 1) <= 600),
                "{code}"
            );
            // Описание и «чему учит» кончаются над строкой ответа.
            let book = chapter.book();
            let teaches = lang.fill("Чему учит: {skill}", &[("skill", lang.text(book.teaches))]);
            let (big, brief, teaches) = about(lang.text(book.brief), &teaches);
            let under = ABOUT.0 + brief.len() as i32 * (7 * big + 4) + 3 + teaches.len() as i32 * 9;
            assert!(under <= ABOUT.1, "{code} {chapter:?}: {under}");
        }
    }
}
