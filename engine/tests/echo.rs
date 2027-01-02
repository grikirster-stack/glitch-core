//! Лапа из озера глазами игрока: звёздочка, первый цветок, имя рощи и голоса двора. Дословно историю сверяет
//! examples/verify_paw.rs.
use mur_glitch_core::{
    body::center,
    canvas::Canvas,
    catalog::{
        balance::{BOMB_WIDE_RADIUS, DUSK_START},
        Machine, Tile,
    },
    echo::{
        horizon::Lit,
        song::{Shape, SCALE},
        Art,
    },
    inventory::Stack,
    legacy_save::LegacySave,
    math::Vec2,
    paws::Hands,
    skills::Skills,
    sky::Sky,
    sound::{Cue, Sound},
    terrain::{Biome, Lands, WIDTH},
    world::{petal, Deed, GameWorld, Guest, Input, Player, Purse, Sower, Work, STEP},
    worldgen::Cell,
};

#[path = "echo/lumin.rs"]
mod lumin;

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};
const FRIEND: i64 = 77;
const NOON: f64 = 0.4;
const NIGHT: f64 = 0.85;
/// Куда показывают от ладони: на саму лапу и на рисунок места слева от неё.
const PALM: (f64, f64) = (0., -30.);
const PLACE: (f64, f64) = (-51., -42.);

/// Мир у озера и всё, что котику там сказали и что он слышал.
struct Lake {
    world: GameWorld,
    said: Vec<String>,
    heard: Vec<Cue>,
}

impl Lake {
    /// Полдень первого дня, рюкзак пуст, а у озера ещё тихо.
    fn asleep() -> Self {
        let mut world = GameWorld::new(31337, Biome::Meadow, PLAYER);
        world.sower.nick = "Мура".into();
        world.bag.slots.fill(Stack::EMPTY);
        world.clock.time = NOON;
        Self {
            world,
            said: Vec::new(),
            heard: Vec::new(),
        }
    }

    /// Лапа уже проснулась, и котик стоит у неё на берегу.
    fn new() -> Self {
        let mut lake = Self::asleep();
        lake.world.echo.song.awake = true;
        lake.live(0.1);
        lake.come(32.);
        lake.live(0.1);
        lake
    }

    /// То же, а роща уже поёт «На-на», и двор сделал эти дела.
    fn singing(deeds: &[Shape]) -> Self {
        let mut lake = Self::new();
        let song = &mut lake.world.echo.song;
        (song.fallen, song.color, song.beats) = (true, 2, 2);
        for &shape in deeds {
            song.remember(shape);
        }
        lake
    }

    /// Поверхность воды под ладонью.
    fn paw(&self) -> Vec2 {
        self.world.echo.shore.expect("у лагеря есть озеро").at()
    }

    /// Встать на берегу на таком расстоянии от ладони.
    fn come(&mut self, away: f64) {
        let shore = self.world.echo.shore.unwrap();
        let away = if shore.is_right() { away } else { -away };
        let ground = f64::from(shore.palm.y * 16) - 11.;
        let at = Vec2::new(self.paw().x() + away, ground);
        self.world.hero.teleport(at);
    }

    fn play(&mut self, input: Input) {
        self.world.play(input);
        self.said.append(&mut self.world.said);
        self.heard.append(&mut self.world.ear.cues);
    }

    fn live(&mut self, seconds: f64) {
        for _ in 0..(seconds / STEP).round() as usize {
            self.play(Input::default());
        }
    }

    /// Нажать E, показывая на точку от ладони.
    fn press(&mut self, (x, y): (f64, f64)) {
        self.press_at(self.paw().offset(x, y));
    }

    fn press_at(&mut self, at: Vec2) {
        let hands = Hands {
            at,
            ..Hands::default()
        };
        for touch in [true, false] {
            self.play(Input {
                hands,
                touch,
                ..Input::default()
            });
        }
    }

    fn hold(&mut self, color: u8) {
        self.world.bag.slots[0] = Stack::new(petal(color), 1);
        self.live(STEP);
    }

    fn hint(&self) -> String {
        self.world.paw_hint(self.paw().offset(PALM.0, PALM.1))
    }

    fn has(&self, words: &str) -> bool {
        self.said.iter().any(|line| line.contains(words))
    }

    /// Мяуканье такой громкости: лапа поёт громче, роща вдали — тише.
    fn meows(&self, volume: f32) -> usize {
        let cues = self.heard.iter();
        cues.filter(|cue| cue.sound == Sound::CatMeow && cue.volume == volume)
            .count()
    }

    fn drawn(&self, art: &Art) -> usize {
        let mut canvas = Canvas::default();
        self.world.draw_echo(&mut canvas, art, false);
        canvas.list.len()
    }

    fn build(&mut self, kind: Machine, cell: Cell) -> usize {
        self.world.build(kind, cell).unwrap();
        self.world.building_at(cell).unwrap()
    }

    /// Горелка в этой клетке минуту светит в сторону `dir`, от «вправо» по часовой стрелке.
    fn shine(&mut self, cell: Cell, dir: u8, color: u8) {
        let i = self.build(Machine::Burner, cell);
        for _ in 0..dir {
            self.world.turn(i).unwrap();
        }
        let Work::Burner(burner) = &mut self.world.buildings[i].work else {
            unreachable!();
        };
        (burner.left, burner.color) = (60., color);
    }

    /// Что ему сказал Гость.
    fn guest_lines(&self) -> Vec<&str> {
        let said = self.said.iter().map(String::as_str);
        said.filter(|line| line.starts_with("Гость")).collect()
    }
}

/// Середина головы над лапой: сколько их и которая слева.
fn head(i: i32, count: i32) -> (f64, f64) {
    let x = (i * 2 - count + 1) * 16;
    (x.into(), if x.abs() > 60 { -79. } else { -85. })
}

#[test]
fn a_star_falls_into_the_lake_on_the_second_evening() {
    let art = Art::default();
    let mut lake = Lake::asleep();
    lake.world.clock.time = DUSK_START;
    lake.live(1.2);
    assert!(!lake.world.echo.song.fallen, "первый вечер — стуку снизу");
    assert_eq!(lake.drawn(&art), 0);
    (lake.world.clock.day, lake.world.clock.time) = (2, DUSK_START);
    lake.live(1.2);
    assert!(lake.world.echo.song.fallen);
    assert!(lake.drawn(&art) > 0, "звёздочка летит");
    lake.live(2.);
    assert_eq!(lake.drawn(&art), 0, "упала, а лапа ещё спит");
    assert!(lake.said.iter().all(|line| !line.contains("тянется лапа")));
}

#[test]
fn the_first_flower_wakes_the_paw() {
    let mut lake = Lake::asleep();
    let (x, y) = (lake.world.land.camp.x + 40, 20);
    lake.world.set_tile(x, y + 1, Tile::GRASS.0);
    let bud = lake.build(Machine::LightBud, Cell { x, y });
    lake.shine(Cell { x: x - 3, y }, 0, 2);
    let Work::Bud(state) = &mut lake.world.buildings[bud].work else {
        unreachable!();
    };
    state.grow = 0.9999;
    lake.live(1.5);
    assert!(lake.world.echo.song.awake, "цветок раскрылся");
    assert!(lake.has("Из озера тянется лапа! Покажи ей лепесток света."));
    assert!(lake.drawn(&Art::default()) > 0);
}

#[test]
fn a_petal_names_the_grove_and_stays_with_the_cat() {
    let mut lake = Lake::new();
    assert_eq!(lake.hint(), "Лапа ждёт лепесток света");
    lake.press(PALM);
    assert!(lake.has("На ладони — след лепестка"));
    lake.hold(2);
    assert_eq!(lake.hint(), "[E] — показать лепесток. Он останется у тебя");
    lake.press(PALM);
    assert_eq!(lake.hint(), "[E] — спеть «На-на-на». Шаг назад — два слога");
    lake.live(1.5);
    assert_eq!(lake.meows(-5.), 3, "лапа пропела три слога");

    // Отошёл — имя короче, и лапа поёт его заново.
    lake.come(60.);
    lake.live(1.);
    assert_eq!(lake.hint(), "[E] — спеть «На-на». Шаг ближе — три слога");
    assert_eq!(lake.meows(-5.), 5);
    lake.press(PALM);
    let song = &lake.world.echo.song;
    assert_eq!((song.color, song.beats), (2, 2));
    assert!(lake.has("«На-на!» Смотри, за озером выросла роща. Она поёт за тобой!"));
    assert_eq!(lake.world.bag.count_of(petal(2)), 1);
    assert!(lake.world.far_grove().is_some());
    lake.live(4.);
    assert_eq!((lake.meows(-5.), lake.meows(-11.)), (7, 2), "роща отвечает");
    assert_eq!(lake.hint(), "[E] — позвать рощу «На-на»");
    let mut pages = lake.world.chronicle.pages("", true);
    assert!(pages.any(|(_, events)| events == ["За озером выросла роща «На-на»"]));
    drop(pages);

    let data = lake.world.save();
    let world = GameWorld::open(LegacySave { data }, PLAYER).unwrap();
    let song = &world.echo.song;
    assert_eq!((song.color, song.beats, song.awake), (2, 2, true));
}

#[test]
fn a_new_voice_waits_for_a_deed_of_the_yard_and_picks_a_friend() {
    let mut lake = Lake::singing(&[]);
    lake.hold(1);
    assert_eq!(lake.hint(), "[E] — узнать, что построить во дворе");
    lake.press(PALM);
    assert!(lake.has("Пусть удочка поймает рыбку."));
    for shape in [Shape::Lake, Shape::Cottage] {
        lake.world.echo.song.remember(shape);
    }
    let words = "[E] Дать имя · Озеро · лепесток останется";
    assert_eq!(lake.hint(), words);
    lake.press(PALM);
    assert!(lake.has("Выбери второй голос сверху."));
    let words = "[E] Озеро «Лу-на-лу» · выбери голос над лапой";
    assert_eq!(lake.hint(), words);

    // Над лапой две головы: роща и новый голос. Показать на него — он споёт и второй слог.
    let paw = lake.paw();
    let (x, y) = head(1, 2);
    let words = "[E] — выбрать второй голос";
    assert_eq!(lake.world.paw_hint(paw.offset(x, y)), words);
    lake.press((x, y));
    assert!(lake.hint().starts_with("[E] Озеро «Лу-лу-лу»"));
    let words = "[E] — выбрать другую форму";
    assert_eq!(lake.world.paw_hint(paw.offset(PLACE.0, PLACE.1)), words);
    lake.press(PLACE);
    assert!(lake.hint().starts_with("[E] Домик «Лу-лу-лу»"));
    lake.press(PALM);
    let [word] = &lake.world.echo.song.words[..] else {
        panic!("имя одно");
    };
    assert_eq!((word.shape, word.color), (Shape::Cottage, 1));
    assert_eq!(word.notes, [1, 1, 1]);
    assert!(lake.has("Домик «Лу-лу-лу»! Голосов теперь 2 из 7."));

    // Знакомый голос лапа просто зовёт, и с пустой лапкой — рощу.
    assert_eq!(lake.hint(), "[E] Домик «Лу-лу-лу»");
    lake.world.bag.slots[0] = Stack::EMPTY;
    assert_eq!(lake.hint(), "[E] — позвать рощу «На-на»");
    lake.said.clear();
    lake.press(PALM);
    assert!(lake.has("Мудрец: какой голос прячется в этом свете?"));
}

#[test]
fn a_lamp_of_the_yard_becomes_a_beacon_beyond_the_lake() {
    let mut lake = Lake::singing(&[]);
    assert!(!lake.world.echo.song.knows(Shape::Beacon));
    let lamp = Cell {
        x: lake.world.land.camp.x + 40,
        y: 20,
    };
    lake.build(Machine::SignalLamp, lamp);
    lake.shine(
        Cell {
            x: lamp.x - 3,
            ..lamp
        },
        0,
        1,
    );
    lake.live(0.5);
    assert!(lake.world.echo.song.knows(Shape::Beacon));
    assert!(!lake.world.echo.song.knows(Shape::Mill));
}

#[test]
fn a_tune_on_the_piano_is_answered_by_the_grove() {
    let mut lake = Lake::singing(&[]);
    let shore = lake.world.echo.shore.unwrap();
    let away = if shore.is_right() { 1 } else { -1 };
    let cell = Cell {
        x: shore.bank.x + 6 * away,
        y: shore.bank.y - 1,
    };
    let piano = lake.build(Machine::Piano, cell);
    lake.world
        .hero
        .teleport(center((cell.x, cell.y)).offset(18., 0.));
    assert_eq!(lake.world.piano_song(piano), Some(vec![2, 2]));
    let place = cell.y as usize * WIDTH + cell.x as usize;
    lake.world.beams.at_mut(place).unwrap().dir = 1; // РЕ — голос рощи.
    lake.live(0.1);
    lake.heard.clear();
    for _ in 0..2 {
        lake.press_at(center((cell.x, cell.y)));
        lake.live(0.2);
    }
    assert_eq!((lake.meows(-4.), lake.meows(-11.)), (2, 0));
    let mut canvas = Canvas::default();
    lake.world.draw_piano_song(&mut canvas, &Art::default());
    assert!(!canvas.list.is_empty(), "звёздочки над клавишами");
    lake.live(2.);
    assert_eq!((lake.meows(-4.), lake.meows(-11.)), (2, 2));

    // Чужая нота песенку обрывает.
    lake.world.beams.at_mut(place).unwrap().dir = 0;
    lake.press_at(center((cell.x, cell.y)));
    lake.live(2.);
    assert_eq!((lake.meows(-4.), lake.meows(-11.)), (3, 2));
}

#[test]
fn the_paw_leaves_the_bank_to_a_rod_and_hides_from_trouble() {
    let mut lake = Lake::singing(&[]);
    let shore = lake.world.echo.shore.unwrap();
    assert!(lake.world.reaches_paw());
    lake.world.rainbow.hold = Some(30.);
    lake.live(0.1);
    assert!(!lake.world.reaches_paw() && lake.drawn(&Art::default()) == 0);
    lake.world.rainbow.hold = None;
    lake.live(0.1);
    assert!(lake.world.reaches_paw());
    lake.build(Machine::Rod, shore.bank);
    lake.live(1.1);
    let other = lake.world.echo.shore.unwrap();
    assert_eq!(other.is_right(), !shore.is_right());
    assert!(!lake.world.reaches_paw(), "лапа теперь на другом берегу");
}

#[test]
fn the_paw_stays_in_a_lake_that_got_shallow() {
    let mut lake = Lake::singing(&[]);
    let shore = lake.world.echo.shore.unwrap();
    let is_wet = |lake: &Lake, x, y| lake.world.cells.tile(x, y) == Tile::WATER.0;
    // Под озером копали, и два верхних ряда утекли.
    for y in shore.palm.y..shore.palm.y + 2 {
        for x in shore.palm.x - 40..shore.palm.x + 40 {
            if is_wet(&lake, x, y) {
                lake.world.set_tile(x, y, Tile::AIR.0);
            }
        }
    }
    lake.live(1.1);
    let lower = lake.world.echo.shore.unwrap();
    assert_eq!(lower.palm.y, shore.palm.y + 2, "{lower:?}");
    assert_eq!(lower.is_right(), shore.is_right());
    assert!((lower.palm.x - shore.palm.x).abs() < 12, "озеро то же");
    assert!(is_wet(&lake, lower.palm.x, lower.palm.y));
    lake.come(32.);
    lake.live(0.1);
    assert!(lake.world.reaches_paw());

    // А вытекла вся вода — лапа уходит к другому озеру.
    for y in shore.palm.y..shore.palm.y + 12 {
        for x in shore.palm.x - 40..shore.palm.x + 40 {
            if is_wet(&lake, x, y) {
                lake.world.set_tile(x, y, Tile::AIR.0);
            }
        }
    }
    lake.live(1.1);
    let other = lake.world.echo.shore.unwrap();
    assert!((other.palm.x - shore.palm.x).abs() > 40, "{other:?}");
}

/// Вода из озера ложится на дно воронки, ещё оседает — и лапа живёт там.
#[test]
fn bombs_do_not_drive_the_paw_away() {
    let mut lake = Lake::asleep();
    lake.world.is_idle = true;
    lake.world.echo.song.awake = true;
    lake.live(1.2);
    for blast in 1..=8 {
        let palm = lake.world.echo.shore.unwrap().palm;
        lake.world.detonate(palm, BOMB_WIDE_RADIUS, 0);
        lake.live(6.);
        lake.world.clock.time = NOON;
        lake.live(1.2);
        assert!(lake.world.echo.shore.is_some(), "взрыв {blast}: лапы нет");
    }
    lake.come(32.);
    lake.hold(2);
    assert!(lake.world.reaches_paw());
    lake.press(PALM);
    lake.press(PALM);
    assert!(
        lake.world.far_grove().is_some(),
        "имя роще дают и у воронки"
    );
}

#[test]
fn the_paw_hunts_a_sunbeam_and_says_so_once() {
    let mut lake = Lake::singing(&[]);
    let palm = lake.world.echo.shore.unwrap().palm;
    let side = if lake.world.echo.shore.unwrap().is_right() {
        -3
    } else {
        3
    };
    lake.shine(
        Cell {
            x: palm.x + side,
            y: palm.y - 5,
        },
        1,
        4,
    );
    lake.heard.clear();
    lake.live(12.);
    let splashes = lake
        .heard
        .iter()
        .filter(|cue| cue.sound == Sound::BirdSplash);
    let splashes = splashes.count();
    assert!((2..=3).contains(&splashes), "{splashes}");
    assert_eq!(lake.meows(-5.), splashes, "имени у синего нет — одна нота");
    let told = |lake: &Lake| {
        let glints = lake
            .said
            .iter()
            .filter(|line| line.starts_with("Лапа ловит"));
        glints.count()
    };
    assert_eq!(told(&lake), 1);
    assert!(lake
        .world
        .paw_ink("Лапа ловит солнечного зайчика! Подвинь луч — и он поскачет дальше.")
        .is_some());
    assert!(lake.world.paw_ink("Рюкзак полон").is_none());
}

#[test]
fn a_guest_comes_in_the_first_calm_night_after_the_third_name() {
    let mut lake = Lake::singing(&[Shape::Lake, Shape::Mill]);
    let song = &mut lake.world.echo.song;
    assert!(song.learn(Shape::Lake, 1, &[1, 2]) && song.learn(Shape::Mill, 4, &[4, 1]));
    lake.world.clock.time = NIGHT;
    lake.live(1.);
    assert!(lake.guest_lines().is_empty(), "он сначала молчит");
    lake.live(1.);
    let words =
        "Гость во сне: «На-на… Там у вещей не было имён. Теперь они зовут друг друга. Ми-лу!»";
    assert_eq!(lake.guest_lines(), [words]);
    lake.live(8.);
    let dream = |world: &GameWorld| {
        let file = world.save();
        let song = file.get("game").and_then(|game| game.get("star_echo"));
        song.map_or(0, |song| song.int("dream", 0))
    };
    assert_eq!(dream(&lake.world), 3);
    lake.said.clear();
    lake.live(4.);
    assert!(lake.guest_lines().is_empty(), "этот сон уже был");
}

#[test]
fn friends_share_the_grove_and_everyone_tries_a_name_alone() {
    let mut lake = Lake::singing(&[Shape::Lake]);
    let friend = lake.world.join(Guest {
        uid: FRIEND,
        player: PLAYER,
        purse: Purse::default(),
        book: Lands::default(),
        album: Lands::default(),
        laurels: Default::default(),
        sower: Sower {
            nick: "Том".into(),
            ..Sower::default()
        },
        look: None,
        sewn: Default::default(),
        word: None,
        greets: Default::default(),
    });
    lake.hold(1);
    lake.press(PALM);
    assert!(lake.hint().starts_with("[E] Озеро «Лу-на"));
    let paw = lake.paw();
    lake.world.pass_turn(friend);
    assert!(
        !lake.world.paw_hint(paw).contains("Озеро «"),
        "друг ничего не примеряет"
    );
    lake.world.share_turn();
    lake.world.play(Input {
        hands: Hands {
            at: paw.offset(PALM.0, PALM.1),
            ..Hands::default()
        },
        touch: true,
        ..Input::default()
    });
    let last = lake.world.said.last().unwrap();
    assert!(last.ends_with("Голосов теперь 2 из 7."), "{last}");
    lake.world.pass_turn(friend);
    let told = &lake.world.said;
    let words = "Мура даёт имя за озером: Озеро";
    assert!(told.iter().any(|line| line.starts_with(words)), "{told:?}");
    assert!(lake.world.far_grove().is_some());
}

#[test]
fn the_stick_reaches_every_head_while_a_name_is_tried() {
    let mut lake = Lake::singing(&[Shape::Lake]);
    let far = |lake: &Lake| {
        let at = lake.world.aim_with_stick(Vec2::new(0., -1.), false);
        at.distance_to(lake.world.hero.position)
    };
    let usual = far(&lake);
    lake.hold(1);
    lake.press(PALM);
    assert_eq!(far(&lake), 216.);
    assert!(usual < 100., "{usual}");
}

/// Музыка молчит.
const SILENT: &[Lit] = &[];

#[test]
fn the_grove_stands_on_the_side_of_the_shore_and_one_island_answers() {
    let size = (640, 360);
    let mut lake = Lake::singing(&[Shape::Lake]);
    let mut sky = Sky::new(Biome::Meadow, None, size, &lake.world.clock);
    let paint = |sky: &Sky| {
        let mut pixels = vec![0; (size.0 * size.1) as usize];
        sky.draw(&mut pixels, size.1, (4000, 600), 77.5);
        pixels
    };
    let changed = |before: &[u32], after: &[u32]| {
        let dots = before.iter().zip(after).enumerate();
        let dots = dots.filter(|(_, (a, b))| a != b);
        dots.map(|(i, _)| (i as i32 % size.0, i as i32 / size.0))
            .collect::<Vec<_>>()
    };
    let empty = paint(&sky);
    sky.grow(&lake.world, None, SILENT);
    let grove = paint(&sky);
    let dots = changed(&empty, &grove);
    let is_right = lake.world.echo.shore.unwrap().is_right();
    assert!(dots.len() > 1000);
    assert!(dots.iter().all(|&(x, _)| (x > size.0 / 2) == is_right));

    assert!(lake.world.echo.song.learn(Shape::Lake, 1, &[1, 2]));
    sky.grow(&lake.world, None, SILENT);
    let islands = paint(&sky);
    assert!(changed(&grove, &islands).len() > 300);
    // Лапа зовёт озеро: отзывается его островок, а роща стоит как стояла.
    lake.hold(1);
    lake.press(PALM);
    lake.live(1.7);
    let (voice, pulse) = lake.world.singer.echo();
    assert_eq!(voice, Shape::Lake);
    assert!(pulse > 0.);
    sky.grow(&lake.world, None, SILENT);
    let answer = changed(&islands, &paint(&sky));
    assert!(
        !answer.is_empty() && answer.len() < 1200,
        "{}",
        answer.len()
    );
    let target = lake.world.target(lake.world.aim_cell(lake.paw()));
    assert_eq!(target.map(|target| target.deed), Some(Deed::Paw));
    // Имя поёт музыка — светится то же место, а над ним летит нотка. Живой голос у озера светит ярче.
    let mut quiet = Lake::singing(&[Shape::Lake]);
    assert!(quiet.world.echo.song.learn(Shape::Lake, 1, &[1, 2]));
    let mut sky = Sky::new(Biome::Meadow, None, size, &quiet.world.clock);
    let mut glows = |sung: &[Lit]| {
        sky.grow(&quiet.world, None, sung);
        paint(&sky)
    };
    let still = glows(SILENT);
    let mut lit = |shape, left| {
        let syllable = 0;
        let lit = Lit {
            shape,
            syllable,
            left,
        };
        changed(&still, &glows(&[lit]))
    };
    let (grove, isle) = (lit(Shape::Grove, 1.), lit(Shape::Lake, 1.));
    assert!(grove.len() > 300 && isle.len() > 100);
    let both = grove.iter().filter(|dot| isle.contains(dot)).count();
    assert!(both < 20, "светится одно место: общих точек {both}");
    let highest = |dots: &[(i32, i32)]| dots.iter().map(|dot| dot.1).min().unwrap();
    assert!(
        highest(&lit(Shape::Lake, 0.4)) < highest(&isle),
        "нотка взлетает"
    );
}

/// Двум последним местам имена дают уже в новом мире. Вернулся домой — за озером видно и их, а остальные не сдвинулись.
#[test]
fn names_given_in_the_new_world_are_seen_from_home() {
    let size = (640, 360);
    let mut lake = Lake::singing(&[Shape::Lake]);
    let song = &mut lake.world.echo.song;
    (song.color, song.beats) = (SCALE[0], 2);
    for (i, shape) in Shape::ALL.into_iter().enumerate().take(7).skip(1) {
        song.remember(shape);
        assert!(song.learn(shape, SCALE[i], &[SCALE[i], SCALE[0], SCALE[i]]));
    }
    assert!(song.plant(SCALE[2]));
    let mut sky = Sky::new(Biome::Meadow, None, size, &lake.world.clock);
    let mut look = |world: &GameWorld| {
        sky.grow(world, None, SILENT);
        let mut pixels = vec![0; (size.0 * size.1) as usize];
        sky.draw(&mut pixels, size.1, (4000, 600), 77.5);
        pixels
    };
    let mut seen = look(&lake.world);
    for (shape, name) in [(Shape::Beacon, [1, 3]), (Shape::Mill, [2, 3])] {
        assert!(lake.world.echo.song.finish(shape, &name));
        let next = look(&lake.world);
        let dots = seen.iter().zip(&next).filter(|(a, b)| a != b).count();
        assert!((60..400).contains(&dots), "{shape:?}: {dots}");
        seen = next;
    }
}

#[test]
fn a_guest_sees_his_own_grove_where_the_world_has_none() {
    let size = (640, 360);
    let lake = Lake::singing(&[Shape::Lake]);
    let own = lake.world.echo.song.clone();
    assert_ne!(own.color, 0);
    let paint = |sky: &Sky| {
        let mut pixels = vec![0; (size.0 * size.1) as usize];
        sky.draw(&mut pixels, size.1, (4000, 600), 77.5);
        pixels
    };
    // Мир на сервере, у которого своей рощи нет.
    let bare = GameWorld::new(31337, Biome::Meadow, PLAYER);
    assert!(bare.far_grove().is_none());
    let mut sky = Sky::new(Biome::Meadow, None, size, &bare.clock);
    let empty = paint(&sky);
    sky.grow(&bare, None, SILENT);
    assert!(paint(&sky) == empty);
    sky.grow(&bare, Some(&own), SILENT);
    let seen = paint(&sky);
    // Отсюда до неё далеко: она меньше, чем дома, и стоит у самого края, чтобы в небе хватило места словам.
    let changed = (0..seen.len()).filter(|&dot| seen[dot] != empty[dot]);
    let columns: Vec<i32> = changed.map(|dot| dot as i32 % size.0).collect();
    assert!((300..1000).contains(&columns.len()), "{}", columns.len());
    let middle = size.0 * 22 / 100..size.0 * 78 / 100;
    assert!(!columns.iter().any(|column| middle.contains(column)));
    // Своя роща мира главнее: гость видит её, а не свою.
    let mut other = own.clone();
    other.color = if own.color == 1 { 2 } else { 1 };
    let mut sky = Sky::new(Biome::Meadow, None, size, &lake.world.clock);
    sky.grow(&lake.world, None, SILENT);
    let world_grove = paint(&sky);
    sky.grow(&lake.world, Some(&other), SILENT);
    assert!(paint(&sky) == world_grove);
}

/// В лапке знакомый лепесток, а новый — на дне рюкзака: E у лапы достаёт его сама. В Godot лапа просила взять его, и на
/// телефоне это ещё четыре нажатия.
#[test]
fn the_kitty_takes_the_new_petal_out_of_the_bag_himself() {
    let lake = |deeds: &[Shape]| {
        let mut lake = Lake::singing(deeds);
        lake.hold(2);
        lake.world.bag.slots[12] = Stack::new(petal(1), 1);
        lake
    };
    let held = |lake: &Lake| lake.world.bag.selected_stack().item;
    let mut ready = lake(&[Shape::Lake]);
    assert_eq!(ready.hint(), "[E] Дать имя · Озеро · лепесток останется");
    ready.press(PALM);
    assert!(held(&ready) == petal(1) && ready.has("Выбери второй голос сверху"));
    ready.press(PALM);
    assert!(ready.has("Голосов теперь 2 из 7."));

    // Показал на голову рощи — слушает её, и в лапке всё остаётся как было.
    let mut asked = lake(&[Shape::Lake]);
    assert!(asked.world.echo.song.learn(Shape::Lake, 4, &[4, 2, 4]));
    asked.world.echo.song.remember(Shape::Cottage);
    asked.live(STEP);
    asked.press(head(0, 2));
    assert_eq!(held(&asked), petal(2));

    // Двор нового дела не сделал: лепесток лежит, а E зовёт рощу.
    let mut early = lake(&[]);
    assert!(early.hint().starts_with("[E] — позвать рощу"));
    early.press(PALM);
    assert_eq!(held(&early), petal(2));

    let mut godot = lake(&[Shape::Lake]);
    godot.world.bell_only = true;
    godot.press(PALM);
    assert!(held(&godot) == petal(2) && godot.has("Возьми его в лапку и покажи лапе"));
}
