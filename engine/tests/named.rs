//! Мир, у которого уже есть имя и хранитель (docs/adr/0039-answer-me.md, сорок девятый проход): вечером он поёт своё имя, сосед
//! рассказывает, как отозвался, а на стук у таблички мир отвечает. Так встречают гостя миры на сервере. В Godot они молчат.
use mur_glitch_core::{
    afar::Name as Star,
    body::center,
    catalog::balance::{DUSK_START, NIGHT_END},
    echo::song::SYLLABLES,
    godot::Variant,
    inventory::Stack,
    knock::name_song,
    math::Vec2,
    skills::Skills,
    sound::{
        tune::{Name, Tune},
        Sound,
    },
    terrain::{Biome, Lands},
    world::{
        save::{decode, encode},
        tune::Sung,
        Deed, GameWorld, Guest, Input, KeeperDuty, Player, Purse, Sower, WorldFile, STEP,
    },
    worldgen::Cell,
};

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};
const FRIEND: i64 = 77;
const MURGRAD: &str = include_str!("../../worlds/murgrad.json");
/// Все миры, где живёт сосед.
const WORLDS: [&str; 5] = [
    MURGRAD,
    include_str!("../../worlds/kosmosklon.json"),
    include_str!("../../worlds/rubber_forest.json"),
    include_str!("../../worlds/clockwork_yard.json"),
    include_str!("../../worlds/keeper_glade.json"),
];
const MEETS: &str = "Познакомься с соседом";
const KNOCKS: &str = "Постучи лапой";
const INVITES: &str = "Постучи там, где светится земля: тебе тоже отзовутся!";
const WAITS: &str = "Приходи сюда вечером: земля засветится, и тебе тоже отзовутся!";
const GLAD: &str = "Слышишь? Мир поёт! Значит, тебе тут рады.";
const HOME: &str = "А в твоём мире тоже стучат по вечерам. Отзовись и ты!";
const WATCHES: &str = "Первые ночи я присмотрю: тени тебя не тронут.";
const IN_SONG: &str = "Теперь в его песне есть и твоё имя!";

/// Котик в гостях у такого мира: что ему сказали, что говорил сосед и какие ноты пела земля.
struct Visit {
    world: GameWorld,
    said: Vec<String>,
    tale: Vec<String>,
    notes: Vec<u8>,
}

impl Visit {
    /// Утро, сосед у таблички, а котик ещё в лагере.
    fn to(pack: &str) -> Self {
        let mut world = WorldFile::read(pack).unwrap().found(31337, PLAYER);
        world.sower.nick = "Мура".into();
        world.bag.slots.fill(Stack::EMPTY);
        world.clock.time = 0.3;
        Self {
            world,
            said: Vec::new(),
            tale: Vec::new(),
            notes: Vec::new(),
        }
    }

    /// Клетка таблички соседа.
    fn post(&self) -> Cell {
        let mut cells = self.world.buildings.iter().map(|building| building.cell);
        let post = cells.find(|&cell| self.world.is_keeper_post(cell));
        post.expect("табличка на месте")
    }

    fn go(&mut self, right: i32) {
        let Cell { x, y } = self.post();
        self.world.hero.teleport(center((x + right, y)));
        self.world.hero.flying = false;
    }

    fn play(&mut self, input: Input) {
        self.world.play(input);
        self.said.append(&mut self.world.said);
        let hits = self.world.knock.strikes.iter().filter(|hit| hit.knocks);
        self.notes.extend(hits.map(|hit| hit.note));
        let (Some(keeper), Some(charter)) = (self.world.keeper(), self.world.charter()) else {
            return;
        };
        let voice = keeper.voice();
        let speech = voice.speech(voice.words(charter));
        let speech = speech.filter(|speech| speech.age < 0.5 * STEP);
        self.tale.extend(speech.map(|speech| speech.text));
    }

    fn live(&mut self, seconds: f64) {
        for _ in 0..(seconds / STEP).round() as usize {
            self.play(Input::default());
        }
    }

    fn press(&mut self) {
        let touch = Input {
            touch: true,
            ..Input::default()
        };
        self.play(touch);
        self.play(Input::default());
    }

    /// Дождаться, пока сосед скажет строчку с этими словами. Ответ — куда он при этом смотрит.
    fn listen(&mut self, words: &str) -> i32 {
        for _ in 0..(40.0 / STEP) as usize {
            self.play(Input::default());
            if self.tale.last().is_some_and(|line| line.contains(words)) {
                self.live(0.1);
                return self.world.keeper_stance().unwrap().facing;
            }
        }
        panic!("не дождались «{words}»: {:?}", self.tale);
    }

    /// Солнце садится, до сумерек ещё далеко.
    fn dusk(&mut self) {
        self.world.clock.time = DUSK_START - 0.05;
        self.forget();
    }

    fn forget(&mut self) {
        self.said.clear();
        self.tale.clear();
        self.notes.clear();
    }

    /// Что из сказанного соседом — его рассказ, а не «привет» и не «чиню».
    fn told(&self) -> Vec<&str> {
        let charter = self.world.charter().unwrap();
        let own = charter.tale();
        let after = [INVITES, WAITS, GLAD, HOME, WATCHES, IN_SONG];
        let lines = self.tale.iter().map(String::as_str);
        lines
            .filter(|line| own.contains(line) || after.contains(line))
            .collect()
    }

    fn card(&mut self) -> (String, Option<Vec2>) {
        let card = self.world.now(false).expect("карточка");
        (card.text, card.at)
    }

    /// Имя этого мира по слогам.
    fn song(&self) -> Vec<u8> {
        let hits = name_song(self.world.host_title().unwrap());
        hits.iter().map(|hit| hit.note).collect()
    }

    /// В гости приходит друг и встаёт там же, где котик.
    fn invite(&mut self) -> usize {
        self.invite_with(None)
    }

    /// Друг пришёл со словом, которое дома повторил хор.
    fn invite_with(&mut self, word: Option<Star>) -> usize {
        let at = self.world.hero.position;
        let who = self.world.join(Guest {
            uid: FRIEND,
            player: PLAYER,
            purse: Purse::default(),
            book: Lands::default(),
            album: Lands::default(),
            laurels: Default::default(),
            sower: Sower {
                nick: "Пушок".into(),
                ..Sower::default()
            },
            look: None,
            sewn: Default::default(),
            word,
            greets: Default::default(),
        });
        self.world.pass_turn(who);
        self.world.hero.teleport(at);
        self.world.pass_turn(0);
        who
    }
}

/// Слово гостя горело над этим миром. Сосед спросит о нём, когда гость сядет рядом, и больше не переспросит.
#[test]
fn the_neighbour_asks_about_the_word_that_lit_the_sky() {
    let asks = "«Лу-на-ра»! Так это твоё слово? Здесь все слышали!";
    let asked = |visit: &Visit| visit.tale.iter().filter(|line| *line == asks).count();
    let mut visit = Visit::to(MURGRAD);
    visit.live(0.1);
    visit.go(-2);
    visit.invite_with(Star::new([0, 1, 3]));
    visit.live(45.);
    assert_eq!(asked(&visit), 0, "слово ещё не горело: {:?}", visit.tale);

    visit.world.clock.time = DUSK_START + 0.005;
    visit.live(25.);
    assert!(visit
        .said
        .iter()
        .any(|line| line == "В небе слово котика Пушок: «Лу-на-ра»!"));
    // Вечером сосед первым делом зовёт постучать, а о слове спросит, когда освободится.
    (visit.world.clock.day, visit.world.clock.time) = (visit.world.clock.day + 1, 0.3);
    visit.live(20.);
    assert_eq!(asked(&visit), 1, "{:?}", visit.tale);
    visit.live(40.);
    assert_eq!(asked(&visit), 1, "второй раз не спрашивает");
    let recalls = |visit: &Visit| {
        let about = "над нами горело слово «Лу-на-ра». Его принёс котик Пушок!";
        visit.tale.iter().any(|line| line.ends_with(about))
    };
    assert!(!recalls(&visit), "только что об этом говорили");
    // А назавтра вспомнит.
    (visit.world.clock.day, visit.world.clock.time) = (visit.world.clock.day + 1, 0.3);
    visit.forget();
    visit.live(40.);
    assert!(recalls(&visit), "{:?}", visit.tale);
}

#[test]
fn a_name_is_sung_by_its_vowels() {
    let sung = |name: &str| {
        let hits = name_song(name);
        assert!(hits.iter().all(|hit| hit.knocks && hit.rings));
        // Последний слог длинный, а между слогами — шаг позывного.
        let long = hits.iter().filter(|hit| hit.is_long).count();
        assert!(long == 1 && hits.last().unwrap().is_long, "{name}");
        assert!(hits.windows(2).all(|pair| pair[1].at - pair[0].at > 0.42));
        let scale = mur_glitch_core::echo::song::SCALE;
        let steps = hits
            .iter()
            .map(|hit| scale.iter().position(|&color| color == hit.note).unwrap());
        steps.map(|step| SYLLABLES[step]).collect::<Vec<_>>()
    };
    // «Лу, На, Ми, Ра, Мур, Ля, Ви» — до, ре, ми, фа, соль, ля, си.
    assert_eq!(sung("Мурград"), ["Мур", "Лу"]);
    assert_eq!(sung("Murgrad"), ["Мур", "Лу"]);
    assert_eq!(sung("Космосклон"), ["Ми", "Мур", "Ля"]);
    assert_eq!(sung("Резиновый лес"), ["Ля", "На", "Ми", "На", "Ля"]);
    assert_eq!(sung("Заводной двор"), ["Лу", "Ми", "Мур", "Ля"]);
    assert_eq!(sung("Поляна Попрыгуна").len(), 7);
    assert_eq!(sung("Очень-очень длинное название мира").len(), 7);
    assert_eq!(sung("Мрр 7").len(), 2, "гласных нет — как у Мурграда");
}

/// Днём гость подошёл — сосед рассказал, как отозвался, и позвал вечером. Вечером мир спел своё имя, у таблички засветилась
/// земля, котик постучал — и мир ответил. Дальше никто никуда не зовёт, а постучать можно всегда.
#[test]
fn every_named_world_tells_its_story_and_sings() {
    for pack in WORLDS {
        let mut visit = Visit::to(pack);
        let title = visit.world.host_title().unwrap().to_owned();
        assert!(visit.world.sings_name(), "{title}");
        visit.live(0.1);
        let post = visit.post();
        let at = Some(center((post.x, post.y)));
        assert_eq!(visit.card(), (MEETS.into(), at), "{title}");

        visit.go(-2);
        visit.live(45.);
        let tale: Vec<String> = visit
            .world
            .charter()
            .unwrap()
            .tale()
            .into_iter()
            .map(Into::into)
            .collect();
        let lines = tale.iter().map(String::as_str);
        let whole: Vec<&str> = lines.chain([WAITS]).collect();
        assert_eq!(visit.told(), whole, "{title}");
        // Сперва «привет», а потом рассказ.
        let hello = visit.tale.iter().position(|line| line.contains("Мура"));
        let begun = visit.tale.iter().position(|line| *line == tale[0]);
        assert!(hello.is_some() && hello < begun, "{:?}", visit.tale);
        // Под последнюю строчку земля тихонько поёт.
        assert_eq!(visit.notes, visit.song(), "{title}");
        assert_eq!(visit.world.knock_spot(), None, "днём мир спит");
        assert_ne!(visit.card().0, MEETS, "{title}: уже знакомы");

        visit.dusk();
        visit.live(6.);
        let song = visit.song();
        assert_eq!(visit.notes, song, "{title}");
        let words = "Постучи там, где у таблички соседа светится земля!";
        let times = visit.said.iter().filter(|line| line.contains(words));
        assert_eq!(times.count(), 1, "{title}");
        assert_eq!(visit.told(), [""; 0], "{title}: рассказ он уже слышал");
        let spot = visit.world.knock_spot().expect(&title);
        let Cell { x, y } = spot;
        assert!((x - post.x).abs() >= 3 && (y - post.y).abs() <= 3);
        assert_eq!(visit.card(), (KNOCKS.into(), Some(center((x, y)))));

        visit.world.hero.teleport(center((x, y)));
        visit.live(0.5);
        let deed = visit.world.target(spot).map(|target| target.deed);
        assert_eq!(deed, Some(Deed::Knock), "{title}");
        let hint = visit.world.spot_hint();
        assert_eq!(hint, "[E] — постучать: мир отзовётся", "{title}");
        visit.forget();
        for _ in 0..3 {
            visit.press();
            visit.live(0.4);
        }
        visit.live(20.);
        // Земля повторила три удара и спела имя.
        assert_eq!(visit.notes, [&[0; 3][..], &song].concat(), "{title}");
        assert_eq!(visit.told(), [GLAD, IN_SONG, HOME], "{title}");
        assert!(visit
            .said
            .iter()
            .any(|line| line.contains("Свободная игра")));
        assert_ne!(visit.card().0, KNOCKS);

        // И после записи: мир помнит, с кем знаком, и больше никуда не зовёт.
        let saved = decode(&encode(&visit.world.save())).unwrap();
        visit.world = GameWorld::open(saved, PLAYER).unwrap();
        visit.world.clock.day += 1;
        visit.dusk();
        visit.go(-2);
        visit.live(12.);
        assert_eq!(visit.notes, song, "{title}: поёт каждый вечер");
        assert!(visit.told().is_empty(), "{title}");
        assert!(!visit.said.iter().any(|line| line.contains("поёт")));
        assert!(visit.world.knock_spot().is_some() && visit.card().0 != KNOCKS);
    }
}

/// Игрок пришёл сразу к вечеру: сосед рассказывает и зовёт постучать сейчас же. Постучал раньше, чем дослушал, — рассказ
/// подождёт.
#[test]
fn a_late_guest_is_invited_at_once() {
    let mut visit = Visit::to(MURGRAD);
    visit.dusk();
    visit.go(-2);
    visit.live(30.);
    let told = visit.told();
    assert_eq!((told.len(), told[3]), (4, INVITES), "{told:?}");
    assert!(visit
        .said
        .iter()
        .any(|line| line.contains("Сосед у таблички знает почему!")));

    // Начал рассказывать днём, а договорил уже вечером.
    let mut visit = Visit::to(MURGRAD);
    visit.world.clock.time = 0.51;
    visit.go(-2);
    visit.live(40.);
    assert_eq!(visit.told()[3..], [INVITES]);

    let mut visit = Visit::to(MURGRAD);
    visit.dusk();
    visit.live(4.);
    let Cell { x, y } = visit.world.knock_spot().unwrap();
    visit.world.hero.teleport(center((x, y)));
    visit.press();
    visit.live(40.);
    let told = visit.told();
    assert_eq!(told[..3], [GLAD, IN_SONG, HOME], "{told:?}");
    assert_eq!((told.len(), told[6]), (7, HOME), "стучать уже не зовут");
}

/// Мимо пробегают — он молчит, ушли посреди рассказа — замолкает и потом начинает сначала.
#[test]
fn he_tells_it_only_to_those_who_stay() {
    let mut visit = Visit::to(MURGRAD);
    visit.live(8.);
    assert!(visit.told().is_empty(), "до лагеря не докричишься");
    visit.go(-5);
    visit.live(1.2);
    visit.go(60);
    visit.live(6.);
    assert!(visit.told().is_empty(), "{:?}", visit.told());

    visit.go(-2);
    while visit.told().len() < 2 {
        visit.live(0.5);
    }
    visit.go(60);
    visit.live(20.);
    assert_eq!(visit.told().len(), 2);
    visit.forget();
    visit.go(-2);
    visit.live(40.);
    let tale = visit.world.charter().unwrap().tale();
    assert_eq!(visit.told()[..3], tale);
}

/// Автор написал одну строчку — сосед скажет её один раз, а не по кругу. Словами мир зовёт не больше трёх вечеров: потом
/// остаются свет и песня.
#[test]
fn a_short_tale_ends_and_the_evening_does_not_nag() {
    let mut file = Variant::from_json(MURGRAD).unwrap();
    let mut keeper = file.get("keeper").cloned().unwrap();
    keeper.set(
        "tale",
        ["Я постучал в ответ!"].into_iter().collect::<Variant>(),
    );
    file.set("keeper", keeper);
    let mut visit = Visit::to(&file.to_json());
    visit.go(-2);
    visit.live(60.);
    assert_eq!(visit.told(), ["Я постучал в ответ!", WAITS]);
    for evening in 1..=5 {
        visit.go(40);
        visit.world.clock.day += 1;
        visit.dusk();
        visit.live(4.);
        let calls = visit
            .said
            .iter()
            .filter(|line| line.contains("поёт своё имя"));
        assert_eq!(calls.count(), usize::from(evening <= 3), "{evening}");
        assert_eq!(visit.notes, visit.song(), "{evening}");
        let saved = decode(&encode(&visit.world.save())).unwrap();
        visit.world = GameWorld::open(saved, PLAYER).unwrap();
    }
}

/// Сосед в шахте или на стройке, а у таблички ждёт новый гость — он бросает дело и возвращается. Блоки из сумки не пропали.
#[test]
fn he_comes_home_to_a_guest() {
    let mut visit = Visit::to(MURGRAD);
    let mut away = 0;
    while away < 90 {
        visit.live(0.5);
        let duty = visit.world.keeper().unwrap().duty;
        away = match duty {
            KeeperDuty::Goes | KeeperDuty::Works => away + 1,
            _ => away,
        };
        if away > 4 && duty == KeeperDuty::Goes {
            break;
        }
    }
    let keeper = visit.world.keeper().unwrap();
    assert!(matches!(keeper.duty, KeeperDuty::Goes | KeeperDuty::Works));
    visit.world.clock.time = 0.3;
    visit.go(-2);
    visit.live(1.8);
    let duty = visit.world.keeper().unwrap().duty;
    assert!(matches!(duty, KeeperDuty::Returns | KeeperDuty::Home));
    visit.live(60.);
    assert_eq!(visit.told().len(), 4, "{:?}", visit.told());
    let keeper = visit.world.keeper().unwrap();
    assert!(!matches!(keeper.duty, KeeperDuty::Returns) || keeper.tally.trips > 1);
}

/// Вдвоём рассказ слышат оба, и мир отвечает обоим. Кто пришёл позже, тому расскажут заново. У друга мир такой же шаг в шаг.
#[test]
fn friends_hear_it_together_and_a_newcomer_hears_it_again() {
    let mut visit = Visit::to(MURGRAD);
    visit.go(-2);
    visit.invite();
    visit.live(45.);
    assert_eq!(visit.told().len(), 4);
    visit.dusk();
    visit.live(4.);
    let Cell { x, y } = visit.world.knock_spot().unwrap();
    visit.world.hero.teleport(center((x, y)));
    visit.press();
    for _ in 0..12 {
        visit.live(1.);
        let mut guest = GameWorld::from_snapshot(&visit.world.snapshot()).unwrap();
        for _ in 0..30 {
            guest.play(Input::default());
            visit.play(Input::default());
        }
        assert_eq!(guest.digest(), visit.world.digest());
    }
    visit.world.pass_turn(1);
    let card = visit.world.now(false).map(|card| card.text);
    assert!(card.is_none_or(|card| card != KNOCKS && card != MEETS));
    visit.world.pass_turn(0);

    let mut visit = Visit::to(MURGRAD);
    visit.go(-2);
    visit.live(45.);
    visit.forget();
    visit.invite();
    visit.live(45.);
    assert_eq!(visit.told().len(), 4, "новому гостю — сначала");
}

/// На странице «История» — что делать в любой час, а всё сделано — глава позади.
#[test]
fn the_journal_knows_what_comes_next() {
    let mut visit = Visit::to(MURGRAD);
    visit.live(0.1);
    let todos = |visit: &Visit| -> Vec<String> {
        let page = visit.world.story_page();
        assert_eq!((page.len(), page[0].title), (1, "Мир, который поёт"));
        page[0].todos.iter().map(|todo| todo.text.clone()).collect()
    };
    assert_eq!(todos(&visit), [MEETS, "Дождись вечера"]);
    visit.go(-2);
    visit.live(45.);
    assert_eq!(todos(&visit), ["Дождись вечера"]);
    visit.dusk();
    visit.live(4.);
    assert_eq!(todos(&visit), ["Постучи там, где светится земля"]);
    let Cell { x, y } = visit.world.knock_spot().unwrap();
    visit.world.hero.teleport(center((x, y)));
    visit.press();
    visit.live(10.);
    assert!(todos(&visit).is_empty());
}

/// Рассвело — свет у таблички гаснет. Под Godot мир с соседом молчит, как и было.
#[test]
fn it_sleeps_by_day_and_keeps_quiet_in_godot() {
    let mut visit = Visit::to(MURGRAD);
    visit.dusk();
    visit.live(4.);
    assert!(visit.world.knock_spot().is_some());
    visit.world.clock.time = NIGHT_END - 1e-6;
    visit.live(1.);
    assert_eq!(visit.world.knock_spot(), None);

    let mut visit = Visit::to(MURGRAD);
    visit.world.bell_only = true;
    visit.go(-2);
    visit.live(20.);
    visit.dusk();
    visit.live(20.);
    assert!(visit.told().is_empty() && visit.notes.is_empty());
    assert!(!visit.world.sings_name() && visit.world.story_page().is_empty());
    let cues = visit.world.ear.cues.iter();
    assert_eq!(cues.filter(|cue| cue.sound == Sound::KnockPurr).count(), 0);
    let saved = visit.world.save();
    assert_eq!(saved.get("named"), None::<&Variant>);
}

/// Старому знакомому сосед раз в день вспоминает, что тут было: строчка о котиках и строчка обо всём остальном. Назавтра —
/// другое, а рассказать нечего — молчит.
#[test]
fn an_old_friend_hears_what_happened_here() {
    let mut visit = Visit::to(MURGRAD);
    visit.go(-2);
    visit.live(45.);
    visit.forget();
    visit.live(20.);
    let is_memory = |line: &String| line.contains("Садись");
    assert!(
        !visit.tale.iter().any(is_memory),
        "сегодня он уже рассказывал"
    );

    let note = |visit: &mut Visit, day: i64, event: [&str; 3], count: i64| {
        visit.world.chronicle.note(day, event, count);
    };
    visit.world.clock.day = 21;
    visit.world.chronicle.meet(18, "Кира");
    visit.world.chronicle.meet(18, "Мура");
    note(&mut visit, 20, ["gift", "Тим", ""], 12);
    note(&mut visit, 20, ["lib", "Ёлка с огнями", ""], 1);
    visit.forget();
    visit.live(30.);
    let begun = visit.tale.iter().position(is_memory).expect("вспоминает");
    let told = &visit.tale[begun..begun + 3];
    assert_eq!(told[0], "Садись рядом, расскажу, что тут было!");
    let about = [
        "На днях к нам приходили гости. Вот кто: Кира!",
        "Вчера мне принесли блоков. Спасибо, Тим!",
    ];
    assert!(about.contains(&told[1].as_str()), "{told:?}");
    let built = "Вчера у нас появилась постройка «Ёлка с огнями». Загляни, она ";
    assert!(told[2].starts_with(built), "{told:?}");
    visit.forget();
    visit.live(30.);
    assert!(
        !visit.tale.iter().any(is_memory),
        "второй раз за день — нет"
    );

    // Завтра о котиках он вспомнит другое. О самом госте говорит ему самому.
    visit.world.clock.day = 22;
    note(&mut visit, 21, ["jump", "Мура", ""], 32);
    note(&mut visit, 21, ["gift", "Мура", ""], 5);
    note(&mut visit, 21, ["out", "Тим", "Заводной двор"], 1);
    let mut heard = Vec::new();
    for day in 22..30 {
        (visit.world.clock.day, visit.world.clock.time) = (day, 0.3);
        visit.forget();
        visit.live(30.);
        let begun = visit.tale.iter().position(is_memory).expect("вспоминает");
        heard.push(visit.tale[begun + 1].clone());
        assert!(visit.tale.iter().all(|line| !line.contains('{')));
    }
    let has = |words: &str| heard.iter().any(|line| line.contains(words));
    assert!(has("32 м, и он твой!"), "{heard:?}");
    assert!(has("твои блоки мне очень пригодились"), "{heard:?}");
    assert!(has("в мир «Заводной двор». Внутри: Тим!"), "{heard:?}");

    // Двоим он говорит не «твои», а по имени: иначе не понять, чьи.
    let who = visit.invite();
    (visit.world.clock.day, visit.world.clock.time) = (30, 0.3);
    visit.forget();
    visit.live(45.);
    (visit.world.clock.day, visit.world.clock.time) = (31, 0.3);
    visit.world.chronicle.note(30, ["gift", "Мура", ""], 5);
    for day in 31..36 {
        (visit.world.clock.day, visit.world.clock.time) = (day, 0.3);
        visit.forget();
        visit.live(30.);
        assert!(visit.tale.iter().any(is_memory), "день {day}");
        assert!(visit.tale.iter().all(|line| !line.contains("тво")));
    }
    visit.world.pass_turn(who);
    visit.world.pass_turn(0);

    // На рассвете гостю открыли окно с подарком, и соседа за ним не видно. Выбрал — сосед заговорит.
    let mut visit = Visit::to(MURGRAD);
    visit.go(-2);
    visit.live(45.);
    visit.world.chronicle.note(5, ["gift", "Тим", ""], 12);
    (visit.world.clock.day, visit.world.clock.time) = (6, NIGHT_END);
    visit.world.gifts.waits = true;
    visit.forget();
    visit.live(20.);
    assert!(!visit.tale.iter().any(is_memory), "за окном не слышно");
    visit.world.gifts.waits = false;
    visit.live(60.);
    assert!(visit.tale.iter().any(is_memory), "{:?}", visit.tale);

    // Гость, который сегодня первый раз, слышит рассказ о стуке, а не хронику.
    let mut visit = Visit::to(MURGRAD);
    visit.world.chronicle.note(1, ["gift", "Тим", ""], 12);
    visit.world.clock.day = 3;
    visit.go(-2);
    visit.live(45.);
    assert_eq!(visit.told().len(), 4);
    assert!(!visit.tale.iter().any(is_memory));
}

/// Слово, которое горело в небе, он вспоминает по слогам: чужое — с именем, а своё гость узнаёт и так. О привете от другого
/// соседа — тоже.
#[test]
fn he_remembers_the_words_in_the_sky_and_the_greetings() {
    let mut visit = Visit::to(MURGRAD);
    visit.go(-2);
    visit.live(45.);
    let word = Star::new([0, 1, 3]).unwrap().number().to_string();
    let told = [
        (
            20,
            "Тим",
            "Вчера над нами горело слово «Лу-на-ра». Его принёс котик Тим!",
        ),
        (
            41,
            "Мура",
            "Вчера над нами горело твоё слово «Лу-на-ра». Красота!",
        ),
        (
            62,
            "Тим",
            "Вчера мне привезли привет из мира «Космосклон». Спасибо, Тим!",
        ),
        (
            83,
            "Мура",
            "Вчера твой привет из мира «Космосклон» меня так обрадовал! Спасибо!",
        ),
    ];
    for (day, nick, line) in told {
        let event = if day < 50 {
            ["word", nick, &word]
        } else {
            ["greet", nick, "Космосклон"]
        };
        visit.world.chronicle.note(day, event, 1);
        (visit.world.clock.day, visit.world.clock.time) = (day + 1, 0.3);
        visit.forget();
        visit.live(30.);
        assert!(
            visit.tale.iter().any(|said| said == line),
            "{:?}",
            visit.tale
        );
    }
}

/// Рассказывает — смотрит на гостя, с какой бы стороны тот ни сел. А вспомнил о постройке — глядит в её сторону, чтобы было
/// видно, куда бежать. Замолчал — стоит, как стоял.
#[test]
fn he_looks_at_his_guest_and_at_what_he_built() {
    let mut visit = Visit::to(MURGRAD);
    visit.go(-3);
    let tale = visit.world.charter().unwrap().tale()[0].to_owned();
    assert_eq!(visit.listen(&tale), -1);
    visit.go(3);
    visit.live(0.1);
    assert_eq!(visit.world.keeper_stance().unwrap().facing, 1);
    visit.live(40.);

    // Места этих построек записаны в файле мира.
    let shelf = [
        ("Фонарная аллея", 1),
        ("Футбольное поле", -1),
        ("Ёлка с огнями", 1),
    ];
    for (day, (name, side)) in (10..).zip(shelf) {
        (visit.world.clock.day, visit.world.clock.time) = (day, 0.3);
        visit.world.chronicle = Default::default();
        visit.world.chronicle.note(day - 1, ["lib", name, ""], 1);
        visit.forget();
        let facing = visit.listen(&format!("«{name}». Загляни"));
        let way = if side < 0 {
            "она слева!"
        } else {
            "она справа!"
        };
        assert_eq!(facing, side, "{name}");
        assert!(visit.tale.last().unwrap().ends_with(way), "{name}");
        visit.live(20.);
        assert_eq!(visit.world.keeper_stance().unwrap().facing, 1);
    }
}

/// Новенького, которого первые ночи никто не замечает, сосед успокаивает: днём — когда позовёт прийти вечером, в сумерках —
/// раньше всего. Рядом с тем, кого тени уже видят, он такого не обещает.
#[test]
fn he_promises_a_newcomer_quiet_nights() {
    let mut visit = Visit::to(MURGRAD);
    visit.world.hero.quiet = 2;
    visit.go(-2);
    visit.live(45.);
    assert_eq!(visit.told()[3..], [WAITS, WATCHES]);

    let mut visit = Visit::to(MURGRAD);
    visit.world.hero.quiet = 2;
    visit.world.clock.time = DUSK_START;
    visit.go(-2);
    visit.live(45.);
    let told = visit.told();
    assert_eq!((told.len(), told[0]), (5, WATCHES));

    let mut visit = Visit::to(MURGRAD);
    visit.go(-2);
    let who = visit.invite();
    visit.world.pass_turn(who);
    visit.world.hero.quiet = 2;
    visit.world.pass_turn(0);
    visit.live(45.);
    assert_eq!(visit.told()[3..], [WAITS]);
}

/// Песня мира: сперва он сам и сосед, а постучал котик — мир ответил и поёт теперь и его. Имя остаётся в песне и после записи,
/// и без самого котика, а сменил он ник и постучал снова — звучит новый.
#[test]
fn whoever_knocks_stays_in_the_song_of_the_world() {
    let knock = |visit: &mut Visit| {
        visit.dusk();
        visit.live(4.);
        let Cell { x, y } = visit.world.knock_spot().unwrap();
        visit.world.hero.teleport(center((x, y)));
        visit.press();
        visit.live(10.);
    };
    let singers = |world: &GameWorld| -> Vec<Sung> {
        let book = world.songbook(None);
        book[0].iter().map(|(who, _)| *who).collect()
    };
    for pack in WORLDS {
        let mut visit = Visit::to(pack);
        visit.live(0.1);
        let title = visit.world.host_title().unwrap().to_owned();
        let bars = Name::called(&title).len();
        let own: Vec<Sung> = (0..bars).map(Sung::World).chain([Sung::Keeper]).collect();
        assert_eq!(singers(&visit.world), own, "{title}");
        let sign = visit.world.sung_above(Sung::World(0)).unwrap();
        assert!(sign.distance_to(center((visit.post().x, visit.post().y))) < 32.);

        knock(&mut visit);
        let me = Sung::Cat(visit.world.uid_of(0));
        let all = [&own[..], &[me]].concat();
        assert_eq!(singers(&visit.world), all, "{title}");
        let above = visit.world.sung_above(me).unwrap();
        assert!(above.distance_to(visit.world.hero.position) < 40.);
        let names: Vec<Name> = visit.world.songbook(None)[0]
            .iter()
            .map(|(_, name)| name.clone())
            .collect();
        let tune = Tune::of(&names, visit.world.tune_mood(), 0).expect("есть что спеть");
        assert!((10. ..60.).contains(&tune.long), "{title}: {}", tune.long);

        let saved = decode(&encode(&visit.world.save())).unwrap();
        let world = GameWorld::open(saved, PLAYER).unwrap();
        assert_eq!(singers(&world), all, "{title}");
        assert_eq!(world.songbook(None), visit.world.songbook(None));
    }

    // Друг постучал и ушёл: мир помнит и его. Поют его теперь у таблички соседа.
    let mut visit = Visit::to(MURGRAD);
    visit.go(-2);
    visit.invite();
    knock(&mut visit);
    visit.world.pass_turn(1);
    let at = visit.world.hero.position;
    let above = visit.world.sung_above(Sung::Cat(FRIEND)).unwrap();
    assert!(above.distance_to(at) < 40.);
    visit.world.pass_turn(0);
    let guests = |visit: &Visit| -> Vec<String> {
        let guests = visit.world.sung_guests();
        guests.map(|(_, nick)| nick.to_owned()).collect()
    };
    assert_eq!(guests(&visit), ["Мура", "Пушок"]);
    visit.world.part(FRIEND);
    visit.live(1.);
    assert_eq!(guests(&visit), ["Мура", "Пушок"]);
    let sign = visit.world.sung_above(Sung::World(0));
    assert_eq!(visit.world.sung_above(Sung::Cat(FRIEND)), sign);
    visit.world.sower.nick = "Мурзилка".into();
    visit.world.clock.day += 1;
    knock(&mut visit);
    assert_eq!(guests(&visit), ["Пушок", "Мурзилка"]);

    // В своём мире, где соседа нет, такой песни нет.
    let world = GameWorld::new(31337, Biome::Meadow, PLAYER);
    assert!(world.songbook(None).is_empty());
}
