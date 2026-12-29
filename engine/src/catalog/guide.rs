//! Справочник вещей (`ItemNotes`): что рассказать о находке, где вещь взять и для чего она нужна.
//! Сами заметки — в таблице [`notes`], а состав рецептов и блоки, из которых вещь копают, читаем из
//! каталога.
use super::{notes, Catalog, Item, Known, Note, Place, Recipe, Reveal, Tile};
use crate::words::{capital, small};
use alloc::{format, string::String, vec::Vec};

/// Больше стольких вещей в «Нужен для» не называем.
const USES: usize = 6;

impl Item {
    /// Вещи «Находок» по порядку разделов.
    pub fn collection() -> &'static [Self] {
        notes::COLLECTION
    }

    /// Что рассказать об этом предмете.
    pub fn note(self) -> &'static Note {
        let known = notes::NOTES.get(usize::from(self.0));
        known.unwrap_or(&notes::NOTES[0])
    }
}

impl Catalog {
    /// Заметка словами этого мира: где нет ниндзя, расколдовывать некого (`ItemNotes.said`).
    pub fn said(&self, note: &'static str) -> &'static str {
        let mut own = notes::ALONE.iter().filter(|_| self.has_guests);
        let own = own.find(|(usual, _)| *usual == note);
        own.map_or(note, |(_, said)| said)
    }

    /// Что это и зачем (`ItemNotes.about`).
    pub fn about(&self, item: Item) -> &'static str {
        self.said(item.note().about)
    }

    /// Строка первой находки: «Хлам — чинит постройки…». Пусто — сказать нечего
    /// (`ItemNotes.first_line`).
    pub fn first_line(&self, item: Item) -> String {
        let about = self.about(item);
        if about.is_empty() {
            return String::new();
        }
        // После тире — с маленькой, но клавиша «E» остаётся большой.
        let second = about.chars().nth(1);
        let is_key = about.starts_with("E ") || second.is_some_and(char::is_uppercase);
        let about = if is_key { about.into() } else { small(about) };
        format!("{} — {about}", self.item_name(item))
    }

    /// Одна строка о том, как добыть вещь: повелительно и со строчной буквы. Пусто — сказать
    /// нечего (`ItemNotes.how_to_get`).
    pub fn how_to_get(&self, item: Item, known: &Known) -> String {
        if let Some(recipe) = self.recipe_of(item, known) {
            if !known.has_blueprint(item) {
                return "нужен чертёж: чертежи дают терминалы".into();
            }
            return format!("сделай лапками: {}", self.parts(recipe));
        }
        let Note { source, vein, .. } = *item.note();
        let blocks = self.dug_from(item);
        if !vein.is_empty() || blocks.is_empty() {
            return [vein, source][usize::from(vein.is_empty())].into();
        }
        format!("копай: {}", blocks.join(", ").to_lowercase())
    }

    /// Где взять вещь: сделать, выкопать, найти. Состав закрытого рецепта не называем
    /// (`ItemNotes.where_lines`).
    pub fn ways(&self, item: Item, known: &Known) -> Vec<String> {
        let recipe = self.recipe_of(item, known);
        let made = recipe.map(|recipe| self.made(recipe, known));
        let blocks = self.dug_from(item).join(", ").to_lowercase();
        let dug = (!blocks.is_empty()).then(|| format!("Копай: {blocks}"));
        let source = item.note().source;
        let found = (!source.is_empty()).then(|| capital(source));
        made.into_iter().chain(dug).chain(found).collect()
    }

    /// Как сделать вещь или что для этого открыть.
    fn made(&self, recipe: &Recipe, known: &Known) -> String {
        if self.unlocked(recipe, known) {
            let parts = self.parts(recipe);
            return match recipe.amount {
                1 => format!("Сделай лапками: {parts}"),
                many => format!("Сделай лапками: {parts} — выйдет {many}"),
            };
        }
        if !known.has_blueprint(recipe.out) {
            return "Делается по чертежу. Чертежи дают терминалы: держи у них E".into();
        }
        let hint = self.said(recipe.out.note().hint);
        match recipe.reveal {
            _ if !hint.is_empty() => hint.into(),
            Reveal::Found(keys) => {
                let names: Vec<_> = keys.iter().map(|&key| self.item_name(key)).collect();
                let names = names.join(", ");
                format!("Рецепт откроет любая находка из списка: {names}")
            }
            _ => "Делается лапками. Рецепт появится в рюкзаке, когда найдёшь, из чего".into(),
        }
    }

    /// Что из вещи делают: названия по алфавиту. Пусто — ничего (`ItemNotes.used_for`).
    pub fn uses(&self, item: Item) -> String {
        let takes = |recipe: &&Recipe| recipe.inputs().iter().any(|&(input, _)| input == item);
        let recipes = self.recipes.iter().filter(takes);
        let made = recipes.map(|recipe| self.item_name(recipe.out).to_lowercase());
        let mut made: Vec<String> = made.collect();
        made.sort_unstable();
        made.dedup();
        let named = made[..made.len().min(USES)].join(", ");
        match made.len().saturating_sub(USES) {
            0 => named,
            more => format!("{named} и ещё {more}"),
        }
    }

    /// Состав рецепта: «медная руда ×2, уголь».
    fn parts(&self, recipe: &Recipe) -> String {
        let parts = recipe.inputs().iter().map(|&(input, count)| {
            let name = self.item_name(input).to_lowercase();
            match count {
                1 => name,
                _ => format!("{name} ×{count}"),
            }
        });
        parts.collect::<Vec<_>>().join(", ")
    }

    /// Из каких блоков вещь выкапывают. Блок, который ставят ею же, не в счёт.
    fn dug_from(&self, item: Item) -> Vec<&'static str> {
        let mut names = Vec::new();
        for tile in (1..Tile::COUNT as u8).map(Tile) {
            let block = match tile {
                Tile::DOOR_OPEN => Tile::DOOR,
                Tile::LIGHT_DOOR_OPEN => Tile::LIGHT_DOOR,
                _ => tile,
            };
            let placed = self.item(item).place == Place::Tile(block);
            let known = !placed || notes::NATURAL_TILES.contains(&block);
            let name = self.tile(tile).name;
            let fresh = !notes::OLD_TILES.contains(&tile) && !names.contains(&name);
            if self.drop(tile) == item && known && fresh {
                names.push(name);
            }
        }
        names
    }
}
