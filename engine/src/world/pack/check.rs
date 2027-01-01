//! Что не так в файле мира (`WorldPack.parse`). [`WorldFile`] на первой же ошибке отказывается молча, а здесь автор узнаёт обо
//! всех сразу и словами: раздел, постройка, вещь. Слова эти читают взрослый и модель, которая пишет файл
//! (tools/worldsmith), — игрок их не видит.

mod builds;
mod charter;
mod reference;

use super::{
    super::NPCS,
    cut,
    tale::{CHAPTERS, INTRO, WISHES},
    Biome, Names, PackBlock, PlantKind, Recipe, Variant, WorldFile, EXTRA, FORMAT, KIT, RECIPES,
};
use crate::{
    art::Pattern,
    catalog::{Rgba, Tile},
    clockwork::{cards, Cmd, Flaw, Tape, LONG},
};
use alloc::{format, string::String, vec::Vec};

/// Текст файла не длиннее стольких байт: гостю он приходит вместе с приветствием.
const BYTES: usize = 48_000;
/// Разделы файла: объекты, списки и строки.
const OBJECTS: [&str; 4] = ["lore", "world", "rules", "keeper"];
const LISTS: [&str; 5] = ["blocks", "recipes", "npcs", "structures", "cards"];
const LINES: [&str; 5] = ["format", "id", "title", "author", "description"];
/// Чего и сколько бывает в разделе `world`, в нём же у руд, и в разделе `rules`.
const LAND: [(&str, (f64, f64)); 7] = [
    ("height", (24., 90.)),
    ("hills", (0., 3.)),
    ("caves", (0., 2.)),
    ("lava", (0., 2.)),
    ("trees", (0., 3.)),
    ("lakes", (0., 3.)),
    ("tunnels", (0., 8.)),
];
const ORES: [&str; 6] = ["coal", "copper", "iron", "crystal", "scrap", "sulfur"];
const LAWS: [(&str, (f64, f64)); 7] = [
    ("day_length", (0.25, 4.)),
    ("night_danger", (0., 3.)),
    ("fall_damage", (0., 3.)),
    ("gravity", (0.3, 2.)),
    ("jump", (0.5, 2.)),
    ("regrow", (0.25, 4.)),
    ("fatigue", (0., 3.)),
];
/// Как в файле зовут растения, погоду и места, где рассыпают свои блоки.
const PLANTS: [&str; 11] = [
    "sakura", "apple", "bush", "palm", "spruce", "mushroom", "rubber", "wheat", "nest", "cow",
    "boletus",
];
const WEATHERS: [&str; 4] = ["auto", "none", "snow", "spores"];
const SPOTS: [&str; 5] = ["none", "surface", "ground", "cave", "deep"];
const LARGEST_SEED: f64 = i32::MAX as f64;

/// Отзыв о файле мира.
#[derive(Clone, Debug, Default, PartialEq)]
pub struct Review {
    /// Почему мир по нему не поднять.
    pub errors: Vec<String>,
    /// Что в нём поправили или пропустили.
    pub warnings: Vec<String>,
}

fn is_object(part: &Variant) -> bool {
    part.as_dictionary().is_some()
}

fn is_color(color: &Variant) -> bool {
    color.as_str().and_then(Rgba::named).is_some()
}

/// Число, а не «да» и не строка с цифрами.
fn number(saved: &Variant) -> Option<f64> {
    let is_number = matches!(saved, Variant::Int(_) | Variant::Float(_));
    saved.as_float().filter(|_| is_number)
}

/// Чем плоха лента словами.
fn tape_words(flaw: Flaw) -> String {
    match flaw {
        Flaw::Unknown(word) => format!("нет команды «{word}» (есть: {})", Cmd::known()),
        Flaw::Long(count) => format!("{count} клеток, а помещается {LONG}"),
        Flaw::Blocks(why, cell) => format!("{} (клетка {})", why.words(), cell + 1),
    }
}

impl Review {
    /// Прочитать файл глазами автора.
    pub fn of(text: &str) -> Self {
        let mut review = Self::default();
        if text.len() > BYTES {
            review.wrong(format!("файл больше {BYTES} байт"));
            return review;
        }
        match Variant::parse_json(text) {
            Ok(file) if is_object(&file) => review.read(&file),
            Ok(_) => review.wrong("корень файла — не объект {}"),
            Err(line) => review.wrong(format!(
                "JSON: строка {line}: запятая, кавычка или скобка не на месте (посмотрите и строку выше)"
            )),
        }
        if review.errors.is_empty() && WorldFile::read(text).is_none() {
            review.wrong("мир по этому файлу не построить, а почему — проверка не знает: расскажите о нём нам");
        }
        review
    }

    /// Поднимется ли по нему мир.
    pub fn is_fine(&self) -> bool {
        self.errors.is_empty()
    }

    fn wrong(&mut self, words: impl Into<String>) {
        self.errors.push(words.into());
    }

    fn mended(&mut self, words: impl Into<String>) {
        self.warnings.push(words.into());
    }

    fn read(&mut self, file: &Variant) {
        if file.text("format", "") != FORMAT {
            self.wrong(format!("format: нужен «{FORMAT}»"));
        }
        let parts = file.as_dictionary().map_or(&[][..], |parts| &parts.0);
        for (name, part) in parts {
            let name = name.as_str().unwrap_or_default();
            if OBJECTS.contains(&name) && !is_object(part) && *part != Variant::Nil {
                self.wrong(format!("{name}: нужен объект {{}}"));
            } else if LISTS.contains(&name) && part.as_array().is_none() {
                self.wrong(format!("{name}: нужен список []"));
            } else if ![&OBJECTS[..], &LISTS, &LINES].concat().contains(&name) {
                self.mended(format!("неизвестный раздел «{name}» — пропущен"));
            }
        }
        if file.text("title", "").trim().is_empty() {
            self.wrong("нужно название мира: title");
        }
        let part = |name| file.get(name).unwrap_or(&Variant::Nil);
        self.read_lore(part("lore"));
        self.read_land(part("world"));
        let blocks = self.read_blocks(file.list("blocks"));
        let names = Names(&blocks);
        self.read_laws(part("rules"), names);
        self.read_recipes(file.list("recipes"), names);
        self.read_villagers(file.list("npcs"), names);
        let builds = self.read_builds(file.list("structures"), names);
        self.read_charter(part("keeper"), &builds, names);
        self.read_cards(file.list("cards"));
    }

    /// Число раздела в этих пределах (`WorldPack._clamp`).
    fn read_number(
        &mut self,
        part: &Variant,
        key: &str,
        (least, most): (f64, f64),
        place: &str,
    ) -> Option<f64> {
        let saved = part.get(key)?;
        let Some(count) = number(saved) else {
            self.mended(format!("{place}.{key}: нужно число"));
            return None;
        };
        if !(least..=most).contains(&count) {
            self.mended(format!(
                "{place}.{key} = {count}: можно {least}..{most} — поправлено"
            ));
        }
        Some(count.clamp(least, most))
    }

    /// Вещи раздела, `[["ПРЕДМЕТ", сколько], …]`, не больше `most` строк (`WorldPack._items`). Ответ — сколько из них есть в
    /// игре.
    fn read_items(&mut self, list: &[Variant], most: usize, names: Names, place: &str) -> usize {
        let mut known = 0;
        for line in list {
            let [name, count] = line.as_array().unwrap_or_default() else {
                self.wrong(format!("{place}: элемент — [\"ПРЕДМЕТ\", сколько]"));
                continue;
            };
            let name = name.as_str().unwrap_or_default();
            if names.item(name).is_none() {
                self.wrong(format!("{place}: «{name}» — нет такого предмета"));
                continue;
            } else if number(count).is_none() {
                self.wrong(format!("{place}: «{name}» — сколько: нужно число"));
                continue;
            }
            known += 1;
            if known == most {
                break;
            }
        }
        known
    }

    fn read_lore(&mut self, lore: &Variant) {
        if lore.list("intro").len() > INTRO {
            self.mended(format!(
                "lore.intro: больше {INTRO} строк — лишние пропущены"
            ));
        }
        let chapters = lore.list("chapters").iter();
        if chapters.filter(|chapter| is_object(chapter)).count() > CHAPTERS {
            self.mended(format!(
                "lore.chapters: глав журнала {CHAPTERS} — лишние пропущены"
            ));
        }
    }

    fn read_land(&mut self, land: &Variant) {
        let biome = land.text("biome", "meadow");
        let biomes = Biome::ALL.map(Biome::id);
        if !biomes.contains(&biome) {
            let biomes = biomes.join(", ");
            self.mended(format!(
                "world.biome «{biome}»: можно {biomes} — взят meadow"
            ));
        }
        for (key, range) in LAND {
            self.read_number(land, key, range, "world");
        }
        let part = |name| land.get(name).unwrap_or(&Variant::Nil);
        for key in ORES {
            self.read_number(part("ores"), key, (0., 3.), "world.ores");
        }
        let plants = part("plants");
        self.read_number(plants, "density", (0., 3.), "world.plants");
        for kind in plants.list("kinds") {
            let kind = kind.as_str().unwrap_or_default();
            if PlantKind::from_name(kind).is_none() {
                let known = PLANTS.join(", ");
                self.mended(format!(
                    "world.plants.kinds: «{kind}» — нет такого (есть {known})"
                ));
            }
        }
        let weather = land.text("weather", WEATHERS[0]);
        if !WEATHERS.contains(&weather) {
            let known = WEATHERS.join(", ");
            self.mended(format!(
                "world.weather «{weather}»: можно {known} — погода края"
            ));
        }
        if let Some(seed) = land.get("seed") {
            let is_whole = |seed: &f64| (0.0..=LARGEST_SEED).contains(seed) && seed % 1.0 == 0.0;
            if number(seed).filter(is_whole).is_none() {
                self.mended("world.seed: нужно целое число 0…2147483647 — сид будет случайным");
            }
        }
        self.read_sky(part("sky"));
    }

    fn read_sky(&mut self, sky: &Variant) {
        if sky.as_dictionary().is_none_or(|hours| hours.0.is_empty()) {
            return;
        }
        let is_pair = |hour| match sky.list(hour) {
            [first, second] => is_color(first) && is_color(second),
            _ => false,
        };
        for hour in ["day", "dusk", "night", "far"] {
            if sky.get(hour).is_some() && !is_pair(hour) {
                self.mended(format!("world.sky.{hour}: нужно два цвета \"#RRGGBB\""));
            }
        }
        if !["day", "dusk", "night"].into_iter().all(is_pair) {
            self.mended("world.sky: нужны day, dusk и night — небо по биому");
        }
    }

    /// Ответ — блоки, которые удались: остальные разделы зовут их по ключу.
    fn read_blocks(&mut self, list: &[Variant]) -> Vec<PackBlock> {
        let mut blocks: Vec<PackBlock> = Vec::new();
        for saved in list.iter().filter(|saved| is_object(saved)) {
            if blocks.len() == usize::from(Tile::CUSTOM_SLOTS) {
                self.mended(format!(
                    "blocks: своих блоков не больше {} — лишние пропущены",
                    Tile::CUSTOM_SLOTS
                ));
                break;
            }
            let key = PackBlock::key_of(saved);
            if key.is_empty() {
                let number = blocks.len();
                self.wrong(format!("blocks[{number}]: нужен key (латиница, цифры, _)"));
                continue;
            }
            let Some(block) = PackBlock::read(saved) else {
                self.wrong(format!(
                    "blocks «{key}»: colors — 1–3 цвета \"#RRGGBB\" (основа, тень, блик)"
                ));
                continue;
            };
            blocks.push(block);
            let pattern = saved.text("pattern", Pattern::NAMES[0]);
            if !Pattern::NAMES.contains(&pattern) {
                let known = Pattern::NAMES.join(", ");
                self.mended(format!(
                    "blocks «{key}»: pattern «{pattern}» — нет такого (есть {known}), взят plain"
                ));
            }
            let spread = saved.get("gen").unwrap_or(&Variant::Nil);
            let spot = spread.text("where", SPOTS[0]);
            if !SPOTS.contains(&spot) {
                let known = SPOTS.join(", ");
                self.mended(format!(
                    "blocks «{key}»: gen.where «{spot}» — можно {known}"
                ));
            }
            let place = format!("blocks.{key}");
            self.read_number(saved, "hard", (0.2, 6.), &place);
            self.read_number(saved, "light", (0., 1.), &place);
            self.read_number(spread, "chance", (0., 0.3), &place);
        }
        blocks
    }

    fn read_laws(&mut self, laws: &Variant, names: Names) {
        for (key, range) in LAWS {
            self.read_number(laws, key, range, "rules");
        }
        for (key, most) in [("starter_kit", KIT), ("starter_extra", EXTRA)] {
            self.read_items(laws.list(key), most, names, &format!("rules.{key}"));
        }
    }

    fn read_recipes(&mut self, list: &[Variant], names: Names) {
        let mut known = 0;
        for saved in list {
            if known == RECIPES {
                self.mended(format!("recipes: не больше {RECIPES} — лишние пропущены"));
                break;
            } else if !is_object(saved) {
                self.wrong(
                    "recipes: рецепт — {\"out\": \"ПРЕДМЕТ\", \"in\": [[\"ПРЕДМЕТ\", сколько], …]}",
                );
                continue;
            }
            let out = saved.text("out", "");
            if names.item(out).is_none() {
                self.wrong(format!("recipes: out «{out}» — нет такого предмета"));
                continue;
            }
            let place = format!("recipes «{out}»");
            let parts = saved.list("in");
            if self.read_items(parts, Recipe::MAX_INPUTS, names, &format!("{place}.in")) == 0 {
                self.wrong(format!("{place}: in — список [[\"ПРЕДМЕТ\", сколько], …]"));
                continue;
            }
            known += 1;
        }
    }

    fn read_villagers(&mut self, list: &[Variant], names: Names) {
        for saved in list.iter().filter(|saved| is_object(saved)) {
            let number = saved.int("i", -1);
            if !(0..NPCS.len() as i64).contains(&number) {
                let last = NPCS.len() - 1;
                self.wrong(format!("npcs: i — номер жителя 0..{last}"));
                continue;
            }
            for key in ["quests", "rewards"] {
                let place = format!("npcs[{number}].{key}");
                self.read_items(saved.list(key), WISHES, names, &place);
            }
        }
    }

    fn read_cards(&mut self, list: &[Variant]) {
        let mut known = 0;
        for saved in list {
            let place = format!("cards[{known}]");
            if known == cards::HOSTED {
                self.wrong(format!("cards: карт больше {}", cards::HOSTED));
                break;
            }
            let Some(words) = saved.get("tape").and_then(Variant::as_str) else {
                self.wrong(format!(
                    "{place}: карта — {{\"name\": название, \"tape\": \"шаг шаг кругом\"}}"
                ));
                continue;
            };
            let name = cut(saved.text("name", ""), cards::NAME);
            if name.is_empty() {
                self.wrong(format!("{place}: у карты нет названия (name)"));
                continue;
            }
            let count = |cells: usize| format!("клеток {cells}, а нужно от 1 до {LONG}");
            let why = match Tape::read_words(words) {
                Ok(tape) if tape.is_empty() => count(0),
                Err(Flaw::Long(cells)) => count(cells),
                Err(flaw) => tape_words(flaw),
                Ok(_) => {
                    known += 1;
                    continue;
                }
            };
            self.wrong(format!("{place} «{name}» — лента: {why}"));
        }
    }
}
