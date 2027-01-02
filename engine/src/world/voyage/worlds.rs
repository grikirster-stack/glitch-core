//! Соседние миры созвездия (scripts/net/links.gd и «созвездие» в scripts/world/voyage.gd). Список приносит сервер: где
//! какой мир, кто спит и где нет мест. Котолёт летает туда, а не вокруг планеты, и уходят только те, кто сел в кабину.
//!
//! Между собой миры не говорят. Котик остаётся здесь со всеми вещами и ждёт своего игрока, а рейс записывает сервер
//! (engine/server/src/links.rs): по записи соседний мир узнает, что к нему прилетели ([`Arrival`]).

use super::{GameWorld, Port, Rocket, Trade, VoyageEvent};
use crate::{body::cell_of, catalog::Item, inventory::Stack, state::State, terrain::Biome};
use alloc::{format, string::String, vec::Vec};
use core::fmt;

/// Столько знаков помещается в имя мира.
const ID: usize = 32;
/// Без порта прилетевший котолёт садится за краем лагеря, а нет места — в нём самом. Дальше не ищет и ничего не
/// расчищает: мир чужой.
const CAMP: i32 = 14;
const FAR: i32 = 60;
/// Столько секунд прилетевшего никто не ранит.
const LANDS: f64 = 3.0;

/// Имя мира в созвездии (`--link-id`): латиница, цифры, «-» и «_». Так же зовутся и его файлы в общей папке.
#[derive(Clone, Copy, Eq, PartialEq, State)]
pub struct WorldId([u8; ID]);

impl WorldId {
    /// `None` — такое имя не годится.
    pub fn named(name: &str) -> Option<Self> {
        let fits = |letter: u8| letter.is_ascii_alphanumeric() || matches!(letter, b'-' | b'_');
        if name.is_empty() || name.len() > ID || !name.bytes().all(fits) {
            return None;
        }
        let mut id = [0; ID];
        id[..name.len()].copy_from_slice(name.as_bytes());
        Some(Self(id))
    }

    pub fn as_str(&self) -> &str {
        let long = self.0.iter().position(|&letter| letter == 0);
        core::str::from_utf8(&self.0[..long.unwrap_or(ID)]).unwrap_or("")
    }
}

impl fmt::Debug for WorldId {
    fn fmt(&self, out: &mut fmt::Formatter<'_>) -> fmt::Result {
        out.write_str(self.as_str())
    }
}

/// Соседний мир, каким его видно отсюда.
#[derive(Clone, Debug, PartialEq, State)]
pub struct Sister {
    pub id: WorldId,
    pub name: String,
    pub biome: Biome,
    /// Где его найти: «узел:порт» для игроков из интернета и порт на том же компьютере, где этот мир.
    pub hosts: Vec<String>,
    pub port: u16,
    /// Сколько котиков там играет и сколько помещается.
    pub players: u16,
    pub seats: u16,
    /// Почему туда нельзя, даже когда место есть.
    pub rests: Option<Shut>,
    /// Чего ждёт сосед того мира и чем он расплатится за почту.
    pub trade: Trade,
    /// Что у него нового для котика, которому это покажут. Знает об этом только [доска дома](super::visit).
    pub news: Bulletin,
}

/// Новость соседа: постройка, о которой он пишет друзьям (docs/adr/0039-answer-me.md, семьдесят девятый проход).
#[derive(Clone, Debug, Default, PartialEq, State)]
pub struct Bulletin {
    /// Как она зовётся. Пусто — рассказать нечего.
    pub thing: String,
    /// Чего и сколько не хватает, чтобы её достроить. `None` — она готова.
    pub lacks: Option<(Item, u32)>,
}

/// Почему рейса сейчас нет.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub enum Shut {
    Asleep,
    /// Там другая версия игры.
    Updating,
    Full,
    /// Спросили [из дома](super::visit), а ответа нет: спит он или нет сети, отсюда не видно.
    Silent,
}

impl Shut {
    /// «Мир «Космосклон» сейчас …».
    pub fn words(self) -> &'static str {
        match self {
            Self::Asleep => "спит",
            Self::Updating => "обновляется",
            Self::Full => "полон",
            Self::Silent => "не отвечает",
        }
    }
}

impl Sister {
    /// Почему стольким котикам туда сейчас не улететь.
    pub fn shut(&self, riders: usize) -> Option<Shut> {
        let crowd = usize::from(self.players) + riders.max(1);
        let is_full = crowd > usize::from(self.seats);
        self.rests.or(is_full.then_some(Shut::Full))
    }
}

/// Котик улетел к соседям или в другой край вселенной, но связь с ним ещё не закрыта.
#[derive(Clone, Debug, PartialEq, State)]
pub struct Departure {
    pub to: Port,
    /// Рейс оплачен туда и обратно.
    pub is_paid: bool,
    /// Его отсек трюма летит с ним.
    pub cargo: Vec<Stack>,
}

/// Котик прилетел от соседей. Это знает только сервер: сам гость сказать такого не может.
#[derive(Clone, Debug, PartialEq, State)]
pub struct Arrival {
    pub from: WorldId,
    /// Как тот мир называется.
    pub name: String,
    pub is_paid: bool,
}

impl GameWorld {
    /// Улетают ли только те, кто сел в кабину. На сервере остаются другие котики и их дома.
    pub fn takes_riders(&self) -> bool {
        self.is_served() && !self.is_story()
    }

    /// Летает ли котолёт к соседям, а не вокруг планеты.
    pub fn flies_out(&self) -> bool {
        self.takes_riders() && !self.sisters.is_empty()
    }

    pub fn sister(&self, id: WorldId) -> Option<&Sister> {
        self.sisters.iter().find(|sister| sister.id == id)
    }

    /// Стоит ли котолёт на площадке порта.
    pub(super) fn is_docked(&self) -> bool {
        let rocket = self.voyage.rocket.as_ref().map(|rocket| rocket.cell);
        rocket.is_some() && rocket == self.port()
    }

    /// Работает ли порт: бак у котолёта всегда полон, вместо груза билет, а после рейса он снова на площадке.
    pub fn is_port(&self) -> bool {
        self.flies_out() && self.is_docked()
    }

    /// Билет, который назвал хозяин порта. Пустой — рейсы даром, `None` — он его не назвал.
    fn own_ticket(&self) -> Option<&[(Item, u32)]> {
        self.charter()?.port.as_ref()?.ticket.as_deref()
    }

    /// Рейсы отсюда даром.
    pub fn is_ticket_free(&self) -> bool {
        self.is_port() && self.own_ticket().is_some_and(<[_]>::is_empty)
    }

    /// Билет к соседям: свой у порта, а без него — как обратный рейс в тот край.
    pub(super) fn ticket(&self, to: WorldId) -> Vec<(Item, u32)> {
        if let Some(own) = self.own_ticket().filter(|_| self.is_port()) {
            return own.to_vec();
        }
        let there = self.sister(to).map_or(Biome::Meadow, |sister| sister.biome);
        super::cargo::list(there, true, self.fruits())
    }

    /// Почему в соседний мир, куда лежит курс, сейчас не улететь.
    pub fn shut_course(&self) -> Option<Shut> {
        let Some(Port::World(to)) = self.course() else {
            return None;
        };
        self.sister(to)?.shut(1)
    }

    /// Названия соседей: «Космосклон», «Резиновый лес».
    pub(super) fn sister_names(&self) -> String {
        let names = self.sisters.iter();
        let names = names.map(|sister| format!("«{}»", sister.name));
        names.collect::<Vec<_>>().join(", ")
    }

    /// Куда улетел котик на этом месте. `None` — он здесь.
    pub fn departure_of(&self, who: usize) -> Option<&Departure> {
        if who == self.seated() {
            self.flown.as_ref()
        } else {
            self.mates[who].flown.as_ref()
        }
    }

    /// Середина полёта: кто в кабине, тот уже в пути (`Voyage._hop_links`). Место котика — у дверцы, там он и ждёт своего
    /// игрока обратно. Котолёт порта остаётся, а построенный игроками улетает вместе с ними. [Из дома](super::visit) так же
    /// улетают в гости, а из мира на сервере — домой: тогда и котолёт, и билет в трюме, и груз остаются тут.
    pub(super) fn send_off(&mut self, to: Port) {
        let riders = (0..self.players()).filter(|&who| self.is_aboard(who));
        let riders: Vec<usize> = riders.collect();
        let Port::World(id) = to else {
            for who in riders {
                self.launch_cat(who, to, false);
            }
            return;
        };
        let sister = self.sister(id);
        let shut = sister.map_or(Some(Shut::Asleep), |sister| sister.shut(riders.len()));
        if let Some(why) = shut {
            // Пока шёл отсчёт, мир уснул или заполнился. Билет цел.
            self.voyage.events.push(VoyageEvent::Turned(to, why));
            return;
        }
        let name = sister.map_or_else(String::new, |sister| sister.name.clone());
        let is_paid = !self.voyage.is_return;
        // Из дома в гости: о том, где котик, помнит его кабина, а соседской хроники здесь нет.
        if self.visits_worlds() {
            for who in riders {
                self.launch_cat(who, to, false);
            }
            return;
        }
        for who in riders {
            let nick = self.launch_cat(who, to, is_paid);
            self.note_thing(["out", &nick, &name], 1);
        }
        self.voyage.is_return = false;
        self.catch_letter();
        if self.is_port() {
            if let Some(rocket) = &mut self.voyage.rocket {
                rocket.hold = None;
            }
        } else {
            self.voyage.rocket = None;
            (self.voyage.siege.fuels, self.voyage.siege.paused) = (false, false);
        }
    }

    /// Котик уже в пути. Возвращает, как его зовут.
    fn launch_cat(&mut self, who: usize, to: Port, is_paid: bool) -> String {
        self.as_cat(who, |world| {
            world.close_bag();
            world.leave_room();
            let cargo = match to {
                Port::World(_) if !world.visits_worlds() => world.voyage.holds.ship(world.uid),
                _ => Vec::new(),
            };
            world.flown = Some(Departure { to, is_paid, cargo });
            world.shown_nick()
        })
    }

    /// Рейс к соседям закончен, и котолёт порта снова на площадке. Кто после этого ещё здесь, тот никуда не улетел. А из
    /// вселенной котолёт обратно не прилетает, и на звезде и в новом мире о нём молчат.
    pub(super) fn finish_flight(&mut self) {
        (self.voyage.flight, self.voyage.swapped) = (None, false);
        self.each_cat(|world| world.flown = None);
        self.count_cargo();
        if self.voyage.rocket.is_some() && !self.is_beyond() {
            if !self.visits_worlds() {
                self.voyage.events.push(VoyageEvent::Landed);
            }
            self.hear(crate::sound::Sound::Place, -2.0, 0.6);
        }
    }

    /// Котик прилетел: он выходит из котолёта, который здесь стоит (`Links.greet`). Не стоит — садится прилетевший.
    pub(in crate::world) fn meet_flight(&mut self, uid: i64, arrival: &Arrival) {
        let Some(who) = self.seat_of(uid) else {
            return;
        };
        self.share_turn();
        if self.voyage.rocket.is_none() {
            self.count_cargo();
            self.land_from(arrival);
        }
        let nick = self.step_out(who);
        self.note_thing(["in", &nick, &arrival.name], 1);
    }

    /// Котик на этом месте выходит из котолёта, который здесь стоит. Возвращает, как его зовут.
    pub(in crate::world) fn step_out(&mut self, who: usize) -> String {
        let porch = self.voyage.rocket.as_ref().map(Rocket::porch);
        self.as_cat(who, |world| {
            if let Some(porch) = porch {
                world.hero.cross(porch, false);
            }
            world.hero.invuln = world.hero.invuln.max(LANDS);
            world.shown_nick()
        })
    }

    /// Рассказать всем, кто прилетел и откуда.
    pub(in crate::world) fn greet_flight(&mut self, uid: i64, arrival: &Arrival) {
        if let Some(who) = self.seat_of(uid) {
            let nick = self.as_cat(who, |world| world.shown_nick());
            self.tell_all(&format!("Гость из мира «{}»: {nick}!", arrival.name));
        }
    }

    /// Прилетевший котолёт садится у лагеря (`Voyage.land_for_links`): бак полон, а в трюме обратный билет, если рейс
    /// оплачен туда и обратно. Сесть негде — котолёт не остаётся.
    fn land_from(&mut self, arrival: &Arrival) {
        if self.voyage.rocket.is_some() {
            return;
        }
        let (_, y) = cell_of(self.spawn);
        let x = self.land.camp.x;
        let around = (CAMP..=FAR).chain(2..CAMP);
        let mut around = around.flat_map(|away| [x + away, x - away]);
        let Some(pad) = around.find_map(|x| self.pad_at(x, y)) else {
            return;
        };
        self.park_rocket(pad, None);
        let back = Port::World(arrival.from);
        let is_known = self.can_fly(back);
        if let Some(rocket) = &mut self.voyage.rocket {
            rocket.fuel = 1.0;
            if is_known {
                self.voyage.target = Some(back);
                self.voyage.is_return = arrival.is_paid;
                rocket.hold = arrival.is_paid.then_some(back);
            }
        }
        self.count_cargo();
    }
}
