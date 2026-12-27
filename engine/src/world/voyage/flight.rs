//! Отсчёт и перелёт. Красная кнопка запускает отсчёт, потом шесть секунд котолёт летит среди звёзд, а
//! на середине пути прежний край ложится в запись и вокруг котика встаёт новый (`request_launch`,
//! `_host_process`, `travel` и `_landed` из scripts/world/voyage.gd).

use super::{is_sky, words::outfit, GameWorld, Rocket, Voyage, VoyageEvent, SKY, STEP, TALL};
use crate::{
    body::cell_of,
    catalog::{Known, Tile},
    godot::{Dictionary, Variant},
    legacy_save::LegacySave,
    lore::Page,
    math::floor,
    night::Night,
    sound::Sound,
    terrain::{Biome, WIDTH},
    world::{save, Player},
    worldgen::Cell,
};

/// Столько секунд идёт отсчёт.
pub(in crate::world) const COUNTDOWN: f64 = 10.0;
/// Столько длится полёт, и на этой секунде меняется мир.
pub const FLIGHT: f64 = 6.0;
const SWAP: f64 = 3.0;
/// Столько секунд котик неуязвим в полёте и после посадки.
const FLIES: f64 = 2.0;
const LANDS: f64 = 3.0;

/// Чего не хватает, чтобы лететь. Словами это скажет [`Hitch::words`].
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Hitch {
    /// Уже летим.
    Flies,
    /// Котолёт ещё собирается.
    Unbuilt,
    NoRoute,
    /// Над носом стоят блоки.
    Covered,
    /// В трюме нет груза для этого края.
    Empty(Biome),
    /// Бак заправляется, полон на столько процентов.
    Fueling(i32),
    /// Бак пуст. Столько дуг горит в ядре рядом и столько нужно.
    Dry(u32, u32),
}

/// Что летит вместе с котиком: счётчики и цели всей игры, а не края (`Voyage._keep_global`). Часы,
/// сигнал и то, где уже были, едут своими полями.
const LUGGAGE: [&str; 20] = [
    "fish_run",
    "handmade",
    "blueprints",
    "objective_stage",
    "star_echo",
    "signal_heard",
    "stats_mined",
    "stats_ore",
    "nights_survived",
    "stats_crafted",
    "stats_kills",
    "stats_deaths",
    "ninjas_freed",
    "guide_latch",
    "workshop_help",
    "daily_key",
    "daily_have",
    "daily_done",
    "kittens_saved",
    "fair_rule",
];
/// Разделы записи, где ждут края, из которых улетели: имя края — его файл и когда тот записан, секунды
/// Unix.
const PARKS: &str = "parks";
const PARKED: &str = "parked";
/// Столько строк о том, как край отдохнул без котика, попадает в ленту.
const TOLD: usize = 3;

impl GameWorld {
    /// Над носом котолёта пусто до самого верха мира или хотя бы на высоту взлёта.
    pub(in crate::world) fn has_sky(&self, Cell { x, y }: Cell) -> bool {
        let nose = y - TALL;
        (x - 1..=x + 1).all(|x| {
            let mut rows = (nose - SKY + 1).max(0)..=nose;
            rows.all(|y| is_sky(self.space().tile(x, y)))
        })
    }

    /// Почему красная кнопка не запустит отсчёт. `None` — можно лететь.
    pub fn launch_hitch(&self) -> Option<Hitch> {
        let voyage = &self.voyage;
        if voyage.flight.is_some() {
            return Some(Hitch::Flies);
        }
        let rocket = voyage.rocket.as_ref();
        let Some(rocket) = rocket.filter(|rocket| rocket.build >= 1.0) else {
            return Some(Hitch::Unbuilt);
        };
        let Some(to) = self.destination() else {
            return Some(Hitch::NoRoute);
        };
        if !self.has_sky(rocket.cell) {
            Some(Hitch::Covered)
        } else if !self.is_loaded() {
            Some(Hitch::Empty(to))
        } else if rocket.fuel >= 1.0 {
            None
        } else if voyage.siege.fuels {
            Some(Hitch::Fueling((rocket.fuel * 100.0) as i32))
        } else {
            Some(Hitch::Dry(voyage.siege.arcs, voyage.siege.need))
        }
    }

    /// Красная кнопка: пустить отсчёт, а если он уже идёт — остановить.
    pub(in crate::world) fn press_button(&mut self) -> Option<Hitch> {
        if self.voyage.countdown.take().is_some() {
            self.voyage.events.push(VoyageEvent::Stopped);
            return None;
        }
        let hitch = self.launch_hitch();
        if let (None, Some(to)) = (hitch, self.destination()) {
            self.voyage.countdown = Some(COUNTDOWN);
            self.voyage.beeped = 0;
            self.voyage.events.push(VoyageEvent::Count(to));
        }
        hitch
    }

    /// Шаг отсчёта и полёта.
    pub(super) fn tend_flight(&mut self) {
        if let Some(left) = self.voyage.countdown.take() {
            if !self.is_aboard() {
                self.voyage.events.push(VoyageEvent::Bailed);
            } else if left - STEP > 0.0 {
                self.count_down(left - STEP);
            } else {
                self.voyage.flight = Some(0.0);
                self.voyage.flights += 1;
                self.hear(Sound::Power, 0.0, 0.6);
            }
        }
        let Some(time) = self.voyage.flight.map(|time| time + STEP) else {
            return;
        };
        self.voyage.flight = Some(time);
        self.hero.invuln = self.hero.invuln.max(FLIES);
        if time >= SWAP && !self.voyage.swapped {
            self.voyage.swapped = true;
            if let Some(to) = self.destination() {
                self.travel(to);
            }
        }
        if time >= FLIGHT {
            (self.voyage.flight, self.voyage.swapped) = (None, false);
            self.hero.invuln = self.hero.invuln.max(LANDS);
            self.voyage.events.push(VoyageEvent::Landed);
            if outfit(self.land.biome).is_some() {
                self.voyage.events.push(VoyageEvent::Dressed);
            }
            self.find_lost_letter();
            if let Some(Page::Letter { land, .. }) = self.next_letter() {
                self.voyage.events.push(VoyageEvent::Letter(land));
            }
            self.hear(Sound::Place, -2.0, 0.6);
        }
    }

    /// Каждая секунда отсчёта пищит, и всё выше.
    fn count_down(&mut self, left: f64) {
        self.voyage.countdown = Some(left);
        let second = -floor(-left);
        if core::mem::replace(&mut self.voyage.beeped, second) != second {
            let passed = COUNTDOWN - f64::from(second);
            self.hear(Sound::Power, -10.0, 0.8 + 0.05 * passed);
        }
    }

    // ------------------------------------------------------------------ НОВЫЙ КРАЙ

    /// Прежний край ложится в запись, новый — из записи, если там уже были, или только что
    /// построенный.
    fn travel(&mut self, to: Biome) {
        self.close_bag();
        if self.hero.indoors {
            self.leave_room();
        }
        let [mut parks, mut parked] = [PARKS, PARKED].map(|key| {
            let section = self.rest.take(key);
            self.rest.set_or_drop(key, None::<Variant>);
            section
        });
        self.voyage.rocket = None;
        parks.set(self.land.biome.id(), save::encode(&self.save()));
        parked.set(self.land.biome.id(), self.unix);
        let player = Player {
            hotbar: self.bag.hotbar(),
            skills: self.skills,
            auto_step: self.traits.auto_step,
        };
        let file = parks.get(to.id()).and_then(Variant::as_bytes);
        let known = file.and_then(|file| self.unpack(file));
        let known = known.and_then(|save| Self::open(save, player).ok());
        let is_known = known.is_some();
        let mut next = known.unwrap_or_else(|| self.discover(to, player));
        if is_known {
            next.night.keep_pace(&self.night);
            (next.squad, next.flock) = (self.squad, self.flock);
        } else {
            // Дневник ночи новый, а случай у неё прежний.
            next.night = core::mem::replace(&mut self.night, Night::new(0)).forget();
            (next.squad, next.flock) = (self.squad.move_on(), self.flock.move_on());
            next.voyage.count = self.voyage.count;
        }
        next.take_over(self);
        let left = parked.int(to.id(), 0);
        next.rest.set(PARKS, parks);
        next.rest.set(PARKED, parked);
        *self = next;
        self.touch_down();
        if is_known && left > 0 {
            // Край рос, пока котик был в другом.
            let home = self.come_back((self.unix - left) as f64, true);
            let news = home.iter().flat_map(|home| home.card().iter().take(TOLD));
            self.said.extend(news.map(|line| line.words.clone()));
        }
    }

    /// Запись края, где уже были. Файл другой игры не годится: у неё другой дом.
    fn unpack(&self, file: &[u8]) -> Option<LegacySave> {
        let mut save = save::read(file).ok()?;
        let home = save.data.get("voyage")?.int("home_seed", -1);
        // Часы у всей игры одни: пока котик был в другом краю, время здесь шло.
        let game = save.data.get_mut("game")?;
        game.set("day_number", self.clock.day);
        game.set("time_of_day", self.clock.time);
        game.set("game_time", self.clock.seconds);
        (home == self.home && self.same_canvas(&save.data)).then_some(save)
    }

    /// Взять из прежнего мира котика со всеми его вещами и всё, что у игры одно на все края.
    fn take_over(&mut self, old: &mut Self) {
        self.home = old.home;
        (self.clock, self.unix) = (old.clock, old.unix);
        self.title = core::mem::take(&mut old.title);
        (self.hero, self.traits, self.tires) = (old.hero, old.traits, old.tires);
        (self.skills, self.gifts) = (old.skills, core::mem::take(&mut old.gifts));
        (self.doze, self.chopped) = (old.doze, old.chopped);
        core::mem::swap(&mut self.bag, &mut old.bag);
        self.rentals = core::mem::take(&mut old.rentals);
        self.sower = core::mem::take(&mut old.sower);
        self.statue_look = old.statue_look;
        (self.book, self.album) = (old.book, old.album);
        self.crew.remember(&old.crew);
        self.waters.keep_pace(&old.waters);
        self.team = Known {
            blueprints: old.team.blueprints,
            ..self.team
        };
        (self.key, self.taking, self.pulsing) = (old.key, old.taking, old.pulsing);
        (self.rainbow.sent, self.rainbow.sends) = (old.rainbow.sent, old.rainbow.sends);

        // Счёт склянок и реплик, случай и слух у игры тоже одни.
        (self.thrown, self.gossip) = (old.thrown, old.gossip);
        core::mem::swap(&mut self.rng, &mut old.rng);
        self.threat.follow(&mut old.threat);
        self.ear = core::mem::take(&mut old.ear);
        self.ear.forget_vents();
        self.said = core::mem::take(&mut old.said);

        let voyage = &mut old.voyage;
        self.voyage = Voyage {
            visited: core::mem::take(&mut voyage.visited),
            flights: voyage.flights,
            flight: voyage.flight,
            swapped: true,
            count: self.voyage.count,
            look: voyage.look,
            events: core::mem::take(&mut voyage.events),
            ..Voyage::new(self.land.biome)
        };
        self.voyage.siege.wait = voyage.siege.wait;
        self.focus.keep_pace(&old.focus);
        if !self.voyage.visited.contains(&self.land.biome) {
            self.voyage.visited.push(self.land.biome);
        }

        if self.rest.get("game").is_none() {
            self.rest.set("game", Variant::Nil);
        }
        if let Some(game) = self.rest.get_mut("game") {
            let known = old.rest.get("game");
            for key in LUGGAGE {
                game.set_or_drop(key, known.and_then(|known| known.get(key)).cloned());
            }
        }
        self.rest.set("player", old.rest.take("player"));
        self.diary = core::mem::take(&mut old.diary);
        let told = old.rest.get("voyage");
        let told = told.is_some_and(|voyage| voyage.flag("intro_done", false));
        let mut voyage = Variant::Dictionary(Dictionary::default());
        voyage.set("intro_done", told);
        self.rest.set("voyage", voyage);
        self.open_purse(core::mem::take(&mut old.purse));
    }

    /// Котолёт садится у лагеря, котик выходит к его дверце.
    fn touch_down(&mut self) {
        let (x, y) = cell_of(self.spawn);
        let camp = Cell { x, y };
        let pad = self.find_pad(camp);
        let pad = pad.unwrap_or_else(|| self.clear_pad(x + 6));
        let rocket = Rocket::at(pad, 1.0);
        self.hero.cross(rocket.porch(), false);
        self.hero.invuln = self.hero.invuln.max(LANDS);
        self.voyage.rocket = Some(rocket);
    }

    /// Ровного места нет — расчистить: три клетки камня и воздух над ними.
    fn clear_pad(&mut self, x: i32) -> Cell {
        let x = x.clamp(4, WIDTH as i32 - 5);
        let ground = i32::from(self.land.surface[x as usize]);
        for x in x - 1..=x + 1 {
            self.set_tile(x, ground, Tile::STONE.0);
            for y in (ground - TALL - 1..ground).rev() {
                if self.space().tile(x, y) != Tile::AIR {
                    self.set_tile(x, y, Tile::AIR.0);
                }
            }
        }
        Cell { x, y: ground - 1 }
    }
}
