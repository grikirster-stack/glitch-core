//! «Кто есть кто»: семеро стоят на странице, каждый у своего имени, и отзывается тот, кого тронули.
use super::{
    super::{
        tests::{check, click, journal, place, reader},
        Shelf, CREW,
    },
    *,
};
use crate::{scene::STEP, screen::Device, tr::Lang, Action};
use mur_glitch_core::{lore::Page, seven::CALLED};
use std::collections::BTreeSet;

const HOMES: [Device; 2] = [Device::Keys, Device::Touch];

/// Ещё ли машет тот, кого позвали.
fn is_waving(journal: &Journal) -> bool {
    journal
        .called
        .is_some_and(|(_, at)| journal.age - at < CALLED)
}

fn open(device: Device) -> Scene {
    let mut scene = reader(&[Page::Letter { land: 0, part: 0 }], 0, device);
    scene.choose(Action::Journal);
    let book = scene.journal.as_mut().unwrap();
    (book.shelf, book.row) = (Shelf::Letters, Some(CREW));
    scene
}

/// На любом языке все семеро помещаются на страницу, и слова не налезают на котиков.
#[test]
fn all_seven_stand_on_the_page_in_every_language() {
    for device in HOMES {
        for code in ["ru", "en", "es", "pt", "id", "tr"] {
            let mut scene = open(device);
            scene.lang = Lang::from_code(code);
            scene.journal.as_mut().unwrap().tales = scene.world.tales_in(scene.lang.tongue());
            check(&scene);
            let shown = scene.friends_shown(journal(&scene));
            let roles: Vec<usize> = shown.iter().map(|&(role, _)| role).collect();
            assert_eq!(roles, Vec::from_iter(0..ROLES.len()), "{device:?} {code}");
            assert!(
                shown.iter().all(|(_, area)| area.3 >= TALL - 2),
                "{device:?} {code}"
            );
            let (_, lines, _) = scene.journal_page(journal(&scene));
            let named = lines.iter().filter(|line| line.inset == INSET);
            assert!(named.clone().count() >= 2 * ROLES.len());
            // Имя того же цвета, что и огонёк на перекличке.
            let hues: BTreeSet<u32> = named.map(|line| line.ink).collect();
            assert_eq!(hues.len(), ROLES.len() + 1);
        }
    }
}

/// Тронул котика — звякнул его звоночек, и он помахал. У соседа звоночек другой.
#[test]
fn a_touched_cat_rings_its_own_bell() {
    for device in HOMES {
        let mut scene = open(device);
        let mut heard = BTreeSet::new();
        for role in 0..ROLES.len() {
            let area = place(&scene, Spot::Friend(role)).unwrap();
            scene.cues.clear();
            click(&mut scene, area);
            let [Cue { sound, pitch, .. }] = scene.cues[..] else {
                panic!("один звоночек: {:?}", scene.cues);
            };
            assert_eq!(sound, Sound::KnockDing);
            heard.insert(pitch.low.to_bits());
            assert_eq!(journal(&scene).called.map(|(called, _)| called), Some(role));
            assert!(is_waving(journal(&scene)), "{device:?}");
            assert_eq!(journal(&scene).row, Some(CREW), "страница та же");
        }
        assert_eq!(heard.len(), ROLES.len());
        for _ in 0..(CALLED / STEP) as usize + 2 {
            scene.journal.as_mut().unwrap().step(STEP);
        }
        assert!(!is_waving(journal(&scene)));
    }
}
