//! Пальцы в мире: что каждый держит и что из этого выходит для котика. Правила —
//! scripts/ui/touch_controls.gd. Где стоят кнопки и как они выглядят — в `pad.rs`.
#[cfg(test)]
mod tests;

use super::{now::Area, words, Scene, Tool, STEP};
use crate::{
    pad::{self, Key, Look, Round, Spot},
    render::Canvas,
    screen::Device,
    Action, TAP,
};
use mur_glitch_core::{
    art::SIZE,
    body::{cell_of, center},
    catalog::{Form, Place},
    hero::Keys,
    math::Vec2,
    paws::{Hands, Refusal, REACH},
    world::{Aim, Command, Deed, Goal, Target, Work},
    worldgen::Cell,
};
use std::collections::BTreeMap;

/// Джойстик ведёт дальше этой доли, а прыгает, лезет и ныряет — дальше этой.
const DEAD: f64 = 0.28;
const STEEP: f64 = 0.6;
/// Столько шагов палец на мире ждёт второго: щипок ничего не должен копнуть.
const PINCH: u8 = 4;
/// Столько шагов после касания тап ещё отбивает звёздочку.
const FRESH: u8 = 20;
/// Без касаний столько секунд — и пульт гаснет. Гаснет он не разом.
const QUIET: f64 = 15.;
const FADE: f64 = 0.25;
/// Последняя вещь из лапы ушла, и палец отдыхает столько секунд — лапа снова копает. Раньше нельзя: ребёнок ставит
/// блоки очередью, и лишний тап копнул бы только что поставленный.
const REST: f64 = 0.7;
/// Столько секунд виден крест на клетке, куда вещь не встала.
const MISS: f64 = 0.5;

/// Что держит палец.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
enum Hold {
    Stick,
    Key(Key),
    World,
    /// Терминал, Радужное ядро или помятая постройка: пока палец на них, клавиша E зажата.
    Thing,
    /// Один из двух пальцев щипка.
    Pinch,
    /// Плашка, ячейка или вещь: дело сделано, осталось отпустить.
    Nothing,
}

/// Палец на мире. Копает он, пока держит клетку, а ставит, когда его отпустят.
#[derive(Default)]
struct Paw {
    is_down: bool,
    /// Столько шагов отпущенный тап ещё работает.
    left: u8,
    /// Точка кадра под пальцем и клетка мира.
    at: (i32, i32),
    cell: (i32, i32),
    aim: Option<Aim>,
    /// Постройка под пальцем повернётся в это положение.
    turn: Option<u8>,
    /// Промах мимо клетки ещё прощается: после первой выкопанной копаем строго за пальцем.
    is_loose: bool,
    /// Вещь уже поставлена, ждём другой клетки.
    is_spent: bool,
    /// Сколько ещё шагов ждать второй палец.
    wait: u8,
    /// Столько шагов тап ещё свежий, и отбил ли он уже звёздочку.
    fresh: u8,
    has_parried: bool,
}

impl Paw {
    fn works(&self) -> bool {
        self.is_down || self.left > 0
    }
}

#[derive(Default)]
pub(super) struct Fingers {
    holds: BTreeMap<i32, Hold>,
    /// Где каждый палец сейчас, в точках кадра.
    tips: BTreeMap<i32, (i32, i32)>,
    /// Куда отклонён джойстик, до единицы.
    tilt: Vec2,
    /// Сколько ещё шагов кнопка нажата после короткого касания.
    pulses: [u8; Key::ALL.len()],
    /// Бег включают и выключают: держать его вместе с джойстиком неудобно.
    runs: bool,
    paw: Paw,
    /// Где палец последний раз трогал мир. Прицел ждёт там, а не едет вместе с экраном.
    rest: Option<Vec2>,
    /// «Строить» включил призрак схемы, а не сам игрок.
    is_led: bool,
    /// Что было в лапе на прошлом шаге: ничего ли.
    was_empty: bool,
    /// Ставить стало нечего: сколько ещё ждать, прежде чем снова копать.
    spare: Option<f64>,
    /// Куда вещь не встала и сколько ещё это видно.
    miss: Option<((i32, i32), f64)>,
    /// Секунд без касаний.
    quiet: f64,
}

impl Fingers {
    /// Отпустить всё: открылось окно, котик погиб или игру свернули.
    pub fn drop_all(&mut self) {
        *self = Self {
            runs: self.runs,
            is_led: self.is_led,
            was_empty: self.was_empty,
            spare: self.spare,
            quiet: self.quiet,
            ..Self::default()
        };
    }

    fn has(&self, hold: Hold) -> bool {
        self.holds.values().any(|&other| other == hold)
    }

    /// Расстояние между пальцами щипка. `None` — щипка нет.
    pub fn apart(&self) -> Option<f64> {
        let holds = self.holds.iter().filter(|(_, &hold)| hold == Hold::Pinch);
        let mut tips = holds.filter_map(|(id, _)| self.tips.get(id));
        let (&(x, y), &(u, v)) = (tips.next()?, tips.next()?);
        Some(f64::from(x - u).hypot(f64::from(y - v)))
    }

    /// Палец лежит на вещи, у которой E держат.
    pub fn holds_thing(&self) -> bool {
        self.has(Hold::Thing)
    }

    fn presses(&self, key: Key) -> bool {
        self.pulses[key as usize] > 0 || self.has(Hold::Key(key))
    }

    /// Насколько пульт виден, от нуля до единицы.
    fn shown(&self) -> f64 {
        (1. - (self.quiet - QUIET) / FADE).clamp(0., 1.)
    }

    /// Прошёл шаг. Пока палец держит джойстик или кнопку, пульт не гаснет.
    fn step(&mut self) {
        let busy = |hold: &Hold| matches!(hold, Hold::Stick | Hold::Key(_));
        self.quiet = if self.holds.values().any(busy) {
            0.
        } else {
            self.quiet + STEP
        };
        self.pulses = self.pulses.map(|left| left.saturating_sub(1));
        let miss = self.miss.map(|(cell, left)| (cell, left - STEP));
        self.miss = miss.filter(|&(_, left)| left > 0.);
    }
}

impl Scene {
    /// Палец лёг на экран. Погасший пульт возвращается, и то же касание уже работает.
    pub fn put_finger(&mut self, id: i32, at: (i32, i32)) {
        self.fingers.quiet = 0.;
        let hold = self.grasp(at);
        if !self.has_window() {
            self.fingers.holds.insert(id, hold);
            self.fingers.tips.insert(id, at);
            if let Some(apart) = self.fingers.apart().filter(|_| hold == Hold::Pinch) {
                self.begin_pinch(apart);
            }
        }
    }

    /// Стоит ли здесь клавиша пульта, которая открывает окно или переключает.
    pub(super) fn switch_at(&self, at: (i32, i32)) -> bool {
        let spot = self.pad.spot(at, |key| self.has_key(key));
        matches!(spot, Some(Spot::Key(key)) if key.is_switch())
    }

    fn grasp(&mut self, at: (i32, i32)) -> Hold {
        if self.world.hero.is_dead() {
            return Hold::Nothing;
        }
        match self.pad.spot(at, |key| self.has_key(key)) {
            Some(Spot::Key(key)) => {
                self.press_key(key);
                return Hold::Key(key);
            }
            Some(Spot::Stick) if !self.fingers.has(Hold::Stick) => {
                self.fingers.tilt = self.pad.tilt(at);
                return Hold::Stick;
            }
            _ => (),
        }
        if self.press_plate(at) || self.pick_slot(at) || self.covers(at) {
            // Терминал читают, а постройку чинят и с плашки: палец на ней держит E.
            return if self.is_holding() {
                Hold::Thing
            } else {
                Hold::Nothing
            };
        }
        if self.fingers.paw.is_down {
            // Второй палец на мире: это щипок, а не копка. Начатое отменяется.
            self.fingers.paw = Paw::default();
            for hold in self.fingers.holds.values_mut() {
                if *hold == Hold::World {
                    *hold = Hold::Pinch;
                }
            }
            return Hold::Pinch;
        }
        if self.fingers.has(Hold::Pinch) {
            return Hold::Nothing;
        }
        if let Some(hold) = self.use_thing(at) {
            return hold;
        }
        let point = self.under(at);
        self.fingers.rest = Some(point);
        if self.world.carried_grave().is_some() {
            self.taking = Some(point);
            return Hold::Nothing;
        } else if self.misses_frame(point) {
            return Hold::Nothing;
        }
        self.fingers.paw = Paw {
            is_down: true,
            at,
            cell: cell_of(point),
            is_loose: true,
            wait: PINCH,
            fresh: FRESH,
            ..Paw::default()
        };
        self.follow_ghost(point);
        Hold::World
    }

    pub fn move_finger(&mut self, id: i32, at: (i32, i32)) {
        self.fingers.quiet = 0.;
        self.fingers.tips.insert(id, at);
        match self.fingers.holds.get(&id) {
            Some(Hold::Stick) => self.fingers.tilt = self.pad.tilt(at),
            Some(Hold::Pinch) => {
                if let Some(apart) = self.fingers.apart() {
                    self.pinch(apart);
                }
            }
            Some(Hold::World) => {
                let cell = cell_of(self.under(at));
                let paw = &mut self.fingers.paw;
                paw.at = at;
                if cell != paw.cell {
                    // Палец ушёл на другую клетку — прицел заново.
                    (paw.cell, paw.is_loose, paw.is_spent) = (cell, true, false);
                }
            }
            _ => (),
        }
    }

    pub fn lift_finger(&mut self, id: i32) {
        self.fingers.tips.remove(&id);
        match self.fingers.holds.remove(&id) {
            Some(Hold::Stick) => self.fingers.tilt = Vec2::default(),
            Some(Hold::World) => {
                let builds = self.tool == Tool::Build;
                let paw = &mut self.fingers.paw;
                // Копают, пока держат. Короткое касание и поворот дорабатывают уже без пальца.
                let works = if builds {
                    !paw.is_spent
                } else {
                    paw.wait > 0 || paw.turn.is_some()
                };
                (paw.is_down, paw.wait) = (false, 0);
                paw.left = if works { TAP } else { 0 };
                if !works {
                    paw.aim = None;
                }
            }
            Some(Hold::Pinch) => {
                // Оставшийся палец щипка ничего не копает.
                for hold in self.fingers.holds.values_mut() {
                    if *hold == Hold::Pinch {
                        *hold = Hold::Nothing;
                    }
                }
                self.end_pinch();
            }
            _ => (),
        }
    }

    /// Видна ли кнопка сейчас.
    pub(super) fn has_key(&self, key: Key) -> bool {
        match key {
            Key::Fly => self.world.is_workshop(),
            Key::Call => self.has_company(),
            Key::Chat => self.can_chat(),
            // Письмо — это сцена: вещи и журнал в нём ни к чему.
            Key::Pulse | Key::Bag | Key::Diary | Key::Build if self.world.is_letter() => false,
            Key::Pulse => !self.world.is_workshop(),
            Key::Take => self.takeable().is_some(),
            // Птичке, мышке, улитке и мячику пускать её нечем.
            Key::Rocket => self.can_launch() && !self.world.hero.is_shaped(),
            _ => true,
        }
    }

    fn press_key(&mut self, key: Key) {
        match key {
            Key::Run => self.fingers.runs = !self.fingers.runs,
            Key::Build => {
                (self.fingers.is_led, self.fingers.spare) = (false, None);
                self.tool = match self.tool {
                    Tool::Dig => Tool::Build,
                    Tool::Build => Tool::Dig,
                }
            }
            Key::Take => self.taking = self.takeable(),
            Key::Bag => self.choose(Action::Bag),
            Key::Diary => self.press_diary(),
            Key::Menu => self.open_pause(),
            Key::Fly => self.toggle_flight(),
            Key::Call => self.call_friends(),
            Key::Chat => self.open_chat(),
            Key::Jump | Key::Use | Key::Pulse | Key::Rocket => {
                self.fingers.pulses[key as usize] = TAP;
            }
        }
    }

    /// Палец на плашке: починить или забрать то, о чём она говорит, а нечего — нажать E.
    fn press_plate(&mut self, at: (i32, i32)) -> bool {
        if !self.on_plate(at) {
            return false;
        }
        let target = self.target();
        if self.indoors.is_some() {
            // Плашка говорит о ближней вещи, а палец мог остаться на соседней: она здесь — сама клавиша E.
            self.fingers.pulses[Key::Use as usize] = TAP;
        } else if let Some(Target { cell, .. }) =
            target.filter(|target| target.deed == Deed::Repair)
        {
            self.mend(cell, center((cell.x, cell.y)));
        } else if !self.has_mended() {
            self.taking = self.takeable();
            if self.taking.is_none() {
                self.press_use(self.aimed());
            }
        }
        true
    }

    /// Взять вещь из быстрого ряда. Лапа сразу готова ставить её, а с тем, что не ставят, — копать.
    fn pick_slot(&mut self, at: (i32, i32)) -> bool {
        let Some(slot) = self.slot_at(at) else {
            return false;
        };
        self.select(slot);
        self.suit_tool();
        true
    }

    /// Палец строит, если вещь в лапе ставят, а с остальными копает и нажимает.
    pub(super) fn suit_tool(&mut self) {
        (self.fingers.is_led, self.fingers.spare) = (false, None);
        self.tool = if self.world.can_apply() {
            Tool::Build
        } else {
            Tool::Dig
        };
    }

    /// Палец на горелке, где гореть нечему, а топливо у котика с собой. Её растапливают, даже если палец строит:
    /// поворачивают потом, когда виден луч.
    fn kindles(&self, at: Vec2) -> bool {
        let building = self.world.building_at(self.world.aim_cell(at));
        let work = building.map(|i| &self.world.buildings[i].work);
        let Some(Work::Burner(burner)) = work else {
            return false;
        };
        let bag = &self.world.bag;
        let has_fuel = burner.burns(bag.selected_stack().item);
        let has_fuel = has_fuel || bag.count_of(self.world.kindling()) > 0;
        burner.is_out() && has_fuel
    }

    /// Палец встал на клетку призрака, которая ждёт блока: лапа ставит, что бы в ней ни лежало. Нужный блок котик
    /// возьмёт сам, а нет его — скажет, чего не хватает. Так же ждёт своей вещи и рамка карточки.
    fn follow_ghost(&mut self, point: Vec2) {
        let (x, y) = cell_of(point);
        let spot = self.world.ghost_at(Cell { x, y });
        let waits = spot.is_some_and(|spot| !spot.is_done && !self.world.is_blocked(spot));
        let waits = waits || self.fill_frame(Cell { x, y });
        if waits && self.tool == Tool::Dig {
            (self.tool, self.fingers.is_led) = (Tool::Build, true);
        }
    }

    /// Палец или правая кнопка в рамке карточки, а вещь, которую туда просят поставить, лежит в рюкзаке: котик берёт её в лапу.
    pub(super) fn fill_frame(&mut self, cell: Cell) -> bool {
        let goal = self.goal().filter(|_| self.indoors.is_none());
        let is_framed = goal.is_some_and(|at| cell_of(at) == (cell.x, cell.y));
        let paw = self.now.card.as_ref().and_then(|card| card.paw);
        let Some(item) = paw.filter(|_| is_framed && self.world.can_place(cell)) else {
            return false;
        };
        let is_put = self.world.catalog.item(item).place != Place::None;
        if is_put && self.needed().is_some() {
            self.ask(Command::Grab(item));
        }
        is_put
    }

    /// В лапе больше нечего ставить — палец снова копает. После призрака сразу, а последнюю вещь поставил сам игрок —
    /// когда он уберёт палец: дальше его ждут копать или нажимать, а «строить» с пустой лапой ничего не делает.
    fn leave_build(&mut self) {
        let hand = self.world.bag.selected_stack();
        let has_block = !hand.is_empty() && self.world.catalog.item(hand.item).place != Place::None;
        let fingers = &mut self.fingers;
        let was_empty = std::mem::replace(&mut fingers.was_empty, hand.is_empty());
        if hand.is_empty() && !was_empty && self.tool == Tool::Build {
            fingers.spare = Some(REST);
        } else if !hand.is_empty() {
            fingers.spare = None;
        }
        if !fingers.holds.is_empty() || fingers.paw.works() {
            fingers.spare = fingers.spare.map(|_| REST);
            return;
        }
        fingers.spare = fingers.spare.map(|left| left - STEP);
        let is_spare = fingers.spare.is_some_and(|left| left <= 0.);
        if is_spare || fingers.is_led && !has_block {
            (fingers.is_led, fingers.spare) = (false, None);
            self.tool = Tool::Dig;
        }
    }

    /// Тап ничего не поставил: крест на клетке и почему. В Godot лапа молчала.
    fn miss(&mut self, at: Vec2) {
        let hand = self.world.bag.selected_stack();
        let place = self.world.catalog.item(hand.item).place;
        let is_put = matches!(place, Place::Machine(_) | Place::Tile(_) | Place::Sheath(_));
        let (x, y) = cell_of(at);
        let why = self.world.why_not_here(Cell { x, y });
        if let Some(why) = why.filter(|_| is_put && !hand.is_empty()) {
            self.tell_miss((x, y), why);
        }
    }

    /// Палец в рамке карточки, а лапа до неё не достаёт или на этой клетке стоит сам котик. Иначе то, что в лапе,
    /// встало бы где-нибудь по дороге к рамке.
    fn misses_frame(&mut self, at: Vec2) -> bool {
        let (x, y) = cell_of(at);
        let goal = self.goal().filter(|_| self.indoors.is_none());
        let is_framed = goal.is_some_and(|goal| cell_of(goal) == (x, y));
        let card = self.now.card.as_ref();
        let asks = is_framed && card.is_some_and(|card| card.paw.is_some());
        let why = self.world.why_not_here(Cell { x, y }).filter(|_| asks);
        match why {
            Some(why @ (Refusal::Far | Refusal::Hero)) => self.tell_miss((x, y), why),
            _ => return false,
        }
        true
    }

    /// Тапают очередью, а в ленте хватит одной строки: крест на клетке отвечает каждому касанию.
    fn tell_miss(&mut self, cell: (i32, i32), why: Refusal) {
        self.fingers.miss = Some((cell, MISS));
        let words = match why {
            Refusal::Far => "Подойди ближе",
            why => words::refusal(why),
        };
        let shown = self.translated(words).unwrap_or_else(|| words.into());
        let last = self.notes.notes().last();
        if last.is_none_or(|note| note.original() != shown) {
            self.say(words);
        }
    }

    /// Тап по вещи, у которой есть дело для E, или по букве над ней.
    fn use_thing(&mut self, at: (i32, i32)) -> Option<Hold> {
        let point = self.under(at);
        let kindles = self.kindles(point);
        let builds = self.tool == Tool::Build && !kindles;
        let mut used = self.use_at(point, builds);
        let is_far = self.is_far_switch(point)
            || self.world.is_far_stop(point)
            || !builds && self.world.is_far_yield(point);
        if used.is_none() && (kindles || is_far) {
            self.say("Подойди ближе");
            used = Some(point);
        } else if kindles {
            // Второй тап вдогонку не должен её повернуть.
            (self.tool, self.fingers.is_led) = (Tool::Dig, false);
        }
        let used = used.or_else(|| self.use_key(at))?;
        self.fingers.rest = Some(self.after_choir_tap(used));
        Some(if self.is_holding() {
            Hold::Thing
        } else {
            Hold::Nothing
        })
    }

    /// Палец на горелке базы, до которой E не дотянулась. Крутить её нельзя, и сказать надо не это.
    fn is_far_switch(&self, at: Vec2) -> bool {
        let building = self.world.building_at(self.world.aim_cell(at));
        let building = building.map(|i| &self.world.buildings[i]);
        building.is_some_and(|building| {
            let is_burner = matches!(building.work, Work::Burner(_));
            is_burner && building.permanent && !building.turn_free
        })
    }

    /// Тап по букве. С блоком в лапе клетка над целью нужна стройке, а с едой буква всё ещё работает.
    /// Камень и ставят, и чинят им: над помятой постройкой он чинит.
    fn use_key(&mut self, at: (i32, i32)) -> Option<Vec2> {
        let Target { cell, deed } = self.target().filter(|_| self.on_key(at))?;
        let hand = self.world.bag.selected_stack();
        let builds = self.tool == Tool::Build && !hand.is_empty();
        let builds = builds && self.world.catalog.item(hand.item).place != Place::None;
        let building = self.world.building_at(cell);
        let broken = building.is_some_and(|i| self.world.buildings[i].broken);
        if deed == Deed::Repair && (broken || !builds) {
            return Some(self.mend(cell, self.under(at)));
        }
        (!builds).then(|| self.press_use(self.aimed()))
    }

    /// Точка мира, на которую показывают. У пальца она остаётся там, где он трогал мир, а у
    /// геймпада её водит правый стик.
    pub(super) fn aimed(&self) -> Vec2 {
        match self.device {
            Device::Keys => self.under(self.pointer),
            Device::Touch => self.fingers.rest.unwrap_or(self.under((0, 0))),
            Device::Gamepad => self.world.aim_with_stick(self.gaze, self.strikes),
        }
    }

    /// Игру свернули или закрыли окном: пальцы больше ничего не держат.
    pub fn drop_fingers(&mut self) {
        self.fingers.drop_all();
        self.let_go();
        if let Some(editor) = &mut self.editor {
            editor.release_all(&self.world);
        }
    }

    /// Клавиши котика на этом шаге: джойстик экрана или стик геймпада и кнопки пульта поверх
    /// настоящих клавиш.
    pub(super) fn read_sticks(&self, keys: Keys, lean: Vec2) -> Keys {
        let touch = self.by_touch();
        let tilt = if touch { self.fingers.tilt } else { lean };
        let (x, y) = (tilt.x(), tilt.y());
        let hero = &self.world.hero;
        // На лиане стик редко держат ровно: пока он больше вверх, чем вбок, котик лезет.
        let climbs = !hero.flying && (hero.on_liana || hero.is_by_liana(&self.world));
        let steady = climbs && y.abs() > x.abs();
        let presses = |key| touch && self.fingers.presses(key);
        Keys {
            left: (keys.left || x < -DEAD) && !steady,
            right: (keys.right || x > DEAD) && !steady,
            up: keys.up || y < -STEEP,
            down: keys.down || y > STEEP,
            jump: keys.jump || presses(Key::Jump),
            sprint: keys.sprint || touch && self.fingers.runs,
        }
    }

    /// Нажата ли кнопка E.
    pub(super) fn holds_use(&self) -> bool {
        self.fingers.presses(Key::Use)
    }

    pub(super) fn holds_pulse(&self) -> bool {
        self.fingers.presses(Key::Pulse)
    }

    /// Фейерверки кончились — кнопки уже нет, хотя палец ещё на ней.
    pub(super) fn holds_rocket(&self) -> bool {
        self.can_launch() && self.fingers.presses(Key::Rocket)
    }

    /// Что делает палец на мире. Прошёл шаг и для самого пульта.
    pub(super) fn step_fingers(&mut self) -> Hands {
        self.fingers.step();
        self.leave_build();
        if self.fingers.paw.works() {
            self.aim_paw();
        }
        let builds = self.tool == Tool::Build;
        let at = self.fingers.paw.at;
        let point = self.under(at);
        let paw = &self.fingers.paw;
        let is_lost = paw.left == TAP && !paw.is_down && !paw.has_parried && !paw.is_spent;
        if builds && is_lost && paw.aim.is_none() {
            self.miss(point);
        }
        let Fingers { paw, rest, .. } = &mut self.fingers;
        if paw.is_down {
            *rest = Some(point);
        }
        let waits = paw.is_down && paw.wait > 0;
        paw.wait = paw.wait.saturating_sub(1);
        let hands = match paw.aim.filter(|_| paw.works() && !waits) {
            Some(aim) => {
                let places = aim.goal != Goal::Foe && (builds || paw.turn.is_some());
                let places = places && !paw.has_parried;
                Hands {
                    at: aim.at,
                    dig: !places,
                    place: places && paw.left > 0,
                }
            }
            None if paw.works() => Hands {
                at: point,
                ..Hands::default()
            },
            None => Hands {
                at: self.aimed(),
                ..Hands::default()
            },
        };
        let paw = &mut self.fingers.paw;
        if paw.left > 0 {
            paw.left -= 1;
            if paw.left == 0 {
                (paw.aim, paw.turn) = (None, None);
            }
        }
        hands
    }

    /// Умный прицел: куда попадёт лапа за этим пальцем.
    fn aim_paw(&mut self) {
        let builds = self.tool == Tool::Build;
        let paw = &self.fingers.paw;
        let tap = self.under(paw.at);
        let (mut is_loose, mut is_spent) = (paw.is_loose, paw.is_spent);
        if let Some(Aim { cell, .. }) = paw.aim.filter(|aim| aim.goal != Goal::Foe) {
            if builds && paw.left > 0 {
                is_spent = match paw.turn {
                    Some(dir) => self.direction(cell).is_none_or(|now| now == dir),
                    None => !self.world.can_place(cell),
                };
            } else if !builds && !self.world.is_diggable(cell) {
                is_loose = false;
            }
        }
        let fresh = paw.fresh.saturating_sub(1);
        // Пальцем в летящую звёздочку не попасть: её отбивает свежий тап куда угодно. Землю и
        // стройку этот тап уже не трогает.
        let star = (fresh > 0).then(|| self.star_near(tap)).flatten();
        let has_parried = paw.has_parried || star.is_some();
        let waits = builds && is_spent && paw.left == 0;
        let mut turn = None;
        let aim = if let Some(at) = star {
            let (x, y) = cell_of(at);
            let (cell, goal) = (Cell { x, y }, Goal::Foe);
            Some(Aim { cell, at, goal })
        } else if has_parried || waits {
            None
        } else if builds {
            // Тень рядом — не до стройки: её бьют и со стеной в лапе.
            let foe = self.world.aim_to_strike(tap);
            foe.or_else(|| self.world.aim_to_place(tap))
        } else {
            let turns = |i: usize| self.world.buildings[i].turns();
            let turns = self.pointed().is_some_and(turns);
            let aim = self.world.aim_to_dig(tap, is_loose);
            // Зеркало поворачивает и лапа с киркой. Крона, которая его заслонила, ему не помеха, и угол двери по пути —
            // тоже: палец лежит на зеркале, а не на них.
            let aim = aim.filter(|aim| !turns || aim.goal == Goal::Foe);
            let (x, y) = cell_of(tap);
            aim.or_else(|| turns.then(|| Aim::at(Cell { x, y })))
        };
        if let Some(Aim { cell, .. }) = aim.filter(|aim| aim.goal == Goal::Cell) {
            turn = self.next_direction(cell);
        }
        let paw = &mut self.fingers.paw;
        (paw.aim, paw.turn, paw.fresh) = (aim, turn, fresh);
        (paw.is_loose, paw.is_spent) = (is_loose, is_spent);
        paw.has_parried = has_parried;
    }

    /// Как стоит постройка, которая крутится.
    fn direction(&self, cell: Cell) -> Option<u8> {
        let i = self.world.building_at(cell)?;
        let turns = self.world.buildings[i].turns();
        turns.then(|| self.world.beams.placed()[i].dir)
    }

    fn next_direction(&self, cell: Cell) -> Option<u8> {
        let now = self.direction(cell)?;
        let i = self.world.building_at(cell)?;
        Some((now + 1) % self.world.buildings[i].positions())
    }

    /// Места джойстика и кнопок, которые сейчас на экране.
    pub(super) fn pad_areas(&self) -> Vec<Area> {
        if !self.by_touch() {
            return Vec::new();
        }
        let keys = Key::ALL.into_iter().filter(|&key| self.has_key(key));
        let rounds = keys.map(|key| self.pad.key(key)).chain([self.pad.stick]);
        let areas = rounds.map(|Round { x, y, r }| [x - r, y - r, 2 * r, 2 * r]);
        areas.collect()
    }

    pub(super) fn draw_pad(&self, canvas: &mut Canvas) {
        let alpha = (self.fingers.shown() * (1. - self.stars_over())) as f32;
        if alpha <= 0. || self.world.hero.is_dead() {
            return;
        }
        let held = self.fingers.has(Hold::Stick);
        self.pad.draw_stick(canvas, self.fingers.tilt, held, alpha);
        for key in Key::ALL {
            if self.has_key(key) {
                self.pad.draw_key(canvas, key, &self.look(key), alpha);
            }
        }
        self.draw_calls(canvas);
    }

    fn look(&self, key: Key) -> Look {
        let builds = self.tool == Tool::Build;
        let charge = self.world.charge();
        let held = self.world.bag.selected_stack().item;
        let done = self.world.key.progress();
        let holds = || {
            let target = self.target();
            target.is_some_and(|target| words::is_held(&self.world, target.deed))
        };
        let words = match key {
            Key::Jump => "прыжок",
            Key::Run => "бег",
            Key::Use if done > 0. || holds() => "держи",
            Key::Use => "действие",
            Key::Build if !builds => "копать",
            Key::Build => match self.world.catalog.item(held).place {
                _ if self.world.hero.is_cured_by(held) => "съесть",
                Place::Throw(_) => "бросить",
                Place::Wave(Form::Bird) => "лететь",
                Place::Wave(_) => "выпить",
                _ => "строить",
            },
            Key::Take => "забрать",
            Key::Pulse => self.pulse_name(),
            Key::Bag => "рюкзак",
            Key::Diary => "журнал",
            Key::Menu => "меню",
            Key::Fly => "полёт",
            Key::Rocket => "ракета",
            Key::Call if self.is_called() => "я тут!",
            Key::Call => "где вы?",
            Key::Chat => "чат",
        };
        Look {
            on: match key {
                Key::Run => self.fingers.runs,
                Key::Fly => self.world.hero.flying,
                Key::Build => builds,
                Key::Call => self.is_called(),
                _ => self.fingers.presses(key),
            },
            words: self.lang.text(words),
            done: match key {
                Key::Pulse => Some(charge).filter(|&charge| charge < 1.),
                Key::Use => Some(done).filter(|&done| done > 0.),
                _ => None,
            },
        }
    }

    /// Пока палец на мире: докуда достаёт лапа, что она возьмёт и куда повернётся постройка.
    pub(super) fn draw_reach(&self, canvas: &mut Canvas) {
        if let Some((cell, _)) = self.fingers.miss {
            self.draw_no(canvas, cell);
        }
        let paw = &self.fingers.paw;
        if !paw.works() {
            return;
        }
        let builds = self.tool == Tool::Build || paw.turn.is_some();
        let color = match paw.aim {
            Some(aim) if aim.goal == Goal::Foe => pad::FOE,
            _ if builds => pad::BUILD,
            _ => pad::DIG,
        };
        let hero = self.world.hero.position;
        let middle = self.onto((hero.x as i32, hero.y as i32));
        let share = if paw.aim.is_some() { 0.3 } else { 0.55 };
        canvas.ring(middle, self.grown(REACH as i32), color, share);
        let Some(Aim { cell, goal, .. }) = paw.aim else {
            return;
        };
        let cell = match goal {
            Goal::Plant(number) => {
                let (x, y) = cell_of(self.world.plants[number].root);
                (x, y - 1)
            }
            _ => (cell.x, cell.y),
        };
        // Сколько раскопано, видно в самом мире, а у ствола полосы там нет.
        let done = match goal {
            Goal::Plant(_) if !builds => self.world.paws.progress,
            _ => 0.,
        };
        let (x, y) = self.mark(canvas, cell, color, done);
        let side = self.grown(SIZE);
        canvas.border(x - 1, y - 1, side + 2, side + 2, color);
        if let Some(dir) = paw.turn {
            let building = self.world.building_at(Cell {
                x: cell.0,
                y: cell.1,
            });
            let steps = building.map_or(4, |i| self.world.buildings[i].positions());
            let turn = f32::from(dir) / f32::from(steps);
            canvas.pointer((x + side / 2, y + side / 2), turn, color);
        }
    }
}
