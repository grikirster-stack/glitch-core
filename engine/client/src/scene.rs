//! Мир на экране: игрок водит котика, копает и строит, остальное живёт само. Как он выглядит —
//! в `paint.rs`, что нарисовано поверх — в `hud.rs`, окно рюкзака — в `bag.rs`, куда мир
//! пишется — в `worlds.rs`.
mod aerial;
mod aim;
mod aloud;
mod atom;
mod bag;
mod balls;
mod beasts;
mod bell;
mod birds;
mod cable;
mod climb;
mod clock;
mod cradle;
mod crew;
mod deeds;
mod discovery;
mod echo;
mod editor;
mod fair;
mod fauna;
mod finale;
mod fish;
mod flasks;
mod flight;
mod fly;
mod folk;
mod friends;
mod ghost;
mod giant;
mod grove;
mod guest;
mod heading;
mod hints;
mod hud;
mod hurts;
mod indoors;
mod interference;
mod keeper;
mod keepsake;
mod kitten;
mod knock;
mod letters;
mod light;
mod links;
mod lodge;
mod lore_words;
mod lumin;
mod minimap;
mod name;
mod newyear;
mod ninja;
mod now;
mod pages;
mod paint;
mod pal;
mod party;
mod peek;
mod playlet;
mod preview;
mod probe;
mod raid;
mod rainbow;
mod react;
mod recap;
mod rest;
mod rocket;
mod seven;
mod show;
mod sight;
mod ski;
mod story;
mod street;
mod stretch;
mod talk;
mod tap;
mod team;
#[cfg(test)]
mod tests;
mod theater;
mod thread;
mod touch;
mod tune;
mod twin;
mod wilds;
mod wings;
mod words;
mod worms;
mod yard_friend;
mod zoom;
pub(crate) use words::color;

use crate::{
    keys::Labels,
    narrator::Rank,
    pad::Pad,
    screen::{Device, Frame, STAGE},
    text, Action,
};
use bag::{
    Advisor, Board, Chant, ChatPanel, ClockworkPanel, Clues, Heard, Journal, Logbook, Lookout,
    NeuronPanel, Pause, Postcard, Pressed, Sample, SchemeBook, SchemePage, Score, ScreenPanel,
    Shelf, Station, Storybook, Surprise, Whom, Window,
};
pub(crate) use bag::{Parcel, Photo, Sending, Wish, SEND, WRITES};
use climb::Climb;
use crew::Zones;
use fauna::Fauna;
pub(crate) use finale::Hello;
use indoors::Indoors;
use letters::Paper;
use links::Bonds;
use mur_glitch_core::{
    art::{pal::BEAM, SIZE},
    body::{cell_of, center, Space},
    canvas::{Canvas, Rect},
    cat::{patch::Sewn, Gait, Look},
    catalog::{balance::LAUNCHER_HEIGHT, ItemSet},
    clockwork::{cards::Card, tasks::Solved},
    discovery::{Discovery, Mode},
    drops,
    firework::Fireworks,
    fog::Fog,
    hero::{self, Hurt, Keys},
    keymap::Keymap,
    lore::Comfort,
    math::Vec2,
    minimap::Minimap,
    nap::Doze,
    notes::{Feed, Layout},
    paws::{self, Hands, REACH},
    reactions::Reactions,
    rocket::Steam,
    scheme::Scheme,
    sky::Sky,
    sound::{Cue, Sound},
    space::Space as Stars,
    sparks::Sparks,
    terrain::{self, Biome, Lands},
    view::View,
    weather::Weather,
    world::{
        Command, Deed, FarmEvent, Favor, FountainReply, GameWorld, Input, Lift, Omen, Pace, Picked,
        Plight, Rental, Reply, Secret, StatueReply, Target, NPCS, STEP, WELCOMED,
    },
    worldgen::Cell,
};
use std::cell::RefCell;
use std::collections::BTreeMap;
use std::rc::Rc;
#[cfg(test)]
pub(crate) use story::tests::Trip;
pub(crate) use tune::Order;

use light::{Light, Material};
use now::Now;
pub(crate) use paint::Gallery;
use paint::Stones;
use party::{Outing, Party, Wires};
use rest::{Respite, Slumber};
use ski::Skis;
use story::Story;
use street::Sights;
use touch::Fingers;

/// Строк для развёрнутого сообщения в горизонтальном кадре.
const FULL_ROWS: usize = 3;
/// Скорость, с которой камера догоняет героя (`position_smoothing_speed`).
const FOLLOW: f64 = 9.;
/// После ушиба камера трясётся столько секунд и не дальше стольких точек.
const SHAKE: f64 = 0.22;
const SHAKE_FAR: f64 = 4.;
/// Столько секунд помним, что котика ударила тень.
const BITTEN: f64 = 4.;

/// Что делает палец на мире. У мыши на это две кнопки.
#[derive(Clone, Copy, PartialEq, Eq)]
enum Tool {
    Dig,
    Build,
}

/// Мышь на мире.
#[derive(Clone, Copy, Debug, Default)]
pub(crate) struct Press {
    /// Точка кадра.
    pub at: (i32, i32),
    /// Левая кнопка: копать и бить.
    pub main: bool,
    /// Правая: ставить.
    pub second: bool,
    /// Правая держит клавишу E: у ядра, терминала и помятой постройки.
    pub hold: bool,
    /// Левый и правый стик геймпада. Его курки — те же кнопки мыши.
    pub lean: Vec2,
    pub gaze: Vec2,
}

pub(crate) struct Scene {
    gallery: Rc<Gallery>,
    world: GameWorld,
    /// Друзья. Без них игра одиночная.
    party: Option<Party>,
    /// Котик летит [из дома в гости](party), и каким проводом игра стучится туда.
    outing: Option<Box<Outing>>,
    wires: Wires,
    show: show::Audience,
    recap: recap::Recap,
    look: Look,
    view: View,
    gait: Gait,
    /// Левый верхний угол кадра в пикселях мира.
    camera: (f64, f64),
    /// Во сколько раз мир в кадре крупнее обычного.
    zoom: zoom::Zoom,
    /// Мир в своих точках: отсюда его растягивают на кадр.
    lens: RefCell<Vec<u32>>,
    editor: Option<editor::Editor>,
    /// Мазки остаются при прогулке по этой карте до смены края или загрузки.
    walking_history: Option<Box<mur_glitch_core::editor::stroke::History>>,
    pub(crate) sketches: mur_glitch_core::editor::sketches::Album,
    /// Размер кадра и поля, которые закрыл вырез.
    shape: Frame,
    device: Device,
    /// Язык игрока. Мир и сеть говорят по-русски, а переводит экран.
    pub(crate) lang: crate::tr::Lang,
    /// Куда игрок переставил клавиши.
    keys: Keymap,
    /// Громкость, от 0 до 3.
    sound: u8,
    /// Настройка «Читать вслух». Без звука голос всё равно молчит.
    reads_aloud: bool,
    /// Настройка «Вибрация»: вздрагивает ли телефон, когда снизу стучат.
    vibrates: bool,
    /// Настройка «Музыка»: поют ли имена.
    is_musical: bool,
    /// Экран в руках: буквы и кнопки окон крупнее, чем на мониторе.
    phone: bool,
    pad: Pad,
    fingers: Fingers,
    tool: Tool,
    /// Где последний раз видели мышь, а в окне — и палец. Точка кадра.
    pointer: (i32, i32),
    /// Куда наклонён правый стик геймпада и нажат ли курок удара.
    gaze: Vec2,
    strikes: bool,
    /// Где палец просит нажать X: забрать постройку, взять могилку или поставить её.
    taking: Option<Vec2>,
    /// Нажали импульс.
    pulse: bool,
    /// Вещь, на которую нажали пальцем или правой кнопкой.
    tapped: tap::Tapped,
    /// Чем игрок показывает на вещи комнаты: мышью или лапами.
    mouse: indoors::Mouse,
    /// Клавишу E держали на прошлом шаге.
    using: bool,
    /// Клавишей E закрыли окно. Пока её не отпустят, она больше ничего не значит.
    muted: bool,
    window: Window,
    /// Список вещей: образцы тележки и верстака или заказ ящика. И окна доски склада и телескопа.
    sample: Option<Sample>,
    neuron: Option<NeuronPanel>,
    clockwork: Option<ClockworkPanel>,
    /// Свои перфокарты и решённые задачки заводного котика. В профиль их записывает [`App`](crate::App).
    pub(crate) cards: Vec<Card>,
    pub(crate) solved: Solved,
    display: Option<ScreenPanel>,
    chat_panel: Option<ChatPanel>,
    /// Последний режим табло помним и после закрытия окна.
    display_dots: bool,
    board: Option<Board>,
    /// Доска улик у антенны.
    clues: Option<Clues>,
    /// Ноты песни, которую складывают имена, открытка для друга и своя сказка.
    score: Option<Score>,
    postcard: Option<Postcard>,
    /// Альбом истории и что в него пора снять. Сам альбом держит [`App`](crate::App): он один на все миры.
    pub(crate) album: crate::album::Shared,
    keepsakes: keepsake::Keepsakes,
    storybook: Option<Storybook>,
    lookout: Option<Lookout>,
    /// Круг голосов: имя для звезды или песня для её котёнка.
    chant: Option<Chant>,
    /// Пульт станции главы и путевой журнал.
    station: Option<Station>,
    logbook: Option<Logbook>,
    story: Story,
    journal: Option<Journal>,
    /// На какой полке журнал закрыли и сколько страниц в нём тогда было: прибавились — он откроется на новой.
    shelf: Shelf,
    read_pages: usize,
    /// Сколько записок было в журнале шаг назад: прибавилась — над котиком вылетает листочек.
    read_notes: usize,
    /// Тетрадь схем и страница, на которой её закрыли.
    schemes: Option<SchemeBook>,
    scheme_page: SchemePage,
    /// Страницы советов, на которых тетрадь уже открывалась сама: второй раз она остаётся там, где её закрыли.
    scheme_advised: Vec<usize>,
    /// Строка в ленте о совете двору.
    advisor: Advisor,
    /// Свои схемы. В профиль их тоже записывает [`App`](crate::App).
    pub(crate) own_schemes: Vec<Scheme>,
    /// Листок над терминалом, который только что прочли, и открытка, которая придёт следом.
    paper: Option<Paper>,
    mailbox: letters::Mailbox,
    aloud: aloud::Aloud,
    pause: Option<Pause>,
    /// Кнопка окна, которая ещё светится после нажатия.
    pressed: Option<Pressed>,
    surprise: Surprise,
    /// Какие зоны копилок сейчас видны и чьи стрелки к сундукам.
    zones: Zones,
    bonds: Bonds,
    /// Где в мире таблички над постройками и имена работников.
    tags: Vec<Rect>,
    /// Очередь и её строки над быстрым рядом. Переносы меняются только при смене сообщений.
    notes: Feed,
    lines: Layout,
    pub(crate) discovery: Discovery,
    /// Заглавие части истории, которая только что началась.
    heading: heading::Headings,
    reveal: finale::Reveal,
    pub(crate) seen: finale::Seen,
    /// Подсказка появляется только при первом взлёте.
    fly_told: bool,
    color_marks: bool,
    less_glitch: bool,
    /// «Чат» в настройках этого устройства и кого игрок не слушает: номер профиля и ник.
    chat: mur_glitch_core::chat::Mode,
    unheard: BTreeMap<i64, String>,
    /// Правила игры по сети он уже прочёл.
    knows_rules: bool,
    /// Своя роща из профиля и из своего ли она мира ([`grove`]).
    own_grove: mur_glitch_core::echo::song::Song,
    own_grove_home: bool,
    /// Своя сказка для театра, тоже из профиля.
    own_tale: mur_glitch_core::theater::OwnTale,
    /// Новые имена своей рощи для профиля: их записывает игра.
    pub(crate) grove_news: Option<mur_glitch_core::godot::Variant>,
    /// Через сколько секунд в гостях сказать о своей роще. `None` — уже сказали или не в гостях.
    grove_hello: Option<f64>,
    interference: interference::Signals,
    /// Своё из Ателье. В общем мире на котике то, что пустил туда хозяин: [`Scene::own_sewn`].
    pub(crate) sewn: Sewn,
    /// Видна ли на этом экране чужая вышивка и чью игрок скрыл по одному.
    shows_drawings: bool,
    hidden: BTreeMap<i64, String>,
    sewing: mur_glitch_core::world::Sewing,
    beads: paint::Beads,
    /// Вспышка ушиба на весь кадр, от 1 до 0.
    flash: f64,
    /// Сколько ещё секунд камера трясётся и мы помним об ударе тени.
    shake: f64,
    bitten: f64,
    /// Как котик лежит и слипаются ли у него глазки.
    doze: Doze,
    /// Чем он отвечает на удар, купание, рыбку и музыку.
    reactions: Reactions,
    /// Что ему скажут, когда он выбьется из сил, и экран с этими словами.
    comfort: Comfort,
    /// Места, записки и подсказки писем семёрки на языке игрока: ими заменяют русские в строках ядра.
    lore_words: lore_words::LoreWords,
    respite: Option<Respite>,
    /// Что котику снится.
    slumber: Slumber,
    /// До какого дня котик дожил в лучшей из прежних игр с одной жизнью.
    lived_best: i64,
    /// Уже говорили, что ночь не проспать.
    told_night: bool,
    /// О чём телескоп уже рассказал.
    heard: Heard,
    /// Котик уже ездил в гондоле и знает, как из неё выйти.
    has_ridden: bool,
    /// И уже черпал воду ведром и склянкой.
    has_scooped: bool,
    has_filled: bool,
    /// Сколько секунд ещё ждём, не зашипит ли лава от вылитого ведра, и говорили ли уже, что это было.
    pours: f64,
    has_quenched: bool,
    /// Что котику уже сказали о дороге в Мурград, об оборванных лучах и о тихих ночах новенького.
    way: hints::Way,
    cuts: hints::Cuts,
    nights: hints::FirstNights,
    /// Сколько раз постройки уже рассказывали о себе.
    asked: usize,
    /// Что сыграть: мир, салют и окно складывают сюда, забирает [`App`](crate::App).
    pub cues: Vec<Cue>,
    /// Игрок здесь что-то изменил, а не просто прошёлся.
    pub touched: bool,
    /// Навык только что выучен, и его пора записать в настройки.
    pub(crate) learnt: Option<Wish>,
    /// Только у игры, начатой из мастерской в этом сеансе.
    pub(crate) map_start: Option<crate::MapStart>,
    /// Для проверок ограды: сломаться нарочно на следующем шаге или на следующем кадре.
    #[cfg(test)]
    pub(crate) breaks: (bool, std::cell::Cell<bool>),
    /// Край и день, до которого мир уже записан.
    day: (i64, i64),
    /// О каком Новом годе и какому краю уже сказали.
    new_year: Option<(i64, i64)>,
    sketch: Canvas,
    /// До какой команды рисунка какой материал: одни темнеют ночью, другие светятся сами.
    seams: Vec<(usize, Material)>,
    /// То, что стоит за клетками.
    behind: Canvas,
    /// Окна в нём: ночью они не темнеют.
    panes: Canvas,
    sights: Sights,
    /// Мурра потягивается: по кадру бежит волна.
    wave: Option<stretch::Wave>,
    /// Песня из имён, которые дал игрок.
    music: tune::Music,
    climb: Climb,
    skis: Skis,
    /// Что котик уже сказал о падениях, лаве, воде и батуте.
    hurts: hurts::Hurts,
    /// Про ателье и нашивку при посадке ещё не говорили.
    seed_tip: std::cell::Cell<bool>,
    /// То, что видно и ночью, и сквозь туман: след радужного кота и кресты на обрывах лучей.
    shine: Canvas,
    sparks: Sparks,
    /// Атомные взрывы: гриб, карта за фронтом волны и взгляд камеры.
    atoms: atom::Atoms,
    weather: Weather,
    petals: Vec<mur_glitch_core::flora::Petals>,
    /// Ластик лишь скрывает ель. Белка помнит своё место до смены мира.
    squirrels: BTreeMap<usize, mur_glitch_core::flora::Squirrel>,
    fauna: Fauna,
    /// Комната, в которой котик, и небо, в котором летит котолёт.
    indoors: Option<Indoors>,
    space: Stars,
    /// Котолёт прилетел от соседей, и звёзды ещё гаснут: которая это секунда полёта.
    descent: Option<f64>,
    /// Пар вокруг котолёта.
    steam: Steam,
    /// Карточка «Сейчас» и что по ней показывает камера.
    now: Now,
    /// Запечённые камни могилок.
    stones: Stones,
    /// Салют и его рисунок: он светит сам, но туман его закрывает.
    fireworks: Fireworks,
    flashes: Canvas,
    /// Сколько секунд копится следующая вспышка пламени за спиной.
    flame: f64,
    fog: Fog,
    minimap: Minimap,
    sky: Sky,
    light: RefCell<Light>,
}

/// Задания и тайна Мурграда. Просто поболтать с жителем — ещё не изменить мир.
type Village = ([Favor; NPCS.len()], [i64; 2], Secret);

fn village(world: &GameWorld) -> Village {
    let quests = [world.lock_quest, world.cheered];
    (world.favors, quests, world.secret)
}

/// Каким мир был до шага.
struct Before {
    seen: ItemSet,
    hp: f64,
    /// Книга рецептов и птичий альбом.
    lands: (Lands, Lands),
    village: Village,
    day: i64,
    seed: i64,
    flew: bool,
    was_bird: bool,
    /// Шла ли глава и сколько звёзд за неё котик уже получал.
    chapter: Option<u8>,
    /// Земля вокруг бомбы, которая вот-вот рванёт.
    sweep: Option<atom::Sweep>,
}

/// Рельеф края для рисунка: тайлы, спрятанная земля и мостовая города.
fn look_over(world: &GameWorld) -> View {
    let land = &world.land;
    let mut view = View::new(land.biome, &land.surface, &world.cells);
    if let Some(city) = &land.city {
        view.pave(city.span);
    }
    view
}

/// Пульт телефона под этот кадр: кнопки меню стоят под миникартой.
pub(crate) fn pad(shape: Frame) -> Pad {
    let [_, top, _, tall] = minimap::area(shape, true);
    Pad::new(shape, top + tall)
}

impl Scene {
    /// Показывает мир. С клеткой котик переходит к ней, без неё стоит, где стоял.
    pub fn new(
        gallery: Rc<Gallery>,
        mut world: GameWorld,
        look: Look,
        cell: Option<(i32, i32)>,
    ) -> Self {
        world.statue_look = Some(look.0);
        let land = &world.land;
        let view = look_over(&world);
        let sky = Sky::new(land.biome, land.dome, STAGE.size, &world.clock);
        let music = tune::Music::new(&world);
        let heading = heading::Headings::new(&world);
        let reveal = finale::Reveal::new(&world);
        let keepsakes = keepsake::Keepsakes::new(&world);
        let sights = Sights::new(&gallery, land);
        let comfort = Comfort::new(world.home);
        let mut scene = Self {
            gallery,
            touched: false,
            learnt: None,
            map_start: None,
            #[cfg(test)]
            breaks: Default::default(),
            day: (land.seed, world.clock.day),
            minimap: Minimap::new(&world),
            fauna: Fauna::new(&world),
            read_pages: world.diary.pages().count(),
            read_notes: world.diary.saved_notes().count(),
            world,
            party: None,
            outing: None,
            wires: party::wires(),
            show: Default::default(),
            recap: Default::default(),
            look,
            view,
            gait: Gait::default(),
            camera: (0., 0.),
            zoom: zoom::Zoom::default(),
            lens: RefCell::default(),
            editor: None,
            walking_history: None,
            sketches: Default::default(),
            shape: STAGE,
            device: Device::Keys,
            lang: Default::default(),
            keys: Keymap::default(),
            sound: 3,
            reads_aloud: false,
            vibrates: true,
            is_musical: true,
            phone: false,
            pad: pad(STAGE),
            fingers: Fingers::default(),
            tool: Tool::Dig,
            pointer: (0, 0),
            gaze: Vec2::default(),
            strikes: false,
            taking: None,
            pulse: false,
            tapped: tap::Tapped::default(),
            mouse: indoors::Mouse::default(),
            using: false,
            muted: false,
            window: Window::default(),
            sample: None,
            neuron: None,
            clockwork: None,
            cards: Vec::new(),
            solved: Solved::default(),
            display: None,
            chat_panel: None,
            display_dots: false,
            board: None,
            clues: None,
            score: None,
            postcard: None,
            album: Default::default(),
            keepsakes,
            storybook: None,
            lookout: None,
            chant: None,
            station: None,
            logbook: None,
            story: Story::default(),
            journal: None,
            shelf: Shelf::default(),
            schemes: None,
            scheme_page: Default::default(),
            scheme_advised: Vec::new(),
            advisor: Advisor::default(),
            own_schemes: Vec::new(),
            paper: None,
            mailbox: Default::default(),
            aloud: Default::default(),
            pause: None,
            pressed: None,
            surprise: Surprise::default(),
            zones: Zones::default(),
            bonds: Bonds::default(),
            tags: Vec::new(),
            notes: Feed::default(),
            discovery: Discovery::default(),
            heading,
            reveal,
            seen: Default::default(),
            fly_told: false,
            color_marks: false,
            less_glitch: false,
            chat: mur_glitch_core::chat::Mode::Text,
            unheard: BTreeMap::new(),
            knows_rules: false,
            own_grove: Default::default(),
            own_grove_home: false,
            own_tale: Default::default(),
            grove_news: None,
            grove_hello: None,
            interference: interference::Signals::default(),
            sewn: Sewn::default(),
            shows_drawings: true,
            hidden: BTreeMap::new(),
            sewing: Default::default(),
            beads: paint::Beads::default(),
            lines: Layout::default(),
            flash: 0.,
            shake: 0.,
            bitten: 0.,
            doze: Doze::default(),
            reactions: Reactions::default(),
            comfort,
            lore_words: Default::default(),
            respite: None,
            slumber: Slumber::default(),
            lived_best: 0,
            told_night: false,
            heard: Heard::default(),
            has_ridden: false,
            has_scooped: false,
            has_filled: false,
            pours: 0.,
            has_quenched: false,
            way: Default::default(),
            cuts: Default::default(),
            nights: Default::default(),
            asked: 0,
            cues: Vec::new(),
            sketch: Canvas::default(),
            seams: Vec::new(),
            behind: Canvas::default(),
            panes: Canvas::default(),
            sights,
            wave: None,
            music,
            climb: Climb::default(),
            skis: Skis::default(),
            hurts: hurts::Hurts::default(),
            seed_tip: std::cell::Cell::new(true),
            new_year: None,
            shine: Canvas::default(),
            sparks: Sparks::new(0),
            atoms: atom::Atoms::default(),
            weather: Weather::default(),
            petals: Vec::new(),
            squirrels: BTreeMap::new(),
            indoors: None,
            space: Stars::default(),
            descent: None,
            steam: Steam::new(0),
            now: Now::default(),
            stones: Stones::default(),
            fireworks: Fireworks::new(0),
            flame: 0.,
            flashes: Canvas::default(),
            fog: Fog::default(),
            sky,
            light: RefCell::new(Light::new()),
        };
        if let Some((x, y)) = cell {
            let middle = |cell: i32| f64::from(cell * SIZE + SIZE / 2);
            let near = Vec2::new(middle(x), middle(y));
            let radius = terrain::HEIGHT as i32;
            let taken = |x, y| scene.world.is_occupied(x, y);
            let free = scene.space().free_spot(near, hero::SIZE, radius, taken);
            scene.world.hero.position = free.unwrap_or(scene.world.spawn);
        }
        scene.camera = scene.aim();
        scene.fog.step(&scene.world, 0.);
        scene.world.step_neighbour(0.);
        scene
            .sights
            .step_yard(&scene.world, scene.world.hero.position, 0.);
        scene.reset_glitch();
        scene
    }

    /// Подогнать мир под кадр и устройство: повернули телефон, растянули окно.
    pub fn fit(&mut self, shape: Frame, device: Device) {
        if self.shape != shape && self.display.is_some() {
            // После поворота на месте буквы может оказаться «Стереть всё».
            self.drop_steering();
            self.release_display();
        }
        (self.shape, self.device) = (shape, device);
        self.phone = self.by_touch();
        self.pad = pad(shape);
        self.drop_fingers();
        self.refit();
        if let Some(editor) = &mut self.editor {
            editor.resize(shape);
        }
        self.camera = self.aim();
        self.arrange_notes();
    }

    /// Взяли геймпад, мышь или снова коснулись экрана. Кадр и камера остаются на месте.
    pub fn play_with(&mut self, device: Device) {
        if std::mem::replace(&mut self.device, device) != device {
            self.drop_fingers();
            self.arrange_notes();
        }
    }

    fn by_touch(&self) -> bool {
        self.device == Device::Touch
    }

    fn space(&self) -> Space<'_> {
        Space {
            catalog: &self.world.catalog,
            tiles: self.world.cells.tiles(),
        }
    }

    /// Куда встанет камера, когда догонит героя или цель. За край мира она не выходит.
    fn aim(&self) -> (f64, f64) {
        let axis = |middle: f64, frame: i32, (low, high): (i32, i32)| {
            (middle - f64::from(frame / 2)).clamp(low.into(), high.into())
        };
        let ((wide, tall), edge) = (self.field(), self.edge());
        // Полоса станции закрывает низ кадра. Котик тогда стоит на трети от низа того, что над ней.
        let down = self.strip_top().map_or(0., |top| {
            f64::from(tall) / 2. - f64::from(top) / self.scale() * 2. / 3.
        });
        let lift = self.lodge_lift(tall) + self.letter_lift(tall);
        let at = self.focus().offset(0., down - lift);
        let across = axis(at.x(), wide, (0, edge.0));
        (across, axis(at.y(), tall, (self.roof(), edge.1)))
    }

    /// Выше этой точки камера не поднимается. Комната бывает и выше края мира.
    fn roof(&self) -> i32 {
        if self.indoors.is_some() {
            -self.field().1
        } else {
            0
        }
    }

    /// Дальше этого угла кадр вышел бы за край мира.
    fn edge(&self) -> (i32, i32) {
        let (wide, tall) = self.field();
        let side = |cells: usize, frame: i32| cells as i32 * SIZE - frame;
        (side(terrain::WIDTH, wide), side(terrain::HEIGHT, tall))
    }

    /// Середина кадра, отсюда игрок и слушает.
    pub fn middle(&self) -> Vec2 {
        if let Some(camera) = self.editor_camera() {
            return camera.center();
        }
        let ((left, top), (wide, tall)) = (self.camera, self.field());
        Vec2::new(left + f64::from(wide / 2), top + f64::from(tall / 2))
    }

    /// Угол кадра целыми точками. После ушиба кадр дрожит (`Player._update_shake`).
    fn corner(&self) -> (i32, i32) {
        if let Some(camera) = self.editor_camera() {
            let (origin, _) = camera.view_rect();
            return (origin.x.floor() as i32, origin.y.floor() as i32);
        }
        let (left, t) = (self.shake / SHAKE, SHAKE - self.shake);
        let wave = [(83. * t).sin(), (71. * t).cos()];
        let ripple = [(131. * t).sin(), (157. * t).sin()];
        // Под дрожью — взгляд на атомный взрыв.
        let glance = self.atoms.shift(self.world.hero.position, self.half());
        let glance = [glance.x(), glance.y() + self.letter_sway()];
        let axis = |i: usize, place: f64, (low, high): (i32, i32)| {
            let shift = (wave[i] + 0.5 * ripple[i]) * SHAKE_FAR * left * left / 1.5;
            ((place + glance[i] + shift).round() as i32).clamp(low, high)
        };
        let edge = self.edge();
        (
            axis(0, self.camera.0, (0, edge.0)),
            axis(1, self.camera.1, (self.roof(), edge.1)),
        )
    }

    /// Кадр в точках мира.
    fn frame(&self) -> Rect {
        if let Some(camera) = self.editor_camera() {
            let (origin, size) = camera.view_rect();
            return Rect::new(origin.x, origin.y, size.x, size.y);
        }
        let ((left, top), (wide, tall)) = (self.corner(), self.field());
        Rect::new(left as f32, top as f32, wide as f32, tall as f32)
    }

    /// Постройка под прицелом, если лапа до неё достаёт. Работник — это его место. Из комнаты до
    /// мира не дотянуться.
    fn pointed(&self) -> Option<usize> {
        let at = self.indoors.is_none().then(|| self.aimed())?;
        let i = self.world.building_at(self.world.aim_cell(at))?;
        (at.distance_to(self.world.hero.position) <= REACH).then_some(i)
    }

    /// Котик на ногах: не спит и не погиб.
    fn is_up(&self) -> bool {
        self.world.hero.nap.is_none() && !self.world.hero.is_dead()
    }

    /// Кому достанется клавиша E. Без лап её не нажать: птичке, мышке, улитке и мячику.
    fn target(&self) -> Option<Target> {
        if self.world.hero.is_shaped() {
            return None;
        }
        if let Some(at) = self.asked_fruit() {
            return self.world.target_shown(at);
        }
        match self.shown_indoors() {
            Some(at) => self.world.target_under(at),
            None => self.world.target(self.world.aim_cell(self.aimed())),
        }
    }

    /// Карточка зовёт за вишней, а у дерева стоит житель или дверь дома: E достанется вишне, пока не показали на них
    /// самих. Возвращает, куда для этого показать.
    fn asked_fruit(&self) -> Option<Vec2> {
        let card = self.now.card.as_ref()?;
        // Дерево не рядом — и спорить не с кем. Спрашивают об этом несколько раз за кадр.
        card.at
            .filter(|at| at.distance_to(self.world.hero.position) < 40.)?;
        let aim = self.world.aim_cell(self.aimed());
        let rival = self.world.target(aim).filter(|rival| rival.cell != aim)?;
        let is_rival = matches!(rival.deed, Deed::Talk | Deed::Enter | Deed::Neighbour);
        is_rival.then(|| self.world.asked_fruit(card)).flatten()
    }

    /// Растение рядом с котиком, которому достанется клавиша E.
    fn pickable(&self) -> Option<usize> {
        let picks = self.target()?.deed == Deed::Pick;
        let at = self.asked_fruit().unwrap_or(self.aimed());
        self.world
            .plant_for(self.world.aim_cell(at))
            .filter(|_| picks)
    }

    /// Житель, с которым заговорит клавиша E.
    fn companion(&self) -> Option<usize> {
        let talks = self.target()?.deed == Deed::Talk;
        self.world.talker().filter(|_| talks)
    }

    /// Кнопка, которую нажали один раз.
    pub fn choose(&mut self, action: Action) {
        if self.editor.is_some() && !self.has_window() {
            return self.choose_editor(action);
        }
        if self.has_opening() && !self.is_paused() {
            return self.choose_opening(action);
        }
        if self.is_onstage() && !matches!(action, Action::Close | Action::ZoomIn | Action::ZoomOut)
        {
            return;
        }
        match action {
            Action::Use if self.at_meeting() && !self.is_paused() => self.confirm_meeting(),
            Action::Use if self.lookout.is_some() && !self.is_paused() => {
                self.close_window();
                self.muted = true;
            }
            Action::Use | Action::Jump if self.strip_top().is_some() && !self.is_paused() => {
                self.press_strip();
            }
            Action::Use if self.has_window() => {
                self.step_back();
                self.muted = true;
            }
            Action::Jump | Action::Enter if self.chant.is_some() && !self.is_paused() => {
                self.confirm_chant();
            }
            Action::Place if self.lens_layer() == Some(true) => (),
            Action::Place if self.has_window() => self.throw_from_window(),
            Action::Close if !self.has_window() => self.open_pause(),
            // Сказать друзьям можно и пока котик приходит в себя.
            Action::Chat | Action::Enter if !self.has_window() => self.open_chat(),
            Action::Close if self.is_chatting() => self.step_back(),
            _ if self.respite.is_some() && !self.is_paused() => (),
            Action::Bag if !self.has_window() => self.open_window(None),
            Action::Bag | Action::Close => self.step_back(),
            Action::Jump if self.lookout.is_some() => self.confirm_telescope(),
            _ if self.lens_layer() == Some(true) => (), // Остальные игровые клавиши не проходят сквозь разговор.
            Action::Journal => self.toggle_journal(),
            Action::Schemes => self.toggle_schemes(),
            Action::Skills => self.open_skills(),
            Action::Gift => self.open_gift(),
            Action::RollCall if !self.has_window() => self.call_friends(),
            Action::Dig => self.tool = Tool::Dig,
            Action::Place => self.tool = Tool::Build,
            Action::WorkshopClock if !self.has_window() => self.cycle_clock(),
            Action::Pulse => self.pulse = !self.has_window(),
            Action::ZoomIn => self.zoom_by(1.),
            Action::ZoomOut => self.zoom_by(-1.),
            _ => (),
        }
    }

    /// Взять в лапу вещь из ячейки быстрого ряда.
    pub fn select(&mut self, slot: usize) {
        if self.chant.is_some() {
            return self.sing_syllable(slot);
        }
        if self.lookout.is_some() {
            self.pick_voice_in_lens(slot);
            return; // Цифры в линзе не меняют предмет под окном.
        }
        if self.editor.is_some() {
            if !self.has_window() {
                self.select_brush(slot);
            }
            return;
        }
        let bag = &self.world.bag;
        if slot >= bag.hotbar() {
            return;
        }
        let held = bag.slots[slot];
        self.ask(Command::Select(slot));
        if !held.is_empty() {
            let name = self.world.catalog.item_name(held.item).to_owned();
            self.say(&name);
        }
    }

    /// Колесо мыши перебирает ячейки по кругу, а в окне листает рецепты.
    pub fn scroll(&mut self, steps: i32) {
        if self.has_window() {
            self.scroll_window(steps);
            return;
        }
        let count = self.world.bag.hotbar() as i32;
        let next = self.world.bag.selected as i32 + steps;
        self.select(next.rem_euclid(count) as usize);
    }

    /// Щёлкнули мышью по быстрому ряду, а правой кнопкой (`second`) — и по вещи, у которой есть
    /// дело для E. В комнате копать нечего, и вещь трогает любая кнопка. `false` — мимо них, место достанется лапам.
    pub fn click(&mut self, at: (i32, i32), second: bool) -> bool {
        if let Some(slot) = self.slot_at(at) {
            self.select(slot);
            return true;
        }
        (second || self.indoors.is_some()) && self.press_at(self.under(at))
    }

    /// Левый курок геймпада на вещи с делом для E.
    pub fn use_aimed(&mut self) -> bool {
        self.press_at(self.aimed())
    }

    /// Правая кнопка или левый курок. Клетка призрака ждёт своего блока, что бы под ней ни стояло, а рамка карточки — своей
    /// вещи: лапа берёт её сама, как и под пальцем. С друзьями вещь ложится в лапу с ходом, и ставит её уже второй щелчок.
    fn press_at(&mut self, at: Vec2) -> bool {
        if !self.world.is_ghost_pressed(at) && self.use_at(at, true).is_some() {
            return true;
        }
        let (x, y) = cell_of(at);
        self.fill_frame(Cell { x, y }) && self.needed().is_some()
    }

    pub(crate) fn map_to_save(&mut self) -> &mut GameWorld {
        &mut self.world
    }

    /// Мир для проверок снаружи сцены: меню и кадры для вычитки.
    #[cfg(test)]
    pub(crate) fn world_mut_for_tests(&mut self) -> &mut GameWorld {
        &mut self.world
    }

    pub fn world(&self) -> &GameWorld {
        &self.world
    }

    /// Сверить часы мира с часами игрока, секунды Unix. С друзьями время приходит с ходом.
    pub fn tell_time(&mut self, unix: i64) {
        if !self.tell_party_time(unix) {
            self.world.unix = unix;
        }
    }

    /// У перелёта, сетевой игры, одной жизни и пробуждения после гибели нет местной копии рассвета.
    pub(crate) fn history_day(&self) -> Option<i64> {
        let world = self.world();
        (world.clock.day > self.day.1
            && world.land.seed == self.day.0
            && !world.is_story()
            && !self.is_shared()
            && world.one_life().is_none()
            && !world.hero.is_dead())
        .then_some(world.clock.day)
    }

    /// У игры давно никого: то, что показывают один раз, подождёт.
    pub fn tell_idle(&mut self, is_idle: bool) {
        self.world.is_idle = is_idle;
    }

    /// С прошлого вопроса рассвело или котолёт прилетел в другой край: пора записать мир, как это
    /// делает игра.
    pub fn dawned(&mut self) -> bool {
        let now = (self.world.land.seed, self.world.clock.day);
        let before = std::mem::replace(&mut self.day, now);
        if before.1 != now.1 && self.world.is_workshop() {
            self.say("Утро в мастерской.");
        }
        before != now
    }

    /// Изменил ли игрок мир на прошедшем шаге.
    fn has_changed(&self) -> bool {
        let world = &self.world;
        let done = |event: &paws::Event| {
            !matches!(
                event,
                paws::Event::Struck { .. }
                    | paws::Event::Clicked { .. }
                    | paws::Event::Refused { .. }
            )
        };
        let taken = |event: &drops::Event| matches!(event, drops::Event::Taken(..));
        let answered = |reply: Reply| {
            matches!(
                reply,
                Reply::Switched(_)
                    | Reply::Loaded(_)
                    | Reply::Stocked(..)
                    | Reply::Returned(_)
                    | Reply::Collected(_)
                    | Reply::Plucked(..)
                    | Reply::Tied(_)
                    | Reply::Repaired(_)
                    | Reply::Picked(_, Picked::Fruit(_) | Picked::Treat(_))
                    | Reply::Rental(Rental::Taken(_) | Rental::Paid(..) | Rental::Claimed)
                    | Reply::Statue(_, StatueReply::Cast(_) | StatueReply::Rubbed(_))
                    | Reply::Fountain(FountainReply::Drank | FountainReply::Granted(_))
                    | Reply::Flowered(_)
                    | Reply::Settled(_)
                    | Reply::Read(..)
                    | Reply::Fused(_)
                    | Reply::Snuffed(_)
            )
        };
        let won = |omen: &Omen| {
            matches!(
                omen,
                Omen::Dispelled {
                    credit: Some(_),
                    ..
                } | Omen::Freed {
                    credit: Some(_),
                    ..
                } | Omen::Downed { .. }
                    | Omen::Netted { .. }
                    | Omen::Blast { .. }
            )
        };
        let fell = [Plight::Fell, Plight::Home, Plight::HomeSafe];
        world.plight.is_some_and(|plight| fell.contains(&plight))
            || matches!(
                world.lift,
                Some(Lift::Called | Lift::Hung(_) | Lift::Roped(..))
            )
            || world.taken.is_some()
            || world.tended.is_some()
            || world.omens.iter().any(won)
            || world.reply.is_some_and(answered)
            || world.denied.is_none() && world.paws.events.iter().any(done)
            || world.drops.events.iter().any(taken)
    }

    /// Запустить салют, если есть за что: сработала салютница, вышло зелье, идёт праздник двора, город
    /// благодарит за поручение, собран гербарий, книга рецептов или птичий альбом. `noted` — в книге
    /// новый край, `spotted` — в альбоме новая птица.
    fn salute(&mut self, noted: bool, spotted: bool) {
        let middle = |Cell { x, y }: Cell| center((x, y));
        for event in &self.world.events {
            match *event {
                FarmEvent::Salute(cell) => {
                    let at = middle(cell);
                    let up = f64::from(LAUNCHER_HEIGHT * SIZE);
                    let look = self.fireworks.look();
                    self.fireworks.burst(at.offset(0., -up), look);
                    self.fireworks
                        .trail(at.offset(0., -6.), Vec2::new(0., -300.));
                }
                FarmEvent::Brewed(brewed) if brewed.land.is_some() => {
                    let look = self.fireworks.look();
                    self.fireworks
                        .launch(middle(brewed.cell).offset(0., -10.), look);
                }
                _ => (),
            }
        }
        self.fire();
        let (book, album) = (self.world.book, self.world.album);
        if noted {
            let land = crate::title::land_key(self.world.land.biome);
            let (known, all) = (book.count(), Biome::ALL.len());
            self.announce(format!(
                "В книге рецептов новый край: {land}, {known} из {all}"
            ));
        }
        if spotted {
            self.tell_of_album();
        }
        let gathered =
            matches!(self.world.reply, Some(Reply::Plucked(flower)) if flower.found == Some(8));
        if gathered || noted && book.is_full() || spotted && album.is_full() {
            let look = self.fireworks.look();
            let head = self.world.hero.position.offset(0., -hero::SIZE.y());
            self.fireworks.launch(head, look);
        }
        self.cues.extend(self.fireworks.step(STEP));
    }

    /// Новости от нескольких событий за один шаг попадают в одну ленту.
    pub(super) fn announce(&mut self, text: String) {
        self.say(&text);
    }

    /// Радость одного котика, а не всего мира: золотые слова в ленте и фанфара.
    pub(crate) fn celebrate(&mut self, words: &str) {
        self.say_with_ink(words, Some(0xffe699));
        self.cues.push(Cue {
            sound: Sound::Fanfare,
            at: None,
            volume: -6.,
            pitch: 1.0.into(),
        });
    }

    /// Как подписывать клавиши.
    fn labels(&self) -> Labels {
        Labels {
            device: self.device,
            keys: self.keys,
        }
    }

    pub fn say(&mut self, text: &str) {
        self.say_with_ink(text, None);
    }

    pub(crate) fn say_with_ink(&mut self, text: &str, ink: Option<u32>) {
        self.say_aloud(text, ink, self.tale_rank(text));
    }

    /// То же, но какие это слова, решает тот, кто говорит. `None` — вслух их не читают.
    fn say_aloud(&mut self, text: &str, ink: Option<u32>, rank: Option<Rank>) {
        let text = &self.with_lore_words(text);
        let text = self
            .seven_news(text)
            .unwrap_or_else(|| match self.translated(text) {
                Some(shown) => self.labels().line_in(self.lang, text, &shown),
                None => self.labels().line(text),
            });
        self.recite(&text, rank);
        self.notify_shown(&text, ink);
    }

    /// Слова уже на языке экрана и с его кнопками: переводить и менять их второй раз нельзя.
    fn notify_shown(&mut self, text: &str, ink: Option<u32>) {
        self.notes
            .notify_with_ink(text, self.letters(), FULL_ROWS, ink);
        self.arrange_notes();
    }

    /// Первый мир этого игрока: чем управляют. На телефоне кнопки и так на виду.
    pub fn teach_keys(&mut self) {
        if !self.by_touch() {
            self.say("A и D — идти, пробел — прыжок, E — действие");
        }
    }

    /// Котик здесь впервые. О самой игре рассказывают тому, у кого это первый мир, а потом — что известно об этом: свежее
    /// лента держит дольше, и задание дня успевают прочесть. В Godot оно пропадало с экрана первым. О мире с файлом
    /// рассказывает его автор, а о Мурре тогда ни слова. Кто в гости вернулся, рассказ уже слышал: ему — только новости.
    pub fn introduce(&mut self, about: Vec<String>, is_first: bool) {
        let is_known = self.world.has_been_here();
        if self.world.one_life().is_some() {
            self.say("Одна жизнь: выбьешься из сил — и мир закончится. Береги котика!");
        }
        if let Some((title, told)) = self.world.host_intro() {
            let (title, told) = (format!("Мир «{title}»"), told.to_vec());
            self.say_with_ink(&title, Some(0xffe68c));
            let news = told.iter().filter(|_| !is_known);
            return news.for_each(|line| self.say(line));
        }
        if is_first && !is_known {
            self.say("Мурра, планета котиков. Ядро глючит — по ночам из вентиляций лезут тени.");
            self.say(
                "Котолёт возит котиков в другие края. Груз для него собирают в сундуках у доски склада.",
            );
        }
        about.iter().for_each(|line| self.say(line));
    }

    /// Мир открыли снова: что в нём достроилось, если его записала прежняя версия, и на чём остановились.
    pub fn remind(&mut self) {
        for news in std::mem::take(&mut self.world.renewals) {
            self.say(news.words());
        }
        if self.world.is_workshop() {
            return;
        }
        let day = self.world.clock.day;
        self.say(&format!("Забег загружен: день {day}."));
        if self.world.one_life().is_some() {
            self.say("Одна жизнь. Береги котика!");
        }
        if let Some(line) = self.world.daily_line() {
            self.say(&line);
        }
        if let Some(line) = self.world.fair_reminder() {
            self.say(&line);
        }
    }

    fn arrange_notes(&mut self) {
        // Между котиком и быстрым рядом остаётся место для подсказки, на телефоне она выше. А перед стартом под полом
        // кабины стоят ещё и крупные секунды.
        let is_leaving = self.indoors.is_some() && self.world.voyage.countdown.is_some();
        let rows = match self.by_touch() {
            _ if is_leaving => 3,
            true => 4,
            false => 6,
        };
        self.lines = self.notes.layout(self.letters(), rows, FULL_ROWS);
    }

    /// Букв в строке ленты. На телефоне она стоит между джойстиком и кнопками, как быстрый ряд.
    fn letters(&self) -> usize {
        match self.device {
            Device::Touch => text::fit(self.pad.belt.len() as i32).min(text::LETTERS),
            Device::Keys | Device::Gamepad => text::LETTERS,
        }
    }

    /// Что клавиши, мышь, пальцы и стики значат для котика.
    fn read_input(&mut self, held: impl Fn(Action) -> bool, press: Press) -> Input {
        let keys = Keys {
            left: held(Action::Left),
            right: held(Action::Right),
            up: held(Action::Up),
            // Клавиша S в эпизоде сохраняет, а здесь это «вниз».
            down: held(Action::Down) || held(Action::Save),
            jump: held(Action::Jump),
            sprint: held(Action::Sprint),
        };
        let touch = self.by_touch();
        let keys = self.read_sticks(keys, press.lean);
        self.mouse
            .walk(keys.left || keys.right || keys.up || keys.down || keys.jump);
        let mut hands = if touch {
            self.step_fingers()
        } else {
            Hands {
                at: self.aimed(),
                dig: press.main,
                place: press.second,
            }
        };
        let tapped = self.step_tap(press.hold || self.fingers.holds_thing());
        if let Some(at) = tapped {
            hands.at = at;
        }
        let taking = self.taking.take();
        if let Some(at) = taking {
            hands = Hands {
                at,
                ..Hands::default()
            };
        }
        let fruit = self.using.then(|| self.asked_fruit()).flatten();
        let fruit = fruit.filter(|_| tapped.is_none());
        if let Some(at) = fruit {
            hands.at = at;
        }
        let pulse = std::mem::take(&mut self.pulse) || touch && self.holds_pulse();
        Input {
            keys,
            hands,
            take: held(Action::Take) || taking.is_some(),
            touch: tapped.is_some() || self.using,
            points: tapped.is_some() || fruit.is_some() || self.shown_indoors().is_some(),
            pulse: pulse || held(Action::Pulse),
            rocket: held(Action::Rocket) || touch && self.holds_rocket(),
            busy: false,
        }
    }

    /// Котику больно: экран вспыхивает, камера дрожит. `hp` — сколько сил было до шага.
    fn feel(&mut self, hp: f64) {
        self.flash = (self.flash - 2. * STEP).max(0.);
        self.shake = (self.shake - STEP).max(0.);
        if !self.less_glitch && self.world.room().is_none() {
            self.shake = self.shake.max(SHAKE * self.world.quake());
        }
        self.bitten = (self.bitten - STEP).max(0.);
        let hero = &self.world.hero;
        if hero.hp < hp {
            self.flash = 1.;
            if hero.hurt == Some(Hurt::Shadow) {
                self.bitten = BITTEN;
            }
        }
        if self.less_glitch {
            return;
        }
        self.shake = self.shake.max(self.voice_shake());
        if hero.hp < hp || hero.feats.tossed {
            self.shake = SHAKE;
        }
    }

    fn notice_color(&mut self) {
        let mode = match (self.world.clock.pace, &self.world.mission) {
            (_, Some(mission)) => {
                let place = mission.chapter.place();
                Mode::Flight(place.map_or(0, |place| place as i32 + 1))
            }
            (Pace::Game | Pace::Story, None) => Mode::Game,
            (Pace::Workshop | Pace::Stopped(_), None) => Mode::Workshop,
        };
        let strong = self.world.beams.light().values().map(|light| light.strong);
        if let Some(color) = self.discovery.step(STEP, mode, strong) {
            self.sparks
                .ring(self.world.hero.position, BEAM[usize::from(color)]);
            self.cues.push(Cue {
                sound: Sound::Power,
                at: None,
                volume: -6.,
                pitch: 1.0.into(),
            });
        }
    }

    #[cfg(test)]
    pub fn step(&mut self, held: impl Fn(Action) -> bool, press: Press) {
        self.step_game(held, press, |_| Err(std::io::ErrorKind::NotFound.into()));
    }

    pub(crate) fn step_game(
        &mut self,
        held: impl Fn(Action) -> bool,
        press: Press,
        save_thread: impl FnOnce(u8) -> std::io::Result<u8>,
    ) {
        if std::mem::replace(&mut self.pointer, press.at) != press.at {
            self.mouse.point();
        }
        (self.gaze, self.strikes) = (press.gaze, press.main);
        let pressed = held(Action::Use);
        self.muted &= pressed;
        let using = pressed && !self.muted || self.by_touch() && self.holds_use();
        let fresh = !std::mem::replace(&mut self.using, using) && using;
        self.step_pressed(STEP);
        self.wait_pause();
        self.step_story();
        self.step_finale();
        self.step_answer();
        if self.is_still() {
            // Мир под итогом главы стоит, а сам итог можно и послушать.
            return self.step_aloud();
        }
        self.step_grove();
        if self.editor.is_some() {
            return self.step_editor(held);
        }
        // Открытое окно забирает мышь и клавиши, а мир за ним живёт дальше.
        let busy = self.has_window();
        // Ни трогать, ни ловить рядом нечего, тогда E открывает рюкзак. На экране и геймпаде у него
        // кнопка своя.
        let idle = fresh && !busy && self.device == Device::Keys;
        let idle = idle && self.is_up() && self.indoors.is_none();
        let idle = idle && self.target().is_none() && self.prey().is_none();
        let idle = idle && !self.is_onstage();
        let input = if busy {
            Input {
                busy,
                ..Input::default()
            }
        } else {
            self.read_input(held, press)
        };
        let opened = if self.outing.is_some() {
            self.step_outing();
            false
        } else if self.party.is_some() {
            self.play_together(input, busy)
        } else {
            let before = self.look_back();
            self.play_solo(input, save_thread);
            self.hear_world(before, busy)
        };
        #[cfg(test)]
        if std::mem::take(&mut self.breaks.0) {
            panic!("проверка: мир сломался нарочно");
        }
        self.gait.step(&self.world.hero, STEP);
        match () {
            () if opened => {}
            () if idle => self.open_window(None),
            () => self.step_window(),
        }
        self.step_sample();
        self.step_station();
        self.step_logbook();
        self.step_neuron();
        self.step_clockwork();
        self.step_display();
        self.step_chat();
        self.step_board();
        self.step_clues();
        self.step_heading();
        self.step_reveal();
        self.step_mailbox();
        self.step_keepsakes();
        self.step_aloud();
        self.advise(STEP);
        let goal = self.aim();
        self.camera.0 += (goal.0 - self.camera.0) * FOLLOW * STEP;
        self.camera.1 += (goal.1 - self.camera.1) * FOLLOW * STEP;
    }

    /// Стоит ли мир: пауза есть только в одиночной игре. Под итогом главы он тоже стоит. А тот, кто стучится к соседям, ждать не
    /// станет.
    pub fn is_still(&self) -> bool {
        let is_alone = self.party.is_none() && self.outing.is_none();
        (self.is_paused() || self.has_finale()) && is_alone
    }

    /// Запомнить, каким мир был до шага.
    fn look_back(&self) -> Before {
        let world = &self.world;
        Before {
            seen: world.bag.seen,
            hp: world.hero.hp,
            lands: (world.book, world.album),
            village: village(world),
            day: world.clock.day,
            seed: world.land.seed,
            flew: world.hero.flying,
            was_bird: world.hero.is_bird(),
            chapter: self.running_best(),
            sweep: self.foresee_blast(),
        }
    }

    /// Мир прожил шаг: сказать, показать и сыграть то, что в нём случилось. `true` — от E открылось
    /// окно.
    fn hear_world(&mut self, before: Before, busy: bool) -> bool {
        let Before {
            seen,
            hp,
            lands: (book, album),
            village: quests,
            day,
            seed,
            flew,
            was_bird,
            chapter,
            sweep,
        } = before;
        if self.world.land.seed != seed {
            self.walking_history = None;
            self.arrive();
        }
        self.step_room();
        self.step_telescope();
        // Птичку поднимает и опускает перо: об этом свои слова.
        let is_bird = was_bird || self.world.hero.is_bird();
        if self.world.hero.flying != flew && !is_bird {
            self.flight_changed();
        }
        self.cues.append(&mut self.world.ear.cues);
        self.touched |= self.has_changed() || village(&self.world) != quests;
        self.feel(hp);
        self.notice_glitch();
        let frame = self.frame();
        let known = self.party.as_ref().map_or(&[][..], |party| party.known());
        self.sparks.step(&self.world, frame, known);
        self.step_blasts(sweep);
        self.notice_color();
        self.fog.step(&self.world, STEP);
        self.minimap.step(&self.world);
        if self.world.vista {
            self.say("С макушки видно далеко — карта открылась!");
        }
        let hero = self.world.hero.position;
        self.sights.step(hero, STEP);
        self.sights.step_yard(&self.world, hero, STEP);
        if let Some(Reply::Rang(answered)) = self.world.reply {
            self.sights.street.swing.sway();
            if answered {
                self.announce(mur_glitch_core::yard::note(
                    mur_glitch_core::yard::BELL_WAKE,
                ));
            }
        }
        self.hear_knock();
        self.react();
        // Пока окно закрывает ленту, игрок не может прочитать ни одной строки.
        if !busy && self.respite.is_none() && self.notes.age(STEP, true, self.lines.shown) {
            self.arrange_notes();
        }
        // В главе лента — у рассказчика: до курорта и руин котику сейчас дела нет.
        if let Some(words) = self.sights.read(hero).filter(|_| !self.world.is_story()) {
            self.announce(words);
        }
        self.climb.watch(&self.world.hero);
        for words in self.news() {
            let rank = self.tale_rank(&words).unwrap_or(Rank::Answer);
            self.say_aloud(&words, None, Some(rank));
        }
        self.hear_way();
        self.hear_first_nights();
        self.hear_cuts();
        self.hear_lift();
        self.hear_bucket();
        self.hear_flask();
        if self.world.land.seed != seed {
            self.recap.dismiss();
        } else if self.world.clock.day > day && self.has_local_hero() {
            self.begin_recap();
        }
        self.hear_crew();
        self.hear_resident();
        self.hear_show();
        self.hear_clockwork(self.world.solved);
        self.hear_gifts();
        self.watch_pails();
        self.watch_links();
        self.cheer();
        self.hear_hurts();
        self.hear_core();
        self.hear_store();
        self.step_rocket();
        self.step_paper();
        self.step_now();
        match self.world.reply {
            Some(Reply::Epitaph(i)) => {
                let epitaph = self.world.graves[i].epitaph();
                self.announce(epitaph[2..].join(" "));
            }
            Some(Reply::Talked(talk)) if talk.welcomed => {
                self.announce(WELCOMED.into());
            }
            _ => {}
        }
        self.live_through();
        self.asked += usize::from(matches!(self.world.reply, Some(Reply::Status(_))));
        self.salute(self.world.book != book, self.world.album != album);
        self.discover(seen);
        if self.meet_win(chapter) {
            return true;
        }
        match self.world.reply {
            Some(Reply::Station(stop)) => self.open_station(stop),
            Some(Reply::Sings) => self.open_chant(Whom::Pal),
            Some(Reply::Clues) => self.open_clues(),
            Some(Reply::Postbox) => self.open_postcard(),
            // Схему соседа подсматривают, а сами его постройки не открываются.
            Some(Reply::Foreign(cell)) if self.world.neighbor_scheme(cell).is_some() => {
                self.peek_scheme(cell);
            }
            // У таблички соседа мира — хроника: в ней видно, что он сделал и кто ему помог.
            Some(Reply::Foreign(cell)) if self.world.is_keeper_post(cell) => {
                self.shelf = Shelf::World;
                self.open_journal();
            }
            Some(Reply::Foreign(cell)) if words::chest_at(&self.world, cell) => {
                self.open_window(Some(cell));
            }
            Some(Reply::Foreign(cell)) if words::takes_sample(&self.world, cell) => {
                self.open_sample(cell);
            }
            Some(Reply::Foreign(cell)) if words::board_at(&self.world, cell) => self.open_board(),
            Some(Reply::Foreign(cell)) if self.world.neuron(cell).is_some() => {
                self.open_neuron(cell);
            }
            Some(Reply::Foreign(cell)) if words::console(&self.world, cell).is_some() => {
                self.open_clockwork(cell);
            }
            Some(Reply::Foreign(cell)) if self.world.display(cell).is_some() => {
                self.open_display(cell);
            }
            _ => return false,
        }
        true
    }

    pub fn summary(&self) -> String {
        let total = |levels: &[u8]| levels.iter().map(|&n| u32::from(n)).sum::<u32>();
        let GameWorld {
            land, hero, cells, ..
        } = &self.world;
        let bag = self.world.bag.slots.iter().map(|slot| slot.count);
        let state = format!(
            "world={} biome={} x={} y={} hp={} bag={} hand={} water={} lava={}",
            land.seed,
            land.biome as usize,
            hero.position.x as i32,
            hero.position.y as i32,
            hero.hp as i32,
            bag.sum::<u32>(),
            self.world.hand.count,
            total(cells.water()),
            total(cells.lava())
        );
        // По этому слову проверки телефона узнают, что мир ещё ждёт под картинками.
        let state = match self.has_opening() {
            true => format!("{state} comic=1"),
            false => state,
        };
        if let Some(camera) = self.editor_camera() {
            let at = camera.center();
            // Как и у пульта, положение кнопки зависит от вырезов экрана.
            let ([x, y, w, h], _) = self.editor_bar()[0];
            return format!(
                "{state} view_x={} view_y={} walk_x={} walk_y={} {}",
                at.x as i32,
                at.y as i32,
                x + w / 2,
                y + h / 2,
                self.panel_summary()
            );
        }
        match &self.world.mission {
            Some(mission) => format!(
                "{state} chapter={} stage={} found={}",
                mission.chapter.number(),
                mission.stage,
                mission.found.len()
            ),
            None => state,
        }
    }
}
