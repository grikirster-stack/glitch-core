//! Голова соседа: чинить нечего — и он просит придумать ему постройку. Рисует её служба рядом (tools/server/keeper_head.py),
//! одна на все миры, а говорят с ней через папку `<общая папка>/keepers/<мир>`: сервер кладёт туда `ask.json`, служба —
//! `plan.json`. Рисунок уходит ходом всем гостям, и годится ли он, каждый мир решает сам. Службы нет — сосед подождёт десять
//! минут и соберёт постройку по заготовкам.
//!
//! [`Thinker`] сидит в мире и помнит, о чём уже попросили, а [`Heads`] лежит на [столе](crate::desk) и ходит в папку.

use crate::moderation::{read_json, write_atomic};
use mur_glitch_core::{
    godot::Variant,
    world::{GameWorld, Keeper, KeeperIdea, KeeperPlan},
};
use std::{
    collections::BTreeMap,
    fs::{self, File},
    io::{self, Write},
    path::{Path, PathBuf},
};

/// Раз в столько секунд смотрим, что в папке.
const LOOK: f64 = 2.;
/// Рисунок отдан, а мир его так и ждёт: того хода никто не сыграл. Через столько секунд отдаём снова.
const AGAIN: f64 = 60.;
/// Журнал длиннее откладывается, и начинается новый.
const LOG: u64 = 2_000_000;

/// С чем из мира идут к службе.
#[derive(Debug)]
pub struct Wish {
    /// Номер мира у сервера и как его зовут в папке.
    pub room: usize,
    name: String,
    /// Что записать в журнал затей.
    events: Vec<Variant>,
    /// Просьба, которую в папку ещё не клали.
    ask: Option<Variant>,
    /// Рисунок к какой просьбе нужен.
    seq: Option<i64>,
}

/// Что принесли из папки.
#[derive(Debug)]
pub struct Found {
    pub room: usize,
    pub plan: Option<KeeperPlan>,
    /// Просьба не записалась, и почему. Об одной говорим один раз.
    pub trouble: Option<String>,
}

/// Сосед, который ждёт рисунка: здесь помнят номера просьб по счёту его мира.
pub struct Thinker {
    name: String,
    asked: Option<i64>,
    sent: Option<(i64, f64)>,
    look: f64,
}

impl Thinker {
    /// `name` — как этот мир зовут в общей папке.
    pub fn new(name: String) -> Self {
        Self {
            name,
            asked: None,
            sent: None,
            look: 0.,
        }
    }

    /// Прошёл шаг мира с номером `room`. Второе — строки для журнала сервера. `clock` — часы сервера в секундах.
    pub fn step(
        &mut self,
        room: usize,
        world: &mut GameWorld,
        unix: i64,
        clock: f64,
    ) -> (Option<Wish>, Vec<String>) {
        let ideas = world.take_keeper_ideas();
        let keeper = world.charter().map_or("", |charter| &charter.name);
        let (events, lines): (Vec<Variant>, Vec<String>) = ideas
            .iter()
            .map(|idea| {
                let (event, words) = tell(idea, unix, world.clock.day);
                (event, format!("СОСЕД: {keeper} {words}"))
            })
            .unzip();
        // Новая просьба ждать не будет.
        if ideas
            .iter()
            .any(|idea| matches!(idea, KeeperIdea::Asks(..)))
        {
            self.look = 0.;
        }
        let is_due = clock >= self.look;
        if is_due {
            self.look = clock + LOOK;
        }
        let seq = world.keeper().and_then(Keeper::asked);
        let seq = seq.filter(|_| is_due);
        let ask = match seq {
            Some(seq) if self.asked != Some(seq) => world.keeper_ask(),
            _ => None,
        };
        let ask = ask.map(|(seq, ask)| {
            self.asked = Some(seq);
            ask
        });
        let is_sent = |seq: &i64| {
            let sent = self.sent.filter(|(sent, _)| sent == seq);
            sent.is_some_and(|(_, at)| clock < at + AGAIN)
        };
        let seq = seq.filter(|seq| !is_sent(seq));
        let is_needed = !events.is_empty() || ask.is_some() || seq.is_some();
        let wish = is_needed.then(|| Wish {
            room,
            name: self.name.clone(),
            events,
            ask,
            seq,
        });
        (wish, lines)
    }

    /// Рисунок принесли. `true` — такого мир ещё не видел.
    pub fn meet(&mut self, plan: &KeeperPlan, clock: f64) -> bool {
        let is_new = self
            .sent
            .is_none_or(|(seq, at)| seq != plan.seq || clock >= at + AGAIN);
        self.sent = Some((plan.seq, clock));
        is_new
    }
}

/// Затея соседа: строкой в `log.jsonl` и словами в журнал сервера. Читает их взрослый.
fn tell(idea: &KeeperIdea, unix: i64, day: i64) -> (Variant, String) {
    let mut event = Variant::Nil;
    event.set("t", unix);
    event.set("day", day);
    let mut build = |what: &str, name: &str, blocks: i64| {
        event.set("event", what);
        event.set("name", name);
        event.set("blocks", blocks);
    };
    let words = match idea {
        KeeperIdea::Begins(name, blocks) => {
            build("accepted", name, *blocks);
            format!("строит «{name}», блоков {blocks}")
        }
        KeeperIdea::Ends(name, blocks) => {
            build("built", name, *blocks);
            format!("построил «{name}»")
        }
        KeeperIdea::Trims(name, blocks) => {
            build("trimmed", name, *blocks);
            format!("не достроил «{name}»: блоков хватило на {blocks}")
        }
        KeeperIdea::Asks(seq, tries) => {
            event.set("event", "ask");
            event.set("seq", *seq);
            event.set("try", *tries);
            format!("просит придумать постройку, просьба №{seq}")
        }
        KeeperIdea::Refuses(why) => {
            event.set("event", "rejected");
            event.set("why", why.as_str());
            format!("вернул рисунок: {why}")
        }
    };
    (event, words)
}

/// Папки миров, в которых говорят со службой.
pub struct Heads {
    root: PathBuf,
    heads: BTreeMap<String, Head>,
}

impl Heads {
    /// `common` — общая папка серверов.
    pub fn new(common: &Path) -> Self {
        Self {
            root: common.join("keepers"),
            heads: BTreeMap::new(),
        }
    }

    pub fn folder(&self) -> &Path {
        &self.root
    }

    /// Разнести просьбы по папкам и посмотреть, что ответила служба.
    pub fn visit(&mut self, wishes: Vec<Wish>) -> Vec<Found> {
        let visit = |wish: Wish| {
            let folder = || self.root.join(&wish.name);
            let head = self.heads.entry(wish.name.clone());
            let head = head.or_insert_with(|| Head::new(folder()));
            head.visit(wish)
        };
        wishes.into_iter().map(visit).collect()
    }
}

/// Папка одного мира.
struct Head {
    folder: PathBuf,
    /// На столько номер просьбы в папке больше, чем у мира: мир начали заново, а служба помнит, на что уже ответила.
    shift: i64,
    /// Просьба, которая ещё не записалась, и говорили ли об этом.
    late: Option<(Variant, bool)>,
}

impl Head {
    fn new(folder: PathBuf) -> Self {
        Self {
            folder,
            shift: 0,
            late: None,
        }
    }

    fn visit(&mut self, wish: Wish) -> Found {
        // Журнал не записался — игре от этого не хуже.
        let _ = self.log(&wish.events);
        if let Some(ask) = wish.ask {
            self.late = Some((ask, false));
        }
        let mut trouble = None;
        if let Some((ask, is_told)) = self.late.take() {
            if let Err(error) = self.ask(&ask) {
                trouble = Some(error.to_string()).filter(|_| !is_told);
                self.late = Some((ask, true));
            }
        }
        let plan = wish.seq.and_then(|seq| {
            let plan = self.plan().filter(|plan| plan.seq == seq + self.shift)?;
            Some(KeeperPlan { seq, ..plan })
        });
        Found {
            room: wish.room,
            plan,
            trouble,
        }
    }

    fn plan(&self) -> Option<KeeperPlan> {
        KeeperPlan::read(&read_json(&self.folder.join("plan.json"))?)
    }

    fn ask(&mut self, ask: &Variant) -> io::Result<()> {
        let seq = ask.int("seq", 0);
        let state = read_json(&self.folder.join("head_state.json"));
        let answered = state.map_or(0, |state| state.int("answered", 0));
        // Сервер перезапустили, пока мир ждал: рисунок, может быть, уже готов.
        let has_answer = self.plan().is_some_and(|plan| plan.seq == seq);
        self.shift = if has_answer {
            0
        } else {
            (answered + 1 - seq).max(0)
        };
        let mut file = ask.clone();
        file.set("seq", seq + self.shift);
        fs::create_dir_all(&self.folder)?;
        write_atomic(&self.folder.join("ask.json"), &file.to_json())
    }

    fn log(&self, events: &[Variant]) -> io::Result<()> {
        if events.is_empty() {
            return Ok(());
        }
        fs::create_dir_all(&self.folder)?;
        let path = self.folder.join("log.jsonl");
        if path.metadata().is_ok_and(|file| file.len() > LOG) {
            fs::rename(&path, self.folder.join("log.1.jsonl"))?;
        }
        let mut file = File::options().create(true).append(true).open(path)?;
        let mut events = events.iter();
        events.try_for_each(|event| writeln!(file, "{}", event.to_json()))
    }
}
