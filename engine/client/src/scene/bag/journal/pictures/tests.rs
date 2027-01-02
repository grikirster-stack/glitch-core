//! Картинки письма на странице журнала: какие видно, как их листают и открывают на весь экран.
use super::{
    super::{
        tests::{check, click, journal, place, reader},
        Spot,
    },
    *,
};
use crate::{screen::Device, Action};
use mur_glitch_core::lore::{CHAPTERS, PARTS};
use std::collections::BTreeSet;

const HOMES: [Device; 2] = [Device::Keys, Device::Touch];

fn letter(land: u8, parts: &[u8]) -> Vec<Page> {
    let parts = parts.iter();
    parts.map(|&part| Page::Letter { land, part }).collect()
}

/// Точки этого места страницы.
fn dots(scene: &Scene, Area(x, y, wide, tall): Area) -> Vec<u32> {
    let size = crate::screen::STAGE.size;
    let mut pixels = vec![0; (size.0 * size.1) as usize];
    scene.draw_journal(&mut Canvas::new(&mut pixels, size), journal(scene));
    let rows = (y..y + tall).flat_map(|y| (x..x + wide).map(move |x| (y * size.0 + x) as usize));
    rows.map(|dot| pixels[dot]).collect()
}

/// Найденный кусочек — картинка, а вместо ненайденного пустая рамка. Слова стоят под ними и ни на что не налезают.
#[test]
fn a_found_piece_is_a_picture_and_a_lost_one_is_an_empty_frame() {
    for device in HOMES {
        let mut scene = reader(&letter(2, &[0, 2]), 0, device);
        scene.open_letter(2);
        check(&scene);
        let Area(x, y, wide, tall) = place(&scene, Spot::Pictures).unwrap();
        assert_eq!((wide, tall), (STRIP, PICTURE.1));
        let Area(left, top, across, _) = scene.journal_page(journal(&scene)).0;
        assert!(
            x >= left && y > top && x + wide <= left + across,
            "{device:?}"
        );
        let blank = 0xff000000 | EMPTY;
        let is_empty = [0, 1, 2].map(|part| {
            let corner = (x + part * (PICTURE.0 + APART) + 1, y + 1);
            let corner = Area(corner.0, corner.1, PICTURE.0 - 2, PICTURE.1 - 2);
            let dots = dots(&scene, corner);
            dots.iter().filter(|dot| **dot == blank).count() * 2 > dots.len()
        });
        assert_eq!(is_empty, [false, true, false], "{device:?}");
        // Первая строка слов — под картинками.
        let (_, lines, _) = scene.journal_page(journal(&scene));
        let row = lines
            .iter()
            .position(|line| line.is_sheet && !line.words.is_empty());
        let line = scene.shelves().line();
        assert!(
            top + row.unwrap() as i32 * line >= y + tall + 2,
            "{device:?}"
        );
    }
}

/// У семёрки одна и та же шёрстка в каждом письме, но в другом доме она другая.
#[test]
fn another_home_has_other_cats() {
    let mut scene = reader(&letter(1, &[0, 1, 2]), 0, Device::Keys);
    scene.open_letter(1);
    let area = place(&scene, Spot::Pictures).unwrap();
    let before = dots(&scene, area);
    assert_eq!(dots(&scene, area), before);
    scene.world.home += 1;
    assert!(dots(&scene, area) != before);
}

/// Коснулся — картинки на весь экран, «Назад» — снова то же письмо. А провёл пальцем — страница листается.
#[test]
fn a_tap_shows_them_large_and_back_is_the_same_letter() {
    for device in HOMES {
        let mut scene = reader(&letter(3, &[0, 1, 2]), 0, device);
        scene.open_letter(3);
        let area = place(&scene, Spot::Pictures).unwrap();
        click(&mut scene, area);
        assert!(scene.has_opening() && scene.journal.is_none(), "{device:?}");
        for _ in 0..40 {
            scene.step(|_| false, Default::default());
        }
        scene.choose_opening(Action::Close);
        assert!(!scene.has_opening());
        assert_eq!(journal(&scene).row, Some(3), "{device:?}");

        let ((left, top), (x, y)) = (scene.shape.stage(), area.middle());
        scene.press_window((left + x, top + y), false, false);
        scene.slide_window((left + x, top + y - 40));
        scene.release_window();
        assert!(!scene.has_opening(), "{device:?}");
        assert_eq!(journal(&scene).first > 0, device == Device::Touch);
    }
}

/// Страницу листают — картинки уходят вверх вместе со словами, и нажать на ушедшие нельзя.
#[test]
fn the_pictures_leave_with_the_page() {
    let mut scene = reader(&letter(4, &[0, 1, 2]), 0, Device::Touch);
    scene.open_letter(4);
    let mut last = place(&scene, Spot::Pictures).unwrap().3;
    let mut rows = 0;
    while let Some(Area(_, _, _, tall)) = place(&scene, Spot::Pictures) {
        assert!(tall <= last);
        last = tall;
        check(&scene);
        dots(&scene, Area(0, 0, 640, 360));
        scene.scroll_page(1);
        rows += 1;
        assert!(rows < 40, "письмо длиннее страницы телефона");
    }
    assert!(rows > 1);
    dots(&scene, Area(0, 0, 640, 360));
    check(&scene);
}

/// У каждой главы дневника — своя крупная картинка, а слова под ней. Нажимать её незачем.
#[test]
fn a_chapter_has_one_large_picture() {
    for device in HOMES {
        let pages: Vec<Page> = (0..CHAPTERS).map(Page::Chapter).collect();
        let mut scene = reader(&pages, 0, device);
        scene.open_journal();
        let mut seen = BTreeSet::new();
        for chapter in 0..CHAPTERS {
            let book = scene.journal.as_mut().unwrap();
            (book.shelf, book.row, book.first) = (Shelf::Diary, Some(chapter.into()), 0);
            check(&scene);
            assert!(place(&scene, Spot::Pictures).is_none());
            let spread = scene.picture_place(journal(&scene)).unwrap();
            let ((x, y), (from, to)) = (spread.corner, spread.rows);
            assert!(y >= from && y + LARGE.1 <= to, "{device:?} {chapter}");
            let picture = dots(&scene, Area(x, y, LARGE.0, LARGE.1));
            assert!(seen.insert(picture), "{chapter}: такая уже была");
            let (Area(_, top, ..), lines, _) = scene.journal_page(journal(&scene));
            let words = lines
                .iter()
                .rposition(|line| line.words.is_empty())
                .unwrap()
                + 1;
            assert!(words < lines.len(), "под картинкой есть слова");
            let line = scene.shelves().line();
            assert!(top + words as i32 * line >= y + LARGE.1 + 2, "{chapter}");
        }
        // Страницу истории и записки она не трогает.
        scene.open_tale();
        assert!(scene.picture_place(journal(&scene)).is_none());
    }
}

/// Кусочков у письма столько же, сколько картинок.
#[test]
fn there_is_a_picture_for_every_piece() {
    assert_eq!(usize::from(PARTS), FRAMES);
}

/// Кадры для глаз человека: `MUR_FRAMES=папка cargo test frames_of_letter_pages -- --ignored`.
#[test]
#[ignore = "пишет кадры на диск для глаз человека"]
fn frames_of_letter_pages() {
    let folder = std::path::PathBuf::from(std::env::var("MUR_FRAMES").expect("MUR_FRAMES"));
    for device in HOMES {
        for chapter in [1, 7] {
            let mut scene = reader(&[Page::Chapter(chapter)], 0, device);
            scene.open_journal();
            let book = scene.journal.as_mut().unwrap();
            (book.shelf, book.row, book.age) = (Shelf::Diary, Some(chapter.into()), 3.5);
            let page = dots(&scene, Area(0, 0, 640, 360)).into_iter();
            let bytes: Vec<u8> = page.flat_map(u32::to_le_bytes).collect();
            let file = format!("{device:?}-chapter-{chapter}-640x360.bgra");
            std::fs::write(folder.join(file), bytes).unwrap();
        }
        for (name, land, parts) in [("whole", 1, &[0, 1, 2][..]), ("torn", 4, &[0, 1][..])] {
            let mut scene = reader(&letter(land, parts), 0, device);
            scene.open_letter(land);
            scene.journal.as_mut().unwrap().step(3.);
            for (turn, rows) in [0, 2].into_iter().enumerate() {
                scene.scroll_page(rows);
                let page = dots(&scene, Area(0, 0, 640, 360)).into_iter();
                let bytes: Vec<u8> = page.flat_map(u32::to_le_bytes).collect();
                let file = format!("{device:?}-{name}-{turn}-640x360.bgra");
                std::fs::write(folder.join(file), bytes).unwrap();
            }
        }
    }
}
