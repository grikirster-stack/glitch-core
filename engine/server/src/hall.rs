//! Мир и сеть вместе: сервер играет ходы, пока есть кому играть.

use mur_glitch_core::{
    chat::Words,
    godot::Variant,
    world::{Command, Crossing, GameWorld, Input, Outcome},
};
use mur_glitch_net::{Host, Next, Traffic};

/// Шагов в секунде и секунд между записями: рассвета ждут до двадцати минут, а упасть сервер может и раньше.
const SECOND: u32 = 60;
const SAVE: u32 = 5 * 60 * SECOND;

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
                    news.push(News::Heard(self.world.uid_of(who), is_phrase, heard));
                }
            }
            self.world.share_turn();
            self.host.played(&mut self.world);
            self.unsaved += 1;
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
