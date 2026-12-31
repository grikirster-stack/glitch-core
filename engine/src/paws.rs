//! Лапы героя: копка, стройка, обшивка, вода в ведре, снежные горки, двери и еда
//! (_pointer_actions и всё, что она зовёт, из scripts/entities/player.gd).
//!
//! Врага и растение под курсором проверяют раньше копки, поворот постройки — раньше
//! стройки: это другие системы. Своих вещей они ждут событием Event::Foreign.

use crate::body::{cell_of, center, Ray, Space, Walker, TILE, UNBREAKABLE};
use crate::catalog::{balance, pick_speed, Bucket, Catalog, Item, Place, Tile};
use crate::cells::{Cells, WATER_FULL};
use crate::hero::{Hero, Traits, SIZE};
use crate::inventory::{Inventory, Stack};
use crate::math::Vec2;
use crate::state::State;
use crate::terrain::{HEIGHT, WIDTH};
use alloc::vec::Vec;

/// Дальше от середины героя лапы не достают.
pub const REACH: f64 = 5.6 * 16.;
pub(crate) const WATER_REACH: f64 = REACH + 8.;
/// Секунды между блоками, пока кнопка зажата.
const PLACE_GAP: f64 = 0.16;
/// Сколько секунд горит красный крест на недоступной клетке (Player.DIG_DENIED_TIME).
const DIG_DENIED_TIME: f64 = 0.3;
/// Быстрее самой мягкой клетки лапы не копают.
const SOFTEST: f64 = 0.15;
/// Удар слышно через каждую такую долю раскопанной клетки.
const STRIKE: f64 = 0.35;
/// Копка шумит сильнее бега.
const DIG_NOISE: f64 = 46.;
/// Вода, вылитая на лаву, ложится сверху, если лавы над клеткой не больше.
const LAVA_DEPTH: usize = 8;
/// На столько клеток выше полного пруда ещё находится место для воды.
const POUR_UP: i32 = 4;

pub type Cell = (i32, i32);

/// Мышь или палец на этом шаге.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct Hands {
    /// Точка мира под курсором.
    pub at: Vec2,
    pub dig: bool,
    /// Поставить или применить вещь из лапы.
    pub place: bool,
}

/// Почему ничего не вышло. Слова для игрока подбирает клиент.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub enum Refusal {
    Far,
    Busy,
    /// Клетка налезает на самого героя.
    Hero,
    /// Фундамент Мурграда или чужое хозяйство.
    Guarded,
    /// Во дворе соседа по ярмарке не строят.
    Yard,
    /// Решётку ставят только на вентиляцию.
    NoVent,
    NotSnow,
    NotWater,
    /// Лаву не зачерпнуть.
    Lava,
    /// Воды на донышке.
    Shallow,
    /// Воду некуда вылить.
    NoRoom,
    /// Здоровье полное, есть незачем.
    Full,
    /// Лапа упёрлась в другую клетку.
    Blocked,
    /// В клетке вода чужого пруда: её саму, дно и стенки лапы не трогают. Чей он, знает мир.
    Pond,
}

/// Что случилось за шаг. По событиям играют звук и искры, кладут вещи на землю
/// и ведут счёт добычи.
#[derive(Clone, Copy, Debug, PartialEq, State)]
pub enum Event {
    /// Клетка держится, от неё летит крошка.
    Struck {
        cell: Cell,
        tile: Tile,
    },
    Broken {
        cell: Cell,
        tile: Tile,
    },
    /// С клетки сняли фон.
    Stripped {
        cell: Cell,
    },
    Dropped {
        stack: Stack,
        at: Vec2,
    },
    /// Вещь из лапы сработала: блок встал, вода вылита, плод съеден.
    Used {
        cell: Cell,
        item: Item,
    },
    /// Вещь применяет другая система: постройка, семечко, зелье, бросок.
    Foreign {
        cell: Cell,
        item: Item,
    },
    /// Под курсором постройка, которая крутится. Вещь в лапе тогда ни при чём.
    Turned {
        cell: Cell,
    },
    /// Кнопку на ней ещё держат: крутиться она больше не станет, но щёлкает.
    Clicked {
        cell: Cell,
    },
    /// Вода из ведра смыла здесь кляксу.
    Rinsed {
        cell: Cell,
    },
    Refused {
        cell: Cell,
        why: Refusal,
    },
}

/// Мир под лапами. Чего не видно по клеткам, отвечают замыкания.
pub struct Land<'a> {
    /// В мастерской разрушают клетку в одно касание.
    pub workshop: bool,
    /// Строят без расхода запаса, и добычи не бывает: так в мастерской и в новом мире котёнка.
    pub free: bool,
    pub catalog: &'a Catalog,
    pub cells: &'a mut Cells,
    /// Фон клеток, 0 — фона нет. Код — из Place::Sheath.
    pub sheath: &'a mut [u8],
    /// Стоит ли в клетке постройка.
    pub built: &'a dyn Fn(i32, i32) -> bool,
    /// Крутится ли она.
    pub turns: &'a dyn Fn(i32, i32) -> bool,
    /// Нельзя ли здесь копать.
    pub guarded: &'a dyn Fn(i32, i32) -> bool,
    /// Двор ли это соседа по ярмарке.
    pub yard: &'a dyn Fn(i32, i32) -> bool,
    pub vent: &'a dyn Fn(i32, i32) -> bool,
    /// Ждёт ли здесь воды клякса.
    pub soiled: &'a dyn Fn(i32, i32) -> bool,
    /// Чужой ли тут пруд.
    pub pond: &'a dyn Fn(&Cells, i32, i32) -> bool,
}

impl Land<'_> {
    pub fn space(&self) -> Space<'_> {
        Space {
            catalog: self.catalog,
            tiles: self.cells.tiles(),
        }
    }

    pub fn tile(&self, (x, y): Cell) -> Tile {
        Tile(self.cells.tile(x, y))
    }

    fn set(&mut self, (x, y): Cell, tile: Tile) {
        self.cells.set_tile(x, y, tile.0);
    }

    fn sheath_at(&mut self, cell: Cell) -> Option<&mut u8> {
        inside(cell).then(|| &mut self.sheath[cell.1 as usize * WIDTH + cell.0 as usize])
    }

    pub fn can_dig(&self, cell: Cell) -> bool {
        breaks(&self.space(), cell) && (self.workshop || !(self.guarded)(cell.0, cell.1))
    }

    /// Какую клетку копнёт лапа, протянутая к точке at.
    pub fn dig_target(&self, hero: &Hero, at: Vec2) -> Option<Cell> {
        let hit = first_hit(&self.space(), hero, at, self.built)?;
        self.can_dig(hit).then_some(hit)
    }

    /// Можно ли занять клетку вещью из лапы. Чужой пруд не засыпать.
    fn vacant(&self, hero: &Hero, cell: Cell) -> Result<(), Refusal> {
        vacant(&self.space(), hero, cell, self.built)?;
        if self.is_shut(cell) {
            return Err(Refusal::Pond);
        }
        Ok(())
    }

    /// Чужой ли пруд в этой клетке.
    fn is_shut(&self, (x, y): Cell) -> bool {
        (self.pond)(self.cells, x, y)
    }

    /// Вода чужого пруда, которую держит эта клетка: она его дно или стенка. Клетки над водой ничьи.
    fn shut_beside(&self, (x, y): Cell) -> Option<Cell> {
        let sides = [(x, y - 1), (x - 1, y), (x + 1, y)];
        sides.into_iter().find(|&side| self.is_shut(side))
    }

    /// Роняет стебли и шляпки, оставшиеся без опоры. Возвращает клетки стеблей:
    /// в обычной игре каждая даёт бревно.
    fn fell(&mut self, cell: Cell, old: Tile) -> Vec<Cell> {
        let mut logs = Vec::new();
        for cell in floating_near(&self.space(), cell, old) {
            if !self.free && self.tile(cell) == Tile::TREE {
                logs.push(cell);
            }
            self.set(cell, Tile::AIR);
        }
        logs
    }
}

#[derive(Clone, Debug, Default, State)]
pub struct Paws {
    /// Что копнёт кнопка, если нажать её сейчас.
    pub aim: Option<Cell>,
    /// Клетка, которую копают, и её раскопанная доля.
    pub target: Option<Cell>,
    pub progress: f64,
    /// События последнего шага.
    pub events: Vec<Event>,
    /// Сколько ждать следующего блока. Ноль — кнопка отпущена.
    pause: f64,
    /// Через сколько секунд лапы снова бросят звёздочку.
    pub(crate) throw: f64,
    digging: bool,
    /// Это нажатие уже копает или рубит: Большого Мура, который подошёл под лапу, оно не обидит.
    pub(crate) works: bool,
    /// В мастерской задержка общая для всего нажатия, даже если навести на другой блок.
    dig_pause: f64,
    /// Клетку помним и после угасания креста, пока кнопка зажата.
    blocked: Option<Cell>,
    denied_left: f64,
}

impl Paws {
    /// Крест над нажатой клеткой и сколько секунд ему ещё гореть.
    pub fn denied(&self) -> Option<(Cell, f64)> {
        let cell = self.blocked?;
        (self.denied_left > 0. && cell.0 >= 0).then_some((cell, self.denied_left))
    }

    /// Клетка, которую сейчас копают, и её раскопанная доля.
    pub fn digs(&self) -> Option<(Cell, f64)> {
        let cell = self.target.filter(|_| self.progress > 0.)?;
        Some((cell, self.progress))
    }

    /// В Player._pointer_actions отсчёт идёт и при ударе или рубке вместо копки.
    fn point(&mut self, land: &Land, hero: &Hero, at: Vec2, dt: f64) {
        self.events.clear();
        self.aim = land.dig_target(hero, at);
        self.denied_left = (self.denied_left - dt).max(0.);
        self.dig_pause = (self.dig_pause - dt).max(0.);
    }

    /// Один шаг игры. Зовётся после хода героя.
    pub fn step(
        &mut self,
        land: &mut Land,
        hero: &mut Hero,
        bag: &mut Inventory,
        traits: &Traits,
        hands: Hands,
        dt: f64,
    ) {
        self.point(land, hero, hands.at, dt);
        let cell = cell_of(hands.at);
        let near = hands.at.distance_to(hero.position) <= REACH;
        if hands.dig {
            self.dig(land, bag, traits, cell, near, dt);
            if self.aim.is_some() && !land.workshop {
                hero.make_noise(DIG_NOISE);
            }
        } else {
            self.dig_pause = 0.;
            self.progress = 0.;
            self.target = None;
            self.works = false;
        }
        self.digging = hands.dig;
        self.throw = (self.throw - dt).max(0.);
        if !hands.place {
            self.pause = 0.;
            return;
        }
        let fresh = self.pause == 0.;
        let item = bag.selected_stack().item;
        let def = land.catalog.item(item);
        let anywhere = matches!(def.place, Place::Throw(_) | Place::Wave(_));
        let anywhere = anywhere || hero.is_cured_by(item);
        let bites = def.food > 0.;
        self.pause -= dt;
        if anywhere {
            // Бросок, зелье и «Расколдунчик» клетки не ждут. Одно нажатие — одна вещь.
            self.pause = PLACE_GAP;
            if fresh {
                self.events.push(Event::Foreign { cell, item });
            }
        } else if hero.is_shaped() {
            // Мышке, улитке и мячику блок не поставить, а плод съесть можно.
            self.pause = PLACE_GAP;
            let meal = (fresh && bites).then(|| self.apply(land, hero, bag, traits, cell, true));
            if let Some(Err(why)) = meal {
                self.refuse(cell, why);
            }
        } else if self.pause <= 0. && near {
            self.pause = PLACE_GAP;
            if (land.yard)(cell.0, cell.1) {
                if fresh {
                    self.refuse(cell, Refusal::Yard);
                }
                return;
            }
            if (land.turns)(cell.0, cell.1) {
                // Одно нажатие — один поворот.
                self.events.push(if fresh {
                    Event::Turned { cell }
                } else {
                    Event::Clicked { cell }
                });
                return;
            }
            match self.apply(land, hero, bag, traits, cell, fresh) {
                // Пока кнопка зажата, отказ не повторяют.
                Err(why) if fresh => self.refuse(cell, why),
                _ => {}
            }
        } else if fresh && !near {
            self.pause = PLACE_GAP;
            // Лепесток не требует свободной клетки. Вблизи сначала крутим постройку.
            if crate::world::LightThread::from_petal(item).is_some() {
                self.events.push(Event::Foreign { cell, item });
            } else {
                self.refuse(cell, Refusal::Far);
            }
        }
    }

    /// Лапы заняты растением: оно ближе земли за ним. `done` — какая доля уже срублена.
    pub fn chop(&mut self, land: &Land, hero: &Hero, at: Vec2, done: f64, dt: f64) {
        self.point(land, hero, at, dt);
        self.progress = done;
        (self.digging, self.works) = (true, true);
    }

    /// Лапы бьют врага. Клетка под ним копаться не начнёт, а начатая подождёт.
    pub fn strike(&mut self, land: &Land, hero: &Hero, at: Vec2, dt: f64) {
        self.point(land, hero, at, dt);
        self.digging = true;
    }

    /// Мир закрыло окно: копка и стройка начнутся с нового нажатия.
    pub fn release(&mut self) {
        *self = Self {
            events: core::mem::take(&mut self.events),
            blocked: self.blocked,
            denied_left: self.denied_left,
            throw: self.throw,
            ..Self::default()
        };
        self.events.clear();
    }

    /// Правую кнопку не отпускали.
    pub(crate) fn is_holding(&self) -> bool {
        self.pause > 0.
    }

    /// Правая кнопка зажата, а лапы заняты: потом это будет не новое нажатие.
    pub(crate) fn hold(&mut self, placing: bool) {
        self.pause = if placing { PLACE_GAP } else { 0. };
    }

    fn refuse(&mut self, cell: Cell, why: Refusal) {
        self.events.push(Event::Refused { cell, why });
    }

    fn drop(&mut self, item: Item, at: Vec2) {
        let stack = Stack::new(item, 1);
        self.events.push(Event::Dropped { stack, at });
    }

    fn dig(
        &mut self,
        land: &mut Land,
        bag: &Inventory,
        traits: &Traits,
        cell: Cell,
        near: bool,
        dt: f64,
    ) {
        let fresh = !self.digging;
        let solid = land.catalog.tile(land.tile(cell)).solid;
        if solid && self.aim != Some(cell) && (fresh || self.blocked != Some(cell)) {
            self.blocked = Some(cell);
            self.denied_left = DIG_DENIED_TIME;
            self.refuse(cell, Refusal::Blocked);
        }
        if fresh && near && !land.workshop && (land.guarded)(cell.0, cell.1) {
            self.refuse(cell, Refusal::Guarded);
        }
        let Some(aim) = self.aim else {
            self.progress = 0.;
            if near && fresh && bag.selected_stack().is_empty() {
                self.strip(land, cell);
            }
            return;
        };
        self.works = true;
        if self.target != Some(aim) {
            self.target = Some(aim);
            self.progress = 0.;
        }
        let tile = land.tile(aim);
        if land.workshop {
            self.progress = 0.;
            if self.dig_pause <= 0. {
                self.dig_pause = balance::CREATIVE_DIG_GAP;
                self.shatter(land, aim, tile);
            }
            return;
        }
        let tired = if traits.exhausted {
            balance::FATIGUE_SLOW
        } else {
            1.
        };
        let speed = tired * traits.dig * pick_speed(bag.pick_tier());
        self.progress += dt / land.catalog.tile(tile).hard.max(SOFTEST) * speed;
        if self.progress % STRIKE < dt {
            self.events.push(Event::Struck { cell: aim, tile });
        }
        if self.progress >= 1. {
            self.progress = 0.;
            self.shatter(land, aim, tile);
        }
    }

    fn shatter(&mut self, land: &mut Land, cell: Cell, tile: Tile) {
        if let Some(water) = land.shut_beside(cell) {
            return self.refuse(water, Refusal::Pond);
        }
        let loot = land.catalog.drop(tile);
        land.set(cell, Tile::AIR);
        for log in land.fell(cell, tile) {
            self.drop(Item::LOG, center(log));
        }
        self.events.push(Event::Broken { cell, tile });
        if !land.free && loot != Item::NONE {
            self.drop(loot, center(cell));
        }
    }

    /// Пустая лапа снимает с клетки фон.
    fn strip(&mut self, land: &mut Land, cell: Cell) {
        let Some(sheath) = land.sheath_at(cell).filter(|code| **code != 0) else {
            return;
        };
        let item = match core::mem::take(sheath) {
            2 => Item::PLANK_WALL,
            3 => Item::BARK_HOLLOW,
            _ => Item::SHEATH,
        };
        self.events.push(Event::Stripped { cell });
        // В мастерской снятый фон падает и так: это правило Godot.
        if land.workshop || !land.free {
            self.drop(item, center(cell));
        }
    }

    /// Применяет вещь из лапы к клетке. Блоки ставятся и дальше, пока кнопка зажата,
    /// остальное — по одному на нажатие.
    fn apply(
        &mut self,
        land: &mut Land,
        hero: &mut Hero,
        bag: &mut Inventory,
        traits: &Traits,
        cell: Cell,
        fresh: bool,
    ) -> Result<(), Refusal> {
        let Stack { item, count, .. } = bag.selected_stack();
        let def = land.catalog.item(item);
        match def.place {
            _ if count == 0 => return Ok(()),
            _ if def.food > 0. => {
                if !fresh {
                    return Ok(());
                }
                let cheers = balance::FATIGUE_FOOD.iter();
                let mut cheers = cheers.filter(|(food, _)| *food == item);
                let cheer = cheers.next().map_or(0., |&(_, cheer)| cheer);
                hero.eat(def.food, cheer, traits).ok_or(Refusal::Full)?;
                bag.spend_held();
            }
            Place::Tile(tile) => {
                land.vacant(hero, cell)?;
                if tile == Tile::VENT_GRATE && !(land.vent)(cell.0, cell.1) {
                    self.refuse(cell, Refusal::NoVent);
                    return Ok(());
                }
                land.set(cell, tile);
                if !land.free {
                    bag.spend_held();
                }
            }
            Place::Sheath(code) => {
                land.vacant(hero, cell)?;
                let Some(sheath) = land.sheath_at(cell).filter(|code| **code == 0) else {
                    self.refuse(cell, Refusal::Busy);
                    return Ok(());
                };
                *sheath = code;
                if !land.free {
                    bag.spend_held();
                }
            }
            _ if !fresh => return Ok(()),
            Place::Shaper => shape_snow(land, hero, cell)?,
            Place::Bucket(Bucket::Empty) => {
                scoop(land, hero, cell, WATER_FULL.into())?;
                self.swap_held(land, hero, bag, Item::BUCKET_WATER);
            }
            Place::Flask => {
                scoop(land, hero, cell, balance::FLASK_WATER)?;
                self.swap_held(land, hero, bag, Item::FLASK_WATER);
            }
            Place::Bucket(Bucket::Water) => {
                if far(hero, cell, WATER_REACH) {
                    return Err(Refusal::Far);
                } else if (land.soiled)(cell.0, cell.1) && is_open(&land.space(), hero, cell) {
                    self.swap_held(land, hero, bag, Item::BUCKET);
                    self.events.push(Event::Rinsed { cell });
                    return Ok(());
                }
                let (x, y) = pour_cell(land.cells, cell, land.built).ok_or(Refusal::NoRoom)?;
                land.cells.pour(x, y, WATER_FULL.into());
                self.swap_held(land, hero, bag, Item::BUCKET);
            }
            // Есть ли тут пруд, знает мир.
            Place::Bucket(Bucket::Fish) if far(hero, cell, WATER_REACH) => {
                return Err(Refusal::Far);
            }
            place => {
                if matches!(place, Place::Machine(_)) {
                    land.vacant(hero, cell)?;
                }
                self.events.push(Event::Foreign { cell, item });
                return Ok(());
            }
        }
        self.events.push(Event::Used { cell, item });
        Ok(())
    }

    /// Ведро в лапе сменилось. Новое ложится в рюкзак, а если он полон — под ноги.
    fn swap_held(&mut self, land: &Land, hero: &Hero, bag: &mut Inventory, to: Item) {
        bag.spend_held();
        let left = bag.add(land.catalog, Stack::new(to, 1));
        if !left.is_empty() {
            self.drop(to, hero.position);
        }
    }
}

/// Снежный блок → горка ◢ → горка ◣ → полублок → снова блок.
fn shape_snow(land: &mut Land, hero: &Hero, cell: Cell) -> Result<(), Refusal> {
    if far(hero, cell, REACH) {
        return Err(Refusal::Far);
    }
    let before = land.tile(cell);
    let taken = (land.built)(cell.0, cell.1) || (land.guarded)(cell.0, cell.1);
    let shape = land.catalog.shape_next(before).filter(|_| !taken);
    land.set(cell, shape.ok_or(Refusal::NotSnow)?);
    if land.space().blocked(Walker::Hero, hero.position, SIZE) {
        land.set(cell, before);
        return Err(Refusal::Hero);
    }
    Ok(())
}

fn scoop(land: &mut Land, hero: &Hero, cell: Cell, amount: i32) -> Result<(), Refusal> {
    if far(hero, cell, WATER_REACH) {
        return Err(Refusal::Far);
    }
    match land.tile(cell) {
        Tile::LAVA => Err(Refusal::Lava),
        Tile::WATER if land.is_shut(cell) => Err(Refusal::Pond),
        Tile::WATER if land.cells.scoop(cell.0, cell.1, amount) > 0 => Ok(()),
        Tile::WATER => Err(Refusal::Shallow),
        _ => Err(Refusal::NotWater),
    }
}

/// Берут ли клетку когти: она не пуста и не слишком крепка.
pub(crate) fn breaks(space: &Space, (x, y): Cell) -> bool {
    let tile = space.tile(x, y);
    let solid = tile != Tile::AIR && !tile.is_liquid();
    solid && space.catalog.tile(tile).hard <= UNBREAKABLE
}

/// До чего дотянется лапа, протянутая к точке at. Сквозь стену не копают: это первая преграда
/// по дороге.
pub(crate) fn first_hit(
    space: &Space,
    hero: &Hero,
    at: Vec2,
    built: impl Fn(i32, i32) -> bool,
) -> Option<Cell> {
    if !at.x.is_finite() || !at.y.is_finite() {
        return None;
    }
    // От середины клетки героя: луч от самих лап цеплял бы пол.
    let from = center(cell_of(hero.position));
    let to = from + (at - from).limit_length(REACH + 2. * TILE);
    let hit = space.first_on_ray(Ray::Dig, from, to, built)?;
    (!far(hero, hit, REACH)).then_some(hit)
}

/// Можно ли занять клетку вещью из лапы.
pub(crate) fn vacant(
    space: &Space,
    hero: &Hero,
    cell: Cell,
    built: impl Fn(i32, i32) -> bool,
) -> Result<(), Refusal> {
    let tile = space.tile(cell.0, cell.1);
    if !inside(cell) || far(hero, cell, REACH) {
        Err(Refusal::Far)
    } else if tile != Tile::AIR && !tile.is_liquid() || built(cell.0, cell.1) {
        Err(Refusal::Busy)
    } else if covers(cell, hero) {
        Err(Refusal::Hero)
    } else {
        Ok(())
    }
}

/// Куда выльется ведро: в саму клетку или в свободную над ней.
pub(crate) fn pour_cell(
    cells: &Cells,
    (x, mut y): Cell,
    built: impl Fn(i32, i32) -> bool,
) -> Option<Cell> {
    for _ in 0..LAVA_DEPTH {
        if Tile(cells.tile(x, y)) == Tile::LAVA {
            y -= 1;
        }
    }
    for cell in (0..POUR_UP).map(|k| (x, y - k)) {
        let open = matches!(Tile(cells.tile(cell.0, cell.1)), Tile::AIR | Tile::WATER);
        if !inside(cell) || !open || built(cell.0, cell.1) {
            return None;
        }
        if cells.water_at(cell.0, cell.1) < WATER_FULL {
            return Some(cell);
        }
    }
    None
}

pub(crate) fn inside((x, y): Cell) -> bool {
    (0..WIDTH as i32).contains(&x) && (0..HEIGHT as i32).contains(&y)
}

/// Нет ли между котиком и клеткой стены: сквозь неё воду не вылить.
pub(crate) fn is_open(space: &Space, hero: &Hero, cell: Cell) -> bool {
    let wall = space.first_on_ray(Ray::Sight, hero.position, center(cell), |_, _| false);
    wall.is_none_or(|wall| wall == cell)
}

pub(crate) fn far(hero: &Hero, cell: Cell, reach: f64) -> bool {
    center(cell).distance_to(hero.position) > reach
}

/// Стволы и кроны, потерявшие опору, если копнули дерево или землю под ним. В игре они дают
/// брёвна, в редакторе их клетки войдут в историю мазка.
pub(crate) fn floating_near(space: &Space<'_>, (x, y): Cell, old: Tile) -> Vec<Cell> {
    if wooden(old) || wooden(space.tile(x, y - 1)) {
        floating(space, (x, y))
    } else {
        Vec::new()
    }
}

/// Стволы и кроны без опоры вокруг клетки.
pub(crate) fn floating(space: &Space<'_>, (x, y): Cell) -> Vec<Cell> {
    let region = (x - 10..=x + 10).flat_map(|x| (y - 18..=y + 2).map(move |y| (x, y)));
    let mut trees: Vec<Cell> = region
        .filter(|&cell| inside(cell) && wooden(space.tile(cell.0, cell.1)))
        .collect();
    let rooted = |&(x, y): &Cell| space.def(x, y + 1).solid;
    let mut held: Vec<Cell> = trees.iter().copied().filter(rooted).collect();
    let mut next = 0;
    while let Some(&(x, y)) = held.get(next) {
        next += 1;
        for side in [(x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)] {
            if trees.contains(&side) && !held.contains(&side) {
                held.push(side);
            }
        }
    }
    trees.retain(|c| !held.contains(c));
    trees
}

fn wooden(tile: Tile) -> bool {
    matches!(tile, Tile::TREE | Tile::LEAVES)
}

/// Налезает ли клетка на героя. Касание не в счёт.
pub(crate) fn covers((x, y): Cell, hero: &Hero) -> bool {
    let corner = Vec2::new(f64::from(x) * TILE, f64::from(y) * TILE);
    hero.touches(corner, TILE as f32)
}
