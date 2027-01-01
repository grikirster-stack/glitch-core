//! Умный прицел. Клетка на экране телефона — около трёх миллиметров, палец её закрывает,
//! поэтому попадать точно в неё не нужно. Правила — `dig_target` и `place_target` из
//! scripts/ui/touch_controls.gd, а для стика геймпада — `aim` из scripts/core/game_pad.gd.
//! Здесь же предпросмотр стройки (scripts/ui/build_fx.gd): что встанет из лапы и куда пойдёт луч.

use super::{giant, Building, GameWorld};
use crate::{
    beams::STEPS,
    body::{cell_of, center, Space, TILE},
    catalog::{balance::BEAM_LEN, Bucket, Item, Machine, Place, Slope, Tile},
    hero,
    math::Vec2,
    paws::{
        breaks, far, first_hit, inside, is_open, pour_cell, vacant, Refusal, REACH, WATER_REACH,
    },
    worldgen::{Cell, PlantKind},
};
use alloc::vec::Vec;

/// Палец мимо клетки не дальше стольких точек всё равно копает её (`AIM_SLOP`).
const SLOP: f64 = 12.0;
/// Врага не дальше стольких точек от пальца бьют, а не копают за ним (`PHANTOM_GRAB`).
const GRAB: f64 = 26.0;
/// До середины колечка червя палец не достаёт ещё на столько.
const WORM_HALF: f64 = 8.0;
/// Шаг луча, которым ищут место для вещи из лапы (`RAY_STEP`).
const RAY_STEP: f64 = 3.0;
/// Мёртвая зона стика и где стоит прицел: чуть наклонил — соседняя клетка, до упора — край
/// досягаемости (`DEAD`, `AIM_NEAR`, `AIM_FAR`).
const STICK_DEAD: f64 = 0.28;
const STICK_NEAR: f64 = 16.0;
const STICK_FAR: f64 = REACH - 4.0;
/// Тень не дальше тридцати пяти градусов от прицела удар берёт в него целиком (`ASSIST_DEG`).
/// Здесь косинус этого угла.
const ASSIST: f64 = 0.819_152_044_288_991_8;
/// Не дальше стольких клеток от котика погасшие лампы показывают, куда светили бы (`AIM_RADIUS`).
const LAMPS: i32 = 6;

/// Что достанет лапа вслед за пальцем.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Aim {
    pub cell: Cell,
    /// Куда её протянуть.
    pub at: Vec2,
    pub goal: Goal,
}

/// По чему попадёт лапа.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Goal {
    Cell,
    /// Тень, птица, ниндзя, дикий червь или сердитый Большой Мур.
    Foe,
    /// Растение под этим номером.
    Plant(usize),
}

/// Что будет с клеткой под прицелом, если нажать сейчас.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Preview {
    /// Встанет ли сюда вещь из лапы, зачерпнёт ли ведро.
    pub fits: bool,
    pub shows: Shows,
    /// Сколько клеток вверх она займёт: ворота и вышки высокие.
    pub tall: i32,
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Shows {
    /// Вещь, которая встанет: блок, постройка, росток.
    Thing(Item),
    /// Форма, которую примет снег.
    Snow(Slope),
    /// Одну рамку: ведро и склянка ничего не ставят.
    Frame,
}

impl Aim {
    /// Лапа тянется к середине клетки.
    pub fn at(cell: Cell) -> Self {
        let at = center((cell.x, cell.y));
        let goal = Goal::Cell;
        Self { cell, at, goal }
    }

    fn point(at: Vec2, goal: Goal) -> Self {
        let (x, y) = cell_of(at);
        let cell = Cell { x, y };
        Self { cell, at, goal }
    }
}

impl GameWorld {
    /// Что ударит, срубит или копнёт лапа, если палец в точке `tap`: врага у пальца, растение под
    /// ним или первую преграду по лучу к нему. Нет и её — с `loose` годится клетка рядом.
    pub fn aim_to_dig(&self, tap: Vec2, loose: bool) -> Option<Aim> {
        if let Some(foe) = self.foe_near(tap) {
            return Some(Aim::point(foe, Goal::Foe));
        }
        if let Some(ring) = self.wild_near(tap) {
            // С лакомством в лапе червя не бьют: его угостит клавиша E.
            return (!self.holds_bait()).then(|| Aim::point(ring, Goal::Foe));
        }
        if let Some(plant) = self.chop_target(tap) {
            return Some(Aim::point(tap, Goal::Plant(plant)));
        }
        let (space, built) = (self.aim_space(), |x, y| self.is_built(x, y));
        let hit = first_hit(&space, &self.hero, tap, built);
        let hit = hit.filter(|&(x, y)| {
            breaks(&space, (x, y)) && (self.is_workshop() || !self.is_protected(x, y))
        });
        if let Some((x, y)) = hit {
            return Some(Aim::at(Cell { x, y }));
        }
        let (x, y) = cell_of(tap);
        // Палец на постройке — не промах мимо клетки: пол под ней он не копает.
        if !loose || built(x, y) {
            return None;
        }
        let around = (-1..=1).flat_map(|dy| (-1..=1).map(move |dx| (x + dx, y + dy)));
        let around = around.filter(|&cell| cell != (x, y) && breaks(&space, cell));
        // Пол лагеря под его же панелью лапа не возьмёт. В Godot палец всё равно на него целился.
        let is_free =
            |&(x, y): &(i32, i32)| self.bell_only || self.is_workshop() || !self.is_protected(x, y);
        let around = around.filter(is_free);
        let near = around.filter(|&cell| !far(&self.hero, cell, REACH));
        let near = near.map(|cell| (gap(tap, cell), cell));
        let near = near.filter(|&(gap, _)| gap <= SLOP);
        // Из равных — последняя: так их обходит игра.
        let best = near.reduce(|best, next| if next.0 <= best.0 { next } else { best });
        best.map(|(_, (x, y))| Aim::at(Cell { x, y }))
    }

    /// Враг у пальца: его бьют, что бы ни было в лапе. Рядом с птицей строят как обычно.
    pub fn aim_to_strike(&self, tap: Vec2) -> Option<Aim> {
        let foe = self.foe_near(tap)?;
        let is_bird = self.birds.iter().any(|bird| bird.position == foe);
        (!is_bird).then(|| Aim::point(foe, Goal::Foe))
    }

    /// Куда встанет вещь из лапы, если палец в точке `tap`: в клетку под ним, а занята она или
    /// далеко — в последнюю свободную по лучу. Постройка, которая крутится, повернётся.
    pub fn aim_to_place(&self, tap: Vec2) -> Option<Aim> {
        let (x, y) = cell_of(tap);
        let (here, near) = (Cell { x, y }, !far(&self.hero, (x, y), REACH));
        let tile = Tile(self.cells.tile(x, y));
        let held = self.bag.selected_stack().item;
        let fits = match self.catalog.item(held).place {
            // Бросок, зелье и «Расколдунчик» клетки не ждут.
            Place::Throw(_) | Place::Wave(_) => return Some(Aim::point(tap, Goal::Cell)),
            _ if self.hero.is_cured_by(held) || super::LightThread::from_petal(held).is_some() => {
                return Some(Aim::point(tap, Goal::Cell))
            }
            Place::Shaper => {
                let snowy = self.catalog.shape_next(tile).is_some();
                near && inside((x, y)) && snowy && !self.is_built(x, y)
            }
            Place::Bucket(bucket) => self.takes_bucket(here, bucket),
            Place::Flask => self.takes_bucket(here, Bucket::Empty),
            Place::Gondola => near,
            _ => {
                let turns = self.building_at(here).map(|i| &self.buildings[i]);
                let turns = near && turns.is_some_and(Building::turns);
                // О клетке призрака котик скажет сам, если она далеко или занята.
                if turns || self.can_place(here) || self.ghost_at(here).is_some() {
                    return Some(Aim::at(here));
                }
                return self.room_towards(tap).map(Aim::at);
            }
        };
        fits.then(|| Aim::at(here))
    }

    /// Призрак того, что в лапе. Вещь, которой бросаются или мажутся, ничего не ставит, а у клетки с
    /// постройкой и у призрака схемы свой вид.
    pub fn preview(&self, cell: Cell) -> Option<Preview> {
        let Cell { x, y } = cell;
        if self.hero.is_shaped() || self.is_built(x, y) || self.ghost_at(cell).is_some() {
            return None;
        }
        let item = self.bag.selected_stack().item;
        let is_near = inside((x, y)) && !far(&self.hero, (x, y), REACH);
        let place = self.catalog.item(item).place;
        let (shows, fits) = match place {
            Place::Throw(_) | Place::Wave(_) => return None,
            Place::Shaper => {
                let next = self.catalog.shape_next(Tile(self.cells.tile(x, y)));
                let shape = next.map(|tile| Shows::Snow(self.catalog.tile(tile).slope));
                let is_free = !self.is_protected(x, y);
                (
                    shape.unwrap_or(Shows::Frame),
                    is_near && is_free && next.is_some(),
                )
            }
            Place::Bucket(bucket) => (Shows::Frame, self.takes_bucket(cell, bucket)),
            Place::Flask => (Shows::Frame, self.takes_bucket(cell, Bucket::Empty)),
            Place::Tile(tile) => {
                let has_vent = tile != Tile::VENT_GRATE || self.land.vents.contains(&cell);
                (Shows::Thing(item), has_vent && self.can_place(cell))
            }
            Place::Sheath(_) => {
                let is_bare = || self.backs[super::index(cell)] == 0;
                (Shows::Thing(item), self.can_place(cell) && is_bare())
            }
            Place::Machine(_) => (
                Shows::Thing(item),
                self.can_place(cell) && self.fits(item, cell),
            ),
            Place::Gondola => (Shows::Thing(item), self.can_hang(cell)),
            Place::None => {
                let kind = PlantKind::from_seed(item)?;
                (
                    Shows::Thing(item),
                    is_near && self.can_sow(kind, cell).is_ok(),
                )
            }
        };
        // Двор соседа по ярмарке — его хозяйство.
        let fits = fits && self.yard_at(cell).is_none();
        let tall = match place {
            Place::Machine(kind) => kind.height(),
            _ => 1,
        };
        Some(Preview { fits, shows, tall })
    }

    /// Горелки и коллекторы рядом с котиком, которые сейчас не светят, и куда смотрит их носик: покрутил —
    /// видно, куда луч придёт, ещё до топлива.
    pub fn dark_lamps(&self) -> impl Iterator<Item = (Cell, u8)> + '_ {
        let (x, y) = cell_of(self.hero.position);
        let lamps = self.buildings.iter().enumerate().filter(move |(i, lamp)| {
            let is_near = (lamp.cell.x - x).abs().max((lamp.cell.y - y).abs()) <= LAMPS;
            let shines = matches!(lamp.kind, Machine::Burner | Machine::Collector);
            is_near && shines && self.beams.is_dark(*i)
        });
        lamps.map(|(i, lamp)| (lamp.cell, self.beams.placed()[i].dir))
    }

    /// Дорога луча из этой клетки: воздух до первой преграды и постройка, в которую он упрётся.
    pub fn beam_path(&self, from: Cell, dir: u8) -> (Vec<Cell>, Option<Cell>) {
        let (right, down) = STEPS[usize::from(dir & 7)];
        let mut air = Vec::new();
        for step in 1..=BEAM_LEN {
            let (x, y) = (from.x + right * step, from.y + down * step);
            let cell = Cell { x, y };
            if self.is_built(x, y) {
                return (air, Some(cell));
            } else if !inside((x, y)) || self.cells.tile(x, y) != Tile::AIR.0 {
                break;
            }
            air.push(cell);
        }
        (air, None)
    }

    /// Куда целится правый стик геймпада: `look` — его наклон, до единицы, `strikes` — нажат ли
    /// курок удара. Отпущенный стик смотрит на клетку перед котиком.
    pub fn aim_with_stick(&self, look: Vec2, strikes: bool) -> Vec2 {
        let tilt = look.length();
        let (way, far) = if tilt > STICK_DEAD {
            let share = ((tilt - STICK_DEAD) / (1.0 - STICK_DEAD)).clamp(0.0, 1.0);
            let end = self.stretched_aim().unwrap_or(STICK_FAR);
            let far = STICK_NEAR + (end - STICK_NEAR) * share;
            (look.normalized(), far)
        } else {
            (Vec2::new(self.hero.facing.into(), 0.0), STICK_NEAR)
        };
        let shade = strikes.then(|| self.shade_ahead(way)).flatten();
        shade.unwrap_or(self.hero.position + way * far)
    }

    /// Тень, до которой котик достанет, ближе всего к направлению `way`.
    fn shade_ahead(&self, way: Vec2) -> Option<Vec2> {
        let near = self.phantoms.iter().filter_map(|shade| {
            let away = shade.position - self.hero.position;
            let far = away.length();
            let along = way.x() * away.x() + way.y() * away.y();
            (0.01..=REACH)
                .contains(&far)
                .then_some((along / far, shade.position))
        });
        let near = near.filter(|&(cos, _)| cos >= ASSIST);
        // Из равных — последняя: так их обходит игра.
        let best = near.reduce(|best, next| if next.0 >= best.0 { next } else { best });
        best.map(|(_, at)| at)
    }

    /// Берут ли эту клетку когти, если до неё дотянуться (`diggable`).
    pub fn is_diggable(&self, Cell { x, y }: Cell) -> bool {
        breaks(&self.aim_space(), (x, y))
    }

    /// Свободна ли клетка для блока или постройки и достанет ли до неё лапа (`can_place_at`).
    pub fn can_place(&self, Cell { x, y }: Cell) -> bool {
        let built = |x, y| self.is_built(x, y);
        vacant(&self.aim_space(), &self.hero, (x, y), built).is_ok()
    }

    /// Почему вещь из лапы сюда не встанет. `None` — встанет.
    pub fn why_not_here(&self, Cell { x, y }: Cell) -> Option<Refusal> {
        let built = |x, y| self.is_built(x, y);
        vacant(&self.aim_space(), &self.hero, (x, y), built).err()
    }

    fn aim_space(&self) -> Space<'_> {
        Space {
            catalog: &self.catalog,
            tiles: self.cells.tiles(),
        }
    }

    fn is_built(&self, x: i32, y: i32) -> bool {
        self.building_at(Cell { x, y }).is_some()
    }

    /// Враг или птица у пальца, до которых котик достанет. Ниндзя и Большой Мур выше тени, их берут
    /// издалека. Мур ещё шипит — палец его не трогает.
    fn foe_near(&self, tap: Vec2) -> Option<Vec2> {
        let shades = self.phantoms.iter().map(|shade| shade.position);
        let birds = self.birds.iter().map(|bird| bird.position);
        let shades = shades.chain(birds).map(|at| (at, GRAB));
        let tall = GRAB + hero::SIZE.y() * 0.5;
        let ninjas = self.ninjas.iter().filter(|ninja| ninja.is_spelled());
        let foes = shades.chain(ninjas.map(|ninja| (ninja.position, tall)));
        let giant = self.giant.as_ref().filter(|giant| giant.is_foe());
        let huge = GRAB + giant::SIZE.y() * 0.5;
        let mut foes = foes.chain(giant.map(|giant| (giant.body.position, huge)));
        let found = foes.find(|&(at, grab)| {
            at.distance_to(tap) <= grab && at.distance_to(self.hero.position) <= REACH
        });
        found.map(|(at, _)| at)
    }

    /// Колечко дикого червя у пальца, до которого котик достанет.
    fn wild_near(&self, tap: Vec2) -> Option<Vec2> {
        let worms = self.wilds.iter().filter(|worm| worm.is_foe());
        let mut rings = worms.filter_map(|worm| worm.ring_near(tap, GRAB));
        rings.find(|ring| {
            let is_near = ring.distance_to(tap) <= GRAB + WORM_HALF;
            is_near && ring.distance_to(self.hero.position) <= REACH
        })
    }

    /// Пустым ведром черпают воду, полным смывают кляксу или льют туда, где для воды есть место.
    fn takes_bucket(&self, cell: Cell, bucket: Bucket) -> bool {
        let Cell { x, y } = cell;
        if !inside((x, y)) || far(&self.hero, (x, y), WATER_REACH) {
            return false;
        }
        match bucket {
            Bucket::Empty => self.cells.tile(x, y) == Tile::WATER.0,
            Bucket::Water if self.can_rinse(cell) => true,
            _ => pour_cell(&self.cells, (x, y), |x, y| self.is_built(x, y)).is_some(),
        }
    }

    /// Смоет ли полное ведро кляксу, если вылить его сюда.
    pub(super) fn can_rinse(&self, cell: Cell) -> bool {
        let soiled = self.rinse_cells().contains(&cell);
        soiled && is_open(&self.aim_space(), &self.hero, (cell.x, cell.y))
    }

    /// Последняя свободная клетка на пути лапы к пальцу, до первой преграды. В призрак схемы ставят только
    /// касанием по нему самому.
    fn room_towards(&self, tap: Vec2) -> Option<Cell> {
        let from = self.hero.position;
        let away = (tap - from).length();
        if away < 0.01 {
            return None;
        }
        let way = (tap - from) / away;
        let length = away.min(REACH + TILE * 0.5);
        let steps = (0..).map(|step| f64::from(step) * RAY_STEP);
        let path = steps.take_while(|&gone| gone <= length);
        let space = self.aim_space();
        let mut last = None;
        for gone in path {
            let (x, y) = cell_of(from + way * gone);
            let tile = space.tile(x, y);
            if tile != Tile::AIR && !tile.is_liquid() || self.is_built(x, y) {
                break;
            }
            let cell = Cell { x, y };
            if last != Some(cell) && self.can_place(cell) && self.ghost_at(cell).is_none() {
                last = Some(cell);
            }
        }
        last
    }
}

/// Сколько точек от пальца до края клетки.
fn gap(tap: Vec2, (x, y): (i32, i32)) -> f64 {
    let edge = |at: f32, cell: i32| at.clamp((cell * 16) as f32, (cell * 16 + 16) as f32);
    let near = Vec2 {
        x: edge(tap.x, x),
        y: edge(tap.y, y),
    };
    tap.distance_to(near)
}
