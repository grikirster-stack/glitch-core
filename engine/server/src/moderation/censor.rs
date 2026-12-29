//! Цензор: ответ про каждую реплику (ADR-014, § 3.6, 3.11 и 3.12; scripts/core/chat_hold.gd). Та же служба быстрой
//! моделью читает каждую реплику со своим текстом и отвечает про неё одну в `lines.json`:
//!
//! `{"alive": 1790000000.5, "hold": true, "verdicts": [{"n": 7, "v": "bad", "category": "rude", "say": "…"}]}`
//!
//! Пока ответа нет, реплику не слышит никто, но ждёт она не дольше срока `--moderator-hold`. Плохая звучит мурчанием, а
//! грубая, в которой есть дело, — [пересказом](super::retell). Ответ опоздал — реплика уже прозвучала как есть, и её
//! поправят у всех, кто её услышал. Реплики одного котика звучат в том порядке, в каком он их сказал.
//!
//! Здесь только очередь и то, что известно о службе. Говорит игрокам и пишет журнал [`Moderation`](super::Moderation).

use super::{number, one_line, read_json, retell, CATEGORIES};
use mur_glitch_core::{chat::purr, godot::Variant};
use std::path::PathBuf;

/// Служба не подавала голоса столько секунд — цензора нет.
const ALIVE_SEC: i64 = 15;
/// Как часто читаем ответы: пока их ждёт хоть одна реплика и когда ждать некого.
const SOON_SEC: f64 = 0.2;
const POLL_SEC: f64 = 3.0;
/// Пересказ приходит вслед за ответом «грубая». Столько его ждём, чтобы реплика не прозвучала сначала мурчанием.
const RETELL_HOLD: f64 = 2.0;
/// Столько секунд прозвучавшую реплику ещё правят: пересказом вместо мурчания и по ответу, который опоздал. Дольше её
/// уже никто не читает.
const RETELL_SEC: f64 = 12.0;
const MEND_SEC: f64 = 90.0;
/// Прозвучавших реплик помним не больше.
const MOST: usize = 256;

#[derive(Clone, Copy, Debug)]
enum Stage {
    /// Ещё никто не слышал. Ждёт ответа до этой секунды.
    Held(f64),
    /// Прозвучала как есть в эту секунду, а ответа всё нет.
    Heard(f64),
    /// Прозвучала мурчанием, но ещё может прийти пересказ.
    Purred(f64),
}

/// Ответ службы.
#[derive(Debug)]
struct Verdict {
    /// Чем реплика плоха. `None` — обычная.
    category: Option<&'static str>,
    /// Пересказ, прошедший проверку.
    say: Option<String>,
}

#[derive(Debug)]
struct Line {
    /// Номер в окне разговора. Ноль — в окне её нет, и ответа не будет.
    n: u64,
    uid: i64,
    /// После фильтра слов: это цензор и прочитал.
    text: String,
    stage: Stage,
    verdict: Option<Verdict>,
}

/// Что цензор сделал с репликой.
#[derive(Clone, Copy, Debug, PartialEq)]
pub(super) enum Ruling {
    /// Ничего: она обычная или ответа нет.
    Passed,
    Purred(&'static str),
    Retold,
    /// Пересказ пришёл уже после мурчания.
    RetoldLater,
}

/// Реплику пора услышать.
#[derive(Debug, PartialEq)]
pub(super) struct Voice {
    pub n: u64,
    pub uid: i64,
    pub text: String,
    /// Её уже слышали другой, и это поправка.
    pub is_late: bool,
    pub ruling: Ruling,
}

pub(super) struct Censor {
    path: PathBuf,
    /// Сколько секунд реплика ждёт ответа.
    pub hold: f64,
    /// Когда служба в последний раз сказала «я жива», секунды Unix. Ноль — она молчит.
    alive: i64,
    /// Просит ли она придерживать реплики. Когда модель медлит, не просит: их только правят.
    asks_to_hold: bool,
    /// Цензор тут включён. Файла нет или служба сказала в нём `off` — такого не ждём.
    is_known: bool,
    /// Почему молчит, словами службы: для журнала сервера.
    pub why: String,
    polled: f64,
    lines: Vec<Line>,
}

impl Censor {
    pub fn new(path: PathBuf) -> Self {
        let mut censor = Self {
            path,
            hold: 3.0,
            alive: 0,
            asks_to_hold: false,
            is_known: false,
            why: String::new(),
            polled: f64::NEG_INFINITY,
            lines: Vec::new(),
        };
        // Жива ли служба, надо знать до первой реплики.
        censor.read(0.0);
        censor
    }

    /// Служба рядом и недавно подавала голос.
    pub fn is_on(&self, now: i64) -> bool {
        self.alive > 0 && now - self.alive < ALIVE_SEC
    }

    /// Включён, но замолчал: предел подписки, модель не отвечает, службу остановили.
    pub fn is_silent(&self, now: i64) -> bool {
        self.is_known && !self.is_on(now)
    }

    /// Реплика `n` ждёт своей очереди, а с `holds` — ещё и ответа.
    pub fn add(&mut self, n: u64, uid: i64, text: String, holds: bool, now: i64, clock: f64) {
        // Ответить некому или не про что — реплика уже свободна.
        let is_free = n == 0 || !self.is_on(now);
        let verdict = is_free.then_some(Verdict {
            category: None,
            say: None,
        });
        let holds = holds && self.asks_to_hold;
        self.lines.push(Line {
            n,
            uid,
            text,
            stage: Stage::Held(if holds { clock + self.hold } else { clock }),
            verdict,
        });
        let is_heard = |line: &Line| !matches!(line.stage, Stage::Held(_));
        if self.lines.len() > MOST {
            if let Some(old) = self.lines.iter().position(is_heard) {
                self.lines.remove(old);
            }
        }
    }

    /// Ждёт ли кто-нибудь ответа: тогда окно пишем сразу, а ответы читаем часто.
    pub fn is_awaited(&self) -> bool {
        self.lines.iter().any(Line::is_open)
    }

    /// Кто ушёл, того уже не услышат. Прозвучавшее остаётся: его ещё могут поправить.
    pub fn keep_present(&mut self, is_here: impl Fn(i64) -> bool) {
        self.lines
            .retain(|line| !matches!(line.stage, Stage::Held(_)) || is_here(line.uid));
    }

    /// Прочитать, что ответила служба, если пора.
    pub fn poll(&mut self, clock: f64) {
        let every = if self.is_awaited() {
            SOON_SEC
        } else {
            POLL_SEC
        };
        if clock - self.polled >= every {
            self.read(clock);
        }
    }

    fn read(&mut self, clock: f64) {
        self.polled = clock;
        let Some(said) = read_json(&self.path) else {
            // Файл, который не прочитался, ничего не меняет. А нет его совсем — службы тут не было.
            if !self.path.exists() {
                (self.alive, self.is_known) = (0, false);
            }
            return;
        };
        self.alive = number(said.get("alive"));
        self.asks_to_hold = said.flag("hold", false);
        self.is_known = !said.flag("off", false);
        self.why = one_line(said.text("why", ""));
        let verdicts = said.get("verdicts").and_then(Variant::as_array);
        for (n, category, say) in verdicts.unwrap_or_default().iter().filter_map(check) {
            self.answer(n, category, say, clock);
        }
    }

    /// Ответ про реплику берём один раз. Следом за «грубая» может прийти ещё пересказ.
    fn answer(&mut self, n: u64, category: Option<&'static str>, say: &str, clock: f64) {
        let Some(line) = self.lines.iter_mut().find(|line| line.n == n) else {
            return;
        };
        let say = category.and_then(|category| retell::fix(&line.text, say, category));
        match (&mut line.verdict, &mut line.stage) {
            (Some(known), _) => {
                if known.category == Some(retell::RUDE) && known.say.is_none() {
                    known.say = say;
                }
            }
            (verdict, stage) => {
                if let Stage::Held(until) = stage {
                    if category == Some(retell::RUDE) && say.is_none() {
                        *until = until.max(clock + RETELL_HOLD);
                    }
                }
                *verdict = Some(Verdict { category, say });
            }
        }
    }

    /// Что пора услышать или поправить.
    pub fn step(&mut self, clock: f64) -> Vec<Voice> {
        let mut voices = Vec::new();
        // Чья более ранняя реплика ещё ждёт.
        let mut queue: Vec<i64> = Vec::new();
        self.lines.retain_mut(|line| {
            if let Stage::Held(until) = line.stage {
                if line.is_open() && clock < until || queue.contains(&line.uid) {
                    queue.push(line.uid);
                    return true;
                }
            }
            let (voice, stays) = line.advance(clock);
            voices.extend(voice);
            stays
        });
        voices
    }
}

impl Line {
    /// Скажет ли служба о ней что-то ещё: сам ответ или пересказ вслед за «грубая».
    fn is_open(&self) -> bool {
        match &self.verdict {
            None => true,
            Some(Verdict { category, say }) => *category == Some(retell::RUDE) && say.is_none(),
        }
    }

    /// Дождалась. Что теперь услышат и помнить ли её дальше.
    fn advance(&mut self, clock: f64) -> (Option<Voice>, bool) {
        let is_late = !matches!(self.stage, Stage::Held(_));
        let voice = |text: &str, ruling| {
            Some(Voice {
                n: self.n,
                uid: self.uid,
                text: text.into(),
                is_late,
                ruling,
            })
        };
        let Some(Verdict { category, say }) = &self.verdict else {
            return match self.stage {
                Stage::Heard(at) | Stage::Purred(at) => (None, clock - at < MEND_SEC),
                Stage::Held(_) => {
                    let voice = voice(&self.text, Ruling::Passed);
                    self.stage = Stage::Heard(clock);
                    (voice, true)
                }
            };
        };
        match (category, say, self.stage) {
            (None, _, Stage::Held(_)) => (voice(&self.text, Ruling::Passed), false),
            (None, ..) => (None, false),
            (Some(_), Some(say), Stage::Purred(_)) => (voice(say, Ruling::RetoldLater), false),
            (Some(_), Some(say), _) => (voice(say, Ruling::Retold), false),
            (Some(_), None, Stage::Purred(at)) => (None, clock - at < RETELL_SEC),
            (Some(category), None, _) => {
                let is_rude = *category == retell::RUDE;
                let voice = voice(&purr(&self.text), Ruling::Purred(category));
                self.stage = Stage::Purred(clock);
                (voice, is_rude)
            }
        }
    }
}

/// Один ответ в проверенном виде: службе сервер верит не на слово.
fn check(item: &Variant) -> Option<(u64, Option<&'static str>, &str)> {
    let n = u64::try_from(number(item.get("n"))).ok();
    let n = n.filter(|&n| n > 0)?;
    match item.text("v", "") {
        "ok" => Some((n, None, "")),
        "bad" => {
            let key = item.text("category", "");
            let (category, _) = CATEGORIES.iter().find(|(known, _)| *known == key)?;
            Some((n, Some(category), item.text("say", "")))
        }
        _ => None,
    }
}
