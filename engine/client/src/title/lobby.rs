//! «Играть вместе»: миры друзей рядом, вход по коду и дорога в чужой мир.
mod entry;
mod worlds_list;

use super::{
    centered, company::badge, land_name, page, panel, primary, shade, waiting::Awaited,
    wide_button as button, Rect, BORDER, GOLD, LIGHT, MINT, RULES, TEXT,
};
use crate::{render::Canvas, text, tr::Lang, Action};
use entry::Entry;
use mur_glitch_core::{
    chat::clean,
    world::{GameWorld, Guest, Input},
};
use mur_glitch_net::{
    spell, Answer, End, Found, Lookup, Next, Place, Probe, Refusal, Search, Status, Udp, Visit,
    Wire,
};
use std::{
    net::SocketAddr,
    path::{Path, PathBuf},
};
pub(super) use worlds_list::Worlds;
pub(crate) use worlds_list::{our_worlds, postcard, remember as remember_worlds, POSTCARD};

/// Миров на странице. Дома столько разом и не откроют.
const ROWS: usize = 4;
/// Букв в названии мира.
const TITLE: usize = 48;
/// Через столько шагов рассказываем, почему рядом может быть никого не видно.
const LONELY: u32 = 8 * 60;
/// Столько шагов ждём адрес по имени.
const PATIENCE: u32 = 10 * 60;
const GO: Rect = (60, 312, 180, 34);
const BACK: Rect = (450, 312, 130, 34);
/// «Взрослым» — между «Понятно» и «Назад» на странице правил.
const ADULTS: Rect = (252, 312, 186, 34);
/// Полоска дороги в чужой мир. Над ней просыпается котик.
const BAR: Rect = (170, 206, 300, 16);
/// Где на странице правил их строки: ниже — кнопки.
const RULES_TOP: i32 = 76;
const RULES_BOTTOM: i32 = 304;

/// Что нажали.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub(crate) enum Spot {
    World(usize),
    OurWorlds,
    ServerAddress,
    Card(usize),
    Earlier,
    Later,
    Refresh,
    /// Открыть друзьям свой мир.
    Host,
    /// Набрать код.
    Code,
    /// Пусть свой мир ждёт друзей и без хозяина.
    Hearth,
    /// Перечитать правила и согласиться с ними.
    Rules,
    Agree,
    /// Что игра по сети делает и чего не делает — для взрослых (ADR-014, слой 8).
    Adults,
    Back,
    /// Знак кода или адреса.
    Sign(char),
    Erase,
    Paste,
    /// От кода к адресу и обратно.
    Switch,
    Go,
}

/// О чём страница просит игру: у неё нет ни профиля, ни миров.
#[derive(Debug, PartialEq)]
pub(crate) enum Plea {
    Close,
    /// Запомнить, что правила прочитаны.
    Agree,
    /// Открыть «Взрослым».
    Adults,
    Host,
    /// Показать «Дверь друзьям».
    Hearth,
    /// Постучаться сюда с этим ключом.
    Knock(Place, u32),
    /// Дать то, что игрок скопировал.
    Paste,
}

/// Дорога в мир друга.
pub(super) enum Road {
    /// Узнаём адрес по имени. Прошло столько шагов.
    Asking(Lookup, Guest, u32),
    Checking(Probe, Guest),
    /// Свой сервер просыпается: спрашиваем, пока он не отзовётся.
    Raising(Raising),
    Knocking(Visit),
    /// Играли только что, но мир сломался: хозяин шлёт его заново.
    Returning(Visit),
}

/// Сервер за своей открытой дверью.
pub(super) struct Raising {
    at: SocketAddr,
    /// Как он зовётся. Порт мог занять и другой сервер, который взрослый поднял сам.
    title: String,
    me: Guest,
    probe: Option<Probe>,
    steps: u32,
}

/// Кто отозвался.
enum Heard {
    Ours,
    /// Другой версии. Как зовётся, по его ответу не узнать.
    Older,
    Stranger,
}

/// Столько шагов ждём, пока он поднимет мир, и столько — ответа на один вопрос.
const RAISED: u32 = 90 * 60;
const ASKED: u32 = 30;

impl Raising {
    /// Прошёл шаг. `None` — все ещё молчат.
    fn step(&mut self) -> Option<Heard> {
        if self.steps.is_multiple_of(ASKED) {
            let wire = Udp::anywhere().ok();
            self.probe = wire.map(|wire| Probe::new(Box::new(wire), Place::At(self.at)));
        }
        self.steps += 1;
        let probe = self.probe.as_mut()?;
        probe.step();
        let Answer::Here(found) = probe.answer() else {
            return None;
        };
        let title = found.about.as_ref().map(|about| &about.title);
        Some(match title.filter(|_| found.is_same) {
            None => Heard::Older,
            Some(title) if *title == self.title => Heard::Ours,
            Some(_) => Heard::Stranger,
        })
    }
}

#[derive(Default)]
pub(crate) struct Lobby {
    search: Option<Search>,
    folder: Option<PathBuf>,
    worlds: Option<Worlds>,
    /// Сколько шагов никого рядом не видно.
    lonely: u32,
    /// Пока правил не прочли, на экране только они. Потом их открывают кнопкой.
    pub knows_rules: bool,
    reads_rules: bool,
    /// У какого друга играли в прошлый раз.
    recent: Option<String>,
    /// Код или адрес, который набирают.
    typed: Option<Entry>,
    road: Option<Road>,
    focus: usize,
    told: String,
    remainder: u32,
    /// Мир не пустил: версии разные. Меню заберёт это и спросит, не вышла ли новая игра.
    pub is_misfit: bool,
    /// Умеет ли эта игра держать мир без окна.
    pub has_hearth: bool,
    /// Сколько котиков сейчас играет в наших мирах.
    pub crowd: u32,
    /// Идём в свой мир за открытой дверью, и просили ли уже его сервер уступить место новому.
    pub is_home: bool,
    is_replaced: bool,
    /// Меню заберёт и это: сервер другой версии пора сменить.
    pub wants_heir: bool,
    /// Тайна профиля: с ней стучимся, чтобы хозяин мира узнал своего котика.
    pub secret: u64,
    /// Паспорт котика: где он уже был, видно на карточках «Наших миров».
    pub pass: worlds_list::Pass,
}

/// Сервер услышал игру другой версии и уже спрашивает, не вышла ли новая (engine/server/src/renew.rs).
const OTHER_BUILD: &str = "Версии разные: обнови игру, а сервер обновится сам";

/// Почему в мир не попали или больше в нём не играем.
fn why(end: End) -> &'static str {
    match end {
        End::Closed => "Мир закрылся. Твои вещи подождут тебя там",
        End::Silent => "Мир не отвечает",
        // Связь есть, дело не в ней: мир котика не помнит или его номер ему не подходит.
        End::Refused(Refusal::Gone) => "Мир ответил, но не впустил. Постучись ещё раз",
        End::Refused(Refusal::Build) => "У друга другая версия игры. Обновите обе",
        End::Refused(Refusal::Full) => "В этом мире все места заняты",
        End::Refused(Refusal::Same) => "Этот котик уже там играет. Подожди десять секунд",
        End::Refused(Refusal::Barred) => {
            "Вход в этот мир для тебя пока закрыт — так решили взрослые, которые его держат"
        }
        End::Refused(Refusal::Stranger) => {
            "Этот котик уже приходил сюда с другого устройства. Играй с него или перенеси профиль"
        }
    }
}

/// Почему туда не пустили котика, который [прилетел из дома](super::visits). `None` — сказать нечего: мир молчит или полон.
pub(crate) fn refusal(end: End) -> Option<&'static str> {
    match end {
        End::Refused(Refusal::Build) => Some(OTHER_BUILD),
        End::Refused(Refusal::Same | Refusal::Barred | Refusal::Stranger) => Some(why(end)),
        _ => None,
    }
}

/// Мир для списка: название, край и кто играет. Название придумал кто угодно, а читает ребёнок: его не
/// переводим, остальное — на языке игрока. «Мир котика Катя» игра назвала сама, и тут переводим всё, кроме имени.
fn words(found: &Found, lang: Lang) -> (String, String) {
    let Some(about) = &found.about else {
        return (
            found.at.ip().to_string(),
            lang.text("другая версия игры").into(),
        );
    };
    let (land, day) = (land_name(lang, about.biome), about.day.to_string());
    let place = lang.fill("{land}, день {day}", &[("land", &land), ("day", &day)]);
    // У сервера хозяина нет.
    let host = match about.host.as_str() {
        "" => lang.text("Сервер"),
        host => host,
    };
    let who = match about.seats {
        0 => lang.fill("{host} · вход закрыт", &[("host", host)]),
        seats => {
            let (players, seats) = (about.players.to_string(), seats.to_string());
            let slots = [("host", host), ("players", &players), ("seats", &seats)];
            lang.fill("{host} · {players} из {seats}", &slots)
        }
    };
    let title = clean(&about.title, TITLE).text;
    (shown_title(&title, lang), format!("{place} · {who}"))
}

/// Как показать название мира: «Мир котика Катя» игра придумала сама, поэтому и переводит.
pub(crate) fn shown_title(title: &str, lang: Lang) -> String {
    match title.strip_prefix("Мир котика ") {
        Some(nick) => lang.fill("Мир котика {nick}", &[("nick", nick)]),
        None => title.into(),
    }
}

/// Строка посередине. Крупная, если влезает: с телефона мелкую не прочесть.
fn tell(c: &mut Canvas<'_>, y: i32, words: &str, ink: u32) {
    let size = if text::width(words, 2) < 636 { 2 } else { 1 };
    centered(c, 320, y, size, words, ink);
}

impl Lobby {
    /// Открыть страницу и искать миры. С `end` — рассказать, чем кончилась прошлая игра.
    pub fn open(end: Option<End>, recent: Option<String>, folder: &Path) -> Self {
        let wire = Udp::anywhere().ok();
        let told = match (end, &wire) {
            (Some(end), _) => why(end),
            (None, None) => "Сети нет. Проверь Wi-Fi",
            (None, Some(_)) => "",
        };
        Self {
            search: wire.map(|wire| Search::new(Box::new(wire))),
            recent,
            folder: Some(folder.to_owned()),
            told: told.into(),
            is_misfit: matches!(end, Some(End::Refused(Refusal::Build))),
            ..Self::default()
        }
    }

    /// Сказать здесь, чем кончилась прошлая игра, если связь ни при чём.
    pub fn say(&mut self, words: &str) {
        self.told = words.into();
    }

    fn shows_rules(&self) -> bool {
        !self.knows_rules || self.reads_rules
    }

    /// Сколько знаков кода или адреса набрали. `None` — сейчас не набирают.
    pub fn typed(&self) -> Option<usize> {
        let entry = self.typed.as_ref().filter(|_| self.road.is_none());
        entry.map(|entry| entry.text.len())
    }

    pub fn is_typing(&self) -> bool {
        self.typed().is_some()
    }

    fn found(&self) -> Vec<&Found> {
        let found = self.search.as_ref().map(Search::found).unwrap_or_default();
        found.into_iter().take(ROWS).collect()
    }

    /// Все кнопки страницы и их места.
    fn spots(&self) -> Vec<(Spot, Rect, &'static str)> {
        if self.road.is_some() && self.knows_rules {
            return vec![(Spot::Back, (255, 250, 130, 34), "Отмена")];
        }
        if self.shows_rules() {
            return vec![
                (Spot::Agree, GO, "Понятно"),
                (Spot::Adults, ADULTS, "Взрослым"),
                (Spot::Back, BACK, "Назад"),
            ];
        }
        if let Some(entry) = &self.typed {
            let mut spots = entry.spots();
            if self.worlds.is_some() {
                spots.retain(|(spot, ..)| *spot != Spot::Switch);
            }
            spots.push((Spot::Go, GO, "Войти"));
            spots.push((Spot::Back, BACK, "Назад"));
            return spots;
        }
        if let Some(worlds) = &self.worlds {
            let mut spots: Vec<_> = worlds
                .range()
                .enumerate()
                .map(|(row, i)| (Spot::Card(i), (38, 66 + row as i32 * 55, 564, 52), ""))
                .collect();
            spots.push((Spot::ServerAddress, (16, 15, 145, 28), "По адресу"));
            if worlds.page > 0 {
                spots.push((Spot::Earlier, (38, 312, 116, 34), "Ранее"));
            }
            if worlds.page + 1 < worlds.pages() {
                spots.push((Spot::Later, (160, 312, 116, 34), "Дальше"));
            }
            spots.push((Spot::Refresh, (283, 312, 167, 34), "Обновить"));
            spots.push((Spot::Back, (458, 312, 144, 34), "Назад"));
            return spots;
        }
        let rows = (0..self.found().len()).map(|i| {
            let row = (60, 82 + i as i32 * 52, 520, 46);
            (Spot::World(i), row, "")
        });
        rows.chain([
            (Spot::Host, GO, "Позвать к себе"),
            (Spot::Code, (250, 312, 190, 34), "Войти по коду"),
            (Spot::Back, BACK, "Назад"),
            (Spot::Rules, (500, 16, 80, 26), "Правила"),
            (Spot::OurWorlds, (17, 15, 151, 28), "Наши миры"),
        ])
        // Сюда же ложится строка о том, почему не вышло: она важнее.
        .chain((self.has_hearth && self.told.is_empty()).then_some((
            Spot::Hearth,
            (60, 287, 520, 21),
            "Дверь друзьям: мир ждёт и без тебя",
        )))
        .collect()
    }

    pub fn hit(&self, x: i32, y: i32) -> Option<Spot> {
        let mut spots = self.spots().into_iter();
        let hit = spots.find(|&(_, (left, top, wide, tall), _)| {
            (left..left + wide).contains(&x) && (top..top + tall).contains(&y)
        });
        hit.map(|(spot, ..)| spot)
    }

    /// Кнопка, на которой стоит рамка.
    fn focused(&self) -> Spot {
        let spots = self.spots();
        spots[self.focus.min(spots.len() - 1)].0
    }

    /// Ближайшая кнопка в эту сторону.
    fn beside(&self, (right, down): (i32, i32)) -> usize {
        let spots = self.spots();
        let middle = |i: usize| {
            let (x, y, wide, tall) = spots[i].1;
            (x + wide / 2, y + tall / 2)
        };
        let from = middle(self.focus.min(spots.len() - 1));
        let gaps = (0..spots.len()).filter_map(|i| {
            let (x, y) = (middle(i).0 - from.0, middle(i).1 - from.1);
            let along = x * right + y * down;
            let aside = (x * down + y * right).abs();
            (along > 0).then_some((along + 2 * aside, i))
        });
        gaps.min().map_or(self.focus, |(_, i)| i)
    }

    pub fn key(&mut self, action: Action) -> Option<Plea> {
        let way = match action {
            Action::Close => return self.press(Spot::Back),
            Action::Take => return self.press(Spot::Erase),
            Action::Enter | Action::Jump | Action::Use => return self.press(self.focused()),
            Action::Left => (-1, 0),
            Action::Right => (1, 0),
            Action::Up => (0, -1),
            Action::Down | Action::Save => (0, 1),
            _ => return None,
        };
        self.focus = self.beside(way);
        None
    }

    pub fn type_char(&mut self, letter: char) -> Option<Plea> {
        /// Так система передаёт Ctrl+V.
        const CTRL_V: char = '\u{16}';
        self.press(match letter {
            '\r' => Spot::Go,
            '\u{8}' => Spot::Erase,
            CTRL_V => Spot::Paste,
            letter => Spot::Sign(letter),
        })
    }

    /// Вот что игрок скопировал. Код или адрес найдётся и посреди письма.
    pub fn paste(&mut self, text: &str) {
        if !self.is_typing() {
            return;
        }
        self.told.clear();
        let entry = if self.worlds.is_some() {
            let direct = text.trim();
            let words = worlds_list::server_address(direct)
                .map(|_| direct.to_owned())
                .or_else(|| Place::find(text));
            words.map(|text| Entry {
                text,
                is_address: true,
                server: true,
            })
        } else {
            Entry::find(text)
        };
        if let Some(entry) = entry {
            self.typed = Some(entry);
            let mut spots = self.spots().into_iter();
            self.focus = spots.position(|(spot, ..)| spot == Spot::Go).unwrap_or(0);
        } else {
            self.told = if self.worlds.is_some() {
                "Проверь адрес сервера"
            } else {
                "Кода тут нет. Скопируй сообщение друга целиком"
            }
            .into();
        }
    }

    pub fn press(&mut self, spot: Spot) -> Option<Plea> {
        self.told.clear();
        match spot {
            // С другой версией не войти, но постучаться стоит: сервер узнает, что игры обновились, и обновится сам.
            Spot::World(i) => {
                let at = self.found().get(i).map(|found| found.at)?;
                return Some(Plea::Knock(Place::At(at), 0));
            }
            Spot::OurWorlds | Spot::Refresh => {
                if self.shows_rules() || self.road.is_some() || self.typed.is_some() {
                    return None;
                }
                let page = self.worlds.as_ref().map_or(0, |worlds| worlds.page);
                if spot == Spot::Refresh && !self.worlds.as_ref()?.can_refresh() {
                    self.told = "Ещё спрашиваю миры".into();
                    return None;
                }
                let found = self.search.as_ref().map(Search::found).unwrap_or_default();
                let mut worlds = Worlds::open(self.folder.as_deref(), found);
                worlds.page = page.min(worlds.pages() - 1);
                self.worlds = Some(worlds);
                self.focus = 0;
            }
            Spot::ServerAddress => {
                self.worlds.as_ref()?;
                self.typed = Some(Entry::server());
                self.focus = 0;
            }
            Spot::Card(i) => {
                let place = self.worlds.as_mut()?.choose(i)?;
                return Some(Plea::Knock(place, 0));
            }
            Spot::Earlier | Spot::Later => {
                let worlds = self.worlds.as_mut()?;
                worlds.page = if spot == Spot::Earlier {
                    worlds.page.saturating_sub(1)
                } else {
                    (worlds.page + 1).min(worlds.pages() - 1)
                };
                self.focus = 0;
            }
            Spot::Host => return Some(Plea::Host),
            Spot::Hearth => return Some(Plea::Hearth),
            Spot::Rules => (self.reads_rules, self.focus) = (true, 0),
            Spot::Adults => return Some(Plea::Adults),
            Spot::Agree => {
                (self.knows_rules, self.reads_rules, self.focus) = (true, false, 0);
                return Some(Plea::Agree);
            }
            Spot::Code => (self.typed, self.focus) = (Some(Entry::code()), 0),
            Spot::Switch => {
                let to_code = self.typed.as_ref()?.is_address;
                self.typed = Some(if to_code {
                    Entry::code()
                } else {
                    Entry::address(self.recent.as_ref())
                });
            }
            Spot::Paste => return self.typed.is_some().then_some(Plea::Paste),
            Spot::Sign(sign) => {
                if let Err(wrong) = self.typed.as_mut()?.push(sign) {
                    self.told = wrong;
                }
            }
            Spot::Erase => {
                self.typed.as_mut()?.text.pop();
            }
            Spot::Go => {
                let entry = self.typed.as_ref()?;
                if self.worlds.is_some() {
                    if let Some(place) = worlds_list::server_address(&entry.text) {
                        return Some(Plea::Knock(place, 0));
                    }
                    self.told = "Проверь адрес сервера".into();
                    return None;
                }
                if let Some((place, key)) = entry.road() {
                    return Some(Plea::Knock(place, key));
                }
                self.told = if entry.is_address {
                    "Адрес — это четыре числа, например 192.168.1.5"
                } else {
                    "Код — это двенадцать знаков без ошибок. Проверь их"
                }
                .into();
            }
            Spot::Back => {
                self.focus = 0;
                let read = std::mem::take(&mut self.reads_rules);
                // Пока правил не прочли, дорога ещё не началась.
                let is_going = self.road.take().is_some() && self.knows_rules;
                if !read && !is_going && self.typed.take().is_none() && self.worlds.take().is_none()
                {
                    return Some(Plea::Close);
                }
            }
        }
        None
    }

    /// Войти в свой мир за открытой дверью: сервер там мог ещё и не проснуться.
    pub fn go_home(&mut self, at: SocketAddr, title: &str, me: Guest) {
        (self.is_home, self.focus) = (true, 0);
        self.road = Some(Road::Raising(Raising {
            at,
            title: title.into(),
            me,
            probe: None,
            steps: 0,
        }));
    }

    /// Постучаться к другу. Если известно только имя, сначала узнаем адрес.
    pub fn knock(&mut self, place: Place, key: u32, me: Guest) {
        self.focus = 0;
        if self.worlds.is_some() && self.typed.is_some() {
            match Udp::anywhere() {
                Ok(wire) => self.road = Some(Road::Checking(Probe::new(Box::new(wire), place), me)),
                Err(_) => self.stop("Сети нет"),
            }
            return;
        }
        match place {
            Place::At(at) => match Udp::anywhere() {
                Ok(wire) => self.knock_over(Box::new(wire), at, key, me),
                Err(_) => self.stop("Сети нет. Проверь Wi-Fi"),
            },
            Place::Name(name, port) => {
                self.road = Some(Road::Asking(Lookup::new(name, port), me, 0));
            }
        }
    }

    pub fn knock_over(&mut self, wire: Box<dyn Wire>, at: SocketAddr, key: u32, me: Guest) {
        let visit = Visit::new(wire, at, me).with_key(key);
        self.road = Some(Road::Knocking(visit.with_secret(self.secret)));
    }

    /// Мир сломался, а связь с ним цела: ждём его заново.
    pub fn wait(&mut self, visit: Visit, is_home: bool) {
        (self.road, self.is_home) = (Some(Road::Returning(visit)), is_home);
    }

    /// Сервер ли по этому адресу: у него, в отличие от мира друга, хозяина нет.
    fn is_server(&self, at: SocketAddr) -> bool {
        let has_no_host = |found: &&Found| {
            let about = found.about.as_ref();
            found.at == at && about.is_some_and(|about| about.host.is_empty())
        };
        self.worlds.is_some() || self.found().iter().any(has_no_host)
    }

    /// Дальше дороги нет.
    pub fn stop(&mut self, why: &str) {
        (self.road, self.told) = (None, why.into());
    }

    /// Прошло столько миллисекунд. В ответе мир друга, если он уже пришёл. `true` — играли в нём только что.
    pub fn advance(&mut self, ms: u32) -> Option<(GameWorld, Visit, bool)> {
        self.remainder += ms.min(250) * 60;
        while self.remainder >= 1000 {
            self.remainder -= 1000;
            match &mut self.road {
                None => {
                    self.search.iter_mut().for_each(Search::step);
                    if let Some(worlds) = &mut self.worlds {
                        worlds.step(self.search.as_ref());
                    }
                    self.lonely = match self.found()[..] {
                        [] => self.lonely + 1,
                        _ => 0,
                    };
                }
                Some(Road::Asking(lookup, me, steps)) => {
                    *steps += 1;
                    match lookup.answer() {
                        Some(Some(at)) => {
                            let me = me.clone();
                            self.knock(Place::At(at), 0, me);
                        }
                        None if *steps < PATIENCE => {}
                        _ => self.stop("Такой адрес не нашёлся. Проверь его и интернет"),
                    }
                }
                // Правила читают раньше, чем входят.
                Some(Road::Raising(_)) if !self.knows_rules => {}
                Some(Road::Raising(raising)) => match raising.step() {
                    Some(Heard::Stranger) => {
                        self.stop("На этом компьютере уже работает другой сервер");
                    }
                    Some(Heard::Ours) => {
                        let (at, me) = (raising.at, raising.me.clone());
                        match Udp::anywhere() {
                            Ok(wire) => self.knock_over(Box::new(wire), at, 0, me),
                            Err(_) => self.stop("Сети нет"),
                        }
                    }
                    Some(Heard::Older) if !self.is_replaced => {
                        (self.is_replaced, self.wants_heir) = (true, true);
                    }
                    _ if raising.steps > RAISED => {
                        self.stop(if self.is_replaced {
                            "Сервер другой версии. Перезапусти игру"
                        } else {
                            "Сервер не проснулся. Попробуй ещё раз"
                        });
                    }
                    _ => {}
                },
                Some(Road::Checking(probe, me)) => {
                    probe.step();
                    match Worlds::checked(probe.answer()) {
                        Ok(None) => {}
                        Err(why) => self.stop(&why),
                        Ok(Some(at)) => match Udp::anywhere() {
                            Ok(wire) => {
                                let me = me.clone();
                                self.knock_over(Box::new(wire), at, 0, me);
                            }
                            Err(_) => self.stop("Сети нет"),
                        },
                    }
                }
                Some(Road::Knocking(visit) | Road::Returning(visit)) => {
                    visit.step(Input::default(), Vec::new());
                    if let Some(Next::World(bytes)) = visit.due() {
                        let world = GameWorld::from_snapshot(&bytes);
                        let (visit, is_back) = match self.road.take()? {
                            Road::Knocking(visit) => (visit, false),
                            Road::Returning(visit) => (visit, true),
                            _ => return None,
                        };
                        self.told = why(End::Silent).into();
                        return Some((world?, visit, is_back));
                    }
                    let at = visit.host();
                    if let Status::Over(end) = visit.status() {
                        self.is_misfit = matches!(end, End::Refused(Refusal::Build));
                        let by_code = self.typed.as_ref().is_some_and(|entry| !entry.is_address);
                        self.stop(match end {
                            End::Silent if by_code => {
                                "Мир не отвечает. Если его закрывали, нужен новый код"
                            }
                            End::Refused(Refusal::Build) if self.is_server(at) => OTHER_BUILD,
                            end => why(end),
                        });
                    }
                }
            }
        }
        None
    }

    /// Что запомнить, чтобы войти сюда снова. Код не нужен: он живёт, пока открыт мир.
    pub fn place(&self, host: SocketAddr) -> Option<String> {
        if self.is_home {
            return None;
        }
        match &self.typed {
            Some(entry) if entry.server => Some(spell(host)),
            Some(entry) => entry.is_address.then(|| entry.text.clone()),
            None => Some(spell(host)),
        }
    }

    /// Мир, в который входим: сколько его уже пришло.
    pub fn awaited(&self, lang: Lang) -> Option<Awaited> {
        let road = self.road.as_ref().filter(|_| !self.shows_rules())?;
        let mut slow = None;
        let (done, words) = match road {
            Road::Checking(..) => (0., lang.text("Спрашиваю…").into()),
            Road::Asking(..) => (0., lang.text("Ищем адрес…").into()),
            Road::Raising(raising) => {
                if raising.steps > 10 * 60 {
                    slow = Some("Сервер просыпается. Большой мир поднимается не сразу.");
                }
                (0., lang.text("Открываем дверь…").into())
            }
            Road::Knocking(visit) | Road::Returning(visit) => match visit.status() {
                Status::Loading(done) => {
                    slow = Some("Связь слабая — ждём, мир придёт.");
                    let share = format!("{:.0}", done * 100.);
                    let words = match road {
                        Road::Returning(_) => "Мир споткнулся и поднимается: {share} %",
                        _ => "Мир в пути: {share} %",
                    };
                    (done, lang.fill(words, &[("share", &share)]))
                }
                _ if self.is_home => (0., lang.text("Открываем дверь…").into()),
                _ => (0., lang.text("Стучимся к другу…").into()),
            },
        };
        Some(Awaited {
            bar: BAR,
            done,
            words,
            slow,
        })
    }

    pub fn draw(&self, c: &mut Canvas<'_>, steered: bool, pointed: Option<Spot>, held: bool) {
        let (size, title) = if self.shows_rules() {
            (2, "Прежде чем играть по сети")
        } else if self.worlds.is_some() {
            (3, "Наши миры")
        } else {
            (3, "Играть вместе")
        };
        let lang = c.lang;
        page(c, lang.text(title), size);
        let chosen = if steered {
            Some(self.focused())
        } else {
            pointed
        };
        let found = self.found();
        if self.shows_rules() {
            // Перевод бывает длиннее: тогда правила мелким шрифтом, но целиком и над кнопками.
            let rules = RULES.map(|rule| lang.text(rule));
            let tall = |big: i32, letters: usize| -> i32 {
                let rows = rules
                    .iter()
                    .map(|rule| text::wrap(rule, letters).len() as i32);
                rows.map(|count| count * (7 * big + 4) + 12).sum()
            };
            let (big, letters) = if RULES_TOP + tall(2, 43) <= RULES_BOTTOM {
                (2, 43)
            } else {
                (1, 86)
            };
            let mut y = RULES_TOP;
            for (i, rule) in rules.into_iter().enumerate() {
                let ink = if i + 1 < RULES.len() { TEXT } else { LIGHT };
                for row in text::wrap(rule, letters) {
                    c.label(60, y, big, &row, ink);
                    y += 7 * big + 4;
                }
                y += 12;
            }
        } else if self.road.is_some() {
            // Полоску, котика и слова под ними рисует ожидание.
        } else if let Some(entry) = &self.typed {
            entry.draw(c, &self.told);
        } else if let Some(worlds) = &self.worlds {
            if worlds.pages() > 1 {
                let page = format!("{} / {}", worlds.page + 1, worlds.pages());
                c.label(543, 32, 1, &page, LIGHT);
            }
            let (line, mark) = worlds.passport_line(&self.pass);
            let line = lang.shown(&line);
            tell(c, 47, &line, GOLD);
            let left = 320 - text::width(&line, 1) / 2 - 10;
            if let Some(mark) = mark.filter(|_| left > 8) {
                mark.draw(c, (left, 50));
            }
        } else if found.is_empty() {
            const WAITING: [&str; 6] = [
                "Ищем миры рядом. Нужна одна сеть Wi-Fi на всех.",
                "",
                "Друг открывает свой мир, нажимает паузу",
                "и «Позвать друзей» — и мир появится здесь.",
                "",
                "А если друг в другом доме, войди к нему по коду.",
            ];
            const NOBODY: [&str; 6] = [
                "Рядом никого не видно. Проверьте вместе с другом:",
                "- мир открыт: в паузе у него есть «Друзья»",
                "- Wi-Fi у всех один и тот же, не гостевой",
                "- брандмауэр Windows пускает игру в сеть",
                "",
                "А если друг в другом доме, войди к нему по коду.",
            ];
            let is_lonely = self.lonely > LONELY;
            let hint = if is_lonely { NOBODY } else { WAITING };
            for (i, line) in (0..).zip(hint.map(|line| lang.text(line))) {
                let y = 104 + i * 22;
                if line.starts_with('-') {
                    // Длинный перевод — мельче, но целиком.
                    let size = if text::width(line, 2) <= 572 { 2 } else { 1 };
                    c.label(64, y, size, line, TEXT);
                } else {
                    tell(c, y, line, LIGHT);
                }
            }
        } else {
            c.label(60, 66, 1, lang.text("Миры рядом"), MINT);
        }
        for (spot, rect, key) in self.spots() {
            let label = lang.text(key);
            let on = chosen == Some(spot);
            let (x, y, wide, tall) = rect;
            match spot {
                Spot::Card(i) => {
                    if let Some(worlds) = &self.worlds {
                        worlds.draw_card(i, c, rect, &self.pass, on, held);
                    }
                }
                Spot::World(i) => {
                    let (title, about) = words(found[i], lang);
                    panel(c, rect, if on { MINT } else { BORDER }, shade(on, held));
                    let ink = if found[i].is_same { TEXT } else { BORDER };
                    c.label(x + 12, y + 8, 2, &text::cut(&title, 40), ink);
                    c.label(x + 12, y + 30, 1, &text::cut(&about, 82), LIGHT);
                }
                Spot::Sign(sign) => {
                    panel(c, rect, if on { MINT } else { BORDER }, shade(on, held));
                    let sign = sign.to_string();
                    centered(c, x + wide / 2, y + (tall - 21) / 2, 3, &sign, TEXT);
                }
                // Код верный или адрес сервера разобран: дальше жмут сюда, и заливка не пропадает под пальцем.
                Spot::Go if self.typed.as_ref().is_some_and(Entry::is_ready) => {
                    button(c, rect, label, true, primary(on, held));
                }
                _ => button(c, rect, label, on, shade(on, held)),
            }
            if spot == Spot::OurWorlds {
                badge(c, rect, self.crowd);
            }
        }
        if self.typed.is_none() {
            let tip = self
                .worlds
                .as_ref()
                .filter(|_| self.told.is_empty() && self.road.is_none());
            let (words, color) = tip.map_or_else(
                || (lang.shown(&self.told).into_owned(), GOLD),
                |worlds| (worlds.note(lang), LIGHT),
            );
            tell(c, 291, &text::cut(&words, 98), color);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::title::languages::{russian, LANGUAGES};
    use mur_glitch_net::Invite;

    fn at(address: &str) -> Place {
        Place::At(address.parse().unwrap())
    }

    /// Строку про дверь видно, только где её можно открыть, и строку о том, почему не вышло, она не закрывает.
    #[test]
    fn the_door_is_offered_where_it_can_be_opened() {
        let mut lobby = Lobby {
            knows_rules: true,
            ..Lobby::default()
        };
        let offers = |lobby: &Lobby| lobby.spots().iter().any(|(spot, ..)| *spot == Spot::Hearth);
        assert!(!offers(&lobby));
        lobby.has_hearth = true;
        assert!(offers(&lobby));
        assert_eq!(lobby.press(Spot::Hearth), Some(Plea::Hearth));
        lobby.say("Мир не отвечает");
        assert!(!offers(&lobby));
        for code in LANGUAGES {
            let words = Lang::from_code(code).text("Дверь друзьям: мир ждёт и без тебя");
            assert!(
                !russian(words) && text::width(words, 2) <= 514,
                "{code}: {words}"
            );
        }
    }

    /// Мир в списке: название придумал хозяин, его не трогаем; край, день, хозяин сервера и места — на
    /// языке игрока.
    #[test]
    fn a_world_in_the_list_keeps_its_name_and_speaks_the_rest() {
        use mur_glitch_core::terrain::Biome;
        use mur_glitch_net::About;
        let mut found = Found {
            at: "192.168.1.5:7777".parse().unwrap(),
            is_same: true,
            about: Some(About {
                id: 4,
                title: "Своя поляна".into(),
                host: String::new(),
                biome: Biome::Forest,
                day: 12,
                players: 1,
                seats: 4,
                news: Default::default(),
            }),
        };
        let (title, about) = words(&found, Lang::default());
        assert_eq!(title, "Своя поляна");
        assert!(
            about.contains("день 12") && about.contains("Сервер · 1 из 4"),
            "{about}"
        );
        for code in LANGUAGES {
            let lang = Lang::from_code(code);
            for seats in [4, 0] {
                found.about.as_mut().unwrap().seats = seats;
                let (title, about) = words(&found, lang);
                assert_eq!(title, "Своя поляна", "{code}");
                assert!(!russian(&about), "{code}: {about}");
                assert!(about.contains("12"), "{code}: {about}");
            }
            let stranger = Found {
                about: None,
                ..found.clone()
            };
            let (address, about) = words(&stranger, lang);
            assert_eq!(address, "192.168.1.5");
            assert!(!russian(&about), "{code}: {about}");
        }
        // Мир без названия игра зовёт по хозяину.
        found.about.as_mut().unwrap().title = "Мир котика Катя".into();
        let title = |code| words(&found, Lang::from_code(code)).0;
        assert_eq!(title("ru"), "Мир котика Катя");
        assert_eq!(title("en"), "Катя's world");
        assert_eq!(title("tr"), "Катя adlı kedinin dünyası");
    }

    /// Каждая страница «Играть вместе» на языке игрока: ждём миры, рядом никого, код, адрес сервера и
    /// все причины, почему в мир не попали.
    #[test]
    fn every_page_speaks_every_language() {
        let ready = || Lobby {
            knows_rules: true,
            ..Lobby::default()
        };
        let mut pages = vec![
            ready(),
            Lobby {
                lonely: LONELY + 1,
                ..ready()
            },
        ];
        for spot in [Spot::Code, Spot::ServerAddress] {
            let mut lobby = ready();
            lobby.press(spot);
            pages.push(lobby);
        }
        let mut wrong = ready();
        wrong.press(Spot::Code);
        let _ = wrong.press(Spot::Sign('7'));
        wrong.press(Spot::Go);
        pages.push(wrong);
        let ends = [
            End::Closed,
            End::Silent,
            End::Refused(Refusal::Gone),
            End::Refused(Refusal::Build),
            End::Refused(Refusal::Full),
            End::Refused(Refusal::Same),
            End::Refused(Refusal::Barred),
            End::Refused(Refusal::Stranger),
        ];
        pages.extend(
            ends.map(why)
                .into_iter()
                .chain([OTHER_BUILD])
                .map(|words| Lobby {
                    told: words.into(),
                    ..ready()
                }),
        );
        for code in LANGUAGES {
            for (i, lobby) in pages.iter().enumerate() {
                let mut pixels = vec![0u32; 640 * 360];
                let mut canvas = Canvas::new(&mut pixels, (640, 360));
                canvas.lang = Lang::from_code(code);
                let drawn = text::shown(|| lobby.draw(&mut canvas, false, None, false));
                let left: Vec<_> = drawn.into_iter().filter(|words| russian(words)).collect();
                assert!(left.is_empty(), "{code}, страница {i}: {left:?}");
            }
        }
    }

    /// Что написано под полоской, пока входим в чужой мир.
    #[test]
    fn the_road_to_a_world_speaks_every_language() {
        let wire = || Box::new(Udp::anywhere().unwrap());
        let me = crate::scene::Trip::new("lobby-road", crate::Device::Keys)
            .app
            .me();
        let here = "127.0.0.1:9".parse().unwrap();
        let roads = [
            Road::Checking(
                mur_glitch_net::Probe::new(wire(), Place::At(here)),
                me.clone(),
            ),
            Road::Knocking(Visit::new(wire(), here, me)),
        ];
        for road in roads {
            let lobby = Lobby {
                knows_rules: true,
                road: Some(road),
                ..Lobby::default()
            };
            for code in LANGUAGES {
                let words = lobby.awaited(Lang::from_code(code)).unwrap().words;
                assert!(!russian(&words), "{code}: {words}");
            }
        }
        for code in LANGUAGES {
            let lang = Lang::from_code(code);
            for words in [
                "Ищем адрес…",
                "Мир в пути: {share} %",
                "Мир споткнулся и поднимается: {share} %",
                "Связь слабая — ждём, мир придёт.",
            ] {
                let words = lang.text(words);
                assert!(!russian(words), "{code}: {words}");
                assert!(text::width(words, 2) <= 636, "{code}: {words}");
            }
        }
        // Правила закрывают собой всё, и дорогу тоже.
        assert!(Lobby::default().awaited(Lang::default()).is_none());
    }

    #[test]
    fn a_code_is_pressed_pasted_and_steered() {
        let mut lobby = Lobby {
            knows_rules: true,
            ..Lobby::default()
        };
        let invite = Invite {
            ip: [93, 184, 216, 34].into(),
            port: 24664,
            key: 4321,
        };
        let plea = || Some(Plea::Knock(Place::At(invite.address()), 4321));
        assert_eq!(lobby.press(Spot::Code), None);
        for sign in invite.code().chars() {
            assert_eq!(lobby.press(Spot::Sign(sign)), None);
        }
        assert_eq!(lobby.press(Spot::Go), plea());
        lobby.press(Spot::Erase);
        assert_eq!(lobby.press(Spot::Go), None);
        assert!(lobby.told.starts_with("Код"));
        // Вместе с письмом друга. Рамка сразу встаёт на «Войти».
        assert_eq!(lobby.type_char('\u{16}'), Some(Plea::Paste));
        lobby.paste("привет");
        assert!(lobby.told.starts_with("Кода тут нет"));
        lobby.paste(&format!("Заходи! Код: {}.", Invite::spell(&invite.code())));
        assert_eq!(lobby.told, "");
        assert_eq!(lobby.key(Action::Enter), plea());
        // Геймпадом: рамка на «2», вправо «3», вниз «W».
        lobby.press(Spot::Back);
        lobby.press(Spot::Code);
        for action in [
            Action::Enter,
            Action::Right,
            Action::Enter,
            Action::Down,
            Action::Enter,
            Action::Take,
        ] {
            assert_eq!(lobby.key(action), None);
        }
        assert_eq!(lobby.typed.as_ref().unwrap().text, "23");
        assert_eq!(lobby.place(invite.address()), None);
    }

    #[test]
    fn an_address_is_typed_with_fingers_keys_and_arrows() {
        let mut lobby = Lobby {
            knows_rules: true,
            recent: Some("192.168.1.5".into()),
            ..Lobby::default()
        };
        lobby.press(Spot::Code);
        assert_eq!(lobby.press(Spot::Switch), None);
        let last = Some(Plea::Knock(at("192.168.1.5:24662"), 0));
        assert_eq!(lobby.press(Spot::Go), last);
        lobby.typed.as_mut().unwrap().text.clear();
        for letter in "10,0.0. 7".chars() {
            assert_eq!(lobby.type_char(letter), None);
        }
        // Стрелками: «1», вправо «2», вниз «5».
        for action in [Action::Enter, Action::Right, Action::Down, Action::Enter] {
            assert_eq!(lobby.key(action), None);
        }
        assert_eq!(lobby.typed.as_ref().unwrap().text, "10.0.0.715");
        assert_eq!(lobby.press(Spot::Go), None);
        assert!(lobby.told.starts_with("Адрес"));
        lobby.type_char('\u{8}');
        lobby.key(Action::Take);
        let plea = Some(Plea::Knock(at("10.0.0.7:24662"), 0));
        assert_eq!(lobby.type_char('\r'), plea);
        let host = "10.0.0.7:24662".parse().unwrap();
        assert_eq!(lobby.place(host).as_deref(), Some("10.0.0.7"));
        // «Назад» закрывает сначала адрес, потом страницу.
        assert_eq!(lobby.key(Action::Close), None);
        assert_eq!(lobby.place(host).as_deref(), Some("10.0.0.7"));
        assert_eq!(lobby.key(Action::Close), Some(Plea::Close));
    }

    #[test]
    fn the_page_gets_what_was_copied_and_waits_for_a_name() {
        let dir = std::env::temp_dir().join(format!("mur-lobby-{}", std::process::id()));
        let mut app = crate::App::game(&dir).unwrap().at_menu();
        let lobby = Lobby {
            knows_rules: true,
            typed: Some(Entry::code()),
            ..Lobby::default()
        };
        app.menu.as_mut().unwrap().lobby = Some(lobby);
        assert!(app.naming() && !app.asks_paste());
        app.type_name('\u{16}');
        assert!(app.asks_paste() && !app.asks_paste());
        app.paste("мой мир: localhost.:1");
        let lobby = |app: &crate::App| {
            let lobby = app.menu.as_ref().unwrap().lobby.as_ref().unwrap();
            (lobby.road.is_some(), lobby.told.clone())
        };
        assert!(lobby(&app).1.starts_with("Кода тут нет"));
        app.type_name('\r');
        assert!(lobby(&app).1.starts_with("Код") && app.naming());
        // Имя превращается в адрес, а там никто не живёт.
        app.menu.as_mut().unwrap().lobby.as_mut().unwrap().typed = Some(Entry {
            text: "localhost:1".into(),
            is_address: true,
            server: false,
        });
        app.type_name('\r');
        assert!(lobby(&app).0 && !app.naming());
        // Адрес ищет система, и на занятом компьютере не сразу. Часы меню на это время почти стоят.
        let asks = |app: &crate::App| {
            let lobby = app.menu.as_ref().unwrap().lobby.as_ref().unwrap();
            matches!(lobby.road, Some(Road::Asking(..)))
        };
        while asks(&app) {
            app.advance(1);
            std::thread::sleep(std::time::Duration::from_millis(5));
        }
        let mut pixels = vec![0; 640 * 360];
        for _ in 0..100 {
            app.advance(100);
            app.render(&mut pixels);
        }
        assert_eq!(lobby(&app), (false, why(End::Silent).into()));
        std::fs::remove_dir_all(dir).unwrap();
    }

    #[test]
    fn rules_come_first_and_can_be_read_again() {
        let mut lobby = Lobby::default();
        assert_eq!(lobby.key(Action::Close), Some(Plea::Close));
        assert_eq!(lobby.key(Action::Enter), Some(Plea::Agree));
        assert_eq!(lobby.press(Spot::Rules), None);
        assert!(lobby.shows_rules());
        assert_eq!(lobby.key(Action::Close), None);
        assert!(!lobby.shows_rules());
        assert_eq!(lobby.key(Action::Close), Some(Plea::Close));
    }

    #[test]
    fn every_button_is_hit_in_the_middle_and_fits_the_page() {
        let mut lobby = Lobby::default();
        for (knows, typed) in [
            (false, None),
            (true, None),
            (true, Some(Entry::code())),
            (true, Some(Entry::address(None))),
        ] {
            (lobby.knows_rules, lobby.typed) = (knows, typed);
            for (spot, (x, y, wide, tall), label) in lobby.spots() {
                assert_eq!(lobby.hit(x + wide / 2, y + tall / 2), Some(spot));
                assert!(x >= 0 && y >= 0 && x + wide <= 640 && y + tall <= 360);
                assert!(text::width(label, 1) < wide, "{label}");
            }
        }
    }
}
