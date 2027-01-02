//! «Первая семёрка», названия мест и добрые слова погибшему из scripts/autoload/lore.gd. Дневник,
//! письма и записки — в [`tales`]. Все берут числа из одной последовательности, поэтому порядок
//! выборки менять нельзя.

mod pages;
mod tales;

pub use tales::{
    letter_author, letter_title, note_words, Chapter, Gist, Page, Tales, CAMP, CHAPTERS,
    LETTERS as LETTER_COUNT, NOTE_KINDS, PARTS,
};

use crate::rng::Rng;
use crate::state::State;
use alloc::{borrow::Cow, format, string::String, vec::Vec};

const SALT: i64 = 0x4c4f_5245;

/// Язык, на котором семёрка говорит с игроком (`Tr.s`, `Tr.f`, `Tr.n` игры на Godot). Котиков, места и
/// слова выбирают русские ключи, поэтому на любом языке это те же котики: перевод их только называет.
pub trait Tongue: Sync {
    /// Строка словаря на языке игрока. Перевода нет — как есть.
    fn word<'a>(&self, key: &'a str) -> Cow<'a, str>;

    /// Русский — язык самих текстов: клички склоняются, число согласуют по-русски.
    fn is_source(&self) -> bool {
        false
    }

    /// Строка словаря с подстановками по именам: «{тип} {кого}».
    fn fill(&self, key: &str, args: &[(&str, &str)]) -> String {
        let mut line = String::from(self.word(key));
        for (name, value) in args {
            line = line.replace(&format!("{{{name}}}"), value);
        }
        line
    }

    /// Первая буква заглавная по правилам языка: по-турецки у «i» точка остаётся.
    fn capital(&self, words: &str) -> String {
        crate::words::capital(words)
    }
}

/// Тексты как они есть: по-русски.
pub struct Source;

impl Tongue for Source {
    fn word<'a>(&self, key: &'a str) -> Cow<'a, str> {
        key.into()
    }

    fn is_source(&self) -> bool {
        true
    }
}

pub static RUSSIAN: Source = Source;

/// Роль и есть номер котика. По ней выбирают мастерскую и содержимое тайника.
pub const ROLES: [&str; 7] = [
    "вожак",
    "мастер",
    "лекарь",
    "рудокоп",
    "звонарь",
    "летун",
    "фонарщик",
];

#[rustfmt::skip]
const NAMES_M: [&str; 28] = [
    "Персик", "Арбузик", "Рогалик", "Карасик", "Огурчик", "Маркиз", "Батон", "Буран", "Кефир", "Изюм",
    "Компот", "Пряник", "Боцман", "Шкипер", "Фантик", "Мячик", "Зефир", "Каштан", "Тигрик",
    "Усатик", "Перчик", "Чижик", "Гвоздик", "Сухарик", "Бантик", "Кактус", "Сырник", "Финик",
];
#[rustfmt::skip]
const NAMES_F: [&str; 28] = [
    "Мурка", "Кнопка", "Плюшка", "Тучка", "Зорька", "Ласка", "Пчёлка", "Соня", "Дуня", "Маруся",
    "Оливка", "Луна", "Халва", "Тыква", "Сливка", "Крошка", "Малинка", "Булочка", "Ромашка", "Искорка",
    "Бусинка", "Ягодка", "Фиалка", "Монетка", "Пуговка", "Варежка", "Клякса", "Нотка",
];
#[rustfmt::skip]
const SURNAMES: [&str; 28] = [
    "Мурлыкин", "Усатов", "Хвостов", "Лапкин", "Сметанин", "Молоков", "Клубков", "Мышкин", "Рыбкин",
    "Царапин", "Мяукин", "Фыркин", "Зевакин", "Вишнёв", "Сливкин", "Подушкин", "Фонарёв", "Звонков",
    "Искоркин", "Тёплов", "Топотов", "Мягков", "Бубенцов", "Шуршалов", "Пушистов", "Лежанкин",
    "Лучиков", "Дремотин",
];
#[rustfmt::skip]
const CALLSIGNS: [&str; 20] = [
    "Искра", "Заря", "Маячок", "Звонок", "Ветерок", "Фонарик", "Свисток", "Радуга", "Комета",
    "Ручеёк", "Облачко", "Зайчик", "Пёрышко", "Бубенчик", "Кораблик", "Снежинка", "Листик", "Блик",
    "Росинка", "Вишенка",
];
#[rustfmt::skip]
const CRYSTAL_ADJ: [&str; 8] = [
    "Звонкая", "Стеклянная", "Поющая", "Тихая", "Сонная", "Мерцающая", "Хрустальная", "Радужная",
];
const CRYSTAL_NOUN: [&str; 6] = ["долина", "поляна", "чаща", "ложбина", "гряда", "пещера"];
const RUIN_TYPES: [[&str; 2]; 7] = [
    ["Сторожка", "Гостиная"],
    ["Мастерская", "Кузница"],
    ["Чайная", "Травяная"],
    ["Шахта", "Кладовая"],
    ["Звонница", "Почта"],
    ["Ангар", "Вышка"],
    ["Фонарная", "Маячная"],
];
const TUNNEL_TYPES: [&str; 4] = ["Нора", "Лаз", "Спуск", "Ход"];
const LETTERS: [&str; 6] = ["А", "Б", "В", "Г", "Д", "Е"];
/// Что котик слышит, когда выбился из сил. Про причину — ни слова: падают и со скалы, и в лаву.
/// Встретится `{место}` — встанет название руины.
const COMFORTS: [&str; 7] = [
    "Котик выбился из сил и свернулся клубочком. Мурград ждёт — отдохни и возвращайся!",
    "Ой-ой! Ничего: у котиков девять жизней.",
    "Бубенчик звякнул — и притих. Отдохнёт котик — и снова в строю.",
    "Бабушка Мурлыка говорит: «Сначала вишенка, потом подвиги». Попробуй ещё!",
    "Котик устал. Зелёнчик укрыл его плащом.",
    "Даже самые смелые котики иногда прячутся под лежанку. Набирайся сил!",
    "На этот раз дорога перехитрила котика. Завтра — наоборот!",
];
/// Столько чисел между дневником и порядком утешений брал эпилог победы. Его уже нет, но порядок
/// утешений у каждого сида остался прежним.
const EPILOGUE_ROLLS: usize = 3;

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Cat {
    pub name: &'static str,
    /// Мужская форма. Женская — с окончанием «а», см. [`Cat::full_name`].
    pub surname: &'static str,
    pub callsign: &'static str,
    pub female: bool,
}

/// Имя, фамилия и позывной — из списков выше, в снимок идут их номера.
impl State for Cat {
    fn write(&self, out: &mut Vec<u8>) {
        self.female.write(out);
        let names = if self.female { &NAMES_F } else { &NAMES_M };
        let words: [(&[&str], _); 3] = [
            (names, self.name),
            (&SURNAMES, self.surname),
            (&CALLSIGNS, self.callsign),
        ];
        for (list, word) in words {
            let number = list.iter().position(|&known| known == word);
            out.push(number.expect("слово из списка") as u8);
        }
    }

    fn read(input: &mut &[u8]) -> Option<Self> {
        let female = bool::read(input)?;
        let names = if female { &NAMES_F } else { &NAMES_M };
        let mut word = |list: &[&'static str]| list.get(usize::from(u8::read(input)?)).copied();
        Some(Self {
            name: word(names)?,
            surname: word(&SURNAMES)?,
            callsign: word(&CALLSIGNS)?,
            female,
        })
    }
}

impl Cat {
    pub fn full_name(&self) -> String {
        let end = if self.female { "а" } else { "" };
        format!("{} {}{end}", self.name, self.surname)
    }

    /// Кличка и фамилия на языке игрока. По-русски фамилия по роду, а в переводе она одна на оба.
    pub fn full_name_in(&self, tongue: &dyn Tongue) -> String {
        if tongue.is_source() {
            return self.full_name();
        }
        format!("{} {}", tongue.word(self.name), tongue.word(self.surname))
    }

    /// Кличка на языке игрока: по-русски — в нужном падеже, на другом языке падежей у неё нет.
    fn named(&self, tongue: &dyn Tongue, case: fn(&Self) -> String) -> String {
        if tongue.is_source() {
            case(self)
        } else {
            tongue.word(self.name).into_owned()
        }
    }

    /// Родительный падеж клички: «Кузница Барсика», «Лаз Дуни».
    pub fn genitive(&self) -> String {
        if !self.female {
            return format!("{}а", self.name);
        }
        let mut letters = self.name.chars();
        let last = letters.next_back();
        let stem = letters.as_str();
        // После г, к, х, ж, ч, ш, щ пишется «и».
        let soft = last == Some('я') || stem.ends_with(['г', 'к', 'х', 'ж', 'ч', 'ш', 'щ']);
        format!("{stem}{}", if soft { "и" } else { "ы" })
    }

    /// Винительный: «спросим Барсика», «спросим Дуню».
    fn accusative(&self) -> String {
        self.decline(["а", "ю", "у"])
    }

    /// Творительный: «с Барсиком», «с Дуней».
    fn instrumental(&self) -> String {
        self.decline(["ом", "ей", "ой"])
    }

    /// Окончания кота, кошки на «я» и кошки на «а».
    fn decline(&self, [his, soft, hard]: [&str; 3]) -> String {
        if !self.female {
            return format!("{}{his}", self.name);
        }
        let mut letters = self.name.chars();
        let end = if letters.next_back() == Some('я') {
            soft
        } else {
            hard
        };
        format!("{}{end}", letters.as_str())
    }
}

#[derive(State)]
pub struct Lore {
    pub crew: [Cat; 7],
    /// У этого котика завелась тень-двойник.
    pub impostor: usize,
    /// Номер котика, которому принадлежала i-я руина.
    pub ruin_owner: [usize; 7],
    pub ruins: [String; 7],
    pub tunnels: [String; 4],
    pub crystal: String,
}

// Повторы тоннелей ищем по выбору, а не по готовому названию.
#[derive(Clone, Copy, PartialEq)]
enum Place {
    Owned(&'static str, usize),
    Numbered(&'static str, i32, &'static str),
}

impl Place {
    fn numbered(kind: &'static str, rng: &mut Rng) -> Self {
        let number = rng.int(1, 9);
        Self::Numbered(kind, number, LETTERS[rng.pick(LETTERS.len())])
    }

    fn name(self, crew: &[Cat; 7], tongue: &dyn Tongue) -> String {
        match self {
            Self::Owned(kind, cat) => {
                let whose = crew[cat].named(tongue, Cat::genitive);
                tongue.fill(
                    "{тип} {кого}",
                    &[("тип", &tongue.word(kind)), ("кого", &whose)],
                )
            }
            Self::Numbered(kind, number, letter) => {
                format!("{} {number}-{}", tongue.word(kind), tongue.word(letter))
            }
        }
    }
}

impl Lore {
    /// Семёрка одна на всю игру и берётся от сида дома (ADR-039), места — от сида края.
    /// Дома это одно и то же число.
    pub fn generate(home_seed: i64, land_seed: i64) -> Self {
        Self::generate_in(home_seed, land_seed, &RUSSIAN)
    }

    /// То же с названиями мест на языке игрока: так их видит он, а в файл идёт русский лор.
    pub fn generate_in(home_seed: i64, land_seed: i64, tongue: &dyn Tongue) -> Self {
        let mut rng = Rng::new(land_seed ^ SALT);
        let mut seven = pick_seven(&mut rng);
        if home_seed != land_seed {
            // Числа края всё равно потрачены: от них зависят хозяева мастерских и тайники.
            seven = pick_seven(&mut Rng::new(home_seed ^ SALT));
        }
        Self::name_places(seven, &mut rng, tongue)
    }

    fn name_places(
        (crew, impostor): ([Cat; 7], usize),
        rng: &mut Rng,
        tongue: &dyn Tongue,
    ) -> Self {
        let adjective = CRYSTAL_ADJ[rng.pick(CRYSTAL_ADJ.len())];
        let noun = CRYSTAL_NOUN[rng.pick(CRYSTAL_NOUN.len())];
        // У каждого котика ровно одна мастерская.
        let mut ruin_owner = [0, 1, 2, 3, 4, 5, 6];
        rng.shuffle(&mut ruin_owner);
        let ruins = ruin_owner.map(|cat| {
            let kind = RUIN_TYPES[cat][rng.pick(2)];
            let place = if rng.randf() < 0.5 {
                Place::Owned(kind, cat)
            } else {
                Place::numbered(kind, rng)
            };
            place.name(&crew, tongue)
        });
        let mut tunnels = Vec::with_capacity(4);
        while tunnels.len() < 4 {
            let kind = TUNNEL_TYPES[rng.pick(TUNNEL_TYPES.len())];
            let place = if rng.randf() < 0.5 {
                Place::numbered(kind, rng)
            } else {
                Place::Owned(kind, rng.pick(crew.len()))
            };
            if !tunnels.contains(&place) {
                tunnels.push(place);
            }
        }
        Self {
            crew,
            impostor,
            ruin_owner,
            ruins,
            tunnels: core::array::from_fn(|i| tunnels[i].name(&crew, tongue)),
            crystal: tongue.fill(
                "{какая} {что}",
                &[
                    ("какая", &tongue.word(adjective)),
                    ("что", &tongue.word(noun)),
                ],
            ),
        }
    }
}

/// Утешения погибшему по кругу. Порядок решает сид дома, как и семёрку.
pub struct Comfort {
    order: [usize; COMFORTS.len()],
    said: usize,
    rng: Rng,
}

impl Comfort {
    pub fn new(home_seed: i64) -> Self {
        let (_, mut rng) = Tales::write(home_seed, &RUSSIAN);
        for _ in 0..EPILOGUE_ROLLS {
            rng.pick(1);
        }
        let mut order = core::array::from_fn(|i| i);
        rng.shuffle(&mut order);
        Self {
            order,
            said: 0,
            rng: Rng::new((home_seed ^ SALT) + 1),
        }
    }

    /// Следующие слова. `lore` — лор края, где котик погиб.
    pub fn say(&mut self, lore: &Lore) -> String {
        self.say_in(lore, &RUSSIAN)
    }

    /// То же на языке игрока: `lore` — с названиями мест на нём же ([`Lore::generate_in`]).
    pub fn say_in(&mut self, lore: &Lore, tongue: &dyn Tongue) -> String {
        // Игра каждый раз выбирает ещё и котика, но по имени здесь никого не зовут.
        self.rng.pick(lore.crew.len() - 1);
        let ruin = &lore.ruins[self.rng.pick(lore.ruins.len())];
        let words = tongue.word(COMFORTS[self.order[self.said % COMFORTS.len()]]);
        self.said += 1;
        words.replace("{место}", &quoted(tongue, ruin))
    }
}

/// Название места внутри текста: по-русски в «ёлочках», а в языке, где их пишут без кавычек, — как
/// решит перевод (`Lore._q`).
fn quoted(tongue: &dyn Tongue, place: &str) -> String {
    tongue.fill("«{место}»", &[("место", place)])
}

/// Котики и номер того, у кого завёлся двойник.
fn pick_seven(rng: &mut Rng) -> ([Cat; 7], usize) {
    let mut signs = CALLSIGNS;
    rng.shuffle(&mut signs);
    let mut men = NAMES_M.to_vec();
    let mut women = NAMES_F.to_vec();
    let mut surnames = SURNAMES.to_vec();
    let crew = signs.first_chunk::<7>().unwrap().map(|callsign| {
        let female = rng.randf() < 0.5;
        let names = if female { &mut women } else { &mut men };
        Cat {
            name: take(names, rng),
            surname: take(&mut surnames, rng),
            callsign,
            female,
        }
    });
    let impostor = rng.pick(crew.len());
    (crew, impostor)
}

/// У кого в этом доме завёлся двойник. Ответ — край, из которого тот потом напишет письмо: так семёрку находят и рисуют.
pub(crate) fn twin_land(home_seed: i64) -> u8 {
    let (_, double) = pick_seven(&mut Rng::new(home_seed ^ SALT));
    let mut lands = 0..LETTER_COUNT;
    lands
        .find(|&land| letter_author(land) == double)
        .unwrap_or(0)
}

// Выбранное слово уходит из списка, остальные сохраняют порядок.
fn take(words: &mut Vec<&'static str>, rng: &mut Rng) -> &'static str {
    words.remove(rng.pick(words.len()))
}
