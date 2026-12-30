//! Созвездие: несколько серверов знают друг о друге через общую папку `--links` (scripts/net/links.gd). Каждый раз в три
//! секунды пишет туда карточку своего мира и читает чужие, поэтому новый мир появляется у соседей сам. Котик улетел —
//! его рейс ложится рядом, и по нему соседний мир узнаёт, что гость прилетел к нему, а не просто вошёл.
//!
//! - `rust/worlds/<имя>.json` — карточка мира: название, край, порт, внешние адреса, сколько в нём котиков;
//! - `rust/flights/<номер профиля>.json` — рейс этого котика: откуда и куда;
//! - `rust/cargo/<мир прилёта>/<номер профиля>+<мир отлёта>+<время>.json` — груз, который летит с ним. Забирает его тот,
//!   кто первым переименовал запись, и стирает, когда груз лёг в трюм и мир записан: упадёт сервер посреди дела — ничего
//!   не пропадёт.
//!
//! Серверы на Godot держат свои карточки в этой же папке, в `worlds`. Их игра с нашей не играет, поэтому и миров друг
//! друга они не показывают. Папка `moderation` с запретами входа у всех одна.

use crate::moderation::{read_json, write_atomic};
use mur_glitch_core::{
    catalog::Item,
    godot::Variant,
    inventory::Stack,
    terrain::Biome,
    world::{Arrival, Departure, Shut, Sister, WorldId},
};
use mur_glitch_net::{Place, BUILD};
use std::{
    collections::BTreeSet,
    fs, io,
    path::{Path, PathBuf},
};

/// Раз в столько секунд пишем свою карточку и смотрим чужие. Карточка старше — тот мир спит.
const BEAT: f64 = 3.0;
const STALE: i64 = 12;
/// Рейс старше стольких секунд уже никто не ждёт. Чужие забытые стираем раз в минуту.
const FLIGHT: i64 = 180;
const SWEEP: f64 = 60.0;
/// Груз ждёт столько секунд. Мир прилёта молчит столько же — груз возвращается. А если котик уже дома, хватит и этих:
/// живой мир забирает груз за один `BEAT`.
const WAITS: i64 = 12 * 3600;
const HASTE: i64 = 20;
/// Записей с грузом для одного мира и вещей в стопке — не больше.
const LOADS: usize = 64;
const COUNT: i64 = 999;
/// Соседей на доске, адресов в карточке и букв в названии — не больше.
const MOST: usize = 12;
const HOSTS: usize = 4;
const NAME: usize = 40;

/// Что сервер рассказывает о своём мире.
#[derive(Clone, Debug)]
pub struct Own {
    pub id: WorldId,
    pub name: String,
    pub biome: Biome,
    pub port: u16,
    /// «узел:порт», по которым в мир входят из интернета.
    pub hosts: Vec<String>,
    pub seats: usize,
}

/// Груз одного котика с рейса. Второй раз его никто не возьмёт: запись застолблена.
#[derive(Clone, Debug, PartialEq)]
pub struct Load {
    pub uid: i64,
    /// Как зовётся мир, из которого он летел.
    pub from: String,
    pub cargo: Vec<Stack>,
    /// В том мире его не забрали, и он вернулся.
    pub is_back: bool,
    path: Option<PathBuf>,
}

impl Load {
    /// Груз, который не улетел.
    pub fn stays(uid: i64, cargo: Vec<Stack>) -> Self {
        Self {
            uid,
            from: String::new(),
            cargo,
            is_back: true,
            path: None,
        }
    }

    fn read(path: PathBuf, is_back: bool) -> Option<Self> {
        let file = read_json(&path)?;
        let stack = |line: &Variant| {
            let line = line.as_array()?;
            let item = Item::from_key(line.first()?.as_str()?)?;
            let number = |i: usize| line.get(i).and_then(Variant::as_int);
            let count = number(1)?.clamp(1, COUNT) as u32;
            Some(Stack::with_dna(item, count, number(2).unwrap_or(0)))
        };
        let uid = Some(file.int("uid", 0)).filter(|&uid| uid != 0)?;
        Some(Self {
            uid,
            from: cut(file.text("name", ""), NAME),
            cargo: file.list("items").iter().filter_map(stack).collect(),
            is_back,
            path: Some(path),
        })
    }
}

/// Что нашлось в общей папке за этот раз.
#[derive(Default)]
pub struct Beat {
    pub sisters: Vec<Sister>,
    pub loads: Vec<Load>,
}

pub struct Links {
    folder: PathBuf,
    own: Own,
    /// Когда следующая карточка и уборка, секунды своих часов.
    next: f64,
    sweep: f64,
    /// Записи о грузе, который уже отдан миру, но ещё не записан вместе с ним.
    taken: BTreeSet<PathBuf>,
}

/// Адреса из `--link-addr`: `a.example.org:51164|10.0.0.5:24642`. `None` — среди них есть кривой.
pub fn hosts(list: &str) -> Option<Vec<String>> {
    let parts = list.split(['|', ',']).map(str::trim);
    let mut known: Vec<String> = Vec::new();
    for part in parts.filter(|part| !part.is_empty()) {
        Place::read(part).filter(|_| part.contains(':'))?;
        if !known.iter().any(|host| host == part) {
            known.push(part.into());
        }
    }
    (known.len() <= HOSTS).then_some(known)
}

fn cut(text: &str, letters: usize) -> String {
    let text = text.trim().chars().filter(|letter| !letter.is_control());
    text.take(letters).collect()
}

fn count(card: &Variant, key: &str) -> u16 {
    card.int(key, 0).clamp(0, u16::MAX.into()) as u16
}

/// Карточка мира, если она цела: `file` — как зовётся её файл. Второе — когда её писали.
fn read_card(path: &Path, file: &str) -> Option<(Sister, i64)> {
    let card = read_json(path)?;
    let id = WorldId::named(card.text("id", "")).filter(|id| id.as_str() == file)?;
    let biome = card.text("biome", "");
    let biome = Biome::ALL.into_iter().find(|land| land.id() == biome);
    let hosts = card.list("addrs").iter().filter_map(Variant::as_str);
    let hosts = hosts.filter(|host| Place::read(host).is_some() && host.len() <= 80);
    let name = cut(card.text("name", ""), NAME);
    let sister = Sister {
        id,
        name: if name.is_empty() { file.into() } else { name },
        biome: biome.unwrap_or(Biome::Meadow),
        hosts: hosts.take(HOSTS).map(Into::into).collect(),
        port: count(&card, "port"),
        players: count(&card, "players"),
        seats: count(&card, "max"),
        rests: (card.int("build", 0) != BUILD.into()).then_some(Shut::Updating),
    };
    Some((sister, card.int("t", 0)))
}

impl Links {
    /// Войти в созвездие. `Err` — почему нельзя.
    pub fn open(common: &Path, own: Own, now: i64) -> Result<Self, String> {
        let links = Self {
            folder: common.join("rust"),
            own,
            next: f64::NEG_INFINITY,
            sweep: f64::NEG_INFINITY,
            taken: BTreeSet::new(),
        };
        let show = |error: io::Error| format!("{}: {error}", links.folder.display());
        fs::create_dir_all(links.folder.join("worlds")).map_err(show)?;
        fs::create_dir_all(links.folder.join("flights")).map_err(show)?;
        // Два мира с одним именем затирали бы карточки друг друга.
        let twin = read_card(&links.card(), links.own.id.as_str());
        let twin = twin.filter(|(twin, at)| now - at < STALE && twin.port != links.own.port);
        if let Some((twin, _)) = twin {
            return Err(format!(
                "имя «{}» уже занято миром «{}» на порту {}: дайте другое --link-id",
                links.own.id.as_str(),
                twin.name,
                twin.port
            ));
        }
        links.write(0, now).map_err(show)?;
        Ok(links)
    }

    pub fn folder(&self) -> &Path {
        &self.folder
    }

    fn card(&self) -> PathBuf {
        let name = format!("{}.json", self.own.id.as_str());
        self.folder.join("worlds").join(name)
    }

    fn flight(&self, uid: i64) -> PathBuf {
        self.folder.join("flights").join(format!("{uid}.json"))
    }

    fn write(&self, players: usize, now: i64) -> io::Result<()> {
        let own = &self.own;
        let mut card = Variant::Dictionary(Default::default());
        card.set("id", own.id.as_str());
        card.set("name", own.name.as_str());
        card.set("biome", own.biome.id());
        card.set("port", i64::from(own.port));
        let hosts = own.hosts.iter().map(|host| Variant::from(host.as_str()));
        card.set("addrs", hosts.collect::<Variant>());
        card.set("players", players as i64);
        card.set("max", own.seats as i64);
        card.set("build", i64::from(BUILD));
        card.set("t", now);
        write_atomic(&self.card(), &card.to_json())
    }

    /// Прошёл шаг. Раз в три секунды — своя карточка и ответ: какие соседи есть, по алфавиту их имён, и какой груз сюда
    /// прилетел или вернулся. `home` — котики, которые играют здесь и никуда не летят. `clock` — секунды с запуска: часы
    /// системы переводят.
    pub fn step(&mut self, home: &[i64], now: i64, clock: f64) -> Option<Beat> {
        if clock < self.next {
            return None;
        }
        self.next = clock + BEAT;
        // Не записалось — попробуем в следующий раз, а соседи пока решат, что мир уснул.
        let _ = self.write(home.len(), now);
        if clock >= self.sweep {
            self.sweep = clock + SWEEP;
            self.forget(now);
        }
        let own = self.own.id;
        let mut loads = self.claim(own, false, |_| true);
        loads.extend(self.reclaim(home, now));
        let sisters = self.neighbours(now);
        Some(Beat { sisters, loads })
    }

    pub fn neighbours(&self, now: i64) -> Vec<Sister> {
        let files = fs::read_dir(self.folder.join("worlds"))
            .into_iter()
            .flatten();
        let mut names: Vec<String> = files
            .filter_map(|file| {
                let name = file.ok()?.file_name().into_string().ok()?;
                name.strip_suffix(".json").map(str::to_owned)
            })
            .collect();
        names.sort();
        let sisters = names.iter().filter_map(|name| {
            let path = self.folder.join("worlds").join(format!("{name}.json"));
            let (mut sister, at) = read_card(&path, name)?;
            if now - at >= STALE {
                (sister.players, sister.rests) = (0, Some(Shut::Asleep));
            }
            Some(sister)
        });
        let sisters = sisters.filter(|sister| sister.id != self.own.id);
        sisters.take(MOST).collect()
    }

    /// Котик улетел: записать его рейс, пока он стучится к соседям.
    pub fn send(&self, uid: i64, departure: &Departure, now: i64) -> io::Result<()> {
        let mut flight = Variant::Dictionary(Default::default());
        flight.set("dest", departure.to.as_str());
        flight.set("from", self.own.id.as_str());
        flight.set("name", self.own.name.as_str());
        flight.set("ret", departure.is_paid);
        flight.set("t", now);
        write_atomic(&self.flight(uid), &flight.to_json())
    }

    /// Кто из входящих прилетел сюда рейсом. Рейс при этом использован.
    pub fn arrivals(&self) -> impl FnMut(i64) -> Option<Arrival> + Send + 'static {
        let (folder, here) = (self.folder.join("flights"), self.own.id);
        move |uid| {
            let path = folder.join(format!("{uid}.json"));
            let flight = read_json(&path)?;
            if flight.text("dest", "") != here.as_str() {
                return None;
            }
            let _ = fs::remove_file(&path);
            let since = crate::unix_now() - flight.int("t", 0);
            let from = WorldId::named(flight.text("from", ""))?;
            let name = cut(flight.text("name", ""), NAME);
            (since <= FLIGHT).then(|| Arrival {
                from,
                name: if name.is_empty() {
                    from.as_str().into()
                } else {
                    name
                },
                is_paid: flight.flag("ret", false),
            })
        }
    }

    /// Отправить груз вслед за котиком. `Err` — он остаётся здесь.
    pub fn ship(&self, uid: i64, departure: &Departure, now: i64) -> io::Result<()> {
        let folder = self.cargo(departure.to);
        fs::create_dir_all(&folder)?;
        let files = fs::read_dir(&folder)?.filter_map(|file| Some(file.ok()?.path()));
        let is_free = |path: &PathBuf| path.extension().is_some_and(|kind| kind == "json");
        if files.filter(is_free).count() >= LOADS {
            return Err(io::Error::other("там давно не забирают груз"));
        }
        let line = |stack: &Stack| -> Variant {
            let line = [stack.item.key().into(), i64::from(stack.count).into()];
            let memory = Some(stack.dna).filter(|&dna| dna != 0);
            line.into_iter().chain(memory.map(Variant::from)).collect()
        };
        let mut load = Variant::Dictionary(Default::default());
        load.set("uid", uid);
        load.set("name", self.own.name.as_str());
        load.set(
            "items",
            departure.cargo.iter().map(line).collect::<Variant>(),
        );
        load.set("t", now);
        // «+» в имени мира не бывает: по нему возврат узнаёт свой груз.
        let name = format!("{uid}+{}+{now}.json", self.own.id.as_str());
        write_atomic(&folder.join(name), &load.to_json())
    }

    fn cargo(&self, to: WorldId) -> PathBuf {
        self.folder.join("cargo").join(to.as_str())
    }

    /// Застолбить груз из ящика этого мира: переименовать удаётся только одному. `is_ours` смотрит на имя записи.
    fn claim(&mut self, to: WorldId, is_back: bool, is_ours: impl Fn(&str) -> bool) -> Vec<Load> {
        let folder = self.cargo(to);
        let what = if is_back { "back" } else { "take" };
        let tail = format!(".{}.{what}", self.own.id.as_str());
        let files = fs::read_dir(&folder).into_iter().flatten();
        let names = files.filter_map(|file| file.ok()?.file_name().into_string().ok());
        let mut names: Vec<String> = names.collect();
        names.sort();
        let paths = names.into_iter().filter_map(|name| {
            // Своя запись, которую не успели стереть до остановки.
            if name.ends_with(&tail) {
                return Some(folder.join(name));
            }
            if !name.ends_with(".json") || !is_ours(&name) {
                return None;
            }
            let claimed = folder.join(format!("{name}{tail}"));
            fs::rename(folder.join(name), &claimed).ok()?;
            Some(claimed)
        });
        let paths: Vec<PathBuf> = paths.filter(|path| !self.taken.contains(path)).collect();
        let loads = paths
            .into_iter()
            .filter_map(|path| Load::read(path, is_back));
        let loads: Vec<Load> = loads.collect();
        let paths = loads.iter().filter_map(|load| load.path.clone());
        self.taken.extend(paths);
        loads
    }

    /// Груз отсюда, который не забрали: тот мир двенадцать часов не подаёт признаков жизни, или котик туда не долетел и
    /// снова играет дома.
    fn reclaim(&mut self, home: &[i64], now: i64) -> Vec<Load> {
        let ships = fs::read_dir(self.folder.join("cargo"))
            .into_iter()
            .flatten();
        let ships = ships.filter_map(|ship| ship.ok()?.file_name().into_string().ok());
        let ships = ships.filter_map(|ship| WorldId::named(&ship));
        let ships: Vec<WorldId> = ships.filter(|&ship| ship != self.own.id).collect();
        let own = self.own.id;
        // «<номер профиля>+<мир отлёта>+<время>.json».
        let is_due = |name: &str, is_gone: bool| {
            let mut parts = name.trim_end_matches(".json").split('+');
            let uid = parts.next().and_then(|uid| uid.parse::<i64>().ok());
            let is_ours = parts.next() == Some(own.as_str());
            let since = parts.next().and_then(|since| since.parse::<i64>().ok());
            let waits = now - since.unwrap_or(now);
            let is_home = uid.is_some_and(|uid| home.contains(&uid));
            is_ours && (is_home && waits >= HASTE || is_gone && waits >= WAITS)
        };
        let mut loads = Vec::new();
        for ship in ships {
            let card = self
                .folder
                .join("worlds")
                .join(format!("{}.json", ship.as_str()));
            let seen = read_card(&card, ship.as_str()).map_or(0, |(_, at)| at);
            let is_gone = now - seen >= WAITS;
            loads.extend(self.claim(ship, true, |name| is_due(name, is_gone)));
        }
        loads
    }

    /// Груз лёг в трюм, и мир записан.
    pub fn done(&mut self, load: &Load) {
        if let Some(path) = &load.path {
            let _ = fs::remove_file(path);
            self.taken.remove(path);
        }
    }

    /// Рейсы, которых давно никто не ждёт.
    fn forget(&self, now: i64) {
        let files = fs::read_dir(self.folder.join("flights"))
            .into_iter()
            .flatten();
        for path in files.filter_map(|file| Some(file.ok()?.path())) {
            let is_flight = path.extension().is_some_and(|kind| kind == "json");
            let flown = read_json(&path).map_or(0, |flight| flight.int("t", 0));
            if is_flight && now - flown > FLIGHT {
                let _ = fs::remove_file(path);
            }
        }
    }

    /// Сервер выключают. Соседи сразу увидят, что мир спит, и не пошлют сюда рейс.
    pub fn sleep(&self) {
        let _ = self.write(0, 0);
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn own(name: &str, title: &str, biome: Biome, port: u16) -> Own {
        Own {
            id: WorldId::named(name).unwrap(),
            name: title.into(),
            biome,
            port,
            hosts: vec![format!("{name}.example.org:51164")],
            seats: 8,
        }
    }

    #[test]
    fn worlds_see_each_other_and_pass_guests_on() {
        let folder = std::env::temp_dir().join(format!("mur-links-{}", std::process::id()));
        let _ = fs::remove_dir_all(&folder);
        let now = crate::unix_now();
        let mut home = Links::open(&folder, own("home", "Мурград", Biome::Meadow, 1), now).unwrap();
        assert!(home.step(&[1, 2], now, 0.).unwrap().sisters.is_empty());
        let mut snow =
            Links::open(&folder, own("snow", "Космосклон", Biome::Snow, 2), now).unwrap();
        assert!(home.step(&[1, 2], now, 1.).is_none(), "ещё рано");

        let seen = home.step(&[1, 2], now, 3.).unwrap().sisters;
        assert_eq!(seen.len(), 1);
        let there = &seen[0];
        assert_eq!((there.id.as_str(), &*there.name), ("snow", "Космосклон"));
        assert_eq!((there.biome, there.port, there.seats), (Biome::Snow, 2, 8));
        assert_eq!(there.hosts, ["snow.example.org:51164"]);
        assert_eq!(there.shut(1), None);
        assert_eq!(snow.step(&[], now, 0.).unwrap().sisters[0].players, 2);

        // Рейс ждут только там, куда он летит, и один раз.
        let to_snow = Departure {
            to: there.id,
            is_paid: true,
            cargo: Vec::new(),
        };
        home.send(77, &to_snow, now).unwrap();
        assert_eq!((home.arrivals())(77), None);
        let arrival = (snow.arrivals())(77).unwrap();
        assert_eq!((arrival.from.as_str(), &*arrival.name), ("home", "Мурград"));
        assert!(arrival.is_paid && (snow.arrivals())(77).is_none());
        // Прилетел слишком поздно — просто вошёл.
        home.send(77, &to_snow, now - FLIGHT - 5).unwrap();
        assert_eq!((snow.arrivals())(77), None);
        home.send(78, &to_snow, now - FLIGHT - 5).unwrap();
        home.forget(now);
        assert!(!home.flight(78).exists());

        // Сервер выключили или он давно молчит — мир спит. Имя соседа занимать нельзя, а своё после перезапуска можно.
        assert!(Links::open(&folder, own("snow", "Другой", Biome::Snow, 3), now).is_err());
        assert!(Links::open(&folder, own("snow", "Космосклон", Biome::Snow, 2), now).is_ok());
        assert_eq!(home.neighbours(now + STALE)[0].shut(1), Some(Shut::Asleep));
        snow.sleep();
        assert_eq!(home.neighbours(now)[0].shut(1), Some(Shut::Asleep));

        // Другая сборка и кривая карточка.
        let card = |text: &str| fs::write(snow.card(), text).unwrap();
        card(&format!(r#"{{"id":"snow","t":{now},"max":8,"build":1}}"#));
        assert_eq!(home.neighbours(now)[0].shut(1), Some(Shut::Updating));
        card(r#"{"id":"home"}"#);
        assert!(home.neighbours(now).is_empty());
        let _ = fs::remove_dir_all(&folder);
    }

    #[test]
    fn cargo_lands_once_and_comes_back_when_nobody_takes_it() {
        let folder = std::env::temp_dir().join(format!("mur-cargo-{}", std::process::id()));
        let _ = fs::remove_dir_all(&folder);
        let now = crate::unix_now();
        let open = |own: Own| Links::open(&folder, own, now).unwrap();
        let home_card = own("home", "Мурград", Biome::Meadow, 1);
        let snow_card = own("snow", "Космосклон", Biome::Snow, 2);
        let snow_id = snow_card.id;
        let mut home = open(home_card);
        let mut snow = open(snow_card.clone());
        // Семечко помнит своё дерево и в другом мире.
        let seed = Stack::with_dna(Item::SEED_APPLE, 2, 0x7fff_ffff_ffff);
        let departure = Departure {
            to: snow_card.id,
            is_paid: true,
            cargo: vec![Stack::new(Item::RUBBER, 6), seed],
        };
        home.ship(77, &departure, now).unwrap();
        assert!(home.step(&[], now, 0.).unwrap().loads.is_empty());
        let loads = snow.step(&[], now, 0.).unwrap().loads;
        let [load] = &loads[..] else {
            panic!("{loads:?}");
        };
        assert_eq!(
            (load.uid, &*load.from, load.is_back),
            (77, "Мурград", false)
        );
        assert_eq!(load.cargo, departure.cargo);
        // Пока мир не записан, запись цела, но второй раз её не отдают. Упал сервер — она найдётся снова.
        assert!(snow.step(&[], now, 3.).unwrap().loads.is_empty());
        let mut snow = open(snow_card.clone());
        let again = snow.step(&[], now, 0.).unwrap().loads;
        assert_eq!(again.len(), 1);
        snow.done(&again[0]);
        let mut snow = open(snow_card);
        assert!(snow.step(&[], now, 0.).unwrap().loads.is_empty());

        // Тот мир замолчал: через двенадцать часов груз возвращается, но только свой.
        home.ship(77, &departure, now).unwrap();
        snow.sleep();
        let mut back = home.step(&[78], now + WAITS - 1, 60.).unwrap().loads;
        assert!(back.is_empty());
        let mut other = open(own("yard", "Двор", Biome::Mountains, 3));
        assert!(other.step(&[77], now + WAITS, 0.).unwrap().loads.is_empty());
        back = home.step(&[], now + WAITS, 120.).unwrap().loads;
        assert_eq!((back.len(), back[0].is_back), (1, true));
        assert_eq!(back[0].cargo, departure.cargo);
        home.done(&back[0]);
        let is_empty = |links: &Links| fs::read_dir(links.cargo(snow_id)).unwrap().next().is_none();
        assert!(is_empty(&home));

        // Котик не долетел и снова дома: груз возвращается сразу, как станет ясно, что его там не взяли.
        home.ship(77, &departure, now).unwrap();
        back = home.step(&[77], now + HASTE - 1, 180.).unwrap().loads;
        assert!(back.is_empty());
        back = home.step(&[77], now + HASTE, 183.).unwrap().loads;
        assert_eq!((back.len(), back[0].uid), (1, 77));
        home.done(&back[0]);
        assert!(is_empty(&home));

        // Живой мир свой груз не отдаёт, а переполненный ящик новый не берёт.
        for n in 0..LOADS as i64 {
            home.ship(n + 1, &departure, now).unwrap();
        }
        assert!(home.ship(99, &departure, now).is_err());
        let later = now + 2 * WAITS;
        snow.step(&[], later, 100.);
        home.ship(99, &departure, now).unwrap();
        assert!(home.step(&[], later, 240.).unwrap().loads.is_empty());
        let _ = fs::remove_dir_all(&folder);
    }

    #[test]
    fn addresses_are_names_or_numbers_with_a_port() {
        let list = hosts("a.example.org:51164|10.0.0.5:24642, a.example.org:51164").unwrap();
        assert_eq!(list, ["a.example.org:51164", "10.0.0.5:24642"]);
        assert_eq!(hosts("").unwrap(), Vec::<String>::new());
        for wrong in ["a.example.org", "a b:1", ":24642", "a.org:0", "a.org:99999"] {
            assert_eq!(hosts(wrong), None, "{wrong}");
        }
    }
}
