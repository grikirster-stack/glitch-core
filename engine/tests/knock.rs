//! «Кто стучит?» глазами игрока: сумерки, колокольчик, ответ снизу и росток света. Дословно историю сверяет
//! examples/verify_knock.rs.
use mur_glitch_core::{
    body::center,
    campaign::Chapter,
    catalog::{
        balance::{DUSK_START, NIGHT_END, NIGHT_START},
        Item, Machine, Tile,
    },
    godot::Variant,
    inventory::Stack,
    knock::CALL,
    legacy_save::LegacySave,
    lore::Page,
    math::Vec2,
    skills::Skills,
    sound::{Cue, Sound},
    terrain::{Biome, Lands},
    world::{
        Deed, GameWorld, Guest, Input, KnockStage as Stage, Player, Purse, Reply, Sower, STEP,
    },
    worldgen::Cell,
    yard,
};

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};
const FRIEND: i64 = 77;
const ELDER: usize = 0;
const SCOUT: usize = 2;

/// Мир и всё, что котику в нём сказали и что он слышал от стука.
struct Evening {
    world: GameWorld,
    said: Vec<String>,
    heard: Vec<Cue>,
}

impl Evening {
    /// Котик у колокольчика, до сумерек секунда.
    fn new() -> Self {
        let mut world = GameWorld::new(31337, Biome::Meadow, PLAYER);
        world.sower.nick = "Мура".into();
        world.bag.slots.fill(Stack::EMPTY);
        world.clock.time = DUSK_START - 0.0001;
        let mut evening = Self {
            world,
            said: Vec::new(),
            heard: Vec::new(),
        };
        evening.come_to_bell();
        evening
    }

    fn come_to_bell(&mut self) {
        let bell = yard::bell_center(self.world.land.camp);
        self.world.hero.teleport(bell.offset(-6., 0.));
    }

    fn play(&mut self, input: Input) {
        self.world.play(input);
        self.said.append(&mut self.world.said);
        let knocks = |cue: &Cue| {
            use Sound::{KnockDeep, KnockDing, KnockDong, KnockPurr};
            matches!(cue.sound, KnockDing | KnockDong | KnockDeep | KnockPurr)
        };
        self.heard
            .extend(self.world.ear.cues.drain(..).filter(knocks));
    }

    fn live(&mut self, seconds: f64) {
        for _ in 0..(seconds / STEP).round() as usize {
            self.play(Input::default());
        }
    }

    /// Нажать E, ни на что не показывая.
    fn press(&mut self) -> Option<Reply> {
        self.play(Input {
            touch: true,
            ..Input::default()
        });
        let reply = self.world.reply;
        self.play(Input::default());
        reply
    }

    fn next_evening(&mut self) {
        self.world.clock.day += 1;
        self.world.clock.time = DUSK_START;
        self.forget();
        self.live(3.);
    }

    fn dawn(&mut self) {
        self.world.clock.time = NIGHT_END - 0.0001;
        self.forget();
        self.live(1.);
    }

    fn forget(&mut self) {
        self.said.clear();
        self.heard.clear();
    }

    fn has(&self, words: &str) -> bool {
        self.said.iter().any(|line| line.contains(words))
    }

    fn count(&self, sound: Sound) -> usize {
        self.heard.iter().filter(|cue| cue.sound == sound).count()
    }

    fn hint(&self) -> &'static str {
        self.world.bell_hint().unwrap_or("")
    }

    /// Что скажет житель.
    fn talk(&mut self, npc: usize) -> String {
        self.world.talk_to(npc);
        self.said.append(&mut self.world.said);
        let speech = self.world.villagers[npc].body.speech.take();
        speech.unwrap().text
    }
}

#[test]
fn somebody_below_knocks_answers_and_leaves_a_gift() {
    let mut evening = Evening::new();
    assert_eq!(
        (evening.world.knock.stage, evening.hint()),
        (Stage::Quiet, "")
    );
    evening.live(4.);
    assert_eq!(evening.world.knock.stage, Stage::Called);
    assert!(evening.has("зазвонил сам") && evening.has("Пушок-сосед: Это не я звонил"));
    let heard: Vec<Sound> = evening.heard.iter().map(|cue| cue.sound).collect();
    let [short, long] = [
        [Sound::KnockDing, Sound::KnockDeep],
        [Sound::KnockDong, Sound::KnockPurr],
    ];
    assert_eq!(heard, [short, short, long].concat());
    assert_eq!(evening.hint(), "[E] — ответить на стук");

    // Три удара подряд — одна фраза. Снизу повторяют её, а потом стучат по-своему.
    evening.forget();
    let rings = evening.world.neighbour.rings;
    for _ in 0..3 {
        assert_eq!(evening.press(), None);
        assert_eq!(evening.hint(), "[E] — стучи ещё, в любом ритме!");
        evening.live(0.4);
    }
    assert_eq!(evening.world.knock.stage, Stage::Answered);
    evening.live(1.);
    assert_eq!(evening.hint(), "Тс-с… слушай!");
    assert_eq!(evening.press(), None);
    assert_eq!(
        evening.world.neighbour.rings,
        rings + 3,
        "ответа не перебить"
    );
    evening.live(6.);
    let sounds = [Sound::KnockDing, Sound::KnockDeep, Sound::KnockPurr];
    assert_eq!(sounds.map(|sound| evening.count(sound)), [3, 2 + 2, 1 + 1]);
    assert!(evening.has("Тебя услышали!") && evening.has("Ищи конверт над терминалом"));
    let mut pages = evening.world.chronicle.pages();
    assert!(pages.any(|(_, events)| events == ["На стук снизу ответили — Мура"]));
    drop(pages);

    // Вечером снизу повторят любой ритм, а утром под колокольчиком лежит росток.
    assert_eq!(evening.hint(), "[E] — позвонить: снизу повторят");
    assert!(!evening.world.has_knock_gift());
    evening.dawn();
    assert!(evening.world.has_knock_gift() && evening.has("что-то светится"));
    assert_eq!(evening.hint(), "[E] — взять подарок снизу");
    evening.press();
    assert_eq!(evening.world.bag.count_of(Item::LIGHT_BUD), 1);
    assert_eq!(evening.world.knock.stage, Stage::Done);
    assert!(!evening.world.has_knock_gift() && evening.hint().is_empty());

    // Днём внизу спят: об этом Пушок говорит один раз, а дальше отвечает как обычно.
    evening.world.neighbour.say_t = 0.;
    assert_eq!(evening.press(), Some(Reply::Rang(false)));
    assert!(evening.has("Днём внизу спят. Позвони вечером — отзовутся!"));
    evening.world.neighbour.say_t = 0.;
    assert_eq!(evening.press(), Some(Reply::Rang(true)));
}

#[test]
fn the_call_waits_until_somebody_can_hear_it() {
    let mut evening = Evening::new();
    let home = evening.world.hero.position;
    let x = evening.world.land.camp.x - 30;
    let floor = i32::from(evening.world.land.surface[x as usize]) + 12;
    for (right, up) in (-1..=1).flat_map(|right| (0..3).map(move |up| (right, up))) {
        evening.world.set_tile(x + right, floor - up, Tile::AIR.0);
    }
    evening.world.hero.teleport(center((x, floor)));
    evening.live(3.);
    assert!(evening.heard.is_empty(), "котик в шахте");
    evening.world.hero.teleport(home);
    evening.world.is_idle = true;
    evening.live(3.);
    assert!(evening.heard.is_empty(), "у игры никого");
    evening.world.is_idle = false;
    evening.live(3.);
    assert_eq!(evening.heard.len(), 2 * CALL.len());

    // В мастерской стучать некому.
    let mut workshop = GameWorld::new_workshop(31337, Biome::Meadow, PLAYER, 1);
    workshop.clock.time = NIGHT_START;
    (0..60).for_each(|_| workshop.play(Input::default()));
    assert_eq!(workshop.knock.stage, Stage::Quiet);
}

#[test]
fn it_calls_with_words_three_evenings_and_once_more_after_loading() {
    let mut evening = Evening::new();
    evening.live(3.);
    assert!(evening.has("зазвонил сам"));
    for _ in 0..2 {
        evening.next_evening();
        assert!(evening.has("Снизу опять стучат"));
    }
    evening.next_evening();
    assert!(
        !evening.has("стучат") && evening.heard.len() == 6,
        "дальше только звенит"
    );
    let data = evening.world.save();
    evening.world = GameWorld::open(LegacySave { data }, PLAYER).unwrap();
    assert_eq!(evening.world.knock.stage, Stage::Called);
    evening.come_to_bell();
    evening.next_evening();
    assert!(evening.has("Снизу опять стучат"));
    evening.next_evening();
    assert!(!evening.has("стучат"));
}

#[test]
fn a_cat_far_from_home_hears_the_knock_under_its_paws() {
    let mut evening = Evening::new();
    let camp = evening.world.land.camp;
    let x = camp.x - 130;
    let ground = f64::from(evening.world.land.surface[x as usize]) * 16.;
    let far = Vec2::new(f64::from(x * 16 + 8), ground - 11.);
    evening.world.hero.teleport(far);
    evening.live(3.);
    let mut below = evening.heard.iter().filter_map(|cue| cue.at);
    let at = below.next().unwrap();
    assert_eq!(
        below.count(),
        CALL.len() - 1,
        "колокольчик далеко, и слышно его ниоткуда"
    );
    assert!((far.x() - at.x()).abs() < 16. && at.y > far.y);
    assert!(at.distance_to(yard::bell_center(camp)) > 1000.);
}

#[test]
fn the_chest_by_the_bell_does_not_take_the_answer_away() {
    let mut evening = Evening::new();
    let camp = evening.world.land.camp;
    let chest = Cell {
        x: camp.x + 1,
        y: camp.y,
    };
    if evening.world.building_at(chest).is_none() {
        evening.world.build(Machine::Chest, chest).unwrap();
    }
    let bell = yard::bell_center(camp);
    evening.world.hero.teleport(bell.offset(17., 0.));
    let deed = |evening: &Evening| evening.world.target(chest).unwrap().deed;
    assert_eq!(deed(&evening), Deed::Open);
    evening.live(3.);
    // Курсор просто стоит на сундуке — E всё равно у колокольчика. А показали на сундук — открыли его.
    assert_eq!(deed(&evening), Deed::Bell);
    let mut input = Input {
        touch: true,
        points: true,
        ..Input::default()
    };
    input.hands.at = center((chest.x, chest.y));
    evening.play(input);
    assert_eq!(evening.world.reply, Some(Reply::Foreign(chest)));
    evening.play(Input::default());
    input.points = false;
    evening.play(input);
    assert_eq!(
        (evening.world.reply, evening.world.knock.stage),
        (None, Stage::Answered)
    );
}

#[test]
fn everyone_in_the_village_has_a_guess_and_tells_it_once() {
    let mut evening = Evening::new();
    evening.world.laurels[Chapter::Snow as usize] = 3;
    assert!(
        !evening.talk(ELDER).contains("Две короткие"),
        "ещё не стучали"
    );
    evening.live(3.);
    assert!(evening
        .talk(ELDER)
        .starts_with("Две короткие, одна длинная"));
    assert_eq!(
        evening.said.last().unwrap(),
        "Кто стучит? Версий собрано: 1 из 6."
    );
    assert!(!evening.talk(ELDER).contains("Две короткие"));
    // Уголёк помнит, как котик нашёл его в Снегу.
    assert!(evening.talk(SCOUT).contains("так я мигал тебе из Снега"));
    for npc in [1, 3, 4, 5] {
        evening.talk(npc);
    }
    let last = "Шесть котиков — шесть ответов. А кто же прав?";
    assert_eq!(evening.said.last().unwrap(), last);
}

#[test]
fn the_diary_of_the_seven_knows_about_this_knock() {
    let mut evening = Evening::new();
    assert!(evening.world.diary_terminal().is_none());
    evening.live(3.);
    let Cell { x, y } = evening.world.diary_terminal().unwrap();
    assert!(!evening.world.diary_goes_on());
    evening.world.hero.teleport(center((x, y)));
    let mut hold = Input {
        touch: true,
        points: true,
        ..Input::default()
    };
    hold.hands.at = center((x, y));
    (0..200).for_each(|_| evening.play(hold));
    let world = &evening.world;
    assert!(world.diary.has(Page::Chapter(1)));
    assert!(world.diary_terminal().is_none() && world.diary_goes_on());
}

#[test]
fn a_lamp_can_answer_instead_of_the_bell() {
    let mut evening = Evening::new();
    evening.live(3.);
    let camp = evening.world.land.camp;
    let at = |right| Cell {
        x: camp.x + 40 + right,
        y: 20,
    };
    let world = &mut evening.world;
    world.build(Machine::Ember, at(0)).unwrap();
    world.build(Machine::Lever, at(1)).unwrap();
    world.build(Machine::SignalLamp, at(2)).unwrap();
    let perch = center((camp.x + 41, 19));
    world.hero.teleport(perch);
    world.hero.safe = true;
    // Ночью огоньку нужен уголь.
    world.bag.slots[0] = Stack::new(Item::COAL, 10);
    world.bag.selected = 0;
    world.touch(at(0), true);
    world.touch(at(0), false);
    let call = |evening: &mut Evening| {
        for seconds in [0.5, 0.5, 0.5, 0.5, 1.2, 0.5] {
            let lever = evening.world.building_at(at(1)).unwrap();
            evening.world.flip(lever);
            for _ in 0..(seconds / STEP) as usize {
                evening.world.hero.teleport(perch);
                evening.play(Input::default());
            }
        }
        evening.live(3.);
    };
    evening.forget();
    call(&mut evening);
    assert_eq!(evening.world.knock.stage, Stage::Answered);
    assert!(evening.has("Там видят твой свет!") && evening.has("Он тебя услышал!"));
    assert!(!evening.has("Снизу повторили твой стук"));
    // Второй раз снизу ответят, а говорить об этом уже незачем.
    evening.live(6.);
    evening.world.hero.teleport(perch);
    evening.forget();
    call(&mut evening);
    assert!(!evening.has("Там видят твой свет!") && evening.count(Sound::KnockPurr) == 1);
}

#[test]
fn friends_hear_one_story_and_everyone_gets_a_light_bud() {
    let mut evening = Evening::new();
    let bell = evening.world.hero.position;
    let friend = evening.world.join(Guest {
        uid: FRIEND,
        player: PLAYER,
        purse: Purse::default(),
        book: Lands::default(),
        album: Lands::default(),
        laurels: [0; 5],
        sower: Sower {
            nick: "Пушок".into(),
            ..Sower::default()
        },
        look: None,
    });
    evening.world.pass_turn(friend);
    evening.world.hero.teleport(bell);
    evening.world.share_turn();
    evening.live(3.);
    let answer = Input {
        touch: true,
        ..Input::default()
    };
    let ask = |evening: &mut Evening| {
        evening.world.play_turn(&[Input::default(), answer]);
        evening.said.append(&mut evening.world.said);
    };
    ask(&mut evening);
    assert_eq!(evening.world.knock.stage, Stage::Answered);
    evening.live(6.);
    evening.dawn();
    ask(&mut evening);
    assert_eq!(evening.world.bag.count_of(Item::LIGHT_BUD), 1);
    assert!(evening.has("Пушок раздаёт подарки снизу"));
    evening.world.pass_turn(friend);
    assert_eq!(evening.world.bag.count_of(Item::LIGHT_BUD), 1);
    let said = evening.world.said.iter();
    assert!(said
        .into_iter()
        .any(|line| line.contains("Подарок снизу — росток света!")));
    evening.world.share_turn();

    // Счёт версий общий, а послушать каждую может каждый.
    let told = "Кто стучит? Версий собрано: 1 из 6.";
    for who in [0, friend] {
        evening.world.pass_turn(who);
        evening.forget();
        assert!(evening.talk(ELDER).starts_with("Две короткие"));
        assert_eq!(evening.said.last().unwrap(), told);
    }
    evening.world.share_turn();
}

#[test]
fn a_quiet_world_writes_nothing_about_it() {
    let mut evening = Evening::new();
    let knock = |evening: &Evening| {
        let file = evening.world.save();
        file.get("game").unwrap().get("knock").cloned()
    };
    assert_eq!(knock(&evening), None);
    evening.live(3.);
    let file = knock(&evening).unwrap();
    let number = |key| file.get(key).and_then(Variant::as_int);
    assert_eq!(["state", "rang", "said", "calls"].map(number), [Some(1); 4]);
}
