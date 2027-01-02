//! Слово в чужом небе: котик пришёл в гости, стемнело — и над ним складывается картинка слова, которое дома повторил хор.
use mur_glitch_core::{
    afar::Name,
    body::{cell_of, center},
    catalog::Tile,
    chat::Mode,
    math::Vec2,
    skills::Skills,
    sound::Sound,
    terrain::{Biome, Lands},
    world::{
        save::{decode, encode},
        GameWorld, Guest, Moment, Player, Purse, SkyWord, Sower, STEP,
    },
};

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};
const MURA: i64 = 77;
const PUSHOK: i64 = 78;
const KLYOPA: i64 = 79;
const NOON: f64 = 0.3;
const DUSK: f64 = mur_glitch_core::catalog::balance::DUSK_START + 0.005;
/// За столько секунд одно слово успевает сложиться.
const DRAWN: f64 = 6.2;

fn word(steps: [u8; 3]) -> Name {
    Name::new(steps).unwrap()
}

fn guest(uid: i64, nick: &str, word: Option<Name>) -> Guest {
    Guest {
        uid,
        player: PLAYER,
        purse: Purse::default(),
        book: Lands::default(),
        album: Lands::default(),
        laurels: Default::default(),
        sower: Sower {
            nick: nick.into(),
            ..Sower::default()
        },
        look: None,
        sewn: Default::default(),
        word,
        greets: Default::default(),
    }
}

/// Мир на сервере, в котором давно не стучат, и что в нём услышал каждый.
struct Town {
    world: GameWorld,
    said: Vec<(i64, String)>,
    /// Слоги, которые прозвучали над двором: чей это был слух и как громко.
    notes: Vec<(i64, f32)>,
}

impl Town {
    fn new() -> Self {
        let mut world = GameWorld::new(4242, Biome::Meadow, PLAYER);
        world.open_to_guests(Mode::Text);
        world.clock.time = NOON;
        Self {
            world,
            said: Vec::new(),
            notes: Vec::new(),
        }
    }

    fn live(&mut self, seconds: f64) {
        for _ in 0..(seconds / STEP).round() as usize {
            self.world.play_turn(&[]);
            for who in 0..self.world.players() {
                self.world.pass_turn(who);
                let uid = self.world.uid;
                let said = self.world.said.drain(..);
                self.said.extend(said.map(|line| (uid, line)));
                let cues = self.world.ear.cues.drain(..);
                let dings = cues.filter(|cue| cue.sound == Sound::KnockDing);
                self.notes.extend(dings.map(|cue| (uid, cue.volume)));
            }
            self.world.share_turn();
        }
    }

    /// Стемнело. Сперва отзвенит здешний колокольчик, а потом загорится первое слово.
    fn evening(&mut self) {
        self.said.clear();
        self.notes.clear();
        self.world.clock.time = DUSK;
        let is_dark = |town: &mut Self| {
            let uids = (0..town.world.players()).map(|who| town.world.uid_of(who));
            let uids: Vec<i64> = uids.collect();
            uids.into_iter().all(|uid| town.sky(uid).is_empty())
        };
        for _ in 0..(20. / STEP) as usize {
            if !is_dark(self) {
                return;
            }
            self.live(STEP);
        }
    }

    fn lit(&mut self, uid: i64) -> Vec<SkyWord> {
        self.world.pass_turn(self.world.seat_of(uid).unwrap());
        let words = self.world.sky_words();
        self.world.share_turn();
        words
    }

    fn sky(&mut self, uid: i64) -> Vec<(Name, f64)> {
        let words = self.lit(uid).into_iter();
        words.map(|lit| (lit.word, lit.drawn)).collect()
    }

    /// Те же картинки с подписями.
    fn signed(&mut self, uid: i64) -> Vec<(Name, String)> {
        let words = self.lit(uid).into_iter();
        words.map(|lit| (lit.word, lit.nick)).collect()
    }

    /// Мир сохранили и открыли снова, как после обновления сервера.
    fn restart(&mut self) {
        let file = encode(&self.world.save());
        self.world = GameWorld::open(decode(&file).unwrap(), PLAYER).unwrap();
        self.world.open_to_guests(Mode::Text);
    }

    /// Следующая смена: рассвело, и настал вечер.
    fn next_evening(&mut self) {
        (self.world.clock.day, self.world.clock.time) = (self.world.clock.day + 1, NOON);
        self.live(0.2);
        self.evening();
    }

    /// Что услышал этот котик из того, что сказано о словах в небе.
    fn told(&self, uid: i64) -> Vec<&str> {
        let parts = ["Твоё слово", "В небе слово котика", "Слова в небе"];
        let about = self
            .said
            .iter()
            .filter(|(whom, line)| *whom == uid && parts.iter().any(|part| line.starts_with(part)));
        about.map(|(_, line)| line.as_str()).collect()
    }
}

#[test]
fn the_word_of_a_guest_lights_up_in_the_evening_and_everyone_sees_it() {
    let (lantern, snow) = (word([0, 1, 3]), word([6, 6, 6]));
    let mut town = Town::new();
    town.world.join(guest(MURA, "Мура", Some(lantern)));
    town.world.join(guest(PUSHOK, "Пушок", Some(snow)));
    town.live(3.);
    assert!(town.sky(MURA).is_empty(), "днём в небе пусто");

    town.evening();
    let first = town.sky(MURA);
    assert!(first.len() == 1 && first[0].0 == lantern && first[0].1 < 0.1);
    town.live(DRAWN);
    assert_eq!(town.told(MURA), ["Твоё слово «Лу-на-ра» долетело и сюда!"]);
    assert_eq!(town.told(PUSHOK), ["В небе слово котика Мура: «Лу-на-ра»!"]);
    // Три слога: Мура слышит свои громче.
    let heard = |town: &Town, uid| {
        let own = town.notes.iter().filter(|(whom, _)| *whom == uid);
        own.map(|&(_, volume)| volume).collect::<Vec<_>>()
    };
    let (own, other) = (heard(&town, MURA), heard(&town, PUSHOK));
    assert!(own.len() >= 3 && own.len() == other.len(), "{own:?}");
    assert!(own.iter().sum::<f32>() > other.iter().sum::<f32>());

    // Следом — слово Пушка. Каждому своё крупнее: оно первое.
    town.live(DRAWN);
    assert_eq!(town.sky(MURA), [(lantern, 1.), (snow, 1.)]);
    assert_eq!(town.sky(PUSHOK), [(snow, 1.), (lantern, 1.)]);
    assert!(town.told(PUSHOK)[1].starts_with("Твоё слово «Ви-ви-ви»"));

    // На рассвете гаснут, а следующим вечером загораются снова, уже без слов.
    (town.world.clock.day, town.world.clock.time) = (2, NOON);
    town.live(0.2);
    assert!(town.sky(MURA).is_empty());
    town.evening();
    town.live(2. * DRAWN);
    assert_eq!(town.sky(MURA).len(), 2);
    assert!(town.told(MURA).is_empty() && town.told(PUSHOK).is_empty());
}

/// Вышел и вернулся, а мир тем временем перезапустили: о том же слове второй раз не говорят, о новом — скажут.
#[test]
fn the_world_remembers_which_word_has_already_arrived() {
    let (old, new) = (word([0, 1, 3]), word([2, 2, 5]));
    let mut town = Town::new();
    town.world.join(guest(MURA, "Мура", Some(old)));
    let arrived = |town: &mut Town| {
        town.world.pass_turn(town.world.seat_of(MURA).unwrap());
        let arrived = (
            town.world.has_word_arrived(),
            town.world.moments().contains(&Moment::Word),
        );
        town.world.share_turn();
        assert_eq!(arrived.0, arrived.1, "и на открытке");
        arrived.0
    };
    assert!(!arrived(&mut town));
    town.evening();
    town.live(DRAWN);
    assert!(arrived(&mut town) && town.told(MURA).len() == 1);
    // Кто не отошёл от лагеря, того мир не запоминает.
    town.world.pass_turn(town.world.seat_of(MURA).unwrap());
    let camp = town.world.hero.position;
    town.world.hero.teleport(camp.offset(90., -40.));
    town.world.share_turn();

    town.world.part(MURA);
    town.restart();
    for (word, lines) in [(old, 0), (new, 1)] {
        town.world.join(guest(MURA, "Мура", Some(word)));
        assert_eq!(arrived(&mut town), word == old);
        town.said.clear();
        town.live(DRAWN + 6.);
        assert_eq!(town.sky(MURA), [(word, 1.)]);
        assert_eq!(town.told(MURA).len(), lines, "{:?}", town.said);
        town.world.part(MURA);
    }
}

/// Кто пришёл посреди вечера, получает мир до бита, и огоньки у него складываются на том же шаге.
#[test]
fn a_late_guest_sees_the_same_sky() {
    let same = word([4, 0, 2]);
    let mut town = Town::new();
    town.world.join(guest(MURA, "Мура", Some(same)));
    town.evening();
    town.live(2.);
    // У Пушка такое же слово: в небе оно одно. А у кого слова нет, тот видит чужие.
    town.world.join(guest(PUSHOK, "Пушок", Some(same)));
    town.world.join(guest(KLYOPA, "Клёпа", None));
    let mut twin = GameWorld::from_snapshot(&town.world.snapshot()).expect("снимок читается");
    for _ in 0..(20. / STEP) as usize {
        town.world.play_turn(&[]);
        twin.play_turn(&[]);
    }
    assert_eq!(town.world.digest(), twin.digest());
    for uid in [MURA, PUSHOK, KLYOPA] {
        assert_eq!(town.sky(uid), [(same, 1.)], "{uid}");
    }
}

/// Котик в шахте неба не видит: слово подождёт, пока он выйдет.
#[test]
fn the_word_waits_until_its_cat_sees_the_sky() {
    let own = word([2, 4, 1]);
    let mut town = Town::new();
    town.world.join(guest(MURA, "Мура", Some(own)));
    town.world.join(guest(PUSHOK, "Пушок", None));
    let camp = town.world.spawn;
    let (x, y) = cell_of(camp);
    for (right, down) in (-3..=3).flat_map(|right| (38..=41).map(move |down| (right, down))) {
        town.world.set_tile(x + right, y + down, Tile::AIR.0);
    }
    let go = |town: &mut Town, at: Vec2| {
        town.world.pass_turn(town.world.seat_of(MURA).unwrap());
        town.world.hero.teleport(at);
        town.world.share_turn();
    };
    go(&mut town, center((x, y + 41)).offset(0., -3.));
    town.evening();
    assert!(town.sky(PUSHOK).is_empty() && town.told(MURA).is_empty());
    go(&mut town, camp);
    town.live(DRAWN + 0.5);
    assert_eq!(town.sky(PUSHOK), [(own, 1.)]);
    assert_eq!(town.told(MURA).len(), 1);
}

/// Слово друга видно и дома. А один на один со своим миром оно горит, только когда его споёт хор.
#[test]
fn a_friend_brings_his_word_home_and_the_host_does_not() {
    let (own, friend) = (word([1, 1, 1]), word([5, 5, 5]));
    let mut town = Town::new();
    town.world = GameWorld::new(4242, Biome::Meadow, PLAYER);
    town.evening();
    assert!(town.world.sky_words().is_empty());
    town.world.open_to_friends(Mode::Text);
    // Хозяина узнают по нулевому номеру, и слова он с собой не приносит.
    assert_eq!(town.world.uid, 0);
    town.world.join(guest(PUSHOK, "Пушок", Some(friend)));
    town.live(DRAWN + 8.);
    assert_eq!(town.sky(PUSHOK), [(friend, 1.)]);
    town.world.echo.song.said.spread(own, town.world.clock.day);
    assert_eq!(
        town.sky(0),
        [(own, 1.), (friend, 1.)],
        "раньше всех — здешний хор"
    );
    assert!(town.told(PUSHOK)[0].starts_with("Твоё слово «Ля-ля-ля»"));
    assert_eq!(town.told(0).len(), 1);
}

/// Гости ушли, а слова остались: следующим вечером они горят с подписями, и тот, кто пришёл один, видит, кто тут бывал.
#[test]
fn the_sky_remembers_the_guests_who_have_left() {
    let (lantern, snow) = (word([0, 1, 3]), word([6, 6, 6]));
    let mut town = Town::new();
    town.world.join(guest(MURA, "Мура", Some(lantern)));
    town.world.join(guest(PUSHOK, "Пушок", Some(snow)));
    town.evening();
    town.live(2. * DRAWN);
    let signed = |word: Name, nick: &str| (word, nick.to_owned());
    assert_eq!(
        town.signed(MURA),
        [signed(lantern, ""), signed(snow, "Пушок")],
        "своё слово котик узнаёт и без подписи"
    );
    let pages = town.world.chronicle.pages("", false);
    let lines: Vec<String> = pages.flat_map(|(_, lines)| lines).collect();
    let noted = "В небе загорелось слово «Лу-на-ра» — Мура";
    assert!(lines.iter().any(|line| line == noted), "{lines:?}");
    town.world.part(MURA);
    town.world.part(PUSHOK);
    town.restart();

    town.world.join(guest(KLYOPA, "Клёпа", None));
    town.next_evening();
    let first = town.sky(KLYOPA);
    assert!(first.len() == 1 && first[0].0 == snow && first[0].1 < 0.1);
    town.notes.clear();
    town.live(DRAWN);
    let told = ["Слова в небе оставили гости: Пушок, Мура!"];
    assert_eq!(town.told(KLYOPA), told);
    town.live(DRAWN);
    let both = [signed(snow, "Пушок"), signed(lantern, "Мура")];
    assert_eq!(town.signed(KLYOPA), both);
    assert!(town.sky(KLYOPA).iter().all(|&(_, drawn)| drawn == 1.));
    assert!(
        town.notes.is_empty(),
        "они загораются тихо: {:?}",
        town.notes
    );

    // Завтра горят опять, а слов уже не нужно.
    town.next_evening();
    town.live(2. * DRAWN);
    assert_eq!(town.signed(KLYOPA), both);
    assert!(town.told(KLYOPA).is_empty());

    // Мура вернулась: её слово снова первое, а слово Пушка осталось на месте.
    town.world.join(guest(MURA, "Мура", Some(lantern)));
    town.live(DRAWN);
    let own = [signed(lantern, ""), signed(snow, "Пушок")];
    assert_eq!(town.signed(MURA), own);
    assert_eq!(
        town.signed(KLYOPA),
        [signed(lantern, "Мура"), signed(snow, "Пушок")]
    );
}

/// Мир помнит восьмерых последних, а в небе помещаются пятеро. Кто вернулся с новым словом, тот с ним и остаётся.
#[test]
fn the_sky_keeps_the_last_guests_and_their_last_words() {
    let mut town = Town::new();
    let of = |i: u8| word([i % 7, i / 7, 5]);
    for i in 0..10 {
        let long = format!("Очень-длинный-ник-{i}");
        let nick = if i == 9 { long } else { format!("Кот{i}") };
        town.world
            .join(guest(100 + i64::from(i), &nick, Some(of(i))));
        if i == 0 {
            town.evening();
        }
        town.live(DRAWN);
        town.world.part(100 + i64::from(i));
    }
    let newer = word([6, 6, 6]);
    town.world.join(guest(105, "Кот5", Some(newer)));
    town.live(DRAWN);
    town.world.part(105);
    let saved = town.world.save();
    let kept = saved.get("game").unwrap().list("sky_words").len();
    assert_eq!(kept, 8);
    town.restart();

    town.world.join(guest(KLYOPA, "Клёпа", None));
    town.next_evening();
    town.live(20.);
    let signed = town.signed(KLYOPA);
    let nicks: Vec<&str> = signed.iter().map(|(_, nick)| nick.as_str()).collect();
    assert_eq!(nicks, ["Кот5", "Очень-длинный-ни", "Кот8", "Кот7", "Кот6"]);
    assert_eq!((signed[0].0, signed[1].0), (newer, of(9)));
}

/// Друг побывал в гостях — и его слово горит над домом, даже когда хозяин играет один. Говорить об этом незачем: он и сам помнит.
#[test]
fn a_friends_word_stays_over_the_house() {
    let friend = word([5, 5, 5]);
    let mut town = Town::new();
    town.world = GameWorld::new(4242, Biome::Meadow, PLAYER);
    town.world.open_to_friends(Mode::Text);
    town.world.join(guest(PUSHOK, "Пушок", Some(friend)));
    town.evening();
    town.live(DRAWN + 8.);
    town.world.part(PUSHOK);
    town.world.close_to_friends();

    town.next_evening();
    town.live(DRAWN);
    assert_eq!(town.signed(0), [(friend, "Пушок".to_owned())]);
    assert!(town.told(0).is_empty());
    // И в файле мира, и после того, как он снова открылся.
    let file = encode(&town.world.save());
    town.world = GameWorld::open(decode(&file).unwrap(), PLAYER).unwrap();
    town.world.clock.time = NOON;
    town.evening();
    town.live(DRAWN);
    assert_eq!(town.sky(0), [(friend, 1.)]);
}
