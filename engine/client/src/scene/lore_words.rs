//! Слова Первой семёрки в строках ядра — на языке игрока. Ядро пишет по-русски: «Терминал «Ангар 6-Г»:
//! глава журнала и подарок.», «Записка: «…»». Места, записки и подсказки писем на другом языке
//! собирают заново из тех же чисел ([`Tales::new_in`](mur_glitch_core::lore::Tales::new_in)), а здесь
//! русские слова меняют на них до того, как словарь переведёт остальную строку.
use super::Scene;
use crate::tr::Lang;
use mur_glitch_core::{
    lore::{note_words, Lore, Tongue, LETTER_COUNT},
    world::GameWorld,
};
use std::cmp::Reverse;

#[derive(Default)]
pub(super) struct LoreWords {
    /// Для какого языка, дома, края и скольких записок собраны пары.
    made_for: Option<(Lang, i64, i64, usize)>,
    /// Русские слова и они же на языке игрока, длинные раньше.
    pairs: Vec<(String, String)>,
}

impl Scene {
    /// Строка ядра со словами семёрки на языке игрока. По-русски — как есть.
    pub(super) fn with_lore_words(&mut self, text: &str) -> String {
        let tongue = self.lang.tongue();
        if tongue.is_source() {
            return text.into();
        }
        let world = &self.world;
        let notes = world.diary.saved_notes().count();
        let key = (self.lang, world.home, world.land.seed, notes);
        if self.lore_words.made_for != Some(key) {
            let pairs = pairs(world, tongue);
            self.lore_words = LoreWords {
                made_for: Some(key),
                pairs,
            };
        }
        let mut line = text.to_owned();
        for (said, shown) in &self.lore_words.pairs {
            if line.contains(said.as_str()) {
                line = line.replace(said.as_str(), shown);
            }
        }
        line
    }
}

/// Места края и глав, записки журнала и подсказки писем: по-русски и на языке игрока.
fn pairs(world: &GameWorld, tongue: &'static dyn Tongue) -> Vec<(String, String)> {
    let (said, shown) = (world.tales(), world.tales_in(tongue));
    let (here, there) = (
        &world.land.lore,
        Lore::generate_in(world.home, world.land.seed, tongue),
    );
    let mut pairs: Vec<(String, String)> = Vec::new();
    pairs.extend(here.ruins.iter().cloned().zip(there.ruins.iter().cloned()));
    pairs.extend(
        here.tunnels
            .iter()
            .cloned()
            .zip(there.tunnels.iter().cloned()),
    );
    pairs.push((here.crystal.clone(), there.crystal.clone()));
    let places = said.chapters.iter().zip(&shown.chapters);
    pairs.extend(places.map(|(said, shown)| (said.place.clone(), shown.place.clone())));
    let notes = world.diary.saved_notes();
    pairs.extend(notes.map(|saved| (note_words(saved).to_owned(), shown.read_note(saved))));
    let hints = (0..LETTER_COUNT).map(|land| (said.letter_hint(land), shown.letter_hint(land)));
    pairs.extend(hints);
    pairs.retain(|(said, shown)| !said.is_empty() && said != shown);
    pairs.sort_by_key(|(said, _)| Reverse(said.chars().count()));
    pairs.dedup();
    pairs
}

#[cfg(test)]
mod tests {
    use super::super::tests::terrace;
    use super::*;
    use crate::{screen::Device, worlds};
    use mur_glitch_core::{
        godot::{ConfigFile, Variant},
        profile::Profile,
        world::save::{decode, encode},
    };

    #[test]
    fn a_terminal_note_and_place_are_said_in_the_players_language() {
        let mut scene = terrace();
        let mut file = decode(&encode(&scene.world.save())).unwrap();
        let saved = scene.world.tales().signed_note(7);
        let mut tech = Variant::Nil;
        tech.set(
            "fragments",
            Variant::from_iter([Variant::from(saved.as_str())]),
        );
        file.data.set("tech", tech);
        let player = worlds::player(&Profile::read(&ConfigFile::default()), Device::Keys);
        scene.world = GameWorld::open(file, player).unwrap();
        let place = scene.world.land.lore.ruins[0].clone();
        let note = note_words(&saved).to_owned();
        // Так терминал говорит в ленту: две строки.
        let lines = [
            format!("Терминал «{place}»: записка и подарок."),
            format!("Записка: «{note}»"),
        ];
        for code in ["en", "es", "pt", "id", "tr"] {
            scene.lang = Lang::from_code(code);
            for line in &lines {
                let swapped = scene.with_lore_words(line);
                assert!(
                    !swapped.contains(&place) && !swapped.contains(&note),
                    "{code}: {swapped}"
                );
                let said = scene.translated(&swapped).unwrap_or(swapped);
                let russian = said
                    .chars()
                    .any(|letter| matches!(letter, 'А'..='я' | 'Ё' | 'ё'));
                assert!(!russian, "{code}: {said}");
            }
        }
        scene.lang = Lang::default();
        assert_eq!(scene.with_lore_words(&lines[1]), lines[1]);
    }
}
