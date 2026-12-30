//! Что летит из мира в мир: груз котолётов, посылки соседям и плата за них.
//!
//! - `rust/cargo/<мир прилёта>/` — ящик с грузом: он летит за своим котиком;
//! - `rust/parcels/<мир прилёта>/` — почтовый ящик.
//!
//! Запись зовётся `<номер профиля>+<мир отлёта>+<время>+<номер>.json`. Забирает её тот, кто первым переименовал, и стирает,
//! когда всё роздано и мир записан: упадёт сервер посреди дела — запись найдётся снова.

use super::{cut, read_card, Links, NAME};
use crate::moderation::{read_json, write_atomic};
use mur_glitch_core::{
    catalog::Item,
    godot::Variant,
    inventory::Stack,
    world::{Barter, Letter, Load, Pay, WorldId},
};
use std::{fs, io, path::PathBuf};

const CARGO: &str = "cargo";
const PARCELS: &str = "parcels";
/// Груз ждёт столько секунд. Мир прилёта молчит столько же — груз возвращается. А если котик уже дома, хватит и этих:
/// живой мир забирает груз за три.
const WAITS: i64 = 12 * 3600;
const HASTE: i64 = 20;
/// Записей в ящике, вещей в стопке и букв в нике — не больше.
const LOADS: usize = 64;
const COUNT: i64 = 999;
const NICK: usize = 16;

/// Письмо из общей папки. Второй раз его никто не возьмёт: запись застолблена.
#[derive(Clone, Debug, PartialEq)]
pub struct Envelope {
    pub letter: Letter,
    /// В том мире груз не забрали, и он вернулся.
    pub is_back: bool,
    /// `None` — из этого мира письмо и не улетало.
    path: Option<PathBuf>,
}

impl From<Letter> for Envelope {
    fn from(letter: Letter) -> Self {
        Self {
            letter,
            is_back: false,
            path: None,
        }
    }
}

impl Envelope {
    fn read(path: PathBuf, is_back: bool) -> Option<Self> {
        let from = path.file_name()?.to_str()?.split('+').nth(1)?;
        let from = WorldId::named(from)?;
        let file = read_json(&path)?;
        let title = cut(file.text("name", ""), NAME);
        let title = if title.is_empty() {
            from.as_str().into()
        } else {
            title
        };
        let load = read(&file)?;
        Some(Self {
            letter: Letter { from, title, load },
            is_back,
            path: Some(path),
        })
    }

    /// Строка для журнала. Кому это пришло, в нём не пишут.
    pub fn journal(&self) -> Option<String> {
        self.path.as_ref()?;
        let title = &self.letter.title;
        Some(match self.letter.load {
            Load::Cargo(..) if self.is_back => {
                format!("груз из мира «{title}» не забрали, он вернулся")
            }
            Load::Cargo(..) => format!("груз из мира «{title}» — в трюме"),
            Load::Parcel { .. } => format!("посылка почтой из мира «{title}» — соседу"),
            Load::Payment(..) => format!("плата из мира «{title}» — в почтовый ящик"),
        })
    }
}

/// Вещь и сколько её. В файле — ключ вещи, а не номер: в другой сборке номера могут быть другими.
pub(super) fn row(&(item, count): &(Item, u32)) -> Variant {
    let row = [Variant::from(item.key()), i64::from(count).into()];
    row.into_iter().collect()
}

fn stack(row: &Variant) -> Option<Stack> {
    let row = row.as_array()?;
    let number = |i: usize| row.get(i).and_then(Variant::as_int);
    let item = Item::from_key(row.first()?.as_str()?)?;
    let count = number(1)?.clamp(1, COUNT) as u32;
    Some(Stack::with_dna(item, count, number(2).unwrap_or(0)))
}

/// Номер профиля того, кому или чьё это. У посылки соседу такого нет.
fn owner(load: &Load) -> i64 {
    match load {
        Load::Cargo(uid, _) | Load::Payment(uid, _) => *uid,
        Load::Parcel { .. } => 0,
    }
}

fn write(load: &Load) -> Variant {
    let mut file = Variant::Dictionary(Default::default());
    match load {
        Load::Cargo(uid, cargo) => {
            let line = |stack: &Stack| -> Variant {
                let line = [stack.item.key().into(), i64::from(stack.count).into()];
                let memory = Some(stack.dna).filter(|&dna| dna != 0);
                line.into_iter().chain(memory.map(Variant::from)).collect()
            };
            file.set("uid", *uid);
            file.set("items", cargo.iter().map(line).collect::<Variant>());
        }
        Load::Parcel { nick, goods, back } => {
            file.set("nick", &**nick);
            file.set("goods", row(goods));
            let back = back.map(|(uid, Barter { item, count, fish })| {
                let mut back = Variant::Dictionary(Default::default());
                back.set("uid", uid);
                back.set("goods", row(&(item, count)));
                back.set("fish", i64::from(fish));
                back
            });
            file.set_or_drop("back", back);
        }
        Load::Payment(uid, pay) => {
            file.set("uid", *uid);
            match *pay {
                Pay::Goods(item, count) => file.set("goods", row(&(item, count))),
                Pay::Fish(fish) => file.set("fish", i64::from(fish)),
            }
        }
    }
    file
}

fn read(file: &Variant) -> Option<Load> {
    let uid = |file: &Variant| Some(file.int("uid", 0)).filter(|&uid| uid != 0);
    let fish = |file: &Variant| Some(file.int("fish", 0).clamp(0, 99)).filter(|&fish| fish > 0);
    let goods = |file: &Variant| {
        let stack = stack(file.get("goods")?)?;
        Some((stack.item, stack.count))
    };
    if file.get("items").is_some() {
        let cargo = file.list("items").iter().filter_map(stack);
        return Some(Load::Cargo(uid(file)?, cargo.collect()));
    }
    if file.get("nick").is_some() {
        let back = |back: &Variant| {
            let ((item, count), fish) = (goods(back)?, fish(back)? as i32);
            Some((uid(back)?, Barter { item, count, fish }))
        };
        return Some(Load::Parcel {
            nick: cut(file.text("nick", ""), NICK),
            goods: goods(file)?,
            back: file.get("back").and_then(back),
        });
    }
    let goods = goods(file).map(|(item, count)| Pay::Goods(item, count));
    let pay = goods.or_else(|| Some(Pay::Fish(fish(file)? as i32)))?;
    Some(Load::Payment(uid(file)?, pay))
}

impl Links {
    fn letters(&self, kind: &str, to: WorldId) -> PathBuf {
        self.folder.join(kind).join(to.as_str())
    }

    /// Отправить в тот мир. `Err` — не улетело, и всё остаётся здесь.
    pub fn dispatch(&mut self, to: WorldId, load: &Load, now: i64) -> io::Result<()> {
        let folder = self.letters(
            match load {
                Load::Cargo(..) => CARGO,
                Load::Parcel { .. } | Load::Payment(..) => PARCELS,
            },
            to,
        );
        fs::create_dir_all(&folder)?;
        let files = fs::read_dir(&folder)?.filter_map(|file| Some(file.ok()?.path()));
        let is_free = |path: &PathBuf| path.extension().is_some_and(|kind| kind == "json");
        // Плату там ждут, а груз и посылки могут давно не забирать.
        let is_paid = matches!(load, Load::Payment(..));
        if !is_paid && files.filter(is_free).count() >= LOADS {
            return Err(io::Error::other("там давно ничего не забирают"));
        }
        let mut file = write(load);
        file.set("name", self.own.name.as_str());
        file.set("t", now);
        // «+» в имени мира не бывает: по нему возврат узнаёт свой груз.
        self.sent += 1;
        let (uid, own, number) = (owner(load), self.own.id.as_str(), self.sent);
        let name = format!("{uid}+{own}+{now}+{number}.json");
        write_atomic(&folder.join(name), &file.to_json())
    }

    /// Что сюда прилетело и что вернулось.
    pub(super) fn collect(&mut self, home: &[i64], now: i64) -> Vec<Envelope> {
        let own = self.own.id;
        let mut envelopes = self.claim(PARCELS, own, false, |_| true);
        envelopes.extend(self.claim(CARGO, own, false, |_| true));
        envelopes.extend(self.reclaim(home, now));
        envelopes
    }

    /// Застолбить записи из ящика этого мира: переименовать удаётся только одному. `is_ours` смотрит на имя записи.
    fn claim(
        &mut self,
        kind: &str,
        to: WorldId,
        is_back: bool,
        is_ours: impl Fn(&str) -> bool,
    ) -> Vec<Envelope> {
        let folder = self.letters(kind, to);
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
        let envelopes = paths.into_iter();
        let envelopes = envelopes.filter_map(|path| Envelope::read(path, is_back));
        let envelopes: Vec<Envelope> = envelopes.collect();
        let paths = envelopes
            .iter()
            .filter_map(|envelope| envelope.path.clone());
        self.taken.extend(paths);
        envelopes
    }

    /// Груз отсюда, который не забрали: тот мир двенадцать часов не подаёт признаков жизни, или котик туда не долетел и
    /// снова играет дома.
    fn reclaim(&mut self, home: &[i64], now: i64) -> Vec<Envelope> {
        let ships = fs::read_dir(self.folder.join(CARGO)).into_iter().flatten();
        let ships = ships.filter_map(|ship| ship.ok()?.file_name().into_string().ok());
        let ships = ships.filter_map(|ship| WorldId::named(&ship));
        let ships: Vec<WorldId> = ships.filter(|&ship| ship != self.own.id).collect();
        let own = self.own.id;
        let is_due = |name: &str, is_gone: bool| {
            let mut parts = name.trim_end_matches(".json").split('+');
            let uid = parts.next().and_then(|uid| uid.parse::<i64>().ok());
            let is_ours = parts.next() == Some(own.as_str());
            let since = parts.next().and_then(|since| since.parse::<i64>().ok());
            let waits = now - since.unwrap_or(now);
            let is_home = uid.is_some_and(|uid| home.contains(&uid));
            is_ours && (is_home && waits >= HASTE || is_gone && waits >= WAITS)
        };
        let mut envelopes = Vec::new();
        for ship in ships {
            let card = format!("{}.json", ship.as_str());
            let card = self.folder.join("worlds").join(card);
            let seen = read_card(&card, ship.as_str()).map_or(0, |(_, at)| at);
            let is_gone = now - seen >= WAITS;
            envelopes.extend(self.claim(CARGO, ship, true, |name| is_due(name, is_gone)));
        }
        envelopes
    }

    /// Всё роздано, и мир записан.
    pub fn done(&mut self, envelope: &Envelope) {
        if let Some(path) = &envelope.path {
            let _ = fs::remove_file(path);
            self.taken.remove(path);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::{super::Own, *};
    use mur_glitch_core::terrain::Biome;
    use std::path::Path;

    fn own(name: &str, title: &str, biome: Biome, port: u16) -> Own {
        Own {
            id: WorldId::named(name).unwrap(),
            name: title.into(),
            biome,
            port,
            hosts: Vec::new(),
            seats: 8,
        }
    }

    fn folder(name: &str) -> PathBuf {
        let folder = std::env::temp_dir().join(format!("mur-{name}-{}", std::process::id()));
        let _ = fs::remove_dir_all(&folder);
        folder
    }

    fn look(links: &mut Links, home: &[i64], now: i64, clock: f64) -> Vec<Envelope> {
        links.step(home, None, now, clock).envelopes
    }

    fn is_empty(folder: &Path) -> bool {
        fs::read_dir(folder).unwrap().next().is_none()
    }

    #[test]
    fn cargo_lands_once_and_comes_back_when_nobody_takes_it() {
        let folder = folder("cargo");
        let now = crate::unix_now();
        let open = |own: Own| Links::open(&folder, own, now).unwrap();
        let home_card = own("home", "Мурград", Biome::Meadow, 1);
        let snow_card = own("snow", "Космосклон", Biome::Snow, 2);
        let to = snow_card.id;
        let mut home = open(home_card);
        let mut snow = open(snow_card.clone());
        // Семечко помнит своё дерево и в другом мире.
        let seed = Stack::with_dna(Item::SEED_APPLE, 2, 0x7fff_ffff_ffff);
        let cargo = Load::Cargo(77, vec![Stack::new(Item::RUBBER, 6), seed]);
        home.dispatch(to, &cargo, now).unwrap();
        assert!(look(&mut home, &[], now, 0.).is_empty());
        let landed = look(&mut snow, &[], now, 0.);
        let [envelope] = &landed[..] else {
            panic!("{landed:?}");
        };
        assert!(!envelope.is_back);
        let letter = Letter {
            from: home.own.id,
            title: "Мурград".into(),
            load: cargo.clone(),
        };
        assert_eq!(envelope.letter, letter);
        // Пока мир не записан, запись цела, но второй раз её не отдают. Упал сервер — она найдётся снова.
        assert!(look(&mut snow, &[], now, 3.).is_empty());
        let mut snow = open(snow_card.clone());
        let again = look(&mut snow, &[], now, 0.);
        assert_eq!(again, landed);
        snow.done(&again[0]);
        let mut snow = open(snow_card);
        assert!(look(&mut snow, &[], now, 0.).is_empty());

        // Тот мир замолчал: через двенадцать часов груз возвращается, но только свой.
        home.dispatch(to, &cargo, now).unwrap();
        snow.sleep();
        assert!(look(&mut home, &[78], now + WAITS - 1, 60.).is_empty());
        let mut other = open(own("yard", "Двор", Biome::Mountains, 3));
        assert!(look(&mut other, &[77], now + WAITS, 0.).is_empty());
        let back = look(&mut home, &[], now + WAITS, 120.);
        assert_eq!((back.len(), back[0].is_back), (1, true));
        assert_eq!(back[0].letter, letter);
        home.done(&back[0]);
        let box_there = home.letters(CARGO, to);
        assert!(is_empty(&box_there));

        // Котик не долетел и снова дома: груз возвращается сразу, как станет ясно, что его там не взяли.
        home.dispatch(to, &cargo, now).unwrap();
        assert!(look(&mut home, &[77], now + HASTE - 1, 180.).is_empty());
        let back = look(&mut home, &[77], now + HASTE, 183.);
        assert_eq!((back.len(), &back[0].letter), (1, &letter));
        home.done(&back[0]);
        assert!(is_empty(&box_there));

        // Живой мир свой груз не отдаёт, а переполненный ящик новый не берёт.
        for _ in 0..LOADS {
            home.dispatch(to, &cargo, now).unwrap();
        }
        assert!(home.dispatch(to, &cargo, now).is_err());
        let later = now + 2 * WAITS;
        assert_eq!(look(&mut snow, &[], later, 100.).len(), LOADS);
        home.dispatch(to, &cargo, now).unwrap();
        assert!(look(&mut home, &[], later, 240.).is_empty());
        let _ = fs::remove_dir_all(&folder);
    }

    #[test]
    fn mail_brings_parcels_and_pays_for_them() {
        let folder = folder("mail");
        let now = crate::unix_now();
        let open = |own: Own| Links::open(&folder, own, now).unwrap();
        let mut home = open(own("home", "Мурград", Biome::Meadow, 1));
        let mut snow = open(own("snow", "Космосклон", Biome::Snow, 2));
        let (home_id, snow_id) = (home.own.id, snow.own.id);
        let barter = Barter {
            item: Item::COAL,
            count: 10,
            fish: 2,
        };
        let parcel = |nick: &str, back| Load::Parcel {
            nick: nick.into(),
            goods: (Item::RUBBER, 10),
            back,
        };
        let parcels = [parcel("Мура", Some((77, barter))), parcel("Барсик", None)];
        for parcel in &parcels {
            home.dispatch(snow_id, parcel, now).unwrap();
        }
        let loads = |envelopes: Vec<Envelope>| -> Vec<Load> {
            let loads = envelopes.into_iter().map(|envelope| envelope.letter.load);
            loads.collect()
        };
        let landed = look(&mut snow, &[], now, 0.);
        let from = |envelope: &Envelope| (envelope.letter.from, envelope.letter.title.clone());
        assert_eq!(from(&landed[0]), (home_id, "Мурград".into()));
        for envelope in &landed {
            snow.done(envelope);
        }
        assert!(is_empty(&snow.letters(PARCELS, snow_id)));
        assert_eq!(loads(landed), parcels);

        // Две платы одному котику в одну секунду — две записи.
        let payments = [
            Load::Payment(77, Pay::Goods(Item::COAL, 10)),
            Load::Payment(77, Pay::Fish(2)),
        ];
        for payment in &payments {
            snow.dispatch(home_id, payment, now).unwrap();
        }
        assert_eq!(loads(look(&mut home, &[], now, 0.)), payments);

        // Почты за чужой счёт не бывает: кривые записи никому не отдают.
        let strange = folder.join("rust").join(PARCELS).join("home");
        for (name, text) in [
            ("1+snow+1+1.json", r#"{"uid":77}"#),
            ("1+snow+1+2.json", r#"{"uid":0,"fish":3}"#),
            (
                "1+snow+1+3.json",
                r#"{"nick":"Мура","goods":["ТАКОГО НЕТ",1]}"#,
            ),
            ("безымянная.json", r#"{"uid":77,"fish":3}"#),
        ] {
            fs::write(strange.join(name), text).unwrap();
        }
        assert!(look(&mut home, &[], now, 3.).is_empty());

        // Посылки в мир, где их не забирают, со временем не берут, а плату берут всегда.
        for _ in 0..LOADS {
            home.dispatch(snow_id, &parcels[1], now).unwrap();
        }
        assert!(home.dispatch(snow_id, &parcels[1], now).is_err());
        home.dispatch(snow_id, &payments[1], now).unwrap();
        let _ = fs::remove_dir_all(&folder);
    }
}
