//! Радисты Тим и Кир у Большого дерева: когда приходят, где ставят антенну и как ведут сценку. Рисунок и сами
//! реплики проверяют тесты `aerial`.
use mur_glitch_core::{
    aerial::{Site, Voice, CASE_TALKS, NAME_TALKS, SKITS, STAR_NOISE, STAR_TALKS},
    afar::Name,
    body::center,
    catalog::{balance::DUSK_START, Machine, Tile},
    echo::song::{compose, Shape, SCALE},
    inventory::Stack,
    legacy_save::LegacySave,
    paws::Hands,
    skills::Skills,
    sound::Sound,
    terrain::Biome,
    world::{Deed, GameWorld, Input, KnockStage as Stage, Player, StarPhase, Tap, STEP},
    worldgen::Cell,
};

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};
const NEWS: &str = "Тим и Кир тоже услышали стук";
const DAY: f64 = 0.3;
const NIGHT: f64 = 0.85;

/// Дом, где на первый стук уже ответили, и всё, что котику сказали.
struct Yard {
    world: GameWorld,
    said: Vec<String>,
    meows: usize,
}

impl Yard {
    fn new(seed: i64) -> Self {
        let mut world = GameWorld::new(seed, Biome::Meadow, PLAYER);
        world.bag.slots.fill(Stack::EMPTY);
        world.clock.time = DAY;
        world.knock.stage = Stage::Done;
        let mut yard = Self {
            world,
            said: Vec::new(),
            meows: 0,
        };
        yard.live(0.1);
        yard
    }

    fn play(&mut self, input: Input) {
        self.world.hero.hp = self.world.traits.max_hp;
        self.world.play(input);
        self.said.append(&mut self.world.said);
        let cues = self.world.ear.cues.drain(..);
        self.meows += cues.filter(|cue| cue.sound == Sound::CatMeow).count();
    }

    fn live(&mut self, seconds: f64) {
        for _ in 0..(seconds / STEP).round() as usize {
            self.play(Input::default());
        }
    }

    fn site(&self) -> Site {
        self.world.aerial.site.expect("радисты здесь")
    }

    /// Стоят ли они в самом дворе, справа от ствола.
    fn is_home(&self) -> bool {
        self.site().mast.x == self.world.land.camp.x + 10
    }

    /// Встать рядом с этим радистом.
    fn come(&mut self, who: Voice) {
        let at = self.site().seat(who);
        self.world.hero.teleport(at.offset(4., -1.));
        self.play(Input::default());
    }

    /// Уйти так далеко, что их не видно.
    fn leave(&mut self) {
        let at = self.world.spawn;
        self.world.hero.teleport(at);
        self.live(0.1);
    }

    /// Нажать E там, где стоит котик.
    fn press(&mut self) {
        let hands = Hands {
            at: self.world.hero.position,
            ..Hands::default()
        };
        self.play(Input {
            hands,
            touch: true,
            ..Input::default()
        });
        self.play(Input::default());
    }

    fn words(&self) -> Option<&'static str> {
        self.world.aerial.line().map(|(line, _)| line.words)
    }

    fn told(&self) -> usize {
        self.said.iter().filter(|line| line.contains(NEWS)).count()
    }

    fn reopened(&self) -> Self {
        let data = self.world.save();
        let mut yard = Self {
            world: GameWorld::open(LegacySave { data }, PLAYER).unwrap(),
            said: Vec::new(),
            meows: 0,
        };
        yard.live(0.1);
        yard
    }
}

#[test]
fn they_come_the_morning_after_the_first_answer() {
    let mut yard = Yard::new(31337);
    for (stage, time, comes) in [
        (Stage::Quiet, DAY, false),
        (Stage::Called, DAY, false),
        // До утра внизу ждут: росток под колокольчиком ещё не лежит.
        (Stage::Answered, NIGHT, false),
        (Stage::Gift, DAY, true),
        (Stage::Done, NIGHT, true),
    ] {
        yard.world.clock.time = time;
        yard.world.knock.stage = stage;
        yard.live(6.);
        assert_eq!(yard.world.aerial.site.is_some(), comes, "{stage:?}");
    }
    // На Godot их нет, и сверки с ней тоже обходятся без них.
    yard.world.bell_only = true;
    yard.live(1.);
    assert_eq!(yard.world.aerial.site, None);
}

/// Котик у колокольчика о них ещё не слышит: там своя новость. Скажут, когда антенну уже видно, и один раз.
#[test]
fn the_news_waits_until_the_aerial_is_in_sight() {
    let mut yard = Yard::new(31337);
    yard.leave();
    yard.live(3.);
    assert_eq!(yard.told(), 0);
    yard.come(Voice::Kir);
    yard.live(1.);
    assert_eq!(yard.told(), 1);
    yard.leave();
    yard.come(Voice::Tim);
    let mut again = yard.reopened();
    again.come(Voice::Tim);
    assert_eq!((yard.told(), again.told()), (1, 0));
}

/// Место есть в любом мире: рядом с двором, на твёрдой земле, где ничего не растёт и не построено, а где там тесно — в
/// самом дворе.
#[test]
fn every_world_has_a_place_for_them() {
    let mut far = Vec::new();
    for seed in 1..=60 {
        let yard = Yard::new(seed);
        let site = yard.site();
        let (world, Cell { x, y }) = (&yard.world, site.mast);
        if yard.is_home() {
            continue;
        }
        for (right, up) in [
            (-3, site.desk),
            (-2, site.desk),
            (-1, site.desk),
            (0, 0),
            (2, site.kir),
        ] {
            let ground = Tile(world.cells.tile(x + right, y - up + 1));
            assert!(world.catalog.tile(ground).solid, "мир {seed}: {site:?}");
            let mut above = (0..4).map(|k| world.cells.tile(x + right, y - up.max(0) - k));
            assert!(
                above.all(|tile| tile == Tile::AIR.0),
                "мир {seed}: {site:?}"
            );
        }
        let away = x - world.land.camp.x;
        let is_near = (19..=30).contains(&away) || (-32..=-21).contains(&away);
        assert!(is_near, "мир {seed}: {away}");
        far.push(away.abs());
    }
    assert!(far.len() > 50, "во дворе — только когда тесно: {far:?}");
    far.sort_unstable();
    println!("от лагеря до мачты: {far:?}");
    // Луг бывает и крутым, и заросшим, но обычно до них от указателя рукой подать.
    assert!(far[far.len() * 3 / 4] <= 24, "{far:?}");
}

/// Место не занято: выкопали под мачтой землю или поставили постройку — переехали рядом.
#[test]
fn they_make_room_for_the_player() {
    let mut yard = Yard::new(31337);
    let first = yard.site();
    let lights = yard.world.lights.count();
    yard.world
        .set_tile(first.mast.x, first.mast.y + 1, Tile::AIR.0);
    yard.live(0.6);
    let second = yard.site();
    assert_ne!(first, second);
    assert_eq!(yard.world.lights.count(), lights, "лампа переехала с ними");
    yard.world.hero.teleport(second.root().offset(0., -11.));
    yard.world.build(Machine::Chest, second.mast).unwrap();
    yard.live(0.6);
    assert_ne!(yard.site(), second);
}

/// Поляну у дерева раскопали и застроили — Тим и Кир не уходят на край света, а встают во дворе, и доска улик с ними.
/// Занял игрок и двор — подальше, а негде и там — остаются во дворе: без них не будет ни доски, ни театра.
#[test]
fn they_never_leave_the_story_without_them() {
    let mut yard = Yard::new(31337);
    let camp = yard.world.land.camp;
    let dig = |yard: &mut Yard, away: std::ops::Range<i32>| {
        for x in away.flat_map(|away| [camp.x - away, camp.x + away]) {
            let grass = i32::from(yard.world.land.surface[x as usize]);
            yard.world.set_tile(x, grass, Tile::AIR.0);
        }
        yard.live(0.6);
    };
    dig(&mut yard, 18..36);
    assert!(yard.is_home(), "{:?}", yard.site());
    yard.come(Voice::Kir);
    while !yard.world.aerial.case.is_open() {
        yard.live(0.5);
        yard.press();
    }
    let (board, _) = yard.world.clue_board().expect("доска тоже здесь");
    let post = center((camp.x + 14, camp.y));
    assert!(
        (board.x() - post.x()).abs() >= 32.,
        "указатель виден: {board:?}"
    );

    let chest = Cell {
        x: camp.x + 8,
        ..camp
    };
    yard.world.hero.teleport(center((chest.x, chest.y)));
    yard.world.build(Machine::Chest, chest).unwrap();
    yard.live(0.6);
    let away = (yard.site().mast.x - camp.x).abs();
    assert!(away > 36, "{away}");
    dig(&mut yard, 36..115);
    assert!(yard.is_home());
    // Место во дворе занято, но они там стоят и говорят, а освободится другое — посмотрят не сразу.
    yard.live(12.);
    assert!(yard.is_home());
    yard.come(Voice::Kir);
    yard.world.clock.day += 1;
    yard.live(0.5);
    assert!(yard.words().is_some());
}

#[test]
fn a_skit_starts_by_itself_and_goes_on_by_the_key() {
    let mut yard = Yard::new(31337);
    yard.come(Voice::Tim);
    yard.live(0.1);
    let [first, second, ..] = SKITS[0] else {
        unreachable!()
    };
    assert_eq!(yard.words(), Some(first.words));
    let deed = yard
        .world
        .target(yard.site().mast)
        .map(|target| target.deed);
    assert_eq!(deed, Some(Deed::Aerial));
    // Только что начатую реплику E не проглатывает.
    yard.press();
    assert_eq!(yard.words(), Some(first.words));
    yard.live(0.5);
    yard.press();
    assert_eq!(yard.words(), Some(second.words));
    // Дальше они справятся и сами.
    let rest: f64 = SKITS[0].iter().map(|line| line.lasts()).sum();
    yard.live(rest);
    assert_eq!(yard.words(), None);
    assert!(yard.meows >= SKITS[0].len());

    // Второй раз за день сами не начинают, но на E отвечают следующей сценкой. После знакомства это доска улик.
    yard.live(5.);
    assert_eq!(yard.words(), None);
    yard.press();
    assert_eq!(yard.words(), Some(CASE_TALKS[0][0].words));
    // Котик ушёл — договаривать некому.
    yard.leave();
    assert_eq!(yard.words(), None);
    yard.world.clock.day += 1;
    yard.come(Voice::Kir);
    yard.live(0.1);
    assert_eq!(yard.words(), Some(SKITS[STAR_NOISE + 1][0].words));
}

/// Пройти все сценки можно за один раз, и ни одна не повторится раньше, чем кончатся остальные.
#[test]
fn skits_go_round_without_repeats() {
    let mut yard = Yard::new(31337);
    yard.come(Voice::Kir);
    yard.live(0.1);
    let mut heard = vec![yard.words().unwrap()];
    while heard.len() < SKITS.len() {
        while yard.words().is_some() {
            yard.live(0.5);
            yard.press();
        }
        yard.press();
        heard.push(yard.words().unwrap());
    }
    let all: Vec<&str> = SKITS.iter().map(|skit| skit[0].words).collect();
    // Звёзды слушают вечером, а вместо них вторым идёт дело на доске улик.
    let mut expected = all.clone();
    expected[STAR_NOISE] = CASE_TALKS[0][0].words;
    assert_eq!(heard, expected);
}

/// Вечером в эфире слышно, что стучат не только снизу. Но не каждый вечер.
#[test]
fn some_evenings_they_hear_the_stars() {
    let mut yard = Yard::new(31337);
    yard.come(Voice::Kir);
    yard.live(30.);
    let mut stars = Vec::new();
    for day in 2..=10 {
        yard.leave();
        yard.world.clock.day = day;
        yard.world.clock.time = DUSK_START + 0.001;
        // Колокольчик позвал и отзвучал.
        yard.live(12.);
        yard.come(Voice::Kir);
        yard.live(0.1);
        if yard.words() == Some(SKITS[STAR_NOISE][0].words) {
            stars.push(day);
        }
        assert!(yard.words().is_some(), "день {day}");
    }
    // Второй вечер занял Кир: он открывал дело.
    assert_eq!(stars, [3, 7]);
}

/// Свежая новость о звезде — раньше остальных сценок, и об одном дважды не говорят.
#[test]
fn news_of_a_star_comes_first_and_only_once() {
    let mut yard = Yard::new(31337);
    let finish = |yard: &mut Yard| {
        while yard.words().is_some() {
            yard.live(0.5);
            yard.press();
        }
    };
    yard.world.afar.phase = StarPhase::Hears;
    yard.come(Voice::Kir);
    yard.live(0.1);
    assert_eq!(yard.words(), Some(SKITS[0][0].words), "сперва знакомятся");
    finish(&mut yard);
    yard.press();
    assert_eq!(yard.words(), Some(CASE_TALKS[0][0].words), "потом дело");
    finish(&mut yard);
    yard.press();
    assert_eq!(yard.words(), Some(STAR_TALKS[0][0].words));
    finish(&mut yard);
    yard.press();
    assert_eq!(yard.words(), Some(SKITS[STAR_NOISE + 1][0].words));
    // И после загрузки помнят, о чём уже говорили, а о следующем шаге заговорят.
    let mut again = yard.reopened();
    again.come(Voice::Kir);
    again.press();
    assert_eq!(again.words(), Some(SKITS[STAR_NOISE + 2][0].words));
    finish(&mut again);
    again.world.befriend_star(Name::numbered(5).unwrap());
    again.press();
    assert_eq!(again.words(), Some(STAR_TALKS[1][0].words));
    finish(&mut again);
    // Звёзды уже стучали: гадать, кто это в эфире, больше не станут.
    again.world.clock.time = NIGHT;
    again.press();
    assert_ne!(again.words(), Some(SKITS[STAR_NOISE][0].words));
}

#[test]
fn their_place_in_the_talk_is_saved() {
    let mut yard = Yard::new(31337);
    let empty = yard.world.save();
    assert!(empty.get("game").unwrap().get("aerial").is_none());
    yard.come(Voice::Kir);
    yard.live(30.);
    let mut again = yard.reopened();
    assert_eq!(again.site(), yard.site());
    again.come(Voice::Kir);
    again.live(2.);
    assert_eq!(again.words(), None, "сегодня уже говорили");
    again.press();
    assert_eq!(again.words(), Some(CASE_TALKS[0][0].words));
}

/// Своя постройка рядом важнее разговора, а мышкой и пальцем заговорить можно, показав на самого котика.
#[test]
fn buildings_come_first_and_a_tap_wakes_the_talk() {
    let mut yard = Yard::new(31337);
    yard.come(Voice::Kir);
    let site = yard.site();
    let kir = site.seat(Voice::Kir);
    assert_eq!(yard.world.tap(kir, false), Some(Tap::Use));
    assert_eq!(yard.world.tap(kir.offset(0., -70.), false), None);
    let beside = Cell {
        x: site.mast.x + 3,
        y: site.mast.y - site.kir,
    };
    yard.world.build(Machine::Chest, beside).unwrap();
    let deed = yard.world.target(beside).map(|target| target.deed);
    assert_eq!(deed, Some(Deed::Open));
}

/// За озером столько имён: роща и места вокруг неё.
fn name_places(world: &mut GameWorld, count: usize) {
    let song = &mut world.echo.song;
    (song.awake, song.fallen) = (true, true);
    (song.color, song.beats) = (SCALE[0], 2);
    for i in 1..count {
        song.remember(Shape::ALL[i]);
        song.learn(Shape::ALL[i], SCALE[i], &compose(SCALE[i], SCALE[0], 2));
    }
    assert_eq!(song.voices().count(), count);
}

/// О песне, которую складывают имена, они говорят трижды: после первого имени, четвёртого и седьмого. А в старой игре, где имена
/// уже есть, — только о том, что сейчас.
#[test]
fn they_talk_about_the_song_as_it_grows() {
    let firsts = NAME_TALKS.map(|talk| talk[0].words);
    let listen = |yard: &mut Yard| {
        let mut heard = Vec::new();
        for _ in 0..40 * 60 {
            yard.play(Input::default());
            let talk = firsts.iter().position(|&line| yard.words() == Some(line));
            if talk.is_some() && heard.last() != talk.as_ref() {
                heard.extend(talk);
            }
        }
        heard
    };
    let mut yard = Yard::new(31337);
    yard.come(Voice::Kir);
    assert_eq!(listen(&mut yard), [], "петь ещё не о ком");
    let heard = (1..=7).map(|count| {
        name_places(&mut yard.world, count);
        listen(&mut yard)
    });
    let heard: Vec<_> = heard.collect();
    assert_eq!(heard[0], [0]);
    assert_eq!((&heard[3][..], &heard[6][..]), (&[1][..], &[2][..]));
    assert_eq!(heard.concat().len(), 3);
    let mut again = yard.reopened();
    again.come(Voice::Kir);
    assert_eq!(listen(&mut again), [], "об этом уже говорили");

    let mut old = Yard::new(31337);
    name_places(&mut old.world, 7);
    old.come(Voice::Kir);
    // Сперва знакомство и доска улик.
    let heard: Vec<_> = (0..3).flat_map(|_| listen(&mut old)).collect();
    assert_eq!(heard, [2]);
}
