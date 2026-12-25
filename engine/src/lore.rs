//! «Первая семёрка» и названия мест из scripts/autoload/lore.gd.
//! Главы, записки и эпилог пока остаются в Godot. Они продолжают ту же
//! последовательность случайных чисел, поэтому порядок выборки менять нельзя.

use crate::rng::Rng;
use alloc::{format, string::String, vec::Vec};

const SALT: i64 = 0x4c4f_5245;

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
    "Мурзик", "Барсик", "Кексик", "Пончик", "Бублик", "Маркиз", "Батон", "Буран", "Кефир", "Изюм",
    "Компот", "Пряник", "Боцман", "Шкипер", "Фантик", "Мячик", "Зефир", "Каштан", "Тигрик",
    "Усатик", "Перчик", "Чижик", "Гвоздик", "Сухарик", "Бантик", "Винтик", "Сырник", "Финик",
];
#[rustfmt::skip]
const NAMES_F: [&str; 28] = [
    "Мурка", "Кнопка", "Плюшка", "Тучка", "Зорька", "Ласка", "Пчёлка", "Соня", "Дуня", "Маруся",
    "Буся", "Луна", "Белка", "Тыква", "Сливка", "Крошка", "Ириска", "Булочка", "Ромашка", "Искорка",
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
    "Искра", "Заря", "Маячок", "Звонок", "Ветерок", "Фонарик", "Сверчок", "Радуга", "Комета",
    "Ручеёк", "Облачко", "Зайчик", "Пёрышко", "Бубенчик", "Клубочек", "Снежинка", "Листик", "Блик",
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

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Cat {
    pub name: &'static str,
    /// Мужская форма. Женская — с окончанием «а», см. [`Cat::full_name`].
    pub surname: &'static str,
    pub callsign: &'static str,
    pub female: bool,
}

impl Cat {
    pub fn full_name(&self) -> String {
        let end = if self.female { "а" } else { "" };
        format!("{} {}{end}", self.name, self.surname)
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
}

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

    fn name(self, crew: &[Cat; 7]) -> String {
        match self {
            Self::Owned(kind, cat) => format!("{kind} {}", crew[cat].genitive()),
            Self::Numbered(kind, number, letter) => format!("{kind} {number}-{letter}"),
        }
    }
}

impl Lore {
    /// Мир, где началась игра: и котики, и места — от его сида.
    pub fn generate(world_seed: i64) -> Self {
        Self::abroad(world_seed, world_seed)
    }

    /// Чужой край: семёрка — из дома, места и хозяева мастерских — от сида края
    /// (docs/adr/0039-answer-me.md).
    pub fn abroad(home_seed: i64, land_seed: i64) -> Self {
        let (crew, impostor) = seven(&mut Rng::new(home_seed ^ SALT));
        let mut rng = Rng::new(land_seed ^ SALT);
        // Места продолжают последовательность, поэтому семёрку края выбираем и здесь.
        seven(&mut rng);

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
                Place::numbered(kind, &mut rng)
            };
            place.name(&crew)
        });
        let mut tunnels = Vec::with_capacity(4);
        while tunnels.len() < 4 {
            let kind = TUNNEL_TYPES[rng.pick(TUNNEL_TYPES.len())];
            let place = if rng.randf() < 0.5 {
                Place::numbered(kind, &mut rng)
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
            tunnels: core::array::from_fn(|i| tunnels[i].name(&crew)),
            crystal: format!("{adjective} {noun}"),
        }
    }
}

/// Семь котиков и номер того, у кого есть двойник.
fn seven(rng: &mut Rng) -> ([Cat; 7], usize) {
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

// Выбранное слово уходит из списка, остальные сохраняют порядок.
fn take(words: &mut Vec<&'static str>, rng: &mut Rng) -> &'static str {
    words.remove(rng.pick(words.len()))
}
