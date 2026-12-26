//! Общий цикл настольного и мобильного клиентов эпизода ADR-037.

#[cfg(target_os = "android")]
mod android;
mod atlas;
pub mod audio;
mod meter;
mod render;
mod scene;
mod text;
mod worlds;

use atlas::Page;
use audio::{Speaker, Voice};
use meter::Meter;
use mur_glitch_core::brew::Book;
use mur_glitch_core::cat::Look;
use mur_glitch_core::episode::{World, CELL, DIRT, SEED};
use mur_glitch_core::godot::ConfigFile;
use mur_glitch_core::profile::Profile;
use mur_glitch_core::terrain::Biome;
use mur_glitch_core::world::GameWorld;
use scene::{on_clock, Gallery, Press, Scene};
use std::cell::RefCell;
use std::collections::BTreeMap;
use std::fs;
use std::io::{self, Write};
use std::path::{Path, PathBuf};
use std::rc::Rc;
use std::time::{Instant, SystemTime, UNIX_EPOCH};

pub const WIDTH: usize = 640;
pub const HEIGHT: usize = 360;
const PHONE: bool = cfg!(target_os = "android");
const SEEDS: [i64; 3] = [SEED as i64, 4242, 12345];
/// Короткий щелчок держит кнопку столько шагов, иначе он потерялся бы между кадрами.
const TAP: u8 = 3;
/// Правая кнопка мыши среди касаний. У пальцев и левой кнопки номера от нуля.
pub const SECOND: i32 = -1;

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
    /// Клавиша E. В мире открывает двери, в эпизоде копает.
    Use,
    /// Клавиша X: забрать постройку.
    Take,
    /// Открыть рюкзак или закрыть его.
    Bag,
    /// Клавиша Esc: закрыть окно.
    Close,
    /// Импульс оглушает теней вокруг. На компьютере это клавиша Q в мире.
    Pulse,
    /// Кнопка в атласе телефона: принять файл мира.
    File,
    Enter,
}

const ACTIONS: usize = Action::Enter as usize + 1;

pub const BUTTONS: [(Action, i32, i32); 11] = [
    (Action::Left, 38, 325),
    (Action::Right, 98, 325),
    (Action::Jump, 602, 325),
    (Action::Dig, 482, 325),
    (Action::Place, 542, 325),
    (Action::Save, 605, 29),
    (Action::Atlas, 545, 29),
    // В мире на месте записи — рюкзак.
    (Action::Bag, 605, 29),
    (Action::Pulse, 602, 265),
    (Action::File, 606, 240),
    // Видна, когда котику есть куда спуститься.
    (Action::Down, 542, 265),
];

#[derive(Clone, Copy, PartialEq, Eq)]
enum Touch {
    Button(Action),
    /// Палец на мире или на карте.
    Field,
    /// Один палец ведёт точку обзора в пробе тумана.
    Explore,
    /// Палец в окне рюкзака.
    Window,
    /// Палец на Радужном ядре: пока он там, клавиша E зажата.
    Hold,
    /// Палец съехал с кнопки. Мира он не трогает, но может найти другую кнопку.
    Stray,
    // После перехода между экранами ждём отпускания этого пальца.
    Blocked,
}

pub struct App {
    world: World,
    /// Открытая страница атласа.
    page: Option<Page>,
    /// Где лежат миры этой версии и где Godot держит данные игры.
    worlds: PathBuf,
    saves: Option<PathBuf>,
    /// Миры игрока из обеих папок, новые первыми.
    own: Vec<PathBuf>,
    profile: Profile,
    voice: Voice,
    /// Рецепты, которые открыли, пока программа запущена: в чужой профиль их не пишем.
    book: Book,
    /// Сколько рыбок в кошельке, который лежит на диске.
    fish: Option<i64>,
    /// Мир, открытый с карты атласа.
    scene: Option<Box<Scene>>,
    /// Файл, в который он пишется.
    file: PathBuf,
    /// Мир не записался, а игрок хотел уйти. Второй раз не держим.
    leaving: bool,
    /// Игрок просит выбрать файл мира.
    asking: bool,
    /// Почему не открылся файл, который он выбрал.
    refusal: Option<&'static str>,
    /// Рисуется один раз, при первом входе в мир.
    gallery: Option<Rc<Gallery>>,
    slot: PathBuf,
    keys: [bool; ACTIONS],
    touches: BTreeMap<i32, Touch>,
    /// Где последний раз видели мышь или палец.
    mouse: (i32, i32),
    /// Сколько ещё шагов держать щелчок левой и правой кнопкой.
    taps: [u8; 2],
    jump: bool,
    remainder: u32,
    notice: Option<(&'static str, u64)>,
    meter: RefCell<Meter>,
}

impl App {
    pub fn open(dir: &Path) -> io::Result<Self> {
        fs::create_dir_all(dir)?;
        let slot = dir.join("episode.sav");
        let world = match fs::read(&slot) {
            Ok(data) => World::decode(&data).ok_or_else(|| {
                io::Error::new(
                    io::ErrorKind::InvalidData,
                    "Файл эпизода повреждён или имеет другую версию",
                )
            })?,
            Err(e) if e.kind() == io::ErrorKind::NotFound => World::start(),
            Err(e) => return Err(e),
        };
        Ok(Self {
            world,
            page: None,
            worlds: dir.join("worlds"),
            saves: None,
            own: Vec::new(),
            profile: Profile::read(&ConfigFile::default()),
            voice: Voice::default(),
            book: Book::default(),
            fish: None,
            scene: None,
            file: PathBuf::new(),
            leaving: false,
            asking: false,
            refusal: None,
            gallery: None,
            slot,
            keys: [false; ACTIONS],
            touches: BTreeMap::new(),
            mouse: (0, 0),
            taps: [0; 2],
            jump: false,
            remainder: 0,
            notice: None,
            meter: RefCell::default(),
        })
    }

    /// Показывать в атласе миры из версии на Godot. `folder` — её `app_userdata`.
    pub fn with_saves(self, folder: PathBuf) -> Self {
        Self {
            saves: Some(folder),
            ..self
        }
    }

    /// Динамики для этой игры. Без них она молчит.
    pub fn speaker(&mut self) -> Speaker {
        self.voice.speaker()
    }

    pub fn world(&self) -> &World {
        &self.world
    }

    fn save(&self) -> io::Result<()> {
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
        self.keys.fill(false);
        self.touches.clear();
        self.taps = [0; 2];
        self.jump = false;
        self.remainder = 0;
        let world = self.store();
        self.save().and(world)
    }

    /// Записать открытый мир. Край, где только погуляли, в список миров не просится. Окно перед
    /// записью закрывается, как в игре: стопка из лапы возвращается в рюкзак. А погибший котик
    /// просыпается сразу: в игре такой мир не записался бы вовсе.
    fn store(&mut self) -> io::Result<()> {
        match &mut self.scene {
            Some(scene) if scene.touched || self.file.exists() => {
                scene.close_window();
                scene.wake_home();
                let purse = &scene.world().purse;
                worlds::write_purse(&self.worlds, &self.profile, purse)
                    .and(worlds::write(&self.file, scene.world()))
            }
            _ => Ok(()),
        }
    }

    /// Рыбки пришли или ушли. Кошелёк общий на все миры и пишется сразу, а не вместе с миром.
    fn keep_purse(&mut self) {
        let Some(scene) = &mut self.scene else { return };
        let purse = &scene.world().purse;
        if purse.fish == self.fish {
            return;
        }
        self.fish = purse.fish;
        if worlds::write_purse(&self.worlds, &self.profile, purse).is_err() {
            scene.say("Кошелёк не записался");
        }
    }

    fn pressed(&self, action: Action) -> bool {
        self.keys[action as usize] || self.touches.values().any(|a| *a == Touch::Button(action))
    }

    /// Новый экран ждёт, пока отпустят всё, что держали на прежнем.
    fn change_screen(&mut self) {
        self.keys.fill(false);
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
        let player = worlds::player(&self.profile);
        let (mut world, cell, from) = match &self.page {
            Some(Page::New(map, _)) => {
                let mut world = GameWorld::new(map.seed, map.biome, player);
                world.give_kit();
                (world, cell, None)
            }
            Some(Page::Own(own)) => {
                let path = &self.own[own.number];
                let Ok(world) = worlds::open(path, player) else {
                    return;
                };
                (world, None, Some(path.as_path()))
            }
            None => return,
        };
        self.file = worlds::target(&self.worlds, from, &world);
        self.leaving = false;
        world.sower = worlds::sower(&self.profile);
        world.book = Book(self.profile.book.0 | self.book.0);
        self.voice.set_level(self.profile.sound);
        world.tires = self.profile.fatigue;
        let now = SystemTime::now().duration_since(UNIX_EPOCH);
        let run = now.map_or(0, |now| now.as_micros() as i64);
        world.take_purse(worlds::purse(&self.worlds, &self.profile), run);
        self.fish = world.purse.fish;
        let gallery = self.gallery.get_or_insert_with(|| Rc::new(Gallery::new()));
        let look = Look(self.profile.look);
        self.scene = Some(Box::new(Scene::new(gallery.clone(), world, look, cell)));
        self.change_screen();
    }

    /// Записать мир и вернуться к карте. Если мир остался в файле, это уже его карта.
    fn leave(&mut self) {
        let failed = self.store().is_err();
        if let Some(scene) = self.scene.as_mut().filter(|_| failed && !self.leaving) {
            scene.say("Мир не записался. Нажми ещё раз, чтобы уйти");
            self.leaving = true;
            return;
        }
        if let Some(scene) = self.scene.take() {
            self.book = scene.world().book;
            self.voice.hum(Vec::new());
        }
        self.change_screen();
        if self.file.exists() {
            self.find_worlds();
            let number = self.own.iter().position(|path| *path == self.file);
            self.page = number
                .map(|number| self.own_page(number))
                .or(self.page.take());
        }
    }

    fn toggle_atlas(&mut self) {
        self.change_screen();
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

    /// Принять файл мира — от друга или из версии на Godot — и показать его в атласе.
    pub fn receive(&mut self, file: &[u8], name: &str) {
        if self.scene.is_some() {
            self.leave();
        }
        if self.scene.is_some() {
            return; // Открытый мир не записался, бросать его нельзя.
        }
        self.change_screen();
        self.find_worlds();
        let player = worlds::player(&self.profile);
        let received = worlds::receive(&self.worlds, file, name, player);
        self.refusal = received.as_ref().err().copied();
        if let Ok(path) = received {
            self.find_worlds();
            let number = self.own.iter().position(|own| *own == path);
            self.page = number.map(|number| self.own_page(number));
        }
        if self.page.is_none() {
            self.page = Some(self.first_page());
        }
    }

    fn find_worlds(&mut self) {
        self.own = worlds::list(&self.worlds, self.saves.as_deref());
        if let Some(folder) = &self.saves {
            self.profile = worlds::profile(folder);
        }
    }

    /// Атлас открывается на последнем мире игрока, а когда их нет — на первом крае.
    fn first_page(&self) -> Page {
        if self.own.is_empty() {
            Page::new(SEEDS[0], Biome::Meadow)
        } else {
            self.own_page(0)
        }
    }

    fn own_page(&self, number: usize) -> Page {
        Page::own(&self.own, number, worlds::player(&self.profile))
    }

    /// Стрелки листают края этого сида или миры игрока, «Сид» — сиды, а за последним свои миры.
    fn turn_page(&self, action: Action) -> Option<Page> {
        let step = match action {
            Action::Left => -1,
            Action::Right => 1,
            Action::Place => 0,
            _ => return None,
        };
        let turn = |at: usize, count: usize| (at as i32 + step).rem_euclid(count as i32) as usize;
        Some(match (self.page.as_ref()?, step) {
            (Page::Own(_), 0) => Page::new(SEEDS[0], Biome::Meadow),
            (Page::Own(own), _) => self.own_page(turn(own.number, self.own.len())),
            (Page::New(map, _), 0) => {
                let next = SEEDS.iter().skip_while(|&&seed| seed != map.seed).nth(1);
                match next {
                    Some(&seed) => Page::new(seed, map.biome),
                    None if self.own.is_empty() => Page::new(SEEDS[0], map.biome),
                    None => self.own_page(0),
                }
            }
            (Page::New(map, _), _) => {
                let all = Biome::ALL;
                Page::new(map.seed, all[turn(map.biome as usize, all.len())])
            }
        })
    }

    fn trigger(&mut self, action: Action) {
        if let Some(scene) = &mut self.scene {
            if action == Action::Atlas {
                self.leave();
            } else {
                scene.choose(action);
            }
            return;
        }
        if self.page.is_some() {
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
                Action::Atlas | Action::Jump => self.toggle_atlas(),
                Action::Enter => self.enter(None),
                Action::File => self.asking = true,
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
            | Action::Take
            | Action::Bag
            | Action::Close
            | Action::Pulse
            | Action::File
            | Action::Enter => (),
        }
    }

    pub fn key(&mut self, action: Action, down: bool) {
        // В мире ставит правая кнопка мыши, а клавиша Q даёт импульс. В окне она бросает вещь.
        let world = self.scene.as_ref().is_some_and(|scene| !scene.has_window());
        let pulse = self.keys[Action::Pulse as usize] || down && world;
        let action = match action {
            Action::Place if pulse => Action::Pulse,
            action => action,
        };
        let held = &mut self.keys[action as usize];
        if std::mem::replace(held, down) != down && down {
            self.trigger(action);
        }
    }

    /// Мышь прошла над кадром. Нажатий здесь нет.
    pub fn hover(&mut self, x: i32, y: i32) {
        self.mouse = (x, y);
    }

    /// Колесо мыши перебирает быстрый ряд.
    pub fn scroll(&mut self, steps: i32) {
        if let Some(scene) = &mut self.scene {
            scene.scroll(steps);
        }
    }

    /// Цифра на клавиатуре: ячейка быстрого ряда, считая с нуля.
    pub fn select(&mut self, slot: usize) {
        if let Some(scene) = &mut self.scene {
            scene.select(slot);
        }
    }

    pub fn pointer(&mut self, id: i32, x: i32, y: i32, down: bool) {
        if !down {
            let touch = self.touches.remove(&id);
            if let Some(scene) = self.scene.as_mut().filter(|_| touch == Some(Touch::Window)) {
                scene.release_window();
            }
            return;
        }
        let touch = self.touches.get(&id).copied();
        if matches!(touch, Some(Touch::Blocked | Touch::Hold)) {
            return;
        }
        let in_view = (0..WIDTH as i32).contains(&x) && (0..HEIGHT as i32).contains(&y);
        // Окно забирает все нажатия, миру они не достаются.
        if let Some(scene) = self.scene.as_mut().filter(|scene| scene.has_window()) {
            self.mouse = (x, y);
            if touch.is_some() {
                scene.slide_window((x, y));
            } else if in_view {
                let quick = self.keys[Action::Sprint as usize];
                scene.press_window((x, y), id == SECOND, quick);
            }
            self.touches.insert(id, Touch::Window);
            return;
        }
        match touch {
            Some(Touch::Explore) => {
                if let (Some(Page::New(map, Some(view))), Some(row)) =
                    (&mut self.page, atlas::row_at(y).filter(|_| in_view))
                {
                    view.drag(map, x, row);
                }
                return;
            }
            // Окно закрыли этим же пальцем.
            Some(Touch::Window) => return,
            // Палец, который начал с мира, ведёт прицел и над кнопками.
            Some(Touch::Field) if self.scene.is_some() => {
                self.mouse = (x, y);
                return;
            }
            _ => (),
        }
        if id == SECOND {
            // Вне мира правая кнопка ничего не значит и ждёт, пока её отпустят.
            let scene = self.scene.as_mut().filter(|_| in_view);
            if scene.is_some_and(|scene| !scene.touch((x, y), true)) {
                self.touches.insert(id, Touch::Field);
                self.mouse = (x, y);
                self.taps[1] = TAP;
            } else {
                self.touches.insert(id, self.used());
            }
            return;
        }
        let button = BUTTONS
            .iter()
            .filter(|(action, _, _)| match action {
                Action::Left | Action::Right | Action::Place | Action::Jump => true,
                Action::Dig | Action::Atlas => self.page.is_none() || self.scene.is_some(),
                Action::Bag | Action::Pulse => self.scene.is_some(),
                Action::Down => self
                    .scene
                    .as_ref()
                    .is_some_and(|scene| scene.has_way_down()),
                Action::File => PHONE && self.page.is_some() && self.scene.is_none(),
                _ => self.page.is_none(),
            })
            .find(|(_, bx, by)| in_view && (x - bx).pow(2) + (y - by).pow(2) <= 26 * 26)
            .map_or(Touch::Field, |b| Touch::Button(b.0));
        let previous = self.touches.insert(id, button);
        if let Touch::Button(action) = button {
            if previous != Some(button) && (action != Action::Atlas || previous.is_none()) {
                self.trigger(action);
            }
        } else if let Some(scene) = &mut self.scene {
            if previous.is_some() {
                self.touches.insert(id, Touch::Stray);
            } else if on_clock((x, y)) {
                let meter = self.meter.get_mut();
                meter.shown = !meter.shown;
                self.touches.insert(id, Touch::Blocked);
            } else if scene.touch((x, y), false) || !in_view {
                self.touches.insert(id, self.used());
            } else {
                self.mouse = (x, y);
                self.taps[0] = TAP;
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
                        view.visit(map, (x, row));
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

    /// Нажатие досталось вещи. Ядро ждёт, пока его держат, остальным хватит касания.
    fn used(&self) -> Touch {
        match &self.scene {
            Some(scene) if scene.is_holding() => Touch::Hold,
            _ => Touch::Blocked,
        }
    }

    /// Что сейчас держат на мире.
    fn press(&self) -> Press {
        let field = |first: bool| {
            let mut touches = self.touches.iter();
            touches.any(|(&id, &touch)| touch == Touch::Field && (id != SECOND) == first)
        };
        Press {
            at: self.mouse,
            main: field(true) || self.taps[0] > 0,
            second: field(false) || self.taps[1] > 0,
            hold: self.touches.values().any(|&touch| touch == Touch::Hold),
        }
    }

    pub fn advance(&mut self, elapsed_ms: u32) {
        if self.page.is_some() && self.scene.is_none() {
            return;
        }
        self.remainder += elapsed_ms.min(250) * 60;
        if let Some(mut scene) = self.scene.take() {
            let start = Instant::now();
            while self.remainder >= 1000 {
                self.remainder -= 1000;
                scene.step(|action| self.pressed(action), self.press());
                self.taps = self.taps.map(|left| left.saturating_sub(1));
            }
            scene.settle();
            self.voice.listen(scene.middle(), WIDTH as f64);
            self.voice.hum(scene.world().ear.hums());
            scene.cues.drain(..).for_each(|cue| self.voice.play(cue));
            let dawned = scene.dawned();
            self.scene = Some(scene);
            self.keep_purse();
            if dawned && self.store().is_err() {
                self.scene.as_mut().unwrap().say("Мир не записался");
            }
            self.meter.get_mut().stepped(elapsed_ms, start.elapsed());
            return;
        }
        let direction =
            i32::from(self.pressed(Action::Right)) - i32::from(self.pressed(Action::Left));
        while self.remainder >= 1000 {
            self.remainder -= 1000;
            self.world.step(direction, std::mem::take(&mut self.jump));
        }
    }

    pub fn render(&self, pixels: &mut [u32]) {
        if let Some(scene) = &self.scene {
            let start = Instant::now();
            scene.draw(pixels, |action| self.pressed(action));
            let mut meter = self.meter.borrow_mut();
            meter.drawn(start.elapsed());
            if meter.shown {
                meter.draw(&mut render::Canvas(pixels));
            }
            return;
        }
        if let Some(page) = &self.page {
            atlas::draw(pixels, page, self.own.len(), self.refusal);
            return;
        }
        let message = self
            .notice
            .filter(|&(_, end)| self.world.tick < end)
            .map(|(s, _)| s);
        render::draw(pixels, &self.world, |a| self.pressed(a), message);
    }

    pub fn summary(&self) -> String {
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
