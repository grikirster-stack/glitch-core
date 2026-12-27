//! Список рецептов в окне рюкзака: что открыто, в каком порядке и по каким разделам
//! (scripts/ui/inventory_panel.gd, каталог мастерской — scripts/core/creative.gd).

use crate::catalog::{Catalog, Item, Known, Section};
use crate::state::State;
use alloc::{vec, vec::Vec};

/// Разделы нужны, когда строк больше этого.
const CROWD: usize = 10;
/// В мастерской одним щелчком берут стопку, но не больше стольких.
const BATCH: u16 = 99;

/// Строка списка.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub enum Line {
    /// Рецепт по номеру в каталоге.
    Recipe(usize),
    /// Вещь из каталога мастерской: берут даром, целой стопкой.
    Free(Item),
}

impl Line {
    /// Что выйдет и сколько.
    pub fn output(self, catalog: &Catalog) -> (Item, u32) {
        match self {
            Self::Recipe(number) => {
                let recipe = &catalog.recipes()[number];
                (recipe.out, recipe.amount.into())
            }
            Self::Free(item) => (item, catalog.item(item).stack.clamp(1, BATCH).into()),
        }
    }

    fn section(self, catalog: &Catalog) -> Section {
        let own = Section::of(self.output(catalog).0);
        own.unwrap_or(match self {
            Self::Recipe(_) => Section::Base,
            Self::Free(_) => Section::Raw,
        })
    }
}

/// Список, пока окно открыто. Рецепт, который открыла новая находка, встаёт в конец: строка, по
/// которой щёлкают второй раз, остаётся на месте.
#[derive(Clone, Debug, Default, PartialEq)]
pub struct Book {
    lines: Vec<Line>,
}

impl Book {
    /// Каталог мастерской: сначала то, что делают лапками, в порядке рецептов, потом остальное.
    pub fn workshop(catalog: &Catalog) -> Self {
        let made = catalog.recipes().iter().map(|recipe| recipe.out);
        let every = (1..Item::COUNT as u16).map(Item);
        let mut lines = Vec::new();
        for item in made.chain(every) {
            let hidden = catalog.item(item).legacy || item.is_rented() || item == Item::LOOT_BAG;
            if !hidden && !lines.contains(&Line::Free(item)) {
                lines.push(Line::Free(item));
            }
        }
        Self { lines }
    }

    /// Дописать рецепты, которые открылись.
    pub fn refresh(&mut self, catalog: &Catalog, known: &Known) {
        for (number, recipe) in catalog.recipes().iter().enumerate() {
            let line = Line::Recipe(number);
            if catalog.unlocked(recipe, known) && !self.lines.contains(&line) {
                self.lines.push(line);
            }
        }
    }

    /// Поставить рецепты этих вещей в начало, остальные — как стояли.
    pub fn lead(&mut self, catalog: &Catalog, goals: &[Item]) {
        self.lines.sort_by_key(|line| {
            let (item, _) = line.output(catalog);
            let place = goals.iter().position(|&goal| goal == item);
            place.unwrap_or(goals.len())
        });
    }

    /// Разделы над списком и сколько строк в каждом. Первый, без названия, — «Всё». Пусто, если
    /// строк мало.
    pub fn sections(&self, catalog: &Catalog) -> Vec<(Option<Section>, usize)> {
        if self.lines.len() <= CROWD {
            return Vec::new();
        }
        let mut found = vec![(None, self.lines.len())];
        for section in Section::ALL {
            let count = self.listed(catalog, Some(section)).len();
            if count > 0 {
                found.push((Some(section), count));
            }
        }
        found
    }

    /// Строки раздела, без него — все.
    pub fn listed(&self, catalog: &Catalog, section: Option<Section>) -> Vec<Line> {
        let shown = |line: &&Line| {
            section.is_none_or(|section| {
                let (item, _) = line.output(catalog);
                line.section(catalog) == section || section.also(item)
            })
        };
        self.lines.iter().filter(shown).copied().collect()
    }
}
