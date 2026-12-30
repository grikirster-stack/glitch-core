//! Голова соседа: чинить нечего — и он просит придумать ему постройку. Рисует её служба рядом (tools/server/keeper_head.py),
//! одна на все миры, а говорят с ней через папку `<общая папка>/keepers/<мир>`: сервер кладёт туда `ask.json`, служба —
//! `plan.json`. Рисунок уходит ходом всем гостям, и годится ли он, каждый мир решает сам. Службы нет — сосед подождёт десять
//! минут и соберёт постройку по заготовкам.

use crate::moderation::{read_json, write_atomic};
use mur_glitch_core::{
    godot::Variant,
    world::{GameWorld, Keeper, KeeperIdea, KeeperPlan},
};
use std::{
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

pub struct Head {
    folder: PathBuf,
    /// На столько номер просьбы в папке больше, чем у мира: мир начали заново, а служба помнит, на что уже ответила.
    shift: i64,
    /// Номера у мира: какую просьбу пробовали записать, какая уже лежит в папке и на какую отдан рисунок.
    tried: Option<i64>,
    asked: Option<i64>,
    sent: Option<(i64, f64)>,
    look: f64,
}

impl Head {
    /// `common` — общая папка серверов, `name` — как в ней зовут этот мир.
    pub fn new(common: &Path, name: &str) -> Self {
        Self {
            folder: common.join("keepers").join(name),
            shift: 0,
            tried: None,
            asked: None,
            sent: None,
            look: 0.,
        }
    }

    /// Новую просьбу — в папку, готовый рисунок — миру. `clock` — часы сервера в секундах. `Err` — просьба не записалась: об этом
    /// говорим один раз, а пробуем и дальше.
    pub fn step(&mut self, world: &mut GameWorld, clock: f64) -> io::Result<Option<KeeperPlan>> {
        if clock < self.look {
            return Ok(None);
        }
        self.look = clock + LOOK;
        let Some(seq) = world.keeper().and_then(Keeper::asked) else {
            return Ok(None);
        };
        if self.asked != Some(seq) {
            let is_new = self.tried.replace(seq) != Some(seq);
            match self.ask(world, seq) {
                Ok(()) => self.asked = Some(seq),
                Err(error) if is_new => return Err(error),
                Err(_) => return Ok(None),
            }
        }
        let is_sent = |(sent, at): (i64, f64)| sent == seq && clock < at + AGAIN;
        if self.sent.is_some_and(is_sent) {
            return Ok(None);
        }
        let plan = self.plan().filter(|plan| plan.seq == seq + self.shift);
        self.sent = plan.as_ref().map(|_| (seq, clock));
        Ok(plan.map(|plan| KeeperPlan { seq, ..plan }))
    }

    fn plan(&self) -> Option<KeeperPlan> {
        KeeperPlan::read(&read_json(&self.folder.join("plan.json"))?)
    }

    fn ask(&mut self, world: &mut GameWorld, seq: i64) -> io::Result<()> {
        let Some((_, mut file)) = world.keeper_ask() else {
            return Ok(());
        };
        let state = read_json(&self.folder.join("head_state.json"));
        let answered = state.map_or(0, |state| state.int("answered", 0));
        // Сервер перезапустили, пока мир ждал: рисунок, может быть, уже готов.
        let has_answer = self.plan().is_some_and(|plan| plan.seq == seq);
        self.shift = if has_answer {
            0
        } else {
            (answered + 1 - seq).max(0)
        };
        file.set("seq", seq + self.shift);
        fs::create_dir_all(&self.folder)?;
        write_atomic(&self.folder.join("ask.json"), &file.to_json())
    }

    /// Что нового в затеях соседа — в `log.jsonl` для взрослого и, в ответе, строками в журнал сервера.
    pub fn note(&mut self, world: &mut GameWorld, unix: i64) -> Vec<String> {
        let ideas = world.take_keeper_ideas();
        let name = world.charter().map_or("", |charter| &charter.name);
        let mut lines = Vec::new();
        for idea in ideas {
            let mut event = Variant::Nil;
            event.set("t", unix);
            event.set("day", world.clock.day);
            let mut tell = |what: &str, build: &str, blocks: i64| {
                event.set("event", what);
                event.set("name", build);
                event.set("blocks", blocks);
            };
            let said = match &idea {
                KeeperIdea::Begins(build, blocks) => {
                    tell("accepted", build, *blocks);
                    format!("строит «{build}», блоков {blocks}")
                }
                KeeperIdea::Ends(build, blocks) => {
                    tell("built", build, *blocks);
                    format!("построил «{build}»")
                }
                KeeperIdea::Trims(build, blocks) => {
                    tell("trimmed", build, *blocks);
                    format!("не достроил «{build}»: блоков хватило на {blocks}")
                }
                KeeperIdea::Asks(seq, tries) => {
                    // Новая просьба ждать не будет.
                    self.look = 0.;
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
            // Журнал не записался — игре от этого не хуже.
            let _ = self.log(&event.to_json());
            lines.push(format!("СОСЕД: {name} {said}"));
        }
        lines
    }

    fn log(&self, line: &str) -> io::Result<()> {
        fs::create_dir_all(&self.folder)?;
        let path = self.folder.join("log.jsonl");
        if path.metadata().is_ok_and(|file| file.len() > LOG) {
            fs::rename(&path, self.folder.join("log.1.jsonl"))?;
        }
        let file = File::options().create(true).append(true).open(path);
        writeln!(file?, "{line}")
    }
}
