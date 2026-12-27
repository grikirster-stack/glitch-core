//! Игра с друзьями (ADR-041). Мир живёт ходами, которые приходят по сети, и у гостя от кнопки до мира
//! проходит около десятой доли секунды. Поэтому своего котика показываем там, где он окажется, когда мир
//! дойдёт до последнего ввода. А вещи и постройки — какими их знает мир.
#[cfg(test)]
mod tests;

use super::{friends::Friend, look_over, Scene};
use mur_glitch_core::{
    fog::Fog,
    minimap::Minimap,
    paws,
    world::{Command, Crossing, Foresight, GameWorld, Input, Turn},
};
use mur_glitch_net::{own_address, End, Host, Link, Next, Refusal, Status, Visit, Wire};

/// Столько шагов пробуем вернуться к хозяину, который пропал.
const PATIENCE: u32 = 60 * 60;

/// Связь с друзьями и всё, что о них помнит экран.
pub(crate) struct Party {
    link: Link,
    unix: i64,
    /// Дела из окон. Уйдут со следующим шагом.
    deeds: Vec<Command>,
    /// Ячейка быстрого ряда, которую игрок уже выбрал, а мир ещё нет.
    chosen: Option<usize>,
    truth: Option<Truth>,
    pub(super) friends: Vec<Friend>,
    /// Адрес хозяина: по нему найдёт мир тот, кто не увидел его в списке.
    pub(super) address: String,
    /// Сколько шагов хозяина не слышно.
    adrift: u32,
    over: Option<End>,
}

/// Своё, каким его знает мир. На экране оно впереди.
struct Truth {
    seen: Foresight,
    selected: usize,
}

impl Drop for Party {
    /// Как бы игра ни кончилась, друзья узнают об этом сразу.
    fn drop(&mut self) {
        self.link.leave();
    }
}

impl Party {
    fn new(link: Link, address: String) -> Self {
        Self {
            link,
            unix: 0,
            deeds: Vec::new(),
            chosen: None,
            truth: None,
            friends: Vec::new(),
            address,
            adrift: 0,
            over: None,
        }
    }

    pub(super) fn ask(&mut self, command: Command) {
        if let Command::Select(slot) = command {
            self.chosen = Some(slot);
        }
        self.deeds.push(command);
    }
}

impl Scene {
    /// Открыть свой мир друзьям.
    pub(crate) fn invite(&mut self, wire: Box<dyn Wire>, port: u16) {
        let world = &mut self.world;
        world.open_to_friends();
        let nick = world.sower.nick.clone();
        let title = match world.title.as_str() {
            "" => format!("Мир котика {nick}"),
            title => title.into(),
        };
        let own = own_address().map_or(String::new(), |own| own.to_string());
        let address = match port {
            mur_glitch_net::PORT => own,
            port => format!("{own}:{port}"),
        };
        let link = Link::Host(Host::new(wire, &title, &nick));
        self.party = Some(Party::new(link, address));
        self.say("Мир открыт. Друзья жмут «Играть вместе»");
    }

    /// Мир из сети уже открыт, дальше его ведёт эта связь.
    pub(crate) fn join(&mut self, visit: Visit) {
        self.party = Some(Party::new(Link::Visit(visit), String::new()));
        self.meet_friends();
    }

    /// Больше никого не ждём. Мир хозяина снова одиночный, гость с ним прощается.
    pub(crate) fn part(&mut self) {
        self.recall();
        let is_host = !self.is_visiting();
        if self.party.take().is_some() && is_host {
            self.world.close_to_friends();
        }
    }

    /// Чужой ли это мир. Его хранит хозяин.
    pub(crate) fn is_visiting(&self) -> bool {
        let party = self.party.as_ref();
        party.is_some_and(|party| matches!(party.link, Link::Visit(_)))
    }

    /// Почему игра в гостях кончилась.
    pub(crate) fn farewell(&self) -> Option<End> {
        self.party.as_ref()?.over
    }

    /// Мир для файла, пока играют друзья. Перед записью закрывают окна и будят погибших, а трогать
    /// настоящий мир нельзя: у остальных он остался бы прежним. `None` — игра одиночная.
    pub(crate) fn copy_to_save(&mut self) -> Option<GameWorld> {
        self.party.as_ref()?;
        self.recall();
        self.world.share_turn();
        let mut copy = GameWorld::from_snapshot(&self.world.snapshot())?;
        self.take_seat();
        copy.close_bag();
        copy.wake_home();
        Some(copy)
    }

    /// Что сказать, пока хозяина не слышно.
    pub(super) fn waiting_words(&self) -> Option<String> {
        let party = self.party.as_ref()?;
        (party.adrift > 0).then(|| {
            let left = PATIENCE.saturating_sub(party.adrift).div_ceil(60);
            format!("Хозяин мира пропал. Ждём ещё {left} с")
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
        let deeds = std::mem::take(&mut party.deeds);
        party.link.step(input, deeds, party.unix);
        let (mut opened, mut lived) = (false, false);
        while let Some(next) = self.party.as_mut().and_then(|party| party.link.due()) {
            match next {
                Next::World(bytes) => self.renew(&bytes),
                Next::Turn(turn) => opened |= self.take_turn(&turn, busy),
            }
            lived = true;
        }
        if lived {
            self.meet_friends();
        }
        self.keep_in_touch();
        self.look_ahead();
        opened
    }

    /// Вернуть миру своего котика, каким мир его знает.
    fn recall(&mut self) {
        let truth = self.party.as_mut().and_then(|party| party.truth.take());
        if let Some(Truth { seen, selected }) = truth {
            (self.world.hero, self.world.paws.aim) = (seen.hero, seen.aim);
            self.world.bag.selected = selected;
        }
    }

    /// Показать его там, где он окажется.
    fn look_ahead(&mut self) {
        let Some(party) = &mut self.party else { return };
        let world = &mut self.world;
        let ahead = world.foresee(party.link.ahead());
        let aim: Option<paws::Cell> = std::mem::replace(&mut world.paws.aim, ahead.aim);
        let hero = std::mem::replace(&mut world.hero, ahead.hero);
        let selected = world.bag.selected;
        if let Some(slot) = party.chosen {
            world.bag.selected = slot;
        }
        let seen = Foresight { hero, aim };
        party.truth = Some(Truth { seen, selected });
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
        let opened = self.hear_world(before, busy);
        let seat = self.world.seated();
        for (_, command, outcome) in done.into_iter().filter(|(who, ..)| *who == seat) {
            if let (Command::Select(slot), Some(party)) = (command, &mut self.party) {
                party.chosen = party.chosen.filter(|&chosen| chosen != slot);
            }
            self.touched |= !matches!(command, Command::Select(_));
            self.heed(command, outcome);
            if let Command::OpenBag(Some(_)) = command {
                // Окно открылось раньше, чем мир показал, что в ящике.
                self.show_orders();
            }
        }
        opened
    }

    /// Кто пришёл и кто ушёл. Спрашиваем до хода: ушедшего мир потом не вспомнит.
    fn meet_crossings(&mut self, turn: &Turn) {
        for crossing in &turn.crossings {
            let words = match crossing {
                Crossing::Join(guest) => format!("{} теперь играет с тобой", guest.sower.nick),
                Crossing::Part(uid) => {
                    let Some(who) = self.world.seat_of(*uid) else {
                        continue;
                    };
                    format!("{} выходит из игры", self.world.nick_of(who))
                }
            };
            self.say(&words);
        }
    }

    /// Хозяин прислал мир заново: после обрыва или потому, что миры разошлись.
    fn renew(&mut self, bytes: &[u8]) {
        let land = self.world.land.seed;
        if !self.world.renew(bytes) {
            return;
        }
        self.take_seat();
        if self.world.land.seed != land {
            return self.arrive();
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
            Status::Over(end @ (End::Closed | End::Refused(Refusal::Build | Refusal::Full))) => {
                party.over = Some(end);
            }
            Status::Over(_) if party.adrift < PATIENCE => visit.again(self.world.guest()),
            Status::Over(end) => party.over = Some(end),
            _ => {}
        }
    }
}
