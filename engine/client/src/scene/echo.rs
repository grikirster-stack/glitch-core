//! Озеро с лапой на экране: сама лапа и всё, что рядом с ней, песенка над пианино, плашка и цвет слов
//! (scripts/world/star_echo.gd, scripts/ui/hud.gd). Рощу на горизонте рисует небо.
#[cfg(test)]
pub(super) mod tests;

use super::Scene;
use mur_glitch_core::{
    catalog::Machine,
    echo::song::{step_of, title},
    math::Vec2,
    world::{Deed, GameWorld},
};

/// Ноты пианино по ступеням.
pub(super) const NOTES: [&str; 8] = ["ДО", "РЕ", "МИ", "ФА", "СОЛЬ", "ЛЯ", "СИ", "ДО"];

impl Scene {
    /// Точный тап уже отправлен голове или рисунку. Палец отпустили — теперь плашка и «Действие» поют
    /// выбранное имя, а не меняют голос или форму второй раз. Не уводим прицел на чужую постройку.
    pub(super) fn after_choir_tap(&self, at: Vec2) -> Vec2 {
        let world = &self.world;
        let Some(shore) = world.echo.shore else {
            return at;
        };
        let palm = shore.at().offset(0., -30.);
        let paw = |point| {
            world
                .target(world.aim_cell(point))
                .is_some_and(|t| t.deed == Deed::Paw)
        };
        if world.choir_choice().is_some() && paw(at) && paw(palm) {
            palm
        } else {
            at
        }
    }

    /// Чего ждёт лапа и что сделает E. `true` — E сейчас сработает.
    pub(super) fn paw_words(&self) -> Option<(String, bool)> {
        self.target().filter(|target| target.deed == Deed::Paw)?;
        if self.by_touch() {
            if let Some((shape, name)) = self.world.choir_choice() {
                let words = format!("Спеть «{name}» · {}", shape.name());
                return Some((words, true));
            }
        }
        let words = self.world.paw_hint(self.aimed());
        let is_button = words.starts_with("[E]");
        let words = words.replace("[E] — ", "E - ").replace("[E] ", "E - ");
        Some((words, is_button))
    }

    /// Слова у озера светятся: о новом имени — цветом его лепестка.
    pub(super) fn paw_ink(&self, words: &str) -> Option<u32> {
        let ink = self.world.paw_ink(words)?;
        let part = |part: f32| (part * 255.).round() as u8;
        let [r, g, b] = [ink.r, ink.g, ink.b].map(part);
        Some(u32::from_be_bytes([0, r, g, b]))
    }
}

/// Какая нота стоит на пианино, а у рощи с именем — и песенка, которую с неё начинают.
pub(super) fn piano(world: &GameWorld, i: usize) -> Option<String> {
    if world.buildings[i].kind != Machine::Piano {
        return None;
    }
    let note = NOTES[usize::from(world.beams.placed()[i].dir & 7)];
    let Some(song) = world.piano_song(i) else {
        return Some(format!("Нота {note}"));
    };
    let notes = song.iter().filter_map(|&color| step_of(color));
    let notes: Vec<&str> = notes.map(|step| NOTES[step]).collect();
    Some(format!(
        "Нота {note}. Песенка «{}»: {}",
        title(&song),
        notes.join("-")
    ))
}
