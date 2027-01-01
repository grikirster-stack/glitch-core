//! Что игрок видит, для «Записи прогона»: карточку «Сейчас» и открытое окно.
use super::Scene;
use mur_glitch_core::world::{Record, Sight};

impl Scene {
    /// Записать прошедший шаг. `still` — сколько секунд игру не трогали.
    pub(crate) fn keep_record(&mut self, record: &mut Record, still: f64) {
        self.mark_lens();
        let sight = Sight {
            card: self.now.card.as_ref(),
            window: self.window_name(),
            still,
        };
        record.step(&mut self.world, &sight);
    }

    /// Какое окно открыто. Два сразу — то, что сверху.
    fn window_name(&self) -> Option<&'static str> {
        match () {
            () if self.is_paused() => Some("пауза"),
            () if self.is_naming() => Some("имя"),
            () if self.is_chatting() => Some("чат"),
            () if self.sample.is_some() => Some("образец"),
            () if self.board.is_some() => Some("склад"),
            () if self.clues.is_some() => Some("доска улик"),
            () if self.score.is_some() => Some("ноты"),
            () if self.postcard.as_ref().is_some_and(|card| card.is_album()) => Some("альбом"),
            () if self.postcard.is_some() => Some("открытка"),
            () if self.storybook.is_some() => Some("своя сказка"),
            // Круг голосов: у телескопа имя придумывают, а котёнку-певуну его поют.
            () if self.chant.is_some() => Some("имя звезды"),
            () if self.lookout.is_some() => Some("телескоп"),
            () if self.station.is_some() => Some("станция главы"),
            () if self.logbook.is_some() => Some("бортовой журнал"),
            () if self.world.is_over() && self.has_finale() => Some("итог одной жизни"),
            () if self.has_opening() => Some("картинки перед главой"),
            () if self.has_finale() => Some("итог главы"),
            () if self.neuron.is_some() => Some("нейрон"),
            () if self.clockwork.is_some() => Some("пульт"),
            () if self.display.is_some() => Some("экран"),
            () if self.journal.is_some() => Some("журнал"),
            () if self.schemes.is_some() => Some("схемы"),
            // Рюкзак открывают и сам по себе, и вместе с сундуком.
            () if self.world.opened().is_some() => Some("сундук"),
            () if self.window.open => Some("рюкзак"),
            () => self.editor.is_some().then_some("обзор мастерской"),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::super::{tests::terrace, Whom};
    use mur_glitch_core::{catalog::Machine, worldgen::Cell};

    /// Под этими именами окна попадают в запись: «окно «рюкзак» — 0:04».
    #[test]
    fn a_window_goes_by_the_name_a_player_knows() {
        let mut scene = terrace();
        let chest = Cell { x: 102, y: 13 };
        scene.world.build(Machine::Chest, chest).unwrap();
        assert_eq!(scene.window_name(), None);
        scene.open_window(None);
        assert_eq!(scene.window_name(), Some("рюкзак"));
        scene.open_window(Some(chest));
        assert_eq!(scene.window_name(), Some("сундук"));
        scene.close_window();
        scene.open_journal();
        assert_eq!(scene.window_name(), Some("журнал"));
        scene.close_window();
        scene.open_schemes();
        assert_eq!(scene.window_name(), Some("схемы"));
        scene.open_chant(Whom::Star);
        assert_eq!(scene.window_name(), Some("имя звезды"));
        scene.open_pause();
        assert_eq!(scene.window_name(), Some("пауза"));
        scene.chant = None;
        scene.resume();
        assert_eq!(scene.window_name(), None);
    }
}
