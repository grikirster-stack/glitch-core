//! Общий цикл настольного и мобильного клиентов эпизода ADR-037.

mod album;
#[cfg(target_os = "android")]
mod android;
mod atlas;
pub mod audio;
mod buzz;
mod calls;
mod fence;
mod gamepad;
mod hearth;
mod keep;
mod keys;
mod leaflet;
mod meter;
pub mod narrator;
mod pad;
mod passport;
mod problem;
mod record;
mod reload;
mod render;
mod scene;
mod screen;
mod scribe;
mod text;
mod title;
mod tr;
mod update;
mod worlds;

use atlas::Page;
use audio::{Speaker, Voice};
pub use buzz::Pulse;
pub use calls::Errand;
use gamepad::Controller;
pub use gamepad::{Button, Gamepad};
pub use hearth::Raise;
use meter::Meter;
use mur_glitch_core::campaign::Chapter;
use mur_glitch_core::cat::Look;
use mur_glitch_core::clockwork::{cards::Card, tasks::Task};
use mur_glitch_core::discovery::Discovery;
use mur_glitch_core::episode::{World, CELL, DIRT, SEED};
use mur_glitch_core::godot::Variant;
use mur_glitch_core::profile::{Letters, Profile};
use mur_glitch_core::scheme::Scheme;
use mur_glitch_core::terrain::{Biome, Lands};
use mur_glitch_core::world::{save, FairRule, GameWorld, Guest, Mission, Purse, Sister};
use mur_glitch_net::{Door, Udp, Visit};
pub use problem::watch_crashes;
use render::Canvas;
use scene::{Gallery, Hello, Order, Press, Scene, Wish};
pub use screen::{Device, Screen};
use screen::{Frame, STAGE};
use std::cell::{Cell, RefCell};
use std::collections::BTreeMap;
use std::fs;
use std::hash::{BuildHasher, RandomState};
use std::io::{self, Write};
use std::panic::{catch_unwind, resume_unwind, AssertUnwindSafe};
use std::path::{Path, PathBuf};
use std::rc::Rc;
use std::time::{Instant, SystemTime, UNIX_EPOCH};
pub use tr::{set_launch_language, set_system_language};
pub use update::{set_launch_channel, set_launch_version, Package};
use worlds::flights;
pub use worlds::CLOSED;

/// Обычный кадр. Под экран другой формы он шире или выше.
pub const WIDTH: usize = 640;
pub const HEIGHT: usize = 360;
/// Вокруг шлюза и атласа, если кадр шире их.
const MARGIN: u32 = title::BACKGROUND;
const SEEDS: [i64; 3] = [SEED as i64, 4242, 12345];
/// Короткий щелчок держит кнопку столько шагов, иначе он потерялся бы между кадрами.
const TAP: u8 = 3;
/// Столько миллисекунд без единого нажатия — и у игры никого (`FocusHold.IDLE_SEC`): то, что показывают один
/// раз, подождёт.
const IDLE: u32 = 30_000;
/// Мира не открывали столько секунд — и история напомнит, на чём остановились.
const LATELY: f64 = 6. * 3600.;
/// Правая кнопка мыши среди касаний. У пальцев и левой кнопки номера от нуля.
pub const SECOND: i32 = -1;
pub const MIDDLE: i32 = -2;

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Action {
    Left,
    Right,
    Jump,
    Dig,
    Place,
    Save,
    Reset,
    Atlas,
    Up,
    Down,
    Sprint,
    /// Клавиша Shift в окне: переложить стопку. Бег при этом может быть и на другой клавише.
    Shift,
    /// Клавиша E. В мире открывает двери, в эпизоде копает.
    Use,
    /// Клавиша X: забрать постройку.
    Take,
    /// Открыть рюкзак или закрыть его.
    Bag,
    /// Клавиша Esc: закрыть окно, а без окна — поставить паузу.
    Close,
    /// Импульс оглушает теней вокруг. На компьютере это клавиша Q в мире.
    Pulse,
    /// Клавиша F: фейерверк. На элитрах он уносит вверх, без них — салют.
    Rocket,
    /// Клавиша J: журнал.
    Journal,
    /// Клавиша N: тетрадь схем.
    Schemes,
    /// Клавиши K и P: навыки котика и подарок рассвета.
    Skills,
    Gift,
    /// Клавиша G: перекличка с друзьями.
    RollCall,
    /// Клавиша T: сказать друзьям.
    Chat,
    /// Клавиша T меняет время суток в мастерской.
    WorkshopClock,
    Editor,
    ZoomIn,
    ZoomOut,
    Control,
    /// Кнопка в атласе: принять файл мира.
    File,
    Enter,
}

const ACTIONS: usize = Action::Enter as usize + 1;

/// Кнопки шлюза и атласа. В мире у телефона свой пульт — `pad.rs`.
pub const BUTTONS: [(Action, i32, i32); 8] = [
    (Action::Left, 38, 325),
    (Action::Right, 98, 325),
    (Action::Jump, 602, 325),
    (Action::Dig, 482, 325),
    (Action::Place, 542, 325),
    (Action::Save, 605, 29),
    (Action::Atlas, 545, 29),
    (Action::File, 606, 240),
];

#[derive(Clone, Copy, PartialEq, Eq)]
enum Touch {
    Menu(title::Target),
    /// Кисть или ластик ателье до отпускания пальца.
    Stitch,
    EnterWorld,
    Button(Action),
    /// Мышь на мире, палец на карте.
    Field,
    /// Палец в мире. Что он там держит, знает [`Scene`].
    World,
    /// Перетаскивание и щипок в мастерской.
    Editor,
    /// Один палец ведёт точку обзора в пробе тумана.
    Explore,
    /// Палец в окне рюкзака.
    Window,
    /// Правая кнопка мыши на Радужном ядре: пока она там, клавиша E зажата.
    Hold,
    // После перехода между экранами ждём отпускания этого пальца.
    Blocked,
}

/// Откуда началась игра на карте, только до ухода в атлас.
pub(crate) struct MapStart {
    workshop: PathBuf,
    original: worlds::MapFile,
    trial: bool,
    available: bool,
}

pub struct App {
    world: World,
    /// В обычной игре из атласа возвращаются в меню. У стенда со шлюзом его нет.
    menu: Option<title::Menu>,
    /// Открытая страница атласа.
    page: Option<Page>,
    /// Будет ли в новом мире ярмарка соседей и одна ли жизнь у котика. Потом этого не поменять. Одну жизнь
    /// выбирают каждому миру заново.
    fair: bool,
    one_life: bool,
    marks: atlas::marks::Card,
    history: Option<atlas::history::Card>,
    parcel: Option<atlas::parcel::Card>,
    /// Страница «Дверь друзьям» и сервер, который держит мир за ней.
    door: Option<atlas::hearth::Card>,
    server: hearth::Server,
    workshop: Option<atlas::workshop::Card>,
    /// Где лежат миры этой версии и где Godot держит данные игры.
    worlds: PathBuf,
    saves: Option<PathBuf>,
    /// Миры игрока из обеих папок, новые первыми.
    own: Vec<PathBuf>,
    order: atlas::Order,
    profile: Profile,
    calm_at_start: bool,
    rental_limit: Option<i32>,
    rental_minutes: i32,
    voice: Voice,
    /// Стук снизу, который чувствуют ладони.
    buzz: buzz::Buzz,
    /// Писарь, который складывает в файл песню или открытку.
    scribe: Option<scribe::Scribe>,
    /// Альбом истории: снимки складывает мир, а альбом один на все миры.
    album: album::Shared,
    /// Кто читает историю вслух, если просили, и отошли ли под его голос звуки игры.
    narrator: narrator::Narrator,
    is_ducked: bool,
    /// Последний замеченный остаток в игре и на навыки. У карты это разные кошельки.
    fish: (Option<i64>, Option<i64>),
    /// Не удалось записать новый остаток. Повторяем при следующем изменении и при записи мира.
    purse_pending: bool,
    /// Кошелёк уже записан, мир с покупкой или наградой пока только в памяти.
    purse_ahead: bool,
    /// Последняя прочитанная или записанная версия общего кошелька.
    wallet: worlds::Wallet,
    /// Кто пишет мир и кошелёк на диск, что ему отдали и что ещё ждёт записи.
    clerk: worlds::Clerk,
    slip: Option<keep::Slip>,
    due: keep::Due,
    jots: Vec<keep::Jot>,
    /// Открытия цветов, которые ещё не удалось записать.
    pending_colors: Option<u8>,
    pending_show: mur_glitch_core::atelier::show::Score,
    /// Мир, открытый с карты атласа.
    scene: Option<Box<Scene>>,
    /// Файл, в который он пишется.
    file: PathBuf,
    /// С чем сравнивать файл под замком перед следующей записью.
    version: Option<worlds::MapFile>,
    reload: reload::Key,
    /// Для нового мира и копии из Godot пока лишь выбрали свободное имя.
    first_write: bool,
    /// Докуда дошла открытая глава, когда её записали последний раз.
    flight: Option<flights::Mark>,
    pending_pass: bool,
    /// Свой мир, который ждёт, пока котик побудет в письме или погостит у соседей: туда он и вернётся.
    awaits: Option<PathBuf>,
    /// Кто сейчас в «Наших мирах»: это спрашивает доска котолёта дома.
    visits: title::visits::Visits,
    /// Какие письма в этом мире сложили ещё до котика: гостю их никто не показывал.
    old_letters: Lands,
    /// Игрок просит выбрать файл мира.
    asking: bool,
    /// Игрок просит закрыть программу.
    quitting: bool,
    /// Просит вставить скопированное и отправить другу эти слова.
    pasting: bool,
    letter: Option<String>,
    /// Отчёт для буфера обмена; коды друзьям отправляются отдельно.
    report: Option<String>,
    /// Что записало прошлое падение игры, пока о нём не рассказали.
    crash: Option<String>,
    /// «Запись прогона», если взрослый её включил.
    diary: Option<record::Diary>,
    /// Папка, которую игрок просит показать.
    folder: Option<String>,
    /// Вышла ли новая версия.
    updates: update::Updates,
    /// Зов на телефон. На компьютере его нет.
    calls: Option<calls::Calls>,
    /// Где котик ещё может заработать звёздочку в паспорт и какой мир его имени пока не поёт.
    chance: Option<passport::Chance>,
    silent: Option<passport::Silent>,
    /// Почему не открылся файл, который он выбрал.
    refusal: Option<&'static str>,
    /// Рисуется один раз, при первом входе в мир.
    gallery: Option<Rc<Gallery>>,
    slot: PathBuf,
    /// Размер кадра под этот экран.
    frame: Frame,
    /// Чем играют на этом устройстве обычно и что трогали последним.
    home: Device,
    device: Device,
    keys: [bool; ACTIONS],
    /// Что нажали после прошлого шага. Мир это заметит, даже если за долгий кадр клавишу уже отпустили.
    struck: [bool; ACTIONS],
    touches: BTreeMap<i32, Touch>,
    controller: Controller,
    /// Держат ли левый и правый курок.
    pulled: [bool; 2],
    /// Где последний раз видели мышь.
    cursor: (i32, i32),
    /// Сколько ещё шагов держать щелчок левой и правой кнопкой.
    taps: [u8; 2],
    jump: bool,
    remainder: u32,
    /// Сколько миллисекунд игру не трогали.
    quiet: u32,
    notice: Option<(&'static str, u64)>,
    meter: RefCell<Meter>,
    /// Слой плашек и окон поверх подробного кадра.
    front: RefCell<Vec<u32>>,
    /// Кнопки атласа и та из них, что светится после нажатия.
    lights: atlas::Lights,
    /// Начинать ли новую игру с общего плана двора, а самую первую — с картинок. Проверкам нужен сразу обычный кадр.
    has_overture: bool,
    /// Праздновать ли Новый год по часам устройства. Проверки в праздник не должны отличаться от будней.
    holidays: bool,
    /// На сколько секунд местные часы впереди гринвичских.
    zone: i64,
    /// Поднимать ли мир, который сломался, когда это уже было и не вышло ли это сейчас посреди рисования.
    has_fence: bool,
    falls: Vec<Instant>,
    torn: Cell<bool>,
}

impl App {
    pub fn open(dir: &Path) -> io::Result<Self> {
        Self::init(dir, true)
    }

    /// Обычная игра от файла испытательного шлюза не зависит.
    pub fn game(dir: &Path) -> io::Result<Self> {
        Self::init(dir, false)
    }

    fn init(dir: &Path, gate: bool) -> io::Result<Self> {
        fs::create_dir_all(dir)?;
        let slot = dir.join("episode.sav");
        let world = if !gate {
            World::start()
        } else {
            match fs::read(&slot) {
                Ok(data) => World::decode(&data).ok_or_else(|| {
                    io::Error::new(
                        io::ErrorKind::InvalidData,
                        "Файл эпизода повреждён или имеет другую версию",
                    )
                })?,
                Err(e) if e.kind() == io::ErrorKind::NotFound => World::start(),
                Err(e) => return Err(e),
            }
        };
        let home = if cfg!(target_os = "android") {
            Device::Touch
        } else {
            Device::Keys
        };
        let worlds = dir.join("worlds");
        let album = album::Album::open(worlds.join("album"));
        Ok(Self {
            world,
            menu: None,
            page: None,
            fair: true,
            one_life: false,
            marks: atlas::marks::Card::Hidden,
            history: None,
            parcel: None,
            door: None,
            server: Default::default(),
            workshop: None,
            profile: worlds::profile(&worlds, None),
            calm_at_start: false,
            rental_limit: None,
            rental_minutes: mur_glitch_core::catalog::balance::RENT_MINUTES,
            worlds,
            saves: None,
            own: Vec::new(),
            order: atlas::Order::default(),
            voice: Voice::default(),
            buzz: Default::default(),
            scribe: None,
            album: Rc::new(RefCell::new(album)),
            narrator: Default::default(),
            is_ducked: false,
            fish: (None, None),
            purse_pending: false,
            purse_ahead: false,
            wallet: worlds::Wallet::default(),
            clerk: worlds::Clerk::default(),
            slip: None,
            due: keep::Due::default(),
            jots: Vec::new(),
            pending_colors: None,
            pending_show: Default::default(),
            scene: None,
            file: PathBuf::new(),
            version: None,
            reload: Default::default(),
            first_write: false,
            flight: None,
            pending_pass: false,
            awaits: None,
            visits: Default::default(),
            old_letters: Lands::default(),
            asking: false,
            quitting: false,
            pasting: false,
            letter: None,
            report: None,
            crash: problem::last_crash(dir),
            diary: None,
            folder: None,
            updates: update::Updates::new(problem::build().0),
            calls: None,
            chance: None,
            silent: None,
            refusal: None,
            gallery: None,
            slot,
            frame: STAGE,
            home,
            device: home,
            keys: [false; ACTIONS],
            struck: [false; ACTIONS],
            touches: BTreeMap::new(),
            controller: Controller::default(),
            pulled: [false; 2],
            cursor: (0, 0),
            taps: [0; 2],
            jump: false,
            remainder: 0,
            quiet: 0,
            notice: None,
            meter: RefCell::default(),
            front: RefCell::default(),
            lights: Default::default(),
            has_overture: !gate && !cfg!(test),
            holidays: !cfg!(test),
            zone: 0,
            has_fence: false,
            falls: Vec::new(),
            torn: Cell::new(false),
        })
    }

    /// На каком языке говорит игра (`Tr._start_language`): ключ запуска `--lang=` — на один запуск; выбранный раньше
    /// язык остаётся, где бы его ни выбрали; профиль без выбора — русский, на нём человек и играл; новому игроку — язык
    /// телефона, если его перевод готов. Выбор нового игрока запоминаем сразу, если это не русский: со второго запуска
    /// профиль уже есть.
    fn choose_language(&mut self) {
        if let Some(code) = tr::launch_language() {
            self.profile.language = code;
            return;
        }
        if !self.profile.language.is_empty()
            || worlds::has_player(&self.worlds, self.saves.as_deref())
        {
            return;
        }
        let picked = tr::Lang::for_new_player(tr::system_language().unwrap_or("ru"));
        if picked == tr::Lang::default() {
            return;
        }
        let code = picked.code().to_owned();
        let chosen = Variant::String(code.clone());
        if worlds::set(&self.worlds, "ui", "language", chosen).is_ok() {
            self.profile.language = code;
        }
    }

    /// Показывать в атласе миры из версии на Godot. `folder` — её `app_userdata`.
    pub fn with_saves(self, folder: PathBuf) -> Self {
        Self {
            saves: Some(folder),
            ..self
        }
    }

    /// Запуск с --less-glitch не меняет профиль. Явный выбор в меню запоминается.
    pub fn with_less_glitch(mut self, enabled: bool) -> Self {
        self.calm_at_start = enabled;
        self
    }

    /// Правила на один запуск. Без флагов число домиков берём из профиля.
    pub fn with_rentals(mut self, limit: Option<i32>, minutes: Option<i32>) -> Self {
        self.rental_limit = limit;
        if let Some(value) = minutes {
            self.rental_minutes = value;
        }
        self
    }

    /// Играть на этом устройстве, а не на том, что обычно для этой системы.
    pub fn with_device(self, home: Device) -> Self {
        let device = home;
        Self {
            home,
            device,
            ..self
        }
    }

    /// Тронули другое устройство: подсказки и прицел — под него.
    fn play_with(&mut self, device: Device) {
        self.quiet = 0;
        self.device = device;
        if let Some(scene) = &mut self.scene {
            scene.play_with(device);
        }
    }

    /// Начать с первой страницы атласа. Пока миров нет, игра начинается со шлюза.
    pub fn at_last_world(mut self) -> Self {
        self.find_worlds();
        self.page = (!self.own.is_empty()).then(|| self.first_page());
        self
    }

    /// Подогнать кадр под экран или окно. Ответ — ширина и высота кадра.
    pub fn fit(&mut self, screen: Screen) -> (usize, usize) {
        let mut frame = screen.frame();
        if self.profile.ui_scale > 0. {
            frame.ui_scale = screen.ui_scale(self.profile.ui_scale);
        }
        if std::mem::replace(&mut self.frame, frame) != frame {
            self.feel(|app| {
                if let Some(scene) = &mut app.scene {
                    scene.fit(frame, app.home);
                    scene.play_with(app.device);
                }
            });
        }
        (frame.size.0 as usize, frame.size.1 as usize)
    }

    /// Где в кадре кнопки пульта: середина и радиус каждого круга.
    pub fn pad(&self) -> String {
        scene::pad(self.frame).places()
    }

    /// «Назад» телефона: закрыть окно, в мире — поставить паузу, из атласа — к игре. `false` —
    /// дальше некуда.
    pub fn back(&mut self) -> bool {
        self.feel(Self::heed_back)
    }

    fn heed_back(&mut self) -> bool {
        self.reload.cancel();
        if self.in_menu() {
            return self.menu_back();
        }
        if self.has_name_box() {
            self.close_name_box(false);
            return true;
        }
        if self.workshop.is_some() {
            self.choose_workshop(Action::Close);
            return true;
        }
        if self.history.is_some() {
            self.choose_copy(Action::Close);
            return true;
        }
        if self.door.is_some() {
            self.choose_door(Action::Close);
            return true;
        }
        if self.parcel.is_some() {
            self.choose_parcel(Action::Close);
            return true;
        }
        if self.marks.open() {
            self.marks = atlas::marks::Card::Hidden;
            return true;
        }
        match &mut self.scene {
            Some(scene) if scene.has_window() => scene.step_back(),
            Some(scene) => {
                if !scene.area_key(0x1b) {
                    scene.open_pause();
                }
            }
            None if self.page.is_some() => self.toggle_atlas(),
            None => return false,
        }
        true
    }

    /// Выбрали ли с прошлого вопроса «Выход из игры».
    pub fn asks_quit(&mut self) -> bool {
        std::mem::take(&mut self.quitting)
    }

    /// Каким узором вздрогнуть телефону. `None` — лежит спокойно.
    pub fn asks_buzz(&mut self) -> Option<Vec<Pulse>> {
        self.buzz.take()
    }

    /// Что сказать голосом системы. Спрашивают, пока есть что.
    pub fn asks_voice(&mut self) -> Option<narrator::Order> {
        self.narrator.next()
    }

    /// Говорит ли голос сейчас и знает ли он язык игрока. Кто умеет, рассказывает об этом каждый кадр.
    pub fn hear_voice(&mut self, report: narrator::Report) {
        let was_missing = self.narrator.is_missing();
        self.narrator.hear(report);
        if self.narrator.is_missing() && !was_missing {
            self.tell_of_voice("На этом устройстве нет голоса для твоего языка");
        }
    }

    /// Чтение вслух включили: голос здоровается, и сразу слышно, какой он. А не слышно — сказать почему.
    fn greet_aloud(&mut self) {
        if !self.narrator.is_on() {
            return self.tell_of_voice("Звук выключен, и голос молчит");
        }
        let lang = tr::Lang::from_code(&self.profile.language);
        self.narrator.tell(narrator::Line {
            rank: narrator::Rank::Letter,
            text: lang.text("Мяу! Теперь я читаю вслух.").into(),
            tone: 3,
        });
        if let Some(scene) = &mut self.scene {
            scene.hear_greeting();
        }
    }

    fn tell_of_voice(&mut self, words: &'static str) {
        match &mut self.scene {
            Some(scene) => scene.warn(words),
            None => self.menu_tells(words),
        }
    }

    /// Слушаться настроек звука и чтения вслух.
    fn tune(&mut self) {
        let Profile { sound, aloud, .. } = self.profile;
        let lang = tr::Lang::from_code(&self.profile.language);
        self.narrator.obey(aloud, lang.code(), sound);
        self.voice.set_level(self.loudness());
    }

    /// Громкость звуков игры. Под голос они на ступень тише, иначе слов не разобрать, но совсем не молчат.
    fn loudness(&self) -> u8 {
        let sound = self.profile.sound;
        if self.narrator.speaks() {
            sound.saturating_sub(1).max(sound.min(1))
        } else {
            sound
        }
    }

    /// Нажали ли с прошлого вопроса «Вставить». Скопированное знает система, и оно придёт в [`App::paste`].
    pub fn asks_paste(&mut self) -> bool {
        std::mem::take(&mut self.pasting)
    }

    pub fn paste(&mut self, text: &str) {
        self.feel(|app| match &mut app.scene {
            Some(scene) => scene.paste(text),
            None => app.paste_code(text),
        });
    }

    /// Слова, которые игрок хочет отправить другу. На телефоне это «Поделиться», на компьютере буфер обмена,
    /// и там игра ждёт ответа в [`App::shared`].
    pub fn asks_share(&mut self) -> Option<String> {
        self.letter.take()
    }

    /// Легли ли эти слова в буфер обмена.
    pub fn shared(&mut self, done: bool) {
        match &mut self.scene {
            Some(scene) => scene.shared(done),
            None => self.menu_shared(done),
        }
    }

    /// Папка игры: миры, профиль и запись о падении.
    fn data_folder(&self) -> &Path {
        self.worlds.parent().unwrap_or(&self.worlds)
    }

    /// Отчёт о проблеме: сборка, на чём играют, что в мире и прошлое падение. Без ника и названия мира: его
    /// копируют, а кому отправить, игрок решает сам.
    fn ask_report(&mut self) {
        let (wide, tall) = self.frame.size;
        // Язык, на котором игра говорит сейчас: в профиле он пуст, пока его не выбирали.
        let lang = tr::Lang::from_code(&self.profile.language).code();
        let mut head = vec![
            format!("На чём играют: {}", problem::machine()),
            format!(
                "Экран: кадр {wide}×{tall}; играет {}; язык {lang}",
                self.hands()
            ),
        ];
        head.extend(self.meter.borrow().summary());
        let world = self
            .scene
            .as_ref()
            .map(|scene| scene.problem_lines())
            .unwrap_or_default();
        self.report = Some(problem::report(&head, &world, self.crash.as_deref()));
    }

    /// Чем играют — для отчёта и записи прогона.
    fn hands(&self) -> &'static str {
        match self.device {
            Device::Keys => "клавиатурой и мышью",
            Device::Touch => "пальцами",
            Device::Gamepad => "геймпадом",
        }
    }

    /// Прошлое падение игры ждёт, чтобы о нём рассказали.
    pub(crate) fn has_crash(&self) -> bool {
        self.crash.is_some()
    }

    /// Отчёт, который игрок попросил скопировать. Результат возвращается через [`App::reported`].
    pub fn asks_report(&mut self) -> Option<String> {
        self.report.take()
    }

    /// Лёг ли отчёт в буфер обмена: сказать об этом там, откуда его просили.
    pub fn reported(&mut self, done: bool) {
        if done && self.crash.take().is_some() {
            problem::crash_told(self.data_folder());
        }
        match &mut self.scene {
            Some(scene) => scene.reported(done),
            None => self.menu_reported(done),
        }
    }

    /// Адрес, по которому игра просит спросить в сети: не вышла ли новая версия. Систему она при этом не ждёт —
    /// ответ вернётся в [`App::web_answered`].
    pub fn asks_web(&mut self) -> Option<&'static str> {
        if self.menu.is_some() {
            self.updates.remind(worlds::unix_now());
        }
        self.updates.asks()
    }

    /// Ответ по этому адресу. `None` — сети нет или страница не нашлась: игра промолчит.
    pub fn web_answered(&mut self, body: Option<&[u8]>) {
        if self.updates.answered(body) {
            self.launch_update();
        }
        if let Some(worlds) = self.updates.take_worlds() {
            // Не записалось — «Наши миры» покажут то, что знали.
            let _ = title::remember_worlds(&self.worlds, &worlds);
        }
    }

    /// Что игрок просит открыть: ссылку в браузере или папку. Вышло ли — в [`App::link_opened`].
    pub fn asks_link(&mut self) -> Option<String> {
        self.folder.take().or_else(|| self.updates.asks_link())
    }

    /// Открылось ли.
    pub fn link_opened(&mut self, done: bool) {
        self.menu_link_opened(done);
    }

    /// Новую версию игра качает сама, без браузера. На Windows она встаёт на место старой, на телефоне её ставит он.
    pub fn with_own_updates(mut self) -> Self {
        self.updates.installs();
        self
    }

    /// Игра встала на место версии на Godot и живёт в её пакете: новые версии ей нужны в нём же.
    pub fn instead_of_godot(mut self) -> Self {
        self.updates.replace_godot();
        self
    }

    /// Пакет с новой версией, который игра просит скачать, проверить через [`Package::open`] и положить рядом с этой
    /// программой. Как идёт — в [`App::package_arrived`], чем кончилось — в [`App::package_ready`].
    pub fn asks_package(&mut self) -> Option<Package> {
        self.updates.asks_package()
    }

    /// Пришло уже столько байт.
    pub fn package_arrived(&mut self, bytes: usize) {
        self.updates.arrived(bytes);
    }

    /// Новая программа лежит рядом. `false` — не скачалась, не та или не записалась.
    pub fn package_ready(&mut self, done: bool) {
        self.updates.loaded(done);
    }

    /// Просят ли закрыть эту программу и открыть новую.
    pub fn asks_restart(&mut self) -> bool {
        self.updates.asks_restart()
    }

    /// Ждёт ли новая программа рядом. Не перезапустили сразу — она встанет на место, когда игру закроют.
    pub fn has_package(&self) -> bool {
        self.updates.load() == update::Load::Ready
    }

    /// Открыт ли мир, где вместе с игроком могут быть друзья: такой никого не ждёт.
    pub fn has_friends(&self) -> bool {
        let scene = self.scene.as_ref();
        scene.is_some_and(|scene| scene.is_shared())
    }

    /// Играют ли геймпадом: курсор мыши тогда не нужен.
    pub fn hides_mouse(&self) -> bool {
        self.device == Device::Gamepad
    }

    /// Динамики для этой игры. Без них она молчит.
    pub fn speaker(&mut self) -> Speaker {
        self.voice.speaker()
    }

    pub fn world(&self) -> &World {
        &self.world
    }

    fn save(&self) -> io::Result<()> {
        if self.menu.is_some() {
            return Ok(());
        }
        let temp = self.slot.with_extension("tmp");
        let mut file = fs::File::create(&temp)?;
        file.write_all(&self.world.encode())?;
        file.sync_all()?;
        drop(file);
        if World::decode(&fs::read(&temp)?).as_ref() != Some(&self.world) {
            return Err(io::Error::other("Ошибка проверки сохранения эпизода"));
        }
        fs::rename(temp, &self.slot)
    }

    pub fn pause(&mut self) -> io::Result<()> {
        self.insist(Self::put_aside)
    }

    fn put_aside(&mut self) -> io::Result<()> {
        self.suspend(false)?;
        self.plan_call();
        Ok(())
    }

    /// Windows ещё не закрыл окно. При ошибке можно отменить выход
    /// или починить место для записи и попробовать заново.
    pub fn close_requested(&mut self) -> io::Result<bool> {
        self.insist(Self::heed_close)
    }

    fn heed_close(&mut self) -> io::Result<bool> {
        match self.put_aside() {
            Ok(()) => {
                self.close_diary("закрыл игру");
                Ok(true)
            }
            // В ателье уже есть «Готово» для повтора и «Без сохранения».
            Err(_) if self.stitch_failed() => Ok(false),
            Err(error) => {
                let Some(scene) = &mut self.scene else {
                    return Err(error);
                };
                if scene.is_visiting() && (self.purse_pending || self.pending_pass) {
                    scene.ask_about_purse(self.pending_pass);
                } else {
                    scene.confirm_close();
                }
                Ok(false)
            }
        }
    }

    /// При смене окна сбрасываем зажатые кнопки. Проба остаётся пробой.
    pub fn lost_focus(&mut self) -> io::Result<()> {
        self.insist(Self::heed_other_window)
    }

    fn heed_other_window(&mut self) -> io::Result<()> {
        if let Err(error) = self.suspend(true) {
            if self.stitch_failed() {
                return Ok(());
            }
            let Some(scene) = &mut self.scene else {
                return Err(error);
            };
            // Системное окно с ошибкой отняло бы фокус повторно.
            scene.open_pause();
            scene.warn("Не удалось сохранить. Повтори запись");
        }
        Ok(())
    }

    fn suspend(&mut self, changed_window: bool) -> io::Result<()> {
        // Свёрнутую игру телефон может закрыть в любой миг.
        self.settle();
        self.reload = Default::default();
        self.release_keys();
        self.touches.clear();
        self.controller = Controller::default();
        self.pulled = [false; 2];
        self.play_with(self.home);
        self.taps = [0; 2];
        self.jump = false;
        self.remainder = 0;
        self.rest_diary(changed_window || self.home == Device::Touch);
        if let Some(scene) = &mut self.scene {
            scene.drop_fingers();
            if changed_window && scene.map_start.as_ref().is_some_and(|s| s.trial) {
                return Ok(());
            }
            // На телефоне мир ждёт в меню: вернулся после звонка — и не сразу в бой.
            if self.home == Device::Touch {
                scene.open_pause();
            }
        }
        let stitch = self.finish_stitch();
        let world = self.store();
        self.save().and(world).and(stitch)
    }

    /// Записать открытый мир. Край, где только погуляли, в список миров не просится. Окна запись не
    /// закрывает: на рассвете котик дочитывает письмо, а стопка под курсором ложится в рюкзак только в
    /// файле. Погибший же котик просыпается сразу: в игре такой мир не записался бы вовсе.
    /// При старте пробы запоминаем записанную версию мастерской.
    fn store(&mut self) -> io::Result<()> {
        self.write_world(None)
    }

    /// Обычная и именованная запись проходят одни и те же проверки кошелька.
    fn write_world(&mut self, named: Option<&worlds::history::Named>) -> io::Result<()> {
        self.settle();
        // Именованная копия — просьба отдельная, а обычная запись закрывает всё, что ждало.
        let day = match named {
            Some(_) => None,
            None => std::mem::take(&mut self.due).day,
        };
        if self.pending_pass {
            self.pass_chapter()?;
        }
        self.keep_colors();
        self.retry_show();
        match &mut self.scene {
            // Мир друга хранит он сам, а рыбки и навыки у каждого свои. От пройденной главы остаются
            // звёзды, они уже в профиле. А мир, где кончилась единственная жизнь, больше не пишется.
            Some(scene)
                if scene.is_visiting() || scene.is_story_over() || scene.world().is_over() =>
            {
                let online = scene.is_shared();
                let purse = &mut scene.map_to_save().purse;
                let result = self
                    .wallet
                    .record(&self.worlds, &self.profile, purse, online);
                self.purse_pending = result.is_err();
                self.fish = (purse.fish, purse.skill_fish());
                result
            }
            Some(scene)
                if named.is_some()
                    || scene.touched
                    || scene.map_start.is_some()
                    || self.purse_ahead
                    || !self.first_write && self.file.exists() =>
            {
                scene.store_view();
                let shot = scene.shot_to_save();
                let shared = shot.and_then(|shot| worlds::clerk::copy(&shot));
                if shared.is_none() {
                    scene.empty_hand();
                    scene.wake_home();
                }
                let conflict = || io::Error::other("Мир изменился в другом окне");
                let target = named
                    .map(|name| name.prepare(&self.worlds, self.version.as_ref()))
                    .transpose()?;
                let update = if target.is_some() || self.first_write {
                    None
                } else if let Some(previous) = &self.version {
                    previous.update(&self.worlds, &self.file)?
                } else if scene.world().is_story() {
                    flights::first(&self.worlds, &self.file)?
                } else {
                    return Err(conflict());
                };
                if !self.first_write
                    && target.is_none()
                    && update.is_none()
                    && scene.map_start.is_none()
                    && (!self.purse_ahead
                        || scene.is_shared()
                        || scene.world().is_workshop()
                        || scene.world().is_story())
                {
                    return Err(conflict());
                }
                let online = scene.is_shared();
                let purse = &mut scene.map_to_save().purse;
                let wallet = self
                    .wallet
                    .record(&self.worlds, &self.profile, purse, online);
                let balance = (purse.fish, purse.skill_fish());
                // Снятый памятник и расписку о возврате нельзя сохранять,
                // пока кошелёк на диске не получил рыбки. Для отливки — так же.
                if named.is_some() && wallet.is_err() || self.purse_pending || self.fish != balance
                {
                    if let Err(error) = wallet {
                        self.purse_pending = true;
                        return Err(error);
                    }
                    self.purse_pending = false;
                    self.purse_ahead = true;
                    self.fish = balance;
                }
                let world = shared.as_ref().unwrap_or(scene.world());
                let mut data = world.save();
                // Экран помнит у настоящего мира, а не у его копии для файла.
                scene.world().save_screen(&mut data);
                if let Some(name) = named {
                    data.set("title", name.title());
                }
                let bytes = save::encode(&data);
                let file = if let Some((name, target)) = named.zip(target) {
                    let file = target.replace(bytes)?;
                    scene.map_to_save().title = name.title().to_owned();
                    if file.path() != self.file {
                        scene.map_start = None;
                    }
                    file
                } else if let Some(update) = update {
                    update.replace(bytes)?
                } else if self.first_write {
                    worlds::create_copy(&self.file, bytes)?
                } else if scene.map_start.is_some() {
                    worlds::create_map(&self.worlds, self.saves.as_deref(), scene.map_to_save())
                        .map_err(io::Error::other)?
                        .1
                } else {
                    // Рыбки были записаны ещё до чужого сохранения. Оставим
                    // покупку в отдельной копии и не тронем чужую карту.
                    let file = worlds::create_copy(&self.file, bytes)?;
                    scene.say("Мир изменился. Игра записана отдельно.");
                    file
                };
                if let (Some(day), Ok(())) = (day, &wallet) {
                    let _ = worlds::history::dawn(&self.worlds, file.path(), day, file.bytes());
                }
                self.purse_ahead = false;
                self.file = file.path().to_owned();
                self.version = Some(file);
                self.reload.cancel();
                self.first_write = false;
                scene.editor_saved();
                // После успешной записи мира проба становится отдельной картой.
                if let Some(start) = &mut scene.map_start {
                    start.trial = false;
                }
                wallet
            }
            _ => Ok(()),
        }
    }

    /// В главе сделано ещё одно дело: путевой журнал помнит его сразу. А пройденная глава
    /// ложится в профиль, и журнал ей больше не нужен.
    fn keep_flight(&mut self) {
        let Some(scene) = &mut self.scene else { return };
        let mark = flights::mark(scene.world());
        if mark == self.flight {
            return;
        }
        self.flight = mark;
        scene.touched = true;
        if !scene.is_story_over() {
            self.due.deed = true;
            return;
        }
        self.pending_pass = true;
        let is_kept = self.pass_chapter().is_ok();
        if let Some(scene) = self.scene.as_mut().filter(|_| !is_kept) {
            scene.say("Путевой журнал не записался");
        }
    }

    /// Котик с одной жизнью выбился из сил. Рекорд остаётся в профиле, а файл мира уходит из списка.
    fn end_life(&mut self) {
        let scene = self.scene.as_ref();
        let Some(day) = scene
            .map(|scene| scene.world())
            .filter(|world| world.is_over())
            .map(|world| world.clock.day)
        else {
            return;
        };
        // Писарь мог ещё писать этот мир: файл уберём уже после него.
        self.settle();
        if day > self.profile.one_life_best {
            self.profile.one_life_best = day;
            // Не записался — побьём его в следующий раз.
            let _ = worlds::set(&self.worlds, "play", "one_life_best", day.into());
        }
        if let Some(file) = self.version.take() {
            // Не вышло — мир останется в списке таким, каким его записали в последний раз.
            let _ = worlds::lay_to_rest(&self.worlds, &file);
        }
        self.purse_ahead = false;
    }

    fn pass_chapter(&mut self) -> io::Result<()> {
        self.settle();
        let Some(scene) = &self.scene else {
            return Ok(());
        };
        let world = scene.world();
        let Some(mission) = &world.mission else {
            return Ok(());
        };
        let chapter = mission.chapter;
        let stars = chapter.place().map_or(0, |place| world.laurels[place]);
        // Третий ящик выбирают в главах 3 и 4, а пригодится он в «Снегу».
        let is_packed = matches!(chapter, Chapter::Cargo | Chapter::Launch);
        let cargo = is_packed.then_some(mission.cargo);
        flights::pass(&self.worlds, chapter, stars, cargo)?;
        self.pending_pass = false;
        self.profile.pass(chapter, stars);
        self.profile.cargo = cargo.unwrap_or(self.profile.cargo);
        if !scene.is_visiting() {
            // Результат уже в профиле. Журнал другого окна не трогаем.
            let _ = flights::discard(&self.worlds, chapter, self.version.as_ref());
            self.version = None;
        }
        Ok(())
    }

    fn keep_colors(&mut self) {
        let Some(seen) = self.pending_colors else {
            return;
        };
        if worlds::write_colors(&self.worlds, seen).is_ok() {
            self.pending_colors = None;
        } else if let Some(scene) = &mut self.scene {
            scene.say("Новый цвет не записался");
        }
    }

    /// Записать кошелёк самим.
    fn record_purse(&mut self, retry: bool) {
        self.settle();
        let Some(scene) = &mut self.scene else { return };
        let owner = !scene.is_visiting();
        let online = scene.is_shared();
        let local = scene.map_start.is_none() && !online;
        let purse = &mut scene.map_to_save().purse;
        let balance = (purse.fish, purse.skill_fish());
        if balance == self.fish && !(retry && self.purse_pending) {
            return;
        }
        let written = (|| -> io::Result<()> {
            let _guard = match &self.version {
                Some(file) if local && !self.purse_ahead => Some(
                    file.update(&self.worlds, &self.file)?
                        .ok_or_else(|| io::Error::other("Мир изменился в другом окне"))?,
                ),
                _ => None,
            };
            self.wallet
                .record(&self.worlds, &self.profile, purse, online)
        })();
        self.purse_pending = written.is_err();
        // Из пробы и после закрытия мира для друзей хозяин снова может
        // загрузить файл. Покупки на карте не должны отстать от кошелька.
        self.purse_ahead |= written.is_ok() && owner && self.version.is_some();
        self.fish = (purse.fish, purse.skill_fish());
        if self.purse_pending {
            scene.say("Кошелёк не записался");
        }
    }

    /// Новый край в книге рецептов и новая птица в альбоме записываются сразу. Профиль версии на
    /// Godot мы не трогаем, они лежат рядом с настройками этой.
    fn keep_albums(&mut self) {
        let Some(scene) = &self.scene else { return };
        let (book, album) = (scene.world().book, scene.world().album);
        let sorry = "Альбом не записался";
        for land in Biome::ALL {
            if book.has(land) && !self.profile.book.has(land) {
                self.profile.book.note(land);
                self.jot("brews", land.id(), true.into(), sorry);
            }
            if album.has(land) && !self.profile.album.has(land) {
                self.profile.album.note(land);
                self.jot("birds", land.id(), true.into(), sorry);
            }
        }
    }

    /// Приближение камеры тоже помнит профиль. Не записалось — в следующий раз игра начнёт с прежнего, не беда.
    fn keep_zoom(&mut self) {
        let zoom = self.scene.as_mut().and_then(|scene| scene.zoom_to_keep());
        if let Some(zoom) = zoom {
            self.profile.zoom = zoom;
            self.jot("view", "zoom", Variant::Float(zoom), "");
        }
    }

    /// Какие картинки игрок посмотрел: второй раз их не покажут и в других его мирах. Не записалось — увидит снова, не беда.
    fn keep_seen(&mut self) {
        let Some(seen) = self.scene.as_ref().map(|scene| scene.seen) else {
            return;
        };
        if seen.knocker && !self.profile.knows_knocker {
            self.profile.knows_knocker = true;
            self.jot("story", "knocker", true.into(), "");
        }
        if seen.lately != 0 && seen.lately != self.profile.lately {
            self.profile.lately = seen.lately;
            self.jot("story", "lately", i64::from(seen.lately).into(), "");
        }
        if seen.seven && !self.profile.met_seven {
            self.profile.met_seven = true;
            self.jot("story", "seven", true.into(), "");
        }
    }

    /// Какие письма Первой семёрки сложены и в каком доме: в них можно войти и из меню.
    fn keep_letters(&mut self) {
        let Some(scene) = &self.scene else { return };
        let world = scene.world();
        let mut found = world.letters_found();
        if scene.is_visiting() {
            found.0 &= !self.old_letters.0;
        }
        let own = self.profile.letters;
        let all = Lands(own.lands.0 | found.0);
        if found == Lands::default() || (all, world.home) == (own.lands, own.home) {
            return;
        }
        let home = world.home;
        self.profile.letters = Letters { lands: all, home };
        let [lands, seed] = Letters::KEYS;
        self.jot("story", lands, i64::from(all.0).into(), "");
        self.jot("story", seed, home.into(), "");
    }

    /// Перфокарты, решённые задачки заводного котика и свои схемы — тоже сразу и туда же.
    fn keep_cards(&mut self) {
        let Some(scene) = &self.scene else { return };
        let sorry = "Карты, задачки и схемы не записались";
        let (mut cards, mut schemes) = (None, None);
        if scene.cards != self.profile.cards {
            self.profile.cards.clone_from(&scene.cards);
            cards = Some(scene.cards.iter().map(Card::save).collect());
        }
        if scene.own_schemes != self.profile.schemes {
            self.profile.schemes.clone_from(&scene.own_schemes);
            schemes = Some(scene.own_schemes.iter().map(Scheme::save).collect());
        }
        let solved = scene.solved;
        if let Some(cards) = cards {
            self.jot("clockwork", "cards", cards, sorry);
        }
        if let Some(schemes) = schemes {
            self.jot("schemes", "mine", schemes, sorry);
        }
        for task in Task::ALL {
            if solved.has(task) && !self.profile.solved.has(task) {
                self.profile.solved.insert(task);
                self.jot("cat_tasks", task.key(), true.into(), sorry);
            }
        }
    }

    /// Чем закрылась смена ярмарки, профиль помнит с первого рассвета: загрузка её не переиграет.
    fn keep_shifts(&mut self) {
        let Some(scene) = &mut self.scene else { return };
        let shifts = &mut scene.map_to_save().fair.first;
        if !std::mem::take(&mut shifts.is_new) {
            return;
        }
        self.profile.shifts.clone_from(shifts);
        let [first, recent] = shifts.save();
        let sorry = "Смена ярмарки не записалась";
        self.jot("fair", "first", first, sorry);
        self.jot("fair", "recent", recent, sorry);
    }

    fn pressed(&self, action: Action) -> bool {
        let touched = |touch: &Touch| *touch == Touch::Button(action);
        self.keys[action as usize]
            || self.struck[action as usize]
            || self.touches.values().any(touched)
            || self.controller.means(action)
    }

    fn release_keys(&mut self) {
        self.keys.fill(false);
        self.struck.fill(false);
    }

    /// Новый экран ждёт, пока отпустят всё, что держали на прежнем.
    fn change_screen(&mut self) {
        self.reload.cancel();
        self.history = None;
        self.parcel = None;
        self.door = None;
        self.server.look_away();
        self.workshop = None;
        self.marks = atlas::marks::Card::Hidden;
        self.release_keys();
        self.controller.mute_all();
        for touch in self.touches.values_mut() {
            *touch = Touch::Blocked;
        }
        self.taps = [0; 2];
        self.jump = false;
        self.remainder = 0;
    }

    /// Открывает мир со страницы атласа. В новом крае герой встаёт у этой клетки карты, а без
    /// неё — в лагере. В своём мире он там, где его оставили.
    fn enter(&mut self, cell: Option<(i32, i32)>) {
        match &self.page {
            Some(Page::New(map, _)) => {
                let player = worlds::player(&self.profile, self.home);
                self.begin(map.start.found(map.land.seed, player), cell);
            }
            Some(Page::Own(own)) => {
                self.reopen(own.number);
            }
            None => {}
        }
    }

    /// Начать новый мир.
    fn begin(&mut self, mut world: GameWorld, cell: Option<(i32, i32)>) {
        self.settle();
        world.give_kit();
        world.set_fair_rule(if self.fair {
            FairRule::Fair
        } else {
            FairRule::Off
        });
        if std::mem::take(&mut self.one_life) {
            world.set_one_life();
        }
        self.file = worlds::target(&self.worlds, None, &world);
        self.version = None;
        self.first_write = true;
        let is_first = self.own.is_empty();
        let knows_keys = !is_first || !self.profile.campaign_done.is_empty();
        self.start_world(world, cell);
        if let Some(scene) = &mut self.scene {
            let hello = Hello {
                about: scene.world().daily_start(),
                is_first,
                teaches: !knows_keys,
                // Начали не в лагере, а у места на карте — двора там не видно.
                shows_yard: self.has_overture && cell.is_none(),
            };
            if is_first && self.has_overture {
                scene.open_world(hello);
            } else {
                scene.begin_world(hello);
            }
        }
    }

    /// Прожить ещё одну жизнь: тот же номер мира и край, с которого всё началось, и всё сначала.
    fn live_again(&mut self) {
        let Some(world) = self.scene.as_ref().map(|scene| scene.world()) else {
            return;
        };
        let Some(land) = world.one_life() else { return };
        let player = worlds::player(&self.profile, self.home);
        let (fresh, fair) = (
            world.again(land, player),
            world.fair_rule() != FairRule::Off,
        );
        if !self.save_before_exit() {
            return;
        }
        let usual = std::mem::replace(&mut self.fair, fair);
        self.one_life = true;
        self.begin(fresh, None);
        self.fair = usual;
    }

    /// Открыть главу кампании: с того места, которое помнит путевой журнал, или с начала.
    fn begin_flight(&mut self, chapter: Chapter) {
        self.fly(chapter, false);
    }

    /// То же из меню и после прошлой главы: кто начинает её впервые, сперва увидит, что случилось.
    fn open_flight(&mut self, chapter: Chapter) {
        self.fly(chapter, !self.profile.has_passed(chapter));
    }

    /// `shows` — с картинками, если глава и правда начинается, а не продолжается с журнала.
    fn fly(&mut self, chapter: Chapter, shows: bool) {
        self.settle();
        let player = worlds::player(&self.profile, self.home);
        let (kept, version) = flights::resume(&self.worlds, chapter, player);
        let mut world = kept.unwrap_or_else(|| {
            if chapter.letter().is_some() {
                return GameWorld::begin_letter(chapter, self.profile.letters.home, player);
            }
            let again = self.profile.has_passed(chapter);
            GameWorld::begin_chapter(chapter, player, self.profile.cargo, again)
        });
        let said = std::mem::take(&mut world.said);
        self.file = flights::path(&self.worlds, chapter);
        let shows = shows && version.is_none();
        self.version = version;
        self.first_write = false;
        self.start_world(world, None);
        let mut others = Chapter::LETTERS.iter().filter(|&&other| other != chapter);
        let is_last = chapter.letter().is_some() && others.all(|&it| self.profile.has_passed(it));
        if let Some(scene) = self
            .scene
            .as_mut()
            .filter(|_| is_last && !self.profile.met_seven)
        {
            scene.owe_seven();
        }
        match &mut self.scene {
            Some(scene) if shows => scene.open_chapter(said),
            Some(scene) => scene.begin_story(said),
            None => {}
        }
    }

    /// Войти в письмо со страницы журнала. Свой мир записан и ждёт: котик вернётся туда же, где стоял.
    fn step_into(&mut self, letter: Chapter) {
        let is_shared = self.scene.as_ref().is_none_or(|scene| scene.is_shared());
        if is_shared || !self.save_before_exit() {
            return;
        }
        let home = self.file.clone();
        self.exit_scene();
        // Его картинки только что были на странице.
        self.fly(letter, false);
        self.awaits = Some(home);
    }

    /// Письмо прожито: назад в свой мир. Вошли из меню — к остальным письмам.
    fn step_home(&mut self) {
        let home = self.awaits.take();
        if !self.save_before_exit() {
            self.awaits = home;
            return;
        }
        self.exit_scene();
        self.find_worlds();
        let number = home.and_then(|home| self.own.iter().position(|own| *own == home));
        if !number.is_some_and(|number| self.reopen(number)) {
            self.open_letters();
        }
    }

    /// Открыть мир игрока под этим номером. `false` — не открылся.
    fn reopen(&mut self, number: usize) -> bool {
        self.settle();
        if self.server.keeps(&self.own[number]) {
            self.enter_hearth();
            return true;
        }
        let path = &self.own[number];
        let player = worlds::player(&self.profile, self.home);
        let Ok((mut world, file)) = worlds::open_file(path, player, None) else {
            return false;
        };
        // Мир погостил на сервере: рюкзак и двор там были за номером профиля.
        world.settle_home(self.profile.uid);
        // Копируем проверенный файл до расчёта «Пока тебя не было». У одной жизни прежних копий нет.
        let is_kept = path.parent() == Some(&self.worlds) && worlds::is_own(path);
        if is_kept && world.one_life().is_none() {
            let _ = worlds::history::entry(&self.worlds, path, world.clock.day, file.bytes());
        }
        let away = worlds::waited(path);
        let rested = world.come_back(away, false);
        let question = rested.as_ref().and_then(|home| self.call_question(home));
        self.file = worlds::target(&self.worlds, Some(path), &world);
        self.first_write = self.file != *path;
        self.version = (!self.first_write).then_some(file);
        self.start_world(world, None);
        self.welcome_to_workshop();
        if let Some(scene) = &mut self.scene {
            scene.remind();
            scene.owe_reveal(self.profile.knows_knocker);
            if away >= LATELY {
                scene.open_lately(self.profile.lately);
            }
            if let Some(home) = rested {
                scene.greet(&home, question);
            }
        }
        true
    }

    fn start_world(&mut self, world: GameWorld, cell: Option<(i32, i32)>) {
        self.start_local(world, cell, true);
    }

    fn start_local(&mut self, world: GameWorld, cell: Option<(i32, i32)>, overview: bool) {
        let purse = self.wallet.open(&self.worlds, &self.profile);
        self.start_with(purse, world, cell, overview);
    }

    /// Начать с этим кошельком, а не с тем, что на диске.
    fn start_with(
        &mut self,
        purse: Purse,
        mut world: GameWorld,
        cell: Option<(i32, i32)>,
        overview: bool,
    ) {
        world.unix = worlds::unix_now();
        world.sower = worlds::sower(&self.profile);
        world.set_rental_rules(
            self.rental_limit.unwrap_or(self.profile.rentals),
            self.rental_minutes,
        );
        (world.book, world.album) = (self.profile.book, self.profile.album);
        world.laurels = self.profile.laurels();
        world.fair.first.clone_from(&self.profile.shifts);
        world.sisters = title::visits::known(&self.worlds);
        let now = SystemTime::now().duration_since(UNIX_EPOCH);
        let run = now.map_or(0, |now| now.as_micros() as i64);
        world.take_purse(purse, run);
        self.show_world(world, cell, overview);
    }

    /// С чем котик приходит в чужой мир.
    fn me(&mut self) -> Guest {
        if self.profile.uid == 0 {
            // По этому номеру друг узнает котика и в следующий раз. Ноль у хозяина мира.
            let uid = (RandomState::new().hash_one(self.profile.look) as i64 & i64::MAX).max(1);
            self.profile.uid = uid;
            if worlds::set(&self.worlds, "profile", "uid", uid.into()).is_err() {
                self.refusal = Some("Профиль не записался");
            }
        }
        if self.profile.secret == 0 {
            // Тайна профиля: по ней сервер узнает, что котик с этим номером наш. Её никому не показывают.
            let secret = (RandomState::new().hash_one(self.profile.uid) as i64 & i64::MAX).max(1);
            self.profile.secret = secret;
            if worlds::set(&self.worlds, "profile", "secret", secret.into()).is_err() {
                self.refusal = Some("Профиль не записался");
            }
        }
        Guest {
            uid: self.profile.uid,
            player: worlds::player(&self.profile, self.home),
            purse: self.wallet.open(&self.worlds, &self.profile),
            book: self.profile.book,
            album: self.profile.album,
            laurels: self.profile.laurels(),
            sower: worlds::sower(&self.profile),
            look: Some(self.profile.look),
            sewn: self.profile.sewn(),
            word: self.profile.word(),
            greets: self.profile.passport.greets(),
        }
    }

    /// Мир друга пришёл: играем в нём. `place` — адрес, по которому его найдут и в следующий раз.
    fn visit(&mut self, mut world: GameWorld, visit: Visit, place: Option<String>) {
        if let Some(place) = place {
            self.profile.remember_ip(place);
            let friends = Variant::PackedStringArray(self.profile.recent_ips.clone());
            // Не записалось — наберут заново.
            let _ = worlds::set(&self.worlds, "net", "recent_ips", friends);
        }
        let seat = world.seat_of(visit.uid()).unwrap_or(0);
        world.pass_turn(seat);
        self.show_world(world, None, true);
        let is_first = self.own.is_empty();
        if let Some(scene) = &mut self.scene {
            scene.join(visit);
            match scene.world().mission.as_ref().map(Mission::greeting) {
                Some(said) => scene.begin_story(said),
                None if scene.greet_guest_story() => (),
                None => scene.introduce(scene.world().daily_hello(), is_first),
            }
        }
        self.stamp_passport();
    }

    /// Котик улетел к соседям, и игра летит за ним. Рыбки и навыки она везёт из профиля, поэтому сначала их запись. А из дома
    /// с ним едет и гостинец.
    fn depart(&mut self, to: &Sister) {
        self.record_purse(self.purse_pending);
        let is_ready = !self.purse_pending && !self.pending_pass;
        let (mut me, secret) = (self.me(), self.profile.secret as u64);
        let Some(scene) = &mut self.scene else { return };
        me.greets.has_treat = !scene.is_shared();
        if is_ready {
            scene.depart(to, me, secret);
        } else {
            scene.stay("Кошелёк не записался — котолёт улетел без тебя");
        }
    }

    /// Котик долетел из дома к соседям. Дом пишем таким, каким он их дождётся: котолёт на площадке, а котик у дверцы.
    fn go_visiting(&mut self, world: GameWorld, visit: Visit) {
        if !self.save_before_exit() {
            if let Some(scene) = &mut self.scene {
                scene.stay_home();
            }
            return;
        }
        let home = self.file.clone();
        self.exit_scene();
        self.land(world, visit, true);
        self.awaits = Some(home);
    }

    /// Котолёт везёт котика домой: туда, откуда он улетел, а пришёл он из меню — в последний из своих миров. Своего мира ещё нет —
    /// в меню.
    fn fly_home(&mut self) {
        self.record_purse(self.purse_pending);
        if self.purse_pending || self.pending_pass || !self.save_before_exit() {
            if let Some(scene) = &mut self.scene {
                scene.stay("Кошелёк не записался — котолёт улетел без тебя");
            }
            return;
        }
        let from = self.scene.as_ref().map(|scene| scene.visited());
        let home = self.awaits.take();
        self.exit_scene();
        if let Some(menu) = &mut self.menu {
            menu.close_lobby();
        }
        self.find_worlds();
        let known = home.and_then(|home| self.own.iter().position(|own| *own == home));
        let Some(number) = known.or_else(|| self.first_playable()) else {
            return;
        };
        if self.reopen(number) {
            if let Some((scene, from)) = self.scene.as_mut().zip(from) {
                scene.come_home(&from);
            }
        }
    }

    /// Котолёт долетел до соседнего мира, а не ответил тот — вернулся. Дом, из которого котик улетел, ждёт его и дальше.
    fn land(&mut self, mut world: GameWorld, visit: Visit, came: bool) {
        let seat = world.seat_of(visit.uid()).unwrap_or(0);
        world.pass_turn(seat);
        let home = self.awaits.take();
        self.show_world(world, None, true);
        self.awaits = home;
        if let Some(scene) = &mut self.scene {
            scene.join(visit);
            scene.touch_down(came);
        }
        self.stamp_passport();
    }

    /// Открыть свой мир друзьям.
    fn invite(&mut self) {
        self.learn_rules();
        let Some(scene) = &mut self.scene else { return };
        if scene.world().one_life().is_some() {
            return scene.warn("С одной жизнью играют без друзей");
        }
        match Udp::at_home() {
            Ok(wire) => {
                let port = wire.port();
                scene.resume();
                scene.invite(Box::new(wire), port);
            }
            Err(_) => scene.warn("Сети нет. Проверь Wi-Fi"),
        }
    }

    fn show_world(&mut self, world: GameWorld, cell: Option<(i32, i32)>, overview: bool) {
        self.settle();
        self.due = Default::default();
        self.close_diary("вышел из мира");
        self.flight = flights::mark(&world);
        self.pending_pass = false;
        (self.chance, self.silent) = (None, None);
        self.tune();
        self.fish = (world.purse.fish, world.purse.skill_fish());
        self.purse_pending = false;
        self.purse_ahead = false;
        let gallery = Gallery::of(&world.catalog, &mut self.gallery);
        // В письме котик — тот, кто его написал.
        let look = match world.author() {
            Some(author) => author.look,
            None => Look(self.profile.look),
        };
        // Письма, которые сложили без него, гостю никто не показывал.
        let found = world.letters_found();
        let mut scene = Scene::new(gallery, world, look, cell);
        self.old_letters = found;
        self.awaits = None;
        scene.album = self.album.clone();
        if scene.world().is_workshop() {
            scene.sketches = worlds::read_album(&self.worlds, self.saves.as_deref());
        }
        let seen = worlds::colors_seen(&self.worlds, &self.profile);
        scene.discovery = Discovery::new(seen | self.pending_colors.unwrap_or(0));
        scene.fit(self.frame, self.home);
        scene.play_with(self.device);
        self.profile.less_glitch |= self.calm_at_start;
        scene.obey(&self.profile);
        // Как MapEditor._sync, открываем мастерскую в обзоре. Уже оттуда
        // можно идти котиком или начать пробу у сохранённого флажка.
        if overview && scene.world().is_workshop() {
            scene.toggle_editor();
            scene.editor_saved();
        }
        self.scene = Some(Box::new(scene));
        self.change_screen();
        // Новый игрок начинает с той игры, какая есть: в следующий раз расскажем только о том, что выйдет после.
        if self.menu.as_ref().is_some_and(|menu| menu.is_new) {
            self.see_news();
        }
    }

    /// Не запоминаем попытки выхода. После ошибки запись можно повторить,
    /// а новый запрос (в том числе импорт) не разрешает потерять мир.
    fn save_before_exit(&mut self) -> bool {
        if self.store().is_ok() {
            return true;
        }
        if let Some(scene) = &mut self.scene {
            if scene.is_visiting() && (self.purse_pending || self.pending_pass) {
                scene.ask_about_purse(self.pending_pass);
            } else {
                scene.warn("Ошибка записи. Попробуй ещё раз");
            }
        }
        false
    }

    fn leave(&mut self) {
        if self.save_before_exit() {
            self.exit_scene();
        }
    }

    /// Вернуться к карте, когда запись прошла или игрок подтвердил отказ от неё.
    fn exit_scene(&mut self) {
        self.settle();
        self.due = Default::default();
        self.leave_deeds();
        self.close_diary("вышел из мира");
        let scene = self.scene.take();
        self.version = None;
        let visited = scene.as_ref().is_some_and(|scene| scene.is_visiting());
        let end = scene.as_ref().and_then(|scene| scene.farewell());
        // Из своего мира за открытой дверью выходят в меню, как из любого своего. О нём сказать нечего, пока он цел.
        let visited = visited && !(self.step_outside() && end.is_none());
        if scene.is_some() {
            self.voice.hum(Vec::new());
            self.voice.sing(Vec::new());
            self.narrator.hush();
        }
        self.change_screen();
        if self.menu.is_some() {
            self.find_worlds();
            self.page = None;
            self.refusal = None;
            if visited {
                self.open_lobby(end);
            }
            return;
        }
        if !self.first_write && self.file.exists() {
            self.find_worlds();
            let number = self.own.iter().position(|path| *path == self.file);
            self.page = number
                .map(|number| self.own_page(number))
                .or(self.page.take());
        }
    }

    /// F5. В меню паузы для записи есть отдельная кнопка.
    pub fn quick_save(&mut self) {
        if self.scene.as_ref().is_some_and(|s| !s.is_paused()) {
            self.feel(Self::save_world);
        }
    }

    fn save_world(&mut self) {
        let Some(scene) = self.scene.as_mut() else {
            return;
        };
        if scene.is_visiting() {
            scene.warn("Мир друга хранит он сам");
            return;
        }
        if scene.world().hero.is_dead() {
            scene.warn("Котик отдыхает");
            return;
        }
        scene.touched = true;
        self.due.button = true;
        self.keep_world();
    }

    /// Обычная игра на копии карты. При ошибке остаёмся в мастерской.
    fn play_map(&mut self) -> Result<(), &'static str> {
        let Some(scene) = self.scene.as_mut().filter(|s| s.world().is_workshop()) else {
            return Err("Это не мастерская");
        };
        // Даже если открыли сохранение Godot и сразу нажали «Играть»,
        // в списке миров должна остаться своя копия мастерской.
        if scene.editing() {
            // MapEditor.play(false) запускает пробу у флажка или в лагере.
            let world = scene.map_to_save();
            world.walk_from_editor(world.spawn);
        }
        scene.touched = true;
        self.store().map_err(|_| "Мастерская не записалась")?;
        if self.version.is_none() {
            return Err("Мастерская не записалась");
        }
        let scene = self.scene.as_ref().unwrap();
        let player = worlds::player(&self.profile, self.home);
        let mut game = scene
            .world()
            .play_map(player)
            .map_err(|_| "Карта не открылась")?;
        let (file, last_write) =
            worlds::create_map(&self.worlds, self.saves.as_deref(), &mut game)?;
        let original = self.version.replace(last_write).unwrap();
        let workshop = std::mem::replace(&mut self.file, file);
        self.first_write = false;
        self.start_world(game, None);
        if let Some(scene) = &mut self.scene {
            scene.map_start = Some(MapStart {
                workshop,
                original,
                trial: true,
                available: true,
            });
            let intro = match self.device {
                Device::Touch => [
                    "Обычная игра на твоей карте.",
                    "«Меню» — там «В мастерскую».",
                    "Сохрани игру — она останется в списке.",
                ],
                Device::Gamepad => [
                    "Обычная игра на твоей карте: рюкзак стартовый.",
                    "Start — пауза. Там кнопка «В мастерскую».",
                    "Сохрани игру — она останется в списке.",
                ],
                Device::Keys => [
                    "Обычная игра на твоей карте: рюкзак стартовый.",
                    "Esc — пауза. Там кнопка «В мастерскую».",
                    "Сохрани игру (F5) — она останется в списке.",
                ],
            };
            for line in intro {
                scene.say_with_ink(line, Some(0xbfffd9));
            }
        }
        Ok(())
    }

    /// Как Creative.back_to_editor. До успешного открытия мастерской проба на месте.
    fn return_to_workshop(&mut self) -> Result<(), &'static str> {
        self.settle();
        let scene = self.scene.as_ref().ok_or("Нет игры")?;
        let start = scene
            .map_start
            .as_ref()
            .ok_or("Это не игра из мастерской")?;
        if scene.world().is_workshop() || self.file == start.workshop {
            return Err("Не удалось вернуться");
        }
        let player = worlds::player(&self.profile, self.home);
        let (workshop, original) =
            worlds::open_file(&start.workshop, player, Some(start.original.bytes()))?;
        if !workshop.is_workshop() {
            return Err("На этом месте другая игра");
        }
        // Оплаченную вещь нельзя выбросить вместе с пробой. При ошибке
        // оставляем карту открытой, пока не запишутся и кошелёк, и мир.
        if self.purse_pending || self.purse_ahead || (!start.trial && !scene.world().hero.is_dead())
        {
            self.store()
                .map_err(|_| "Ошибка записи. Попробуй ещё раз")?;
        }
        let scene = self.scene.as_mut().unwrap();
        let start = scene.map_start.take().unwrap();
        let words = if !start.trial {
            format!("«{}» осталась в атласе.", worlds::name(&self.file))
        } else if self
            .version
            .take()
            .is_some_and(|file| file.discard(&self.worlds, &self.file))
        {
            "Проба без сохранения удалена.".into()
        } else {
            "Файл пробы не изменён.".into()
        };
        self.file = start.workshop;
        self.version = Some(original);
        self.first_write = false;
        self.start_world(workshop, None);
        if let Some(scene) = &mut self.scene {
            scene.say("Снова в мастерской.");
            scene.say(&words);
        }
        Ok(())
    }

    /// Сделать то, о чём просит меню паузы.
    /// Два одновременных нажатия с разных устройств — одно решение.
    fn overlapping_confirmations(&self) -> bool {
        self.touches.len()
            + usize::from(self.controller.confirming())
            + usize::from(self.keys[Action::Enter as usize])
            > 1
    }

    fn grant(&mut self, wish: Option<Wish>) {
        // Уходит из мира: сперва узнаём, что от него уже на диске.
        if let Some(
            Wish::Leave
            | Wish::ConfirmExit
            | Wish::Fly(_)
            | Wish::Restart(_)
            | Wish::Again
            | Wish::Relive(_)
            | Wish::Home,
        ) = wish
        {
            self.settle();
        }
        if (self.pending_pass || self.purse_pending)
            && matches!(wish, Some(Wish::Fly(_) | Wish::Restart(_)))
            && self
                .scene
                .as_ref()
                .is_some_and(|scene| scene.is_story_over())
            && self.store().is_err()
        {
            if let Some(scene) = &mut self.scene {
                scene.warn("Не удалось записать итог главы");
            }
            return;
        }
        match wish {
            None => (),
            Some(Wish::Leave) => {
                let paid = self.version.is_some() && (self.purse_pending || self.purse_ahead);
                if !self
                    .scene
                    .as_mut()
                    .is_some_and(|s| s.ask_before_leaving(paid))
                {
                    self.leave();
                }
            }
            Some(Wish::ConfirmExit) => {
                if self.overlapping_confirmations() {
                    return;
                }
                let Some(scene) = self.scene.as_ref().filter(|s| s.confirming_exit()) else {
                    return;
                };
                if scene.closing_window() {
                    self.exit_scene();
                    self.quitting = true;
                } else if scene.waiting_for_purse() && scene.is_visiting() {
                    self.pending_pass = false;
                    self.purse_pending = false;
                    self.exit_scene();
                } else if scene.world().hero.is_dead()
                    && !scene.is_shared()
                    && !scene.is_story_over()
                {
                    if self.version.is_some() && (self.purse_ahead || self.purse_pending) {
                        return self.leave();
                    }
                    self.record_purse(true);
                    if self.purse_pending {
                        if let Some(scene) = &mut self.scene {
                            scene.warn("Кошелёк не записался. Повтори попытку");
                        }
                        return;
                    }
                    self.exit_scene();
                } else {
                    self.leave();
                }
            }
            Some(Wish::Fly(chapter)) => {
                // «Ещё раз» в письме: свой мир ждёт по-прежнему.
                let home = self.awaits.take();
                self.open_flight(chapter);
                self.awaits = home.filter(|_| chapter.letter().is_some());
            }
            Some(Wish::Relive(letter)) => self.step_into(letter),
            Some(Wish::Home) => self.step_home(),
            Some(Wish::Again) => self.live_again(),
            Some(Wish::Restart(chapter)) => {
                if flights::discard(&self.worlds, chapter, self.version.as_ref()).is_ok() {
                    self.begin_flight(chapter);
                } else if let Some(scene) = &mut self.scene {
                    scene.warn("Журнал изменился или недоступен");
                }
            }
            Some(Wish::Save) => self.save_world(),
            Some(action @ (Wish::PlayMap | Wish::Return)) => {
                let result = if action == Wish::Return {
                    self.return_to_workshop()
                } else {
                    self.play_map()
                };
                if let Err(why) = result {
                    if let Some(scene) = &mut self.scene {
                        scene.warn(why);
                    }
                }
            }
            Some(Wish::Invite) => self.invite(),
            Some(Wish::Learn) => {
                self.learn_rules();
                if let Some(scene) = &mut self.scene {
                    scene.obey_rules();
                }
            }
            Some(Wish::Door) => {
                if let Some(scene) = &mut self.scene {
                    scene.open_door(Door::open);
                }
            }
            Some(Wish::Share(letter)) => self.letter = Some(letter),
            Some(Wish::Report) => self.ask_report(),
            Some(Wish::Paste) => self.pasting = true,
            Some(Wish::Part) => {
                if let Some(scene) = &mut self.scene {
                    scene.part();
                    scene.warn("Мир закрыт для друзей");
                }
            }
            Some(Wish::Call(on)) => {
                if !self.switch_calls(on) {
                    if let Some(scene) = &mut self.scene {
                        scene.warn("Не записалось: мало места");
                    }
                }
            }
            Some(Wish::Quit) => self.quitting = self.save_before_exit(),
            Some(Wish::Set(section, key, value)) => {
                if !self.set_setting(section, key, value) {
                    if let Some(scene) = &mut self.scene {
                        scene.warn("Не записалось: мало места");
                    }
                }
            }
        }
    }

    /// Запомнить настройку в профиле и сразу её слушаться: из паузы и из главного меню. `false` — не
    /// записалась.
    fn set_setting(&mut self, section: &'static str, key: &'static str, value: Variant) -> bool {
        // Профиль сейчас прочтут с диска заново: всё, что ждало записи, должно быть уже там.
        self.settle();
        let written = worlds::set(&self.worlds, section, key, value).is_ok();
        if key == "less_glitch" && written {
            self.calm_at_start = false;
        }
        // Кошелёк открытого мира посчитан от прежних рыбок профиля.
        let profile = worlds::profile(&self.worlds, self.saves.as_deref());
        let before = std::mem::replace(&mut self.profile, profile);
        self.choose_language();
        self.profile.add_chapters(&before);
        self.profile.less_glitch |= self.calm_at_start;
        (self.profile.fish, self.profile.paid) = (before.fish, before.paid);
        self.profile.maps = before.maps;
        (self.profile.book, self.profile.album) = (before.book, before.album);
        (self.profile.cards, self.profile.solved) = (before.cards, before.solved);
        self.profile.schemes = before.schemes;
        // Рыбок за навык возьмём, только когда он уже записан.
        self.keep_purse();
        self.tune();
        if key == "aloud" && self.profile.aloud && !before.aloud {
            self.greet_aloud();
        }
        if key == "vibration" && self.profile.vibration {
            self.buzz.greet();
        }
        if let Some(scene) = &mut self.scene {
            scene.obey(&self.profile);
        }
        written
    }

    /// Экран «Клавиши» ждёт новую клавишу и забирает нажатую. `false` — никто её не ждёт.
    pub fn take_key(&mut self, pressed: u8) -> bool {
        self.feel(|app| {
            let Some(scene) = app.scene.as_mut().filter(|scene| scene.waits_key()) else {
                return false;
            };
            let wish = scene.take_key(pressed);
            app.grant(wish);
            true
        })
    }

    fn toggle_atlas(&mut self) {
        self.change_screen();
        self.one_life = false;
        if self.page.take().is_none() {
            self.find_worlds();
            self.page = Some(self.first_page());
        }
    }

    /// Нажали ли с прошлого вопроса кнопку, которая принимает файл. Окно выбора открывает
    /// система, а файл придёт в [`App::receive`].
    pub fn asks_file(&mut self) -> bool {
        std::mem::take(&mut self.asking)
    }

    /// Слова системного окна, в котором выбирают файл: название и два вида файлов.
    pub fn file_words(&self) -> [String; 3] {
        let lang = tr::Lang::from_code(&self.profile.language);
        ["Принять файл мира", "Миры «Мур-Глитча»", "Все файлы"].map(|words| lang.text(words).into())
    }

    /// Файл бросили на окно игры. Открытый мир ради него не закрываем: там могут играть и друзья.
    pub fn drop_file(&mut self, file: &[u8], name: &str) {
        match &mut self.scene {
            Some(scene) => scene.warn("Чтобы принять мир друга, выйди в меню"),
            None => self.receive(file, name),
        }
    }

    /// Принять файл мира — от друга или из версии на Godot — и показать его в атласе.
    pub fn receive(&mut self, file: &[u8], name: &str) {
        self.feel(|app| app.heed_file(file, name));
    }

    fn heed_file(&mut self, file: &[u8], name: &str) {
        if self.finish_stitch().is_err() {
            return;
        }
        if self.scene.is_some() {
            self.leave();
        }
        if self.scene.is_some() {
            return; // Открытый мир не записался, бросать его нельзя.
        }
        self.change_screen();
        if let Some(menu) = &mut self.menu {
            menu.clear();
        }
        // Пока выбирали файл, другое окно могло изменить порядок миров
        // или убрать текущую карту вместе с её историей.
        let previous = match &self.page {
            Some(Page::Own(own)) => self.own.get(own.number).cloned(),
            _ => None,
        };
        self.find_worlds();
        let player = worlds::player(&self.profile, self.home);
        let received = worlds::receive(&self.worlds, file, name, player);
        self.refusal = received.as_ref().err().copied();
        if received.is_ok() {
            self.find_worlds();
        }
        if let Some(path) = received.ok().or(previous) {
            let number = self.own.iter().position(|own| *own == path);
            self.page = number.map(|number| self.own_page(number));
        }
        if self.page.is_none() {
            self.page = Some(self.first_page());
        }
    }

    /// Профиль с диска: что выбрали здесь и что осталось от версии на Godot.
    pub(crate) fn read_profile(&mut self) {
        self.profile = worlds::profile(&self.worlds, self.saves.as_deref());
        self.choose_language();
    }

    fn find_worlds(&mut self) {
        let saves = self.saves.as_deref();
        self.own = worlds::list(&self.worlds, saves);
        self.order = atlas::Order::new(&self.worlds, saves, &self.own);
        self.find_hearth();
        self.read_profile();
        if let Some(menu) = &mut self.menu {
            menu.fish = worlds::Wallet::default()
                .open(&self.worlds, &self.profile)
                .fish
                .unwrap_or(0);
        }
        self.refresh_daily();
    }

    /// Сначала избранное и свежие миры, а когда их нет — первый край.
    fn first_page(&self) -> Page {
        if self.own.is_empty() {
            Page::new(SEEDS[0], atlas::Start::default())
        } else {
            self.own_page(self.order.at(0))
        }
    }

    fn own_page(&self, number: usize) -> Page {
        let player = worlds::player(&self.profile, self.home);
        Page::own(&self.own, &self.order, number, player, &self.server)
    }

    /// Стрелки листают края этого сида, а за ними сад, или миры игрока, «Сид» — сиды, а за последним свои миры.
    fn turn_page(&self, action: Action) -> Option<Page> {
        let step = match action {
            Action::Left => -1,
            Action::Right => 1,
            Action::Place => 0,
            _ => return None,
        };
        let turn = |at: usize, count: usize| (at as i32 + step).rem_euclid(count as i32) as usize;
        Some(match (self.page.as_ref()?, step) {
            (Page::Own(_), 0) => Page::new(SEEDS[0], atlas::Start::default()),
            (Page::Own(own), _) => self.own_page(self.order.at(turn(own.place, self.own.len()))),
            (Page::New(map, _), 0) => {
                let next = SEEDS.iter().skip_while(|&&seed| seed != map.land.seed);
                match next.clone().nth(1) {
                    Some(&seed) => Page::new(seed, map.start),
                    None if self.own.is_empty() => Page::new(SEEDS[0], map.start),
                    None => self.first_page(),
                }
            }
            (Page::New(map, _), _) => Page::new(map.land.seed, map.start.turn(step)),
        })
    }

    /// Открыта ли поверх карты страница о выбранном мире: его копии или файл.
    fn has_card(&self) -> bool {
        self.history.is_some() || self.parcel.is_some() || self.door.is_some()
    }

    /// Подтверждение на другом устройстве тоже ждёт отпускания первой кнопки.
    fn removing_in_atlas(&self) -> Option<Button> {
        if self.has_card() {
            Some(Button::Y)
        } else if self.workshop.is_some() && !self.workshop_typing() {
            Some(Button::Back)
        } else {
            None
        }
    }

    fn trigger(&mut self, action: Action) {
        if self.in_menu() {
            self.menu_key(action);
            return;
        }
        if let Some(scene) = &mut self.scene {
            match action {
                // Шлюз и его быстрые переходы нужны только на испытательном стенде.
                Action::Atlas if self.menu.is_none() => self.leave(),
                Action::Atlas => (),
                Action::Editor if !self.keys[Action::Control as usize] => {
                    if scene.toggle_editor() {
                        self.change_screen();
                    }
                }
                Action::Save if scene.editing() && self.keys[Action::Control as usize] => {
                    self.quick_save();
                }
                _ => scene.choose(action),
            }
            return;
        }
        if self.page.is_some() {
            if action == Action::Take
                && self.removing_in_atlas().is_some_and(|button| {
                    !self.touches.is_empty()
                        || self.keys[Action::Take as usize] && self.controller.holds(button)
                })
            {
                return;
            }
            if self.history.is_some() {
                self.choose_copy(action);
                return;
            }
            if self.parcel.is_some() {
                self.choose_parcel(action);
                return;
            }
            if self.door.is_some() {
                self.choose_door(action);
                return;
            }
            if self.workshop.is_some() || !self.marks.open() && action == Action::WorkshopClock {
                self.choose_workshop(action);
                return;
            }
            if self.marks.open() || action == Action::Bag {
                self.choose_marks(action);
                return;
            }
            if action == Action::Use && self.open_copies() {
                return;
            }
            if matches!(
                action,
                Action::Use | Action::Left | Action::Right | Action::Place
            ) {
                for touch in self.touches.values_mut() {
                    if *touch == Touch::Explore {
                        *touch = Touch::Blocked;
                    }
                }
            }
            match action {
                Action::Close if self.menu.is_some() => self.toggle_atlas(),
                Action::Atlas | Action::Jump => self.toggle_atlas(),
                Action::Enter => self.enter(None),
                Action::File => self.asking = true,
                Action::Rocket if self.offers_parcel() => self.open_parcel(),
                Action::Journal if self.offers_rules() => self.fair = !self.fair,
                Action::Skills if self.offers_rules() => self.one_life = !self.one_life,
                Action::Journal if self.offers_favorite() => self.toggle_favorite(),
                Action::Use => {
                    if let Some(page) = &mut self.page {
                        page.toggle_fog();
                    }
                    self.refusal = None;
                }
                _ => {
                    self.page = self.turn_page(action).or(self.page.take());
                    self.refusal = None;
                }
            }
            return;
        }
        let (x, y) = self.world.target();
        match action {
            Action::Atlas => self.toggle_atlas(),
            Action::Jump => self.jump = true,
            Action::Dig | Action::Use => {
                self.world.dig(x, y);
            }
            Action::Place => {
                self.world.place(x, y);
            }
            Action::Reset => {
                self.world = World::start();
                self.jump = false;
                self.notice = None;
            }
            Action::Save => {
                let status = if self.save().is_ok() { "OK" } else { "!" };
                self.notice = Some((status, self.world.tick.saturating_add(90)));
            }
            Action::Left
            | Action::Right
            | Action::Up
            | Action::Down
            | Action::Sprint
            | Action::Shift
            | Action::Take
            | Action::Bag
            | Action::Close
            | Action::Pulse
            | Action::Rocket
            | Action::Journal
            | Action::Schemes
            | Action::Skills
            | Action::Gift
            | Action::RollCall
            | Action::Chat
            | Action::WorkshopClock
            | Action::Editor
            | Action::ZoomIn
            | Action::ZoomOut
            | Action::Control
            | Action::File
            | Action::Enter => (),
        }
    }

    /// Обычная клавиша вместо нажатой: игрок мог их переставить. `None` — она теперь молчит.
    pub fn logical(&self, pressed: u8) -> Option<u8> {
        // M могла быть назначена действию самим игроком. Отключаем старую
        // команду только после применения его раскладки.
        self.profile
            .keys
            .logical(pressed)
            .filter(|&key| self.menu.is_none() || key != b'M')
    }

    /// Буквы получает табло или чат, пока на экране открыто его окно.
    pub fn writing_sign(&self) -> bool {
        let scene = self.scene.as_ref();
        scene.is_some_and(|scene| scene.writing_sign() || scene.is_chatting())
    }

    /// Знак из текущей раскладки клавиатуры.
    pub fn type_sign(&mut self, ch: char) {
        self.feel(|app| app.heed_sign(ch));
    }

    fn heed_sign(&mut self, ch: char) {
        let Some(scene) = &mut self.scene else { return };
        if !scene.is_chatting() {
            return scene.type_sign(ch);
        }
        if ch == '\r' && scene.is_steered() {
            let wish = scene.press_steered(false, false);
            return self.grant(wish);
        }
        scene.drop_steering();
        scene.type_chat(ch);
    }

    /// Шаг по табло вдоль строки или в соседний ряд, а в чате — по фразам.
    pub fn sign_arrow(&mut self, dx: i32, dy: i32) {
        self.feel(|app| match &mut app.scene {
            Some(scene) if scene.is_chatting() => scene.steer((dx, dy)),
            Some(scene) => scene.sign_arrow(dx, dy),
            None => (),
        });
    }

    pub fn key(&mut self, action: Action, down: bool) {
        self.feel(|app| app.heed_key(action, down));
    }

    fn heed_key(&mut self, action: Action, down: bool) {
        if down {
            self.play_with(self.home);
        }
        // В мире ставит правая кнопка мыши, а клавиша Q даёт импульс. В окне она бросает вещь.
        let world = self.scene.as_ref().is_some_and(|scene| !scene.has_window());
        let pulse = self.keys[Action::Pulse as usize] || down && world;
        let action = match action {
            Action::Place if pulse => Action::Pulse,
            action => action,
        };
        let held = &mut self.keys[action as usize];
        if std::mem::replace(held, down) != down && down && !self.drive_window(action) {
            self.struck[action as usize] = true;
            self.trigger(action);
        }
        if self.scene.as_deref().is_some_and(Scene::has_window) {
            self.reload.cancel();
        }
    }

    /// Окно без мыши: стрелки ведут рамку, Enter нажимает, с Shift — перекладывает стопку.
    /// `false` — у окна для этой клавиши дела нет.
    fn drive_window(&mut self, action: Action) -> bool {
        if self.has_name_box() {
            match action {
                Action::Enter => self.close_name_box(true),
                Action::Close => self.close_name_box(false),
                Action::Take => self.name_char('\u{8}'),
                _ => (),
            }
            return true;
        }
        let Some(scene) = self.scene.as_mut().filter(|scene| scene.has_window()) else {
            return false;
        };
        let way = match action {
            Action::Left => (-1, 0),
            Action::Right => (1, 0),
            Action::Up => (0, -1),
            // Клавиша S в окне — тоже «вниз».
            Action::Down | Action::Save => (0, 1),
            Action::Enter => {
                let wish = scene.press_steered(false, self.keys[Action::Shift as usize]);
                self.grant(wish);
                return true;
            }
            _ => return false,
        };
        scene.steer(way);
        true
    }

    /// Мышь прошла над кадром. Нажатий здесь нет. Дрожь мыши на столе рамку окна и геймпад не
    /// перебивает.
    pub fn hover(&mut self, x: i32, y: i32) {
        const SHAKE: i32 = 3;
        let away = (x - self.cursor.0).abs().max((y - self.cursor.1).abs());
        let steered = self.scene.as_ref().is_some_and(|scene| scene.is_steered());
        if away > SHAKE || self.device == self.home && !steered {
            self.take_mouse((x, y));
        }
    }

    /// Мышь сдвинули или нажали.
    fn take_mouse(&mut self, at: (i32, i32)) {
        self.cursor = at;
        if let Some(menu) = &mut self.menu {
            menu.steered = false;
        }
        self.play_with(self.home);
        if let Some(scene) = &mut self.scene {
            scene.drop_steering();
        }
    }

    /// Что на геймпаде в этом кадре. Чем играют, видно по тому, что трогали последним.
    pub fn gamepad(&mut self, now: Gamepad) {
        self.feel(|app| app.heed_gamepad(now));
    }

    fn heed_gamepad(&mut self, now: Gamepad) {
        let pressed = self.controller.turn(now);
        if self.controller.is_used() {
            self.play_with(Device::Gamepad);
        }
        for side in [0, 1] {
            let pulls = self.controller.pulls(side);
            if std::mem::replace(&mut self.pulled[side], pulls) != pulls {
                self.pull(side, pulls);
            }
        }
        // В окне и в атласе левый стик ведёт так же, как крестовина.
        let leaned = self.controller.leaned();
        let menu = self.scene.as_ref().is_none_or(|scene| scene.has_window());
        let leaned = leaned.filter(|_| menu);
        let marks = self.marks.open();
        let card = self.has_card();
        let workshop = self.workshop.is_some();
        let typing = self.workshop_typing();
        let naming = self.has_name_box();
        let exiting = self.scene.as_ref().is_some_and(|s| s.confirming_exit());
        let lens = self.scene.as_ref().and_then(|scene| scene.lens_layer());
        let on_shore = self.scene.as_ref().is_some_and(|scene| scene.at_meeting());
        let moving_in_lens = lens.is_some()
            && (leaned.is_some() || pressed.iter().any(|button| button.way().is_some()));
        for button in pressed.into_iter().chain(leaned) {
            // ↑ и A в одном кадре открывают разговор, но не меняют маршрут и не поют первую ноту.
            if moving_in_lens && button == Button::A {
                self.controller.mute(button);
                continue;
            }
            // Смена строки и подтверждение в одном кадре не должны убрать прежнюю карту.
            if workshop
                && !typing
                && button == Button::Back
                && (now.buttons != Button::Back.bit() || leaned.is_some())
            {
                continue;
            }
            if card
                && matches!(button, Button::Y | Button::A)
                && (now.buttons != button.bit() || leaned.is_some())
            {
                continue;
            }
            if (naming || exiting)
                && matches!(button, Button::Start | Button::A)
                && (now.buttons != button.bit() || leaned.is_some())
            {
                continue;
            }
            self.push(button);
            // Вместе с B могли нажать стрелку. Она ещё принадлежит карточке.
            if self.scene.as_ref().is_some_and(|scene| scene.at_meeting()) != on_shore
                || self.scene.as_ref().and_then(|scene| scene.lens_layer()) != lens
                || self.marks.open() != marks
                || self.has_card() != card
                || self.workshop.is_some() != workshop
                || self.workshop_typing() != typing
                || self.has_name_box() != naming
                || self.scene.as_ref().is_some_and(|s| s.confirming_exit()) != exiting
            {
                break;
            }
        }
    }

    /// Курки — это кнопки мыши: правый копает и бьёт, левый ставит, а вещь с делом для E пускает
    /// в дело.
    fn pull(&mut self, side: usize, down: bool) {
        if self.editing() {
            self.scene.as_mut().unwrap().editor_trigger(side, down);
            return;
        }
        let id = if side == 0 { SECOND } else { 0 };
        if !down {
            // Курок не захватывает указатель в окне и редакторе.
            if matches!(
                self.touches.get(&id),
                Some(Touch::Field | Touch::Hold | Touch::Blocked)
            ) {
                self.touches.remove(&id);
            }
            return;
        }
        let Some(scene) = self
            .scene
            .as_mut()
            .filter(|scene| !scene.has_window() && !scene.editing())
        else {
            return;
        };
        let touch = if id != SECOND || !scene.use_aimed() {
            self.taps[1 - side] = TAP;
            Touch::Field
        } else if scene.is_holding() {
            Touch::Hold
        } else {
            Touch::Blocked
        };
        self.touches.insert(id, touch);
    }

    /// Нажали кнопку геймпада. Котика водят те, что держат: их спросит [`App::pressed`].
    fn push(&mut self, button: Button) {
        if self.has_name_box() {
            self.controller.mute(button);
            self.name_pad(button);
            return;
        }
        let Some(scene) = &mut self.scene else {
            let action = match button {
                Button::X if self.naming() => Action::Take,
                Button::Back if self.workshop.is_some() && !self.workshop_typing() => Action::Take,
                Button::Start if self.workshop_typing() => {
                    self.workshop_char('\r');
                    self.controller.mute(button);
                    return;
                }
                Button::Y if self.has_card() => Action::Take,
                Button::Up if self.history.is_some() => Action::Up,
                Button::Down if self.history.is_some() => Action::Down,
                Button::Down if self.offers_parcel() => Action::Rocket,
                Button::Up if self.in_menu() || self.workshop.is_some() => Action::Up,
                Button::Down if self.in_menu() || self.workshop.is_some() => Action::Down,
                Button::B | Button::Back if self.in_menu() => Action::Close,
                Button::Start if self.in_menu() => Action::Enter,
                Button::A if self.page.is_some() || self.in_menu() => Action::Enter,
                Button::LeftStick if self.page.is_some() => Action::WorkshopClock,
                Button::RightStick if self.page.is_some() => Action::Bag,
                Button::Back
                    if self.offers_rules() || self.offers_favorite() || self.door.is_some() =>
                {
                    Action::Journal
                }
                Button::Up if self.offers_rules() => Action::Skills,
                Button::A => Action::Jump,
                Button::X => Action::Use,
                Button::Y => Action::Place,
                Button::B if self.page.is_none() => Action::Place,
                Button::B | Button::Start | Button::Back => Action::Atlas,
                Button::Left | Button::LeftShoulder => Action::Left,
                Button::Right | Button::RightShoulder => Action::Right,
                _ => return,
            };
            self.trigger(action);
            return;
        };
        if !scene.has_window() {
            if button == Button::Back && scene.world().is_workshop() {
                return self.trigger(Action::Editor);
            }
            if scene.editing() {
                if let Some(action) = scene.album_pad(button) {
                    self.controller.mute(button);
                    self.album_action(action);
                    return;
                }
                if button == Button::Y && scene.pad_can_copy() {
                    self.controller.mute(button);
                    self.copy_sketch();
                    return;
                }
                if scene.editor_pad(button) {
                    self.controller.mute(button);
                    return;
                }
                match button {
                    Button::LeftShoulder => return scene.choose(Action::ZoomOut),
                    Button::RightShoulder => return scene.choose(Action::ZoomIn),
                    _ => (),
                }
            }
            match button {
                Button::Y => scene.choose(Action::Bag),
                Button::Start => scene.open_pause(),
                Button::Back if scene.is_called() => scene.call_friends(),
                Button::Back => scene.follow_card(),
                Button::LeftShoulder => scene.scroll(-1),
                Button::RightShoulder => scene.scroll(1),
                _ => return,
            }
        } else if let Some(way) = button.way() {
            scene.steer(way);
        } else {
            let mut wish = None;
            match button {
                Button::A => wish = scene.press_steered(false, false),
                Button::X if scene.is_on_cell() => wish = scene.press_steered(true, false),
                Button::Y if scene.is_on_cell() => wish = scene.press_steered(false, true),
                Button::LeftShoulder => scene.turn_section(-1),
                Button::RightShoulder => scene.turn_section(1),
                Button::Start => scene.resume(),
                Button::X if scene.strip_top().is_some() => scene.press_strip(),
                Button::B | Button::X | Button::Y => scene.step_back(),
                _ => return,
            }
            self.grant(wish);
        }
        // Нажатие досталось окну: до отпускания котик его не слышит.
        self.controller.mute(button);
    }

    /// Клавиши перемещения и колесо сейчас принадлежат камере.
    pub fn editing(&self) -> bool {
        self.scene
            .as_ref()
            .is_some_and(|s| s.editing() && !s.has_window())
    }

    /// При отпускании WASD камера должна остановиться и под окном, даже если
    /// у котика на ту же физическую кнопку назначено другое действие.
    pub fn editor_key(&mut self, vk: u8, down: bool) -> bool {
        self.feel(|app| app.heed_editor_key(vk, down))
    }

    fn heed_editor_key(&mut self, vk: u8, down: bool) -> bool {
        if !self
            .scene
            .as_ref()
            .is_some_and(|s| s.editing() && (!down || !s.has_window()))
        {
            return false;
        }
        if down && self.keys[Action::Control as usize] && vk == b'V' {
            self.play_with(self.home);
            self.scene.as_mut().unwrap().pick_last_sketch();
            return true;
        }
        if down && self.keys[Action::Control as usize] && vk == b'C' {
            self.play_with(self.home);
            self.copy_sketch();
            return true;
        }
        if down && self.keys[Action::Control as usize] && matches!(vk, b'Z' | b'Y') {
            self.play_with(self.home);
            let redo = vk == b'Y' || self.keys[Action::Shift as usize];
            self.scene.as_mut().unwrap().undo_editor(redo);
            return true;
        }
        if down
            && (vk == 0x1b || !self.keys[Action::Control as usize])
            && self.scene.as_mut().unwrap().area_key(vk)
        {
            self.play_with(self.home);
            return true;
        }
        if down && !self.keys[Action::Control as usize] {
            match vk {
                b'1'..=b'9' => {
                    self.play_with(self.home);
                    self.select(usize::from(vk - b'1'));
                }
                b'V' | b'F' | b'P' | b'Q' | b'B' | b'X' | b'H' | b'G' | b'R' | b'E' | 0xdb
                | 0xdd => {
                    self.play_with(self.home);
                    self.scene.as_mut().unwrap().panel_key(vk, self.cursor);
                }
                _ => return self.editor_motion(vk, down),
            }
            return true;
        }
        self.editor_motion(vk, down)
    }

    fn editor_motion(&mut self, vk: u8, down: bool) -> bool {
        let key = match vk {
            b'A' | 0x25 => Action::Left,
            b'D' | 0x27 => Action::Right,
            b'W' | 0x26 => Action::Up,
            b'S' => Action::Save,
            0x28 => Action::Down,
            b'C' => Action::Editor,
            0xbb | 0x6b => Action::ZoomIn,
            0xbd | 0x6d => Action::ZoomOut,
            _ => return false,
        };
        self.key(key, down);
        // Отпускание получает также окно с переназначенными кнопками.
        down
    }

    /// На точном колесе приходят и доли деления.
    pub fn wheel(&mut self, turns: f64) {
        self.feel(|app| app.heed_wheel(turns));
    }

    fn heed_wheel(&mut self, turns: f64) {
        if self.has_name_box() {
            return;
        }
        self.play_with(self.home);
        if let Some(scene) = &mut self.scene {
            let ctrl = self.keys[Action::Control as usize];
            if scene.editing() && !scene.has_window() {
                scene.editor_wheel(turns, self.cursor, ctrl);
            } else if scene.wheel_zoom(turns, ctrl) {
                // Колесо двигает камеру.
            } else if turns.abs() >= 1. {
                scene.scroll(-turns as i32);
            }
        }
    }

    /// Колесо мыши перебирает быстрый ряд.
    pub fn scroll(&mut self, steps: i32) {
        self.wheel(-f64::from(steps));
    }

    /// R внутри линзы: ответить Семёрке или вернуться к карте. Вне телескопа не перехватываем клавишу.
    pub fn answer_key(&mut self) -> bool {
        let Some(scene) = self
            .scene
            .as_mut()
            .filter(|scene| scene.lens_layer().is_some() && !scene.is_paused())
        else {
            return false;
        };
        scene.toggle_answers();
        true
    }

    /// Цифра на клавиатуре: ячейка быстрого ряда, считая с нуля.
    pub fn select(&mut self, slot: usize) {
        self.feel(|app| {
            if let Some(scene) = &mut app.scene {
                scene.select(slot);
            }
        });
    }

    /// При потере захвата или системной отмене жеста выбор кисти не подтверждаем.
    pub fn cancel_pointer(&mut self, id: i32) {
        if self.touches.get(&id) == Some(&Touch::Editor) {
            self.touches.remove(&id);
            self.feel(|app| {
                if let Some(scene) = &mut app.scene {
                    scene.cancel_editor_stroke();
                    scene.drop_fingers();
                }
            });
        } else {
            self.pointer(id, 0, 0, false);
        }
    }

    /// Палец на экране телефона. Ответ: нажал ли он сейчас кнопку. На неё телефон отвечает толчком.
    pub fn touch(&mut self, id: i32, x: i32, y: i32, down: bool) -> bool {
        let is_new = down && !self.touches.contains_key(&id);
        let on_button = is_new && self.feel(|app| app.on_button((x, y)));
        self.pointer(id, x, y, down);
        on_button
    }

    fn on_button(&mut self, at: (i32, i32)) -> bool {
        // Пульт, погасший из-за геймпада, возвращает само касание.
        self.take_mouse(at);
        if let Some(scene) = &mut self.scene {
            return scene.on_button(at);
        }
        // Вне мира второй палец ничего не нажимает.
        if !self.touches.is_empty() {
            return false;
        }
        if self.in_menu() {
            return self.menu_target(at).is_some();
        }
        let (left, top) = self.frame.stage();
        let (x, y) = (at.0 - left, at.1 - top);
        self.page.is_some() && (self.lights.button((x, y)).is_some() || self.on_workshop_key(x, y))
    }

    /// Мышь или палец `id` в точке кадра. `down` — ещё держат.
    pub fn pointer(&mut self, id: i32, x: i32, y: i32, down: bool) {
        self.feel(|app| app.heed_pointer(id, (x, y), down));
    }

    fn heed_pointer(&mut self, id: i32, at: (i32, i32), down: bool) {
        if down {
            self.take_mouse(at);
        }
        if !down {
            let touch = self.touches.remove(&id);
            if touch == Some(Touch::EnterWorld) {
                if self.can_enter_at(at) {
                    self.enter(None);
                }
                return;
            }
            if touch == Some(Touch::Stitch) {
                let _ = self.finish_stitch();
                return;
            }
            if let Some(Touch::Menu(target)) = touch {
                self.cursor = if self.home == Device::Touch {
                    (-1, -1)
                } else {
                    at
                };
                self.menu_release(target, at);
                return;
            }
            if let Some(scene) = &mut self.scene {
                let mut wish = None;
                match touch {
                    Some(Touch::Window) => wish = scene.release_window(),
                    Some(Touch::World) => scene.lift_finger(id),
                    Some(Touch::Editor) => scene.lift_editor(id, at),
                    _ => (),
                }
                scene.let_go();
                self.grant(wish);
            }
            return;
        }
        let touch = self.touches.get(&id).copied();
        if matches!(touch, Some(Touch::Blocked | Touch::Hold)) {
            return;
        }
        if touch.is_none()
            && self
                .reload
                .dismiss(self.frame.size.0 / 2, self.editing(), at)
        {
            self.touches.insert(id, Touch::Blocked);
            return;
        }
        if touch == Some(Touch::Editor) {
            if let Some(scene) = &mut self.scene {
                scene.drag_editor(id, at);
            }
            return;
        }
        if id == MIDDLE && !self.editing() {
            self.touches.insert(id, Touch::Blocked);
            if let Some(scene) = &mut self.scene {
                scene.reset_zoom();
            }
            return;
        }
        let in_view = self.frame.holds(at);
        let Some(scene) = &mut self.scene else {
            self.point_at_stage(id, at, touch);
            return;
        };
        if scene.is_naming() {
            if touch.is_none() && in_view && id >= 0 {
                self.touches.insert(id, Touch::Blocked);
                self.name_press(at);
            }
            return;
        }
        // Окно забирает все нажатия, миру они не достаются. Палец, который до него держал
        // кнопку, в окне ничего не нажмёт.
        if scene.has_window() {
            if scene.lens_layer().is_some()
                && self.home == Device::Touch
                && touch.is_none()
                && self.touches.values().any(|&touch| touch == Touch::Window)
            {
                self.touches.insert(id, Touch::Blocked);
                return;
            }
            if touch == Some(Touch::Window) {
                scene.slide_window(at);
            } else if in_view && touch != Some(Touch::World) {
                let quick = self.keys[Action::Shift as usize];
                let wish = scene.press_window(at, id == SECOND, quick);
                self.touches.insert(id, Touch::Window);
                self.grant(wish);
            }
            return;
        }
        match touch {
            Some(Touch::World) => scene.move_finger(id, at),
            // Мышь, которая начала с мира, ведёт прицел и над быстрым рядом.
            Some(_) => (),
            None if !in_view => {
                self.touches.insert(id, Touch::Blocked);
            }
            None if scene.editing() => {
                if let Some(action) = scene.album_button(at).filter(|_| id >= 0) {
                    // Два пальца на кнопке не должны подтвердить удаление.
                    let first = self.touches.is_empty();
                    self.touches.insert(id, Touch::Blocked);
                    if first {
                        self.album_action(action);
                    }
                } else if id >= 0 && scene.on_copy_button(at) {
                    self.touches.insert(id, Touch::Blocked);
                    self.copy_sketch();
                } else if let Some(action) = scene.press_editor(id, at) {
                    self.touches.insert(id, Touch::Blocked);
                    self.trigger(action);
                } else {
                    self.touches.insert(id, Touch::Editor);
                }
            }
            None if id != SECOND && scene.on_editor_button(at) => {
                self.touches.insert(id, Touch::Blocked);
                self.trigger(Action::Editor);
            }
            None if scene.press_recap(at, id >= 0) => {
                self.touches.insert(id, Touch::Blocked);
            }
            None if scene.on_gifts(at) => {
                self.touches.insert(id, Touch::Blocked);
                scene.choose(Action::Gift);
            }
            None if scene.on_workshop_clock(at) => {
                if id != SECOND {
                    scene.choose(Action::WorkshopClock);
                }
                self.touches.insert(id, Touch::Blocked);
            }
            None if id != SECOND
                && (scene.press_help(at)
                    || scene.press_voice(at)
                    || scene.press_card(at)
                    || scene.press_bell(at)) =>
            {
                self.touches.insert(id, Touch::Blocked);
            }
            None if scene.on_clock(at) => {
                let meter = self.meter.get_mut();
                meter.shown = !meter.shown;
                self.touches.insert(id, Touch::Blocked);
            }
            None if self.device == Device::Touch => {
                self.touches.insert(id, Touch::World);
                scene.put_finger(id, at);
            }
            None if scene.click(at, id == SECOND) => {
                // Ядро и починка ждут, пока кнопку держат, остальным хватит щелчка.
                let touch = if scene.is_holding() {
                    Touch::Hold
                } else {
                    Touch::Blocked
                };
                self.touches.insert(id, touch);
            }
            None => {
                self.touches.insert(id, Touch::Field);
                self.taps[usize::from(id == SECOND)] = TAP;
            }
        }
    }

    /// Палец или мышь на шлюзе и в атласе: они занимают середину широкого кадра.
    fn can_enter_at(&self, at: (i32, i32)) -> bool {
        let (left, top) = self.frame.stage();
        let (x, y, w, h) = atlas::PLAY;
        self.scene.is_none()
            && self.workshop.is_none()
            && !self.has_card()
            && !self.marks.open()
            && self
                .page
                .as_ref()
                .is_some_and(|p| !matches!(p, Page::New(_, Some(_))) && p.map().is_ok())
            && (x..x + w).contains(&(at.0 - left))
            && (y..y + h).contains(&(at.1 - top))
    }

    /// Спрашивает ли сейчас атлас о правилах нового мира: ярмарка в нём и одна ли жизнь у котика. Лупа тумана
    /// занимает место этих кнопок.
    fn offers_rules(&self) -> bool {
        self.workshop.is_none()
            && !self.marks.open()
            && matches!(self.page, Some(Page::New(_, None)))
    }

    fn point_at_stage(&mut self, id: i32, at: (i32, i32), touch: Option<Touch>) {
        let (left, top) = self.frame.stage();
        let (x, y) = (at.0 - left, at.1 - top);
        let in_view = STAGE.holds((x, y));
        if self.in_menu() {
            if touch == Some(Touch::Stitch) {
                self.drag_stitch(x, y);
            } else if touch.is_none() {
                if in_view && self.touches.is_empty() && self.start_stitch(x, y, id == SECOND) {
                    self.touches.insert(id, Touch::Stitch);
                    return;
                }
                let target = self
                    .menu_target(at)
                    .filter(|_| id >= 0 && in_view && self.touches.is_empty());
                self.touches
                    .insert(id, target.map_or(Touch::Blocked, Touch::Menu));
            }
            return;
        }
        if touch == Some(Touch::EnterWorld) {
            return;
        }
        if self.page.is_some() {
            if touch.is_none() && id >= 0 && in_view && self.touches.is_empty() {
                self.lights.press((x, y));
            }
            if touch.is_none() && id >= 0 && self.can_enter_at(at) {
                self.touches.insert(id, Touch::EnterWorld);
                return;
            }
            // Второй палец не должен подтверждать «Заново», пока первый ещё на экране.
            let fresh = touch.is_none()
                && id != SECOND
                && self.touches.is_empty()
                && !self.removing_in_atlas().is_some_and(|button| {
                    self.keys[Action::Take as usize] || self.controller.holds(button)
                });
            if self.tap_door(x, y, fresh)
                || self.tap_parcel(x, y, fresh)
                || self.tap_copies(x, y, fresh)
            {
                self.touches.insert(id, Touch::Blocked);
                return;
            }
            if fresh && (self.offers_rules() || self.offers_favorite()) && atlas::on_choice(x, y) {
                self.touches.insert(id, Touch::Blocked);
                self.trigger(Action::Journal);
                return;
            }
            if fresh && self.offers_rules() && atlas::on_life(x, y) {
                self.touches.insert(id, Touch::Blocked);
                self.trigger(Action::Skills);
                return;
            }
            if !self.marks.open() && self.tap_workshop(x, y, fresh) {
                self.touches.insert(id, Touch::Blocked);
                return;
            }
            if let Some(action) = self.marks.button(x, y).filter(|_| fresh) {
                self.touches.insert(id, Touch::Blocked);
                self.choose_marks(action);
                return;
            }
            if self.marks.open() {
                self.touches.insert(id, Touch::Blocked);
                return;
            }
        }
        if touch == Some(Touch::Explore) {
            if let (Some(Page::New(map, Some(view))), Some(row)) =
                (&mut self.page, atlas::row_at(y).filter(|_| in_view))
            {
                view.drag(&map.land, x, row);
            }
            return;
        }
        if id == SECOND {
            // Правая кнопка здесь ничего не значит и ждёт, пока её отпустят.
            self.touches.insert(id, Touch::Blocked);
            return;
        }
        let button = BUTTONS
            .iter()
            .filter(|(action, _, _)| match action {
                Action::Left | Action::Right | Action::Place | Action::Jump => true,
                Action::File => self.page.is_some(),
                _ => self.page.is_none(),
            })
            .find(|&&(_, bx, by)| {
                in_view
                    && if self.page.is_some() {
                        atlas::on_key(x, y, bx, by)
                    } else {
                        (x - bx).pow(2) + (y - by).pow(2) <= 26 * 26
                    }
            })
            .map_or(Touch::Field, |b| Touch::Button(b.0));
        let previous = self.touches.insert(id, button);
        if let Touch::Button(action) = button {
            if previous != Some(button) && (action != Action::Atlas || previous.is_none()) {
                self.trigger(action);
            }
        } else if let Some(page) = self.page.as_mut().filter(|_| in_view) {
            if page.fog_button(x, y) && previous.is_none() {
                self.touches.insert(id, Touch::Blocked);
                self.trigger(Action::Use);
            } else if let Some(row) = atlas::row_at(y) {
                if let Page::New(map, Some(view)) = page {
                    if previous.is_some() || self.touches.values().any(|t| *t == Touch::Explore) {
                        self.touches.insert(id, Touch::Blocked);
                    } else {
                        self.touches.insert(id, Touch::Explore);
                        self.refusal = None;
                        view.visit(&map.land, (x, row));
                    }
                } else {
                    self.enter(Some((x, row)));
                }
            }
        } else if self.page.is_none() && in_view && previous.is_none() {
            // Перемещение пальца не копает цепочку клеток.
            let (cx, cy) = (x / CELL, y / CELL);
            if self.world.tile(cx, cy) == DIRT {
                self.world.dig(cx, cy);
            } else {
                self.world.place(cx, cy);
            }
        }
    }

    /// Что мышь сейчас держит на мире.
    fn press(&self) -> Press {
        let field = |first: bool| {
            let mut touches = self.touches.iter();
            touches.any(|(&id, &touch)| touch == Touch::Field && (id != SECOND) == first)
        };
        Press {
            at: self.cursor,
            main: field(true) || self.taps[0] > 0,
            second: field(false) || self.taps[1] > 0,
            hold: self.touches.values().any(|&touch| touch == Touch::Hold),
            lean: self.controller.left(),
            gaze: self.controller.right(),
        }
    }

    pub fn advance(&mut self, elapsed_ms: u32) {
        self.feel(|app| app.live(elapsed_ms));
        // Ошибка игру не закрывает: поднимаем мир и играем дальше.
        if self.torn.take() {
            self.stand_up();
        }
    }

    fn live(&mut self, elapsed_ms: u32) {
        self.narrator.step(f64::from(elapsed_ms.min(250)) / 1000.);
        let speaks = self.narrator.speaks();
        if std::mem::replace(&mut self.is_ducked, speaks) != speaks {
            self.voice.set_level(self.loudness());
        }
        if self.in_menu() {
            self.lights.put_out();
            return self.advance_menu(elapsed_ms);
        }
        if let Some(menu) = self.menu.as_mut().filter(|_| self.scene.is_some()) {
            menu.rest();
        }
        if self.page.is_some() && self.scene.is_none() {
            self.mind_hearth(elapsed_ms);
            if self.door.is_some() {
                self.server.look(elapsed_ms);
            }
            let is_held = !self.touches.is_empty();
            return self.lights.step(elapsed_ms, is_held);
        }
        self.lights.put_out();
        // Хозяин уже вышел. Не продолжаем партию и не пишем гостевой
        // кошелёк каждый кадр, пока игрок выбирает ответ.
        if self
            .scene
            .as_ref()
            .is_some_and(|s| s.farewell().is_some() && s.waiting_for_purse())
        {
            return;
        }
        let frame_ms = elapsed_ms.min(250);
        self.remainder += frame_ms * 60;
        self.hear_clerk();
        if let Some(mut scene) = self.scene.take() {
            let start = Instant::now();
            let seen = scene.discovery.seen;
            // Споткнулись на шаге — сцена всё равно вернётся на место: из неё мир и поднимут.
            let steps = catch_unwind(AssertUnwindSafe(|| self.play(&mut scene, frame_ms)));
            let colors = scene.discovery.seen;
            let (learnt, end) = (scene.learnt.take(), scene.farewell());
            self.scene = Some(scene);
            if let Err(error) = steps {
                resume_unwind(error);
            }
            // Навык по сети выучен не в тот миг, когда нажали кнопку.
            self.grant(learnt);
            if end.is_some() {
                return self.leave();
            }
            if colors != seen {
                self.pending_colors = Some(colors);
                self.keep_colors();
            }
            self.keep_flight();
            self.end_life();
            // За новые звёзды платят один раз. Пока профиль не принял итог,
            // при перезапуске та же глава может завершиться повторно.
            // А где пишут мир, там сперва пишут и кошелёк.
            if !self.pending_pass && !self.due.is_any() {
                self.keep_purse();
            }
            self.keep_albums();
            self.keep_cards();
            self.keep_shifts();
            self.keep_zoom();
            self.keep_seen();
            self.keep_letters();
            let scene = self.scene.as_mut().unwrap();
            if scene.goes_home() {
                return self.step_home();
            }
            if let Some(to) = scene.departure() {
                self.depart(&to);
            } else if let Some(landing) = scene.take_landing() {
                let (world, visit, came) = *landing;
                return self.land(world, visit, came);
            } else if let Some(there) = scene.take_arrival() {
                let (world, visit) = *there;
                return self.go_visiting(world, visit);
            } else if scene.flies_home() {
                return self.fly_home();
            } else if scene.looks_for_worlds() && self.profile.knows_rules {
                let worlds = self.visits.advance(elapsed_ms, &self.worlds);
                worlds
                    .into_iter()
                    .for_each(|worlds| scene.meet_worlds(worlds));
            }
            self.keep_world();
            self.keep_jots();
            self.meter.get_mut().stepped(elapsed_ms, start.elapsed());
            return;
        }
        let direction =
            i32::from(self.pressed(Action::Right)) - i32::from(self.pressed(Action::Left));
        while self.remainder >= 1000 {
            self.remainder -= 1000;
            self.world.step(direction, std::mem::take(&mut self.jump));
            self.struck.fill(false);
        }
    }

    /// Кадр открытого мира: шаги и всё, что после них видно и слышно.
    fn play(&mut self, scene: &mut Scene, frame_ms: u32) {
        let busy = scene.has_window();
        scene.tell_time(worlds::unix_now());
        if self.holidays {
            scene.tell_date(self.today());
        }
        // Зажатая клавиша — тоже игра.
        let is_held = self.keys.contains(&true) || !self.touches.is_empty();
        self.quiet = if is_held {
            0
        } else {
            self.quiet.saturating_add(frame_ms)
        };
        scene.tell_idle(self.quiet >= IDLE);
        self.due.editor |= self.play_steps(scene, frame_ms);
        self.finish_show(scene);
        self.thank_helper(scene);
        self.hear_own_name(scene);
        self.follow_greetings(scene);
        if busy || scene.has_window() {
            self.reload.cancel();
        }
        if scene.has_window() && !busy {
            // Кнопку мыши держали ещё в мире: окну она не щелчок.
            for touch in self.touches.values_mut() {
                if *touch == Touch::Field {
                    *touch = Touch::Blocked;
                }
            }
        }
        self.voice.listen(scene.middle(), scene.breadth());
        let hums = if scene.is_still() {
            Vec::new()
        } else {
            scene.world().ear.hums()
        };
        self.voice.hum(hums);
        if self.profile.vibration {
            self.buzz.feel(&scene.cues, scene.middle());
        }
        let is_musical = self.profile.music && self.profile.sound > 0;
        for order in scene.step_music(f64::from(frame_ms) / 1000., is_musical) {
            match order {
                Order::Sing(notes) => self.voice.sing(notes),
                Order::Yield(seconds) => self.voice.yield_for(seconds),
            }
        }
        scene.cues.drain(..).for_each(|cue| self.voice.play(cue));
        scene.step_sending(f64::from(frame_ms) / 1000.);
        self.narrator.cover(scene.has_window());
        let lines = scene.take_aloud().into_iter();
        lines.for_each(|line| self.narrator.tell(line));
        scene.hold_paper(self.narrator.reads_letter());
        let day = scene.history_day();
        if scene.dawned() && !scene.is_visiting() {
            self.due.dawn = true;
            self.due.day = day;
        }
    }

    /// Прожить шаги, которые набежали за этот кадр. Ответ — пора ли записать мастерскую.
    fn play_steps(&mut self, scene: &mut Scene, frame_ms: u32) -> bool {
        let mut autosave = false;
        while self.remainder >= 1000 {
            self.remainder -= 1000;
            autosave |= scene.tick_editor_save();
            let mut press = self.press();
            if scene.is_steered() {
                press.at = scene.pointed_at(); // Рамка ведёт окно вместо мыши.
            }
            scene.step_game(
                |action| self.pressed(action),
                press,
                |bit| worlds::grant_thread(&self.worlds, self.saves.as_deref(), bit),
            );
            self.keep_diary(scene);
            self.profile.light_threads |= scene.sewn.light;
            if let Some(best) = scene.take_jump_record() {
                // Рекорд батута свой у каждого устройства, как в Godot.
                self.jot("play", "trampoline_best", Variant::Int(best.into()), "");
                self.profile.jump_best = best;
            }
            if let Some(grove) = scene.grove_news.take() {
                // Своя роща видна и из миров на сервере. Не записалась — запишем, когда имена сменятся.
                self.jot("story", "grove", grove.clone(), "");
                self.profile.grove = mur_glitch_core::echo::song::Song::read(Some(&grove), false);
                self.profile.grove_home = grove.flag("home", false);
            }
            self.taps = self.taps.map(|left| left.saturating_sub(1));
            self.struck.fill(false);
            self.controller.step();
        }
        if frame_ms != 0 && !scene.is_still() {
            scene.step_effects(f64::from(frame_ms) / 1000.);
        }
        scene.settle();
        autosave
    }

    /// Ширина и высота холста под следующий кадр. Издалека мир мельче точек кадра, и холст становится вдвое
    /// подробнее, а касания и щелчки всё равно считаются в точках кадра.
    pub fn canvas(&self) -> (usize, usize) {
        let (wide, tall) = self.frame.size;
        let grain = self.grain();
        ((wide * grain) as usize, (tall * grain) as usize)
    }

    fn grain(&self) -> i32 {
        let scene = self.scene.as_ref().filter(|_| !self.in_menu());
        scene.map_or(1, |scene| scene.grain())
    }

    fn paint(&self, pixels: &mut [u32]) {
        let grain = self.grain();
        let (wide, tall) = self.frame.size;
        let mut canvas = Canvas::new(pixels, (wide * grain, tall * grain));
        canvas.lang = tr::Lang::from_code(&self.profile.language);
        if self.in_menu() {
            self.draw_menu(&mut canvas);
            return;
        }
        if let Some(scene) = &self.scene {
            let start = Instant::now();
            scene.draw_land(&mut canvas);
            let front = |canvas: &mut Canvas<'_>| {
                scene.draw_front(canvas);
                if !scene.has_window() {
                    self.reload.draw(canvas, wide / 2, scene.editing(), start);
                }
                let meter = self.meter.borrow();
                if meter.shown {
                    meter.draw(canvas);
                }
            };
            if grain == 1 {
                front(&mut canvas);
            } else {
                canvas.draw_coarse(&mut self.front.borrow_mut(), front);
            }
            // Издалека время тратится и на то, чтобы положить плашки на холст покрупнее.
            self.meter.borrow_mut().drawn(start.elapsed(), grain > 1);
            return;
        }
        if self.frame.size != STAGE.size {
            let (wide, tall) = self.frame.size;
            canvas.rect(0, 0, wide, tall, MARGIN);
        }
        let mut stage = canvas.part(self.frame.stage(), STAGE.size);
        if let Some(page) = &self.page {
            self.lights.forget();
            atlas::draw(
                &mut stage,
                page,
                self.own.len(),
                self.refusal,
                self.home == Device::Touch,
                self.hides_mouse(),
                self.atlas_pointer(),
            );
            if self.offers_rules() {
                let rules = atlas::Rules {
                    fair: self.fair,
                    one_life: self.one_life,
                    best: self.profile.one_life_best,
                };
                rules.draw(&mut stage, self.hides_mouse(), self.atlas_pointer());
            } else if self.offers_favorite() {
                self.draw_favorite(&mut stage);
            }
            if !self.draw_door(&mut stage)
                && !self.draw_copies(&mut stage)
                && !self.draw_parcel(&mut stage)
            {
                self.draw_marks(&mut stage);
                self.draw_workshop(&mut stage);
            }
            return self.lights.draw(&mut stage);
        }
        let message = self
            .notice
            .filter(|&(_, end)| self.world.tick < end)
            .map(|(s, _)| s);
        render::draw(&mut stage, &self.world, |a| self.pressed(a), message);
    }

    pub fn summary(&self) -> String {
        if self.in_menu() {
            return self.menu_summary();
        }
        if let Some(scene) = &self.scene {
            return scene.summary();
        }
        if let Some(page) = &self.page {
            return page.summary();
        }
        let w = &self.world;
        format!(
            "seed={SEED} tick={} x={} y={} blocks={} gate={} water={}",
            w.tick,
            w.x,
            w.y,
            w.blocks,
            u8::from(w.tile(11, 11) != 0),
            w.water(10, 13)
        )
    }
}
