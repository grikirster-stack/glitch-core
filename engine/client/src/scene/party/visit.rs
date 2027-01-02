//! В гости из дома: котолёт двора несёт котика в один из «Наших миров» (engine/src/world/voyage/visit.rs). Пока туда не пустили, свой мир
//! стоит под звёздами как был. Пустили — его пишут в файл, и он ждёт. Не пустили — котолёт вернулся, и гостинец цел.
use super::{hop, hop::Hop, hop::Landing, Scene, CRUISE};
use crate::title::refusal;
use mur_glitch_core::{
    terrain::Biome,
    world::{GameWorld, Guest, Port, Shut, Sister, WorldId},
};
use mur_glitch_net::{End, Refusal, Visit};

/// Котик в дороге из дома.
pub(in crate::scene) struct Outing {
    to: WorldId,
    hop: Hop,
    end: Option<Arrival>,
}

/// Чем кончилась дорога.
enum Arrival {
    /// Мир соседа и связь с ним.
    There(Box<(GameWorld, Visit)>),
    Shut(End),
}

/// Из какого мира котик вернулся: его край, кто там живёт и как он зовётся.
pub(crate) struct Visited {
    land: Biome,
    keeper: String,
    title: String,
}

impl Scene {
    /// Пора ли узнать, кто сейчас в «Наших мирах»: котик дома, у доски котолёта или уже в кабине.
    pub(crate) fn looks_for_worlds(&self) -> bool {
        let is_free = self.party.is_none() && self.outing.is_none();
        let is_ready = self.board.is_some() || self.world.is_aboard(self.world.seated());
        is_free && is_ready && self.world.visits_worlds()
    }

    /// Вот они, «Наши миры», и кто в них сейчас.
    pub(crate) fn meet_worlds(&mut self, worlds: Vec<Sister>) {
        if self.looks_for_worlds() && self.world.sisters != worlds {
            self.world.sisters = worlds;
        }
    }

    /// Лежит ли курс в гости, а правил игры по сети котик ещё не читал.
    pub(in crate::scene) fn owes_rules(&self) -> bool {
        let is_visit = matches!(self.world.course(), Some(Port::World(_)));
        !self.knows_rules && is_visit && self.world.visits_worlds()
    }

    /// Правила прочитаны: снова доска, и можно собираться.
    pub(crate) fn obey_rules(&mut self) {
        self.knows_rules = true;
        self.resume();
        self.open_board();
    }

    /// Дом стоит под звёздами, а игра стучится к соседям.
    pub(super) fn set_out(&mut self, to: &Sister, me: Guest, secret: u64) {
        let wires = std::mem::replace(&mut self.wires, hop::wires());
        self.outing = Some(Box::new(Outing {
            to: to.id,
            hop: Hop::new(to, String::new(), None, (me, secret), wires),
            end: None,
        }));
    }

    /// Шаг дороги: свой мир стоит, движутся только звёзды.
    pub(in crate::scene) fn step_outing(&mut self) {
        self.sail();
        let Some(outing) = &mut self.outing else {
            return;
        };
        if outing.end.is_some() {
            return;
        }
        outing.end = outing.hop.step().map(|landing| match landing {
            Landing::World(bytes, visit, _) => match GameWorld::from_snapshot(&bytes) {
                Some(world) => Arrival::There((world, visit).into()),
                None => Arrival::Shut(End::Silent),
            },
            Landing::Lost(end) => Arrival::Shut(end),
        });
    }

    pub(super) fn outing_words(&self) -> Option<String> {
        Some(self.outing.as_ref()?.hop.words())
    }

    /// Долетел: мир соседа, а этот пора писать — котолёт в нём уже на площадке. Не пустили — котик снова дома, и `None`.
    pub(crate) fn take_arrival(&mut self) -> Option<Box<(GameWorld, Visit)>> {
        self.outing.as_ref()?.end.as_ref()?;
        let outing = self.outing.take()?;
        match outing.end? {
            Arrival::There(there) => {
                self.world.leave_for(outing.to);
                self.touched = true;
                Some(there)
            }
            Arrival::Shut(end) => {
                self.return_from(outing.to, end);
                None
            }
        }
    }

    /// Котолёт вернулся: туда не пустили, или дом не записался.
    pub(crate) fn return_from(&mut self, to: WorldId, end: End) {
        let why = match end {
            End::Refused(Refusal::Build) => Shut::Updating,
            End::Refused(Refusal::Full) => Shut::Full,
            _ => Shut::Silent,
        };
        self.world.fly_back(to, why);
        self.descent = Some(CRUISE);
        self.steam.land();
        self.hear_store();
        if let Some(words) = refusal(end) {
            self.warn(words);
        }
    }

    /// Дом не записался: котик остаётся, а гостинец снова в кабине. Что с записью, игра уже сказала.
    pub(crate) fn stay_home(&mut self) {
        if let Some(world) = self.world.visited_world() {
            self.return_from(world, End::Silent);
        }
    }

    /// Везёт ли котолёт котика из чужого мира домой.
    pub(crate) fn flies_home(&self) -> bool {
        let stays = self.party.as_ref().is_none_or(|party| party.stays);
        let flown = self.world.flown.as_ref().filter(|_| !stays);
        self.is_visiting() && flown.is_some_and(|flown| flown.to == Port::Home)
    }

    /// Из какого мира он летит.
    pub(crate) fn visited(&self) -> Visited {
        let keeper = self.world.charter().map(|charter| charter.name.clone());
        Visited {
            land: self.world.land.biome,
            keeper: keeper.unwrap_or_default(),
            title: self.world.title.clone(),
        }
    }

    /// Котик снова дома. Летал он в гости отсюда — в кабине ответный гостинец.
    pub(crate) fn come_home(&mut self, from: &Visited) {
        self.descent = Some(CRUISE);
        self.steam.land();
        self.say("Посадка! Мы дома.");
        if let Some(words) = self.world.come_from(from.land, &from.keeper, &from.title) {
            self.say(&words);
            self.touched = true;
        }
    }
}
