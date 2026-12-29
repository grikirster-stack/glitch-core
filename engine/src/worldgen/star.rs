//! Звезда, которая стучит (docs/adr/0039-answer-me.md, глава 6): поляна для котолёта, дом того, кто стучит, и
//! причуда имени, если она в земле. Ни руин, ни деревень, ни вентиляции там нет, и на Godot звёзд нет тоже.

use super::{way::rock, Cell, World, CAMP, H, W};
use crate::{
    afar::{Name, Quirk, Temper},
    body::{center, TILE},
    catalog::{Catalog, Tile},
    houses::Ledge,
    math::Vec2,
    rng::Rng,
    state::State,
    terrain::{tile::*, Biome},
};
use alloc::{vec, vec::Vec};

const DEN_SALT: i64 = 0x5041_4c44;
const RICH_SALT: i64 = 0x5249_4348;
/// Полуширина поляны котолёта.
const GLADE: i32 = 11;
/// Так далеко от котолёта живёт котёнок: стук слышно сразу, а бежать недолго.
const NEAR: i32 = 48;
const FAR: i32 = 96;
/// Полуширина ровного места у его дома.
const YARD: i32 = 3;
/// Нора копуши и нора молчуна: сколько клеток породы над ними, как они широки и высоки.
const COVER: i32 = 6;
const HOLE: (i32, i32) = (5, 3);
const HOLLOW: (i32, i32) = (9, 3);
/// Дальше стольких клеток от молчуна пусть светится что угодно: до него свет не достаёт.
const DARK: i32 = 9;
/// Друз на щедрой звезде.
const DRUSES: usize = 40;

/// Когтеточка верхолаза: вокруг столба спиралью вьётся дорожка, а наверху — площадка. Точки от земли под
/// столбом: полкруга дорожки поднимают на столько, всего их столько, и достают они на столько от столба.
pub(crate) const HALF_TURN: f64 = 14.5;
pub(crate) const HALF_TURNS: i32 = 6;
pub(crate) const RING: f64 = 20.0;
pub(crate) const PERCH: f64 = 91.0;
pub(crate) const PERCH_HALF: f64 = 15.0;

/// Дом того, кто стучит.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub struct Den {
    pub temper: Temper,
    /// Клетка над полом, где он живёт. У верхолаза она под когтеточкой.
    pub cell: Cell,
}

impl Den {
    /// Точка на полу посередине.
    pub fn floor(&self) -> Vec2 {
        center((self.cell.x, self.cell.y)).offset(0.0, TILE * 0.5)
    }

    /// Где он сидит: лапки стоят здесь.
    pub fn seat(&self) -> Vec2 {
        let up = if self.temper == Temper::Climber {
            PERCH
        } else {
            0.0
        };
        self.floor().offset(0.0, -up)
    }

    /// Спираль когтеточки и её площадка: по ним залезают, как по уступам домов. У остальных их нет.
    pub(crate) fn shelves(&self) -> Vec<Ledge> {
        if self.temper != Temper::Climber {
            return Vec::new();
        }
        let floor = self.floor();
        let ramp = |i: i32| {
            // Передние половинки кругов идут вверх справа налево, задние — слева направо.
            let (low, high) = (f64::from(i) * HALF_TURN, f64::from(i + 1) * HALF_TURN);
            let (left, right) = if i % 2 == 0 { (high, low) } else { (low, high) };
            Ledge {
                line: vec![floor.offset(-RING, -left), floor.offset(RING, -right)],
                snowy: false,
            }
        };
        let perch = Ledge {
            line: vec![
                floor.offset(-PERCH_HALF, -PERCH),
                floor.offset(PERCH_HALF, -PERCH),
            ],
            snowy: false,
        };
        (0..HALF_TURNS).map(ramp).chain([perch]).collect()
    }
}

impl World {
    /// Земля и пещеры уже есть. Порядок шагов — как у краёв Мурры.
    pub(super) fn place_star(&mut self, name: Name, temper: Temper) {
        self.place_glade();
        self.place_lakes(1.);
        if self.biome == Biome::Snow {
            self.freeze_water();
        }
        self.place_obsidian_flows();
        self.place_peak_crystals();
        self.place_den(temper);
        if name.quirk() == Quirk::Rich {
            self.place_druses();
        }
        self.place_plants(1., self.biome.relief().trees);
        self.place_lianas();
    }

    /// Ровная поляна посередине: здесь садится котолёт.
    fn place_glade(&mut self) {
        self.flatten(CAMP, GLADE, None);
        self.camp = Cell {
            x: CAMP,
            y: self.top(CAMP) - 1,
        };
    }

    /// Рядом ли дом того, кто стучит: деревья его не загораживают.
    pub(crate) fn beside_den(&self, x: i32, gap: i32) -> bool {
        self.den
            .is_some_and(|den| (den.cell.x - x).abs() <= YARD + gap)
    }

    // ------------------------------------------------------------------ ДОМ

    fn place_den(&mut self, temper: Temper) {
        let x = self.den_column();
        let cell = match temper {
            Temper::Digger => self.dig_hole(x),
            Temper::Silent => self.dig_hollow(x),
            _ => self.level_yard(x),
        };
        self.den = Some(Den { temper, cell });
        self.protect(cell.x - 1, cell.y + 1, 3, 1);
    }

    /// Самое ровное и сухое место на расстоянии от [`NEAR`] до [`FAR`] клеток от котолёта, лишь бы дорогу туда
    /// не перегородила лава. Одинаковых мест много: какое из них, решает сид.
    fn den_column(&self) -> i32 {
        let mut columns: Vec<i32> = (NEAR..=FAR)
            .flat_map(|away| [CAMP - away, CAMP + away])
            .collect();
        Rng::new(self.seed ^ DEN_SALT).shuffle(&mut columns);
        let is_wet = |x: i32| {
            let y = self.top(x);
            [y - 1, y]
                .iter()
                .any(|&y| matches!(self.tile(x, y), WATER | LAVA | ICE))
        };
        let burns = |x: i32| {
            let y = self.top(x);
            [y - 1, y].iter().any(|&y| self.tile(x, y) == LAVA)
        };
        let cost = |&x: &i32| {
            let rows = (x - YARD..=x + YARD).map(|x| self.top(x));
            let steep = rows.clone().max().unwrap() - rows.min().unwrap();
            let wet = (x - YARD - 1..=x + YARD + 1).filter(|&x| is_wet(x)).count() as i32;
            let way = (CAMP.min(x)..=CAMP.max(x)).filter(|&x| burns(x)).count() as i32;
            steep + 30 * wet + 10 * way
        };
        columns.into_iter().min_by_key(cost).unwrap()
    }

    /// Ровный дворик под открытым небом.
    fn level_yard(&mut self, x: i32) -> Cell {
        self.flatten(x, YARD, None);
        Cell {
            x,
            y: self.top(x) - 1,
        }
    }

    /// Нора копуши: со всех сторон порода.
    fn dig_hole(&mut self, x: i32) -> Cell {
        let (w, h) = HOLE;
        let top = self.lowest(x, w / 2 + 1) + COVER;
        self.carve((x - w / 2, top), (w, h));
        Cell { x, y: top + h - 1 }
    }

    /// Нора молчуна: в неё ведёт колодец под открытым небом, а сам он сидит в дальнем тёмном углу.
    fn dig_hollow(&mut self, x: i32) -> Cell {
        let (w, h) = HOLLOW;
        let top = self.lowest(x, w / 2 + 1) + COVER - 1;
        let left = x - w / 2;
        self.carve((left, top), (w, h));
        // Колодец — с той стороны, откуда идут от котолёта.
        let is_right = x > CAMP;
        let well = if is_right { left } else { left + w - 2 };
        for column in well..well + 2 {
            for y in self.top(column) - 1..top {
                self.set(column, y, AIR);
            }
            // Боковые стенки держат воду и песок.
            for side in [well - 1, well + 2] {
                for y in self.top(side).max(self.top(column))..top {
                    self.wall(side, y);
                }
            }
        }
        let den = Cell {
            x: if is_right { left + w - 2 } else { left + 1 },
            y: top + h - 1,
        };
        self.darken(den);
        den
    }

    /// Самая низкая трава рядом со столбцом.
    fn lowest(&self, x: i32, reach: i32) -> i32 {
        (x - reach..=x + reach).map(|x| self.top(x)).max().unwrap()
    }

    /// Пустая комната в породе. Пол, стены и потолок целы, даже если рядом пещера или вода.
    fn carve(&mut self, (left, top): (i32, i32), (w, h): (i32, i32)) {
        for x in left - 1..=left + w {
            for y in top - 1..=top + h {
                let is_inside = (left..left + w).contains(&x) && (top..top + h).contains(&y);
                if is_inside {
                    self.set(x, y, AIR);
                } else {
                    self.wall(x, y);
                }
            }
        }
    }

    /// Дыру в стене закладываем камнем.
    fn wall(&mut self, x: i32, y: i32) {
        if !solid(self.tile(x, y)) && y < H - 4 {
            self.set(x, y, STONE);
        }
    }

    /// Вокруг ничего не светится: огонёк сюда принесёт гость.
    fn darken(&mut self, Cell { x, y }: Cell) {
        let catalog = Catalog::new(self.biome);
        for x in x - DARK..=x + DARK {
            for y in y - DARK..=y + DARK {
                if catalog.tile(Tile(self.tile(x, y))).light > 0.0 {
                    self.set(x, y, STONE);
                }
            }
        }
    }

    // ------------------------------------------------------------------ ЩЕДРАЯ ЗЕМЛЯ

    /// Друзы прямо под травой, как на вершинах Гор: шпиль торчит наружу. Первые две видно с поляны.
    fn place_druses(&mut self) {
        let mut rng = Rng::new(self.seed ^ RICH_SALT);
        let mut placed: Vec<i32> = Vec::new();
        for _ in 0..DRUSES * 12 {
            if placed.len() == DRUSES {
                break;
            }
            let x = match placed.len() {
                0 => CAMP - rng.int(GLADE + 3, GLADE + 14),
                1 => CAMP + rng.int(GLADE + 3, GLADE + 14),
                _ => rng.int(8, W - 9),
            };
            let y = self.top(x);
            let is_free = (x - CAMP).abs() > GLADE + 2
                && !self.beside_den(x, DARK)
                && placed.iter().all(|other| (other - x).abs() >= 5)
                && self.tile(x, y - 1) == AIR
                && rock(self.tile(x, y));
            if !is_free {
                continue;
            }
            placed.push(x);
            let side = if rng.pick(2) == 0 { 1 } else { -1 };
            self.set(x, y - 1, CRYSTAL_ORE);
            for (x, y) in [
                (x, y),
                (x + side, y),
                (x, y + 1),
                (x + side, y + 1),
                (x, y + 2),
            ] {
                if rock(self.tile(x, y)) {
                    self.set(x, y, CRYSTAL_ORE);
                }
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::worldgen::{Place, Plan};
    use alloc::format;

    fn world(name: Name, temper: Temper) -> World {
        let plan = Plan::Star(name, temper);
        World::planned(plan, 31337, name.seed(), name.land(), Some(Place::Surface))
    }

    fn temper_of(name: Name) -> Temper {
        Temper::ALL[name.number() as usize % Temper::ALL.len()]
    }

    /// Что должно быть на каждой звезде, как бы её ни назвали.
    fn check(name: Name, temper: Temper) {
        let land = world(name, temper);
        let at = format!("{} — {temper:?}", name.title());
        assert!(land.ruins.is_empty() && land.terminals.is_empty(), "{at}");
        assert!(land.vents.is_empty() && land.houses.is_empty(), "{at}");
        assert!(land.machines.is_empty() && !land.has_yard, "{at}");
        // Поляна ровная, и над ней небо.
        let Cell { x, y } = land.camp;
        for x in x - GLADE..=x + GLADE {
            assert!(solid(land.tile(x, y + 1)), "{at}: под лапами {x}");
            assert!((0..=y).all(|y| land.tile(x, y) == AIR), "{at}: небо {x}");
        }
        let Den { cell, .. } = land.den.expect("котёнок где-то живёт");
        let Cell { x, y } = cell;
        // Молчун сидит в дальнем углу своей норы, а не под её серединой.
        let far = FAR + HOLLOW.0 / 2;
        assert!((NEAR..=far).contains(&(x - CAMP).abs()), "{at}: {x}");
        assert_eq!(land.tile(x, y), AIR, "{at}: в доме пусто");
        for x in x - 1..=x + 1 {
            assert!(solid(land.tile(x, y + 1)), "{at}: пол {x}");
            assert!(land.is_protected(x, y + 1), "{at}: пол не выкопать");
        }
        let is_open = |x: i32| (0..=y).all(|y| !solid(land.tile(x, y)));
        match temper {
            Temper::Digger => {
                let (w, h) = HOLE;
                for x in x - w / 2 - 1..=x + w / 2 + 1 {
                    let is_wall = (x - cell.x).abs() > w / 2;
                    for y in y - h..=y + 1 {
                        let is_inside = !is_wall && (cell.y - h + 1..=cell.y).contains(&y);
                        assert_eq!(solid(land.tile(x, y)), !is_inside, "{at}: {x} {y}");
                    }
                }
                assert!(!is_open(x), "{at}: копуша под землёй");
            }
            Temper::Silent => {
                assert!(!is_open(x), "{at}: над молчуном темно");
                let catalog = Catalog::new(land.biome);
                let shines = |x: i32, y: i32| catalog.tile(Tile(land.tile(x, y))).light > 0.0;
                let around = (-DARK..=DARK).flat_map(|dx| (-DARK..=DARK).map(move |dy| (dx, dy)));
                let lit = around.filter(|(dx, dy)| shines(x + dx, y + dy)).count();
                assert_eq!(lit, 0, "{at}: в норе темно");
                let wells =
                    (x - HOLLOW.0..=x + HOLLOW.0).filter(|&x| is_open(x) && land.top(x) < y);
                assert!(wells.count() >= 2, "{at}: в нору ведёт колодец");
            }
            _ => assert!((x - 1..=x + 1).all(is_open), "{at}: над двориком небо"),
        }
        let grows = land
            .plants
            .iter()
            .any(|plant| land.beside_den(plant.ground.x, 0));
        assert!(!grows, "{at}: деревья дом не загораживают");
    }

    /// Все имена до одного: игрок придумает любое.
    #[test]
    fn every_name_has_a_glade_and_a_den() {
        for number in 0..Name::COUNT {
            let name = Name::numbered(number).unwrap();
            check(name, temper_of(name));
        }
    }

    /// И каждый нрав в каждом краю.
    #[test]
    fn every_temper_lives_in_every_land() {
        for first in 0..7 {
            for (i, temper) in Temper::ALL.into_iter().enumerate() {
                check(Name::new([first, i as u8, 3]).unwrap(), temper);
            }
        }
    }

    #[test]
    fn a_namesake_has_the_same_land() {
        let name = Name::new([1, 2, 3]).unwrap();
        let [one, two] = [0; 2].map(|_| world(name, Temper::Sweet));
        assert!(one.tiles == two.tiles && one.den == two.den);
        // Котёнок другого нрава живёт там же, на той же земле.
        let other = world(name, Temper::Digger);
        assert_eq!(one.den.unwrap().cell.x, other.den.unwrap().cell.x);
        assert_eq!(one.surface[..200], other.surface[..200]);
    }

    #[test]
    fn a_rich_star_sparkles_near_the_glade() {
        let count = |quirk: u8| {
            let land = world(Name::new([0, quirk, 0]).unwrap(), Temper::Sweet);
            let near = (CAMP - 60..CAMP + 60).flat_map(|x| (0..land.top(x)).map(move |y| (x, y)));
            near.filter(|&(x, y)| land.tile(x, y) == CRYSTAL_ORE)
                .count()
        };
        assert!(count(2) >= 3, "шпили торчат из травы: {}", count(2));
        assert_eq!(count(0), 0);
    }

    /// По спирали поднимаются: каждый виток начинается там, где кончился прошлый.
    #[test]
    fn the_spiral_leads_to_the_perch() {
        let den = Den {
            temper: Temper::Climber,
            cell: Cell { x: 100, y: 40 },
        };
        let shelves = den.shelves();
        assert_eq!(shelves.len(), HALF_TURNS as usize + 1);
        let floor = den.floor();
        for (i, pair) in shelves[..HALF_TURNS as usize].windows(2).enumerate() {
            let end = if i % 2 == 0 { 0 } else { 1 };
            assert_eq!(pair[0].line[end], pair[1].line[end], "виток {i}");
        }
        let top = shelves[HALF_TURNS as usize - 1].line[1].y();
        assert_eq!(floor.y() - top, HALF_TURN * f64::from(HALF_TURNS));
        assert_eq!(den.seat().y(), floor.y() - PERCH);
        assert!(
            PERCH - HALF_TURN * f64::from(HALF_TURNS) <= 14.0,
            "на площадку шагают"
        );
        let homebody = Den {
            temper: Temper::Homebody,
            ..den
        };
        assert!(homebody.shelves().is_empty() && homebody.seat() == floor);
    }
}
