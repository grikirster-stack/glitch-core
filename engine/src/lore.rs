//! «Первая семёрка», названия мест, записки и добрые слова погибшему из scripts/autoload/lore.gd.
//! Главы пока остаются в Godot. Они берут числа из той же случайной последовательности, поэтому
//! порядок выборки менять нельзя.

use crate::{rng::Rng, world::work::words::plural};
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
const ORES: [&str; 4] = ["кристалл", "железо", "медь", "уголь"];
/// Записки с книжных полок и из тайников. В скобках — подстановки, их раскрывает [`Lore::note`].
const NOTES: [&str; 26] = [
    "Слышишь шаги за спиной — скажи «мяу». Свой ответит.",
    "{имя}, это ты {~утащил|утащила} мой клубок? Верни, я не сержусь.",
    "Кристаллы звенят громче, когда рядом мурлычет {роль} {имя}. Проверено.",
    "Мне приснилось, что луна — это миска молока. Жаль, не допрыгнуть.",
    "Запасной фонарь держи в рюкзаке: под землёй, где {руда}, темно, как в сундуке.",
    "Ровно через {n} {#час|часа|часов} стемнеет. Фонарь у входа — и спим спокойно.",
    "Стучат два раза коротко и раз длинно — открывай, это свои.",
    "«{позывной}» сегодня дежурит у маяка. Не будите: караулит с закрытыми глазами.",
    "Я {считал|считала} звёзды и {сбился|сбилась}. Теперь считаю вишни.",
    "Красный маяк жжёт теней, жёлтый ярко светит, синий морозит. А белый показывает руду сквозь камень!",
    "{имя} сказал{~|а}: «Это просто ветер». А это храпел Большой Мур.",
    "Фонарь в точке {место} оставь гореть. Кто-нибудь найдёт по нему дорогу домой.",
    "Кто нашёл эту записку — тот зоркий котик. Ещё одну мы спрятали высоко в небе. Достанешь?",
    "Вчера на перекличке нас было семеро. Сегодня восемь. Двойник опять балуется.",
    "Уголь я {спрятал|спрятала} под землёй, чтобы не пачкался. Копай: чёрные крапинки в камне — это он.",
    "Тени не злые. Они просто повторяют то, что мы делали вчера.",
    "Кто-то дорисовал усы на моём чертеже. Почерк — мой. Двойник, это ты?",
    "Встретишь {имя_в} — передай, что пирог был вкусный, а миску я {вернул|вернула}.",
    "Копать тяжело — съешь вишню. Совсем тяжело — ложись спать: сонный котик копает медленно.",
    "Радужный кот любит, когда в ядре горят все цвета. Тогда он выходит погулять.",
    "Ночью приходят котики в масках. Отбей звёздочку обратно — и котик останется помогать.",
    "Тень утащила рыбку из копилки. Звякнули колокольчиком — бросила и убежала. Не злая!",
    "Червяк любит шишки. Три шишки — и он наш: носит уголь из-под земли, пока мы спим.",
    "Всю рыбу в озере не лови. Оставишь половину — завтра будет столько же.",
    "{имя} отправил{~|а} ракету в другой край с фонарями. Утром пришли рыбки и письмо!",
    "Сад кормит червей, черви греют лагерь. Порвётся звено — встанет вся цепочка.",
];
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
/// Столько чисел между местами и порядком утешений берут главы и бывший эпилог победы: его уже
/// нет, но порядок утешений у каждого сида остался прежним. Главе нужны четыре: вид текста,
/// руда, тоннель и сколько чего, но у одной из девяти это «сколько» одно.
const CHAPTER_ROLLS: usize = 9 * 4 - 1;
const EPILOGUE_ROLLS: usize = 3;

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

    /// Винительный: «встретишь Барсика», «встретишь Дуню».
    fn accusative(&self) -> String {
        if !self.female {
            return self.genitive();
        }
        let mut letters = self.name.chars();
        let end = if letters.next_back() == Some('я') {
            'ю'
        } else {
            'у'
        };
        format!("{}{end}", letters.as_str())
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
    /// Семёрка одна на всю игру и берётся от сида дома (ADR-039), места — от сида края.
    /// Дома это одно и то же число.
    pub fn generate(home_seed: i64, land_seed: i64) -> Self {
        let mut rng = Rng::new(land_seed ^ SALT);
        let mut seven = pick_seven(&mut rng);
        if home_seed != land_seed {
            // Числа края всё равно потрачены: от них зависят хозяева мастерских и тайники.
            seven = pick_seven(&mut Rng::new(home_seed ^ SALT));
        }
        Self::name_places(seven, &mut rng)
    }

    fn name_places((crew, impostor): ([Cat; 7], usize), rng: &mut Rng) -> Self {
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
            place.name(&crew)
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
            tunnels: core::array::from_fn(|i| tunnels[i].name(&crew)),
            crystal: format!("{adjective} {noun}"),
        }
    }

    /// Случайная записка (`Lore.fragment`). И слова, и всё, что в них меняется, выбирает `rng`.
    pub(crate) fn note(&self, rng: &mut Rng) -> String {
        let words = NOTES[rng.pick(NOTES.len())];
        // Котик с двойником не пишет, а говорится в записке о ком-то другом.
        let pick = |rng: &mut Rng, except: usize| {
            let cat = rng.pick(self.crew.len() - 1);
            cat + usize::from(cat >= except)
        };
        let author = pick(rng, self.impostor);
        let hero = pick(rng, author);
        let (author, role, hero) = (self.crew[author], ROLES[hero], self.crew[hero]);
        let ore = ORES[rng.pick(ORES.len())];
        let ruin = &self.ruins[rng.pick(self.ruins.len())];
        // Тоннель не назовут, но число он берёт.
        rng.pick(self.tunnels.len());
        let count = rng.int(2, 9);

        let mut parts = words.split('{');
        let mut out: String = parts.next().unwrap_or_default().into();
        for part in parts {
            let (key, rest) = part.split_once('}').unwrap_or((part, ""));
            match key {
                "имя" => out += hero.name,
                "имя_в" => out += &hero.accusative(),
                "роль" => out += role,
                "позывной" => out += hero.callsign,
                "место" => out += &format!("«{ruin}»"),
                "руда" => out += ore,
                "n" => out += &format!("{count}"),
                _ => out += choose(key, count, author.female, hero.female),
            }
            out += rest;
        }
        out
    }
}

/// Слово по числу («#час|часа|часов»), по роду героя записки («~утащил|утащила») или автора.
fn choose(key: &'static str, count: i32, author: bool, hero: bool) -> &'static str {
    let mut forms = key.trim_start_matches(['#', '~']).split('|');
    let mut next = || forms.next().unwrap_or_default();
    let (first, second) = (next(), next());
    if key.starts_with('#') {
        plural(count.into(), [first, second, next()])
    } else if if key.starts_with('~') { hero } else { author } {
        second
    } else {
        first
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
        let mut rng = Rng::new(home_seed ^ SALT);
        let seven = pick_seven(&mut rng);
        Lore::name_places(seven, &mut rng);
        for _ in 0..CHAPTER_ROLLS + EPILOGUE_ROLLS {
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
        // Игра каждый раз выбирает ещё и котика, но по имени здесь никого не зовут.
        self.rng.pick(lore.crew.len() - 1);
        let ruin = &lore.ruins[self.rng.pick(lore.ruins.len())];
        let words = COMFORTS[self.order[self.said % COMFORTS.len()]];
        self.said += 1;
        words.replace("{место}", &format!("«{ruin}»"))
    }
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

// Выбранное слово уходит из списка, остальные сохраняют порядок.
fn take(words: &mut Vec<&'static str>, rng: &mut Rng) -> &'static str {
    words.remove(rng.pick(words.len()))
}
