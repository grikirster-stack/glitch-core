//! Рыбки и расписки общие для всех окон. Не заменяем чужую запись старым балансом.
use mur_glitch_core::{profile::Profile, world::Purse};
use std::{
    fs::{self, File},
    io,
    path::Path,
};

const PURSE: &str = "purse.txt";

/// При показе можно взять уцелевшие строки, но поверх оборванной записи не пишем.
fn snapshot(own: &Path) -> io::Result<String> {
    let path = own.join(PURSE);
    let invalid = || io::Error::new(io::ErrorKind::InvalidData, "Кошелёк не читается");
    match path.symlink_metadata() {
        Err(err) if err.kind() == io::ErrorKind::NotFound => return Ok(String::new()),
        Err(err) => return Err(err),
        Ok(info) if info.is_file() => (),
        _ => return Err(invalid()),
    }
    let file = fs::read_to_string(path)?;
    let mut lines = file.lines();
    if !file.ends_with('\n') || lines.next().and_then(|v| v.parse::<i64>().ok()).is_none() {
        return Err(invalid());
    }
    let mut keys = std::collections::BTreeSet::new();
    for line in lines {
        let (key, value) = line.rsplit_once(' ').ok_or_else(invalid)?;
        if key.is_empty() || !keys.insert(key) || value.parse::<i64>().is_err() {
            return Err(invalid());
        }
    }
    Ok(file)
}

#[derive(Default)]
pub(crate) struct Wallet {
    last: String,
}

impl Wallet {
    pub(crate) fn open(&mut self, own: &Path, profile: &Profile) -> Purse {
        self.last = fs::read_to_string(own.join(PURSE)).unwrap_or_default();
        decode(&self.last, profile)
    }

    /// Записать кошелёк. В мастерской рыбок не считают, и писать там нечего.
    pub(crate) fn save(&mut self, own: &Path, profile: &Profile, purse: &Purse) -> io::Result<()> {
        let Some(fish) = purse.fish else {
            return Ok(());
        };
        let mut maps = purse.maps.clone();
        let shared = if let Some((account, shared)) = &purse.map {
            maps.insert(account.clone(), fish);
            *shared
        } else {
            fish
        };
        let mut file = format!("{}\n", shared - profile.fish);
        for (account, total) in maps {
            let diff = total - profile.maps.get(&account).copied().unwrap_or(0);
            if diff != 0 {
                if !account.starts_with("map_") || account.contains(['\r', '\n']) {
                    return Err(io::Error::other("Неверное имя карты"));
                }
                file += &format!("@{account} {diff}\n");
            }
        }
        for (key, total) in &purse.paid {
            if profile.paid.get(key) != Some(total) {
                if key.is_empty() || key.contains(['\n', '\r']) || key.starts_with("@map_") {
                    return Err(io::Error::other("Неверная расписка"));
                }
                file += &format!("{key} {total}\n");
            }
        }
        if file == self.last {
            return Ok(());
        }
        fs::create_dir_all(own)?;
        let guard = File::options()
            .create(true)
            .truncate(false)
            .read(true)
            .write(true)
            .open(own.join("purse.lock"))?;
        guard.try_lock()?;
        if snapshot(own)? != self.last {
            return Err(io::Error::other("Кошелёк изменился в другом окне"));
        }
        super::write_local(own, PURSE, &file)?;
        self.last = file;
        Ok(())
    }
}

#[cfg(test)]
pub(crate) fn purse(own: &Path, profile: &Profile) -> Purse {
    Wallet::default().open(own, profile)
}

/// Профиль Godot только читаем. Первая строка — изменение общих рыбок,
/// строки с @map_ — изменения отдельных карт. Остальные строки — общие расписки.
fn decode(file: &str, profile: &Profile) -> Purse {
    let mut lines = file.lines();
    let change = lines.next().and_then(|line| line.parse::<i64>().ok());
    let mut paid = profile.paid.clone();
    let mut maps = profile.maps.clone();
    for line in lines {
        let receipt = line.rsplit_once(' ');
        let receipt = receipt.and_then(|(key, total)| Some((key, total.parse().ok()?)));
        if let Some((key, total)) = receipt {
            if let Some(account) = key.strip_prefix('@').filter(|key| key.starts_with("map_")) {
                let base = profile.maps.get(account).copied().unwrap_or(0);
                maps.insert(account.to_owned(), base.saturating_add(total).max(0));
                continue;
            }
            let known = paid.entry(key.to_owned()).or_insert(total);
            *known = total.max(*known);
        }
    }
    let fish = profile.fish.saturating_add(change.unwrap_or(0));
    Purse {
        fish: Some(fish.max(0)),
        maps,
        paid,
        ..Purse::default()
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::{
        hash::{BuildHasher, RandomState},
        path::PathBuf,
    };

    fn folder() -> PathBuf {
        let id = RandomState::new().hash_one(std::process::id());
        let root = std::env::temp_dir().join(format!("mur-purse-{id:016x}"));
        fs::create_dir(&root).unwrap();
        root
    }

    #[test]
    fn an_old_window_cannot_refund_a_purchase_or_drop_a_receipt() {
        let root = folder();
        let mut profile = Profile::read(&Default::default());
        profile.fish = 150;
        fs::write(root.join(PURSE), "0\n@map_7 35\nкасса у озера 2\n").unwrap();
        let mut one = Wallet::default();
        let mut two = Wallet::default();
        let mut spent = one.open(&root, &profile);
        let mut stale = two.open(&root, &profile);
        spent.fish = Some(50);
        spent.paid.insert("новая расписка".into(), 100);
        one.save(&root, &profile, &spent).unwrap();
        // Во втором окне ничего не меняли, но сохранили мир ещё раз.
        two.save(&root, &profile, &stale).unwrap();
        assert_eq!(purse(&root, &profile), spent);
        stale.fish = Some(148);
        assert!(two.save(&root, &profile, &stale).is_err());
        assert_eq!(purse(&root, &profile), spent);
        let mut loaded = two.open(&root, &profile);
        loaded.map = Some(("map_7".into(), 50));
        loaded.fish = Some(31);
        two.save(&root, &profile, &loaded).unwrap();
        let back = purse(&root, &profile);
        assert_eq!((back.fish, back.maps["map_7"]), (Some(50), 31));
        assert_eq!(back.paid, spent.paid);
        fs::remove_dir_all(root).unwrap();
    }

    #[test]
    fn two_first_writes_and_retry_after_a_failed_write() {
        let root = folder();
        let mut profile = Profile::read(&Default::default());
        profile.fish = 120;
        let mut one = Wallet::default();
        let mut two = Wallet::default();
        let mut spend = one.open(&root, &profile);
        two.open(&root, &profile);
        spend.fish = Some(20);
        let guard = File::create(root.join("purse.lock")).unwrap();
        guard.try_lock().unwrap();
        assert!(one.save(&root, &profile, &spend).is_err());
        assert_eq!(purse(&root, &profile).fish, Some(120));
        drop(guard);
        one.save(&root, &profile, &spend).unwrap();
        assert!(two.save(&root, &profile, &spend).is_err());
        spend.fish = Some(23);
        one.save(&root, &profile, &spend).unwrap();
        assert_eq!(purse(&root, &profile).fish, Some(23));
        fs::remove_dir_all(root).unwrap();
    }

    #[test]
    fn do_not_replace_an_incomplete_wallet_or_write_a_broken_line() {
        let root = folder();
        let profile = Profile::read(&Default::default());
        let path = root.join(PURSE);
        let mut wallet = Wallet::default();
        for bad in [
            "",
            "-2",
            "?\n",
            "50\nreceipt",
            "50\nreceipt ?\n",
            "5\nreceipt 3\nreceipt 1\n",
        ] {
            fs::write(&path, bad).unwrap();
            let mut got = wallet.open(&root, &profile);
            got.fish = Some(40);
            assert!(wallet.save(&root, &profile, &got).is_err());
            assert_eq!(fs::read_to_string(&path).unwrap(), bad);
        }
        fs::write(&path, "1\n").unwrap();
        let mut got = wallet.open(&root, &profile);
        got.paid.insert("receipt\nnext".into(), 1);
        assert!(wallet.save(&root, &profile, &got).is_err());
        assert_eq!(fs::read_to_string(&path).unwrap(), "1\n");
        fs::remove_dir_all(root).unwrap();
    }
}
