//! Город котиков: кварталы по обе стороны площадки котолёта, сплошь до Мурграда
//! и ещё квартал за ним. Своя последовательность случайных чисел.

use super::hidden::HALF;
use super::house::{House, Kind};
use super::village::Lot;
use super::{clamp, Cell, Machine, Sign, World, CAMP, H, SEA, W};
use crate::hash;
use crate::rng::Rng;
use crate::state::State;
use crate::terrain::{tile::*, Biome, WIDTH};
use alloc::{string::ToString, vec, vec::Vec};

const SALT: i64 = 0x4349_5459;
/// Жребий, кто из горожан стоит на балкончике.
const BALCONY_SALT: i64 = 0x4241_4c43;
/// Полуширина площади. От её краёв начинаются кварталы.
const SQUARE: i32 = 20;
/// Город не подходит к краю карты ближе.
const EDGE: i32 = 24;
/// Домов в городе, за площадью и за Мурградом — не меньше.
const HOUSES: i32 = 21;
const WINGS: (i32, i32) = (5, 3);
/// Первый переулок от площади — сквер, остальные узкие.
const GARDEN: i32 = 9;
const ALLEY: i32 = 3;
const BAKERY: u8 = 10;
/// Канат висит на столько рядов выше самой высокой улицы, опоры не реже SPAN.
const CABLE: i32 = 22;
const SPAN: i32 = 58;
/// Столько рядов над улицей город держит свободными: выше не достаёт и ратуша с башней.
pub(crate) const HEADROOM: i32 = 24;

#[derive(State)]
pub struct City {
    /// Столбцы мостовой, включая края.
    pub span: (i32, i32),
    /// Участки домов, правый край не входит. Растения на них не встают.
    pub lots: Vec<(i32, i32)>,
    /// Клетки земли под деревьями, колосками, гнёздами и каучуком.
    pub trees: Vec<Cell>,
    pub wheat: Vec<Cell>,
    pub nests: Vec<Cell>,
    pub rubber: Vec<Cell>,
    /// Номера домов в World::houses.
    pub bakery: Option<usize>,
    pub hall: Option<usize>,
    pub cable: Option<Cable>,
    pub strolls: Vec<Stroll>,
    /// Выровненные под улицу столбцы.
    leveled: Vec<bool>,
    lamp_posts: Vec<i32>,
}

/// Где гуляет горожанин: вдоль своего квартала или по балкончику.
#[derive(Clone, Copy, Debug, PartialEq, State)]
pub struct Stroll {
    /// Которая это вещь на улицах города. От неё вид котика и его случай.
    pub number: i64,
    /// Края прогулки и середина тела, пиксели мира.
    pub walk: (f64, f64),
    pub y: f64,
    /// Номер дома и угол балкончика от угла этого дома.
    pub balcony: Option<(usize, (f32, f32))>,
}

/// План канатки. Построит её конец генерации, когда небо над городом готово.
#[derive(Clone, Debug, Eq, PartialEq, State)]
pub struct Cable {
    /// Опоры по порядку от площади: на мостовой, под канатом, снова на мостовой.
    pub pylons: Vec<Cell>,
    pub lever: Cell,
    pub ember: Cell,
    pub to_village: bool,
}

impl Cable {
    pub fn ends(&self) -> (Cell, Cell) {
        (self.pylons[0], self.pylons[self.pylons.len() - 1])
    }

    /// Опоры, рычаг и огонёк в том порядке, в котором они встают.
    pub(crate) fn machines(&self) -> Vec<(Cell, Machine)> {
        let (first, last) = self.ends();
        let pylons = self.pylons.iter().map(|&cell| (cell, Machine::Pylon));
        let ember = Machine::Ember {
            dir: if last.x > first.x { 0 } else { 2 },
            coal: 4,
        };
        let lever = Machine::Lever { on: true };
        pylons
            .chain([(self.lever, lever), (self.ember, ember)])
            .collect()
    }

    /// Опоры в воздухе. Их держат мачты, а две крайние — башни лифта (`true`), они последние.
    pub fn masts(&self) -> impl Iterator<Item = (bool, Cell)> + '_ {
        let last = self.pylons.len() - 2;
        let masts = (2..last).map(|i| (false, self.pylons[i]));
        masts.chain([1, last].map(|i| (true, self.pylons[i])))
    }
}

/// Отрезок улицы: первая клетка, направление и сколько клеток впереди.
struct Run {
    from: i32,
    dir: i32,
    room: i32,
    /// Домов на отрезке, без числа — сколько влезет.
    count: Option<i32>,
    /// Особые дома встают первыми.
    first: &'static [Kind],
    /// Высота пола у начала и у конца, если он упирается в деревню.
    start: i32,
    end: Option<i32>,
    garden: bool,
}

struct Block {
    offset: i32,
    width: i32,
    gap: i32,
    houses: Vec<House>,
}

impl Run {
    fn left(&self, block: &Block) -> i32 {
        if self.dir > 0 {
            self.from + block.offset
        } else {
            self.from - block.offset - block.width + 1
        }
    }
}

impl World {
    pub(super) fn place_city(&mut self) {
        if self.biome != Biome::City {
            return;
        }
        let mut city = City {
            span: (CAMP - SQUARE, CAMP + SQUARE),
            lots: Vec::new(),
            trees: Vec::new(),
            wheat: Vec::new(),
            nests: Vec::new(),
            rubber: Vec::new(),
            bakery: None,
            hall: None,
            cable: None,
            strolls: Vec::new(),
            leveled: vec![false; WIDTH],
            lamp_posts: Vec::new(),
        };
        let mut rng = Rng::new(self.seed ^ SALT);
        let square = self.top(CAMP);
        self.pave(&mut city, CAMP - SQUARE, CAMP - 17, square);
        self.pave(&mut city, CAMP + 18, CAMP + SQUARE + 1, square);
        // Кварталы от площади до края карты в обе стороны, если деревни нет.
        let mut run = Run {
            from: CAMP + SQUARE + 1,
            dir: 1,
            room: W - EDGE - (CAMP + SQUARE + 1),
            count: Some((HOUSES + 1) / 2),
            first: &[Kind::Bakery],
            start: square,
            end: None,
            garden: true,
        };
        let mut dir = 1;
        let mut to_village = false;
        let village = self.village.as_ref().map(|village| village.cell);
        if let Some(Cell {
            x: middle,
            y: floor,
        }) = village
        {
            let side = if middle >= CAMP { 1 } else { -1 };
            let border = |dir: i32| if dir > 0 { W - EDGE - 1 } else { EDGE };
            // Сплошь до Мурграда. Пекарня — первой, у самой площадки.
            run.from = CAMP + side * (SQUARE + 1);
            run.dir = side;
            run.room = (middle - side * (HALF + 1) - run.from) * side + 1;
            run.count = None;
            run.end = Some(floor);
            let near = self.build_run(&mut city, &mut rng, &run);
            // Канатка идёт к Мурграду, если до него есть несколько кварталов.
            to_village = near >= 4;
            dir = if to_village { side } else { -side };

            // За площадью, в сторону от деревни — ратуша с часами.
            let rest = (HOUSES - near).max(WINGS.0 + WINGS.1);
            let wing = ((rest * 3 + 2) / 5).max(WINGS.0);
            run.from = CAMP - side * (SQUARE + 1);
            run.dir = -side;
            run.room = (run.from - border(-side)) * side + 1;
            run.count = Some(wing);
            run.first = match city.bakery {
                Some(_) => &[Kind::Hall],
                None => &[Kind::Bakery, Kind::Hall],
            };
            run.end = None;
            self.build_run(&mut city, &mut rng, &run);

            // За Мурградом: деревня — старая часть города, а не его край.
            run.from = middle + side * (HALF + 1);
            run.dir = side;
            run.room = (border(side) - run.from) * side + 1;
            run.count = Some((rest - wing).max(WINGS.1));
            run.first = &[];
            run.start = floor;
            run.garden = false;
            self.build_run(&mut city, &mut rng, &run);
            city.span = (middle - HALF - 1, middle + HALF + 1);
        } else {
            self.build_run(&mut city, &mut rng, &run);
            run.from = CAMP - SQUARE - 1;
            run.dir = -1;
            run.room = run.from - EDGE + 1;
            run.count = Some(HOUSES / 2);
            run.first = &[Kind::Hall];
            self.build_run(&mut city, &mut rng, &run);
        }
        for x in 0..W {
            if city.leveled[x as usize] {
                city.span = (city.span.0.min(x), city.span.1.max(x));
            }
        }
        self.sort_shops();
        self.climb_balconies(&mut city);
        city.cable = self.plan_cable(&city, dir, to_village);
        self.city = Some(city);
    }

    /// Трава на высоте floor, выше небо, ниже земля до прежней травы.
    /// Глубже старой поверхности город ничего не трогает.
    fn pave(&mut self, city: &mut City, from: i32, to: i32, floor: i32) {
        for x in from.max(1)..to.min(W - 1) {
            for y in 0..floor {
                self.set(x, y, AIR);
            }
            for y in floor..(self.top(x).max(floor) + 1).min(H - 1) {
                self.set(x, y, if y == floor { GRASS } else { DIRT });
            }
            // Под новой травой — земля, а не пещера или вода у самого пола.
            for y in floor + 1..(floor + 3).min(H - 1) {
                if matches!(self.tile(x, y), AIR | GRASS | MOSS | WATER) {
                    self.set(x, y, DIRT);
                }
            }
            self.surface[x as usize] = floor as u8;
            city.leveled[x as usize] = true;
        }
    }

    /// Клетки, которые выровнял город: от неба над крышами до двух рядов под улицей
    /// (`World.city_cells`). Миру, где город ещё стоял по-старому, их кладут поверх своих.
    pub(crate) fn city_cells(&self) -> Vec<(Cell, u8)> {
        let leveled = self.city.iter().flat_map(|city| &city.leveled);
        let columns = (0..).zip(leveled).filter(|&(_, &leveled)| leveled);
        let cells = columns.flat_map(|(x, _)| {
            let street = self.top(x);
            let rows = (street - HEADROOM).max(0)..(street + 3).min(H);
            rows.map(move |y| (Cell { x, y }, self.tile(x, y)))
        });
        cells.collect()
    }

    /// Возвращает, сколько домов встало.
    fn build_run(&mut self, city: &mut City, rng: &mut Rng, run: &Run) -> i32 {
        let mut blocks = self.draw_blocks(rng, run);
        // Город кончается на берегу: квартал у воды и всё за ним не строим.
        let wet = blocks.iter().position(|block| {
            let left = run.left(block);
            let right = left + block.width;
            left < 2
                || right > W - 2
                || ((left - 1).max(0)..(right + 1).min(W)).any(|x| self.top(x) >= SEA - 1)
        });
        if let Some(wet) = wet {
            blocks.truncate(wet);
        }

        let mut floors = Vec::new();
        let mut floor = run.start;
        for (k, block) in blocks.iter().enumerate() {
            floor = match run.end {
                // Между площадью и Мурградом — ровный уклон.
                Some(end) => {
                    let share = (k + 1) as f64 / (blocks.len() + 1) as f64;
                    let line = f64::from(run.start) + f64::from(end - run.start) * share;
                    (line + 0.5) as i32
                }
                // Иначе пол идёт за рельефом, не круче ступеньки на квартал.
                None if k == 0 => run.start,
                None => {
                    let left = run.left(block);
                    let top = (left..left + block.width).map(|x| self.top(x)).min();
                    clamp(top.unwrap(), floor - 1, floor + 1)
                }
            };
            floors.push(floor);
        }

        let last = run.from + run.dir * (run.room - 1);
        let (low, high) = (run.from.min(last), run.from.max(last));
        let mut built = run.from;
        let mut count = 0;
        for (k, (block, floor)) in blocks.into_iter().zip(floors).enumerate() {
            let left = run.left(&block);
            let right = left + block.width;
            // Переулок лежит на высоте своего квартала, ступенька — у следующего.
            let gap = block.gap;
            let alley = if run.dir > 0 { right } else { left - gap };
            let fits = alley >= low && alley + gap - 1 <= high;
            let from = left.min(alley).max(low);
            let to = right.max(alley + gap).min(high + 1);
            self.pave(city, from, to, floor);
            built = if run.dir > 0 { alley + gap } else { alley - 1 };
            let mut edge = if run.dir > 0 { left } else { right };
            for house in block.houses {
                let (a, b) = house.footprint();
                let lot = if run.dir > 0 { edge } else { edge - (b - a) };
                edge += (b - a) * run.dir;
                self.protect(lot, floor, b - a, 2);
                city.lots.push((lot, lot + b - a));
                match house.kind {
                    Kind::Bakery => {
                        city.bakery = Some(self.houses.len());
                        self.signs.push(Sign {
                            cell: Cell {
                                x: lot,
                                y: floor - 1,
                            },
                            title: "Пекарня".to_string(),
                            notice: "Пекарня: печь внутри — мука, яйцо, вишни и уголь в пирог"
                                .to_string(),
                        });
                    }
                    Kind::Hall => city.hall = Some(self.houses.len()),
                    _ => (),
                }
                self.houses.push(Lot {
                    cell: Cell {
                        x: lot - a,
                        y: floor,
                    },
                    house,
                });
                count += 1;
            }
            let side = |x: i32| f64::from(x * 16);
            city.strolls.push(Stroll {
                number: self.street_things(city),
                walk: (side(from) + 12.0, side(to) - 12.0),
                y: side(floor) - 11.0,
                balcony: None,
            });
            let post = if run.dir > 0 { alley } else { alley + gap - 1 };
            if !fits || !(3..W - 3).contains(&post) {
                continue;
            }
            self.place_lamp(Cell { x: post, y: floor }, run.dir);
            city.lamp_posts.push(post);
            let at = |dx: i32| Cell {
                x: post + dx * run.dir,
                y: floor,
            };
            // Дерево растёт в сквере и через переулок, первое на отрезке — каучуковое.
            let (tree, is_first) = if gap == GARDEN {
                city.wheat.push(at(2));
                city.nests.push(at(8));
                (at(5), true)
            } else if k % 2 == usize::from(run.garden) {
                (at(2), k <= 1)
            } else {
                continue;
            };
            if is_first && self.grows_rubber() {
                city.rubber.push(tree);
            } else {
                city.trees.push(tree);
            }
        }
        // Остаток улицы перед Мурградом — уже на его высоте.
        if let Some(end) = run.end {
            if (low..=high).contains(&built) {
                self.pave(city, built.min(last), built.max(last) + 1, end);
            }
        }
        count
    }

    fn draw_blocks(&self, rng: &mut Rng, run: &Run) -> Vec<Block> {
        let mut blocks: Vec<Block> = Vec::new();
        let mut block: Option<(Block, usize)> = None;
        let mut first = run.first.iter();
        let mut next = first.next();
        let mut used = 0;
        let mut total = 0;
        while run.count.is_none_or(|count| total < count) {
            let mut budget = rng.int(5, 8);
            let mut style = BAKERY;
            if next == Some(&Kind::Bakery) {
                budget = rng.int(10, 13);
            } else {
                style = 7 + rng.pick(3) as u8;
            }
            let seed = i64::from(rng.word());
            let hall = next == Some(&Kind::Hall);
            let house = House::draft(style, hall, seed, budget, self.biome);
            let (left, right) = house.footprint();
            let width = right - left;
            let (current, _) = block.get_or_insert_with(|| {
                let garden = run.garden && blocks.is_empty();
                let empty = Block {
                    offset: used,
                    width: 0,
                    gap: if garden { GARDEN } else { ALLEY },
                    houses: Vec::new(),
                };
                (empty, rng.int(2, 4) as usize)
            });
            if used + width > run.room {
                break;
            }
            next = first.next();
            current.houses.push(house);
            current.width += width;
            used += width;
            total += 1;
            if let Some((full, _)) = block.take_if(|(b, size)| b.houses.len() >= *size) {
                used += full.gap;
                blocks.push(full);
            }
        }
        blocks.extend(block.map(|(b, _)| b).filter(|b| !b.houses.is_empty()));
        blocks
    }

    /// Лавки по кругу от площади: банк, рыбная, зелёная, игрушки. Иначе в городе могло
    /// не оказаться ни банка, ни рыбной лавки.
    fn sort_shops(&mut self) {
        let mut shops: Vec<(i32, i32, usize)> = self
            .houses
            .iter()
            .enumerate()
            .filter(|(_, lot)| lot.house.awning.is_some())
            .map(|(i, lot)| {
                let twice = 2 * lot.cell.x + lot.house.cols;
                ((twice - 2 * CAMP).abs(), lot.cell.x, i)
            })
            .collect();
        shops.sort_unstable();
        for (k, (_, _, i)) in shops.into_iter().enumerate() {
            self.houses[i].house.awning = Some([2, 0, 1, 3][k % 4]);
        }
    }

    /// Сколько вещей уже стоит на улицах (`village_decor`): фонари, фонтан, вывеска пекарни
    /// и сами горожане.
    fn street_things(&self, city: &City) -> i64 {
        let single = [self.village.is_some(), city.bakery.is_some()];
        let single = single.into_iter().filter(|&stands| stands).count();
        (self.lamps.len() + single + city.strolls.len()) as i64
    }

    /// В домах с балкончиком горожанин чаще всего стоит на одном из них. Жребий тянет чертёж
    /// дома, поэтому прохожие и фонари от него не сдвигаются.
    fn climb_balconies(&self, city: &mut City) {
        for (i, Lot { cell, house }) in self.houses.iter().enumerate() {
            if house.kind != Kind::Town || house.balconies.is_empty() {
                continue;
            }
            let seed = i64::from(hash::text(&house.signature())) ^ BALCONY_SALT;
            let mut rng = Rng::new(seed);
            if !rng.chance(0.6) {
                continue;
            }
            let last = house.balconies.len() as i32 - 1;
            let corner = house.balconies[rng.int(0, last) as usize];
            let left = f64::from((cell.x * 16) as f32 + corner.0);
            let top = f64::from((cell.y * 16) as f32 + corner.1);
            city.strolls.push(Stroll {
                number: self.street_things(city),
                walk: (left + 7.0, left + 27.0),
                y: top - 4.0,
                balcony: Some((i, corner)),
            });
        }
    }

    fn plan_cable(&self, city: &City, dir: i32, to_village: bool) -> Option<Cable> {
        let start = CAMP + dir * (SQUARE - 2);
        let (left, right) = city.span;
        let row = (left..=right).map(|x| self.top(x)).min().unwrap() - CABLE;
        if row < 4 {
            return None;
        }
        let village = self.village.as_ref().map(|village| village.cell.x);
        let far = match village {
            Some(middle) if to_village => middle - dir * HALF,
            _ if dir > 0 => right,
            _ => left,
        };
        let end = (0..48)
            .map(|k| far - dir * k)
            .take_while(|x| (x - start) * dir >= 24)
            .find(|&x| self.cable_spot(city, village, x, row))?;
        // Каждая следующая опора — самая дальняя, до которой хватает каната.
        let mut posts = vec![start];
        let mut last = start;
        while (end - last).abs() > SPAN {
            last = (17..=SPAN)
                .rev()
                .map(|reach| last + dir * reach)
                .find(|&x| self.cable_spot(city, village, x, row))
                .unwrap_or(last + dir * SPAN);
            posts.push(last);
        }
        if let [.., before, last] = posts[..] {
            if (end - last).abs() < 16 && (end - before).abs() <= SPAN + 4 {
                posts.pop();
            }
        }
        posts.push(end);
        let ground = |x: i32| Cell {
            x,
            y: self.top(x) - 1,
        };
        let mut pylons = vec![ground(start)];
        pylons.extend(posts.into_iter().map(|x| Cell { x, y: row }));
        pylons.push(ground(end));
        let square = self.top(start) - 1;
        let beside = |dx: i32| Cell {
            x: start - dir * dx,
            y: square,
        };
        Some(Cable {
            pylons,
            lever: beside(2),
            ember: beside(4),
            to_village,
        })
    }

    /// Свободная улица без дома, столбика и дерева или самый край Мурграда,
    /// а до каната — пустое небо.
    fn cable_spot(&self, city: &City, village: Option<i32>, x: i32, row: i32) -> bool {
        if !(3..=W - 4).contains(&x) {
            return false;
        }
        let edge = village.is_some_and(|middle| (HALF - 2..=HALF).contains(&(x - middle).abs()));
        let built = city.lots.iter().any(|&(a, b)| (a..b).contains(&x));
        let busy = !city.leveled[x as usize] || built || city.lamp_posts.contains(&x);
        let mut plants = city
            .trees
            .iter()
            .chain(&city.wheat)
            .chain(&city.nests)
            .chain(&city.rubber);
        (edge || !busy)
            && plants.all(|plant| plant.x != x)
            && (row..self.top(x)).all(|y| self.tile(x, y) == AIR)
    }
}
