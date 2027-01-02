//! Что Первая семёрка написала сама: девять глав дневника, письма из чужих краёв и записки. Всё это
//! от сида дома, поэтому после перелёта в журнале те же котики и те же слова (ADR-039). Правила —
//! scripts/autoload/lore.gd и scripts/core/seven_letters.gd, тексты — в [`pages`](super::pages).

use super::{pages, pick_seven, quoted, Cat, Lore, Tongue, ROLES, RUSSIAN, SALT};
use crate::state::State;
use crate::{rng::Rng, world::work::words::plural};
use alloc::{borrow::Cow, format, string::String, vec::Vec};

/// Терминалов лагеря: первые главы читают там, остальные — в мастерских.
pub const CAMP: usize = 2;
const CAMP_NAMES: [&str; CAMP] = ["Старый лагерь", "Поляна первой лежанки"];
/// Кусочков в письме и писем: по одному на каждый край за Мурградом.
pub const PARTS: u8 = 3;
pub const LETTERS: u8 = pages::LETTERS.len() as u8;
pub const CHAPTERS: u8 = pages::CHAPTERS.len() as u8;
/// За этим знаком в записке из файла стоят числа, из которых её собрали: игра на Godot по ним
/// переводит её на другой язык.
const SOURCE: char = '\u{6}';

/// Страница журнала. Номера у глав и писем общие, под ними они лежат в файле.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub enum Page {
    /// Глава дневника, считая с нуля.
    Chapter(u8),
    /// Письмо, считая от Снега, и который это кусочек.
    Letter { land: u8, part: u8 },
}

impl Page {
    pub const COUNT: u8 = CHAPTERS + LETTERS * PARTS;

    pub fn all() -> impl Iterator<Item = Self> {
        (0..Self::COUNT).filter_map(|number| Self::from_number(number.into()))
    }

    pub fn from_number(number: i64) -> Option<Self> {
        let number = u8::try_from(number).ok()?;
        let Some(past) = number.checked_sub(CHAPTERS) else {
            return Some(Self::Chapter(number));
        };
        let (land, part) = (past / PARTS, past % PARTS);
        (land < LETTERS).then_some(Self::Letter { land, part })
    }

    pub fn number(self) -> i64 {
        match self {
            Self::Chapter(chapter) => chapter.into(),
            Self::Letter { land, part } => (CHAPTERS + land * PARTS + part).into(),
        }
    }
}

pub struct Chapter {
    /// По-русски: на язык игрока название переводит тот, кто показывает.
    pub title: Cow<'static, str>,
    pub text: String,
    /// Кто писал и где, если читать дома.
    pub author: usize,
    pub place: String,
}

pub struct Tales {
    home: Lore,
    pub chapters: Vec<Chapter>,
    /// На каком языке всё это написано для игрока.
    tongue: &'static dyn Tongue,
}

/// Кто пишет, о ком и что подставить в шаблон.
struct Voice<'a> {
    tongue: &'a dyn Tongue,
    crew: &'a [Cat; 7],
    author: usize,
    hero: usize,
    /// Котик с двойником.
    double: usize,
    count: i32,
    ore: [&'static str; 2],
    place: &'a str,
    tunnel: &'a str,
    /// Кристальная долина.
    valley: &'a str,
}

impl Voice<'_> {
    /// Шаблон на языке игрока с подстановками (`Lore._render(Tr.s(шаблон))`).
    fn say(&self, template: &'static str) -> String {
        self.expand(&self.tongue.word(template))
    }

    /// Шаблон, уже переведённый, с подстановками.
    fn expand(&self, template: &str) -> String {
        let mut line = String::new();
        let mut rest = template;
        while let Some((before, after)) = rest.split_once('{') {
            line.push_str(before);
            let (token, after) = after.split_once('}').unwrap_or((after, ""));
            line.push_str(&self.word(token));
            rest = after;
        }
        line.push_str(rest);
        line
    }

    /// Подстановка без скобок: «имя», «решил|решила», «~он|она», «#час|часа|часов».
    fn word(&self, token: &str) -> String {
        let [author, hero, double] = [self.author, self.hero, self.double].map(|i| &self.crew[i]);
        let tongue = self.tongue;
        if let Some(forms) = token.strip_prefix('#') {
            let mut forms = forms.split('|');
            let forms = [(); 3].map(|_| forms.next().unwrap_or_default());
            // У перевода формы по правилам Godot: одна вещь — первая, иначе последняя.
            return if tongue.is_source() {
                plural(self.count.into(), forms)
            } else if self.count == 1 {
                forms[0]
            } else {
                forms[2]
            }
            .into();
        }
        if let Some((his, hers)) = token.split_once('|') {
            let (who, his) = match his.chars().next() {
                Some('~') => (hero, &his[1..]),
                Some('^') => (double, &his[1..]),
                _ => (author, his),
            };
            return if who.female { hers } else { his }.into();
        }
        let quoted = |name: &str| quoted(tongue, name);
        let name = |cat: &Cat| cat.named(tongue, |cat| cat.name.into());
        let role = || tongue.word(ROLES[self.hero]);
        match token {
            "n" => format!("{}", self.count),
            "имя" => name(hero),
            "имя_р" => hero.named(tongue, Cat::genitive),
            "имя_в" => hero.named(tongue, Cat::accusative),
            "имя_т" => hero.named(tongue, Cat::instrumental),
            "роль" => role().into_owned(),
            "Роль" => tongue.capital(&role()),
            "позывной" => tongue.word(hero.callsign).into_owned(),
            "тот" => name(double),
            "тот_р" => double.named(tongue, Cat::genitive),
            "автор_позывной" => tongue.word(author.callsign).into_owned(),
            "руда" => tongue.word(self.ore[0]).into_owned(),
            "руда_р" => tongue.word(self.ore[1]).into_owned(),
            "место" => quoted(self.place),
            "тоннель" => quoted(self.tunnel),
            "пустошь" => quoted(self.valley),
            other => format!("{{{other}}}"),
        }
    }
}

impl Lore {
    /// Где в этом краю стоит терминал главы.
    pub fn terminal_place(&self, chapter: usize) -> &str {
        match chapter.checked_sub(CAMP) {
            None => CAMP_NAMES[chapter],
            Some(ruin) => &self.ruins[ruin % self.ruins.len()],
        }
    }

    /// Котик, у которого есть двойник, сам не пишет: карандаш таскает двойник.
    fn write_chapter(
        &self,
        number: usize,
        draft: &pages::Draft,
        rng: &mut Rng,
        tongue: &dyn Tongue,
    ) -> Chapter {
        let double = self.impostor;
        let author = match number.checked_sub(CAMP) {
            None => pick_role(draft.authors, double),
            Some(ruin) => {
                let owner = self.ruin_owner[ruin];
                if owner == double {
                    (owner + 1) % self.crew.len()
                } else {
                    owner
                }
            }
        };
        let hero = match draft.heroes {
            [] => double,
            heroes => pick_role(heroes, author),
        };
        let phrases = draft.variants[rng.pick(draft.variants.len())];
        let ore = pages::ORES[rng.pick(pages::ORES.len())];
        let count = rng.int(draft.count.0, draft.count.1);
        let tunnel = &self.tunnels[rng.pick(self.tunnels.len())];
        // Лагерь называет словарь, а руины уже названы на языке этого лора.
        let place = match number.checked_sub(CAMP) {
            None => tongue.word(CAMP_NAMES[number]).into_owned(),
            Some(_) => self.terminal_place(number).into(),
        };
        let place = &place;
        let voice = Voice {
            tongue,
            crew: &self.crew,
            author,
            hero,
            double,
            count,
            ore,
            place,
            tunnel,
            valley: &self.crystal,
        };
        Chapter {
            title: draft.title.into(),
            text: phrases.map(|phrase| voice.say(phrase)).join(" "),
            author,
            place: place.into(),
        }
    }
}

/// Первый из этих котиков, кроме одного. Никто не подошёл — первый из остальных.
fn pick_role(cats: &[usize], except: usize) -> usize {
    let mut cats = cats.iter().copied().chain(0..ROLES.len());
    cats.find(|&cat| cat != except).unwrap_or(0)
}

/// Автор письма по номеру края. Для переклички не нужно заново сочинять весь дневник.
pub fn letter_author(land: u8) -> usize {
    pages::SEEKERS[usize::from(land) % pages::SEEKERS.len()]
}

impl Tales {
    pub fn new(home_seed: i64) -> Self {
        Self::new_in(home_seed, &RUSSIAN)
    }

    /// Те же тексты на языке игрока: котики, места и выбор слов те же, что по-русски.
    pub fn new_in(home_seed: i64, tongue: &'static dyn Tongue) -> Self {
        Self::write(home_seed, tongue).0
    }

    /// Дневник и числа, которые после него ждут следующего: порядок добрых слов.
    pub(super) fn write(home_seed: i64, tongue: &'static dyn Tongue) -> (Self, Rng) {
        let mut rng = Rng::new(home_seed ^ SALT);
        let seven = pick_seven(&mut rng);
        let home = Lore::name_places(seven, &mut rng, tongue);
        let drafts = pages::CHAPTERS.iter().enumerate();
        let chapters = drafts.map(|(i, draft)| home.write_chapter(i, draft, &mut rng, tongue));
        let chapters = chapters.collect();
        (
            Self {
                home,
                chapters,
                tongue,
            },
            rng,
        )
    }

    /// Котики семёрки в том порядке, в каком стоят их роли.
    pub fn crew(&self) -> &[Cat; 7] {
        &self.home.crew
    }

    /// Первые числа записки: её слова, кто писал и о ком.
    fn gist(&self, rng: &mut Rng) -> Gist {
        let home = &self.home;
        let words = rng.pick(pages::NOTES.len());
        // Выбирают среди шести: кроме котика с двойником, а потом — кроме автора.
        let mut other = |except: usize| {
            let cat = rng.pick(home.crew.len() - 1);
            cat + usize::from(cat >= except)
        };
        let author = other(home.impostor);
        let hero = other(author);
        Gist {
            words,
            author,
            hero,
        }
    }

    /// Записка из этих чисел, без них самих (`Lore.fragment`).
    pub(crate) fn note(&self, rng: &mut Rng) -> String {
        let home = &self.home;
        let Gist {
            words,
            author,
            hero,
        } = self.gist(rng);
        let template = pages::NOTES[words];
        let ore = pages::ORES[rng.pick(pages::ORES.len())];
        let place = &home.ruins[rng.pick(home.ruins.len())];
        let tunnel = &home.tunnels[rng.pick(home.tunnels.len())];
        let voice = Voice {
            tongue: self.tongue,
            crew: &home.crew,
            author,
            hero,
            double: home.impostor,
            count: rng.int(2, 9),
            ore,
            place,
            tunnel,
            valley: &home.crystal,
        };
        voice.say(template)
    }

    /// Записка от этого сида, какой её пишут в файл: с числами, из которых её собрали.
    pub fn signed_note(&self, seed: i64) -> String {
        self.sign(seed, &mut Rng::new(seed))
    }

    /// Записка из последовательности, которая уже идёт. Её сида никто не помнит, а игре на Godot
    /// хватает и состояния.
    pub(crate) fn next_note(&self, rng: &mut Rng) -> String {
        self.sign(0, rng)
    }

    fn sign(&self, seed: i64, rng: &mut Rng) -> String {
        let state = rng.state();
        format!("{}{SOURCE}{seed}:{state}", self.note(rng))
    }

    // ------------------------------------------------------------------ ПИСЬМА

    /// Номер котика, который искал в этом краю и написал письмо.
    pub fn letter_author(&self, land: u8) -> usize {
        letter_author(land)
    }

    /// Автор письма — кто искал в этом краю, а герой — кто ищет в краю `next`.
    fn letter_voice(&self, land: u8, next: u8) -> Voice<'_> {
        Voice {
            tongue: self.tongue,
            crew: &self.home.crew,
            author: self.letter_author(land),
            hero: self.letter_author(next),
            double: self.home.impostor,
            // Мест, руды и чисел в письмах нет.
            count: 0,
            ore: pages::ORES[0],
            place: "",
            tunnel: "",
            valley: "",
        }
    }

    pub fn letter_part(&self, land: u8, part: u8) -> String {
        let template = pages::LETTERS[usize::from(land)][usize::from(part)];
        self.letter_voice(land, land + 1).say(template)
    }

    pub fn letter_sign(&self, land: u8) -> String {
        self.letter_voice(land, land + 1).say(pages::SIGN)
    }

    /// Приписка двойника. `None` — у автора этого письма двойника нет.
    pub fn letter_twin(&self, land: u8) -> Option<String> {
        let voice = self.letter_voice(land, land + 1);
        (voice.author == voice.double).then(|| voice.say(pages::TWIN))
    }

    /// Она же, когда имя у двойника уже есть.
    pub fn letter_thanks(&self, land: u8, name: &str) -> Option<String> {
        let voice = self.letter_voice(land, land + 1);
        let thanks = || voice.say(pages::TWIN_NAMED).replace("{двойник}", name);
        (voice.author == voice.double).then(thanks)
    }

    /// Кто здесь побывал и оставил письмо.
    pub fn letter_hint(&self, land: u8) -> String {
        self.letter_voice(land, land).say(pages::HINT)
    }

    /// Чьё письмо залетело в окно котолёта над краем с этим названием.
    pub(crate) fn lap_hint(&self, land: u8, over: &str) -> String {
        let over = self.tongue.word(over);
        let template = self.tongue.word(pages::LAP).replace("{край}", &over);
        self.letter_voice(land, land).expand(&template)
    }

    /// Записка из файла на языке этих текстов: по числам за знаком её собирают заново
    /// (`Lore.read`). Записка без чисел — из старой версии — остаётся как записана.
    pub fn read_note(&self, saved: &str) -> String {
        match note_numbers(saved) {
            Some(mut numbers) => self.note(&mut numbers),
            None => note_words(saved).into(),
        }
    }

    /// О чём записка из файла: по этому рисуют её [картинку](crate::campaign::comic::draw_scrap). `None` — она из старой
    /// версии, без чисел.
    pub fn note_gist(&self, saved: &str) -> Option<Gist> {
        note_numbers(saved).map(|mut numbers| self.gist(&mut numbers))
    }
}

/// О чём записка: номер её слов, и чьи роли у того, кто писал, и у того, о ком.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Gist {
    pub words: usize,
    pub author: usize,
    pub hero: usize,
}

/// Сколько всего разных записок.
pub const NOTE_KINDS: usize = pages::NOTES.len();

/// Числа, из которых собрали записку из файла.
fn note_numbers(saved: &str) -> Option<Rng> {
    let (_, from) = saved.split_once(SOURCE)?;
    let (_, state) = from.split_once(':')?;
    state.parse().ok().map(Rng::resume)
}

pub fn letter_title(land: u8) -> &'static str {
    pages::TITLES[usize::from(land)]
}

/// Слова записки из файла, без чисел за ними.
pub fn note_words(saved: &str) -> &str {
    saved.split(SOURCE).next().unwrap_or(saved)
}
