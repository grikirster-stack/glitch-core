//! Несколько игроков на одном проводе: у всех один и тот же мир, какая бы ни была связь (ADR-041).
use mur_glitch_core::{
    body::center,
    cat::patch::Sewn,
    catalog::Tile,
    chat::{Line, Mode, Words},
    hero::Keys,
    inventory::Stack,
    math::Vec2,
    paws::{Event, Hands},
    skills::Skills,
    terrain::{Biome, Lands},
    world::{
        Arrival, Command, Crossing, Foresight, GameWorld, Guest, Input, Pending, Player, Purse,
        Sower, Turn, WorldId, STEP,
    },
};
use mur_glitch_net::{
    ether::{Air, Ether},
    Caller, End, Gate, Host, Invite, Link, Next, Rebuff, Refusal, Search, Status, Udp, Visit, Wire,
    BUILD, PORT, SEATS,
};
use std::{
    cell::Cell,
    collections::BTreeMap,
    net::{Ipv4Addr, SocketAddr, SocketAddrV4},
    rc::Rc,
    time::Duration,
};

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};
/// Обычный домашний Wi-Fi и очень плохой.
const HOME: Air = Air {
    delay: 1,
    jitter: 1,
    loss: 1,
};
const AWFUL: Air = Air {
    delay: 3,
    jitter: 6,
    loss: 15,
};

const MINUTE: u32 = 60 * 60;
/// Туннель до сервера дома: туда и обратно треть секунды, как через Playit.
const TUNNEL: Air = Air {
    delay: 10,
    jitter: 2,
    loss: 1,
};

fn guest(uid: i64, nick: &str) -> Guest {
    Guest {
        uid,
        player: PLAYER,
        purse: Purse {
            fish: Some(100),
            ..Purse::default()
        },
        book: Lands::default(),
        album: Lands::default(),
        laurels: Default::default(),
        sower: Sower {
            nick: nick.into(),
            ..Sower::default()
        },
        look: None,
        sewn: Default::default(),
        word: None,
        greets: Default::default(),
    }
}

/// Котик, который бегает, прыгает, копает, строит и жмёт на всё подряд.
struct Paws {
    dice: u32,
    input: Input,
    left: u32,
}

impl Paws {
    fn new(seed: u32) -> Self {
        Self {
            dice: seed,
            input: Input::default(),
            left: 0,
        }
    }

    fn roll(&mut self, sides: u32) -> u32 {
        self.dice = self
            .dice
            .wrapping_mul(1_664_525)
            .wrapping_add(1_013_904_223);
        (self.dice >> 16) % sides
    }

    fn act(&mut self, world: Option<&GameWorld>) -> (Input, Vec<Command>) {
        let mut deeds = Vec::new();
        if self.left == 0 {
            self.left = 5 + self.roll(40);
            let mut on = |of: u32| self.roll(of) == 0;
            let keys = Keys {
                left: on(3),
                right: on(3),
                jump: on(3),
                up: on(8),
                down: on(8),
                sprint: on(3),
            };
            self.input = Input {
                keys,
                hands: Hands {
                    dig: on(2),
                    place: on(4),
                    ..Hands::default()
                },
                touch: on(6),
                take: on(12),
                pulse: on(12),
                ..Input::default()
            };
            match self.roll(6) {
                0 => deeds.push(Command::Select(self.roll(10) as usize)),
                1 => deeds.push(Command::SortBag),
                2 => deeds.push(Command::OpenBag(None)),
                3 => deeds.push(Command::CloseBag),
                4 => deeds.push(Command::Say(Words::Text(Line::new(
                    "ну ты и дебил, иди сюда",
                )))),
                _ => {}
            }
        }
        self.left -= 1;
        if let Some(world) = world {
            // Мышь дрожит у лап.
            let reach = |roll: u32| f64::from(roll) / 10. - 40.;
            let (x, y) = (reach(self.roll(800)), reach(self.roll(800)));
            if self.left % 4 == 0 {
                self.input.hands.at = world.hero.position.offset(x, y);
            }
        }
        (self.input, deeds)
    }
}

/// Игрок со своим миром.
struct Seat {
    link: Link,
    world: Option<GameWorld>,
    paws: Paws,
    /// Число мира на некоторых ходах, по часам мира.
    digests: BTreeMap<u64, u64>,
    turns: u32,
    /// Что в ходах говорили сами котики — готовой ли фразой — и что за них сказал сервер.
    spoken: Vec<bool>,
    let_through: Vec<(i64, String)>,
}

impl Seat {
    /// Хозяин в новом мире.
    fn host(wire: Box<dyn Wire>) -> Self {
        let mut world = GameWorld::new(31337, Biome::Meadow, PLAYER);
        world.give_kit();
        world.open_to_friends(Mode::Text);
        world.sower.nick = "Мура".into();
        Self {
            world: Some(world),
            ..Self::new(Link::Host(Host::new(wire, "Норка", "Мура")), 1)
        }
    }

    /// Мир на сервере: хозяина в нём нет.
    fn server(wire: Box<dyn Wire>, room: usize) -> Self {
        let mut world = GameWorld::new(31337, Biome::Meadow, PLAYER);
        world.open_to_guests(Mode::Text);
        let mut host = Host::serve(wire, "Мурград", room);
        host.describe(&world);
        Self {
            world: Some(world),
            ..Self::new(Link::Host(host), 1)
        }
    }

    fn guest(wire: Box<dyn Wire>, uid: i64, nick: &str) -> Self {
        Self::keyed(wire, uid, nick, 0)
    }

    /// Гость, у профиля которого есть тайна.
    fn keyed(wire: Box<dyn Wire>, uid: i64, nick: &str, secret: u64) -> Self {
        let visit = Visit::new(wire, Ether::address(1), guest(uid, nick)).with_secret(secret);
        Self::new(Link::Visit(visit), uid as u32)
    }

    fn new(link: Link, seed: u32) -> Self {
        Self {
            link,
            world: None,
            paws: Paws::new(seed),
            digests: BTreeMap::new(),
            turns: 0,
            spoken: Vec::new(),
            let_through: Vec::new(),
        }
    }

    fn world(&mut self) -> &mut GameWorld {
        self.world.as_mut().expect("мир уже пришёл")
    }

    fn visit(&self) -> &Visit {
        match &self.link {
            Link::Visit(visit) => visit,
            Link::Host(_) => panic!("это хозяин"),
        }
    }

    fn hosting(&mut self) -> &mut Host {
        match &mut self.link {
            Link::Host(host) => host,
            Link::Visit(_) => panic!("это гость"),
        }
    }

    fn status(&self) -> Status {
        self.visit().status()
    }

    fn step(&mut self, input: Input, deeds: Vec<Command>) {
        self.link.step(input, deeds, 1_800_000_000);
        while let Some(next) = self.link.due() {
            match next {
                Next::World(bytes) => match &mut self.world {
                    Some(world) => assert!(world.renew(&bytes)),
                    None => self.world = GameWorld::from_snapshot(&bytes),
                },
                Next::Turn(turn) => self.take_turn(&turn),
            }
            self.link.played(self.world.as_mut().unwrap());
            let uid = self.link.uid();
            let world = self.world();
            if let Some(seat) = world.seat_of(uid) {
                world.pass_turn(seat);
            }
        }
    }

    fn take_turn(&mut self, turn: &Turn) {
        let world = self.world.as_mut().unwrap();
        world.take_turn(turn);
        self.turns += 1;
        for (_, deed) in &turn.deeds {
            if let Command::Say(words) = deed {
                self.spoken.push(matches!(words, Words::Phrase(_)));
            }
        }
        for crossing in &turn.crossings {
            if let Crossing::Say(uid, _, words) = crossing {
                self.let_through.push((*uid, words.clone()));
            }
        }
        let time = (world.clock.seconds / STEP).round() as u64;
        if time.is_multiple_of(100) {
            world.share_turn();
            self.digests.insert(time, world.digest());
        }
    }

    fn play(&mut self) {
        let (input, deeds) = self.paws.act(self.world.as_ref());
        self.step(input, deeds);
    }
}

fn idle(ether: &Ether, seats: &mut [&mut Seat], ticks: u32) {
    for _ in 0..ticks {
        for seat in seats.iter_mut() {
            seat.step(Input::default(), Vec::new());
        }
        ether.tick();
    }
}

/// Сколько раз миры этих двоих сверились. Разошлись — тест падает.
fn agree(one: &Seat, other: &Seat) -> usize {
    let both = one.digests.iter().filter_map(|(time, digest)| {
        let there = other.digests.get(time)?;
        assert_eq!(digest, there, "миры разошлись на шаге {time}");
        Some(())
    });
    both.count()
}

/// Мир этого гостя сломался, и ждёт он нового уже с чистого листа. Кто в мире, тот в нём и остаётся.
fn lose(guest: &mut Seat) {
    let uid = guest.link.uid();
    let Link::Visit(visit) = &mut guest.link else {
        panic!("это хозяин");
    };
    let link = visit.lose_world().expect("он играл");
    assert!(visit.lose_world().is_none(), "эта связь уже кончилась");
    let digests = std::mem::take(&mut guest.digests);
    *guest = Seat {
        digests,
        ..Seat::new(Link::Visit(link), uid as u32)
    };
}

#[test]
fn a_guest_whose_world_broke_gets_it_anew() {
    for (air, patience) in [(HOME, 100), (AWFUL, 600)] {
        let losses = [600, 1500, 1510 + patience];
        let ether = Ether::new(air);
        let mut host = Seat::host(ether.wire(1));
        let mut broken = Seat::guest(ether.wire(2), 77, "Пушок");
        let mut friend = Seat::guest(ether.wire(3), 78, "Рыжик");
        for tick in 0..3000 {
            host.play();
            friend.play();
            broken.play();
            if losses.contains(&tick) {
                lose(&mut broken);
            }
            let is_late = losses.map(|lost| lost + patience).contains(&tick);
            assert!(
                !is_late || broken.world.is_some(),
                "ждёт уже {patience} шагов"
            );
            assert!(tick < 600 || host.hosting().guests().count() == 2);
            ether.tick();
        }
        assert!(agree(&host, &friend) > 10 && agree(&host, &broken) > 5);
        assert_eq!(host.hosting().repairs(), 0);
        // Свой ввод он считает так же, как и до поломки: котика не показывают в прошлом или в будущем.
        idle(&ether, &mut [&mut host, &mut friend, &mut broken], 120);
        let ahead = |seat: &Seat| steps_ahead(seat) as i32;
        assert!((ahead(&broken) - ahead(&friend)).abs() < 8);
    }
}

/// Ход у всех один, и сломался он сразу у всех. Хозяин поднимает мир и раздаёт его заново, а из игры никто не выходит.
#[test]
fn a_world_that_broke_for_everyone_is_shared_again() {
    let ether = Ether::new(HOME);
    let mut host = Seat::host(ether.wire(1));
    let mut friends = [(2, 77, "Пушок"), (3, 78, "Рыжик")]
        .map(|(number, uid, nick)| Seat::guest(ether.wire(number), uid, nick));
    for tick in 0..2500 {
        host.play();
        friends.iter_mut().for_each(Seat::play);
        ether.tick();
        if ![800, 1600].contains(&tick) {
            continue;
        }
        let old = host.world();
        old.share_turn();
        let cats = |world: &GameWorld| -> Vec<_> {
            let seats = 0..world.players();
            seats
                .map(|who| (world.uid_of(who), world.cat(who).position))
                .collect()
        };
        let seated = cats(old);
        assert_eq!(seated.len(), 3);
        let mut world = old.mended_at_home(PLAYER).unwrap();
        assert_eq!(cats(&world), seated, "каждый там же, где стоял");
        let seats: Vec<i64> = seated.iter().map(|&(uid, _)| uid).collect();
        host.hosting().mend(0, &seats);
        host.hosting().played(&mut world);
        host.world = Some(world);
        // Один заметил это не сразу, а у другого мир и не ломался.
        if tick == 800 {
            lose(&mut friends[0]);
        }
    }
    assert_eq!(host.hosting().guests().count(), 2);
    assert_eq!(host.hosting().repairs(), 0);
    for friend in &friends {
        assert!(agree(&host, friend) > 10);
    }
}

#[test]
fn everyone_plays_in_the_same_world() {
    for air in [HOME, AWFUL] {
        let ether = Ether::new(air);
        let mut host = Seat::host(ether.wire(1));
        let mut early = Seat::guest(ether.wire(2), 77, "Пушок");
        let mut late = Seat::guest(ether.wire(3), 78, "мура");
        for tick in 0..1500 {
            host.play();
            early.play();
            if tick >= 500 {
                late.play();
            }
            ether.tick();
        }
        assert_eq!(host.turns, 1500);
        assert!(early.turns > 1300 && late.turns > 800, "{air:?}");
        assert!(agree(&host, &early) >= 13 && agree(&host, &late) >= 8);
        // У хозяина такой ник уже есть.
        let nicks = |seat: &mut Seat| seat.world().sower.nick.clone();
        assert_eq!(nicks(&mut late), "мура 2");
        for seat in [&mut host, &mut early, &mut late] {
            assert_eq!(seat.world().players(), 3);
        }
        let Link::Host(host) = &host.link else {
            unreachable!()
        };
        assert_eq!(host.repairs(), 0);
    }
}

/// За одной дверью два мира, как края у вселенной. Гостя переводят в другой, пока он бежит и жмёт на всё подряд: связь
/// та же, стучаться заново не надо, а кнопки и дела из прежнего мира в новый не попадают.
#[test]
fn a_guest_moves_to_the_next_world_without_knocking_again() {
    const LANDS: [Biome; 2] = [Biome::Meadow, Biome::Snow];
    for air in [HOME, AWFUL] {
        let ether = Ether::new(air);
        let mut host = Host::serve(ether.wire(1), "Мурра", 8);
        assert_eq!(host.add_world(), 1);
        let mut worlds = LANDS.map(|land| {
            let mut world = GameWorld::new(31337, land, PLAYER);
            world.open_to_guests(Mode::Text);
            Seat {
                world: Some(world),
                ..Seat::guest(ether.wire(9), 9, "Сервер")
            }
        });
        let mut stays = Seat::guest(ether.wire(2), 77, "Пушок");
        let mut goes = Seat::guest(ether.wire(3), 78, "Мура");
        for tick in 0..2400 {
            host.step(Input::default(), Vec::new(), 1_800_000_000);
            for (number, seat) in worlds.iter_mut().enumerate() {
                if let Some(turn) = host.due_in(number) {
                    seat.take_turn(&turn);
                    host.played_in(number, seat.world());
                }
            }
            // Мура слетала в Снег и обратно.
            for (at, to) in [(700, 1), (1600, 0)] {
                if tick == at {
                    let who = worlds[1 - to].world().seat_of(78).expect("она ещё тут");
                    worlds[1 - to].world().pass_turn(who);
                    let me = worlds[1 - to].world().guest();
                    worlds[1 - to].world().share_turn();
                    host.usher(78, to, Crossing::Join(me.into()));
                }
                // Мир в сто килобайт по плохой связи едет секунд пять.
                if tick == at + 400 {
                    assert_eq!(goes.world().land.biome, LANDS[to], "{air:?}");
                    assert_eq!(goes.status(), Status::Playing);
                    let count = |seat: &mut Seat| seat.world().players();
                    assert_eq!([0, 1].map(|i| count(&mut worlds[i])), [2 - to, 1]);
                    goes.digests.clear();
                }
                // Нажатого в прежнем мире здесь не ждут, и свой котик не убегает вперёд.
                if tick == at + 780 {
                    assert!(agree(&worlds[to], &goes) >= 2);
                    assert!(steps_ahead(&goes) < 30);
                }
            }
            stays.play();
            goes.play();
            ether.tick();
        }
        assert!(agree(&worlds[0], &stays) >= 18);
        assert_eq!(host.repairs(), 0);
        assert!(!host.is_idle(0) && host.is_idle(1), "в Снегу никого");

        // Её котик ждёт там, где она вышла: туда она и постучится.
        host.settle(78, 1);
        goes.link.leave();
        let mut back = Seat::guest(ether.wire(4), 78, "Мура");
        for _ in 0..500 {
            host.step(Input::default(), Vec::new(), 1_800_000_000);
            for (number, seat) in worlds.iter_mut().enumerate() {
                if let Some(turn) = host.due_in(number) {
                    seat.take_turn(&turn);
                    host.played_in(number, seat.world());
                }
            }
            back.step(Input::default(), Vec::new());
            ether.tick();
        }
        assert_eq!(back.world().land.biome, Biome::Snow);
    }
}

/// Рисунок из Ателье котик приносит с собой, и видят его все. А где рисунки убрали, его нет ни у кого.
#[test]
fn drawings_come_with_the_guests_unless_the_world_hides_them() {
    let sewn = Sewn {
        chest: Some([4; 56]),
        hat: Some([6; 32]),
        crew: Some([9; 56]),
        light: 1,
        shine: 2,
    };
    for shows in [true, false] {
        let ether = Ether::new(HOME);
        let mut host = Seat::host(ether.wire(1));
        if !shows {
            host.hosting().hide_drawings();
        }
        let dressed = |wire, uid, nick| {
            let guest = Guest {
                sewn,
                ..guest(uid, nick)
            };
            let visit = Visit::new(wire, Ether::address(1), guest);
            Seat::new(Link::Visit(visit), uid as u32)
        };
        let mut early = dressed(ether.wire(2), 77, "Пушок");
        let mut late = dressed(ether.wire(3), 78, "Рыжик");
        idle(&ether, &mut [&mut host, &mut early, &mut late], 200);
        let expected = if shows { sewn } else { Sewn::default() };
        for seat in [&mut host, &mut early, &mut late] {
            for uid in [77, 78] {
                let world = seat.world();
                let who = world.seat_of(uid).unwrap();
                assert_eq!(*world.sewn_of(who), expected);
            }
        }
    }
}

#[test]
fn own_cat_walks_ahead_of_the_world() {
    let ether = Ether::new(Air {
        delay: 3,
        jitter: 0,
        loss: 0,
    });
    let mut host = Seat::host(ether.wire(1));
    let mut friend = Seat::guest(ether.wire(2), 77, "Пушок");
    for x in 300..=340 {
        for y in 0..20 {
            host.world().set_tile(x, y, Tile::AIR.0);
        }
        host.world().set_tile(x, 20, Tile::STEEL.0);
    }
    host.world().spawn = center((305, 18));
    idle(&ether, &mut [&mut host, &mut friend], 200);
    let start = friend.world().hero.position;
    let walk = Input {
        keys: Keys {
            right: true,
            ..Keys::default()
        },
        ..Input::default()
    };
    let mut foreseen = Vec::new();
    let mut real = Vec::new();
    for _ in 0..60 {
        host.step(Input::default(), Vec::new());
        friend.step(walk, Vec::new());
        ether.tick();
        foreseen.push(shown_cat(&mut friend).x());
        real.push(friend.world().hero.position.x());
    }
    // Шагнул сразу, хотя мир о кнопке ещё не знает.
    assert!(foreseen[0] > start.x() && real[0] == start.x());
    let behind = 40 - foreseen.iter().filter(|&&x| x < real[40]).count();
    assert!((7..=11).contains(&behind), "мир отстал на {behind} шагов");
    // И мир пришёл ровно туда же.
    for (i, x) in real.iter().enumerate().skip(behind) {
        assert_eq!(*x, foreseen[i - behind]);
    }
    idle(&ether, &mut [&mut host, &mut friend], 60);
    assert_eq!(shown_cat(&mut friend), friend.world().hero.position);
    assert_eq!(steps_ahead(&friend), behind);
}

/// Ровная стальная площадка, где котику есть куда бежать.
fn runway(world: &mut GameWorld) {
    for x in 200..=440 {
        for y in 0..20 {
            world.set_tile(x, y, Tile::AIR.0);
        }
        world.set_tile(x, 20, Tile::STEEL.0);
    }
    world.spawn = center((320, 18));
}

/// На сколько шагов ноги котика впереди мира.
fn steps_ahead(seat: &Seat) -> usize {
    let pending = seat.link.ahead();
    pending.filter(|next| !next.is_walked).count()
}

/// Взглянуть на мир глазами гостя: его котик уже впереди.
fn glance<T>(friend: &mut Seat, look: impl FnOnce(&GameWorld) -> T) -> T {
    let mut foresight = Foresight::default();
    let world = friend.world.as_mut().unwrap();
    foresight.show(world, friend.link.ahead());
    let seen = look(world);
    foresight.recall(world);
    seen
}

/// Где гость видит своего котика.
fn shown_cat(friend: &mut Seat) -> Vec2 {
    glance(friend, |world| world.hero.position)
}

/// Что лапы сделали с клетками на этом шаге мира. Крошки и вещи на земле не в счёт.
fn blocks(events: &[Event]) -> impl Iterator<Item = Event> + '_ {
    let is_block = |event: &&Event| matches!(event, Event::Broken { .. } | Event::Used { .. });
    events.iter().filter(is_block).copied()
}

/// Мир за туннелем отстаёт на треть секунды, а блок под лапами встаёт и ломается сразу. Мир потом делает ровно то же.
#[test]
fn blocks_under_own_paws_do_not_wait_for_the_tunnel() {
    let ether = Ether::new(TUNNEL);
    let mut host = Seat::host(ether.wire(1));
    let mut friend = Seat::guest(ether.wire(2), 77, "Пушок");
    runway(host.world());
    for x in 200..=440 {
        (20..70).for_each(|y| host.world().set_tile(x, y, Tile::DIRT.0));
    }
    idle(&ether, &mut [&mut host, &mut friend], 300);
    let mut foresight = Foresight::default();
    let mut dice = Paws::new(9);
    let (mut input, mut left, mut wait, mut digs) = (Input::default(), 0, 0_u32, false);
    // Что показали заранее и что потом сделал мир, с номером шага.
    let (mut shown, mut real, mut missed) = (Vec::new(), Vec::new(), 0);
    for step in 0..MINUTE {
        let mut deeds = Vec::new();
        if left == 0 {
            left = 20 + dice.roll(40);
            let way = dice.roll(6);
            input.keys = Keys {
                right: way == 0,
                left: way == 1,
                jump: dice.roll(4) == 0,
                ..Keys::default()
            };
            digs = dice.roll(3) > 0;
            // Копает он под собой, а строит сбоку.
            let (right, down) = match digs {
                true => (f64::from(dice.roll(3)) - 1., f64::from(dice.roll(2)) + 1.),
                false => (f64::from(dice.roll(2)) * 4. - 2., -f64::from(dice.roll(2))),
            };
            let cat = shown_cat(&mut friend);
            input.hands.at = cat.offset(right * 16., down * 16.);
            // Камень и глина лежат в третьей и четвёртой ячейках.
            deeds.push(Command::Select(2 + dice.roll(2) as usize));
            wait = 6;
        }
        left -= 1;
        // Выбрал вещь — и чуть погодя нажал, как и все.
        wait = wait.saturating_sub(1);
        input.hands.dig = digs && wait == 0;
        input.hands.place = !digs && wait == 0;
        // Под конец лапы отдыхают: мир должен успеть доделать показанное.
        if step > MINUTE - 60 {
            input = Input::default();
        }
        host.step(Input::default(), Vec::new());
        let before = friend.turns;
        friend.step(input, deeds);
        ether.tick();
        let world = friend.world.as_mut().unwrap();
        // После заминки мир играет по нескольку ходов за шаг, и дела первых уже не увидеть.
        missed += (friend.turns - before).saturating_sub(1);
        if friend.turns > before {
            let events = &world.paws.events;
            foresight.recognize(events);
            real.extend(blocks(events).map(|event| (step, event)));
        }
        let news = foresight.show(world, friend.link.ahead());
        shown.extend(blocks(&news).map(|event| (step, event)));
        foresight.recall(world);
    }
    let (done, mut late) = (real.len(), 0_u32);
    for (when, event) in real {
        let place = shown.iter().position(|(_, told)| *told == event);
        let Some(place) = place else {
            late += 1;
            continue;
        };
        let waited = when - shown.remove(place).0;
        late += u32::from(!(18..=40).contains(&waited));
    }
    let wrong = shown.len();
    println!("сделано {done}, показано поздно {late}, показалось {wrong}, скрыто ходов {missed}");
    assert!(done > 30 && late <= 2 && wrong <= 2);
    assert_eq!(host.hosting().repairs(), 0);
}

/// Связь замолчала на долю секунды. Котика, который побежал потом, это уже не дёргает.
#[test]
fn a_hiccup_does_not_throw_a_running_cat_back() {
    for hush in [4, 7, 15, 40] {
        let ether = Ether::new(Air {
            delay: 2,
            jitter: 0,
            loss: 0,
        });
        let mut host = Seat::host(ether.wire(1));
        let mut friend = Seat::guest(ether.wire(2), 77, "Пушок");
        runway(host.world());
        idle(&ether, &mut [&mut host, &mut friend], 200);
        ether.cut(2, true);
        idle(&ether, &mut [&mut host, &mut friend], hush);
        ether.cut(2, false);
        idle(&ether, &mut [&mut host, &mut friend], 30);
        let walk = Input {
            keys: Keys {
                right: true,
                ..Keys::default()
            },
            ..Input::default()
        };
        let mut last = shown_cat(&mut friend).x();
        for step in 0..640 {
            host.step(Input::default(), Vec::new());
            friend.step(walk, Vec::new());
            ether.tick();
            let x = shown_cat(&mut friend).x();
            // Разбежался — и дальше бежит ровно, 168 точек в секунду.
            let is_even = (x - last - 2.8).abs() < 0.01;
            assert!(step < 20 || is_even, "{hush}: шаг {step} на {}", x - last);
            last = x;
        }
    }
}

/// Минуту котик мечется по слабому Wi-Fi: пакеты идут вразнобой, и каждый двадцатый теряется. Своего котика гость видит
/// почти так же, как в одиночной игре, а остальной мир на его экране не замирает.
#[test]
fn a_weak_link_jerks_neither_the_cat_nor_the_world() {
    run_about(Air {
        delay: 3,
        jitter: 6,
        loss: 5,
    });
}

/// То же за туннелем: связь ровная, но мир отстаёт на треть секунды.
#[test]
fn a_far_world_jerks_neither_the_cat_nor_itself() {
    run_about(TUNNEL);
}

fn run_about(air: Air) {
    let ether = Ether::new(air);
    let mut host = Seat::host(ether.wire(1));
    let mut friend = Seat::guest(ether.wire(2), 77, "Пушок");
    runway(host.world());
    idle(&ether, &mut [&mut host, &mut friend], 300);
    // Тот же котик без сети.
    let world = friend.world();
    world.share_turn();
    let mut alone = GameWorld::from_snapshot(&world.snapshot()).unwrap();
    let seat = world.seat_of(77).unwrap();
    for world in [world, &mut alone] {
        world.pass_turn(seat);
    }
    let mut dice = Paws::new(5);
    let (mut input, mut left) = (Input::default(), 0);
    let mut shift = Vec2::default();
    let (mut jerks, mut still) = (Vec::new(), 0);
    for _ in 0..MINUTE {
        if left == 0 {
            left = 5 + dice.roll(30);
            let way = dice.roll(3);
            input.keys = Keys {
                right: way == 0,
                left: way == 1,
                jump: dice.roll(3) == 0,
                ..Keys::default()
            };
        }
        left -= 1;
        host.step(Input::default(), Vec::new());
        let before = friend.turns;
        friend.step(input, Vec::new());
        ether.tick();
        still += u32::from(friend.turns == before);
        let mut foresight = Foresight::default();
        let pending = Pending {
            input,
            ..Pending::default()
        };
        foresight.show(&mut alone, [&pending]);
        let hero = alone.hero;
        foresight.recall(&mut alone);
        alone.hero = hero;
        let (seen, true_place) = (shown_cat(&mut friend), hero.position);
        let now = Vec2::new(seen.x() - true_place.x(), seen.y() - true_place.y());
        let jerk = now.distance_to(shift);
        if jerk > 1. {
            jerks.push(jerk);
        }
        shift = now;
    }
    let worst = jerks.iter().copied().fold(0., f64::max);
    println!(
        "рывков {}, худший {worst:.1}, мир стоял {still}",
        jerks.len()
    );
    assert!(
        jerks.len() <= 15 && worst < 8.,
        "рывков {}, худший {worst}",
        jerks.len()
    );
    assert!(still <= 20, "мир замирал {still} раз");
}

#[test]
fn a_split_world_heals_itself() {
    let ether = Ether::new(HOME);
    let mut host = Seat::host(ether.wire(1));
    let mut friend = Seat::guest(ether.wire(2), 77, "Пушок");
    idle(&ether, &mut [&mut host, &mut friend], 100);
    friend.world().set_tile(5, 170, Tile::STONE.0);
    friend.world().set_tile(5, 171, Tile::AIR.0);
    idle(&ether, &mut [&mut host, &mut friend], 700);
    let Link::Host(link) = &host.link else {
        unreachable!()
    };
    assert_eq!(link.repairs(), 1);
    friend.digests.clear();
    idle(&ether, &mut [&mut host, &mut friend], 210);
    assert!(agree(&host, &friend) >= 2);
}

#[test]
fn a_friend_leaves_and_comes_back_to_his_things() {
    let ether = Ether::new(HOME);
    let mut host = Seat::host(ether.wire(1));
    let mut friend = Seat::guest(ether.wire(2), 77, "Пушок");
    idle(&ether, &mut [&mut host, &mut friend], 100);
    assert_eq!(host.world().players(), 2);
    // Бросил всё из первой ячейки: с таким рюкзаком он уже не новичок.
    let slot = mur_glitch_core::world::Slot::Bag(0);
    friend.step(Input::default(), vec![Command::ThrowFrom(slot, 1000)]);
    ether.tick();
    idle(&ether, &mut [&mut host, &mut friend], 60);
    let bag = friend.world().bag.clone();
    assert_eq!(bag.slots[0], Stack::EMPTY);
    friend.link.leave();
    assert_eq!(friend.status(), Status::Over(End::Closed));
    idle(&ether, &mut [&mut host], 10);
    assert_eq!(host.world().players(), 1);

    let mut friend = Seat::guest(ether.wire(2), 77, "Пушок");
    idle(&ether, &mut [&mut host, &mut friend], 100);
    assert_eq!(friend.world().bag, bag);

    // Связь пропала: секунду котик ещё идёт, а через десять выходит из игры.
    ether.cut(2, true);
    idle(&ether, &mut [&mut host, &mut friend], 400);
    assert!(matches!(friend.status(), Status::Waiting(gone) if gone > 6.));
    assert!(steps_ahead(&friend) <= 45);
    idle(&ether, &mut [&mut host, &mut friend], 300);
    assert_eq!(friend.status(), Status::Over(End::Silent));
    assert_eq!(host.world().players(), 1);
    ether.cut(2, false);
    let me = friend.world().guest();
    assert_eq!((me.uid, me.sower.nick.as_str()), (77, "Пушок"));
    let Link::Visit(visit) = &mut friend.link else {
        unreachable!()
    };
    visit.again(me);
    friend.digests.clear();
    idle(&ether, &mut [&mut host, &mut friend], 300);
    assert_eq!(friend.status(), Status::Playing);
    assert_eq!(friend.world().bag, bag);
    assert!(agree(&host, &friend) >= 2);

    // Хозяин закрыл мир.
    host.link.leave();
    idle(&ether, &mut [&mut friend], 5);
    assert_eq!(friend.status(), Status::Over(End::Closed));
}

#[test]
fn only_friends_with_the_same_game_and_a_free_seat_get_in() {
    let ether = Ether::new(Air::default());
    let mut host = Seat::host(ether.wire(1));
    let mut friends: Vec<Seat> = (2..=5)
        .map(|number| Seat::guest(ether.wire(number), number.into(), "Котик"))
        .collect();
    let mut twin = Seat::guest(ether.wire(6), 2, "Котик");
    for _ in 0..60 {
        host.step(Input::default(), Vec::new());
        for friend in &mut friends {
            friend.step(Input::default(), Vec::new());
        }
        ether.tick();
    }
    let playing = |seat: &&Seat| seat.status() == Status::Playing;
    assert_eq!(friends.iter().filter(playing).count(), SEATS - 1);
    let full = Status::Over(End::Refused(Refusal::Full));
    assert_eq!(friends[3].status(), full);
    // Место освободилось, но этот котик уже играет.
    friends[2].link.leave();
    for _ in 0..60 {
        host.step(Input::default(), Vec::new());
        friends[0].step(Input::default(), Vec::new());
        twin.step(Input::default(), Vec::new());
        ether.tick();
    }
    let same = Status::Over(End::Refused(Refusal::Same));
    assert_eq!(twin.status(), same);

    // Чужая сборка: стучится пакетом «2» и слышит «3», своим номером и причиной ноль.
    let mut stranger = ether.wire(7);
    let mut knock = b"MG\x02\x09\0\0\0".to_vec();
    knock.extend((BUILD ^ 1).to_le_bytes());
    stranger.send(Ether::address(1), &knock);
    host.step(Input::default(), Vec::new());
    let (_, answer) = stranger.receive().unwrap();
    assert_eq!(answer, b"MG\x03\x09\0\0\0\0");
    // Никто не отвечает.
    let mut lonely = Seat::new(
        Link::Visit(Visit::new(
            ether.wire(8),
            Ether::address(99),
            guest(8, "Ау"),
        )),
        8,
    );
    idle(&ether, &mut [&mut lonely], 299);
    assert_eq!(lonely.status(), Status::Knocking);
    idle(&ether, &mut [&mut lonely], 2);
    assert_eq!(lonely.status(), Status::Over(End::Silent));
}

#[test]
fn a_server_lives_while_someone_plays_and_everyone_is_a_guest() {
    let ether = Ether::new(AWFUL);
    let mut server = Seat::server(ether.wire(1), 8);
    idle(&ether, &mut [&mut server], 100);
    assert!(server.turns == 0 && server.hosting().is_asleep());

    let mut first = Seat::guest(ether.wire(2), 77, "Пушок");
    let mut second = Seat::guest(ether.wire(3), 78, "Клёпа");
    for tick in 0..1500 {
        server.step(Input::default(), Vec::new());
        first.play();
        if tick >= 300 {
            second.play();
        }
        ether.tick();
    }
    assert!(first.turns > 1300 && second.turns > 900);
    assert!(agree(&server, &first) >= 13 && agree(&server, &second) >= 8);
    let uids = |seat: &mut Seat| [0, 1].map(|who| seat.world().uid_of(who));
    for seat in [&mut server, &mut first, &mut second] {
        assert_eq!(seat.world().players(), 2);
        assert_eq!(uids(seat), [77, 78]);
    }
    let names: Vec<_> = server.hosting().guests().collect();
    assert_eq!(names, ["Пушок", "Клёпа"]);

    // Первый вышел, и его место занял второй. У него всё по-прежнему.
    first.link.leave();
    second.digests.clear();
    for _ in 0..500 {
        server.step(Input::default(), Vec::new());
        second.play();
        ether.tick();
    }
    assert_eq!(
        (second.world().players(), second.world().uid_of(0)),
        (1, 78)
    );
    assert!(agree(&server, &second) >= 3);
    assert_eq!(server.hosting().repairs(), 0);

    // Вышел и он — мир встал, а сервер ждёт.
    second.link.leave();
    idle(&ether, &mut [&mut server], 60);
    assert!(server.hosting().is_asleep());
    let turns = server.turns;
    let time = server.world().clock.time;
    idle(&ether, &mut [&mut server], 300);
    assert_eq!((server.turns, server.world().clock.time), (turns, time));

    let mut again = Seat::guest(ether.wire(4), 77, "Пушок");
    idle(&ether, &mut [&mut server, &mut again], 400);
    assert_eq!(again.status(), Status::Playing);
    assert!(server.turns > turns && agree(&server, &again) >= 2);
}

#[test]
fn a_lan_server_lets_local_guests_in_while_it_has_room() {
    let ether = Ether::new(Air::default());
    let at = SocketAddr::from(([192, 168, 4, 1], PORT));
    let mut server = Seat::server(ether.wire_at(at), 2);
    let local = |last: u8| SocketAddr::from(([192, 168, 4, last], PORT));
    let mut friends = [7, 8, 9].map(|last| {
        let visit = Visit::new(ether.wire_at(local(last)), at, guest(last.into(), "Котик"));
        Seat::new(Link::Visit(visit), last.into())
    });
    for _ in 0..200 {
        server.step(Input::default(), Vec::new());
        for friend in &mut friends {
            friend.step(Input::default(), Vec::new());
        }
        ether.tick();
    }
    let status = friends.each_ref().map(Seat::status);
    let full = Status::Over(End::Refused(Refusal::Full));
    assert_eq!(status, [Status::Playing, Status::Playing, full]);

    // На своей сети видно название мира и свободные места.
    let mut stranger = ether.wire_at(local(20));
    let mut ask = |server: &mut Seat, packet: &[u8]| {
        stranger.send(at, packet);
        idle(&ether, &mut [server], 1);
        stranger.receive().map(|(_, answer)| answer)
    };
    let answer = ask(&mut server, b"MG\0").unwrap();
    assert_eq!(answer[2], 1);
    assert!(String::from_utf8_lossy(&answer).contains("Мурград"));

    // Постучался и пропал: в ответ один пропуск, и мест он не занимает.
    friends[0].link.leave();
    idle(&ether, &mut [&mut server], 5);
    assert_eq!(ask(&mut server, &knock(5, 0)).unwrap()[2], 6);
    idle(&ether, &mut [&mut server], 100);
    assert!(ask(&mut server, b"-").is_none());
    let visit = Visit::new(ether.wire_at(local(30)), at, guest(30, "Мура"));
    let mut late = Seat::new(Link::Visit(visit), 30);
    idle(&ether, &mut [&mut server, &mut late], 100);
    assert_eq!(late.status(), Status::Playing);

    // Сервер сейчас выключат: новых не пускает, а кто играет, доигрывает.
    late.link.leave();
    server.hosting().lock();
    let visit = Visit::new(ether.wire_at(local(31)), at, guest(31, "Мура"));
    let mut last = Seat::new(Link::Visit(visit), 31);
    idle(&ether, &mut [&mut server, &mut last], 100);
    assert_eq!(last.status(), full);
    assert_eq!(server.world().players(), 1);
}

/// Из интернета на сервер попадают, только когда так решил его владелец. И с одного адреса всех мест не занять.
#[test]
fn strangers_come_from_the_internet_only_when_the_owner_says_so() {
    let ether = Ether::new(Air::default());
    let at = SocketAddr::from(([93, 184, 216, 34], PORT));
    let mut server = Seat::server(ether.wire_at(at), 40);
    const FAR: [u8; 4] = [203, 0, 113, 7];
    let come = |from: [u8; 4], uid: u16| {
        let visit = Visit::new(
            ether.wire_at((from, uid).into()),
            at,
            guest(uid.into(), "Котик"),
        );
        Seat::new(Link::Visit(visit), uid.into())
    };
    let mut early = come(FAR, 5000);
    idle(&ether, &mut [&mut server, &mut early], 700);
    assert_eq!(early.status(), Status::Over(End::Silent));
    assert_eq!(early.link.traffic().received, 0, "сервер себя не выдал");

    server.hosting().open_worldwide();
    let (mut far, mut near) = (come(FAR, 5001), come([192, 168, 4, 7], 5002));
    for _ in 0..500 {
        server.step(Input::default(), Vec::new());
        far.play();
        near.play();
        ether.tick();
    }
    for seat in [&far, &near] {
        assert_eq!(seat.status(), Status::Playing);
        assert!(agree(&server, seat) >= 3);
    }

    // Котик оттуда уже играет, поэтому с его адреса войдут ещё одиннадцать. С других адресов — по-прежнему.
    let mut admitted = |from: [u8; 4]| {
        let mut wire = ether.wire_at((from, 6000).into());
        let mut ask = |packet: Vec<u8>| {
            wire.send(at, &packet);
            idle(&ether, &mut [&mut server], 2);
            std::iter::from_fn(|| wire.receive()).last().unwrap().1
        };
        let mut let_in = |session: u32| {
            let pass = ask(raw_knock(session, 0));
            let Some(pass) = pass.strip_prefix(b"MG\x06") else {
                assert_eq!(pass[2], 3, "отказ");
                return false;
            };
            let pass = u64::from_le_bytes(pass[4..12].try_into().unwrap());
            ask(raw_knock(session, pass)).starts_with(b"MG\x04")
        };
        let session = u32::from(from[3]) * 100;
        (session..session + 14).filter(|&n| let_in(n)).count()
    };
    assert_eq!(admitted(FAR), 11);
    assert_eq!(admitted([203, 0, 113, 8]), 12);
}

/// Мир, который из интернета видно по адресу `at`, и приглашение в него.
fn open_to_the_world(ether: &Ether, at: SocketAddrV4) -> (Seat, Invite) {
    let mut host = Seat::host(ether.wire_at(at.into()));
    let gate = Gate {
        at,
        router: Ipv4Addr::new(192, 168, 1, 1),
    };
    let Link::Host(link) = &mut host.link else {
        unreachable!()
    };
    let invite = link.invite(gate);
    (host, invite)
}

/// Телефон с двумя сетями: дома Wi-Fi, на улице мобильная.
struct Phone {
    wires: [Box<dyn Wire>; 2],
    roams: Rc<Cell<bool>>,
}

impl Wire for Phone {
    fn send(&mut self, to: SocketAddr, packet: &[u8]) {
        self.wires[usize::from(self.roams.get())].send(to, packet);
    }

    fn receive(&mut self) -> Option<(SocketAddr, Vec<u8>)> {
        self.wires[usize::from(self.roams.get())].receive()
    }
}

/// «Стучусь»: пакет «2», номер встречи, сборка и ключ.
fn knock(session: u32, key: u32) -> Vec<u8> {
    let words = [session, BUILD, key].map(u32::to_le_bytes);
    [b"MG\x02", words.as_flattened()].concat()
}

#[test]
fn a_friend_from_another_home_comes_with_the_code() {
    let ether = Ether::new(AWFUL);
    let at = SocketAddrV4::new([93, 184, 216, 34].into(), PORT + 2);
    let (mut host, invite) = open_to_the_world(&ether, at);
    let invite = Invite::find(&format!("Заходи: {}", invite.code())).unwrap();
    assert_eq!(invite.address(), SocketAddr::from(at));
    let far = |last| SocketAddr::from(([203, 0, 113, last], at.port()));
    let roams = Rc::new(Cell::new(false));
    let mut friend = {
        let phone = Phone {
            wires: [7, 8].map(|last| ether.wire_at(far(last))),
            roams: roams.clone(),
        };
        let visit = Visit::new(Box::new(phone), invite.address(), guest(77, "Пушок"));
        Seat::new(Link::Visit(visit.with_key(invite.key)), 77)
    };
    // Без кода и с чужим кодом мир молчит, даже если адрес известен.
    let mut strangers = [0, invite.key ^ 1].map(|key| {
        let last = 10 + (key % 2) as u8;
        let visit = Visit::new(ether.wire_at(far(last)), invite.address(), guest(78, "Ой"));
        Seat::new(Link::Visit(visit.with_key(key)), 78)
    });
    for _ in 0..700 {
        host.play();
        friend.play();
        strangers.iter_mut().for_each(Seat::play);
        ether.tick();
    }
    assert_eq!(friend.status(), Status::Playing);
    assert!(agree(&host, &friend) >= 3);
    assert_eq!(host.world().players(), 2);
    for stranger in &strangers {
        assert_eq!(stranger.status(), Status::Over(End::Silent));
        assert_eq!(stranger.link.traffic().received, 0);
    }
    // Телефон ушёл с Wi-Fi в мобильную сеть: адрес у него теперь другой, а игра та же.
    roams.set(true);
    friend.digests.clear();
    for _ in 0..500 {
        host.play();
        friend.play();
        ether.tick();
    }
    assert_eq!(friend.status(), Status::Playing);
    assert!(agree(&host, &friend) >= 3);
}

#[test]
fn the_world_is_silent_for_strangers_and_deaf_to_guessing() {
    let ether = Ether::new(Air::default());
    let at = SocketAddrV4::new([93, 184, 216, 34].into(), PORT);
    let (mut host, invite) = open_to_the_world(&ether, at);
    let mut hears = |from: [u8; 4], packet: &[u8], steps: u32| {
        let mut wire = ether.wire_at((from, PORT).into());
        wire.send(at.into(), packet);
        idle(&ether, &mut [&mut host], steps);
        wire.receive().map(|(_, packet)| packet[2])
    };
    const ASK: &[u8] = b"MG\0";
    const FAR: [u8; 4] = [203, 0, 113, 7];
    // Дома мир отзывается, а за адресом роутера и дальше — нет.
    assert_eq!(hears([192, 168, 1, 5], ASK, 1), Some(1));
    assert_eq!(hears([26, 1, 2, 3], ASK, 1), Some(1));
    assert_eq!(hears([192, 168, 1, 1], ASK, 1), None);
    assert_eq!(hears(FAR, ASK, 1), None);
    assert_eq!(hears([192, 168, 1, 1], &knock(1, 0), 1), None);
    assert_eq!(hears(FAR, &knock(1, 0), 1), None);
    // Обрывок прежней игры: своему скажем, что её уже нет, чужому — ничего.
    const SCRAP: &[u8] = b"MG\x04\0\0\0\0\0\0";
    assert_eq!(hears([192, 168, 1, 5], SCRAP, 1), Some(3));
    assert_eq!(hears(FAR, SCRAP, 1), None);
    // Двадцать промахов подряд, и не поможет даже верный ключ.
    for wrong in 1..=20 {
        assert_eq!(hears(FAR, &knock(1, invite.key ^ wrong), 1), None);
    }
    assert_eq!(hears(FAR, &knock(2, invite.key), 1), None);
    // Прошла секунда, и друга снова слышно: ему дают пропуск.
    assert_eq!(hears(FAR, ASK, 60), None);
    assert_eq!(hears(FAR, &knock(3, invite.key), 2), Some(6));
}

#[test]
fn a_world_nearby_is_found_and_then_forgotten() {
    let ether = Ether::new(Air::default());
    let mut host = Seat::host(ether.wire(1));
    let mut search = Search::new(ether.wire(9));
    let live = |host: &mut Seat, search: &mut Search, ticks: u32| {
        for _ in 0..ticks {
            host.step(Input::default(), Vec::new());
            search.step();
            ether.tick();
        }
    };
    live(&mut host, &mut search, 40);
    let found = search.found();
    let about = found[0].about.clone().unwrap();
    assert!(found.len() == 1 && found[0].is_same && found[0].at == Ether::address(1));
    assert_eq!(
        (about.title.as_str(), about.host.as_str()),
        ("Норка", "Мура")
    );
    assert_eq!((about.biome, about.day), (Biome::Meadow, 1));
    assert_eq!((about.players, about.seats), (1, SEATS as u8));
    ether.cut(1, true);
    live(&mut host, &mut search, 300);
    assert!(search.found().is_empty());
}

/// Профиль друга тоже приходит по сети, и в нём может стоять что угодно.
#[test]
fn a_friend_with_a_strange_profile_is_just_a_friend() {
    let ether = Ether::new(Air::default());
    let mut host = Seat::host(ether.wire(1));
    let mut me = guest(i64::MIN, "  <b>\n🐈  ");
    me.player.hotbar = usize::MAX;
    me.player.skills = Skills(-1);
    me.purse.fish = Some(i64::MIN);
    me.look = Some(u16::MAX);
    let visit = Visit::new(ether.wire(2), Ether::address(1), me);
    let mut friend = Seat::new(Link::Visit(visit), 3);
    for _ in 0..500 {
        host.play();
        friend.play();
        ether.tick();
    }
    assert_eq!(friend.status(), Status::Playing);
    assert_eq!(friend.world().sower.nick, "b");
    assert_eq!(friend.world().bag.hotbar(), 10);
    assert!(agree(&host, &friend) >= 3);
}

#[test]
fn rubbish_from_the_net_changes_nothing() {
    let ether = Ether::new(Air::default());
    let mut host = Seat::host(ether.wire(1));
    let mut friend = Seat::guest(ether.wire(2), 77, "Пушок");
    let mut stranger = ether.wire(3);
    let mut dice = Paws::new(5);
    for tick in 0..400_u32 {
        host.play();
        friend.play();
        for _ in 0..4 {
            let mut packet: Vec<u8> = (0..dice.roll(40)).map(|_| dice.roll(256) as u8).collect();
            if dice.roll(3) > 0 {
                // Похоже на настоящий.
                packet = [b"MG", &[dice.roll(6) as u8][..], &packet].concat();
            }
            stranger.send(Ether::address(1 + (tick % 2) as u8), &packet);
        }
        ether.tick();
    }
    assert_eq!(host.world().players(), 2);
    assert!(agree(&host, &friend) >= 3);
}

#[test]
fn it_works_over_real_sockets() {
    const LOCAL: Ipv4Addr = Ipv4Addr::LOCALHOST;
    let wire = Udp::bind(LOCAL, 0).unwrap();
    let port = wire.port();
    let mut host = Seat::host(Box::new(wire));
    let wire = Udp::bind(LOCAL, 0).unwrap();
    let visit = Visit::new(Box::new(wire), (LOCAL, port).into(), guest(77, "Пушок"));
    let mut friend = Seat::new(Link::Visit(visit), 77);
    for _ in 0..600 {
        host.play();
        friend.play();
        std::thread::sleep(Duration::from_millis(1));
        if friend.turns > 250 {
            break;
        }
    }
    assert_eq!(friend.status(), Status::Playing);
    assert!(agree(&host, &friend) >= 2);
}

/// Как у игроков: порт игры открыт всей сети, и мир находится сам. В Windows такой порт показал бы окно
/// брандмауэра каждому, кто запускает тесты, поэтому проверяет это Linux.
#[cfg(not(windows))]
#[test]
fn a_world_is_found_in_the_real_network() {
    let mut host = Seat::host(Box::new(Udp::at_home().unwrap()));
    let mut search = Search::new(Box::new(Udp::anywhere().unwrap()));
    let rest = || std::thread::sleep(Duration::from_millis(1));
    let found = (0..600).find_map(|_| {
        host.play();
        search.step();
        rest();
        let found = search.found();
        let near = found.iter().find(|found| found.is_same);
        near.map(|found| found.at)
    });
    let wire = Udp::anywhere().unwrap();
    let visit = Visit::new(Box::new(wire), found.unwrap(), guest(77, "Пушок"));
    let mut friend = Seat::new(Link::Visit(visit), 77);
    for _ in 0..600 {
        host.play();
        friend.play();
        rest();
        if friend.turns > 250 {
            break;
        }
    }
    assert_eq!(friend.status(), Status::Playing);
    assert!(agree(&host, &friend) >= 2);
}

/// Четверо играют, не присаживаясь. Числа отсюда — в ADR-041.
#[test]
fn four_players_need_a_few_kilobytes_a_second() {
    const SECONDS: u32 = 15;
    let ether = Ether::new(HOME);
    let mut host = Seat::host(ether.wire(1));
    let mut friends: Vec<Seat> = (2..=4)
        .map(|number| Seat::guest(ether.wire(number), number.into(), "Котик"))
        .collect();
    let live = |host: &mut Seat, friends: &mut [Seat], ticks: u32| {
        for _ in 0..ticks {
            host.play();
            friends.iter_mut().for_each(Seat::play);
            ether.tick();
        }
    };
    live(&mut host, &mut friends, 120);
    let joined = friends[0].link.traffic().received;
    let before: Vec<_> = friends.iter().map(|seat| seat.link.traffic()).collect();
    live(&mut host, &mut friends, SECONDS * 60);
    for (seat, before) in friends.iter().zip(before) {
        let now = seat.link.traffic();
        let rate = |now: u64, before: u64| (now - before) as f64 / 1024. / f64::from(SECONDS);
        let (down, up) = (
            rate(now.received, before.received),
            rate(now.sent, before.sent),
        );
        println!("вход {joined} байт, к гостю {down:.1} КБ/с, от него {up:.1} КБ/с");
        assert!(down < 8. && up < 4., "{down} {up}");
        assert_eq!(seat.status(), Status::Playing);
    }
    assert!(joined < 200_000);
}

#[test]
fn a_command_waits_for_its_turn() {
    let ether = Ether::new(HOME);
    let mut host = Seat::host(ether.wire(1));
    let mut friend = Seat::guest(ether.wire(2), 77, "Пушок");
    idle(&ether, &mut [&mut host, &mut friend], 100);
    let before = friend.world().bag.selected;
    friend.step(Input::default(), vec![Command::Select(before + 3)]);
    ether.tick();
    assert_eq!(friend.world().bag.selected, before);
    idle(&ether, &mut [&mut host, &mut friend], 30);
    assert_eq!(friend.world().bag.selected, before + 3);
    host.world().pass_turn(1);
    assert_eq!(host.world().bag.selected, before + 3);
}

#[test]
fn a_report_reaches_only_the_server_and_a_home_host_ignores_it() {
    use mur_glitch_net::{Reason, Report};
    let ether = Ether::new(AWFUL);
    let mut server = Seat::server(ether.wire(1), 8);
    let mut mura = Seat::guest(ether.wire(2), 77, "Мура");
    let mut pushok = Seat::guest(ether.wire(3), 78, "Пушок");
    for _ in 0..400 {
        server.step(Input::default(), Vec::new());
        mura.play();
        pushok.play();
        ether.tick();
    }
    let report = Report {
        on: 78,
        reason: Reason::Scare,
        words: "я знаю, где ты живёшь".into(),
    };
    mura.link.report(&report);
    let mut taken = Vec::new();
    for _ in 0..200 {
        server.step(Input::default(), Vec::new());
        taken.extend(server.hosting().take_reports());
        mura.play();
        pushok.play();
        ether.tick();
    }
    // Связь теряет пакеты, но жалоба доходит один раз, и только серверу.
    assert_eq!(taken, [(77, report.clone())]);
    assert!(agree(&server, &pushok) >= 2);

    // Дома жалобу некому передать.
    let ether = Ether::new(Air::default());
    let mut host = Seat::host(ether.wire(1));
    let mut friend = Seat::guest(ether.wire(2), 77, "Мура");
    idle(&ether, &mut [&mut host, &mut friend], 300);
    friend.link.report(&report);
    idle(&ether, &mut [&mut host, &mut friend], 100);
    assert!(host.hosting().take_reports().is_empty());
    assert_eq!(friend.status(), Status::Playing);
}

#[test]
fn own_words_go_to_the_server_first_and_nobody_else_sees_them() {
    let ether = Ether::new(AWFUL);
    let mut server = Seat::server(ether.wire(1), 8);
    server.hosting().keep_text();
    let mut mura = Seat::guest(ether.wire(2), 77, "Мура");
    let mut pushok = Seat::guest(ether.wire(3), 78, "Пушок");
    idle(&ether, &mut [&mut server, &mut mura, &mut pushok], 400);
    let line = Line::new("ну ты и дебил, иди сюда");
    let words = [Words::Text(line.clone()), Words::Phrase(5)].map(Command::Say);
    mura.step(Input::default(), words.into());
    ether.tick();
    idle(&ether, &mut [&mut server, &mut mura, &mut pushok], 200);
    // Фраза прошла сразу, а слов в ходе нет ни у кого: они у сервера, и ровно такие, какими их написали.
    for seat in [&server, &mura, &pushok] {
        assert_eq!(seat.spoken, [true]);
        assert!(seat.let_through.is_empty());
    }
    assert_eq!(server.hosting().take_lines(), [(77, line)]);
    assert!(server.hosting().take_lines().is_empty());

    // Что услышат, решает он, и слышат это все одинаково.
    let heard = Crossing::Say(77, 1, "ну ты и мяф, иди сюда".into());
    server.hosting().cross(heard);
    idle(&ether, &mut [&mut server, &mut mura, &mut pushok], 200);
    for seat in [&server, &mura, &pushok] {
        assert_eq!(
            seat.let_through,
            [(77, "ну ты и мяф, иди сюда".to_string())]
        );
    }
    assert!(agree(&server, &pushok) >= 2);
}

#[test]
fn the_owner_bars_a_guest_who_is_told_why_and_cannot_come_back() {
    let ether = Ether::new(AWFUL);
    let mut server = Seat::server(ether.wire(1), 8);
    let mut mura = Seat::guest(ether.wire(2), 77, "Мура");
    let mut pushok = Seat::guest(ether.wire(3), 78, "Пушок");
    idle(&ether, &mut [&mut server, &mut mura, &mut pushok], 400);
    assert_eq!([mura.status(), pushok.status()], [Status::Playing; 2]);

    let gone = server.hosting().bar(|uid| uid == 78);
    assert_eq!(gone, [(78, "Пушок".to_string())]);
    idle(&ether, &mut [&mut server, &mut mura, &mut pushok], 200);
    let barred = Status::Over(End::Refused(Refusal::Barred));
    assert_eq!(pushok.status(), barred);
    assert_eq!(mura.status(), Status::Playing);
    assert_eq!(mura.world().players(), 1);

    // Он стучится снова, и сервер помнит решение. Без запрета он бы вошёл.
    let mut again = Seat::guest(ether.wire(4), 78, "Пушок");
    idle(&ether, &mut [&mut server, &mut mura, &mut again], 400);
    assert_eq!(again.status(), barred);
    assert!(server.hosting().bar(|_| false).is_empty());
    let mut later = Seat::guest(ether.wire(5), 78, "Пушок");
    idle(&ether, &mut [&mut server, &mut mura, &mut later], 400);
    assert_eq!(later.status(), Status::Playing);

    // Дома запретов нет: хозяин рядом и решает сам.
    let ether = Ether::new(HOME);
    let mut host = Seat::host(ether.wire(1));
    let mut friend = Seat::guest(ether.wire(2), 77, "Мура");
    idle(&ether, &mut [&mut host, &mut friend], 300);
    assert!(host.hosting().bar(|_| true).is_empty());
    idle(&ether, &mut [&mut host, &mut friend], 100);
    assert_eq!(friend.status(), Status::Playing);
}

/// Пакеты, какими их шлёт тот, кто игру не запускал.
fn raw_knock(session: u32, pass: u64) -> Vec<u8> {
    let mut knock = b"MG\x02".to_vec();
    knock.extend(session.to_le_bytes());
    knock.extend(BUILD.to_le_bytes());
    if pass != 0 {
        knock.extend([0; 4]);
        knock.extend(pass.to_le_bytes());
    }
    knock
}

#[test]
fn a_false_address_gets_a_short_pass_and_never_the_world() {
    let ether = Ether::new(Air::default());
    let mut server = Seat::server(ether.wire(1), 8);
    let (host, [mut liar, mut other]) = (Ether::address(1), [7, 8].map(|n| ether.wire(n)));
    let answers = |server: &mut Seat, wire: &mut Box<dyn Wire>| {
        idle(&ether, &mut [server], 30);
        let heard = std::iter::from_fn(|| wire.receive()).map(|(_, packet)| packet);
        heard.collect::<Vec<_>>()
    };
    // Стучится сколько угодно раз, но пропуска не возвращает: на каждый стук один короткий ответ, и никто не вошёл.
    for session in 0..100 {
        liar.send(host, &raw_knock(session, 0));
    }
    let passes = answers(&mut server, &mut liar);
    assert_eq!(passes.len(), 100);
    assert!(passes
        .iter()
        .all(|pass| pass.starts_with(b"MG\x06") && pass.len() == 23));
    assert!(server.hosting().is_asleep());
    // Сразу представиться тоже нельзя: встречи с таким номером хозяин не помнит.
    let mut hello = b"MG\x04".to_vec();
    hello.extend(5_u32.to_le_bytes());
    hello.extend([0, 0, 3 | 1 << 3, 0]);
    liar.send(host, &hello);
    assert_eq!(answers(&mut server, &mut liar), [b"MG\x03\x05\0\0\0\x03"]);

    // С чужим пропуском — то же, что без него. А со своим хозяин слушает дальше.
    let pass = u64::from_le_bytes(passes[5][7..15].try_into().unwrap());
    other.send(host, &raw_knock(5, pass));
    let again = answers(&mut server, &mut other);
    assert!(again.len() == 1 && again[0].starts_with(b"MG\x06") && again[0] != passes[5]);
    liar.send(host, &raw_knock(5, pass));
    let heard = answers(&mut server, &mut liar);
    assert!(heard[0].starts_with(b"MG\x04"));
    let size: usize = heard.iter().map(Vec::len).sum();
    assert!(
        size < 60,
        "пока он не представился, мира ему не шлют: {size}"
    );

    // Настоящему гостю эта толпа в дверях не мешает.
    let mut mura = Seat::guest(ether.wire(2), 77, "Мура");
    idle(&ether, &mut [&mut server, &mut mura], 60);
    assert_eq!(mura.status(), Status::Playing);
}

/// Сервер знает, кто и почему не вошёл: по словам «Мир не отвечает» на чужом экране этого не понять.
#[test]
fn a_server_counts_everyone_who_did_not_come_in() {
    let ether = Ether::new(Air::default());
    let mut server = Seat::server(ether.wire(1), 2);
    server.hosting().bar(|uid| uid == 66);
    let mut mura = Seat::keyed(ether.wire(2), 77, "Мура", 0x5eed);
    idle(&ether, &mut [&mut server, &mut mura], 60);
    assert_eq!(mura.status(), Status::Playing);
    let refused = |why| BTreeMap::from([(Rebuff::Refused(why), 1)]);
    let none = BTreeMap::new;
    assert_eq!(server.hosting().take_rebuffs(), none());

    for (uid, secret, why) in [
        (77, 0xbad, Refusal::Stranger),
        (77, 0x5eed, Refusal::Same),
        (66, 0, Refusal::Barred),
        (0, 0, Refusal::Gone),
    ] {
        let mut guest = Seat::keyed(ether.wire(3), uid, "Котик", secret);
        idle(&ether, &mut [&mut server, &mut mura, &mut guest], 60);
        let over = Status::Over(End::Refused(why));
        let counted = server.hosting().take_rebuffs();
        assert_eq!((guest.status(), counted), (over, refused(why)));
    }

    // Прежняя игра стучится дважды: ответ потерялся. Гость при этом один.
    let host = Ether::address(1);
    let mut wire = ether.wire(7);
    let mut knock = raw_knock(9, 0);
    knock[7..11].copy_from_slice(&(!BUILD).to_le_bytes());
    for _ in 0..2 {
        wire.send(host, &knock);
        idle(&ether, &mut [&mut server, &mut mura], 30);
        while wire.receive().is_some() {}
    }
    let counted = server.hosting().take_rebuffs();
    assert_eq!(counted, refused(Refusal::Build));

    let knock = |server: &mut Seat, wire: &mut Box<dyn Wire>, session| {
        wire.send(host, &raw_knock(session, 0));
        idle(&ether, &mut [server], 2);
        let answers = std::iter::from_fn(|| wire.receive()).map(|(_, answer)| answer);
        let pass = answers.filter(|answer| answer[2] == 6).last().unwrap();
        let pass = u64::from_le_bytes(pass[7..15].try_into().unwrap());
        wire.send(host, &raw_knock(session, pass));
        idle(&ether, &mut [server], 2);
    };
    // Этот дошёл до дверей и шлёт не то, что игра.
    knock(&mut server, &mut wire, 20);
    let mut junk = b"MG\x04".to_vec();
    junk.extend(20_u32.to_le_bytes());
    junk.extend([0, 0, 1 << 3, 0]);
    wire.send(host, &junk);
    idle(&ether, &mut [&mut server, &mut mura], 5);
    let counted = server.hosting().take_rebuffs();
    assert_eq!(counted, [(Rebuff::Garbled, 1)].into());

    // В дверях помещаются тридцать два гостя. Остальных не слышно, а эти молчат и пропадают.
    for session in 100..135 {
        knock(&mut server, &mut wire, session);
    }
    idle(&ether, &mut [&mut server, &mut mura], 400);
    let counted = server.hosting().take_rebuffs();
    let crowd = [(Rebuff::Crowd, 3), (Rebuff::Vanished, 32)];
    assert_eq!(counted, crowd.into());

    // Второе место занял Пушок, третьего нет. А кто вошёл и вышел, тот не в счёт.
    let mut pushok = Seat::guest(ether.wire(4), 78, "Пушок");
    idle(&ether, &mut [&mut server, &mut mura, &mut pushok], 60);
    let mut late = Seat::guest(ether.wire(5), 79, "Клёпа");
    idle(
        &ether,
        &mut [&mut server, &mut mura, &mut pushok, &mut late],
        60,
    );
    assert_eq!(pushok.status(), Status::Playing);
    let counted = server.hosting().take_rebuffs();
    assert_eq!(counted, refused(Refusal::Full));
    pushok.link.leave();
    drop(mura);
    idle(&ether, &mut [&mut server], 700);
    assert!(server.hosting().is_asleep());
    assert_eq!(server.hosting().take_rebuffs(), none());
}

#[test]
fn guests_who_come_together_share_one_snapshot_and_one_world() {
    let ether = Ether::new(HOME);
    let mut server = Seat::server(ether.wire(1), 40);
    let mut guests: Vec<Seat> = (2..=7)
        .map(|n| Seat::guest(ether.wire(n), n.into(), "Котик"))
        .collect();
    for _ in 0..400 {
        server.step(Input::default(), Vec::new());
        guests
            .iter_mut()
            .for_each(|guest| guest.step(Input::default(), Vec::new()));
        ether.tick();
    }
    for guest in &guests {
        assert_eq!(guest.status(), Status::Playing);
        assert!(agree(&server, guest) >= 2);
    }
    assert_eq!(server.hosting().repairs(), 0);
}

#[test]
fn every_world_learns_its_own_secret_of_the_same_cat() {
    let prints = [1, 2].map(|_| {
        let ether = Ether::new(HOME);
        let mut server = Seat::server(ether.wire(1), 8);
        let mut mura = Seat::keyed(ether.wire(2), 77, "Мура", 0x5eed);
        idle(&ether, &mut [&mut server, &mut mura], 300);
        assert_eq!(mura.status(), Status::Playing);
        server.hosting().take_locks().unwrap()
    });
    // Хозяин одного мира не откроет этим котика в другом.
    assert_ne!(prints[0].realm, prints[1].realm);
    assert_ne!(prints[0].prints[&77], prints[1].prints[&77]);
}

#[test]
fn a_known_number_without_its_secret_does_not_open_someone_elses_cat() {
    let ether = Ether::new(AWFUL);
    let mut server = Seat::server(ether.wire(1), 8);
    let mut mura = Seat::keyed(ether.wire(2), 77, "Мура", 0x5eed);
    idle(&ether, &mut [&mut server, &mut mura], 400);
    assert_eq!(mura.status(), Status::Playing);
    let locks = server
        .hosting()
        .take_locks()
        .expect("первый вход ставит замок");
    assert_eq!(locks.prints.len(), 1);
    assert_ne!(
        locks.prints[&77], 0x5eed,
        "в замке отпечаток, а не сама тайна"
    );
    assert!(server.hosting().take_locks().is_none());

    // Номер Муры видят все. С ним, но без её тайны, не пускают, и Мура играет дальше.
    let stranger = Status::Over(End::Refused(Refusal::Stranger));
    for secret in [0, 0xbad] {
        let mut thief = Seat::keyed(ether.wire(3), 77, "Мура", secret);
        idle(&ether, &mut [&mut server, &mut mura, &mut thief], 300);
        assert_eq!(thief.status(), stranger);
        assert_eq!(mura.status(), Status::Playing);
    }
    // Мура вышла и вернулась со своей тайной — это её котик. После перезапуска сервера замки из файла те же.
    mura.link.leave();
    idle(&ether, &mut [&mut server], 60);
    let ether = Ether::new(AWFUL);
    let mut again = Seat::server(ether.wire(1), 8);
    again.hosting().set_locks(locks);
    let mut thief = Seat::keyed(ether.wire(3), 77, "Мура", 0xbad);
    let mut mura = Seat::keyed(ether.wire(2), 77, "Мура", 0x5eed);
    idle(&ether, &mut [&mut again, &mut thief, &mut mura], 400);
    assert_eq!(thief.status(), stranger);
    assert_eq!(mura.status(), Status::Playing);
    // Профиль без тайны открывает только котика без замка.
    let mut pushok = Seat::guest(ether.wire(4), 78, "Пушок");
    idle(&ether, &mut [&mut again, &mut mura, &mut pushok], 400);
    assert_eq!(pushok.status(), Status::Playing);
    assert!(again.hosting().take_locks().is_none());
}

/// Сервер узнаёт, не прилетел ли гость от соседей, и хоть бы искал он девять секунд — остальные играют, а гость ждёт в
/// дверях. О чужом с номером Муры сервер и узнавать не станет.
#[test]
fn a_guest_waits_in_the_doorway_while_the_server_looks_for_the_flight() {
    let ether = Ether::new(HOME);
    let mut server = Seat::server(ether.wire(1), 8);
    let mut mura = Seat::keyed(ether.wire(2), 77, "Мура", 0x5eed);
    idle(&ether, &mut [&mut server, &mut mura], 300);
    server.hosting().hold_door();
    let mut pushok = Seat::keyed(ether.wire(3), 78, "Пушок", 0xcafe);
    let mut thief = Seat::keyed(ether.wire(4), 77, "Мура", 0xbad);
    let mut shy = Seat::keyed(ether.wire(5), 79, "Клёпа", 0xbeef);
    let turns = mura.turns;
    let everyone = &mut [&mut server, &mut mura, &mut pushok, &mut thief, &mut shy];
    idle(&ether, everyone, 9 * 60);
    assert!(mura.turns > turns + 500);
    assert!(pushok.world.is_none() && pushok.status() != Status::Playing);
    let stranger = Status::Over(End::Refused(Refusal::Stranger));
    assert_eq!(thief.status(), stranger);
    assert!(server.hosting().guests().eq(["Мура"]));
    // Клёпа ждать не стала. Когда о ней всё узнают, впускать уже некого.
    shy.link.leave();
    idle(&ether, &mut [&mut server, &mut mura, &mut pushok], 5);
    let callers = server.hosting().take_callers();
    let mut uids: Vec<i64> = callers.iter().map(Caller::uid).collect();
    uids.sort();
    assert_eq!(uids, [78, 79]);
    for caller in callers {
        let arrival = Arrival {
            from: WorldId::named("murgrad").unwrap(),
            name: "Мурград".into(),
            is_paid: true,
        };
        server.hosting().let_in(caller, Some(arrival));
    }
    idle(&ether, &mut [&mut server, &mut mura, &mut pushok], 200);
    assert_eq!(pushok.status(), Status::Playing);
    assert_eq!(server.world().players(), 2);
    let (_, news) = server.world().chronicle.pages("", true).next().unwrap();
    assert_eq!(news, ["Рейс из мира «Мурград»: Пушок"]);
}
