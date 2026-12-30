//! Постройки из файла мира, пост соседа и его порт котолётов (docs/world-packs.md). Их ставит генератор — после озёр и до
//! растений (`World._place_pack_structures`, `_place_keeper`, `_place_port`): дикие деревья сажаются уже вокруг них.
//! Поэтому они нужны и миру из сохранения, хотя сами давно лежат в нём: иначе половина его деревьев выросла бы не там.

use super::{hidden::HALF, Area, Cell, Machine, World, CAMP, H, W};
use crate::{
    catalog::{Item, Machine as Kind, Names, Place, Tile},
    clockwork::Tape,
    godot::Variant,
    inventory::{stow, Stack},
    keeper::{Charter, Port},
    state::State,
    terrain::tile::{AIR, DIRT, GRASS, STEEL},
};
use alloc::{borrow::ToOwned, format, string::String, sync::Arc, vec::Vec};
use core::mem::replace;

/// Что файл мира велит построить и кто за этим смотрит.
#[derive(Clone, Debug, Default, PartialEq, State)]
pub(crate) struct Builds {
    pub list: Vec<Build>,
    pub charter: Option<Charter>,
}

/// Что из этого встало и где: по порядку построек файла. `None` — такой не нашлось места.
#[derive(Clone, Debug, Default, PartialEq, State)]
pub(crate) struct Town {
    pub builds: Builds,
    pub stood: Vec<Option<Area>>,
    /// Где стоит котолёт порта. Доска его склада помнит это и сама, но ей бывает негде встать.
    pub port: Option<Cell>,
}

/// Что встало в мире, где уже живут.
#[derive(Default)]
pub(crate) struct Late {
    pub machines: Vec<(Cell, Machine)>,
    /// Клетки, которые ради этого сменились.
    pub cells: Vec<(Cell, u8)>,
}

/// Постройка-рисунок.
#[derive(Clone, Debug, PartialEq, State)]
pub(crate) struct Build {
    pub name: String,
    /// На сколько клеток её середина правее лагеря.
    x: i32,
    stand: Stand,
    /// Высота земли, на которую рассчитывал автор.
    ground: i32,
    wide: i32,
    pub rows: Vec<Vec<Dot>>,
    /// Из чего она: все блоки её легенды.
    pub blocks: Vec<Tile>,
    chest: Vec<Stack>,
    /// Мячик её площадки: его выкатывает сосед.
    pub ball: Option<Item>,
}

/// Стоит на земле, висит над ней или лежит под ней — на столько клеток.
#[derive(Clone, Copy, Debug, PartialEq, State)]
enum Stand {
    Ground,
    Sky(i32),
    Under(i32),
}

/// Как встала постройка: сводка для автора файла (`World.pack_structures`).
pub(crate) struct Account<'a> {
    pub name: &'a str,
    /// Где она стоит, а если не встала — куда хотела.
    pub area: Area,
    pub is_built: bool,
    /// Почему стоит не там, где назвал автор, или не стоит вовсе.
    pub why: String,
}

/// Клетка рисунка.
#[derive(Clone, Debug, PartialEq, State)]
pub(crate) enum Dot {
    /// Остаётся какой была.
    Keep,
    Tile(u8),
    Chest,
    Machine(Kind, Vec<(String, Variant)>),
}

/// Пределы файла мира (`WorldPack.MAX_*`).
pub(crate) const TALL: usize = 40;
pub(crate) const WIDE: usize = 48;
pub(crate) const BUILDS: usize = 12;
pub(crate) const MACHINES: usize = 48;
pub(crate) const SETTINGS: usize = 8;
/// Букв в имени постройки и разных вещей в её сундуке.
pub(crate) const NAME: usize = 40;
pub(crate) const CHEST: usize = 8;
const SLOTS: usize = 24;
/// Что можно нарисовать в постройке (`WorldPack.MACHINES_OK`).
pub(crate) const DRAWN: [Kind; 27] = [
    Kind::Ember,
    Kind::ColorGlass,
    Kind::Shutter,
    Kind::Lever,
    Kind::Button,
    Kind::Plate,
    Kind::Sensor,
    Kind::SignalLamp,
    Kind::Piano,
    Kind::Launcher,
    Kind::Latch,
    Kind::Delay,
    Kind::Blinker,
    Kind::Dispenser,
    Kind::Clockwork,
    Kind::Mirror,
    Kind::Prism,
    Kind::Mixer,
    Kind::Counter,
    Kind::CatBed,
    Kind::Barrel,
    Kind::Screen,
    Kind::Goal,
    Kind::Hoop,
    Kind::Oven,
    Kind::Cauldron,
    Kind::FlowerLamp,
];
/// Дальше стольких клеток от своей земли постройка верит генератору.
const GROUND_OFF: i32 = 10;
/// Площадка порта: столько клеток слева и справа от котолёта, сам он и небо над ним.
const PORT: (i32, i32) = (5, 3);
const ROCKET: i32 = 7;
const SKY: i32 = 14;
/// Глубже стольких клеток под площадкой не подсыпают.
const FILL: i32 = 12;

pub(crate) fn cut(text: &str, most: usize) -> String {
    text.trim().chars().take(most).collect()
}

pub(crate) fn whole(part: &Variant, key: &str, usual: i64, range: (i32, i32)) -> i32 {
    let number = part.int(key, usual);
    number.clamp(range.0.into(), range.1.into()) as i32
}

/// Точная клетка `[x, y]`.
pub(crate) fn exact(part: &Variant, key: &str) -> Option<Cell> {
    let [x, y] = part.get(key)?.as_array()? else {
        return None;
    };
    let side = |side: &Variant| side.as_int().map(|n| n.clamp(0, i32::MAX.into()) as i32);
    Some(Cell {
        x: side(x)?,
        y: side(y)?,
    })
}

/// Сколько клеток от лагеря. Не названо — `None`.
pub(crate) fn aside(part: &Variant) -> Option<i32> {
    let x = part.get("x")?.as_float()?;
    Some(x.clamp(-300., 300.) as i32)
}

/// `[["ПРЕДМЕТ", сколько], …]`, не больше `most` строк. `None` — такого предмета нет.
pub(crate) fn stacks(list: &[Variant], most: usize, names: Names) -> Option<Vec<Stack>> {
    let line = |line: &Variant| {
        let [item, count] = line.as_array()? else {
            return None;
        };
        let item = item.as_str()?;
        let item = names.item(item).or_else(|| Item::dropped(item))?;
        Some(Stack::new(item, count.as_int()?.clamp(1, 999) as u32))
    };
    list.iter().take(most).map(line).collect()
}

/// Машина рисунка: её вид и поля записи — поворот и настройки (`WorldPack._machine_spec`).
fn machine(spec: &Variant, names: Names) -> Option<Dot> {
    let item = Item::from_key(spec.text("item", ""))?;
    let Place::Machine(kind) = item.place() else {
        return None;
    };
    let state = spec.get("state").and_then(Variant::as_dictionary);
    let state = state.map_or(&[][..], |state| &state.0);
    if !DRAWN.contains(&kind) || state.len() > SETTINGS {
        return None;
    }
    let mut fields = Vec::from([("dir".to_owned(), whole(spec, "dir", 0, (0, 7)).into())]);
    for (key, value) in state {
        let (key, value) = (key.as_str()?, value.clone());
        let value = match (key, &value) {
            // Лента и образец груза записаны словами.
            ("tape", Variant::String(words)) => Tape::read_words(words).ok()?.numbers().collect(),
            ("want", Variant::String(item)) => i64::from(names.item(item)?.0).into(),
            (_, Variant::Float(n)) if *n == f64::from(*n as i32) => i64::from(*n as i32).into(),
            (_, Variant::Array(list)) => {
                let numbers = list.iter().map(Variant::as_int);
                numbers.collect::<Option<Vec<i64>>>()?.into_iter().collect()
            }
            _ => value,
        };
        fields.push((key.to_owned(), value));
    }
    Some(Dot::Machine(kind, fields))
}

impl Build {
    fn read(saved: &Variant, number: usize, names: Names) -> Option<Self> {
        let unnamed = format!("постройка {}", number + 1);
        let rows: Vec<&str> = saved
            .list("rows")
            .iter()
            .map(Variant::as_str)
            .collect::<Option<_>>()?;
        let wide = rows.iter().map(|row| row.chars().count()).max()?;
        if rows.len() > TALL || wide > WIDE {
            return None;
        }
        let legend = saved.get("legend").and_then(Variant::as_dictionary);
        let legend = legend.map_or(&[][..], |legend| &legend.0);
        let dot = |sign: char| {
            let known = legend.iter().find(|(key, _)| {
                let key = key.as_str().unwrap_or_default();
                key.chars().eq([sign])
            });
            match known {
                Some((_, spec @ Variant::Dictionary(_))) => machine(spec, names),
                Some((_, value)) => match value.as_str()? {
                    "keep" => Some(Dot::Keep),
                    "chest" => Some(Dot::Chest),
                    tile => names.tile(tile).map(|tile| Dot::Tile(tile.0)),
                },
                None if sign == ' ' => Some(Dot::Keep),
                None if sign == '.' => Some(Dot::Tile(AIR)),
                None => None,
            }
        };
        let rows = rows.iter().map(|row| row.chars().map(dot).collect());
        let rows: Vec<Vec<Dot>> = rows.collect::<Option<_>>()?;
        let is_machine = |dot: &&Dot| matches!(dot, Dot::Machine(..));
        if rows.iter().flatten().filter(is_machine).count() > MACHINES {
            return None;
        }
        let depth = whole(saved, "depth", 12, (0, 60));
        let block = |(_, value): &(Variant, Variant)| names.tile(value.as_str()?);
        let ball = names.item(saved.text("ball", ""));
        Some(Self {
            name: cut(saved.text("name", &unnamed), NAME),
            x: whole(saved, "x", 40, (-300, 300)),
            stand: match saved.text("place", "ground") {
                "sky" => Stand::Sky(depth),
                "underground" => Stand::Under(depth),
                _ => Stand::Ground,
            },
            ground: whole(saved, "ground", 0, (0, 160)),
            wide: wide as i32,
            rows,
            blocks: legend.iter().filter_map(block).collect(),
            chest: stacks(saved.list("chest"), CHEST, names)?,
            ball: ball.filter(|&ball| matches!(ball, Item::BALL | Item::BASKETBALL)),
        })
    }
}

impl Build {
    /// Левый столбец там, где её назвал автор.
    fn wanted(&self) -> i32 {
        CAMP + self.x - self.wide / 2
    }

    /// Левый столбец ближайшего к нему места. `None` — в мире тесно.
    fn spot(&self, site: &Site) -> Option<i32> {
        let wide = self.wide;
        let fits = |&x: &i32| x >= 3 && x + wide <= W - 3 && site.is_free(x, wide);
        around(self.wanted(), 1).find(fits)
    }
}

impl Builds {
    /// Разделы `structures` и `keeper`. `None` — в них то, чего здесь не построить.
    pub fn read(file: &Variant, names: Names) -> Option<Self> {
        let builds = file.list("structures").iter().take(BUILDS).zip(0..);
        let list = builds.map(|(saved, number)| Build::read(saved, number, names));
        let list: Vec<Build> = list.collect::<Option<_>>()?;
        let keeper = file.get("keeper");
        let keeper = keeper.filter(|keeper| !keeper.text("name", "").trim().is_empty());
        let charter = match keeper {
            Some(saved) => Some(Charter::read(saved, &list, names)?),
            None => None,
        };
        Some(Self { list, charter })
    }
}

/// Что уже стоит: постройки по именам и место соседа.
struct Site<'a> {
    stood: Vec<(&'a str, Area)>,
    /// Отрезки столбцов, куда не строят: лагерь и деревня.
    closed: Vec<(i32, i32)>,
    post: Option<Cell>,
}

impl Site<'_> {
    fn is_free(&self, x: i32, wide: i32) -> bool {
        let clear = |from: i32, to: i32| x >= to || x + wide <= from;
        self.closed.iter().all(|&(from, to)| clear(from, to))
            && self
                .stood
                .iter()
                .all(|(_, area)| clear(area.x - 2, area.x + area.w + 2))
    }
}

/// Сначала само место, потом всё дальше в обе стороны.
fn around(want: i32, side: i32) -> impl Iterator<Item = i32> {
    (0..W).flat_map(move |far| [want + side * far, want - side * far])
}

impl World {
    /// Отрезки столбцов, где чужое не строят и не копают: лагерь и деревня (`World._pack_keepout`).
    pub(crate) fn closed(&self) -> Vec<(i32, i32)> {
        let mut closed = Vec::from([(CAMP - 20, CAMP + 20)]);
        if let Some(village) = &self.village {
            closed.push((village.cell.x - HALF - 3, village.cell.x + HALF + 4));
        }
        closed
    }

    /// Как встали постройки файла мира, по порядку.
    pub(crate) fn accounts(&self) -> Vec<Account<'_>> {
        let Some(town) = &self.town else {
            return Vec::new();
        };
        let mut site = Site {
            stood: Vec::new(),
            closed: self.closed(),
            post: None,
        };
        let mut accounts = Vec::new();
        for (build, stood) in town.builds.list.iter().zip(&town.stood) {
            let (wanted, found) = (build.wanted(), build.spot(&site));
            let (left, why) = match (stood, found) {
                (Some(area), _) if area.x == wanted => (wanted, String::new()),
                (Some(area), _) => {
                    let by = area.x - wanted;
                    let why = format!("сдвинута на {by} от лагеря, деревни или другой постройки");
                    (area.x, why)
                }
                (None, Some(left)) => (left, "по высоте не влезает".into()),
                (None, None) => (wanted, "некуда поставить".into()),
            };
            site.stood.extend(stood.map(|area| (&build.name[..], area)));
            let size = Area {
                x: left,
                y: 0,
                w: build.wide,
                h: build.rows.len() as i32,
            };
            accounts.push(Account {
                name: &build.name,
                area: stood.unwrap_or(size),
                is_built: stood.is_some(),
                why,
            });
        }
        accounts
    }

    /// Построить всё, что назвал файл мира.
    pub(super) fn place_town(&mut self, builds: Builds) -> Town {
        let mut site = Site {
            stood: Vec::new(),
            closed: self.closed(),
            post: None,
        };
        let (mut stood, mut port) = (Vec::new(), None);
        for build in &builds.list {
            let area = self.place_build(build, builds.charter.as_ref(), &site);
            site.stood.extend(area.map(|area| (&build.name[..], area)));
            stood.push(area);
        }
        if let Some(keeper) = &builds.charter {
            site.post = self.place_post(keeper, &site);
            let wanted = keeper.port.as_ref();
            port = wanted.and_then(|port| self.place_port(port, &site, true));
        }
        Town {
            stood,
            port,
            builds,
        }
    }

    /// Соседа или порт дописали в файл мира, когда в нём уже жили (`World.ensure_keeper`, `ensure_port`): ставим их сейчас
    /// и ничего не ровняем. `tiles` и `taken` — клетки и постройки этого мира, у порта его доска помнит, где котолёт.
    pub(crate) fn place_late(&mut self, tiles: &[u8], taken: Vec<(Cell, Machine)>) -> Late {
        let Some(town) = self.town.clone() else {
            return Late::default();
        };
        let Some(keeper) = &town.builds.charter else {
            return Late::default();
        };
        let post = taken.iter().find_map(|(cell, machine)| {
            matches!(machine, Machine::Drawn(Kind::KeeperPost, _)).then_some(*cell)
        });
        let is_port = |(_, machine): &(Cell, Machine)| matches!(machine, Machine::Drawn(Kind::Storage, fields) if !fields.is_empty());
        let port = keeper.port.as_ref();
        let port = port.filter(|_| !taken.iter().any(is_port));
        if post.is_some() && port.is_none() {
            return Late::default();
        }
        let known = taken.len();
        let fresh = (
            replace(&mut self.tiles, tiles.into()),
            replace(&mut self.machines, taken),
        );
        let stood = town.builds.list.iter().zip(&town.stood);
        let stood = stood.filter_map(|(build, area)| Some((&build.name[..], (*area)?)));
        let mut site = Site {
            stood: stood.collect(),
            closed: self.closed(),
            post,
        };
        if post.is_none() {
            site.post = self.place_post(keeper, &site);
        }
        if let Some(port) = port {
            let port = self.place_port(port, &site, false);
            self.town = Some(Arc::new(Town {
                port,
                ..Town::clone(&town)
            }));
        }
        let changed = self.tiles.iter().zip(tiles).zip(0..);
        let changed = changed.filter(|((now, was), _)| now != was);
        let changed = changed.map(|((&now, _), i)| {
            let cell = Cell { x: i % W, y: i / W };
            (cell, now)
        });
        let late = Late {
            cells: changed.collect(),
            machines: self.machines.split_off(known),
        };
        (self.tiles, self.machines) = fresh;
        late
    }

    fn is_solid(&self, x: i32, y: i32) -> bool {
        Tile(self.tile(x, y)).is_solid(&self.blocks)
    }

    fn is_empty(&self, cell: Cell) -> bool {
        self.tile(cell.x, cell.y) == AIR && self.machine(cell).is_none()
    }

    /// Клетка над верхним твёрдым блоком столбца.
    fn floor(&self, x: i32) -> Option<i32> {
        let top = (3..H - 3).find(|&y| self.is_solid(x, y))?;
        Some(top - 1)
    }

    /// Постройка отъезжает к ближнему свободному месту. `None` — не встала.
    fn place_build(
        &mut self,
        build: &Build,
        keeper: Option<&Charter>,
        site: &Site,
    ) -> Option<Area> {
        let (wide, tall) = (build.wide, build.rows.len() as i32);
        let left = build.spot(site)?;
        let mut ground = self.top(left + wide / 2);
        if build.ground > 0 && (build.ground - ground).abs() <= GROUND_OFF {
            ground = build.ground;
        }
        let bottom = match build.stand {
            Stand::Ground => {
                for x in left..left + wide {
                    let top = self.top(x);
                    for y in top.min(ground)..=top.max(ground) {
                        let tile = match y - ground {
                            ..0 => AIR,
                            0 => GRASS,
                            _ => DIRT,
                        };
                        self.set(x, y, tile);
                    }
                    self.surface[x as usize] = ground as u8;
                }
                ground - 1
            }
            Stand::Sky(high) => ground - 1 - high,
            Stand::Under(deep) => ground + deep + tall - 1,
        };
        let top = bottom - tall + 1;
        if top < 2 || bottom > H - 5 {
            return None;
        }
        let is_later = keeper.is_some_and(|keeper| keeper.library.contains(&build.name));
        let is_kept = keeper.is_some_and(|keeper| keeper.holds(&build.name));
        let (mut chests, mut machines) = (Vec::new(), Vec::new());
        for (row, y) in build.rows.iter().zip(top..) {
            for (dot, x) in row.iter().zip(left..) {
                let cell = Cell { x, y };
                let tile = match dot {
                    Dot::Keep => continue,
                    Dot::Chest => {
                        chests.push(cell);
                        AIR
                    }
                    _ if is_later => AIR,
                    Dot::Tile(tile) => *tile,
                    Dot::Machine(kind, fields) => {
                        machines.push((cell, *kind, fields));
                        AIR
                    }
                };
                self.set(x, y, tile);
            }
        }
        for cell in chests {
            let chest = Machine::Chest {
                items: build.chest.clone(),
                permanent: false,
            };
            self.place_machine(cell, chest);
        }
        for (cell, kind, fields) in machines {
            let mut fields = fields.clone();
            if is_kept {
                // Забрать нельзя, а крутить и настраивать можно: сосед вернёт, как было.
                let flags = ["permanent", "turn_free", "kept"];
                fields.extend(flags.map(|flag| (flag.to_owned(), true.into())));
            }
            self.place_machine(cell, Machine::Drawn(kind, fields));
        }
        Some(Area {
            x: left,
            y: top,
            w: wide,
            h: tall,
        })
    }

    /// Пост соседа и его сундук — рядом на одном полу.
    fn place_post(&mut self, keeper: &Charter, site: &Site) -> Option<Cell> {
        let mine = site.stood.iter().find(|(name, _)| keeper.holds(name));
        let want = match (keeper.at, keeper.x) {
            (Some(at), _) => at.x,
            (None, Some(x)) => CAMP + x,
            (None, None) => mine.map_or(CAMP + 26, |(_, area)| area.x - 4),
        };
        let post = around(want, -1).find_map(|x| {
            let is_closed = keeper.at.is_none() && !site.is_free(x - 1, 4);
            if x < 4 || x + 1 > W - 4 || is_closed {
                return None;
            }
            let y = keeper.at.map(|at| at.y).or_else(|| self.floor(x))?;
            let post = Cell { x, y };
            let fits = |x| self.is_empty(Cell { x, y }) && self.is_solid(x, y + 1);
            ((3..=H - 4).contains(&y) && fits(x) && fits(x + 1)).then_some(post)
        })?;
        let fields = [("permanent", true.into()), ("kit", keeper.kit.into())];
        let fields = fields.map(|(key, value)| (key.to_owned(), value));
        self.place_machine(post, Machine::Drawn(Kind::KeeperPost, fields.into()));
        // Запас раскладывают по ячейкам, как положил бы котик.
        let (catalog, mut slots) = (self.catalog(), [Stack::EMPTY; SLOTS]);
        for &parcel in &keeper.stock {
            stow(&catalog, &mut slots, parcel);
        }
        let chest = Machine::Chest {
            items: slots.into_iter().filter(|slot| !slot.is_empty()).collect(),
            permanent: true,
        };
        self.place_machine(
            Cell {
                x: post.x + 1,
                ..post
            },
            chest,
        );
        Some(post)
    }

    /// Обжитая земля под котолёт: твёрдый пол в три клетки, а над ним ни блока, ни постройки.
    fn is_pad(&self, at: Cell) -> bool {
        (at.x - 1..=at.x + 1).all(|x| {
            let mut above = (at.y - ROCKET..=at.y).map(|y| Cell { x, y });
            self.is_solid(x, at.y + 1) && above.all(|cell| self.is_empty(cell))
        })
    }

    fn port_spot(&self, port: &Port, site: &Site, is_new: bool) -> Option<Cell> {
        if let Some(at) = port.at {
            return Some(Cell {
                x: at.x.clamp(4, W - 5),
                y: at.y.clamp(ROCKET + 2, H - 4),
            });
        }
        let (left, right) = PORT;
        let want = match (port.x, site.post) {
            (Some(x), _) => CAMP + x,
            (None, Some(post)) => post.x + left + 8,
            (None, None) => CAMP + 40,
        };
        let span = left + right + 1;
        around(want, 1).find_map(|x| {
            let from = x - left;
            if from < 4 || from + span > W - 4 || !site.is_free(from, span) {
                return None;
            }
            if let Some(post) = site.post {
                if post.x + 1 >= from - 1 && post.x <= from + span {
                    return None;
                }
            }
            let y = self.floor(x)?;
            let is_wet = |x| {
                [y, y + 1]
                    .iter()
                    .any(|&y| Tile(self.tile(x, y)).is_liquid())
            };
            let fits = (ROCKET + SKY..=H - 5).contains(&y) && !(from..from + span).any(is_wet);
            let at = Cell { x, y };
            (fits && (is_new || self.is_pad(at))).then_some(at)
        })
    }

    /// Площадка под котолётом, доска склада и сундук для билета. В новом мире площадка из плит, и небо над ней чистое, а в
    /// обжитом — только пол под самим котолётом и место его корпуса.
    fn place_port(&mut self, port: &Port, site: &Site, is_new: bool) -> Option<Cell> {
        let at = self.port_spot(port, site, is_new)?;
        let ground = at.y + 1;
        let pad = if is_new {
            at.x - PORT.0..at.x + PORT.1 + 1
        } else {
            for x in at.x - 1..=at.x + 1 {
                if !self.is_solid(x, ground) {
                    self.set(x, ground, STEEL);
                }
                for y in (at.y - ROCKET).max(0)..ground {
                    if self.machine(Cell { x, y }).is_none() {
                        self.set(x, y, AIR);
                    }
                }
            }
            0..0
        };
        for x in pad {
            for y in (ground - ROCKET - SKY).max(2)..ground {
                self.set(x, y, AIR);
            }
            self.set(x, ground, STEEL);
            let below = ground + 1..(H - 3).min(ground + FILL);
            for y in below {
                if self.is_solid(x, y) {
                    break;
                }
                self.set(x, y, DIRT);
            }
            if (0..W).contains(&x) {
                self.surface[x as usize] = ground as u8;
            }
        }
        let is_free = |desk: &Cell| {
            let fits = |x| self.is_empty(Cell { x, ..*desk }) && self.is_solid(x, desk.y + 1);
            (3..W - 4).contains(&desk.x)
                && (3..=H - 4).contains(&desk.y)
                && fits(desk.x)
                && fits(desk.x + 1)
        };
        let desk = match port.board {
            Some(board) => Some(board).filter(is_free),
            None => {
                let asides = [-4, -5, 3, 4, -6, 5, -7, 6].into_iter();
                let mut desks = asides.flat_map(|dx| {
                    [0, -1, 1, -2, 2].map(|dy| Cell {
                        x: at.x + dx,
                        y: at.y + dy,
                    })
                });
                desks.find(is_free)
            }
        };
        if let Some(desk) = desk {
            let place = Variant::Vector2i([at.x, at.y]);
            let fields = [("permanent", true.into()), ("port", place)];
            let fields = fields.map(|(key, value)| (key.to_owned(), value));
            self.place_machine(desk, Machine::Drawn(Kind::Storage, fields.into()));
            let chest = Machine::Chest {
                items: Vec::new(),
                permanent: true,
            };
            self.place_machine(
                Cell {
                    x: desk.x + 1,
                    ..desk
                },
                chest,
            );
        }
        Some(at)
    }
}
