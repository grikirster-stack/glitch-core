//! Полка «Мир»: карточка мира и его хроника, новые смены сверху (`JournalPanel._draw_world` из
//! scripts/ui/journal_panel.gd). Слова — engine/src/world/chronicle.rs.
use super::{farm::ink, Leaf, Scene, DIM, GOLD, HEAD, TEXT};

impl Scene {
    pub(super) fn lay_world(&self, leaf: &mut Leaf) {
        for (tone, words) in self.world.world_card() {
            leaf.say(&words, ink(tone));
        }
        leaf.gap();
        leaf.say("Хроника", HEAD);
        let mut pages = self.world.chronicle.pages().peekable();
        if pages.peek().is_none() {
            let words = "Записей пока нет. Первая появится, когда в мире что-нибудь случится.";
            leaf.say(words, DIM);
        }
        for (days, events) in pages {
            leaf.say(&days, GOLD);
            for words in events {
                leaf.inset(&words, TEXT);
            }
        }
    }
}
