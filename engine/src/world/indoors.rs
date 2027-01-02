//! Котик в гостях: входит в домик или в котолёт, трогает вещи, говорит с хозяином и выходит. Правила —
//! `_enter_house`, `_leave_house`, `rocket_entry` и `_local_interaction_input` из
//! scripts/entities/player.gd. Что бывает от вещей домика, — в [`home`], а вещи кабины — из
//! scripts/entities/rocket_cabin.gd.

mod home;

use super::{touch::BOX, Deed, GameWorld, Input, Rocket, Sister, StarPhase, Tap, Target};
use crate::{
    body::{cell_of, center, TILE},
    cabin::Dials,
    canvas::Rect,
    catalog::Machine as Kind,
    daily::Goal,
    math::Vec2,
    rng::Rng,
    room::{Fixture, Room, Thing},
    sound::Sound,
    state::State,
    terrain::Biome,
    worldgen::{house::House, Cell},
};
use alloc::{string::String, vec::Vec};

/// До двери домика и до дверцы котолёта E достаёт с такого расстояния, а сам проём — вот такой.
const DOOR_REACH: f64 = 20.0;
const HATCH_REACH: f64 = 22.0;
/// Карточка уже зовёт в котолёт: дверца достаёт до котика дальше.
const CALLED_REACH: f64 = 44.0;
const DOORWAY: Rect = Rect::new(-11.0, -30.0, 22.0, 46.0);
/// На крыльце котик стоит на столько ниже середины проёма.
const PORCH: f64 = 4.0;
/// Палец и курсор могут промахнуться мимо вещи на столько.
const SLOP: f64 = 6.0;

/// Цель клавиши E, которая стоит в этой точке.
fn target(deed: Deed, place: Vec2) -> Target {
    let (x, y) = cell_of(place);
    Target {
        cell: Cell { x, y },
        deed,
    }
}

/// Рамка вокруг середины вещи, в которую попадает палец: шириной с неё саму.
fn frame_of(width: i32) -> Rect {
    let half = (f64::from(width) * TILE * 0.5 + SLOP) as f32;
    Rect::new(-half, BOX.y, half * 2.0, BOX.h)
}

/// У кого котик в гостях и что там уже было.
#[derive(State)]
pub(super) struct Visit {
    room: Room,
    /// Номер дома. `None` — это кабина котолёта.
    house: Option<usize>,
    /// Случай этого дома: по нему открываются книжки на полке.
    dice: Rng,
    /// Сколько раз спрашивали вещи хозяина и сколько листков прочли на доске ратуши.
    tales: usize,
    pages: usize,
}

impl Visit {
    fn new(room: Room, house: Option<usize>, dice: Rng) -> Self {
        Self {
            room,
            house,
            dice,
            tales: 0,
            pages: 0,
        }
    }

    pub fn room(&self) -> &Room {
        &self.room
    }

    /// Номер дома. `None` — это кабина котолёта.
    pub fn house(&self) -> Option<usize> {
        self.house
    }

    /// Друг в той же комнате.
    pub fn is_shared(&self, other: Option<&Self>) -> bool {
        other.is_some_and(|other| other.house == self.house)
    }
}

impl GameWorld {
    /// Комната, в которой сейчас котик.
    pub fn room(&self) -> Option<&Room> {
        self.visit.as_ref().map(|visit| &visit.room)
    }

    /// Номер дома, в котором он в гостях. В кабине котолёта — `None`.
    pub fn guest_of(&self) -> Option<usize> {
        self.visit.as_ref()?.house
    }

    /// Сам этот дом.
    pub fn visited(&self) -> Option<&House> {
        Some(&self.land.houses[self.guest_of()?].house)
    }

    /// Что показывают приборы кабины.
    pub fn dials(&self) -> Dials {
        let voyage = &self.voyage;
        Dials {
            time: self.clock.seconds,
            is_night: self.clock.is_night(),
            countdown: voyage.countdown,
            flies: voyage.flight.is_some(),
            fuel: voyage.fuel(),
            fuels: voyage.siege.fuels,
            here: self.land.biome,
            target: self.destination(),
            open: Biome::ALL.map(|land| self.can_fly(land)),
            worlds: self.world_dots(),
            hold: Vec::new(),
        }
    }

    /// Соседние миры на карте кабины: край, пускают ли туда сейчас и туда ли летим.
    fn world_dots(&self) -> Vec<(Biome, bool, bool)> {
        if !self.flies_out() {
            return Vec::new();
        }
        let course = self.course();
        let dot = |sister: &Sister| {
            let is_target = course == Some(sister.id.into());
            (sister.biome, sister.shut(1).is_none(), is_target)
        };
        self.sisters.iter().map(dot).collect()
    }

    // ------------------------------------------------------------------ ДВЕРИ

    /// Дом, у двери которого стоит котик.
    pub(super) fn house_near(&self) -> Option<usize> {
        let hero = self.hero.position;
        let mut lots = self.land.houses.iter();
        lots.position(|lot| lot.door().distance_to(hero) < DOOR_REACH)
    }

    /// Есть ли дверь домика ближе стольких точек от этой клетки. У двери E зовёт в гости, что бы ни стояло рядом.
    pub(super) fn is_by_door(&self, Cell { x, y }: Cell, away: f64) -> bool {
        let at = center((x, y));
        let mut lots = self.land.houses.iter();
        lots.any(|lot| lot.door().distance_to(at) < away)
    }

    /// Дверца котолёта, у которой он стоит. Собранного и на земле.
    fn hatch_near(&self) -> Option<Vec2> {
        let rocket = self.voyage.rocket.as_ref()?;
        let ready = rocket.build >= 1.0 && self.voyage.flight.is_none();
        let hatch = rocket.hatch();
        let away = hatch.distance_to(self.hero.position);
        let near = away < HATCH_REACH || away < CALLED_REACH && self.calls_inside();
        (ready && near).then_some(hatch)
    }

    /// Карточка ведёт в кабину: на борт, к карте или к красной кнопке.
    fn calls_inside(&self) -> bool {
        let is_ready = || !self.is_beyond() && self.launch_hitch().is_none();
        self.boards_now() || !self.bell_only && (self.calls_to_lens() || is_ready())
    }

    /// Карточка зовёт в котолёт: в главе — к старту, а на звезде — домой с колокольчиком.
    fn boards_now(&self) -> bool {
        self.calls_aboard() || self.is_star() && self.afar.phase == StarPhase::Found
    }

    /// Дверца, которой достанется E. Доске склада, сундуку и починке рядом она уступает: E у того,
    /// на что показали, а иначе — у того, кто ближе. `thing` — кому E досталась бы без дверцы.
    fn hatch(&self, aim: Cell, thing: Option<Target>) -> Option<Vec2> {
        let hatch = self.hatch_near()?;
        let is_far = hatch.distance_to(self.hero.position) >= HATCH_REACH && !self.boards_now();
        let is_rival = |target: &Target| match target.deed {
            Deed::Repair => true,
            // У самого котолёта растёт яблоня, и издали E досталась бы ей. А остальному он издали уступает.
            Deed::Pick => is_far && aim == target.cell,
            // Котолёт главы встаёт на лагерь, и сундук лагеря оказывается у самой дверцы. На звезде там же сундук с
            // гостинцами.
            Deed::Open if self.boards_now() => false,
            Deed::Open => {
                let building = self.building_at(target.cell).map(|i| &self.buildings[i]);
                building.is_some_and(|b| b.kind == Kind::Storage || b.chest.is_some()) || is_far
            }
            Deed::Dismantle => is_far,
            // Котик погиб у самой дверцы, и могилка встала в проёме: надпись прочтут и шагом дальше.
            Deed::Grave if !self.bell_only => false,
            // Горелки для дуг стоят в двух шагах от котолёта: показали на горелку — ей и E. В Godot котик, который стоял
            // у дверцы, вместо этого садился в котолёт.
            _ => is_far || !self.bell_only && aim == target.cell,
        };
        let Some(Target { cell, .. }) = thing.filter(is_rival) else {
            return Some(hatch);
        };
        let middle = |Cell { x, y }: Cell| center((x, y));
        let shown = middle(aim) - hatch;
        let away = |at: Vec2| at.distance_to(self.hero.position);
        let aside = || DOORWAY.contains(shown.x, shown.y) || away(middle(cell)) >= away(hatch);
        (aim != cell && aside()).then_some(hatch)
    }

    /// Дверь, в которую войдёт E: у домика она важнее всего вокруг, а дверца котолёта — после доски
    /// склада и починки. `thing` — кому E досталась бы без двери.
    pub(super) fn entrance(&self, aim: Cell, thing: Option<Target>) -> Option<Vec2> {
        let house = self
            .house_near()
            .map(|house| self.land.houses[house].door());
        house.or_else(|| self.hatch(aim, thing))
    }

    /// Показали на дверь, у которой стоит котик, или чуть мимо неё.
    pub(super) fn shows_door(&self, at: Vec2) -> bool {
        let house = self
            .house_near()
            .map(|house| self.land.houses[house].door());
        house.or_else(|| self.hatch_near()).is_some_and(|door| {
            let spot = at - door;
            BOX.contains(spot.x, spot.y)
        })
    }

    /// Показали на дверь домика, до которой ещё надо дойти.
    pub(super) fn shows_far_door(&self, at: Vec2) -> bool {
        let mut lots = self.land.houses.iter();
        lots.any(|lot| {
            let spot = at - lot.door();
            DOORWAY.contains(spot.x, spot.y)
        })
    }

    /// E у двери — войти, в комнате — тронуть вещь, поговорить с хозяином или выйти. `true` — котик
    /// внутри, и до мира лапы не достают.
    pub(super) fn visit_room(&mut self, input: Input) -> bool {
        if self.key.is_fresh(input.touch) {
            let at = input.hands.at;
            let shown = self.shown_at_hand(at).filter(|_| input.points);
            let target = shown.or_else(|| self.find_target(self.aim_cell(at), input.points));
            match target.map(|target| target.deed) {
                Some(Deed::Enter) => match self.house_near() {
                    Some(house) => self.enter_house(house),
                    None => self.enter_rocket(),
                },
                Some(Deed::Leave) => self.leave_room(),
                Some(Deed::Handle(thing)) => self.handle(thing),
                Some(Deed::Talk) if self.visit.is_some() => {
                    self.reply = self.talker().and_then(|npc| self.talk_to(npc));
                    self.key.spend();
                }
                _ => {}
            }
        }
        let inside = self.visit.is_some();
        if inside {
            self.key.wait(input.touch);
            self.paws.release();
        }
        inside
    }

    fn enter(&mut self, visit: Visit) {
        self.hero.cross(visit.room.threshold(), true);
        self.visit = Some(visit);
        self.key.spend();
        self.hear(Sound::Place, -12.0, 1.4);
    }

    fn enter_rocket(&mut self) {
        if let Some(rocket) = &self.voyage.rocket {
            let room = Room::cabin(rocket.cell, self.flies_out());
            self.enter(Visit::new(room, None, Rng::new(0)));
        }
    }

    fn enter_house(&mut self, number: usize) {
        let lot = &self.land.houses[number];
        let (room, dice) = Room::furnished(&lot.house, self.land.biome, lot.floor());
        self.enter(Visit::new(room, Some(number), dice));
    }

    /// Крыльцо того дома или котолёта, в котором котик в гостях.
    pub(super) fn porch(&self) -> Option<Vec2> {
        self.porch_of(self.visit.as_ref()?)
    }

    pub(super) fn porch_of(&self, visit: &Visit) -> Option<Vec2> {
        match visit.house {
            Some(house) => Some(self.land.houses[house].door().offset(0.0, PORCH)),
            None => self.voyage.rocket.as_ref().map(Rocket::porch),
        }
    }

    /// Выйти на улицу к той же двери.
    pub(super) fn leave_room(&mut self) {
        let porch = self.porch().unwrap_or(self.hero.position);
        self.hero.cross(porch, false);
        self.visit = None;
        self.key.spend();
        self.hear(Sound::Place, -12.0, 1.2);
    }

    /// Котолёт съехал вниз, и кабина вместе с ним.
    pub(super) fn drop_cabin(&mut self) {
        let mut cabin = self.visit.as_mut().filter(|visit| visit.house.is_none());
        if let Some(cabin) = &mut cabin {
            cabin.room.corner.y += TILE as f32;
        }
    }

    // ------------------------------------------------------------------ ВЕЩИ

    /// Что E сделает в комнате: дверь, потом вещь, к которой ведёт карточка, а потом вещь или хозяин — кто из них
    /// ближе.
    pub(super) fn room_target(&self, room: &Room) -> Option<Target> {
        let at = self.hero.position;
        if room.leads_out(at) {
            return Some(target(Deed::Leave, room.threshold()));
        } else if let Some((thing, place)) = self.called_thing(room) {
            return Some(target(Deed::Handle(thing), place));
        }
        let thing = room.thing_near(at);
        if let Some(host) = self.host_first(thing.map(|(_, place)| place)) {
            return Some(target(Deed::Talk, host));
        }
        thing.map(|(thing, place)| target(Deed::Handle(thing), place))
    }

    /// Вещь комнаты, к которой ведёт карточка «Сейчас», если лапа до неё достаёт: линза, находка задания дня, а в
    /// готовом котолёте — красная кнопка. Вещи стоят вплотную, и E досталась бы креслу. В Godot ей достаётся ближняя.
    pub(super) fn called_thing(&self, room: &Room) -> Option<(Thing, Vec2)> {
        if self.bell_only {
            return None;
        }
        let at_hand = |is_wanted: &dyn Fn(Fixture) -> bool| {
            let found = room.find(is_wanted);
            found.filter(|(thing, _)| room.reaches(self.hero.position, thing))
        };
        let lens = at_hand(&|kind| matches!(kind, Fixture::Map | Fixture::Telescope));
        let daily = || {
            self.daily_fixture()
                .and_then(|wanted| at_hand(&|kind| kind == wanted))
        };
        let button = || {
            let is_ready = || self.voyage.countdown.is_none() && self.launch_hitch().is_none();
            at_hand(&|kind| kind == Fixture::Button).filter(|_| is_ready())
        };
        let lens = lens.filter(|_| self.calls_to_lens());
        lens.or_else(daily).or_else(button)
    }

    /// Где в этой комнате стоит такая вещь. В Godot карточка и изнутри показывает на дверь.
    pub(super) fn place_in_room(&self, kind: Fixture) -> Option<Vec2> {
        let room = self.room().filter(|_| !self.bell_only)?;
        room.find(|known| known == kind).map(|(_, place)| place)
    }

    /// Куда идти котику в гостях, если дело ждёт в этой точке: к вещи этой комнаты, к её хозяину, а на улицу — к двери.
    pub fn goal_inside(&self, at: Vec2) -> Option<Vec2> {
        let room = self.room()?;
        let host = self.host().map(|npc| &self.villagers[npc]);
        Some(if room.thing_at(at).is_some() {
            at
        } else if let Some(host) = host.filter(|host| host.home == at) {
            host.body.at
        } else {
            room.threshold()
        })
    }

    /// На что показали в комнате и достаёт ли туда лапа. Вещи стоят вплотную, и из двух под пальцем это та, чья
    /// середина ближе. Хозяин стоит перед ними, но не перед той, к которой ведёт карточка.
    fn shown_in_room(&self, room: &Room, at: Vec2) -> Option<(Target, bool)> {
        let hero = self.hero.position;
        let aside = |place: Vec2, width: i32| {
            let spot = at - place;
            let is_under = frame_of(width).contains(spot.x, spot.y);
            is_under.then_some(spot.x.abs())
        };
        let called = self.called_thing(room).filter(|(thing, place)| {
            let half = f64::from(thing.width) * TILE * 0.5;
            aside(*place, thing.width).is_some_and(|away| f64::from(away) <= half)
        });
        if let Some((thing, place)) = called {
            return Some((target(Deed::Handle(thing), place), true));
        }
        let host = self.host().map(|npc| self.villagers[npc].body.at);
        if let Some(place) = host.filter(|&place| aside(place, 1).is_some()) {
            return Some((target(Deed::Talk, place), self.talker().is_some()));
        }
        let things = room.things.iter().filter_map(|&thing| {
            let place = room.corner + room.middle(&thing);
            let is_near = room.reaches(hero, &thing);
            Some((
                aside(place, thing.width)?,
                Deed::Handle(thing),
                place,
                is_near,
            ))
        });
        let door = room.threshold();
        let door = aside(door, 1).map(|away| (away, Deed::Leave, door, room.at_door(hero)));
        let nearest = things.chain(door).min_by(|(a, ..), (b, ..)| a.total_cmp(b));
        nearest.map(|(_, deed, place, is_near)| (target(deed, place), is_near))
    }

    /// Кому в комнате достанется E от того, кто показал в эту точку: вещи под ней, если лапа достаёт.
    fn shown_at_hand(&self, at: Vec2) -> Option<Target> {
        let (target, is_near) = self.shown_in_room(self.room()?, at)?;
        is_near.then_some(target)
    }

    /// Кому достанется E, пока мышь показывает сюда: в комнате — вещи под ней, а если лапа до неё не достаёт, ближней.
    pub fn target_under(&self, at: Vec2) -> Option<Target> {
        let shown = self.shown_at_hand(at);
        shown.or_else(|| self.target(self.aim_cell(at)))
    }

    /// Кнопка мыши или палец в комнате: блоков тут не ставят, это всегда E — для того, на что показали, хоть рядом
    /// есть вещь и поближе. Лапа не достаёт — котика зовут подойти.
    pub(super) fn tap_in_room(&self, room: &Room, at: Vec2) -> Option<Tap> {
        if !self.bell_only {
            let (_, is_near) = self.shown_in_room(room, at)?;
            return Some(if is_near { Tap::Use } else { Tap::Far });
        }
        // В Godot палец трогает только то, что и так досталось бы E.
        let (area, place) = match self.room_target(room)?.deed {
            Deed::Leave => (BOX, room.threshold()),
            Deed::Talk => (BOX, self.villagers[self.talker()?].body.at),
            _ => {
                let (thing, place) = room.thing_near(self.hero.position)?;
                (frame_of(thing.width), place)
            }
        };
        let spot = at - place;
        area.contains(spot.x, spot.y).then_some(Tap::Use)
    }

    /// Что сделает E или лесенка в комнате. Хозяин и пустое место молчат: о разговоре скажет сам
    /// клиент.
    pub fn room_words(&self) -> Option<String> {
        self.words_of(None)
    }

    /// То же, пока мышь показывает сюда: слова о том, чему и правда достанется E.
    pub fn room_words_under(&self, at: Vec2) -> Option<String> {
        self.words_of(self.shown_at_hand(at).map(|target| target.deed))
    }

    fn words_of(&self, shown: Option<Deed>) -> Option<String> {
        match self.visit.as_ref()?.house {
            Some(_) => self.home_words(shown),
            None => self.cabin_words(shown),
        }
    }

    /// Курс на следующий соседний мир.
    fn turn_map(&mut self) -> String {
        let Some(next) = self.turn_course(1) else {
            return String::new();
        };
        let answer = self.set_course(next);
        answer.words(self)
    }

    /// Тронуть вещь. Что из этого вышло, говорит сама игра, а окна открывает клиент.
    fn handle(&mut self, thing: Thing) {
        let secrets = self.purse.paid.len();
        match thing.kind {
            // Тайник, из которого рыбки уже забрали, тоже в счёт: заглянул — нашёл.
            Fixture::Secret => self.note_task(Goal::Secret),
            Fixture::Telescope => self.note_task(Goal::Scope),
            _ => {}
        }
        let words = match thing.kind {
            Fixture::Seat => "Ремни пристёгнуты! Все на борту — жми красную кнопку!".into(),
            Fixture::Gauge => self.gauge_words(),
            Fixture::Hold => self.use_hold(),
            Fixture::Button => {
                let hitch = self.press_button();
                hitch.map_or_else(String::new, |hitch| hitch.words(self))
            }
            // У сервера с соседями карта листает их миры: в линзу видны только края Мурры.
            Fixture::Map if self.flies_out() => self.turn_map(),
            // Карта Мурры и телескоп открывают линзу.
            Fixture::Map | Fixture::Telescope => String::new(),
            _ => self.handle_home(thing),
        };
        let works = match thing.kind {
            Fixture::Bed => self.hero.nap.is_some(),
            Fixture::Secret => self.purse.paid.len() > secrets,
            _ => true,
        };
        self.handled = Some((thing, works));
        if !words.is_empty() {
            self.said.push(words);
        }
        self.key.spend();
        self.hear(Sound::Pickup, -10.0, 1.3);
    }
}
