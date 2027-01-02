//! Звезда глазами игрока (глава 6): котолёт садится, где-то стучит котёнок, его находят, дружат с ним, как он любит,
//! и везут домой его колокольчик. Что звезда делает над двором, проверяет `afar.rs`, как строят её мир — тесты
//! `worldgen::star`.
use mur_glitch_core::{
    afar::{
        pal::{chat, RUNS},
        tales::tale,
        temper, Name, Quirk, Temper, ROUND,
    },
    body::{cell_of, center, TILE},
    catalog::{Item, Tile},
    echo::song::{Shape, Song, SCALE},
    godot::Variant,
    hero::Keys,
    inventory::Stack,
    legacy_save::LegacySave,
    math::Vec2,
    paws::Hands,
    room::Fixture,
    skills::Skills,
    sound::Sound,
    terrain::Biome,
    world::{
        save::{decode, encode},
        Command, Deed, GameWorld, Input, KnockStage, Memo, Outcome, Player, Plight, Port, Record,
        Reply, Sight, StarPhase, StoryStep, Tap, PAL_LOUDEST, STEP,
    },
    worldgen::Cell,
    yard,
};

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};
const HOME: i64 = 31337;

/// Песня котёнка Мурры рассказана: дальше стучат звёзды.
fn whole_song() -> Song {
    let mut song = Song::default();
    (song.color, song.beats) = (SCALE[0], 2);
    (song.awake, song.fallen) = (true, true);
    for (i, shape) in Shape::ALL.into_iter().enumerate().take(7).skip(1) {
        song.remember(shape);
        assert!(song.learn(shape, SCALE[i], &[SCALE[i], SCALE[0], SCALE[i]]));
    }
    assert!(song.plant(SCALE[2]));
    // Хор своё слово уже услышал: вечера свободны для звёзд.
    song.said.word = Name::numbered(0);
    song
}

fn star(steps: [u8; 3]) -> Name {
    Name::new(steps).unwrap()
}

/// Котик в пути и всё, что ему сказали и что он слышал.
struct Trip {
    world: GameWorld,
    said: Vec<String>,
    heard: Vec<(Sound, Vec2, f32)>,
}

impl Trip {
    /// Дом, где звезде с таким нравом уже дали имя, а у лагеря стоит заправленный котолёт с гостинцами.
    fn new(name: Name, wanted: Temper) -> Self {
        let mut world = GameWorld::new(HOME, Biome::Meadow, PLAYER);
        world.sower.nick = "Мура".into();
        world.knock.stage = KnockStage::Done;
        world.echo.song = whole_song();
        let number = (0..ROUND).find(|&i| temper(HOME, i) == wanted).unwrap();
        world.befriend_star(name);
        // Площадка у лагеря: ровная и под открытым небом.
        let Cell { x, y } = world.land.camp;
        let pad = x + 30;
        for x in pad - 2..=pad + 2 {
            (0..=y).for_each(|y| world.set_tile(x, y, Tile::AIR.0));
            world.set_tile(x, y + 1, Tile::STONE.0);
        }
        let mut data = world.save();
        let afar = data.get_mut("game").unwrap().get_mut("afar").unwrap();
        afar.set("phase", 3);
        // С прежними звёздами уже подружились.
        afar.set("friends", (0..number as i64).collect::<Variant>());
        let voyage = data.get_mut("voyage").unwrap();
        voyage.set("rocket_cell", Cell { x: pad, y });
        voyage.set("rocket_build", 1.0);
        voyage.set("fuel", 1.0);
        let port = format!("star/{}", name.number());
        voyage.set("loaded_for", port.as_str());
        voyage.set("target", port.as_str());
        Self::open(data)
    }

    fn open(data: Variant) -> Self {
        Self {
            world: GameWorld::open(LegacySave { data }, PLAYER).unwrap(),
            said: Vec::new(),
            heard: Vec::new(),
        }
    }

    /// Звезда, на которую только что сели.
    fn landed(name: Name, wanted: Temper) -> Self {
        let mut trip = Self::new(name, wanted);
        trip.fly();
        assert_eq!(trip.world.harbour(), Port::Star(name));
        assert_eq!(trip.world.pal.as_ref().unwrap().temper, wanted);
        trip
    }

    fn play(&mut self, input: Input) {
        self.world.hero.hp = self.world.traits.max_hp;
        self.world.play(input);
        self.said.append(&mut self.world.said);
        let events: Vec<_> = self.world.voyage.events.drain(..).collect();
        self.said
            .extend(events.into_iter().map(|event| event.words(&self.world)));
        let cues = self.world.ear.cues.drain(..);
        self.heard
            .extend(cues.filter_map(|cue| Some((cue.sound, cue.at?, cue.volume))));
    }

    fn live(&mut self, seconds: f64) {
        for _ in 0..(seconds / STEP).round() as usize {
            self.play(Input::default());
        }
    }

    fn walk(&mut self, keys: Keys, seconds: f64) {
        for _ in 0..(seconds / STEP).round() as usize {
            self.play(Input {
                keys,
                ..Input::default()
            });
        }
    }

    fn press(&mut self) -> Option<Reply> {
        let at = self.world.hero.position;
        self.play(Input {
            hands: Hands {
                at,
                ..Hands::default()
            },
            touch: true,
            ..Input::default()
        });
        let reply = self.world.reply;
        self.play(Input::default());
        reply
    }

    /// Сесть в котолёт, нажать красную кнопку и дождаться посадки.
    fn fly(&mut self) {
        let hatch = self
            .world
            .voyage
            .rocket
            .as_ref()
            .expect("котолёт стоит")
            .cell;
        self.world.hero.teleport(center((hatch.x, hatch.y)));
        self.press();
        let corner = self.world.room().expect("котик в кабине").corner;
        self.world.hero.teleport(corner.offset(168., -11.));
        self.press();
        assert!(self.world.voyage.countdown.is_some(), "{:?}", self.said);
        self.said.clear();
        self.live(990. * STEP);
        assert!(self.world.voyage.flight.is_none() && !self.world.hero.indoors);
    }

    fn has(&self, words: &str) -> bool {
        self.said.iter().any(|line| line.contains(words))
    }

    fn pal(&self) -> &mur_glitch_core::world::Pal {
        self.world.pal.as_ref().unwrap()
    }

    /// Встать рядом с котёнком.
    fn meet(&mut self, right: f64) {
        let at = self.pal().at.offset(right, -11.);
        self.world.hero.teleport(at);
        self.play(Input::default());
    }

    fn says(&self) -> String {
        self.pal()
            .speech()
            .map(|speech| speech.text)
            .unwrap_or_default()
    }

    /// Встать у сундука с гостинцами. Ответ — кому там достанется E.
    fn at_the_chest(&mut self) -> Option<Deed> {
        let mut buildings = self.world.buildings.iter();
        let chest = buildings.find(|building| building.chest.is_some());
        let Cell { x, y } = chest.expect("сундук у котолёта").cell;
        self.world.hero.teleport(center((x, y)).offset(0., -3.));
        self.live(0.1);
        let target = self.world.target(Cell { x: 0, y: 0 });
        target.map(|target| target.deed)
    }

    /// Подружились: колокольчик у котика, а котёнок рассказывает свою строчку.
    fn check_friend(&mut self) {
        let name = self.world.star_name().unwrap();
        assert!(self.pal().is_friend, "{:?}", self.said);
        assert_eq!(self.world.afar.phase, StarPhase::Found);
        assert!(self.has(&format!("Колокольчик «{}» теперь у тебя", name.title())));
        assert_eq!(self.says(), self.pal().temper.joy());
    }

    /// Взять с собой всё, что может понадобиться: иначе у котолёта карточка зовёт к сундуку.
    fn pack(&mut self) {
        for item in [Item::LOG, Item::LAMP, Item::APPLE] {
            let world = &mut self.world;
            world.bag.add(&world.catalog, Stack::new(item, 2));
        }
    }

    fn card(&mut self) -> (String, String) {
        let card = self.world.now(false).expect("карточка есть всегда");
        (card.text, card.detail)
    }

    /// Что просит страница истории в журнале: здесь на ней одна звезда.
    fn page(&self) -> String {
        let page = self.world.story_page();
        assert_eq!(page.len(), 1, "{page:?}");
        page[0].todos[0].text.clone()
    }

    fn reopened(&self) -> Self {
        let file = encode(&self.world.save());
        Self::open(decode(&file).unwrap().data)
    }
}

/// Сказка, строчка и место в хороводе для звезды, до которой уже подружились с `count`.
fn line(count: usize) -> &'static str {
    tale(count / ROUND).lines[count % ROUND]
}

#[test]
fn a_rocket_lands_on_a_star_with_treats_in_a_chest() {
    let name = star([4, 3, 0]);
    let mut trip = Trip::new(name, Temper::Sweet);
    assert_eq!(trip.world.course(), Some(Port::Star(name)));
    let visited = trip.world.voyage.visited.clone();
    let day = trip.world.clock.day;
    trip.fly();
    let pack = "Возьми гостинцы с собой";
    assert_eq!((trip.page(), trip.card().0), (pack.into(), pack.into()));
    let world = &trip.world;
    assert!(world.is_star() && !world.is_served());
    assert_eq!(
        (world.land.biome, world.land.seed),
        (name.land(), name.seed())
    );
    assert!(trip.has(&format!("Это звезда «{}»", name.title())));
    assert!(trip.has(Quirk::Sunny.words()), "{:?}", trip.said);
    assert!(!trip.has("каски"), "одёжка гор тут ни при чём");
    assert_eq!(world.voyage.visited, visited, "звезда — не край");
    assert_eq!(world.clock.day, day);
    // Гостинцы ждут у котолёта, а сам он готов обратно.
    let rocket = world.voyage.rocket.as_ref().unwrap();
    assert_eq!(
        (rocket.fuel, rocket.hold),
        (1., Some(Port::Land(Biome::Meadow)))
    );
    assert_eq!(world.launch_hitch(), None);
    let chest = world
        .buildings
        .iter()
        .find_map(|building| building.chest.as_ref());
    let slots = chest.expect("сундук у котолёта").slots;
    let count = |item| {
        slots
            .iter()
            .filter(|slot| slot.item == item)
            .map(|slot| slot.count)
            .sum::<u32>()
    };
    let gifts = [(Item::LOG, 12), (Item::LAMP, 2), (Item::APPLE, 4)];
    assert_eq!(gifts.map(|(item, _)| count(item)), [12, 2, 4]);
    // Взял с собой всего понемногу — и карточка зовёт искать.
    for (item, all) in gifts {
        assert_eq!(trip.card().0, pack);
        trip.world
            .bag
            .add(&trip.world.catalog, Stack::new(item, all));
    }
    let seek = "Найди, кто стучит";
    assert_eq!((trip.page(), trip.card().0), (seek.into(), seek.into()));
    // Никто, кроме котёнка, тут не живёт.
    trip.live(5.);
    let world = &trip.world;
    assert!(world.phantoms.is_empty() && world.ninjas.is_empty() && world.birds.is_empty());
    assert!(!world.has_fair() && world.next_letter().is_none());
}

/// Вещи в кабине стоят вплотную, а котик — у щитка с баком. Палец трогает ту, на которую показал, а до кресла у дверцы
/// лапа не достанет. E же достаётся вещи, к которой ведёт карточка, и рамка стоит на ней самой.
#[test]
fn inside_the_cabin_the_card_points_at_the_thing_itself() {
    let mut trip = Trip::new(star([4, 3, 0]), Temper::Rascal);
    let rocket = trip.world.voyage.rocket.as_ref().unwrap().cell;
    trip.world.hero.teleport(center((rocket.x, rocket.y)));
    trip.press();
    let corner = trip.world.room().expect("котик в кабине").corner;
    let place = |column: f64| corner.offset((column + 0.5) * TILE, -11.);
    let [chair, map, gauge, button] = [4., 8., 9., 10.].map(place);
    let handles = |world: &GameWorld| match world.target(Cell { x: 0, y: 0 }) {
        Some(target) => match target.deed {
            Deed::Handle(thing) => thing.kind,
            deed => panic!("{deed:?}"),
        },
        None => panic!("котик у щитка"),
    };

    // Груз в трюме, бак полон: дело за красной кнопкой, хоть щиток и ближе.
    trip.world.hero.teleport(gauge.offset(3., 0.));
    trip.live(0.1);
    let card = trip.world.now(false).unwrap();
    assert_eq!(card.text, "Жми красную кнопку!");
    assert_eq!(
        (card.at, handles(&trip.world)),
        (Some(button), Fixture::Button)
    );
    assert!(trip.world.room_words().unwrap().contains("красная кнопка"));

    // Звезде ответили в сумерках, она ждёт имени, а лететь пока некуда: дело за картой.
    trip.world.afar.phase = StarPhase::Hears;
    let mut data = trip.world.save();
    let afar = data.get_mut("game").unwrap().get_mut("afar").unwrap();
    afar.set("answered", trip.world.clock.day);
    data.get_mut("voyage").unwrap().set("loaded_for", "");
    let mut trip = Trip::open(data);
    trip.world.clock.time = 0.85;
    trip.world.hero.teleport(center((rocket.x, rocket.y)));
    trip.press();
    trip.world.hero.teleport(gauge.offset(-3., 0.));
    trip.live(0.1);
    let card = trip.world.now(false).unwrap();
    assert_eq!(card.text, "Открой карту в котолёте");
    assert_eq!((card.at, handles(&trip.world)), (Some(map), Fixture::Map));
    // Днём звёзд не видно, и E снова у того, что ближе.
    trip.world.clock.time = 0.3;
    assert_eq!(handles(&trip.world), Fixture::Gauge);

    // Шар на экране карты — на две клетки выше лапок.
    let globe = map.offset(0., -37.);
    assert_eq!(trip.world.tap(globe, false), Some(Tap::Use));
    assert_eq!(trip.world.tap(chair, false), Some(Tap::Far));
    trip.play(Input {
        hands: Hands {
            at: globe,
            ..Hands::default()
        },
        touch: true,
        points: true,
        ..Input::default()
    });
    let (thing, _) = trip.world.handled.expect("палец тронул вещь");
    assert_eq!(thing.kind, Fixture::Map);
}

/// Кто недавно гостил во дворе, вспоминает об этом первым делом, а дальше говорит, как всегда.
#[test]
fn a_friend_remembers_his_visit() {
    let name = star([4, 3, 0]);
    let trip = Trip::landed(name, Temper::Rascal);
    let mut data = trip.world.save();
    data.get_mut("game")
        .unwrap()
        .get_mut("pal")
        .unwrap()
        .set("friend", true);
    let greeting = |data: Variant| {
        let mut trip = Trip::open(data);
        trip.live(0.1);
        trip.meet(10.);
        trip.press();
        let first = trip.says();
        trip.live(0.5);
        trip.press();
        trip.press();
        (first, trip.says())
    };
    let usual = greeting(data.clone());
    assert_eq!(usual.0, chat(Temper::Rascal, 0));
    let mut horn = Variant::Nil;
    horn.set("next", 5);
    horn.set("last", name.number());
    horn.set("visits", 1);
    let afar = data.get_mut("game").unwrap().get_mut("afar").unwrap();
    afar.set("horn", horn);
    let visited = greeting(data);
    assert!(visited.0.starts_with("А я у тебя в гостях был!"));
    assert_eq!(visited.1, usual.1);
}

/// Вечный полдень и вечная полночь держат солнце, а часы дома идут.
#[test]
fn the_sun_of_a_star_may_stand_still() {
    for (quirk, is_night) in [(3, false), (5, true)] {
        let mut trip = Trip::landed(star([6, quirk, 1]), Temper::Rascal);
        for _ in 0..4 {
            trip.world.clock.time = (trip.world.clock.time + 0.25) % 1.;
            trip.live(0.1);
            assert_eq!(trip.world.clock.is_night(), is_night);
        }
        // И после загрузки.
        let trip = trip.reopened();
        assert_eq!(trip.world.clock.is_night(), is_night);
        assert_eq!(trip.world.star_name(), Some(star([6, quirk, 1])));
    }
}

/// Причуда меняет котика, пока он на звезде, и не дольше.
#[test]
fn a_quirk_stays_on_its_star() {
    let leap = |trip: &mut Trip| {
        let floor = trip.world.hero.position.y();
        let mut top = floor;
        for i in 0..90 {
            let jump = i < 30;
            trip.play(Input {
                keys: Keys {
                    jump,
                    ..Keys::default()
                },
                ..Input::default()
            });
            top = top.min(trip.world.hero.position.y());
        }
        floor - top
    };
    let mut plain = Trip::landed(star([6, 3, 1]), Temper::Rascal);
    let usual = leap(&mut plain);
    for quirk in [0, 6] {
        let mut trip = Trip::landed(star([6, quirk, 1]), Temper::Rascal);
        let high = leap(&mut trip);
        assert!(high > usual * 1.5, "{high} против {usual}");
        assert_eq!(trip.world.traits.world_fall_damage, 0.);
        let mut trip = trip.reopened();
        assert!(leap(&mut trip) > usual * 1.5, "и после загрузки");
        trip.fly();
        assert_eq!(trip.world.harbour(), Port::Land(Biome::Meadow));
        let traits = &trip.world.traits;
        assert_eq!((traits.world_gravity, traits.world_jump), (1., 1.));
        assert_eq!(traits.world_fall_damage, 1.);
    }
}

/// Стук слышно от самого котолёта: с его стороны и тем громче, чем ближе. Карточка говорит то же словами.
#[test]
fn a_knock_leads_to_the_one_who_knocks() {
    let mut trip = Trip::landed(star([3, 2, 5]), Temper::Homebody);
    trip.pack();
    let (at, side) = {
        let at = trip.pal().at;
        (at, (at.x() - trip.world.hero.position.x()).signum())
    };
    let mut louder = 0;
    let mut last = f32::NEG_INFINITY;
    for away in [70., 45., 30., 20., 14.] {
        let here = at.offset(-side * away * TILE, -11.);
        let ground = f64::from(trip.world.land.surface[(here.x() / TILE) as usize]) * TILE;
        trip.world.hero.teleport(Vec2::new(here.x(), ground - 11.));
        trip.heard.clear();
        trip.live(9.);
        let knocks = trip
            .heard
            .iter()
            .filter(|(sound, ..)| matches!(sound, Sound::KnockDing | Sound::KnockDong));
        let knocks: Vec<_> = knocks.copied().collect();
        assert!(
            knocks.len() >= 3,
            "за девять секунд он стучит хоть раз: {away}"
        );
        let hero = trip.world.hero.position;
        for (_, from, volume) in knocks {
            assert!((from.x() - hero.x()) * side > 0., "{away}: сторона верная");
            assert!(from.distance_to(hero) <= 421., "{away}: слышно");
            assert!(volume >= last, "{away}: тише не стало");
            last = volume;
        }
        let card = trip.world.now(false).unwrap();
        assert_eq!(
            (card.text.as_str(), card.need),
            ("Найди, кто стучит", PAL_LOUDEST)
        );
        assert!(card.have > louder, "{away}: {} после {louder}", card.have);
        louder = card.have;
        if away < 60. {
            let is_hot = card.detail.starts_with("Теплее") || card.detail.starts_with("Горячо");
            assert!(is_hot, "{away}: {}", card.detail);
        }
    }
    // Пошёл не туда.
    trip.world
        .hero
        .teleport(at.offset(-side * 40. * TILE, -200.));
    trip.live(8.);
    let (_, detail) = trip.card();
    assert!(detail.starts_with("Холоднее"), "{detail}");
}

/// Плашку внизу занимает то, что у котика в лапе, поэтому «Теплее!» и «Холоднее…» говорит и сама карточка. А стоит
/// котик на месте — там снова имя звезды.
#[test]
fn the_card_itself_says_warmer_or_colder() {
    let mut trip = Trip::landed(star([3, 2, 5]), Temper::Homebody);
    trip.pack();
    let at = trip.pal().at;
    let side = (at.x() - trip.world.hero.position.x()).signum();
    // Что скажет карточка, пока котик девять секунд стоит на новом месте: стучат за это время дважды.
    let mut moods = |away: f64| {
        let place = at.offset(-side * away * TILE, -200.);
        trip.world.hero.teleport(place);
        let mut moods = Vec::new();
        for _ in 0..90 {
            trip.live(0.1);
            moods.push(trip.world.now(false).unwrap().title);
        }
        moods.dedup();
        moods
    };
    moods(60.);
    for (away, mood) in [(40., "Теплее!"), (55., "Холоднее…")] {
        let name = "Звезда «Ра-ми-ля»";
        let said = moods(away);
        assert!(said.ends_with(&[mood.into(), name.into()]), "{said:?}");
    }
}

/// В горах темно, обрывы высокие, а мешок с гостинцами остался бы внизу. Звезда подхватывает котика: он не засыпает,
/// сколько бы раз ни упал. А дома с такой высоты он бы уснул.
#[test]
fn a_star_catches_a_falling_cat() {
    let fall = |world: &mut GameWorld| {
        let at = world.hero.position;
        let column = (at.x() / TILE) as i32;
        let ground = f64::from(world.land.surface[column as usize]) * TILE;
        world.hero.teleport(Vec2::new(at.x(), ground - 45. * TILE));
        let mut plights = Vec::new();
        for _ in 0..240 {
            world.play(Input::default());
            plights.extend(world.plight.take());
        }
        plights
    };
    let mut trip = Trip::landed(star([4, 3, 0]), Temper::Sweet);
    trip.pack();
    // После посадки котика какое-то время ничто не берёт.
    trip.live(8.);
    for _ in 0..3 {
        assert_eq!(fall(&mut trip.world), [Plight::Caught]);
        assert!(!trip.world.hero.is_dead());
    }
    assert_eq!(trip.world.bag.count_of(Item::APPLE), 2);

    let mut home = GameWorld::new(HOME, Biome::Meadow, PLAYER);
    let aside = home.land.camp.x - 60;
    home.hero.teleport(center((aside, 5)));
    assert_eq!(fall(&mut home), [Plight::Fell]);
}

/// Не находится — карточка сама показывает где.
#[test]
fn a_lost_guest_gets_an_arrow() {
    let mut trip = Trip::landed(star([3, 2, 5]), Temper::Homebody);
    trip.pack();
    assert_eq!(trip.world.now(false).unwrap().at, None);
    trip.live(80.);
    let card = trip.world.now(false).unwrap();
    assert!(card.at.is_some(), "{card:?}");
}

#[test]
fn a_digger_waits_under_the_ground() {
    let mut trip = Trip::landed(star([1, 4, 2]), Temper::Digger);
    let at = trip.pal().at;
    let ground = f64::from(trip.world.land.surface[(at.x() / TILE) as usize]) * TILE;
    trip.world.hero.teleport(Vec2::new(at.x(), ground - 11.));
    trip.live(0.2);
    assert_eq!(trip.says(), Temper::Digger.plea());
    assert_eq!(trip.card().0, "Докопайся до него");
    trip.press();
    assert!(!trip.pal().is_friend, "сквозь землю не дотянуться");
    // Прокопал колодец — и спрыгнул к нему.
    let (x, top) = ((at.x() / TILE) as i32, (ground / TILE) as i32);
    for y in top..(at.y() / TILE) as i32 {
        trip.world.set_tile(x, y, Tile::AIR.0);
    }
    trip.live(1.5);
    trip.press();
    trip.check_friend();
}

/// По спирали когтеточки залезают прыжками с места.
#[test]
fn a_climber_waits_on_the_top_of_his_post() {
    let mut trip = Trip::landed(star([1, 4, 2]), Temper::Climber);
    let floor = trip.world.land.den.unwrap().floor();
    let seat = trip.pal().at;
    assert_eq!(floor.y() - seat.y(), 91.);
    trip.world.hero.teleport(floor.offset(4., -11.));
    trip.live(0.3);
    assert_eq!(trip.says(), Temper::Climber.plea());
    trip.press();
    assert!(!trip.pal().is_friend, "снизу не достать");
    // С зажатым «вверх» котик хватается за уступ, как на крышах домов.
    let up = Keys {
        up: true,
        ..Keys::default()
    };
    for _ in 0..4 {
        trip.walk(Keys { jump: true, ..up }, 0.4);
        trip.walk(up, 0.5);
        trip.live(0.2);
    }
    let feet = trip.world.hero.position.y() + 11.;
    assert!(
        (feet - seat.y()).abs() < 1.,
        "котик наверху: {feet} и {}",
        seat.y()
    );
    trip.press();
    trip.check_friend();
}

#[test]
fn a_rascal_runs_three_times_and_gets_tired() {
    let mut trip = Trip::landed(star([4, 1, 6]), Temper::Rascal);
    for run in 0..RUNS {
        trip.live(3.);
        let before = trip.pal().at;
        trip.meet(-40.);
        assert!(trip.pal().runs(), "{run}: сорвался с места");
        assert_eq!(trip.card().0, "Догони его");
        trip.press();
        assert!(!trip.pal().is_friend);
        trip.live(3.);
        assert!(!trip.pal().runs(), "{run}: добежал");
        let after = trip.pal().at;
        assert!((after.x() - before.x()).abs() > 4. * TILE, "{run}: убежал");
        let (x, y) = ((after.x() / TILE) as i32, (after.y() / TILE) as i32);
        assert!(
            trip.world.cells.solid(trip.world.cells.tile(x, y)),
            "{run}: стоит на земле"
        );
        assert!(!trip.world.cells.solid(trip.world.cells.tile(x, y - 1)));
    }
    let tired = "Лапки у него устали: больше не убежит";
    assert_eq!(trip.card(), ("Подойди к нему".into(), tired.into()));
    trip.meet(-20.);
    assert!(!trip.pal().runs(), "лапки устали");
    trip.press();
    trip.check_friend();
}

#[test]
fn a_sweet_tooth_makes_friends_over_a_treat() {
    let mut trip = Trip::landed(star([5, 0, 5]), Temper::Sweet);
    trip.world.bag.slots.fill(Stack::EMPTY);
    trip.meet(-20.);
    let nowhere = Cell { x: 0, y: 0 };
    assert_eq!(
        trip.world.target(nowhere).map(|target| target.deed),
        Some(Deed::Pal)
    );
    trip.press();
    assert!(!trip.pal().is_friend);
    assert_eq!(trip.says(), Temper::Sweet.plea());
    // Угощать нечем — карточка ведёт к сундуку с гостинцами.
    assert_eq!(trip.card().0, "Возьми гостинец из сундука");
    assert_eq!(trip.at_the_chest(), Some(Deed::Open));
    trip.meet(-20.);
    trip.world.bag.slots[3] = Stack::new(Item::APPLE, 2);
    let treat = "Гостинец уже с тобой: подойди и угости";
    assert_eq!(trip.card(), ("Угости его".into(), treat.into()));
    trip.press();
    trip.check_friend();
    assert_eq!(trip.world.bag.count_of(Item::APPLE), 1);
}

/// Рюкзак к звёздам полон почти у каждого. Гостинцы брать некуда — карточка просит освободить место, а не зовёт к
/// сундуку снова и снова.
#[test]
fn a_full_bag_makes_room_for_the_treats() {
    let mut trip = Trip::landed(star([5, 0, 5]), Temper::Sweet);
    trip.world.bag.slots.fill(Stack::new(Item::STONE, 99));
    let crammed = "Освободи место в рюкзаке";
    let how = "Рюкзак полон: сложи лишнее в этот сундук";
    assert_eq!(trip.card(), (crammed.into(), how.into()));
    trip.meet(-20.);
    trip.press();
    assert_eq!(trip.card().0, crammed);
    trip.world.bag.slots[3] = Stack::EMPTY;
    assert_eq!(trip.card().0, "Возьми гостинец из сундука");
}

/// Нашёл котёнка, пошёл к сундуку за бревном и закрыл игру: назавтра карточка помнит, чего он ждёт.
#[test]
fn a_kitten_once_found_is_not_lost_again() {
    let mut trip = Trip::landed(star([2, 6, 4]), Temper::Homebody);
    trip.world.bag.slots.fill(Stack::EMPTY);
    trip.meet(-40.);
    let wish = trip.card();
    assert_eq!(wish.0, "Возьми брёвна из сундука");
    trip.at_the_chest();
    let mut trip = trip.reopened();
    trip.live(0.1);
    assert_eq!(trip.card(), wish);
}

#[test]
fn a_homebody_needs_a_roof() {
    let mut trip = Trip::landed(star([2, 6, 4]), Temper::Homebody);
    trip.meet(-40.);
    trip.press();
    assert_eq!(trip.says(), Temper::Homebody.plea());
    // Крыша получится из любого блока, а бревно лучше всего. Рамка карточки стоит там, куда его положить.
    trip.world.bag.slots.fill(Stack::EMPTY);
    trip.world.bag.slots[2] = Stack::new(Item::STONE, 5);
    assert_eq!(trip.world.now(false).unwrap().paw, Some(Item::STONE));
    trip.world.bag.slots[7] = Stack::new(Item::LOG, 3);
    // Что котик взял сам, из того и строит.
    trip.world.bag.hold(Item::STONE);
    assert_eq!(trip.world.now(false).unwrap().paw, Some(Item::STONE));
    trip.world.bag.hold(Item::LOG);
    let Cell { x, y } = trip.world.land.den.unwrap().cell;
    for (i, x) in (x - 1..=x + 1).enumerate() {
        assert!(!trip.pal().is_friend, "крыша ещё не вся");
        assert_eq!(trip.world.pal_roof(), i as u32);
        let card = trip.world.now(false).unwrap();
        assert_eq!((card.have, card.paw), (i as u32, Some(Item::LOG)));
        assert_eq!(cell_of(card.at.unwrap()), (x, y - 2));
        trip.world.set_tile(x, y - 2, Tile::LOG.0);
        trip.live(0.5);
    }
    trip.check_friend();
}

#[test]
fn a_singer_knows_his_name() {
    let name = star([4, 6, 0]);
    let mut trip = Trip::landed(name, Temper::Singer);
    let sing = |trip: &mut Trip, name| {
        let is_his = trip.world.fulfil(Command::SingToPal(name)) == Outcome::Is(true);
        trip.said.append(&mut trip.world.said);
        is_his
    };
    assert!(!sing(&mut trip, name), "издалека не слышно");
    trip.meet(-20.);
    assert_eq!(trip.press(), Some(Reply::Sings));
    assert!(!sing(&mut trip, star([4, 6, 1])));
    assert!(trip.says().starts_with("Красиво"), "{}", trip.says());
    assert!(sing(&mut trip, name));
    trip.check_friend();
    assert!(!sing(&mut trip, name), "дважды не дружат");
}

#[test]
fn a_silent_one_is_afraid_of_the_dark() {
    let mut trip = Trip::landed(star([0, 5, 3]), Temper::Silent);
    let Cell { x, y } = trip.world.land.den.unwrap().cell;
    assert!(!trip.world.is_pal_lit());
    trip.meet(-20.);
    assert!(trip.has("поставь рядом лампу"));
    trip.press();
    assert_eq!(trip.says(), "…");
    trip.live(1.);
    assert!(!trip.pal().is_friend);
    // Лампу ставят не на него, а рядом: туда и показывает рамка.
    trip.world.bag.slots[7] = Stack::new(Item::LAMP, 1);
    let card = trip.world.now(false).unwrap();
    assert_eq!(
        (card.text.as_str(), card.paw),
        ("Посвети ему", Some(Item::LAMP))
    );
    let (column, row) = cell_of(card.at.unwrap());
    assert!(row == y && (1..=2).contains(&(column - x).abs()));
    assert_eq!(Tile(trip.world.cells.tile(column, row)), Tile::AIR);
    trip.world.set_tile(column, row, Tile::LIGHT_CRYSTAL.0);
    trip.live(0.5);
    assert!(trip.world.is_pal_lit());
    trip.check_friend();
}

/// Туда, обратно и снова в гости: колокольчик на дереве, а друг помнит котика.
#[test]
fn a_friend_waits_for_you_to_come_again() {
    let name = star([5, 0, 5]);
    let mut trip = Trip::landed(name, Temper::Sweet);
    let count = trip.world.afar.count();
    trip.world
        .set_tile(trip.world.land.camp.x, 20, Tile::GLASS.0);
    trip.world.bag.slots[3] = Stack::new(Item::APPLE, 1);
    trip.meet(-20.);
    trip.press();
    trip.check_friend();
    // Дослушали: строчка сказки, подарок и слух о соседе.
    let mut told = vec![trip.says()];
    while !trip.says().is_empty() {
        trip.live(0.5);
        trip.press();
        if told.last() != Some(&trip.says()) {
            told.push(trip.says());
        }
    }
    let next = temper(HOME, count + 1);
    for words in [line(count), name.keepsake().name(), next.rumour()] {
        assert!(
            told.iter().any(|line| line.contains(words)),
            "{words}: {told:?}"
        );
    }
    assert_eq!(trip.card().0, "Вези колокольчик домой");
    assert_eq!(trip.page(), "Вези колокольчик домой");
    // Сундук с гостинцами — у самой дверцы, но он уже не нужен: E зовёт в котолёт.
    assert_eq!(trip.at_the_chest(), Some(Deed::Enter));

    trip.fly();
    assert_eq!(trip.world.harbour(), Port::Land(Biome::Meadow));
    assert_eq!(trip.world.voyage.visited, [Biome::Meadow]);
    let bell = yard::bell_center(trip.world.land.camp);
    trip.world.hero.teleport(bell.offset(-6., 0.));
    trip.live(0.2);
    trip.press();
    assert_eq!(trip.world.afar.count(), count + 1);
    assert_eq!(trip.world.afar.round().last(), Some(&name));

    // Снова в гости: мир звезды стоит, как его оставили, а новый колокольчик не нужен.
    let mut trip = trip.reopened();
    assert!(trip.world.can_fly(name_port(name)));
    let _ = trip.world.set_course(name_port(name));
    let rocket = trip.world.voyage.rocket.as_mut().unwrap();
    (rocket.fuel, rocket.hold) = (1., Some(name_port(name)));
    trip.fly();
    assert_eq!(trip.world.star_name(), Some(name));
    assert_eq!(trip.page(), "Лети домой");
    assert_eq!(
        trip.world.cells.tile(trip.world.land.camp.x, 20),
        Tile::GLASS.0
    );
    assert!(trip.pal().is_friend);
    trip.meet(-20.);
    trip.press();
    assert_eq!(trip.says(), Temper::Sweet.greeting());
    assert_eq!(trip.world.afar.count(), count + 1);
    assert_ne!(trip.world.afar.phase, StarPhase::Found);
}

/// «Запись прогона» летит с котиком: где он, до чего дошёл и что ещё ждёт дома.
#[test]
fn the_record_follows_to_the_star() {
    let name = star([5, 0, 5]);
    let title = name.title();
    let mut trip = Trip::new(name, Temper::Sweet);
    let news = |trip: &mut Trip| {
        let memos = trip.world.take_memos().into_iter();
        let steps = memos.filter_map(|memo| match memo {
            Memo::Story(step) => Some(step),
            _ => None,
        });
        steps.collect::<Vec<_>>()
    };
    let tale = |trip: &Trip| Record::tale(&trip.world).unwrap();
    news(&mut trip);
    let home = tale(&trip);
    assert!(home.starts_with("росток взят, "), "{home}");
    assert!(home.ends_with(&format!(", звезда «{title}» ждёт в гости")));

    trip.fly();
    assert_eq!(news(&mut trip), [StoryStep::AfarVisit]);
    let [place, _] = Record::head(&trip.world);
    assert_eq!(
        place,
        format!("мир: звезда «{title}», день 1, номер {HOME}")
    );
    // О стуке снизу помнит только дом.
    let far = tale(&trip);
    assert!(far.starts_with("цветок раскрылся, "), "{far}");
    assert!(far.ends_with(&format!(", с котёнком звезды «{title}» ещё не подружился")));
    let mut record = Record::new(&mut trip.world);
    for _ in 0..120 {
        record.step(&mut trip.world, &Sight::default());
    }
    let summary = record.summary(&trip.world);
    assert!(
        summary.contains(&format!("| звезда «{title}» · ")),
        "{summary}"
    );

    trip.meet(-20.);
    assert_eq!(news(&mut trip), [StoryStep::AfarFound]);
    trip.world.bag.slots[3] = Stack::new(Item::APPLE, 1);
    trip.press();
    trip.check_friend();
    assert_eq!(news(&mut trip), [StoryStep::AfarFriend]);
    let bell = format!(", колокольчик «{title}» ещё не на дереве");
    assert!(tale(&trip).ends_with(&bell));
}

fn name_port(name: Name) -> Port {
    Port::Star(name)
}

/// Не подружились — не беда: улетели домой, а он ждёт там же и так же.
#[test]
fn a_shy_guest_may_fly_home_and_try_again() {
    let name = star([4, 1, 6]);
    let mut trip = Trip::landed(name, Temper::Rascal);
    trip.live(3.);
    trip.meet(-40.);
    trip.live(3.);
    let at = trip.pal().at;
    trip.fly();
    assert_eq!(trip.world.afar.phase, StarPhase::Named);
    assert!(trip.world.can_fly(name_port(name)), "дорога открыта");
    let _ = trip.world.set_course(name_port(name));
    let rocket = trip.world.voyage.rocket.as_mut().unwrap();
    (rocket.fuel, rocket.hold) = (1., Some(name_port(name)));
    trip.fly();
    assert_eq!(trip.pal().at, at, "ждёт там, куда добежал");
    assert!(!trip.pal().is_friend);
}
