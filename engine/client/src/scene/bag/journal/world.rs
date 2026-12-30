//! Полка «Мир»: карточка мира и его хроника, новые смены сверху (`JournalPanel._draw_world` из
//! scripts/ui/journal_panel.gd). Слова — engine/src/world/chronicle.rs.
use super::{farm::ink, Leaf, Scene, DIM, GOLD, HEAD, TEXT};
use mur_glitch_core::chat::Mode;

impl Scene {
    pub(super) fn lay_world(&self, leaf: &mut Leaf) {
        for (tone, words) in self.world.world_card() {
            leaf.say(&words, ink(tone));
        }
        leaf.gap();
        leaf.say("Хроника", HEAD);
        let keeper = self.world.charter().map_or("", |charter| &charter.name);
        // Названия, которые сосед придумал сам, читает тот, кому можно читать и чужие слова в чате.
        let own_names = self.reads() == Mode::Text;
        let pages = self.world.chronicle.pages(keeper, own_names);
        let mut pages = pages.peekable();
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
