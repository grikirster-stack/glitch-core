//! Что снится котику, пока он отдыхает (docs/adr/0039-answer-me.md, семьдесят девятый проход): то, что он уже узнал, — страницы
//! писем и дневника, сказки друзей со звёзд. А каждый третий сон — о том, что дальше. Чего котик ещё не знает, то и не
//! снится.

use super::{GameWorld, Token};
use crate::{afar::ROUND, lore::Page};
use alloc::vec::Vec;

/// Каждый такой по счёту сон — о том, что дальше.
const AHEAD: usize = 3;
/// Вспоминать ещё нечего: снятся вечерний двор и кто-то под ним. Это вторая и третья картинки первого мира.
const FIRST: [usize; 2] = [1, 2];

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Dream {
    /// Картинка прочитанной страницы.
    Page(Page),
    /// Строчка сказки, которую рассказал друг со звезды: какая это сказка и которая строчка.
    Tale(usize, usize),
    /// Картинка к стуку снизу.
    Knock(usize),
    /// Что дальше.
    Ahead(Token),
}

impl GameWorld {
    /// Сон номер `number`, считая от нуля. `None` — истории в этом мире нет, и котик спит без снов.
    pub fn dream(&self, number: usize) -> Option<Dream> {
        let mut acts = self.story_page().into_iter().rev();
        let next = acts.find_map(|act| act.todos.into_iter().next());
        let next = next.map(|todo| Dream::Ahead(todo.token));
        if number % AHEAD == AHEAD - 1 && next.is_some() {
            return next;
        }
        let known = self.memories();
        // Сны о будущем не в счёт: иначе каждое третье воспоминание не приснилось бы никогда.
        let turn = number - number / AHEAD;
        if !known.is_empty() {
            // Каждую ночь начинают с другого.
            let night = usize::try_from(self.clock.day).unwrap_or(0);
            Some(known[(night + turn) % known.len()])
        } else if self.has_saga() {
            Some(Dream::Knock(FIRST[turn % FIRST.len()]))
        } else {
            next
        }
    }

    /// Всё, что котик уже узнал.
    fn memories(&self) -> Vec<Dream> {
        let pages = self.diary.pages().map(Dream::Page);
        let told = (0..self.afar.count()).map(|friend| Dream::Tale(friend / ROUND, friend % ROUND));
        pages.chain(told).collect()
    }
}
