//! Мир на экране: игрок водит котика, копает и строит, остальное живёт само. Как он выглядит —
//! в `paint.rs`, что нарисовано поверх — в `hud.rs`, окно рюкзака — в `bag.rs`, куда мир
//! пишется — в `worlds.rs`.
mod bag;
mod cable;
mod climb;
mod folk;
mod hud;
mod light;
mod minimap;
mod ninja;
mod paint;
mod rainbow;
mod rest;
mod ski;
mod storage;
mod street;
#[cfg(test)]
mod tests;
mod words;

use crate::{atlas, text, Action, HEIGHT, PHONE, TAP, WIDTH};
use bag::Window;
use climb::Climb;
pub(crate) use hud::on_clock;
use mur_glitch_core::{
    art::SIZE,
    body::{cell_of, center, Space},
    canvas::{Canvas, Rect},
    cat::{Gait, Look},
    catalog::balance::LAUNCHER_HEIGHT,
    drops,
    firework::Fireworks,
    fog::Fog,
    hero::{self, Hurt, Keys},
    lore::Comfort,
    math::Vec2,
    minimap::Minimap,
    nap::Doze,
    notes::{Feed, Layout},
    paws::{self, Hands, REACH},
    rocket::Steam,
    sky::Sky,
    sound::Cue,
    sparks::Sparks,
    terrain::{self, Biome},
    view::View,
    world::{
        Building, Deed, FarmEvent, GameWorld, Input, Lift, Omen, Picked, Plight, Reply, Tap,
        Target, STEP,
    },
    worldgen::Cell,
};
use std::cell::RefCell;
use std::rc::Rc;

use light::{Light, Material};
use ninja::Swing;
pub(crate) use paint::Gallery;
use paint::Stones;
use rest::Respite;
use ski::Skis;
use storage::Board;
use street::Sights;

const FRAME: (i32, i32) = (WIDTH as i32, HEIGHT as i32);
/// Строк для развёрнутого сообщения в горизонтальном кадре.
const FULL_ROWS: usize = 3;
const EDGE: (i32, i32) = (
    terrain::WIDTH as i32 * SIZE - FRAME.0,
    terrain::HEIGHT as i32 * SIZE - FRAME.1,
);
/// Скорость, с которой камера догоняет героя (`position_smoothing_speed`).
const FOLLOW: f64 = 9.;
/// Палец не дальше стольких точек от тени бьёт её, а не копает за ней (`PHANTOM_GRAB`).
const GRAB: f64 = 26.;
/// После ушиба камера трясётся столько секунд и не дальше стольких точек.
const SHAKE: f64 = 0.22;
const SHAKE_FAR: f64 = 4.;
/// Столько секунд помним, что котика ударила тень.
const BITTEN: f64 = 4.;

/// Что делают палец и левая кнопка мыши. Правая кнопка всегда ставит.
#[derive(Clone, Copy, PartialEq, Eq)]
enum Tool {
    Dig,
    Build,
}

/// Мышь или палец на мире.
#[derive(Clone, Copy, Debug, Default)]
pub(crate) struct Press {
    /// Точка кадра.
    pub at: (i32, i32),
    /// Палец или левая кнопка мыши.
    pub main: bool,
    /// Правая кнопка мыши.
    pub second: bool,
    /// Палец или правая кнопка держат клавишу E у ядра.
    pub hold: bool,
}

pub(crate) struct Scene {
    gallery: Rc<Gallery>,
    world: GameWorld,
    look: Look,
    view: View,
    gait: Gait,
    /// Левый верхний угол кадра в пикселях мира.
    camera: (f64, f64),
    tool: Tool,
    /// Где последний раз видели мышь или палец, точка кадра.
    pointer: (i32, i32),
    /// Нажали плашку «Забрать».
    take: bool,
    /// Куда палец просит поставить могилку, которую котик несёт.
    laying: Option<Vec2>,
    /// Нажали импульс.
    pulse: bool,
    /// Вещь, на которую нажали пальцем или правой кнопкой, и сколько ещё шагов держать на ней E.
    tapped: (Vec2, u8),
    swing: Swing,
    /// Клавишу E держали на прошлом шаге.
    using: bool,
    /// Клавишей E закрыли окно. Пока её не отпустят, она больше ничего не значит.
    muted: bool,
    window: Window,
    /// Открытая доска склада.
    board: Option<Board>,
    /// Очередь и её строки над быстрым рядом. Переносы меняются только при смене сообщений.
    notes: Feed,
    lines: Layout,
    /// Вспышка ушиба на весь кадр, от 1 до 0.
    flash: f64,
    /// Сколько ещё секунд камера трясётся и мы помним об ударе тени.
    shake: f64,
    bitten: f64,
    /// Как котик лежит и слипаются ли у него глазки.
    doze: Doze,
    /// Что ему скажут, когда он выбьется из сил, и экран с этими словами.
    comfort: Comfort,
    respite: Option<Respite>,
    /// Уже говорили, что ночь не проспать.
    told_night: bool,
    /// Котик уже ездил в гондоле и знает, как из неё выйти.
    has_ridden: bool,
    /// Сколько раз постройки уже рассказывали о себе.
    asked: usize,
    /// Что сыграть: мир, салют и окно складывают сюда, забирает [`App`](crate::App).
    pub cues: Vec<Cue>,
    /// Игрок здесь что-то изменил, а не просто прошёлся.
    pub touched: bool,
    /// День, до которого мир уже записан.
    day: i64,
    sketch: Canvas,
    /// До какой команды рисунка какой материал: одни темнеют ночью, другие светятся сами.
    seams: Vec<(usize, Material)>,
    /// То, что стоит за клетками.
    behind: Canvas,
    sights: Sights,
    climb: Climb,
    skis: Skis,
    /// То, что видно и ночью, и сквозь туман: след радужного кота и кресты на обрывах лучей.
    shine: Canvas,
    sparks: Sparks,
    /// Пар вокруг котолёта.
    steam: Steam,
    /// Запечённые камни могилок.
    stones: Stones,
    /// Салют и его рисунок: он светит сам, но туман его закрывает.
    fireworks: Fireworks,
    flashes: Canvas,
    fog: Fog,
    minimap: Minimap,
    sky: Sky,
    light: RefCell<Light>,
}

impl Scene {
    /// Показывает мир. С клеткой котик переходит к ней, без неё стоит, где стоял.
    pub fn new(
        gallery: Rc<Gallery>,
        world: GameWorld,
        look: Look,
        cell: Option<(i32, i32)>,
    ) -> Self {
        let land = &world.land;
        let mut view = View::new(land.biome, &land.surface, &world.cells);
        if let Some(city) = &land.city {
            view.pave(city.span);
        }
        let sky = Sky::new(land.biome, FRAME, &world.clock);
        let sights = Sights::new(&gallery, land);
        let comfort = Comfort::new(world.home);
        let mut scene = Self {
            gallery,
            touched: false,
            day: world.clock.day,
            minimap: Minimap::new(&world),
            world,
            look,
            view,
            gait: Gait::default(),
            camera: (0., 0.),
            tool: Tool::Dig,
            pointer: (0, 0),
            take: false,
            laying: None,
            pulse: false,
            tapped: (Vec2::default(), 0),
            swing: Swing::default(),
            using: false,
            muted: false,
            window: Window::default(),
            board: None,
            notes: Feed::default(),
            lines: Layout::default(),
            flash: 0.,
            shake: 0.,
            bitten: 0.,
            doze: Doze::default(),
            comfort,
            respite: None,
            told_night: false,
            has_ridden: false,
            asked: 0,
            cues: Vec::new(),
            sketch: Canvas::default(),
            seams: Vec::new(),
            behind: Canvas::default(),
            sights,
            climb: Climb::default(),
            skis: Skis::default(),
            shine: Canvas::default(),
            sparks: Sparks::new(0),
            steam: Steam::new(0),
            stones: Stones::default(),
            fireworks: Fireworks::new(0),
            flashes: Canvas::default(),
            fog: Fog::default(),
            sky,
            light: RefCell::new(Light::new()),
        };
        if let Some((x, y)) = cell {
            let middle = |cell: i32| f64::from(cell * SIZE + SIZE / 2);
            let near = Vec2::new(middle(x), middle(y));
            let radius = terrain::HEIGHT as i32;
            let buildings = &scene.world.buildings;
            let built = |x, y| buildings.iter().any(|b| b.cell == Cell { x, y });
            let free = scene.space().free_spot(near, hero::SIZE, radius, built);
            scene.world.hero.position = free.unwrap_or(scene.world.spawn);
        }
        scene.camera = scene.aim();
        scene.fog.step(&scene.world, 0.);
        scene
    }

    fn space(&self) -> Space<'_> {
        Space {
            catalog: &self.world.catalog,
            tiles: self.world.cells.tiles(),
        }
    }

    /// Куда смотрит камера, когда догонит героя. За край мира она не выходит.
    fn aim(&self) -> (f64, f64) {
        let axis = |middle: f64, frame: i32, edge: i32| {
            (middle - f64::from(frame / 2)).clamp(0., f64::from(edge))
        };
        let at = self.world.hero.position;
        (axis(at.x(), FRAME.0, EDGE.0), axis(at.y(), FRAME.1, EDGE.1))
    }

    /// Середина кадра, отсюда игрок и слушает.
    pub fn middle(&self) -> Vec2 {
        let (left, top) = self.camera;
        Vec2::new(left + f64::from(FRAME.0 / 2), top + f64::from(FRAME.1 / 2))
    }

    /// Угол кадра целыми точками. После ушиба кадр дрожит (`Player._update_shake`).
    fn corner(&self) -> (i32, i32) {
        let (left, t) = (self.shake / SHAKE, SHAKE - self.shake);
        let wave = [(83. * t).sin(), (71. * t).cos()];
        let ripple = [(131. * t).sin(), (157. * t).sin()];
        let axis = |i: usize, place: f64, edge: i32| {
            let shift = (wave[i] + 0.5 * ripple[i]) * SHAKE_FAR * left * left / 1.5;
            ((place + shift).round() as i32).clamp(0, edge)
        };
        (
            axis(0, self.camera.0, EDGE.0),
            axis(1, self.camera.1, EDGE.1),
        )
    }

    /// Кадр в точках мира.
    fn frame(&self) -> Rect {
        let (left, top) = self.corner();
        Rect::new(left as f32, top as f32, FRAME.0 as f32, FRAME.1 as f32)
    }

    /// Точка мира под точкой кадра.
    fn under(&self, (x, y): (i32, i32)) -> Vec2 {
        let (left, top) = self.corner();
        Vec2::new((left + x).into(), (top + y).into())
    }

    /// Постройка под указателем, если лапа до неё достаёт.
    fn pointed(&self) -> Option<&Building> {
        let at = self.under(self.pointer);
        let (x, y) = cell_of(at);
        let i = self.world.building_at(Cell { x, y })?;
        let near = at.distance_to(self.world.hero.position) <= REACH;
        near.then(|| &self.world.buildings[i])
    }

    /// Тень под пальцем, которую котик достаёт лапой, а нет тени — ниндзя.
    fn prey(&self, at: (i32, i32)) -> Option<Vec2> {
        let (at, hero) = (self.under(at), self.world.hero.position);
        let mut shades = self.world.phantoms.iter().map(|shade| shade.position);
        let shade =
            shades.find(|shade| shade.distance_to(at) <= GRAB && shade.distance_to(hero) <= REACH);
        shade.or_else(|| self.ninja_at(at))
    }

    /// Котик на ногах: не спит и не погиб.
    fn is_up(&self) -> bool {
        self.world.hero.nap.is_none() && !self.world.hero.is_dead()
    }

    /// Кому достанется клавиша E.
    fn target(&self) -> Option<Target> {
        let (x, y) = cell_of(self.under(self.pointer));
        self.world.target(Cell { x, y })
    }

    /// Растение рядом с котиком, которому достанется клавиша E.
    fn pickable(&self) -> Option<usize> {
        let picks = self.target()?.deed == Deed::Pick;
        self.world.plant_near().filter(|_| picks)
    }

    /// Житель, с которым заговорит клавиша E.
    fn companion(&self) -> Option<usize> {
        let talks = self.target()?.deed == Deed::Talk;
        self.world.named_villager().filter(|_| talks)
    }

    /// Куда нажать клавишей E, если игрок тронул плашку. `None` — она не про E.
    fn plate_deed(&self) -> Option<Vec2> {
        if let Some(npc) = self.companion() {
            return Some(self.world.villagers[npc].body.at);
        }
        let plant = self.pickable().filter(|_| self.pointed().is_none())?;
        Some(self.world.plants[plant].root.offset(0., -8.))
    }

    /// Кнопка, которую нажали один раз.
    pub fn choose(&mut self, action: Action) {
        match action {
            Action::Use if self.has_window() => {
                self.close_window();
                self.muted = true;
            }
            Action::Place if self.has_window() => self.throw_from_window(),
            _ if self.respite.is_some() => (),
            Action::Bag if !self.has_window() => self.open_window(None),
            Action::Bag | Action::Close => self.close_window(),
            Action::Dig => self.tool = Tool::Dig,
            Action::Place => self.tool = Tool::Build,
            Action::Pulse => self.pulse = !self.has_window(),
            _ => (),
        }
    }

    /// Нажали на дверь, сундук или рычаг. `false` — место достанется лапам.
    fn tap(&mut self, at: (i32, i32), placing: bool) -> bool {
        let at = self.under(at);
        match self.world.tap(at, placing) {
            Some(Tap::Use) => self.tapped = (at, TAP),
            Some(Tap::Far) => self.say("Подойди ближе"),
            None => return false,
        }
        true
    }

    /// Нажали на ядро: его E держат, пока не отпустят палец.
    pub fn is_holding(&self) -> bool {
        let (x, y) = cell_of(self.tapped.0);
        let target = self.world.target(Cell { x, y });
        self.tapped.1 > 0 && target.is_some_and(|target| target.deed == Deed::Launch)
    }

    /// Взять в лапу вещь из ячейки быстрого ряда.
    pub fn select(&mut self, slot: usize) {
        let bag = &mut self.world.bag;
        if slot >= bag.hotbar() {
            return;
        }
        bag.selected = slot;
        let held = bag.selected_stack();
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

    /// Нажали на быстрый ряд, плашку или вещь, у которой есть дело для E. `false` — мимо них,
    /// место достанется лапам. Вещь нажимают палец и правая кнопка (`second`), левая её копает.
    pub fn touch(&mut self, at: (i32, i32), second: bool) -> bool {
        if PHONE && self.on_plate(at) {
            if self.tap_cabin() {
                return true;
            }
            // Плашка жителя и растения — та же клавиша E, остальные забирают вещь.
            match self.plate_deed() {
                Some(at) => self.tapped = (at, TAP),
                None => self.take = true,
            }
            return true;
        }
        let Some(slot) = self.slot_at(at) else {
            let star = || self.star_near(self.under(at)).is_some();
            if PHONE && star() {
                return false;
            }
            if PHONE && self.world.carried_grave().is_some() {
                self.laying = Some(self.under(at));
                return true;
            }
            if PHONE && self.tool == Tool::Dig && self.prey(at).is_some() {
                return false;
            }
            return (second || PHONE) && self.tap(at, second || self.tool == Tool::Build);
        };
        self.select(slot);
        if PHONE {
            // Палец ставит вещь, которую взял, а с пустой лапой копает.
            let empty = self.world.bag.selected_stack().is_empty();
            self.tool = if empty { Tool::Dig } else { Tool::Build };
        }
        true
    }

    pub fn world(&self) -> &GameWorld {
        &self.world
    }

    /// Рассвело с прошлого вопроса: пора записать мир, как это делает игра.
    pub fn dawned(&mut self) -> bool {
        std::mem::replace(&mut self.day, self.world.clock.day) != self.world.clock.day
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
        let taken = |event: &drops::Event| matches!(event, drops::Event::Taken(_));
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
                    | Reply::Picked(Picked::Fruit(_) | Picked::Treat(_))
                    | Reply::Flowered(_)
                    | Reply::Settled(_)
            )
        };
        let won = |omen: &Omen| {
            matches!(
                omen,
                Omen::Dispelled { credit: true, .. } | Omen::Freed { credit: true, .. }
            )
        };
        matches!(world.plight, Some(Plight::Fell | Plight::Home))
            || matches!(
                world.lift,
                Some(Lift::Called | Lift::Hung | Lift::Roped(..))
            )
            || world.taken.is_some()
            || world.tended.is_some()
            || world.omens.iter().any(won)
            || world.reply.is_some_and(answered)
            || world.denied.is_none() && world.paws.events.iter().any(done)
            || world.drops.events.iter().any(taken)
    }

    /// Запустить салют, если есть за что: сработала салютница, вышло зелье, собран гербарий или
    /// книга рецептов. `noted` — в книге новый край.
    fn salute(&mut self, noted: bool) {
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
        let known = Biome::ALL
            .into_iter()
            .filter(|&land| self.world.book.has(land));
        let (known, all) = (known.count(), Biome::ALL.len());
        if noted {
            let land = atlas::name(self.world.land.biome);
            self.announce(format!(
                "В книге рецептов новый край: {land}, {known} из {all}"
            ));
        }
        let gathered = matches!(self.world.reply, Some(Reply::Plucked(_, Some(8))));
        if gathered || noted && known == all {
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

    pub fn say(&mut self, text: &str) {
        self.notes.notify(text, text::LETTERS, FULL_ROWS);
        self.arrange_notes();
    }

    fn arrange_notes(&mut self) {
        // На кадре 640 × 360 оставляем место между котиком и быстрым рядом для подсказки.
        self.lines = self
            .notes
            .layout(text::LETTERS, if PHONE { 4 } else { 6 }, FULL_ROWS);
    }

    /// Что клавиши, мышь и пальцы значат для котика.
    fn read_input(&mut self, held: impl Fn(Action) -> bool, press: Press) -> Input {
        let mut keys = Keys {
            left: held(Action::Left),
            right: held(Action::Right),
            up: held(Action::Up),
            // Клавиша S в эпизоде сохраняет, а здесь это «вниз».
            down: held(Action::Down) || held(Action::Save),
            jump: held(Action::Jump),
            sprint: held(Action::Sprint),
        };
        if PHONE {
            keys = self.climb.thumb(&self.world.hero, keys);
        }
        // Палец поворачивает постройку и с киркой в лапе, а рядом с тенью и ниндзя бьёт их.
        let digs = PHONE && self.tool == Tool::Dig;
        let prey = self.prey(press.at).filter(|_| digs);
        let turns = digs && prey.is_none() && self.pointed().is_some_and(Building::turns);
        let build = self.tool == Tool::Build || turns;
        let mut hands = Hands {
            at: prey.unwrap_or(self.under(press.at)),
            dig: press.main && !build,
            place: press.second || press.main && build,
        };
        if PHONE {
            self.swing(press, &mut hands);
        }
        let mut take = held(Action::Take) || std::mem::take(&mut self.take);
        if press.hold {
            self.tapped.1 = self.tapped.1.max(1);
        }
        let tapped = self.tapped.1 > 0;
        if tapped {
            self.tapped.1 -= 1;
            hands.at = self.tapped.0;
        }
        if let Some(at) = self.laying.take() {
            hands = Hands {
                at,
                ..Hands::default()
            };
            take = true;
        }
        Input {
            keys,
            hands,
            take,
            touch: tapped || self.using,
            pulse: std::mem::take(&mut self.pulse) || held(Action::Pulse),
            busy: false,
        }
    }

    /// Котику больно: экран вспыхивает, камера дрожит. `hp` — сколько сил было до шага.
    fn feel(&mut self, hp: f64) {
        self.flash = (self.flash - 2. * STEP).max(0.);
        self.shake = (self.shake - STEP).max(0.);
        self.bitten = (self.bitten - STEP).max(0.);
        let hero = &self.world.hero;
        if hero.hp < hp {
            (self.flash, self.shake) = (1., SHAKE);
            if hero.hurt == Some(Hurt::Shadow) {
                self.bitten = BITTEN;
            }
        }
    }

    pub fn step(&mut self, held: impl Fn(Action) -> bool, press: Press) {
        self.pointer = press.at;
        self.muted &= held(Action::Use);
        let using = held(Action::Use) && !self.muted;
        let fresh = !std::mem::replace(&mut self.using, using) && using;
        // Открытое окно забирает мышь и клавиши, а мир за ним живёт дальше.
        let busy = self.has_window();
        // Трогать рядом нечего, тогда E открывает рюкзак.
        let idle = fresh && !busy && self.is_up() && self.target().is_none();
        let input = if busy {
            Input {
                busy,
                ..Input::default()
            }
        } else {
            self.read_input(held, press)
        };
        let (seen, hp, book) = (self.world.bag.seen, self.world.hero.hp, self.world.book);
        // Просто поболтать с жителем — ещё не изменить мир.
        let village = |world: &GameWorld| (world.favors, world.lock_quest, world.secret);
        let before = village(&self.world);
        self.world.play(input);
        self.cues.append(&mut self.world.ear.cues);
        self.touched |= self.has_changed() || village(&self.world) != before;
        self.feel(hp);
        self.sparks.step(&self.world, self.frame());
        self.fog.step(&self.world, STEP);
        self.minimap.step(&self.world);
        if self.world.vista {
            self.say("С макушки видно далеко — карта открылась!");
        }
        let hero = self.world.hero.position;
        self.sights.step(hero, STEP);
        self.gait.step(&self.world.hero, STEP);
        // Пока окно закрывает ленту, игрок не может прочитать ни одной строки.
        if !busy && self.respite.is_none() && self.notes.age(STEP, true, self.lines.shown) {
            self.arrange_notes();
        }
        if let Some(words) = self.sights.read(hero) {
            self.announce(words);
        }
        self.climb.watch(&self.world.hero);
        for words in self.news() {
            self.say(&words);
        }
        self.hear_lift();
        self.cheer();
        self.hear_core();
        self.hear_store();
        self.step_rocket();
        match self.world.reply {
            Some(Reply::Epitaph(i)) => {
                let epitaph = self.world.graves[i].epitaph();
                self.announce(epitaph[2..].join(" "));
            }
            Some(Reply::Talked(talk)) if talk.welcomed => {
                self.announce(words::WELCOMED.into());
            }
            _ => {}
        }
        self.live_through();
        self.asked += usize::from(matches!(self.world.reply, Some(Reply::Status(_))));
        self.salute(self.world.book != book);
        self.discover(seen);
        match self.world.reply {
            Some(Reply::Foreign(cell)) if words::chest_at(&self.world, cell) => {
                self.open_window(Some(cell));
            }
            Some(Reply::Foreign(cell)) if words::board_at(&self.world, cell) => self.open_board(),
            _ if idle => self.open_window(None),
            _ => {
                self.step_window();
                self.step_board();
            }
        }
        let goal = self.aim();
        self.camera.0 += (goal.0 - self.camera.0) * FOLLOW * STEP;
        self.camera.1 += (goal.1 - self.camera.1) * FOLLOW * STEP;
    }

    pub fn summary(&self) -> String {
        let total = |levels: &[u8]| levels.iter().map(|&n| u32::from(n)).sum::<u32>();
        let GameWorld {
            land, hero, cells, ..
        } = &self.world;
        let bag = self.world.bag.slots.iter().map(|slot| slot.count);
        format!(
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
        )
    }
}
