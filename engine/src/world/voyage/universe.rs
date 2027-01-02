//! Вселенная: один сервер держит все края сразу (scripts/net/universe.gd, docs/rocket.md). Котолёт уносит тех, кто сел в
//! кабину, а остальные играют где играли. У каждого края свой мир и свои котики, и между собой миры не говорят: котика из
//! одного в другой переносит сервер (engine/server/src/hall/universe.rs), он же рассказывает краям, что у них общее
//! ([`Common`]).
//!
//! Котик во вселенной один. В краю, откуда он улетел, помнят, как его зовут, какой у него двор и куда он делся, а рюкзака
//! там нет: иначе дома ждал бы второй. Файл у вселенной тоже один, и он такой же, как у одиночной игры: дом, а в нём
//! остальные края. Поэтому любой мир годится для сервера, а мир с сервера открывает обычная игра.
//!
//! К [звёздам](crate::world::afar) летают так же. Котолёт там ждёт всегда: тому, кто остался на звезде, строить новый не из
//! чего. А колокольчик, который подарил котёнок, везёт домой тот, кто оттуда летит.

use super::{cargo::parcel, flight::LUGGAGE, Departure, GameWorld, Port, Rocket};
use crate::{
    afar::Name,
    catalog::{Item, ItemSet},
    cradle::drawing::Corner,
    echo::song::Song,
    godot::{Dictionary, Variant},
    inventory::Stack,
    legacy_save::{Error, LegacySave},
    lodge::FarMail,
    state::State,
    terrain::Biome,
    world::{
        afar::Stars,
        clock::elapsed,
        guests::moving::Settler,
        owners::{Farm, Nicks},
        save, Diary, Memo, Purse, StoryStep,
    },
};
use alloc::{format, string::String, vec::Vec};
use core::mem::take;

/// Разделы файла, где ждут края, из которых улетели: имя края — его файл и когда тот записан, секунды Unix.
pub(in crate::world) const PARKS: &str = "parks";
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
    /// Край это или звезда. `None` — эта сборка такого места не знает.
    pub fn port(&self) -> Option<Port> {
        Port::read(&self.id)
    }

    /// Файл края, который лежит в файле игры.
    pub fn find<'a>(save: &'a Variant, id: &str) -> Option<&'a [u8]> {
        save.get(PARKS)?.get(id)?.as_bytes()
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
    pub from: Port,
    cat: Vec<u8>,
    /// Гостинцы котёнку звезды. На весь рейс они одни и летят с первым, кто сел.
    treats: Vec<Stack>,
    /// Колокольчик, который котёнок подарил.
    bell: Option<Name>,
    /// Уголок двора, который котёнок повторит в новом мире.
    seen: Option<Corner>,
}

/// Друг, который сейчас играет в другом краю вселенной.
#[derive(Clone, Debug, PartialEq, State)]
pub struct FarFriend {
    pub uid: i64,
    pub nick: String,
    /// Каков он собой ([`GameWorld::face_of`]).
    pub face: u16,
    pub place: Port,
}

/// Что у всех краёв вселенной одно: куда уже летали, что прочли, кому дали имя, кого слышали на перекличке
/// (`Universe._share_story`), какие чертежи нашли, какую почту развезли и с какими звёздами дружат. Здесь всё только
/// прибавляется, а кто с кем делит хозяйство, решает последнее слово хозяина.
#[derive(Clone, Debug, Default, PartialEq, State)]
pub struct Common {
    visited: Vec<Biome>,
    diary: Diary,
    song: Song,
    signals: i64,
    heard: u8,
    plans: ItemSet,
    mail: FarMail,
    /// В какой день друзья снова соберутся у почты Снега.
    evening: i64,
    stars: Stars,
    /// Чья это игра, если она переехала на сервер из дома.
    host: Option<Settler>,
    farms: Vec<Farm>,
    nicks: Nicks,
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
        self.mail = self.mail.with(other.mail);
        self.evening = self.evening.max(other.evening);
        self.stars.absorb(&other.stars);
        Settler::settle(&mut self.host, &other.host);
        Farm::absorb(&mut self.farms, &other.farms);
        for (&uid, nick) in &other.nicks {
            self.nicks.entry(uid).or_insert_with(|| nick.clone());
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

    /// Открыть край вселенной, новый мир или звезду: где уже были — из файла, а новое место строится сейчас. Правила, часы и всё, что у
    /// игры одно, оно берёт у этого мира. Котиков там пока нет.
    pub fn open_land(&self, to: impl Into<Port>, file: Option<&[u8]>) -> Result<Self, Error> {
        let save = file.map(save::read).transpose()?;
        self.open_saved(to.into(), save)
    }

    /// То же, когда запись уже разобрана.
    pub(in crate::world) fn open_saved(
        &self,
        to: Port,
        save: Option<LegacySave>,
    ) -> Result<Self, Error> {
        let player = self.player();
        let mut land = match save {
            Some(save) => {
                // Файл другой игры: у неё другой дом или другой холст.
                if !self.same_canvas(&save.data) {
                    return Err(Error::Foreign);
                }
                let land = Self::open(save, player)?;
                if (land.home, land.harbour()) != (self.home, to) {
                    return Err(Error::Foreign);
                }
                land
            }
            None => {
                let mut land = match to {
                    Port::Land(to) => self.discover(to, player),
                    Port::Cradle => self.discover_cradle(player),
                    Port::Star(name) => self.discover_star(name, player),
                    Port::World(_) | Port::Home => return Err(Error::Foreign),
                };
                // Звезда и новый мир — не края Мурры, и дорогу в край, у которого взяли землю, они не открывают.
                if land.is_beyond() {
                    land.voyage.visited.clear();
                }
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
        land.follow_settler(&self.settler());
        land.open_to_guests(self.talk.mode);
        land.join_universe();
        land.keep_time(self);
        land.settle_quirk();
        land.share_common(&self.common());
        land.greet_friend();
        Ok(land)
    }

    /// Догнать часы края, откуда сюда летят. Пока в этом краю никого не было, время в нём стояло, а у котика прошли дни, и
    /// кто-то из друзей со звёзд успел у него погостить.
    pub fn keep_time(&mut self, other: &Self) {
        let ours = (self.clock.day, elapsed(self.clock.time));
        let theirs = (other.clock.day, elapsed(other.clock.time));
        if theirs > ours {
            self.fair.wait_since(self.clock.day);
            (self.clock.day, self.clock.time) = (other.clock.day, other.clock.time);
        }
        self.clock.seconds = self.clock.seconds.max(other.clock.seconds);
        self.clock.length = self.rules.day;
        self.recall_guest(other);
    }

    // ------------------------------------------------------------------ ОБЩЕЕ

    /// Что этот край знает из общего.
    pub fn common(&self) -> Common {
        let (farms, nicks) = self.farms();
        Common {
            visited: self.voyage.visited.clone(),
            diary: self.diary.clone(),
            song: self.echo.song.clone(),
            signals: self.rainbow.sends,
            heard: self.rainbow.heard,
            plans: self.team.blueprints,
            mail: self.far_mail(),
            evening: self.evening_due(),
            stars: self.known_stars(),
            host: self.settler(),
            farms,
            nicks,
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
            mail,
            evening,
            host,
            nicks,
            ..
        } = mine;
        self.voyage.visited = visited;
        self.echo.song = song;
        (self.rainbow.sends, self.rainbow.heard) = (signals, heard);
        self.rainbow.sent |= signals > 0;
        let plans: Vec<Item> = plans.iter().collect();
        plans.into_iter().for_each(|plan| self.learn_plan(plan));
        self.learn_far_mail(mail);
        self.learn_evening(evening);
        self.follow_stars(&all.stars);
        self.follow_settler(&host);
        self.follow_farms(&all.farms, nicks);
    }

    /// Друг с этим номером профиля, если он сейчас в другом краю.
    pub fn far_friend(&self, uid: i64) -> Option<&FarFriend> {
        self.far_friends.iter().find(|friend| friend.uid == uid)
    }

    /// Этот котик сейчас играет в другом краю: двор его здесь не заброшен.
    pub fn see_elsewhere(&mut self, uid: i64) {
        self.see_owner(uid);
    }

    // ------------------------------------------------------------------ КОТИК В ДОРОГЕ

    /// Куда вот-вот улетит котолёт: пошёл отсчёт. `None` — он стоит, уже улетел или кружит вокруг планеты.
    pub fn leaves_for(&self) -> Option<Port> {
        let is_flying = self.voyage.flight.is_some() && !self.voyage.swapped;
        let is_leaving = self.voyage.countdown.is_some() || is_flying;
        self.course().filter(|_| is_leaving && !self.laps())
    }

    /// Середина полёта: кто в кабине, тот уже в пути, а котолёт, построенный здесь, улетает вместе с ними
    /// (`Voyage._hop_aboard`). На звезде и в новом мире он всегда ждёт следующего.
    pub(super) fn send_aboard(&mut self, to: Port) {
        let riders = (0..self.players()).filter(|&who| self.is_aboard(who));
        let riders: Vec<usize> = riders.collect();
        if riders.is_empty() {
            return;
        }
        let mut cargo = parcel(to, self.fruits());
        for who in riders {
            self.as_cat(who, |world| {
                world.close_bag();
                world.leave_room();
                world.leave_toys();
                world.flown = Some(Departure {
                    to,
                    is_paid: false,
                    cargo: take(&mut cargo),
                });
            });
        }
        if let Port::Land(to) = to {
            if !self.voyage.visited.contains(&to) {
                self.voyage.visited.push(to);
            }
        }
        self.voyage.target = None;
        (self.voyage.siege.fuels, self.voyage.siege.paused) = (false, false);
        if self.is_beyond() {
            self.ready_for_home();
        } else {
            self.voyage.rocket = None;
            self.count_cargo();
        }
    }

    /// Котик, который только что улетел отсюда в другой край или к звезде. Там он будет таким же, а здесь его больше нет.
    pub fn traveler(&mut self, uid: i64) -> Option<(Port, Traveler)> {
        let who = self.seat_of(uid)?;
        let Departure { to, cargo, .. } = self.departure_of(who)?;
        let to = Some(*to).filter(|to| !matches!(to, Port::World(_) | Port::Home))?;
        let traveler = Traveler {
            uid,
            from: self.harbour(),
            treats: cargo.clone(),
            bell: self.carried_bell(),
            seen: self.corner_for(to),
            cat: self.as_cat(who, Self::copy_cat),
        };
        Some((to, traveler))
    }

    /// Котик прилетел и выходит из котолёта, который здесь стоит. Не стоит — садится прилетевший, бак у него пуст
    /// (`Voyage.land_for_universe`), а на звезде и в новом мире он сразу готов в обратный путь.
    pub(in crate::world) fn receive(&mut self, traveler: &Traveler) {
        let Some(who) = self.land_cat(traveler.uid, &traveler.cat) else {
            return;
        };
        if self.voyage.rocket.is_none() {
            self.land_rocket();
            self.count_cargo();
        }
        if self.is_beyond() {
            self.ready_for_home();
            self.unload_treats(&traveler.treats);
            self.echo.song.visited |= self.is_cradle();
            let step = match self.is_star() {
                true => StoryStep::AfarVisit,
                false => StoryStep::CradleVisit,
            };
            self.as_cat(who, |world| world.jot(Memo::Story(step)));
            self.draw_next(traveler.seen.clone());
            self.greet_from_cradle();
        }
        if let Some(bell) = traveler.bell {
            self.bring_bell(bell);
        }
        let porch = self.voyage.rocket.as_ref().map(Rocket::porch);
        self.as_cat(who, |world| {
            world.hero.cross(porch.unwrap_or(world.spawn), false);
            world.hero.invuln = world.hero.invuln.max(LANDS);
        });
    }

    /// Край подняли из записи, а котолёт прилетел сюда уже после неё: он стоит, как стоял. Без него отсюда не улететь.
    pub(in crate::world) fn keep_rocket(&mut self, broken: &Self) {
        if broken.voyage.rocket.is_some() && self.voyage.rocket.is_none() {
            self.land_rocket();
            self.count_cargo();
        }
        if self.is_beyond() && self.voyage.rocket.is_some() {
            self.ready_for_home();
        }
    }

    /// Сказать остальным, кто прилетел и откуда. Сам он в этот миг ещё видит звёзды.
    pub(in crate::world) fn greet_traveler(&mut self, traveler: &Traveler) {
        let Some(who) = self.seat_of(traveler.uid) else {
            return;
        };
        self.find_lost_letter();
        let name = self.port_name(traveler.from);
        let from = match traveler.from {
            Port::Star(_) => format!("со звезды «{name}»"),
            Port::Cradle => "из нового мира".into(),
            _ => format!("из края «{name}»"),
        };
        self.as_cat(who, |world| {
            let nick = world.shown_nick();
            world.tell_friends(&format!("{nick} прилетает {from}!"));
        });
    }

    /// Кто ждёт здесь своего игрока вместе с рюкзаком, номера профилей. Улетевшие не в счёт.
    pub fn residents(&self) -> Vec<i64> {
        self.waiting_cats()
    }
}
