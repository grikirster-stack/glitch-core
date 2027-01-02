//! «Кто стучит?» глазами игрока: сумерки, колокольчик, ответ снизу и росток света. Дословно историю сверяет
//! examples/verify_knock.rs. Отвечать лапой вдали от двора и взрывом умеет только эта версия игры.
use mur_glitch_core::{
    body::center,
    campaign::Chapter,
    catalog::{
        balance::{BOMB_WIDE_RADIUS, DUSK_START, DYNAMITE_RADIUS, NIGHT_END, NIGHT_START},
        Item, Machine, Tile,
    },
    godot::Variant,
    inventory::Stack,
    knock::CALL,
    legacy_save::LegacySave,
    lore::Page,
    math::Vec2,
    night::Shadow,
    skills::Skills,
    sound::{Cue, Sound},
    terrain::{Biome, Lands},
    world::{
        Deed, GameWorld, Guest, Input, KnockStage as Stage, Omen, Player, Purse, Reply, Sower, Tap,
        STEP,
    },
    worldgen::{Cell, Terminal},
    yard,
};

#[path = "knock/kitten.rs"]
mod kitten;
#[path = "knock/parcel.rs"]
mod parcel;

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};
const FRIEND: i64 = 77;
const ELDER: usize = 0;
const SCOUT: usize = 2;
/// Столько клеток от лагеря: оттуда колокольчик слышно глухо и ниоткуда.
const FAR: i32 = 130;
/// Клетка, в которой ничего нет.
const NOWHERE: Cell = Cell { x: 0, y: 0 };

/// Мир и всё, что котику в нём сказали, что он слышал от стука и сколько раз качнулся колокольчик.
struct Evening {
    world: GameWorld,
    said: Vec<String>,
    heard: Vec<Cue>,
    sways: usize,
}

impl Evening {
    /// Котик у колокольчика, до сумерек секунда.
    fn new() -> Self {
        let mut evening = Self::in_land(Biome::Meadow);
        evening.come_to_bell();
        evening
    }

    /// Игру начали в этом краю, и котик ещё там, где вышел.
    fn in_land(land: Biome) -> Self {
        let mut world = GameWorld::new(31337, land, PLAYER);
        world.sower.nick = "Мура".into();
        world.bag.slots.fill(Stack::EMPTY);
        world.clock.time = DUSK_START - 0.0001;
        Self {
            world,
            said: Vec::new(),
            heard: Vec::new(),
            sways: 0,
        }
    }

    fn come_to_bell(&mut self) {
        let bell = yard::bell_center(self.world.land.camp);
        self.world.hero.teleport(bell.offset(-6., 0.));
    }

    /// На землю вдали от двора.
    fn go_far(&mut self) -> Vec2 {
        let x = self.world.land.camp.x - FAR;
        let ground = f64::from(self.world.land.surface[x as usize]) * 16.;
        let far = Vec2::new(f64::from(x * 16 + 8), ground - 11.);
        self.world.hero.teleport(far);
        far
    }

    /// В комнатку под землёй, на столько клеток левее лагеря.
    fn go_down(&mut self, left: i32) {
        let x = self.world.land.camp.x - left;
        let floor = i32::from(self.world.land.surface[x as usize]) + 12;
        for (right, up) in (-1..=1).flat_map(|right| (0..3).map(move |up| (right, up))) {
            self.world.set_tile(x + right, floor - up, Tile::AIR.0);
        }
        self.world.hero.teleport(center((x, floor)));
    }

    fn play(&mut self, input: Input) {
        self.world.play(input);
        self.sways += usize::from(self.world.knock.rings_bell());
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

    /// Клетка на столько правее и ниже котика, чей ход.
    fn beside(&self, right: i32, down: i32) -> Cell {
        let at = self.world.hero.position;
        Cell {
            x: (at.x() / 16.) as i32 + right,
            y: (at.y() / 16.) as i32 + down,
        }
    }

    /// Под лапами рвётся динамит, и проходит столько секунд, что снизу успели ответить.
    fn boom(&mut self) {
        self.forget();
        self.world.detonate(self.beside(0, 2), DYNAMITE_RADIUS, 0);
        self.live(5.);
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
        self.sways = 0;
    }

    fn times(&self, words: &str) -> usize {
        let lines = self.said.iter();
        lines.filter(|line| line.contains(words)).count()
    }

    fn has(&self, words: &str) -> bool {
        self.times(words) > 0
    }

    fn count(&self, sound: Sound) -> usize {
        self.heard.iter().filter(|cue| cue.sound == sound).count()
    }

    fn hint(&self) -> &'static str {
        self.world.bell_hint().unwrap_or("")
    }

    /// В гости приходит друг.
    fn invite(&mut self) -> usize {
        self.world.join(Guest {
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
            word: None,
            greets: Default::default(),
        })
    }

    /// Кому достанется E, если показать на эту клетку.
    fn deed(&self, aim: Cell) -> Option<Deed> {
        self.world.target(aim).map(|target| target.deed)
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
    let mut pages = evening.world.chronicle.pages("", true);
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
    evening.world.is_idle = true;
    evening.live(3.);
    assert!(evening.heard.is_empty(), "у игры никого");
    evening.world.is_idle = false;
    evening.live(3.);
    assert_eq!(evening.heard.len(), 2 * CALL.len());

    // Подарок взяли — дальше это вечерний звон, и в шахте его не слышно: ждут, пока котик поднимется.
    evening.come_to_bell();
    evening.press();
    evening.live(8.);
    evening.dawn();
    evening.press();
    assert_eq!(evening.world.knock.stage, Stage::Done);
    let home = evening.world.hero.position;
    evening.go_down(30);
    evening.next_evening();
    assert!(evening.heard.is_empty(), "котик в шахте");
    evening.world.hero.teleport(home);
    evening.live(3.);
    assert!(!evening.heard.is_empty(), "и вот поднялся");

    // В мастерской стучать некому.
    let mut workshop = GameWorld::new_workshop(31337, Biome::Meadow, PLAYER, 1);
    workshop.clock.time = NIGHT_START;
    (0..60).for_each(|_| workshop.play(Input::default()));
    assert_eq!(workshop.knock.stage, Stage::Quiet);
}

/// Весь первый вечер котик копает. Стучат ещё глубже: слышно и в шахте, прямо под лапами, и отвечает он там же. Поднялся,
/// не ответив, — его зовёт колокольчик, а не яма. Раньше в шахте было тихо, и история начиналась на день позже.
#[test]
fn the_first_knock_reaches_a_mine() {
    let mut evening = Evening::new();
    let home = evening.world.hero.position;
    evening.go_down(30);
    evening.live(6.);
    assert!(evening.has("Под лапами кто-то стучит") && evening.has("внизу услышат"));
    assert!(!evening.has("олокольчик") && !evening.has("Пушок"));
    assert!(evening.count(Sound::KnockDeep) > 0);
    let spot = evening.world.knock_spot().expect("в шахте светится земля");
    assert_eq!(evening.deed(spot), Some(Deed::Knock));
    let card = evening.world.now(false).unwrap();
    assert_eq!(card.text, "Ответь на стук");
    assert_eq!(card.at, Some(center((spot.x, spot.y))));

    // Поднялся к колокольчику — к нему и зовут.
    evening.world.hero.teleport(home);
    evening.live(1.);
    assert_eq!(evening.world.knock_spot(), None);
    let bell = yard::bell_center(evening.world.land.camp);
    assert_eq!(evening.world.now(false).unwrap().at, Some(bell));

    // А ответил внизу — там и услышали, и карточка ведёт к дневнику.
    evening.go_down(30);
    evening.live(1.);
    evening.forget();
    evening.press();
    assert_eq!(evening.world.knock.stage, Stage::Answered);
    evening.live(8.);
    assert!(evening.has("Тебя услышали!"));
    assert_eq!(evening.world.now(false).unwrap().text, "Прочитай терминал");
    // Утром зовут и шахтёра: подарок ждёт под колокольчиком.
    evening.dawn();
    assert!(evening.world.has_knock_gift() && evening.has("что-то светится"));

    // В Godot в шахте тихо.
    let mut godot = Evening::new();
    godot.world.bell_only = true;
    godot.go_down(30);
    godot.live(3.);
    assert!(godot.heard.is_empty() && godot.said.is_empty());
}

/// Место в шахте, где ждут ответа, светит по-настоящему: тень, которую позвали к котику, его не кусает. Раньше новичка валили
/// за восемь секунд, пока он искал, откуда стучат.
#[test]
fn the_glowing_ground_keeps_shadows_away_in_a_mine() {
    let light = |evening: &Evening| {
        let Cell { x, y } = evening.beside(0, 0);
        evening.world.lights.at(x, y)
    };
    let meet = |evening: &mut Evening| {
        evening.world.clock.time = NIGHT_START + 0.01;
        evening.world.hero.hp = 100.;
        evening.world.phantoms.clear();
        let spot = evening.beside(1, 0);
        evening.world.beckon(spot, Shadow::Echo);
        evening.live(12.);
        evening.world.hero.hp
    };
    let mut evening = Evening::new();
    evening.go_down(30);
    let dark = light(&evening);
    evening.live(3.);
    assert_eq!(evening.world.knock.stage, Stage::Called);
    assert!(light(&evening) > dark + 0.8);
    assert_eq!(meet(&mut evening), 100.);

    // Ответил — у этого места светло до утра: снизу повторят любой ритм.
    evening.press();
    evening.live(8.);
    assert!(evening.has("Тебя услышали!"));
    assert_eq!(meet(&mut evening), 100.);
    evening.dawn();
    assert_eq!(light(&evening), dark, "утром гаснет");

    // В Godot в шахте темно, и тень кусает.
    let mut godot = Evening::new();
    godot.world.bell_only = true;
    godot.go_down(30);
    godot.live(3.);
    assert_eq!(light(&godot), dark);
    assert!(meet(&mut godot) < 100.);
}

/// Котик срыл холм под двор: до прежней травы высоко, а над ним небо. Стучат ему, как всем, и отвечает он там же.
#[test]
fn a_yard_dug_into_a_hill_is_not_a_mine() {
    const DOWN: i32 = 12;
    let dig = |evening: &mut Evening, side: i32| {
        evening.go_far();
        let Cell { x, y } = evening.beside(0, 1);
        for column in x - side..=x + side {
            (0..y + DOWN).for_each(|row| evening.world.set_tile(column, row, Tile::AIR.0));
            evening.world.set_tile(column, y + DOWN, Tile::STONE.0);
        }
        evening.world.hero.teleport(center((x, y + DOWN - 1)));
        evening.live(3.);
    };
    let mut yard = Evening::new();
    dig(&mut yard, 9);
    assert!(yard.has("Под лапами кто-то стучит"), "{:?}", yard.said);
    let spot = yard.world.knock_spot().expect("и земля светится");
    assert_eq!(yard.deed(spot), Some(Deed::Knock));
    let card = yard.world.now(false).unwrap();
    assert_eq!(card.text, "Ответь на стук");

    // В Godot глубину мерили только от травы.
    let mut godot = Evening::new();
    godot.world.bell_only = true;
    dig(&mut godot, 9);
    assert!(godot.heard.is_empty());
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
    let far = evening.go_far();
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

/// Игру начали не в Мурграде. Двора с колокольчиком здесь нет, а история та же: стучат из-под земли, отвечают лапой, и
/// подарок ждёт там, где отвечали.
#[test]
fn the_knock_comes_to_whatever_land_the_game_started_in() {
    for land in Biome::ALL.into_iter().skip(1) {
        let at = land.id();
        let mut evening = Evening::in_land(land);
        evening.live(6.);
        assert_eq!(evening.world.knock.stage, Stage::Called, "{at}");
        let bell = [Sound::KnockDing, Sound::KnockDong].map(|sound| evening.count(sound));
        let below = [Sound::KnockDeep, Sound::KnockPurr].map(|sound| evening.count(sound));
        // Колокольчика здесь нет, а в Снегу Тиша повторяет стук ложкой по трубе.
        let pipe = if land == Biome::Snow { [2, 1] } else { [0, 0] };
        assert_eq!((bell, below), (pipe, [2, 1]), "{at}");
        assert!(evening.has("Под лапами кто-то стучит"), "{at}");
        assert_eq!(
            evening.times("Постучи лапой там, где светится земля"),
            1,
            "{at}"
        );
        let spot = evening.world.knock_spot().expect(at);
        assert_eq!(evening.world.spot_hint(), "[E] — постучать в ответ", "{at}");
        let card = evening.world.now(false).unwrap();
        let place = Some(center((spot.x, spot.y)));
        assert_eq!((card.text.as_str(), card.at), ("Ответь на стук", place));

        evening.forget();
        assert_eq!(evening.press(), None);
        evening.live(8.);
        assert_eq!(evening.world.knock.stage, Stage::Answered, "{at}");
        // Соседа здесь нет: куда идти дальше, говорит сама лента.
        assert!(evening.has("Тебя услышали!"), "{at}");
        assert!(evening.has("Про этот стук написано в дневнике"), "{at}");
        assert_eq!(evening.sways, 0, "{at}");
        assert!(evening.world.diary_terminal().is_some(), "{at}");
        assert!(evening.talk(ELDER).starts_with("Две короткие"), "{at}");

        evening.dawn();
        assert!(
            evening.has("Там, где вчера стучали, что-то светится"),
            "{at}"
        );
        assert_eq!(evening.world.knock_spot(), Some(spot), "{at}");
        assert_eq!(evening.world.spot_hint(), "[E] — взять подарок снизу");
        assert!(evening.world.has_knock_gift() && evening.world.knock_waits());
        evening.world.hero.teleport(center((spot.x, spot.y)));
        evening.press();
        assert_eq!(evening.world.bag.count_of(Item::LIGHT_BUD), 1, "{at}");
        assert_eq!(evening.world.knock.stage, Stage::Done, "{at}");
        assert!(evening.has("громче всего стучат у Большого дерева"), "{at}");
        assert!(!evening.world.has_knock_gift() && evening.world.knock_spot().is_none());

        // Дальше по вечерам стучат тихонько и молча.
        evening.next_evening();
        assert_eq!((evening.count(Sound::KnockPurr), evening.sways), (1, 0));
        assert!(!evening.has("стучит") && !evening.has("стучат"), "{at}");
    }
}

/// В Godot в чужом краю молчат. Молчим и мы, если котик дома уже был. Здороваются только те, кто живёт у лагеря, и о
/// стуке — ни слова.
#[test]
fn another_land_is_quiet_when_the_story_lives_elsewhere() {
    let quiet: [fn(&mut Evening); 2] = [
        |evening| evening.world.bell_only = true,
        |evening| evening.world.voyage.visited.push(Biome::Meadow),
    ];
    for prepare in quiet {
        let mut evening = Evening::in_land(Biome::Bones);
        prepare(&mut evening);
        evening.next_evening();
        let pair = evening
            .world
            .lodgers()
            .map_or("домика нет", |pair| pair.names[0]);
        evening.said.retain(|line| !line.contains(pair));
        assert!(evening.heard.is_empty() && evening.said.is_empty());
        assert_eq!(evening.world.knock.stage, Stage::Quiet);
    }
}

/// За ночь на месте ответа поставили сундук, а потом вырыли яму: подарок ждёт рядом, на твёрдой земле. Где он, помнит
/// и файл.
#[test]
fn the_gift_finds_itself_a_free_place() {
    let mut evening = Evening::in_land(Biome::Bones);
    evening.live(6.);
    let spot = evening.world.knock_spot().unwrap();
    evening.press();
    evening.live(8.);
    let data = evening.world.save();
    evening.world = GameWorld::open(LegacySave { data }, PLAYER).unwrap();
    evening.world.build(Machine::Chest, spot).unwrap();
    evening.dawn();
    evening.live(1.);
    let beside = evening.world.knock_spot().unwrap();
    assert!(beside != spot && (beside.x - spot.x).abs() <= 3 && beside.y == spot.y);

    for down in 1..=3 {
        evening
            .world
            .set_tile(beside.x, beside.y + down, Tile::AIR.0);
    }
    evening.live(1.);
    let deeper = evening.world.knock_spot().unwrap();
    assert_eq!((deeper.x, deeper.y), (beside.x, beside.y + 3));
    evening.world.hero.teleport(center((deeper.x, deeper.y)));
    evening.press();
    assert_eq!(evening.world.bag.count_of(Item::LIGHT_BUD), 1);
}

/// Большое дерево разобрали, и колокольчика больше нет, а снизу стучат всё равно. В Godot без двора молчат.
#[test]
fn without_the_big_tree_they_knock_from_the_ground() {
    for is_godot in [false, true] {
        let mut evening = Evening::new();
        let Cell { x, y } = evening.world.land.camp;
        for (right, up) in (-16..=20).flat_map(|right| (1..=24).map(move |up| (right, up))) {
            evening.world.set_tile(x + right, y - up, Tile::AIR.0);
        }
        assert!(!evening.world.yard_stands());
        evening.world.bell_only = is_godot;
        evening.live(6.);
        if is_godot {
            assert_eq!(evening.world.knock.stage, Stage::Quiet);
            continue;
        }
        assert!(evening.has("Под лапами кто-то стучит") && evening.count(Sound::KnockDing) == 0);
        let spot = evening.world.knock_spot().unwrap();
        evening.press();
        evening.live(8.);
        evening.dawn();
        assert_eq!(evening.world.knock_spot(), Some(spot));
        evening.world.hero.teleport(center((spot.x, spot.y)));
        evening.forget();
        evening.press();
        assert!(evening.has("Кому-то там понравилось"), "дом уже здесь");
    }
}

/// До колокольчика полмира, а стучат прямо под лапами: в ответ можно постучать здесь же.
#[test]
fn far_from_home_a_paw_answers_where_the_ground_glows() {
    let mut evening = Evening::new();
    evening.go_far();
    evening.live(6.);
    // Колокольчика и Пушка отсюда не слышно, и слова о том, что под лапами.
    assert!(evening.has("Под лапами кто-то стучит") && evening.has("внизу услышат"));
    assert!(!evening.has("олокольчик") && !evening.has("Пушок"));
    let spot = evening.world.knock_spot().unwrap();
    assert_eq!(evening.deed(spot), Some(Deed::Knock));
    assert_eq!(evening.world.spot_hint(), "[E] — постучать в ответ");
    let card = evening.world.now(false).unwrap();
    let words = [card.text.as_str(), card.detail.as_str()];
    let place = "Постучи лапой там, где светится земля";
    assert_eq!(words, ["Ответь на стук", place]);
    assert_eq!(card.at, Some(center((spot.x, spot.y))));

    // Дальше всё как у колокольчика, а сам он молчит.
    evening.forget();
    let rings = evening.world.neighbour.rings;
    for _ in 0..3 {
        assert_eq!(evening.press(), None);
        let more = "[E] — стучи ещё, в любом ритме!";
        assert_eq!(evening.world.spot_hint(), more);
        evening.live(0.4);
    }
    assert_eq!(evening.world.knock.stage, Stage::Answered);
    evening.live(1.);
    assert_eq!(evening.world.spot_hint(), "Тс-с… слушай!");
    evening.press();
    evening.live(6.);
    let sounds = [Sound::KnockDing, Sound::KnockDeep, Sound::KnockPurr];
    let counts = sounds.map(|sound| evening.count(sound));
    assert_eq!(counts, [0, 3 + 2 + 2, 1 + 1], "лапа и два ответа");
    assert_eq!((evening.sways, evening.world.neighbour.rings), (0, rings));
    assert!(evening.has("Тебя услышали!"));
    let mut pages = evening.world.chronicle.pages("", true);
    assert!(pages.any(|(_, events)| events == ["На стук снизу ответили — Мура"]));
    drop(pages);

    // До рассвета там же повторят любой ритм, а утром подарок ждёт под колокольчиком.
    assert_eq!(evening.world.knock_spot(), Some(spot));
    assert_eq!(evening.world.spot_hint(), "[E] — постучать: снизу повторят");
    evening.forget();
    evening.press();
    evening.live(5.);
    assert_eq!(evening.count(Sound::KnockPurr), 1);
    evening.dawn();
    assert_eq!(evening.world.knock_spot(), None);
    assert!(evening.world.has_knock_gift() && evening.has("что-то светится"));
}

/// Земля светится только вечером и там, где колокольчика не слышно: вдали от двора и в шахте. Словами туда зовут один
/// раз за вечер и не дольше, чем к колокольчику.
#[test]
fn the_ground_glows_only_where_the_bell_is_too_far() {
    let invites = "Постучи лапой там, где светится земля";
    let mut evening = Evening::new();
    evening.go_far();
    evening.live(0.1);
    assert_eq!(evening.world.knock_spot(), None, "ещё не стучали");
    evening.come_to_bell();
    evening.live(6.);
    assert_eq!(evening.world.knock.stage, Stage::Called);
    assert_eq!(evening.world.knock_spot(), None, "колокольчик рядом");
    evening.go_down(FAR);
    evening.live(2.);
    let below = evening.world.knock_spot().expect("в шахте");
    assert_eq!(evening.times(invites), 1);

    evening.go_far();
    evening.live(6.);
    let spot = evening.world.knock_spot().unwrap();
    assert!(spot.y < below.y - 6, "наверху — своё место");
    assert_eq!(evening.times(invites), 1);
    // Спустился в шахту или отошёл недалеко — место ждёт там же.
    evening.go_down(FAR);
    evening.live(1.);
    assert_eq!(evening.world.knock_spot(), Some(spot));
    for is_spoken in [true, true, false] {
        evening.go_far();
        evening.next_evening();
        evening.live(3.);
        assert_eq!(evening.times(invites), usize::from(is_spoken));
        assert!(evening.world.knock_spot().is_some());
    }

    // После загрузки земля светится снова.
    let data = evening.world.save();
    evening.world = GameWorld::open(LegacySave { data }, PLAYER).unwrap();
    assert_eq!(evening.world.knock_spot(), None);
    evening.go_far();
    evening.live(1.);
    assert_eq!(evening.world.knock_spot(), Some(spot));
}

/// Котик стоит под деревом или у куста — земля светится рядом, а не за стволом: там её не разглядеть.
#[test]
fn the_ground_never_glows_behind_a_tree() {
    let is_far = |evening: &Evening, x: i32| (x - evening.world.land.camp.x).abs() > 70;
    let mut checked = 0;
    for number in 0..200 {
        let mut evening = Evening::new();
        let mut plants = evening.world.plants.iter();
        let Some(plant) = plants.nth(number) else {
            break;
        };
        let Cell { x, y } = plant.ground;
        if !is_far(&evening, x) || number % 9 != 0 {
            continue;
        }
        evening.world.hero.teleport(center((x, y - 1)));
        evening.live(6.);
        let Some(spot) = evening.world.knock_spot() else {
            continue;
        };
        let mut plants = evening.world.plants.iter().filter(|plant| plant.alive);
        let below = (spot.x, spot.y + 1);
        assert!(!plants.any(|plant| (plant.ground.x, plant.ground.y) == below));
        checked += 1;
    }
    assert!(checked > 5, "{checked}");
}

/// Рядом свой дом: сундук, житель, грядка. Пока ждут ответа, E достаётся тому, что ближе, а потом — сперва
/// всему остальному.
/// У двери домика E зовёт в гости. Стоит котик на пороге — земля светится в стороне, и постучать можно.
#[test]
fn the_ground_never_glows_at_a_door() {
    let mut evening = Evening::in_land(Biome::Snow);
    let houses = evening.world.land.houses.len();
    assert!(houses > 0);
    let mut seen = 0;
    for house in 0..houses {
        let lot = &evening.world.land.houses[house];
        let door = Vec2::new(
            f64::from(lot.cell.x * 16) + lot.house.door + 11.,
            f64::from(lot.cell.y * 16 - 11),
        );
        evening.world.knock = Default::default();
        evening.world.hero.teleport(door);
        evening.next_evening();
        let Some(spot) = evening.world.knock_spot() else {
            continue;
        };
        seen += 1;
        let at = center((spot.x, spot.y));
        assert!(at.distance_to(door) > 40., "дом {house}: {spot:?}");
        evening.world.hero.teleport(at.offset(0., -3.));
        assert_eq!(evening.deed(spot), Some(Deed::Knock), "дом {house}");
    }
    assert!(seen > 0, "хотя бы у одного дома есть где постучать");
}

#[test]
fn the_glowing_ground_shares_the_key_with_things_around() {
    let mut evening = Evening::new();
    evening.go_far();
    evening.live(6.);
    let chest = evening.world.knock_spot().unwrap();
    evening.world.build(Machine::Chest, chest).unwrap();
    assert_eq!(evening.world.knock_spot(), None, "на этом месте сундук");
    evening.live(1.);
    let spot = evening.world.knock_spot().unwrap();
    assert!(spot != chest && (spot.x - chest.x).abs() <= 3 && spot.y == chest.y);

    let [by_chest, by_spot] = [chest, spot].map(|cell| center((cell.x, cell.y)));
    evening.world.hero.teleport(by_chest);
    assert_eq!(evening.deed(NOWHERE), Some(Deed::Open));
    evening.world.hero.teleport(by_spot);
    let deeds = [NOWHERE, spot, chest].map(|aim| evening.deed(aim));
    assert_eq!(deeds, [Deed::Knock, Deed::Knock, Deed::Open].map(Some));
    // Щелчок по светящейся земле стучит, а рядом с ней говорит с жителем.
    let floor = by_spot.offset(0., 8.);
    let guest = by_spot.offset(0., -60.);
    assert_eq!(evening.world.tap(floor, false), Some(Tap::Use));
    assert_eq!(evening.world.tap(guest, false), None);
    let home = evening.world.villagers[ELDER].body.at;
    evening.world.villagers[ELDER].body.at = guest;
    evening.world.hero.teleport(by_spot.offset(0., -30.));
    assert_eq!(evening.world.tap(guest, false), Some(Tap::Use));
    evening.world.villagers[ELDER].body.at = home;

    evening.world.hero.teleport(by_spot);
    evening.press();
    evening.live(8.);
    assert_eq!(evening.world.knock.stage, Stage::Answered);
    evening.world.hero.teleport(by_spot);
    assert_eq!(evening.deed(NOWHERE), Some(Deed::Open));
    assert_eq!(evening.world.tap(floor, false), None, "здесь копают");
    let i = evening.world.building_at(chest).unwrap();
    evening.world.buildings.remove(i);
    assert_eq!(evening.deed(NOWHERE), Some(Deed::Knock));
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

/// Сюжет ищут и у жителей. Просьбу они уже сказали — тогда один раз скажут, что слушать надо вечером. В Мурграде и в
/// любом другом краю.
#[test]
fn asked_again_before_the_first_knock_they_tell_when_to_listen() {
    for land in [Biome::Meadow, Biome::Bones] {
        let mut evening = Evening::in_land(land);
        evening.world.clock.time = 0.3;
        for npc in 0..6 {
            let hello = evening.talk(npc);
            assert!(hello.contains("Принеси"), "{hello}");
            let omen = evening.talk(npc);
            assert!(!omen.contains("Принеси"), "{omen}");
            assert!(omen.contains("ечер") || omen.contains("стемнеет"), "{omen}");
            assert_eq!(evening.talk(npc), hello, "и снова о деле");
        }
        // Постучали — и у жителей уже не подсказки, а версии.
        evening.world.clock.time = DUSK_START;
        evening.live(3.);
        let guess = evening.talk(ELDER);
        assert!(guess.starts_with("Две короткие, одна длинная"), "{guess}");
    }
    // Где Мурград такой же, как в Godot, жители говорят только о деле.
    let mut old = Evening::new();
    old.world.clock.time = 0.3;
    old.world.bell_only = true;
    let hello = old.talk(ELDER);
    assert_eq!(old.talk(ELDER), hello);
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

/// Из шестой главы кампании котик принёс колокольчик фонарщика: первым вечером звенит он, а Уголёк помнит тёплую стенку.
/// Дальше всё как у всех.
#[test]
fn the_bell_of_the_lamplighter_rings_for_the_cat_who_brought_it() {
    let mut evening = Evening::new();
    evening.world.laurels[Chapter::Mine as usize] = 1;
    evening.live(3.);
    assert!(evening.has("Колокольчик фонарщика зазвонил сам!"));
    assert!(evening.talk(SCOUT).contains("тёплую стенку в Снегу"));
    evening.next_evening();
    assert!(evening.has("Снизу опять стучат"));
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
    // Пушок отсюда далеко, и куда идти дальше, говорят без него.
    assert!(evening.has("Там видят твой свет!") && evening.has("Про этот стук написано"));
    assert!(!evening.has("Пушок"));
    assert!(!evening.has("Снизу повторили твой стук"));
    // Второй раз снизу ответят, а говорить об этом уже незачем.
    evening.live(6.);
    evening.world.hero.teleport(perch);
    evening.forget();
    call(&mut evening);
    assert!(!evening.has("Там видят твой свет!") && evening.count(Sound::KnockPurr) == 1);
}

/// Кто взрывает породу, того снизу слышно и без колокольчика: «бум» — тоже ответ на стук. Ряд динамита рвётся по
/// очереди, и повторяют его с теми же промежутками.
#[test]
fn a_row_of_dynamite_answers_the_knock_in_its_own_rhythm() {
    let mut evening = Evening::new();
    evening.go_far();
    evening.live(6.);
    assert_eq!(evening.world.knock.stage, Stage::Called);
    evening.forget();
    let row = [0, 2, 4].map(|right| evening.beside(right, -8));
    for cell in row {
        evening.world.build(Machine::Dynamite, cell).unwrap();
    }
    let first = evening.world.building_at(row[0]).unwrap();
    assert_eq!(evening.world.tend_fuse(first), Some(Reply::Fused(row[0])));
    let (mut booms, mut knocks) = (Vec::new(), Vec::new());
    for step in 0..(12. / STEP) as usize {
        evening.play(Input::default());
        let time = step as f64 * STEP;
        let omens = evening.world.omens.iter();
        let blasts = omens.filter(|omen| matches!(omen, Omen::Blast { .. }));
        booms.extend(blasts.map(|_| time));
        let strikes = evening.world.knock.strikes.iter();
        knocks.extend(strikes.map(|hit| (time, hit.is_long)));
    }
    assert_eq!(booms.len(), 3);
    let long: Vec<bool> = knocks.iter().map(|&(_, is_long)| is_long).collect();
    assert_eq!(long, [false, false, true, false, false, true]);
    assert!(knocks[0].0 - booms[2] > 1.5, "ждут, пока отгремит");
    for i in 1..3 {
        let [boom, knock] = [booms[i] - booms[i - 1], knocks[i].0 - knocks[i - 1].0];
        assert!((boom - knock).abs() < 2. * STEP, "{boom} и {knock}");
    }
    let sounds = [Sound::KnockDing, Sound::KnockDeep, Sound::KnockPurr];
    assert_eq!(sounds.map(|sound| evening.count(sound)), [0, 2 + 2, 1 + 1]);

    // Дальше всё как после колокольчика.
    assert_eq!(evening.world.knock.stage, Stage::Answered);
    assert!(evening.has("Снизу повторили твой «бум»") && evening.has("Про этот стук написано"));
    assert!(!evening.has("Бабахнуло"));
    let mut pages = evening.world.chronicle.pages("", true);
    assert!(pages.any(|(_, events)| events == ["На стук снизу ответили — Мура"]));
    drop(pages);
    evening.dawn();
    assert!(evening.world.has_knock_gift());
}

/// Днём внизу спят: на взрыв один раз сонно ворчат, а вечером повторяют каждый. Словами — только в первый раз.
#[test]
fn below_they_grumble_at_booms_by_day_and_repeat_them_in_the_evening() {
    let by_day = "Бабахнуло — и внизу сонно заворчали: днём там спят. Вечером отзовутся!";
    let heard = "Бабахнуло — и снизу повторили, точь-в-точь в том же ритме. Там слышат твой «бум»!";
    let mut evening = Evening::new();
    evening.world.clock.time = 0.3;
    evening.go_far();
    evening.boom();
    assert!(evening.heard.is_empty(), "ещё не стучали");
    evening.come_to_bell();
    evening.next_evening();
    evening.press();
    evening.live(6.);
    evening.dawn();
    evening.press();
    assert_eq!(evening.world.knock.stage, Stage::Done);

    evening.world.clock.time = 0.3;
    evening.go_far();
    let told = |evening: &Evening, words| (evening.count(Sound::KnockPurr), evening.times(words));
    for times in [1, 0] {
        evening.boom();
        assert_eq!(told(&evening, by_day), (times, times));
    }
    evening.next_evening();
    evening.live(3.);
    // За компьютером никого — и отвечать некому.
    evening.world.is_idle = true;
    evening.boom();
    assert_eq!(told(&evening, heard), (0, 0));
    evening.world.is_idle = false;
    for times in [1, 0] {
        evening.boom();
        assert_eq!(told(&evening, heard), (1, times));
    }

    // После загрузки это помнят: днём не ворчат, а вечером отвечают без слов.
    let data = evening.world.save();
    evening.world = GameWorld::open(LegacySave { data }, PLAYER).unwrap();
    evening.boom();
    assert_eq!(told(&evening, "Бабахнуло"), (1, 0));
    evening.world.clock.time = 0.3;
    evening.boom();
    assert_eq!(told(&evening, "Бабахнуло"), (0, 0));
}

/// После атомной бомбы ждут дольше: на её воронку ещё смотрит камера. А колокольчику эти взрывы не мешают.
#[test]
fn a_bomb_is_answered_later_and_never_takes_the_bell_away() {
    let mut evening = Evening::new();
    evening.live(4.);
    evening.forget();
    evening
        .world
        .detonate(evening.beside(-30, 0), DYNAMITE_RADIUS, 0);
    assert_eq!(evening.press(), None);
    evening.live(6.);
    assert!(evening.has("Снизу повторили твой стук") && !evening.has("«бум»"));

    evening.go_far();
    evening.forget();
    evening
        .world
        .detonate(evening.beside(-60, 8), BOMB_WIDE_RADIUS, 0);
    evening.live(4.);
    assert!(evening.heard.is_empty() && !evening.has("Бабахнуло"));
    evening.live(3.);
    assert_eq!(evening.count(Sound::KnockPurr), 1);
    assert!(evening.has("Там слышат твой «бум»"));
}

/// Взорвал друг вдали от двора: отвечают под ним, и на стук ответил он. Хозяин у колокольчика узнаёт об этом
/// только словами.
#[test]
fn only_those_who_were_near_hear_the_answer_to_a_boom() {
    let mut evening = Evening::new();
    let friend = evening.invite();
    evening.world.pass_turn(friend);
    evening.go_far();
    let cell = evening.beside(0, 2);
    evening.world.share_turn();
    evening.live(6.);
    evening.forget();
    evening.world.detonate(cell, DYNAMITE_RADIUS, FRIEND);
    evening.live(6.);
    assert_eq!(evening.world.knock.stage, Stage::Answered);
    assert!(evening.heard.is_empty() && evening.has("Снизу повторили твой «бум»"));
    let mut pages = evening.world.chronicle.pages("", true);
    assert!(pages.any(|(_, events)| events == ["На стук снизу ответили — Пушок"]));
}

/// В чужом краю на взрыв, как и на лампу, отзываются, когда котик прочёл хоть кусочек письма оттуда.
#[test]
fn a_faraway_land_answers_booms_after_a_piece_of_its_letter() {
    let mut evening = Evening::new();
    evening.world = GameWorld::new(12345, Biome::Snow, PLAYER);
    evening.world.give_kit();
    evening.world.voyage.visited = vec![Biome::Meadow, Biome::Snow];
    evening.world.hero.safe = true;
    let camp = evening.world.land.camp;
    let by_camp = |terminal: &&Terminal| terminal.chapter.is_some_and(|chapter| chapter < 2);
    let terminal = *evening.world.land.terminals.iter().find(by_camp).unwrap();
    for is_read in [false, true] {
        evening.world.clock.time = DUSK_START;
        evening.world.hero.teleport(center((camp.x + 40, 20)));
        evening.boom();
        assert_eq!(evening.count(Sound::KnockPurr), usize::from(is_read));
        assert_eq!(evening.has("Бабахнуло — и снизу повторили"), is_read);
        if is_read {
            break;
        }
        let at = center((terminal.cell.x, terminal.cell.y));
        evening.world.hero.teleport(at);
        let mut hold = Input {
            touch: true,
            points: true,
            ..Input::default()
        };
        hold.hands.at = at;
        (0..200).for_each(|_| evening.play(hold));
        evening.play(Input::default());
        assert_eq!(evening.world.diary.parts(0), 1);
    }
    let file = evening.world.save();
    let knock = file.get("game").and_then(|game| game.get("knock")).unwrap();
    let day = evening.world.clock.day;
    assert_eq!(knock.get("boom").and_then(Variant::as_int), Some(day));
}

#[test]
fn friends_hear_one_story_and_everyone_gets_a_light_bud() {
    let mut evening = Evening::new();
    let bell = evening.world.hero.position;
    let friend = evening.invite();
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

/// Друг живёт далеко от двора: земля светится у него, и отвечает он оттуда. Лапу слышно только рядом, а
/// что снизу отозвались, узнают все.
#[test]
fn a_friend_far_away_answers_from_his_own_place() {
    let mut evening = Evening::new();
    let friend = evening.invite();
    evening.world.pass_turn(friend);
    evening.go_far();
    evening.world.share_turn();
    let mut told = String::new();
    for _ in 0..(6. / STEP) as usize {
        evening.play(Input::default());
        evening.world.pass_turn(friend);
        told += &evening.world.said.join(" ");
        evening.world.share_turn();
    }
    assert_eq!(evening.world.knock_spot(), None, "хозяин у колокольчика");
    // Каждому говорят о том, что слышит он сам.
    assert!(evening.has("зазвонил сам") && evening.has("Это не я звонил"));
    assert!(!evening.has("Под лапами"));
    assert!(told.contains("Под лапами кто-то стучит"), "{told}");
    assert!(!told.contains("олокольчик"), "{told}");
    evening.world.pass_turn(friend);
    let spot = evening.world.knock_spot().unwrap();
    assert_eq!(evening.deed(spot), Some(Deed::Knock));
    evening.world.share_turn();

    evening.forget();
    let knock = Input {
        touch: true,
        ..Input::default()
    };
    evening.world.play_turn(&[Input::default(), knock]);
    assert_eq!(evening.world.knock.stage, Stage::Answered);
    evening.live(6.);
    assert!(evening.heard.is_empty() && evening.has("Тебя услышали!"));
    let mut pages = evening.world.chronicle.pages("", true);
    assert!(pages.any(|(_, events)| events == ["На стук снизу ответили — Пушок"]));
}

/// Котик всю ночь просидел в шахте и вышел перед самым рассветом. В первый раз не стучат: ответить он не успеет. Стук
/// дождётся вечера.
#[test]
fn nobody_knocks_for_the_first_time_right_before_dawn() {
    let late = |is_godot: bool| {
        let mut evening = Evening::new();
        evening.world.bell_only = is_godot;
        evening.world.clock.time = NIGHT_START;
        let night = evening.world.clock.until_dawn();
        evening.world.clock.time = NIGHT_END;
        evening.world.clock.time -= 30. * (1. - NIGHT_START + NIGHT_END) / night;
        assert!((evening.world.clock.until_dawn() - 30.).abs() < 1.);
        evening.live(3.);
        evening
    };
    let mut evening = late(false);
    assert_eq!(evening.world.knock.stage, Stage::Quiet);
    assert!(evening.said.is_empty() && evening.heard.is_empty());
    evening.next_evening();
    assert_eq!(evening.world.knock.stage, Stage::Called);
    assert!(evening.has("зазвонил сам"));
    assert_eq!(
        late(true).world.knock.stage,
        Stage::Called,
        "в Godot стучат"
    );
}

/// Рюкзак полон почти до глубины, а росток сажают сразу: он ложится в лапу, а то, что в ней было, — на его место.
#[test]
fn the_gift_lies_in_the_paw_at_once() {
    let take = |is_godot: bool| {
        let mut evening = Evening::new();
        evening.live(3.);
        evening.press();
        evening.live(6.);
        evening.dawn();
        let bag = &mut evening.world.bag;
        let free = bag.open() - 1;
        bag.slots[..free].fill(Stack::new(Item::STONE, 1));
        bag.selected = 1;
        evening.world.bell_only = is_godot;
        evening.press();
        assert_eq!(evening.world.knock.stage, Stage::Done);
        let bag = &evening.world.bag;
        (bag.selected_stack().item, bag.slots[free].item)
    };
    assert_eq!(take(false), (Item::LIGHT_BUD, Item::STONE));
    assert_eq!(take(true), (Item::STONE, Item::LIGHT_BUD));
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
