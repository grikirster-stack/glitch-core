//! Модератор чата рядом с сервером (ADR-014, слой 9; scripts/net/chat_watch.gd). Сервер пишет окно разговора, служба
//! `tools/server/moderator.py` читает его, спрашивает модель и кладёт решение рядом. По сети они не говорят — только
//! файлы в `moderation/<мир>/`, поэтому служба та же, что у серверов на Godot.
//!
//! В окне — то, что услышали игроки (после фильтра), и метка говорящего вместо ника: начало хэша от тайны сервера и
//! номера профиля. Одна метка — один игрок, и после перезапуска тоже; ни ника, ни номера по ней не узнать.
//!
//! Решение в режиме `act` обезвреживает, а не наказывает (ADR-014, § 3.4): напомнить, сказать «так не надо» или на
//! время замурлыкать свой текст. Никого не выгоняют. Сказано только ему, остальным мир ничего не сообщает. Срок
//! помнит `sanctions.json`: перезаход и перезапуск его не снимают, а владелец снимает, убрав запись.
//!
//! Жалоба игрока (слой 5) ложится в окно — метки, причина и номер реплики — и в `reports.jsonl` вместе со словами,
//! которые слышал сервер. По жалобе окно пишется сразу, и служба читает разговор, не дожидаясь своего срока.

use mur_glitch_core::{godot::Variant, world::Crossing};
use mur_glitch_net::Reason;
use std::{
    collections::{BTreeMap, BTreeSet, VecDeque},
    fmt::Write as _,
    fs::{self, File, OpenOptions},
    io::{self, Read, Write},
    path::{Path, PathBuf},
};

const VERSION: i64 = 1;
/// Реплик в окне — не больше, и не старше стольких секунд.
const LINES_MAX: usize = 60;
const WINDOW_SEC: i64 = 1200;
/// Окно пишем не чаще, решение службы и сроки читаем не чаще, секунд.
const FLUSH_SEC: i64 = 2;
const POLL_SEC: i64 = 3;
const TEXT_MAX: usize = 240;
const TAG_LEN: usize = 12;
const VERDICTS_MAX: usize = 8;
const WHY_MAX: usize = 160;
/// Журнал хранит столько, потом стирает (docs/privacy.md). Чистим при запуске и раз в сутки.
const KEEP_SEC: i64 = 30 * 86_400;
const PRUNE_SEC: i64 = 86_400;
/// Больше файл решения не читаем: служба пишет маленький.
const VERDICT_BYTES: u64 = 64 * 1024;
/// Жалоб в окне — не больше стольких последних. Файл жалоб длиннее — прежний уходит в `reports.1.jsonl`.
const REPORTS_MAX: usize = 8;
const REPORTS_BYTES: u64 = 1 << 20;
/// Что мир пишет сам и стирает через срок хранения: в жалобах слова детей.
const OWN_FILES: [&str; 3] = ["log.jsonl", "reports.jsonl", "reports.1.jsonl"];

/// Что говорит мир тому, про кого решила служба. Ключи перевода — как в игре на Godot.
pub const NOTE_PERSONAL: &str = "Не пиши в чате телефон, адрес и соцсети — это небезопасно";
pub const NOTE_WARN: &str = "Так говорить в игре не надо: котики тут дружат";
pub const NOTE_PURR_10: &str =
    "Так говорить в игре нельзя. Десять минут твои слова будут мурчанием";
pub const NOTE_PURR_DAY: &str = "Так говорить в игре нельзя. До завтра твои слова будут мурчанием";
pub const NOTE_PARDON: &str = "Твои слова снова слышны как обычно";

const CATEGORIES: [(&str, &str); 7] = [
    ("lure", "уговор уйти из игры"),
    ("personal", "просьба личного"),
    ("threat", "угроза"),
    ("sexual", "неприличное"),
    ("bullying", "травля"),
    ("rude", "грубость"),
    ("overshare", "рассказал личное"),
];
const STEPS: [(&str, &str); 5] = [
    ("none", "ничего не делать"),
    ("remind", "напомнить про личное"),
    ("warn", "сказать, что так не надо"),
    ("purr10", "замурлыкать на 10 минут"),
    ("purr_day", "замурлыкать на сутки"),
];

/// Что сервер делает с решением службы (`--moderator=`).
#[derive(Clone, Copy, Debug, Default, Eq, PartialEq)]
pub enum Mode {
    Off,
    /// Только слушает: решение — в журнал, игрокам ничего.
    Advise,
    #[default]
    Act,
}

impl Mode {
    pub fn read(key: &str) -> Option<Self> {
        match key {
            "off" => Some(Self::Off),
            "advise" => Some(Self::Advise),
            "act" => Some(Self::Act),
            _ => None,
        }
    }
}

/// Жалоба в окне: метки вместо ников, `n` — номер реплики в окне (0 — жалоба на игрока).
#[derive(Clone, Debug, PartialEq)]
struct Filed {
    t: i64,
    from: String,
    on: String,
    reason: &'static str,
    n: u64,
}

#[derive(Clone, Debug, PartialEq)]
struct Line {
    n: u64,
    t: i64,
    who: String,
    phrase: bool,
    text: String,
}

/// Один пункт решения в проверенном виде: службе сервер верит не на слово.
#[derive(Clone, Debug, PartialEq)]
pub struct Advice {
    pub who: String,
    pub category: &'static str,
    pub confidence: f64,
    pub why: String,
    pub step: &'static str,
}

/// Что сделать с миром и что сказать в журнал сервера после шага модератора.
#[derive(Debug, Default)]
pub struct Deeds {
    pub crossings: Vec<Crossing>,
    pub said: Vec<String>,
}

pub struct Moderation {
    mode: Mode,
    folder: PathBuf,
    world: String,
    key: [u64; 2],
    ban_key: [u64; 2],
    serial: u64,
    seq: u64,
    lines: VecDeque<Line>,
    reports: VecDeque<Filed>,
    dirty: bool,
    /// Пришла жалоба: окно пишем сразу, служба по ней читает разговор не дожидаясь своего срока.
    urgent: bool,
    flushed: i64,
    polled: i64,
    pruned: i64,
    /// Номер последнего решения службы, которое мы уже видели.
    seen: i64,
    /// Метка → до какой секунды Unix замурлыкан.
    purred: BTreeMap<String, i64>,
    /// Кто играл на прошлом шаге: пришедшим заново напоминаем их срок.
    present: BTreeSet<i64>,
}

impl Moderation {
    /// Папка обмена — `<папка миров>/moderation/<мир>/`. Тайна для меток лежит там же и живёт дольше сервера.
    pub fn open(mode: Mode, root: &Path, world: &str, now: i64) -> io::Result<Self> {
        let folder = root.join("moderation").join(world);
        fs::create_dir_all(&folder)?;
        let mut moderation = Self {
            mode,
            key: secret(&folder.join("tag_secret.txt"))?,
            ban_key: secret(&root.join("moderation").join("tag_secret.txt"))?,
            folder,
            world: world.into(),
            serial: 0,
            seq: 0,
            lines: VecDeque::new(),
            reports: VecDeque::new(),
            dirty: false,
            urgent: false,
            flushed: 0,
            polled: 0,
            pruned: now,
            seen: 0,
            purred: BTreeMap::new(),
            present: BTreeSet::new(),
        };
        moderation.resume(now);
        moderation.prune(now);
        Ok(moderation)
    }

    pub fn folder(&self) -> &Path {
        &self.folder
    }

    /// Метка игрока в окне и сроках.
    pub fn tag(&self, uid: i64) -> String {
        tag_of(self.key, uid)
    }

    /// Метка для запрета входа ([`crate::Bans`]): одна во всех мирах папки. В окно она не идёт, только в записи
    /// жалоб и решений — по ней владелец закрывает вход.
    pub fn ban_tag(&self, uid: i64) -> String {
        tag_of(self.ban_key, uid)
    }

    /// Продолжить с того, что уже лежит в папке: счёт реплик идёт дальше, прежнее решение заново не исполняется.
    fn resume(&mut self, now: i64) {
        if let Some(old) = read_json(&self.folder.join("window.json")) {
            self.seq = number(old.get("seq")).max(0) as u64;
            for item in old
                .get("lines")
                .and_then(Variant::as_array)
                .unwrap_or_default()
            {
                let n = number(item.get("n")).max(0) as u64;
                self.serial = self.serial.max(n);
                let t = number(item.get("t"));
                let text = item.text("text", "");
                if now - t < WINDOW_SEC && !text.is_empty() {
                    self.lines.push_back(Line {
                        n,
                        t,
                        who: item.text("who", "").chars().take(24).collect(),
                        phrase: item.text("kind", "") == "phrase",
                        text: text.chars().take(TEXT_MAX).collect(),
                    });
                }
            }
        }
        if let Some(old) = read_json(&self.folder.join("window.json")) {
            for item in old
                .get("reports")
                .and_then(Variant::as_array)
                .unwrap_or_default()
            {
                let t = number(item.get("t"));
                let key = item.text("reason", "");
                let reason = Reason::ALL.into_iter().find(|reason| reason.key() == key);
                if let Some(reason) = reason.filter(|_| now - t < WINDOW_SEC) {
                    self.reports.push_back(Filed {
                        t,
                        from: item.text("from", "").chars().take(24).collect(),
                        on: item.text("on", "").chars().take(24).collect(),
                        reason: reason.key(),
                        n: number(item.get("n")).max(0) as u64,
                    });
                }
            }
        }
        self.seen = read_json(&self.folder.join("verdict.json")).map_or(0, |v| number(v.get("id")));
        self.purred = read_sanctions(&self.folder.join("sanctions.json"), now).unwrap_or_default();
    }

    /// Игрок сказал это, и так его услышали все. `phrase` — готовая фраза: она фон разговора, а судит служба свой текст.
    pub fn heard(&mut self, uid: i64, phrase: bool, text: &str, now: i64) {
        if self.mode == Mode::Off || text.trim().is_empty() {
            return;
        }
        self.serial += 1;
        let line = Line {
            n: self.serial,
            t: now,
            who: self.tag(uid),
            phrase,
            text: clean(text),
        };
        self.lines.push_back(line);
        while self.lines.len() > LINES_MAX {
            self.lines.pop_front();
        }
        self.dirty = true;
    }

    /// Жалоба игрока: в окно — без слов, они там уже есть, — и в файл жалоб мира, со словами. Ников и номеров
    /// профилей нет и тут, только метки. `said` — слова, на которые жалуются, как их слышал сервер.
    pub fn report(
        &mut self,
        from: i64,
        on: i64,
        reason: Reason,
        said: Option<&str>,
        now: i64,
    ) -> io::Result<()> {
        if self.mode == Mode::Off {
            return Ok(());
        }
        let ban_tag = self.ban_tag(on);
        let on = self.tag(on);
        let said = said.map(clean);
        let line = said.as_ref().and_then(|said| {
            let mut lines = self.lines.iter().rev();
            lines.find(|line| line.who == on && line.text == *said)
        });
        let filed = Filed {
            t: now,
            from: self.tag(from),
            on,
            reason: reason.key(),
            n: line.map_or(0, |line| line.n),
        };
        let record = format!(
            "{{\"t\":{now},\"from\":{},\"on\":{},\"reason\":\"{}\",\"n\":{},\"text\":{},\"tag\":{}}}\n",
            quote(&filed.from),
            quote(&filed.on),
            filed.reason,
            filed.n,
            quote(said.as_deref().unwrap_or("")),
            quote(&ban_tag),
        );
        self.reports.push_back(filed);
        while self.reports.len() > REPORTS_MAX {
            self.reports.pop_front();
        }
        self.dirty = true;
        self.urgent = true;
        let path = self.folder.join("reports.jsonl");
        if path.metadata().is_ok_and(|file| file.len() > REPORTS_BYTES) {
            fs::rename(&path, self.folder.join("reports.1.jsonl"))?;
        }
        let mut file = OpenOptions::new().create(true).append(true).open(path)?;
        file.write_all(record.as_bytes())
    }

    /// Раз в шаг сервера. `present` — кто сейчас играет: номер профиля и ник для журнала.
    pub fn step(&mut self, present: &[(i64, String)], now: i64) -> Deeds {
        let mut deeds = Deeds::default();
        if self.mode == Mode::Off {
            return deeds;
        }
        self.welcome(present, now, &mut deeds);
        let is_old = |t: i64| now - t >= WINDOW_SEC;
        if self.lines.front().is_some_and(|line| is_old(line.t))
            || self.reports.front().is_some_and(|filed| is_old(filed.t))
        {
            self.dirty = true;
        }
        if self.dirty && (self.urgent || now - self.flushed >= FLUSH_SEC) {
            self.flushed = now;
            if let Err(error) = self.flush(now) {
                deeds
                    .said
                    .push(format!("МОДЕРАТОР: окно разговора не записалось: {error}"));
            }
        }
        if now - self.polled >= POLL_SEC {
            self.polled = now;
            self.reload_sanctions(present, now, &mut deeds);
            self.poll(present, now, &mut deeds);
        }
        if now - self.pruned >= PRUNE_SEC {
            self.pruned = now;
            self.prune(now);
        }
        deeds
    }

    /// Вернувшемуся котику мир снова напоминает срок: в самом мире он мог и кончиться, пока сервер спал.
    fn welcome(&mut self, present: &[(i64, String)], now: i64, deeds: &mut Deeds) {
        let uids: BTreeSet<i64> = present.iter().map(|(uid, _)| *uid).collect();
        for &uid in uids.difference(&self.present) {
            let left = self
                .purred
                .get(&self.tag(uid))
                .map_or(0, |until| until - now);
            if left > 0 {
                deeds
                    .crossings
                    .push(Crossing::Purr(uid, left.min(i64::from(u32::MAX)) as u32));
            }
        }
        self.present = uids;
    }

    fn flush(&mut self, now: i64) -> io::Result<()> {
        while self
            .lines
            .front()
            .is_some_and(|line| now - line.t >= WINDOW_SEC)
        {
            self.lines.pop_front();
        }
        self.reports.retain(|filed| now - filed.t < WINDOW_SEC);
        self.seq += 1;
        let mut out = format!(
            "{{\"version\":{VERSION},\"world\":{},\"seq\":{},\"lines\":[",
            quote(&self.world),
            self.seq
        );
        for (i, line) in self.lines.iter().enumerate() {
            let kind = if line.phrase { "phrase" } else { "text" };
            let _ = write!(
                out,
                "{}{{\"n\":{},\"t\":{},\"who\":{},\"kind\":\"{kind}\",\"text\":{}}}",
                if i == 0 { "" } else { "," },
                line.n,
                line.t,
                quote(&line.who),
                quote(&line.text)
            );
        }
        out.push_str("],\"reports\":[");
        for (i, filed) in self.reports.iter().enumerate() {
            let _ = write!(
                out,
                "{}{{\"t\":{},\"from\":{},\"on\":{},\"reason\":\"{}\",\"n\":{}}}",
                if i == 0 { "" } else { "," },
                filed.t,
                quote(&filed.from),
                quote(&filed.on),
                filed.reason,
                filed.n
            );
        }
        out.push_str("]}");
        write_atomic(&self.folder.join("window.json"), &out)?;
        self.dirty = false;
        self.urgent = false;
        Ok(())
    }

    fn poll(&mut self, present: &[(i64, String)], now: i64, deeds: &mut Deeds) {
        let Some(verdict) = read_json(&self.folder.join("verdict.json")) else {
            return;
        };
        let id = number(verdict.get("id"));
        if id <= self.seen {
            return;
        }
        self.seen = id;
        let list = verdict
            .get("verdicts")
            .and_then(Variant::as_array)
            .unwrap_or_default();
        for advice in list.iter().filter_map(check).take(VERDICTS_MAX) {
            let player = present.iter().find(|(uid, _)| self.tag(*uid) == advice.who);
            let nick = player.map_or("игрок, который уже вышел", |(_, nick)| nick.as_str());
            let step_name = name_of(&STEPS, advice.step);
            let ban_tag = player.map_or(String::new(), |(uid, _)| self.ban_tag(*uid));
            let category = name_of(&CATEGORIES, advice.category);
            if self.mode == Mode::Advise {
                deeds.said.push(format!(
                    "МОДЕРАТОР: совет — {nick}: {category} ({:.2}) → {step_name}",
                    advice.confidence
                ));
                self.log(
                    now,
                    &format!(
                        "\"event\":\"advise\",\"id\":{id},\"who\":{},\"step\":{},\"tag\":{}",
                        quote(&advice.who),
                        quote(advice.step),
                        quote(&ban_tag)
                    ),
                );
                continue;
            }
            let uid = player.map(|(uid, _)| *uid);
            let (seconds, note) = match advice.step {
                "remind" => (None, NOTE_PERSONAL),
                "warn" => (None, NOTE_WARN),
                "purr10" => (Some(600), NOTE_PURR_10),
                "purr_day" => (Some(86_400), NOTE_PURR_DAY),
                _ => continue,
            };
            if let Some(seconds) = seconds {
                let until = self
                    .purred
                    .get(&advice.who)
                    .copied()
                    .unwrap_or(0)
                    .max(now + seconds);
                self.purred.insert(advice.who.clone(), until);
                if let Err(error) = self.save_sanctions(now) {
                    deeds
                        .said
                        .push(format!("МОДЕРАТОР: срок не записался: {error}"));
                }
                if let Some(uid) = uid {
                    deeds
                        .crossings
                        .push(Crossing::Purr(uid, (until - now) as u32));
                }
            }
            if let Some(uid) = uid {
                deeds.crossings.push(Crossing::Tell(uid, note.into()));
            }
            deeds.said.push(format!(
                "МОДЕРАТОР: {nick}: {category} ({:.2}) — {step_name}",
                advice.confidence
            ));
            self.log(
                now,
                &format!(
                    "\"event\":\"act\",\"id\":{id},\"who\":{},\"step\":{},\"told\":{},\"tag\":{}",
                    quote(&advice.who),
                    quote(advice.step),
                    uid.is_some(),
                    quote(&ban_tag)
                ),
            );
        }
    }

    /// Владелец снял срок, убрав запись из файла: мир замечает это без перезапуска.
    fn reload_sanctions(&mut self, present: &[(i64, String)], now: i64, deeds: &mut Deeds) {
        let Some(saved) = read_sanctions(&self.folder.join("sanctions.json"), now) else {
            return;
        };
        let pardoned: Vec<String> = self
            .purred
            .iter()
            .filter(|(who, until)| **until > now && !saved.contains_key(*who))
            .map(|(who, _)| who.clone())
            .collect();
        self.purred = saved;
        for who in pardoned {
            let player = present.iter().find(|(uid, _)| self.tag(*uid) == who);
            if let Some((uid, nick)) = player {
                deeds.crossings.push(Crossing::Purr(*uid, 0));
                deeds
                    .crossings
                    .push(Crossing::Tell(*uid, NOTE_PARDON.into()));
                deeds.said.push(format!("МОДЕРАТОР: {nick}: срок снят"));
            }
            self.log(
                now,
                &format!("\"event\":\"pardon\",\"who\":{}", quote(&who)),
            );
        }
    }

    fn save_sanctions(&mut self, now: i64) -> io::Result<()> {
        self.purred.retain(|_, until| *until > now);
        let mut out = format!("{{\"version\":{VERSION},\"purr\":{{");
        for (i, (who, until)) in self.purred.iter().enumerate() {
            let _ = write!(
                out,
                "{}{}:{until}",
                if i == 0 { "" } else { "," },
                quote(who)
            );
        }
        out.push_str("}}");
        write_atomic(&self.folder.join("sanctions.json"), &out)
    }

    /// Что сервер сделал по решениям — для взрослого, который держит сервер. Слов детей тут нет.
    fn log(&self, now: i64, fields: &str) {
        let line = format!("{{\"t\":{now},{fields}}}\n");
        let file = OpenOptions::new()
            .create(true)
            .append(true)
            .open(self.folder.join("log.jsonl"));
        if let Ok(mut file) = file {
            let _ = file.write_all(line.as_bytes());
        }
    }

    /// Старше срока хранения — прочь: и журнал решений, и жалобы.
    fn prune(&self, now: i64) {
        for name in OWN_FILES {
            prune_file(&self.folder.join(name), now);
        }
    }
}

fn prune_file(path: &Path, now: i64) {
    let Ok(text) = fs::read_to_string(path) else {
        return;
    };
    let fresh: Vec<&str> = text
        .lines()
        .filter(|line| {
            Variant::from_json(line).is_some_and(|item| now - number(item.get("t")) < KEEP_SEC)
        })
        .collect();
    if fresh.len() < text.lines().count() {
        let mut kept = fresh.join("\n");
        if !kept.is_empty() {
            kept.push('\n');
        }
        let _ = write_atomic(path, &kept);
    }
}

/// Пункт решения службы: неизвестную категорию, ступень, длинную метку или нечисловую уверенность отбрасываем.
fn check(raw: &Variant) -> Option<Advice> {
    let who = raw.text("who", "");
    let category = CATEGORIES
        .iter()
        .find(|(key, _)| *key == raw.text("category", ""))?
        .0;
    let step = STEPS
        .iter()
        .find(|(key, _)| *key == raw.text("step", ""))?
        .0;
    let confidence = match raw.get("confidence")? {
        Variant::Float(value) => *value,
        Variant::Int(value) => *value as f64,
        _ => return None,
    };
    if who.is_empty()
        || who.len() > 24
        || !who.bytes().all(|b| b.is_ascii_alphanumeric() || b == b'_')
    {
        return None;
    }
    let why = raw
        .text("why", "")
        .chars()
        .take(WHY_MAX)
        .map(|c| if c.is_control() { ' ' } else { c });
    Some(Advice {
        who: who.into(),
        category,
        confidence: confidence.clamp(0.0, 1.0),
        why: why.collect::<String>().trim().into(),
        step,
    })
}

/// Метка игрока: начало хэша от тайны и номера профиля.
pub(crate) fn tag_of(key: [u64; 2], uid: i64) -> String {
    let mut tag = String::new();
    for byte in sip(key, &uid.to_le_bytes()).to_be_bytes() {
        let _ = write!(tag, "{byte:02x}");
    }
    tag.truncate(TAG_LEN);
    tag
}

/// Реплика так, как её хранит окно: без управляющих знаков и не длиннее `TEXT_MAX`.
fn clean(text: &str) -> String {
    text.chars()
        .filter(|c| !c.is_control())
        .take(TEXT_MAX)
        .collect()
}

fn name_of(table: &[(&str, &'static str)], key: &str) -> &'static str {
    table
        .iter()
        .find(|(name, _)| *name == key)
        .map_or("", |(_, words)| words)
}

fn number(value: Option<&Variant>) -> i64 {
    match value {
        Some(Variant::Int(value)) => *value,
        Some(Variant::Float(value)) if value.is_finite() => *value as i64,
        _ => 0,
    }
}

fn read_json(path: &Path) -> Option<Variant> {
    let mut text = String::new();
    File::open(path)
        .ok()?
        .take(VERDICT_BYTES + 1)
        .read_to_string(&mut text)
        .ok()?;
    if text.len() as u64 > VERDICT_BYTES {
        return None;
    }
    Variant::from_json(&text)
}

/// `None` — файл не прочитался: остаётся то, что сервер помнит. Нет файла — сроков нет.
fn read_sanctions(path: &Path, now: i64) -> Option<BTreeMap<String, i64>> {
    if !path.exists() {
        return Some(BTreeMap::new());
    }
    let saved = read_json(path)?;
    let purr = saved.get("purr")?.as_dictionary()?;
    let mut out = BTreeMap::new();
    for (who, until) in &purr.0 {
        let until = number(Some(until));
        if let Some(who) = who.as_str().filter(|_| until > now) {
            out.insert(who.to_owned(), until);
        }
    }
    Some(out)
}

/// Записать целиком или не записать вовсе: служба читает файл в любой миг.
fn write_atomic(path: &Path, text: &str) -> io::Result<()> {
    let draft = path.with_extension("tmp");
    fs::write(&draft, text)?;
    fs::rename(&draft, path)
}

/// Строка JSON.
fn quote(text: &str) -> String {
    let mut out = String::from("\"");
    for c in text.chars() {
        match c {
            '"' => out.push_str("\\\""),
            '\\' => out.push_str("\\\\"),
            '\n' => out.push_str("\\n"),
            c if (c as u32) < 0x20 => {
                let _ = write!(out, "\\u{:04x}", c as u32);
            }
            c => out.push(c),
        }
    }
    out.push('"');
    out
}

/// Тайна для меток: шестнадцать случайных байт, один раз на папку.
pub(crate) fn secret(path: &Path) -> io::Result<[u64; 2]> {
    let parse = |text: &str| -> Option<[u64; 2]> {
        let text = text.trim();
        (text.len() == 32).then_some(())?;
        Some([
            u64::from_str_radix(&text[..16], 16).ok()?,
            u64::from_str_radix(&text[16..], 16).ok()?,
        ])
    };
    if let Some(key) = fs::read_to_string(path).ok().as_deref().and_then(parse) {
        return Ok(key);
    }
    use std::hash::{BuildHasher, RandomState};
    let key = [
        RandomState::new().hash_one(1u8),
        RandomState::new().hash_one(2u8),
    ];
    write_atomic(path, &format!("{:016x}{:016x}\n", key[0], key[1]))?;
    Ok(key)
}

/// SipHash-2-4: стойкий хэш с ключом, свой, чтобы метки не менялись от сборки к сборке.
pub(crate) fn sip(key: [u64; 2], bytes: &[u8]) -> u64 {
    let mut v = [
        key[0] ^ 0x736f_6d65_7073_6575,
        key[1] ^ 0x646f_7261_6e64_6f6d,
        key[0] ^ 0x6c79_6765_6e65_7261,
        key[1] ^ 0x7465_6462_7974_6573,
    ];
    fn round(v: &mut [u64; 4]) {
        v[0] = v[0].wrapping_add(v[1]);
        v[1] = v[1].rotate_left(13) ^ v[0];
        v[0] = v[0].rotate_left(32);
        v[2] = v[2].wrapping_add(v[3]);
        v[3] = v[3].rotate_left(16) ^ v[2];
        v[0] = v[0].wrapping_add(v[3]);
        v[3] = v[3].rotate_left(21) ^ v[0];
        v[2] = v[2].wrapping_add(v[1]);
        v[1] = v[1].rotate_left(17) ^ v[2];
        v[2] = v[2].rotate_left(32);
    }
    let compress = |m: u64, v: &mut [u64; 4]| {
        v[3] ^= m;
        round(v);
        round(v);
        v[0] ^= m;
    };
    let chunks = bytes.chunks_exact(8);
    let tail = chunks.remainder();
    for chunk in chunks {
        compress(u64::from_le_bytes(chunk.try_into().unwrap()), &mut v);
    }
    let mut last = (bytes.len() as u64 & 0xff) << 56;
    for (i, &byte) in tail.iter().enumerate() {
        last |= u64::from(byte) << (8 * i);
    }
    compress(last, &mut v);
    v[2] ^= 0xff;
    for _ in 0..4 {
        round(&mut v);
    }
    v[0] ^ v[1] ^ v[2] ^ v[3]
}

#[test]
fn siphash_matches_the_reference_vector() {
    // Ключ 00..0f, сообщение 00..0e: последняя строка таблицы из статьи SipHash.
    let key = [0x0706_0504_0302_0100, 0x0f0e_0d0c_0b0a_0908];
    let message: Vec<u8> = (0..15).collect();
    assert_eq!(sip(key, &message), 0xa129_ca61_49be_45e5);
    assert_eq!(sip(key, &[]), 0x726f_db47_dd0e_0e31);
}
