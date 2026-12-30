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

/// Чек ателье хранится рядом со списанием. В кошелёк гостя и в мир он не попадает.
#[derive(Clone, Copy, Default, PartialEq, Eq)]
pub(super) struct Orders {
    pub spools: i64,
    pub outfits: usize,
    pub shine: u8,
}

const SHOP: &str = "@atelier/";

impl Orders {
    pub(super) fn read(own: &Path) -> io::Result<Self> {
        Self::parse(&snapshot(own)?)
    }

    fn parse(file: &str) -> io::Result<Self> {
        let mut orders = Self::default();
        for row in file.lines().filter_map(|s| s.strip_prefix(SHOP)) {
            let bad = || io::Error::other("Не удалось прочитать покупки ателье");
            let (item, n) = row.split_once(' ').ok_or_else(bad)?;
            match item {
                "spools" => orders.spools = n.parse().map_err(|_| bad())?,
                "outfits" => orders.outfits = n.parse().map_err(|_| bad())?,
                "shine" => orders.shine = n.parse().map_err(|_| bad())?,
                _ => return Err(bad()),
            }
            if !(0..=24).contains(&orders.spools) || orders.outfits > 3 || orders.shine > 31 {
                return Err(bad());
            }
        }
        Ok(orders)
    }
}

#[derive(Default)]
pub(crate) struct Wallet {
    last: String,
}

/// Новая запись кошелька и та, которую она меняет. Положить её на диск можно и без самого кошелька.
pub(crate) struct Bill {
    before: String,
    after: String,
}

impl Bill {
    /// Чужую запись не трогаем: сверяемся с диском под замком.
    pub(super) fn pay(&self, own: &Path) -> io::Result<()> {
        fs::create_dir_all(own)?;
        let guard = File::options()
            .create(true)
            .truncate(false)
            .read(true)
            .write(true)
            .open(own.join("purse.lock"))?;
        guard.try_lock()?;
        if snapshot(own)? != self.before {
            return Err(io::Error::new(
                io::ErrorKind::AlreadyExists,
                "Кошелёк изменился в другом окне",
            ));
        }
        super::write_local(own, PURSE, &self.after)
    }
}

/// Только независимые рассветы в одиночных мирах. Перенос расписки за
/// переплавку потребовал бы также пересчитать сумму в самом памятнике.
fn dawns(before: &Purse, after: &Purse, local: &Purse) -> Option<Purse> {
    if local.map.is_some() || before.maps != local.maps || before.maps != after.maps {
        return None;
    }
    let gained = after.fish?.checked_sub(before.fish?)?;
    if gained <= 0 || local.fish? <= before.fish? {
        return None;
    }
    let newer = |purse: &Purse| {
        purse.paid != before.paid
            && before.paid.keys().all(|key| purse.paid.contains_key(key))
            && purse.paid.iter().all(|(key, n)| {
                let old = before.paid.get(key);
                old == Some(n) || key.starts_with("dawn_") && *n > old.copied().unwrap_or(0)
            })
    };
    if !newer(after) || !newer(local) {
        return None;
    }
    let mut next = local.clone();
    for (key, n) in &after.paid {
        if before.paid.get(key) != Some(n) {
            if local.paid.get(key) != before.paid.get(key) {
                return None;
            }
            next.paid.insert(key.clone(), *n);
        }
    }
    next.fish = Some(local.fish?.checked_add(gained)?);
    Some(next)
}

impl Wallet {
    pub(crate) fn open(&mut self, own: &Path, profile: &Profile) -> Purse {
        self.last = fs::read_to_string(own.join(PURSE)).unwrap_or_default();
        decode(&self.last, profile)
    }

    /// Записать кошелёк. В мастерской рыбок не считают, и писать там нечего.
    pub(crate) fn save(&mut self, own: &Path, profile: &Profile, purse: &Purse) -> io::Result<()> {
        let bill = self.bill(profile, purse)?;
        self.pay(own, bill)
    }

    /// Что записать. `None` — всё уже на диске. Покупки ателье остаются, какими были.
    pub(crate) fn bill(&self, profile: &Profile, purse: &Purse) -> io::Result<Option<Bill>> {
        if purse.fish.is_none() {
            return Ok(None);
        }
        self.draw(profile, purse, Orders::parse(&self.last)?)
    }

    /// Запись легла на диск: дальше сверяемся с ней.
    pub(crate) fn keep(&mut self, bill: Bill) {
        self.last = bill.after;
    }

    fn pay(&mut self, own: &Path, bill: Option<Bill>) -> io::Result<()> {
        if let Some(bill) = bill {
            bill.pay(own)?;
            self.keep(bill);
        }
        Ok(())
    }

    /// Во время сетевой партии кошелёк входит в общий снимок. Локальная
    /// поправка пропала бы при следующей сверке с хозяином.
    pub(crate) fn record(
        &mut self,
        own: &Path,
        profile: &Profile,
        purse: &mut Purse,
        online: bool,
    ) -> io::Result<()> {
        if online {
            self.save(own, profile, purse)
        } else {
            self.save_local(own, profile, purse)
        }
    }

    /// Во втором окне могли заработать рыбок в другом мире или купить вещь
    /// в ателье. Сверяемся с диском, прежде чем объединять независимые записи.
    fn save_local(&mut self, own: &Path, profile: &Profile, purse: &mut Purse) -> io::Result<()> {
        let conflict = match self.save(own, profile, purse) {
            Err(e) if e.kind() == io::ErrorKind::AlreadyExists => e,
            other => return other,
        };
        let latest = snapshot(own)?;
        let old = Orders::parse(&self.last)?;
        let new = Orders::parse(&latest)?;
        let before = decode(&self.last, profile);
        let after = decode(&latest, profile);
        let next = if old == new {
            dawns(&before, &after, purse).ok_or(conflict)?
        } else {
            if old.spools > new.spools
                || old.outfits > new.outfits
                || old.shine & !new.shine != 0
                || before.paid != after.paid
                || before.maps != after.maps
                || before.fish <= after.fish
            {
                return Err(conflict);
            }
            let cost = before.fish.unwrap() - after.fish.unwrap();
            let mut next = purse.clone();
            let shared = match &mut next.map {
                Some((_, balance)) => balance,
                None => next.fish.as_mut().unwrap(),
            };
            if *shared < cost {
                return Err(conflict);
            }
            *shared -= cost;
            next
        };
        // Повторная сверка под блокировкой. Если что-то снова поменялось,
        // оставляем исходный кошелёк и в памяти, и на диске.
        let mut wallet = Wallet { last: latest };
        wallet.save(own, profile, &next)?;
        *self = wallet;
        *purse = next;
        Ok(())
    }

    pub(super) fn write(
        &mut self,
        own: &Path,
        profile: &Profile,
        purse: &Purse,
        orders: Orders,
    ) -> io::Result<()> {
        let bill = self.draw(profile, purse, orders)?;
        self.pay(own, bill)
    }

    fn draw(
        &self,
        profile: &Profile,
        purse: &Purse,
        orders: Orders,
    ) -> io::Result<Option<Bill>> {
        let Some(fish) = purse.fish else {
            return Ok(None);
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
                if key.is_empty()
                    || key.contains(['\n', '\r'])
                    || key.starts_with("@map_")
                    || key.starts_with(SHOP)
                {
                    return Err(io::Error::other("Неверная расписка"));
                }
                file += &format!("{key} {total}\n");
            }
        }
        for (item, n) in [
            ("spools", orders.spools),
            ("outfits", orders.outfits as i64),
            ("shine", i64::from(orders.shine)),
        ] {
            if n > 0 {
                file += &format!("{SHOP}{item} {n}\n");
            }
        }
        let before = &self.last;
        Ok((file != *before).then(|| Bill {
            before: before.clone(),
            after: file,
        }))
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
        if line.starts_with(SHOP) {
            continue;
        }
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
    fn two_worlds_keep_both_dawns_and_retry_without_another_credit() {
        let root = folder();
        let mut profile = Profile::read(&Default::default());
        profile.fish = 100;
        let initial = "7\n@map_7 35\ndawn_11_0 2\n@atelier/spools 1\n";
        fs::write(root.join(PURSE), initial).unwrap();
        let (mut one, mut two) = (Wallet::default(), Wallet::default());
        let mut first = one.open(&root, &profile);
        let mut second = two.open(&root, &profile);
        // За рассвет дают три рыбки. В расписке лежит номер дня.
        first.fish = Some(110);
        first.earned = 3;
        first.paid.insert("dawn_11_0".into(), 3);
        second.fish = Some(110);
        second.earned = 3;
        second.paid.insert("dawn_22_0".into(), 2);
        one.save_local(&root, &profile, &mut first).unwrap();
        two.save_local(&root, &profile, &mut second).unwrap();
        assert_eq!(second.fish, Some(113));
        assert_eq!(second.earned, 3);
        assert_eq!(second.paid["dawn_11_0"], 3);
        assert_eq!(second.paid["dawn_22_0"], 2);
        let saved = snapshot(&root).unwrap();
        assert_eq!(two.last, saved);
        two.save_local(&root, &profile, &mut second).unwrap();
        assert_eq!(snapshot(&root).unwrap(), saved);
        let loaded = purse(&root, &profile);
        assert_eq!(loaded.fish, Some(113));
        assert_eq!(loaded.paid, second.paid);
        assert_eq!(loaded.maps["map_7"], 35);
        assert_eq!(Orders::read(&root).unwrap().spools, 1);
        fs::remove_dir_all(root).unwrap();
    }

    #[test]
    fn a_repeated_dawn_or_a_stale_purchase_changes_neither_wallet() {
        let root = folder();
        let mut profile = Profile::read(&Default::default());
        profile.fish = 100;
        let (mut one, mut two) = (Wallet::default(), Wallet::default());
        let mut first = one.open(&root, &profile);
        let mut purchase = two.open(&root, &profile);
        let before = two.last.clone();
        first.fish = Some(103);
        first.earned = 3;
        first.paid.insert("dawn_11_0".into(), 2);
        let duplicate = first.clone();
        one.save_local(&root, &profile, &mut first).unwrap();
        let saved = snapshot(&root).unwrap();
        purchase.fish = Some(60);
        for expected in [duplicate, purchase] {
            let mut attempted = expected.clone();
            assert!(two.save_local(&root, &profile, &mut attempted).is_err());
            assert_eq!(attempted, expected);
            assert_eq!(two.last, before);
            assert_eq!(snapshot(&root).unwrap(), saved);
        }
        fs::remove_dir_all(root).unwrap();
    }

    #[test]
    fn a_dawn_cannot_import_the_refund_for_another_statue() {
        let root = folder();
        let profile = Profile::read(&Default::default());
        let mut wallet = Wallet::default();
        let mut local = wallet.open(&root, &profile);
        local.fish = Some(profile.fish + 3);
        local.paid.insert("dawn_11_0".into(), 2);
        let before = local.clone();
        let refund = "40\ncash_11_300_0_statue_5 40\n";
        fs::write(root.join(PURSE), refund).unwrap();
        assert!(wallet.save_local(&root, &profile, &mut local).is_err());
        assert_eq!(local, before);
        assert_eq!(snapshot(&root).unwrap(), refund);
        fs::remove_dir_all(root).unwrap();
    }

    #[test]
    fn earnings_after_a_purchase_in_a_second_window() {
        let root = folder();
        let mut profile = Profile::read(&Default::default());
        profile.fish = 100;
        let mut world = Wallet::default();
        let mut purse = world.open(&root, &profile);
        let file = root.join(PURSE);
        fs::write(&file, "-10\n@atelier/spools 1\n").unwrap();
        purse.fish = Some(105);
        purse.paid.insert("за рассвет".into(), 5);
        world.save_local(&root, &profile, &mut purse).unwrap();
        assert_eq!(purse.fish, Some(95));
        world.save_local(&root, &profile, &mut purse).unwrap();
        assert_eq!(decode(&snapshot(&root).unwrap(), &profile), purse);
        assert_eq!(Orders::read(&root).unwrap().spools, 1);

        // На карте прибавка идёт на свой счёт, а покупка за общие рыбки.
        purse.map = Some(("map_1".into(), 95));
        purse.fish = Some(7);
        fs::write(&file, "-20\nза рассвет 5\n@atelier/spools 2\n").unwrap();
        world.save_local(&root, &profile, &mut purse).unwrap();
        assert_eq!((purse.fish, purse.skill_fish()), (Some(7), Some(80)));
        let record = "-70\n@map_1 7\nза рассвет 5\n@atelier/spools 2\n@atelier/shine 1\n";
        fs::write(&file, record).unwrap();
        purse.map.as_mut().unwrap().1 = 10;
        assert!(world.save_local(&root, &profile, &mut purse).is_err());
        assert_eq!(purse.skill_fish(), Some(10));
        assert_eq!(snapshot(&root).unwrap(), record);
        fs::remove_dir_all(root).unwrap();
    }

    #[test]
    fn a_bad_order_cannot_block_a_free_workshop_or_lose_an_unlock() {
        let root = folder();
        let profile = Profile::read(&Default::default());
        for rows in [
            "@atelier/shine 32\n",
            "@atelier/shine 7\n@atelier/shine 1\n",
        ] {
            let text = format!("100\n{rows}");
            fs::write(root.join(PURSE), &text).unwrap();
            let mut wallet = Wallet::default();
            let mut purse = wallet.open(&root, &profile);
            assert!(Orders::read(&root).is_err());
            purse.fish = Some(40);
            assert!(wallet.save_local(&root, &profile, &mut purse).is_err());
            purse.fish = None;
            wallet.save_local(&root, &profile, &mut purse).unwrap();
            assert_eq!(fs::read_to_string(root.join(PURSE)).unwrap(), text);
        }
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
