//! Что окно рюкзака говорит игроку, слово в слово как scripts/net/inv_ops.gd.

use super::{Book, GameWorld, Line, Moved, Notice, Side};
use crate::catalog::{Item, Place};
use alloc::{format, string::String, vec::Vec};

/// Чужой сундук открыт, а взять из него нельзя.
pub const LOCKED: &str = "Это чужой сундук: положить можно, взять — нет.";

impl Notice {
    pub fn words(self, world: &GameWorld) -> String {
        let name = |item| world.catalog.item_name(item);
        match self {
            Self::Shut => "Ячейка заперта: рюкзак шире с навыком «Большой рюкзак» (пауза → \
                           «Навыки котика»)."
                .into(),
            Self::Rented => "Прокатное в сундук не кладут: срок идёт, пока оно у тебя".into(),
            Self::Locked => match world.opened() {
                Some(i) => world.locked_words(i),
                None => LOCKED.into(),
            },
            Self::Grabbed(item, 0) => {
                format!("Рюкзак полон — некуда забрать {}.", name(item))
            }
            Self::Grabbed(item, count) => format!("Забрано в рюкзак: {} ×{count}", name(item)),
            Self::Moved(item, count, to) => {
                let name = name(item);
                let to = match to {
                    Side::Hotbar => "в хотбар",
                    Side::Chest => "в сундук",
                    _ => "в рюкзак",
                };
                match count {
                    0 => format!("Места нет — {name} не переложить {to}."),
                    _ => format!("Переложено {to}: {name} ×{count}"),
                }
            }
            Self::Emptied(Moved { count: 0, left: 0 }) => "Сундук пуст.".into(),
            Self::Emptied(Moved { count, left: 0 }) => format!("Забрано из сундука: {count} шт."),
            Self::Emptied(Moved { count, left }) => {
                format!("Рюкзак полон: забрано {count}, в сундуке осталось {left}.")
            }
            Self::Filled(Moved { count: 0, left: 0 }) => {
                "Рюкзак пуст (хотбар «Сложить всё» не трогает).".into()
            }
            Self::Filled(Moved { count, left: 0 }) => {
                format!("Сложено в сундук: {count} шт. Хотбар не тронут.")
            }
            Self::Filled(Moved { count, left }) => {
                format!("Сундук полон: сложено {count}, осталось {left}.")
            }
            Self::Sorted(None) => "Рядом нет своего сундука.".into(),
            Self::Sorted(Some(Moved { count: 0, left: 0 })) => {
                "Рюкзак пуст (хотбар «Разложить» не трогает).".into()
            }
            Self::Sorted(Some(Moved { count: 0, .. })) => {
                "Такого в сундуках рядом ещё нет. Положи первую стопку сам — дальше разложится \
                 само."
                    .into()
            }
            Self::Sorted(Some(Moved { count, left: 0 })) => {
                format!("Разложено по сундукам: {count} шт. Хотбар не тронут.")
            }
            Self::Sorted(Some(Moved { count, left })) => {
                format!("Разложено по сундукам: {count} шт. Осталось {left} — им места рядом нет.")
            }
            Self::Thrown(item, count) => {
                let name = name(item);
                format!("Брошено: {name} ×{count}. Отойди и вернись — возьмёшь.")
            }
            Self::Returned(gear) => {
                let name = name(gear).to_lowercase();
                format!("Прокат забрал {name}: прокатное не выбрасывают")
            }
            Self::Made(item, count, at) => {
                let def = world.catalog.item(item);
                let used = def.place != Place::None || def.food > 0.0;
                let at = match at {
                    Side::Ground => "рюкзак полон, лежит под ногами.",
                    Side::Hotbar => "в хотбаре.",
                    _ if used => "в рюкзаке. Переложи в хотбар — возьмёшь в лапу.",
                    _ => "в рюкзаке.",
                };
                format!("Скрафчено: {} ×{count} — {at}", name(item))
            }
            Self::Given { count: 0, .. } => "Рюкзак полон: освободи ячейку — и бери.".into(),
            Self::Given { item, count, full } => {
                let rest = if full {
                    " — больше не влезло"
                } else {
                    ""
                };
                format!("В рюкзаке: {} ×{count}{rest}.", name(item))
            }
            Self::Lack(recipe) => {
                let [brief, _] = world.lack_words(recipe);
                brief
            }
            Self::Lock(true) => {
                "Замочек повешен: работники, прилавок и ракета этот сундук не трогают".into()
            }
            Self::Lock(false) => {
                "Замочек снят: хозяйство снова берёт из сундука и кладёт в него".into()
            }
            Self::Signs(news) => news.words().into(),
            Self::Marked => "Метка базы перенесена на этот сундук.".into(),
            Self::Unmarked(marking) => marking.words().into(),
        }
    }
}

impl GameWorld {
    /// Первая вещь в порядке рецептов и число остальных (ItemNotes.unlock_names).
    pub fn unlock_names(&self, mut recipes: impl Iterator<Item = usize>) -> Option<String> {
        let out = self.catalog.recipes().get(recipes.next()?)?.out;
        let name = self.catalog.item_name(out);
        Some(match recipes.count() {
            0 => name.into(),
            more => format!("{name} (+{more})"),
        })
    }

    /// В списке рецептов о будущих открытиях говорят до первой находки.
    /// Есть ли сейчас материалы, для подсказки не важно.
    pub fn unlock_hint(&self, item: Item) -> Option<String> {
        if self.is_workshop() || self.bag.seen.contains(item) {
            return None;
        }
        let opened = self.catalog.opened_by(item, &self.known());
        self.unlock_names(opened)
            .map(|names| format!("Откроет: {names}"))
    }

    /// Чего не хватает на рецепт: коротко и вместе с тем, как добыть первое. Вторая строка пуста,
    /// если подсказать нечего.
    pub fn lack_words(&self, recipe: usize) -> [String; 2] {
        let lack = self.lack(recipe);
        let Some(&(first, _)) = lack.first() else {
            return Default::default();
        };
        let name = |item| self.catalog.item_name(item);
        let parts = lack.iter().map(|&(item, count)| {
            let name = name(item);
            format!("{name} (ещё {count})")
        });
        let parts = parts.collect::<Vec<_>>().join(", ");
        let brief = format!("Не хватает: {parts}.");
        let how = self.catalog.how_to_get(first, &self.known());
        let full = match (how.is_empty(), lack.len()) {
            (true, _) => String::new(),
            (_, 1) => format!("Не хватает: {parts} — {how}."),
            _ => format!("{brief} {} — {how}.", name(first)),
        };
        [brief, full]
    }

    /// На что пойдёт вещь: рецепт, для которого всё есть или не хватает чего-то одного. Тот, что
    /// ещё не пробовали, — раньше. Пусто — таких нет.
    pub fn goal_words(&self, book: &Book, item: Item) -> String {
        let goals = book.listed(&self.catalog, None).into_iter();
        let goals = goals.filter_map(|line| {
            let Line::Recipe(number) = line else {
                return None;
            };
            let recipe = &self.catalog.recipes()[number];
            let needed = recipe.inputs().iter().any(|&(input, _)| input == item);
            let lack = Some(self.lack(number)).filter(|lack| needed && lack.len() < 2)?;
            let rank = (lack.len(), self.bag.seen.contains(recipe.out));
            Some((rank, recipe.out, lack))
        });
        let Some((_, goal, lack)) = goals.min_by_key(|&(rank, ..)| rank) else {
            return String::new();
        };
        let goal = self.catalog.item_name(goal);
        match lack.first() {
            None => format!("Можно сделать: {goal}"),
            Some(&(item, count)) => {
                let item = self.catalog.item_name(item);
                format!("Для «{goal}» не хватает: {item} ×{count}")
            }
        }
    }
}
