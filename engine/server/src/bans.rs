//! Кому вход закрыт (ADR-014, слой 6 и § 3.9; scripts/net/ban_list.gd). Игра никого не выгоняет сама: слова она
//! обезвреживает, а «выгнать и не пускать» решает человек — владелец сервера. Его решение лежит в файле
//! `<папка миров>/moderation/bans.json`, том же, что пишет `constellation.py ban`:
//!
//! `{"version": 1, "bans": {"<метка>": {"until": 1790000000, "why": "травля", "t": 1789990000}}}`
//!
//! Метка для запрета — начало хэша от тайны папки миров и номера профиля. Она одна во всех мирах этой папки, а ника и
//! номера по ней не узнать. Владелец находит её в записях жалоб и решений модератора. В окно разговора и к модели она
//! не попадает: там у игрока своя метка, у каждого мира другая.

use crate::moderation::{secret, tag_of};
use mur_glitch_core::godot::Variant;
use std::{
    collections::BTreeMap,
    fs, io,
    path::{Path, PathBuf},
    time::{SystemTime, UNIX_EPOCH},
};

/// Больше файл не читаем: в нём одна строка на игрока.
const BANS_BYTES: u64 = 1 << 20;

#[derive(Clone)]
pub struct Bans {
    path: PathBuf,
    key: [u64; 2],
    /// Метка → до какой секунды Unix вход закрыт. Только действующие записи.
    until: BTreeMap<String, i64>,
    /// Когда файл менялся в прошлый раз: тот же файл заново не читаем.
    seen: Option<SystemTime>,
}

impl Bans {
    /// Список папки миров. Тайну для меток придумываем один раз и храним рядом.
    pub fn open(root: &Path) -> io::Result<Self> {
        let folder = root.join("moderation");
        fs::create_dir_all(&folder)?;
        Ok(Self {
            path: folder.join("bans.json"),
            key: secret(&folder.join("tag_secret.txt"))?,
            until: BTreeMap::new(),
            seen: None,
        })
    }

    pub fn path(&self) -> &Path {
        &self.path
    }

    /// Метка игрока для запрета входа.
    pub fn tag(&self, uid: i64) -> String {
        tag_of(self.key, uid)
    }

    /// Перечитать файл, если он поменялся. `true` — список стал другим. Файл пропал — запретов нет; не читается —
    /// остаётся прежний список.
    pub fn reload(&mut self, now: i64) -> bool {
        let modified = fs::metadata(&self.path)
            .and_then(|file| file.modified())
            .ok();
        if modified.is_some() && modified == self.seen {
            return false;
        }
        self.seen = modified;
        let fresh = match modified {
            None => BTreeMap::new(),
            Some(_) => match read(&self.path, now) {
                Some(fresh) => fresh,
                None => return false,
            },
        };
        let is_new = fresh != self.until;
        self.until = fresh;
        is_new
    }

    /// Закрыт ли вход игроку с этим номером профиля в эту секунду.
    pub fn is_barred(&self, uid: i64, now: i64) -> bool {
        uid != 0
            && self
                .until
                .get(&self.tag(uid))
                .is_some_and(|&until| until > now)
    }

    /// Кого не пускать, для сервера: копия списка. Срок проверяется по часам в миг стука.
    pub fn door(&self) -> impl Fn(i64) -> bool + Send + 'static {
        let (key, until) = (self.key, self.until.clone());
        move |uid| {
            let now = SystemTime::now().duration_since(UNIX_EPOCH);
            let now = now.map_or(0, |now| now.as_secs() as i64);
            uid != 0
                && until
                    .get(&tag_of(key, uid))
                    .is_some_and(|&until| until > now)
        }
    }

    /// Сколько запретов действует.
    pub fn len(&self) -> usize {
        self.until.len()
    }

    pub fn is_empty(&self) -> bool {
        self.until.is_empty()
    }
}

/// Годные и ещё действующие записи. `None` — файл не прочитался или это не список.
fn read(path: &Path, now: i64) -> Option<BTreeMap<String, i64>> {
    if fs::metadata(path).ok()?.len() > BANS_BYTES {
        return None;
    }
    let saved = Variant::from_json(&fs::read_to_string(path).ok()?)?;
    let mut out = BTreeMap::new();
    let Some(bans) = saved.get("bans") else {
        return Some(out);
    };
    for (tag, entry) in &bans.as_dictionary()?.0 {
        let Some(tag) = tag.as_str().filter(|tag| is_tag(tag)) else {
            continue;
        };
        let until = match entry.get("until") {
            Some(Variant::Int(until)) => *until,
            Some(Variant::Float(until)) if until.is_finite() => *until as i64,
            _ => continue,
        };
        if until > now {
            out.insert(tag.to_owned(), until);
        }
    }
    Some(out)
}

/// Похоже ли на метку: двенадцать знаков 0–9 и a–f.
fn is_tag(tag: &str) -> bool {
    tag.len() == 12
        && tag
            .bytes()
            .all(|b| b.is_ascii_digit() || (b'a'..=b'f').contains(&b))
}
