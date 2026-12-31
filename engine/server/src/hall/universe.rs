//! Вселенная: один сервер держит все края одной игры (scripts/net/universe.gd, docs/server.md). Край — свой мир со своими
//! ходами, а дверь, места и замки у них общие. Котолёт увёз котика — меняется только мир, в котором он сидит: связь та же,
//! и новый край его игра получает без нового стука. Звезда — такой же край, только открывают её, когда к ней летят.
//!
//! Файл тоже один, как у одиночной игры: дом, а в нём остальные края. Пишутся они вместе, и котик записан ровно в одном:
//! когда бы сервер ни упал, рюкзак его не пропадёт и не раздвоится.

use super::{Hall, News, Room};
use mur_glitch_core::{
    godot::Variant,
    terrain::Biome,
    world::{save, Common, Crossing, FarFriend, GameWorld, Park, Port},
};
use std::{
    cmp::Reverse,
    collections::BTreeMap,
    mem::take,
    thread::{self, JoinHandle},
};

/// Раз в столько шагов края рассказывают друг другу, что нашли.
const SHARE: u32 = 60;
/// Стопка потока, который строит край: генератор вложен глубоко, а у потока её по умолчанию вчетверо меньше, чем у программы.
const STACK: usize = 16 << 20;

/// Край, который строят в стороне, пока котолёт летит. `None` в ответе — не вышло.
pub(super) struct Site {
    to: Port,
    work: JoinHandle<Option<GameWorld>>,
}

/// Мир для файла. Остальные края вселенной упакует тот поток, который пишет файл: на восемь краёв уходит заметное время.
#[derive(Clone)]
pub struct Draft {
    tree: Variant,
    /// Как зовут край, его дерево и с какого часа в нём никого нет, секунды Unix.
    lands: Vec<(String, Variant, i64)>,
    /// Что лежало в файле и осталось закрытым.
    attic: Vec<Park>,
}

impl From<Variant> for Draft {
    fn from(tree: Variant) -> Self {
        Self {
            tree,
            lands: Vec::new(),
            attic: Vec::new(),
        }
    }
}

impl Draft {
    /// Дерево, которое ложится в файл.
    pub fn finish(self) -> Variant {
        let Self {
            mut tree,
            lands,
            attic,
        } = self;
        let lands = lands.into_iter().map(|(id, tree, left)| {
            let file = save::encode(&tree);
            Park { id, file, left }
        });
        Park::stow(attic.into_iter().chain(lands), &mut tree);
        tree
    }
}

pub(super) fn name(world: &GameWorld) -> String {
    world.port_name(world.harbour())
}

/// Строки журнала о крае, где никого не осталось и куда снова прилетели.
pub(super) fn slept(world: &GameWorld) -> String {
    let name = name(world);
    match world.harbour() {
        Port::Star(_) => format!("на звезде «{name}» никого, она ждёт первого котика"),
        Port::Cradle => "в новом мире никого, он ждёт первого котика".into(),
        _ => format!("в крае «{name}» никого, он стоит до первого котика"),
    }
}

pub(super) fn woke(world: &GameWorld, slept: i64, lived: f64) -> String {
    let (name, slept, lived) = (name(world), slept / 60, lived / 60.);
    match world.harbour() {
        Port::Star(_) => format!("звезда «{name}» спала {slept} мин, из них прожила {lived:.0}"),
        Port::Cradle => format!("новый мир спал {slept} мин, из них прожил {lived:.0}"),
        _ => format!("край «{name}» спал {slept} мин, из них прожил {lived:.0}"),
    }
}

impl Hall {
    /// Открыть вселенную: каждый край из файла игры живёт теперь сам. В ответе — как их зовут. `Err` — какой край не
    /// открылся: лучше не подниматься вовсе, чем построить его заново.
    pub fn open_universe(&mut self) -> Result<Vec<String>, String> {
        self.home_mut().join_universe();
        let mut parks = take(&mut self.attic);
        // В крае, откуда улетели последними, и записи о котиках новее.
        parks.sort_by_key(|park| Reverse(park.left));
        for park in parks {
            let home = self.world();
            match park.port() {
                // Край, в котором игру записали, лежит и среди прежних. Это его старая копия.
                Some(port) if port == home.harbour() => {}
                Some(port) => {
                    let world = home.open_land(port, Some(&park.file)).map_err(|error| {
                        let name = home.port_name(port);
                        format!("край «{name}»: {}", crate::refusal(error))
                    })?;
                    // Звезда или новый мир, где никто не ждёт, подождут гостей в файле.
                    if world.is_beyond() && world.residents().is_empty() {
                        self.attic.push(park);
                    } else {
                        self.add_room(world, park.left);
                    }
                }
                None => self.attic.push(park),
            }
        }
        self.start_at_home();
        for room in &self.rooms {
            self.common.absorb(&room.world.common());
        }
        self.find_homes();
        self.show_lobby();
        let mut lands: Vec<&GameWorld> = self.worlds().collect();
        lands.sort_by_key(|world| (world.is_beyond(), world.is_star(), world.land.biome as u8));
        Ok(lands.into_iter().map(name).collect())
    }

    /// Как зовут края, которые остались в файле закрытыми: возит туда только вселенная.
    pub fn closed_lands(&self) -> Vec<String> {
        let home = self.world();
        let ports = self.attic.iter().filter_map(Park::port);
        let ports = ports.filter(|&port| port != home.harbour());
        ports.map(|port| home.port_name(port)).collect()
    }

    /// Игру записали на звезде или в новом мире, а новички начинают дома.
    fn start_at_home(&mut self) {
        let home = Port::Land(Biome::Meadow);
        let mut rooms = self.rooms.iter();
        let land = rooms.position(|room| room.world.harbour() == home);
        if let Some(land) = land.filter(|_| self.world().is_beyond()) {
            self.rooms.swap(0, land);
            self.host.describe(&self.rooms[0].world);
        }
    }

    /// Рюкзак хозяина, который привёз игру из дома, ждёт там, где её записали, хотя бы и на звезде. Пока он не пришёл,
    /// новички начинают оттуда: он — первый из них.
    pub(super) fn show_lobby(&mut self) {
        let mut rooms = self.rooms.iter();
        let lobby = rooms.position(|room| room.world.keeps_settler());
        self.host.set_lobby(lobby.unwrap_or(0));
    }

    fn add_room(&mut self, world: GameWorld, since: i64) -> usize {
        self.rooms.push(Room::new(world, since));
        self.open_head(self.rooms.len() - 1);
        self.host.add_world()
    }

    /// Где чей котик. Раньше тут могли играть дома, и друзья летали вместе с хозяином: прежние края помнят их рюкзаки.
    /// Верим самой новой записи, а в остальных краях рюкзака больше нет.
    fn find_homes(&mut self) {
        let mut homes = BTreeMap::new();
        for number in 0..self.rooms.len() {
            for uid in self.rooms[number].world.residents() {
                if let Some(&place) = homes.get(&uid) {
                    self.rooms[number].world.forget_twin(uid, place);
                    continue;
                }
                homes.insert(uid, self.rooms[number].world.harbour());
                self.host.settle(uid, number);
            }
        }
    }

    /// Остальные края: дом сервер настраивает до того, как открыть зал.
    pub fn lands_mut(&mut self) -> impl Iterator<Item = &mut GameWorld> {
        self.rooms.iter_mut().skip(1).map(|room| &mut room.world)
    }

    /// Котолёт увёз котика в другой край или к звезде. В прежнем краю от него остаётся запись без рюкзака, а там он выйдет
    /// из котолёта.
    pub(super) fn carry(&mut self, from: usize, uid: i64, unix: i64, news: &mut Vec<News>) {
        let Some((to, traveler)) = self.rooms[from].world.traveler(uid) else {
            return;
        };
        let room = self.reach(to, from, unix, news);
        self.host.usher(uid, room, Crossing::Land(traveler.into()));
        self.is_stirred = true;
        let there = name(&self.rooms[room].world);
        let way = match to {
            Port::Star(_) => format!("к звезде «{there}»"),
            Port::Cradle => "в новый мир".into(),
            _ => format!("в край «{there}»"),
        };
        if let Some(guest) = self.guests.iter_mut().find(|guest| guest.uid == uid) {
            guest.room = room;
            news.push(News::Universe(format!("{} летит {way}", guest.nick)));
        }
    }

    /// Пошёл отсчёт. Построить край — это доли секунды, а на Raspberry Pi и секунды: остальные котики замерли бы. Поэтому
    /// строим его в стороне, пока котолёт летит.
    pub(super) fn prepare(&mut self, from: usize) {
        let world = &self.rooms[from].world;
        let to = world.is_universe.then(|| world.leaves_for()).flatten();
        let Some(to) = to else { return };
        let is_open = self.rooms.iter().any(|room| room.world.harbour() == to);
        if is_open || self.sites.iter().any(|site| site.to == to) {
            return;
        }
        let file = self.attic.iter().find(|park| park.id == to.id());
        let file = file.map(|park| park.file.clone());
        let here = world.snapshot();
        let build = move || {
            let here = GameWorld::from_snapshot(&here)?;
            here.open_land(to, file.as_deref()).ok()
        };
        // Потока не дали — построим, когда прилетят.
        let work = thread::Builder::new().stack_size(STACK).spawn(build);
        self.sites.extend(work.ok().map(|work| Site { to, work }));
    }

    /// Сколько краёв сейчас строится в стороне.
    pub fn sites(&self) -> usize {
        self.sites.len()
    }

    /// Построенный край. Ещё не готов — дождёмся.
    fn built(&mut self, to: Port) -> Option<GameWorld> {
        let number = self.sites.iter().position(|site| site.to == to)?;
        self.sites.swap_remove(number).work.join().ok()?
    }

    /// Номер края, куда летят. Там ещё не были — край строится, спал — догоняет часы того, откуда летят.
    fn reach(&mut self, to: Port, from: usize, unix: i64, news: &mut Vec<News>) -> usize {
        let mut rooms = self.rooms.iter();
        let number = match rooms.position(|room| room.world.harbour() == to) {
            Some(number) => number,
            None => match self.unpark(to, from) {
                Some((world, left)) => self.add_room(world, left),
                None => {
                    let world = self.built(to);
                    let here = &self.rooms[from].world;
                    let world = world.or_else(|| here.open_land(to, None).ok());
                    let world = world.expect("новый край строится без файла");
                    let (name, seed) = (name(&world), world.land.seed);
                    let what = match to {
                        Port::Star(_) => "новая звезда",
                        Port::Cradle => "впервые летят в",
                        _ => "новый край",
                    };
                    news.push(News::Universe(format!("{what} «{name}», сид {seed}")));
                    self.add_room(world, unix)
                }
            },
        };
        let rooms = self.rooms.get_disjoint_mut([number, from]);
        let [there, here] = rooms.expect("в свой край не летают");
        if there.slept.is_some() {
            there.world.keep_time(&here.world);
            there.day = there.world.clock.day;
        }
        number
    }

    /// Звезда, которая ждала гостей в файле, и с какого часа.
    fn unpark(&mut self, to: Port, from: usize) -> Option<(GameWorld, i64)> {
        let id = to.id();
        let number = self.attic.iter().position(|park| park.id == id)?;
        let Park { file, left, .. } = self.attic.remove(number);
        let world = self.built(to);
        let here = &self.rooms[from].world;
        let world = world.or_else(|| here.open_land(to, Some(&file)).ok());
        Some((world?, left))
    }

    /// Котика видели в одном краю — двор его не заброшен и в остальных.
    pub(super) fn see(&mut self, uid: i64, here: usize, unix: i64) {
        for (number, room) in self.rooms.iter_mut().enumerate() {
            if number == here {
                continue;
            } else if room.slept.is_some() {
                room.world.unix = unix;
                room.world.see_elsewhere(uid);
            } else {
                self.host.cross_in(number, Crossing::Seen(uid));
            }
        }
    }

    /// Что нашли в одном краю, знают и в остальных: страницы дневника, письма, имена за озером, чертежи, дороги. Спящий
    /// край узнает об этом, когда проснётся.
    pub(super) fn share_finds(&mut self) {
        self.look = (self.look + 1) % SHARE;
        if self.look != 0 || self.rooms.len() < 2 {
            return;
        }
        let rooms = self.rooms.iter().enumerate();
        let awake = rooms.filter(|(_, room)| room.slept.is_none());
        let known = awake.map(|(number, room)| (number, room.world.common()));
        let known: Vec<(usize, Common)> = known.collect();
        for (_, common) in &known {
            self.common.absorb(common);
        }
        for (number, common) in known {
            if common.lacks(&self.common) {
                let news = Crossing::Common(self.common.clone().into());
                self.host.cross_in(number, news);
            }
        }
    }

    /// Кто сейчас играет в других краях.
    pub(super) fn far_from(&self, number: usize) -> Vec<FarFriend> {
        let guests = self.guests.iter().filter(|guest| guest.room != number);
        let friends = guests.map(|guest| FarFriend {
            uid: guest.uid,
            nick: guest.nick.clone(),
            face: guest.face,
            place: self.rooms[guest.room].world.harbour(),
        });
        friends.collect()
    }

    /// Кто-то пришёл, вышел или улетел: в каждом краю знают, кто теперь в остальных. Спящий край услышит об этом, когда
    /// проснётся.
    pub(super) fn share_friends(&mut self) {
        if !take(&mut self.is_stirred) {
            return;
        }
        for number in 0..self.rooms.len() {
            let far = self.far_from(number);
            let room = &mut self.rooms[number];
            if room.slept.is_none() && room.far != far {
                room.far.clone_from(&far);
                self.host.cross_in(number, Crossing::FarFriends(far));
            }
        }
    }

    /// Мир для файла. Дальше записей не ждут, пока кто-нибудь не поиграет ещё.
    pub fn save(&mut self) -> Draft {
        let mut trees = self.rooms.iter_mut().map(|room| {
            room.unsaved = 0;
            room.world.share_turn();
            (
                room.world.harbour().id(),
                room.world.save(),
                room.slept,
                room.world.unix,
            )
        });
        let (_, mut tree, slept, _) = trees.next().expect("дом есть всегда");
        tree.set_or_drop(crate::vault::SLEPT, slept);
        let lands = trees.map(|(id, tree, slept, now)| (id, tree, slept.unwrap_or(now)));
        Draft {
            tree,
            lands: lands.collect(),
            attic: self.attic.clone(),
        }
    }
}
