//! Заброшенное хозяйство (`NetLapse.sweep`, docs/come-back.md). Мир на сервере помнит, когда каждого хозяина видели в нём
//! последний раз. Нет его дольше срока — его сундуки, копилки и рабочие места становятся общими: разобрать их и
//! построить своё может любой. Работники уходят ждать хозяина, червь возвращается к диким, а сам котик с рюкзаком
//! ждёт в файле мира, сколько понадобится.
//!
//! Срок — настоящие дни, и он идёт, пока мир спит. Проверяем его на рассвете, у двери и при запуске сервера. Пока сервер
//! был выключен, войти не мог никто, и это время в срок не идёт.

use super::{Owners, Padlock};
use crate::{
    catalog::{balance::FARM_LAPSE_DAYS, Item},
    drops::Heirs,
    godot::{Dictionary, Variant},
    state::State,
    terrain::{HEIGHT, WIDTH},
    world::{
        away::{news, News},
        building::is_fair_neighbor,
        index,
        mates::Warden,
        work::words::plural,
        GameWorld, Work,
    },
    worldgen::Cell,
};
use alloc::{
    collections::BTreeMap,
    format,
    string::{String, ToString},
    vec::Vec,
};
use core::{mem::take, ops::RangeInclusive};

const DAY: i64 = 86_400;
/// Какой срок, дней, может поставить сервер. Ноль — хозяйство ушедшего никогда не станет общим.
pub const FARM_TERM: RangeInclusive<i64> = 0..=3650;
/// Столько хозяев помнит мир. Лишними уходят самые давние из тех, у кого тут ничего не осталось.
const SEEN: usize = 512;
/// Столько клеток ничьих построек помнит мир.
const CELLS: usize = 512;
/// О сроке говорим, когда до него меньше стольких дней.
const SOON: i64 = 10;
/// Столько секунд сервер стоял — это простой, а не перезапуск.
const DOWN: i64 = 3600;
/// Букв в имени хозяина.
const NICK: usize = 16;
/// О стольких хозяйствах говорим вслух. Остальные — в хронике.
const TOLD: usize = 3;
/// Ничьи постройки ближе стольких клеток — одно хозяйство. Соседу мира рассказываем о стольких хозяйствах и о стольких
/// видах построек в каждом.
const YARD: i32 = 24;
const SPOTS: usize = 4;
const KINDS: usize = 4;

/// Хозяйство стало общим, пока хозяина не было. Вернётся — прочтёт об этом один раз.
#[derive(Clone, Copy, Debug, PartialEq, State)]
struct Freed {
    at: i64,
    /// Когда хозяина видели последний раз.
    seen: i64,
    /// Сколько построек и прудов стали ничьими.
    count: i64,
}

/// Сроки хозяев. Время везде — секунды Unix.
#[derive(Clone, Debug, State)]
pub(super) struct Lapse {
    /// Через сколько дней без хозяина. Ноль — никогда.
    days: i64,
    /// Когда котика с этим номером видели тут последний раз.
    seen: BTreeMap<i64, i64>,
    freed: BTreeMap<i64, Freed>,
    /// Где стоят постройки, которые стали ничьими: из этих сундуков берёт сосед мира.
    cells: Vec<Cell>,
    /// О ком ещё не сказали котикам: номер хозяина и имя.
    untold: Vec<(i64, String)>,
    /// Чьи хозяйства стали общими с прошлого вопроса сервера и сколько в них построек. Для его журнала.
    #[state(skip)]
    news: Vec<(String, i64)>,
}

impl Default for Lapse {
    fn default() -> Self {
        Self {
            days: FARM_LAPSE_DAYS.into(),
            seen: BTreeMap::new(),
            freed: BTreeMap::new(),
            cells: Vec::new(),
            untold: Vec::new(),
            news: Vec::new(),
        }
    }
}

/// Строки раздела `{номер профиля: что-то}`.
fn rows<'a>(saved: &'a Variant, key: &str) -> impl Iterator<Item = (i64, &'a Variant)> {
    let rows = saved.get(key).and_then(Variant::as_dictionary);
    let rows = rows.into_iter().flat_map(|rows| &rows.0);
    rows.filter_map(|(uid, value)| Some((uid.as_int().filter(|&uid| uid > 0)?, value)))
}

fn dictionary(rows: impl Iterator<Item = (i64, Variant)>) -> Option<Variant> {
    let rows: Vec<_> = rows.map(|(uid, value)| (uid.into(), value)).collect();
    (!rows.is_empty()).then(|| Variant::Dictionary(Dictionary(rows)))
}

impl Lapse {
    pub(super) fn read(saved: &Variant) -> Self {
        let seen = rows(saved, "seen");
        let seen = seen.filter_map(|(uid, at)| Some((uid, at.as_int().filter(|&at| at > 0)?)));
        let freed = rows(saved, "freed").map(|(uid, note)| {
            let freed = Freed {
                at: note.int("at", 0),
                seen: note.int("seen", 0),
                count: note.int("n", 0).clamp(0, 9999),
            };
            (uid, freed)
        });
        let cells = match saved.get("cells") {
            Some(Variant::PackedInt32Array(cells)) => &cells[..],
            _ => &[],
        };
        let cells = cells.iter().filter_map(|&cell| {
            let cell = usize::try_from(cell).ok()?;
            let (x, y) = (cell % WIDTH, cell / WIDTH);
            (y < HEIGHT).then_some(Cell {
                x: x as i32,
                y: y as i32,
            })
        });
        Self {
            seen: seen.collect(),
            freed: freed.collect(),
            cells: cells.take(CELLS).collect(),
            ..Self::default()
        }
    }

    fn save(&self, file: &mut Variant) {
        let seen = self.seen.iter().map(|(&uid, &at)| (uid, at.into()));
        file.set_or_drop("seen", dictionary(seen));
        let freed = self.freed.iter().map(|(&uid, freed)| {
            let mut note = Variant::Nil;
            note.set("at", freed.at);
            note.set("seen", freed.seen);
            note.set("n", freed.count);
            (uid, note)
        });
        file.set_or_drop("freed", dictionary(freed));
        let cells: Vec<i32> = self.cells.iter().map(|&cell| index(cell) as i32).collect();
        file.set_or_drop("cells", (!cells.is_empty()).then_some(cells));
    }
}

/// «40 кл. вправо, 6 кл. вверх от поста» (`KeeperHead.where_text`).
fn place_words((right, down): (i32, i32)) -> String {
    let side = |far: i32, [less, more]: [&str; 2]| {
        let way = if far > 0 { more } else { less };
        (far != 0).then(|| format!("{} кл. {way}", far.abs()))
    };
    let sides = [
        side(right, ["влево", "вправо"]),
        side(down, ["вверх", "вниз"]),
    ];
    let sides: Vec<String> = sides.into_iter().flatten().collect();
    if sides.is_empty() {
        "у самого поста".into()
    } else {
        format!("{} от поста", sides.join(", "))
    }
}

impl Owners {
    /// Раздел `lapse` файла мира.
    pub(in crate::world) fn read(saved: Option<&Variant>) -> Self {
        let mut owners = Self::default();
        if let Some(saved) = saved {
            owners.lapse = Lapse::read(saved);
            owners.read_friends(saved);
        }
        owners
    }
}

impl GameWorld {
    /// Раздел `lapse`. Кто играет, того видели в минуту записи: сервер может и упасть.
    pub(in crate::world) fn save_owners(&self) -> Option<Variant> {
        let mut lapse = self.owners.lapse.clone();
        if self.is_served() && self.unix > 0 {
            let present = (0..self.players()).map(|who| self.uid_of(who));
            let present = present.filter(|&uid| uid > 0);
            lapse.seen.extend(present.map(|uid| (uid, self.unix)));
        }
        let mut file = Variant::Nil;
        lapse.save(&mut file);
        file.set_or_drop("friends", self.owners.save_friends());
        if file != Variant::Nil {
            file.set("v", 1);
        }
        Some(file).filter(|file| *file != Variant::Nil)
    }

    // ------------------------------------------------------------------ СРОК

    /// Через сколько дней без хозяина хозяйство становится общим (`--farm-lapse`), из [`FARM_TERM`].
    pub fn set_farm_lapse(&mut self, days: i64) {
        self.owners.lapse.days = days.clamp(*FARM_TERM.start(), *FARM_TERM.end());
    }

    /// Срок тот же, что в другом краю вселенной.
    pub(in crate::world) fn keep_farm_term(&mut self, other: &Self) {
        self.owners.lapse.days = other.owners.lapse.days;
    }

    /// Чьи постройки и пруды тут есть. `true` — есть и то, у чего бывает хозяин: сундук, копилка, место, нора.
    fn masters(&self) -> BTreeMap<i64, bool> {
        let mut masters = BTreeMap::new();
        for i in 0..self.buildings.len() {
            if let Some(uid) = self.builder_of(i) {
                masters.entry(uid).or_insert(false);
            }
            if let Some(uid) = self.owner(i) {
                masters.insert(uid, true);
            }
        }
        let ponds = self.waters.list.iter().filter_map(|water| water.owner);
        masters.extend(ponds.map(|uid| (uid, true)));
        masters.retain(|&uid, _| uid > 0 && !is_fair_neighbor(uid));
        masters
    }

    /// Мир теперь на сервере. У хозяев, о которых он ничего не знает, срок идёт с их ухода, а неизвестен и уход — с этой
    /// минуты: задним числом никого не выселяем.
    pub(in crate::world) fn adopt_owners(&mut self) {
        let now = self.unix;
        if now <= 0 {
            return;
        }
        for (uid, _) in self.masters() {
            if !self.owners.lapse.seen.contains_key(&uid) {
                let left = self.left_at(uid).filter(|&at| at <= now);
                self.owners.lapse.seen.insert(uid, left.unwrap_or(now));
            }
        }
    }

    /// Сервер стоял столько секунд, и войти не мог никто: сроки сдвигаются на столько же. `true` — сдвинулись.
    pub fn excuse_absence(&mut self, seconds: i64) -> bool {
        let is_down = seconds >= DOWN && !self.owners.lapse.seen.is_empty();
        if is_down {
            let now = self.unix;
            let seen = self.owners.lapse.seen.values_mut();
            seen.for_each(|at| *at = at.saturating_add(seconds).min(now));
        }
        is_down
    }

    /// Нет ли хозяина дольше срока.
    fn is_overdue(&self, uid: i64) -> bool {
        let Lapse { days, seen, .. } = &self.owners.lapse;
        let is_late = |at: &i64| self.unix - at > days * DAY;
        *days > 0 && seen.get(&uid).is_some_and(is_late)
    }

    /// Бережёт ли мир постройки и вещи этого котика: он тут, или срок ещё не вышел.
    pub(in crate::world) fn keeps(&self, uid: i64) -> bool {
        uid > 0 && self.is_served() && (self.is_here(uid) || !self.is_overdue(uid))
    }

    /// Через сколько дней хозяйство ушедшего станет общим. `None` — не скоро.
    fn days_left(&self, uid: i64) -> Option<i64> {
        let Lapse { days, seen, .. } = &self.owners.lapse;
        let left = seen.get(&uid)? + days * DAY - self.unix;
        let is_soon = self.is_served() && *days > 0 && !self.is_here(uid);
        // Последний неполный день — «через день».
        let left = Some(left).filter(|left| is_soon && (1..SOON * DAY).contains(left));
        left.map(|left| ((left + DAY - 1) / DAY).min(SOON - 1))
    }

    /// « Через 3 дня он станет общим.» — в отказ. Пусто — не скоро.
    pub(super) fn soon_words(&self, owner: i64, becomes: &str) -> String {
        self.days_left(owner).map_or(String::new(), |days| {
            let days_word = plural(days, ["день", "дня", "дней"]);
            format!(" Через {days} {days_word} {becomes}.")
        })
    }

    /// «через 3 дня станет общим» — на плашку и в окно чужого сундука.
    pub fn lapse_hint(&self, i: usize) -> Option<String> {
        let days = self.days_left(self.owner(i).filter(|_| self.is_foreign_chest(i))?)?;
        let days_word = plural(days, ["день", "дня", "дней"]);
        Some(format!("через {days} {days_word} станет общим"))
    }

    // ------------------------------------------------------------------ ЧТО ОСТАЛОСЬ

    /// Ничьи хозяйства, ближние к этой клетке первыми: что там стоит и где это от неё. Их читает служба, которая
    /// придумывает соседу постройки, поэтому имён хозяев тут нет (`NetLapse.spots`, `KeeperHead.free_farms`).
    pub(in crate::world) fn free_spots(&self, from: Cell) -> Variant {
        let cells = self.owners.lapse.cells.iter().copied();
        let mut cells: Vec<Cell> = cells
            .filter(|&cell| {
                self.building_at(cell)
                    .is_some_and(|i| self.owner(i).is_none())
            })
            .collect();
        cells.sort_unstable_by_key(|cell| (cell.x, cell.y));
        // Левый верхний угол хозяйства и его размер.
        let mut yards: Vec<(Cell, (i32, i32), Vec<Cell>)> = Vec::new();
        for cell in cells {
            let near = yards.iter_mut().find(|(corner, (wide, tall), _)| {
                let across = corner.x - YARD..corner.x + wide + YARD;
                let down = corner.y - YARD..corner.y + tall + YARD;
                across.contains(&cell.x) && down.contains(&cell.y)
            });
            let Some((corner, size, known)) = near else {
                yards.push((cell, (1, 1), Vec::from([cell])));
                continue;
            };
            let end = (corner.x + size.0, corner.y + size.1);
            *corner = Cell {
                x: corner.x.min(cell.x),
                y: corner.y.min(cell.y),
            };
            *size = (end.0.max(cell.x) - corner.x, end.1.max(cell.y) - corner.y);
            known.push(cell);
        }
        let away = |(corner, (wide, tall), _): &(Cell, (i32, i32), Vec<Cell>)| {
            (corner.x + wide / 2 - from.x, corner.y + tall / 2 - from.y)
        };
        yards.sort_by_key(|yard| {
            let (right, down) = away(yard);
            right.abs() + down.abs()
        });
        let spots = yards.iter().take(SPOTS).map(|yard| {
            let mut spot = Variant::Nil;
            spot.set("what", self.yard_words(&yard.2).as_str());
            spot.set("where", place_words(away(yard)).as_str());
            spot.set("n", yard.2.len() as i64);
            spot
        });
        spots.collect()
    }

    /// «сундук ×3, копилка» — чего больше, то первым.
    fn yard_words(&self, cells: &[Cell]) -> String {
        let mut counts: BTreeMap<String, i32> = BTreeMap::new();
        for i in cells.iter().filter_map(|&cell| self.building_at(cell)) {
            let item = self.buildings[i].kind.item();
            let name = item.map(|item| self.catalog.item_name(item).to_lowercase());
            *counts.entry(name.unwrap_or_default()).or_default() += 1;
        }
        let mut counts: Vec<(String, i32)> = counts.into_iter().collect();
        counts.sort_by_key(|&(_, count)| core::cmp::Reverse(count));
        let words = counts.iter().take(KINDS).map(|(name, count)| match count {
            1 => name.clone(),
            _ => format!("{name} ×{count}"),
        });
        let words = words.collect::<Vec<_>>().join(", ");
        if counts.len() > KINDS {
            format!("{words} и другое")
        } else {
            words
        }
    }

    // ------------------------------------------------------------------ СРОК ВЫШЕЛ

    /// Котик `uid` стучится в мир. Опоздал — его хозяйство уже общее: пока мир спал, проверить срок было некому.
    pub(in crate::world) fn expect_owner(&mut self, uid: i64) {
        if !self.is_served() || self.unix <= 0 || uid <= 0 {
            return;
        }
        if self.is_overdue(uid) {
            self.free_farm(uid);
        }
        self.see_owner(uid);
    }

    /// Хозяина видели тут сейчас: вошёл или вышел.
    pub(in crate::world) fn see_owner(&mut self, uid: i64) {
        if self.is_served() && self.unix > 0 && uid > 0 {
            self.owners.lapse.seen.insert(uid, self.unix);
        }
    }

    /// Проверить сроки всех хозяев.
    pub fn sweep_farms(&mut self) {
        if !self.is_served() || self.is_story() || self.unix <= 0 {
            return;
        }
        let masters = self.masters();
        let is_free = |&cell: &Cell| {
            let free = self.building_at(cell).filter(|&i| self.owner(i).is_none());
            free.is_some()
        };
        let cells = self.owners.lapse.cells.iter().copied();
        self.owners.lapse.cells = cells.filter(is_free).collect();
        for (&uid, &owns) in &masters {
            let is_known = self.owners.lapse.seen.contains_key(&uid);
            if self.is_here(uid) || !is_known {
                self.see_owner(uid);
            } else if owns && self.is_overdue(uid) {
                self.free_farm(uid);
            }
        }
        self.forget_idle(&masters);
    }

    /// Мир не помнит всех, кто заглянул за годы: давние, у кого тут ничего нет, уходят вместе со своими друзьями.
    fn forget_idle(&mut self, masters: &BTreeMap<i64, bool>) {
        let seen = &self.owners.lapse.seen;
        let extra = seen.len().saturating_sub(SEEN);
        let idle = seen
            .iter()
            .filter(|(uid, _)| extra > 0 && !masters.contains_key(uid) && !self.is_here(**uid));
        let mut idle: Vec<(i64, i64)> = idle.map(|(&uid, &at)| (at, uid)).collect();
        idle.sort_unstable();
        for (_, uid) in idle.into_iter().take(extra) {
            self.owners.lapse.seen.remove(&uid);
            self.owners.friends.retain(|(owner, _)| *owner != uid);
        }
    }

    /// Хозяйство котика `uid` становится общим (`NetLapse.release`).
    fn free_farm(&mut self, uid: i64) {
        let mut who = self.nick_by(uid).to_string();
        let mut count = 0;
        for i in 0..self.buildings.len() {
            if self.owner(i) != Some(uid) {
                continue;
            }
            if who.is_empty() {
                who = self.buildings[i].record.text("owner_nick", "").into();
            }
            self.free_building(i);
            count += 1;
        }
        for water in &mut self.waters.list {
            if water.owner == Some(uid) {
                water.owner = None;
                count += 1;
            }
        }
        if count == 0 {
            return;
        }
        self.drops.release(uid);
        let who: String = who.trim().chars().take(NICK).collect();
        let lapse = &mut self.owners.lapse;
        let freed = Freed {
            at: self.unix,
            seen: lapse.seen.get(&uid).copied().unwrap_or(0),
            count,
        };
        lapse.freed.insert(uid, freed);
        lapse.news.push((who.clone(), count));
        lapse.untold.push((uid, who.clone()));
        self.note("free", &who, count);
    }

    /// О чьих хозяйствах пора сказать. Пока в мире никого, новость ждёт первого котика.
    pub(in crate::world) fn take_untold(&mut self) -> Vec<(i64, String)> {
        match self.warden {
            Warden::Alone => Vec::new(),
            _ => take(&mut self.owners.lapse.untold),
        }
    }

    /// Эти хозяйства стали общими. Сам хозяин прочтёт об этом в карточке.
    pub(in crate::world) fn tell_freed(&mut self, freed: Vec<(i64, String)>) {
        for (uid, who) in freed.into_iter().take(TOLD) {
            let whose = match &*who {
                "" => "Давно оставленное хозяйство".into(),
                who => format!("Хозяйство котика {who}"),
            };
            let words = format!("{whose} стало общим: его можно разобрать и построить своё.");
            let cats: Vec<i64> = (0..self.players()).map(|who| self.uid_of(who)).collect();
            let others = cats.into_iter().filter(|&cat| cat != uid);
            others.for_each(|cat| self.tell_one(cat, &words));
        }
    }

    fn free_building(&mut self, i: usize) {
        if let Work::Place(_) = self.buildings[i].work {
            self.wait_for_owner(i);
        }
        let building = &mut self.buildings[i];
        if let Some(chest) = &mut building.chest {
            (chest.owner, chest.padlock) = (None, Padlock::Off);
            chest.solvers.clear();
        }
        match &mut building.work {
            Work::Place(place) => (place.owner, place.nick) = (None, String::new()),
            Work::Pail(pail) => (pail.owner, pail.nick) = (None, String::new()),
            Work::Mail(pad) => (pad.owner, pad.nick) = (None, String::new()),
            Work::Burrow(home) => {
                // Червь уходит к диким: место под ручных не вечное.
                (home.owner, home.nick, home.worm) = (None, String::new(), None);
            }
            Work::Statue(statue) => (statue.owner_uid, statue.owner_nick) = (-1, String::new()),
            _ => (),
        }
        for key in ["owner_uid", "owner_nick"] {
            building.record.set_or_drop(key, None::<i64>);
        }
        let cells = &mut self.owners.lapse.cells;
        if cells.len() < CELLS && !cells.contains(&building.cell) {
            cells.push(building.cell);
        }
    }

    /// О хозяине мир ничего не знал: его срок — с этой минуты.
    pub(super) fn count_from_now(&mut self, uid: i64) {
        if self.unix > 0 {
            self.owners.lapse.seen.entry(uid).or_insert(self.unix);
        }
    }

    /// Кому отдадут вещи на земле, которые кого-то ждут: ему и друзьям его хозяйства, а вышел его срок — любому.
    pub(in crate::world) fn heirs(&self) -> Vec<Heirs> {
        let mut heirs: Vec<Heirs> = Vec::new();
        let awaited = self.drops.list.iter().map(|drop| drop.kept_for);
        for uid in awaited.filter(|&uid| uid != 0) {
            if heirs.iter().all(|&(known, _)| known != uid) {
                let friends = self.owners.friends_of(uid).iter().copied();
                let all = core::iter::once(uid).chain(friends).collect();
                heirs.push((uid, self.keeps(uid).then_some(all)));
            }
        }
        heirs
    }

    /// Чьи хозяйства стали общими с прошлого вопроса и сколько в них построек. Для журнала сервера.
    pub fn take_freed(&mut self) -> Vec<(String, i64)> {
        take(&mut self.owners.lapse.news)
    }

    /// Что сказать хозяину, чьё хозяйство стало общим, пока его не было, и когда его тут видели (`NetAway.lapse_rows`).
    /// Говорят об этом один раз.
    pub(in crate::world) fn take_lapse(&mut self, uid: i64) -> Option<(i64, Vec<News>)> {
        let freed = self.owners.lapse.freed.remove(&uid)?;
        let days = self.owners.lapse.days;
        let mut lines = Vec::from([
            news(
                Item::CHEST,
                format!(
                    "Тебя не было больше {days} дней — твоё хозяйство стало общим: его могли разобрать другие котики."
                ),
            ),
            news(
                Item::NONE,
                "Герой и рюкзак — на месте. Построишь новое — оно снова будет твоим.",
            ),
        ]);
        let cats = self.crew.waiting_for(uid);
        if cats > 0 {
            let words =
                format!("Котики-работники тебя ждут: поставь рабочее место — придут. Их: {cats}.");
            lines.push(news(Item::WORK_BASKET, words));
        }
        Some((freed.seen, lines))
    }

    // ------------------------------------------------------------------ НИЧЬЯ ФЕРМА

    /// Сундуки, которые остались от ушедших и до сих пор ничьи, в том порядке, в каком они стали такими.
    pub(in crate::world) fn shared_chests(&self) -> impl Iterator<Item = usize> + '_ {
        let cells = self.owners.lapse.cells.iter();
        let built = cells.filter_map(|&cell| self.building_at(cell));
        built.filter(|&i| {
            let chest = self.buildings[i].chest.as_ref();
            chest.is_some_and(|chest| chest.owner.is_none())
        })
    }
}

#[cfg(test)]
mod tests;
