//! Мир целиком: клетки, постройки, растения, тени, вещи на земле, герой и время в одном месте
//! (ADR-037).
//!
//! [`GameWorld::open`] собирает его из файла, который записала последняя сборка на Godot, как
//! `Save.apply` и `World.load_state`. Генератор по сиду строит то, чего в файле нет: дома,
//! таблички, озёра, лианы. Поверх ложится всё записанное.

mod aerial;
mod afar;
mod aim;
mod away;
mod bag;
mod ball;
mod birds;
mod blast;
mod building;
pub(crate) mod cable;
mod chronicle;
mod city_hall;
mod clock;
mod clockwork;
mod command;
mod cow;
mod cradle;
mod daily;
mod dawn;
mod diary;
mod echo;
mod editor;
mod effort;
pub mod explore;
mod fair;
mod farm;
mod feather;
mod finds;
pub mod fish;
mod flask;
mod folk;
mod foresight;
mod fountain;
mod fruits;
mod garden;
mod ghost;
mod giant;
mod gift;
mod grave;
mod greet;
mod ground;
mod guests;
mod harvest;
mod hear;
mod indoors;
mod keeper;
mod kitchen;
mod kitten;
mod knock;
mod lift;
mod lodge;
mod mates;
mod memo;
mod mission;
mod mob;
mod murosaur;
mod muster;
mod neighbour;
mod neuron;
mod newyear;
mod ninja;
mod now;
mod owners;
mod pack;
mod phantom;
mod plant;
mod play_map;
mod playtest;
mod plight;
mod potion;
mod power;
mod purse;
mod quests;
mod raid;
mod rainbow;
pub mod recap;
mod refit;
mod registry;
mod rental;
mod request;
mod roof;
pub mod save;
mod schemes;
mod screen;
mod shops;
mod ski;
mod slumber;
mod snapshot;
mod spell;
mod splash;
mod star;
mod statue;
pub mod stretch;
mod talk;
mod terminal;
mod theater;
mod threat;
mod tidings;
mod touch;
pub mod tune;
mod turn;
mod twin;
mod voice;
mod volcano;
mod voyage;
mod way;
pub mod wild;
mod wings;
mod word;
pub mod work;
pub mod worm;

pub use aerial::Aerial;
pub use afar::{Afar, Guest as StarGuest, Horn, Pal, Phase as StarPhase, LOUDEST as PAL_LOUDEST};
pub use aim::{Aim, Goal, Preview, Shows};
pub use away::{Blooms, Homecoming, News};
pub use bag::{ChestPeek, Marking, Notice, Side, Slot};
pub use ball::{Ball, Balls, Score};
pub use birds::{Bird, Flight};
pub(crate) use blast::blast_depth;
pub use blast::{arrival, Charge, Flung, Haven, Scenery, Shore, Tally, WAVE};
pub(crate) use building::is_fair_neighbor;
pub use building::{Building, Chest};
pub use cable::{station, Cabin, Cableway, Snag};
pub use chronicle::Chronicle;
pub use city_hall::Errand;
pub use clock::{Clock, FixedTime, Pace, STEP};
pub use clockwork::{Console, ConsoleOp, Phase};
pub use command::{Command, Outcome};
pub use cradle::{Cradle, Host, Hour as CradleHour, Ring as CubeRing, TwinShow, RING as CUBE_RING};
pub use diary::{Diary, Told};
pub use echo::{Echo, Shore as PawShore, Singer};
pub use fair::{Bot, Fair, FairAct, FairRule, FirstRun, FirstRuns};
pub use farm::{
    flower::{
        herbarium, petal, Bud, FlowerLamp, LightThread, PickedFlower, Sewing, ThreadAnswer, COLORS,
        RAINBOW,
    },
    Barrel, Dispenser, FarmEvent, Launcher, Piano, Press, PressState, Siren, SporeBed,
};
pub use finds::{FindLine, FindTone};
pub use fish::{Critter, Critters, Water, Waters};
pub use flask::Flask;
pub use folk::{Citizen, Speech, Villager, Walker};
pub use foresight::{Foresight, Grip, Pending};
pub use fountain::{FountainReply, Present};
pub use fruits::Fruits;
pub use garden::{Barren, Picked, Sower, Tended};
pub use ghost::{Advice, Ghost, GhostCell};
pub use giant::{Giant, Temper};
pub use gift::{GiftNews, Gifts, NoCard, Unready, LIFE as GIFT_LIFE};
pub(crate) use grave::DUST;
pub use grave::{Grave, Spot};
pub use greet::{Greets, WorldStar};
pub use guests::{
    home::Welcome,
    moving::PROBE,
    story::{GuestStory, MissedStory},
};
pub use hear::Ear;
pub use keeper::{
    Duty as KeeperDuty, Idea as KeeperIdea, Job as KeeperJob, Keeper, Line as KeeperLine,
    Memory as KeeperMemory, Part as KeeperPart, Plan as KeeperPlan, Solo as KeeperSolo,
    Stance as KeeperStance, When as KeeperWhen,
};
pub use kitchen::{
    cauldron::{Attempt, Brewed, Cauldron, Secret},
    Bake, Oven, Part,
};
pub use kitten::{Kitten, Trouble};
pub use knock::{guess_of, Knock, Stage as KnockStage, Wisp};
pub use lift::Lift;
pub use lodge::Lodge;
pub use mates::Guest;
pub use memo::{Cause, Memo, StoryStep};
pub use mission::{
    author, look_of, name_of, Alarm, Author, Cub, House, Logbook, Marks as StarMarks, Mission,
    Role, Stop, Task, Visitor, Warning,
};
pub(crate) use mission::{
    BREATH, CAMPFIRE, CORE, DRIFT_ROWS, FIRE, HALL_WIDE, HERBS, HIDES, HITS, KETTLE, PARTS, RISES,
    SHADE, SHAFT_DEPTH, SHAPES, TABLE, WIND, YAWN,
};
pub use neuron::{Neuron, NeuronOp};
pub use ninja::{Act, Ninja};
pub use now::{
    Calls, Card, Desk, Heading, Help, Moment, Picto, ScreenNotes, StoryAct, Token, WORKSHOP_DONE,
};
pub use owners::{LockNews, Padlock, Sign, Signs, FARM_TERM, LOCKS};
pub use phantom::{Mood, Phantom};
pub use plant::{Breed, Plant, Stage, GROWN, WILD};
pub use play_map::PlayMapError;
pub use playtest::{Chart, Record, Sight};
pub use plight::{Plight, Results};
pub use potion::{
    words::{blend_halves, blend_name, cure_name},
    Potion,
};
pub use power::{Burner, Ember, Pharos, Sky, Work};
pub use purse::Purse;
pub use quests::{Favor, Mark, Npc, Talk, NPCS, WELCOMED};
pub use raid::{ground::Ground as RaidGround, Raid, Stage as RaidStage};
pub use rainbow::{Rainbow, RainbowCat, RainbowEvent, ARCS};
pub use refit::Renewal;
pub use registry::{Denial, Taken};
pub use rental::{rental_clock, rental_limit_words, Rental};
pub use request::{RequestBox, RequestOp};
pub(crate) use screen::is_decent;
pub use screen::{Display, ScreenOp, ScreenWall};
pub use shops::{offer, Offer};
pub use ski::{Best, Records, Run};
pub use slumber::Dream;
pub use spell::Spell;
pub use star::Star;
pub use statue::{Statue, StatueReply};
pub use theater::{Playbill, Speaker, Spectator, Theater, REPLAY_HITCHES};
pub use threat::Omen;
pub use tidings::Tiding;
pub use touch::{Deed, Key, Reply, Tap, Target};
pub use turn::{Crossing, Turn};
pub use volcano::{Eruption, Rock, VolcanoPhase};
pub use voyage::{
    lot, Answer, Arrival, Barter, Bulletin, Common, Departure, FarFriend, Guide, Hitch, Letter,
    Line, Load, Park, Pay, Port, Rocket, Shut, Siege, SightOffer, Sighting, Sister,
    Spot as SightSpot, Trade, Traveler, Voyage, VoyageEvent, Watch, WorldId, ASKS, FLIGHT, GIVES,
};
pub use way::Warmth;
pub use wild::Wild;
pub use wings::Firework;
pub use word::SkyWord;
pub(crate) use word::PLACES as WORD_PLACES;
pub use work::{Pail, Workplace, Yield};
pub use worm::{Burrow, Feeder, Worm};

use birds::Flock;
use city_hall::CityHall;
use dawn::{Ores, Regrowth};
use effort::Effort;
use indoors::Visit;
use mates::{Lessons, Mate, Warden};
use ninja::Squad;
use now::Focus;
pub use pack::{Review, Rules, WorldFile};

use pack::{Pack, Tale};
use phantom::Glimpse;
use plight::Doze;
use potion::Nose;
use refit::factory;
use rental::RentRules;
use roof::Roof;
use save::save_stack;
use spell::Gossip;
use splash::Splash;
use threat::{Flying, Threat};
use voyage::Covered;
use wild::Den;
use wings::Fuse;
use work::{Crew, Feast, Household};

use crate::{
    afar::Name,
    beams::{Beams, Doors, WHITE},
    body::{cell_of, overlap},
    campaign::Chapter,
    cat::patch::Sewn,
    catalog::{
        balance::{
            BEAM_LIGHT, BEAM_LIGHT_RADIUS, BEAM_LIGHT_WHITE, FATIGUE_MAX, GRATE_HP,
            MP_BAG_OWNER_LOCK, START_TIME,
        },
        Catalog, Item, Known, Place as Use, Throw, Tile,
    },
    cells::{Cells, WATER_FULL},
    clockwork::{cards, tasks::Solved},
    drops::{Drop, Drops, Taker, ANYONE},
    godot::Variant,
    hero::{Feats, Hero, Keys, Traits, MAX_AIR},
    houses::Ledges,
    inventory::{Inventory, Stack},
    legacy_save::{Error, LegacySave},
    light::{Light, LightId, Lights},
    math::Vec2,
    night::Night,
    path::Paths,
    paws::{Event, Hands, Land, Paws, REACH},
    rng::Rng,
    room::Thing,
    scheme::Scheme,
    skills::{Perks, Skills},
    state::State,
    terrain::{Biome, Lands, HEIGHT, WIDTH},
    worldgen::{Cell, Place, Plan, PlantKind, Terminal, World},
};
use alloc::{boxed::Box, collections::BTreeSet, format, string::String, sync::Arc, vec, vec::Vec};

/// Руда, в которой «Котячья удача» находит вторую (`Player._ore_drop`).
const ORES: [Item; 4] = [Item::COAL, Item::COPPER_ORE, Item::IRON_ORE, Item::CRYSTAL];
/// Кто-то стоит в проёме двери — пробуем закрыть её через столько секунд.
const DOOR_RETRY: f64 = 0.25;
/// С этой версии файла столбец и ряд фона занимают по два байта.
const WIDE_BACKS: i64 = 3;

/// Игрок, как его знает профиль, а не файл мира.
#[derive(Clone, Copy, Debug, State)]
pub struct Player {
    /// Ячеек в быстром ряду.
    pub hotbar: usize,
    pub skills: Skills,
    /// Самому запрыгивать на ступеньку в одну клетку. В Godot — только на телефоне.
    pub auto_step: bool,
}

/// Что игрок делает на этом шаге.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Input {
    pub keys: Keys,
    pub hands: Hands,
    /// Клавиша X — забрать постройку, на которую показывают `hands`.
    pub take: bool,
    /// Клавиша E — открыть дверь, переключить постройку, починить её или разобрать.
    pub touch: bool,
    /// Вместо клавиши E на вещь показали щелчком или пальцем: дело достанется ей.
    pub points: bool,
    /// Клавиша Q — импульс.
    pub pulse: bool,
    /// Клавиша F — фейерверк.
    pub rocket: bool,
    /// Мир закрыт окном: котик занят и по сторонам не смотрит.
    pub busy: bool,
}

/// Мешок погибшего героя. Кучек мешки не образуют, а в остальном это обычные вещи.
#[derive(Clone, Debug, PartialEq, State)]
pub struct Loot {
    pub drop: Drop,
    /// Что в мешке и чей он. Первые минуты он ждёт хозяина, а потом и без хозяина отдаст всё любому.
    pub bag: Vec<Stack>,
    pub bag_owner: Option<i64>,
}

impl Loot {
    fn read(saved: &Variant) -> Self {
        let number = |key| saved.int(key, 0);
        let stack = stack_of(number("id"), saved.int("count", 1), number("dna"));
        let mut drop = Drop::new(stack, point(saved, "pos").unwrap_or_default());
        drop.velocity = point(saved, "vel").unwrap_or_default();
        drop.grounded = saved.flag("grounded", false);
        drop.age = saved.float("age", 0.0);
        drop.keeps = !saved.flag("despawn", true);
        drop.delay = saved.float("pickup_delay", 0.0);
        (drop.thrown, drop.thrower) = (saved.flag("dropped", false), ANYONE);
        drop.kept_for = number("kept_for").max(0);
        let bag = saved.list("bag").iter().map(self::stack);
        Self {
            drop,
            bag: bag.flat_map(factory::recycle).collect(),
            bag_owner: Some(number("bag_owner")).filter(|&owner| owner != 0),
        }
    }

    /// Кому одному он сейчас отдаст вещи. `None` — любому.
    fn waits_for(&self) -> Option<i64> {
        let owner = self.bag_owner;
        owner.filter(|_| self.drop.age < MP_BAG_OWNER_LOCK)
    }
}

fn read_hero(saved: &Variant, spawn: Vec2, traits: &Traits) -> Hero {
    let mut hero = Hero::new(point(saved, "pos").unwrap_or(spawn));
    hero.velocity = point(saved, "vel").unwrap_or_default();
    hero.on_ground = saved.flag("on_ground", false);
    hero.facing = if saved.int("facing", 1) < 0 { -1 } else { 1 };
    hero.hp = saved.float("hp", traits.max_hp);
    hero.air = MAX_AIR * traits.air;
    hero.invuln = saved.float("invuln", 0.0);
    if saved.flag("hiding", false) {
        // Раньше котик прятался в вентиляции, теперь он стоит рядом с ней.
        hero.invuln = hero.invuln.min(0.6);
    }
    hero.regen = saved.float("regen", 0.0);
    hero.claws = saved.float("slash_cd", 0.0);
    hero.pulse = saved.float("emp_cd", 0.0);
    hero.noise = saved.float("noise", 0.0);
    hero.fatigue = saved.float("fatigue", 0.0).clamp(0.0, FATIGUE_MAX);
    hero.quiet = saved.int("quiet", 0).clamp(0, 3) as u8;
    // Записался птичкой или на пёрышке — так и загрузился: иначе в небе он начал бы падать.
    let bird = saved.float("bird", 0.0);
    if bird > 0.0 {
        hero.turn_bird(bird);
    }
    hero.floats = saved.flag("feather_fall", false) && !hero.is_bird();
    if !hero.is_bird() {
        hero.shape = potion::read(saved);
    }
    hero
}

fn read_bag(saved: &Variant, bag: &mut Inventory) {
    for (slot, saved) in bag.slots.iter_mut().zip(saved.list("inv")) {
        *slot = stack(saved);
    }
    let last = bag.hotbar() as i64 - 1;
    bag.selected = saved.int("selected", 0).clamp(0, last) as usize;
    bag.seen = if saved.get("seen").is_some() {
        let seen = saved.list("seen").iter().filter_map(Variant::as_int);
        seen.map(item).collect()
    } else {
        let held = bag.slots.iter().filter(|slot| !slot.is_empty());
        held.map(|slot| slot.item).collect()
    };
}

#[derive(State)]
pub struct GameWorld {
    /// Название игры. Пусто — без названия.
    pub title: String,
    pub catalog: Catalog,
    /// Сид, край и всё, что генератор поставил раз и навсегда: дома, таблички, озёра, лианы.
    /// Высоты, лагерь, терминалы и вентиляция здесь уже из файла. Клетки, постройки и растения
    /// переехали в поля ниже.
    pub land: World,
    pub cells: Cells,
    /// Расписание, камни и потоки вулкана. В снимке живут, при загрузке карты начинаются заново.
    pub eruption: Eruption,
    /// Фон клеток: обшивка, доски, дупло. Коды — `World.SHEATH_*`.
    pub backs: Box<[u8]>,
    /// Верх задней стены по столбцам: рельеф или срез горы, если он глубже.
    pub walls: [u8; WIDTH],
    /// Единица — клетка разведана.
    pub explored: Box<[u8]>,
    scout: explore::Scout,
    /// На последнем шаге карта открылась с макушки Большого дерева.
    pub vista: bool,
    /// Уступы домов, по которым лазает котик.
    ledges: Vec<Ledges>,
    /// Канаты и гондолы.
    pub cable: Cableway,
    /// Что на последнем шаге вышло с канаткой.
    pub lift: Option<Lift>,
    /// Что помнит табло курорта и какие рекорды поставлены на последнем шаге.
    pub records: Records,
    pub bests: Vec<Best>,
    /// Сроки выданного снаряжения и правила проката.
    rentals: rental::Rentals,
    rent_rules: RentRules,
    /// В порядке стройки. Записи в `beams` идут под теми же номерами.
    pub buildings: Vec<Building>,
    /// Отличает новую постройку от снятой на прогулке в той же клетке.
    /// История редактора и этот счётчик живут только до загрузки мира.
    placement: u64,
    /// Что постройки сделали сами на последнем шаге.
    pub events: Vec<FarmEvent>,
    /// Сколько цветков света раскрылось в этом мире: первый растёт вдвое быстрее.
    pub blooms: i64,
    /// Работники, которые ждут места.
    pub crew: Crew,
    /// Хозяйства: номер хозяина и что у него с прилавком и рыбками.
    farms: Vec<(i64, Household)>,
    /// Праздник двора, пока взлетают его ракеты.
    feast: Option<Feast>,
    /// Ярмарка соседей.
    pub fair: Fair,
    /// Рыбки того, кто играет. Они живут в профиле, их даёт тот, кто открыл мир.
    pub purse: Purse,
    /// Рыба в озёрах и прудах и живность, которую там видно.
    pub waters: Waters,
    pub critters: Critters,
    /// Что достроилось в мире прежней версии, когда его открыли. Рассказать об этом — дело того, кто открыл.
    #[state(skip)]
    pub renewals: Vec<Renewal>,
    /// Что игра сказала котику на последнем шаге и о чём уже рассказывала.
    pub said: Vec<String>,
    /// Что из этого — слова истории. В ленте они как все, а тому, кто просил, их ещё и прочтут вслух.
    pub recited: Vec<String>,
    lessons: Lessons,
    /// Что он видит и слышит у озера с лапой.
    pub singer: Singer,
    effort: Effort,
    covered: Covered,
    answer: muster::Answer,
    /// Когда он в последний раз пробовал значки чужого замка, по часам общего мира.
    guessed: f64,
    /// Призрак схемы, которую он строит, и что призрак делает с нажатой правой кнопкой.
    ghost: Option<Ghost>,
    lead: ghost::Lead,
    /// Когда хроника впервые увидела его в игре с друзьями, по её часам.
    since: Option<f64>,
    /// Запись друга, с которой он пришёл: чего ядро в ней не знает, вернётся в файл как было.
    entry: Variant,
    /// Сколько раз он погиб в этой игре.
    pub deaths: i64,
    /// Сколько секунд друзья ещё могут отозваться на перекличку.
    pub roll_call: f64,
    talk: talk::Talk,
    owners: owners::Owners,
    /// Радужное ядро, его сигнал и кот.
    pub rainbow: Rainbow,
    /// Перфокарты этого мира: их показали игроки. И схемы, которые они отправили «В мир».
    pub cards: Vec<cards::Card>,
    pub schemes: Vec<Scheme>,
    /// Карты хозяина, правила и рассказ о мире из его файла.
    pub host_cards: Vec<cards::Card>,
    rules: Rules,
    tale: Tale,
    /// Какие задачки заводного котика этот игрок решил на последнем шаге. Решённое раньше помнит его профиль.
    pub solved: Solved,
    /// Поручения города.
    city: CityHall,
    pub chronicle: Chronicle,
    /// Каким сосед держит этот мир. Складывается заново, когда понадобится.
    #[state(skip)]
    print: Option<Arc<keeper::Print>>,
    /// Фейерверки последнего шага и когда котик пустит следующий.
    pub fireworks: Vec<Firework>,
    fuse: Fuse,
    /// Замечали ли хозяева котика на крыше.
    roof: Roof,
    /// Склад, груз и котолёт.
    pub voyage: Voyage,
    /// Соседние миры созвездия, по алфавиту их имён. Список приносит сервер, в файл он не идёт.
    pub sisters: Vec<Sister>,
    /// Этот мир — край вселенной: сервер держит и остальные, и котолёт летает туда. В файл не идёт, решает сервер.
    pub is_universe: bool,
    /// Кто из друзей сейчас играет в других краях вселенной. Говорит это сервер, в файл не идёт.
    pub far_friends: Vec<FarFriend>,
    /// Что за последний ход отправили в другие миры. Развозит это сервер, остальным оно ни к чему.
    #[state(skip)]
    pub outbox: Vec<(WorldId, Load)>,
    /// Котик улетел к соседям, а связь с ним ещё не закрыта.
    pub flown: Option<Departure>,
    /// Что рассказать котику, который вернулся.
    welcome: Welcome,
    /// Что выросло, пока мир сервера спал, и когда он проснулся, секунды Unix.
    woke: (i64, Vec<News>),
    /// Глава кампании. `None` — обычная игра.
    pub mission: Option<Mission>,
    /// Сколько звёзд у котика за каждую главу. Они живут в профиле, их даёт тот, кто открыл мир.
    pub laurels: [u8; Chapter::ALL.len()],
    /// Журнал: прочитанные страницы и записки. Летит с котиком в другой край.
    pub diary: Diary,
    /// Что помнит карточка «Сейчас» и кого зовёт хозяйство. Это память экрана: в снимок не идёт, а мир от
    /// неё не зависит.
    #[state(skip)]
    focus: Focus,
    #[state(skip)]
    recap: recap::Log,
    #[state(skip)]
    pub calls: Calls,
    /// Что котик сделал с прошлого вопроса ([`GameWorld::take_memos`]). `None` — никто и не спрашивает.
    #[state(skip)]
    memos: Option<Vec<Memo>>,
    /// Сид мира, с которого началась игра: от него сиды и рецепты остальных краёв.
    pub home: i64,
    /// Книга рецептов этого котика и его птичий альбом: в каких краях он сварил зелье по секретному
    /// рецепту и чьими птицами уже побывал. Они живут в профиле, их даёт тот, кто открыл мир.
    pub book: Lands,
    pub album: Lands,
    /// Что здесь уже знают о секретном рецепте.
    pub secret: Secret,
    /// Жители Мурграда по номерам [`NPCS`] и как с ними ладит котик.
    pub villagers: Vec<Villager>,
    /// Пушок у Большого дерева. В обычной записи живёт только состояние задания.
    pub neighbour: crate::yard::Neighbour,
    /// Метки о заданиях над головами: у кого из жителей есть дело к этому котику.
    pub marks: [Mark; NPCS.len()],
    pub favors: [Favor; NPCS.len()],
    /// Просил ли уже звездочёт кодовый замок и готов ли он.
    pub lock_quest: i64,
    /// Кто из жителей уже порадовался сигналу: бит — номер жителя.
    pub cheered: i64,
    /// «Кто стучит?» — история, которая начинается у колокольчика двора.
    pub knock: Knock,
    /// Радисты с антенной: они тоже услышали стук.
    pub aerial: Aerial,
    /// Домик у лагеря и его хозяева. В Снегу это почта Ивы и Тиши.
    pub lodge: Lodge,
    /// Звёзды, которые стучат: с кем уже подружились и чьё имя придумывают.
    pub afar: Afar,
    /// Чьи слова горели над этим миром.
    skybook: word::Skybook,
    /// Привет обошёл «Наши миры», и они поют друг за другом.
    parade: Option<greet::Parade>,
    /// Котёнок, который живёт здесь, если этот мир — звезда.
    pub pal: Option<Pal>,
    /// Новый мир котёнка, если мы в нём.
    pub cradle: Option<Cradle>,
    /// Двойник, которому дали имя, по ночам приходит в гости.
    visits: twin::Visits,
    /// Озеро с лапой и имена за ним.
    pub echo: Echo,
    new_year: newyear::NewYear,
    /// Как под этим краем спит Мурра.
    pub murra: stretch::Murra,
    /// У игры никого: клиент давно не видел ни одного нажатия. Стук снизу такого котика подождёт.
    #[state(skip)]
    pub is_idle: bool,
    /// Снизу слышат один колокольчик, а не взрывы, и земля рядом с котиком не светится. В чужом краю молчат, и в
    /// Мурград оттуда дороги нет: так в игре на Godot, и сверки с ней это включают.
    pub bell_only: bool,
    /// Горожане на улицах Города котиков.
    pub citizens: Vec<Citizen>,
    pub beams: Beams,
    doors: Doors,
    /// Через сколько секунд снова закрыть дверь, в которой кто-то стоит.
    door_wait: f64,
    /// Свет клеток, вентиляции, терминалов, лучей, сигнальных ламп и маяков.
    pub lights: Lights,
    beam_lights: Vec<LightId>,
    /// Стены для теней и поиск дороги между ними.
    paths: Paths,
    /// Тени в мире, в порядке появления.
    pub phantoms: Vec<Phantom>,
    /// Котики-ниндзя и звёздочки в полёте. В файл они не пишутся: отряд приходит на одну ночь.
    pub ninjas: Vec<Ninja>,
    pub stars: Vec<Star>,
    squad: Squad,
    /// Большой Мур. Место для дома он ищет один раз: звали ли его, помнит второе поле.
    pub giant: Option<Giant>,
    is_giant_called: bool,
    /// Котёнок на крыше и смена, в которую его уже сняли или он слез сам.
    pub kitten: Option<Kitten>,
    kitten_day: Option<i64>,
    /// Дикие черви. В файл они тоже не пишутся.
    pub wilds: Vec<Wild>,
    den: Den,
    /// Склянки в полёте и номер последней.
    pub flasks: Vec<Flask>,
    thrown: u32,
    /// Мячики, с которыми здесь играют. В файл они идут вещами на земле.
    pub balls: Balls,
    gossip: Gossip,
    /// Ночные птицы. В файл их тоже не пишут.
    pub birds: Vec<Bird>,
    flock: Flock,
    splash: Splash,
    /// Директор ночи: кто ещё выйдет и когда.
    pub night: Night,
    /// Налёт на базу и её метка.
    pub raid: Raid,
    /// Что случилось с тенями на последнем шаге.
    pub omens: Vec<Omen>,
    /// Что покажет экран, если на последнем шаге рванула атомная бомба.
    #[state(skip)]
    pub scenery: Option<Box<Scenery>>,
    threat: Threat,
    /// Котик занят окном и по сторонам не смотрит. Свет у него, каким его видят тени.
    distracted: bool,
    hero_light: Glimpse,
    /// Мир проживает время без котика: молчит, а книга хозяйства стоит.
    on_paper: bool,
    /// Решётки на вентиляции и их прочность. Пока решётка цела, оттуда никто не выйдет.
    pub grates: Vec<(Cell, f64)>,
    /// Сколько секунд копатели грызли решётки, не считая прошлого раза.
    gnawed: f64,
    pub plants: Vec<Plant>,
    /// Номер яблони двора у Большого дерева.
    yard_apple: Option<usize>,
    /// Растение, которое сейчас рубят, и сколько секунд ушло.
    chopping: Option<(usize, f64)>,
    /// Сколько раз котик дорубил растение: пока ни разу, игра подсказывает как.
    chopped: i64,
    /// Кто сажает.
    pub sower: Sower,
    /// Окрас котика для его памятника. Пока профиль не подключён, памятник остаётся каким был в файле.
    pub statue_look: Option<u16>,
    /// Что вышил котик. Мир этого не считает, только показывает друзьям.
    pub sewn: Sewn,
    /// Слово, с которым котик пришёл в гости.
    brought: word::Brought,
    /// Чей привет он везёт и кто его уже получил.
    greets: Greets,
    /// Что на последнем шаге срубили или посадили.
    pub tended: Option<Tended>,
    ores: Ores,
    /// Рассвет ещё возвращает руду.
    regrowth: Option<Regrowth>,
    /// Вещи на земле. Мешки погибших и то, что ждёт другого игрока, — в `loot`.
    pub drops: Drops,
    pub loot: Vec<Loot>,
    /// Котики по местам и чей сейчас ход, `None` — общий. Тот, чей ход, лежит в полях ниже, а на его
    /// месте — пустышка. Пока мир закрыт для друзей, список пуст.
    mates: Vec<Mate>,
    turn: Option<usize>,
    /// Держит ли этот мир сервер и где его сторож.
    warden: Warden,
    /// Номер профиля того, чей ход. У хозяина мира — ноль.
    pub uid: i64,
    pub hero: Hero,
    /// Что на последнем шаге вышло с зельем, что чует зверь и какой исход смеси велено взять.
    pub potions: Vec<Potion>,
    nose: Nose,
    mix_pick: Option<usize>,
    /// Навыки игрока и подарки рассвета. Всё, что они меняют в котике, — в `traits`.
    pub skills: Skills,
    pub gifts: Gifts,
    /// Что с подарками случилось на последнем шаге.
    pub gift_news: Vec<GiftNews>,
    pub traits: Traits,
    /// У кого котик в гостях.
    visit: Option<Visit>,
    /// Какую вещь в комнате он тронул на последнем шаге и вышло ли: уснул ли он на лежанке, нашлись ли
    /// под подушкой рыбки.
    pub handled: Option<(Thing, bool)>,
    /// Могилки, старые первыми.
    pub graves: Vec<Grave>,
    /// При каком номере клеток могилки смотрели, есть ли под ними земля.
    grave_watch: Option<u32>,
    /// Сколько цветов загаданных желаний плавает в чаше фонтана.
    pub fountain_flowers: u8,
    fountain_days: fountain::Days,
    /// Устаёт ли котик. Решает игрок в настройках.
    pub tires: bool,
    doze: Doze,
    /// Что случилось с котиком на последнем шаге: устал, уснул, погиб.
    pub plight: Option<Plight>,
    pub paws: Paws,
    /// Почему на последнем шаге постройка или растение не дались в лапы.
    pub denied: Option<Denial>,
    /// Постройка, которую на последнем шаге забрали.
    pub taken: Option<Taken>,
    /// Клавишу X ещё не отпустили, а Q зажата с тех пор, как котик был птичкой.
    taking: bool,
    pulsing: bool,
    pub key: Key,
    /// Что на последнем шаге вышло от клавиши E.
    pub reply: Option<Reply>,
    pub bag: Inventory,
    /// Стопка, которую в окне рюкзака держат под курсором. В файл она не попадает: перед записью
    /// мира окно закрывают.
    pub hand: Stack,
    /// Клетка сундука, открытого в этом окне.
    chest: Option<Cell>,
    /// Что знает команда. Находки героя — в `bag.seen`.
    pub team: Known,
    pub clock: Clock,
    /// Который час у игрока, секунды Unix. Своих часов у ядра нет, их сверяет тот, кто открыл мир. По ним
    /// край узнаёт, сколько он ждал котика. Ноль — неизвестно.
    pub unix: i64,
    /// Что слышно на последнем шаге.
    pub ear: Ear,
    /// Случай, от которого зависят правила.
    rng: Rng,
    /// Где герой встаёт после гибели, пиксели мира.
    pub spawn: Vec2,
    /// Файл без того, что переехало в поля выше. Отсюда возьмут своё деревня, хозяйство, угроза
    /// и другие системы, когда до них дойдёт перенос.
    pub rest: Variant,
}

impl GameWorld {
    /// Новая игра: мир только что построен, рассвет первого дня, рюкзак пуст.
    pub fn new(seed: i64, biome: Biome, player: Player) -> Self {
        let mut world = Self::start(World::generate(seed, biome), player);
        world.settle_beams();
        world
    }

    /// Край, куда ещё не прилетали. Файл мира и сид дома общие для всех краёв.
    /// Лучи сложатся на следующем шаге, как в игре.
    fn discover(&self, biome: Biome, player: Player) -> Self {
        let seed = biome.seed(self.home);
        if !self.has_pack() {
            return Self::start(World::visit(self.home, seed, biome), player);
        }
        let mut next = match pack::profile(&self.rest) {
            Ok(Some(Pack::Town(town))) => self.discover_from(&town, biome, player),
            _ => {
                let refuge = Some(Place::Surface);
                let land = World::planned(Plan::Flat, self.home, seed, biome, refuge);
                Self::start(land, player)
            }
        };
        next.rest
            .set("world_pack", self.rest.text("world_pack", ""));
        next
    }

    /// Звезда, к которой прилетели в первый раз. Мир у неё по имени, а нрав котёнка — по её номеру в этой игре.
    fn discover_star(&self, name: Name, player: Player) -> Self {
        let plan = Plan::Star(name, self.temper_of(name));
        let refuge = Some(Place::Surface);
        let land = World::planned(plan, self.home, name.seed(), name.land(), refuge);
        let den = land.den;
        let mut next = Self::start(land, player);
        next.pal = den.map(|den| Pal::new(name, &den));
        next
    }

    fn start(mut land: World, player: Player) -> Self {
        land.remember_untouched();
        let ores = Ores::count(&land.tiles);
        let tiles = core::mem::take(&mut land.tiles);
        let cells = Cells::new(&land.catalog(), tiles);
        let machines = core::mem::take(&mut land.machines);
        let clock = Clock {
            time: START_TIME,
            day: 1,
            ..Clock::default()
        };
        let mut world = Self::found(land, cells, clock, building::records(machines), player);
        world.init_volcano();
        world.ores = ores;
        let terminals = world.land.terminals.len() as i64;
        world.set_game("tasks_total", terminals.into());
        world.reveal_start();
        world.receive_light();
        world
    }

    /// Мастерская на обычном холсте. Котик начинает в лагере с тем же набором, что и в игре.
    pub fn new_workshop(seed: i64, biome: Biome, player: Player, number: usize) -> Self {
        Self::new(seed, biome, player).workshop(number)
    }

    fn workshop(mut self, number: usize) -> Self {
        self.title = format!("Мастерская {}", number.clamp(1, 3));
        self.clock.pace = Pace::Workshop;
        self.prepare_workshop();
        self.give_kit();
        self
    }

    /// В мастерской все ячейки открыты независимо от навыков котика.
    fn prepare_workshop(&mut self) {
        self.hero.safe = true;
        self.bag.set_open(Inventory::SIZE);
    }

    /// Сколько мир пролежал в файле, знает тот, кто его открыл: пусть скажет об этом
    /// [`GameWorld::come_back`].
    pub fn open(save: LegacySave, player: Player) -> Result<Self, Error> {
        let mut world = Self::restore(save, player)?;
        world.note_absent();
        world.settle_beams();
        Ok(world)
    }

    /// Мир из файла. Лучи в нём ещё не сложены.
    fn restore(save: LegacySave, player: Player) -> Result<Self, Error> {
        save.grid()?;
        let summary = save.summary();
        let mut rest = save.data;
        let story = mission::Log::take(&mut rest);
        let pack = pack::profile(&rest)?;
        let biome = Biome::ALL.into_iter().find(|b| summary.biome == b.id());
        // Края, которого здесь нет, добавила игра новее.
        let biome = biome.ok_or(Error::Newer)?;
        let mut file = rest.take("world");
        let pal = Pal::read(rest.get("game"));
        let cradle = Cradle::read(rest.get("game"));
        let is_beyond = pack::is_beyond(&rest);
        let mut host = None;
        let mut catalog = Catalog::new(biome);
        let plan = match (&story, pack, &pal) {
            (Some(story), ..) => story.plan(),
            (None, Some(Pack::Canvas(_)), _) => Plan::Flat,
            (None, Some(Pack::Town(town)), _) => {
                catalog = Catalog::with_pack(biome, &town.shape.blocks, &[]);
                let shape = town.shape.clone();
                host = Some(town);
                if is_beyond {
                    Plan::Full
                } else {
                    Plan::Town(shape.into())
                }
            }
            (None, None, Some((pal, _))) => Plan::Star(pal.name, pal.temper),
            (None, None, None) => match &cradle {
                Some(cradle) => {
                    catalog = Catalog::with_pack(biome, &crate::cradle::blocks(), &[]);
                    Plan::Cradle(cradle.places().to_vec(), cradle.own_cells().to_vec())
                }
                None => Plan::Full,
            },
        };
        let mut cells = restore_cells(&catalog, &mut file);
        let refuge = match plan {
            Plan::Full | Plan::Story => World::refuge(summary.seed, biome),
            Plan::Flat | Plan::Letter => Place::Surface,
            Plan::Town(_) | Plan::Star(..) | Plan::Cradle(..) => Place::Surface,
        };
        let (mut land, gaps) = refit::settle(&file, &cells, refuge, |refuge| {
            World::planned(plan.clone(), summary.home_seed, summary.seed, biome, refuge)
        });
        land.remember_untouched();
        if let Some(host) = &host {
            land.blocks.clone_from(&host.shape.blocks);
        }
        let pal = pal.map(|(pal, den)| {
            // Котёнок живёт там же, где жил, даже если новый генератор выбрал бы другое место.
            land.den = Some(den);
            pal
        });
        let mut game = rest.take("game");
        gaps.move_goal(&mut game);
        let clock = Clock {
            time: game.float("time_of_day", 0.0),
            day: summary.day,
            seconds: game.float("game_time", 0.0),
            pace: Pace::from_file(summary.creative, game.int("clock_mode", 0)),
            ..Clock::default()
        };
        let mut records = match rest.take("machines") {
            Variant::Array(records) => records,
            _ => Vec::new(),
        };
        let refund = factory::refund(&records);
        records.extend(refit::core_records(&cells));
        let late = pack::settle_late(&mut land, &mut cells, &records);
        records.extend(late);
        let headroom: Vec<_> = land.plants.iter().map(plant::headroom).collect();
        let ores = Ores::count(&land.tiles).restore(&file);
        let mut world = Self::found(land, cells, clock, records, player);
        if let Some(host) = &host {
            world.adopt(host, is_beyond);
        }
        world.home = summary.home_seed;
        world.title = summary.title;
        world.ores = ores;
        world.restore_land(&file);
        world.init_volcano();
        let cable = file.get("cable").unwrap_or(&Variant::Nil);
        world.cable = Cableway::read(cable);
        world.records = Records::read(cable, world.clock.seconds);
        world.backs = restore_backs(&file, rest.int("version", 0) >= WIDE_BACKS);
        world.refit(&file, gaps, &refund);
        world.explored = layer(&mut file, "explored");
        world.grates = read_grates(&file);
        world.graves = file.list("graves").iter().filter_map(Grave::read).collect();
        world.fountain_flowers = fountain::read_flowers(&file);
        world.restore_plants(&game, &headroom);
        for i in 0..world.buildings.len() {
            let Building { cell, record, .. } = &mut world.buildings[i];
            let (cell, saved) = (*cell, record.get("bird_splash").cloned());
            record.set_or_drop("bird_splash", None::<Vec2>);
            world.restore_splash(cell, saved.as_ref());
        }
        for saved in rest.list("items") {
            let mut thing = Loot::read(saved);
            // От снятой вещи осталось несколько разных: лишние ложатся рядом.
            let mut parts = factory::recycle(thing.drop.stack).into_iter();
            thing.drop.stack = parts.next().unwrap_or(Stack::EMPTY);
            for (i, part) in (1..).zip(parts) {
                let at = thing.drop.position.offset(4.0 * f64::from(i), 0.0);
                world.drops.spill(part, at, thing.drop.keeps);
            }
            let number = if thing.bag.is_empty() {
                world.drops.restore(thing.drop)
            } else {
                world.drops.enroll(&mut thing.drop);
                let number = thing.drop.number();
                world.loot.push(thing);
                number
            };
            world.restore_splash_on(number, saved.get("bird_splash"));
        }
        let hero = rest.get("player").unwrap_or(&Variant::Nil);
        world.read_cat(hero, player);
        if summary.creative {
            world.prepare_workshop();
        }
        world.team = bag::team(&game);
        world.blooms = game.int("light_blooms", 0).max(0);
        world.crew = Crew::read(game.get("workers_waiting").unwrap_or(&Variant::Nil));
        world.farms = Household::read_all(game.get("farm").unwrap_or(&Variant::Nil));
        world.waters = Waters::read(&game, world.land.seed, biome.id());
        world.fair = Fair::read(&game, world.clock.day);
        world.rainbow = Rainbow::read(&game);
        world.read_guide(&game);
        world.cards = cards::read_shared(game.list("world_cards"));
        world.schemes = schemes::read(game.list("world_schemes"));
        world.city = CityHall::read(&game);
        world.chronicle = Chronicle::read(game.get("chronicle"));
        if game.get("chronicle").is_none() {
            world.start_keeper_work();
        }
        world.settle_core();
        (world.pal, world.cradle) = (pal, cradle);
        // К звёздам и в новый мир летают из дома, и краями Мурры они не считаются.
        let here = if world.is_beyond() {
            Biome::Meadow
        } else {
            biome
        };
        world.voyage = Voyage::read(rest.get("voyage"), here);
        world.owners = owners::Owners::read(rest.get("lapse"));
        world.diary = Diary::load(rest.get("tech"));
        world.secret = Secret::read(&game);
        world.favors = Favor::read(game.list("village"));
        world.lock_quest = game.int("lock_quest", 0).clamp(0, 2);
        world.cheered = game.int("signal_told", 0).max(0);
        world.knock = Knock::read(&game);
        world.aerial = Aerial::read(&game);
        world.lodge = Lodge::read(&game);
        world.afar = Afar::read(&game);
        world.skybook = word::Skybook::read(&game);
        world.echo = Echo::read(&game, world.blooms > 0);
        world.singer.dream = world.echo.song.read_dream(game.get("star_echo"));
        world.kitten_day = kitten::read_day(&game, world.land.seed);
        // Из этих разделов взято не всё.
        for (key, section) in [("world", file), ("game", game)] {
            if let Some(place) = rest.get_mut(key) {
                *place = section;
            }
        }
        guests::plain_uids(&mut rest);
        world.rest = rest;
        world.open_fair();
        world.start_day_recap();
        world.choose_task();
        world.step_neighbour(0.);
        world.restore_climbers();
        world.restore_night();
        world.receive_light();
        world.stash(refund);
        if let Some(story) = story {
            world.resume_chapter(story);
        }
        if world.is_beyond() {
            world.settle_quirk();
        }
        Ok(world)
    }

    /// Котик из записи: где стоял, что у него в рюкзаке, какие подарки на нём и что взято в прокате.
    fn read_cat(&mut self, saved: &Variant, player: Player) {
        self.gifts = Gifts::read(saved);
        self.rentals = rental::Rentals::read(saved);
        let traits = Traits::of(player.skills, self.gifts.worn);
        self.traits = Traits {
            auto_step: player.auto_step,
            ..self.rules.change(traits)
        };
        self.hero = read_hero(saved, self.spawn, &self.traits);
        self.doze.life_day = saved.int("life_day", -1);
        self.fountain_days = fountain::Days::read(saved);
        read_bag(saved, &mut self.bag);
        self.recycle_bag();
        // До этого счёта игра судила по бревну в рюкзаке.
        let once = self.bag.seen.contains(Item::LOG);
        self.chopped = saved.int("chopped", once.into());
    }

    /// Собрать мир на готовой земле. Высоты, вещи и герой пока как в новой игре.
    fn found(
        mut land: World,
        cells: Cells,
        clock: Clock,
        records: Vec<Variant>,
        player: Player,
    ) -> Self {
        let catalog = land.catalog();
        let terminals = land.terminals.iter().map(|terminal| terminal.cell);
        let lights = Lights::new(&catalog, cells.tiles(), &land.vents, terminals);
        let (buildings, mut beams) = restore_buildings(records, &catalog, &cells, &clock);
        // Открытые двери на луче ищут заново, даже если светить нечему.
        beams.mark_dirty();
        let mut backs = vec![0; WIDTH * HEIGHT].into_boxed_slice();
        for &(cell, code) in &land.backs {
            backs[index(cell)] = code;
        }
        let floor = i32::from(land.surface[land.camp.x as usize]) * 16;
        let spawn = Vec2::new(f64::from((land.camp.x - 4) * 16 + 8), f64::from(floor - 12));
        let wild = core::mem::take(&mut land.plants);
        // Яблоню двора генератор сажает последней.
        let yard_apple = land.has_yard.then(|| wild.len() - 1);
        land.tiles = Box::default();
        land.blocks.clear();
        land.machines.clear();
        let traits = Traits {
            auto_step: player.auto_step,
            ..Traits::of(player.skills, Perks::default())
        };
        let mut hero = Hero::new(spawn);
        hero.hp = traits.max_hp;
        let mut bag = Inventory::new(player.hotbar);
        bag.set_open(player.skills.bag_slots());
        let chance = land.seed ^ clock.seconds.to_bits() as i64;
        let (villagers, citizens) = folk::settle(&land);
        let critters = Critters::new(&land);
        Self {
            title: String::new(),
            backs,
            walls: land.surface,
            explored: vec![0; WIDTH * HEIGHT].into_boxed_slice(),
            scout: explore::Scout::default(),
            vista: false,
            plants: wild.into_iter().map(Plant::wild).collect(),
            yard_apple,
            chopping: None,
            chopped: 0,
            sower: Sower::default(),
            statue_look: None,
            sewn: Sewn::default(),
            brought: word::Brought::default(),
            greets: Greets::default(),
            tended: None,
            ores: Ores::default(),
            regrowth: None,
            drops: Drops::new(land.seed),
            rng: Rng::new(chance),
            paths: Paths::new(&catalog, cells.tiles()),
            phantoms: Vec::new(),
            ninjas: Vec::new(),
            stars: Vec::new(),
            squad: Squad::default(),
            giant: None,
            is_giant_called: false,
            kitten: None,
            kitten_day: None,
            wilds: Vec::new(),
            den: Den::default(),
            flasks: Vec::new(),
            balls: Balls::default(),
            thrown: 0,
            gossip: Gossip::default(),
            birds: Vec::new(),
            flock: Flock::default(),
            splash: Splash::default(),
            night: Night::new(chance),
            raid: Raid::default(),
            eruption: Eruption::default(),
            omens: Vec::new(),
            scenery: None,
            threat: Threat::new(chance),
            distracted: false,
            hero_light: Glimpse::default(),
            on_paper: false,
            grates: Vec::new(),
            gnawed: 0.0,
            ear: Ear::default(),
            loot: Vec::new(),
            graves: Vec::new(),
            grave_watch: None,
            fountain_flowers: 0,
            fountain_days: fountain::Days::default(),
            mates: Vec::new(),
            turn: None,
            warden: Warden::default(),
            uid: 0,
            hero,
            potions: Vec::new(),
            nose: Nose::default(),
            mix_pick: None,
            skills: player.skills,
            gifts: Gifts::default(),
            gift_news: Vec::new(),
            traits,
            visit: None,
            handled: None,
            tires: false,
            doze: Doze::default(),
            plight: None,
            paws: Paws::default(),
            denied: None,
            taken: None,
            taking: false,
            pulsing: false,
            key: Key::default(),
            reply: None,
            bag,
            hand: Stack::EMPTY,
            chest: None,
            team: Known::default(),
            spawn,
            catalog,
            home: land.seed,
            neighbour: crate::yard::Neighbour::new(land.camp),
            ledges: Ledges::of(&land),
            cable: Cableway::of(&land),
            lift: None,
            records: Records::default(),
            bests: Vec::new(),
            rentals: rental::Rentals::default(),
            rent_rules: RentRules::default(),
            voyage: Voyage::new(land.biome),
            sisters: Vec::new(),
            is_universe: false,
            far_friends: Vec::new(),
            outbox: Vec::new(),
            flown: None,
            welcome: Welcome::default(),
            woke: Default::default(),
            mission: None,
            laurels: Default::default(),
            diary: Diary::default(),
            focus: Focus::default(),
            recap: recap::Log::default(),
            calls: Calls::default(),
            memos: None,
            land,
            cells,
            buildings,
            placement: 0,
            events: Vec::new(),
            crew: Crew::default(),
            farms: Vec::new(),
            feast: None,
            fair: Fair::default(),
            purse: Purse::default(),
            waters: Waters::default(),
            critters,
            renewals: Vec::new(),
            said: Vec::new(),
            recited: Vec::new(),
            lessons: Lessons::default(),
            singer: Singer::default(),
            effort: Effort::default(),
            covered: Covered::default(),
            answer: Default::default(),
            guessed: f64::NEG_INFINITY,
            ghost: None,
            lead: Default::default(),
            since: None,
            entry: Variant::Nil,
            deaths: 0,
            roll_call: 0.0,
            talk: Default::default(),
            owners: Default::default(),
            blooms: 0,
            rainbow: Rainbow::default(),
            cards: Vec::new(),
            schemes: Vec::new(),
            host_cards: Vec::new(),
            tale: Tale::default(),
            rules: Rules::default(),
            solved: Solved::default(),
            city: CityHall::default(),
            chronicle: Chronicle::default(),
            print: None,
            fireworks: Vec::new(),
            fuse: Fuse::default(),
            roof: Roof::default(),
            book: Lands::default(),
            album: Lands::default(),
            secret: Secret::default(),
            villagers,
            marks: Default::default(),
            favors: [Favor::default(); NPCS.len()],
            lock_quest: 0,
            cheered: 0,
            knock: Knock::default(),
            aerial: Aerial::default(),
            lodge: Lodge::default(),
            afar: Afar::default(),
            skybook: word::Skybook::default(),
            parade: None,
            pal: None,
            cradle: None,
            visits: Default::default(),
            echo: Echo::default(),
            new_year: Default::default(),
            murra: Default::default(),
            is_idle: false,
            bell_only: false,
            citizens,
            beams,
            doors: Doors::default(),
            door_wait: 0.0,
            lights,
            beam_lights: Vec::new(),
            clock,
            unix: 0,
            rest: Variant::Nil,
        }
    }

    /// Взять из файла то, что в нём могло остаться от прежнего генератора: высоты, срез горы,
    /// лагерь, терминалы и вентиляцию. Их лампы игра после загрузки не переносит, они светят
    /// там, где их ставит нынешний генератор.
    fn restore_land(&mut self, file: &Variant) {
        let land = &mut self.land;
        if let Some(Variant::PackedInt32Array(rows)) = file.get("surface") {
            for (row, &saved) in land.surface.iter_mut().zip(rows) {
                *row = saved.clamp(0, HEIGHT as i32 - 1) as u8;
            }
        }
        self.spawn = point(file, "spawn_point").unwrap_or(self.spawn);
        land.camp = file.get("beacon_cell").and_then(cell).unwrap_or(land.camp);
        land.vents = file.list("vents").iter().filter_map(cell).collect();
        let chapters = file.get("terminal_chapters");
        if let Some(chapters) = chapters.and_then(Variant::as_dictionary) {
            let chapters = chapters.0.iter().filter_map(|(place, chapter)| {
                let chapter = u8::try_from(chapter.as_int()?).ok()?;
                Some((cell(place)?, chapter))
            });
            land.chapters = chapters.collect();
        }
        let terminals = file.list("terminals").iter().filter_map(cell);
        let chapter = |cell| land.chapters.iter().find(|(place, _)| *place == cell);
        let terminals = terminals.map(|cell| Terminal {
            cell,
            chapter: chapter(cell).map(|&(_, chapter)| chapter),
        });
        land.terminals = terminals.collect();
        // Сундука в небе больше нет — обломку висеть не над чем.
        let buildings = &self.buildings;
        let chest = |cell| {
            buildings
                .iter()
                .any(|b| b.cell == cell && b.chest.is_some())
        };
        land.sky_cache = land.sky_cache.take().filter(|cache| chest(cache.chest));
        self.cut_walls(file);
    }

    /// Верх задней стены: рельеф, а где гору срезал взрыв — срез, если он глубже (`World.wall_top`).
    fn cut_walls(&mut self, file: &Variant) {
        self.walls = self.land.surface;
        if let Some(Variant::PackedInt32Array(cut)) = file.get("sky_cut") {
            for &[x, y] in cut.as_chunks().0 {
                let wall = usize::try_from(x).ok();
                let wall = wall.and_then(|x| self.walls.get_mut(x));
                if let (Some(wall), 0..180) = (wall, y) {
                    *wall = y.max((*wall).into()) as u8;
                }
            }
        }
    }

    /// Шаг игры, когда котик один.
    pub fn play(&mut self, input: Input) {
        self.play_turn(&[input]);
    }

    /// Шаг игры вместе с игроками: едут гондолы, котики по очереди идут и работают лапами, вещи падают
    /// и летят к ним, ходят тени, птицы и ниндзя, скачут мячики, потом живёт мир. В Godot это тоже две
    /// половины кадра — физика и всё остальное. `inputs` — что сделал каждый, по местам.
    pub fn play_turn(&mut self, inputs: &[Input]) {
        self.play_step(inputs, false, |_| {});
    }

    /// В одиночной игре лепестками платят после работы лап, до подбора вещей с земли.
    /// Профиль хранит клиент. Обычный и сетевой шаги его не трогают.
    pub fn play_with_paws(&mut self, input: Input, after: impl FnOnce(&mut Self)) {
        self.play_step(&[input], false, after);
    }

    fn play_step(&mut self, inputs: &[Input], editing: bool, after: impl FnOnce(&mut Self)) {
        self.share_turn();
        self.forget_news();
        self.each_cat(|world| {
            world.recap.collect(world.uid, world.purse.earned);
            world.purse.earned = 0;
            world.jot_cash();
            world.bests.clear();
            world.potions.clear();
            world.solved = Solved::default();
            (world.denied, world.taken, world.tended) = (None, None, None);
            (world.reply, world.plight, world.lift) = (None, None, None);
            world.handled = None;
        });
        // Что выпало на этом шаге, полетит со следующего.
        let (lying, sacks) = (self.drops.list.len(), self.loot.len());
        let flying = Flying {
            stars: self.stars.len(),
            flasks: self.flasks.len(),
            splash: !self.splash.is_idle(),
        };
        let balls = self.balls.born;
        self.run_cabins();
        self.watch_goals();
        for who in 0..self.players() {
            self.pass_turn(who);
            self.act(inputs.get(who).copied().unwrap_or_default(), editing);
        }
        self.share_turn();
        after(self);
        self.offstage(editing, |world| world.move_things(lying, sacks));
        self.move_foes(flying, editing);
        self.offstage(editing, |world| world.move_balls(balls));
        self.mind_friends(inputs);
        self.live(editing);
        self.wait_home();
    }

    /// Пока котик рисует мир, на карте его нет. Вещи теряют его из виду, как при входе в дом: иначе уже
    /// притянутые улетели бы за ним за верхнюю границу. Мячик его не задевает, и соседи не зовут играть.
    fn offstage(&mut self, editing: bool, act: impl FnOnce(&mut Self)) {
        let indoors = self.hero.indoors;
        self.hero.indoors |= editing;
        act(self);
        self.hero.indoors = indoors;
    }

    /// Ход котика, которому достались поля мира.
    fn act(&mut self, input: Input, editing: bool) {
        self.distracted = input.busy;
        let lead = core::mem::take(&mut self.lead);
        if !editing {
            self.note_way(input.keys);
            let was_up = self.rest_roofs();
            self.walk(input);
            self.watch_roofs(was_up);
        }
        self.pulsing &= input.pulse;
        let (x, y) = cell_of(input.hands.at);
        if editing || self.hero.is_dead() {
            self.paws.events.clear();
        } else if self.hero.nap.is_some() {
            self.stir(input.keys);
        } else if self.hero.is_shaped() {
            self.rest_paws(input);
        } else {
            let is_away = self.ride(Cell { x, y }, input.touch) || self.visit_room(input);
            // Салют можно пустить и из гондолы.
            self.light_rocket(input);
            if !is_away {
                self.use_paws(input, lead);
            }
        }
    }

    /// Вещи падают и летят к котикам. Двигаются только первые `lying` вещей и `sacks` мешков, остальное
    /// выпало на этом шаге.
    fn move_things(&mut self, lying: usize, sacks: usize) {
        let fresh = self.drops.list.split_off(lying);
        let heirs = self.heirs();
        let Self {
            drops,
            catalog,
            cells,
            uid,
            hero,
            bag,
            traits,
            mates,
            ..
        } = self;
        let own = Taker {
            uid: *uid,
            hero,
            bag,
            traits,
        };
        let mut takers = mates::takers(own, mates);
        let refused = drops.step(catalog, cells, &mut takers, &heirs, STEP);
        self.drops.list.extend(fresh);
        for (who, owner) in refused {
            self.tell_waiting(who, owner);
        }
        self.each_cat(|world| {
            world.open_boxes();
            world.find_sky_note();
        });
        self.step_loot(sacks);
        self.each_cat(|world| {
            world.count_feathers();
            world.hear_loot();
        });
    }

    /// Всё, что котик делает лапами: бьёт, рубит, копает, строит, нажимает E и X.
    fn use_paws(&mut self, mut input: Input, lead: ghost::Lead) {
        // Пока открыто окно, Player._handle_input скрывает прицел и пропускает
        // _pointer_actions. Время креста не идёт, события прошлого шага не повторяем.
        if input.busy {
            self.paws.aim = None;
            self.paws.events.clear();
            return;
        }
        self.lead_hand(lead, &mut input.hands);
        self.use_hands(input);
        let sneezed = if input.pulse && !self.pulsing {
            self.pulse()
        } else {
            None
        };
        let held = core::mem::replace(&mut self.taking, input.take);
        let taken = if input.take && !held {
            self.take_from(input.hands.at)
        } else {
            None
        };
        self.singer.pointer = input.hands.at;
        let aim = self.aim_cell(input.hands.at);
        self.catch_critter(aim, input.touch);
        let reply = self.press_key(aim, input.touch, input.points);
        self.reply = reply.or(taken).or(sneezed);
        if let Some(Reply::Taken(taken)) = self.reply {
            self.taken = Some(taken);
        }
    }

    /// Кнопки мыши: бьёт, рубит, копает и пускает в ход вещь из лапы (`Player._pointer_actions`).
    fn use_hands(&mut self, input: Input) {
        if self.slash(input) {
            self.with_land(|land, hero, _, paws, _| paws.strike(land, hero, input.hands.at, STEP));
        } else if !self.chop_by_hand(input.hands) {
            self.with_land(|land, hero, bag, paws, traits| {
                paws.step(land, hero, bag, traits, input.hands, STEP);
            });
            self.scatter();
            self.note_paws();
            self.note_blocks();
            self.note_cubes();
            self.hear_paws();
            self.denied = self.use_held(input).err();
        }
    }

    /// Положить на землю то, что выкопали лапы, и посчитать добычу: по ней идут цели сигнала.
    fn scatter(&mut self) {
        let mined = self.paws.events.iter().filter_map(|event| match event {
            Event::Broken { tile, .. } => Some(self.catalog.drop(*tile)),
            _ => None,
        });
        let ores = mined.clone().filter(|item| ORES.contains(item)).count();
        let mined = mined.count();
        if mined > 0 && !self.builds_freely() {
            self.count("stats_mined", mined as i64);
            self.count("stats_ore", ores as i64);
        }
        for event in &self.paws.events {
            let &Event::Dropped { stack, at } = event else {
                continue;
            };
            self.drops.toss(stack, at);
            if ORES.contains(&stack.item) && self.rng.chance(self.traits.luck) {
                // «Котячья удача»: в руде лежала вторая.
                self.drops.toss(stack, at.offset(0.0, -4.0));
            }
        }
    }

    /// Лапы нажали на постройку, которая крутится, или держат то, что применяет не их клетка: постройку,
    /// семечко, зелье, звёздочку, склянку или мячик.
    fn use_held(&mut self, input: Input) -> Result<(), Denial> {
        for event in &self.paws.events {
            match *event {
                Event::Rinsed { cell: (x, y) } => {
                    self.rinse(Cell { x, y });
                    return Ok(());
                }
                Event::Turned { cell: (x, y) } => {
                    let building = self.building_at(Cell { x, y });
                    return building.map_or(Ok(()), |i| self.turn(i));
                }
                Event::Foreign { cell: (x, y), item } => {
                    let cell = Cell { x, y };
                    match self.catalog.item(item).place {
                        Use::Throw(Throw::Star) => {
                            self.throw_star(input);
                            return Ok(());
                        }
                        Use::Throw(Throw::Flask) => {
                            self.throw_flask(input);
                            return Ok(());
                        }
                        Use::Throw(Throw::Ball) => {
                            self.throw_ball(input);
                            return Ok(());
                        }
                        Use::Wave(_) => {
                            self.wave_held();
                            return Ok(());
                        }
                        _ => {}
                    }
                    if LightThread::from_petal(item).is_some() {
                        return Ok(());
                    }
                    if item == Item::CURE_CANDY {
                        self.eat_cure();
                        return Ok(());
                    }
                    if item == Item::GONDOLA {
                        self.hang_held(cell);
                        return Ok(());
                    }
                    if item == Item::BUCKET_FISH {
                        self.release_fish(cell);
                        return Ok(());
                    }
                    return if PlantKind::from_seed(item).is_some() {
                        self.sow_held(cell)
                    } else {
                        self.build_held(cell)
                    };
                }
                _ => {}
            }
        }
        Ok(())
    }

    /// Клавиша X в точке `at`: забрать постройку или гондолу, а если их там нет — взять в лапы
    /// могилку. Ту, что уже в лапах, поставить.
    fn take_from(&mut self, at: Vec2) -> Option<Reply> {
        let cell = self.aim_cell(at);
        if at.distance_to(self.hero.position) > REACH {
            return self.reach_for_grave(cell);
        }
        let reply = self.put_grave(cell);
        if reply.is_some() {
            return reply;
        }
        let Some(i) = self.building_at(cell) else {
            self.taken = self.take_cabin(cell);
            let is_done = self.taken.is_some() || self.lift == Some(Lift::Ridden);
            return if is_done { None } else { self.lift_grave(cell) };
        };
        match self.pick_up(i) {
            Ok(taken) => self.taken = Some(taken),
            Err(denial) => self.denied = Some(denial),
        }
        None
    }

    /// Израсходовать вещь, которую поставили или посадили (`Player._spend_hand`). В новом мире она остаётся в лапе.
    /// Еда, ремонт и заправка тратят свой запас даже в мастерской.
    fn spend_placed(&mut self) {
        if !self.builds_freely() {
            self.bag.spend_held();
        }
    }

    /// Дать котику мир под лапы. Чего не видно по клеткам, отвечают постройки и генератор.
    fn with_land<T>(
        &mut self,
        act: impl FnOnce(&mut Land, &mut Hero, &mut Inventory, &mut Paws, &Traits) -> T,
    ) -> T {
        let done = self.touch_land(act);
        self.notice();
        done
    }

    /// То же, но о клетках, которые сменились, мир ещё не знает.
    fn touch_land<T>(
        &mut self,
        act: impl FnOnce(&mut Land, &mut Hero, &mut Inventory, &mut Paws, &Traits) -> T,
    ) -> T {
        let building = |x, y| self.buildings.iter().find(|b| b.cell == Cell { x, y });
        let soiled = self.rinse_cells();
        let yards = self.yards();
        let yard = |x, y| yards.owner(Cell { x, y }).is_some();
        let (shut, waters, lakes) = (self.shut_ponds(), &self.waters, &self.land.lakes);
        let mission = self.mission.as_ref();
        let is_rock = |x, y| mission.is_some_and(|mission| mission.is_rock(x, y));
        let mut land = Land {
            workshop: self.is_workshop(),
            free: self.builds_freely(),
            catalog: &self.catalog,
            cells: &mut self.cells,
            sheath: &mut self.backs,
            built: &|x, y| building(x, y).is_some(),
            turns: &|x, y| building(x, y).is_some_and(Building::turns),
            guarded: &|x, y| yard(x, y) || self.land.is_protected(x, y) || is_rock(x, y),
            yard: &yard,
            vent: &|x, y| self.land.vents.contains(&Cell { x, y }),
            soiled: &|x, y| soiled.contains(&Cell { x, y }),
            pond: &|cells, x, y| waters.keeper(&shut, lakes, cells, Cell { x, y }).is_some(),
        };
        let (hero, bag, paws) = (&mut self.hero, &mut self.bag, &mut self.paws);
        act(&mut land, hero, bag, paws, &self.traits)
    }

    /// Один шаг мира без игрока, 1/60 секунды. Тени и ниндзя в нём появляются, но стоят на месте.
    pub fn step(&mut self) {
        self.share_turn();
        self.forget_news();
        self.live(false);
    }

    /// Новости прошлого шага уже рассказаны.
    fn forget_news(&mut self) {
        self.omens.clear();
        self.scenery = None;
        self.rainbow.events.clear();
        self.fireworks.clear();
        self.voyage.events.clear();
        self.each_cat(|world| {
            world.hush();
            world.hero.feats = Feats::default();
            world.said.clear();
            world.recited.clear();
            world.gift_news.clear();
        });
    }

    /// Порядок — как в кадре Godot: могилки, разведка, решётки, лучи, лава, вода, часы, птицы, Большой
    /// Мур, дикие черви, ниндзя, котёнок, скелет, вулкан, салют, стук снизу, хроника, ярмарка, рыба, склад, ночь, жители,
    /// растения, задание дня, живность озёр, постройки, призраки схем, глава кампании, лапа в озере.
    fn live(&mut self, editing: bool) {
        self.tend_graves();
        self.each_cat(Self::explore);
        self.gnaw_grates();
        if self.door_wait > 0.0 {
            self.door_wait -= STEP;
            if self.door_wait <= 0.0 {
                self.move_doors();
            }
        }
        self.clock_beams(self.clock.seconds);
        self.settle_beams();
        self.cells.step();
        self.notice();
        if self.clock.step() {
            self.dawn(true);
        }
        self.wake_cat();
        // В главе кампании никто не приходит сам, на звезде живёт один котёнок, а в новом мире все уже в сборе.
        if !self.is_story() && !self.is_beyond() {
            self.call_birds();
            self.call_giant();
            self.tend_wilds();
            self.call_ninjas();
            self.call_kitten();
            self.each_cat(Self::find_skeleton);
        }
        self.step_volcano(STEP, editing);
        self.salute_hall();
        self.tend_knock();
        self.tend_aerial();
        self.tend_lodge();
        self.tend_pal();
        self.tend_cradle();
        self.tend_visits();
        self.tend_guest();
        self.note_guests();
        self.tend_fair();
        self.grow_fish();
        self.tend_signal();
        self.hold_signal();
        self.step_seven();
        self.step_lumin();
        self.tend_words();
        self.tend_parade();
        self.step_new_year();
        self.step_murra();
        self.tend_voyage();
        self.watch_night();
        self.offstage(editing, Self::move_folk);
        self.move_neighbour();
        self.tend_plants();
        self.regrow_ores();
        self.tend_task();
        self.move_critters();
        self.work();
        self.step_ghosts();
        if !editing && self.land.volcano.is_some() {
            for i in 0..self.omens.len() {
                if let Omen::Blast { cell, radius } = self.omens[i] {
                    let atomic = radius > crate::catalog::balance::DYNAMITE_RADIUS;
                    self.volcano_blast(cell, radius, atomic);
                }
            }
        }
        self.drop_rocket();
        self.fade_trail();
        self.tend_mission();
        self.light_column();
        self.tend_echo();
        self.hear_omens();
        self.run_feast();
    }

    /// Сменить клетку. Жидкости, свет, лучи и постройки под открытым небом узнают об этом сами.
    pub fn set_tile(&mut self, x: i32, y: i32, tile: u8) {
        self.cells.set_tile(x, y, tile);
        self.notice();
    }

    /// Вылить воду (`World.pour_fluid`). Возвращает, сколько порций ушло из ведра.
    pub fn pour(&mut self, x: i32, y: i32, amount: i32) -> i32 {
        let poured = self.cells.pour(x, y, amount);
        self.notice();
        poured
    }

    /// Рассказать о сменившихся клетках тем, кто от них зависит.
    pub(crate) fn notice(&mut self) {
        for i in self.cells.take_changed() {
            let cell @ Cell { x, y } = place(i as usize);
            let tile = self.cells.tile(x, y);
            self.lights.set_tile(x, y, tile);
            self.paths.set_tile(x, y, tile);
            self.beams.mark_dirty();
            self.look_up(x);
            let grate = self.grates.iter().position(|&(other, _)| other == cell);
            match (grate, Tile(tile) == Tile::VENT_GRATE) {
                (None, true) => self.grates.push((cell, GRATE_HP)),
                (Some(i), false) => drop(self.grates.remove(i)),
                _ => {}
            }
        }
        for i in self.cells.take_cooled() {
            self.hear_lava(place(i as usize));
        }
    }

    /// Такты лучей и связанных с ними построек до указанной секунды мира.
    pub fn clock_beams(&mut self, seconds: f64) {
        if let Some(ticks) = self.beams.ticks(seconds, self.cells.tiles()) {
            self.strike_pianos();
            for tick in ticks {
                self.watch_lamps();
                self.print_screens(tick);
            }
            self.start_consoles();
        }
    }

    /// Перестроить лучи, если рядом что-то изменилось: их свет ложится в клетки, двери
    /// на луче открываются и закрываются (`World._beams_tick`).
    pub fn settle_beams(&mut self) {
        if !self.beams.is_dirty() {
            return;
        }
        let before = self.beams.changed();
        self.beams.rebuild(self.cells.tiles(), self.cells.solids());
        self.note_orders();
        if self.beams.changed() != before {
            self.light_beams();
            self.feed_cores();
        }
        self.receive_light();
        self.move_doors();
    }

    /// Открыть двери, в которые бьёт луч, и закрыть остальные (`World.update_light_doors`).
    fn move_doors(&mut self) {
        // Дверь не прихлопнет того, кто стоит в проёме, будь то и тень или ниндзя.
        let foes: Vec<Vec2> = self.foes().collect();
        let cats = self.cats().filter(|hero| !hero.is_dead());
        let cats: Vec<Hero> = cats.copied().collect();
        let busy = |cell| {
            const GAP: Vec2 = Vec2 { x: 14.0, y: 14.0 };
            const FOE: Vec2 = Vec2 { x: 12.0, y: 16.0 };
            let Cell { x, y } = place(cell);
            let corner = Vec2::new(f64::from(x * 16 + 1), f64::from(y * 16 + 1));
            let stands = |&at: &Vec2| overlap((at - FOE * 0.5, FOE), (corner, GAP));
            let mut cats = cats.iter();
            cats.any(|hero| hero.touches(corner, GAP.x)) || foes.iter().any(stands)
        };
        let lit = self.beams.lit_doors();
        let changes = self.doors.update(lit, self.cells.tiles(), busy);
        self.door_wait = if self.doors.is_waiting() {
            DOOR_RETRY
        } else {
            0.0
        };
        let openers = self.beams.openers().to_vec();
        for (cell, tile) in changes {
            let Cell { x, y } = place(cell);
            self.set_tile(x, y, tile);
            self.hear_door(Cell { x, y }, Tile(tile));
            // Врата за озером — за дверь, которую открыл свой луч.
            for (_, source) in openers.iter().filter(|(door, _)| *door == cell) {
                self.credit_door(cell, *source);
            }
        }
    }

    /// Каждая клетка сильного луча светит сама (`World._apply_beam_lights`).
    fn light_beams(&mut self) {
        for light in self.beam_lights.drain(..) {
            self.lights.remove(light);
        }
        for (&cell, light) in self.beams.light() {
            let power = match light.strong {
                0 => continue,
                WHITE => BEAM_LIGHT_WHITE,
                _ => BEAM_LIGHT,
            };
            let Cell { x, y } = place(cell);
            let light = Light::in_cell(x, y, BEAM_LIGHT_RADIUS, power);
            self.beam_lights.push(self.lights.add(light));
        }
    }
}

fn read_grates(file: &Variant) -> Vec<(Cell, f64)> {
    let grates = file.get("vents_sealed").and_then(Variant::as_dictionary);
    let grates = grates.into_iter().flat_map(|grates| &grates.0);
    grates
        .filter_map(|(at, hp)| Some((cell(at)?, hp.as_float()?)))
        .collect()
}

fn village_mode(place: Place) -> i64 {
    match place {
        Place::Surface => 0,
        Place::Sky => 1,
        Place::Deep => 2,
    }
}

fn restore_cells(catalog: &Catalog, file: &mut Variant) -> Cells {
    let queue: Vec<_> = match file.take("fluid_queue") {
        Variant::PackedInt32Array(queue) => queue.into_iter().map(|i| i as u32).collect(),
        _ => Vec::new(),
    };
    let timer = file.float("fluid_timer", 0.0);
    let mut water = layer(file, "fluid");
    water
        .iter_mut()
        .for_each(|level| *level = (*level).min(WATER_FULL));
    Cells::restore(catalog, layer(file, "tiles"), water, &queue, timer)
}

/// Фон записан только там, где он есть: x и y по два байта, код и пустой байт. До третьей версии
/// файла на x и y было по байту (`World.sheath_load`).
fn restore_backs(file: &Variant, is_wide: bool) -> Box<[u8]> {
    let mut backs = vec![0; WIDTH * HEIGHT].into_boxed_slice();
    let saved = file.get("sheath").and_then(Variant::as_bytes);
    let saved = saved.unwrap_or_default();
    let mut put = |x: u16, y: u16, code: u8| {
        let (x, y) = (usize::from(x), usize::from(y));
        if x < WIDTH && y < HEIGHT {
            backs[y * WIDTH + x] = code;
        }
    };
    if is_wide {
        for &[x0, x1, y0, y1, code, _] in saved.as_chunks().0 {
            put(
                u16::from_le_bytes([x0, x1]),
                u16::from_le_bytes([y0, y1]),
                code,
            );
        }
    } else {
        for &[x, y, code, _] in saved.as_chunks().0 {
            put(x.into(), y.into(), code);
        }
    }
    backs
}

/// Поставить постройки (`Save._place_machines`). Снятых с производства видов здесь нет.
fn restore_buildings(
    records: Vec<Variant>,
    catalog: &Catalog,
    cells: &Cells,
    clock: &Clock,
) -> (Vec<Building>, Beams) {
    let open = |Cell { x, y }| (0..y).all(|y| !cells.solid(cells.tile(x, y)));
    let mut taken = BTreeSet::new();
    let mut buildings = Vec::new();
    let mut beams = Beams::default();
    for record in records {
        let building = Building::read(record, catalog, open);
        let Some(building) = building.filter(|b| taken.insert(b.cell)) else {
            continue;
        };
        let sunny = clock.is_sunny() && open(building.cell);
        let device = building.device(sunny);
        beams.place(index(building.cell), building.dir(), device);
        buildings.push(building);
    }
    (buildings, beams)
}

/// Забрать слой карты. Его размер уже проверил [`LegacySave::grid`].
fn layer(file: &mut Variant, key: &str) -> Box<[u8]> {
    match file.take(key) {
        Variant::PackedByteArray(cells) => cells.into(),
        _ => Box::default(),
    }
}

/// Место клетки в слоях карты.
fn index(Cell { x, y }: Cell) -> usize {
    y as usize * WIDTH + x as usize
}

/// Клетка по её месту в слоях карты.
fn place(index: usize) -> Cell {
    Cell {
        x: (index % WIDTH) as i32,
        y: (index / WIDTH) as i32,
    }
}

/// Клетка внутри мира.
fn cell(saved: &Variant) -> Option<Cell> {
    match *saved {
        Variant::Vector2i([x, y]) => inside(x.into(), y.into()),
        _ => None,
    }
}

fn inside(x: i64, y: i64) -> Option<Cell> {
    let fits = (0..WIDTH as i64).contains(&x) && (0..HEIGHT as i64).contains(&y);
    fits.then_some(Cell {
        x: x as i32,
        y: y as i32,
    })
}

fn point(saved: &Variant, key: &str) -> Option<Vec2> {
    match saved.get(key) {
        Some(&Variant::Vector2([x, y])) => Some(Vec2 { x, y }),
        _ => None,
    }
}

fn item(id: i64) -> Item {
    let known = u16::try_from(id).ok().map(Item);
    known
        .filter(|item| usize::from(item.0) < Item::COUNT)
        .unwrap_or(Item::NONE)
}

fn stack_of(id: i64, count: i64, dna: i64) -> Stack {
    let item = item(id);
    let count = u32::try_from(count).unwrap_or(0);
    Stack::with_dna(item, count, plant::seed_memory(item, dna))
}

/// Ячейка рюкзака, сундука или мешка: номер, сколько и, если это семечко с памятью, ДНК.
fn stack(saved: &Variant) -> Stack {
    let number = |i| {
        let numbers = saved.as_array()?;
        Variant::as_int(numbers.get(i)?)
    };
    match (number(0), number(1)) {
        (Some(id), Some(count)) => stack_of(id, count, number(2).unwrap_or(0)),
        _ => Stack::EMPTY,
    }
}
