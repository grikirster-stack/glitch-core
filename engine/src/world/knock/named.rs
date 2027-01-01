//! Мир, у которого уже есть имя и хранитель (docs/adr/0039-answer-me.md, сорок девятый проход): Мурград, «Космосклон»,
//! «Резиновый лес» и «Заводной двор» на сервере, «Поляна Попрыгуна» дома. Из-под земли тут давно не стучат: сосед однажды
//! отозвался и дал миру имя. Зато каждый вечер мир это имя поёт — светом из-под лап и фонариками вокруг, слог за слогом, — а
//! у таблички соседа светится земля. Постучал там лапой — мир повторил твой ритм и спел своё имя в ответ.
//!
//! Как он отозвался, сосед рассказывает сам ([`super::super::keeper`]). Истории «Отзовись!» здесь по-прежнему нет: она ждёт
//! котика в его собственном мире.

use super::*;
use crate::knock::name_song;

/// Где у таблички светится земля: столбцы от неё, ближние раньше, и на сколько клеток выше или ниже её искать.
const ASIDE: [i32; 8] = [-3, 3, -4, 4, -5, 5, -6, 6];
const STEEP: i32 = 3;
/// С этого часа небо темнеет, и на экране написано «вечер». Дома стучат позже, в сумерки, а имя поют уже сейчас: до ночи есть
/// время подойти и постучать, и новогодний салют песни не заглушит.
const SUNSET: f64 = 0.55;
/// Стольких гостей мир помнит и стольких, последних, поёт. Букв в нике.
const GUESTS: usize = 256;
const SUNG: usize = 8;
const NICK: usize = 16;

const SINGS: &str = "Темнеет, и мир поёт своё имя. Сосед у таблички знает почему!";
const SHINES: &str = "Мир поёт своё имя. Постучи там, где у таблички соседа светится земля!";
/// Гость знаком с этим миром. Куда ему теперь — говорит и сосед, если он у таблички.
pub(in crate::world) const AT_HOME: &str = "Свой мир ждёт в меню: «Свободная игра»!";

/// Что об имени этого мира знает один котик.
#[derive(Clone, Debug, Default, PartialEq, State)]
struct Guest {
    uid: i64,
    /// Слышал рассказ соседа. Мир спел ему в ответ на стук.
    tale: bool,
    song: bool,
    /// Как его зовут: с тех пор, как мир ему спел, этот ник есть и в [песне мира](crate::world::tune).
    nick: String,
    /// Сколько вечеров его уже звали словами.
    calls: i64,
    /// В какой день сосед в последний раз ему что-нибудь рассказывал. В файл это не идёт: мир открыли — расскажет снова.
    day: i64,
}

/// Кто из гостей уже знаком с этим миром.
#[derive(Clone, Debug, Default, State)]
pub(super) struct Named {
    guests: Vec<Guest>,
    /// Котик постучал, и мир ему отвечает.
    is_asked: bool,
}

impl Named {
    /// Поле раздела игры: номер котика, что он уже слышал и ник, под которым его поют.
    const FIELD: &'static str = "named";

    pub fn read(game: &Variant) -> Self {
        let guest = |saved: &Variant| {
            let [uid, known, nick @ ..] = saved.as_array()? else {
                return None;
            };
            let known = known.as_int()?;
            let nick = nick.first().and_then(Variant::as_str).unwrap_or_default();
            Some(Guest {
                uid: uid.as_int()?,
                tale: known & 1 != 0,
                song: known & 2 != 0,
                nick: nick.trim().chars().take(NICK).collect(),
                calls: (known >> 2).clamp(0, CALLS),
                day: 0,
            })
        };
        let guests = game.list(Self::FIELD).iter().filter_map(guest);
        Self {
            guests: guests.take(GUESTS).collect(),
            is_asked: false,
        }
    }

    pub fn save(&self, game: &mut Variant) {
        let guests = self.guests.iter().map(|guest| {
            let known = i64::from(guest.tale) | i64::from(guest.song) << 1 | guest.calls << 2;
            let nick = Some(guest.nick.as_str()).filter(|nick| !nick.is_empty());
            let numbers = [guest.uid, known].map(Variant::Int).into_iter();
            numbers.chain(nick.map(Variant::from)).collect::<Variant>()
        });
        let guests = (!self.guests.is_empty()).then(|| guests.collect::<Variant>());
        game.set_or_drop(Self::FIELD, guests);
    }

    fn guest(&self, uid: i64) -> Guest {
        let known = self.guests.iter().find(|guest| guest.uid == uid);
        known.cloned().unwrap_or_else(|| Guest {
            uid,
            ..Guest::default()
        })
    }

    /// Запомнить, что он знает теперь. Не помещаются все — забывают того, кто был раньше всех.
    fn remember(&mut self, guest: Guest) {
        self.guests.retain(|known| known.uid != guest.uid);
        if self.guests.len() >= GUESTS {
            self.guests.remove(0);
        }
        self.guests.push(guest);
    }
}

impl GameWorld {
    /// Есть ли у этого мира имя и хранитель: такой мир не стучит, а поёт. В Godot он молчит.
    pub fn sings_name(&self) -> bool {
        !self.bell_only
            && self.is_hosted()
            && !self.is_story()
            && !self.is_workshop()
            && self.charter().is_some()
            && self.host_title().is_some()
    }

    /// Поют ли имя в этот час: от заката до рассвета.
    pub(in crate::world) fn is_singing_hour(&self) -> bool {
        self.is_awake_below() || self.clock.sun() >= SUNSET
    }

    /// Имя мира по слогам.
    pub(in crate::world) fn name_song(&self) -> Vec<Hit> {
        name_song(self.host_title().unwrap_or_default())
    }

    /// Слышал ли этот котик, как отозвался сосед.
    pub(in crate::world) fn knows_tale(&self, uid: i64) -> bool {
        self.knock.named.guest(uid).tale
    }

    /// Отвечал ли мир на стук этого котика.
    pub(in crate::world) fn heard_name(&self, uid: i64) -> bool {
        self.knock.named.guest(uid).song
    }

    /// Поёт ли этот мир котика, чей ход: тот постучал, и мир запомнил его имя.
    pub fn sings_me(&self) -> bool {
        self.sings_name() && self.heard_name(self.uid)
    }

    /// Кого поёт этот мир: номера и ники тех, кому он спел своё имя, последние — в конце.
    pub fn sung_guests(&self) -> impl Iterator<Item = (i64, &str)> {
        let guests = self.knock.named.guests.iter();
        let sung = guests.filter(|guest| guest.song && !guest.nick.is_empty());
        let count = sung.clone().count();
        sung.skip(count.saturating_sub(SUNG))
            .map(|guest| (guest.uid, guest.nick.as_str()))
    }

    /// Рассказ он дослушал. `true` — впервые.
    pub(in crate::world) fn learn_tale(&mut self, uid: i64) -> bool {
        let guest = self.knock.named.guest(uid);
        let is_new = !guest.tale;
        self.knock.named.remember(Guest {
            tale: true,
            day: self.clock.day,
            ..guest
        });
        is_new
    }

    /// Старый ли это знакомый и рассказывали ли ему сегодня, что тут было.
    pub(in crate::world) fn hears_memories(&self, uid: i64, today: i64) -> bool {
        let guest = self.knock.named.guest(uid);
        guest.tale && guest.day != today
    }

    /// Рассказали — до завтра сосед ему ничего не вспоминает.
    pub(in crate::world) fn hear_memories(&mut self, uid: i64, today: i64) {
        let guest = self.knock.named.guest(uid);
        if guest.tale {
            self.knock.named.remember(Guest {
                day: today,
                ..guest
            });
        }
    }

    /// Темнеет: имя поют один раз за вечер, и слышно его всем. Кто ещё не знаком с миром, тому подскажут и словами, но не больше
    /// [`CALLS`] вечеров.
    pub(super) fn watch_named_evening(&mut self) {
        let day = self.clock.day;
        let is_time = self.knock.rang != day && self.is_singing_hour();
        let is_busy = self.rainbow.concert.is_some()
            || self.new_year_at().is_some()
            || self.knock.is_ringing();
        let mut cats = self.cats();
        let is_heard = cats.any(|hero| !self.is_far_below(hero)) && !self.is_abandoned();
        if !is_time || is_busy || !is_heard {
            return;
        }
        drop(cats);
        self.knock.rang = day;
        let mut song = Chime::of(self.name_song(), false);
        song.caller = Caller::Ground;
        self.start_chime(song);
        for who in 0..self.players() {
            let uid = self.uid_of(who);
            let guest = self.knock.named.guest(uid);
            if !guest.song && guest.calls < CALLS {
                let words = if guest.tale { SHINES } else { SINGS };
                self.knock.named.remember(Guest {
                    calls: guest.calls + 1,
                    ..guest
                });
                self.recite_one(uid, words);
            }
        }
    }

    /// Где светится земля у таблички соседа. Днём мир спит, и света нет.
    pub(in crate::world) fn name_spot(&self) -> Option<Cell> {
        self.name_spot_by(self.keeper_cell()?)
    }

    /// То же, когда табличку уже нашли.
    pub(in crate::world) fn name_spot_by(&self, post: Cell) -> Option<Cell> {
        if !self.is_singing_hour() {
            return None;
        }
        ASIDE.into_iter().find_map(|right| {
            let mut rows = post.y - STEEP..=post.y + STEEP;
            let y = rows.find(|&y| {
                self.takes_knock(Cell {
                    x: post.x + right,
                    y,
                })
            })?;
            Some(Cell {
                x: post.x + right,
                y,
            })
        })
    }

    /// E там, где светится земля: снизу слушают, повторяют ритм и поют имя.
    pub(super) fn knock_on_name(&mut self) {
        let spot = self.name_spot().filter(|_| !self.knock.is_busy());
        let Some(Cell { x, y }) = spot else {
            return;
        };
        let song = Chime::phrase_for(Listener::Below, self.name_song());
        self.strike(Caller::Paw(center((x, y))), song);
        self.knock.named.is_asked = true;
    }

    /// Мир ответил. Все, кто слышал, теперь с ним знакомы, и он будет петь и их имена, а сосед за них рад. В первый раз — ещё и
    /// о том, где ждёт свой мир. Сменил ник — споют уже новый.
    pub(super) fn finish_name(&mut self, caller: Caller) {
        let Caller::Paw(at) = caller else {
            return;
        };
        if !take(&mut self.knock.named.is_asked) {
            return;
        }
        let mut fresh = Vec::new();
        for who in 0..self.players() {
            let cat = self.cat(who);
            let uid = self.uid_of(who);
            if cat.is_dead() || cat.position.distance_to(at) > HEARING {
                continue;
            }
            let nick: String = self.nick_of(who).trim().chars().take(NICK).collect();
            let guest = self.knock.named.guest(uid);
            if guest.song && guest.nick == nick {
                continue;
            }
            if !guest.song {
                self.note("knock", &nick, 1);
                self.as_cat(who, |world| world.jot(Memo::Story(StoryStep::NameSung)));
                fresh.push(uid);
            }
            self.knock.named.remember(Guest {
                song: true,
                nick,
                ..guest
            });
        }
        if !fresh.is_empty() && !self.keeper_rejoices() {
            for uid in fresh {
                self.recite_one(uid, AT_HOME);
            }
        }
    }
}
