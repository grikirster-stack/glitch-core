//! Два клиента на одном проводе: один открыл мир, другой пришёл в гости.
mod greet;
pub(in crate::scene) mod hop;
mod monkey;
mod moving;
mod stumble;
mod universe;
mod visit;
mod welcome;
mod word;

use super::*;
use crate::{
    pad::{Key, Round},
    Action, App, Button, Device, SECOND,
};
use mur_glitch_core::{
    art::SIZE,
    canvas::{Draw, Rect},
    catalog::{Item, Machine, Rgba, Tile},
    dna::PALETTE,
    godot::Variant,
    inventory::Stack,
    terrain::Biome,
    world::Slot,
    worldgen::Cell,
};
use mur_glitch_net::{
    ether::{Air, Ether},
    spell, PORT,
};
use std::{fs, path::PathBuf};

pub(in crate::scene) struct Player {
    pub app: App,
    folder: PathBuf,
}

impl Drop for Player {
    fn drop(&mut self) {
        let _ = fs::remove_dir_all(&self.folder);
    }
}

impl Player {
    fn new(name: &str, nick: &str) -> Self {
        let folder = std::env::temp_dir().join(format!("mur-party-{}-{name}", std::process::id()));
        let _ = fs::remove_dir_all(&folder);
        let mut app = App::game(&folder).unwrap().at_menu();
        app.profile.nick = Some(nick.into());
        Self { app, folder }
    }

    pub fn scene(&mut self) -> &mut Scene {
        self.app.scene.as_mut().expect("мир открыт")
    }

    fn party(&mut self) -> &mut Party {
        self.scene().party.as_mut().expect("друзья рядом")
    }

    fn friends(&mut self) -> Vec<String> {
        self.scene().friend_nicks().map(Into::into).collect()
    }

    fn x(&mut self) -> f64 {
        self.scene().world.hero.position.x()
    }

    fn hold(&mut self, action: Action, down: bool) {
        self.app.key(action, down);
    }

    pub fn press(&mut self, action: Action) {
        self.hold(action, true);
        self.hold(action, false);
    }

    /// Открыть мир с ровной площадкой в небе и что-то на ней поставить.
    fn open_yard(&mut self, furnish: impl FnOnce(&mut GameWorld)) {
        self.app.page = Some(crate::Page::new(31337, Biome::Meadow));
        self.app.enter(None);
        let world = &mut self.scene().world;
        for x in 60..140 {
            for y in 0..14 {
                world.set_tile(x, y, Tile::AIR.0);
            }
            world.set_tile(x, 14, Tile::STEEL.0);
        }
        world.spawn = mur_glitch_core::body::center((100, 13)).offset(0., -3.);
        world.hero.position = world.spawn;
        furnish(world);
    }

    /// Нажать или отпустить кнопку мыши над этой клеткой.
    fn paw(&mut self, button: i32, cell: Cell, down: bool) {
        let (left, top) = self.scene().corner();
        let middle = |cell: i32| cell * SIZE + SIZE / 2;
        let (x, y) = (middle(cell.x) - left, middle(cell.y) - top);
        self.app.pointer(button, x, y, down);
    }

    fn tile(&mut self, Cell { x, y }: Cell) -> Tile {
        Tile(self.scene().world.cells.tile(x, y))
    }
}

pub(in crate::scene) struct Duo {
    ether: Ether,
    pub host: Player,
    pub guest: Player,
}

impl Duo {
    /// Мура открыла мир на ровной площадке в небе, Пушок в него пришёл.
    pub fn new(name: &str) -> Self {
        Self::in_yard(name, |_| ())
    }

    /// То же, но до его прихода на площадке что-то поставили.
    fn in_yard(name: &str, furnish: impl FnOnce(&mut GameWorld)) -> Self {
        Self::with(name, |host| host.open_yard(furnish))
    }

    /// То же, а живут они далеко: ответ идёт треть секунды.
    fn far(name: &str) -> Self {
        Self::far_yard(name, |_| ())
    }

    fn far_yard(name: &str, furnish: impl FnOnce(&mut GameWorld)) -> Self {
        let tunnel = Air {
            delay: 10,
            jitter: 1,
            loss: 1,
        };
        let mut duo = Self::over(name, tunnel, |host, _| host.open_yard(furnish));
        duo.live(120);
        duo
    }

    /// То же, а мир такой, какой открыла `open`.
    pub fn with(name: &str, open: impl FnOnce(&mut Player)) -> Self {
        Self::with_guest(name, |host, _guest| open(host))
    }

    pub(super) fn with_guest(name: &str, open: impl FnOnce(&mut Player, &mut Player)) -> Self {
        let home = Air {
            delay: 1,
            jitter: 1,
            loss: 2,
        };
        Self::over(name, home, open)
    }

    /// То же, а связь между ними такая.
    fn over(name: &str, air: Air, open: impl FnOnce(&mut Player, &mut Player)) -> Self {
        let ether = Ether::new(air);
        let mut host = Player::new(&format!("{name}-host"), "Мура");
        let mut guest = Player::new(&format!("{name}-guest"), "Пушок");
        open(&mut host, &mut guest);
        host.scene().invite(ether.wire(1), PORT);
        let mut duo = Self { ether, host, guest };
        duo.guest
            .app
            .knock_over(duo.ether.wire(2), Ether::address(1));
        duo.live(60);
        duo
    }

    pub fn live(&mut self, steps: u32) {
        for _ in 0..steps {
            for player in [&mut self.host, &mut self.guest] {
                player.app.advance(17);
            }
            self.ether.tick();
        }
    }

    fn repairs(&mut self) -> u32 {
        match &self.host.party().link {
            Link::Host(host) => host.repairs(),
            Link::Visit(_) => panic!("мир открывала Мура"),
        }
    }
}

/// Мир на сервере: хозяина в нём нет, Мура и Пушок пришли в гости.
pub(in crate::scene) struct Served {
    ether: Ether,
    world: GameWorld,
    pub host: Host,
    pub cats: Vec<Player>,
}

impl Served {
    pub fn new(name: &str) -> Self {
        use mur_glitch_core::{chat::Mode, skills::Skills, world::Purse};
        let warden = mur_glitch_core::world::Player {
            hotbar: 10,
            skills: Skills(0),
            auto_step: false,
        };
        let mut world = GameWorld::new(31337, Biome::Meadow, warden);
        world.take_purse(Purse::default(), 7);
        world.open_to_guests(Mode::Text);
        Self::in_world(name, world, &["Мура", "Пушок"], |_| ())
    }

    /// То же, а мир такой, и котиков перед дорогой собрали: `pack` кладёт им в профиль, что с собой.
    fn in_world(name: &str, world: GameWorld, nicks: &[&str], pack: impl Fn(&mut Player)) -> Self {
        let ether = Ether::new(Air {
            delay: 1,
            jitter: 1,
            loss: 2,
        });
        let mut host = Host::serve(ether.wire(1), "Мурград", 8);
        host.describe(&world);
        let mut served = Self {
            ether,
            world,
            host,
            cats: Vec::new(),
        };
        for (wire, nick) in (2..).zip(nicks) {
            let mut cat = Player::new(&format!("{name}-{wire}"), nick);
            pack(&mut cat);
            cat.app
                .knock_over(served.ether.wire(wire), Ether::address(1));
            served.cats.push(cat);
            served.live(90);
        }
        served
    }

    /// Сервер играет ходы, как `mur-server`, а котики — свои шаги.
    pub fn live(&mut self, steps: u32) {
        for _ in 0..steps {
            self.host.step(Input::default(), Vec::new(), 0);
            while let Some(Next::Turn(turn)) = self.host.due() {
                self.world.take_turn(&turn);
                self.world.share_turn();
                self.host.played(&mut self.world);
            }
            for cat in &mut self.cats {
                cat.app.advance(17);
            }
            self.ether.tick();
        }
    }
}

pub(in crate::scene) fn said(player: &mut Player, words: &str) -> bool {
    let notes = player.scene().notes.notes();
    notes.iter().any(|note| note.text.contains(words))
}

#[test]
fn friends_meet_walk_and_part() {
    let mut duo = Duo::new("meet");
    assert_eq!(duo.host.friends(), ["Пушок"]);
    assert_eq!(duo.guest.friends(), ["Мура"]);
    assert!(said(&mut duo.host, "Пушок теперь играет с тобой"));
    // В следующий раз адрес Муры набирать не придётся.
    let address = spell(Ether::address(1));
    assert_eq!(duo.guest.app.profile.recent_ips, [address]);

    // Пушок пошёл: у себя сразу, у Муры — когда придёт ход.
    let (start, seen) = (duo.guest.x(), duo.host.party().friends[0].hero.position.x());
    assert_eq!(start, seen);
    duo.guest.hold(Action::Right, true);
    duo.live(1);
    assert!(duo.guest.x() > start);
    assert_eq!(duo.host.party().friends[0].hero.position.x(), start);
    duo.live(40);
    duo.guest.hold(Action::Right, false);
    duo.live(60);
    let (end, seen) = (duo.guest.x(), duo.host.party().friends[0].hero.position.x());
    assert!(end > start + 60. && end == seen);

    // Мир не ждёт, пока играют друзья: ни на паузе, ни за чужим окном.
    duo.host.scene().open_pause();
    duo.host.app.lost_focus().unwrap();
    assert!(duo.host.app.has_friends() && duo.guest.app.has_friends());
    let time = duo.guest.scene().world.clock.seconds;
    duo.live(30);
    assert!(duo.guest.scene().world.clock.seconds > time + 0.4);
    duo.host.scene().resume();

    // Гость ушёл сам. Его мира на диске нет, а котик ждёт у Муры.
    duo.guest.app.leave();
    duo.live(5);
    assert!(duo.guest.app.scene.is_none() && duo.guest.app.in_menu());
    assert!(duo.host.friends().is_empty());
    assert!(said(&mut duo.host, "Пушок выходит из игры"));
    duo.guest.app.find_worlds();
    assert!(duo.guest.app.own.is_empty());
    assert_eq!(duo.host.scene().world.players(), 1);
}

/// «Запись прогона» у каждого своя: чей это мир, в ней сказано, а как зовут друга — нет.
#[test]
fn everyone_keeps_a_record_without_the_nick_of_a_friend() {
    let read = |player: &Player| {
        let folder = fs::read_dir(player.folder.join("playtest")).expect("записи есть");
        let files = folder.map(|file| file.unwrap().path());
        // Рядом с записью лежит и карта пути.
        let is_page = |file: &std::path::PathBuf| file.extension().is_some_and(|kind| kind == "md");
        let files: Vec<_> = files.filter(is_page).collect();
        assert_eq!(files.len(), 1, "{files:?}");
        let page = fs::read_to_string(&files[0]).unwrap();
        for nick in ["Мура", "Пушок"] {
            let words: Vec<_> = page.split(|c: char| !c.is_alphabetic()).collect();
            assert!(!words.contains(&nick), "{nick}: {page}");
        }
        page
    };
    let mut duo = Duo::with_guest("record", |host, guest| {
        for player in [&mut *host, guest] {
            player.app.profile.playtest = true;
        }
        host.app.page = Some(crate::Page::new(31337, Biome::Meadow));
        host.app.enter(None);
    });
    duo.live(90);
    assert!(read(&duo.host).contains("; сеть: открыт друзьям\n"));
    assert!(read(&duo.guest).contains("; сеть: игра друга\n"));

    // Мир идёт и за свёрнутым окном. Что игрок вернулся, скажет только его нажатие.
    duo.host.app.lost_focus().unwrap();
    duo.live(120);
    let back = "окно игры снова перед глазами";
    assert!(!read(&duo.host).contains(back));
    duo.host.press(Action::Jump);
    duo.live(90);
    assert!(read(&duo.host).contains(back));

    duo.guest.app.leave();
    assert!(read(&duo.guest).contains(" | вышел из мира |\n"));

    let mut served = Served::new("record");
    served.cats[0].app.profile.playtest = true;
    served.live(90);
    assert!(read(&served.cats[0]).contains("; сеть: сервер\n"));
}

/// Настройки из профиля чужой мир не меняют: иначе через десять секунд он разошёлся бы с сервером и приехал заново.
#[test]
fn a_world_from_the_server_does_not_come_twice() {
    let mut served = Served::new("once");
    served.live(700);
    assert_eq!(served.host.repairs(), 0);
    let tires = [0, 1].map(|who| served.cats[who].scene().world.tires);
    assert_eq!(tires, [served.world.tires; 2]);
}

#[test]
fn a_guest_uses_his_bag_and_everyone_keeps_the_same_world() {
    let mut duo = Duo::new("bag");
    duo.guest.scene().open_window(None);
    duo.live(20);
    let kit = duo.guest.scene().world.bag.slots[0];
    assert_ne!(kit, Stack::EMPTY);
    duo.guest
        .scene()
        .ask(Command::ThrowFrom(Slot::Bag(0), 1000));
    // Мир ещё не знает.
    assert_eq!(duo.guest.scene().world.bag.slots[0], kit);
    duo.live(20);
    assert_eq!(duo.guest.scene().world.bag.slots[0], Stack::EMPTY);
    duo.guest.scene().close_window();

    // Выбор вещи виден сразу, а у мира он позже.
    duo.guest.app.select(3);
    duo.live(1);
    assert_eq!(duo.guest.scene().world.bag.selected, 3);
    duo.live(20);
    let guest = duo.guest.scene();
    guest.recall();
    assert_eq!(guest.world.bag.selected, 3);

    // Мура записывает мир посреди игры, а Пушок копает и прыгает.
    for round in 0..14 {
        duo.guest.hold(Action::Left, round % 3 == 0);
        duo.guest.hold(Action::Jump, round % 2 == 0);
        duo.host.hold(Action::Right, round % 2 == 1);
        duo.guest.app.pointer(0, 330, 200 + round, true);
        duo.live(50);
        if round == 7 {
            duo.host.app.quick_save();
        }
        duo.guest.app.pointer(0, 330, 200, false);
    }
    assert_eq!(duo.repairs(), 0, "миры разошлись");
    let file = duo.host.app.file.clone();
    let player = crate::worlds::player(&duo.host.app.profile, crate::Device::Keys);
    let saved = crate::worlds::open(&file, player).unwrap();
    // И его котик лежит в файле, хотя сам он ещё играет.
    assert!(saved.save().get("players").is_some());
}

/// Мир далеко, а лапы работают сразу: блок встаёт и ломается, не дожидаясь ответа, и звенит один раз.
#[test]
fn paws_do_not_wait_for_a_far_world() {
    use mur_glitch_core::sound::Sound;
    let mut duo = Duo::far("far-paws");
    let heard = duo.guest.app.voice.overhear();
    let times = |cues: Vec<mur_glitch_core::sound::Cue>, sound| {
        cues.iter().filter(|cue| cue.sound == sound).count()
    };
    let bag = &duo.guest.scene().world.bag;
    let slot = bag.slots.iter().position(|stack| stack.item == Item::STONE);
    let slot = slot.expect("камень в стартовом рюкзаке");
    let stones = bag.slots[slot].count;
    duo.guest.app.select(slot);
    duo.live(60);
    heard();

    let cell = Cell { x: 102, y: 13 };
    duo.guest.paw(SECOND, cell, true);
    duo.live(1);
    duo.guest.paw(SECOND, cell, false);
    assert_eq!(duo.guest.tile(cell), Tile::STONE, "блок встал сразу");
    assert_eq!(duo.guest.scene().world.bag.slots[slot].count, stones - 1);
    assert_eq!(times(heard(), Sound::Place), 1);
    assert_eq!(duo.host.tile(cell), Tile::AIR, "у Муры его ещё нет");
    for _ in 0..60 {
        duo.live(1);
        // Ни на шаг блок не пропадает и не двоится.
        assert_eq!(duo.guest.tile(cell), Tile::STONE);
        assert_eq!(duo.guest.scene().world.bag.slots[slot].count, stones - 1);
    }
    assert_eq!(duo.host.tile(cell), Tile::STONE);
    assert_eq!(times(heard(), Sound::Place), 0, "второй раз он не звенит");

    duo.guest.paw(0, cell, true);
    let mut steps = 0;
    while duo.guest.tile(cell) == Tile::STONE {
        duo.live(1);
        steps += 1;
        assert!(steps < 200, "камень не поддался");
    }
    duo.guest.paw(0, cell, false);
    assert_eq!(duo.host.tile(cell), Tile::STONE, "у Муры он ещё цел");
    assert_eq!(times(heard(), Sound::Break), 1);
    duo.live(60);
    assert_eq!(duo.host.tile(cell), Tile::AIR);
    assert_eq!(times(heard(), Sound::Break), 0);
    assert_eq!(duo.repairs(), 0, "миры разошлись");
}

/// Сундук далеко. Пока он в пути, окно так и говорит, а не просит к нему подойти.
#[test]
fn a_chest_on_its_way_is_not_a_closed_chest() {
    let cell = Cell { x: 101, y: 13 };
    let mut duo = Duo::far_yard("far-chest", |world| {
        world.build(Machine::Chest, cell).unwrap();
    });
    duo.guest.scene().open_window(Some(cell));
    duo.live(1);
    assert!(duo.guest.scene().window.waits && duo.guest.scene().world.opened().is_none());
    duo.live(60);
    assert!(!duo.guest.scene().window.waits && duo.guest.scene().world.opened().is_some());
    duo.guest.scene().close_window();
    duo.live(60);
    // Сундука там нет, и ждать больше нечего.
    duo.guest.scene().open_window(Some(Cell { x: 70, y: 3 }));
    duo.live(60);
    assert!(!duo.guest.scene().window.waits && duo.guest.scene().world.opened().is_none());
}

/// Клетку успела занять Мура: показанный блок уступает настоящему, и миры не расходятся.
#[test]
fn a_block_that_did_not_fit_gives_way() {
    let mut duo = Duo::far("far-row");
    let slots = |player: &mut Player, item| {
        let slots = &player.scene().world.bag.slots;
        slots.iter().position(|stack| stack.item == item).unwrap()
    };
    let (stone, clay) = (Item::STONE, Item::CLAY);
    let slot = slots(&mut duo.host, stone);
    duo.host.app.select(slot);
    let slot = slots(&mut duo.guest, clay);
    duo.guest.app.select(slot);
    duo.live(60);
    let cell = Cell { x: 102, y: 13 };
    duo.host.paw(SECOND, cell, true);
    duo.guest.paw(SECOND, cell, true);
    duo.live(1);
    duo.host.paw(SECOND, cell, false);
    duo.guest.paw(SECOND, cell, false);
    assert_eq!(duo.host.tile(cell), Tile::STONE);
    assert_ne!(duo.guest.tile(cell), Tile::STONE);
    duo.live(200);
    assert_eq!(duo.guest.tile(cell), Tile::STONE);
    assert_eq!(duo.repairs(), 0, "миры разошлись");
}

#[test]
fn a_stack_under_the_cursor_of_a_guest_is_not_lost() {
    let mut duo = Duo::new("cursor");
    duo.guest.scene().open_window(None);
    let slot = Slot::Bag(0);
    duo.guest.scene().ask(Command::Click {
        slot,
        second: false,
    });
    duo.live(20);
    let held = duo.guest.scene().world.hand;
    assert!(held.count > 1);
    // Мура вышла, пока Пушок держал стопку: больше этот мир никто не запишет.
    let me = duo.guest.scene().world.guest();
    duo.host.app.leave();
    let player = crate::worlds::player(&duo.host.app.profile, crate::Device::Keys);
    let mut saved = crate::worlds::open(&duo.host.app.file, player).unwrap();
    let seat = saved.join(me);
    saved.pass_turn(seat);
    assert_eq!(saved.bag.count_of(held.item), held.count);
}

#[test]
fn a_guest_mends_a_dented_chest_and_does_not_open_it() {
    let cell = Cell { x: 102, y: 13 };
    let mut duo = Duo::in_yard("mend", |world| {
        world.build(Machine::Chest, cell).unwrap();
        let i = world.building_at(cell).unwrap();
        (world.buildings[i].broken, world.buildings[i].hp) = (true, 60.);
    });
    // В лапе у Пушка уголь. Щёлкнул по облачку — камень ляжет в неё, когда ход вернётся от Муры, и до
    // тех пор E ещё не нажата.
    duo.guest.app.select(1);
    duo.live(20);
    let scene = duo.guest.scene();
    assert_eq!(scene.world.bag.selected_stack().item, Item::COAL);
    let stones = scene.world.bag.count_of(Item::STONE);
    let (left, top) = scene.corner();
    let [u, v] = [cell.x * SIZE + 8 - left, cell.y * SIZE - 13 - top];
    duo.guest.app.pointer(SECOND, u, v, true);
    duo.live(60);
    duo.guest.app.pointer(SECOND, u, v, false);
    duo.live(20);
    for player in [&mut duo.host, &mut duo.guest] {
        let scene = player.scene();
        let i = scene.world.building_at(cell).unwrap();
        assert_eq!(scene.world.buildings[i].hp, 100.);
        assert!(!scene.has_window());
    }
    let bag = &duo.guest.scene().world.bag;
    assert_eq!(bag.selected_stack().item, Item::STONE);
    assert_eq!(bag.count_of(Item::STONE), stones - 2);
    assert_eq!(duo.repairs(), 0, "миры разошлись");
}

#[test]
fn a_guest_never_merges_another_windows_dawn_into_the_shared_snapshot() {
    let mut duo = Duo::new("wallet-dawn");
    let guest = &mut duo.guest;
    let own = guest.app.worlds.clone();
    fs::create_dir_all(&own).unwrap();
    let purse = &mut guest.scene().map_to_save().purse;
    purse.fish = Some(purse.fish.unwrap() + 3);
    purse.paid.insert("dawn_22_0".into(), 2);
    let before = purse.clone();
    let other = "3\ndawn_11_0 2\n";
    fs::write(own.join("purse.txt"), other).unwrap();
    guest.app.keep_purse();
    assert!(guest.app.purse_pending);
    assert!(guest.app.store().is_err());
    assert_eq!(guest.scene().map_to_save().purse, before);
    assert_eq!(fs::read_to_string(own.join("purse.txt")).unwrap(), other);
}

#[test]
fn a_closed_host_never_retries_the_wallet_every_frame() {
    let mut duo = Duo::new("wallet-busy");
    let guest = &mut duo.guest;
    guest.scene().map_to_save().purse.fish = Some(46);
    let own = guest.app.worlds.clone();
    fs::create_dir_all(&own).unwrap();
    let busy = fs::File::create(own.join("purse.lock")).unwrap();
    busy.try_lock().unwrap();
    guest.party().over = Some(End::Closed);
    guest.app.advance(0);
    assert!(guest.scene().waiting_for_purse() && guest.app.purse_pending);
    drop(busy);
    guest.press(Action::Close);
    for _ in 0..10 {
        guest.app.advance(17);
    }
    assert!(guest.scene().waiting_for_purse());
    assert_ne!(
        crate::worlds::purse(&own, &guest.app.profile).fish,
        Some(46)
    );
    let (x, y) = guest.scene().pause_button("Повторить запись");
    guest.app.pointer(0, x, y, true);
    guest.app.pointer(0, x, y, false);
    assert!(guest.app.in_menu() && !guest.app.purse_pending);
    assert_eq!(
        crate::worlds::purse(&own, &guest.app.profile).fish,
        Some(46)
    );
}

#[test]
fn a_guest_can_decline_a_failed_wallet_write_only_after_releasing_the_first_press() {
    let mut duo = Duo::new("wallet-choice");
    let guest = &mut duo.guest;
    guest.scene().map_to_save().purse.fish = Some(47);
    let own = guest.app.worlds.clone();
    fs::create_dir_all(&own).unwrap();
    let busy = fs::File::create(own.join("purse.lock")).unwrap();
    busy.try_lock().unwrap();
    guest.scene().open_pause();
    let (x, y) = guest.scene().pause_button("В меню");
    guest.app.pointer(0, x, y, true);
    assert!(guest.scene().waiting_for_purse());
    let (a, b) = guest.scene().pause_button("Выйти без записи");
    guest.app.pointer(1, a, b, true);
    guest.app.pointer(1, a, b, false);
    assert!(guest.scene().waiting_for_purse());
    guest.app.pointer(0, x, y, false);
    guest.app.pointer(0, a, b, true);
    guest.app.pointer(0, a, b, false);
    assert!(guest.app.in_menu() && !guest.app.purse_pending);
    drop(busy);
    assert_ne!(
        crate::worlds::purse(&own, &guest.app.profile).fish,
        Some(47)
    );
}

#[test]
fn a_guest_returns_after_a_break_and_learns_that_the_host_left() {
    let mut duo = Duo::new("break");
    duo.ether.cut(2, true);
    duo.live(80);
    let words = duo.guest.scene().waiting_words();
    assert!(words.is_some_and(|words| words.starts_with("Хозяин мира пропал")));
    let mut pixels = vec![0; 640 * 360];
    duo.guest.app.render(&mut pixels);
    duo.live(620);
    assert!(duo.host.friends().is_empty());
    duo.ether.cut(2, false);
    duo.live(420);
    assert_eq!(duo.host.friends(), ["Пушок"]);
    assert_eq!(duo.guest.friends(), ["Мура"]);
    assert_eq!(duo.guest.scene().waiting_words(), None);

    // Мура закрыла мир, и дальше он снова её одной.
    duo.host.scene().part();
    duo.live(5);
    assert!(!duo.host.app.has_friends() && !duo.host.scene().world.is_open_to_friends());
    assert!(duo.guest.app.scene.is_none() && duo.guest.app.in_menu());
    duo.guest.app.render(&mut pixels);
    let before = duo.host.scene().world.clock.seconds;
    duo.host.scene().open_pause();
    duo.live(10);
    assert_eq!(duo.host.scene().world.clock.seconds, before);
}

#[test]
fn a_roll_call_is_answered_from_any_device() {
    let mut duo = Duo::new("call");
    let lamp = |player: &mut Player| player.party().friends[0].gear.lamp;
    let mut pixels = vec![0; 640 * 360];
    duo.guest.press(Action::RollCall);
    duo.live(24);
    assert!(said(&mut duo.host, "Пушок: перекличка! G - ответить"));
    assert_eq!(
        (lamp(&mut duo.host), lamp(&mut duo.guest)),
        (Some(true), Some(false))
    );
    assert!(duo.host.scene().is_called() && !duo.guest.scene().is_called());
    duo.host.app.render(&mut pixels);

    // На телефоне вместо плашки кнопка, и она зовёт отозваться.
    let host = duo.host.scene();
    assert!(host.team_area().is_some());
    host.play_with(Device::Touch);
    assert!(host.team_area().is_none() && host.has_key(Key::Call));
    let Round { x, y, .. } = host.pad.key(Key::Call);
    host.play_with(Device::Gamepad);
    // На геймпаде отзывается Back: он ведёт по карточке, пока никто не зовёт.
    duo.host.app.push(Button::Back);
    duo.live(24);
    assert!(!duo.host.scene().is_called());
    assert_eq!(lamp(&mut duo.guest), Some(true));

    // Мура ещё не звала, и палец на той же кнопке зовёт сам.
    duo.live(6 * 60);
    let host = duo.host.scene();
    host.play_with(Device::Touch);
    host.put_finger(0, (x, y));
    host.lift_finger(0);
    duo.live(24);
    assert!(said(&mut duo.guest, "Мура: перекличка!"));
    duo.guest.app.render(&mut pixels);

    // Один в мире — и звать некого.
    duo.guest.app.leave();
    duo.live(5);
    assert!(!duo.host.scene().has_key(Key::Call) && duo.host.scene().team_area().is_none());
}

/// Могилку друга читают, а унести не предлагают: переносит её только он.
#[test]
fn a_grave_of_a_friend_is_read_and_left_where_it_is() {
    let mut duo = Duo::in_yard("grave", |world| world.bury());
    let plate = |player: &mut Player| {
        player
            .scene()
            .plate_words()
            .map(|(lines, _)| lines.join(" "))
    };
    let grave = "Могилка Мура. E - прочитать";
    let own = format!("{grave}, X - перенести");
    assert_eq!(plate(&mut duo.host), Some(own));
    assert_eq!(plate(&mut duo.guest).as_deref(), Some(grave));
    for (player, can) in [(&mut duo.host, true), (&mut duo.guest, false)] {
        player.scene().play_with(Device::Touch);
        assert_eq!(player.scene().has_key(Key::Take), can);
    }
}

#[test]
fn a_friend_is_drawn_with_his_nick_and_a_beacon() {
    let mut duo = Duo::new("draw");
    let paint = |player: &mut Player| {
        player.scene().settle();
        let mut pixels = vec![0; 640 * 360];
        player.app.render(&mut pixels);
        pixels
    };
    let with = paint(&mut duo.host);
    let beacons = duo.host.scene().beacons();
    assert_eq!(beacons.len(), 1);
    duo.host.party().friends.clear();
    let without = paint(&mut duo.host);
    assert!(with != without);

    // Луч, которым он копает, видно и отсюда: полоса раскопанного в мире одна.
    let digs = |player: &mut Player| {
        player.scene().settle();
        let list = &player.scene().sketch.list;
        let gold = Rgba::rgb(1.0, 0.78, 0.28);
        let bar = |draw: &&Draw| matches!(draw, Draw::Rect(Rect { h, .. }, color) if *h == 2.5 && *color == gold);
        list.iter().filter(bar).count()
    };
    duo.live(1);
    assert_eq!(digs(&mut duo.host), 0);
    duo.guest.app.pointer(0, 330, 200, true);
    duo.live(24);
    assert_eq!((digs(&mut duo.host), digs(&mut duo.guest)), (1, 1));
}

/// Вышить котику всю грудку одной ниткой. Номер цвета — как в профиле, шестнадцатеричной цифрой.
fn sew(player: &mut Player, thread: &str) {
    let app = &mut player.app;
    crate::worlds::set(
        &app.worlds,
        "atelier",
        "chest",
        thread.repeat(56).as_str().into(),
    )
    .unwrap();
    let nick = app.profile.nick.take();
    app.profile = crate::worlds::profile(&app.worlds, None);
    app.profile.nick = nick;
}

/// Видны ли на экране красные нитки Муры и синие Пушка.
fn stitches(player: &mut Player) -> [bool; 2] {
    let scene = player.scene();
    scene.settle();
    [4, 11].map(|thread| {
        let is_it = |draw: &Draw| matches!(draw, Draw::Rect(_, ink) if *ink == PALETTE[thread]);
        scene.sketch.list.iter().any(is_it)
    })
}

/// Мура и Пушок с рисунками из Ателье.
fn dressed(name: &str, open: impl FnOnce(&mut Player, &mut Player)) -> Duo {
    Duo::with_guest(name, |host, guest| {
        sew(host, "4");
        sew(guest, "b");
        open(host, guest);
        host.app.page = Some(crate::Page::new(31337, Biome::Meadow));
        host.app.enter(None);
    })
}

#[test]
fn friends_see_what_a_kitty_has_sewn() {
    let mut duo = dressed("sewn", |_, guest| {
        guest.app.profile.crew_patch = Some([8; 56]);
    });
    assert_eq!(stitches(&mut duo.host), [true; 2]);
    assert_eq!(stitches(&mut duo.guest), [true; 2]);
    // И на фартуках работников друга — его рисунок, а не свой.
    let uid = duo.guest.app.profile.uid;
    let cloth = duo
        .host
        .scene()
        .uniform(Some(uid))
        .map(|cloth| *cloth.cells);
    assert_eq!(cloth, Some([8; 56]));
    assert!(duo.host.scene().uniform(Some(0)).is_none());

    // Чужие рисунки можно скрыть у себя: свой остаётся, а друг видит всё как видел.
    let hide = |player: &mut Player, on: bool| {
        assert!(player
            .app
            .set_setting("access", "patterns", Variant::Bool(!on)));
    };
    hide(&mut duo.guest, true);
    assert_eq!(stitches(&mut duo.guest), [false, true]);
    assert_eq!(stitches(&mut duo.host), [true; 2]);
    hide(&mut duo.guest, false);
    assert_eq!(stitches(&mut duo.guest), [true; 2]);
    // Друзья ушли — своя вышивка на месте.
    duo.host.scene().part();
    assert_eq!(stitches(&mut duo.host), [true, false]);
}

#[test]
fn a_host_may_open_a_world_without_drawings() {
    let mut duo = dressed("unsewn", |host, _| host.app.profile.drawings = false);
    let words = "В этой игре рисунки на котиках выключены";
    assert!(said(&mut duo.guest, words));
    for player in [&mut duo.host, &mut duo.guest] {
        assert_eq!(stitches(player), [false; 2]);
    }
}

#[test]
fn a_guest_can_retry_the_chapter_result_after_the_host_leaves() {
    use mur_glitch_core::campaign::{Chapter, Station};

    let chapter = Chapter::Postcard;
    let mut duo = Duo::with("result-busy", |host| host.app.begin_flight(chapter));
    let own = duo.guest.app.worlds.clone();
    let blocked = own.join("settings.tmp");
    fs::create_dir_all(&blocked).unwrap();
    // У обоих осталось последнее дело. Победу и награду даёт сам мир.
    for player in [&mut duo.host, &mut duo.guest] {
        let mission = player.scene().world.mission.as_mut().unwrap();
        mission.stage = chapter.book().episodes.len() - 1;
        mission.found = vec![Station::Scope];
    }
    duo.live(60);
    assert!(duo.guest.app.pending_pass);
    let reward = duo.guest.scene().world.purse.fish;
    assert!(reward > crate::worlds::purse(&own, &duo.guest.app.profile).fish);
    duo.host.scene().part();
    duo.live(10);
    let guest = &mut duo.guest;
    assert_eq!(guest.scene().farewell(), Some(End::Closed));
    fs::remove_dir(&blocked).unwrap();
    for _ in 0..5 {
        guest.app.advance(17);
    }
    assert!(guest.app.pending_pass && guest.scene().is_paused());
    assert!(!crate::worlds::profile(&own, None).has_passed(chapter));
    let (x, y) = guest.scene().pause_button("Повторить запись");
    guest.app.pointer(0, x, y, true);
    guest.app.pointer(0, x, y, false);
    assert!(guest.app.in_menu() && !guest.app.pending_pass);
    let profile = crate::worlds::profile(&own, None);
    assert!(profile.has_passed(chapter));
    assert_eq!(crate::worlds::purse(&own, &profile).fish, reward);
}

#[test]
fn a_guest_profile_gets_its_secret_once_and_keeps_it() {
    let mut duo = Duo::new("secret");
    let secret = duo.guest.app.profile.secret;
    assert_ne!(secret, 0, "тайна появилась к первому стуку");
    assert_ne!(secret, duo.guest.app.profile.uid);
    // Профиль хранит её: прочитанный заново, он стучится с той же тайной.
    let again = crate::worlds::profile(&duo.guest.app.worlds, None);
    assert_eq!(
        (again.uid, again.secret),
        (duo.guest.app.profile.uid, secret)
    );
    assert_eq!(duo.guest.scene().world.players(), 2);
}

#[test]
fn the_own_grove_is_kept_at_home_and_seen_from_a_served_world() {
    use mur_glitch_core::{echo::song::Song, godot::Variant};
    let file = Variant::from_json(r#"{"color": 3, "beats": 2}"#).unwrap();
    let song = Song::read(Some(&file), false);
    assert_eq!(song.color, 3);
    // Дома роща мира уходит в профиль, а гость без своей рощи запоминает рощу друга.
    let mut duo = Duo::with("grove-home", |host| {
        host.app.page = Some(crate::Page::new(31337, Biome::Meadow));
        host.app.enter(None);
        host.scene().world.echo.song = song.clone();
    });
    duo.live(10);
    let kept = |player: &Player| {
        (
            player.app.profile.grove.color,
            player.app.profile.grove_home,
        )
    };
    assert_eq!(kept(&duo.host), (3, true));
    assert_eq!(kept(&duo.guest), (3, false));
    let saved = crate::worlds::profile(&duo.host.app.worlds, None);
    assert_eq!((saved.grove.color, saved.grove_home), (3, true));

    // У мира на сервере своей рощи нет: Мура видит свою и через 25 секунд слышит о ней, а Пушок без рощи — нет.
    let mut served = Served::new("grove-served");
    served.cats[0].scene().own_grove = song;
    assert!(served.cats[0].scene().shows_own_grove());
    assert!(!served.cats[1].scene().shows_own_grove());
    served.live(20 * 60);
    assert!(!said(&mut served.cats[0], "твоя роща"));
    served.live(6 * 60);
    assert!(said(&mut served.cats[0], "твоя роща «"));
    assert!(!said(&mut served.cats[1], "твоя роща"));
}
