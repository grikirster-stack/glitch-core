//! Сосед мира (docs/adr/0009-living-universe.md): котик с ником, который живёт в мире сервера, чинит его и строит новое.
//! Здесь его устав — раздел `keeper` файла мира: как соседа зовут, каков он собой, что держит и что говорит. Чем он
//! занят, решает мир ([`crate::world::Keeper`]).

use crate::{
    atelier::guides::{self, cells_of_guide},
    cat::Look,
    catalog::{Item, Names, Tile},
    dna::Patch,
    godot::Variant,
    hash,
    inventory::Stack,
    state::State,
    worldgen::{
        town::{self, aside, cut, exact, stacks, whole, Build},
        Area, Cell,
    },
};
use alloc::{string::String, vec::Vec};

/// На место этих слов в его фразе встают имя того, к кому он обращается, и название того, что он строит.
pub(crate) const NICK: &str = "{nick}";
pub(crate) const THING: &str = "{thing}";
/// Пределы файла мира (`WorldPack.KEEPER_*`): букв в имени и во фразе, фраз на случай, областей и клеток в них, нашивок,
/// блоков для своих построек.
pub(crate) const NAME: usize = 24;
pub(crate) const LETTERS: usize = 90;
pub(crate) const PHRASES: usize = 6;
/// Строчек в рассказе о том, как он отозвался на стук.
pub(crate) const TALE: usize = 4;
pub(crate) const AREAS: usize = 8;
pub(crate) const AREA_CELLS: i32 = 4000;
pub(crate) const PATCHES: usize = 12;
pub(crate) const PALETTE: usize = 10;
pub(crate) const STOCK: usize = 22;
pub(crate) const SITES: usize = 6;
/// Букв о том, каков он, минут отдыха между своими постройками и сколько клеток в площадке: ширина и высота.
pub(crate) const PROMPT: usize = 600;
pub(crate) const REST: (f64, f64) = (2.0, 240.0);
pub(crate) const SITE: [(i32, i32); 2] = [(6, 24), (4, 16)];
pub(crate) const USUAL_SITE: (i32, i32) = (16, 10);
/// Площадки одного мира стоят не ближе стольких столбцов друг к другу.
pub(crate) const SITE_GAP: i32 = 2;
/// Строк в билете порта: список должен помещаться на доске.
pub(crate) const TICKET: usize = 6;

/// Так он вспоминает, как отозвался, если файл мира об этом молчит. Первую строчку он показывает лапой: «тук, тук, ту-у-ук», а
/// под последнюю мир поёт своё имя.
pub const USUAL_TALE: [&str; 3] = [
    "Однажды вечером тут постучали из-под земли: тук, тук, ту-у-ук!",
    "Все гадали, кто это. А я взял и постучал в ответ.",
    "И дал этому миру имя. Теперь он поёт его каждый вечер!",
];

/// Случай, на который у соседа есть слова. Порядок — как у `WorldPack.KEEPER_CASES`.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub enum Case {
    Hello,
    Fix,
    Tidy,
    Done,
    Wait,
    Patch,
    New,
    Fuel,
    Idea,
    Dig,
    Mine,
    Sow,
    Farm,
}

impl Case {
    pub const ALL: [Self; 13] = [
        Self::Hello,
        Self::Fix,
        Self::Tidy,
        Self::Done,
        Self::Wait,
        Self::Patch,
        Self::New,
        Self::Fuel,
        Self::Idea,
        Self::Dig,
        Self::Mine,
        Self::Sow,
        Self::Farm,
    ];

    /// Как случай зовут в файле мира.
    pub(crate) const fn key(self) -> &'static str {
        match self {
            Self::Hello => "hello",
            Self::Fix => "fix",
            Self::Tidy => "tidy",
            Self::Done => "done",
            Self::Wait => "wait",
            Self::Patch => "patch",
            Self::New => "new",
            Self::Fuel => "fuel",
            Self::Idea => "idea",
            Self::Dig => "dig",
            Self::Mine => "mine",
            Self::Sow => "sow",
            Self::Farm => "farm",
        }
    }

    /// Что он говорит, если файл мира об этом молчит (`KeeperRules.DEFAULT_PHRASES`).
    pub const fn usual(self) -> [&'static str; 2] {
        match self {
            Self::Hello => [
                "Привет, {nick}! Я тут живу.",
                "Заходи. Сломаешь что-нибудь — не беда, починю.",
            ],
            Self::Fix => ["Опять разобрали. Чиню.", "Сейчас верну, как было."],
            Self::Tidy => [
                "А это тут откуда? Уберу в сундук.",
                "Лишнее сложу в свой сундук — заберёшь, если твоё.",
            ],
            Self::Done => ["Вот, как новое.", "Порядок."],
            Self::Wait => [
                "Блоков не хватает, а таких мне самому не добыть.",
                "Положишь блоков в мой сундук — починю.",
            ],
            Self::Patch => [
                "Смотри, {nick}, какую нашивку я вышил!",
                "Нашивка готова! Свою можно вышить в ателье — оно в главном меню.",
            ],
            Self::New => [
                "Придумал новую штуку: «{thing}». Сейчас соберу!",
                "{nick}, смотри — строю «{thing}».",
            ],
            Self::Fuel => [
                "Подкину уголька в огоньки: ночью без угля они гаснут.",
                "Огоньку нужен уголь — несу.",
            ],
            Self::Idea => [
                "Придумал кое-что новое. Сейчас соберу!",
                "{nick}, смотри, что я придумал! Строю.",
            ],
            Self::Dig => [
                "Блоки кончились. Схожу добуду сам.",
                "Нужны блоки — пойду копать.",
            ],
            Self::Mine => [
                "В старой шахте такой породы больше нет. Копаю новую рядом.",
                "В шахте пусто — открываю соседнюю.",
            ],
            Self::Sow => [
                "Посею гель там, где копал: в нём снова прорастёт порода.",
                "Пустая шахта зарастает гелем — будет камень на потом.",
            ],
            Self::Farm => [
                "Хозяина той фермы давно нет, она теперь общая. Возьму блоки из её сундука.",
                "В ничьем сундуке есть то, что мне нужно. Схожу заберу.",
            ],
        }
    }

    /// Через сколько секунд об этом снова можно написать в чат. `None` — такое он говорит только облачком. С кем и как
    /// часто здороваться, решает не это.
    pub(crate) const fn pause(self) -> Option<f64> {
        Some(match self {
            Self::Hello | Self::Done => return None,
            Self::New | Self::Idea | Self::Mine => 60.0,
            Self::Fix => 240.0,
            Self::Wait | Self::Dig | Self::Farm => 300.0,
            Self::Tidy => 360.0,
            Self::Patch | Self::Fuel | Self::Sow => 600.0,
        })
    }
}

/// Устав соседа.
#[derive(Clone, Debug, PartialEq, State)]
pub struct Charter {
    pub name: String,
    pub look: Look,
    /// Где его табличка: точная клетка или на сколько клеток правее лагеря.
    pub(crate) at: Option<Cell>,
    pub(crate) x: Option<i32>,
    /// Какие постройки он держит. Пусто — все.
    keeps: Vec<String>,
    /// А эти соберёт сам, одну за другой: следующую — через столько смен после прошлой.
    pub(crate) library: Vec<String>,
    pub(crate) library_days: i64,
    /// Области, которые он держит такими, какими застал.
    pub(crate) areas: Vec<Area>,
    /// Сколько блоков он ставит за секунду и сколько уносит за раз.
    pub(crate) pace: f64,
    pub(crate) carry: u32,
    /// Запас, с которым он начинает. Номер вырос — сундук получит запас ещё раз.
    pub(crate) stock: Vec<Stack>,
    pub(crate) kit: i64,
    pub(crate) port: Option<Port>,
    /// Из чего он строит своё.
    pub(crate) palette: Vec<Tile>,
    /// Рисунки, которые он вышивает себе на грудке.
    pub(crate) patches: Vec<Patch>,
    pub(crate) yards: Yards,
    /// Каков он и что любит строить. В игре этого текста нет: его читает служба, которая придумывает ему постройки.
    pub prompt: String,
    phrases: Vec<(Case, Vec<String>)>,
    /// Как он отозвался на стук и дал миру имя, по строчкам. В Godot он об этом молчит.
    tale: Vec<String>,
}

/// Площадки под то, что он придумает сам.
#[derive(Clone, Debug, PartialEq, State)]
pub(crate) struct Yards {
    /// Столбцы от середины мира. Пусто — поляну у таблички он ищет сам.
    pub columns: Vec<i32>,
    /// Сколько площадок у него всего. Ноль — своего он не строит.
    pub count: i64,
    pub size: (i32, i32),
    /// Сколько секунд он отдыхает между своими постройками.
    pub rest: f64,
}

/// Порт котолётов: где он и где его доска.
#[derive(Clone, Debug, PartialEq, State)]
pub(crate) struct Port {
    pub at: Option<Cell>,
    pub x: Option<i32>,
    pub board: Option<Cell>,
    /// Билет на рейс к соседям. Пустой — даром, `None` — хозяин порта его не назвал.
    pub ticket: Option<Vec<(Item, u32)>>,
}

/// Билет порта. Одна вещь названа дважды — считаем вместе. `None` — такого предмета нет.
fn ticket(port: &Variant, names: Names) -> Option<Option<Vec<(Item, u32)>>> {
    if port.get("ticket").and_then(Variant::as_array).is_none() {
        return Some(None);
    }
    let mut lines: Vec<(Item, u32)> = Vec::new();
    for stack in stacks(port.list("ticket"), TICKET, names)? {
        match lines.iter_mut().find(|(item, _)| *item == stack.item) {
            Some((_, count)) => *count += stack.count,
            None => lines.push((stack.item, stack.count)),
        }
    }
    Some(Some(lines))
}

/// Число файла в этих пределах.
fn number(saved: &Variant, key: &str, usual: f64, (least, most): (f64, f64)) -> f64 {
    saved.float(key, usual).clamp(least, most)
}

/// Окрас, голова, одёжка и что за спиной.
pub(crate) fn look(saved: &Variant) -> Look {
    let parts: Vec<i64> = saved
        .list("look")
        .iter()
        .filter_map(Variant::as_int)
        .collect();
    let [coat, head, wear, back] = match parts[..] {
        [coat, head, wear, back] => [
            coat.clamp(0, 15),
            head.clamp(4, 7),
            wear.clamp(0, 4),
            back.clamp(0, 3),
        ],
        _ => [0, 4, 2, 0],
    };
    Look((coat | head << 4 | wear << 8 | back << 12) as u16)
}

/// Нашивка: схема ателье по имени или свой рисунок рядами. `None` — так её не вышить.
fn patch(saved: &Variant) -> Option<Patch> {
    if let Some(name) = saved.as_str() {
        let name = name.trim().to_lowercase();
        let guide = guides::CHEST.iter().find(|guide| guide.name == name)?;
        return guide.cells().try_into().ok();
    }
    let rows = saved.as_array()?.iter().map(Variant::as_str);
    let rows: Vec<String> = rows
        .map(|row| row.map(str::to_lowercase))
        .collect::<Option<_>>()?;
    let is_thread = |thread: char| thread == '.' || matches!(thread, '1'..='9' | 'a'..='f');
    let fits = |row: &String| row.chars().count() == 8 && row.chars().all(is_thread);
    if rows.len() != 7 || !rows.iter().all(fits) {
        return None;
    }
    let rows: Vec<&str> = rows.iter().map(String::as_str).collect();
    Some(cells_of_guide(&rows)).filter(|cells| cells.iter().any(|&thread| thread != 0))
}

/// Нашивки по порядку. Файл их не назвал — все схемы ателье, а с какой начать, решает имя.
fn patches(saved: &Variant, name: &str) -> Vec<Patch> {
    if saved.get("patches").is_some() {
        let own = saved.list("patches").iter().filter_map(patch);
        return own.take(PATCHES).collect();
    }
    let guides = guides::CHEST.map(|guide| guide.cells());
    let first = hash::text(name) as usize % guides.len();
    let turned = guides[first..].iter().chain(&guides[..first]);
    turned
        .filter_map(|cells| Patch::try_from(&cells[..]).ok())
        .collect()
}

/// Места своих построек: файл назвал их сам или только сказал, сколько выбрать. `None` — площадки стоят вплотную, их
/// слишком много или названо и то и другое (`WorldPack._parse_head`).
fn yards(saved: &Variant) -> Option<Yards> {
    let size = match saved.list("site") {
        [wide, tall] => [wide, tall].map(|side| side.as_float().unwrap_or(0.0) as i32),
        _ => USUAL_SITE.into(),
    };
    let [wide, tall] = [0, 1].map(|i| size[i].clamp(SITE[i].0, SITE[i].1));
    let mut columns: Vec<i32> = Vec::new();
    for column in saved.list("sites").iter().take(SITES) {
        let column = column.as_float()?.clamp(-300.0, 300.0) as i32;
        let is_near = |&other: &i32| (other - column).abs() < wide + SITE_GAP;
        if columns.iter().any(is_near) {
            return None;
        }
        columns.push(column);
    }
    let count = match saved.get("auto_sites") {
        Some(_) if saved.get("sites").is_some() => return None,
        Some(count) => {
            let count = count.as_float()?;
            let is_whole = count == f64::from(count as i32);
            let whole = is_whole.then_some(count as i64)?;
            Some(whole).filter(|count| (1..=SITES as i64).contains(count))?
        }
        None => columns.len() as i64,
    };
    Some(Yards {
        columns,
        count,
        size: (wide, tall),
        rest: number(saved, "rest", 10.0, REST) * 60.0,
    })
}

fn areas(saved: &Variant) -> Vec<Area> {
    let area = |saved: &Variant| {
        let sides = saved.list("rect").iter().map(Variant::as_int);
        let sides: Vec<i64> = sides.collect::<Option<_>>()?;
        let [x, y, w, h] = sides[..] else {
            return None;
        };
        let fits = (0..i64::from(i32::MAX)).contains(&x)
            && (0..i64::from(i32::MAX)).contains(&y)
            && (1..=AREA_CELLS.into()).contains(&w)
            && (1..=AREA_CELLS.into()).contains(&h);
        fits.then_some(Area {
            x: x as i32,
            y: y as i32,
            w: w as i32,
            h: h as i32,
        })
    };
    let mut cells = 0;
    let areas = saved.list("areas").iter().filter_map(area).take(AREAS);
    areas
        .take_while(|area| {
            cells += area.w * area.h;
            cells <= AREA_CELLS
        })
        .collect()
}

fn phrases(saved: &Variant) -> Vec<(Case, Vec<String>)> {
    let Some(own) = saved.get("phrases") else {
        return Vec::new();
    };
    let lines = |case: Case| {
        let lines = own.list(case.key()).iter().filter_map(Variant::as_str);
        let lines = lines.map(|line| cut(line, LETTERS));
        let lines: Vec<String> = lines
            .filter(|line| !line.is_empty())
            .take(PHRASES)
            .collect();
        (!lines.is_empty()).then_some((case, lines))
    };
    Case::ALL.into_iter().filter_map(lines).collect()
}

fn tale(saved: &Variant) -> Vec<String> {
    let lines = saved.list("tale").iter().filter_map(Variant::as_str);
    let lines = lines.map(|line| cut(line, LETTERS));
    lines.filter(|line| !line.is_empty()).take(TALE).collect()
}

impl Charter {
    /// `None` — он держит постройку, которой в файле нет, или запас назван не так.
    pub(crate) fn read(saved: &Variant, builds: &[Build], names: Names) -> Option<Self> {
        let own = |key| -> Option<Vec<String>> {
            let mut known: Vec<String> = Vec::new();
            for name in saved.list(key) {
                let name = cut(name.as_str()?, town::NAME);
                builds.iter().find(|build| build.name == name)?;
                if !known.contains(&name) {
                    known.push(name);
                }
            }
            Some(known)
        };
        let port = saved
            .get("port")
            .filter(|port| port.as_dictionary().is_some());
        let port = match port {
            Some(port) => Some(Port {
                at: exact(port, "at"),
                x: aside(port),
                board: exact(port, "board"),
                ticket: ticket(port, names)?,
            }),
            None => None,
        };
        let (mut keeps, library) = (own("keeps")?, own("library")?);
        if !keeps.is_empty() {
            let later = library.iter().filter(|name| !keeps.contains(name));
            let later: Vec<String> = later.cloned().collect();
            keeps.extend(later);
        }
        let name = cut(saved.text("name", ""), NAME);
        // Файл не назвал, из чего строить своё, — из того же, из чего его постройки.
        let own: Vec<Tile> = if saved.get("palette").is_some() {
            let keys = saved.list("palette").iter().filter_map(Variant::as_str);
            keys.filter_map(|key| names.tile(key)).collect()
        } else {
            let is_kept = |build: &&Build| keeps.is_empty() || keeps.contains(&build.name);
            let builds = builds.iter().filter(is_kept);
            builds.flat_map(|build| build.blocks.clone()).collect()
        };
        let mut palette: Vec<Tile> = Vec::new();
        for tile in own {
            let is_block = tile != Tile::AIR && !tile.is_liquid();
            if is_block && !palette.contains(&tile) && palette.len() < PALETTE {
                palette.push(tile);
            }
        }
        let yards = yards(saved)?;
        if yards.count > 0 && palette.is_empty() {
            return None;
        }
        Some(Self {
            look: look(saved),
            at: exact(saved, "at"),
            x: aside(saved),
            keeps,
            library,
            library_days: whole(saved, "library_days", 3, (1, 30)).into(),
            areas: areas(saved),
            pace: number(saved, "pace", 1.0, (0.25, 4.0)),
            carry: number(saved, "carry", 8.0, (1.0, 24.0)) as u32,
            stock: stacks(saved.list("stock"), STOCK, names)?,
            kit: whole(saved, "kit", 0, (0, 99)).into(),
            port,
            palette,
            patches: patches(saved, &name),
            yards,
            prompt: cut(saved.text("prompt", ""), PROMPT),
            phrases: phrases(saved),
            tale: tale(saved),
            name,
        })
    }

    /// Под каким номером его помнит «Не слушать»: у котиков номера больше нуля, а у него — из имени и меньше.
    pub fn ear(&self) -> i64 {
        -1 - i64::from(hash::text(&self.name))
    }

    /// Номер соседа мира ([`Charter::ear`]), а не котика.
    pub(crate) fn is_ear(uid: i64) -> bool {
        (-1 - i64::from(u32::MAX)..0).contains(&uid)
    }

    /// Держит ли он эту постройку.
    pub(crate) fn holds(&self, name: &str) -> bool {
        self.keeps.is_empty() || self.keeps.iter().any(|kept| kept == name)
    }

    /// Строит ли он то, что придумал сам: есть где и из чего.
    pub fn invents(&self) -> bool {
        self.yards.count > 0
    }

    /// Что он говорит в этом случае: словами файла мира, а нет их — обычными.
    pub fn phrases(&self, case: Case) -> Vec<&str> {
        let own = self.phrases.iter().find(|(known, _)| *known == case);
        match own {
            Some((_, lines)) => lines.iter().map(String::as_str).collect(),
            None => case.usual().to_vec(),
        }
    }

    /// Как он отозвался на стук: словами файла мира, а нет их — обычными.
    pub fn tale(&self) -> Vec<&str> {
        if self.tale.is_empty() {
            USUAL_TALE.to_vec()
        } else {
            self.tale.iter().map(String::as_str).collect()
        }
    }

    pub fn phrase(&self, case: Case, number: usize) -> &str {
        let lines = self.phrases(case);
        lines[number % lines.len()]
    }
}

/// Есть ли во фразе место для имени.
pub(crate) fn is_named(phrase: &str) -> bool {
    phrase.contains(NICK)
}

/// Фраза с именем того, к кому он обращается, и с названием постройки (`KeeperRules.fill`). Обращаться не к кому — имя
/// уходит вместе с запятой: «Привет, {nick}! Заходи» → «Привет! Заходи». Названия нет — «новую штуку», её словами языка
/// игрока даёт `unnamed`.
pub fn fill(phrase: &str, nick: &str, thing: &str, unnamed: &str) -> String {
    let mut words = String::from(phrase);
    if words.contains(THING) {
        words = if thing.is_empty() {
            let quoted = alloc::format!("«{THING}»");
            words.replace(&quoted, unnamed).replace(THING, unnamed)
        } else {
            words.replace(THING, thing)
        };
    }
    if !words.contains(NICK) {
        return words;
    } else if !nick.is_empty() {
        return words.replace(NICK, nick);
    }
    for cut in [", {nick}", "{nick}, ", " {nick}", "{nick} ", NICK] {
        words = words.replace(cut, "");
    }
    crate::words::capital(words.trim())
}
