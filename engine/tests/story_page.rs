//! Страница истории в журнале: в любой час на ней видно, что делать дальше, а о будущих главах — ни слова. Что она
//! просит о том же, о чём и карточка, проверяет tests/story, а на звезде — tests/star.rs.
use mur_glitch_core::{
    afar::Name,
    catalog::{
        balance::{DUSK_START, NIGHT_START},
        Item, Machine,
    },
    daily::Date,
    echo::song::{Shape, Song, SCALE},
    godot::Variant,
    inventory::Stack,
    legacy_save::LegacySave,
    lore::{Page, LETTER_COUNT, PARTS},
    skills::Skills,
    terrain::Biome,
    world::{petal, GameWorld, KnockStage, Picto, Player, StarPhase, Token, STEP},
    worldgen::Cell,
};

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};
const MORNING: f64 = 0.3;
const KNOCK: &str = "Кто стучит?";
const PAW: &str = "Кто там, в озере?";
const VOICES: &str = "Голоса за озером";
const LETTERS: &str = "Письма Первой семёрки";
const CORE: &str = "Кто отзовётся?";
const MEETING: &str = "Точка сбора";
const STARS: &str = "Звёзды стучат";

fn world(land: Biome) -> GameWorld {
    let mut world = GameWorld::new(31337, land, PLAYER);
    world.clock.time = MORNING;
    world
}

fn live(world: &mut GameWorld, seconds: f64) {
    for _ in 0..(seconds / STEP).round() as usize {
        world.hero.hp = world.traits.max_hp;
        world.play(Default::default());
    }
}

/// Открыть тот же мир с правками в файле.
fn reopened(world: &GameWorld, edit: impl FnOnce(&mut Variant)) -> GameWorld {
    let mut data = world.save();
    edit(&mut data);
    GameWorld::open(LegacySave { data }, PLAYER).unwrap()
}

fn read(world: &GameWorld, pages: impl IntoIterator<Item = Page>) -> GameWorld {
    let pages = pages.into_iter().map(Page::number);
    reopened(world, |data| {
        let diary = data.get_mut("tech").unwrap();
        diary.set("read_chapters", Variant::from_iter(pages));
    })
}

fn letters(lands: impl IntoIterator<Item = u8>) -> Vec<Page> {
    let parts = |land| (0..PARTS).map(move |part| Page::Letter { land, part });
    lands.into_iter().flat_map(parts).collect()
}

/// Что на странице просят сделать прежде всего, глава за главой. О том, что позади, — пустая строка. Слова короткие:
/// страницу читают и на телефоне.
fn page(world: &GameWorld) -> Vec<(&'static str, String)> {
    let acts = world.story_page().into_iter();
    acts.map(|act| {
        for todo in &act.todos {
            assert!(todo.text.chars().count() <= 45, "{}", todo.text);
            assert!(todo.detail.chars().count() <= 140, "{}", todo.detail);
            assert!(!todo.text.is_empty() && !todo.detail.is_empty(), "{todo:?}");
        }
        let first = act.todos.into_iter().next();
        (act.title, first.map(|todo| todo.text).unwrap_or_default())
    })
    .collect()
}

fn asks(world: &GameWorld, title: &str) -> Option<String> {
    let mut acts = page(world).into_iter();
    acts.find(|(name, _)| *name == title).map(|(_, text)| text)
}

fn detail(world: &GameWorld, title: &str) -> String {
    let mut acts = world.story_page().into_iter();
    let act = acts.find(|act| act.title == title);
    act.expect("глава началась").todos.remove(0).detail
}

fn count(world: &GameWorld, title: &str) -> Option<(usize, usize)> {
    let mut acts = world.story_page().into_iter();
    acts.find(|act| act.title == title)?.count
}

/// Песня, в которой столько имён кроме рощи.
fn song(names: usize) -> Song {
    let mut song = Song::default();
    (song.color, song.beats) = (SCALE[0], 2);
    (song.awake, song.fallen) = (true, true);
    for (i, shape) in Shape::ALL.into_iter().enumerate().take(names + 1).skip(1) {
        song.remember(shape);
        assert!(song.learn(shape, SCALE[i], &[SCALE[i], SCALE[0], SCALE[i]]));
    }
    song
}

#[test]
fn the_first_day_says_to_wait_for_the_evening_in_every_land() {
    for land in Biome::ALL {
        let mut world = world(land);
        let first = [(KNOCK, "Дождись вечера".to_owned())];
        assert_eq!(page(&world), first, "{land:?}");
        assert!(detail(&world, KNOCK).contains("кто-то постучит из-под земли"));

        // Стемнело — и страница, и карточка просят об одном.
        world.clock.time = DUSK_START;
        live(&mut world, 5.);
        assert_eq!(asks(&world, KNOCK).unwrap(), "Ответь на стук", "{land:?}");
        let card = world.now(false).unwrap();
        assert_eq!(card.text, "Ответь на стук");
        // Дома звонят в колокольчик, а в другом краю стучат лапой.
        let picto = if land == Biome::Meadow {
            Picto::Bell
        } else {
            Picto::Knock
        };
        assert_eq!(card.token(), Some(Token::Picto(picto)), "{land:?}");
    }
}

/// У каждого дела своя картинка: чего ждать, к кому идти и что сделать, видно без слов.
#[test]
fn every_deed_has_a_picture() {
    let token = |world: &GameWorld, text: &str| {
        let todos = world.story_page().into_iter().flat_map(|act| act.todos);
        let found = todos.into_iter().find(|todo| todo.text == text);
        found.unwrap_or_else(|| panic!("{text}")).token
    };
    let mut world = world(Biome::Meadow);
    assert_eq!(token(&world, "Дождись вечера"), Token::Picto(Picto::Moon));
    world.knock.stage = KnockStage::Answered;
    for (text, picto) in [
        ("Дождись утра", Picto::Sun),
        ("Спроси, кто стучит", Picto::Friend),
        ("Прочитай терминал", Picto::Terminal),
    ] {
        assert_eq!(token(&world, text), Token::Picto(picto), "{text}");
    }
}

#[test]
fn where_the_story_does_not_go_there_is_no_page() {
    let workshop = GameWorld::new_workshop(31337, Biome::Meadow, PLAYER, 1);
    assert_eq!(workshop.story_page(), []);
    let daily = GameWorld::of_day(Date::of_world(20_261_230).unwrap(), PLAYER);
    assert_eq!(daily.story_page(), []);
}

/// Днём внизу спят, а карточка занята двором. На странице всё равно сказано, чего ждать.
#[test]
fn every_hour_of_the_prologue_has_its_word() {
    let mut bones = world(Biome::Bones);
    bones.knock.stage = KnockStage::Called;
    assert_eq!(asks(&bones, KNOCK).unwrap(), "Дождись вечера");
    assert!(detail(&bones, KNOCK).contains("Снизу постучат опять"));

    // Дома отвечают колокольчиком, и в любой час.
    let mut home = world(Biome::Meadow);
    home.knock.stage = KnockStage::Called;
    assert_eq!(asks(&home, KNOCK).unwrap(), "Ответь на стук");

    // Ответили: сперва дневник, за ним — Бабушка Мурлыка, а потом остаётся ждать утра.
    let todos = |world: &GameWorld| -> Vec<String> {
        let todos = world.story_page().remove(0).todos.into_iter();
        todos.map(|todo| todo.text).collect()
    };
    let (read_it, ask_it) = ("Прочитай терминал", "Спроси, кто стучит");
    for world in [&mut bones, &mut home] {
        world.knock.stage = KnockStage::Answered;
        assert_eq!(todos(world), [read_it, ask_it, "Дождись утра"]);
        let mut told = read(world, [Page::Chapter(1)]);
        assert_eq!(todos(&told), [ask_it, "Дождись утра"]);
        told.talk_to(0);
        assert_eq!(todos(&told), ["Дождись утра"]);
        // Наутро главное — подарок, а спросить можно и потом.
        world.knock.stage = KnockStage::Done;
        assert_eq!(todos(world)[1..], [read_it, ask_it]);
    }

    // Глубоко в шахте стука не слышно: об этом тоже сказано.
    let mut world = world(Biome::Snow);
    world.clock.time = NIGHT_START;
    let mut at = world.hero.position;
    at = at.offset(0., 30. * 16.);
    world.hero.teleport(at);
    assert_eq!(asks(&world, KNOCK).unwrap(), "Поднимись наверх");
}

#[test]
fn the_sprout_is_planted_watched_and_made_again() {
    let mut world = world(Biome::Bones);
    world.knock.stage = KnockStage::Done;
    world.bag.slots.fill(Stack::EMPTY);
    assert_eq!(asks(&world, KNOCK).unwrap(), "Сделай новый росток света");
    // Рецепт на странице — тот же, что в книге.
    assert!(detail(&world, KNOCK).contains("из двух цветков и фонаря"));
    let recipe = world.catalog.recipe_for(Item::LIGHT_BUD).unwrap();
    assert_eq!(recipe.inputs(), [(Item::FLOWER, 2), (Item::LAMP, 1)]);
    world.bag.slots[0] = Stack::new(Item::LIGHT_BUD, 1);
    assert_eq!(asks(&world, KNOCK).unwrap(), "Посади росток света");
}

/// Дорога к письмам начинается с подарка снизу. Из чужого края она сперва ведёт домой.
#[test]
fn the_letters_call_into_the_next_land() {
    let mut bones = world(Biome::Bones);
    assert_eq!(asks(&bones, LETTERS), None);
    bones.knock.stage = KnockStage::Done;
    assert_eq!(asks(&bones, LETTERS).unwrap(), "Лети в Мурград");
    assert_eq!(count(&bones, LETTERS), Some((0, 7)));

    let mut home = world(Biome::Meadow);
    home.knock.stage = KnockStage::Done;
    assert_eq!(asks(&home, LETTERS).unwrap(), "Лети в край «Снег»");
    let mut home = read(&home, letters([0]));
    assert_eq!(count(&home, LETTERS), Some((1, 7)));
    // Снег уже знаком, а дальше пускают задания деревни.
    home.voyage.visited.push(Biome::Snow);
    assert_eq!(asks(&home, LETTERS).unwrap(), "Помоги котикам этого края");
    assert!(detail(&home, LETTERS).contains("заданий 0 из 5"));
    (home.favors[0].level, home.favors[1].level) = (3, 2);
    live(&mut home, 0.5);
    // Радисты уже у дерева: сперва письмо на доску улик, а потом за следующим.
    let mut acts = home.story_page().into_iter();
    let letters = acts.find(|act| act.title == LETTERS).unwrap();
    let todos: Vec<_> = letters.todos.iter().map(|todo| &todo.text).collect();
    let next = "Лети в край «Грибной лес»";
    assert_eq!(todos, ["Покажи письмо Тиму и Киру", next]);

    let home = read(&home, self::letters(0..LETTER_COUNT));
    assert_eq!(asks(&home, LETTERS).unwrap(), "", "все письма сложены");
}

/// Каждому имени за озером нужны новый цвет и новое дело двора: страница говорит, чего не хватает.
#[test]
fn the_paw_asks_for_a_petal_a_colour_and_a_deed() {
    let mut world = world(Biome::Meadow);
    world.bag.slots.fill(Stack::EMPTY);
    world.knock.stage = KnockStage::Done;
    assert_eq!(asks(&world, PAW), None);
    world.echo.song.awake = true;
    assert_eq!(asks(&world, PAW).unwrap(), "Поищи озеро в другом краю");
    live(&mut world, 2.);
    assert!(world.echo.shore.is_some());
    // Цветок раскрылся. Дневник и Бабушка Мурлыка подождут, но со страницы не пропадут.
    assert_eq!(asks(&world, KNOCK).unwrap(), "Прочитай терминал");
    assert_eq!(asks(&world, PAW).unwrap(), "Сделай новый росток света");
    world.bag.slots[0] = Stack::new(Item::LIGHT_BUD, 1);
    assert_eq!(asks(&world, PAW).unwrap(), "Посади росток света");
    world.bag.slots[0] = Stack::new(petal(SCALE[1]), 1);
    assert_eq!(asks(&world, PAW).unwrap(), "Отнеси лепесток к озеру");

    world.echo.song = song(0);
    assert_eq!(asks(&world, PAW).unwrap(), "");
    assert_eq!(count(&world, VOICES), Some((1, 7)));
    assert_eq!(asks(&world, VOICES).unwrap(), "Начни новое дело во дворе");
    world.echo.song.remember(Shape::Lake);
    assert_eq!(asks(&world, VOICES).unwrap(), "Отнеси лепесток к озеру");
    world.bag.slots[0] = Stack::EMPTY;
    assert_eq!(asks(&world, VOICES).unwrap(), "Сделай новый росток света");
    let camp = world.land.camp;
    let planted = (camp.x + 14..camp.x + 60).any(|x| {
        let y = i32::from(world.land.surface[x as usize]) - 1;
        world.build(Machine::LightBud, Cell { x, y }).is_ok()
    });
    assert!(planted);
    assert_eq!(asks(&world, VOICES).unwrap(), "Вырасти цветок нового цвета");
    assert!(detail(&world, VOICES).ends_with("горелка с медной рудой"));
    world.echo.song = song(6);
    assert_eq!(asks(&world, VOICES).unwrap(), "", "имена есть у всех");
    assert_eq!(count(&world, VOICES), Some((7, 7)));
}

#[test]
fn the_core_waits_for_letters_and_then_for_names() {
    let mut world = world(Biome::Meadow);
    world.knock.stage = KnockStage::Done;
    assert_eq!(asks(&world, CORE), None);
    let mut world = read(&world, letters(0..LETTER_COUNT));
    assert_eq!(asks(&world, CORE).unwrap(), "Зажги шесть дуг у ядра");
    let camp = world.land.camp;
    world.rainbow.cell = Some(camp);
    world.rainbow.arcs = 0x3f;
    assert_eq!(asks(&world, CORE).unwrap(), "Пошли сигнал");
    // Семеро отозвались, а котёнок ещё не знает имён.
    (world.rainbow.sends, world.rainbow.heard) = (1, 0x7f);
    assert_eq!(
        asks(&world, CORE).unwrap(),
        "Дай имена всем голосам за озером"
    );
    assert_eq!(count(&world, CORE), Some((7, 7)));
    assert_eq!(asks(&world, MEETING), None);
    world.echo.song = song(6);
    assert_eq!(asks(&world, CORE).unwrap(), "Пошли сигнал");
    world.rainbow.heard = 0xff;
    assert_eq!(asks(&world, CORE).unwrap(), "");
    assert_eq!(asks(&world, MEETING).unwrap(), "Дождись вечера");
    world.clock.time = NIGHT_START;
    assert_eq!(
        asks(&world, MEETING).unwrap(),
        "Загляни в телескоп Звёздочки"
    );
}

/// Звёзды зовут без конца, и последнее слово на странице всегда за ними.
/// Семёрка ждёт ночью, а ночь коротка. Карточка ведёт к телескопу сразу, не дожидаясь ни минуты без дела, ни утра. В
/// Godot ночью к истории не зовут.
#[test]
fn the_card_leads_to_the_seven_in_the_same_night() {
    let mut world = read(&world(Biome::Meadow), letters(0..LETTER_COUNT));
    world.knock.stage = KnockStage::Done;
    (world.rainbow.sends, world.rainbow.heard) = (1, 0xff);
    world.echo.song = song(6);
    let cases = [
        (MORNING, false, false),
        (NIGHT_START, false, true),
        (NIGHT_START, true, false),
    ];
    for (time, is_godot, leads) in cases {
        let mut world = reopened(&world, |_| ());
        (world.clock.time, world.bell_only) = (time, is_godot);
        let words = world.now(false).map(|card| card.text);
        let calls = words.as_deref() == Some("Загляни в телескоп Звёздочки");
        assert_eq!(calls, leads, "{time} {is_godot}: {words:?}");
    }
}

#[test]
fn the_stars_always_have_the_last_word() {
    let mut world = world(Biome::Meadow);
    world.knock.stage = KnockStage::Done;
    world.echo.song = song(6);
    assert!(world.echo.song.plant(SCALE[2]));
    live(&mut world, 0.1);
    let last = |world: &GameWorld| page(world).pop().unwrap();
    // Семечко посажено, и в новый мир уже летают.
    assert_eq!(
        asks(&world, MEETING).unwrap(),
        "Загляни в телескоп Звёздочки"
    );
    assert!(detail(&world, MEETING).contains("новый мир"));
    assert_eq!(last(&world), (STARS, "Дождись вечера".into()));
    // Слетал — и котёнок ждёт, что ещё построят дома: он это повторит. А островков у него семь.
    world.echo.song.visited = true;
    assert_eq!(
        asks(&world, MEETING).unwrap(),
        "Построй дома что-нибудь новое"
    );
    assert_eq!(last(&world), (STARS, "Дождись вечера".into()));
    (0..7).for_each(|night| world.echo.song.draw(Cell { x: -1, y: night }));
    assert_eq!(asks(&world, MEETING).unwrap(), "");
    assert_eq!(last(&world), (STARS, "Дождись вечера".into()));
    assert!(detail(&world, STARS).contains("Мигнёт звезда"));
    world.afar.phase = StarPhase::Hears;
    assert_eq!(last(&world), (STARS, "Дождись вечера".into()));
    assert!(detail(&world, STARS).contains("Звезда ждёт имени"));
    world.clock.time = NIGHT_START;
    assert_eq!(last(&world).1, "Загляни в телескоп Звёздочки");

    world.befriend_star(Name::numbered(77).unwrap());
    assert_eq!(last(&world).1, "Повесь колокольчик на дерево");
    assert_eq!(count(&world, STARS), Some((0, 7)));
    let seven = reopened(&world, |data| {
        let afar = data.get_mut("game").unwrap().get_mut("afar").unwrap();
        afar.set("phase", 0);
        afar.set("friends", Variant::from_iter(1..=7_i64));
    });
    assert_eq!(count(&seven, STARS), Some((7, 7)));
    let mut seven = seven;
    live(&mut seven, 1.);
    assert_eq!(last(&seven).1, "Посмотри сказку в театре");
}

/// В другом краю о домашнем стуке мир не помнит: на странице — росток, письма и дорога домой, а «дождись вечера» там
/// никто не скажет.
#[test]
fn away_from_home_the_page_does_not_wait_for_a_knock() {
    let mut snow = world(Biome::Snow);
    snow.voyage.visited = [Biome::Meadow, Biome::Snow].to_vec();
    snow.bag.slots.fill(Stack::EMPTY);
    assert_eq!(asks(&snow, KNOCK).unwrap(), "Вернись в Мурград");
    assert_eq!(asks(&snow, LETTERS).unwrap(), "Прочитай терминал · 0 из 3");
    snow.bag.slots[0] = Stack::new(Item::LIGHT_BUD, 1);
    assert_eq!(asks(&snow, KNOCK).unwrap(), "Посади росток света");
    snow.echo.song = song(6);
    assert_eq!(asks(&snow, KNOCK).unwrap(), "");
    assert!(snow.echo.song.plant(SCALE[2]));
    assert_eq!(asks(&snow, STARS).unwrap(), "Вернись в Мурград");
}
