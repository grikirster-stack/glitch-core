//! Перевод принадлежит окну, а не миру. Словарю передают ключ игры до подстановки имён и чисел;
//! введённое игроком слово (даже «Назад») само по себе не ключ. Нет перевода — остаётся русский.
use mur_glitch_core::{
    catalog::Form,
    echo::song::SYLLABLES,
    godot::Variant,
    lore::Tongue,
    world::{blend_halves, work::words::NAMES},
};
use std::{
    borrow::Cow,
    collections::HashMap,
    sync::{Mutex, MutexGuard, OnceLock},
};

include!(concat!(env!("OUT_DIR"), "/lexicon.rs"));

/// Вставка в строке словаря: число, слова по порядку или слова с именем.
#[derive(Clone, Copy, Debug, PartialEq)]
enum Slot {
    Number,
    Words,
    Named(&'static str),
}

/// Строка словаря со вставками: «Глава %d. %s», «Шаг {n} из {all}».
struct Template {
    key: &'static str,
    /// Слова вокруг вставок, на одно больше, чем вставок.
    parts: Vec<String>,
    slots: Vec<Slot>,
}

impl Template {
    fn parse(key: &'static str) -> Option<Self> {
        let (mut parts, mut slots, mut part) = (Vec::new(), Vec::new(), String::new());
        let mut rest = key;
        while let Some(at) = rest.find(['%', '{']) {
            part += &rest[..at];
            let tail = &rest[at..];
            let (slot, used) = if let Some(after) = tail.strip_prefix('{') {
                let (name, _) = after.split_once('}')?;
                let is_name = !name.is_empty()
                    && name.bytes().all(|b| b.is_ascii_alphanumeric() || b == b'_');
                if !is_name {
                    return None;
                }
                (Slot::Named(name), name.len() + 2)
            } else if tail.starts_with("%s") {
                (Slot::Words, 2)
            } else if tail.starts_with("%d") {
                (Slot::Number, 2)
            } else {
                // «%%» в PO — один знак процента, как и одинокий «%» в строке клиента: «Котёл варит: 40 %».
                part.push('%');
                rest = tail.strip_prefix("%%").unwrap_or(&tail[1..]);
                continue;
            };
            parts.push(std::mem::take(&mut part));
            slots.push(slot);
            rest = &tail[used..];
        }
        parts.push(part + rest);
        if slots.is_empty() {
            return None;
        }
        let letters = parts
            .iter()
            .flat_map(|part| part.chars())
            .filter(|c| c.is_alphabetic());
        // «%s: %s» узнаётся где угодно. Числам хватает и короткого слова: «%d из %d», «до %d».
        let least = if slots.iter().all(|slot| *slot == Slot::Number) {
            2
        } else {
            3
        };
        (letters.count() >= least).then_some(Self { key, parts, slots })
    }

    /// Что стоит на местах вставок, если строку собрали по этому шаблону.
    fn fit<'t>(&self, text: &'t str) -> Option<Vec<&'t str>> {
        let (first, last) = (&self.parts[0], &self.parts[self.parts.len() - 1]);
        if text.len() < first.len() + last.len()
            || !text.starts_with(first)
            || !text.ends_with(last)
        {
            return None;
        }
        let (mut at, end) = (first.len(), text.len() - last.len());
        let mut values = Vec::new();
        for (part, slot) in self.parts[1..self.parts.len() - 1].iter().zip(&self.slots) {
            let rest = text.get(at..end)?;
            let found = match slot {
                // Две вставки подряд, «%s%s»: число кончается вместе с цифрами, а слова забирают и хвост за ними.
                Slot::Number if part.is_empty() => rest
                    .find(|letter: char| !letter.is_ascii_digit())
                    .unwrap_or(rest.len()),
                _ if part.is_empty() => rest.len(),
                _ => rest.find(part.as_str())?,
            };
            values.push(&rest[..found]);
            at += found + part.len();
        }
        values.push(text.get(at..end)?);
        // Хвост ядро приклеивает не всегда: «%s%s» и «…из копилки.%s» бывают и без него.
        let is_tail = |i: usize| {
            let before = self.parts[i].as_str();
            before.ends_with(['.', '!', '?']) || i > 0 && before.is_empty()
        };
        let mut fits = values.iter().zip(&self.slots).enumerate();
        fits.all(|(i, (value, slot))| match slot {
            Slot::Number => {
                let digits = value.trim_start_matches(['-', '−']);
                !digits.is_empty() && digits.bytes().all(|b| b.is_ascii_digit())
            }
            _ => !value.trim().is_empty() || is_tail(i) && value.is_empty(),
        })
        .then_some(values)
    }

    /// Число, по которому согласуют слово: вставка `{n}` или первая числовая.
    fn count(&self, values: &[String]) -> Option<i64> {
        let named = |slot: &Slot| matches!(slot, Slot::Named("n"));
        let i = self.slots.iter().position(named);
        let i = i.or_else(|| self.slots.iter().position(|slot| *slot == Slot::Number))?;
        values.get(i)?.parse().ok()
    }

    /// Перевод шаблона с переведёнными вставками. `None` — переводчик потерял вставку. `{#pez|peces}` в
    /// переводе — слово по числу: одна вещь — первая форма, иначе последняя (как `Tr.n` у перевода). Без числа и
    /// шаблон не тот: «Свой блок» — это не «{n} блок».
    fn fill(&self, words: &str, values: &[String]) -> Option<String> {
        let mut out = String::new();
        let mut rest = words;
        let mut order = 0;
        while let Some(at) = rest.find(['%', '{']) {
            out += &rest[..at];
            let tail = &rest[at..];
            if let Some((forms, after)) = tail.strip_prefix("{#").and_then(|t| t.split_once('}')) {
                let forms: Vec<&str> = forms.split('|').collect();
                out += if self.count(values)? == 1 {
                    forms[0]
                } else {
                    forms[forms.len() - 1]
                };
                rest = after;
                continue;
            }
            let (value, used) =
                if let Some(name) = tail.strip_prefix('{').and_then(|t| t.split_once('}')) {
                    let named = |slot: &Slot| matches!(slot, Slot::Named(own) if *own == name.0);
                    let i = self.slots.iter().position(named)?;
                    (&values[i], name.0.len() + 2)
                } else if tail.starts_with("%s") || tail.starts_with("%d") {
                    order += 1;
                    (values.get(order - 1)?, 2)
                } else if let Some(after) = tail.strip_prefix("%%") {
                    out.push('%');
                    rest = after;
                    continue;
                } else {
                    out += &tail[..1];
                    rest = &tail[1..];
                    continue;
                };
            out += value;
            rest = &tail[used..];
        }
        Some(out + rest)
    }
}

/// Строки словаря со вставками. Их две тысячи, и к каждому куску фразы все не примерить: берём те, у которых та же
/// первая буква, а если они сами начинаются со вставки — та же последняя.
struct Templates {
    all: Vec<Template>,
    first: HashMap<char, Vec<usize>>,
    last: HashMap<char, Vec<usize>>,
    /// Вставки у них с обоих концов.
    open: Vec<usize>,
}

impl Templates {
    fn new(keys: impl Iterator<Item = &'static str>) -> Self {
        let all: Vec<Template> = keys.filter_map(Template::parse).collect();
        let (mut first, mut last, mut open) = (HashMap::new(), HashMap::new(), Vec::new());
        for (i, template) in all.iter().enumerate() {
            let ends = (
                template.parts[0].chars().next(),
                template.parts[template.parts.len() - 1].chars().next_back(),
            );
            let shelf: &mut Vec<usize> = match ends {
                (Some(letter), _) => first.entry(letter).or_default(),
                (None, Some(letter)) => last.entry(letter).or_default(),
                (None, None) => &mut open,
            };
            shelf.push(i);
        }
        Self {
            all,
            first,
            last,
            open,
        }
    }

    /// Что стоит примерить к этой строке, в том же порядке, что и в словаре.
    fn near(&self, text: &str) -> impl Iterator<Item = &Template> {
        let mut letters = text.chars();
        let ends = [
            letters.next().and_then(|letter| self.first.get(&letter)),
            text.chars()
                .next_back()
                .and_then(|letter| self.last.get(&letter)),
            Some(&self.open),
        ];
        let mut near: Vec<usize> = ends.into_iter().flatten().flatten().copied().collect();
        near.sort_unstable();
        near.into_iter().map(|i| &self.all[i])
    }
}

/// Та же строка со строчной буквы. `None` — она и так с неё начинается.
fn small_first(text: &str) -> Option<String> {
    let mut letters = text.chars();
    let first = letters.next().filter(|letter| letter.is_uppercase())?;
    Some(first.to_lowercase().chain(letters).collect())
}

fn is_russian(text: &str) -> bool {
    text.chars()
        .any(|letter| matches!(letter, 'А'..='я' | 'Ё' | 'ё'))
}

/// Похоже ли это на имя, которое придумал игрок: «Катя», «Кот Васька 2». Коротко, без знаков препинания, и каждое
/// слово с заглавной буквы или с цифры.
fn is_name(text: &str) -> bool {
    let is_big = |word: &str| {
        word.starts_with(|first: char| first.is_uppercase() || first.is_ascii_digit())
            && word
                .chars()
                .all(|letter| letter.is_alphanumeric() || letter == '-')
    };
    text.chars().count() <= 24 && text.split(' ').count() <= 3 && text.split(' ').all(is_big)
}

/// Число с дробью и ничего больше: «0,5», «−1.25».
fn is_fraction(text: &str) -> bool {
    let digits = text.trim_start_matches(['-', '−']);
    let Some((whole, part)) = digits.split_once([',', '.']) else {
        return false;
    };
    let is_number = |part: &str| !part.is_empty() && part.bytes().all(|b| b.is_ascii_digit());
    is_number(whole) && is_number(part)
}

thread_local! {
    /// Уже узнанные строки: карточку и ленту рисуют каждый кадр.
    static SAID: std::cell::RefCell<HashMap<(usize, String), Option<String>>> = Default::default();
    /// Куски строки, которую читают прямо сейчас, по глубине. К одному и тому же куску правила приходят разными
    /// путями, и без этого длинная строка без перевода останавливала кадр на секунды.
    static TRIED: std::cell::RefCell<[HashMap<String, Option<String>>; DEPTH]> = Default::default();
}

/// Глубже этого вставки в вставках не разбираем.
const DEPTH: usize = 3;

/// Языки телефона, для которых исходный русский — свой (`Tr.SOURCE_LOCALES`).
const SOURCE_LOCALES: [&str; 4] = ["ru", "be", "kk", "uk"];

/// Язык телефона или компьютера, как его назвала система: «en-US», «pt_BR», «in». Пусто — не узнали.
static SYSTEM: OnceLock<String> = OnceLock::new();
/// Язык из ключа запуска `--lang=`: на один запуск, в профиль не пишется.
static LAUNCH: Mutex<Option<String>> = Mutex::new(None);

/// Система назвала свой язык. Зовут один раз, до того как игра откроется.
pub fn set_system_language(code: &str) {
    let _ = SYSTEM.set(code.into());
}

/// Ключ запуска `--lang=en`: игра откроется на этом языке, выбор игрока не меняется.
pub fn set_launch_language(code: &str) {
    *launched() = Some(code.into());
}

/// Язык из ключа запуска, пока игрок не выбрал другой.
pub(crate) fn launch_language() -> Option<String> {
    launched().clone()
}

/// Игрок выбрал язык сам: ключ запуска своё дело сделал.
pub(crate) fn forget_launch_language() {
    *launched() = None;
}

fn launched() -> MutexGuard<'static, Option<String>> {
    LAUNCH.lock().unwrap_or_else(|lost| lost.into_inner())
}

/// Язык системы, если она его назвала.
pub(crate) fn system_language() -> Option<&'static str> {
    SYSTEM
        .get()
        .map(String::as_str)
        .filter(|code| !code.is_empty())
}

#[derive(Clone, Copy, Debug, Default, Eq, PartialEq)]
pub(crate) struct Lang(usize);

type Column = HashMap<&'static str, &'static str>;
static TABLES: [OnceLock<Column>; COLUMNS.len()] = [const { OnceLock::new() }; COLUMNS.len()];

impl Lang {
    pub fn from_code(code: &str) -> Self {
        Self(COLUMNS.iter().position(|(id, _)| *id == code).unwrap_or(0))
    }

    pub fn code(self) -> &'static str {
        COLUMNS[self.0].0
    }

    pub fn next(self) -> Self {
        Self((self.0 + 1) % COLUMNS.len())
    }

    /// На этом языке пишут латиницей, и клавиши на экране сразу латинские.
    pub fn is_latin(self) -> bool {
        self.0 != 0
    }

    /// Перевод закончен: такой язык включается сам у нового игрока (`ready` в i18n/languages.json).
    pub fn is_ready(self) -> bool {
        self.0 == 0
            || self
                .metadata()
                .is_some_and(|info| info.flag("ready", false))
    }

    /// Язык нового игрока, у которого телефон говорит на `system` (`Tr.default_for`): русскому, белорусскому,
    /// казахскому и украинскому — исходный русский, остальным — готовый перевод их языка или английский, а пока
    /// готовых нет — русский.
    pub fn for_new_player(system: &str) -> Self {
        let code = system.split(['-', '_']).next().unwrap_or_default();
        let code = code.to_ascii_lowercase();
        // Старые телефоны зовут индонезийский по-старому.
        let code = if code == "in" { "id" } else { code.as_str() };
        if SOURCE_LOCALES.contains(&code) {
            return Self::default();
        }
        let own = Self::from_code(code);
        if own != Self::default() && own.is_ready() {
            return own;
        }
        Some(Self::from_code("en"))
            .filter(|english| english.is_ready())
            .unwrap_or_default()
    }

    /// Число с дробью так, как его пишут на этом языке: «0,5» по-русски, «0.5» по-английски (`Tr.decimal`).
    pub fn decimal(self, number: &str) -> String {
        let mark = if self.0 == 0 {
            ","
        } else {
            self.metadata()
                .map_or(".", |info| info.text("decimal", "."))
        };
        number.replace([',', '.'], mark)
    }

    /// Этот язык для текстов Первой семёрки, которые собирает ядро (`Tales::new_in`).
    pub fn tongue(self) -> &'static dyn Tongue {
        static ALL: [Lang; COLUMNS.len()] = {
            let mut all = [Lang(0); COLUMNS.len()];
            let mut i = 0;
            while i < all.len() {
                all[i] = Lang(i);
                i += 1;
            }
            all
        };
        &ALL[self.0]
    }

    pub fn name(self) -> &'static str {
        if self.0 == 0 {
            return "Русский";
        }
        self.metadata()
            .map_or(self.code(), |info| info.text("name", self.code()))
    }

    fn metadata(self) -> Option<&'static Variant> {
        static META: OnceLock<Variant> = OnceLock::new();
        META.get_or_init(|| {
            Variant::from_json(include_str!("../../../i18n/languages.json")).unwrap()
        })
        .get(self.code())
    }

    /// Кавычки языка вокруг уже переведённого названия, как Tr.quote.
    pub fn quote(self, text: &str) -> String {
        let pair = self
            .metadata()
            .map_or("«»", |info| info.text("quotes", "“”"));
        let mut chars = pair.chars();
        format!(
            "{}{text}{}",
            chars.next().unwrap_or('«'),
            chars.next().unwrap_or('»')
        )
    }

    /// На русском таблица вообще не строится. Для другого языка только один раз, в том числе если открыто два окна.
    pub fn text<'a>(self, key: &'a str) -> &'a str {
        if self.0 == 0 || key.is_empty() {
            return key;
        }
        let words = TABLES[self.0].get_or_init(|| {
            COLUMNS[0]
                .1
                .split('\0')
                .zip(COLUMNS[self.0].1.split('\0'))
                .filter(|(_, value)| !value.is_empty())
                .collect()
        });
        words.get(key).copied().unwrap_or(key)
    }

    /// Именованные вставки можно переставить при переводе. Вставленное второй раз не разбираем.
    pub fn fill(self, key: &str, args: &[(&str, &str)]) -> String {
        let mut rest = self.text(key);
        let mut out = String::with_capacity(rest.len());
        while let Some((head, after)) = rest.split_once('{') {
            let Some((name, tail)) = after.split_once('}') else {
                break;
            };
            out += head;
            if let Some(forms) = name.strip_prefix('#') {
                // Слово по числу `{#pez|peces}`: одна вещь — первая форма, иначе последняя. В русском ключе
                // три формы: «1 шаг», «3 шага», «5 шагов».
                let forms: Vec<&str> = forms.split('|').collect();
                let n = args.iter().find(|(field, _)| *field == "n");
                let n = n.and_then(|(_, n)| n.parse::<i64>().ok());
                out += match (self.0, forms.len(), n) {
                    (0, 3, Some(n)) => mur_glitch_core::world::work::words::plural(
                        n,
                        [forms[0], forms[1], forms[2]],
                    ),
                    (_, _, Some(1)) => forms[0],
                    _ => forms[forms.len() - 1],
                };
            } else if let Some((_, value)) = args.iter().find(|(field, _)| *field == name) {
                out += value;
            } else {
                out += "{";
                out += name;
                out += "}";
            }
            rest = tail;
        }
        out + rest
    }

    /// Строка мира, которую ядро собрало из ключа словаря: целиком, по шаблону («Глава %d. %s») или
    /// по предложениям. `None` — по-русски или перевода нет; тогда её показывают как есть.
    pub fn say(self, text: &str) -> Option<String> {
        if self.0 == 0 || !is_russian(text) {
            return None;
        }
        let key = (self.0, text.to_owned());
        if let Some(said) = SAID.with_borrow(|said| said.get(&key).cloned()) {
            return said;
        }
        let said = self.say_at(text, 0).or_else(|| self.stopped_name(text));
        TRIED.with_borrow_mut(|tried| tried.iter_mut().for_each(HashMap::clear));
        SAID.with_borrow_mut(|known| {
            if known.len() > 4096 {
                known.clear();
            }
            known.insert(key, said.clone());
        });
        said
    }

    /// Строка мира, как её показать игроку: перевод, если он есть, иначе как была.
    pub fn shown(self, text: &str) -> std::borrow::Cow<'_, str> {
        match self.say(text) {
            Some(said) => said.into(),
            None => text.into(),
        }
    }

    fn say_at(self, text: &str, depth: usize) -> Option<String> {
        if !is_russian(text) {
            // Дробь — со знаком этого языка: «0,5» по-русски, «0.5» по-английски.
            if is_fraction(text) {
                return Some(self.decimal(text));
            }
            return Some(text.into());
        }
        if let Some(shown) = self.whole(text) {
            return Some(shown);
        }
        if depth >= DEPTH {
            return None;
        }
        if let Some(said) = TRIED.with_borrow(|tried| tried[depth].get(text).cloned()) {
            return said;
        }
        let said = self.read(text, depth);
        TRIED.with_borrow_mut(|tried| tried[depth].insert(text.to_owned(), said.clone()));
        said
    }

    /// Строка словаря целиком, хотя бы с другой первой буквой, точкой в конце или тире.
    fn whole(self, text: &str) -> Option<String> {
        let shown = Some(self.text(text)).filter(|shown| *shown != text);
        shown
            .map(str::to_owned)
            .or_else(|| self.lowered(text))
            .or_else(|| self.raised(text))
            .or_else(|| self.stopped(text))
            .or_else(|| self.dashed(text))
    }

    /// Разобрать строку, которой в словаре целиком нет: шаблоны, предложения, перечисления, клавиши и прочее.
    fn read(self, text: &str, depth: usize) -> Option<String> {
        if let Some(shown) = self.counted(text, depth) {
            return Some(shown);
        }
        // Хвост ядро приклеивает вместе с пробелом, а в словаре он бывает и без него.
        if let Some(tail) = text.strip_prefix(' ') {
            let shown = self.shaped(text, depth);
            return shown.or_else(|| Some(format!(" {}", self.say_at(tail, depth)?)));
        }
        self.shaped(text, depth)
            .or_else(|| self.stopped_shape(text, depth))
            .or_else(|| self.sentences(text, depth))
            .or_else(|| self.listed(text, depth))
            .or_else(|| self.joined(text, depth, ", "))
            .or_else(|| self.joined(text, depth, " · "))
            .or_else(|| self.joined(text, depth, " + "))
            .or_else(|| self.joined(text, depth, "    "))
            .or_else(|| self.keyed(text, depth))
            .or_else(|| self.bracketed(text, depth))
            .or_else(|| self.spoken(text, depth))
            .or_else(|| self.tallied(text, depth))
            .or_else(|| self.quoted(text, depth))
            .or_else(|| self.raised_shape(text, depth))
            .or_else(|| self.redashed(text, depth))
            .or_else(|| self.blended(text))
            .or_else(|| self.scale(text, depth))
            .or_else(|| self.loud(text))
            .or_else(|| self.song(text))
            .or_else(|| self.unstopped(text, depth))
            .or_else(|| self.glued(text, depth))
            .or_else(|| self.joined(text, depth, ": "))
            .or_else(|| self.joined(text, depth, " — "))
            .or_else(|| self.marked(text, depth))
            .or_else(|| self.crewed(text, depth))
            .or_else(|| self.keyless(text, depth))
            .or_else(|| self.named(text, depth))
    }

    /// Имя из слогов: «Мур-ви-лу» поют на любом языке его слогами. `None` — это не имя.
    pub fn song(self, name: &str) -> Option<String> {
        let mut notes = Vec::new();
        for part in name.split('-') {
            let syllable = SYLLABLES
                .iter()
                .find(|syllable| syllable.to_lowercase() == part.to_lowercase())?;
            let word = self.text(syllable);
            notes.push(if notes.is_empty() {
                word.to_owned()
            } else {
                self.lower_first(word)
            });
        }
        Some(notes.join("-"))
    }

    /// Строка словаря со вставками: «Глава %d. %s». Сами вставки тоже переводятся.
    fn shaped(self, text: &str, depth: usize) -> Option<String> {
        self.shaped_with(text, |value, _| self.say_at(value, depth + 1))
    }

    /// То же, но во вставке может стоять имя, которое придумал игрок: «Катя теперь в игре», «набросок «Домик у реки»
    /// убран». Его словарь не знает, и имя остаётся, как есть. Так читают строку, для которой не нашлось ничего
    /// точнее.
    fn named(self, text: &str, depth: usize) -> Option<String> {
        let keep = |value: &str, is_quoted: bool| {
            let said = self.say_at(value, depth + 1);
            said.or_else(|| (is_quoted || is_name(value)).then(|| value.to_owned()))
        };
        self.shaped_with(text, keep)
    }

    /// Строка с именем, которую в ленте пишут без точки, а в словаре она с точкой: «Катя выходит из игры». Только вся
    /// строка: куску в середине фразы точка не нужна.
    fn stopped_name(self, text: &str) -> Option<String> {
        let is_stopped = text.ends_with(['.', '!', '?', '…']);
        let shown = (!is_stopped).then(|| self.named(&format!("{text}."), 0))??;
        Some(shown.strip_suffix('.').map_or(shown.clone(), Into::into))
    }

    /// `say` переводит вставку. Второе — стоит ли она в шаблоне в кавычках.
    fn shaped_with(self, text: &str, say: impl Fn(&str, bool) -> Option<String>) -> Option<String> {
        static TEMPLATES: OnceLock<Templates> = OnceLock::new();
        let templates = TEMPLATES.get_or_init(|| Templates::new(COLUMNS[0].1.split('\0')));
        templates.near(text).find_map(|template| {
            let words = self.text(template.key);
            let values = template.fit(text).filter(|_| words != template.key)?;
            let values = values.iter().enumerate().map(|(i, value)| {
                let is_quoted =
                    template.parts[i].ends_with('«') && template.parts[i + 1].starts_with('»');
                say(value, is_quoted)
            });
            let values: Option<Vec<String>> = values.collect();
            template.fill(words, &values?)
        })
    }

    /// Строка словаря с точкой в конце или без неё: «Терминал.» — это «Терминал», а на плашке точку в конце не
    /// ставят: «Котик выспался» — это «Котик выспался.» из Godot.
    fn stopped(self, text: &str) -> Option<String> {
        if let Some(head) = text.strip_suffix('.') {
            let shown = self.text(head);
            return (shown != head).then(|| format!("{shown}."));
        }
        let full = format!("{text}.");
        let shown = self.text(&full);
        (shown != full).then(|| shown.strip_suffix('.').unwrap_or(shown).to_owned())
    }

    /// То же со вставками: «В сачке — %s! … на память осталось перо.» из Godot, а на плашке точки в конце нет.
    fn stopped_shape(self, text: &str, depth: usize) -> Option<String> {
        if let Some(head) = text.strip_suffix('.') {
            return Some(self.shaped(head, depth)? + ".");
        }
        let shown = self.shaped(&format!("{text}."), depth)?;
        Some(shown.strip_suffix('.').map_or(shown.clone(), Into::into))
    }

    /// Точка после слов, которые в словаре со строчной или со вставкой: «Лента пуста.» — это «лента пуста».
    fn unstopped(self, text: &str, depth: usize) -> Option<String> {
        Some(self.say_at(text.strip_suffix('.')?, depth)? + ".")
    }

    /// Хвост, который Godot приклеивает к строке, лежит в словаре вместе с разделителем: «: не клюёт — дай подрасти»,
    /// « — работникам на %s», « · зарплата −%d».
    fn glued(self, text: &str, depth: usize) -> Option<String> {
        let ends = [": ", " — ", ", ", " · ", " ("];
        let starts = text.char_indices().rev().map(|(at, _)| at);
        starts
            .filter(|&at| at > 0 && ends.iter().any(|end| text[at..].starts_with(end)))
            .find_map(|at| {
                let (head, tail) = text.split_at(at);
                let shown = Some(self.text(tail)).filter(|shown| *shown != tail);
                let shown = shown
                    .map(str::to_owned)
                    .or_else(|| self.shaped(tail, depth))?;
                Some(self.say_at(head, depth)? + &shown)
            })
    }

    /// Знак или число рядом со словами: «→ 12 шагов», «4 рыбки ▲», «Уголёк ★★». Сам он на любом языке такой же.
    fn marked(self, text: &str, depth: usize) -> Option<String> {
        let is_mark = |word: &str| !word.is_empty() && !word.contains(char::is_alphabetic);
        if let Some((mark, words)) = text.split_once(' ').filter(|(mark, _)| is_mark(mark)) {
            // «✓  Маяк светит!» — за галочкой два пробела.
            let gap = words.len() - words.trim_start().len();
            let (gap, words) = words.split_at(gap);
            return Some(format!("{mark} {gap}{}", self.say_at(words, depth)?));
        }
        // Число в конце предложения — не знак: «…не общее с котиком Гость 100.»
        let is_tail = |mark: &str| is_mark(mark) && !mark.ends_with('.');
        let (words, mark) = text.rsplit_once(' ').filter(|(_, mark)| is_tail(mark))?;
        Some(format!("{} {mark}", self.say_at(words, depth)?))
    }

    /// Работник и чем он занят: «Сверчок спит до заката», «Лапка стоит: красный луч». В словаре кличка и дело порознь.
    fn crewed(self, text: &str, depth: usize) -> Option<String> {
        let (nick, deed) = text.split_once(' ')?;
        let shown = NAMES.contains(&nick).then(|| self.text(nick))?;
        Some(format!("{shown} — {}", self.say_at(deed, depth)?))
    }

    /// Состояние постройки. В Godot его писали на плашке вместе с клавишей: «Прилавок открыт, ждём покупателя» — это
    /// «[E] — прилавок открыт, ждём покупателя».
    fn keyless(self, text: &str, depth: usize) -> Option<String> {
        const KEY: &str = "[E] — ";
        // Плашка — строка целиком, а не вставка в другую.
        if depth > 0 {
            return None;
        }
        let small = small_first(text);
        let deeds = small.as_deref().into_iter().chain([text]);
        let shown = { deeds }.find_map(|deed| {
            let godot = format!("{KEY}{deed}");
            let shown = Some(self.text(&godot)).filter(|shown| *shown != godot);
            let shown = shown.map(str::to_owned);
            shown.or_else(|| self.shaped(&godot, depth))
        })?;
        let deed = shown.strip_prefix(KEY)?;
        Some(match small {
            Some(_) => self.capital(deed),
            None => deed.to_owned(),
        })
    }

    /// Клавиша и дело на плашке: «E - прочитать (держи)», «ЛКМ - срубить». В Godot такие строки писали
    /// «[E] — ответить на стук» или «[E] — потрясти: %s» — так их сперва и ищем, а клавишу оставляем, как была.
    fn keyed(self, text: &str, depth: usize) -> Option<String> {
        let (dash, (key, deed)) = [" - ", " — "]
            .into_iter()
            .find_map(|dash| Some((dash, text.split_once(dash)?)))?;
        if key.is_empty() || key.contains(' ') || key.chars().count() > 9 {
            return None;
        }
        let bare = key.trim_start_matches('[').trim_end_matches(']');
        let head = format!("[{bare}] — ");
        let godot = format!("{head}{deed}");
        if godot != text {
            let found = self.say_at(&godot, depth + 1);
            if let Some(deed) = found.as_deref().and_then(|found| found.strip_prefix(&head)) {
                return Some(format!("{key}{dash}{deed}"));
            }
            // «[E] Дать имя · Озеро · лепесток останется» писали и без тире.
            let head = format!("[{bare}] ");
            let godot = format!("{head}{deed}");
            let found = self.whole(&godot).or_else(|| self.shaped(&godot, depth));
            if let Some(deed) = found.as_deref().and_then(|found| found.strip_prefix(&head)) {
                return Some(format!("{key}{dash}{deed}"));
            }
        }
        let shown_key = self.say_at(key, depth)?;
        Some(format!("{shown_key}{dash}{}", self.say_at(deed, depth)?))
    }

    /// Клавиша посреди фразы: «Подойди к доске склада — E и «Загрузить котолёт»», «Катя: перекличка! G - ответить». В
    /// словаре она в скобках, а тире за ней длинное: «[G] — ответить».
    fn bracketed(self, text: &str, depth: usize) -> Option<String> {
        let is_key = |word: &str| word.len() == 1 && word.as_bytes()[0].is_ascii_uppercase();
        let key = text.split(' ').find(|word| is_key(word))?;
        let framed = format!("[{key}]");
        let words = text.split(' ');
        let words: Vec<&str> = words
            .map(|word| if word == key { &framed } else { word })
            .collect();
        let (short, long) = (format!("{framed} - "), format!("{framed} — "));
        let line = words.join(" ");
        let godot = line.replace(&short, &long);
        let shown = self
            .whole(&godot)
            .or_else(|| self.shaped(&godot, depth))
            .or_else(|| self.named(&godot, depth))?;
        let shown = match line.contains(&short) {
            true => shown.replace(&long, &short),
            false => shown,
        };
        Some(shown.replace(&framed, key))
    }

    /// В словаре Godot между словами длинное тире, а на плашке короткое: «ЛКМ по ней - бить лапой».
    fn dashed(self, text: &str) -> Option<String> {
        let godot = text.replace(" - ", " — ");
        let shown = self.text(&godot);
        (godot != text && shown != godot).then(|| shown.to_owned())
    }

    /// Строка с коротким тире не нашлась ни целиком, ни по частям — ищем её с длинным, как писали в Godot.
    fn redashed(self, text: &str, depth: usize) -> Option<String> {
        let godot = text.replace(" - ", " — ");
        (godot != text).then(|| self.say_at(&godot, depth))?
    }

    /// Зверь из двух зелий: «мышкопингвин». Голова и тело — две строки словаря.
    fn blended(self, name: &str) -> Option<String> {
        const FORMS: [Form; 8] = [
            Form::Mouse,
            Form::Salamander,
            Form::Penguin,
            Form::Mole,
            Form::Snail,
            Form::Ball,
            Form::Squirrel,
            Form::Lizard,
        ];
        let halves = || FORMS.into_iter().map(blend_halves);
        let (head, body) = halves().find_map(|(head, _)| {
            let rest = name.strip_prefix(head)?;
            let (_, body) = halves().find(|&(_, body)| body == rest)?;
            Some((head, body))
        })?;
        let (start, end) = (self.text(head), self.text(body));
        let is_known = start != head && end != body;
        is_known.then(|| format!("{}-{end}", start.trim_end_matches('-')))
    }

    /// Ноты через дефис: «ДО-РЕ-МИ».
    fn scale(self, text: &str, depth: usize) -> Option<String> {
        let is_loud = text.chars().all(|ch| ch == '-' || ch.is_uppercase());
        is_loud.then(|| self.joined(text, depth, "-"))?
    }

    /// Название заглавными буквами, как на большой вывеске: «ГОРОД КОТИКОВ». В словаре оно обычными.
    fn loud(self, text: &str) -> Option<String> {
        let letters = || text.chars().filter(|letter| letter.is_alphabetic());
        if letters().nth(1).is_none() || !letters().all(char::is_uppercase) {
            return None;
        }
        let mut quiet = text.chars();
        let quiet: String = quiet
            .next()
            .into_iter()
            .chain(quiet.flat_map(char::to_lowercase))
            .collect();
        let shown = self.text(&quiet);
        (shown != quiet).then(|| self.shout(shown))
    }

    /// Реплика с подписью, как в ленте: «Пушок-сосед: Это не я звонил…». Кто говорит — целая строка словаря.
    fn spoken(self, text: &str, depth: usize) -> Option<String> {
        let (who, line) = text.split_once(": ")?;
        let shown = self.text(who);
        if shown == who {
            return None;
        }
        Some(format!("{shown}: {}", self.say_at(line, depth)?))
    }

    /// Название вещи посреди фразы ядро пишет со строчной: «яблоко», а в словаре оно «Яблоко».
    fn lowered(self, text: &str) -> Option<String> {
        let mut letters = text.chars();
        let first = letters.next().filter(|letter| letter.is_lowercase())?;
        let capital: String = first.to_uppercase().chain(letters).collect();
        let shown = self.text(&capital);
        (shown != capital).then(|| self.lower_first(shown))
    }

    /// А подсказку справочника ядро ставит в начало строки с заглавной: «Сруби любое дерево» — в словаре «сруби
    /// любое дерево».
    fn raised(self, text: &str) -> Option<String> {
        let small = small_first(text)?;
        let shown = self.text(&small);
        (shown != small).then(|| self.capital(shown))
    }

    /// То же со вставками: «Жилы — с глубины 8, ты на 0» — в словаре «жилы — с глубины %d, ты на %d».
    fn raised_shape(self, text: &str, depth: usize) -> Option<String> {
        let shown = self.shaped(&small_first(text)?, depth)?;
        Some(self.capital(&shown))
    }

    /// Вещь и сколько её: «яблоко × 20» или «Яблоко ×20». Это не вставка в вставку, и глубина та же.
    fn counted(self, text: &str, depth: usize) -> Option<String> {
        let (sign, (thing, count)) = [" × ", " ×"]
            .into_iter()
            .find_map(|sign| Some((sign, text.rsplit_once(sign)?)))?;
        if count.is_empty() || !count.bytes().all(|b| b.is_ascii_digit()) {
            return None;
        }
        Some(format!("{}{sign}{count}", self.say_at(thing, depth)?))
    }

    /// Сырьё и счёт, как на карточке «Сейчас»: «Медная руда 2/3», или груз для полёта: «бревно 12».
    fn tallied(self, text: &str, depth: usize) -> Option<String> {
        let (thing, count) = text.rsplit_once(' ')?;
        let is_number = |word: &str| !word.is_empty() && word.bytes().all(|b| b.is_ascii_digit());
        let mut parts = count.splitn(2, '/');
        if !parts.all(is_number) {
            return None;
        }
        Some(format!("{} {count}", self.say_at(thing, depth)?))
    }

    /// Название в кавычках, которое ядро вставило в строку: «Ёлка с огнями». Кавычки — этого языка.
    fn quoted(self, text: &str, depth: usize) -> Option<String> {
        let name = text.strip_prefix('«')?.strip_suffix('»')?;
        let is_whole = !name.contains(['«', '»']);
        let name = is_whole.then(|| self.say_at(name, depth))??;
        Some(self.quote(&name))
    }

    /// Перечисление, которое ядро склеило из строк словаря через запятую («подрастут саженцы (3), созреют
    /// плоды») или плашка из частей через точку («Забрать памятник · E - починить»). Разделитель бывает и в
    /// самой строке словаря, поэтому сначала ищем кусок подлиннее. Не нашлась хоть одна часть — строка
    /// остаётся русской.
    fn joined(self, text: &str, depth: usize, separator: &str) -> Option<String> {
        let items: Vec<_> = text.split(separator).collect();
        if items.len() < 2 {
            return None;
        }
        let mut said = Vec::new();
        let mut i = 0;
        while i < items.len() {
            let (next, shown) = (i + 1..=items.len()).rev().find_map(|j| {
                let piece = items[i..j].join(separator);
                let shown = if j == i + 1 {
                    self.say_at(&piece, depth)
                } else {
                    // Примерять к каждому куску длинного перечисления ещё и шаблоны — слишком долго.
                    let shaped = || (items.len() <= 4).then(|| self.shaped(&piece, depth + 1));
                    self.whole(&piece).or_else(|| shaped().flatten())
                };
                shown.map(|shown| (j, shown))
            })?;
            said.push(shown);
            i = next;
        }
        Some(said.join(separator))
    }

    /// Два или три слова словаря через «и», как их склеивает Godot: «{a} и {b}», «{a}, {b} и {c}» — цвета
    /// нашивки, «красный, жёлтый и белый». Союз и запятые — по правилам языка.
    fn listed(self, text: &str, depth: usize) -> Option<String> {
        let (head, c) = text.rsplit_once(" и ")?;
        let items: Vec<&str> = head.split(", ").chain([c]).collect();
        if items.len() > 3 {
            return None;
        }
        let shown: Option<Vec<String>> = items
            .iter()
            .map(|item| self.say_at(item, depth + 1))
            .collect();
        let shown = shown?;
        let slots: Vec<(&str, &str)> = ["a", "b", "c"]
            .into_iter()
            .zip(shown.iter().map(String::as_str))
            .collect();
        let key = if items.len() == 2 {
            "{a} и {b}"
        } else {
            "{a}, {b} и {c}"
        };
        Some(self.fill(key, &slots))
    }

    /// Строку склеили из предложений словаря: «Вот первая ленточка Ивы. … У тебя складной мост: …».
    fn sentences(self, text: &str, depth: usize) -> Option<String> {
        let mut starts = vec![0];
        for (at, sign) in text.match_indices(['.', '!', '?', '…']) {
            let after = at + sign.len();
            if text[after..].starts_with(' ') {
                starts.push(after + 1);
            }
        }
        if starts.len() < 2 {
            return None;
        }
        let end = |i: usize| starts.get(i).map_or(text.len(), |&next| next - 1);
        let mut said = Vec::new();
        let mut i = 0;
        while i < starts.len() {
            // Самый длинный кусок из целых предложений, который есть в словаре.
            let chunk = (i + 1..=starts.len()).rev().find_map(|j| {
                let piece = &text[starts[i]..end(j)];
                let shown = if j == i + 1 {
                    self.say_at(piece, depth + 1)
                } else if j - i < starts.len() {
                    self.shaped(piece, depth + 1)
                } else {
                    None
                };
                // Хвост, который ядро приклеивает к фразе, лежит в словаре с пробелом впереди.
                let glued = format!(" {piece}");
                let shown = shown
                    .or_else(|| {
                        Some(self.text(piece))
                            .filter(|s| *s != piece)
                            .map(Into::into)
                    })
                    .or_else(|| {
                        let tail = self.text(&glued);
                        let tail = (tail != glued).then(|| tail.to_owned());
                        let tail = tail.or_else(|| self.shaped(&glued, depth + 1))?;
                        Some(tail.trim_start().to_owned())
                    });
                shown.map(|shown| (j, shown))
            });
            let (next, shown) = chunk?;
            said.push(shown);
            i = next;
        }
        Some(said.join(" "))
    }

    /// Первая буква строчная, как посреди фразы: «E - поговори…». По-турецки у I и İ свои строчные.
    pub fn lower_first(self, text: &str) -> String {
        let mut letters = text.chars();
        let Some(first) = letters.next() else {
            return String::new();
        };
        let low = match (self.code(), first) {
            ("tr", 'I') => "ı".into(),
            ("tr", 'İ') => "i".into(),
            _ => first.to_lowercase().collect::<String>(),
        };
        low + letters.as_str()
    }

    /// Вся строка заглавными по правилам языка: для надписей в мире, которые сами регистр не знают.
    pub fn shout(self, text: &str) -> String {
        text.chars().flat_map(|letter| self.upper(letter)).collect()
    }

    /// Заглавная буква так, как её пишут на этом языке: по-турецки у «i» точка остаётся.
    pub fn upper(self, c: char) -> std::char::ToUppercase {
        (if c == 'i' && self.code() == "tr" {
            'İ'
        } else {
            c
        })
        .to_uppercase()
    }
}

impl Tongue for Lang {
    fn word<'a>(&self, key: &'a str) -> Cow<'a, str> {
        Cow::Borrowed(self.text(key))
    }

    fn is_source(&self) -> bool {
        self.0 == 0
    }

    fn capital(&self, words: &str) -> String {
        let mut letters = words.chars();
        let first = letters
            .next()
            .into_iter()
            .flat_map(|letter| self.upper(letter));
        first.chain(letters).collect()
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::text;
    use std::collections::BTreeSet;

    #[test]
    fn russian_is_the_key_and_other_languages_find_their_words() {
        let english = Lang::from_code("en");
        assert_eq!(Lang::default().text("Как тебя зовут?"), "Как тебя зовут?");
        assert_eq!(english.text("Как тебя зовут?"), "What's your name?");
        assert_eq!(english.text("Такой строки нет"), "Такой строки нет");
        assert_eq!(
            english.fill("Играть: глава {n}", &[("n", "2")]),
            "Play: chapter 2"
        );
        // Переводчик переставил вставки местами, а значения остались при своих именах.
        let date = english.fill("{day} {month}", &[("day", "28"), ("month", "December")]);
        assert_eq!(date, "December 28");
        assert_eq!(Lang::from_code("xx"), Lang::default());
    }

    #[test]
    fn a_line_built_by_a_template_or_from_sentences_is_found() {
        let english = Lang::from_code("en");
        let head = english.say("Глава 2. Слышно в обе стороны");
        assert_eq!(head.as_deref(), Some("Chapter 2. Heard Both Ways"));
        let probe = "Питание: горит   ·   Луч «туда»: ?   ·   Луч «обратно»: сломан!";
        let probe = english.say(probe);
        assert_eq!(
            probe.as_deref(),
            Some("Power: on   ·   “Out” beam: ?   ·   “Back” beam: broken!")
        );
        let ribbon = "Вот первая ленточка Ивы. Отсюда начинается переход через трещину. \
                      У тебя складной мост: поставь опоры и балки.";
        assert_eq!(
            english.say(ribbon).as_deref(),
            Some(
                "Here is Willow's first ribbon. The crossing over the crack starts here. \
                 You have the folding bridge: set up the posts and planks."
            )
        );
        // Вставку не узнали — вся строка остаётся русской, а не наполовину переведённой.
        assert_eq!(english.say("Глава 2. Чего нет в словаре"), None);
        assert_eq!(english.say("созреют плоды, чего нет в словаре"), None);
        // Имя, которое придумал игрок, — не слово словаря: остаётся, как написано.
        let title = english.say("Набросок теперь называется «Домик Муры».");
        assert_eq!(
            title.as_deref(),
            Some("The sketch is now called “Домик Муры”.")
        );
        assert_eq!(Lang::default().say("Глава 2. Слышно в обе стороны"), None);
        assert_eq!(english.say("1:05"), None);
    }

    #[test]
    fn lists_counts_and_small_names_built_by_the_core_are_found() {
        let english = Lang::from_code("en");
        let promise = "Пока тебя нет, мир не замрёт: подрастут саженцы (3), созреют плоды.";
        let promise = english.say(promise).unwrap();
        assert!(!is_russian(&promise), "{promise}");
        assert!(promise.contains("(3), "), "{promise}");
        let goods = "В сундуках прибавилось: яблоко × 20, вишня × 12, и ещё.";
        let goods = english.say(goods).unwrap();
        assert!(goods.contains("apple × 20, cherry × 12, "), "{goods}");
        // По-турецки у строчной «I» нет точки.
        let turkish = Lang::from_code("tr");
        let iron = turkish.say("Мастеру не хватило: железный слиток.").unwrap();
        assert!(!is_russian(&iron) && !iron.contains("Demir"), "{iron}");
        assert_eq!(english.say("яблоко × 2x"), None);
        // Чего и сколько ещё нести: в словаре такой строки нет, в ней одни вставки.
        let ore = english.say("Медная руда 2/3 · Копай: камень, песчаник");
        assert_eq!(
            ore.as_deref(),
            Some("Copper ore 2/3 · Dig: stone, sandstone")
        );
        let log = english.say("Бревно 0/2 · Сруби любое дерево").unwrap();
        assert!(log.starts_with("Log 0/2 · Chop"), "{log}");
        assert_eq!(english.say("Чего нет в словаре 2/3"), None);
        assert_eq!(english.say("Медная руда 2/x"), None);
        let vein = english.say("Жилы — с глубины 8, ты на 0");
        assert_eq!(vein.as_deref(), Some("Veins from depth 8, you are at 0"));
    }

    #[test]
    fn plates_find_godot_words_by_their_keys_dashes_and_stops() {
        let english = Lang::from_code("en");
        let say = |words: &str| english.say(words);
        // Godot писал «[E] — …» и «… — …», плашка Rust пишет «E - …» и «… - …», а точку в конце не ставит.
        assert_eq!(
            say("E - позвонить в колокольчик").as_deref(),
            Some("E - ring the bell")
        );
        assert_eq!(
            say("E - потрясти: Яблоня · ЛКМ - срубить").as_deref(),
            Some("E - shake: Apple tree · click - chop")
        );
        assert_eq!(
            say("Тень рядом! ЛКМ по ней - бить лапой").as_deref(),
            Some("Shadow nearby! Click it to swipe with your paw")
        );
        assert_eq!(
            say("Сундук. E - открыть, X - забрать").as_deref(),
            Some("Chest. E - open, X - pick up")
        );
        assert_eq!(
            say("Терминал. E - прочитать (держи)").as_deref(),
            Some("Terminal. E - read (hold)")
        );
        // В Godot хвост « и ещё 2» — вторая вставка сразу за первой: «· %s%s».
        assert_eq!(
            say("E - выбрать груз · уголь и ещё 2").as_deref(),
            Some("E - choose cargo · coal and 2 more")
        );
        assert_eq!(
            say("E - выбрать груз · уголь").as_deref(),
            Some("E - choose cargo · coal")
        );
        // А хвост из нескольких предложений — с пробелом впереди: « А пока: %s.», « Возит только: %s.»
        let free = "Тележка: место свободно. На рассвете придёт котик и останется работать. \
                    А пока: сзади нет сундука. Возит только: уголь.";
        let free = say(free).unwrap();
        let tail = "For now: no chest behind. Hauls only: coal.";
        assert!(free.starts_with("Cart: ") && free.ends_with(tail), "{free}");
        let woke = "Котик проснулся в лагере. Мешок с вещами ждёт там, где он прилёг";
        assert_eq!(
            say(woke).as_deref(),
            Some("The kitty woke up at camp. The bag of things is waiting where it lay down")
        );
        assert_eq!(
            say("Забрано: Яблоко ×3").as_deref(),
            Some("Taken: Apple ×3")
        );
        // Кто говорит — строка словаря, и что сказал — тоже.
        assert_eq!(
            say("Пушок-сосед: Тс-с, у меня тут цветы. Не урони горшок!").as_deref(),
            Some("Fluffy the Neighbor: Shh, I have flowers here. Don't knock over the pot!")
        );
        // Не узнали дело или того, кто говорит, — строка остаётся русской.
        assert_eq!(say("E - такого дела нет"), None);
        assert_eq!(
            say("Незнакомец: Тс-с, у меня тут цветы. Не урони горшок!"),
            None
        );
        assert_eq!(
            english.fill("Ночь через {n} с", &[("n", "12")]),
            "Night in 12 s"
        );
        assert_eq!(english.text("где вы?"), "where?");
    }

    /// Ядро клеит фразы и ставит их на плашку не так, как в Godot: слова те же, а вокруг них другие знаки.
    #[test]
    fn a_line_with_other_marks_around_it_finds_its_words() {
        let english = Lang::from_code("en");
        for (said, shown) in [
            // Состояние постройки в словаре стоит за клавишей: «[E] — прилавок открыт, ждём покупателя».
            (
                "Прилавок открыт, ждём покупателя",
                "Stall is open, waiting for a shopper",
            ),
            // Клавиша посреди фразы в словаре в скобках, а тире за ней длинное. Имя друга остаётся как есть.
            (
                "Груз готов! Подойди к доске склада — E и «Загрузить котолёт».",
                "The cargo is ready! Go to the storage board — E and “Load the catcopter”.",
            ),
            (
                "Катя: перекличка! G - ответить",
                "Катя: roll call! G - answer",
            ),
            (
                "E - Дать имя · Озеро · лепесток останется",
                "E - Name it · Lake · keep the petal",
            ),
            // Имя, а в словаре за ним точка.
            ("Катя выходит из игры", "Катя is leaving the game"),
            // Кличка работника и чем он занят — две строки словаря.
            ("Сверчок спит до заката", "Cricket — sleeping till sunset"),
            ("Лапка стоит: красный луч", "Paws — stopped: red beam"),
            // Название большими буквами, как на вывеске.
            (
                "Этот кусочек — в терминале края «ГОРЫ».",
                "This piece is in a terminal in “MOUNTAINS”.",
            ),
            // Хвоста «Кто чем занят…» у второго работника нет, а у первого есть.
            (
                "Барсик остался работать: возит груз на тележке. Первая смена — даром, дальше — \
                 рыбка за смену из копилки.",
                "Barsik stayed to work: he hauls cargo on the cart. First day free, then a fish a \
                 day from the fish bank.",
            ),
            // За галочкой два пробела.
            (
                "✓  Половина перехода готова.",
                "✓  Half of the crossing is ready.",
            ),
            // В перечислении бывают и строки со вставками: «Поручение · %s».
            (
                "Вниз по лиане · Поручение · Зелёнчик",
                "Down the vine · Errand · Greenie",
            ),
        ] {
            assert_eq!(english.say(said).as_deref(), Some(shown), "{said}");
        }
    }

    /// Слово по числу бывает только при числе: «Свой блок» — это не «{n} блок». И число в конце имени — не счёт.
    #[test]
    fn a_word_agrees_with_a_number_and_not_with_a_name() {
        let spanish = Lang::from_code("es");
        let say = |words: &str| spanish.say(words);
        assert_eq!(
            say("В почтовом ящике 1 рыбка").as_deref(),
            Some("En el buzón: 1 pez")
        );
        assert_eq!(
            say("В почтовом ящике 3 рыбки").as_deref(),
            Some("En el buzón: 3 peces")
        );
        assert_eq!(say("Свой блок 3").as_deref(), Some("Bloque propio 3"));
        assert_eq!(say("Чей-то блок"), None);
        assert_eq!(
            Lang::from_code("tr")
                .say("Хозяйство больше не общее с котиком Гость 100.")
                .as_deref(),
            Some("Çiftlik artık Гость 100 adlı kediyle ortak değil.")
        );
    }

    /// Строку, которую никто не перевёл, правила пробуют разобрать по-всякому, и к одному куску приходят сотнями
    /// путей. Раньше такая останавливала кадр на секунды. Компьютер бывает занят и другим, поэтому попыток несколько, а
    /// судим по лучшей.
    #[test]
    fn a_long_line_without_a_translation_does_not_stop_the_game() {
        let tries = (0..5).map(|_| {
            SAID.with_borrow_mut(HashMap::clear);
            let start = std::time::Instant::now();
            for line in [
                "E - ящик червя: выбери то, чего нет в словаре. Сейчас: уголь, песок и ещё 1 · смотри - вот он",
                "Клык: 3 из 10. Чешуя: 4 из 12, пыль: 5 из 9 · осколок (2) — на чертёж. Возьми «Фонарик» - и иди.",
            ] {
                assert_eq!(Lang::from_code("en").say(line), None);
            }
            start.elapsed()
        });
        let best = tries.min().unwrap();
        assert!(best < std::time::Duration::from_secs(1), "{best:?}");
    }

    /// Новый игрок: русскоязычным — русский, остальным — готовый перевод их языка или английский. Пока готовых
    /// переводов нет (`ready` в i18n/languages.json), все начинают по-русски, как и в Godot.
    #[test]
    fn a_new_player_gets_the_language_of_the_phone_only_when_it_is_ready() {
        let ready: Vec<_> = COLUMNS
            .iter()
            .map(|(code, _)| Lang::from_code(code))
            .filter(|lang| lang.is_ready())
            .collect();
        for system in ["ru-RU", "uk", "be_BY", "kk"] {
            assert_eq!(Lang::for_new_player(system), Lang::default(), "{system}");
        }
        for (system, code) in [
            ("en-US", "en"),
            ("pt_BR", "pt"),
            ("in", "id"),
            ("tr-TR", "tr"),
            ("es", "es"),
        ] {
            let own = Lang::from_code(code);
            let english = Lang::from_code("en");
            let want = if ready.contains(&own) {
                own
            } else if ready.contains(&english) {
                english
            } else {
                Lang::default()
            };
            assert_eq!(Lang::for_new_player(system), want, "{system}");
        }
        assert_eq!(
            Lang::for_new_player("ja-JP").code(),
            if ready.contains(&Lang::from_code("en")) {
                "en"
            } else {
                "ru"
            }
        );
        assert_eq!(Lang::default().decimal("0.5"), "0,5");
        assert_eq!(Lang::from_code("en").decimal("0,5"), "0.5");
        assert_eq!(Lang::from_code("tr").decimal("1.25"), "1,25");
        assert!(
            is_fraction("0,5")
                && is_fraction("−1.25")
                && !is_fraction("5")
                && !is_fraction("0,5 с")
        );
    }

    #[test]
    fn composed_lines_of_the_backpack_kitchen_and_farm_are_found() {
        let lines = [
            "Котёл варит: 40 %",
            "Хлеб: мука ×3, вишня",
            "Хлеб: 40 %. Печка полна",
            "В котле: мука, вишня ×2. Нужны три",
            "Росток растёт под красным лучом: 40 %",
            "Заложено! Хлеб скоро будет готово. Прежние припасы в рюкзаке",
            "Не хватает: мука ×2. Мука из колосков, лапками",
            "Лавка в Мурграде: сегодня кольцо для мяча за 3 рыбки. Хозяин — Уголёк-разведчик.",
            "+3 рыбки — всего 3",
            "Бревно - есть 4, нужно 6",
            "В лапе: Бревно ×4. ЛКМ - положить. ПКМ - одну. Q или клик мимо окна - бросить",
            "Сундук с замочком",
            "Клик - сделать, сразу в рюкзак",
            "Мигалка: 0,5 с горит, 0,5 с нет",
            "Датчик пускает луч когда ящик полон",
        ];
        for code in ["en", "es", "pt", "id", "tr"] {
            let lang = Lang::from_code(code);
            for line in lines {
                let shown = lang.say(line);
                let is_shown = shown.as_deref().is_some_and(|shown| !is_russian(shown));
                assert!(is_shown, "{code}: {line} → {shown:?}");
            }
        }
        // Дробь — со знаком языка: у английского точка, у испанского запятая.
        let blinker = "Мигалка: 0,5 с горит, 0,5 с нет";
        assert!(Lang::from_code("en").say(blinker).unwrap().contains("0.5"));
        assert!(Lang::from_code("es").say(blinker).unwrap().contains("0,5"));
        // Слово по числу у перевода: одна рыбка и тридцать одна — разные формы.
        let spanish = Lang::from_code("es");
        assert_eq!(spanish.say("1 рыбку").as_deref(), Some("1 pez"));
        assert_eq!(spanish.say("31 рыбку").as_deref(), Some("31 peces"));
        assert_eq!(spanish.say("5 рыбок").as_deref(), Some("5 peces"));
        // Процент в PO пишут «%%», а показывают одним знаком.
        let english = Lang::from_code("en");
        assert_eq!(
            english.say("Котёл варит: 40 %").as_deref(),
            Some("Cauldron brewing: 40 %")
        );
        let turkish = Lang::from_code("tr");
        assert_eq!(
            turkish.say("Котёл варит: 40 %").as_deref(),
            Some("Kazan pişiriyor: %40")
        );
    }

    #[test]
    fn languages_come_round_and_name_themselves() {
        let mut lang = Lang::default();
        let mut names = Vec::new();
        for _ in 0..COLUMNS.len() {
            names.push(lang.name());
            lang = lang.next();
        }
        assert_eq!(lang, Lang::default());
        let all = [
            "Русский",
            "English",
            "Español",
            "Português (Brasil)",
            "Bahasa Indonesia",
            "Türkçe",
        ];
        assert_eq!(names, all);
    }

    #[test]
    fn a_turkish_capital_i_keeps_its_dot() {
        let upper = |code: &str, words: &str| -> String {
            let lang = Lang::from_code(code);
            words
                .chars()
                .flat_map(|letter| lang.upper(letter))
                .collect()
        };
        assert_eq!(upper("tr", "istek ılık"), "İSTEK ILIK");
        assert_eq!(upper("en", "istek"), "ISTEK");
    }

    #[test]
    fn every_letter_of_every_translation_can_be_drawn() {
        for (i, (code, column)) in COLUMNS.iter().enumerate().skip(1) {
            let lang = Lang(i);
            let mut missing = BTreeSet::new();
            for words in column.split('\0') {
                for letter in words.chars().filter(|letter| letter.is_alphabetic()) {
                    if !lang.upper(letter).all(text::knows) {
                        missing.insert(letter);
                    }
                }
            }
            assert!(missing.is_empty(), "{code}: {missing:?}");
        }
    }

    #[test]
    fn short_menu_words_keep_the_same_slots() {
        fn slots(words: &str) -> Vec<&str> {
            let names = words
                .split('{')
                .skip(1)
                .filter_map(|part| part.split_once('}'));
            // `{#pez|peces}` — слово по числу, а не вставка.
            let names = names.filter(|(name, _)| !name.starts_with('#'));
            let mut names: Vec<_> = names.map(|(name, _)| name).collect();
            // Вставок по порядку («%s», «%d») в переводе столько же.
            for slot in ["%s", "%d"] {
                names.extend(words.matches(slot));
            }
            names.sort_unstable();
            names
        }
        let rows = |table: &'static str| {
            let rows = table.lines();
            rows.filter(|line| !line.is_empty() && !line.starts_with('#'))
                .skip(1)
        };
        let tables = [
            include_str!("../i18n/menu.tsv"),
            include_str!("../i18n/pause.tsv"),
            include_str!("../i18n/world.tsv"),
            include_str!("../i18n/things.tsv"),
            include_str!("../i18n/windows.tsv"),
            include_str!("../i18n/yard.tsv"),
            include_str!("../i18n/one_life.tsv"),
        ];
        for line in tables.into_iter().flat_map(rows) {
            let cells: Vec<_> = line.split('\t').collect();
            assert_eq!(cells.len(), COLUMNS.len(), "{line}");
            for words in cells[1..].iter().filter(|words| !words.is_empty()) {
                assert_eq!(slots(words), slots(cells[0]), "{line}");
            }
        }
    }
}
