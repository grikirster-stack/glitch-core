//! Друзья на связи (глава 6): по утрам в рупор на мачте радистов звонит кто-то из друзей со звёзд, а кому ответили, тот
//! до сумерек гостит во дворе. Рисунок рупора и сами слова проверяют тесты `aerial` и `afar::guest`.
use mur_glitch_core::{
    aerial::{call, Act, Voice},
    afar::{
        guest::{goodbye, hello, Sight},
        temper, Name, ROUND,
    },
    body::{cell_of, center},
    catalog::{
        balance::{DUSK_START, NIGHT_END},
        Machine, Tile,
    },
    echo::song::{Shape, Song, SCALE},
    godot::Variant,
    hero::Keys,
    inventory::Stack,
    legacy_save::LegacySave,
    math::Vec2,
    paws::Hands,
    skills::Skills,
    sound::Sound,
    terrain::{Biome, Lands},
    world::{
        Deed, GameWorld, Guest, Input, KnockStage, Memo, Player, Purse, Sower, StarGuest,
        StoryStep, STEP,
    },
    worldgen::Cell,
    yard,
};

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};
const DAWN: f64 = NIGHT_END + 0.01;
const NOON: f64 = 0.45;
const RINGS: &str = "Гудит рупор у Большого дерева";
const COMES: &str = "у тебя в гостях до сумерек!";
const HOME_AGAIN: &str = "Гость уже дома";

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

/// Двор под Большим деревом, всё, что котику сказали, что говорили в рупоре и что он слышал.
struct Yard {
    world: GameWorld,
    said: Vec<String>,
    calls: Vec<(Voice, String)>,
    heard: Vec<Sound>,
    /// Сколько раз прозвенели колокольчики на дереве и мигала ли звезда.
    bells: usize,
    shone: bool,
}

impl Yard {
    /// Рассвет того дня, когда на дереве уже висят колокольчики стольких друзей.
    fn new(seed: i64, friends: usize) -> Self {
        let mut world = GameWorld::new(seed, Biome::Meadow, PLAYER);
        world.sower.nick = "Мура".into();
        world.bag.slots.fill(Stack::EMPTY);
        (world.clock.day, world.clock.time) = (2, DAWN);
        world.knock.stage = KnockStage::Done;
        world.echo.song = whole_song();
        let mut data = world.save();
        let mut afar = Variant::Nil;
        let names = (0..friends).map(|i| star(i).number());
        afar.set("friends", names.collect::<Variant>());
        data.get_mut("game").unwrap().set("afar", afar);
        Self::open(data)
    }

    fn open(data: Variant) -> Self {
        let mut yard = Self {
            world: GameWorld::open(LegacySave { data }, PLAYER).unwrap(),
            said: Vec::new(),
            calls: Vec::new(),
            heard: Vec::new(),
            bells: 0,
            shone: false,
        };
        yard.live(0.1);
        yard
    }

    /// Двор, где друг уже слетел на траву.
    fn visited(seed: i64) -> Self {
        let mut yard = Self::new(seed, 1);
        yard.answer();
        yard
    }

    fn play(&mut self, input: Input) {
        self.world.hero.hp = self.world.traits.max_hp;
        self.world.play(input);
        self.said.append(&mut self.world.said);
        let strikes = self.world.knock.strikes.iter();
        self.bells += strikes.filter(|hit| hit.bell > 0).count();
        self.shone |= self.world.star_light() > 0.5;
        let cues = self.world.ear.cues.drain(..);
        self.heard.extend(cues.map(|cue| cue.sound));
        if let Some((who, _, speech)) = self.world.afar.horn.speech() {
            let line = (who, speech.text);
            if self.calls.last() != Some(&line) {
                self.calls.push(line);
            }
        }
    }

    fn live(&mut self, seconds: f64) {
        self.walk(Keys::default(), seconds);
    }

    fn walk(&mut self, keys: Keys, seconds: f64) {
        for _ in 0..(seconds / STEP).round() as usize {
            self.play(Input {
                keys,
                ..Input::default()
            });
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
        self.press_at(self.world.hero.position);
    }

    fn deed(&self) -> Option<Deed> {
        let (x, y) = cell_of(self.world.hero.position);
        Some(self.world.target(Cell { x, y })?.deed)
    }

    /// Встать рядом с Киром.
    fn come(&mut self) {
        let site = self.world.aerial.site.expect("радисты у дерева");
        let kir = site.seat(Voice::Kir);
        self.world.hero.teleport(kir.offset(12., -1.));
        self.live(0.3);
    }

    fn leave(&mut self) {
        let at = self.world.spawn;
        self.world.hero.teleport(at);
        self.live(0.3);
    }

    fn morning(&mut self, days: i64) {
        self.world.clock.day += days;
        self.world.clock.time = DAWN;
        self.live(1.);
    }

    /// Радисты, может быть, ещё договаривают вчерашнюю сценку, и звонок ждёт их.
    fn wait_for_call(&mut self) {
        for _ in 0..60 {
            self.live(0.5);
            if self.world.horn_calls() {
                return;
            }
        }
        panic!("никто не позвонил: {:?}", self.said);
    }

    /// Ответить на звонок у радистов и дождаться гостя.
    fn answer(&mut self) {
        self.wait_for_call();
        self.come();
        self.press();
        self.wait_for_guest();
    }

    fn wait_for_guest(&mut self) {
        for _ in 0..300 {
            self.live(0.1);
            if self.world.afar.horn.guest.is_some() {
                return;
            }
        }
        panic!("гость не прилетел: {:?} {:?}", self.said, self.calls);
    }

    /// Вечером у озера поймать три голоса и спеть это имя на все миры.
    fn sing(&mut self, name: Name) {
        self.world.clock.time = DUSK_START + 0.004;
        self.live(6.);
        let shore = self.world.echo.shore.expect("у лагеря есть озеро");
        let (palm, choir) = (shore.at().offset(0., -30.), shore.at().offset(0., -88.));
        let side = if shore.is_right() { 32. } else { -32. };
        self.world.hero.teleport(shore.at().offset(side, -3.));
        self.live(0.3);
        self.press_at(palm);
        self.live(0.9);
        for step in name.steps() {
            let front = |world: &GameWorld| world.circle().and_then(|circle| circle.front());
            while front(&self.world).expect("круг собрался") != step as u8 {
                self.live(STEP);
            }
            self.press_at(palm);
            self.live(0.4);
        }
        self.live(2.5);
        self.press_at(choir);
        assert!(self.world.lumin().is_some(), "{:?}", self.said);
        while self.world.lumin().is_some() {
            self.live(1.);
        }
    }

    fn guest(&self) -> &StarGuest {
        self.world.afar.horn.guest.as_ref().expect("гость здесь")
    }

    fn says(&self) -> String {
        let speech = self.guest().speech();
        speech.map(|speech| speech.text).unwrap_or_default()
    }

    /// Дождаться, пока он договорит.
    fn hear_out(&mut self) {
        for _ in 0..400 {
            if self.guest().speech().is_none() {
                return;
            }
            self.live(0.1);
        }
        panic!("заговорился");
    }

    /// Что он скажет за столько секунд, если с ним не заговаривать.
    fn listen(&mut self, seconds: f64) -> Vec<String> {
        let mut lines: Vec<String> = Vec::new();
        for _ in 0..(seconds / 0.1) as usize {
            self.live(0.1);
            let line = self.says();
            if !line.is_empty() && lines.last() != Some(&line) {
                lines.push(line);
            }
        }
        lines
    }

    /// Какие шаги истории отметил мир с прошлого вопроса.
    fn story(&mut self) -> Vec<StoryStep> {
        let memos = self.world.take_memos().into_iter();
        memos
            .filter_map(|memo| match memo {
                Memo::Story(step) => Some(step),
                _ => None,
            })
            .collect()
    }

    fn told(&self, words: &str) -> usize {
        self.said.iter().filter(|line| line.contains(words)).count()
    }

    fn card(&mut self) -> (String, String) {
        let card = self.world.now(false).expect("карточка есть всегда");
        (card.title.to_string(), card.text)
    }

    fn grass(&self, x: i32) -> Vec2 {
        center((x, turf(&self.world, x) - 1)).offset(0., -3.)
    }
}

/// Верхняя твердь в этом столбце.
fn turf(world: &GameWorld, x: i32) -> i32 {
    let top = i32::from(world.land.surface[x as usize]) - 2;
    let is_solid = |y: &i32| world.cells.solid(world.cells.tile(x, *y));
    (top..top + 20).find(is_solid).expect("под ногами земля")
}

/// Рупор вешают, когда на дереве есть хоть один колокольчик, и в то же утро в нём кто-то есть.
#[test]
fn the_horn_comes_with_the_first_friend() {
    let mut alone = Yard::new(31337, 0);
    alone.live(3.);
    assert!(!alone.world.has_horn() && !alone.world.horn_calls());
    let mut yard = Yard::new(31337, 1);
    yard.leave();
    yard.live(3.);
    assert!(yard.world.has_horn() && yard.world.horn_calls());
    let name = star(0).title();
    assert_eq!(yard.told(&format!("{RINGS}: звонит «{name}»")), 1);
    assert_eq!(yard.bells, 3, "поёт его колокольчик");
    assert!(yard.shone, "и мигает его звезда");
    assert_eq!(yard.world.afar.horn.out(), 1.);
    let card = ("Звёзды стучат".into(), "Ответь другу со звезды".into());
    assert_eq!(yard.card(), card);
    // Сперва называет себя, потом болтает.
    yard.live(8.);
    let hail = temper(yard.world.home, 0).hail();
    let expected = [format!("Алло! Это {name}!"), hail.into()].map(|words| (Voice::Horn, words));
    assert_eq!(yard.calls, expected);
    assert_eq!(yard.told(RINGS), 1, "лента зовёт один раз");
}

/// В тот день, когда повесили первый колокольчик, говорит он сам, а друг позвонит завтра.
#[test]
fn he_calls_the_morning_after_the_bell_is_hung() {
    let mut yard = Yard::new(31337, 0);
    yard.world.befriend_star(star(0));
    let bell = yard::bell_center(yard.world.land.camp);
    yard.world.hero.teleport(bell.offset(-6., 0.));
    yard.press_at(bell);
    assert_eq!(yard.world.afar.count(), 1);
    yard.live(10.);
    assert!(yard.world.has_horn() && !yard.world.horn_calls());
    yard.morning(1);
    assert!(yard.world.horn_calls());
}

/// В лапах колокольчик нового друга — сперва вешают его: старый не перебивает. А после театра, где были все, звонят
/// только через три дня.
#[test]
fn he_does_not_call_out_of_turn() {
    let mut yard = Yard::new(31337, 2);
    yard.world.befriend_star(star(2));
    yard.world.clock.time = NOON;
    yard.live(1.);
    yard.morning(1);
    yard.live(3.);
    assert!(!yard.world.horn_calls(), "колокольчик ещё в лапах");
    let mut yard = Yard::new(31337, ROUND);
    let day = yard.world.clock.day;
    yard.come();
    for _ in 0..900 {
        yard.live(0.1);
        if yard.told("Земля тихонько мурлычет") > 0 {
            break;
        }
    }
    let mut days = Vec::new();
    for _ in 0..4 {
        yard.morning(1);
        yard.live(20.);
        if yard.world.horn_calls() {
            days.push(yard.world.clock.day - day);
        }
    }
    assert_eq!(days, [3, 4]);
}

/// Не ответили — он не обижается: звонит ещё два утра, а потом — раз в три дня и без слов в ленте.
#[test]
fn an_unanswered_friend_tries_again() {
    let mut yard = Yard::new(31337, 2);
    yard.leave();
    let mut days = Vec::new();
    let first = yard.world.clock.day;
    for _ in 0..10 {
        yard.live(1.);
        if yard.world.horn_calls() {
            days.push(yard.world.clock.day - first);
        }
        yard.world.clock.time = NOON;
        yard.live(0.5);
        assert!(!yard.world.afar.horn.is_on(), "днём не звонят");
        yard.morning(1);
    }
    assert_eq!(days, [0, 1, 2, 5, 8]);
    assert_eq!(yard.told(RINGS), 3);
    let own = format!("Алло! Это {}!", star(0).title());
    let names = yard
        .calls
        .iter()
        .filter(|(_, words)| words.contains("Алло! Это"));
    assert!(names.into_iter().all(|(_, words)| *words == own), "тот же");
}

/// Ответил — и разговор идёт сам: котик мяукнул, Кир удивился, друг попросился в гости и прилетел.
#[test]
fn the_answer_brings_him_to_the_yard() {
    let mut yard = Yard::new(31337, 1);
    yard.live(0.5);
    yard.come();
    yard.calls.clear();
    yard.heard.clear();
    assert_eq!(yard.deed(), Some(Deed::Aerial));
    yard.press();
    assert!(!yard.world.horn_calls() && yard.world.afar.horn.is_on());
    assert!(yard.heard.contains(&Sound::CatMeow), "котик мяукнул");
    let (who, act, speech) = yard.world.afar.horn.speech().unwrap();
    assert_eq!(
        (who, act, speech.text.as_str()),
        (Voice::Horn, Act::Calls, "")
    );
    yard.wait_for_guest();
    let mut script = vec![(Voice::Horn, String::new())];
    let lines = call(0).iter();
    script.extend(lines.map(|line| (line.who, line.words.to_owned())));
    assert_eq!(yard.calls, script);

    let name = star(0);
    let guest = yard.guest();
    assert_eq!((guest.name, guest.walks), (name, false));
    let away = guest.at.distance_to(yard.world.hero.position);
    assert!(away < 70., "слетел рядом с котиком: {away}");
    assert_eq!(yard.told(&format!("«{}» {COMES}", name.title())), 1);
    assert_eq!(yard.says(), hello(0));
    let lines = yard.listen(12.);
    assert_eq!(lines[..2], [hello(0), name.quirk().wonder()]);
    let pages = yard.world.chronicle.pages("", true);
    let deed = format!("В гости прилетал друг со звезды «{}»", name.title());
    let found = pages
        .flat_map(|(_, lines)| lines)
        .any(|line| line.contains(&deed));
    assert!(found, "летопись это помнит");
}

/// Разговор можно и пролистать, а только что начатую реплику E не проглатывает.
#[test]
fn the_key_turns_the_pages_of_the_call() {
    let mut yard = Yard::new(31337, 1);
    yard.live(0.5);
    yard.come();
    for _ in 0..=call(0).len() {
        let before = yard.calls.clone();
        yard.press();
        yard.press();
        assert!(yard.world.afar.horn.is_on());
        assert!(yard.calls.len() <= before.len() + 1);
        yard.live(0.5);
    }
    yard.press();
    yard.live(0.1);
    assert!(!yard.world.afar.horn.is_on() && yard.world.afar.horn.guest.is_some());
}

/// Звёздам отвечали у колокольчика двора — и другу можно ответить там же.
#[test]
fn the_yard_bell_answers_too() {
    let mut yard = Yard::new(31337, 1);
    yard.leave();
    yard.live(3.);
    let bell = yard::bell_center(yard.world.land.camp);
    yard.world.hero.teleport(bell.offset(-6., 0.));
    yard.live(0.2);
    assert_eq!(yard.world.bell_hint(), Some("[E] — ответить другу"));
    assert_eq!(yard.deed(), Some(Deed::Bell));
    yard.press_at(bell);
    assert!(!yard.world.horn_calls());
    yard.wait_for_guest();
    let away = yard.guest().at.distance_to(yard.world.hero.position);
    assert!(away < 70., "прилетел сюда, а не к антенне: {away}");
}

/// Стоит ли он на земле: под лапками твердь, над ними пусто.
fn is_standing(world: &GameWorld, at: Vec2) -> bool {
    let (x, y) = cell_of(at.offset(0., 0.5));
    let is_solid = |y| world.cells.solid(world.cells.tile(x, y));
    is_solid(y) && !is_solid(y - 1)
}

/// Куда котик, туда и он: через холмы, ямы и деревья. Отстал — догоняет на падающей звезде.
#[test]
fn he_follows_the_cat_everywhere_above_the_ground() {
    let mut leaps = 0;
    for seed in 1..=10 {
        let mut yard = Yard::visited(seed);
        let start = cell_of(yard.world.hero.position).0;
        for right in [12, 30, 55, 80, 40, 5, -30] {
            let x = start + right;
            let grass = yard.grass(x);
            if yard.world.cells.tile(x, cell_of(grass).1) == Tile::WATER.0 {
                continue;
            }
            yard.world.hero.teleport(grass);
            for _ in 0..80 {
                let landed = yard.guest().landed;
                yard.live(0.1);
                leaps += usize::from(yard.guest().landed < landed);
            }
            let (guest, cat) = (yard.guest(), yard.world.hero.position);
            let gap = guest.at.distance_to(cat);
            assert!(gap < 80., "мир {seed}, {right}: отстал на {gap}");
            assert!(!guest.walks, "мир {seed}, {right}: стоит рядом");
            assert!(
                is_standing(&yard.world, guest.at),
                "мир {seed}, {right}: {guest:?}"
            );
            let side = if cat.x() >= guest.at.x() { 1 } else { -1 };
            assert!(guest.facing == side || (cat.x() - guest.at.x()).abs() < 5.);
        }
    }
    println!("догонял на звезде: {leaps}");
    assert!(leaps > 0);
}

/// Котик бежит — он бежит следом, а не прыгает за ним каждый раз.
#[test]
fn he_runs_after_a_running_cat() {
    let mut yard = Yard::visited(31337);
    yard.hear_out();
    let start = yard.world.hero.position;
    let mut walked = 0;
    let (mut keys, landed) = (Keys::default(), yard.guest().landed);
    keys.left = true;
    for i in 0..40 {
        keys.jump = i % 3 == 0;
        yard.walk(keys, 0.1);
        walked += usize::from(yard.guest().walks);
    }
    assert!((yard.world.hero.position.x() - start.x()).abs() > 150.);
    assert!(walked > 20, "{walked}");
    assert!(yard.guest().landed > landed, "ни разу не отстал");
}

/// В шахту он не спускается: ждёт наверху. Вышел котик далеко отсюда — он уже рядом.
#[test]
fn he_waits_above_the_mine() {
    let mut yard = Yard::visited(31337);
    yard.hear_out();
    yard.live(1.);
    let at = yard.guest().at;
    let (x, _) = cell_of(yard.world.hero.position);
    let deep = turf(&yard.world, x) + 20;
    for (x, y) in [(x, deep), (x, deep - 1), (x + 1, deep), (x + 1, deep - 1)] {
        yard.world.set_tile(x, y, Tile::AIR.0);
    }
    yard.world.hero.teleport(center((x, deep)));
    yard.live(6.);
    assert_eq!(yard.guest().at, at);
    assert!(!yard.guest().walks);
    let far = yard.grass(x + 40);
    yard.world.hero.teleport(far);
    yard.live(3.);
    let gap = yard.guest().at.distance_to(yard.world.hero.position);
    assert!(gap < 80., "{gap}");
}

/// Под лапками выкопали яму — он съезжает вниз, заложили блоком — вылезает наверх.
#[test]
fn the_ground_under_his_paws_may_change() {
    let mut yard = Yard::visited(31337);
    yard.live(1.);
    let (x, y) = cell_of(yard.guest().at.offset(0., 0.5));
    yard.world.set_tile(x, y, Tile::AIR.0);
    yard.live(1.);
    assert!(is_standing(&yard.world, yard.guest().at));
    let (x, y) = cell_of(yard.guest().at.offset(0., -4.));
    yard.world.set_tile(x, y, Tile::STONE.0);
    yard.live(1.);
    assert!(is_standing(&yard.world, yard.guest().at));
}

/// «Запись прогона» отмечает и звонок, и ответ, и то, чему гость удивился при котике.
#[test]
fn the_play_diary_hears_the_call_and_the_guest() {
    let mut yard = Yard::new(31337, 1);
    yard.leave();
    // Сегодняшний звонок уже прозвенел, а отмечать мир начинает после первого вопроса.
    yard.world.take_memos();
    yard.world.clock.time = NOON;
    yard.live(1.);
    yard.morning(1);
    yard.wait_for_call();
    assert_eq!(yard.story(), [StoryStep::HornCall]);
    yard.answer();
    assert_eq!(yard.story()[..1], [StoryStep::HornAnswer]);
    let sign = yard.world.land.signs[0].cell;
    yard.world.hero.teleport(center((sign.x, sign.y)));
    yard.listen(30.);
    assert!(yard.story().contains(&StoryStep::GuestSees));
}

/// Площадка в стороне от всего, где ставят одну вещь и ведут к ней гостя.
fn lot(yard: &mut Yard) -> Cell {
    let site = yard.world.aerial.site.unwrap();
    let y = site.mast.y;
    let x = site.mast.x + 26;
    for x in x - 9..=x + 9 {
        for row in 1..=y {
            yard.world.set_tile(x, row, Tile::AIR.0);
        }
        yard.world.set_tile(x, y + 1, Tile::STONE.0);
        yard.world.set_tile(x, y + 2, Tile::STONE.0);
    }
    Cell { x, y }
}

/// Каждую вещь он видит впервые и говорит о ней один раз. Следующий гость о ней молчит, а потом — снова новость.
#[test]
fn he_wonders_at_a_thing_once() {
    let mut yard = Yard::new(31337, 3);
    let lot = lot(&mut yard);
    yard.live(1.);
    yard.world.hero.teleport(center((lot.x, lot.y)));
    yard.world.build(Machine::Chest, lot).unwrap();
    let words = Sight::Chest.words();
    let mut told = Vec::new();
    for _ in 0..3 {
        yard.answer();
        yard.world.hero.teleport(center((lot.x + 1, lot.y)));
        let lines = yard.listen(40.);
        told.push(lines.iter().filter(|line| *line == words).count());
        yard.world.clock.time = DUSK_START + 0.01;
        yard.live(9.);
        yard.morning(3);
    }
    assert_eq!(told, [1, 0, 1]);
}

/// На табличке ему мерещится его имя, а колокольчик свой он узнаёт.
#[test]
fn he_reads_his_own_name() {
    let mut yard = Yard::visited(31337);
    let sign = yard.world.land.signs[0].cell;
    let name = star(0).title();
    yard.world.hero.teleport(center((sign.x, sign.y)));
    let lines = yard.listen(30.);
    let sign = format!("Тут что-то написано. Наверное, «Привет, {name}!»");
    assert!(lines.contains(&sign), "{lines:?}");
    let bell = yard.world.star_bells()[0].at;
    let camp = yard.world.land.camp;
    let under = Vec2::new(bell.x(), center((camp.x, camp.y)).y());
    yard.world.hero.teleport(under);
    let lines = yard.listen(40.);
    assert!(lines.contains(&Sight::Bells.words().into()), "{lines:?}");
}

/// Гость ходит хвостиком и E ни у кого не отбирает: ни у сундука, ни у радистов. Нет других дел — болтает.
#[test]
fn the_key_is_his_when_there_is_nothing_else_to_do() {
    let mut yard = Yard::visited(31337);
    yard.hear_out();
    assert_eq!(yard.deed(), Some(Deed::Aerial), "радисты рядом");
    let lot = lot(&mut yard);
    yard.world.hero.teleport(center((lot.x, lot.y)));
    yard.live(3.);
    yard.hear_out();
    assert_eq!(yard.deed(), Some(Deed::Guest));
    let mut lines = Vec::new();
    for _ in 0..5 {
        yard.press();
        lines.push(yard.says());
        // Только что начатую реплику E не проглатывает, а дочитанную листает.
        yard.press();
        assert_eq!(yard.says(), lines[lines.len() - 1]);
        yard.live(0.5);
        yard.press();
        assert_eq!(yard.says(), "");
    }
    assert_eq!(lines[0], lines[4], "по кругу");
    lines.pop();
    let count = lines.len();
    lines.sort_unstable();
    lines.dedup();
    assert_eq!(lines.len(), count, "{lines:?}");
    yard.world
        .build(
            Machine::Chest,
            Cell {
                x: lot.x + 1,
                ..lot
            },
        )
        .unwrap();
    yard.live(0.1);
    assert_eq!(yard.deed(), Some(Deed::Open));
}

/// Сумерки: он прощается, прыгает домой, и его звезда мигает. Следующим позвонит тот, с кем подружились потом.
#[test]
fn he_goes_home_at_dusk_and_the_next_friend_calls() {
    let mut yard = Yard::new(31337, 3);
    let mut names = Vec::new();
    for visit in 0..4 {
        yard.answer();
        names.push(yard.guest().name);
        yard.live(20.);
        yard.said.clear();
        yard.shone = false;
        yard.world.clock.time = DUSK_START + 0.001;
        yard.live(0.2);
        assert_eq!(yard.says(), goodbye(visit + 1));
        yard.hear_out();
        yard.live(0.1);
        assert!(yard.guest().leaps.is_some());
        yard.live(1.);
        assert!(yard.world.afar.horn.guest.is_none());
        assert_eq!(yard.told(HOME_AGAIN), 1);
        yard.live(3.);
        assert!(yard.shone);
        // Назавтра и послезавтра тихо.
        for _ in 0..2 {
            yard.morning(1);
            assert!(!yard.world.horn_calls());
        }
        yard.morning(1);
    }
    assert_eq!(names, [0, 1, 2, 0].map(star));
}

/// Никто не видит, как он уходит, — он уходит тихо, но звезда всё равно мигнёт.
#[test]
fn nobody_near_and_he_leaves_quietly() {
    let mut yard = Yard::visited(31337);
    yard.hear_out();
    let (x, _) = cell_of(yard.world.hero.position);
    let deep = turf(&yard.world, x) + 40;
    yard.world.set_tile(x, deep, Tile::AIR.0);
    yard.world.set_tile(x, deep - 1, Tile::AIR.0);
    yard.world.hero.teleport(center((x, deep)));
    yard.live(0.5);
    yard.world.clock.time = DUSK_START + 0.001;
    yard.live(0.1);
    assert!(yard.world.afar.horn.guest.is_none());
    assert_eq!(yard.told(HOME_AGAIN), 1);
}

/// Вышли из игры среди дня и вернулись — гость ещё здесь, но здоровается он один раз. А назавтра его нет.
#[test]
fn the_visit_survives_a_reload() {
    let mut yard = Yard::visited(31337);
    yard.live(3.);
    let mut again = Yard::open(yard.world.save());
    again.live(3.);
    assert_eq!(again.guest().name, star(0));
    assert_eq!((again.told(COMES), again.says().as_str()), (0, ""));
    again.world.clock.day += 1;
    let mut later = Yard::open(again.world.save());
    later.live(2.);
    assert!(later.world.afar.horn.guest.is_none() && !later.world.horn_calls());
    // Звонок в файл не ложится: гудок начнётся заново.
    let mut calling = Yard::new(31337, 1);
    calling.live(2.);
    let mut calling = Yard::open(calling.world.save());
    calling.live(2.);
    assert!(calling.world.horn_calls());
}

/// В день театра семеро и так слетятся к дереву: никто не звонит, а гость садится к остальным.
#[test]
fn nobody_calls_while_the_theater_is_here() {
    let mut yard = Yard::new(31337, ROUND);
    yard.leave();
    yard.live(3.);
    assert_eq!(yard.world.theater_round(), Some(0));
    assert!(!yard.world.horn_calls());
    let mut yard = Yard::new(31337, ROUND - 1);
    yard.answer();
    yard.world.befriend_star(star(ROUND - 1));
    let bell = yard::bell_center(yard.world.land.camp);
    yard.world.hero.teleport(bell.offset(-6., 0.));
    yard.press_at(bell);
    yard.live(1.);
    assert_eq!(yard.world.theater_round(), Some(0));
    assert!(yard.world.afar.horn.guest.is_none());
}

/// Пока у рупора разговор, радисты не начинают сценку, а гость не перебивает их. Даже если котик жмёт на клавишу без
/// остановки.
#[test]
fn they_speak_in_turn() {
    for is_impatient in [false, true] {
        let mut yard = Yard::new(31337, 1);
        yard.live(0.5);
        yard.come();
        yard.press();
        let (mut skits, mut greetings) = (0, 0);
        for tenth in 0..500 {
            yard.live(0.1);
            if is_impatient && tenth % 6 == 0 {
                yard.press();
            }
            let world = &yard.world;
            let guest = world.afar.horn.guest.as_ref();
            let speaks = [
                world.aerial.line().is_some(),
                world.afar.horn.is_on(),
                guest.is_some_and(|guest| guest.speech().is_some()),
            ];
            let count = speaks.iter().filter(|&&speaks| speaks).count();
            assert!(count <= 1, "{speaks:?}, спешит: {is_impatient}");
            skits += usize::from(speaks[0]);
            greetings += usize::from(speaks[2]);
        }
        assert!(skits > 0, "сценка дождалась своей очереди");
        assert!(greetings > 0, "и гость поздоровался");
    }
}

/// Вдвоём по сети: ответить может и друг, и гость слетает к нему, а ходит за тем, кто ближе. Снимок для друзей помнит и
/// разговор, и гостя.
#[test]
fn a_friend_may_answer_and_lead_the_guest() {
    let mut yard = Yard::new(31337, 1);
    yard.live(0.5);
    let friend = yard.world.join(Guest {
        uid: 77,
        player: PLAYER,
        purse: Purse::default(),
        book: Lands::default(),
        album: Lands::default(),
        laurels: Default::default(),
        sower: Sower::default(),
        look: None,
        sewn: Default::default(),
        word: None,
        greets: Default::default(),
    });
    let place = |yard: &mut Yard, who: usize, at: Vec2| {
        yard.world.pass_turn(who);
        yard.world.hero.teleport(at);
        yard.world.pass_turn(0);
    };
    yard.leave();
    let kir = yard.world.aerial.site.unwrap().seat(Voice::Kir);
    let near = kir.offset(12., -1.);
    place(&mut yard, friend, near);
    yard.live(0.3);
    let press = Input {
        hands: Hands {
            at: near,
            ..Hands::default()
        },
        touch: true,
        ..Input::default()
    };
    yard.world.play_turn(&[Input::default(), press]);
    yard.live(2.);
    let copy = |yard: &Yard| GameWorld::from_snapshot(&yard.world.snapshot()).unwrap();
    let speech = yard.world.afar.horn.speech();
    assert!(speech.is_some());
    assert_eq!(copy(&yard).afar.horn.speech(), speech);
    yard.wait_for_guest();
    assert!(yard.guest().at.distance_to(near) < 70., "слетел к другу");
    assert_eq!(copy(&yard).afar.horn.guest.as_ref(), Some(yard.guest()));
    // Друг ушёл вправо, хозяин стоит далеко слева: гость идёт за другом.
    let far = yard.grass(cell_of(near).0 + 14);
    place(&mut yard, friend, far);
    yard.live(6.);
    assert!(yard.guest().at.distance_to(far) < 70.);
}

/// Все в шахте или за компьютером никого — звонок подождёт. На Godot рупора нет вовсе.
#[test]
fn the_call_waits_for_somebody_to_hear() {
    let mut empty = Yard::new(31337, 1);
    empty.world.is_idle = true;
    // Прошлый гудок отзвучал, и до обеда здесь никого.
    empty.world.clock.time = NOON;
    empty.live(1.);
    empty.morning(1);
    empty.live(3.);
    assert!(!empty.world.horn_calls());
    empty.world.is_idle = false;
    empty.live(1.);
    assert!(empty.world.horn_calls());
    let mut godot = Yard::new(31337, 1);
    godot.world.bell_only = true;
    godot.live(2.);
    assert!(!godot.world.has_horn());
    assert!(godot.world.afar.horn.guest.is_none());
}

/// Хор спел имя друга на все миры — и тот звонит наутро, хотя очередь была не его. Незнакомое имя никого не зовёт.
#[test]
fn a_friend_hears_his_name_and_calls_out_of_turn() {
    let mut yard = Yard::new(31337, 3);
    yard.world.echo.song.said = Default::default();
    let (first, called) = (star(0), star(2));
    let todo = |yard: &Yard| {
        let page = yard.world.story_page();
        let act = page
            .into_iter()
            .find(|act| act.title == "Луминара")
            .unwrap();
        (act.count, act.todos.first().map(|todo| todo.text.clone()))
    };
    yard.sing(Name::new([6, 5, 4]).unwrap());
    assert!(!yard
        .said
        .iter()
        .any(|line| line.contains("услышал своё имя")));
    assert_eq!(
        todo(&yard),
        (Some((1, 7)), Some("Позови друга со звезды".into()))
    );

    yard.world.clock.day += 1;
    yard.sing(called);
    let words = format!(
        "«{}» услышал своё имя: «Это меня зовут? Утром позвоню!»",
        called.title()
    );
    assert!(yard.said.contains(&words), "{:?}", yard.said);
    assert_eq!(todo(&yard).1, None, "дело сделано");
    // Игру закрыли на ночь: он не забыл.
    let mut yard = Yard::open(yard.world.save());
    yard.morning(1);
    yard.wait_for_call();
    let hello = format!("Алло! Это {}!", called.title());
    assert_eq!(yard.calls.last(), Some(&(Voice::Horn, hello)));
    yard.come();
    yard.press();
    yard.wait_for_guest();
    assert_eq!(yard.guest().name, called);
    assert_ne!(first, called);
}
