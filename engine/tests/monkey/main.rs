//! Обезьянка: котики жмут всё подряд и шлют дела из всех окон, верные и кривые. Рядом тот же мир ведёт гость:
//! вошёл по снимку и дальше считает сам, как в сетевой игре (ADR-041). Мир то и дело уходит в файл и
//! открывается снова, друзья выходят и возвращаются, скачут дни и ночи, котолёт летит из края в край.
//!
//! Ошибка — паника, переполнение, расхождение миров хоть на бит или вещь, взявшаяся из ниоткуда. Упало —
//! в конце вывода будут сид и последние дела. Повторить тот же прогон:
//! `MONKEY_SEED=17 MONKEY_STEPS=4000 cargo test --test monkey -- --nocapture`.
//! Долгий: `MONKEY_RUNS=50 MONKEY_STEPS=20000 cargo test --release --test monkey`.
mod yard;

use mur_glitch_core::{
    afar::Name,
    body::{cell_of, center},
    campaign::{Cargo, Chapter},
    catalog::{Catalog, Item, Machine, Place},
    chat,
    clockwork::Cmd,
    cradle::cube,
    craft::Line,
    daily::Date,
    echo::song::{Promise, Shape, Song, SCALE},
    fair::Lane,
    godot::Variant,
    hero::Keys,
    inventory::{Inventory, Stack},
    math::Vec2,
    scheme::{Draft, Scheme, PAGES},
    skills::{Perk, Skill, Skills},
    state::State,
    terrain::{Biome, Lands},
    world::{
        save::{decode, encode},
        work::Deal,
        Card, Command, ConsoleOp, Crossing, FairAct, FairRule, Foresight, GameWorld, Guest, Host,
        Input, KnockStage, Memo, NeuronOp, Outcome, Pending, Player, Port, Purse, Record,
        RequestOp, ScreenOp, Sight, Slot, Sower, StarPhase, Stop, Turn, WorldFile, STEP,
    },
    worldgen::Cell,
    yard::bell_center as yard_bell,
};
use std::collections::BTreeMap;
use yard::{furnish, is_replay, seeds, setting, Dice, Tale, RELICS};

/// Номера профилей друзей.
const FRIENDS: [i64; 4] = [77, 78, 79, 80];
/// Миры из файла, где живёт сосед.
const NAMED: [&str; 5] = [
    include_str!("../../../worlds/murgrad.json"),
    include_str!("../../../worlds/kosmosklon.json"),
    include_str!("../../../worlds/rubber_forest.json"),
    include_str!("../../../worlds/clockwork_yard.json"),
    include_str!("../../../worlds/keeper_glade.json"),
];

/// В мире из файла уже что-то было: прошлые дни лежат в хронике, а кое-кто из гостей слышал рассказ соседа и знает имя мира.
fn remember_days(mut host: GameWorld, dice: &mut Dice) -> GameWorld {
    let kinds = [
        "gift", "kitten", "in", "out", "lib", "own", "jump", "speed", "raid", "hit", "brew",
        "muro", "mine", "star", "?",
    ];
    let names = [
        "",
        "Барсик",
        "Кира",
        "{thing}",
        "Ёлка с огнями",
        "Футбольное поле",
    ];
    for day in 1..host.clock.day {
        for _ in 0..dice.roll(4) {
            let event = [dice.pick(&kinds), dice.pick(&names), dice.pick(&names)];
            host.chronicle.note(day, event, dice.between(0, 90).into());
        }
        if dice.once_in(2) {
            host.chronicle.meet(day, dice.pick(&names));
        }
    }
    let cats = FRIENDS.into_iter().chain([host.uid_of(0)]);
    let known = cats.map(|uid| Variant::from_iter([uid, i64::from(dice.roll(4))]));
    let known: Variant = known.collect();
    let mut data = host.save();
    data.get_mut("game").unwrap().set("named", known);
    let player = player(dice);
    GameWorld::open(decode(&encode(&data)).unwrap(), player).expect("мир открылся")
}

// ------------------------------------------------------------------ КНОПКИ

/// Котик держит одно и то же несколько шагов: иначе ему не дойти и не выкопать.
#[derive(Clone, Copy, Default)]
struct Whim {
    input: Input,
    /// Прицел от котика или прямо на постройку.
    aim: (f64, f64),
    goal: Option<Cell>,
    left: u32,
}

impl Whim {
    fn new(dice: &mut Dice, world: &GameWorld, at: Vec2) -> Self {
        let near = near(world, at, 5);
        let aims = !near.is_empty() && dice.once_in(2);
        let goal = aims.then(|| dice.pick(&near));
        // Прицел доезжает целым числом четвертей точки, и число может быть любым.
        let far = f64::from(i32::MAX) / 4.0;
        let aim = match dice.roll(40) {
            0 => (far, -far),
            1 => (-far, far),
            2..=9 => (0.0, 0.0),
            _ => (
                f64::from(dice.between(-70, 70)),
                f64::from(dice.between(-60, 60)),
            ),
        };
        let left = 2 + dice.roll(70);
        let mut on = |times| dice.once_in(times);
        let mut input = Input {
            keys: Keys {
                left: on(3),
                right: on(3),
                up: on(6),
                down: on(8),
                jump: on(3),
                sprint: on(4),
            },
            take: on(12),
            touch: on(4),
            pulse: on(15),
            rocket: on(25),
            busy: on(20),
            ..Input::default()
        };
        (input.hands.dig, input.hands.place) = (on(3), on(3));
        Self {
            input,
            aim,
            goal,
            left,
        }
    }

    /// Что он держит на этом шаге.
    fn hold(&mut self, dice: &mut Dice, world: &GameWorld, at: Vec2) -> Input {
        if self.left == 0 {
            *self = Self::new(dice, world, at);
        }
        self.left -= 1;
        // E, X и Q срабатывают, когда их нажимают, а не когда держат.
        let pressed = self.left.is_multiple_of(4);
        let mut input = self.input;
        (input.touch, input.take) = (input.touch && pressed, input.take && pressed);
        input.pulse &= pressed;
        input.hands.at = match self.goal {
            Some(Cell { x, y }) => center((x, y)),
            None => at.offset(self.aim.0, self.aim.1),
        };
        input
    }
}

// ------------------------------------------------------------------ ДЕЛА ИЗ ОКОН

/// Постройки не дальше стольких клеток отсюда.
fn near(world: &GameWorld, at: Vec2, far: i32) -> Vec<Cell> {
    let (x, y) = cell_of(at);
    let cells = world.buildings.iter().map(|building| building.cell);
    let near = |cell: &Cell| (cell.x - x).abs().max((cell.y - y).abs()) <= far;
    cells.filter(near).collect()
}

/// Клетка: чаще всего постройка рядом с котиком, а бывает и край света.
fn cell(dice: &mut Dice, world: &GameWorld, who: usize) -> Cell {
    let at = world.cat(who).position;
    let (x, y) = cell_of(at);
    match dice.roll(14) {
        0 => {
            let edges = [i32::MIN, i32::MAX, -1, 0];
            Cell {
                x: dice.pick(&edges),
                y: dice.pick(&edges),
            }
        }
        1 | 2 => Cell {
            x: x + dice.between(-5, 5),
            y: y + dice.between(-5, 5),
        },
        _ => {
            let near = near(world, at, 7);
            if near.is_empty() {
                Cell { x, y }
            } else {
                dice.pick(&near)
            }
        }
    }
}

/// Постройка, в чьём окне есть такая кнопка. Далека ли она, окно решает само.
fn site(dice: &mut Dice, world: &GameWorld, who: usize, kinds: &[Machine]) -> Cell {
    let all = world.buildings.iter();
    let all = all.filter(|building| kinds.contains(&building.kind));
    let all: Vec<_> = all.map(|building| building.cell).collect();
    if all.is_empty() || dice.once_in(8) {
        cell(dice, world, who)
    } else {
        dice.pick(&all)
    }
}

fn slot(dice: &mut Dice) -> Slot {
    if dice.once_in(2) {
        Slot::Bag(dice.number(Inventory::SIZE))
    } else {
        Slot::Chest(dice.number(24))
    }
}

/// Команда заводному котику.
fn cmd(dice: &mut Dice) -> Cmd {
    let repeat = Cmd::Repeat(dice.roll(12) as u8);
    let all = [
        Cmd::Step,
        Cmd::Turn,
        Cmd::Wait,
        Cmd::Up,
        Cmd::Down,
        Cmd::Take,
        Cmd::Put,
        repeat,
        Cmd::While,
        Cmd::If,
        Cmd::Else,
        Cmd::End,
        Cmd::Paint,
        Cmd::Place,
        Cmd::Dig,
        Cmd::Kick,
        Cmd::Delve,
    ];
    dice.pick(&all)
}

fn console(dice: &mut Dice) -> ConsoleOp {
    let most = dice.pick(&[17, 30, 256]);
    let mut card = || [(); 16].map(|()| dice.roll(most) as u8);
    let card = card();
    match dice.roll(16) {
        0..=5 => ConsoleOp::Add(dice.number(16), cmd(dice)),
        6 => ConsoleOp::Erase(dice.number(16)),
        7 => ConsoleOp::Clear,
        8 => ConsoleOp::Repeat(dice.number(16), dice.roll(256) as u8),
        9 => ConsoleOp::Load(card),
        10 | 11 => ConsoleOp::Run,
        12 => ConsoleOp::Stop,
        13 => dice.pick(&[ConsoleOp::Home, ConsoleOp::Slow(true)]),
        14 => ConsoleOp::Want(dice.item()),
        _ => ConsoleOp::Share(card),
    }
}

fn screen(dice: &mut Dice) -> ScreenOp {
    let on = dice.once_in(2);
    match dice.roll(7) {
        0 => ScreenOp::Character(dice.number(90)),
        1 => ScreenOp::Color {
            color: dice.roll(9) as u8,
            all: on,
        },
        2 => ScreenOp::Dot {
            dot: dice.number(63),
            on,
        },
        3 => ScreenOp::Clear(on),
        4 => ScreenOp::Alphabet(dice.roll(4) as u8),
        5 => ScreenOp::Cursor,
        _ => ScreenOp::Row(dice.number(8), dice.roll(256) as u8),
    }
}

fn neuron(dice: &mut Dice) -> NeuronOp {
    let step = dice.pick(&[-1, 1, 1, -1, i32::MIN, i32::MAX]);
    match dice.roll(5) {
        0 | 1 => NeuronOp::Weight(dice.number(4), step),
        2 => NeuronOp::Threshold(step),
        3 => NeuronOp::Teach(dice.once_in(2)),
        _ => NeuronOp::Reset,
    }
}

fn deal(dice: &mut Dice) -> Deal {
    // Первые два номера у Снежка и Ириски, дальше дворы игроков.
    let id = dice.roll(8);
    let act = match dice.roll(8) {
        0 => FairAct::Join,
        1 => FairAct::Focus(dice.pick(&Lane::ALL)),
        2 | 3 => FairAct::Invite(id),
        4 | 5 => FairAct::Accept(id),
        6 => FairAct::Peace(id),
        _ => FairAct::Trade,
    };
    match dice.roll(6) {
        0 => Deal::Feast,
        1 => Deal::Lesson {
            name: dice.roll(40) as u8,
            stars: dice.roll(6) as u8,
        },
        _ => Deal::Fair(act),
    }
}

fn words(dice: &mut Dice) -> chat::Words {
    if dice.once_in(2) {
        return chat::Words::Phrase(dice.roll(20) as u8);
    }
    let long = "ЁА".repeat(50);
    let said = [
        "",
        "Мяу!",
        "идём  копать",
        "\u{202e}\u{0}\n🐈 ёжик",
        "звони 8 999 123 45 67",
        "http://example.com/kot",
        long.as_str(),
    ];
    chat::Words::Text(chat::Line::new(dice.pick(&said)))
}

/// Дело из окна.
fn command(dice: &mut Dice, world: &GameWorld, who: usize) -> Command {
    let cell = cell(dice, world, who);
    let item = dice.item();
    let on = dice.once_in(2);
    // Станции есть только в главе кампании.
    match dice.roll(if world.is_story() { 67 } else { 59 }) {
        0..=3 => Command::Select(dice.number(10)),
        4 => Command::Grab(item),
        5..=8 => Command::OpenBag((!dice.once_in(4)).then_some(cell)),
        9 => Command::CloseBag,
        10..=15 => Command::Click {
            slot: slot(dice),
            second: on,
        },
        16..=18 => Command::Quick(slot(dice)),
        19 => Command::EmptyChest,
        20 => Command::FillChest,
        21 => Command::SwitchLock,
        22 => Command::MarkBase,
        23 => Command::SortBag,
        24 => Command::ThrowHand(dice.number(100) as u32),
        25 => Command::ThrowFrom(slot(dice), dice.number(100) as u32),
        26..=28 => Command::Craft(Line::Recipe(dice.number(250))),
        29 => Command::Craft(Line::Free(item)),
        30 => Command::SetCourse(dice.pick(&Biome::ALL).into()),
        31 => Command::StoreCargo { sent: on },
        32 => Command::BuyCargo(item),
        33 => Command::BuildRocket,
        34 => Command::ChooseOrder {
            chest: site(dice, world, who, &[Machine::OrderBox]),
            row: dice.number(4),
            item,
        },
        35 => Command::StepOrder {
            chest: site(dice, world, who, &[Machine::OrderBox]),
            row: dice.number(4),
            more: on,
        },
        36 => Command::ChooseSample {
            place: site(dice, world, who, &[Machine::Cart, Machine::Bench]),
            item,
        },
        37 => Command::Greet(cell),
        38 => Command::Learn(dice.pick(&Skill::ALL)),
        39 => Command::TakeGift(dice.pick(&Perk::ALL)),
        40..=43 => Command::Trade(deal(dice)),
        44 => Command::HearFair { read: on },
        45 => Command::Wish,
        46 => Command::RollCall,
        47 => Command::Say(words(dice)),
        48 => Command::Fly(on),
        49 | 50 => Command::Neuron {
            cell: site(dice, world, who, &[Machine::Neuron]),
            op: neuron(dice),
        },
        51 => Command::Screen {
            cell: site(dice, world, who, &[Machine::Screen]),
            op: screen(dice),
        },
        52 => Command::Request {
            cell: site(dice, world, who, &[Machine::RequestBox]),
            op: if on {
                RequestOp::Ask(dice.number(8))
            } else {
                RequestOp::Keep {
                    cargo: dice.number(8),
                    up: dice.once_in(2),
                }
            },
        },
        53..=56 => Command::Console {
            cell: site(dice, world, who, &[Machine::Clockwork]),
            op: console(dice),
        },
        57 => {
            let page = dice.number(PAGES.len());
            Command::StartGhost(if on {
                Draft::Page(page)
            } else {
                Draft::Own(scheme(dice))
            })
        }
        58 if on => Command::ShareScheme(scheme(dice)),
        58 => Command::DropGhost,
        59..=66 => operate(dice, world),
        _ => unreachable!(),
    }
}

/// Команду по сети пришлёт кто угодно: какой её прочтут из случайных байт, такой и сделают.
fn noise(dice: &mut Dice) -> Command {
    loop {
        let bytes: Vec<u8> = (0..64).map(|_| dice.roll(256) as u8).collect();
        let bytes = [&[dice.roll(64) as u8], &bytes[..]].concat();
        if let Some(command) = Command::read(&mut &bytes[..]) {
            return command;
        }
    }
}

/// Схема из рук игрока: страница тетради, целая или порченая.
fn scheme(dice: &mut Dice) -> Scheme {
    let mut scheme = PAGES[dice.roll(PAGES.len() as u32) as usize].scheme();
    if dice.once_in(2) {
        scheme.title = dice.pick(&["Моя схема 2", "", "Лучший двор"]).into();
        scheme.by = "Мура".into();
        return scheme;
    }
    for part in &mut scheme.parts {
        if dice.once_in(3) {
            (part.x, part.y) = (dice.between(-3, 30), dice.between(-3, 30));
        }
        if dice.once_in(3) {
            (part.dir, part.mode) = (dice.next() as i64, dice.next() as i64);
        }
        if dice.once_in(4) {
            part.item = dice.item();
        }
        if dice.once_in(20) {
            (part.x, part.y) = (i32::MAX, i32::MIN);
        }
    }
    if dice.once_in(6) {
        scheme.parts = vec![scheme.parts; 40].concat();
        scheme.steps.push("ш".repeat(3000));
    }
    scheme
}

/// Кнопка прибора на станции главы, а порой — прибора, который уже тронул друг.
fn operate(dice: &mut Dice, world: &GameWorld) -> Command {
    let mission = world.mission.as_ref().expect("станции есть только в главе");
    let all = mission.chapter.book().spots.iter().map(|spot| spot.station);
    let open: Vec<_> = all
        .clone()
        .filter(|&station| mission.is_open(station))
        .collect();
    let station = if open.is_empty() || dice.once_in(8) {
        dice.pick(&all.collect::<Vec<_>>())
    } else {
        dice.pick(&open)
    };
    let stop = match dice.roll(9) {
        0 => Stop::Sled,
        1 => Stop::Crate,
        _ => Stop::Station(station),
    };
    let is_late = dice.once_in(15);
    Command::Operate {
        stop,
        button: dice.number(6),
        version: mission.version(stop) + u32::from(is_late),
        stage: mission.stage,
    }
}

// ------------------------------------------------------------------ ДВА МИРА

fn as_cat<T>(world: &mut GameWorld, who: usize, act: impl FnOnce(&mut GameWorld) -> T) -> T {
    world.pass_turn(who);
    let done = act(world);
    world.share_turn();
    done
}

fn guest(dice: &mut Dice, uid: i64) -> Guest {
    let nick = ["Пушок", "Мура", "Рыжик", "Дымка"][(uid - FRIENDS[0]) as usize];
    Guest {
        uid,
        player: player(dice),
        purse: Purse {
            fish: Some(i64::from(dice.roll(300))),
            ..Purse::default()
        },
        book: Lands(dice.roll(256) as u8),
        album: Lands(dice.roll(256) as u8),
        laurels: Default::default(),
        sower: Sower {
            nick: nick.into(),
            coat: dice.roll(8) as u8,
            ..Sower::default()
        },
        look: dice.once_in(2).then_some(dice.roll(500) as u16),
        sewn: Default::default(),
        // Каждый второй приносит слово: над двором оно загорится вечером.
        word: Name::numbered(i64::from(dice.roll(2 * Name::COUNT as u32))),
        greets: Default::default(),
    }
}

fn player(dice: &mut Dice) -> Player {
    Player {
        hotbar: dice.pick(&Inventory::HOTBARS),
        skills: Skills(i64::from(dice.roll(1 << 16))),
        auto_step: dice.once_in(2),
    }
}

/// Где лежит стопка.
#[derive(Clone, Copy, Debug)]
#[allow(dead_code)] // Поля читает только тот, кто смотрит на упавший прогон.
enum Spot {
    Bag(usize),
    Cursor(usize),
    Ground(Vec2),
    Sack(Vec2),
    Chest(Machine, Cell),
    /// В рюкзаке того, кто вышел.
    Away(Option<i64>),
}

/// Все вещи мира: рюкзаки, лапы, сундуки, земля, мешки и те, кто вышел.
fn things(world: &mut GameWorld) -> Vec<(Spot, Stack)> {
    let mut things = Vec::new();
    let mut look = |spot: Spot, stacks: &[Stack]| {
        let stacks = stacks.iter().filter(|stack| !stack.is_empty());
        things.extend(stacks.map(|&stack| (spot, stack)));
    };
    for who in 0..world.players() {
        as_cat(world, who, |world| {
            look(Spot::Bag(who), &world.bag.slots);
            look(Spot::Cursor(who), &[world.hand]);
        });
    }
    for drop in &world.drops.list {
        look(Spot::Ground(drop.position), &[drop.stack]);
    }
    for ball in &world.balls.list {
        look(Spot::Ground(ball.position), &[Stack::new(ball.item(), 1)]);
    }
    for loot in &world.loot {
        // У мешка вещь снаружи — только картинка.
        let lone = [loot.drop.stack];
        let is_lone = loot.bag.is_empty();
        look(
            Spot::Sack(loot.drop.position),
            if is_lone { &lone } else { &loot.bag },
        );
    }
    for building in &world.buildings {
        if let Some(chest) = &building.chest {
            look(Spot::Chest(building.kind, building.cell), &chest.slots);
        }
    }
    let waiting = world.rest.get("players").and_then(Variant::as_dictionary);
    for (uid, entry) in waiting.map_or(&[][..], |players| &players.0) {
        let slots = entry
            .get("state")
            .map_or(&[][..], |state| state.list("inv"));
        let stacks: Vec<_> = slots.iter().filter_map(stack).collect();
        look(Spot::Away(uid.as_int()), &stacks);
    }
    things
}

/// Сколько редкостей лежит в таких местах.
fn relics(world: &mut GameWorld, place: impl Fn(Spot) -> bool) -> [u32; RELICS.len()] {
    let mut things = things(world);
    things.retain(|&(spot, _)| place(spot));
    RELICS.map(|item| {
        let same = things.iter().filter(|(_, stack)| stack.item == item);
        same.map(|(_, stack)| stack.count).sum()
    })
}

/// Строка для игрока: ничего не забыли подставить и не склеили криво.
fn check_words(words: &str) {
    let odd = [
        "{", "}", "%s", "%d", "  ", "«»", "()", " .", " ,", "NaN", "None", "Some(",
    ];
    let odd = odd.into_iter().find(|&odd| words.contains(odd));
    let is_trimmed = words == words.trim() && !words.is_empty();
    assert!(odd.is_none() && is_trimmed, "кривая строка: {words:?}");
}

/// Сколько в мире каждой вещи.
fn stock(world: &mut GameWorld) -> BTreeMap<Item, u32> {
    let mut stock = BTreeMap::new();
    for (_, stack) in things(world) {
        *stock.entry(stack.item).or_default() += stack.count;
    }
    stock
}

/// Ячейка из файла мира.
fn stack(saved: &Variant) -> Option<Stack> {
    let [item, count, ..] = saved.as_array()? else {
        return None;
    };
    let item = Item(item.as_int()?.try_into().ok()?);
    Some(Stack::new(item, count.as_int()?.try_into().ok()?))
}

/// Два мира, которые обязаны совпадать: хозяина и гостя.
struct Monkey {
    dice: Dice,
    host: GameWorld,
    guest: GameWorld,
    /// Что держит каждый, по местам, и сколько шагов подряд он лежит погибший.
    whims: [Whim; 1 + FRIENDS.len()],
    fallen: [u32; 1 + FRIENDS.len()],
    /// Сколько каких редкостей дала обезьянка и сколько их было в мире в прошлый раз.
    given: [u32; RELICS.len()],
    counts: [u32; RELICS.len()],
    /// «Запись прогона» хозяина и карточка, которую он видел последней.
    record: Record,
    card: Option<Card>,
    /// Черновик, в котором каждый видит своего котика впереди мира.
    foresight: Foresight,
    unix: i64,
    tale: Tale,
}

impl Monkey {
    fn new(seed: u64) -> Self {
        let mut dice = Dice(seed);
        let biome = Biome::ALL[seed as usize % Biome::ALL.len()];
        let (land, player) = (i64::from(dice.roll(1 << 30)), player(&mut dice));
        let (mut host, place) = match dice.roll(10) {
            0 => {
                let world = GameWorld::new_workshop(land, biome, player, 1);
                (world, "мастерская".to_string())
            }
            1 | 2 => {
                let chapters: Vec<Chapter> = Chapter::every().collect();
                let chapter = dice.pick(&chapters);
                let cargo = dice.pick(&[Cargo::Bridge, Cargo::Light]);
                let again = dice.once_in(3);
                if chapter.letter().is_some() {
                    let world = GameWorld::begin_letter(chapter, land, player);
                    (world, format!("письмо {chapter:?}"))
                } else {
                    let world = GameWorld::begin_chapter(chapter, player, cargo, again);
                    (world, format!("глава {chapter:?}"))
                }
            }
            // Мир дня: у каждого своё задание, и оно зовёт котёнка на крышу, а теней — к котику.
            3 | 4 => {
                let date = Date::of_clock((20_802 + i64::from(dice.roll(400))) * 86_400);
                let mut world = GameWorld::of_day(date, player);
                world.give_kit();
                (world, date.title())
            }
            _ => {
                let mut world = GameWorld::new(land, biome, player);
                world.give_kit();
                let rules = [FairRule::Fair, FairRule::Open, FairRule::Off];
                world.set_fair_rule(rules[dice.roll(4) as usize % 3]);
                world.purse.fish = Some(i64::from(dice.roll(500)));
                (world, "игра".to_string())
            }
        };
        host.sower.nick = "Барсик".into();
        // Глава сама ставит свои станции и часы.
        if !host.is_story() {
            if !dice.once_in(4) {
                furnish(&mut host, &mut dice);
            }
            host.clock.day = 1 + i64::from(dice.roll(12));
            host.clock.time = f64::from(dice.roll(100)) / 100.0;
        }
        let head = format!("MONKEY_SEED={seed}, {place}, {biome:?}, сид мира {land}");
        Self::begin(host, dice, head)
    }

    /// Новый мир котёнка: всё в нём названо, а на дачу собираются друзья со звёзд.
    fn in_new_world(seed: u64) -> Self {
        let mut dice = Dice(seed);
        let (land, player) = (i64::from(dice.roll(1 << 30)), player(&mut dice));
        let mut world = GameWorld::new(land, Biome::Meadow, player);
        world.give_kit();
        world.sower.nick = "Барсик".into();
        world.knock.stage = KnockStage::Done;
        world.echo.song = whole_song();
        let mut data = world.save();
        let names = (0..dice.between(1, 8)).map(|i| i64::from(i) * 41 % Name::COUNT);
        let mut afar = Variant::Nil;
        afar.set("friends", names.map(Variant::Int).collect::<Variant>());
        data.get_mut("game").unwrap().set("afar", afar);
        let mut host = GameWorld::open(decode(&encode(&data)).unwrap(), player).unwrap();
        host.set_course(Port::Cradle);
        host.voyage.flight = Some(2.9);
        for _ in 0..1000 {
            host.play(Input::default());
        }
        assert!(host.is_cradle(), "котолёт сел");
        // Иногда рисунок ждёт имени и дальше.
        let (is_named, is_evening) = (!dice.once_in(5), dice.once_in(2));
        if is_named || is_evening {
            name_drawing(&mut host);
        }
        if is_evening {
            bring_evening(&mut host);
        }
        let hour = if is_evening { "вечер" } else { "утро" };
        let head = format!("MONKEY_SEED={seed}, новый мир, {hour}, сид дома {land}");
        Self::begin(host, dice, head)
    }

    /// Дом после первого вечера в новом мире: темнеет, и на стук отзывается котёнок, а звезда где-то ждёт своего.
    fn after_the_evening(seed: u64) -> Self {
        let mut dice = Dice(seed);
        let (land, player) = (i64::from(dice.roll(1 << 30)), player(&mut dice));
        let mut host = GameWorld::new(land, Biome::Meadow, player);
        host.give_kit();
        host.sower.nick = "Барсик".into();
        host.knock.stage = KnockStage::Done;
        host.echo.song = whole_song();
        let song = &mut host.echo.song;
        (song.visited, song.homes) = (true, 1 + dice.roll(3) as u8);
        song.promise = dice.pick(&[Promise::Given, Promise::Kept]);
        let phases = [
            StarPhase::Quiet,
            StarPhase::Calls,
            StarPhase::Hears,
            StarPhase::Named,
        ];
        // Названная звезда всегда с именем, поэтому знакомство приходит из файла.
        let mut afar = Variant::Nil;
        afar.set("phase", dice.pick(&phases) as i64);
        afar.set("name", i64::from(dice.roll(Name::COUNT as u32)));
        let mut data = host.save();
        data.get_mut("game").unwrap().set("afar", afar);
        let mut host = GameWorld::open(decode(&encode(&data)).unwrap(), player).unwrap();
        // От вечера к вечеру не дожить: прогон короткий, поэтому он весь ночной.
        (host.clock.day, host.clock.time) = (2, 0.63 + f64::from(dice.roll(20)) / 100.0);
        if !dice.once_in(4) {
            let bell = yard_bell(host.land.camp);
            host.hero
                .teleport(bell.offset(f64::from(dice.between(-30, 30)), -4.0));
        }
        let head = format!("MONKEY_SEED={seed}, вечер дома, сид мира {land}");
        Self::begin(host, dice, head)
    }

    /// Мир сервера, где живёт сосед: гости толпятся у таблички, слушают, как он отозвался, и стучат вечером по светлой земле.
    fn in_named_world(seed: u64) -> Self {
        let mut dice = Dice(seed);
        let (land, player) = (i64::from(dice.roll(1 << 30)), player(&mut dice));
        let file = WorldFile::read(dice.pick(&NAMED)).expect("файл мира читается");
        let mut host = file.found(land, player);
        host.give_kit();
        host.sower.nick = "Барсик".into();
        host.clock.day = 1 + i64::from(dice.roll(12));
        host.clock.time = dice.pick(&[0.1, 0.3, 0.5, 0.549, 0.56, 0.62, 0.7]);
        if !dice.once_in(4) {
            let mut cells = host.buildings.iter().map(|building| building.cell);
            let post = cells.find(|&cell| host.is_keeper_post(cell));
            let Cell { x, y } = post.expect("табличка на месте");
            let at = center((x + dice.between(-6, 6), y)).offset(0., -4.);
            host.hero.teleport(at);
        }
        let mut host = remember_days(host, &mut dice);
        host.hero.quiet = dice.roll(3) as u8;
        let title = host.host_title().unwrap_or_default();
        let head = format!("MONKEY_SEED={seed}, «{title}», сид мира {land}");
        Self::begin(host, dice, head)
    }

    fn begin(mut host: GameWorld, dice: Dice, head: String) -> Self {
        let guest = GameWorld::from_snapshot(&host.snapshot()).expect("снимок нового мира");
        Self {
            dice,
            record: Record::new(&mut host),
            card: None,
            foresight: Foresight::default(),
            host,
            guest,
            whims: Default::default(),
            fallen: Default::default(),
            given: Default::default(),
            counts: Default::default(),
            unix: 1_700_000_000,
            tale: Tale::new(head),
        }
    }

    /// Миры сверяют раз в `often` шагов.
    fn live(&mut self, steps: u32, often: u32) {
        for step in 1..=steps {
            self.tale.step = step;
            if self.dice.once_in(150) {
                self.meddle();
            }
            if self.dice.once_in(1100) {
                self.reopen();
            }
            if self.dice.once_in(900) {
                self.stand_up();
            }
            self.step();
            if step.is_multiple_of(often) || step == steps {
                self.compare();
            }
            if self.dice.once_in(6) {
                self.look();
            }
        }
        let summary = self.record.summary(&self.host);
        let lines = summary.lines().filter(|line| !line.is_empty());
        lines.for_each(check_words);
    }

    /// Один и тот же ход в обоих мирах.
    fn step(&mut self) {
        self.unix += i64::from(self.tale.step.is_multiple_of(60));
        let mut turn = Turn {
            unix: self.unix,
            ..Turn::default()
        };
        if self.dice.once_in(600) {
            let uid = self.dice.pick(&FRIENDS);
            turn.crossings.push(if self.host.seat_of(uid).is_some() {
                Crossing::Part(uid)
            } else {
                Crossing::Join(guest(&mut self.dice, uid).into())
            });
            self.tale.note(format!("{:?}", turn.crossings));
        }
        let players = self.host.players();
        for (who, whim) in self.whims.iter_mut().enumerate() {
            let at = self.host.cat(who.min(players - 1)).position;
            turn.inputs.push(whim.hold(&mut self.dice, &self.host, at));
        }
        while self.dice.once_in(8) {
            let who = self.dice.roll(players as u32) as usize;
            let command = match self.dice.roll(60) {
                0 => noise(&mut self.dice),
                _ => command(&mut self.dice, &self.host, who),
            };
            let mut bytes = Vec::new();
            command.write(&mut bytes);
            let read = Command::read(&mut &bytes[..]);
            assert_eq!(read.as_ref(), Some(&command), "дело не доехало");
            self.tale.note(format!("место {who}: {command:?}"));
            turn.deeds.push((who, command));
        }
        let flies = self.host.voyage.flight.is_some();
        let packed = flies.then(|| relics(&mut self.host, |spot| matches!(spot, Spot::Bag(_))));
        let land = self.host.land.biome;
        let purses = self.purses();
        let said = self.host.take_turn(&turn);
        let heard = self.guest.take_turn(&turn);
        assert_eq!(said, heard, "дела кончились по-разному");
        // Этот же шаг мог унести вещь из рюкзака: под курсор, на землю, в сундук или в стену.
        let is_idle = |input: &Input| !input.hands.place && !input.touch;
        let is_quiet =
            turn.crossings.is_empty() && turn.deeds.is_empty() && turn.inputs.iter().all(is_idle);
        if self.host.land.biome != land && is_quiet {
            // Стопка из-под курсора ложится в рюкзак, а в полном рюкзаке ей не место.
            let packed = packed.expect("край меняется только в полёте");
            let landed = relics(&mut self.host, |spot| matches!(spot, Spot::Bag(_)));
            let is_whole = landed
                .iter()
                .zip(packed)
                .all(|(&landed, packed)| landed >= packed);
            assert!(
                is_whole,
                "в рюкзаках летело {packed:?}, а долетело {landed:?}"
            );
        }
        self.listen(&said);
        self.record(&purses);
    }

    /// У кого из друзей сколько рыбок. С этой минуты каждой рыбке ведут счёт.
    fn purses(&mut self) -> Vec<(i64, Option<i64>)> {
        let friends = 1..self.host.players();
        let purse = |world: &mut GameWorld| {
            world.take_memos();
            (world.uid, world.purse.fish)
        };
        friends
            .map(|who| as_cat(&mut self.host, who, purse))
            .collect()
    }

    /// Запись прогона ведёт только хозяин: оставит она в мире след — миры разойдутся. А у друзей рыбка не
    /// берётся из ниоткуда и не пропадает: за что она пришла и ушла, кошелёк помнит всегда.
    fn record(&mut self, purses: &[(i64, Option<i64>)]) {
        for who in 1..self.host.players() {
            as_cat(&mut self.host, who, |world| {
                let memos = world.take_memos();
                let paid = memos.iter().filter_map(|memo| match memo {
                    Memo::Fish(_, count) => Some(i64::from(*count)),
                    _ => None,
                });
                let before = purses.iter().find(|(uid, _)| *uid == world.uid);
                if let Some((_, Some(before))) = before {
                    let after = before + paid.sum::<i64>();
                    assert_eq!(
                        world.purse.fish,
                        Some(after),
                        "рыбки без причины: {memos:?}"
                    );
                }
            });
        }
        // За шаг мира запись делает двадцать: иначе до минуты и до простоя короткому прогону не дожить.
        for step in (0..20).map(|step| self.tale.step * 20 + step) {
            let sight = Sight {
                card: self.card.as_ref(),
                window: (step / 800 % 2 == 1).then_some("рюкзак"),
                still: f64::from(step % 1800) * STEP,
            };
            self.record.step(&mut self.host, &sight);
        }
        self.record
            .take_lines()
            .iter()
            .for_each(|line| check_words(line));
    }

    /// Что игра сказала и не застрял ли кто.
    fn listen(&mut self, done: &[(usize, Command, Outcome)]) {
        for (_, _, outcome) in done {
            match outcome {
                Outcome::Words(words) if !words.is_empty() => check_words(words),
                Outcome::Trade(Some(Ok(words) | Err(words))) if !words.is_empty() => {
                    check_words(words);
                }
                Outcome::Told(lines) => lines.iter().for_each(|line| check_words(line)),
                _ => {}
            }
        }
        for who in 0..self.host.players() {
            as_cat(&mut self.host, who, |world| {
                world.said.iter().for_each(|line| check_words(line));
            });
            let is_dead = self.host.cat(who).is_dead();
            self.fallen[who] = if is_dead { self.fallen[who] + 1 } else { 0 };
            // Когда все на лапах, котик просыпается через считаные секунды.
            assert!(
                self.fallen[who] < 60 * 60,
                "место {who}: котик не просыпается"
            );
        }
    }

    /// Каждый видит мир со своего места. Карточка «Сейчас», доска хозяйства и свой котик впереди мира к
    /// следующему шагу следов в нём не оставляют.
    fn look(&mut self) {
        let touch = self.dice.once_in(2);
        for (who, world) in [(0, &mut self.host), (1, &mut self.guest)] {
            if who < world.players() {
                let input = self.whims[who].input;
                as_cat(world, who, |world| {
                    // Помощь световой мастерской — память экрана: включают и сворачивают её когда угодно.
                    if self.dice.once_in(40) {
                        world.show_help(self.dice.once_in(2));
                    }
                    if let Some(words) = world.note_guide(touch) {
                        check_words(words);
                    }
                    let card = world.now(touch);
                    // В новом мире котик сам решает, что строить, а под сказку и песню дела ждут.
                    let is_quiet = world.is_workshop()
                        || world.is_cradle()
                        || world.watches_show()
                        || world.song_at().is_some();
                    assert!(card.is_some() || is_quiet, "карточка «Сейчас»");
                    assert!(card.is_none() || !world.is_workshop());
                    if let Some(card) = &card {
                        check_words(&card.text);
                        let more = [&card.title, &card.detail];
                        more.into_iter()
                            .filter(|words| !words.is_empty())
                            .for_each(|words| {
                                check_words(words);
                            });
                    }
                    if who == 0 {
                        self.card = card;
                    }
                    world.note_calls(STEP * 6.0, touch);
                    let pending = Pending {
                        input,
                        ..Pending::default()
                    };
                    let steps = 1 + self.whims[who].left as usize % 12;
                    self.foresight
                        .show(world, std::iter::repeat_n(&pending, steps));
                    self.foresight.recall(world);
                });
            }
        }
    }

    fn compare(&mut self) {
        if self.host.digest() != self.guest.digest() {
            let why = explain(&self.host, &self.guest);
            panic!("миры хозяина и гостя разошлись\n{why}");
        }
        inspect(&mut self.host);
        if self.host.is_workshop() || self.host.is_cradle() {
            return; // Там любую вещь берут даром, а тут поставленное не кончается.
        }
        let things = things(&mut self.host);
        for (i, item) in RELICS.into_iter().enumerate() {
            let same = things.iter().filter(|(_, stack)| stack.item == item);
            let places: Vec<_> = same.map(|(spot, stack)| (spot, stack.count)).collect();
            let count = places.iter().map(|&(_, count)| count).sum();
            let last = core::mem::replace(&mut self.counts[i], count);
            if last != count {
                self.tale
                    .note(format!("{item:?}: было {last}, стало {count}: {places:?}"));
            }
            let given = self.given[i];
            assert!(count <= given, "{item:?}: дали {given}, а в мире {count}");
        }
    }

    /// Вмешаться в оба мира одинаково.
    fn both(&mut self, what: String, act: impl Fn(&mut GameWorld)) {
        self.tale.note(what);
        act(&mut self.host);
        act(&mut self.guest);
    }

    /// Случиться может всякое, но дождаться этого за короткий прогон нельзя.
    fn meddle(&mut self) {
        let who = self.dice.roll(self.host.players() as u32) as usize;
        let at = cell_of(self.host.cat(who).position);
        let seed = i64::from(self.dice.roll(1 << 20));
        if self.host.is_cradle() && self.dice.once_in(2) {
            return self.build_home(who);
        } else if self.host.is_cradle() && self.dice.once_in(2) {
            return self.come_to_glade(who);
        }
        match self.dice.roll(16) {
            0..=3 => {
                for _ in 0..6 {
                    let item = self.dice.item();
                    self.give(who, item);
                }
            }
            4 | 5 => {
                let relic = self.dice.pick(&RELICS);
                self.give(who, relic);
            }
            6..=9 => {
                for _ in 0..12 {
                    let place = self.host.catalog.item(self.dice.item()).place;
                    let Place::Machine(kind) = place else {
                        continue;
                    };
                    let cell = Cell {
                        x: at.0 + self.dice.between(-5, 5),
                        y: at.1 + self.dice.between(-4, 2),
                    };
                    self.both(
                        format!("место {who} ставит {kind:?} в {cell:?}"),
                        |world| {
                            as_cat(world, who, |world| _ = world.build(kind, cell));
                        },
                    );
                }
            }
            10 => {
                let time = self.dice.pick(&[0.0, 0.2, 0.4, 0.55, 0.65, 0.97, 0.995]);
                self.both(format!("время {time}"), |world| {
                    world.clock.time = time
                });
            }
            11 => {
                let days = i64::from(self.dice.roll(4));
                self.both(format!("прошло дней: {days}"), |world| {
                    world.clock.day += days
                });
            }
            12 => {
                let count = self.host.buildings.len() as u32;
                if count > 0 {
                    let cell = self.host.buildings[self.dice.roll(count) as usize].cell;
                    let to = center((cell.x, cell.y));
                    self.both(
                        format!("место {who} — к постройке {cell:?}"),
                        |world| {
                            as_cat(world, who, |world| world.hero.teleport(to));
                        },
                    );
                }
            }
            13 => {
                let guest = self.dice.roll(3);
                self.both(
                    format!("гости {guest}, случай {seed}"),
                    |world| match guest {
                        0 => world.send_squad(seed),
                        1 => world.send_flock(seed),
                        _ => drop(world.send_wild(who, Some(seed))),
                    },
                );
            }
            14 => self.both(format!("место {who} еле жив"), |world| {
                as_cat(world, who, |world| world.hero.hp = world.hero.hp.min(0.5));
            }),
            _ if self.host.is_story() => {
                // Пешком до станций далеко.
                let mission = self.host.mission.as_ref().unwrap();
                let all = mission.chapter.book().spots.iter();
                let open = all.filter(|spot| mission.is_open(spot.station));
                let open: Vec<_> = open
                    .filter_map(|spot| mission.place(spot.station))
                    .collect();
                if !open.is_empty() {
                    let to = self.dice.pick(&open);
                    self.both(
                        format!("место {who} — к станции {to:?}"),
                        |world| {
                            as_cat(world, who, |world| world.hero.teleport(to));
                        },
                    );
                }
            }
            _ => {
                let to = self.dice.pick(&Biome::ALL);
                self.both(
                    format!("полёт, выбран край {to:?}"),
                    |world| {
                        world.voyage.visited = Biome::ALL.to_vec();
                        world.set_course(to);
                        if world.voyage.flight.is_none() {
                            world.voyage.flight = Some(2.9);
                        }
                    },
                );
            }
        }
    }

    /// К цветку — позвать вечер, или к котёнку — за сказкой. Клавишу E обезьянка нажмёт сама.
    fn come_to_glade(&mut self, who: usize) {
        let host = self.dice.pick(&[Host::Flower, Host::Kitten]);
        let at = self.host.host_place(host).offset(0., -12.);
        self.both(
            format!("место {who} — на поляну: {host:?}"),
            |world| {
                as_cat(world, who, |world| world.hero.teleport(at));
            },
        );
    }

    /// Кто-то из котиков пришёл к даче и ставит стены по пунктиру: одну или все сразу.
    fn build_home(&mut self, who: usize) {
        let homes = self.host.cradle.as_ref().map_or(&[][..], |it| it.homes());
        let home = homes.iter().find(|home| !home.is_built);
        let Some(home) = home.or(homes.last()).cloned() else {
            return;
        };
        let door = home.seat();
        let mut gaps = self.host.wall_gaps(&home);
        gaps.truncate(self.dice.pick(&[1, 3, 100]));
        let tile = self.dice.pick(&[1_u8, 19, 54, 36, 50]);
        self.both(
            format!("место {who} — к даче {door:?}, стен {}", gaps.len()),
            |world| {
                as_cat(world, who, |world| {
                    let at = center((door.x, door.y)).offset(0., -4.);
                    world.hero.teleport(at);
                });
                for &Cell { x, y } in &gaps {
                    world.set_tile(x, y, tile);
                }
            },
        );
    }

    /// Положить вещь в случайную ячейку. Что там лежало, пропадает.
    fn give(&mut self, who: usize, item: Item) {
        let most = u32::from(self.host.catalog.item(item).stack);
        let stack = Stack::new(item, 1 + self.dice.roll(most));
        let slot = self.dice.roll(Inventory::SIZE as u32) as usize;
        if let Some(relic) = RELICS.iter().position(|&relic| relic == item) {
            self.given[relic] += stack.count;
        }
        self.both(
            format!("место {who}, ячейка {slot}: {item:?} ×{}", stack.count),
            |world| {
                as_cat(world, who, |world| {
                    world.bag.slots[slot] = stack;
                    world.bag.seen.insert(item);
                });
            },
        );
    }

    /// Мир сломался посреди хода и поднимается из самого себя: все, кто в нём играл, остаются на своих местах и при своих вещах.
    fn stand_up(&mut self) {
        self.tale.note("мир поднят из самого себя".into());
        let player = as_cat(&mut self.host, 0, |world| world.guest().player);
        let mut world = self.host.mended_at_home(player).expect("мир поднялся");
        let cats = |world: &mut GameWorld| -> Vec<_> {
            let seats = 0..world.players();
            let cat = |world: &mut GameWorld| {
                let (at, hp) = (world.hero.position, world.hero.hp);
                (world.uid, at, hp, world.bag.slots.clone())
            };
            seats.map(|who| as_cat(world, who, cat)).collect()
        };
        assert_eq!(cats(&mut world), cats(&mut self.host), "котики");
        assert_eq!(stock(&mut world), stock(&mut self.host), "вещи");
        let place = |world: &GameWorld| (world.land.biome, world.clock.day, world.buildings.len());
        assert_eq!(place(&world), place(&self.host));
        as_cat(&mut world, 0, |world| {
            (world.purse, world.sower) = (self.host.purse.clone(), self.host.sower.clone());
        });
        self.guest = GameWorld::from_snapshot(&world.snapshot()).expect("снимок поднятого мира");
        self.host = world;
        self.record = Record::new(&mut self.host);
    }

    /// Записать мир, открыть его снова и дать ему прожить время без котиков. Гость входит заново.
    fn reopen(&mut self) {
        // Пройденную главу и прожитое письмо игра не пишет: котик уже вернулся домой.
        let mission = self.host.mission.as_ref();
        if mission.is_some_and(|mission| !mission.is_running()) {
            return;
        }
        let away = f64::from(self.dice.pick(&[0, 60, 700, 5000, 200_000]));
        self.tale
            .note(format!("мир записан и открыт, прошло {away} с"));
        // Друзья уходят, окна закрыты, погибшие проснулись: так пишет мир игра.
        let before = relics(&mut self.host, |_| true);
        self.host.close_to_friends();
        // Поющий кубик в новом мире дают каждому, и кто больше ничего не взял, того мир не помнит.
        let is_kept = self.host.is_cradle() || relics(&mut self.host, |_| true) == before;
        assert!(is_kept, "друзья ушли с вещами: было {before:?}");
        self.host.close_bag();
        self.host.wake_home();
        let file = encode(&self.host.save());
        let player = player(&mut self.dice);
        let mut world = GameWorld::open(decode(&file).unwrap(), player).unwrap();
        assert_eq!(
            world.buildings.len(),
            self.host.buildings.len(),
            "постройки"
        );
        // Что сосед нёс в лапках, при записи ложится в его сундук.
        if self.host.keeper().is_none() {
            assert_eq!(
                stock(&mut world),
                stock(&mut self.host),
                "вещи до записи и после"
            );
        }
        let story = |world: &GameWorld| {
            let mission = world.mission.as_ref()?;
            let party = mission.party.len();
            Some((mission.found.clone(), mission.cargo, party, mission.braked))
        };
        assert_eq!(story(&world), story(&self.host), "глава до записи и после");
        (world.purse, world.sower) = (self.host.purse.clone(), self.host.sower.clone());
        world.come_back(away, false);
        let bytes = world.snapshot();
        self.guest = GameWorld::from_snapshot(&bytes).expect("снимок не прочёлся");
        assert!(self.guest.snapshot() == bytes, "снимок со снимка другой");
        self.host = world;
        self.record = Record::new(&mut self.host);
    }
}

/// Чем разошлись деревья двух файлов: путь и оба значения.
fn differ(path: &str, host: &Variant, guest: &Variant, out: &mut Vec<String>) {
    if host == guest {
        return;
    }
    let short = |value: &Variant| format!("{value:?}").chars().take(160).collect::<String>();
    match (host, guest) {
        (Variant::Dictionary(one), Variant::Dictionary(other)) if one.0.len() == other.0.len() => {
            for ((key, a), (_, b)) in one.0.iter().zip(&other.0) {
                differ(
                    &format!("{path}/{}", key.as_str().unwrap_or("?")),
                    a,
                    b,
                    out,
                );
            }
        }
        (Variant::Array(one), Variant::Array(other)) if one.len() == other.len() => {
            for (i, (a, b)) in one.iter().zip(other).enumerate() {
                differ(&format!("{path}/{i}"), a, b, out);
            }
        }
        _ => out.push(format!("{path}: {} — {}", short(host), short(guest))),
    }
}

/// Где искать причину, если миры разошлись. Файл помнит не всё, поэтому смотрим ещё и на тех, кто в нём не
/// живёт.
fn explain(host: &GameWorld, guest: &GameWorld) -> String {
    let mut out = Vec::new();
    differ("", &host.save(), &guest.save(), &mut out);
    macro_rules! fields {
        ($($field:ident)*) => {$(
            let (a, b) = (format!("{:?}", host.$field), format!("{:?}", guest.$field));
            if a != b {
                let at = a.bytes().zip(b.bytes()).take_while(|(a, b)| a == b).count();
                let cut = |text: &str| {
                    let skip = text[..at.min(text.len())].chars().count().saturating_sub(60);
                    text.chars().skip(skip).take(220).collect::<String>()
                };
                out.push(format!("{}: {} — {}", stringify!($field), cut(&a), cut(&b)));
            }
        )*};
    }
    fields!(
        lift bests events purse critters said fireworks marks phantoms ninjas stars giant kitten
        wilds flasks balls birds raid omens grates loot hero potions gift_news traits handled graves
        plight paws denied taken key reply bag hand clock ear statue_look tended
    );
    macro_rules! bytes {
        ($($field:ident)*) => {$(
            let bytes = [host, guest].map(|world| {
                let mut bytes = Vec::new();
                world.$field.write(&mut bytes);
                bytes
            });
            if bytes[0] != bytes[1] {
                let at = bytes[0].iter().zip(&bytes[1]).take_while(|(a, b)| a == b).count();
                out.push(format!("{}: байт {at} из {}", stringify!($field), bytes[0].len()));
            }
        )*};
    }
    bytes!(
        catalog land cells eruption backs walls explored cable records blooms crew waters rainbow
        cards chronicle voyage diary secret villagers neighbour favors citizens beams lights night
        plants drops fair buildings team rest
    );
    let snapshots = [host.snapshot(), guest.snapshot()];
    let at = snapshots[0].iter().zip(&snapshots[1]);
    let at = at.take_while(|(a, b)| a == b).count();
    let sizes = [snapshots[0].len(), snapshots[1].len()];
    out.push(format!("снимок: байт {at} из {sizes:?}"));
    out.join("\n")
}

/// Чего в мире быть не может, что бы котики ни делали.
fn inspect(world: &mut GameWorld) {
    let catalog = Catalog::new(world.land.biome);
    let check = |stack: &Stack, place: &str| {
        let most = u32::from(catalog.item(stack.item).stack);
        let is_empty = stack.item == Item::NONE && stack.count == 0;
        let is_sound = is_empty || stack.item != Item::NONE && (1..=most).contains(&stack.count);
        assert!(is_sound, "{place}: {stack:?}");
    };
    for who in 0..world.players() {
        as_cat(world, who, |world| {
            let hero = &world.hero;
            let numbers =
                [hero.position, hero.velocity].map(|at| at.x().is_finite() && at.y().is_finite());
            assert!(
                numbers == [true; 2] && hero.hp.is_finite(),
                "котик {who}: {hero:?}"
            );
            world
                .bag
                .slots
                .iter()
                .for_each(|stack| check(stack, "рюкзак"));
            check(&world.hand, "под курсором");
            assert!(
                world.purse.fish.is_none_or(|fish| fish >= 0),
                "рыбки {:?}",
                world.purse.fish
            );
        });
    }
    for drop in &world.drops.list {
        let at = drop.position;
        assert!(at.x().is_finite() && at.y().is_finite(), "вещь {drop:?}");
    }
    let mut cells: Vec<_> = world
        .buildings
        .iter()
        .map(|building| building.cell)
        .collect();
    for building in &world.buildings {
        let slots = building.chest.iter().flat_map(|chest| &chest.slots);
        slots.for_each(|stack| check(stack, "сундук"));
    }
    let count = cells.len();
    cells.sort_unstable_by_key(|cell| (cell.x, cell.y));
    cells.dedup();
    assert_eq!(cells.len(), count, "две постройки в одной клетке");
}

/// Дать имя тому, что котёнок нарисовал к прилёту: пока оно без имени, друзья со звёзд на дачу не летят.
fn name_drawing(world: &mut GameWorld) {
    let places = world.cradle.as_ref().unwrap().places();
    let Some(isle) = places.iter().position(|place| place.notes.is_empty()) else {
        return;
    };
    let slots = world.land.isles[isle].slots();
    for (slot, color) in slots.iter().zip([7, 5]) {
        world.set_tile(slot.x, slot.y, cube(color).0);
    }
    (0..600).for_each(|_| _ = world.play(Input::default()));
    let places = world.cradle.as_ref().unwrap().places();
    assert!(
        places.iter().all(|place| !place.notes.is_empty()),
        "имя прочитано"
    );
}

/// Построить первую дачу, попросить цветок спеть и дослушать котёнка: за короткий прогон вечера не дождаться.
fn bring_evening(world: &mut GameWorld) {
    let wait = |world: &mut GameWorld, steps: u32| {
        (0..steps).for_each(|_| _ = world.play(Input::default()));
    };
    let mut home = None;
    for _ in 0..40 {
        wait(world, 60);
        home = world.cradle.as_ref().unwrap().homes().first().cloned();
        if home.is_some() {
            break;
        }
    }
    let Some(home) = home else {
        let cradle = world.cradle.as_ref().unwrap();
        panic!("друг так и не прилетел: {:?}", cradle.places());
    };
    for Cell { x, y } in world.wall_gaps(&home) {
        world.set_tile(x, y, 1);
    }
    wait(world, 900);
    let stand = |world: &mut GameWorld, host: Host| {
        let at = world.host_place(host).offset(0., -12.);
        world.hero.teleport(at);
    };
    stand(world, Host::Flower);
    wait(world, 30);
    world.play(Input {
        touch: true,
        ..Input::default()
    });
    stand(world, Host::Kitten);
    wait(world, 3000);
}

/// Прогоны одного края. Упавший повторяют со сверкой на каждом шаге: последние дела тогда и есть причина.
fn runs(land: Biome) {
    let often = if is_replay() { 1 } else { 50 };
    for seed in seeds(land as u32, Biome::ALL.len() as u32) {
        Monkey::new(seed.into()).live(setting("MONKEY_STEPS", 300), often);
    }
}

/// Песня котёнка, где имя есть у каждого места.
fn whole_song() -> Song {
    let mut song = Song::default();
    (song.awake, song.fallen) = (true, true);
    (song.color, song.beats) = (SCALE[0], 2);
    let shapes = Shape::ALL
        .into_iter()
        .filter(|&shape| shape != Shape::Grove);
    let shapes: Vec<Shape> = shapes.collect();
    let (known, last) = shapes.split_at(SCALE.len() - 1);
    for (&shape, &color) in known.iter().zip(&SCALE[1..]) {
        song.remember(shape);
        assert!(song.learn(shape, color, &[color, SCALE[0], color]));
    }
    // Последним местам имена дают уже там, когда семечко посажено.
    assert!(song.plant(SCALE[2]));
    for (&shape, &color) in last.iter().zip(&SCALE[1..]) {
        assert!(song.finish(shape, &[SCALE[0], color]));
    }
    song
}

/// Новый мир котёнка: сюда долетают не все, а построено тут много своего.
#[test]
fn new_world() {
    let often = if is_replay() { 1 } else { 50 };
    for seed in seeds(8, 9) {
        Monkey::in_new_world(seed.into()).live(setting("MONKEY_STEPS", 300), often);
    }
}

/// Вечер дома: стучат в колокольчик, зовут звезду и бегают за огоньком.
#[test]
fn evening_at_home() {
    let often = if is_replay() { 1 } else { 50 };
    for seed in seeds(9, 10) {
        Monkey::after_the_evening(seed.into()).live(setting("MONKEY_STEPS", 300), often);
    }
}

/// Мир, у которого уже есть имя и хранитель: такие живут на сервере.
#[test]
fn named_world() {
    let often = if is_replay() { 1 } else { 50 };
    for seed in seeds(10, 11) {
        Monkey::in_named_world(seed.into()).live(setting("MONKEY_STEPS", 300), often);
    }
}

macro_rules! lands {
    ($($name:ident $land:expr,)*) => {$(
        #[test]
        fn $name() {
            runs($land);
        }
    )*};
}

lands! {
    meadow Biome::Meadow,
    snow Biome::Snow,
    mushroom Biome::Mushroom,
    city Biome::City,
    mountains Biome::Mountains,
    hell Biome::Hell,
    forest Biome::Forest,
    bones Biome::Bones,
}
