//! «Запись прогона»: что в неё попадает, какими словами и что говорит сводка. Кошелёк с ней сверяет обезьянка
//! (tests/monkey), а шаги истории — tests/story.
use mur_glitch_core::{
    body::center,
    campaign::{Cargo, Chapter},
    catalog::{balance::NIGHT_END, Item, Tile},
    deflate::unpack,
    echo::song::Word,
    hero::Hurt,
    inventory::Stack,
    math::Vec2,
    skills::Skills,
    terrain::Biome,
    world::{
        work::Deal, Card, Cause, Command, FairAct, FairRule, GameWorld, KnockStage, Memo, Outcome,
        Player, Purse, RaidStage, Record, Sight, StoryStep, STEP,
    },
    worldgen::Cell,
};
use std::mem::replace;

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};
/// Ровный двор в небе: здесь никто не мешает.
const FLOOR: i32 = 14;
const HOME: i32 = 100;

fn at(right: i32) -> Cell {
    Cell {
        x: HOME + right,
        y: FLOOR - 1,
    }
}

fn yard() -> GameWorld {
    let mut world = GameWorld::new(31337, Biome::Meadow, PLAYER);
    world.is_idle = true;
    for x in HOME - 30..=HOME + 30 {
        world.set_tile(x, FLOOR, Tile::STEEL.0);
    }
    world.hero.teleport(center((HOME, FLOOR - 1)));
    let purse = Purse {
        fish: Some(20),
        ..Purse::default()
    };
    world.take_purse(purse, 42);
    world.play_turn(&[]);
    world
}

fn goal(text: &str, have: u32, need: u32) -> Card {
    Card {
        text: text.into(),
        title: String::new(),
        detail: String::new(),
        counter: "",
        have,
        need,
        icon: Item::NONE,
        letter: None,
        picto: None,
        at: None,
        make: None,
        paw: None,
        send: false,
        aim: None,
        desk: None,
        scheme: None,
        spare: None,
    }
}

fn sees(card: &Card) -> Sight<'_> {
    Sight {
        card: Some(card),
        ..Sight::default()
    }
}

/// Мир, его запись и все её строки. Мир стоит: меняется в нём только то, о чём скажет тест.
struct Run {
    world: GameWorld,
    record: Record,
    lines: Vec<String>,
}

impl Run {
    fn new(mut world: GameWorld) -> Self {
        let record = Record::new(&mut world);
        Self {
            world,
            record,
            lines: Vec::new(),
        }
    }

    fn step(&mut self, sight: &Sight) {
        self.record.step(&mut self.world, sight);
        self.lines.append(&mut self.record.take_lines());
    }

    /// Столько секунд перед глазами одно и то же, а игру трогают.
    fn see(&mut self, seconds: f64, sight: &Sight) {
        for _ in 0..(seconds / STEP).round() as usize {
            self.step(sight);
        }
    }

    /// Столько секунд игру не трогают.
    fn rest(&mut self, seconds: f64, card: &Card) {
        for step in 1..=(seconds / STEP).round() as usize {
            let still = step as f64 * STEP;
            self.step(&Sight {
                still,
                ..sees(card)
            });
        }
    }

    /// По клетке в секунду, от первой до последней.
    fn stroll(&mut self, cells: impl IntoIterator<Item = (i32, i32)>) {
        for cell in cells {
            self.world.hero.teleport(center(cell));
            self.see(1., &Sight::default());
        }
    }

    fn fall(&mut self) {
        self.world.hero.invuln = 0.;
        let hero = &mut self.world.hero;
        assert!(hero.strike(500., Vec2::default(), Hurt::Shadow));
        self.world.play_turn(&[]);
        self.step(&Sight::default());
    }

    /// Улететь в другой край. Отдаёт тот, что остался позади.
    fn fly(&mut self, land: GameWorld) -> GameWorld {
        self.world.voyage.flight = Some(0.);
        self.step(&Sight::default());
        let mut behind = replace(&mut self.world, land);
        behind.voyage.flight = None;
        behind
    }

    /// Карты путей: чей это край и что на ней.
    fn maps(&self) -> Vec<(String, Map)> {
        let charts = self.record.charts(&self.world).into_iter();
        charts
            .map(|chart| (chart.place, Map::read(&chart.file)))
            .collect()
    }

    fn dawn(&mut self) {
        let day = self.world.clock.day;
        self.world.clock.time = NIGHT_END - 0.000001;
        self.world.play_turn(&[]);
        assert_eq!(self.world.clock.day, day + 1);
        self.step(&Sight::default());
    }

    /// Какие строки прибавились: без времени и рамки.
    fn news(&mut self) -> Vec<String> {
        let words = |line: String| {
            let (_, words) = line.trim_matches(['|', ' ']).split_once(" | ").unwrap();
            words.to_string()
        };
        self.lines.drain(..).map(words).collect()
    }
}

/// Точек в клетке: на короткой карте они самые крупные.
const SIDE: usize = 6;

/// Карта, разобранная обратно: сколько точек в ширину и какой краской каждая.
struct Map {
    wide: usize,
    dots: Vec<[u8; 3]>,
}

impl Map {
    fn read(file: &[u8]) -> Self {
        let number = |at: usize| u32::from_be_bytes(file[at..at + 4].try_into().unwrap()) as usize;
        let (mut parts, mut at) = (Vec::new(), 8);
        while at < file.len() {
            let body = at + 8;
            let end = body + number(at);
            parts.push(&file[body..end]);
            at = end + 4;
        }
        let [_, paints, rows, _] = parts[..] else {
            panic!("частей {}", parts.len());
        };
        let (wide, tall) = (number(16), number(20));
        let rows = unpack(&rows[2..rows.len() - 4], (wide + 1) * tall).unwrap();
        let paint = |&number: &u8| paints.as_chunks::<3>().0[usize::from(number)];
        let dots = rows
            .chunks(wide + 1)
            .flat_map(|row| row[1..].iter().map(paint));
        let dots = dots.collect();
        Self { wide, dots }
    }

    fn size(&self) -> (usize, usize) {
        (self.wide, self.dots.len() / self.wide)
    }

    /// Чем закрашены середины клеток этого ряда.
    fn row(&self, y: usize) -> impl Iterator<Item = [u8; 3]> + '_ {
        let from = (y * SIDE + SIDE / 2) * self.wide;
        let dots = &self.dots[from..from + self.wide];
        dots.iter().copied().skip(SIDE / 2).step_by(SIDE)
    }

    /// Что нарисовано поверх этого ряда клеток: путь, начало и постройки.
    fn way(&self, y: usize) -> String {
        let sign = |dot: [u8; 3]| match dot {
            [51, 242, 76] => 'o',
            [255, 216, 51] => '#',
            _ if dot.contains(&255) && dot.contains(&38) => '-',
            _ => ' ',
        };
        self.row(y).map(sign).collect()
    }
}

#[test]
fn nothing_is_kept_until_someone_asks() {
    let mut world = yard();
    assert!(world.wish());
    assert_eq!(world.take_memos(), []);
    world.clock.day += 1;
    assert!(world.wish());
    world.mark_story(StoryStep::AnswerBack);
    let asked = [
        Memo::Story(StoryStep::AnswerBack),
        Memo::Fish(Cause::Star, 1),
    ];
    assert_eq!(world.take_memos(), asked);
    assert_eq!(world.take_memos(), []);
}

/// Прогон от входа до выхода — таким его и увидит взрослый.
#[test]
fn a_run_reads_from_the_first_goal_to_the_summary() {
    let mut run = Run::new(yard());
    let (dig, chest) = (goal("Накопай 5 земли", 2, 5), goal("Поставь сундук", 0, 1));
    run.see(5., &sees(&dig));
    run.rest(25., &dig);
    run.see(
        4.,
        &Sight {
            window: Some("рюкзак"),
            ..sees(&chest)
        },
    );
    run.world.bag.slots[0] = Stack::new(Item::CHEST, 1);
    run.world.bag.seen.insert(Item::CHEST);
    run.world.build_held(at(2)).unwrap();
    run.world.talk_to(0);
    assert!(run.world.wish());
    run.see(6., &sees(&chest));
    run.world.hero.teleport(center((HOME + 21, FLOOR - 1)));
    run.see(20., &sees(&dig));
    let told = "\
| 0:00 | цель: «Накопай 5 земли» 2/5 |
| 0:25 | **простой от 20 с** на «Накопай 5 земли» |
| 0:30 | цель: «Поставь сундук» 0/1 |
| 0:30 | снова играет после 0:25 простоя |
| 0:34 | поставил: Сундук |
| 0:34 | поговорил: Бабушка Мурлыка |
| 0:34 | впервые в лапах: Сундук |
| 0:34 | окно «рюкзак» — 0:04 |
| 1:00 | снова цель: «Накопай 5 земли» 2/5 |
| 1:00 | минута 1 · небо · построил: Сундук · рыбки +1 (падающая звезда 1) · прошёл 21 клетку · в окнах 4 с |";
    assert_eq!(run.lines.join("\n"), told);
    let summary = "\
Итог: 1:00 игры, целей 2, простоев от 20 с — 1 (самый долгий 0:25), гибелей 0.

История: снизу ещё не стучали.

## Сколько висела каждая цель

- «Накопай 5 земли» — 0:50 (2 раза)
- «Поставь сундук» — 0:10

## Что ребёнок делал

Больше всего — в окне (7 %) и ходил (2 %); дольше всего подряд — в окне 0:04 (с 0:30).

### На что ушло время

| занятие | время | доля |
|---|---|---|
| стоял | 0:54 | 90 % |
| в окне | 0:04 | 7 % |
| ходил | 0:01 | 2 % |
| строил | 0:01 | 2 % |

### Что делал

- построил: Сундук
- говорил: Бабушка Мурлыка
- окна: рюкзак 0:04
- прошёл 21 клетку

### Рыбки

- заработал 1 (падающая звезда 1)
- потратил 0

| день | пришло | ушло | в кошельке | хозяйство |
|---|---|---|---|---|
| 1 (не кончен) | 1 | 0 | 21 | — |

### Где был

| место | время |
|---|---|
| небо | 1:00 |

### Впервые в лапах

0:34 Сундук";
    assert_eq!(run.record.summary(&run.world), summary);
}

/// Сервер пишет тот же прогон одной записью, а строк и карт не копит.
#[test]
fn a_session_is_one_record() {
    let mut world = yard();
    let mut run = Run {
        record: Record::brief(&mut world),
        ..Run::new(world)
    };
    run.see(5., &Sight::default());
    assert_eq!(run.record.headline(), "стоял");
    run.world.bag.slots[0] = Stack::new(Item::CHEST, 1);
    run.world.bag.seen.insert(Item::CHEST);
    run.world.build_held(at(2)).unwrap();
    run.world.talk_to(0);
    assert!(run.world.wish());
    run.see(2., &Sight::default());
    run.stroll((1..=3).map(|step| (HOME + 5 * step, FLOOR - 1)));
    run.fall();
    let session = r#"{"sec":10,"activity":{"стоял":6,"ходил":3,"строил":1},"areas":{"небо":10},"did":{"build":{"Сундук":1},"fish":{"падающая звезда":1}},"talked":{"Бабушка Мурлыка":1},"firsts":[[5,"Сундук"]],"deaths":{"shadow":1},"walked":15,"deepest":0,"longest":["ходил",3,7]}"#;
    assert_eq!(run.record.session().to_json(), session);
    let headline =
        "больше всего — ходил (30 %) и строил (10 %); дольше всего подряд — ходил 0:03 (с 0:07)";
    assert_eq!(run.record.headline(), headline);
    assert!(run.lines.is_empty() && run.record.charts(&run.world).is_empty());
    // Тот же ответ у `ServerDiary.key_of` в Godot 4.7.2.
    assert_eq!(Record::tag(123_456_789), "705d96b9");
    assert_eq!(Record::tag(5_123_456_789_012_345_678), "d05764f1");
}

/// Две карточки мелькают по очереди — о прежней цели снова говорят, только когда она вернулась надолго.
#[test]
fn a_goal_is_named_once_and_again_when_it_stays() {
    let mut run = Run::new(yard());
    let cards = [
        goal("Накопай уголь", 0, 4),
        goal("Поговори с Искоркой", 0, 1),
    ];
    for card in cards.iter().cycle().take(20) {
        run.see(1., &sees(card));
    }
    let named = [
        "цель: «Накопай уголь» 0/4",
        "цель: «Поговори с Искоркой» 0/1",
    ];
    assert_eq!(run.news(), named);
    run.see(19., &sees(&cards[0]));
    assert!(run.news().is_empty());
    run.see(2., &sees(&cards[0]));
    assert_eq!(run.news(), ["снова цель: «Накопай уголь» 0/4"]);
}

#[test]
fn time_stands_while_the_game_is_out_of_sight() {
    let mut run = Run::new(yard());
    let card = goal("Накопай уголь", 0, 4);
    run.see(1., &sees(&card));
    run.news();
    run.record.leave();
    run.record.leave();
    run.rest(300., &card);
    run.record.come_back(305.);
    run.record.come_back(305.);
    run.see(1., &sees(&card));
    let away = [
        "окно игры в фоне (свернули, переключились или заблокировали экран)",
        "окно игры снова перед глазами — было в фоне 5:05",
    ];
    assert_eq!(run.news(), away);
    let summary = run.record.summary(&run.world);
    let outcome = summary.lines().next().unwrap();
    let words =
        "Итог: 0:02 игры, целей 1, простоев от 20 с — 0, гибелей 0, окно в фоне 1 раз (5:05).";
    assert_eq!(outcome, words);
}

#[test]
fn a_fall_a_full_bag_and_the_dawn_are_news() {
    let mut run = Run::new(yard());
    run.see(1., &sees(&goal("Накопай уголь", 0, 4)));
    run.news();
    run.fall();
    assert_eq!(run.news(), ["**гибель** на «Накопай уголь» — тени"]);
    run.world.wake_home();
    run.step(&Sight::default());
    assert!(run.news().is_empty());

    let world = &mut run.world;
    world.bag.slots.fill(Stack::new(Item::ELYTRA, 1));
    let at = world.hero.position;
    world.drops.spill(Stack::new(Item::COAL, 1), at, false);
    for _ in 0..300 {
        run.world.play_turn(&[]);
        run.step(&Sight::default());
    }
    // Очнулся он дома, у лагеря: туда же ведёт и строка о месте.
    assert_eq!(run.news(), ["рюкзак полон", "→ двор у Большого дерева"]);

    assert!(run.world.wish());
    run.dawn();
    let first =
        "**день 1 кончился**, рыбки: пришло 4 (рассвет 3, падающая звезда 1) · в кошельке 24";
    assert_eq!(run.news(), [first]);
    run.dawn();
    let second = "**день 2 кончился**, рыбки: пришло 3 (рассвет 3) · в кошельке 27";
    assert_eq!(run.news(), [second]);
    let summary = run.record.summary(&run.world);
    assert!(
        summary.contains("### Гибели\n\n- 0:01 на «Накопай уголь» — тени"),
        "{summary}"
    );
    let days = "\
| 1 | 4 | 0 | 24 | — |
| 2 | 3 | 0 | 27 | — |
| 3 (не кончен) | 0 | 0 | 27 | — |";
    assert!(summary.contains(days), "{summary}");
}

/// Последняя минута редко бывает целой, но и о ней в записи есть строка. А не попрощались — игра закрылась сама.
#[test]
fn leaving_the_world_closes_the_last_minute() {
    let mut run = Run::new(yard());
    run.world.talk_to(0);
    run.see(
        64.5,
        &Sight {
            window: Some("рюкзак"),
            ..Sight::default()
        },
    );
    run.news();
    run.record.finish("вышел из мира");
    run.lines = run.record.take_lines();
    let last = [
        "окно «рюкзак» — 1:04",
        "минута 2 · небо · в окнах 4 с",
        "вышел из мира",
    ];
    assert_eq!(run.news(), last);
}

/// Радистов слышит тот, кто подошёл к антенне.
#[test]
fn a_talk_at_the_aerial_is_a_step_of_the_story() {
    let mut world = GameWorld::new(31337, Biome::Meadow, PLAYER);
    (world.clock.time, world.knock.stage) = (0.3, KnockStage::Done);
    world.play_turn(&[]);
    let site = world.aerial.site.expect("радисты здесь");
    let step = Memo::Story(StoryStep::Aerial);
    let mut hears = |right: f64| {
        world.hero.teleport(site.root().offset(right, -11.));
        world.take_memos();
        world.play_turn(&[]);
        world.take_memos().contains(&step)
    };
    assert_eq!([hears(400.), hears(20.)], [false, true]);
}

/// К озеру котик ходит каждую ночь — об этом говорят раз в день, а о новом шаге всегда.
#[test]
fn the_usual_steps_of_the_story_are_told_once_a_day() {
    let mut run = Run::new(yard());
    let glint = "история: посветил на озеро — лапа ловила зайчика";
    for step in [
        StoryStep::Glint,
        StoryStep::Glint,
        StoryStep::StarWord,
        StoryStep::StarWord,
    ] {
        run.world.mark_story(step);
        run.step(&Sight::default());
    }
    let word = "история: дал имя новой вещи за озером";
    assert_eq!(run.news(), [glint, word, word]);
    run.dawn();
    run.news();
    run.world.mark_story(StoryStep::Glint);
    run.step(&Sight::default());
    assert_eq!(run.news(), [glint]);
    let summary = run.record.summary(&run.world);
    let steps = format!("- {glint} ×2, дал имя новой вещи за озером ×2\n");
    assert!(summary.contains(&steps), "{summary}");
}

/// Дошёл ли ребёнок до истории — первое, что спросит взрослый.
#[test]
fn the_record_says_how_far_the_story_went() {
    let mut world = yard();
    let tale = |world: &GameWorld| Record::tale(world).unwrap();
    assert_eq!(tale(&world), "снизу ещё не стучали");
    let steps = [
        (KnockStage::Called, "на стук ещё не ответил"),
        (KnockStage::Answered, "на стук ответил"),
        (KnockStage::Gift, "росток ждёт под колокольчиком"),
        (KnockStage::Done, "росток взят"),
    ];
    for (stage, words) in steps {
        world.knock.stage = stage;
        assert_eq!(tale(&world), words);
    }
    let song = &mut world.echo.song;
    song.awake = true;
    assert_eq!(tale(&world), "росток взят, цветок раскрылся");
    let song = &mut world.echo.song;
    song.color = 1;
    song.words.push(Word::default());
    song.gift = 1;
    let far = "росток взят, цветок раскрылся, имён за озером 2 из 7, семечко у рощи посажено";
    assert_eq!(tale(&world), far);
    let summary = Record::new(&mut world).summary(&world);
    assert!(
        summary.contains(&format!("\n\nИстория: {far}.\n\n")),
        "{summary}"
    );

    let workshop = GameWorld::new_workshop(1, Biome::Meadow, PLAYER, 1);
    assert_eq!(Record::tale(&workshop), None);
    // Игру начали в другом краю: стучат и там.
    let mut snow = GameWorld::new(31337, Biome::Snow, PLAYER);
    assert_eq!(tale(&snow), "снизу ещё не стучали");
    // Прилетел в дальний край: о стуке снизу помнит дом, а песня летит с котиком.
    snow.voyage.visited.push(Biome::Meadow);
    assert_eq!(Record::tale(&snow), None);
    snow.echo.song = world.echo.song.clone();
    assert_eq!(tale(&snow), far.replacen("росток взят, ", "", 1));
}

/// Налёты в каждом краю свои: прилетел туда, где тень давно прогнали, — это не новость.
#[test]
fn an_old_raid_of_another_land_is_not_news() {
    let mut run = Run::new(yard());
    let mut snow = GameWorld::new(31337, Biome::Snow, PLAYER);
    snow.raid.stage = RaidStage::Over;
    let home = replace(&mut run.world, snow);
    run.step(&Sight::default());
    assert!(run.news().is_empty(), "прилетел");
    run.world.raid.stage = RaidStage::Warned;
    run.step(&Sight::default());
    assert_eq!(run.news(), ["налёт 0: предупреждение"]);
    run.world = home;
    run.step(&Sight::default());
    assert!(run.news().is_empty(), "вернулся");
}

#[test]
fn a_chapter_tells_its_stages() {
    let world = GameWorld::begin_chapter(Chapter::ALL[0], PLAYER, Cargo::Bridge, false);
    let head = [
        "мир: Мурград, день 1, номер 31337",
        "глава «Огонёк на скатерти»",
    ];
    assert_eq!(Record::head(&world), head);
    let mut run = Run::new(world);
    run.step(&Sight::default());
    let first = "глава 1, эпизод 1. Белый огонёк (0 с от начала)";
    assert_eq!(run.news(), [first]);
    run.world.mission.as_mut().unwrap().stage += 1;
    run.step(&Sight::default());
    run.world.mission.as_mut().unwrap().took = Some(95.4);
    run.step(&Sight::default());
    let rest = [
        "глава 1, эпизод 2. Откуда свет? (0 с от начала)",
        "**глава пройдена** за 95 с, звёзд 3 из 3, гибелей 0",
    ];
    assert_eq!(run.news(), rest);
    let summary = run.record.summary(&run.world);
    let words = "Итог: 0:00 игры, целей 0, простоев от 20 с — 0, гибелей 0.";
    assert_eq!(summary, words);
}

#[test]
fn the_fair_stands_next_to_the_dawn() {
    let mut world = yard();
    (world.clock.day, world.clock.time) = (2, 0.2);
    world.set_fair_rule(FairRule::Fair);
    let mut run = Run::new(world);
    run.dawn();
    let alone = "**день 2 кончился**, рыбки: пришло 3 (рассвет 3) · в кошельке 23";
    assert_eq!(run.news(), [alone]);
    let reply = run.world.fulfil(Command::Trade(Deal::Fair(FairAct::Join)));
    assert!(matches!(reply, Outcome::Trade(Some(Ok(_)))), "{reply:?}");
    run.dawn();
    let joined = "ярмарка: полных смен ещё не было";
    assert_eq!(run.news()[1..], [joined]);
    run.dawn();
    let place = "ярмарка: очков за последнюю смену 0, место 1 из 3, флажков 0";
    assert_eq!(run.news()[1..], [place]);
}

/// По двору на восток: откуда вышел, где поставил сундук и где погиб. Синее — раньше, красное — позже.
#[test]
fn the_map_shows_the_way_and_its_marks() {
    let mut run = Run::new(yard());
    run.stroll((0..=10).map(|right| (HOME + right, FLOOR - 1)));
    run.world.bag.slots[0] = Stack::new(Item::CHEST, 1);
    run.world.build_held(at(11)).unwrap();
    run.step(&Sight::default());
    run.stroll((11..20).map(|right| (HOME + right, FLOOR - 1)));
    run.fall();
    let [(place, map)] = &run.maps()[..] else {
        panic!("карта одна");
    };
    assert_eq!((place.as_str(), map.size()), ("Мурград", (480, 270)));
    let floor = FLOOR as usize;
    assert_eq!(map.way(floor - 1).trim(), "ooo--------#---------");
    assert_eq!(map.way(floor - 3).trim(), "-   -", "крестик");
    let way: Vec<_> = map.row(floor - 1).filter(|dot| dot.contains(&38)).collect();
    assert_eq!([way[0][2], way[way.len() - 1][0]], [255, 255], "{way:?}");
    // Под лапами пол, над головой небо, а куда не заглядывал — темно.
    let (left, steel) = (35, run.world.catalog.tile(Tile::STEEL).color);
    let ground = [steel.r, steel.g, steel.b].map(|part| (part * 255.) as u8);
    let sees = |x: usize, y: usize| map.row(y).nth(x).unwrap();
    let land = [sees(left, floor), sees(left, floor - 5), sees(2, 40)];
    assert_eq!(land, [ground, [158, 198, 242], [17, 17, 22]]);
}

/// Очнулся и перенёсся — это не путь: линия начинается заново.
#[test]
fn a_leap_leaves_no_line() {
    let mut run = Run::new(yard());
    run.stroll((0..20).map(|right| (HOME + right, 13)));
    run.fall();
    run.world.wake_home();
    run.stroll((0..=10).map(|right| (HOME + right, 30)));
    run.stroll((130..=135).map(|right| (HOME + right, 30)));
    let (_, map) = &run.maps()[0];
    assert_eq!(map.way(20).trim(), "");
    let ways = map.way(30);
    let ways: Vec<_> = ways.split_whitespace().collect();
    assert_eq!(ways, ["-----------", "------"]);
}

/// Улетел — началась новая карта, а вернулся — продолжается прежняя.
#[test]
fn every_land_has_a_map_of_its_own() {
    let mut run = Run::new(yard());
    run.stroll((0..=10).map(|right| (HOME + right, 13)));
    let home = run.fly(GameWorld::new(31337, Biome::Snow, PLAYER));
    run.stroll((0..=5).map(|right| (HOME + right, 20)));
    let is_floor = |map: &Map| map.row(FLOOR as usize).nth(30) != Some([17, 17, 22]);
    let maps = run.maps();
    let seen = maps.iter().map(|(place, map)| {
        let ways = [13, 20].map(|y| map.way(y).trim().len());
        (place.as_str(), ways, is_floor(map))
    });
    let seen: Vec<_> = seen.collect();
    assert_eq!(seen, [("Мурград", [12, 0], true), ("Снег", [0, 7], false)]);

    run.fly(home);
    run.stroll((0..=5).map(|right| (HOME + right, 30)));
    let maps = run.maps();
    let ways = maps
        .iter()
        .map(|(_, map)| [13, 20, 30].map(|y| map.way(y).trim().len()));
    assert_eq!(ways.collect::<Vec<_>>(), [[12, 0, 6], [0, 7, 0]]);
}

/// Клетка на карте тем мельче, чем дальше он ушёл, а вся картинка — не шире 1600 точек.
#[test]
fn a_long_way_fits_the_map() {
    let sizes = [(0, 480, 270), (300, 1284, 180), (639, 1280, 90)];
    for (far, wide, tall) in sizes {
        let mut run = Run::new(yard());
        run.stroll([(0, 13), (far, 13)]);
        assert_eq!(run.maps()[0].1.size(), (wide, tall), "{far}");
    }
}
