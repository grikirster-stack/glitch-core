//! Котик в гостях: входит, трогает вещи и выходит. Пока комната одна — кабина котолёта. Правила —
//! `_enter_house`, `_leave_house`, `rocket_entry` и `_local_interaction_input` из
//! scripts/entities/player.gd, вещи кабины — scripts/entities/rocket_cabin.gd.

use super::{touch::BOX, Answer, Deed, GameWorld, Hitch, Input, Rocket, Tap, Target};
use crate::{
    body::{cell_of, center, TILE},
    cabin::Dials,
    canvas::Rect,
    catalog::Machine as Kind,
    math::Vec2,
    room::{Fixture, Room},
    sound::Sound,
    terrain::Biome,
    worldgen::Cell,
};
use alloc::string::String;

/// Дверца котолёта: E достаёт до неё с такого расстояния, а сам проём — вот такой.
const HATCH_REACH: f64 = 22.0;
const HATCH: Rect = Rect::new(-11.0, -30.0, 22.0, 46.0);
/// Палец и курсор могут промахнуться мимо вещи на столько.
const SLOP: f64 = 6.0;

impl GameWorld {
    /// Комната, в которой сейчас котик.
    pub fn room(&self) -> Option<&Room> {
        self.room.as_ref()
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
        }
    }

    /// Дверца котолёта, у которой стоит котик. Собранного и на земле.
    fn hatch_near(&self) -> Option<Vec2> {
        let rocket = self.voyage.rocket.as_ref()?;
        let ready = rocket.build >= 1.0 && self.voyage.flight.is_none();
        let hatch = rocket.hatch();
        let near = hatch.distance_to(self.hero.position) < HATCH_REACH;
        (ready && near).then_some(hatch)
    }

    /// Дверца, которой достанется E. Доске склада и сундуку рядом она уступает: E у того, на что
    /// показали, а иначе — у того, кто ближе. `thing` — кому E досталась бы без дверцы.
    pub(super) fn hatch(&self, aim: Cell, thing: Option<Target>) -> Option<Vec2> {
        let hatch = self.hatch_near()?;
        let is_store = |target: &Target| {
            let building = self.building_at(target.cell).map(|i| &self.buildings[i]);
            let opens = target.deed == Deed::Open;
            opens && building.is_some_and(|b| b.kind == Kind::Storage || b.chest.is_some())
        };
        let Some(Target { cell, .. }) = thing.filter(is_store) else {
            return Some(hatch);
        };
        let middle = |Cell { x, y }: Cell| center((x, y));
        let shown = middle(aim) - hatch;
        let away = |at: Vec2| at.distance_to(self.hero.position);
        let aside = || HATCH.contains(shown.x, shown.y) || away(middle(cell)) >= away(hatch);
        (aim != cell && aside()).then_some(hatch)
    }

    /// Показали на дверцу или чуть мимо неё.
    pub(super) fn shows_hatch(&self, at: Vec2) -> bool {
        self.hatch_near().is_some_and(|hatch| {
            let spot = at - hatch;
            BOX.contains(spot.x, spot.y)
        })
    }

    /// Что E сделает в комнате.
    pub(super) fn room_target(&self, room: &Room) -> Option<Target> {
        let at = self.hero.position;
        let (deed, place) = if room.leads_out(at) {
            (Deed::Leave, room.threshold())
        } else {
            let (thing, place) = room.thing_near(at)?;
            (Deed::Handle(thing), place)
        };
        let (x, y) = cell_of(place);
        let cell = Cell { x, y };
        Some(Target { cell, deed })
    }

    /// Правая кнопка или палец в комнате: блоков тут не ставят, это всегда E, если показали на то,
    /// что она тронет.
    pub(super) fn tap_in_room(&self, room: &Room, at: Vec2) -> Option<Tap> {
        let hero = self.hero.position;
        let (area, place) = if room.leads_out(hero) {
            (BOX, room.threshold())
        } else {
            // У вещи рамка шириной с неё саму.
            let half = (TILE * 0.5 + SLOP) as f32;
            let area = Rect::new(-half, BOX.y, half * 2.0, BOX.h);
            (area, room.thing_near(hero)?.1)
        };
        let spot = at - place;
        area.contains(spot.x, spot.y).then_some(Tap::Use)
    }

    /// E у дверцы — войти, в комнате — тронуть вещь или выйти. `true` — котик внутри, и до мира
    /// лапы не достают.
    pub(super) fn visit_room(&mut self, input: Input) -> bool {
        if self.key.is_fresh(input.touch) {
            let target = self.target(self.aim_cell(input.hands.at));
            match target.map(|target| target.deed) {
                Some(Deed::Enter) => self.enter_rocket(),
                Some(Deed::Leave) => self.leave_room(),
                Some(Deed::Handle(thing)) => self.handle(thing),
                _ => {}
            }
        }
        let inside = self.room.is_some();
        if inside {
            self.key.wait(input.touch);
            self.paws.release();
        }
        inside
    }

    fn enter_rocket(&mut self) {
        let Some(rocket) = &self.voyage.rocket else {
            return;
        };
        let room = Room::cabin(rocket.cell);
        self.hero.cross(room.threshold(), true);
        self.room = Some(room);
        self.key.spend();
        self.hear(Sound::Place, -12.0, 1.4);
    }

    /// Выйти на улицу к той же дверце.
    pub(super) fn leave_room(&mut self) {
        let porch = self.voyage.rocket.as_ref().map(Rocket::porch);
        self.hero.cross(porch.unwrap_or(self.hero.position), false);
        self.room = None;
        self.key.spend();
        self.hear(Sound::Place, -12.0, 1.2);
    }

    /// Тронуть вещь кабины. Что из этого вышло, говорит сама игра.
    fn handle(&mut self, thing: Fixture) {
        let words = match thing {
            Fixture::Seat => "Ремни пристёгнуты! Все на борту — жми красную кнопку!".into(),
            Fixture::Map => self.turn_map(),
            Fixture::Gauge => self.gauge_words(),
            Fixture::Button => self.press_button().map_or_else(String::new, Hitch::words),
        };
        self.handled = Some(thing);
        if !words.is_empty() {
            self.said.push(words);
        }
        self.key.spend();
        self.hear(Sound::Pickup, -10.0, 1.3);
    }

    /// Карта в кабине листает открытые края по кругу. В игре она открывает вид телескопа, он придёт
    /// следом.
    fn turn_map(&mut self) -> String {
        let answer = match self.turn_course(1) {
            Some(to) => self.set_course(to),
            None => Answer::NoRoute,
        };
        answer.words(self)
    }
}
