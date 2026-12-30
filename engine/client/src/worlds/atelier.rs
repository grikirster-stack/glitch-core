//! Вышивка этой версии. Профиль Godot и общие настройки только читаем.
use super::{godot_folders, purse::Orders, settings, Wallet};
use mur_glitch_core::{atelier::Atelier, godot::ConfigFile};
use mur_glitch_core::{
    atelier::{
        gifts::{self, Gift},
        shop::Purchase,
        show::Score,
    },
    godot::Variant,
    profile::Profile,
};
use std::{
    fs::{self, File},
    hash::{BuildHasher, RandomState},
    io::{self, Write},
    path::Path,
};

const FILE: &str = "atelier.cfg";
const LOCK: &str = "atelier.lock";

fn invalid() -> io::Error {
    io::Error::new(io::ErrorKind::InvalidData, "Не удалось прочитать вышивку")
}

fn parse(bytes: &[u8]) -> io::Result<ConfigFile> {
    ConfigFile::parse(bytes).map_err(|_| invalid())
}

fn read(path: &Path, local: bool) -> io::Result<Option<ConfigFile>> {
    match path.symlink_metadata() {
        Err(e) if e.kind() == io::ErrorKind::NotFound => return Ok(None),
        Err(e) => return Err(e),
        Ok(info) if info.is_file() && (!local || info.len() <= 4096) => (),
        _ => return Err(invalid()),
    }
    let bytes = fs::read(path)?;
    let config = parse(&bytes)?;
    // В своём файле не затираем оборванный рисунок, дубликаты или поля будущей версии.
    if local && Atelier::read(&config).text().as_bytes() != bytes {
        return Err(invalid());
    }
    Ok(Some(config))
}

pub(super) fn original(godot: Option<&Path>) -> io::Result<ConfigFile> {
    for folder in godot_folders(godot) {
        // Как Profile.fetch, при обрыве записи в Godot смотрим соседний .tmp.
        let main = match read(&folder.join("profile.cfg"), false) {
            Ok(Some(profile)) => return Ok(profile),
            other => other,
        };
        if let Some(profile) = read(&folder.join("profile.cfg.tmp"), false)? {
            return Ok(profile);
        }
        let _ = main?;
    }
    Ok(ConfigFile::default())
}

/// Купленное в кошельке действует и без файла рисунков. Нитки света и фартук остаются прежними.
pub(super) fn cover(own: &Path, config: &mut ConfigFile) -> io::Result<()> {
    if let Some(saved) = read(&own.join(FILE), true)? {
        let mut local = Atelier::read(&saved);
        local.keep_unlocks(&Atelier::read(config));
        local.write(config);
    }
    let orders = Orders::read(own).unwrap_or_default();
    if orders.outfits > 0 || orders.spools > 0 {
        let mut state = Atelier::read(config);
        state.unlock(orders.spools, orders.outfits);
        state.write(config);
    }
    if orders.shine != 0 {
        let shine = Profile::read(config).shiny_threads | orders.shine;
        config.set("atelier", "shine", Variant::Int(i64::from(shine)));
    }
    Ok(())
}

pub(crate) fn load(own: &Path, godot: Option<&Path>) -> io::Result<Atelier> {
    Ok(Atelier::read(&load_config(own, godot)?))
}

/// Что ателье читает, когда его открывают.
pub(crate) struct Room {
    pub state: Atelier,
    pub score: Score,
    /// Номер наряда хозяйства. Ноль — без наряда.
    pub crew: usize,
    /// Узоры, которые прислали друзья.
    pub gifts: Vec<Gift>,
}

pub(crate) fn for_editor(own: &Path, godot: Option<&Path>) -> io::Result<Room> {
    let config = load_config(own, godot)?;
    let state = Atelier::read(&config);
    Ok(Room {
        crew: state.crew(&config),
        score: super::show::total(own, &config),
        gifts: gifts::read(&config),
        state,
    })
}

/// Принять узор друга или убрать лишний. Другое окно игры могло принять свой, поэтому список сперва
/// перечитываем. Лежит он вместе с настройками: файл рисунков прежние версии сверяют до последнего знака.
pub(crate) fn change_gifts<T>(
    own: &Path,
    godot: Option<&Path>,
    change: impl FnOnce(&mut Vec<Gift>) -> T,
) -> io::Result<(Vec<Gift>, T)> {
    let _guard = lock(own)?;
    let saved = gifts::read(&load_config(own, godot)?);
    let mut next = saved.clone();
    let answer = change(&mut next);
    if next != saved {
        let (section, field) = gifts::FIELD;
        super::set(own, section, field, gifts::save(&next))?;
    }
    Ok((next, answer))
}

pub(super) fn load_config(own: &Path, godot: Option<&Path>) -> io::Result<ConfigFile> {
    let mut config = original(godot)?;
    let legacy = Atelier::read(&config);
    config.cover(parse(&settings(own)?)?);
    let mut base = Atelier::read(&config);
    base.keep_unlocks(&legacy);
    base.write(&mut config);
    cover(own, &mut config)?;
    Ok(config)
}

pub(crate) fn save(
    own: &Path,
    godot: Option<&Path>,
    before: &Atelier,
    after: &Atelier,
) -> io::Result<()> {
    let _guard = lock(own)?;
    save_locked(own, godot, before, after)
}

/// Выбор хозяйства хранится отдельно от рисунка. Номер из старой игры
/// сохраняет силу до первого местного выбора, в том числе «без наряда».
pub(crate) fn next_crew(
    own: &Path,
    godot: Option<&Path>,
    state: &Atelier,
    current: usize,
) -> io::Result<usize> {
    let _guard = lock(own)?;
    let fresh = for_editor(own, godot)?;
    if fresh.crew != current || &fresh.state != state {
        return Err(io::Error::other("Наряд уже изменился"));
    }
    let next = fresh.state.next_crew(current);
    super::set(own, "atelier", "crew", Variant::Int(next as i64))?;
    Ok(next)
}

pub(super) fn lock(own: &Path) -> io::Result<File> {
    fs::create_dir_all(own)?;
    let lock = File::options()
        .create(true)
        .truncate(false)
        .read(true)
        .write(true)
        .open(own.join(LOCK))?;
    lock.try_lock()?;
    Ok(lock)
}

pub(crate) struct Deal {
    pub profile: Profile,
    pub state: Atelier,
    pub shine: u8,
    pub fish: i64,
}

/// Цена относится к конкретному наряду или нитке. Новое предложение требует нового нажатия.
pub(crate) fn buy(
    own: &Path,
    godot: Option<&Path>,
    before: &Atelier,
    shine: u8,
    what: Purchase,
) -> Result<Deal, String> {
    let fail = || String::from("Покупка не записалась. Попробуй ещё раз.");
    let price = before.price(what, shine)?;
    let _guard = lock(own).map_err(|_| fail())?;
    let config = load_config(own, godot).map_err(|_| fail())?;
    let profile = Profile::read(&config);
    let mut wallet = Wallet::default();
    let mut purse = wallet.open(own, &profile);
    let mut orders = Orders::read(own).map_err(|_| fail())?;
    let mut next = Atelier::read(&config);
    let mut actual = profile.shiny_threads;
    if &next != before || actual != shine || next.price(what, actual)? != price {
        return Err("Покупки изменились. Открой ателье ещё раз.".into());
    }
    let fish = purse.fish.as_mut().ok_or_else(fail)?;
    next.buy(what, &mut actual, fish)?;
    let fish = *fish;
    match what {
        Purchase::Spool => orders.spools = next.spools(),
        Purchase::Outfit => orders.outfits = next.outfits(),
        Purchase::Shine(kind) => orders.shine |= 1 << (kind - 1),
    }
    // Одно переименование подтверждает и оплату, и выдачу.
    wallet
        .write(own, &profile, &purse, orders)
        .map_err(|_| fail())?;
    Ok(Deal {
        profile,
        state: next,
        shine: actual,
        fish,
    })
}

fn save_locked(
    own: &Path,
    godot: Option<&Path>,
    before: &Atelier,
    after: &Atelier,
) -> io::Result<()> {
    // Пока рисовали, в Godot могли купить катушку или открыть новый наряд.
    // Изменение уже открытого рисунка в другом окне требует перечитать его.
    let current = load(own, godot)?;
    let mut expected = before.clone();
    expected.keep_unlocks(&current);
    if current != expected {
        return Err(io::Error::other("Вышивка изменилась в другом окне"));
    }
    let mut next = after.clone();
    next.keep_unlocks(&current);
    let text = next.text();
    let id = RandomState::new().hash_one(&text);
    let temp = own.join(format!("atelier-{id:016x}.new"));
    let mut file = File::create_new(&temp)?;
    let result = (|| {
        file.write_all(text.as_bytes())?;
        file.sync_all()?;
        drop(file);
        let verified = read(&temp, true)?.ok_or_else(invalid)?;
        if Atelier::read(&verified) != next {
            return Err(invalid());
        }
        fs::rename(&temp, own.join(FILE))
    })();
    if result.is_err() {
        let _ = fs::remove_file(temp);
    }
    result
}

#[cfg(test)]
mod tests {
    use super::*;
    use mur_glitch_core::atelier::Canvas::{Chest, Hat};
    use std::path::PathBuf;

    fn folder() -> PathBuf {
        let id = RandomState::new().hash_one(std::process::id());
        std::env::temp_dir().join(format!("mur-atelier-{id:016x}"))
    }

    #[test]
    fn one_write_buys_and_keeps_items_even_before_the_first_drawing() {
        let own = folder();
        fs::create_dir_all(&own).unwrap();
        let data = "[wallet]\nfish=160\nmap_23=60\n[atelier]\nlight=3\n";
        let cfg = own.join(crate::worlds::SETTINGS);
        fs::write(&cfg, data).unwrap();
        let start = load(&own, None).unwrap();
        let grab = |state: &Atelier, what| buy(&own, None, state, 0, what);
        let temp = own.join("purse.tmp");
        fs::create_dir(&temp).unwrap();
        assert!(grab(&start, Purchase::Spool).is_err());
        assert_eq!(load(&own, None).unwrap(), start);
        fs::remove_dir(temp).unwrap();
        let one = grab(&start, Purchase::Spool).unwrap();
        assert_eq!((one.fish, one.state.threads()), (150, 16));
        assert!(grab(&start, Purchase::Spool).is_err());
        let next = grab(&one.state, Purchase::Outfit).unwrap();
        assert_eq!((next.fish, next.state.outfits()), (50, 2));
        let done = grab(&next.state, Purchase::Shine(3)).unwrap();
        assert_eq!((done.fish, done.shine), (0, 4));
        assert!(!own.join(FILE).exists());
        assert_eq!(load(&own, None).unwrap(), done.state);
        let profile = crate::worlds::profile(&own, None);
        assert_eq!((profile.shiny_threads, profile.light_threads), (4, 3));
        let mut wallet = Wallet::default();
        let mut purse = wallet.open(&own, &profile);
        assert!(purse.paid.is_empty());
        assert_eq!((purse.fish, purse.maps["map_23"]), (Some(0), 60));
        purse.fish = Some(7);
        wallet.save(&own, &profile, &purse).unwrap();
        assert_eq!(load(&own, None).unwrap(), done.state);
        assert_eq!(crate::worlds::profile(&own, None).shiny_threads, 4);
        assert_eq!(fs::read_to_string(cfg).unwrap(), data);
        fs::remove_dir_all(own).unwrap();
    }

    #[test]
    fn balance_and_shine_follow_the_same_recovered_profile_as_the_drawing() {
        let root = folder();
        let own = root.join("worlds");
        let folder = root.join(crate::worlds::FOLDERS[0]);
        fs::create_dir_all(&folder).unwrap();
        let backup = folder.join("profile.cfg.tmp");
        let text = "[atelier]\nshine=1\nspools=1\n[wallet]\nfish=60\n";
        fs::write(&backup, text).unwrap();
        let profile = crate::worlds::profile(&own, Some(&root));
        assert_eq!((profile.shiny_threads, profile.fish), (1, 60));
        let state = load(&own, Some(&root)).unwrap();
        assert_eq!(state.spools(), 1);
        assert!(buy(&own, Some(&root), &state, 1, Purchase::Shine(1)).is_err());
        let next = buy(&own, Some(&root), &state, 1, Purchase::Spool).unwrap();
        assert_eq!((next.fish, next.shine), (45, 1));
        assert_eq!(fs::read_to_string(backup).unwrap(), text);
        fs::remove_dir_all(root).unwrap();
    }

    #[test]
    fn the_first_drawing_needs_no_profile_and_covers_only_the_wardrobe() {
        let own = folder();
        let blank = load(&own, None).unwrap();
        assert!(!own.exists());
        let mut drawn = blank.clone();
        assert_eq!(drawn.paint(Chest, 55, 15), Ok(true));
        assert_eq!(drawn.paint(Hat, 31, 4), Ok(true));
        save(&own, None, &blank, &drawn).unwrap();
        assert_eq!(load(&own, None).unwrap(), drawn);
        let mut config =
            parse(b"[atelier]\ncrew=2\nlight=129\nshine=5\n[access]\nsound=0\n").unwrap();
        let other = config.clone();
        cover(&own, &mut config).unwrap();
        assert_eq!(Atelier::read(&config), drawn);
        for (section, key, value) in other.values {
            assert_eq!(config.get(&section, &key), Some(&value));
        }
        save(&own, None, &drawn, &blank).unwrap();
        assert_eq!(load(&own, None).unwrap(), blank);
        fs::remove_dir_all(own).unwrap();
    }

    #[test]
    fn a_new_outfit_and_spools_survive_an_edit_in_progress() {
        let root = folder();
        let own = root.join("worlds");
        let [current, old] = crate::worlds::FOLDERS.map(|name| root.join(name));
        for dir in [&own, &old, &current] {
            fs::create_dir_all(dir).unwrap();
        }
        let open = || load(&own, Some(&root)).unwrap();
        fs::write(old.join("profile.cfg"), "[atelier]\nspools=1\n").unwrap();
        assert_eq!(open().spools(), 1);
        let temp = current.join("profile.cfg.tmp");
        fs::write(&temp, "[atelier]\nspools=2\n").unwrap();
        assert_eq!(open().spools(), 2);
        let settings = own.join(crate::worlds::SETTINGS);
        let local = format!("[atelier]\nhat=\"7{}\"\nlight=4\n", "0".repeat(31));
        fs::write(&settings, &local).unwrap();
        let initial = open();
        assert_eq!(initial.cells(Hat)[0], 7);
        let mut first = initial.clone();
        first.paint(Chest, 1, 3).unwrap();
        save(&own, Some(&root), &initial, &first).unwrap();
        let mut next = first.clone();
        next.paint(Chest, 0, 5).unwrap();
        let path = current.join("profile.cfg");
        let added = format!(
            "[atelier]\nspools=3\noutfits=2\nwardrobe=[\"\", \"a{}\"]\n",
            "0".repeat(55)
        );
        fs::write(&path, &added).unwrap();
        save(&own, Some(&root), &first, &next).unwrap();
        let mut saved = open();
        assert_eq!((saved.spools(), saved.outfits()), (3, 2));
        assert_eq!(saved.cells(Chest), next.cells(Chest));
        assert!(saved.wear(1));
        assert_eq!(saved.cells(Chest)[0], 10);
        assert_eq!(saved.cells(Hat)[0], 7);
        assert_eq!(fs::read_to_string(path).unwrap(), added);
        assert_eq!(fs::read_to_string(settings).unwrap(), local);
        assert_eq!(load(&own, None).unwrap().outfits(), 2);
        fs::remove_dir_all(root).unwrap();
    }

    #[test]
    fn a_lock_a_stale_drawing_or_an_unknown_field_prevents_replacement() {
        let own = folder();
        let blank = load(&own, None).unwrap();
        let mut mine = blank.clone();
        mine.paint(Chest, 2, 4).unwrap();
        save(&own, None, &blank, &mine).unwrap();
        let replace = || save(&own, None, &mine, &blank);
        let lock = File::options()
            .read(true)
            .write(true)
            .open(own.join(LOCK))
            .unwrap();
        lock.try_lock().unwrap();
        assert!(replace().is_err());
        drop(lock);
        assert!(save(&own, None, &blank, &blank).is_err());
        assert_eq!(load(&own, None).unwrap(), mine);
        let path = own.join(FILE);
        for text in [mine.text() + "crew=2\n", "[atelier]\nchest=\"".into()] {
            fs::write(&path, &text).unwrap();
            assert!(load(&own, None).is_err());
            assert!(replace().is_err());
            assert_eq!(fs::read_to_string(&path).unwrap(), text);
        }
        fs::remove_dir_all(own).unwrap();
    }
}
