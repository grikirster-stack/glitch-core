//! Игра с друзьями (ADR-041). Мир живёт ходами, которые приходят по сети, и у гостя от кнопки до мира
//! проходит десятая доля секунды, а через туннель — и треть. Поэтому своего котика, его рюкзак и блоки под
//! его лапами показываем такими, какими они станут, когда мир дойдёт до последнего ввода. Остальное — каким
//! его знает мир.
mod hop;
mod story;
#[cfg(test)]
pub(super) mod tests;
mod visit;

use super::{friends::Friend, look_over, talk::Talks, Scene};
use hop::{Hop, Landing};
use mur_glitch_core::{
    cat::patch::Sewn,
    chat::Words,
    fog::Fog,
    minimap::Minimap,
    paws::Event,
    world::{
        Command, Crossing, Foresight, GameWorld, Guest, Input, Outcome, Port, Sister, Turn,
        VoyageEvent, FLIGHT, STEP,
    },
};
use mur_glitch_net::{
    own_address, spell, Door, End, Gate, Host, Invite, Link, Next, Passage, Place, Quota, Refusal,
    Report, Status, Trouble, Verdict, Visit, Wire,
};
use std::net::SocketAddr;
pub(super) use {
    hop::{wires, Wires},
    visit::Outing,
};

/// Столько шагов пробуем вернуться к хозяину, который пропал.
const PATIENCE: u32 = 60 * 60;
/// На этой секунде полёта котолёт летит среди звёзд, пока соседний мир не откроет двери.
const CRUISE: f64 = FLIGHT - 1.;

/// Связь с друзьями и всё, что о них помнит экран.
pub(crate) struct Party {
    link: Link,
    unix: i64,
    /// Дела из окон. Уйдут со следующим шагом.
    deeds: Vec<Command>,
    /// Ячейка быстрого ряда, которую игрок уже выбрал, а мир ещё нет.
    chosen: Option<usize>,
    foresight: Foresight,
    /// Что лапы сделали на последнем шаге мира, а игрок видел это ещё раньше.
    known: Vec<Event>,
    pub(super) friends: Vec<Friend>,
    pub(super) talks: Talks,
    /// Порт и адрес хозяина: по адресу найдёт мир тот, кто не увидел его в списке.
    pub(super) port: u16,
    pub(super) address: String,
    /// Дверь для друзей из других домов. Пока она цела, роутер их впускает.
    door: Option<Door>,
    pub(super) far: Far,
    /// Сколько шагов хозяина не слышно.
    adrift: u32,
    over: Option<End>,
    /// Счёт своих жалоб: тот же, что ведёт сервер.
    reports: Quota,
    /// Только вид уже показанной сводки, не её содержание. Для отчёта в этой сессии.
    pub(super) story_greeting: Option<&'static str>,
    /// Котолёт ещё садится: сводку покажем, когда погаснут звёзды.
    greets_later: bool,
    /// Садится он в другом краю вселенной: тогда же скажем и что это за край.
    lands: bool,
    /// Рейс к соседям: связь с прежним сервером закрыта, а новой ещё нет.
    hop: Option<Box<Hop>>,
    /// Мир, в который котолёт прилетел. `true` — соседний, `false` — прежний.
    landing: Option<Box<(GameWorld, Visit, bool)>>,
    /// Котик улетел, а игра осталась: лететь с незаписанным кошельком нельзя.
    stays: bool,
    pub(super) wires: hop::Wires,
}

/// Видно ли этот мир из других домов.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub(super) enum Far {
    /// Роутер ещё не спрашивали.
    #[default]
    Hidden,
    Asking,
    /// Да, и вот приглашение.
    Seen(Invite),
    Shut(Trouble),
}

impl Drop for Party {
    /// Как бы игра ни кончилась, друзья узнают об этом сразу.
    fn drop(&mut self) {
        self.link.leave();
    }
}

impl Party {
    fn new(link: Link, port: u16, address: String) -> Self {
        Self {
            link,
            unix: 0,
            deeds: Vec::new(),
            chosen: None,
            foresight: Foresight::default(),
            known: Vec::new(),
            friends: Vec::new(),
            talks: Talks::default(),
            port,
            address,
            door: None,
            far: Far::Hidden,
            adrift: 0,
            over: None,
            reports: Quota::default(),
            story_greeting: None,
            greets_later: false,
            lands: false,
            hop: None,
            landing: None,
            stays: false,
            wires: hop::wires(),
        }
    }

    /// Номер профиля своего котика в этом мире.
    pub(super) fn uid(&self) -> i64 {
        self.link.uid()
    }

    pub(super) fn ask(&mut self, command: Command) {
        if let Command::Select(slot) = command {
            self.chosen = Some(slot);
        }
        self.deeds.push(command);
    }

    /// Что из сделанного лапами на последнем шаге мира игрок уже видел и слышал.
    pub(super) fn known(&self) -> &[Event] {
        &self.known
    }

    /// Ответил ли роутер.
    fn watch_door(&mut self) {
        let (Some(door), Link::Host(host)) = (&mut self.door, &mut self.link) else {
            return;
        };
        self.far = match door.passage() {
            Passage::Asking => Far::Asking,
            Passage::Open(gate) => Far::Seen(host.invite(gate)),
            Passage::Shut(trouble) => Far::Shut(trouble),
        };
    }
}

impl Scene {
    /// Открыть свой мир друзьям.
    pub(crate) fn invite(&mut self, wire: Box<dyn Wire>, port: u16) {
        let world = &mut self.world;
        world.open_to_friends(self.chat);
        let nick = world.sower.nick.clone();
        let title = match world.title.as_str() {
            "" => format!("Мир котика {nick}"),
            title => title.into(),
        };
        let own = own_address().map(|own| spell((own, port).into()));
        let mut host = Host::new(wire, &title, &nick);
        world.sewn = if self.shows_drawings {
            self.sewn
        } else {
            host.hide_drawings();
            Sewn::default()
        };
        self.party = Some(Party::new(Link::Host(host), port, own.unwrap_or_default()));
        self.say("Мир открыт. Друзья жмут «Играть вместе»");
    }

    /// Мир из сети уже открыт, дальше его ведёт эта связь.
    pub(crate) fn join(&mut self, visit: Visit) {
        self.party = Some(Party::new(Link::Visit(visit), 0, String::new()));
        if self.sewn.is_worn() && !self.world.sewn.is_worn() {
            self.say("В этой игре рисунки на котиках выключены");
        }
        self.meet_friends();
        self.greet_grove_later();
    }

    /// Попросить роутер впускать друзей из других домов. `open` просит за этот порт.
    pub(crate) fn open_door(&mut self, open: impl FnOnce(u16) -> Door) {
        let party = self.party.as_mut();
        if let Some(party) = party.filter(|party| matches!(party.link, Link::Host(_))) {
            party.door = Some(open(party.port));
            party.watch_door();
        }
    }

    /// Порт взрослый открыл сам, а в `text` скопировал внешний адрес дома. `Err` — что с адресом не так.
    pub(super) fn name_door(&mut self, text: &str) -> Result<(), &'static str> {
        let port = self.party.as_ref().map_or(0, |party| party.port);
        let ip = match Place::find(text).and_then(|place| Place::read(&place)) {
            Some(Place::At(SocketAddr::V4(at))) => *at.ip(),
            _ => return Err("Адреса тут нет. Это четыре числа, например 93.184.216.34"),
        };
        let gate = Gate::by_hand(ip, port).ok_or("Это домашний адрес, а нужен внешний")?;
        self.open_door(|_| Door::known(Passage::Open(gate)));
        Ok(())
    }

    /// Друзья и всё, что о них помнит экран, а мир без них остаётся таким, каким был на последнем ходу.
    pub(crate) fn take_party(&mut self) -> Option<Party> {
        self.recall();
        self.party.take()
    }

    /// Прежний мир сломался, этот поднят из него, и друзья уже сидят в нём на своих местах. Каждый получит его сейчас же, а
    /// `words` услышат все.
    pub(crate) fn regroup(&mut self, mut party: Party, words: &str) {
        let Link::Host(host) = &mut party.link else {
            return;
        };
        let world = &mut self.world;
        if self.shows_drawings {
            world.sewn = self.sewn;
        }
        let seats = (0..world.players()).map(|who| world.uid_of(who));
        host.mend(0, &seats.collect::<Vec<_>>());
        host.played(world);
        host.cross(Crossing::Notice(words.into()));
        (party.deeds, party.chosen) = Default::default();
        self.party = Some(party);
        self.take_seat();
        self.meet_friends();
    }

    /// Чужой мир сломался. Связь с ним достаётся тому, кто дождётся его заново. `None` — ждать не от кого.
    pub(crate) fn lose_world(&mut self) -> Option<Visit> {
        match &mut self.party.as_mut()?.link {
            Link::Visit(visit) => visit.lose_world(),
            Link::Host(_) => None,
        }
    }

    /// Больше никого не ждём. Мир хозяина снова одиночный, гость с ним прощается.
    pub(crate) fn part(&mut self) {
        self.recall();
        let is_host = !self.is_visiting();
        if self.party.take().is_some() && is_host {
            self.world.close_to_friends();
        }
    }

    /// Пожаловаться серверу. Счёт жалоб ведёт и своя игра: лишнюю сервер всё равно не запишет, а «спасибо»
    /// говорит она — ответ сервера шёл бы в общем ходе, и все узнали бы, кто жаловался.
    pub(super) fn report(&mut self, report: Report) -> Option<Verdict> {
        let party = self.party.as_mut()?;
        let verdict = party.reports.take(report.on, party.unix as f64);
        if verdict == Verdict::Fresh {
            party.link.report(&report);
        }
        Some(verdict)
    }

    /// Открыт ли этот мир друзьям, даже если пока никто не пришёл.
    pub(crate) fn is_shared(&self) -> bool {
        self.party.is_some()
    }

    /// В момент выхода гостя take_seat мог переключиться на хозяина.
    pub(crate) fn has_local_hero(&self) -> bool {
        self.party
            .as_ref()
            .is_none_or(|party| self.world.uid == party.link.uid())
    }

    /// Чужой ли это мир. Его хранит хозяин.
    pub(crate) fn is_visiting(&self) -> bool {
        let party = self.party.as_ref();
        party.is_some_and(|party| matches!(party.link, Link::Visit(_)))
    }

    /// Куда улетел котик, а игра ещё нет: от соседа к соседу или из [дома](visit) в гости. В другой край вселенной его уносит сам
    /// сервер, а [домой](Self::flies_home) — своя игра.
    pub(crate) fn departure(&self) -> Option<Sister> {
        let is_gone = match &self.party {
            Some(party) => party.hop.is_some() || party.stays,
            None => self.outing.is_some(),
        };
        let flown = self.world.flown.as_ref().filter(|_| !is_gone)?;
        match flown.to {
            Port::World(to) => self.world.sister(to).cloned(),
            Port::Land(_) | Port::Cradle | Port::Star(_) | Port::Home => None,
        }
    }

    /// Котика уже унесли в другой край вселенной или к звезде, а само место ещё в дороге.
    fn is_crossing(&self) -> bool {
        let flown = self.world.flown.as_ref();
        flown.is_some_and(|flown| !matches!(flown.to, Port::World(_) | Port::Home))
    }

    /// Мир вокруг котика стоит, движутся только звёзды.
    fn sail(&mut self) {
        let time = self.world.voyage.flight.unwrap_or(CRUISE);
        self.world.voyage.flight = Some((time + STEP).min(CRUISE));
    }

    /// Новый край уже вокруг котика. Звёзды гаснут с того места, где он их застал.
    fn come_down(&mut self, time: f64) {
        self.descent = Some(time);
        self.steam.land();
        if let Some(party) = &mut self.party {
            (party.lands, party.greets_later) = (true, true);
        }
    }

    /// Лететь за котиком. Здешний котик ждёт у дверцы, а в тот мир игра приходит из профиля, как из меню.
    pub(crate) fn depart(&mut self, to: &Sister, me: Guest, secret: u64) {
        let from = self.world.title.clone();
        let Some(party) = &mut self.party else {
            return self.set_out(to, me, secret);
        };
        let Link::Visit(visit) = &party.link else {
            return;
        };
        let home = visit.host();
        party.link.leave();
        let wires = std::mem::replace(&mut party.wires, hop::wires());
        party.hop = Some(Hop::new(to, from, Some(home), (me, secret), wires).into());
    }

    /// Котолёт улетел без этой игры, и её котик остался у дверцы.
    pub(crate) fn stay(&mut self, why: &str) {
        if let Some(party) = &mut self.party {
            party.stays = true;
        }
        self.warn(why);
    }

    /// Мир, в который прилетели. Прежний этому экрану больше не нужен.
    pub(crate) fn take_landing(&mut self) -> Option<Box<(GameWorld, Visit, bool)>> {
        self.party.as_mut()?.landing.take()
    }

    /// Котолёт сел: звёзды гаснут, и видно, что это за мир.
    pub(crate) fn touch_down(&mut self, came: bool) {
        self.descent = Some(CRUISE);
        self.steam.land();
        if came {
            self.say(&format!("Посадка! Это мир «{}».", self.world.title));
            // Всё вступление слышит тот, кто входит сюда сам: на посадке оно вытеснило бы саму «Посадку». А кто прилетел
            // не впервые, знает и мир, и то, что рюкзак тут свой.
            let first = self
                .world
                .host_intro()
                .and_then(|(_, told)| told.first().cloned());
            if !self.world.has_been_here() {
                first.iter().for_each(|line| self.say(line));
                self.say(
                    "Рюкзак тут свой: у каждого мира — свои вещи. Рыбки, навыки и наряд — с тобой.",
                );
            }
            if let Some(party) = &mut self.party {
                party.greets_later = true;
            }
        } else {
            self.say("Соседний мир не ответил — котолёт вернулся.");
        }
    }

    /// Звёзды погасли. Прилетели туда, где уже бывали, — время рассказать, что было без котика.
    pub(super) fn greet_landed(&mut self) {
        let Some(party) = &mut self.party else { return };
        let lands = std::mem::take(&mut party.lands);
        let greets = std::mem::take(&mut party.greets_later);
        if lands {
            // Те же слова, что и там, где улетает вся игра. На звезде живёт один котёнок, и одёжка у него своя.
            let letter = self.world.letter_event();
            let events = [
                Some(VoyageEvent::Landed),
                Some(VoyageEvent::Dressed).filter(|_| !self.world.is_star()),
                letter,
            ];
            for event in events.into_iter().flatten() {
                let words = event.words(&self.world);
                if !words.is_empty() {
                    self.announce(words);
                }
            }
        }
        if greets {
            self.greet_guest_story();
        }
    }

    /// Что написано под звёздами, пока летим к соседям. `None` — летит сам мир или никто.
    pub(super) fn hop_words(&self) -> Option<String> {
        let hop = self.party.as_ref().and_then(|party| party.hop.as_ref());
        let words = hop.map(|hop| hop.words());
        words.or_else(|| self.outing_words())
    }

    /// Шаг рейса к соседям. Прежний мир стоит, движутся только звёзды.
    fn fly_on(&mut self) {
        self.sail();
        let Some(party) = &mut self.party else { return };
        let Some(hop) = &mut party.hop else { return };
        match hop.step() {
            Some(Landing::World(bytes, visit, came)) => match GameWorld::from_snapshot(&bytes) {
                Some(world) => party.landing = Some((world, visit, came).into()),
                None => party.over = Some(End::Silent),
            },
            Some(Landing::Lost(end)) => party.over = Some(end),
            None => {}
        }
    }

    /// Почему игра в гостях кончилась.
    pub(crate) fn farewell(&self) -> Option<End> {
        self.party.as_ref()?.over
    }

    /// Снимок мира для файла, пока играют друзья, идёт глава или в окне держат вещь. Перед записью вещи из окон кладут в
    /// рюкзак и будят погибших, а трогать настоящий мир нельзя: у остальных он остался бы прежним, а главу записывают
    /// посреди дела. Поэтому пишут копию из снимка ([`crate::worlds::clerk::copy`]). `None` — игра обычная.
    pub(crate) fn shot_to_save(&mut self) -> Option<Vec<u8>> {
        // Вещь под курсором в файл не попала бы, а окно на рассвете не закрывают: пишем копию, где она уже в рюкзаке.
        let is_simple = self.world.hand.is_empty() || self.map_start.is_some();
        if self.party.is_none() && !self.world.is_story() && is_simple {
            return None;
        }
        self.recall();
        self.world.share_turn();
        let shot = self.world.snapshot();
        self.take_seat();
        Some(shot)
    }

    /// Что сказать, пока хозяина не слышно.
    pub(super) fn waiting_words(&self) -> Option<String> {
        let party = self.party.as_ref()?;
        (party.adrift > 0).then(|| {
            let left = PATIENCE.saturating_sub(party.adrift).div_ceil(60);
            let who = match self.world.is_served() {
                true => "Сервер",
                false => "Хозяин мира",
            };
            format!("{who} пропал. Ждём ещё {left} с")
        })
    }

    pub(super) fn tell_party_time(&mut self, unix: i64) -> bool {
        let party = self.party.as_mut();
        party.map(|party| party.unix = unix).is_some()
    }

    /// Прошёл шаг: отдать свой ввод и сыграть ходы, которые пришли. Бывает, что ни одного или сразу
    /// несколько. `true` — мир ответил на E, и открылось окно.
    pub(super) fn play_together(&mut self, input: Input, busy: bool) -> bool {
        self.recall();
        let Some(party) = &mut self.party else {
            return false;
        };
        if party.hop.is_some() {
            self.fly_on();
            return false;
        }
        party.watch_door();
        let deeds = std::mem::take(&mut party.deeds);
        party.link.step(input, deeds, party.unix);
        let mut opened = false;
        while let Some(next) = self.party.as_mut().and_then(|party| party.link.due()) {
            match next {
                Next::World(bytes) => self.renew(&bytes),
                Next::Turn(turn) => opened |= self.take_turn(&turn, busy),
            }
            self.meet_friends();
            self.step_talks();
        }
        if self.is_crossing() {
            self.sail();
        }
        self.keep_in_touch();
        self.look_ahead();
        opened
    }

    /// Вернуть миру своего котика, каким мир его знает.
    fn recall(&mut self) {
        if let Some(party) = &mut self.party {
            party.foresight.recall(&mut self.world);
        }
    }

    /// Показать его там, где он окажется, и сразу же — что сделали его лапы.
    fn look_ahead(&mut self) {
        let Some(party) = &mut self.party else { return };
        let news = party.foresight.show(&mut self.world, party.link.ahead());
        if let Some(slot) = party.chosen {
            self.world.bag.selected = slot;
        }
        for event in &news {
            self.cues.extend(self.world.paws_cue(event));
            self.sparks.dig(&self.world, event);
        }
    }

    /// Мир дошёл до того, что игрок уже видел. Второй раз тот же блок не звенит.
    fn recognize(&mut self) {
        let Some(party) = &mut self.party else { return };
        party.known = party.foresight.recognize(&self.world.paws.events);
        for event in &party.known {
            let cue = self.world.paws_cue(event);
            let cues = &mut self.world.ear.cues;
            if let Some(place) = cues.iter().position(|heard| Some(*heard) == cue) {
                cues.remove(place);
            }
        }
    }

    /// Дать ход своему котику: всё, что рисуем и говорим, — о нём.
    fn take_seat(&mut self) {
        let uid = self.party.as_ref().map_or(0, |party| party.link.uid());
        let seat = self.world.seat_of(uid).unwrap_or(0);
        self.world.pass_turn(seat);
    }

    fn take_turn(&mut self, turn: &Turn, busy: bool) -> bool {
        self.meet_crossings(turn);
        let before = self.look_back();
        let done = self.world.take_turn(turn);
        if let Some(party) = &mut self.party {
            party.link.played(&mut self.world);
        }
        self.take_seat();
        self.recognize();
        let opened = self.hear_world(before, busy);
        for crossing in &turn.crossings {
            match crossing {
                Crossing::Say(uid, n, text) => self.hear_line(*uid, *n, text),
                Crossing::FarPhrase(uid, phrase) => self.hear_far_phrase(*uid, *phrase),
                Crossing::Mend(n, text) => self.mend_talk(*n, text),
                Crossing::Tell(uid, words) if *uid == self.world.uid => self.heed_refusal(words),
                _ => {}
            }
        }
        let seat = self.world.seated();
        for (who, command, outcome) in done {
            match (&command, &outcome) {
                (Command::Say(words), Outcome::Heard(Some(text))) => {
                    self.hear_talk(who, words, text.clone())
                }
                (Command::Say(Words::Text(_)), Outcome::Heard(None)) if who == seat => {
                    self.drop_draft()
                }
                _ => {}
            }
            if who != seat {
                continue;
            }
            if let (&Command::Select(slot), Some(party)) = (&command, &mut self.party) {
                party.chosen = party.chosen.filter(|&chosen| chosen != slot);
            }
            self.touched |= !matches!(command, Command::Select(_) | Command::Say(_));
            // Окно открылось раньше, чем мир показал, что в ящике.
            let shows_chest = matches!(command, Command::OpenBag(Some(_)));
            self.heed(command, outcome);
            if shows_chest {
                self.window.waits = false;
                self.show_orders();
            }
        }
        opened
    }

    /// Кто пришёл и кто ушёл. Спрашиваем до хода: ушедшего мир потом не вспомнит.
    fn meet_crossings(&mut self, turn: &Turn) {
        // О том, кто прилетел от соседей, скажет сам мир.
        let flew = |uid| {
            let mut crossings = turn.crossings.iter();
            crossings.any(|crossing| matches!(crossing, Crossing::Arrive(who, _) if *who == uid))
        };
        let landing = turn.crossings.iter().filter_map(|crossing| match crossing {
            Crossing::Land(traveler) => Some(traveler.uid),
            _ => None,
        });
        let landing: Vec<i64> = landing.collect();
        for crossing in &turn.crossings {
            let words = match crossing {
                Crossing::Join(guest) if flew(guest.uid) => continue,
                Crossing::Join(guest) => {
                    // Друг тут уже что-то построит, поэтому край пора хранить, даже если хозяин лишь гуляет.
                    self.touched = true;
                    let nick = &guest.sower.nick;
                    if guest.greets.has_treat {
                        format!("{nick} прилетает из дома!")
                    } else {
                        format!("{nick} теперь играет с тобой")
                    }
                }
                Crossing::Part(uid) => {
                    let Some(who) = self.world.seat_of(*uid) else {
                        continue;
                    };
                    let (nick, flown) = (self.world.nick_of(who), self.world.departure_of(who));
                    match flown.map(|flown| (flown.to, self.world.port_name(flown.to))) {
                        Some((Port::World(_), name)) => format!("{nick} летит в мир «{name}»."),
                        Some((Port::Star(_), name)) => format!("{nick} летит к звезде «{name}»."),
                        Some((Port::Cradle, _)) => format!("{nick} летит в новый мир."),
                        Some((Port::Home, _)) => format!("{nick} летит домой."),
                        Some((_, name)) => format!("{nick} летит в край «{name}»."),
                        None => format!("{nick} выходит из игры"),
                    }
                }
                Crossing::FarFriends(friends) => {
                    self.meet_far_friends(friends, &landing);
                    continue;
                }
                // Это мир скажет сам.
                Crossing::Notice(_) | Crossing::Tell(..) => continue,
                Crossing::Say(..) | Crossing::Mend(..) | Crossing::Rest(_) => continue,
                Crossing::FarPhrase(..) => continue,
                Crossing::Worlds(_) | Crossing::Arrive(..) | Crossing::Letter(_) => continue,
                Crossing::Land(_) | Crossing::Common(_) | Crossing::Seen(_) => continue,
                Crossing::Plan(_) => continue,
            };
            self.say(&words);
        }
    }

    /// Хозяин прислал мир заново: после обрыва или потому, что миры разошлись.
    fn renew(&mut self, bytes: &[u8]) {
        let (land, best) = (self.world.land.seed, self.running_best());
        let flight = self.world.voyage.flight.filter(|_| self.is_crossing());
        if !self.world.renew(bytes) {
            return;
        }
        self.take_seat();
        self.meet_win(best);
        if self.world.land.seed != land {
            self.arrive();
            return flight.map_or((), |time| self.come_down(time));
        }
        self.view = look_over(&self.world);
        self.minimap = Minimap::new(&self.world);
        self.fog = Fog::default();
        self.fog.step(&self.world, 0.);
    }

    /// Хозяин пропал — стучимся снова. Котик и вещи ждут там, где их знает мир.
    fn keep_in_touch(&mut self) {
        let Some(party) = &mut self.party else { return };
        let Link::Visit(visit) = &mut party.link else {
            return;
        };
        party.adrift = match visit.status() {
            Status::Playing => 0,
            _ => party.adrift + 1,
        };
        match visit.status() {
            Status::Over(
                end @ (End::Closed
                | End::Refused(
                    Refusal::Build | Refusal::Full | Refusal::Barred | Refusal::Stranger,
                )),
            ) => {
                party.over = Some(end);
            }
            Status::Over(_) if party.adrift < PATIENCE => visit.again(self.world.guest()),
            Status::Over(end) => party.over = Some(end),
            _ => {}
        }
    }
}
