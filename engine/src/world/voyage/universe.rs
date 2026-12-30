//! Вселенная: один сервер держит все края сразу (scripts/net/universe.gd, docs/rocket.md). Котолёт уносит тех, кто сел в
//! кабину, а остальные играют где играли. У каждого края свой мир и свои котики, и между собой миры не говорят: котика из
//! одного в другой переносит сервер (engine/server/src/hall/universe.rs), он же рассказывает краям, что у них общее
//! ([`Common`]).
//!
//! Котик во вселенной один. В краю, откуда он улетел, помнят, как его зовут, какой у него двор и куда он делся, а рюкзака
//! там нет: иначе дома ждал бы второй. Файл у вселенной тоже один, и он такой же, как у одиночной игры: дом, а в нём
//! остальные края. Поэтому любой мир годится для сервера, а мир с сервера открывает обычная игра.

use super::{flight::LUGGAGE, Departure, GameWorld, Port, Rocket};
use crate::{
    catalog::{Item, ItemSet},
    echo::song::Song,
    godot::{Dictionary, Variant},
    legacy_save::Error,
    state::State,
    terrain::Biome,
    world::{clock::elapsed, save, Diary, Purse},
};
use alloc::{format, string::String, vec::Vec};

/// Разделы файла, где ждут края, из которых улетели: имя края — его файл и когда тот записан, секунды Unix.
pub(super) const PARKS: &str = "parks";
pub(super) const PARKED: &str = "parked";
/// Столько секунд прилетевшего никто не ранит.
const LANDS: f64 = 3.0;

/// Край, который ждёт в файле игры.
#[derive(Clone, Debug, PartialEq)]
pub struct Park {
    /// Как его зовёт файл: имя края или номер звезды.
    pub id: String,
    pub file: Vec<u8>,
    /// Когда из него улетели, секунды Unix. Ноль — неизвестно.
    pub left: i64,
}

impl Park {
    /// Какой это край. `None` — звезда: к ним с сервера не летают.
    pub fn land(&self) -> Option<Biome> {
        Port::read(&self.id)?.land()
    }

    /// Положить края обратно в файл игры.
    pub fn stow(parks: impl IntoIterator<Item = Self>, save: &mut Variant) {
        let (mut files, mut times) = (Variant::Nil, Variant::Nil);
        for Self { id, file, left } in parks {
            files.set(&id, file);
            times.set(&id, left);
        }
        save.set_or_drop(PARKS, Some(files).filter(|files| *files != Variant::Nil));
        save.set_or_drop(PARKED, Some(times).filter(|times| *times != Variant::Nil));
    }
}

/// Котик в дороге из края в край, со всем, что у него есть.
#[derive(Clone, Debug, State)]
pub struct Traveler {
    pub uid: i64,
    pub from: Biome,
    cat: Vec<u8>,
}

/// Что у всех краёв вселенной одно: куда уже летали, что прочли, кому дали имя, кого слышали на перекличке
/// (`Universe._share_story`) и какие чертежи нашли. Здесь всё только прибавляется.
#[derive(Clone, Debug, Default, PartialEq, State)]
pub struct Common {
    visited: Vec<Biome>,
    diary: Diary,
    song: Song,
    signals: i64,
    heard: u8,
    plans: ItemSet,
}

impl Common {
    /// Прибавить то, что знает другой край.
    pub fn absorb(&mut self, other: &Self) {
        for land in &other.visited {
            if !self.visited.contains(land) {
                self.visited.push(*land);
            }
        }
        self.diary.absorb(&other.diary);
        self.song.absorb(&other.song);
        self.signals = self.signals.max(other.signals);
        self.heard |= other.heard;
        for plan in other.plans.iter() {
            self.plans.insert(plan);
        }
    }

    /// Не знает ли этот край чего-нибудь из общего.
    pub fn lacks(&self, all: &Self) -> bool {
        let mut mine = self.clone();
        mine.absorb(all);
        mine != *self
    }
}

impl GameWorld {
    /// Дальше этот мир — край вселенной: котолёт летает отсюда в остальные края, а не вокруг планеты.
    pub fn join_universe(&mut self) {
        self.is_universe = true;
    }

    /// Забрать из мира остальные края его игры. Гостям они ни к чему, а в файл их вернёт [`Park::stow`].
    pub fn take_parks(&mut self) -> Vec<Park> {
        let [files, times] = [PARKS, PARKED].map(|key| {
            let section = self.rest.take(key);
            self.rest.set_or_drop(key, None::<Variant>);
            section
        });
        let Variant::Dictionary(Dictionary(files)) = files else {
            return Vec::new();
        };
        let park = |(id, file): (Variant, Variant)| {
            let id: String = id.as_str()?.into();
            let left = times.int(&id, 0);
            let file = file.as_bytes()?.to_vec();
            Some(Park { id, file, left })
        };
        files.into_iter().filter_map(park).collect()
    }

    /// Открыть край вселенной: где уже были — из его файла, а новый строится сейчас. Правила, часы и всё, что у игры одно,
    /// он берёт у этого мира. Котиков в нём пока нет.
    pub fn open_land(&self, to: Biome, file: Option<&[u8]>) -> Result<Self, Error> {
        let player = self.player();
        let mut land = match file {
            Some(file) => {
                let save = save::read(file)?;
                // Файл другой игры: у неё другой дом или другой холст.
                if !self.same_canvas(&save.data) {
                    return Err(Error::Foreign);
                }
                let land = Self::open(save, player)?;
                if (land.home, land.land.biome) != (self.home, to) {
                    return Err(Error::Foreign);
                }
                land
            }
            None => {
                let mut land = self.discover(to, player);
                let known = self.rest.get("game");
                for key in LUGGAGE {
                    if let Some(value) = known.and_then(|known| known.get(key)) {
                        land.set_game(key, value.clone());
                    }
                }
                // Кто начал не дома, тот стук уже слышал.
                if self.longs_home() {
                    land.knock = self.knock.clone().fly_along();
                }
                land
            }
        };
        (land.home, land.bell_only) = (self.home, self.bell_only);
        (land.tires, land.unix) = (self.tires, self.unix);
        land.rent_rules = self.rent_rules;
        land.title.clone_from(&self.title);
        land.keep_farm_term(self);
        land.take_purse(Purse::default(), 0);
        land.open_to_guests(self.talk.mode);
        land.join_universe();
        land.keep_time(self);
        land.share_common(&self.common());
        Ok(land)
    }

    /// Догнать часы края, откуда сюда летят. Пока в этом краю никого не было, время в нём стояло, а у котика прошли дни.
    pub fn keep_time(&mut self, other: &Self) {
        let ours = (self.clock.day, elapsed(self.clock.time));
        let theirs = (other.clock.day, elapsed(other.clock.time));
        if theirs > ours {
            self.fair.wait_since(self.clock.day);
            (self.clock.day, self.clock.time) = (other.clock.day, other.clock.time);
        }
        self.clock.seconds = self.clock.seconds.max(other.clock.seconds);
        self.clock.length = self.rules.day;
    }

    // ------------------------------------------------------------------ ОБЩЕЕ

    /// Что этот край знает из общего.
    pub fn common(&self) -> Common {
        Common {
            visited: self.voyage.visited.clone(),
            diary: self.diary.clone(),
            song: self.echo.song.clone(),
            signals: self.rainbow.sends,
            heard: self.rainbow.heard,
            plans: self.team.blueprints,
        }
    }

    /// Узнать, что нашли в других краях. О страницах говорят, как если бы их прочёл друг рядом.
    pub fn share_common(&mut self, all: &Common) {
        let mut mine = self.common();
        mine.absorb(all);
        self.read_along(&all.diary);
        let Common {
            visited,
            song,
            signals,
            heard,
            plans,
            ..
        } = mine;
        self.voyage.visited = visited;
        self.echo.song = song;
        (self.rainbow.sends, self.rainbow.heard) = (signals, heard);
        self.rainbow.sent |= signals > 0;
        let plans: Vec<Item> = plans.iter().collect();
        plans.into_iter().for_each(|plan| self.learn_plan(plan));
    }

    /// Этот котик сейчас играет в другом краю: двор его здесь не заброшен.
    pub fn see_elsewhere(&mut self, uid: i64) {
        self.see_owner(uid);
    }

    // ------------------------------------------------------------------ КОТИК В ДОРОГЕ

    /// Середина полёта: кто в кабине, тот уже в пути, а котолёт, построенный здесь, улетает вместе с ними
    /// (`Voyage._hop_aboard`).
    pub(super) fn send_to_land(&mut self, to: Biome) {
        let riders = (0..self.players()).filter(|&who| self.is_aboard(who));
        let riders: Vec<usize> = riders.collect();
        if riders.is_empty() {
            return;
        }
        for who in riders {
            self.as_cat(who, |world| {
                world.close_bag();
                world.leave_room();
                world.flown = Some(Departure {
                    to: to.into(),
                    is_paid: false,
                    cargo: Vec::new(),
                });
            });
        }
        if !self.voyage.visited.contains(&to) {
            self.voyage.visited.push(to);
        }
        (self.voyage.rocket, self.voyage.target) = (None, None);
        (self.voyage.siege.fuels, self.voyage.siege.paused) = (false, false);
        self.count_cargo();
    }

    /// Котик, который только что улетел отсюда в другой край. Там он будет таким же, а здесь его больше нет.
    pub fn traveler(&mut self, uid: i64) -> Option<(Biome, Traveler)> {
        let who = self.seat_of(uid)?;
        let to = self.departure_of(who)?.to.land()?;
        let traveler = Traveler {
            uid,
            from: self.land.biome,
            cat: self.as_cat(who, Self::copy_cat),
        };
        Some((to, traveler))
    }

    /// Котик прилетел и выходит из котолёта, который здесь стоит. Не стоит — садится прилетевший, бак у него пуст
    /// (`Voyage.land_for_universe`).
    pub(in crate::world) fn receive(&mut self, traveler: &Traveler) {
        let Some(who) = self.land_cat(traveler.uid, &traveler.cat) else {
            return;
        };
        if self.voyage.rocket.is_none() {
            self.land_rocket();
            self.count_cargo();
        }
        let porch = self.voyage.rocket.as_ref().map(Rocket::porch);
        self.as_cat(who, |world| {
            world.hero.cross(porch.unwrap_or(world.spawn), false);
            world.hero.invuln = world.hero.invuln.max(LANDS);
        });
    }

    /// Сказать остальным, кто прилетел и откуда. Сам он в этот миг ещё видит звёзды.
    pub(in crate::world) fn greet_traveler(&mut self, traveler: &Traveler) {
        let Some(who) = self.seat_of(traveler.uid) else {
            return;
        };
        self.find_lost_letter();
        let from = self.port_name(traveler.from.into());
        self.as_cat(who, |world| {
            let nick = world.shown_nick();
            world.tell_friends(&format!("{nick} прилетает из края «{from}»!"));
        });
    }

    /// Кто ждёт здесь своего игрока вместе с рюкзаком, номера профилей. Улетевшие не в счёт.
    pub fn residents(&self) -> Vec<i64> {
        self.waiting_cats()
    }
}
