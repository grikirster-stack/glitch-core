//! Профиль игрока из версии на Godot: `profile.cfg`, правила `scripts/core/profile.gd`.
//! Поле с чужим типом значит то же, что отсутствующее. Разделы, которых здесь нет (наряды
//! ателье), доступны через [`ConfigFile::get`].

#[cfg(doc)]
use crate::world::Purse;
use crate::{
    afar::Name,
    campaign::{Cargo, Chapter},
    cat::patch::Sewn,
    catalog::balance::{RENTALS_CHOICES, RENTALS_MAX},
    chat::Mode,
    clockwork::{
        cards::{Card, MINE},
        tasks::{Solved, Task},
    },
    dna::{self, Patch},
    echo::song::Song,
    godot::{ConfigFile, Variant},
    keeper::Charter,
    keymap::Keymap,
    passport::Passport,
    scheme::{self, Scheme},
    terrain::{Biome, Lands},
    theater::OwnTale,
    world::FirstRuns,
};
use alloc::{borrow::ToOwned, collections::BTreeMap, format, string::String, vec::Vec};

/// Котик по рисунку ребёнка: окрас «Пятныш», голова с ушками, рюкзачок.
const DEFAULT_LOOK: u16 = 0x0240;
/// Ник нового игрока.
pub const DEFAULT_NICK: &str = "Игрок";
const DEFAULT_PORT: u16 = 24642;
const RECENT_IPS_MAX: usize = 8;

/// Номер профиля из файла. Игра на Godot брала для него все 64 случайных бита, и у половины её игроков он меньше нуля. А
/// здесь номер меньше нуля значит «никто», и сервер такого гостя не впустит. Поэтому знак отбрасывают все, кто читает
/// номер: и профиль, и мир, где котик уже играл, — и друг друга они по-прежнему узнают.
pub fn plain_uid(saved: i64) -> i64 {
    saved & i64::MAX
}

#[derive(Clone, Debug, PartialEq)]
pub struct Profile {
    /// Случайный номер игрока, не меньше нуля ([`plain_uid`]). Ноль — его ещё нет, нужно создать и записать.
    pub uid: i64,
    /// Тайна профиля для игры по сети: по ней хозяин мира узнаёт, что котик с этим номером — наш. Номер видят
    /// все, а тайну никто. Ноль — её ещё нет. У версии на Godot её нет вовсе.
    pub secret: i64,
    /// Ник без пробелов по краям. Правила и фильтр слов проверяет тот, кто его показывает.
    pub nick: Option<String>,
    /// Вид котика — окрас, голова, одёжка и рюкзак по четыре бита.
    pub look: u16,
    /// Нашивка на грудке из ателье.
    pub chest: Option<Patch>,
    /// Вышивка на фартуках и флагах, которую выбрали в ателье.
    pub crew_patch: Option<Patch>,
    /// Если вышита, носит её вместо шапки края.
    pub hat: Option<dna::HatPatch>,
    /// Вышитые нитки света, по одному биту на цвет (Atelier.read_light).
    pub light_threads: u8,
    /// Купленные блестящие нитки (Atelier.read_shine).
    pub shiny_threads: u8,
    pub recent_ips: Vec<String>,
    pub port: u16,
    /// «Прежде чем играть по сети» игрок уже прочёл.
    pub knows_rules: bool,
    /// Чем говорить в игре по сети и что в ней видеть.
    pub chat: Mode,
    /// Кого не слушаем: номер профиля и ник, под которым перестали. Игра на Godot помнит вместо номера
    /// метку от сервера, такие записи остаются ей.
    pub muted: BTreeMap<i64, String>,
    /// «Рисунки других котиков»: видно ли на этом экране, что вышили друзья. Мир, который игрок откроет сам, без
    /// этого не показывает рисунков никому.
    pub drawings: bool,
    /// Чьи рисунки игрок скрыл по одному: номер профиля и ник, под которым скрыл.
    pub hidden: BTreeMap<i64, String>,

    /// «Меньше глитча и мерцания».
    pub less_glitch: bool,
    /// Читать ли историю вслух голосом системы. У версии на Godot такой настройки нет.
    pub aloud: bool,
    /// Вздрагивать ли телефону, когда снизу стучат. У версии на Godot такой настройки нет.
    pub vibration: bool,
    /// Звучит ли музыка имён. У версии на Godot её нет.
    pub music: bool,
    /// Ноль — размер интерфейса не выбирали.
    pub ui_scale: f64,
    /// 6 или 10 ячеек. Ноль — не выбирали.
    pub hotbar: u8,
    /// От 0 (выключен) до 3.
    pub sound: u8,
    pub fatigue: bool,
    pub auto_step: bool,
    pub wheel_zoom: bool,
    pub color_marks: bool,
    pub playtest: bool,
    /// «Прокатов на карте» в своей игре.
    pub rentals: i32,
    /// Свои клавиши.
    pub keys: Keymap,
    /// Код языка. Пусто — не выбирали.
    pub language: String,
    /// Сколько строк страницы «Что нового» игрок уже видел. Пусто — ни разу её не открывал. У версии на Godot такой нет.
    pub news: Option<i64>,
    /// Ноль — зум не меняли.
    pub zoom: f64,

    pub fish: i64,
    /// Кошельки рукотворных карт (`Game.fish_account`).
    pub maps: BTreeMap<String, i64>,
    /// Расписки за рыбок: сколько уже выдала каждая касса каждого мира ([`Purse::paid`]). Сюда же
    /// ложатся секретики домиков, которые котик нашёл.
    pub paid: BTreeMap<String, i64>,
    /// Уровни навыков, упакованные `Skills.pack`.
    pub skills: i64,
    /// Купленные варианты вида, «часть:индекс».
    pub owned: Vec<String>,
    /// Пройденные главы кампании.
    pub campaign_done: Vec<String>,
    /// Лучший результат главы, от 0 до 3 звёзд.
    pub stars: Vec<(String, u8)>,
    /// Третий ящик котолёта: с ним котик прилетит в «Снег».
    pub cargo: Cargo,
    pub jump_best: u16,
    /// До какого дня котик дожил в лучшей игре с одной жизнью. Ноль — ещё не играл.
    pub one_life_best: i64,
    /// Найденные цвета луча, бит `1 << маска`.
    pub colors_seen: i64,
    /// Книга рецептов: края, где котик сварил зелье по секретному рецепту.
    pub book: Lands,
    /// Птичий альбом: края, чьей птицей котик уже был.
    pub album: Lands,
    /// Свои перфокарты заводного котика и решённые задачки: они одни на все миры.
    pub cards: Vec<Card>,
    pub solved: Solved,
    /// Свои схемы из тетради, тоже одни на все миры.
    pub schemes: Vec<Scheme>,
    /// Чем закрывались смены ярмарки в последних мирах.
    pub shifts: FirstRuns,
    /// Своя роща: имена, которые лапа из озера спела в своём мире (`story/grove`). Её видно и из миров на сервере.
    pub grove: Song,
    /// Роща из своего мира. Рощу друга, у которого котик был в гостях, помним, только пока своей нет.
    pub grove_home: bool,
    /// Штампы миров на серверах и звёздочки за помощь их соседям.
    pub passport: Passport,
    /// Своя сказка для театра: она одна на все миры, и на сервере её тоже можно рассказать.
    pub tale: OwnTale,
    /// Видел ли игрок картинки о том, кто стучит. У версии на Godot их нет.
    pub knows_knocker: bool,
    /// Какие письма Первой семёрки он сложил: в них можно войти из меню.
    pub letters: Letters,
    /// До какого снимка альбома игрок досмотрел «В прошлый раз». У версии на Godot альбома нет.
    pub lately: u32,
    /// Прожил ли он все семь писем и видел ли, где его ждёт Первая семёрка.
    pub met_seven: bool,
}

/// Сложенные письма Первой семёрки, по всем мирам игрока.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Letters {
    /// Из каких краёв.
    pub lands: Lands,
    /// Сид дома, где сложили последнее: от него вся семёрка, и её имена в каждом доме свои.
    pub home: i64,
}

impl Letters {
    /// Их числа для профиля: по биту на край и сид дома.
    pub const KEYS: [&'static str; 2] = ["letters", "letters_home"];
}

impl Profile {
    /// Что вышито в Ателье.
    pub fn sewn(&self) -> Sewn {
        Sewn {
            chest: self.chest,
            hat: self.hat,
            crew: self.crew_patch,
            light: self.light_threads,
            shine: self.shiny_threads,
        }
    }

    /// Слово, которое хор у озера в последний раз повторил на все миры: с ним котик приходит в гости. Чужая роща, пока своей
    /// нет, не в счёт.
    pub fn word(&self) -> Option<Name> {
        self.grove.said.word.filter(|_| self.grove_home)
    }

    /// Адрес друга — первым в списке последних.
    pub fn remember_ip(&mut self, address: String) {
        self.recent_ips.retain(|old| *old != address);
        self.recent_ips.insert(0, address);
        self.recent_ips.truncate(RECENT_IPS_MAX);
    }

    /// Пройдена ли эта глава.
    pub fn has_passed(&self, chapter: Chapter) -> bool {
        self.campaign_done.iter().any(|id| id == chapter.id())
    }

    /// Глава, до которой дошло дело. `None` — пройдены все.
    pub fn next_chapter(&self) -> Option<Chapter> {
        let mut chapters = Chapter::ALL.into_iter();
        chapters.find(|&next| next.is_open(&self.campaign_done) && !self.has_passed(next))
    }

    /// Лучший результат каждой главы.
    pub fn laurels(&self) -> [u8; Chapter::ALL.len()] {
        Chapter::ALL.map(|chapter| {
            let mut known = self.stars.iter().filter(|(id, _)| id == chapter.id());
            known.next().map_or(0, |&(_, stars)| stars)
        })
    }

    /// Глава пройдена. Результат хуже прежнего ничего не меняет.
    pub fn pass(&mut self, chapter: Chapter, stars: u8) {
        if !self.has_passed(chapter) {
            self.campaign_done.push(chapter.id().into());
        }
        self.shine(chapter.id(), stars);
    }

    /// Добавить главы, пройденные в другой версии игры.
    pub fn add_chapters(&mut self, other: &Self) {
        self.campaign_done.extend_from_slice(&other.campaign_done);
        self.campaign_done = unique(core::mem::take(&mut self.campaign_done));
        for (id, stars) in &other.stars {
            self.shine(id, *stars);
        }
    }

    fn shine(&mut self, id: &str, stars: u8) {
        match self.stars.iter_mut().find(|(known, _)| known == id) {
            Some((_, best)) => *best = stars.max(*best),
            None => self.stars.push((id.into(), stars)),
        }
    }

    /// Файл мог оборваться посреди записи. Тогда игра сначала пробует соседний
    /// `profile.cfg.tmp`, а без него берёт из испорченного файла поля до места обрыва.
    pub fn read(config: &ConfigFile) -> Self {
        let int = |section, key| match config.get(section, key) {
            Some(Variant::Int(value)) => Some(*value),
            _ => None,
        };
        let flag = |section, key, default| match config.get(section, key) {
            Some(Variant::Bool(value)) => *value,
            _ => default,
        };
        let number = |section, key| match config.get(section, key) {
            Some(value @ (Variant::Int(_) | Variant::Float(_))) => value.as_float(),
            _ => None,
        };
        let text = |section, key| match config.get(section, key) {
            Some(Variant::String(text)) => Some(text.as_str()),
            _ => None,
        };

        let look = int("profile", "look").map_or(DEFAULT_LOOK, |value| value as u16);
        let cats = config.get("profile", "cats").and_then(Variant::as_int);
        let mut recent_ips = strings(config.get("net", "recent_ips"));
        recent_ips.truncate(RECENT_IPS_MAX);
        let mut solved = Solved::default();
        for task in Task::ALL {
            if config.get("cat_tasks", task.key()).is_some_and(is_true) {
                solved.insert(task);
            }
        }
        let cards = config.get("clockwork", "cards").and_then(Variant::as_array);
        let cards = cards.unwrap_or(&[]).iter().filter_map(Card::read);
        let schemes = config.get("schemes", "mine").and_then(Variant::as_array);
        // Схема, которую друг прислал копией для игры в одиночку, остаётся в версии на Godot.
        let own = |scheme: &&Variant| scheme.get("offline_copy").is_none();
        let schemes = schemes.unwrap_or(&[]).iter().filter(own);
        let stars = config
            .get("campaign", "stars")
            .and_then(Variant::as_dictionary);
        let players = |section, key| {
            let list = config.get(section, key).and_then(Variant::as_dictionary);
            let list = list.map_or(&[][..], |list| &list.0).iter();
            let known = list.filter_map(|(uid, nick)| match (uid, nick) {
                // Не слушать можно и соседа мира, а его номер и должен быть меньше нуля.
                (&Variant::Int(uid), Variant::String(nick)) if Charter::is_ear(uid) => {
                    Some((uid, nick.clone()))
                }
                (Variant::Int(uid), Variant::String(nick)) => Some((plain_uid(*uid), nick.clone())),
                _ => None,
            });
            known.collect::<BTreeMap<_, _>>()
        };
        let lands = |section| {
            let known = |land: &Biome| config.get(section, land.id()).is_some_and(is_true);
            Biome::ALL.into_iter().filter(known).collect::<Lands>()
        };
        Self {
            uid: plain_uid(int("profile", "uid").unwrap_or(0)),
            secret: int("profile", "secret").unwrap_or(0),
            nick: text("profile", "nick").map(|nick| nick.trim_matches(|c| c <= ' ').to_owned()),
            look: if cats.unwrap_or(0) != 0 {
                look
            } else {
                into_cat(look)
            },
            chest: text("atelier", "chest").and_then(dna::patch),
            crew_patch: {
                let state = crate::atelier::Atelier::read(config);
                state.crew_cells(state.crew(config)).copied()
            },
            hat: text("atelier", "hat").and_then(dna::hat_patch),
            light_threads: int("atelier", "light").unwrap_or(0) as u8,
            shiny_threads: int("atelier", "shine").unwrap_or(0) as u8 & 31,
            recent_ips,
            port: int("net", "port")
                .and_then(|port| u16::try_from(port).ok())
                .filter(|&port| port > 0)
                .unwrap_or(DEFAULT_PORT),
            knows_rules: flag("net", "rules_seen", false),
            chat: text("access", "chat")
                .and_then(Mode::from_key)
                .unwrap_or(Mode::Text),
            muted: players("chat", "muted"),
            drawings: flag("access", "patterns", true),
            hidden: players("access", "hidden"),

            less_glitch: flag("access", "less_glitch", false),
            aloud: flag("access", "aloud", false),
            vibration: flag("access", "vibration", true),
            music: flag("access", "music", true),
            ui_scale: number("access", "ui_scale").unwrap_or(0.0).max(0.0),
            hotbar: match int("access", "hotbar") {
                Some(1..8) => 6,
                Some(8..) => 10,
                _ => 0,
            },
            sound: int("access", "sound").unwrap_or(3).clamp(0, 3) as u8,
            fatigue: flag("access", "fatigue", true),
            auto_step: flag("access", "auto_step", true),
            wheel_zoom: flag("access", "wheel_zoom", false),
            color_marks: flag("access", "color_marks", false),
            playtest: flag("access", "playtest", false),
            rentals: int("world", "rentals")
                .and_then(|n| i32::try_from(n).ok())
                .filter(|n| RENTALS_CHOICES.contains(n))
                .unwrap_or(RENTALS_MAX),
            keys: Keymap::read(config.get("access", "keys")),
            language: text("ui", "language")
                .unwrap_or("")
                .chars()
                .take(8)
                .collect(),
            news: int("ui", "news"),
            zoom: number("view", "zoom").unwrap_or(0.0),

            fish: int("wallet", "fish").unwrap_or(0).max(0),
            maps: config
                .values
                .iter()
                .filter_map(|(section, key, value)| match value {
                    Variant::Int(total) if section == "wallet" && key.starts_with("map_") => {
                        Some((key.clone(), (*total).max(0)))
                    }
                    _ => None,
                })
                .collect(),
            paid: config
                .values
                .iter()
                .filter_map(|(section, key, value)| match (&**section, value) {
                    ("paid", Variant::Int(total)) => Some((key.clone(), *total)),
                    ("secrets", value) if is_true(value) => Some((format!("secret_{key}"), 1)),
                    _ => None,
                })
                .collect(),
            skills: int("skills", "levels").unwrap_or(0),
            owned: unique(strings(config.get("shop", "owned"))),
            campaign_done: unique(strings(config.get("campaign", "done"))),
            stars: stars.map_or(Vec::new(), |stars| {
                let known = stars
                    .0
                    .iter()
                    .filter_map(|(chapter, best)| match (chapter, best) {
                        (Variant::String(chapter), Variant::Int(best)) => {
                            Some((chapter.clone(), (*best).clamp(0, 3) as u8))
                        }
                        _ => None,
                    });
                known.collect()
            }),
            cargo: Cargo::from_id(text("post_route", "cargo").unwrap_or("")),
            jump_best: int("play", "trampoline_best").unwrap_or(0).clamp(0, 999) as u16,
            one_life_best: int("play", "one_life_best").unwrap_or(0).max(0),
            colors_seen: int("play", "colors_seen").unwrap_or(0),
            book: lands("brews"),
            album: lands("birds"),
            cards: cards.take(MINE).collect(),
            solved,
            schemes: schemes
                .filter_map(Scheme::read)
                .take(scheme::mine::MINE)
                .collect(),
            shifts: FirstRuns::read(config.get("fair", "first"), config.get("fair", "recent")),
            grove: Song::read(config.get("story", "grove"), false),
            grove_home: config
                .get("story", "grove")
                .is_some_and(|grove| grove.flag("home", false)),
            passport: Passport::read(config),
            tale: OwnTale::numbered(int("story", "tale").unwrap_or(0)),
            knows_knocker: flag("story", "knocker", false),
            letters: Letters {
                lands: Lands(int("story", Letters::KEYS[0]).unwrap_or(0) as u8),
                home: int("story", Letters::KEYS[1]).unwrap_or(0),
            },
            met_seven: flag("story", "seven", false),
            lately: int("story", "lately")
                .unwrap_or(0)
                .clamp(0, u32::MAX.into()) as u32,
        }
    }
}

/// `bool(value)`: любое число, кроме нуля, — да.
fn is_true(value: &Variant) -> bool {
    value.as_float().is_some_and(|value| value != 0.0)
}

/// До котиков герой ходил в скафандре. Он получает кошачью голову, остальное остаётся.
fn into_cat(look: u16) -> u16 {
    match look {
        0 => DEFAULT_LOOK,
        _ if (look >> 4) & 15 >= 4 => look,
        _ => (look & !0x00f0) | 0x0040,
    }
}

/// Список строк игра принимает в обоих видах — `PackedStringArray` и обычный массив.
fn strings(value: Option<&Variant>) -> Vec<String> {
    match value {
        Some(Variant::PackedStringArray(items)) => items.clone(),
        Some(Variant::Array(items)) => {
            let known = items.iter().filter_map(|item| match item {
                Variant::String(text) => Some(text.clone()),
                _ => None,
            });
            known.collect()
        }
        _ => Vec::new(),
    }
}

fn unique(items: Vec<String>) -> Vec<String> {
    let mut out: Vec<String> = Vec::new();
    for item in items {
        if !out.contains(&item) {
            out.push(item);
        }
    }
    out
}
