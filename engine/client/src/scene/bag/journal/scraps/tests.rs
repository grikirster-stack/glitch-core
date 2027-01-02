//! «Записки»: у каждой свой листочек, слова рядом с ним, а пустая полка показывает, где искать.
use super::{
    super::{
        tests::{check, journal, reader},
        Shelf,
    },
    *,
};
use crate::{screen::Device, tr::Lang, Action};
use mur_glitch_core::lore::Page;

const HOMES: [Device; 2] = [Device::Keys, Device::Touch];

/// Журнал на этой полке, а в нём столько записок.
fn open(shelf: Shelf, notes: i64, device: Device) -> Scene {
    let mut scene = reader(&[], notes, device);
    scene.choose(Action::Journal);
    scene.open_shelf(shelf);
    scene
}

/// На любом языке у каждой записки свой листочек, и друг на друга они не ложатся, а слова — сбоку.
#[test]
fn every_note_has_a_scrap_beside_its_words() {
    const NOTES: i64 = 40;
    for device in HOMES {
        for code in ["ru", "en", "es", "pt", "id", "tr"] {
            let mut scene = open(Shelf::Notes, NOTES, device);
            scene.lang = Lang::from_code(code);
            scene.journal.as_mut().unwrap().tales = scene.world.tales_in(scene.lang.tongue());
            check(&scene);
            let line = scene.shelves().line();
            let (_, lines, shown) = scene.journal_page(journal(&scene));
            let pinned = (0..).zip(&lines);
            let pinned = pinned.filter_map(|(row, line)| Some((row, line.pinned?)));
            let tops: Vec<(i32, Scrap)> = pinned
                .map(|(row, Pinned { scrap, down })| (row * line + down, scrap))
                .collect();
            let words: BTreeSet<&str> = scene.world.diary.notes().collect();
            assert!(words.len() < NOTES as usize, "одинаковых не бывает");
            assert_eq!(tops.len(), words.len());
            for pair in tops.windows(2) {
                assert!(pair[1].0 - pair[0].0 >= CARD.1 + 2, "{device:?} {code}");
            }
            let known = |(_, scrap): &(i32, Scrap)| matches!(scrap, Scrap::Note(Some(_)));
            assert!(tops.iter().all(known));
            assert!(tops.last().unwrap().0 + CARD.1 <= lines.len() as i32 * line);
            let beside = lines.iter().filter(|line| !line.words.is_empty());
            assert!(beside.clone().all(|line| line.inset >= CARD.0));
            // Целиком видно хотя бы три.
            let whole = scene.scraps_shown(journal(&scene));
            let whole = whole.iter().filter(|(.., rows)| *rows == (0, CARD.1));
            assert!(whole.count() >= 3, "{device:?} {code}: {shown}");
        }
    }
}

/// Страницу пролистали — листочек у края обрезан и за страницу не выходит.
#[test]
fn a_scrap_never_leaves_its_page() {
    for device in HOMES {
        let mut scene = open(Shelf::Notes, 30, device);
        let mut cut = 0;
        for _ in 0..40 {
            scene.scroll_journal(1);
            let (Area(_, y, _, tall), ..) = scene.journal_page(journal(&scene));
            for (_, Area(_, top, ..), (from, to)) in scene.scraps_shown(journal(&scene)) {
                assert!(top + from >= y - 2 && top + to <= y + tall, "{device:?}");
                cut += usize::from((from, to) != (0, CARD.1));
            }
        }
        assert!(cut > 10, "{device:?}: {cut}");
    }
}

/// Читать ещё нечего: листочек показывает, где письма и записки ищут. Вслух читают одни слова.
#[test]
fn an_empty_shelf_shows_where_to_look() {
    for device in HOMES {
        for (shelf, wanted) in [
            (Shelf::Letters, Scrap::NoLetters),
            (Shelf::Notes, Scrap::NoNotes),
        ] {
            let scene = open(shelf, 0, device);
            check(&scene);
            let shown = scene.scraps_shown(journal(&scene));
            let scraps: Vec<_> = shown
                .iter()
                .map(|&(scrap, _, rows)| (scrap, rows))
                .collect();
            assert_eq!(scraps, [(wanted, (0, CARD.1))], "{device:?}");
            let told = scene.journal_words().into_iter();
            assert_eq!(told.filter(|(words, _)| !words.is_empty()).count(), 2);
        }
        // Первое письмо уже есть — и на его странице листочка нет.
        let mut scene = reader(&[Page::Letter { land: 0, part: 0 }], 0, device);
        scene.choose(Action::Journal);
        scene.open_shelf(Shelf::Letters);
        assert!(scene.scraps_shown(journal(&scene)).is_empty());
    }
}

/// Вслух записки читают подряд, каждую целиком.
#[test]
fn notes_are_read_aloud_whole() {
    let scene = open(Shelf::Notes, 5, Device::Touch);
    let told: Vec<String> = scene
        .journal_words()
        .into_iter()
        .map(|(words, _)| words)
        .collect();
    let notes = scene.world.diary.notes().rev();
    let notes: Vec<String> = notes.map(|note| scene.lang.quote(note)).collect();
    assert_eq!(told, notes);
}
