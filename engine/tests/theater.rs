//! Театр в конце сказки: когда он приходит, как идёт и что после него меняется. Куклы в кадре и не вылезают из
//! балаганчика — тоже здесь.
use mur_glitch_core::{
    aerial::{Site, Voice, FRAME_AROUND},
    afar::{
        tales::{tale, TALES},
        Name, ROUND,
    },
    canvas::Canvas,
    catalog::Rgba,
    echo::song::{Shape, Song, SCALE},
    godot::Variant,
    inventory::Stack,
    legacy_save::LegacySave,
    math::Vec2,
    paws::Hands,
    skills::Skills,
    sound::Sound,
    terrain::Biome,
    theater::{Act, Booth, OwnTale, Show, HALF, MIDDLE},
    world::{
        Command, Deed, GameWorld, Input, KnockStage, Memo, Outcome, Player, Record, Speaker,
        StarPhase, StoryStep, REPLAY_HITCHES, STEP,
    },
    worldgen::Cell,
    yard,
};

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};
const DAY: f64 = 0.3;
const PURRS: &str = "Земля тихонько мурлычет";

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

fn star(number: usize) -> Name {
    Name::numbered(number as i64 * 47 % Name::COUNT).unwrap()
}

/// Двор под Большим деревом, всё, что котику сказали, что он слышал и что говорили в театре.
struct Yard {
    world: GameWorld,
    said: Vec<String>,
    heard: Vec<Sound>,
    lines: Vec<(Speaker, String)>,
    /// Сколько раз прозвенели колокольчики на дереве.
    bells: usize,
}

impl Yard {
    /// На дереве висят колокольчики стольких друзей, а ещё один, если нужно, — в лапах.
    fn new(friends: usize, holds: bool) -> Self {
        Self::at(31337, friends, holds)
    }

    /// То же в мире с этим зерном.
    fn at(seed: i64, friends: usize, holds: bool) -> Self {
        let mut world = GameWorld::new(seed, Biome::Meadow, PLAYER);
        world.sower.nick = "Мура".into();
        world.bag.slots.fill(Stack::EMPTY);
        world.clock.time = DAY;
        world.knock.stage = KnockStage::Done;
        world.echo.song = whole_song();
        let mut data = world.save();
        let mut afar = Variant::Nil;
        let names = (0..friends).map(|i| star(i).number());
        afar.set("friends", names.collect::<Variant>());
        data.get_mut("game").unwrap().set("afar", afar);
        let mut world = GameWorld::open(LegacySave { data }, PLAYER).unwrap();
        if holds {
            world.befriend_star(star(friends));
        }
        Self::with(world)
    }

    fn with(world: GameWorld) -> Self {
        let mut yard = Self {
            world,
            said: Vec::new(),
            heard: Vec::new(),
            lines: Vec::new(),
            bells: 0,
        };
        yard.live(0.1);
        yard
    }

    fn reopened(&self) -> Self {
        let data = self.world.save();
        Self::with(GameWorld::open(LegacySave { data }, PLAYER).unwrap())
    }

    fn play(&mut self, input: Input) {
        self.world.hero.hp = self.world.traits.max_hp;
        self.world.play(input);
        self.said.append(&mut self.world.said);
        let strikes = self.world.knock.strikes.iter();
        self.bells += strikes.filter(|hit| hit.bell > 0).count();
        self.heard
            .extend(self.world.ear.cues.drain(..).map(|cue| cue.sound));
        if let Some((who, speech)) = self.world.afar.theater.speech() {
            let last = self.lines.last().map(|(_, words)| words);
            if last != Some(&speech.text) {
                self.lines.push((who, speech.text));
            }
        }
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

    /// Нажать E там, где стоит котик.
    fn press(&mut self) {
        self.press_at(self.world.hero.position);
    }

    fn site(&self) -> Site {
        self.world.aerial.site.expect("театр у дерева")
    }

    /// Встать рядом с Киром.
    fn come(&mut self) {
        let at = self.site().seat(Voice::Kir);
        self.world.hero.teleport(at.offset(12., -1.));
        self.play(Input::default());
    }

    fn leave(&mut self) {
        let at = self.world.spawn;
        self.world.hero.teleport(at);
        self.live(0.1);
    }

    /// Утро следующего дня.
    fn next_morning(&mut self) {
        self.world.clock.day += 1;
        self.world.clock.time = DAY;
        self.live(1.);
    }

    /// Досмотреть до конца. Столько секунд это заняло.
    fn watch(&mut self) -> f64 {
        let mut seconds = 0.;
        while self.world.afar.theater.is_on() {
            self.live(0.1);
            seconds += 0.1;
            assert!(seconds < 90., "сказка затянулась");
        }
        seconds
    }

    /// Попросить у доски улик сказку этого хоровода.
    fn ask(&mut self, round: u16) -> bool {
        self.world.fulfil(Command::ReplayTale(round)) == Outcome::Is(true)
    }

    fn act(&self) -> Option<Act> {
        self.world.playbill().map(|bill| bill.act)
    }

    fn told(&self, words: &str) -> usize {
        self.said.iter().filter(|line| line.contains(words)).count()
    }

    fn card(&mut self) -> (String, String) {
        let card = self.world.now(false).expect("карточка есть всегда");
        (card.title.to_string(), card.text)
    }

    fn chronicle(&self, words: &str) -> usize {
        let pages = self.world.chronicle.pages("", true);
        let lines = pages.flat_map(|(_, lines)| lines);
        lines.filter(|line| line.contains(words)).count()
    }
}

/// Всё, что скажут за одну сказку, по порядку.
fn script(round: usize) -> Vec<(Speaker, String)> {
    let tale = tale(round);
    let mut lines = vec![(Speaker::Radist(Voice::Tim), tale.title)];
    lines.extend((0..ROUND).map(|i| (Speaker::Guest(i), tale.lines[i])));
    lines.extend([
        (Speaker::Radist(Voice::Kir), "Ура! А ещё раз расскажете?"),
        (
            Speaker::Radist(Voice::Tim),
            "Конец! А в небе ещё много звёзд, и каждая стучит по-своему.",
        ),
    ]);
    lines
        .into_iter()
        .map(|(who, words)| (who, words.into()))
        .collect()
}

#[test]
fn it_comes_with_the_seventh_bell() {
    let mut yard = Yard::new(ROUND - 1, true);
    assert!(yard.world.aerial.site.is_some(), "Тим и Кир уже здесь");
    let lights = yard.world.lights.count();
    assert_eq!((yard.world.theater_round(), yard.act()), (None, None));
    let bell = yard::bell_center(yard.world.land.camp);
    yard.world.hero.teleport(bell.offset(-6., 0.));
    yard.press_at(bell);
    assert_eq!(yard.world.afar.count(), ROUND);
    assert_eq!(
        yard.told("Сказка «Куда укатился красный клубок?» сложилась!"),
        1
    );
    yard.live(1.);
    assert_eq!(yard.world.theater_round(), Some(0));
    assert_eq!(yard.act(), Some(Act::Closed), "пока никто не подошёл");
    assert_eq!(yard.world.theater_guests().count(), 0);
    assert_eq!(
        yard.world.lights.count(),
        lights,
        "лампа от антенны теперь светит сцене"
    );
    let card = ("Звёзды стучат".into(), "Посмотри сказку в театре".into());
    assert_eq!(yard.card(), card);
}

/// Подошёл — и представление идёт само, а досмотреть его можно, ничего не нажимая.
#[test]
fn it_plays_from_the_title_to_the_end() {
    let mut yard = Yard::new(ROUND, false);
    yard.leave();
    yard.live(3.);
    assert!(!yard.world.afar.theater.is_on(), "издалека его не начинают");
    yard.come();
    assert_eq!(yard.act(), Some(Act::Closed));
    // Пока идёт сказка, карточка молчит. А ночью тени важнее.
    assert!(yard.world.now(false).is_none(), "уже смотрит");
    let time = std::mem::replace(&mut yard.world.clock.time, 0.9);
    assert!(yard.world.now(false).is_some());
    yard.world.clock.time = time;
    let mut acts = Vec::new();
    let mut seconds = 0.;
    while yard.world.afar.theater.is_on() {
        yard.live(0.1);
        seconds += 0.1;
        let act = yard.act().unwrap();
        if acts.last() != Some(&act) {
            acts.push(act);
        }
        if let (Act::Line(line), true) = (act, yard.world.playbill().unwrap().age < 1.) {
            let speaks: Vec<_> = yard.world.theater_guests().map(|cat| cat.speaks).collect();
            let only: Vec<_> = (0..ROUND).map(|i| i == line).collect();
            assert_eq!(speaks, only, "{act:?}");
        }
    }
    let mut expected = vec![Act::Closed, Act::Opens];
    expected.extend((0..ROUND).map(Act::Line));
    expected.extend([Act::Picture, Act::Closed]);
    assert_eq!(acts, expected);
    assert_eq!(yard.lines, script(0));
    assert!((30. ..75.).contains(&seconds), "{seconds}");
    assert_ne!(yard.card().1, "Посмотри сказку в театре", "и снова дела");
}

/// Гости — те самые друзья, по порядку хоровода. Сидят на земле и смотрят на сцену.
#[test]
fn the_guests_are_friends_and_sit_on_the_grass() {
    let mut yard = Yard::new(ROUND, false);
    yard.come();
    yard.live(3.);
    let guests: Vec<_> = yard.world.theater_guests().collect();
    let names: Vec<_> = guests.iter().map(|guest| guest.name).collect();
    assert_eq!(names, (0..ROUND).map(star).collect::<Vec<_>>());
    let stage = yard.site().root().x() + MIDDLE;
    for guest in &guests {
        let below = guest.at.offset(0., 1.);
        let (x, y) = (below.x() as i32 / 16, below.y() as i32 / 16);
        let cells = &yard.world.cells;
        assert!(cells.solid(cells.tile(x, y)), "{guest:?}");
        assert!(!cells.solid(cells.tile(x, y - 1)), "{guest:?}");
        let ahead = stage - guest.at.x();
        assert!(ahead * f64::from(guest.facing) > 0., "{guest:?}");
        assert!(guest.age > 0.);
    }
    let landed = yard
        .heard
        .iter()
        .filter(|&&sound| sound == Sound::KnockDing);
    assert_eq!(landed.count(), ROUND, "каждый звенит своим именем");
}

#[test]
fn the_key_turns_the_page() {
    let mut yard = Yard::new(ROUND, false);
    yard.come();
    let deed = yard
        .world
        .target(yard.site().mast)
        .map(|target| target.deed);
    assert_eq!(deed, Some(Deed::Aerial));
    // Пока гости рассаживаются, торопить некого.
    yard.press();
    assert_eq!(yard.act(), Some(Act::Closed));
    yard.live(3.);
    let script = script(0);
    for (i, line) in script.iter().enumerate() {
        assert_eq!(yard.lines.last(), Some(line));
        assert_eq!(yard.lines.len(), i + 1);
        // Только что начатую реплику E не проглатывает.
        yard.press();
        assert_eq!(yard.lines.len(), i + 1);
        yard.live(0.5);
        yard.press();
    }
    assert!(!yard.world.afar.theater.is_on());
    // Ещё раз — сразу с названия: гости уже сидят.
    yard.press();
    assert_eq!(yard.lines.len(), script.len() + 1);
    assert_eq!(yard.lines.last(), script.first());
}

/// Не досмотрел — сказка ждёт хоть год и начинается сначала.
#[test]
fn who_leaves_sees_it_from_the_start() {
    let mut yard = Yard::new(ROUND, false);
    yard.come();
    yard.live(15.);
    assert_eq!(yard.lines, script(0)[..3]);
    yard.leave();
    assert_eq!(yard.act(), Some(Act::Closed));
    assert_eq!(yard.world.theater_guests().count(), 0);
    assert_eq!(yard.told(PURRS), 0);
    for _ in 0..9 {
        yard.next_morning();
        assert_eq!(yard.world.theater_round(), Some(0));
        assert_eq!(yard.card().1, "Посмотри сказку в театре");
    }
    // Подружились с новой звездой — старая сказка всё ещё впереди, и гости в ней прежние.
    yard.world.befriend_star(star(ROUND));
    let mut yard = yard.reopened();
    yard.come();
    yard.live(3.);
    assert_eq!(yard.lines, script(0)[..1]);
    assert_eq!(yard.world.theater_guests().next().unwrap().name, star(0));
}

/// Досмотрели — Мурра мурлычет, в летописи есть строчка, и второй раз этого не повторят.
#[test]
fn the_end_is_remembered() {
    let mut yard = Yard::new(ROUND, false);
    let seen = |yard: &Yard| {
        let save = yard.world.save();
        save.get("game")
            .unwrap()
            .get("afar")
            .unwrap()
            .int("tales", 0)
    };
    let title = "Тим и Кир сыграли сказку «Куда укатился красный клубок?»";
    yard.come();
    assert_eq!(seen(&yard), 0);
    yard.watch();
    assert_eq!(
        (seen(&yard), yard.told(PURRS), yard.chronicle(title)),
        (1, 1, 1)
    );
    assert!(yard.heard.contains(&Sound::KnockPurr));
    yard.live(8.);
    assert_eq!(yard.bells, 3 * ROUND, "поют все семь колокольчиков");
    assert_ne!(yard.card().1, "Посмотри сказку в театре");
    // Сами второй раз не начинают, а по E покажут ещё — хоть до утра.
    yard.live(5.);
    assert!(!yard.world.afar.theater.is_on());
    yard.press();
    yard.watch();
    assert_eq!(
        (seen(&yard), yard.told(PURRS), yard.chronicle(title)),
        (1, 1, 1)
    );
    let mut yard = yard.reopened();
    assert_eq!(yard.world.theater_round(), Some(0), "до утра он ещё здесь");
    yard.come();
    yard.live(2.);
    assert!(!yard.world.afar.theater.is_on());
    // Утром гости разлетелись, а на месте театра снова антенна.
    yard.press();
    yard.watch();
    assert_eq!(yard.world.theater_guests().count(), ROUND);
    yard.next_morning();
    assert_eq!((yard.world.theater_round(), yard.act()), (None, None));
    assert_eq!(yard.world.theater_guests().count(), 0);
    // Колокольчики допели — и Тим с Киром снова говорят об антенне.
    yard.live(12.);
    assert!(yard.world.aerial.line().is_some());
}

/// «Запись прогона» знает, что сказка ждёт, а досмотренную замечает один раз.
#[test]
fn the_record_hears_the_tale() {
    let mut yard = Yard::new(ROUND, false);
    let news = |yard: &mut Yard| {
        let memos = yard.world.take_memos().into_iter();
        let tale = Memo::Story(StoryStep::AfarTale);
        memos.filter(|&memo| memo == tale).count()
    };
    let waits = |yard: &Yard| {
        let words = Record::tale(&yard.world).unwrap();
        assert!(words.contains("друзей среди звёзд 7"), "{words}");
        words.ends_with("сказка ждёт в кукольном театре")
    };
    news(&mut yard);
    yard.come();
    yard.live(15.);
    yard.leave();
    assert_eq!((news(&mut yard), waits(&yard)), (0, true), "не досмотрел");
    yard.come();
    yard.watch();
    assert_eq!((news(&mut yard), waits(&yard)), (1, false));
    yard.press();
    yard.watch();
    assert_eq!((news(&mut yard), waits(&yard)), (0, false), "уже видел");
}

/// Раз в неделю театр приходит сам, со старыми сказками по кругу.
#[test]
fn once_a_week_an_old_tale_is_back() {
    let mut yard = Yard::new(2 * ROUND + 3, false);
    for round in 0..2 {
        yard.come();
        yard.press();
        yard.watch();
        assert_eq!(yard.lines, script(round));
        yard.lines.clear();
        yard.leave();
    }
    let mut days = Vec::new();
    for _ in 0..28 {
        yard.next_morning();
        if let Some(round) = yard.world.theater_round() {
            days.push((yard.world.clock.day, round));
        }
    }
    assert_eq!(days, [(7, 1), (14, 0), (21, 1), (28, 0)]);
    yard.world.clock.day = 7;
    // Кто-то из друзей как раз звонил в рупор: гудок отзвучит, и все соберутся.
    yard.live(4.);
    yard.come();
    yard.watch();
    assert_eq!(yard.lines, script(1));
    let told = yard.chronicle("Тим и Кир сыграли сказку");
    assert_eq!(told, 2, "старую в летопись не пишут");
}

/// Двор, где уже досмотрели две сказки, а наступило утро без театра.
fn after_two_tales() -> Yard {
    let mut yard = Yard::new(2 * ROUND + 3, false);
    for _ in 0..2 {
        yard.come();
        yard.press();
        yard.watch();
        yard.leave();
    }
    yard.next_morning();
    assert_eq!(yard.world.theater_round(), None);
    (yard.lines, yard.said) = (Vec::new(), Vec::new());
    yard
}

/// У доски улик просят старую сказку: слетаются те же семеро, что сложили её. Ни счёта, ни летописи она не меняет, а
/// балаганчик складывают, как только котик ушёл подальше.
#[test]
fn an_old_tale_is_told_again_when_asked() {
    let mut yard = after_two_tales();
    let before = yard.world.save();
    assert!(!yard.ask(2), "этой ещё никто не видел");
    assert!(yard.act().is_none());

    yard.come();
    assert!(yard.ask(0));
    yard.live(0.1);
    assert_eq!(yard.world.replay_hitch(), Some(REPLAY_HITCHES[0]));
    assert!(!yard.ask(1), "одна уже идёт");
    yard.live(3.);
    let guests = yard.world.theater_guests().map(|guest| guest.name);
    assert_eq!(
        guests.collect::<Vec<_>>(),
        (0..ROUND).map(star).collect::<Vec<_>>()
    );
    yard.watch();
    assert_eq!(yard.lines, script(0));
    assert_eq!(yard.told(PURRS), 0, "радуются только новой");
    let afar = |save: &Variant| save.get("game").unwrap().get("afar").cloned();
    assert_eq!(afar(&yard.world.save()), afar(&before));
    assert_eq!(yard.chronicle("Тим и Кир сыграли сказку"), 2);

    // Сами снова не начинают, а по E или с доски покажут ещё.
    yard.live(6.);
    assert!(!yard.world.afar.theater.is_on());
    assert_eq!(yard.world.replay_hitch(), None);
    yard.lines.clear();
    assert!(yard.ask(1), "теперь другую");
    yard.watch();
    assert_eq!(yard.lines, script(1));

    // Пока балаганчик видно, он стоит, а потом на его месте снова антенна.
    yard.leave();
    assert_eq!(yard.act(), Some(Act::Closed));
    let far = yard.site().root().offset(-700., -40.);
    yard.world.hero.teleport(far);
    yard.live(1.);
    assert_eq!((yard.world.theater_round(), yard.act()), (None, None));
    assert_eq!(yard.world.theater_guests().count(), 0);
}

/// Просьба ничего не отнимает: утром друг всё равно позвонит в рупор, а пока он звонит или гостит, сказку не начнут.
/// Новая сказка тоже идёт раньше старых.
#[test]
fn an_asked_tale_never_pushes_friends_away() {
    let mut yard = after_two_tales();
    yard.come();
    assert!(yard.ask(0));
    yard.watch();
    // Наутро балаганчика уже нет, хотя котик так и остался во дворе.
    yard.leave();
    yard.next_morning();
    assert_eq!(yard.world.theater_round(), None);
    yard.next_morning();
    yard.live(3.);
    assert!(yard.world.horn_calls(), "три дня прошло");
    assert_eq!(yard.world.replay_hitch(), Some(REPLAY_HITCHES[2]));
    assert!(!yard.ask(0));
    yard.come();
    yard.press();
    assert_eq!(
        yard.world.replay_hitch(),
        Some(REPLAY_HITCHES[3]),
        "говорят"
    );
    yard.live(60.);
    assert!(yard.world.afar.horn.guest.is_some(), "друг прилетел");
    assert_eq!(yard.world.replay_hitch(), Some(REPLAY_HITCHES[3]));
    assert!(!yard.ask(0));

    let mut yard = Yard::new(ROUND, false);
    assert_eq!(yard.world.replay_hitch(), Some(REPLAY_HITCHES[1]));
    assert!(!yard.ask(0), "её ещё не видели");
}

/// Всё, что скажут за сказку, которую сочинил котик: рассказывает он сам.
fn own_script(tale: OwnTale) -> Vec<(Speaker, String)> {
    let lines = (0..ROUND).map(|step| (Speaker::Author, tale.line(step)));
    let (tim, kir) = (Speaker::Radist(Voice::Tim), Speaker::Radist(Voice::Kir));
    let lines = [(tim, tale.title())].into_iter().chain(lines);
    let ends = [
        (kir, "Ура! Вот это сказка! Расскажешь ещё?"),
        (tim, "Конец! Такой сказки не знает ни одна звезда."),
    ];
    let lines = lines.chain(ends);
    lines.map(|(who, words)| (who, words.into())).collect()
}

/// Досмотрел первую сказку звёзд — и Кир один раз зовёт сочинить свою. До этого доска о ней молчит.
#[test]
fn kir_invites_to_make_a_tale() {
    const INVITES: &str = "Кир просит сказку и у тебя!";
    let tale = OwnTale::shuffled(3);
    let mut yard = Yard::new(ROUND, false);
    assert!(!yard.world.has_storybook());
    assert_eq!(
        yard.world.fulfil(Command::TellTale(tale)),
        Outcome::Is(false)
    );
    yard.come();
    yard.watch();
    assert!(yard.world.has_storybook());
    assert_eq!(yard.told(INVITES), 1);
    yard.press();
    yard.watch();
    assert_eq!(yard.told(INVITES), 1, "второй раз не просит");
    let mut yard = yard.reopened();
    yard.come();
    yard.press();
    yard.watch();
    assert_eq!(yard.told(INVITES), 0);
}

/// Сказку котика играют сразу. Над ним самим — облачка, на траве — семеро друзей, а Мурра мурлычет о каждой новой.
#[test]
fn a_cat_tells_its_own_tale() {
    let mut yard = after_two_tales();
    yard.world.take_memos();
    let (tale, other) = (OwnTale::shuffled(5), OwnTale::shuffled(8));
    yard.come();
    let tell = |yard: &mut Yard, tale| yard.world.fulfil(Command::TellTale(tale));
    assert_eq!(tell(&mut yard, tale), Outcome::Is(true));
    yard.live(4.);
    assert_eq!(yard.world.playbill().unwrap().show, Show::Own(tale));
    assert_eq!(yard.world.theater_guests().count(), ROUND);
    assert_eq!(tell(&mut yard, other), Outcome::Is(false), "одна уже идёт");
    while !matches!(yard.act(), Some(Act::Line(2))) {
        yard.live(0.1);
    }
    let at = yard.world.storyteller().expect("рассказывает котик");
    assert!(at.distance_to(yard.world.hero.position) < 20.);
    let copy = GameWorld::from_snapshot(&yard.world.snapshot()).unwrap();
    assert_eq!(copy.playbill(), yard.world.playbill(), "друзья видят её же");
    assert_eq!(copy.storyteller(), Some(at));
    yard.watch();
    assert_eq!(yard.lines, own_script(tale));
    assert_eq!(yard.told(PURRS), 1);
    assert_eq!(
        yard.chronicle(&format!("Новая сказка в театре: «{}»", tale.title())),
        1
    );

    // E покажет её ещё раз, но радуются только новой.
    yard.lines.clear();
    yard.press();
    yard.watch();
    assert_eq!(yard.lines, own_script(tale));
    assert_eq!(yard.told(PURRS), 1);
    yard.lines.clear();
    assert_eq!(tell(&mut yard, other), Outcome::Is(true));
    yard.watch();
    assert_eq!(yard.lines, own_script(other));
    assert_eq!(yard.told(PURRS), 2);

    // Попросили сказку звёзд — и своя уступает ей место.
    yard.lines.clear();
    assert!(yard.ask(0));
    yard.watch();
    assert_eq!(yard.lines, script(0));
    let memos = yard.world.take_memos().into_iter();
    let own = memos.filter(|&memo| memo == Memo::Story(StoryStep::OwnTale));
    assert_eq!(own.count(), 2, "о каждой новой — по разу");
}

/// Гость тоже рассказывает свою: облачка — над ним, а не над хозяином. Ушёл посреди сказки — её доиграют без него.
#[test]
fn a_friend_tells_a_tale_of_his_own() {
    const FRIEND: i64 = 77;
    let tale = OwnTale::shuffled(13);
    let mut yard = after_two_tales();
    yard.come();
    let mut friend = yard.world.guest();
    friend.uid = FRIEND;
    friend.sower.nick = "Том".into();
    let who = yard.world.join(friend);
    let seat = yard.site().seat(Voice::Tim).offset(-30., -1.);
    yard.world.pass_turn(who);
    yard.world.hero.teleport(seat);
    assert_eq!(
        yard.world.fulfil(Command::TellTale(tale)),
        Outcome::Is(true)
    );
    yard.world.share_turn();
    yard.live(1.);
    let at = yard.world.storyteller().expect("рассказывает гость");
    assert!(at.distance_to(seat) < 30., "{at:?}");
    while !matches!(yard.act(), Some(Act::Line(3))) {
        yard.live(0.1);
    }
    yard.world.part(FRIEND);
    assert_eq!(yard.world.storyteller(), None);
    yard.watch();
    assert_eq!(yard.lines, own_script(tale));
    let told = format!("Новая сказка в театре: «{}»", tale.title());
    assert_eq!(yard.chronicle(&told), 1);
}

/// Новая сказка звёзд идёт раньше своей, а рассказанную помнит и файл: о ней Мурра уже мурлыкала.
#[test]
fn a_told_tale_is_remembered() {
    let tale = OwnTale::shuffled(21);
    let mut yard = after_two_tales();
    yard.come();
    yard.world.fulfil(Command::TellTale(tale));
    yard.watch();
    let mut again = yard.reopened();
    again.come();
    assert_eq!(
        again.world.fulfil(Command::TellTale(tale)),
        Outcome::Is(true)
    );
    again.watch();
    assert_eq!(again.told(PURRS), 0);

    let mut yard = Yard::new(2 * ROUND, false);
    yard.come();
    yard.watch();
    assert!(yard.world.has_storybook());
    assert_eq!(yard.world.replay_hitch(), Some(REPLAY_HITCHES[1]));
    assert_eq!(
        yard.world.fulfil(Command::TellTale(tale)),
        Outcome::Is(false)
    );
}

/// Снимок для друзей помнит и реплику, а в файле остаётся только счёт: гости слетятся снова.
#[test]
fn a_snapshot_keeps_the_line_and_a_file_does_not() {
    let mut yard = Yard::new(ROUND, false);
    yard.come();
    yard.live(12.);
    let copy = GameWorld::from_snapshot(&yard.world.snapshot()).unwrap();
    let speech = yard.world.afar.theater.speech();
    assert!(speech.is_some());
    assert_eq!(copy.afar.theater.speech(), speech);
    assert_eq!(copy.playbill(), yard.world.playbill());
    let guests = |world: &GameWorld| world.theater_guests().collect::<Vec<_>>();
    assert_eq!(guests(&copy), guests(&yard.world));
    let mut again = yard.reopened();
    assert_eq!(again.act(), Some(Act::Closed));
    again.live(3.);
    assert_eq!(again.lines, script(0)[..1], "началось сначала");
}

/// Сверка с Godot театра не знает, а без звёзд его не из чего складывать.
#[test]
fn there_is_no_theater_without_stars() {
    let mut yard = Yard::new(ROUND, false);
    yard.world.bell_only = true;
    yard.live(1.);
    assert_eq!(yard.world.theater_round(), None);
    let mut yard = Yard::new(ROUND, false);
    yard.world.echo.song.gift = 0;
    yard.live(1.);
    assert_eq!((yard.world.theater_round(), yard.act()), (None, None));
    assert!(yard.world.aerial.site.is_some(), "а антенна стоит");
    assert_eq!(yard.world.afar.phase, StarPhase::Quiet);
}

// ------------------------------------------------------------------ РИСУНОК

const FLAT: Site = Site {
    mast: Cell { x: 0, y: 0 },
    desk: 0,
    kir: 0,
};

/// Картинка для глаз человека: команды по порядку, как их положил бы клиент.
struct Sheet {
    wide: usize,
    tall: usize,
    dots: Vec<Rgba>,
}

impl Sheet {
    fn new(wide: usize, tall: usize, color: Rgba) -> Self {
        Self {
            wide,
            tall,
            dots: vec![color; wide * tall],
        }
    }

    fn lay(&mut self, canvas: &Canvas) {
        for draw in &canvas.list {
            let around = draw.bounds();
            let clip = |from: f32, to: f32, most: usize| {
                let from = (from.floor() - 1.).max(0.) as usize;
                from..((to.ceil() + 1.).max(0.) as usize).min(most)
            };
            for y in clip(around.y, around.bottom(), self.tall) {
                for x in clip(around.x, around.right(), self.wide) {
                    if let Some(ink) = draw.ink(x as f32 + 0.5, y as f32 + 0.5) {
                        let under = &mut self.dots[y * self.wide + x];
                        let mix = |over: f32, under: f32| under + (over - under) * ink.a;
                        *under = Rgba {
                            r: mix(ink.r, under.r),
                            g: mix(ink.g, under.g),
                            b: mix(ink.b, under.b),
                            a: 1.,
                        };
                    }
                }
            }
        }
    }

    fn bytes(&self) -> Vec<u8> {
        let part = |share: f32| (share.clamp(0., 1.) * 255.).round() as u8;
        let dots = self.dots.iter();
        dots.flat_map(|dot| [part(dot.b), part(dot.g), part(dot.r), 255])
            .collect()
    }
}

/// `cargo test --test theater -- --ignored theater_sheet` с MUR_FRAMES: все сцены на одном листе.
#[test]
#[ignore = "пишет картинку на диск для глаз человека"]
fn theater_sheet() {
    let folder = std::path::PathBuf::from(std::env::var("MUR_FRAMES").expect("MUR_FRAMES"));
    std::fs::create_dir_all(&folder).unwrap();
    let (wide, tall) = (74, 78);
    for (name, age) in [("early", 0.5), ("late", 1.7)] {
        let mut sheet = Sheet::new(wide * 9, tall * TALES.len(), Rgba::opaque(0x8FB8E8));
        for round in 0..TALES.len() {
            for column in 0..9 {
                let act = match column {
                    0 => Act::Opens,
                    8 => Act::Picture,
                    line => Act::Line(line - 1),
                };
                let booth = booth(FLAT, (Show::Stars(round), act), age, false);
                let mut canvas = Canvas::default();
                canvas.move_to(Vec2::new(
                    (wide * column + 47) as f64,
                    (tall * round + tall - 6) as f64,
                ));
                booth.inside(&mut canvas);
                booth.draw(&mut canvas);
                sheet.lay(&canvas);
            }
        }
        let file = format!("theater-{name}-{}x{}.bgra", sheet.wide, sheet.tall);
        std::fs::write(folder.join(file), sheet.bytes()).unwrap();
    }
}

/// Все сцены всех сказок звёзд, а из своих — столько, что каждая картинка встретится с каждым героем, пропажей и
/// встречным.
fn scenes() -> impl Iterator<Item = (Show, Act)> {
    let lines = (0..ROUND).map(Act::Line);
    let acts = [Act::Closed, Act::Opens, Act::Picture];
    let acts: Vec<_> = acts.into_iter().chain(lines).collect();
    let stars = (0..TALES.len()).map(Show::Stars);
    let shows = stars.chain((0..90).map(|salt| Show::Own(OwnTale::shuffled(salt))));
    shows.flat_map(move |show| acts.clone().into_iter().map(move |act| (show, act)))
}

fn booth(site: Site, (show, act): (Show, Act), age: f64, calm: bool) -> Booth {
    Booth {
        site,
        show,
        act,
        age,
        time: age,
        fur: Rgba::opaque(0xF6EEE4),
        calm,
    }
}

/// Кукла за кулисой не видна, а за балаганчиком была бы видна.
#[test]
fn puppets_stay_inside_the_booth() {
    let (left, right) = ((MIDDLE - HALF) as f32, (MIDDLE + HALF) as f32);
    for scene in scenes() {
        for tenth in 0..60 {
            let age = 0.13 * f64::from(tenth);
            let mut canvas = Canvas::default();
            booth(FLAT, scene, age, false).inside(&mut canvas);
            for draw in &canvas.list {
                let around = draw.bounds();
                assert!(
                    around.x >= left
                        && around.right() <= right
                        && around.y >= -58.
                        && around.bottom() <= 0.,
                    "{scene:?} на {age:.2} с: {around:?}"
                );
            }
        }
    }
}

/// Балаганчик не выше и не шире места, которое проверили антенне, на любой земле.
#[test]
fn the_booth_fits_the_place_of_the_aerial() {
    for (desk, kir) in [-1, 0, 1]
        .into_iter()
        .flat_map(|desk| [-1, 0, 1].map(|kir| (desk, kir)))
    {
        let site = Site { desk, kir, ..FLAT };
        let mut canvas = Canvas::default();
        let booth = booth(site, (Show::Stars(0), Act::Opens), 0.4, false);
        booth.inside(&mut canvas);
        booth.draw(&mut canvas);
        booth.shine(&mut canvas);
        for draw in &canvas.list {
            assert!(
                FRAME_AROUND.encloses(draw.bounds()),
                "{desk} {kir} {draw:?}"
            );
        }
    }
}

/// «Меньше глитча»: куклы стоят, занавес открыт сразу, огоньки не мигают.
#[test]
fn a_calm_theater_stands_still() {
    let drawn = |scene, age| {
        let mut canvas = Canvas::default();
        let booth = booth(FLAT, scene, age, true);
        booth.inside(&mut canvas);
        booth.draw(&mut canvas);
        booth.shine(&mut canvas);
        format!("{:?}", canvas.list)
    };
    for scene in scenes() {
        assert_eq!(drawn(scene, 0.2), drawn(scene, 3.1), "{scene:?}");
    }
}

/// Карточка ведёт на свободное место с краю, а не к мачте: посередине котик заслонил бы кукол. Остановился — сел вместе
/// с котятами, пошёл — встал, а досмотрел — тоже встал.
#[test]
fn a_cat_sits_beside_the_guests_and_hides_nobody() {
    let mut yard = Yard::new(7, false);
    yard.live(1.);
    let goal = yard.world.now(false).unwrap().at.unwrap();
    let root = yard.site().root();
    let away = goal.x() - root.x();
    assert!(
        (away - MIDDLE).abs() > HALF + 16.,
        "рамка перед сценой: {away}"
    );
    let sits = |yard: &Yard| yard.world.sits_at_show(&yard.world.hero) == Some(1);

    yard.world.hero.teleport(goal);
    yard.live(0.5);
    assert!(yard.world.afar.theater.is_on() && sits(&yard));
    // Гости сели рядом, но не на него.
    yard.live(4.);
    let guests = yard.world.theater_guests();
    let near = guests.map(|guest| (guest.at.x() - yard.world.hero.position.x()).abs());
    assert!(near.fold(f64::INFINITY, f64::min) > 10.);

    let mut walks = Input::default();
    walks.keys.left = true;
    (0..10).for_each(|_| yard.play(walks));
    assert!(!sits(&yard), "идёт — не сидит");
    yard.live(1.);
    assert!(sits(&yard));
    yard.watch();
    assert!(!sits(&yard), "сказка кончилась");
}

/// Слева от театра бывает и склон холма, и обрыв. Карточка всё равно ведёт на ровную землю, откуда видно сцену, и сказка
/// там начинается сама.
#[test]
fn the_seat_is_never_inside_a_hill() {
    for seed in [5, 11, 114, 300] {
        let mut yard = Yard::at(seed, ROUND, false);
        yard.live(1.);
        yard.world.hero.teleport(yard.site().seat(Voice::Tim));
        yard.live(0.1);
        let goal = yard.world.show_seat(yard.site());
        let away = goal.x() - yard.site().root().x();
        let from_stage = (away - MIDDLE).abs() - HALF;
        assert!(from_stage > 8., "{seed}: сцену видно с {away}");

        yard.world.hero.teleport(goal);
        yard.live(0.5);
        let slid = yard.world.hero.position.distance_to(goal);
        assert!(slid < 6., "{seed}: место в земле или в воздухе, {slid}");
        assert!(yard.world.afar.theater.is_on(), "{seed}: сказка идёт");
        assert_eq!(yard.world.sits_at_show(&yard.world.hero), Some(1));
    }
}
