//! Доска улик: когда Кир открывает дело, как письма попадают на доску, где она стоит и чем дело кончается. Рисунок и
//! сами слова проверяют тесты `aerial::clues`, а окно — клиент.
use mur_glitch_core::{
    aerial::{guesses, CaseTalk, Site, Voice, Yarn, CASE_TALKS, CLUES, FIRST_GUESS, SHOTS, SKITS},
    catalog::{Machine, Tile},
    godot::Variant,
    inventory::Stack,
    legacy_save::LegacySave,
    lore::{Page, PARTS},
    math::Vec2,
    paws::Hands,
    skills::Skills,
    terrain::Biome,
    world::{Deed, GameWorld, Input, KnockStage as Stage, Player, Reply, Tap, STEP},
    worldgen::Cell,
};

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};
const DAY: f64 = 0.3;
const CARD: &str = "Покажи письмо Тиму и Киру";

/// Дом, где на первый стук уже ответили, а с радистами знакомы.
struct Yard {
    world: GameWorld,
    /// Первые реплики разговоров у антенны, по порядку.
    heard: Vec<&'static str>,
    was: Option<&'static str>,
}

impl Yard {
    fn new(seed: i64) -> Self {
        let mut world = GameWorld::new(seed, Biome::Meadow, PLAYER);
        world.bag.slots.fill(Stack::EMPTY);
        world.clock.time = DAY;
        world.knock.stage = Stage::Done;
        let mut yard = Self::of(world);
        yard.live(0.1);
        yard.come();
        yard.hush();
        assert_eq!(yard.heard, [SKITS[0][0].words]);
        yard
    }

    fn of(world: GameWorld) -> Self {
        Self {
            world,
            heard: Vec::new(),
            was: None,
        }
    }

    /// Тот же дом, но дело уже открыто, и сложены эти письма.
    fn with(seed: i64, letters: &[u8]) -> Self {
        let mut yard = Self::new(seed);
        yard.world.clock.day += 1;
        yard.live(0.1);
        yard.hush();
        assert!(yard.world.aerial.case.is_open());
        yard.leave();
        yard.heard.clear();
        yard.reopened(letters)
    }

    /// Файл прочли заново, и в журнале сложены эти письма.
    fn reopened(&self, letters: &[u8]) -> Self {
        let mut data = self.world.save();
        let parts = |&land: &u8| (0..PARTS).map(move |part| Page::Letter { land, part });
        let pages = letters.iter().flat_map(parts).map(Page::number);
        let diary = data.get_mut("tech").unwrap();
        diary.set("read_chapters", Variant::from_iter(pages));
        let mut yard = Self::of(GameWorld::open(LegacySave { data }, PLAYER).unwrap());
        yard.live(0.1);
        yard
    }

    fn play(&mut self, input: Input) {
        self.world.hero.hp = self.world.traits.max_hp;
        self.world.clock.time = DAY;
        self.world.play(input);
        let now = self.world.aerial.line().map(|(line, _)| line.words);
        let firsts = SKITS.iter().chain(&CASE_TALKS).map(|skit| skit[0].words);
        if now != self.was && now.is_some_and(|now| firsts.clone().any(|first| first == now)) {
            self.heard.extend(now);
        }
        self.was = now;
    }

    fn live(&mut self, seconds: f64) {
        for _ in 0..(seconds / STEP).round() as usize {
            self.play(Input::default());
        }
    }

    fn site(&self) -> Site {
        self.world.aerial.site.expect("радисты здесь")
    }

    fn stand(&mut self, at: Vec2) {
        self.world.hero.teleport(at.offset(0., -1.));
        self.play(Input::default());
    }

    /// Встать рядом с Киром.
    fn come(&mut self) {
        self.stand(self.site().seat(Voice::Kir));
    }

    fn leave(&mut self) {
        let at = self.world.spawn;
        self.world.hero.teleport(at);
        self.live(0.1);
    }

    fn press(&mut self) -> Option<Reply> {
        let hands = Hands {
            at: self.world.hero.position,
            ..Hands::default()
        };
        self.play(Input {
            hands,
            touch: true,
            ..Input::default()
        });
        let reply = self.world.reply;
        self.play(Input::default());
        reply
    }

    /// Дослушать всё, что они хотят сказать сами.
    fn hush(&mut self) {
        let mut quiet = 0.;
        while quiet < 3. {
            self.live(0.5);
            quiet = if self.was.is_some() { 0. } else { quiet + 0.5 };
        }
    }

    fn pins(&self) -> &[u8] {
        self.world.aerial.case.pins()
    }
}

fn first(talk: CaseTalk) -> &'static str {
    CASE_TALKS[talk.number()][0].words
}

/// Сперва знакомятся, а дело Кир открывает назавтра — или в тот же день, если спросить. Доска встаёт рядом с ним.
#[test]
fn kir_opens_the_case_the_next_day() {
    let mut yard = Yard::new(31337);
    assert!(yard.world.clue_board().is_none() && !yard.world.aerial.case.is_open());
    yard.world.clock.day += 1;
    yard.live(0.1);
    assert_eq!(yard.heard.last(), Some(&first(CaseTalk::Opens)));
    let (at, _) = yard.world.clue_board().expect("доска стоит");
    let kir = yard.site().seat(Voice::Kir);
    assert!((at.x() - kir.x()).abs() < 40., "{at:?} и {kir:?}");
    assert_eq!((yard.pins(), yard.world.yarn()), (&[][..], Yarn::Hangs));
    yard.hush();

    // О деле помнит и файл: второй раз его не открывают.
    let mut again = yard.reopened(&[]);
    assert!(again.world.clue_board().is_some());
    again.world.clock.day += 1;
    again.come();
    assert_eq!(again.heard, [SKITS[2][0].words]);

    let mut asked = Yard::new(31337);
    asked.press();
    assert_eq!(asked.heard.last(), Some(&first(CaseTalk::Opens)));
}

/// Письмо на доску вешают сразу, в любой час, а принёс несколько — одно за другим.
#[test]
fn each_letter_gets_its_photo_and_its_guess() {
    let mut yard = Yard::with(31337, &[0, 1]);
    assert_eq!(yard.world.waiting_clue(), Some(0));
    yard.come();
    assert_eq!(
        yard.heard,
        [first(CaseTalk::Letter(0))],
        "сегодня уже говорили, а письмо не ждёт"
    );
    assert_eq!(yard.pins(), [0]);
    yard.hush();
    assert_eq!(yard.heard, [0, 1].map(|land| first(CaseTalk::Letter(land))));
    assert_eq!(yard.pins(), [0, 1]);
    let now: Vec<_> = guesses(yard.pins()).collect();
    assert_eq!(now, [FIRST_GUESS, CLUES[0].guess, CLUES[1].guess]);
    assert_eq!(yard.world.waiting_clue(), None);

    // Второй раз о том же письме не говорят, а новое вешают следом, даже если оно из середины.
    let mut again = yard.reopened(&[0, 1, 4]);
    again.come();
    again.hush();
    assert_eq!(again.heard, [first(CaseTalk::Letter(4))]);
    assert_eq!(again.pins(), [0, 1, 4]);
    assert!(!again.world.aerial.case.is_solved());
}

/// Повесили все семь — нитка замкнулась, а клубок укатился. Куда — спросит первая сказка звёзд.
#[test]
fn the_last_photo_solves_the_case_and_the_yarn_rolls_away() {
    let mut yard = Yard::with(31337, &[0, 1, 2, 3, 4, 5, 6]);
    yard.come();
    let solved = first(CaseTalk::Solved(false));
    while yard.heard.last() != Some(&solved) {
        assert_eq!(yard.world.yarn(), Yarn::Hangs);
        yard.live(0.5);
    }
    let mut told = vec![first(CaseTalk::Letter(0))];
    told.extend((1..7).map(|land| first(CaseTalk::Letter(land))));
    told.push(solved);
    assert_eq!(yard.heard, told);
    assert_eq!(
        (yard.pins().len(), yard.world.aerial.case.is_solved()),
        (SHOTS, true)
    );

    // Нитку ещё рассматривают, а клубок уже катится. Кир спрашивает о нём, когда его и след простыл.
    let mut seen = Vec::new();
    while yard.was.is_some() {
        let yarn = match yard.world.yarn() {
            Yarn::Hangs => "висит",
            Yarn::Rolls(_) => "катится",
            Yarn::Gone => "укатился",
        };
        let line = yard.was.unwrap();
        if seen.last() != Some(&(line, yarn)) {
            seen.push((line, yarn));
        }
        yard.live(0.1);
    }
    let yarn: Vec<_> = seen.iter().map(|&(_, yarn)| yarn).collect();
    assert_eq!(yarn, ["висит", "висит", "катится", "катится", "катится"]);
    assert_eq!(yard.world.yarn(), Yarn::Gone);
    yard.hush();
    assert_eq!(yard.heard, told, "больше ничего не случилось");

    // Дело раскрыто и после загрузки. Дальше радисты болтают о своём.
    let mut again = yard.reopened(&[0, 1, 2, 3, 4, 5, 6]);
    assert!(again.world.aerial.case.is_solved() && again.world.yarn() == Yarn::Gone);
    again.world.clock.day += 1;
    again.come();
    assert_eq!(again.heard, [SKITS[2][0].words]);
}

/// Мир, где письма сложили ещё до доски: Кир сразу открывает дело и вешает всё по порядку. А видел котик и сказку о
/// клубке — о нём говорят иначе.
#[test]
fn an_old_world_catches_up() {
    let mut old = Yard::new(31337);
    old.leave();
    let mut yard = old.reopened(&[0, 1, 2, 3, 4, 5, 6]);
    yard.come();
    yard.hush();
    let mut told = vec![first(CaseTalk::Opens)];
    told.extend((0..7).map(|land| first(CaseTalk::Letter(land))));
    told.push(first(CaseTalk::Solved(false)));
    assert_eq!(yard.heard, told);

    let seen_tale = |yard: &Yard| {
        let mut data = yard.world.save();
        let game = data.get_mut("game").unwrap();
        let mut afar = game.get("afar").cloned().unwrap_or(Variant::Nil);
        afar.set("tales", 1);
        afar.set("tale_day", 1);
        game.set("afar", afar);
        Yard::of(GameWorld::open(LegacySave { data }, PLAYER).unwrap())
    };
    // Сперва дело, потом сказка: клубок узнали.
    let mut later = seen_tale(&yard);
    later.live(0.1);
    later.come();
    later.hush();
    assert_eq!(later.heard, [first(CaseTalk::Ball)]);
    later.press();
    assert_ne!(later.heard.last(), Some(&first(CaseTalk::Ball)));

    // Сперва сказка, потом дело: и так, и сяк один раз.
    let mut early = seen_tale(&old.reopened(&[0, 1, 2, 3, 4, 5, 6]));
    early.live(0.1);
    early.come();
    early.hush();
    assert_eq!(early.heard.last(), Some(&first(CaseTalk::Solved(true))));
    assert!(!early.heard.contains(&first(CaseTalk::Ball)));
}

/// Место для доски есть почти в каждом мире. Она стоит на твёрдой земле, рядом с радистами и никого не закрывает.
#[test]
fn the_board_stands_beside_them_in_almost_every_world() {
    let mut without = Vec::new();
    for seed in 1..=40 {
        let mut yard = Yard::new(seed);
        yard.press();
        yard.live(0.6);
        let site = yard.site();
        let Some((at, legs)) = yard.world.clue_board() else {
            without.push(seed);
            continue;
        };
        let right = at.x() - site.root().x();
        let is_beside = (64. ..=96.).contains(&right) || (-128. ..=-96.).contains(&right);
        assert!(is_beside, "мир {seed}: {right}");
        assert!(
            legs.iter().all(|leg| (0. ..=16.).contains(leg)),
            "мир {seed}: {legs:?}"
        );
        for (aside, leg) in [(-16., legs[0]), (0., 0.), (16., legs[1])] {
            let (x, y) = (
                (at.x() + aside) as i32 / 16,
                (at.y() + f64::from(leg)) as i32 / 16,
            );
            let world = &yard.world;
            let air = (1..=3).all(|up| world.cells.tile(x, y - up) == Tile::AIR.0);
            assert!(air, "мир {seed}: над ножкой пусто");
        }
    }
    println!("без доски: {without:?}");
    assert!(without.len() <= 2, "{without:?}");
}

/// Доска никому не мешает строить: заняли место — встала рядом, а то и с другой стороны, заняли и там — ждёт, пока
/// освободят. А дело идёт и без неё.
#[test]
fn it_makes_room_for_the_player() {
    let mut yard = Yard::with(31337, &[0]);
    let mast = yard.site().root();
    let build = |yard: &mut Yard, at: Vec2| {
        let cell = Cell {
            x: at.x() as i32 / 16,
            y: at.y() as i32 / 16 - 1,
        };
        yard.world.build(Machine::Chest, cell).unwrap();
        yard.live(0.6);
    };
    let mut places = Vec::new();
    while let Some((at, _)) = yard.world.clue_board() {
        assert!(!places.contains(&at.x), "{places:?}: это место уже занято");
        places.push(at.x);
        build(&mut yard, at);
    }
    let left = places.iter().filter(|&&x| f64::from(x) < mast.x()).count();
    assert!(
        left < places.len(),
        "{places:?}: сперва справа, рядом с Киром"
    );
    yard.come();
    yard.hush();
    assert_eq!(yard.pins(), [0]);
}

/// E у доски открывает её окно, а рядом с Киром — разговор. Мышкой и пальцем на доску можно показать.
#[test]
fn the_key_at_the_board_opens_it() {
    let mut yard = Yard::with(31337, &[]);
    let (at, _) = yard.world.clue_board().unwrap();
    yard.stand(at.offset(0., -11.));
    let deed = |yard: &Yard| {
        let hero = yard.world.hero.position;
        let cell = Cell {
            x: hero.x() as i32 / 16,
            y: hero.y() as i32 / 16,
        };
        yard.world.target(cell).map(|target| target.deed)
    };
    assert_eq!(deed(&yard), Some(Deed::Clues));
    assert_eq!(yard.world.tap(at.offset(0., -20.), false), Some(Tap::Use));
    assert_eq!(yard.press(), Some(Reply::Clues));
    yard.come();
    assert_eq!(deed(&yard), Some(Deed::Aerial));
    // На Godot ни радистов, ни доски нет.
    yard.world.bell_only = true;
    yard.live(1.);
    assert!(yard.world.clue_board().is_none());
}

/// Дома карточка зовёт показать письмо, и страница истории тоже. Показал — больше не зовут.
#[test]
fn the_card_calls_with_a_folded_letter() {
    let mut yard = Yard::with(31337, &[0]);
    let todos = |yard: &Yard| -> Vec<String> {
        let acts = yard.world.story_page().into_iter();
        let letters = acts.filter(|act| act.title == "Письма Первой семёрки");
        letters
            .flat_map(|act| act.todos)
            .map(|todo| todo.text)
            .collect()
    };
    assert_eq!(todos(&yard)[0], CARD);
    yard.leave();
    let mut card = None;
    for _ in 0..200 {
        yard.live(1.);
        card = yard.world.now(false).filter(|card| card.text == CARD);
        if card.is_some() {
            break;
        }
    }
    let card = card.expect("карточка зовёт к доске");
    assert!(card.letter && card.at == Some(yard.site().seat(Voice::Kir)));
    assert!(card.detail.chars().count() <= 60, "{}", card.detail);
    yard.come();
    yard.hush();
    assert!(!todos(&yard).contains(&CARD.to_owned()));
    assert!(yard.world.now(false).is_none_or(|card| card.text != CARD));
}
