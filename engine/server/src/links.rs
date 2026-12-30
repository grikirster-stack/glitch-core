//! Созвездие: несколько серверов знают друг о друге через общую папку `--links` (scripts/net/links.gd). Каждый раз в три
//! секунды пишет туда карточку своего мира и читает чужие, поэтому новый мир появляется у соседей сам. Котик улетел —
//! его рейс ложится рядом, и по нему соседний мир узнаёт, что гость прилетел к нему, а не просто вошёл.
//!
//! - `rust/worlds/<имя>.json` — карточка мира: название, край, порт, внешние адреса, сколько в нём котиков, чего ждёт его
//!   сосед и чего у того в избытке;
//! - `rust/flights/<номер профиля>.json` — рейс этого котика: откуда и куда;
//! - `rust/cargo` и `rust/parcels` — груз котолётов и почта ([`post`]).
//!
//! Серверы на Godot держат свои карточки в этой же папке, в `worlds`. Их игра с нашей не играет, поэтому и миров друг
//! друга они не показывают. Папка `moderation` с запретами входа у всех одна.

mod post;

pub use post::Envelope;

use crate::moderation::{read_json, write_atomic};
use mur_glitch_core::{
    catalog::Item,
    godot::Variant,
    terrain::Biome,
    world::{lot, Arrival, Shut, Sister, Trade, WorldId, ASKS, GIVES},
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
/// Соседей на доске, адресов в карточке, букв в названии и в имени соседа — не больше.
const MOST: usize = 12;
const HOSTS: usize = 4;
const NAME: usize = 40;
const KEEPER: usize = 24;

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

/// Что нашлось в общей папке за этот раз.
#[derive(Default)]
pub struct Beat {
    pub sisters: Vec<Sister>,
    pub envelopes: Vec<Envelope>,
}

pub struct Links {
    folder: PathBuf,
    own: Own,
    /// Чего ждёт здешний сосед и чего у него в избытке, каким это видели в последний раз.
    trade: Trade,
    /// Когда следующая карточка и уборка, секунды своих часов.
    next: f64,
    sweep: f64,
    /// Сколько записей этот сервер уже разослал.
    sent: u64,
    /// Записи, которые уже отданы миру, но он с ними ещё не записан.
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

/// Вещи соседа в карточке. Их ключи, а не номера: в другой сборке номера могут быть другими.
fn goods(card: &Variant, key: &str, most: usize) -> Vec<(Item, u32)> {
    let row = |row: &Variant| {
        let [item, count] = row.as_array()? else {
            return None;
        };
        let item = Item::from_key(item.as_str()?).filter(|&item| lot(item).is_some())?;
        Some((item, count.as_int()?.clamp(1, 255) as u32))
    };
    card.list(key).iter().filter_map(row).take(most).collect()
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
        trade: Trade {
            keeper: cut(card.text("keeper", ""), KEEPER),
            asks: goods(&card, "asks", ASKS),
            gives: goods(&card, "gives", GIVES),
        },
    };
    Some((sister, card.int("t", 0)))
}

impl Links {
    /// Войти в созвездие. `Err` — почему нельзя.
    pub fn open(common: &Path, own: Own, now: i64) -> Result<Self, String> {
        let links = Self {
            folder: common.join("rust"),
            own,
            trade: Trade::default(),
            next: f64::NEG_INFINITY,
            sweep: f64::NEG_INFINITY,
            sent: 0,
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
        card.set("keeper", self.trade.keeper.as_str());
        let rows = |goods: &[(Item, u32)]| -> Variant { goods.iter().map(post::row).collect() };
        card.set("asks", rows(&self.trade.asks));
        card.set("gives", rows(&self.trade.gives));
        card.set("t", now);
        write_atomic(&self.card(), &card.to_json())
    }

    /// Пора ли заглянуть в общую папку: раз в три секунды. `clock` — секунды с запуска: часы системы переводят.
    pub fn is_due(&self, clock: f64) -> bool {
        clock >= self.next
    }

    /// Обновить свою карточку и ответить, какие соседи есть, по алфавиту их имён, и что сюда прилетело или вернулось.
    /// `home` — котики, которые играют здесь и никуда не летят. `trade` — чего ждёт здешний сосед, если это сейчас видно.
    pub fn step(&mut self, home: &[i64], trade: Option<Trade>, now: i64, clock: f64) -> Beat {
        self.next = clock + BEAT;
        if let Some(trade) = trade {
            self.trade = trade;
        }
        // Не записалось — попробуем в следующий раз, а соседи пока решат, что мир уснул.
        let _ = self.write(home.len(), now);
        if clock >= self.sweep {
            self.sweep = clock + SWEEP;
            self.forget(now);
        }
        Beat {
            sisters: self.neighbours(now),
            envelopes: self.collect(home, now),
        }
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

    /// Котик улетел: записать его рейс, пока он стучится к соседям. `is_paid` — рейс оплачен туда и обратно.
    pub fn send(&self, uid: i64, to: WorldId, is_paid: bool, now: i64) -> io::Result<()> {
        let mut flight = Variant::Dictionary(Default::default());
        flight.set("dest", to.as_str());
        flight.set("from", self.own.id.as_str());
        flight.set("name", self.own.name.as_str());
        flight.set("ret", is_paid);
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
        let trade = Trade {
            keeper: "Пломбир".into(),
            asks: vec![(Item::RUBBER, 16), (Item::GLASS, 8)],
            gives: vec![(Item::COAL, 200)],
        };
        assert!(home.is_due(0.));
        let first = home.step(&[1, 2], Some(trade.clone()), now, 0.);
        assert!(first.sisters.is_empty() && first.envelopes.is_empty());
        let mut snow =
            Links::open(&folder, own("snow", "Космосклон", Biome::Snow, 2), now).unwrap();
        assert!(!home.is_due(1.) && home.is_due(3.));

        // Чего ждёт сосед, видно не каждый раз: пока не видно, карточка помнит прошлое.
        let seen = home.step(&[1, 2], None, now, 3.).sisters;
        assert_eq!(seen.len(), 1);
        let there = &seen[0];
        assert_eq!((there.id.as_str(), &*there.name), ("snow", "Космосклон"));
        assert_eq!((there.biome, there.port, there.seats), (Biome::Snow, 2, 8));
        assert_eq!(there.hosts, ["snow.example.org:51164"]);
        assert_eq!((there.shut(1), &there.trade), (None, &Trade::default()));
        let murgrad = snow.step(&[], None, now, 0.).sisters.remove(0);
        assert_eq!((murgrad.players, murgrad.trade), (2, trade));

        // Рейс ждут только там, куда он летит, и один раз.
        home.send(77, there.id, true, now).unwrap();
        assert_eq!((home.arrivals())(77), None);
        let arrival = (snow.arrivals())(77).unwrap();
        assert_eq!((arrival.from.as_str(), &*arrival.name), ("home", "Мурград"));
        assert!(arrival.is_paid && (snow.arrivals())(77).is_none());
        // Прилетел слишком поздно — просто вошёл.
        home.send(77, there.id, true, now - FLIGHT - 5).unwrap();
        assert_eq!((snow.arrivals())(77), None);
        home.send(78, there.id, true, now - FLIGHT - 5).unwrap();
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
    fn addresses_are_names_or_numbers_with_a_port() {
        let list = hosts("a.example.org:51164|10.0.0.5:24642, a.example.org:51164").unwrap();
        assert_eq!(list, ["a.example.org:51164", "10.0.0.5:24642"]);
        assert_eq!(hosts("").unwrap(), Vec::<String>::new());
        for wrong in ["a.example.org", "a b:1", ":24642", "a.org:0", "a.org:99999"] {
            assert_eq!(hosts(wrong), None, "{wrong}");
        }
    }
}
