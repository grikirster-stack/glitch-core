//! Письма Первой семёрки, в которые входят: каждое проходят по одной карточке, и в каждом происходит ровно то, что в нём
//! написано.
use super::{newbie::Newbie, Flight, PLAYER};
use mur_glitch_core::{
    body::center,
    campaign::{Chapter, Station},
    hero::Keys,
    lore::{letter_title, ROLES},
    math::Vec2,
    paws::Hands,
    profile::Profile,
    world::{
        save::{decode, encode},
        GameWorld, Input, Role, Stop, STEP,
    },
};

/// Сид дома, где это письмо сложили.
pub const HOME: i64 = 4242;

/// Письмо — минуты на три. Дольше пяти — ребёнок устанет.
const LONG: f64 = 300.;

fn open(letter: Chapter) -> Flight {
    Flight::of(GameWorld::begin_letter(letter, HOME, PLAYER))
}

impl Flight {
    /// Подержать E столько секунд и отпустить на четверть.
    fn hold(&mut self, seconds: f64) {
        let input = Input {
            touch: true,
            ..Input::default()
        };
        for _ in 0..(seconds / STEP).round().max(1.) as usize {
            self.world.play(input);
            self.said.append(&mut self.world.said);
        }
        self.live(0.25);
    }

    /// Прийти и сделать дело столько раз.
    fn deed(&mut self, station: Station, times: usize) {
        self.come(Stop::Station(station));
        for _ in 0..times {
            self.hold(0.1);
            self.live(0.5);
        }
    }

    fn told(&self, words: &str) -> bool {
        self.said.iter().any(|line| line.contains(words))
    }

    /// Середина клетки в стольких столбцах от середины сцены и в стольких рядах над землёй.
    fn spot(&self, aside: i32, up: i32) -> Vec2 {
        let camp = self.world.land.camp;
        center((camp.x + aside, camp.y - up))
    }

    /// Бежать или прыгать столько секунд.
    fn steer(&mut self, keys: Keys, seconds: f64) {
        let input = Input {
            keys,
            ..Input::default()
        };
        for _ in 0..(seconds / STEP).round() as usize {
            self.world.play(input);
            self.said.append(&mut self.world.said);
        }
    }
}

const LEFT: Keys = Keys {
    left: true,
    right: false,
    jump: false,
    up: false,
    down: false,
    sprint: false,
};
const RIGHT: Keys = Keys {
    right: true,
    left: false,
    ..LEFT
};

#[test]
fn a_newbie_lives_every_letter_by_the_card_alone() {
    for letter in Chapter::LETTERS {
        let mut newbie = Newbie::open(letter);
        newbie.pass();
        let world = &newbie.flight.world;
        let took = world.mission.as_ref().unwrap().took.unwrap();
        println!("{letter:?}: {took:.0} с\n{}", newbie.log.join("\n"));
        assert!(took < LONG, "{letter:?}: {took}");
        assert_eq!(world.deaths, 0, "{letter:?}");
        assert!(world.phantoms.is_empty() && world.ninjas.is_empty());
    }
}

/// Сегодня котик — тот, кто письмо написал: тот же, что в журнале его дома. За письмо не дают ни звёзд, ни рыбок.
#[test]
fn the_cat_becomes_the_author_of_the_letter() {
    let mut looks = Vec::new();
    for letter in Chapter::LETTERS {
        let flight = open(letter);
        let (world, land) = (&flight.world, letter.letter().unwrap());
        assert_eq!((world.land.biome, world.home), (land, HOME));
        let author = world.author().expect("у письма есть автор");
        assert!(ROLES.contains(&author.role));
        let sign = world.land.lore.crew;
        assert!(sign.contains(&author.cat), "{letter:?}");
        looks.push(author.look);
        assert_eq!(Chapter::of_letter(land), Some(letter));
        assert!(!letter.is_open(&[]) && letter.next().is_none());
        assert_eq!(letter.head(), letter_title(land as u8 - 1));
    }
    looks.dedup();
    assert_eq!(looks.len(), Chapter::LETTERS.len(), "все на одно лицо");
    for chapter in Chapter::ALL {
        assert!(chapter.letter().is_none() && chapter.head().starts_with("Глава "));
    }
}

/// Пока держат E, маяк светит. Не тот ритм — подскажут, а на третий раз поймут и так.
#[test]
fn the_lighthouse_speaks_with_flashes() {
    let mut flight = open(Chapter::Blink);
    flight.deed(Station::Tower, 3);
    flight.deed(Station::Lantern, 1);
    assert!(flight.mission().has(Station::Lantern), "{:?}", flight.said);
    flight.come(Stop::Station(Station::Flash));
    for held in [0.8, 0.1, 0.1] {
        flight.hold(held);
    }
    assert!(!flight.mission().has(Station::Flash));
    assert!(flight.told("Два раза коротко"), "{:?}", flight.said);
    for held in [0.1, 0.1] {
        flight.hold(held);
    }
    assert_eq!(flight.mission().act.tape, [false, false]);
    flight.live(3.);
    assert!(flight.mission().act.tape.is_empty(), "замолчал — сначала");
    for held in [0.1, 0.1, 0.8] {
        flight.hold(held);
    }
    assert!(flight.mission().has(Station::Flash));

    // Сперва тихо, а потом отвечают снизу.
    flight.live(1.);
    assert!(!flight.world.knock.is_shown());
    flight.live(3.);
    assert!(flight.world.knock.is_shown(), "снизу ответили");

    let mut flight = open(Chapter::Blink);
    flight.deed(Station::Tower, 3);
    flight.deed(Station::Lantern, 1);
    flight.come(Stop::Station(Station::Flash));
    for _ in 0..9 {
        flight.hold(0.1);
    }
    assert!(flight.mission().has(Station::Flash), "поняли и так");
}

/// Тень пьёт, когда отпил котик, прыгает, когда прыгнул он, и на вопрос отвечает тем же вопросом.
#[test]
fn the_shade_repeats_everything() {
    let mut flight = open(Chapter::Tea);
    for aside in [-12, -5, 20] {
        let camp = flight.world.land.camp;
        let at = center((camp.x + aside, camp.y));
        flight.world.hero.teleport(at.offset(0., -3.));
        flight.live(0.1);
    }
    assert!(flight.mission().has(Station::Herbs), "{:?}", flight.said);
    flight.deed(Station::Kettle, 1);
    flight.come(Stop::Station(Station::Sip));
    flight.hold(0.1);
    assert_eq!(flight.mission().act.count, 0, "она ещё не пришла");
    flight.live(6.);
    for count in 1..=3 {
        flight.hold(0.1);
        assert!(flight.mission().act.tea.cup > 0.);
        flight.live(2.);
        let act = &flight.mission().act;
        assert!(act.count == count || flight.mission().has(Station::Sip));
    }
    assert!(flight.mission().has(Station::Sip));

    let table = flight.world.mission.as_ref().unwrap().place(Station::Sip);
    let table = table.unwrap().x();
    flight.steer(LEFT, 0.5);
    flight.live(2.);
    let hero = flight.world.hero.position.x() - table;
    let shade = flight.mission().act.tea.shade.unwrap();
    assert!((shade.at.x() - table + hero).abs() < 2., "{hero} {shade:?}");
    let jump = Keys {
        jump: true,
        ..Keys::default()
    };
    flight.steer(jump, 0.2);
    let mut flew = false;
    for _ in 0..90 {
        flight.live(STEP);
        flew |= flight.mission().act.tea.shade.unwrap().is_flying;
    }
    assert!(flew, "и прыгает тоже");
    for _ in 0..3 {
        flight.steer(jump, 0.2);
        flight.live(1.);
    }
    flight.live(1.);
    assert!(flight.mission().has(Station::Mirror), "{:?}", flight.said);

    flight.come(Stop::Station(Station::Riddle));
    flight.hold(0.1);
    let asked = flight
        .world
        .act_speech()
        .map(|(who, speech, _)| (who, speech.text.clone()));
    let (who, question) = asked.unwrap();
    assert_eq!(who, Role::Author);
    flight.live(3.);
    let (who, answer, _) = flight.world.act_speech().unwrap();
    assert_eq!((who, &answer.text), (Role::Shade, &question));
}

/// Домики сменяются, пока не ударил молотком. Три удара — стоит, и снизу снова стучат. Все три разные, а на табличке пусто.
#[test]
fn three_houses_make_a_street() {
    let mut flight = open(Chapter::Street);
    let mut knocks = 0;
    let mut shapes = Vec::new();
    flight.live(2.);
    assert!(flight.world.knock.is_shown(), "письмо начинается со стука");
    for station in [Station::HouseOne, Station::HouseTwo, Station::HouseThree] {
        flight.live(6.);
        flight.come(Stop::Station(station));
        let shown = |flight: &Flight| {
            let houses = flight.mission().houses();
            houses
                .into_iter()
                .find(|house| house.station == station)
                .unwrap()
        };
        let offered: std::collections::BTreeSet<u8> = (0..30)
            .map(|_| {
                flight.live(0.3);
                shown(&flight).shape
            })
            .collect();
        assert_eq!(
            offered.len(),
            4 - shapes.len(),
            "те, что стоят, не повторяются"
        );
        let chosen = shown(&flight).shape;
        flight.hold(0.1);
        flight.live(2.);
        assert_eq!((shown(&flight).shape, shown(&flight).hits), (chosen, 1));
        for _ in 0..2 {
            flight.hold(0.1);
            flight.live(0.5);
        }
        assert!(flight.mission().has(station));
        shapes.push(chosen);
        flight.live(1.);
        knocks += i32::from(flight.world.knock.is_shown());
    }
    assert_eq!(knocks, 3, "не пришёл и стучит опять");
    let noon = flight.world.clock.time;
    flight.live(7.);
    flight.deed(Station::Plate, 1);
    flight.live(1.);
    let (who, speech, _) = flight.world.act_speech().unwrap();
    assert!(who == Role::Author && speech.text.contains("Имени-то я не знаю"));
    flight.live(5.);
    assert!(flight.world.clock.time > noon, "вечереет");
    flight.live(8.);
    assert!(!flight.mission().is_running(), "{:?}", flight.said);
    assert_eq!(flight.mission().houses().len(), 3);
}

/// Ветер поднимает к пещерке, с неё — к другой, а оттуда на вершину. Упасть не страшно. Гора дышит, но слышно это, только
/// когда стоишь смирно.
#[test]
fn the_wind_carries_the_flyer_to_the_top() {
    let mut flight = open(Chapter::Peak);
    let health = flight.world.hero.hp;
    for (aside, station, up, keys) in [
        (7, Station::Gust, 10, RIGHT),
        (18, Station::Cloud, 20, LEFT),
        (7, Station::Crest, 30, RIGHT),
    ] {
        flight
            .world
            .hero
            .teleport(flight.spot(aside, (up - 10).max(0)));
        flight.live(4.);
        let high = flight.spot(aside, up).y();
        let here = flight.world.hero.position.y();
        assert!((here - high).abs() < 40., "{station:?}: {here} у {high}");
        flight.steer(keys, 1.);
        flight.live(1.);
        assert!(
            flight.mission().has(station),
            "{station:?}: {:?}",
            flight.said
        );
    }
    assert_eq!(flight.mission().sway(), 0.);
    flight.deed(Station::Vista, 1);
    assert!(flight.mission().act.peak.parted() > 0.);
    flight.live(1.);
    assert!(flight.mission().sway() != 0., "гора качается");
    // Пока бегает — не слышно.
    for _ in 0..6 {
        flight.steer(LEFT, 0.25);
        flight.steer(RIGHT, 0.25);
    }
    assert_eq!(flight.mission().act.count, 0);
    flight.live(4.);
    assert_eq!(flight.mission().act.count, 1);
    // Спрыгнул: цел, и стрелка снова ведёт к ветру.
    flight.world.hero.teleport(flight.spot(2, 30));
    flight.live(6.);
    assert_eq!(flight.world.hero.hp, health);
    let wind = flight.spot(7, 2);
    let arrow = flight.world.now(true).and_then(|card| card.at).unwrap();
    assert!((arrow.x() - wind.x()).abs() < 1., "{arrow:?}");
}

/// Ядро целое — звенит. Ухо прикладывают, пока держат E, хоть с перерывами. А спросил — там внутри огонёк подплыл ближе.
#[test]
fn someone_is_alive_inside_the_core() {
    let mut flight = open(Chapter::Heart);
    flight.world.hero.teleport(flight.spot(18, -11));
    flight.live(0.5);
    assert!(flight.mission().has(Station::Descend), "{:?}", flight.said);
    flight.deed(Station::Shell, 3);
    assert!(flight.mission().has(Station::Shell));
    flight.live(0.5);
    flight.come(Stop::Station(Station::Ear));
    flight.hold(1.6);
    assert_eq!(flight.mission().act.count, 1);
    flight.live(3.);
    flight.hold(1.6);
    assert!(
        flight.mission().has(Station::Ear),
        "прежние секунды не пропали"
    );
    flight.live(1.);
    assert!(flight.world.knock.is_shown(), "стучат изнутри");
    flight.deed(Station::Shout, 1);
    let words = |flight: &Flight| {
        let (who, speech, _) = flight.world.act_speech()?;
        Some((who, speech.text.clone()))
    };
    assert_eq!(words(&flight), Some((Role::Author, "Ты кто?".into())));
    flight.live(2.5);
    assert_eq!(words(&flight).unwrap().0, Role::Core, "отвечает только эхо");
    flight.live(5.);
    assert!(flight.mission().act.ember.near > 0.9);
    flight.live(5.);
    assert!(!flight.mission().is_running());
}

/// Котята встают в хвостик по одному, а седьмая в нём — тень. Она зевает последней, а уснули все — тает.
#[test]
fn the_seventh_in_the_tail_is_a_shade() {
    let mut flight = open(Chapter::Brood);
    for (found, aside) in [-7, -14, -21, 8, 15, 22].into_iter().enumerate() {
        assert_eq!(flight.mission().act.brood.cubs.len(), found);
        flight.world.hero.teleport(flight.spot(aside, 0));
        flight.live(0.2);
    }
    let cubs = |flight: &Flight| flight.mission().act.brood.cubs.clone();
    assert!(flight.mission().has(Station::Litter), "{:?}", flight.said);
    let whole = cubs(&flight);
    assert_eq!(whole.len(), 7);
    assert_eq!(whole.last().unwrap().who, 6, "её никто не звал");

    flight.live(0.5);
    flight.hold(0.1);
    let mut yawned = Vec::new();
    for _ in 0..300 {
        flight.live(STEP);
        for cub in cubs(&flight) {
            if cub.yawn > 0. && !yawned.contains(&cub.who) {
                yawned.push(cub.who);
            }
        }
    }
    let order: Vec<u8> = whole.iter().map(|cub| cub.who).collect();
    assert_eq!(yawned, order, "зевают по очереди, тень — последней");
    flight.live(1.);
    assert!(flight.mission().has(Station::Yawn));

    flight.world.hero.teleport(flight.spot(8, 0));
    flight.steer(LEFT, 1.);
    flight.come(Stop::Station(Station::Nest));
    flight.live(4.);
    assert!(flight.mission().has(Station::Nest), "{:?}", cubs(&flight));
    flight.live(1.);
    flight.hold(3.3);
    assert!(flight.mission().has(Station::Lull));
    assert!(cubs(&flight).iter().all(|cub| cub.is_asleep));
    flight.live(3.);
    assert!(flight.mission().act.brood.melted >= 1.);
    flight.live(5.);
    assert!(!flight.mission().is_running());
}

/// Докопался до тёплого, погладил — и вздох поднял наверх. Назад в раскоп уже не упасть.
#[test]
fn the_ground_purrs_and_lifts_the_digger() {
    let mut flight = open(Chapter::Flank);
    flight.world.hero.teleport(flight.spot(9, 0));
    for _ in 0..60 {
        if flight.mission().has(Station::Pit) {
            break;
        }
        let under = flight.world.hero.position.offset(0., 16.);
        let input = Input {
            hands: Hands {
                at: under,
                dig: true,
                place: false,
            },
            ..Input::default()
        };
        for _ in 0..30 {
            flight.world.play(input);
            flight.said.append(&mut flight.world.said);
        }
    }
    assert!(flight.mission().has(Station::Pit), "{:?}", flight.said);
    let low = flight.world.hero.position.y();
    flight.live(1.);
    flight.hold(3.2);
    assert!(flight.mission().has(Station::Fur), "{:?}", flight.said);
    flight.live(4.);
    let here = flight.world.hero.position;
    assert!(
        here.y() < flight.spot(9, 1).y() && here.y() < low - 120.,
        "{here:?}"
    );
    assert!(
        !flight.mission().has(Station::Ears),
        "ещё висит над раскопом"
    );
    flight.steer(RIGHT, 1.);
    flight.live(1.);
    assert!(flight.mission().has(Station::Ears), "{:?}", flight.said);
    flight.steer(LEFT, 0.9);
    flight.live(1.5);
    assert!(flight.world.hero.position.y() < flight.spot(9, 0).y() + 8.);
}

/// Телефон позвонил на любом этапе любого письма: открыл снова — и дошёл до конца.
#[test]
fn every_letter_goes_on_after_a_break() {
    for letter in Chapter::LETTERS {
        let mut newbie = Newbie::open(letter);
        for stage in 1..letter.book().episodes.len() {
            newbie.reach(stage);
            let stage = newbie.flight.mission().stage;
            let file = decode(&encode(&newbie.flight.world.save())).unwrap();
            let world = GameWorld::open(file, PLAYER).unwrap();
            let mission = world.mission.as_ref().unwrap();
            assert_eq!((mission.chapter, mission.stage), (letter, stage));
            assert_eq!(world.home, HOME);
            newbie = Newbie::of(world);
        }
        newbie.pass();
        assert!(!newbie.flight.mission().is_running(), "{letter:?}");
    }
}

/// Телефон позвонил посреди письма: его продолжают с того же этапа.
#[test]
fn a_letter_waits_in_its_journal() {
    let mut flight = open(Chapter::Blink);
    flight.deed(Station::Tower, 3);
    flight.deed(Station::Lantern, 1);
    let file = decode(&encode(&flight.world.save())).unwrap();
    let world = GameWorld::open(file, PLAYER).unwrap();
    let mission = world.mission.as_ref().unwrap();
    assert_eq!((mission.chapter, mission.stage), (Chapter::Blink, 1));
    assert_eq!((world.home, world.author()), (HOME, flight.world.author()));
    assert_eq!(world.land.surface, flight.world.land.surface);
}

/// Прожитое письмо помнит профиль. К главам кампании оно не относится.
#[test]
fn a_lived_letter_is_not_a_chapter() {
    let mut profile = Profile::read(&Default::default());
    profile.pass(Chapter::Blink, 0);
    assert!(profile.has_passed(Chapter::Blink));
    assert_eq!(profile.next_chapter(), Some(Chapter::Postcard));
    assert_eq!(profile.laurels(), [0; 6]);
}
