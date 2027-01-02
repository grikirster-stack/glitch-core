//! Отсчёт и перелёт. Красная кнопка запускает отсчёт, потом шесть секунд котолёт летит среди звёзд, а
//! на середине пути прежний край ложится в запись и вокруг котика встаёт новый (`request_launch`,
//! `_host_process`, `travel` и `_landed` из scripts/world/voyage.gd).

use super::{
    cargo::parcel,
    is_sky,
    siege::SHIELD,
    universe::{PARKED, PARKS},
    words::{lap_words, outfit},
    GameWorld, Port, Rocket, Shut, Voyage, VoyageEvent, SKY, STEP, TALL,
};
use crate::{
    body::cell_of,
    catalog::{Known, Machine as Kind, Tile},
    godot::{Dictionary, Variant},
    inventory::Stack,
    legacy_save::LegacySave,
    lore::Page,
    math::floor,
    night::Night,
    sound::Sound,
    terrain::{Biome, WIDTH},
    world::{mates::Mate, save, Memo, Singer, StoryStep},
    worldgen::Cell,
};
use alloc::{string::String, vec::Vec};
use core::mem::take;

/// Столько секунд идёт отсчёт.
pub(in crate::world) const COUNTDOWN: f64 = 10.0;
/// Столько длится полёт, и на этой секунде меняется мир.
pub const FLIGHT: f64 = 6.0;
const SWAP: f64 = 3.0;
/// Столько секунд котик неуязвим в полёте и после посадки.
const FLIES: f64 = 2.0;
const LANDS: f64 = 3.0;

/// Чего не хватает, чтобы лететь. Словами это скажет [`Hitch::words`].
#[derive(Clone, Debug, Eq, PartialEq)]
pub enum Hitch {
    /// Глава кампании до рейса ещё не дошла.
    Early,
    /// Уже летим.
    Flies,
    /// Котолёт ещё собирается.
    Unbuilt,
    NoRoute,
    /// Над носом стоят блоки.
    Covered,
    /// В трюме нет груза для этого места.
    Empty(Port),
    /// Бак заправляется, полон на столько процентов.
    Fueling(i32),
    /// Бак пуст. Столько дуг горит в ядре рядом и столько нужно.
    Dry(u32, u32),
    /// На борту ещё не все: сколько их, сколько всего и кого ждут.
    Crew {
        on: usize,
        all: usize,
        nick: String,
    },
    /// Облёт планеты: в трюме нет груза.
    Unladen,
    /// На борту нет никого. `true` — летим к соседям.
    Vacant(bool),
    /// До соседнего мира нужен билет.
    Ticket(Port),
    /// В гости летят с гостинцем, а его в кабине ещё нет.
    Treatless(Port),
    /// Туда сейчас рейса нет.
    Shut(Port, Shut),
}

/// Что летит вместе с котиком: счётчики и цели всей игры, а не края (`Voyage._keep_global`). Часы,
/// сигнал и то, где уже были, едут своими полями.
pub(super) const LUGGAGE: [&str; 28] = [
    "fish_run",
    "handmade",
    "blueprints",
    "objective_stage",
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
    "one_life",
    "new_year",
    "murra_stretch",
    "murra_stretches",
    "town_known",
    "town_news",
    "town_told",
    "far_mail",
    "evening_due",
    "evening_called",
];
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
        if self.is_story() && !self.is_launch_night() {
            return Some(Hitch::Early);
        } else if voyage.flight.is_some() {
            return Some(Hitch::Flies);
        }
        let rocket = voyage.rocket.as_ref();
        let Some(rocket) = rocket.filter(|rocket| rocket.build >= 1.0) else {
            return Some(Hitch::Unbuilt);
        };
        let Some(to) = self.course() else {
            return Some(Hitch::NoRoute);
        };
        if !self.has_sky(rocket.cell) {
            Some(Hitch::Covered)
        } else if let Some(why) = self.shut_course() {
            Some(Hitch::Shut(to, why))
        } else if !self.is_loaded() && self.laps() {
            Some(Hitch::Unladen)
        } else if !self.is_loaded() && self.flies_out() {
            Some(Hitch::Ticket(to))
        } else if !self.is_loaded() && self.is_calling() {
            Some(Hitch::Treatless(to))
        } else if !self.is_loaded() {
            Some(Hitch::Empty(to))
        } else if rocket.fuel >= 1.0 || self.is_port() || self.needs_no_fuel() {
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
        let hitch = self.start_hitch();
        if let (None, Some(to)) = (&hitch, self.course()) {
            self.voyage.countdown = Some(COUNTDOWN);
            self.voyage.beeped = 0;
            self.voyage.events.push(VoyageEvent::Count(to));
        }
        hitch
    }

    /// То же, но и команда должна быть в сборе: улетают все вместе.
    pub(in crate::world) fn start_hitch(&self) -> Option<Hitch> {
        self.launch_hitch().or_else(|| self.crew_hitch())
    }

    /// Кого из живых котиков ещё нет на борту.
    fn crew_hitch(&self) -> Option<Hitch> {
        let alive = (0..self.players()).filter(|&who| !self.cat(who).is_dead());
        let (on, off): (Vec<_>, Vec<_>) = alive.partition(|&who| self.is_aboard(who));
        if self.takes_riders() {
            return on.is_empty().then_some(Hitch::Vacant(!self.laps()));
        } else if off.is_empty() && !on.is_empty() {
            return None;
        }
        let nick = off.first().map_or("", |&who| self.nick_of(who));
        Some(Hitch::Crew {
            on: on.len(),
            all: (on.len() + off.len()).max(1),
            nick: nick.into(),
        })
    }

    /// Шаг отсчёта и полёта.
    pub(super) fn tend_flight(&mut self) {
        if let Some(left) = self.voyage.countdown.take() {
            if self.crew_hitch().is_some() {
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
        self.keep_safe(FLIES);
        if time >= SWAP && !self.voyage.swapped {
            self.voyage.swapped = true;
            match self.course().filter(|_| !self.laps()) {
                Some(to @ (Port::World(_) | Port::Home)) => self.send_off(to),
                Some(to) if self.takes_riders() => self.send_aboard(to),
                Some(to) => self.travel(to),
                None => {}
            }
        }
        if time >= FLIGHT && (self.takes_riders() || self.is_calling()) {
            self.keep_safe(LANDS);
            if self.laps() {
                self.finish_lap();
            } else {
                self.finish_flight();
            }
        } else if time >= FLIGHT {
            (self.voyage.flight, self.voyage.swapped) = (None, false);
            self.keep_safe(LANDS);
            self.voyage.events.push(VoyageEvent::Landed);
            if self.is_star() {
                self.jot_all(Memo::Story(StoryStep::AfarVisit));
            } else if self.is_cradle() {
                self.jot_all(Memo::Story(StoryStep::CradleVisit));
                self.greet_from_cradle();
            }
            // На звезде живёт один котёнок, и одёжка у него своя.
            if outfit(self.land.biome).is_some() && !self.is_star() {
                self.voyage.events.push(VoyageEvent::Dressed);
            }
            self.find_lost_letter();
            let letter = self.letter_event();
            self.voyage.events.extend(letter);
            self.hear(Sound::Place, -2.0, 0.6);
        }
    }

    /// Ждёт ли в этом краю письмо Первой семёрки: о нём говорят на посадке.
    pub fn letter_event(&self) -> Option<VoyageEvent> {
        match self.next_letter()? {
            Page::Letter { land, .. } => Some(VoyageEvent::Letter(land)),
            Page::Chapter(_) => None,
        }
    }

    /// Кто летит, того никто не ранит. Кто остался на земле, играет как играл.
    fn keep_safe(&mut self, seconds: f64) {
        self.each_cat(|world| {
            if world.is_in_flight() || !world.takes_riders() {
                world.hero.invuln = world.hero.invuln.max(seconds);
            }
        });
    }

    /// Облёт закончен (`_lap_done`): котолёт снова на площадке, бак и трюм пусты, а каждому, кто был на борту, —
    /// рыбки. Письмо Первой семёрки залетает в окно: до их краёв отсюда не добраться.
    fn finish_lap(&mut self) {
        let mut crew = Vec::new();
        self.each_cat(|world| {
            if world.is_in_flight() {
                world.pay_lap();
                crew.push(world.shown_nick());
            }
        });
        (self.voyage.flight, self.voyage.swapped) = (None, false);
        (self.voyage.siege.fuels, self.voyage.siege.paused) = (false, false);
        if let Some(rocket) = &mut self.voyage.rocket {
            (rocket.fuel, rocket.hp, rocket.hold) = (0.0, SHIELD, None);
        }
        self.count_cargo();
        if !crew.is_empty() {
            self.recite_all(&lap_words(&crew.join(", ")));
        }
        self.catch_letter();
        self.voyage.events.push(VoyageEvent::Landed);
        self.hear(Sound::Place, -2.0, 0.6);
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
    /// построенный. Звёзды и новый мир ждут в записи так же, как края.
    fn travel(&mut self, to: Port) {
        self.each_cat(|world| {
            world.close_bag();
            world.leave_toys();
            if world.hero.indoors {
                world.leave_room();
            }
        });
        let [mut parks, mut parked] = [PARKS, PARKED].map(|key| {
            let section = self.rest.take(key);
            self.rest.set_or_drop(key, None::<Variant>);
            section
        });
        self.voyage.rocket = None;
        // Из рейса кампании обратно не летают: прежний край ждать не будет.
        if !self.is_story() {
            let here = self.harbour().id();
            parks.set(&here, save::encode(&self.save()));
            parked.set(&here, self.unix);
        }
        let player = self.player();
        let seen = self.corner_for(to);
        let there = to.id();
        let file = parks.get(&there).and_then(Variant::as_bytes);
        let known = file.and_then(|file| self.unpack(file));
        let known = known.and_then(|(save, day)| {
            let mut land = Self::restore(save, player).ok()?;
            land.settle_beams();
            land.fair.wait_since(day);
            Some(land)
        });
        let is_known = known.is_some();
        let mut next = known.unwrap_or_else(|| match to {
            Port::Land(to) => self.discover(to, player),
            Port::Cradle => self.discover_cradle(player),
            Port::Star(name) => self.discover_star(name, player),
            // К соседям и домой улетает не мир, а котики.
            Port::World(_) | Port::Home => unreachable!("соседний мир у другого сервера"),
        });
        if is_known {
            next.night.keep_pace(&self.night);
            (next.squad, next.flock) = (self.squad, self.flock);
            next.den = core::mem::take(&mut self.den);
        } else {
            // Дневник ночи новый, а случай у неё прежний.
            next.night = core::mem::replace(&mut self.night, Night::new(0)).forget();
            next.squad = self.squad.move_on();
            next.den = self.den.move_on();
            next.voyage.count = self.voyage.count;
        }
        next.take_over(self);
        let left = parked.int(&there, 0);
        next.rest.set(PARKS, parks);
        next.rest.set(PARKED, parked);
        *self = next;
        self.settle_quirk();
        self.note_absent();
        self.touch_down();
        self.draw_next(seen);
        if is_known {
            // Край рос, пока котик был в другом.
            let away = Some(left).filter(|&left| left > 0);
            let home = away.and_then(|left| self.come_back((self.unix - left) as f64, true));
            let news = home.iter().flat_map(|home| home.card().iter().take(TOLD));
            news.for_each(|line| self.tell_all(&line.words));
            let (shares, dawns) = home.map_or((Vec::new(), 0), |home| {
                (home.farm.unwrap_or_default().shares, home.dawns)
            });
            self.catch_up(&shares, dawns);
        }
    }

    /// Запись края, где уже были, и день, в который из него улетели. Файл другой игры не годится: у неё другой
    /// дом.
    fn unpack(&self, file: &[u8]) -> Option<(LegacySave, i64)> {
        let mut save = save::read(file).ok()?;
        let home = save.data.get("voyage")?.int("home_seed", -1);
        // Часы у всей игры одни: пока котик был в другом краю, время здесь шло.
        let game = save.data.get_mut("game")?;
        let day = game.int("day_number", self.clock.day);
        game.set("day_number", self.clock.day);
        game.set("time_of_day", self.clock.time);
        game.set("game_time", self.clock.seconds);
        (home == self.home && self.same_canvas(&save.data)).then_some((save, day))
    }

    /// Котик, чей ход, летит со всеми вещами.
    pub(in crate::world) fn take_cat(&mut self, old: &mut Mate) {
        self.uid = old.uid;
        (self.hero, self.traits) = (old.hero, old.traits);
        (self.skills, self.gifts) = (old.skills, take(&mut old.gifts));
        (self.doze, self.chopped) = (old.doze, old.chopped);
        self.fountain_days = old.fountain_days;
        core::mem::swap(&mut self.entry, &mut old.entry);
        self.deaths = old.deaths;
        core::mem::swap(&mut self.bag, &mut old.bag);
        self.rentals = take(&mut old.rentals);
        self.sower = take(&mut old.sower);
        (self.statue_look, self.sewn) = (old.statue_look, old.sewn);
        self.brought = old.brought;
        self.greets = take(&mut old.greets);
        (self.book, self.album, self.laurels) = (old.book, old.album, old.laurels);
        (self.key, self.taking, self.pulsing) = (old.key, old.taking, old.pulsing);
        (self.lessons, self.effort) = (old.lessons, old.effort);
        self.singer = Singer::follow(&old.singer);
        self.hero_light = old.hero_light;
        self.ear = take(&mut old.ear);
        self.said = take(&mut old.said);
        self.recited = take(&mut old.recited);
        self.memos = take(&mut old.memos);
        self.purse = take(&mut old.purse);
        self.carry_guide(&old.focus);
    }

    /// Взять из прежнего мира котиков и всё, что у игры одно на все края.
    fn take_over(&mut self, old: &mut Self) {
        // Кто начал не дома, услышал стук там. Пока он до дома не добрался, история летит с ним: иначе в каждом
        // краю она начиналась бы заново.
        if old.longs_home() {
            self.knock = take(&mut old.knock).fly_along();
        }
        self.seat_as(old);
        self.warden = take(&mut old.warden);
        let hums = self.ear.of_guest(&self.night);
        for who in 0..self.players() {
            self.pass_turn(who);
            old.pass_turn(who);
            self.take_cat(&mut old.lift_cat());
            self.ear.move_to(&hums);
        }
        self.share_turn();
        old.share_turn();
        self.mission = old.mission.take();
        (self.home, self.bell_only) = (old.home, old.bell_only);
        self.recap = take(&mut old.recap);
        (self.clock, self.unix, self.tires) = (old.clock, old.unix, old.tires);
        self.clock.length = self.rules.day;
        self.rent_rules = old.rent_rules;
        self.title = take(&mut old.title);
        self.crew.freed = old.crew.freed;
        self.waters.keep_pace(&old.waters);
        self.team = Known {
            blueprints: old.team.blueprints,
            ..self.team
        };
        (self.rainbow.sent, self.rainbow.sends) = (old.rainbow.sent, old.rainbow.sends);
        self.rainbow.heard = old.rainbow.heard;
        self.rainbow.look = old.rainbow.look;
        self.echo.follow(&mut old.echo, self.blooms > 0);
        self.echo.song.visited |= self.is_cradle();
        self.afar = take(&mut old.afar);
        self.afar.theater.pack();
        self.afar.horn.hush();

        // Счёт склянок и реплик и случай у игры тоже одни.
        (self.thrown, self.gossip) = (old.thrown, old.gossip);
        core::mem::swap(&mut self.rng, &mut old.rng);
        self.threat.follow(&mut old.threat);

        let voyage = &mut old.voyage;
        self.voyage = Voyage {
            visited: take(&mut voyage.visited),
            flights: voyage.flights,
            flight: voyage.flight,
            swapped: true,
            count: self.voyage.count,
            look: voyage.look,
            events: take(&mut voyage.events),
            // Кабина та же, и гостинец в ней тоже.
            has_treat: voyage.has_treat,
            guest_of: voyage.guest_of,
            ..Voyage::new(self.land.biome)
        };
        self.sisters = take(&mut old.sisters);
        self.voyage.siege.wait = voyage.siege.wait;
        // Звезда и новый мир — не края Мурры, и новых краёв за них не открывают.
        if !self.is_beyond() && !self.voyage.visited.contains(&self.land.biome) {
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
        self.carry_parked(old);
        self.follow_settler(&old.settler());
        self.diary = take(&mut old.diary);
        let told = old.rest.get("voyage");
        let told = told.is_some_and(|voyage| voyage.flag("intro_done", false));
        let mut voyage = Variant::Dictionary(Dictionary::default());
        voyage.set("intro_done", told);
        self.rest.set("voyage", voyage);
        self.open_purses();
        self.fair.first = take(&mut old.fair.first);
    }

    /// Котолёт садится у лагеря, котики выходят к его дверце. На звезде и в новом мире он сразу готов в обратный путь:
    /// домой улетают, когда захотят.
    fn touch_down(&mut self) {
        self.land_rocket();
        if self.is_beyond() {
            self.ready_for_home();
            let treats = parcel(self.harbour(), Biome::Meadow.into());
            self.unload_treats(&treats);
            self.greet_friend();
        }
        let Some(porch) = self.voyage.rocket.as_ref().map(Rocket::porch) else {
            return;
        };
        self.each_cat(|world| {
            world.hero.cross(porch, false);
            world.hero.invuln = world.hero.invuln.max(LANDS);
        });
    }

    /// Бак полон, а трюм считается загруженным: со звезды и из нового мира летят только домой.
    pub(super) fn ready_for_home(&mut self) {
        if let Some(rocket) = &mut self.voyage.rocket {
            (rocket.fuel, rocket.hold) = (1.0, Some(Biome::Meadow.into()));
        }
    }

    /// Гостинцы из трюма ждут в сундуке у котолёта. Он остаётся там же: прилетели снова — в нём прибавилось.
    pub(super) fn unload_treats(&mut self, treats: &[Stack]) {
        if treats.is_empty() {
            return;
        }
        let rocket = self.voyage.rocket.as_ref();
        let Some((Cell { x, y }, porch)) = rocket.map(|rocket| (rocket.cell, rocket.porch()))
        else {
            return;
        };
        // В новом мире справа от котолёта грядка: сундук встаёт с другой стороны.
        let side = if self.is_cradle() { -1 } else { 1 };
        let beside = [2, -2, 3, -3, 4, -4].map(|right| Cell {
            x: x + side * right,
            y,
        });
        let known = beside.iter().find_map(|&cell| {
            let chest = self.building_at(cell)?;
            (self.buildings[chest].kind == Kind::Chest).then_some(chest)
        });
        let chest = known.or_else(|| {
            let holds = |cell: &Cell| self.cells.solid(self.cells.tile(cell.x, cell.y + 1));
            let mut lots = beside.into_iter().filter(holds);
            let lot = lots.find(|&cell| self.is_free(cell, (0, 0)))?;
            self.build_unowned(Kind::Chest, lot).ok()
        });
        for &parcel in treats {
            let left = match chest {
                Some(chest) => self.buildings[chest].stow(&self.catalog, parcel),
                None => parcel,
            };
            self.spill(left, porch, false);
        }
    }

    /// Поставить котолёт на ровное место у лагеря. В новом мире место у него своё.
    pub(in crate::world) fn land_rocket(&mut self) {
        let (x, y) = cell_of(self.spawn);
        let pad = self.cradle_pad().or_else(|| self.find_pad(Cell { x, y }));
        let pad = pad.unwrap_or_else(|| self.clear_pad(x + 6));
        self.park_rocket(pad, None);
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
