//! Мир на экране: игрок водит котика, копает и строит, остальное живёт само. Как он выглядит —
//! в `paint.rs`, что нарисовано поверх — в `hud.rs`, окно рюкзака — в `bag.rs`, куда мир
//! пишется — в `worlds.rs`.
mod bag;
mod hud;
mod light;
mod paint;
mod street;
mod words;

use crate::{Action, HEIGHT, PHONE, TAP, WIDTH};
use bag::Window;
use mur_glitch_core::{
    art::SIZE,
    body::{cell_of, Space},
    canvas::Canvas,
    cat::{Gait, Look},
    drops,
    fog::Fog,
    hero::{self, Keys},
    math::Vec2,
    paws::{self, Hands, REACH},
    sky::Sky,
    terrain,
    view::View,
    world::{Building, Deed, GameWorld, Input, Picked, Reply, Tap, Target, STEP},
    worldgen::Cell,
};
use std::cell::RefCell;
use std::rc::Rc;

use light::{Light, Material};
pub(crate) use paint::Gallery;
use street::Sights;

const FRAME: (i32, i32) = (WIDTH as i32, HEIGHT as i32);
const EDGE: (i32, i32) = (
    terrain::WIDTH as i32 * SIZE - FRAME.0,
    terrain::HEIGHT as i32 * SIZE - FRAME.1,
);
/// Скорость, с которой камера догоняет героя (`position_smoothing_speed`).
const FOLLOW: f64 = 9.;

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
    /// Вещь, на которую нажали пальцем или правой кнопкой, и сколько ещё шагов держать на ней E.
    tapped: (Vec2, u8),
    /// Клавишу E держали на прошлом шаге.
    using: bool,
    /// Клавишей E закрыли окно. Пока её не отпустят, она больше ничего не значит.
    muted: bool,
    window: Window,
    /// Строка над быстрым рядом и сколько секунд ей ещё висеть.
    notice: (String, f64),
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
    /// Кресты на обрывах лучей, они видны и сквозь туман.
    crosses: Canvas,
    fog: Fog,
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
        let mut scene = Self {
            gallery,
            touched: false,
            day: world.clock.day,
            world,
            look,
            view,
            gait: Gait::default(),
            camera: (0., 0.),
            tool: Tool::Dig,
            pointer: (0, 0),
            take: false,
            tapped: (Vec2::default(), 0),
            using: false,
            muted: false,
            window: Window::default(),
            notice: (String::new(), 0.),
            sketch: Canvas::default(),
            seams: Vec::new(),
            behind: Canvas::default(),
            sights,
            crosses: Canvas::default(),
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

    /// Угол кадра целыми точками.
    fn corner(&self) -> (i32, i32) {
        (self.camera.0.round() as i32, self.camera.1.round() as i32)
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

    /// Кнопка, которую нажали один раз.
    pub fn choose(&mut self, action: Action) {
        match action {
            Action::Use if self.has_window() => {
                self.close_window();
                self.muted = true;
            }
            Action::Place if self.has_window() => self.throw_from_window(),
            Action::Bag if !self.has_window() => self.open_window(None),
            Action::Bag | Action::Close => self.close_window(),
            Action::Dig => self.tool = Tool::Dig,
            Action::Place => self.tool = Tool::Build,
            _ => (),
        }
    }

    /// Нажали на дверь, сундук или рычаг. `false` — место достанется лапам.
    fn tap(&mut self, at: (i32, i32), placing: bool) -> bool {
        let at = self.under(at);
        let (x, y) = cell_of(at);
        match self.world.tap(Cell { x, y }, placing) {
            Some(Tap::Use) => self.tapped = (at, TAP),
            Some(Tap::Far) => self.say("Подойди ближе"),
            None => return false,
        }
        true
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
            match self.pickable().filter(|_| self.pointed().is_none()) {
                // Плашка растения — та же клавиша E, прицел у ствола.
                Some(plant) => {
                    let trunk = self.world.plants[plant].root.offset(0., -8.);
                    self.tapped = (trunk, TAP);
                }
                None => self.take = true,
            }
            return true;
        }
        let Some(slot) = self.slot_at(at) else {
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
                paws::Event::Struck { .. } | paws::Event::Refused { .. }
            )
        };
        let taken = |event: &drops::Event| matches!(event, drops::Event::Taken(_));
        let answered = |reply: Reply| {
            matches!(
                reply,
                Reply::Switched(_)
                    | Reply::Loaded(_)
                    | Reply::Repaired(_)
                    | Reply::Picked(Picked::Fruit(_) | Picked::Treat(_))
            )
        };
        world.taken.is_some()
            || world.tended.is_some()
            || world.reply.is_some_and(answered)
            || world.denied.is_none() && world.paws.events.iter().any(done)
            || world.drops.events.iter().any(taken)
    }

    pub fn say(&mut self, text: &str) {
        const SECONDS: f64 = 1.8;
        self.notice = (text.to_owned(), SECONDS);
    }

    /// Длинная строка: висит, пока её не прочтут.
    fn tell(&mut self, text: &str) {
        self.say(text);
        self.notice.1 += text.chars().count() as f64 * 0.05;
    }

    /// Что клавиши, мышь и пальцы значат для котика.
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
        // Палец поворачивает постройку и с киркой в лапе.
        let turns = PHONE && self.pointed().is_some_and(Building::turns);
        let build = self.tool == Tool::Build || turns;
        let mut hands = Hands {
            at: self.under(press.at),
            dig: press.main && !build,
            place: press.second || press.main && build,
        };
        let take = held(Action::Take) || std::mem::take(&mut self.take);
        let tapped = self.tapped.1 > 0;
        if tapped {
            self.tapped.1 -= 1;
            hands.at = self.tapped.0;
        }
        Input {
            keys,
            hands,
            take,
            touch: tapped || self.using,
        }
    }

    pub fn step(&mut self, held: impl Fn(Action) -> bool, press: Press) {
        self.pointer = press.at;
        self.muted &= held(Action::Use);
        let using = held(Action::Use) && !self.muted;
        let fresh = using && !std::mem::replace(&mut self.using, using);
        // Открытое окно забирает мышь и клавиши, а мир за ним живёт дальше.
        let busy = self.has_window();
        // Трогать рядом нечего, тогда E открывает рюкзак.
        let idle = fresh && !busy && self.target().is_none();
        let input = if busy {
            Input::default()
        } else {
            self.read_input(held, press)
        };
        let seen = self.world.bag.seen;
        self.world.play(input);
        self.touched |= self.has_changed();
        self.fog.step(&self.world, STEP);
        if self.world.vista {
            self.say("С макушки видно далеко — карта открылась!");
        }
        let hero = self.world.hero.position;
        self.sights.step(hero, STEP);
        self.gait.step(&self.world.hero, STEP);
        self.notice.1 -= STEP;
        // Таблички ждут, пока прочтут прошлую строку.
        if self.notice.1 <= 0. {
            if let Some(words) = self.sights.read(hero) {
                self.tell(&words);
            }
        }
        if let Some(words) = self.news() {
            self.say(&words);
        }
        self.discover(seen);
        match self.world.reply {
            Some(Reply::Foreign(cell)) if words::chest_at(&self.world, cell) => {
                self.open_window(Some(cell));
            }
            _ if idle => self.open_window(None),
            _ => self.step_window(),
        }
        if self.world.hero.is_dead() {
            self.close_window();
            self.world.respawn();
            self.say("Котик проснулся дома");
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
