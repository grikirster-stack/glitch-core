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
//! Свой текст гостей приходит сюда раньше, чем в ход ([`Moderation::ask`]). Частота, повтор, фильтр слов и срок
//! мурчания решаются сразу, а смысл читает [цензор](censor): пока он думает, реплику не слышит никто. Цензор включён, но
//! замолчал — свой текст закрыт, говорят готовыми фразами (ADR-014, § 3.12).
//!
//! Жалоба игрока (слой 5) ложится в окно — метки, причина и номер реплики — и в `reports.jsonl` вместе со словами,
//! которые слышал сервер. По жалобе окно пишется сразу, и служба читает разговор, не дожидаясь своего срока.

mod censor;
mod retell;

use crate::News;
use censor::{Censor, Ruling, Voice};
use mur_glitch_core::{
    chat::{self, Note, Talker, Words},
    godot::Variant,
    world::Crossing,
};
use mur_glitch_net::{sip, Reason};
use std::{
    collections::{BTreeMap, VecDeque},
    fmt::Write as _,
    fs::{self, File, OpenOptions},
    io::{self, Read, Write},
    mem::take,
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
/// Скольких говоривших сервер помнит. Кто вышел и вернулся, того счёт не начинается заново.
const TALKERS: usize = 256;
/// Окно не записалось — пробуем снова через столько секунд, а в журнал пишем не чаще раза в столько.
const RETRY_SEC: f64 = 0.5;
const COMPLAIN_SEC: f64 = 60.0;
/// Что мир пишет сам и стирает через срок хранения: в жалобах слова детей.
const OWN_FILES: [&str; 3] = ["log.jsonl", "reports.jsonl", "reports.1.jsonl"];

/// Что говорит мир тому, про кого решила служба. Ключи перевода — как в игре на Godot.
pub const NOTE_PERSONAL: &str = "Не пиши в чате телефон, адрес и соцсети — это небезопасно";
pub const NOTE_WARN: &str = "Так говорить в игре не надо: котики тут дружат";
pub const NOTE_PURR_10: &str =
    "Так говорить в игре нельзя. Десять минут твои слова будут мурчанием";
pub const NOTE_PURR_DAY: &str = "Так говорить в игре нельзя. До завтра твои слова будут мурчанием";
pub const NOTE_PARDON: &str = "Твои слова снова слышны как обычно";
/// А это — тому, чью реплику замурлыкал или пересказал цензор.
pub const NOTE_LINE: &str = "Эти слова прозвучали мурчанием: так говорить в игре не надо";
pub const NOTE_LINE_SELF: &str = "Эти слова прозвучали мурчанием: не рассказывай о себе в чате";
pub const NOTE_RETOLD: &str = "Кот-цензор пересказал твои слова мягче: грубить в игре не надо";

/// Как журнал зовёт того, кого уже нет в мире.
const GONE: &str = "игрок, который уже вышел";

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

/// Счёт тех, кто говорит своими словами: частота, повтор, плохие слова. Перезаход его не обнуляет.
#[derive(Default)]
struct Talkers(VecDeque<(i64, Talker)>);

impl Talkers {
    fn of(&mut self, uid: i64) -> &mut Talker {
        let known = self.0.iter().position(|(known, _)| *known == uid);
        let i = known.unwrap_or_else(|| {
            if self.0.len() >= TALKERS {
                self.0.pop_front();
            }
            self.0.push_back((uid, Talker::default()));
            self.0.len() - 1
        });
        &mut self.0[i].1
    }
}

/// Что сделать с миром и что сказать в журнал сервера после шага модератора.
#[derive(Debug, Default)]
pub struct Deeds {
    pub crossings: Vec<Crossing>,
    pub said: Vec<String>,
    /// Свой текст закрыт ([`Moderation::is_text_closed`]).
    pub is_closed: bool,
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
    /// До какой секунды не пробуем писать окно снова и не жалуемся на это в журнал.
    retry: f64,
    quiet: f64,
    polled: i64,
    pruned: i64,
    /// Номер последнего решения службы, которое мы уже видели.
    seen: i64,
    /// Метка → до какой секунды Unix замурлыкан.
    purred: BTreeMap<String, i64>,
    censor: Censor,
    talkers: Talkers,
    /// Что накопилось между шагами.
    deeds: Deeds,
    /// Что сервер последним сказал в журнал: закрыт ли свой текст.
    said_closed: bool,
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
            censor: Censor::new(folder.join("lines.json")),
            folder,
            world: world.into(),
            serial: 0,
            seq: 0,
            lines: VecDeque::new(),
            reports: VecDeque::new(),
            // Пустое окно тоже пишем: служба берётся за мир, когда видит его окно, а что в нём уже было, не судит.
            dirty: true,
            urgent: false,
            flushed: 0,
            retry: f64::NEG_INFINITY,
            quiet: f64::NEG_INFINITY,
            polled: 0,
            pruned: now,
            seen: 0,
            purred: BTreeMap::new(),
            talkers: Talkers::default(),
            deeds: Deeds::default(),
            said_closed: false,
        };
        moderation.resume(now);
        moderation.prune(now);
        Ok(moderation)
    }

    /// Сколько секунд реплика ждёт цензора, 0 — ни одной: тогда её только правят.
    pub fn with_hold(mut self, seconds: f64) -> Self {
        self.censor.hold = seconds;
        self
    }

    pub fn folder(&self) -> &Path {
        &self.folder
    }

    /// Свой текст закрыт: сервер верит цензору, а тот включён, но молчит.
    pub fn is_text_closed(&self, now: i64) -> bool {
        self.mode == Mode::Act && self.censor.is_silent(now)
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

    /// Что случилось на шаге сервера. Модератору важны реплики и жалобы.
    pub fn listen(&mut self, news: &News, now: i64, clock: f64) {
        match news {
            News::Asks(uid, line) => self.ask(*uid, line, now, clock),
            News::Heard(uid, is_phrase, words) => self.heard(*uid, *is_phrase, words, now),
            News::Report(complaint) => {
                let said = complaint.said.as_ref().map(|(n, text)| (*n, &**text));
                let (from, on) = (complaint.from, complaint.on);
                if let Err(error) = self.report(from, on, complaint.reason, said, now) {
                    let line = format!("МОДЕРАТОР: жалоба не записалась: {error}");
                    self.deeds.said.push(line);
                }
            }
            _ => (),
        }
    }

    /// Котик хочет сказать это своими словами. Сразу решаем то, что не ждёт модели, а смысл прочтёт цензор. `clock` —
    /// часы сервера в секундах: они, в отличие от `now`, назад не ходят.
    pub fn ask(&mut self, uid: i64, line: &chat::Line, now: i64, clock: f64) {
        let purrs = self
            .purred
            .get(&self.tag(uid))
            .map_or(0, |until| until - now);
        let is_closed = self.is_text_closed(now);
        let talker = self.talkers.of(uid);
        if purrs > 0 {
            talker.hush(clock + purrs as f64);
        }
        let judged = match is_closed {
            // Закрытый текст никуда не идёт, даже в счёт частоты.
            true => Err(Some(Note::Rest)),
            false => talker.judge(clock, chat::Mode::Text, &Words::Text(line.clone())),
        };
        let note = match &judged {
            Ok((_, note)) | Err(note) => *note,
        };
        if let Some(note) = note.filter(|&note| talker.is_news(clock, note)) {
            let note = Crossing::Tell(uid, note.words().into());
            self.deeds.crossings.push(note);
        }
        let Ok((heard, _)) = judged else {
            return;
        };
        let n = match note {
            // Мурчание замурлыканного судить незачем: в окно оно не идёт.
            Some(Note::Purrs) => 0,
            _ => {
                self.heard(uid, false, &heard, now);
                self.serial
            }
        };
        let holds = self.mode == Mode::Act;
        self.censor.add(n, uid, heard, holds, now, clock);
    }

    /// Эту реплику слышат все: в окно. `phrase` — готовая фраза: она фон разговора, а судит служба свой текст.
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
    /// профилей нет и тут, только метки. `said` — реплика, на которую жалуются: её номер в окне (ноль — неизвестен)
    /// и слова, как их слышали все. Прозвучала она мурчанием — взрослый всё равно прочтёт сами слова.
    pub fn report(
        &mut self,
        from: i64,
        on: i64,
        reason: Reason,
        said: Option<(u64, &str)>,
        now: i64,
    ) -> io::Result<()> {
        if self.mode == Mode::Off {
            return Ok(());
        }
        let ban_tag = self.ban_tag(on);
        let on = self.tag(on);
        let said = said.map(|(n, text)| (n, clean(text)));
        let line = said.as_ref().and_then(|(n, text)| {
            let mut lines = self.lines.iter().rev();
            let is_it = |line: &Line| match n {
                0 => line.text == *text,
                n => line.n == *n,
            };
            lines.find(|line| line.who == on && is_it(line))
        });
        let words = line.map(|line| line.text.clone());
        let words = words.or(said.map(|(_, text)| text));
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
            quote(words.as_deref().unwrap_or("")),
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

    /// Раз в шаг сервера. `present` — кто сейчас играет: номер профиля и ник для журнала. `clock` — часы сервера,
    /// те же, что у [`Moderation::ask`].
    pub fn step(&mut self, present: &[(i64, String)], now: i64, clock: f64) -> Deeds {
        let mut deeds = take(&mut self.deeds);
        if self.mode == Mode::Off {
            return deeds;
        }
        let is_here = |uid| present.iter().any(|(here, _)| *here == uid);
        self.censor.keep_present(is_here);
        let is_old = |t: i64| now - t >= WINDOW_SEC;
        if self.lines.front().is_some_and(|line| is_old(line.t))
            || self.reports.front().is_some_and(|filed| is_old(filed.t))
        {
            self.dirty = true;
        }
        // Реплику держит цензор — окно ему нужно сейчас.
        let is_urgent = self.urgent || self.censor.is_awaited();
        if self.dirty && clock >= self.retry && (is_urgent || now - self.flushed >= FLUSH_SEC) {
            self.flushed = now;
            // На Windows файл бывает занят: его как раз читает служба.
            if let Err(error) = self.flush(now) {
                self.retry = clock + RETRY_SEC;
                if clock >= self.quiet {
                    self.quiet = clock + COMPLAIN_SEC;
                    deeds
                        .said
                        .push(format!("МОДЕРАТОР: окно разговора не записалось: {error}"));
                }
            }
        }
        if now - self.polled >= POLL_SEC {
            self.polled = now;
            self.reload_sanctions(present, now, &mut deeds);
            self.poll(present, now, &mut deeds);
        }
        self.censor.poll(clock);
        for voice in self.censor.step(clock) {
            self.pronounce(voice, present, now, clock, &mut deeds);
        }
        self.note_closing(now, &mut deeds);
        if now - self.pruned >= PRUNE_SEC {
            self.pruned = now;
            self.prune(now);
        }
        deeds.is_closed = self.is_text_closed(now);
        deeds
    }

    /// Реплика дождалась: её услышат или поправят. Плохая идёт в тот же счёт, что и слова из списков.
    fn pronounce(
        &mut self,
        voice: Voice,
        present: &[(i64, String)],
        now: i64,
        clock: f64,
        deeds: &mut Deeds,
    ) {
        let Voice {
            n,
            uid,
            text,
            is_late,
            ruling,
        } = voice;
        // С `advise` реплика давно прозвучала как есть, и ответ цензора — только совет.
        let acts = self.mode == Mode::Act;
        if acts || ruling == Ruling::Passed {
            deeds.crossings.push(match is_late {
                true => Crossing::Mend(n, text),
                false => Crossing::Say(uid, n, text),
            });
        }
        let (category, done, advised) = match ruling {
            Ruling::Passed => return,
            Ruling::Purred(category) => (category, "замурлыкана", "замурлыкать"),
            Ruling::Retold | Ruling::RetoldLater => (retell::RUDE, "пересказана", "пересказать"),
        };
        let player = present.iter().find(|(here, _)| *here == uid);
        let nick = player.map_or(GONE, |(_, nick)| nick.as_str());
        let name = name_of(&CATEGORIES, category);
        let late = if is_late {
            ", ответ опоздал"
        } else {
            ""
        };
        deeds.said.push(match acts {
            true => format!("МОДЕРАТОР: цензор — {nick}: {name}. Реплика {done}{late}"),
            false => format!("МОДЕРАТОР: цензор — {nick}: {name}. Совет: {advised} реплику"),
        });
        // Сводка владельца (constellation.py reports) считает записи `line`: у одной реплики она одна.
        let event = match ruling {
            Ruling::RetoldLater => "retell",
            _ => "line",
        };
        self.log(
            now,
            &format!(
                "\"event\":\"{event}\",\"n\":{n},\"who\":{},\"category\":\"{category}\",\
                 \"acted\":{acts},\"retold\":{},\"late\":{is_late},\"tag\":{}",
                quote(&self.tag(uid)),
                !matches!(ruling, Ruling::Purred(_)),
                quote(&self.ban_tag(uid))
            ),
        );
        if !acts {
            return;
        }
        let note = match ruling {
            Ruling::RetoldLater => NOTE_RETOLD,
            _ if self.talkers.of(uid).strike(clock) => Note::WillPurr.words(),
            Ruling::Retold => NOTE_RETOLD,
            _ if category == "overshare" => NOTE_LINE_SELF,
            _ => NOTE_LINE,
        };
        deeds.crossings.push(Crossing::Tell(uid, note.into()));
    }

    /// Свой текст закрылся или открылся: в журнал — одной строкой на перемену.
    fn note_closing(&mut self, now: i64, deeds: &mut Deeds) {
        let is_closed = self.is_text_closed(now);
        if is_closed == self.said_closed {
            return;
        }
        self.said_closed = is_closed;
        deeds.said.push(match (is_closed, self.censor.is_on(now)) {
            (true, _) => {
                let why = match self.censor.why.as_str() {
                    "" => String::new(),
                    why => format!(" ({why})"),
                };
                format!(
                    "МОДЕРАТОР: цензор молчит{why} — свой текст закрыт: котики говорят готовыми фразами. Открыть \
                     его без цензора — флаг --moderator=off"
                )
            }
            (false, true) => "МОДЕРАТОР: цензор снова читает реплики — свой текст открыт".into(),
            (false, false) => "МОДЕРАТОР: цензора здесь больше не ждут — свой текст открыт".into(),
        });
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
            let nick = player.map_or(GONE, |(_, nick)| nick.as_str());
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
            let key = self.key;
            let talkers = self.talkers.0.iter_mut();
            for (_, talker) in talkers.filter(|(uid, _)| tag_of(key, *uid) == who) {
                talker.hush(0.0);
            }
            let player = present.iter().find(|(uid, _)| self.tag(*uid) == who);
            if let Some((uid, nick)) = player {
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
    Some(Advice {
        who: who.into(),
        category,
        confidence: confidence.clamp(0.0, 1.0),
        why: one_line(raw.text("why", "")),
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

/// Слова службы одной строкой журнала.
fn one_line(text: &str) -> String {
    let line = text.chars().take(WHY_MAX);
    let line = line.map(|c| if c.is_control() { ' ' } else { c });
    line.collect::<String>().trim().into()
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

pub(crate) fn read_json(path: &Path) -> Option<Variant> {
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
pub(crate) fn write_atomic(path: &Path, text: &str) -> io::Result<()> {
    let draft = path.with_extension("tmp");
    fs::write(&draft, text)?;
    fs::rename(&draft, path)
}

/// Строка JSON.
fn quote(text: &str) -> String {
    Variant::from(text).to_json()
}

/// Тайна для меток: шестнадцать случайных байт, один раз на папку. Папка бывает общей, и два сервера придумывают
/// тайну разом: остаётся та, что легла первой.
pub(crate) fn secret(path: &Path) -> io::Result<[u64; 2]> {
    let parse = |text: &str| -> Option<[u64; 2]> {
        let text = text.trim();
        (text.len() == 32).then_some(())?;
        Some([
            u64::from_str_radix(&text[..16], 16).ok()?,
            u64::from_str_radix(&text[16..], 16).ok()?,
        ])
    };
    let read = || fs::read_to_string(path).ok().as_deref().and_then(parse);
    if let Some(key) = read() {
        return Ok(key);
    }
    use std::hash::{BuildHasher, RandomState};
    let key = [
        RandomState::new().hash_one(1u8),
        RandomState::new().hash_one(2u8),
    ];
    let text = format!("{:016x}{:016x}\n", key[0], key[1]);
    if path.exists() {
        // Испорченную заменяем.
        write_atomic(path, &text)?;
        return Ok(key);
    }
    let draft = path.with_extension(format!("{}.new", std::process::id()));
    fs::write(&draft, text)?;
    let placed = fs::hard_link(&draft, path);
    fs::remove_file(&draft)?;
    match placed {
        Err(error) if error.kind() == io::ErrorKind::AlreadyExists => Ok(read().unwrap_or(key)),
        placed => placed.map(|()| key),
    }
}
