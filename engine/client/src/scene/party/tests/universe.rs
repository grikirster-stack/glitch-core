//! Вселенная глазами двух игроков: Мура улетает в Снег или к звезде, а Пушок остаётся дома. Связь у обоих та же, что и была.
use super::*;
use crate::{
    scene::{
        knock::tests::whole_song,
        pal::tests::{pad, star},
        rocket::tests::{launchpad, PLAYER},
    },
    tr::Lang,
};
use mur_glitch_core::{
    afar::Temper,
    body::center,
    chat::{Mode, PHRASES},
    math::Vec2,
    room::Fixture,
    world::{FarFriend, Purse, Traveler},
};

const NOW: i64 = 1_900_000_000;
const HOME: Air = Air {
    delay: 1,
    jitter: 1,
    loss: 2,
};
/// Мир в сто килобайт едет по такой связи несколько секунд.
const SLOW: Air = Air {
    delay: 6,
    jitter: 6,
    loss: 12,
};

/// Сервер-вселенная, каким его держит `mur-server` (engine/server/src/hall/universe.rs), и оба игрока.
struct Universe {
    ether: Ether,
    host: Host,
    lands: Vec<GameWorld>,
    /// Кто играет и в каком краю, и кого из других краёв в каждом уже знают.
    cats: Vec<(FarFriend, usize)>,
    far: Vec<Vec<FarFriend>>,
    mura: Player,
    pushok: Player,
}

impl Universe {
    /// Оба стоят у готового котолёта: бак полон, груз в трюме.
    fn new(name: &str, air: Air, mut home: GameWorld) -> Self {
        home.unix = NOW;
        home.take_purse(Purse::default(), 7);
        let rocket = home.voyage.rocket.as_mut().unwrap();
        rocket.fuel = 1.;
        let pad = rocket.cell;
        home.spawn = center((pad.x, pad.y)).offset(0., -4.);
        home.clock.time = 0.3;
        home.open_to_guests(Mode::Text);
        home.join_universe();
        let ether = Ether::new(air);
        let mut host = Host::serve(ether.wire(1), "Мурра", 8);
        host.describe(&home);
        let cat = |wire: u8, nick| {
            let mut cat = Player::new(&format!("{name}-{wire}"), nick);
            cat.app.knock_over(ether.wire(wire), Ether::address(1));
            cat
        };
        let (mura, pushok) = (cat(2, "Мура"), cat(3, "Пушок"));
        let mut all = Self {
            ether,
            host,
            lands: vec![home],
            cats: Vec::new(),
            far: vec![Vec::new()],
            mura,
            pushok,
        };
        // По плохой связи мир едет дольше.
        for _ in 0..200 {
            let is_open = |cat: &Player| cat.app.scene.is_some();
            if is_open(&all.mura) && is_open(&all.pushok) {
                break;
            }
            all.live(10);
        }
        all.live(60);
        let home = &all.lands[0];
        let cats = (0..home.players()).map(|who| FarFriend {
            uid: home.uid_of(who),
            nick: home.nick_of(who).into(),
            face: home.face_of(who),
            place: home.harbour(),
        });
        all.cats = cats.map(|cat| (cat, 0)).collect();
        all
    }

    fn live(&mut self, steps: u32) {
        for _ in 0..steps {
            self.host.step(Input::default(), Vec::new(), NOW);
            for number in 0..self.lands.len() {
                let Some(turn) = self.host.due_in(number) else {
                    continue;
                };
                let land = &mut self.lands[number];
                let mut said = Vec::new();
                for (who, command, outcome) in land.take_turn(&turn) {
                    let uid = land.uid_of(who);
                    match (command, outcome) {
                        (Command::Say(Words::Phrase(n)), Outcome::Heard(Some(_))) => {
                            said.push(Crossing::FarPhrase(uid, n))
                        }
                        (Command::Say(_), Outcome::Heard(Some(text))) => {
                            said.push(Crossing::Say(uid, 0, text))
                        }
                        _ => {}
                    }
                }
                land.share_turn();
                self.host.played_in(number, land);
                let uids: Vec<i64> = (0..land.players()).map(|who| land.uid_of(who)).collect();
                let travelers = uids.into_iter().filter_map(|uid| land.traveler(uid));
                for (to, traveler) in travelers.collect::<Vec<_>>() {
                    self.carry(number, to, traveler);
                }
                for words in said {
                    for other in (0..self.lands.len()).filter(|&other| other != number) {
                        self.host.cross_in(other, words.clone());
                    }
                }
            }
            self.share_friends();
            self.mura.app.advance(17);
            self.pushok.app.advance(17);
            self.ether.tick();
        }
    }

    fn carry(&mut self, from: usize, to: Port, traveler: Traveler) {
        let known = self.lands.iter().position(|land| land.harbour() == to);
        let number = known.unwrap_or_else(|| {
            let land = self.lands[from].open_land(to, None).unwrap();
            self.lands.push(land);
            self.far.push(Vec::new());
            self.host.add_world()
        });
        let uid = traveler.uid;
        self.host
            .usher(uid, number, Crossing::Land(traveler.into()));
        let mut cats = self.cats.iter_mut();
        let (cat, land) = cats.find(|(cat, _)| cat.uid == uid).unwrap();
        (cat.place, *land) = (to, number);
    }

    /// Рассказать каждому краю, кто сейчас в остальных.
    fn share_friends(&mut self) {
        for number in 0..self.lands.len() {
            let far = self.cats.iter().filter(|(_, land)| *land != number);
            let far: Vec<FarFriend> = far.map(|(cat, _)| cat.clone()).collect();
            if far != self.far[number] {
                self.host
                    .cross_in(number, Crossing::FarFriends(far.clone()));
                self.far[number] = far;
            }
        }
    }

    fn tap(&mut self, action: Action) {
        self.mura.hold(action, true);
        self.live(4);
        self.mura.hold(action, false);
        // По плохой связи от нажатия до ответа — полсекунды.
        self.live(40);
    }

    /// Мура садится в кабину и жмёт красную кнопку.
    fn press_the_button(&mut self) {
        self.tap(Action::Use);
        // По плохой связи она проскакивает мимо и возвращается.
        for _ in 0..40 {
            let world = &self.mura.scene().world;
            let at = world.hero.position;
            let room = world.room().expect("она в кабине");
            let button = f64::from(room.corner.x) + 10.5 * 16.;
            let thing = room.thing_near(at).map(|(thing, _)| thing.kind);
            if thing == Some(Fixture::Button) && !room.leads_out(at) {
                break;
            }
            let way = match at.x() < button {
                true => Action::Right,
                false => Action::Left,
            };
            let steps = ((at.x() - button).abs() / 3.).ceil().max(1.);
            self.mura.hold(way, true);
            self.live(steps as u32);
            self.mura.hold(way, false);
            self.live(60);
        }
        self.tap(Action::Use);
        self.live(40);
        let scene = self.mura.scene();
        let words = scene.world.room_words();
        assert!(scene.world.voyage.countdown.is_some(), "{words:?}");
    }

    /// Мура летит до самой посадки. Звёзды идут вперёд, хотя край под ними меняется, и гаснут один раз. По плохой связи ходы
    /// приходят кучками, и за кадр их бывает много.
    fn fly(&mut self, name: &str) {
        for _ in 0..12 * 60 {
            if stars(&mut self.mura).is_some() {
                break;
            }
            self.live(1);
        }
        let mut last = stars(&mut self.mura).expect("котолёт взлетел");
        let mut steps = 0;
        while let Some(time) = stars(&mut self.mura) {
            assert!(
                (last..last + 0.5).contains(&time),
                "{name}: {last} → {time}"
            );
            assert!(stars(&mut self.pushok).is_none(), "Пушок остался дома");
            (last, steps) = (time, steps + 1);
            assert!(steps < 20 * 60, "{name}: не сел");
            self.live(1);
        }
        assert!(last > FLIGHT - 0.1, "{name}: звёзды погасли на {last}");
        assert!((5 * 60..12 * 60).contains(&steps), "{name}: {steps}");
    }
}

/// На какой секунде полёт у этого игрока на экране. `None` — звёзд не видно.
fn stars(player: &mut Player) -> Option<f64> {
    let scene = player.scene();
    let flight = scene.world.voyage.flight;
    flight
        .filter(|_| scene.world.is_in_flight())
        .or(scene.descent)
}

#[test]
fn stars_do_not_blink_while_the_next_land_is_on_its_way() {
    for (name, air) in [("universe", HOME), ("universe-slow", SLOW)] {
        let mut all = Universe::new(name, air, launchpad().world);
        all.press_the_button();
        let start = "Рейс в «Снег»! Кто в кабине — летит. 10… 9… 8…";
        assert!(said(&mut all.mura, start));
        all.fly(name);
        let scene = all.mura.scene();
        assert_eq!(scene.world.land.biome, Biome::Snow);
        assert!(scene.is_visiting() && scene.farewell().is_none());
        assert!(said(&mut all.mura, "Посадка! Это «Снег»:"));
        assert!(said(&mut all.pushok, "Мура летит в край «Снег»."));
        assert!(!said(&mut all.pushok, "Посадка"));
        assert!(!said(&mut all.pushok, "выходит из игры"));
        assert_eq!(all.pushok.scene().world.land.biome, Biome::Meadow);

        // Котик слушается в новом краю сразу, и миры у всех одни.
        let from = all.mura.x();
        all.mura.hold(Action::Right, true);
        all.live(60);
        all.mura.hold(Action::Right, false);
        assert!((all.mura.x() - from).abs() > 16., "{name}");
        all.live(700);
        assert_eq!(all.host.repairs(), 0, "{name}");
    }
}

/// Мура улетела, а чат у друзей один: каждый видит, где другой, и читает, что он сказал. Облачка над тем, кого тут нет, не
/// бывает.
#[test]
fn friends_stay_in_touch_from_land_to_land() {
    let mut all = Universe::new("universe-chat", HOME, launchpad().world);
    all.press_the_button();
    all.fly("universe-chat");
    all.live(60);
    let far = |cat: &mut Player| {
        let world = &cat.scene().world;
        let friends = world.far_friends.iter();
        let friends = friends.map(|far| (far.nick.clone(), world.port_name(far.place)));
        friends.collect::<Vec<_>>()
    };
    assert_eq!(far(&mut all.pushok), [("Мура".into(), "Снег".into())]);
    assert_eq!(far(&mut all.mura), [("Пушок".into(), "Мурград".into())]);
    for cat in [&mut all.mura, &mut all.pushok] {
        let scene = cat.scene();
        assert!(scene.can_chat() && !scene.has_company());
        assert!(!said(cat, ") теперь играет") && !said(cat, "выходит из игры"));
    }
    all.mura.scene().say_phrase(1);
    all.live(60);
    all.pushok.scene().say_text("лечу к тебе");
    all.live(60);
    let phrase = format!("Мура (Снег): {}", PHRASES[1]);
    assert!(said(&mut all.pushok, &phrase));
    assert!(said(&mut all.mura, "Пушок (Мурград): лечу к тебе"));
    let talks = &all.pushok.party().talks;
    assert_eq!(talks.count(), 1, "над Мурой облачка нет");
    assert_eq!(talks.history.len(), 2);

    // Кого не слушают, того не слышно и издалека.
    let uid = all.mura.scene().world.uid;
    all.pushok.scene().unheard.insert(uid, "Мура".into());
    all.mura.scene().say_phrase(2);
    all.live(60);
    assert_eq!(all.pushok.party().talks.history.len(), 2);
    assert_eq!(all.host.repairs(), 0);
}

/// Кто вошёл в игру в другом краю и кто вышел, лента говорит. Прилетел сюда или улетел отсюда — об этом скажет рейс.
#[test]
fn who_comes_and_goes_far_away_is_told_once() {
    let mut duo = Duo::new("far-news");
    let own = duo.guest.scene().world.uid;
    let far = |uid: i64, nick: &str, place: Port| FarFriend {
        uid,
        nick: nick.into(),
        face: 0,
        place,
    };
    let snow = Port::Land(Biome::Snow);
    let scene = duo.host.scene();
    let now = [far(901, "Клёпа", snow), far(own, "Пушок", Port::Cradle)];
    scene.meet_far_friends(&now, &[]);
    scene.world.far_friends = now.to_vec();
    assert!(said(&mut duo.host, "Клёпа (Снег) теперь играет"));
    assert!(!said(&mut duo.host, "Пушок (Новый мир) теперь играет"));
    // Пушок летит сюда, а Клёпа вышла.
    duo.host.scene().meet_far_friends(&[], &[own]);
    assert!(said(&mut duo.host, "Клёпа выходит из игры"));
    assert!(!said(&mut duo.host, "Пушок выходит из игры"));
}

/// Мурград, где стучат звёзды: у котолёта полный бак и гостинцы для одной из них.
fn sky() -> GameWorld {
    let mut home = pad(star(), Temper::Digger, PLAYER);
    home.echo.song = whole_song();
    home
}

/// К звезде улетают так же, а котёнок на ней ждёт одного гостя, как ждал бы целую игру.
#[test]
fn a_star_is_a_flight_away_for_whoever_boards() {
    let mut all = Universe::new("universe-star", HOME, sky());
    all.press_the_button();
    all.fly("universe-star");
    let title = star().title();
    let scene = all.mura.scene();
    assert_eq!(scene.world.star_name(), Some(star()));
    assert!(scene.is_visiting() && scene.farewell().is_none());
    assert!(said(
        &mut all.mura,
        &format!("Посадка! Это звезда «{title}».")
    ));
    assert!(!said(&mut all.mura, "каски"), "одёжка гор тут ни при чём");
    assert!(said(
        &mut all.pushok,
        &format!("Мура летит к звезде «{title}».")
    ));
    assert_eq!(all.pushok.scene().world.star_name(), None);
    all.live(700);
    let card = all.mura.scene().now.card.clone().unwrap();
    assert_eq!(card.text, "Возьми гостинцы с собой");

    // Котолёт на звезде всегда готов в обратный путь.
    all.press_the_button();
    all.fly("universe-star-home");
    assert_eq!(all.mura.scene().world.harbour(), Biome::Meadow.into());
    assert!(said(&mut all.mura, "Посадка! Это «Мурград»:"));
    let comes = format!("Мура прилетает со звезды «{title}»!");
    assert!(said(&mut all.pushok, &comes));
    assert_eq!(all.host.repairs(), 0);
}

/// Кто куда летит, друзья читают на своём языке.
#[test]
fn flights_are_told_in_every_language() {
    let lines = [
        "Mura летит в край «Снег».",
        "Mura прилетает из края «Снег»!",
        "Рейс в «Снег»! Кто в кабине — летит. 10… 9… 8…",
        "Mura (Снег) теперь играет",
        "Mura (Мур-ви-лу) теперь играет",
    ];
    for code in ["en", "es", "pt", "id", "tr"] {
        for line in lines {
            let shown = Lang::from_code(code).shown(line);
            let is_russian = |letter: char| matches!(letter, 'А'..='я' | 'Ё' | 'ё');
            assert!(!shown.contains(is_russian), "{code}: {line} → {shown}");
            assert!(shown.contains("Mura") || !line.contains("Mura"), "{shown}");
        }
    }
}

/// Необязательные кадры для документации: Мура в Снегу, Пушок дома, а говорят они как рядом.
#[test]
fn frames_of_friends_in_different_lands() {
    let Some(save) = hop::camera() else {
        return;
    };
    let mut all = Universe::new("far-shots", HOME, launchpad().world);
    all.press_the_button();
    all.fly("far-shots");
    all.live(1200);
    all.mura.scene().say_text("тут ёлки и снег!");
    all.live(100);
    save(&mut all.pushok, "far-home");
    all.pushok.scene().say_text("красота! лечу к тебе");
    all.live(60);
    save(&mut all.mura, "far-snow");
    all.mura.scene().open_chat();
    all.live(4);
    save(&mut all.mura, "far-chat");
}

/// Необязательные кадры для документации: рейс Муры и её друг, который остался дома.
#[test]
fn frames_of_a_universe() {
    let Some(save) = hop::camera() else {
        return;
    };
    let mut all = Universe::new("universe-shots", HOME, launchpad().world);
    all.live(200);
    all.tap(Action::Use);
    save(&mut all.mura, "universe-cabin");
    save(&mut all.pushok, "universe-home");
    all.tap(Action::Use);
    all.live(60);
    all.press_the_button();
    all.live(6 * 60);
    save(&mut all.mura, "universe-count");
    all.live(7 * 60);
    save(&mut all.mura, "universe-stars");
    all.live(60);
    save(&mut all.pushok, "universe-left");
    for shot in 0..8 {
        all.live(40);
        save(&mut all.mura, &format!("universe-land-{shot}"));
        save(&mut all.pushok, &format!("universe-stay-{shot}"));
    }

    // К звезде: кабина, полёт, лента Пушка, котёнок и колокольчик, который Мура привезла.
    let mut all = Universe::new("universe-star-shots", HOME, sky());
    all.live(200);
    all.tap(Action::Use);
    all.tap(Action::Use);
    all.live(60);
    all.press_the_button();
    all.live(6 * 60);
    save(&mut all.mura, "star-count");
    all.live(7 * 60);
    save(&mut all.mura, "star-way");
    all.live(40);
    save(&mut all.pushok, "star-left");
    all.live(8 * 60);
    save(&mut all.mura, "star-land");
    // Дорогу до котёнка пропускаем: сервер ставит Муру рядом, а мир ей присылает заново.
    let carry = |all: &mut Universe, to: fn(&GameWorld) -> Vec2| {
        let uid = all.mura.scene().world.uid;
        let mut lands = all.lands.iter_mut();
        let land = lands.find(|land| land.seat_of(uid).is_some()).unwrap();
        land.pass_turn(land.seat_of(uid).unwrap());
        let at = to(land);
        land.hero.teleport(at);
        land.share_turn();
        all.live(20 * 60);
    };
    carry(&mut all, |land| {
        land.pal.as_ref().unwrap().at.offset(-14., -13.)
    });
    save(&mut all.mura, "star-plea");
    all.tap(Action::Use);
    save(&mut all.mura, "star-friend");
    all.live(8 * 60);
    carry(&mut all, |land| {
        let cell = land.voyage.rocket.as_ref().unwrap().cell;
        center((cell.x, cell.y))
    });
    all.press_the_button();
    all.live(20 * 60);
    save(&mut all.mura, "star-home");
    save(&mut all.pushok, "star-guest");
    carry(&mut all, |land| {
        mur_glitch_core::yard::bell_center(land.land.camp).offset(-10., 0.)
    });
    save(&mut all.mura, "star-tree");
    all.tap(Action::Use);
    all.live(60);
    save(&mut all.mura, "star-bell");
}
