//! Мурра потягивается во сне: с какого утра, как часто, что об этом говорят и чему она не мешает. Волну на экране проверяет
//! клиент: scene/stretch/tests.rs.
use mur_glitch_core::{
    aerial::{Voice, MURRA_TALKS},
    body::center,
    godot::Variant,
    inventory::Stack,
    legacy_save::LegacySave,
    lore::{Page, PARTS},
    math::Vec2,
    paws::Hands,
    skills::Skills,
    sound::Sound,
    terrain::Biome,
    world::{
        stretch::{bow, words},
        GameWorld, Input, KnockStage, Player, STEP,
    },
    worldgen::Cell,
};

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};
/// Солнце уже встало, до ночи далеко.
const MORNING: f64 = 0.1;
const NOON: f64 = 0.4;
const ALL: [u8; 7] = [0, 1, 2, 3, 4, 5, 6];
const FIRST: &str = "Это Мурра потягивается во сне!";

/// Край, всё, что сказали и что было слышно, и сколько раз она потянулась.
struct Land {
    world: GameWorld,
    said: Vec<String>,
    heard: Vec<Sound>,
    count: usize,
}

impl Land {
    fn new(biome: Biome, letters: &[u8]) -> Self {
        let mut world = GameWorld::new(31337, biome, PLAYER);
        world.bag.slots.fill(Stack::EMPTY);
        world.knock.stage = KnockStage::Done;
        world.clock.time = NOON;
        let mut data = world.save();
        let parts = |&land: &u8| (0..PARTS).map(move |part| Page::Letter { land, part });
        let pages = letters.iter().flat_map(parts).map(Page::number);
        let diary = data.get_mut("tech").unwrap();
        diary.set("read_chapters", Variant::from_iter(pages));
        Self::open(data)
    }

    fn open(data: Variant) -> Self {
        Self {
            world: GameWorld::open(LegacySave { data }, PLAYER).unwrap(),
            said: Vec::new(),
            heard: Vec::new(),
            count: 0,
        }
    }

    fn play(&mut self, input: Input) {
        self.world.hero.hp = self.world.traits.max_hp;
        let was = self.world.murra.stretch.is_some();
        self.world.play(input);
        self.count += usize::from(!was && self.world.murra.stretch.is_some());
        self.said.append(&mut self.world.said);
        let cues = self.world.ear.cues.drain(..);
        self.heard.extend(cues.map(|cue| cue.sound));
    }

    fn live(&mut self, seconds: f64) {
        for _ in 0..(seconds / STEP).round() as usize {
            self.play(Input::default());
        }
    }

    /// Следующее утро, первые его полминуты. Потянулась ли она.
    fn morning(&mut self) -> bool {
        self.world.clock.day += 1;
        self.world.clock.time = MORNING;
        let count = self.count;
        self.live(30.);
        self.count > count
    }

    fn told(&self) -> usize {
        self.said.iter().filter(|line| line.contains(FIRST)).count()
    }

    /// Прочитать этот терминал.
    fn read(&mut self, cell: Cell) {
        let at = center((cell.x, cell.y));
        self.world.hero.teleport(at.offset(10., -3.));
        let hands = Hands {
            at,
            ..Hands::default()
        };
        let input = Input {
            hands,
            touch: true,
            ..Input::default()
        };
        (0..(2.3 / STEP) as usize).for_each(|_| self.play(input));
        self.play(Input::default());
    }
}

/// Пока письма молчат, утро как утро. А когда все они сложены, она потягивается: говорят об этом один раз, а потом — раз в
/// четыре дня без единого слова в ленте. Пушку на его крыльце каждый раз есть что сказать.
#[test]
fn she_stretches_once_in_four_mornings() {
    let mut land = Land::new(Biome::Meadow, &ALL[..6]);
    assert!(!(0..3).any(|_| land.morning()), "кто она, ещё не знают");

    let mut land = Land::new(Biome::Meadow, &ALL);
    land.world.clock.day += 1;
    land.world.clock.time = MORNING;
    land.live(6.);
    assert_eq!(land.count, 0, "сперва котик осмотрится");
    land.live(4.);
    assert!(land.world.murra.stretch.is_some());
    assert!(land.heard.contains(&Sound::KnockPurr));
    assert_eq!(land.told(), 1);
    let mut quotes = vec![land.world.neighbour.say.clone()];
    land.live(6.);
    assert_eq!(land.world.murra.stretch, None, "и спит дальше");

    let first = land.world.clock.day;
    let mut days = Vec::new();
    for _ in 0..16 {
        if land.morning() {
            days.push(land.world.clock.day - first);
            quotes.push(land.world.neighbour.say.clone());
        }
    }
    assert_eq!(days, [4, 8, 12, 16]);
    assert_eq!(land.told(), 1);
    let expected: Vec<_> = words().skip(1).collect();
    assert_eq!(quotes[..4], expected);
    assert_eq!(quotes[4], quotes[0], "по кругу");
}

/// Последний кусочек прочли здесь и сейчас — в тот же день она спит, а завтра утром потянется в первый раз, где бы котик ни
/// был.
#[test]
fn the_first_time_is_the_morning_after_the_last_letter() {
    let mut land = Land::new(Biome::Bones, &ALL[..6]);
    land.world.voyage.visited = vec![Biome::Meadow, Biome::Bones];
    land.world.clock.day = 9;
    let desks = land.world.land.terminals.iter().map(|desk| desk.cell);
    let desks: Vec<Cell> = desks.take(usize::from(PARTS)).collect();
    let spawn = land.world.hero.position;
    for desk in desks {
        land.world.clock.time = MORNING;
        land.read(desk);
    }
    assert!(land.world.diary.is_whole(6), "письмо сложено");
    land.world.hero.teleport(spawn);
    land.world.clock.time = MORNING;
    land.live(30.);
    assert_eq!(land.count, 0, "не сразу");
    assert!(land.morning());
    assert_eq!(land.told(), 1);
}

/// Радисты говорят о каждом таком утре один раз: дождутся, пока земля уляжется, и начинают сами. Дальше — о своём.
#[test]
fn the_radists_talk_about_it_once() {
    let land = Land::new(Biome::Meadow, &ALL);
    let mut data = land.world.save();
    let mut aerial = Variant::Nil;
    aerial.set("played", 1);
    aerial.set("case", 2);
    aerial.set("pins", Variant::from_iter(ALL.map(i64::from)));
    data.get_mut("game").unwrap().set("aerial", aerial);
    let mut land = Land::open(data);
    land.live(1.);
    let kir = land.world.aerial.site.unwrap().seat(Voice::Kir);

    let firsts = MURRA_TALKS.map(|talk| talk[0].words);
    let mut heard = Vec::new();
    for _ in 0..9 {
        land.world.clock.day += 1;
        land.world.clock.time = MORNING;
        land.world.hero.teleport(kir.offset(12., -1.));
        for _ in 0..90 * 60 {
            land.play(Input::default());
            let line = land.world.aerial.line().map(|(line, _)| line.words);
            if let Some(line) = line.filter(|line| firsts.contains(line)) {
                assert!(land.world.murra.stretch.is_none(), "сперва пусть уляжется");
                if heard.last() != Some(&line) {
                    heard.push(line);
                }
            }
        }
    }
    assert_eq!((land.count, heard), (3, firsts.to_vec()));
}

/// Не будит, не мешает и не потягивается при пустом зале: котик спит, ушёл в шахту или отошёл от компьютера — она подождёт.
/// Днём и ночью она тоже спит тихо.
#[test]
fn she_waits_for_a_quiet_morning_with_someone_to_see() {
    let mut land = Land::new(Biome::Meadow, &ALL);
    land.live(30.);
    assert_eq!(land.count, 0, "полдень");
    land.world.clock.time = 0.8;
    land.live(30.);
    assert_eq!(land.count, 0, "ночь");
    land.world.is_idle = true;
    assert!(!land.morning());
    land.world.is_idle = false;
    let spawn = land.world.hero.position;
    let Cell { x, y } = land.world.land.camp;
    land.world.hero.teleport(center((x + 60, y + 60)));
    assert!(!land.morning(), "из шахты этого не видно");
    land.world.hero.teleport(spawn);
    land.live(12.);
    assert_eq!(land.count, 1);
    // Файл помнит, что сегодня она уже потягивалась.
    let mut land = Land::open(land.world.save());
    land.live(20.);
    assert_eq!((land.count, land.told()), (0, 0));

    let mut land = Land::new(Biome::Meadow, &ALL);
    land.world.bell_only = true;
    assert!(!land.morning(), "на Godot этого нет");
}

/// Крона кланяется вслед волне, качается назад и встаёт ровно туда, где была.
#[test]
fn a_crown_bows_and_stands_up_again() {
    let bows: Vec<f64> = (0..200).map(|tick| bow(0.01 * f64::from(tick))).collect();
    let most = bows.iter().copied().fold(0., f64::max);
    let least = bows.iter().copied().fold(0., f64::min);
    assert!(
        (4. ..6.).contains(&most) && (-4. ..-1.5).contains(&least),
        "{most} {least}"
    );
    assert_eq!((bow(-0.1), bow(0.), bow(1.7)), (0., 0., 0.));
    let jumps = bows.windows(2).map(|pair| (pair[1] - pair[0]).abs());
    assert!(jumps.fold(0., f64::max) < 0.4, "не дёргается");
}

/// Снимок для друзей застаёт её на том же месте.
#[test]
fn a_friend_sees_the_same_morning() {
    let mut land = Land::new(Biome::Meadow, &ALL);
    land.world.clock.day += 1;
    land.world.clock.time = MORNING;
    land.live(9.);
    let copy = GameWorld::from_snapshot(&land.world.snapshot()).unwrap();
    assert!(land.world.murra.stretch.is_some());
    assert_eq!(copy.murra.stretch, land.world.murra.stretch);
    let at = |world: &GameWorld| -> Vec2 { world.hero.position };
    assert_eq!(at(&copy), at(&land.world), "котика это не трогает");
}
