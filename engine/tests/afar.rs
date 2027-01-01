//! Глава 6 «Звёзды стучат» глазами игрока: вечером мигает звезда, ей отвечают, дают имя, летят к ней, находят
//! котёнка и вешают его колокольчик на Большое дерево. Имена, нравы и сказки проверяют тесты `afar`.
use mur_glitch_core::{
    afar::{tales::tale, temper, Name, Temper, ROUND},
    catalog::{
        balance::{DUSK_START, NIGHT_END},
        Item,
    },
    echo::song::{Shape, Song, SCALE},
    godot::Variant,
    inventory::Stack,
    knock::Hit,
    legacy_save::LegacySave,
    math::Vec2,
    paws::Hands,
    skills::Skills,
    sound::Sound,
    state::State,
    terrain::Biome,
    world::{
        Answer, Command, GameWorld, Input, KnockStage, Memo, Outcome, Player, Port, Record,
        SightOffer, SightSpot, StarPhase as Phase, StoryStep, STEP,
    },
    worldgen::house::Kind,
    yard,
};

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};
const MORNING: f64 = 0.3;
const NIGHT: f64 = 0.85;

/// Котёнок Мурры знает все семь имён, а в новом мире растёт семечко: дальше стучат звёзды.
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

/// Двор, где ждут звёзд, и всё, что котику сказали и что он слышал.
struct Yard {
    world: GameWorld,
    said: Vec<String>,
    heard: Vec<(Sound, f64)>,
    hits: Vec<Hit>,
    /// Ярче всего звезда мигнула вот так.
    shone: f64,
}

impl Yard {
    fn new() -> Self {
        let mut world = GameWorld::new(31337, Biome::Meadow, PLAYER);
        world.sower.nick = "Мура".into();
        world.bag.slots.fill(Stack::EMPTY);
        world.clock.time = MORNING;
        world.knock.stage = KnockStage::Done;
        world.echo.song = whole_song();
        let mut yard = Self::with(world);
        yard.come_to_bell();
        yard
    }

    fn with(world: GameWorld) -> Self {
        let mut yard = Self {
            world,
            said: Vec::new(),
            heard: Vec::new(),
            hits: Vec::new(),
            shone: 0.,
        };
        yard.live(0.1);
        yard
    }

    fn come_to_bell(&mut self) {
        let bell = yard::bell_center(self.world.land.camp);
        self.world.hero.teleport(bell.offset(-6., 0.));
    }

    fn play(&mut self, input: Input) {
        self.world.hero.hp = self.world.traits.max_hp;
        self.world.play(input);
        self.said.append(&mut self.world.said);
        self.hits.extend(&self.world.knock.strikes);
        self.shone = self.shone.max(self.world.star_light());
        let cues = self.world.ear.cues.drain(..);
        self.heard
            .extend(cues.map(|cue| (cue.sound, cue.pitch.low.into())));
    }

    fn live(&mut self, seconds: f64) {
        for _ in 0..(seconds / STEP).round() as usize {
            self.play(Input::default());
        }
    }

    fn press_at(&mut self, at: Vec2) {
        let hands = Hands {
            at,
            ..Hands::default()
        };
        self.play(Input {
            hands,
            touch: true,
            ..Input::default()
        });
        self.play(Input::default());
    }

    fn press(&mut self) {
        let at = yard::bell_center(self.world.land.camp);
        self.press_at(at);
    }

    fn forget(&mut self) {
        self.said.clear();
        self.heard.clear();
        self.hits.clear();
        self.shone = 0.;
    }

    /// Сумерки следующего дня.
    fn next_evening(&mut self) {
        self.world.clock.day += 1;
        self.world.clock.time = DUSK_START;
        self.forget();
        self.live(0.6);
    }

    fn has(&self, words: &str) -> bool {
        self.said.iter().any(|line| line.contains(words))
    }

    /// Ритм ударов, которые звенели или мигали.
    fn rhythm(&self, fits: impl Fn(&Hit) -> bool) -> Vec<bool> {
        let hits = self.hits.iter().filter(|hit| fits(hit));
        hits.map(|hit| hit.is_long).collect()
    }

    fn phase(&self) -> Phase {
        self.world.afar.phase
    }

    fn temper(&self, number: usize) -> Temper {
        temper(self.world.home, number)
    }

    /// Войти к Звёздочке и дать звезде имя.
    fn name(&mut self, name: Name) -> bool {
        if !self.world.hero.indoors {
            let mut lots = self.world.land.houses.iter();
            let lot = lots.find(|lot| lot.house.kind == Kind::Stars).unwrap();
            let door = f64::from(lot.cell.x * 16) + lot.house.door + 11.;
            let door = Vec2::new(door, f64::from(lot.cell.y * 16 - 12));
            self.world.hero.teleport(door);
            self.live(0.1);
            self.press_at(door);
        }
        assert!(self.world.hero.indoors, "котик в обсерватории");
        let is_named = self.world.fulfil(Command::NameStar(name)) == Outcome::Is(true);
        self.said.append(&mut self.world.said);
        is_named
    }

    /// Выйти на улицу и вернуться к колокольчику.
    fn go_home(&mut self) {
        let threshold = self.world.room().expect("котик в гостях").threshold();
        self.world.hero.position = threshold;
        self.press_at(threshold);
        assert!(!self.world.hero.indoors);
        self.come_to_bell();
    }

    fn reopened(&self) -> Self {
        let data = self.world.save();
        Self::with(GameWorld::open(LegacySave { data }, PLAYER).unwrap())
    }
}

fn star(number: i64) -> Name {
    Name::numbered(number).unwrap()
}

/// По сети имя звезды приходит любым. Ступеней в гамме семь, а обезьянка прислала сто двадцать вторую — и игра на ней упала.
#[test]
fn a_name_from_the_network_is_sung_or_is_not_a_name() {
    let mut bytes = Vec::new();
    let named = Command::NameStar(Name::new([1, 2, 6]).unwrap());
    named.write(&mut bytes);
    assert_eq!(Command::read(&mut &bytes[..]), Some(named));
    for wrong in [[122, 178, 69], [0, 0, 7]] {
        let last = bytes.len() - wrong.len();
        bytes[last..].copy_from_slice(&wrong);
        assert_eq!(Command::read(&mut &bytes[..]), None, "{wrong:?}");
    }
}

/// Пока семечко не посажено, вечером тихо звенит старый позывной.
#[test]
fn stars_knock_only_after_the_seed_is_planted() {
    let mut yard = Yard::new();
    yard.world.echo.song.gift = 0;
    yard.next_evening();
    yard.live(3.);
    assert_eq!(yard.phase(), Phase::Quiet);
    assert_eq!(yard.rhythm(|hit| hit.rings), [false, false, true]);
    assert_eq!(yard.shone, 0.);
}

#[test]
fn a_star_blinks_its_own_rhythm_and_below_it_is_quiet() {
    let mut yard = Yard::new();
    yard.next_evening();
    yard.live(5.);
    assert_eq!(yard.phase(), Phase::Calls);
    let own = yard.temper(0).rhythm();
    assert_eq!(yard.rhythm(|hit| hit.rings && hit.shines), own);
    assert_eq!(yard.rhythm(|hit| hit.knocks), [], "снизу тихо");
    assert!(yard.shone > 0.9, "{}", yard.shone);
    assert!(yard.has("в небе мигает звезда"));
    assert!(yard.has("Она тоже стучит"), "Пушок тоже видит");
    assert_eq!(yard.world.bell_hint(), Some("[E] — ответить звезде"));
    assert!(yard.world.knock_waits());
}

/// Словами зовёт три вечера, а мигает, сколько понадобится.
#[test]
fn a_star_waits_as_long_as_it_takes() {
    let mut yard = Yard::new();
    let mut spoken = 0;
    for _ in 0..6 {
        yard.next_evening();
        yard.live(5.);
        assert_eq!(
            yard.rhythm(|hit| hit.shines).len(),
            3,
            "мигает каждый вечер"
        );
        spoken += usize::from(!yard.said.is_empty());
    }
    assert_eq!(spoken, 3);
    // После загрузки зовёт ещё раз: пока не играли, забылось, что это мигает.
    let mut yard = yard.reopened();
    assert_eq!(yard.phase(), Phase::Calls);
    yard.come_to_bell();
    yard.next_evening();
    assert!(yard.has("Звезда опять стучит"));
}

#[test]
fn a_star_repeats_any_rhythm_and_signs() {
    let mut yard = Yard::new();
    yard.next_evening();
    yard.live(5.);
    yard.forget();
    for _ in 0..4 {
        yard.press();
        yard.live(0.3);
    }
    assert_eq!(yard.phase(), Phase::Hears);
    yard.live(9.);
    let own = yard.temper(0).rhythm();
    let mut answer = vec![false, false, false, true];
    answer.extend(own);
    assert_eq!(
        yard.rhythm(|hit| hit.shines),
        answer,
        "повторила и подписалась"
    );
    assert_eq!(yard.rhythm(|hit| hit.knocks), []);
    assert!(yard.has("Звезда повторила твой стук!"));
    assert!(yard.has("Загляни ночью в телескоп"));
    assert!(yard.world.can_name_star());
    // Дальше отвечают оба: и снизу, и с неба.
    yard.forget();
    yard.press();
    yard.live(4.);
    assert_eq!(yard.rhythm(|hit| hit.shines && hit.knocks), [true]);
}

/// Котик живёт далеко — отвечает лапой там, где светится земля.
#[test]
fn a_paw_far_from_the_yard_will_do() {
    let mut yard = Yard::new();
    let x = yard.world.land.camp.x - 130;
    let ground = f64::from(yard.world.land.surface[x as usize]) * 16.;
    let far = Vec2::new(f64::from(x * 16 + 8), ground - 11.);
    yard.world.hero.teleport(far);
    yard.next_evening();
    yard.live(6.);
    assert!(yard.has("звезда увидит"));
    let spot = yard.world.knock_spot().expect("земля светится");
    let at = Vec2::new(f64::from(spot.x * 16 + 8), f64::from(spot.y * 16 + 8));
    yard.world.hero.teleport(at.offset(0., -3.));
    yard.press_at(at);
    assert_eq!(yard.phase(), Phase::Hears);
}

#[test]
fn a_name_is_given_at_the_telescope_and_only_once() {
    let mut yard = Yard::new();
    let name = star(231);
    assert!(!yard.name(name), "звезда ещё не стучала");
    yard.go_home();
    yard.next_evening();
    yard.live(5.);
    assert!(!yard.name(name), "ей ещё не ответили");
    yard.go_home();
    yard.press();
    yard.live(6.);
    yard.world.clock.time = NIGHT;
    let outside = yard.world.fulfil(Command::NameStar(name));
    assert_eq!(outside, Outcome::Is(false), "имя дают у линзы");
    assert!(yard.name(name));
    assert_eq!(
        (yard.phase(), yard.world.afar.name()),
        (Phase::Named, Some(name))
    );
    assert!(yard.has(&format!("Звезда «{}» загорелась", name.title())));
    assert!(!yard.name(star(5)), "имя уже есть");
    let pages: Vec<_> = yard.world.chronicle.pages("", true).collect();
    let words = format!("Звезда получила имя «{}» — Мура", name.title());
    assert!(pages.iter().any(|(_, lines)| lines.contains(&words)));
    // Имя пережило перезапуск, а вечером колокольчик звенит уже по его нотам.
    let mut yard = yard.reopened();
    assert_eq!(yard.world.afar.name(), Some(name));
    yard.come_to_bell();
    yard.next_evening();
    yard.live(5.);
    let notes: Vec<u8> = yard.hits.iter().map(|hit| hit.note).collect();
    assert_eq!(notes, name.notes());
    assert!(!yard.has("везда"), "и слов больше нет: {:?}", yard.said);
}

/// Ответили — звезду видно в телескоп. Ночью ей придумывают имя, а с именем на неё ставят курс.
#[test]
fn a_star_is_on_the_map_since_it_answered() {
    let mut yard = Yard::new();
    let stars = |yard: &Yard| {
        let sights = yard.world.sights().into_iter();
        sights
            .filter_map(|spot| match spot {
                SightSpot::Star(name) => Some(name),
                SightSpot::Land(_) | SightSpot::Cradle => None,
            })
            .collect::<Vec<_>>()
    };
    yard.next_evening();
    yard.live(5.);
    assert_eq!(stars(&yard), [], "ей ещё не ответили");
    yard.press();
    yard.live(6.);
    assert_eq!(stars(&yard), [None]);
    let nameless = SightSpot::Star(None);
    yard.world.clock.time = MORNING;
    assert_eq!(
        yard.world.sighting(nameless).offer,
        None,
        "днём звёзд не видно"
    );
    yard.world.clock.time = NIGHT;
    let sighting = yard.world.sighting(nameless);
    assert_eq!(
        (sighting.name.as_str(), sighting.offer),
        ("Без имени", Some(SightOffer::Name))
    );

    let name = star(231);
    assert!(yard.name(name));
    assert_eq!(stars(&yard), [Some(name)]);
    let sighting = yard.world.sighting(SightSpot::Star(Some(name)));
    assert_eq!(sighting.name, name.title());
    assert_eq!(sighting.offer, Some(SightOffer::Fly));
    let cargo = "Груз для котолёта: бревно 12, фонарь 2, яблоко 4";
    assert_eq!(sighting.cargo, cargo);
    assert!(
        yard.world.course() != Some(Port::Star(name)),
        "сам собой курс не меняется"
    );
    let answer = yard.world.set_course(name_port(name));
    assert_eq!(answer, Answer::Course(name_port(name)));
    let words = answer.words(&yard.world);
    assert!(words.contains(&name.title()), "{words}");
    assert_eq!(yard.world.destination(), None, "звезда — не край");
    let [head, _] = yard.world.course_words();
    assert_eq!(head, format!("К звезде «{}»", name.title()));
    let list: Vec<_> = yard
        .world
        .voyage
        .cargo
        .iter()
        .map(|line| (line.item, line.need))
        .collect();
    assert_eq!(list, [(Item::LOG, 12), (Item::LAMP, 2), (Item::APPLE, 4)]);
    // Стрелками доски до неё тоже доходят, и курс живёт в файле.
    let yard = yard.reopened();
    assert_eq!(yard.world.course(), Some(name_port(name)));
    assert_ne!(yard.world.turn_course(1), Some(name_port(name)));
    let far = yard.world.can_fly(name_port(star(5)));
    assert!(!far, "к чужой звезде дороги нет");
}

fn name_port(name: Name) -> Port {
    Port::Star(name)
}

/// Имена есть у всех голосов, а слова хор ещё не слышал: первый вечер — его, и звезда подождёт до завтра.
#[test]
fn on_the_evening_of_the_choir_the_star_waits_till_tomorrow() {
    let mut yard = Yard::new();
    yard.world.echo.song.said = Default::default();
    let title = |yard: &mut Yard| yard.world.now(false).map(|card| card.title.to_string());
    let called = "У озера запели все семь голосов сразу.";

    yard.next_evening();
    yard.live(20.);
    assert!(yard.has(called), "{:?}", yard.said);
    assert!(yard.shone == 0. && yard.world.afar.phase == Phase::Quiet);
    assert_eq!(title(&mut yard).as_deref(), Some("Луминара"));

    // К озеру не пошли — звезда больше не ждёт, а хор зовёт только тех, к кому ещё не стучат.
    yard.next_evening();
    yard.live(20.);
    assert!(yard.shone > 0. && !yard.has(called), "{:?}", yard.said);
    assert_eq!(title(&mut yard).as_deref(), Some("Звёзды стучат"));
}

/// Карточка «Сейчас» ведёт от стука до колокольчика на дереве, шаг за шагом.
#[test]
fn the_card_leads_from_the_knock_to_the_tree() {
    let mut yard = Yard::new();
    let name = star(231);
    let card = |yard: &mut Yard| {
        let card = yard.world.now(false).expect("карточка есть всегда");
        (card.title.to_string(), card.text, card.detail)
    };
    let evening = |yard: &mut Yard, text: &str| {
        let (title, shown, detail) = card(yard);
        assert_eq!((title.as_str(), shown.as_str()), ("Звёзды стучат", text));
        detail
    };
    yard.next_evening();
    yard.live(5.);
    evening(&mut yard, "Ответь звезде");
    yard.press();
    yard.live(0.5);
    evening(&mut yard, "Ответь звезде"); // Она ещё повторяет: дослушаем.
    yard.live(6.);
    let detail = evening(&mut yard, "Загляни в телескоп Звёздочки");
    assert!(detail.contains("имени"), "{detail}");
    assert!(yard.name(name));
    yard.go_home();
    // Днём карточка вспоминает о звезде сама и ведёт к линзе — выбрать курс.
    yard.world.clock.day += 1;
    yard.world.clock.time = MORNING;
    let mut seen = String::new();
    for _ in 0..160 {
        yard.live(0.5);
        let (title, _, detail) = card(&mut yard);
        if title == "Звёзды стучат" {
            seen = detail;
            break;
        }
    }
    assert!(seen.contains(&name.title()), "{seen}");
    yard.world.set_course(name_port(name));
    yard.live(0.5);
    assert_ne!(
        card(&mut yard).0,
        "Звёзды стучат",
        "дальше ведёт карточка котолёта"
    );
    // Подружились и вернулись: колокольчик ждёт дерева, и днём тоже.
    yard.world.befriend_star(name);
    yard.live(0.5);
    evening(&mut yard, "Повесь колокольчик на дерево");
    yard.press();
    yard.live(0.5);
    assert_eq!(yard.world.afar.count(), 1);
    assert_ne!(card(&mut yard).0, "Звёзды стучат");
}

/// Подружились — колокольчик вешают на дерево, а назавтра стучит следующая звезда.
#[test]
fn a_bell_hangs_on_the_tree_and_the_next_star_knocks() {
    let mut yard = Yard::new();
    for number in 0..ROUND + 1 {
        let name = star(40 * number as i64 + 3);
        yard.next_evening();
        yard.live(22.);
        assert_eq!(yard.phase(), Phase::Calls, "звезда {number}");
        let own = yard.temper(number).rhythm();
        assert_eq!(yard.rhythm(|hit| hit.shines), own);
        let (first, song) = yard.hits.split_at(own.len());
        assert!(first.iter().all(|hit| hit.shines), "сперва стучит звезда");
        assert!(song.iter().all(|hit| hit.bell > 0), "а за ней поют друзья");
        assert_eq!(song.len(), 3 * number);
        if number > 0 {
            assert!(yard.has(&format!(
                "Стучит новая звезда: «{}»",
                yard.temper(number).sound()
            )));
        }
        yard.world.befriend_star(name);
        assert!(yard.world.knock_waits());
        assert_eq!(
            yard.world.bell_hint(),
            Some("[E] — повесить колокольчик звезды")
        );
        yard.forget();
        yard.come_to_bell();
        yard.press();
        assert_eq!(
            (yard.phase(), yard.world.afar.count()),
            (Phase::Quiet, number + 1)
        );
        assert!(yard.has(&format!("Колокольчик «{}» висит", name.title())));
        assert_eq!(yard.has("сложилась"), number + 1 == ROUND);
        if number + 1 == ROUND {
            assert!(yard.has(tale(0).title));
            assert_eq!(yard.world.afar.round().len(), ROUND);
        }
        yard.live(24.);
    }
    // Восьмой начинает новый хоровод.
    assert_eq!(yard.world.afar.round(), [star(283)]);
    let yard = yard.reopened();
    assert_eq!(yard.world.afar.count(), ROUND + 1);
}

/// Чем больше друзей, тем длиннее вечерняя песня. Звезда уже отстучала — отвечают ей сразу, не дослушав.
#[test]
fn a_star_is_answered_over_the_song_of_the_friends() {
    let mut yard = Yard::new();
    let mut data = yard.world.save();
    let mut afar = Variant::Nil;
    afar.set("friends", (0..ROUND as i64 - 1).collect::<Variant>());
    data.get_mut("game").unwrap().set("afar", afar);
    yard = Yard::with(GameWorld::open(LegacySave { data }, PLAYER).unwrap());
    yard.come_to_bell();
    yard.next_evening();
    assert_eq!(yard.world.bell_hint(), Some("Тс-с… слушай!"));
    yard.press();
    assert_eq!(yard.phase(), Phase::Calls, "она ещё стучит");
    yard.live(3.);
    assert_eq!(yard.world.bell_hint(), Some("[E] — ответить звезде"));
    let songs = |yard: &Yard| yard.hits.iter().filter(|hit| hit.bell > 0).count();
    let sung = songs(&yard);
    assert!((1..18).contains(&sung), "друзья поют: {sung}");
    yard.press();
    assert_eq!(yard.phase(), Phase::Hears);
    yard.live(8.);
    assert_eq!(songs(&yard), sung, "и замолкают, пока говорит она");
    assert!(yard.has("Звезда повторила твой стук!"));
}

/// «Запись прогона» видит каждый шаг знакомства, и каждый — один раз.
#[test]
fn the_record_hears_every_step() {
    let mut yard = Yard::new();
    let news = |yard: &mut Yard| {
        let memos = yard.world.take_memos().into_iter();
        let steps = memos.filter_map(|memo| match memo {
            Memo::Story(step) => Some(step),
            _ => None,
        });
        steps.collect::<Vec<_>>()
    };
    let tale = |yard: &Yard| {
        let words = Record::tale(&yard.world).unwrap();
        words.rsplit(", ").next().unwrap().to_string()
    };
    news(&mut yard);
    assert_eq!(tale(&yard), "семечко у рощи посажено");
    for _ in 0..2 {
        yard.next_evening();
        yard.live(5.);
    }
    assert_eq!(news(&mut yard), [StoryStep::AfarCall]);
    assert_eq!(tale(&yard), "звезда стучит и ждёт ответа");
    yard.press();
    yard.live(6.);
    assert_eq!(news(&mut yard), [StoryStep::AfarAnswer]);
    assert_eq!(tale(&yard), "звезда ждёт имени");
    let name = star(231);
    let title = name.title();
    assert!(yard.name(name));
    assert_eq!(news(&mut yard), [StoryStep::AfarName]);
    assert_eq!(tale(&yard), format!("звезда «{title}» ждёт в гости"));
    yard.go_home();
    yard.world.befriend_star(name);
    let bell = format!("колокольчик «{title}» ещё не на дереве");
    assert_eq!(tale(&yard), bell);
    // Шесть друзей уже есть: этот колокольчик — седьмой, и сказка складывается. Дальше — театр: тесты `theater`.
    let mut data = yard.world.save();
    let afar = data.get_mut("game").unwrap().get_mut("afar").unwrap();
    afar.set("friends", (0..ROUND as i64 - 1).collect::<Variant>());
    let mut last = Yard::with(GameWorld::open(LegacySave { data }, PLAYER).unwrap());
    last.come_to_bell();
    news(&mut last);
    yard.press();
    last.press();
    assert_eq!(news(&mut yard), [StoryStep::AfarBell]);
    assert_eq!(tale(&yard), "друзей среди звёзд 1");
    assert_eq!(news(&mut last), [StoryStep::AfarBell]);
    assert_eq!(tale(&last), "сказка ждёт в кукольном театре");
}

/// Сверка с Godot, сервер и чужой край звёзд не слышат.
#[test]
fn elsewhere_stars_are_silent() {
    let mut yard = Yard::new();
    yard.world.bell_only = true;
    yard.next_evening();
    yard.live(3.);
    assert_eq!(yard.phase(), Phase::Quiet);
    let mut world = GameWorld::new(31337, Biome::Snow, PLAYER);
    world.echo.song = whole_song();
    world.knock.stage = KnockStage::Done;
    let mut snow = Yard::with(world);
    snow.next_evening();
    snow.live(3.);
    assert_eq!(snow.phase(), Phase::Quiet);
}

/// Старый файл звёзд не знает, а испорченный не роняет игру.
#[test]
fn a_torn_file_keeps_what_makes_sense() {
    let mut yard = Yard::new();
    let data = yard.world.save();
    assert!(data.get("game").unwrap().get("afar").is_none());
    yard.world.befriend_star(star(7));
    let mut data = yard.world.save();
    let afar = data.get_mut("game").unwrap().get_mut("afar").unwrap();
    afar.set("name", 999);
    let world = GameWorld::open(LegacySave { data }, PLAYER).unwrap();
    assert_eq!(
        (world.afar.phase, world.afar.name()),
        (Phase::Hears, None),
        "имени нет — его дадут ещё раз"
    );
    assert!(NIGHT_END < MORNING);
}
