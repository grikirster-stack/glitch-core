//! Мир и сеть вместе: сервер играет ходы, пока есть кому играть.

use mur_glitch_core::{
    chat::Words,
    godot::Variant,
    world::{Command, Crossing, GameWorld, Input, Outcome},
};
use mur_glitch_net::{Host, Next, Quota, Reason, Report, Traffic, Verdict};
use std::collections::VecDeque;

/// Шагов в секунде и секунд между записями: рассвета ждут до двадцати минут, а упасть сервер может и раньше.
const SECOND: u32 = 60;
const SAVE: u32 = 5 * 60 * SECOND;
/// Сколько последних реплик сервер помнит, чтобы сверить с ними жалобу, и скольких жалующихся.
const SAID: usize = 64;
const QUOTAS: usize = 256;

/// Что случилось за шаг.
#[derive(Clone, Debug, PartialEq)]
pub enum News {
    /// Кто пришёл или вышел и сколько котиков теперь играет.
    Joined(String, u64, usize),
    Left(String, u64, usize),
    /// Мир снова идёт. Столько секунд он простоял без котиков, и столько из них прожил сам.
    Woke {
        slept: i64,
        lived: f64,
    },
    /// Все ушли, и мир встал.
    Slept,
    /// Пора записать мир, и по какому поводу.
    Save(&'static str),
    /// Котик с этим номером профиля сказал, и так его услышали все. `true` — готовой фразой. В журнал не идёт.
    Heard(i64, bool, String),
    /// Игрок пожаловался, и жалобу надо записать. Мир о ней не узнаёт.
    Report(Complaint),
}

/// Жалоба, сверенная с тем, что слышал сервер.
#[derive(Clone, Debug, PartialEq)]
pub struct Complaint {
    pub from: i64,
    pub from_nick: String,
    pub on: i64,
    pub on_nick: String,
    pub reason: Reason,
    /// Его слова, на которые жалуются, как их слышали все. `None` — таких сервер не слышал: жалоба на котика.
    pub said: Option<String>,
}

pub struct Hall {
    world: GameWorld,
    host: Host,
    /// С какого часа мир спит, секунды Unix. `None` — в нём играют.
    slept: Option<i64>,
    /// Профиль, порядковый номер этого входа в журнале и ник. В журнал не пишутся uid и адреса.
    guests: Vec<(i64, u64, String)>,
    last_peer: u64,
    day: i64,
    /// Шагов с последней записи.
    unsaved: u32,
    /// Последние реплики: кто, под каким ником и что услышали все. Только в памяти.
    said: VecDeque<(i64, String, String)>,
    /// Счёт жалоб по номерам профилей. Перезаход его не обнуляет.
    quotas: VecDeque<(i64, Quota)>,
}

impl Hall {
    /// `since` — с какого часа мир лежал в файле. У нового мира — нынешний.
    pub fn new(world: GameWorld, mut host: Host, since: i64) -> Self {
        host.describe(&world);
        Self {
            day: world.clock.day,
            world,
            host,
            slept: Some(since),
            guests: Vec::new(),
            last_peer: 0,
            unsaved: 0,
            said: VecDeque::new(),
            quotas: VecDeque::new(),
        }
    }

    /// Прошёл шаг, `unix` — который сейчас час.
    pub fn step(&mut self, unix: i64) -> Vec<News> {
        let mut news = Vec::new();
        self.host.step(Input::default(), Vec::new(), unix);
        while let Some(Next::Turn(turn)) = self.host.due() {
            if let Some(since) = self.slept.take() {
                // Первый гость пришёл, а мир за это время подрос, как в одиночной игре.
                let slept = if since > 0 {
                    unix.saturating_sub(since).max(0)
                } else {
                    0
                };
                self.world.unix = unix;
                let home = self.world.come_back(slept as f64, false);
                let lived = home.map_or(0., |home| home.seconds);
                news.push(News::Woke { slept, lived });
            }
            self.note_crossings(&turn.crossings, &mut news);
            for (who, command, outcome) in self.world.take_turn(&turn) {
                if let (Command::Say(words), Outcome::Heard(Some(heard))) = (command, outcome) {
                    let is_phrase = matches!(words, Words::Phrase(_));
                    let uid = self.world.uid_of(who);
                    let nick = self.world.nick_of(who).to_owned();
                    if self.said.len() >= SAID {
                        self.said.pop_front();
                    }
                    self.said.push_back((uid, nick, heard.clone()));
                    news.push(News::Heard(uid, is_phrase, heard));
                }
            }
            self.world.share_turn();
            self.host.played(&mut self.world);
            self.unsaved += 1;
        }
        for (from, report) in self.host.take_reports() {
            news.extend(self.check_report(from, report, unix).map(News::Report));
        }
        let day = std::mem::replace(&mut self.day, self.world.clock.day);
        if self.host.is_asleep() && self.slept.is_none() {
            self.slept = Some(unix);
            news.push(News::Slept);
            news.push(News::Save("последний котик вышел"));
        } else if day != self.day {
            news.push(News::Save("рассвет"));
        } else if self.unsaved > 0 && self.unsaved.is_multiple_of(SAVE) {
            news.push(News::Save("прошло пять минут"));
        }
        news
    }

    /// Кто сейчас играет: номер профиля и ник. Номер в журнал не пишут, он нужен модератору для метки.
    pub fn present(&self) -> Vec<(i64, String)> {
        self.guests
            .iter()
            .map(|(uid, _, nick)| (*uid, nick.clone()))
            .collect()
    }

    /// Жалобу пишем, если жалуется тот, кто играет, на другого котика, который тут играет или только что
    /// говорил, и не чаще, чем позволяет его счёт. Слова — те, что слышал сервер, а не те, что прислали.
    fn check_report(&mut self, from: i64, report: Report, unix: i64) -> Option<Complaint> {
        let playing = |uid: i64| {
            let guest = self.guests.iter().find(|(known, ..)| *known == uid);
            guest.map(|(.., nick)| nick.clone())
        };
        let from_nick = playing(from)?;
        let spoke = self.said.iter().rev().filter(|(uid, ..)| *uid == report.on);
        let on_nick = match playing(report.on) {
            Some(nick) => nick,
            None => spoke.clone().next()?.1.clone(),
        };
        let said = spoke
            .map(|(.., text)| text)
            .find(|text| **text == report.words)
            .cloned();
        if report.on == from || self.quota(from).take(report.on, unix as f64) != Verdict::Fresh {
            return None;
        }
        Some(Complaint {
            from,
            from_nick,
            on: report.on,
            on_nick,
            reason: report.reason,
            said,
        })
    }

    fn quota(&mut self, uid: i64) -> &mut Quota {
        let known = self.quotas.iter().position(|(known, _)| *known == uid);
        let i = known.unwrap_or_else(|| {
            if self.quotas.len() >= QUOTAS {
                self.quotas.pop_front();
            }
            self.quotas.push_back((uid, Quota::default()));
            self.quotas.len() - 1
        });
        &mut self.quotas[i].1
    }

    /// Замки котиков для записи рядом с миром, если их прибавилось.
    pub fn take_locks(&mut self) -> Option<std::collections::BTreeMap<i64, u64>> {
        self.host.take_locks()
    }

    pub fn set_locks(&mut self, locks: std::collections::BTreeMap<i64, u64>) {
        self.host.set_locks(locks);
    }

    /// Владелец сервера закрыл вход: кто из них играет, того отключаем. В ответе — их номера профилей и ники.
    pub fn bar(&mut self, barred: impl Fn(i64) -> bool + Send + 'static) -> Vec<(i64, String)> {
        self.host.bar(barred)
    }

    /// Событие сервера в ближайший ход: решение модератора, слова одному котику.
    pub fn cross(&mut self, crossing: Crossing) {
        self.host.cross(crossing);
    }

    /// Ровно в порядке хода. Одинаковый ник после выхода — уже другой вход.
    fn note_crossings(&mut self, crossings: &[Crossing], news: &mut Vec<News>) {
        for crossing in crossings {
            match crossing {
                Crossing::Join(guest) => {
                    self.last_peer += 1;
                    let nick = &guest.sower.nick;
                    self.guests.push((guest.uid, self.last_peer, nick.clone()));
                    news.push(News::Joined(
                        nick.clone(),
                        self.last_peer,
                        self.guests.len(),
                    ));
                }
                Crossing::Part(uid) => {
                    if let Some(i) = self.guests.iter().position(|(id, ..)| id == uid) {
                        let (_, peer, nick) = self.guests.remove(i);
                        news.push(News::Left(nick, peer, self.guests.len()));
                    }
                }
                Crossing::Notice(_) | Crossing::Purr(..) | Crossing::Tell(..) => (),
            }
        }
    }

    /// Мир для файла. Дальше записей не ждут, пока кто-нибудь не поиграет ещё.
    pub fn save(&mut self) -> Variant {
        self.unsaved = 0;
        self.world.share_turn();
        let mut save = self.world.save();
        save.set_or_drop(super::vault::SLEPT, self.slept);
        save
    }

    /// Играли ли с последней записи.
    pub fn is_dirty(&self) -> bool {
        self.unsaved > 0
    }

    pub fn is_asleep(&self) -> bool {
        self.slept.is_some()
    }

    /// Сервер сейчас выключат: предупредить всех и больше никого не пускать.
    pub fn warn(&mut self, words: &str) {
        self.host.announce(words);
        self.host.lock();
    }

    pub fn close(&mut self) {
        self.host.close();
    }

    pub fn world(&self) -> &GameWorld {
        &self.world
    }

    pub fn players(&self) -> usize {
        self.guests.len()
    }

    pub fn traffic(&self) -> Traffic {
        self.host.traffic()
    }

    /// Сколько раз мир кого-то из гостей разошёлся с этим.
    pub fn repairs(&self) -> u32 {
        self.host.repairs()
    }
}
