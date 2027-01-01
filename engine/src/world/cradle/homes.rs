//! «Новоселье» (docs/adr/0039-answer-me.md, глава 5). У всего в новом мире есть имя, и к котёнку переезжают друзья со звёзд: по
//! одному слетают с неба, встают в прогалине между островками и просят домик. Стены котик кладёт по пунктиру из любых блоков, а
//! когда они стоят, друг достраивает остальное сам и остаётся жить.
//!
//! Построенное дачей больше не перестаёт ею быть: разобрать её можно, как и всё тут, и друг не обидится. Планы и слова — в
//! [`crate::cradle::homes`].

use super::*;
use crate::{
    afar::{Name, Temper, ROUND},
    cradle::homes::{self as plans, Home, Part, TALL, WIDE},
    worldgen::PlantKind,
};

/// Всё названо, все молчат, и столько секунд ничего не растёт — слетает следующий друг.
const ARRIVES: f64 = 9.0;
/// Место занял котик — друг пробует снова через столько.
const AGAIN: f64 = 1.5;
/// Как часто друг смотрит, все ли стены стоят.
const LOOK: f64 = 0.25;
/// Насколько земля прогалины бывает выше или ниже дачи и какой глубины лужу друг засыплет.
const SLOPE: i32 = 4;
const PUDDLE: i32 = 8;
/// Над соседними столбцами уже висят края островков, а свободно там настолько.
const EAVES: i32 = 4;
/// Деревья так близко к даче не растут: крона легла бы на крышу.
const CROWN: i32 = 3;
/// Засыпали друга или раскопали под ним землю — он встаёт не дальше стольких клеток.
const CLIMBS: i32 = 12;

/// Друг достраивает дачу: какой ряд следующий и сколько его ждать.
#[derive(Clone, Debug, PartialEq, State)]
struct Finish {
    home: usize,
    row: i32,
    wait: f64,
    /// Клетки, где в тот миг стоял котик.
    late: Vec<Cell>,
}

/// Дачи нового мира.
#[derive(Clone, Debug, Default, PartialEq, State)]
pub(super) struct Homes {
    pub list: Vec<Home>,
    /// Сколько секунд тут тихо и сколько — с прошлого взгляда на стены.
    calm: f64,
    look: f64,
    finish: Option<Finish>,
    /// Ставить дачи больше негде.
    is_full: bool,
}

impl Homes {
    pub fn read(file: &Variant) -> Self {
        let homes = file.list("homes").iter().take(ROUND);
        Self {
            list: homes.filter_map(Home::read).collect(),
            ..Self::default()
        }
    }

    pub fn save(&self, file: &mut Variant) {
        if !self.list.is_empty() {
            file.set(
                "homes",
                self.list.iter().map(Home::save).collect::<Variant>(),
            );
        }
    }

    /// Сколько дач достроено.
    pub fn built(&self) -> usize {
        self.list.iter().filter(|home| home.is_built).count()
    }

    /// Дача, которую сейчас строят.
    fn next(&self) -> Option<usize> {
        self.list.iter().position(|home| !home.is_built)
    }
}

impl Cradle {
    /// Дачи друзей со звёзд, в том порядке, в каком друзья прилетали.
    pub fn homes(&self) -> &[Home] {
        &self.homes.list
    }

    /// Друг сейчас достраивает эту дачу, и дошёл он до этого ряда.
    pub fn finishing(&self) -> Option<(usize, i32)> {
        let finish = self.homes.finish.as_ref()?;
        Some((finish.home, finish.row))
    }

    /// Ничего не растёт, никто не говорит, и у всех мест есть имя.
    fn is_calm(&self) -> bool {
        self.growth.is_none()
            && self.speech.is_none()
            && self.chant.left == 0
            && !self.tells_tale()
            && !self.places.iter().any(Site::is_nameless)
    }
}

impl GameWorld {
    /// Кто из друзей первого хоровода ещё не прилетал на дачу.
    fn next_friend(&self) -> Option<Name> {
        let homes = self.cradle.as_ref()?.homes();
        let mut friends = self.afar.friends_of(0).iter();
        friends
            .find(|&&name| homes.iter().all(|home| home.name != name))
            .copied()
    }

    /// Друг, которого дома ждут в новый мир: дач там меньше, чем друзей.
    pub fn awaited_friend(&self) -> Option<Name> {
        let built = usize::from(self.echo.song.homes);
        self.afar.friends_of(0).get(built).copied()
    }

    /// Шаг дач: друг прилетает, ждёт стен и достраивает.
    pub(super) fn tend_homes(&mut self) {
        let Some(cradle) = &mut self.cradle else {
            return;
        };
        for home in &mut cradle.homes.list {
            home.landed += STEP;
            home.cheer += STEP;
        }
        if cradle.homes.finish.is_some() {
            return self.finish_home();
        }
        if let Some(home) = cradle.homes.next() {
            cradle.homes.look += STEP;
            if cradle.homes.look >= LOOK {
                cradle.homes.look = 0.0;
                self.watch_walls(home);
            }
            return;
        }
        let is_calm = cradle.is_calm() && !cradle.homes.is_full;
        cradle.homes.calm = if is_calm {
            cradle.homes.calm + STEP
        } else {
            0.0
        };
        if cradle.homes.calm >= ARRIVES {
            self.welcome_friend();
        }
    }

    // ------------------------------------------------------------------ ДРУГ ПРИЛЕТЕЛ

    fn welcome_friend(&mut self) {
        let Some(name) = self.next_friend() else {
            return;
        };
        let plots: Vec<Cell> = self.land.plots().collect();
        // Сухое и пустое место лучше, а нет его — друг засыплет лужу и попросит коровку подвинуться.
        let mut best = plots
            .iter()
            .filter(|&&cell| self.is_plot(cell, 0) && self.beasts_on(cell).is_empty());
        let mut any = plots.iter().filter(|&&cell| self.is_plot(cell, PUDDLE));
        let free = best.next().or_else(|| any.next()).copied();
        let is_busy = free.is_some_and(|cell| self.has_cat_on(cell));
        let Some(homes) = self.cradle.as_mut().map(|cradle| &mut cradle.homes) else {
            return;
        };
        let Some(cell) = free.filter(|_| !is_busy) else {
            homes.is_full = !is_busy;
            homes.calm = ARRIVES - AGAIN;
            return;
        };
        homes.calm = 0.0;
        self.even_out(cell);
        let home = Home::new(name, self.temper_of(name), cell);
        // Ствол верхолаз привозит с собой: домик стоит на нём.
        for (Cell { x, y }, part) in home.parts() {
            if part == Part::Own(Tile::TREE) {
                self.set_tile(x, y, Tile::TREE.0);
            }
        }
        let at = center((home.seat().x, home.seat().y));
        let (words, line) = (plans::arrives(name), home.temper.dream_home());
        if let Some(cradle) = &mut self.cradle {
            let friend = Host::Friend(cradle.homes.list.len() as u8);
            cradle.homes.list.push(home);
            cradle.say(friend, line.into());
        }
        self.hear_from(at, Sound::KnockDing, -9.0, 2.0 * pitch(name.notes()[0]));
        self.hear_from(at, Sound::CatMeow, -10.0, 1.5..=1.7);
        self.recite_all(&words);
    }

    /// Годится ли прогалина под дачу: земля тут почти ровная, лужа не глубже `wet`, и никто на ней ничего не построил. Деревья и
    /// моховые кочки не в счёт.
    fn is_plot(&self, cell: Cell, wet: i32) -> bool {
        (cell.x - 1..=cell.x + WIDE).all(|x| {
            let top = i32::from(self.land.surface[x as usize]);
            let is_under = (cell.x..cell.x + WIDE).contains(&x);
            let rise = if is_under { TALL } else { EAVES };
            let is_even = (top - 1 - cell.y).abs() <= SLOPE;
            let is_open = (cell.y - rise..top).all(|y| {
                let is_bare = matches!(Tile(self.cells.tile(x, y)), Tile::AIR | Tile::MOSS);
                is_bare && self.backs[y as usize * WIDTH + x as usize] == 0
            });
            let has_ground = (top..=top + wet).any(|y| self.is_filled(x, y));
            let mut all = cell.y - rise..=top + wet;
            is_even
                && is_open
                && has_ground
                && all.all(|y| self.building_at(Cell { x, y }).is_none())
        })
    }

    fn is_filled(&self, x: i32, y: i32) -> bool {
        self.catalog.tile(Tile(self.cells.tile(x, y))).solid
    }

    /// Стоит ли в прогалине котик: землю под ним не ровняют.
    fn has_cat_on(&self, cell: Cell) -> bool {
        let left = f64::from(cell.x - 2) * TILE;
        let right = left + f64::from(WIDE + 4) * TILE;
        self.cats().any(|hero| {
            let x = hero.position.x();
            (left..right).contains(&x)
        })
    }

    /// Коровка и курочка в гнезде: рубить их нельзя, а дача встала бы прямо на них.
    fn beasts_on(&self, cell: Cell) -> Vec<usize> {
        let near = cell.x - CROWN..=cell.x + WIDE + CROWN;
        let is_near = |number: &usize| {
            let plant = &self.plants[*number];
            plant.alive && plant.kind.is_fixed() && near.contains(&cell_of(plant.root).0)
        };
        (0..self.plants.len()).filter(is_near).collect()
    }

    /// Выровнять прогалину под дачу и убрать деревья, чьи кроны легли бы на крышу.
    fn even_out(&mut self, cell: Cell) {
        let near = cell.x - CROWN..=cell.x + WIDE + CROWN;
        for number in self.beasts_on(cell) {
            // Коровка отпрыгивает за дачу, а курочка улетает.
            let x = cell.x + WIDE + CROWN + 2;
            let y = i32::from(self.land.surface[x as usize]);
            let plant = &mut self.plants[number];
            if plant.kind == PlantKind::Cow {
                plant.hop(Cell { x, y });
            } else {
                (plant.alive, plant.fruit) = (false, 0);
            }
        }
        for number in 0..self.plants.len() {
            let is_near = near.contains(&self.plants[number].ground.x);
            if is_near && self.plants[number].alive {
                // Чего не срубить, того тут и нет: коровку мы уже подвинули.
                let _ = self.fell(number);
            }
        }
        let grass = cell.y + 1;
        let columns = cell.x - 1..=cell.x + WIDE;
        for x in columns.clone() {
            for y in grass - EAVES..=grass + SLOPE + PUDDLE {
                let tile = Tile(self.cells.tile(x, y));
                if tile != Tile::AIR && (y < grass || tile.is_liquid()) {
                    self.set_tile(x, y, Tile::AIR.0);
                }
            }
        }
        for x in columns {
            let depth = (grass..).take_while(|&y| y == grass || !self.is_filled(x, y));
            for y in depth.collect::<Vec<i32>>() {
                let tile = if y == grass { Tile::GRASS } else { Tile::DIRT };
                self.set_tile(x, y, tile.0);
            }
        }
    }

    // ------------------------------------------------------------------ СТЕНЫ

    /// Клетки дачи, где блока ещё нет, от нижних к верхним.
    pub fn wall_gaps(&self, home: &Home) -> Vec<Cell> {
        let is_open = |&Cell { x, y }: &Cell| {
            !self.is_filled(x, y) && self.building_at(Cell { x, y }).is_none()
        };
        let mut gaps: Vec<Cell> = home.walls().filter(is_open).collect();
        gaps.sort_unstable_by_key(|cell| core::cmp::Reverse(cell.y));
        gaps
    }

    fn watch_walls(&mut self, home: usize) {
        let Some(cradle) = &self.cradle else { return };
        let built = &cradle.homes.list[home];
        if !self.wall_gaps(built).is_empty() {
            return;
        }
        let name = built.name;
        let row = built.parts().map(|(cell, _)| cell.y).max();
        let finish = Finish {
            home,
            row: row.unwrap_or(built.cell.y),
            wait: GROWS * 3.0,
            late: Vec::new(),
        };
        if let Some(cradle) = &mut self.cradle {
            cradle.homes.finish = Some(finish);
        }
        self.recite_all(&plans::finishes(name));
    }

    /// Следующий ряд: комнату друг освобождает, а своё ставит. Где стоит котик, там подождёт, пока он отойдёт.
    fn finish_home(&mut self) {
        let Some(cradle) = &mut self.cradle else {
            return;
        };
        let Some(finish) = &mut cradle.homes.finish else {
            return;
        };
        finish.wait -= STEP;
        if finish.wait > 0.0 {
            return;
        }
        let (number, row) = (finish.home, finish.row);
        let late = core::mem::take(&mut finish.late);
        let home = cradle.homes.list[number].clone();
        let mut left = Vec::new();
        for (cell, part) in home.parts() {
            let is_due = cell.y == row || late.contains(&cell);
            if is_due && !self.lay_part(cell, part, home.name) {
                left.push(cell);
            }
        }
        let rise = f64::from(home.cell.y - row);
        self.hear_at(home.seat(), Sound::Place, -8.0, 0.8 + 0.04 * rise);
        let is_over = left.is_empty() && !home.parts().any(|(cell, _)| cell.y < row);
        let Some(cradle) = &mut self.cradle else {
            return;
        };
        cradle.homes.finish = (!is_over).then_some(Finish {
            home: number,
            row: row - 1,
            wait: GROWS,
            late: left,
        });
        if is_over {
            self.house_friend(number);
        }
    }

    /// `false` — в клетке стоит котик. Постройки котика остаются на месте.
    fn lay_part(&mut self, cell: Cell, part: Part, name: Name) -> bool {
        let Cell { x, y } = cell;
        if self.building_at(cell).is_some() {
            return true;
        }
        let Some(tile) = part.tile(name) else {
            if part == Part::Room {
                if Tile(self.cells.tile(x, y)) != Tile::AIR {
                    self.set_tile(x, y, Tile::AIR.0);
                }
                self.backs[y as usize * WIDTH + x as usize] = PLANK_BACK;
                // На траве под ногами выросли бы колокольчики: в доме пол дощатый.
                if Tile(self.cells.tile(x, y + 1)) == Tile::GRASS {
                    self.set_tile(x, y + 1, Tile::PLANKS.0);
                }
            }
            return true;
        };
        let corner = Vec2::new(f64::from(x) * TILE, f64::from(y) * TILE);
        let is_solid = self.catalog.tile(tile).solid;
        if is_solid && self.cats().any(|hero| hero.touches(corner, TILE as f32)) {
            return false;
        }
        self.set_tile(x, y, tile.0);
        true
    }

    /// Дача готова: друг заходит, а его имя поёт. Седьмая — и поют все.
    fn house_friend(&mut self, number: usize) {
        let Some(cradle) = &mut self.cradle else {
            return;
        };
        let home = &mut cradle.homes.list[number];
        (home.is_built, home.cheer) = (true, 0.0);
        let (name, seat, line) = (home.name, home.seat(), home.temper.moves_in());
        let built = cradle.homes.built();
        let song = if built < ROUND {
            name.notes().to_vec()
        } else {
            let friends = cradle.homes.list.iter();
            friends.flat_map(|home| home.name.notes()).collect()
        };
        cradle.chant = Chant::new(song, Shape::Grove, center((seat.x, seat.y)), false);
        cradle.asked[Host::Friend(number as u8).number()] = 0;
        cradle.say(Host::Friend(number as u8), line.into());
        self.echo.song.homes = self.echo.song.homes.max(built as u8);
        self.recite_all(&match built {
            ROUND => plans::HOUSEWARMING.into(),
            _ => plans::settled(name),
        });
        self.jot_all(Memo::Story(StoryStep::CradleHome));
    }

    // ------------------------------------------------------------------ РАЗГОВОР

    /// Где он стоит: в комнате или у будущей двери. Засыпали это место — на блоках, раскопали — на дне ямы.
    pub(super) fn friend_place(&self, friend: u8) -> Vec2 {
        let homes = self.cradle.as_ref().map_or(&[][..], Cradle::homes);
        let Some(Cell { x, mut y }) = homes.get(usize::from(friend)).map(Home::seat) else {
            return self.host_place(Host::Kitten);
        };
        let mut climbs = 0..CLIMBS;
        while self.is_filled(x, y) && climbs.next().is_some() {
            y -= 1;
        }
        while !self.is_filled(x, y + 1) && climbs.next().is_some() {
            y += 1;
        }
        center((x, y)).offset(0.0, TILE * 0.5)
    }

    pub(super) fn friend_line(&mut self, friend: u8) -> String {
        let turn = self.next_turn(Host::Friend(friend)) as usize;
        let homes = self.cradle.as_ref().map_or(&[][..], Cradle::homes);
        let Some(home) = homes.get(usize::from(friend)) else {
            return String::new();
        };
        let is_dark = self.cradle.as_ref().is_some_and(Cradle::is_dark);
        if home.is_built && is_dark {
            return home.temper.good_night().into();
        } else if home.is_built {
            let others = homes
                .iter()
                .filter(|other| other.is_built && other.name != home.name);
            let others: Vec<Temper> = others.map(|other| other.temper).collect();
            return plans::chat(&others, turn).into();
        }
        match self.wall_gaps(home).len() {
            left if left > 0 && turn.is_multiple_of(2) => plans::advice(left),
            _ => home.temper.dream_home().into(),
        }
    }
}
