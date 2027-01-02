//! Голова соседа: что он строит, когда чинить нечего (scripts/world/keeper_head.gd, `KeeperPost._head_*`). Отдохнул — выбирает
//! площадку и просит рисунок. Придумывает его служба рядом с сервером, а нет её или она молчит — он собирает постройку по
//! заготовкам ([`super::lot`]). Рисунок проверяет сам мир, у всех одинаково, и дальше сосед строит его, как чинит: по блоку
//! из своего сундука.

use super::{
    add, count_of,
    lot::invent,
    rules::{Print, Want},
    Keeper, Own, Post,
};
use crate::{
    catalog::{Item, Tile},
    godot::Variant,
    keeper::Case,
    rng::Rng,
    state::State,
    world::GameWorld,
    worldgen::{town::Dot, Area, Cell},
};
use alloc::{
    collections::BTreeSet,
    format,
    string::{String, ToString},
    vec::Vec,
};
use core::mem::take;

/// В постройке не меньше стольких блоков.
pub(super) const LEAST: u32 = 6;
/// Рисунок не подошёл — просит ещё, столько раз.
pub(super) const TRIES: i64 = 2;
/// Стольких секунд ответа ждёт, а потом собирает по заготовкам.
const PATIENCE: f64 = 600.0;
/// Поляны нет — ищет снова через столько секунд.
const LOOKS: f64 = 30.0;
/// Столько блоков одного вида он готов накопать сам.
const GATHERS: u32 = 80;
/// Названий прежних построек и примеров в просьбе, букв в названии.
pub(super) const NAMES: usize = 16;
const EXAMPLES: usize = 2;
pub(super) const TITLE: usize = 24;
/// Рядов в ответе, знаков в ряду и пояснений к ним. Дальше не читаем: ни на какой площадке столько не помещается, а ответ
/// уходит по сети каждому гостю.
const LONGEST: usize = 64;

/// Рисунок постройки: ответ на просьбу с этим номером.
#[derive(Clone, Debug, Default, PartialEq, State)]
pub struct Plan {
    pub seq: i64,
    pub name: String,
    /// Точка и пробел — воздух.
    pub rows: Vec<String>,
    /// Знак рисунка и блок, как его зовут в файле мира.
    pub legend: Vec<(String, String)>,
}

impl Plan {
    /// Ответ службы. `None` — в нём нет номера просьбы. Годится ли рисунок, решит сам мир.
    pub fn read(saved: &Variant) -> Option<Self> {
        let cut = |text: &str| text.chars().take(LONGEST).collect::<String>();
        let row = |row: &Variant| row.as_str().map(cut);
        let rows = saved.list("rows").iter().take(LONGEST).map(row);
        let legend = saved.get("legend").and_then(Variant::as_dictionary);
        let legend = legend.iter().flat_map(|legend| &legend.0).take(LONGEST);
        let legend = legend.map(|(sign, key)| {
            let [sign, key] = [sign, key].map(|word| cut(word.as_str().unwrap_or_default()));
            (sign, key)
        });
        Some(Self {
            seq: saved.get("seq")?.as_int()?,
            name: cut(saved.text("name", "")),
            rows: rows.collect::<Option<_>>().unwrap_or_default(),
            legend: legend.collect(),
        })
    }
}

/// Что стало с его затеей. Это читает взрослый в журнале сервера.
#[derive(Clone, Debug, PartialEq)]
pub enum Idea {
    /// Просит рисунок: номер просьбы и который это раз.
    Asks(i64, i64),
    /// Рисунок не подошёл, и чем.
    Refuses(String),
    /// Берётся строить: название и сколько в ней блоков.
    Begins(String, i64),
    /// Построил. Или блоки кончились, и осталось столько.
    Ends(String, i64),
    Trims(String, i64),
}

/// О чём он просит.
#[derive(Clone, Debug, PartialEq, State)]
pub(super) struct Ask {
    pub site: i64,
    pub area: Area,
    pub tries: i64,
    /// Чем не подошёл прошлый рисунок.
    pub error: String,
    /// Когда попросил, по своим часам.
    pub since: f64,
}

#[derive(Clone, Debug, Default, PartialEq, State)]
pub(super) struct Head {
    /// Есть ли у кого спросить: рядом с сервером бывает служба, которая придумывает.
    pub has_help: bool,
    /// Номер последней просьбы и сколько построек он придумал.
    pub seq: i64,
    pub count: i64,
    /// Названия прежних: повторяться он не любит.
    pub names: Vec<String>,
    pub ask: Option<Ask>,
    /// Что ему ответили.
    pub plan: Option<Plan>,
    #[state(skip)]
    pub news: Vec<Idea>,
}

/// Одна строка без управляющих знаков (`clean_text`).
pub(super) fn plain(text: &str, most: usize) -> String {
    let text = text.chars();
    let text: String = text
        .map(|letter| if letter < ' ' { ' ' } else { letter })
        .collect();
    text.trim().chars().take(most).collect()
}

/// Сколько клеток рисунка не держится за нижний ряд, даже углом. `None` — стоять ему не на чем (`_hanging`).
fn hanging(blocks: &BTreeSet<(i32, i32)>, bottom: i32) -> Option<usize> {
    let mut held: BTreeSet<(i32, i32)> = blocks
        .iter()
        .copied()
        .filter(|&(_, y)| y == bottom)
        .collect();
    let mut todo: Vec<(i32, i32)> = held.iter().copied().collect();
    while let Some((x, y)) = todo.pop() {
        for near in (-1..=1).flat_map(|dy| (-1..=1).map(move |dx| (x + dx, y + dy))) {
            if blocks.contains(&near) && held.insert(near) {
                todo.push(near);
            }
        }
    }
    (!held.is_empty()).then(|| blocks.len() - held.len())
}

/// Проверить рисунок (`KeeperHead.check`): помещается на площадке, блоки — из его списка и не больше, чем у него есть,
/// ничего не висит. `blocks` — блок, как его зовут, и сколько таких он может взять, `None` — сколько угодно. В ответе —
/// ряды одной ширины и знаки, а `Err` — что не так, словами для того, кто рисовал.
pub(super) fn check(
    plan: &Plan,
    (wide, tall): (i32, i32),
    blocks: &[(String, Option<u32>)],
) -> Result<Plan, String> {
    if plan.rows.is_empty() {
        return Err("rows: нужен список строк рисунка".into());
    } else if plan.rows.len() > tall as usize {
        let count = plan.rows.len();
        return Err(format!("строк {count} — на площадке помещается {tall}"));
    }
    // Воздух в конце ряда ничего не значит, а дописывают его часто.
    let rows = plan.rows.iter().map(|row| row.replace(' ', "."));
    let mut rows: Vec<String> = rows.map(|row| row.trim_end_matches('.').into()).collect();
    let width = rows.iter().map(|row| row.chars().count()).max();
    let width = width.unwrap_or(0);
    if width > wide as usize {
        return Err(format!(
            "в строке {width} символов — на площадке помещается {wide}"
        ));
    }
    let mut legend: Vec<(String, String)> = Vec::new();
    for (sign, key) in &plan.legend {
        if sign.chars().count() != 1 || sign == "." || sign == " " {
            return Err(format!(
                "legend: «{sign}» — нужен один символ, не точка и не пробел"
            ));
        }
        let key = key.trim();
        let known = blocks
            .iter()
            .find(|(known, _)| known.to_lowercase() == key.to_lowercase());
        let Some((known, _)) = known else {
            let names: Vec<&str> = blocks.iter().map(|(name, _)| name.as_str()).collect();
            return Err(format!(
                "legend: «{key}» — такого блока в списке нет (есть: {})",
                names.join(", ")
            ));
        };
        legend.retain(|(other, _)| other != sign);
        legend.push((sign.clone(), known.clone()));
    }
    let mut cells = BTreeSet::new();
    let (mut strange, mut used) = (String::new(), Vec::<(&str, u32)>::new());
    for (row, y) in rows.iter_mut().zip(0..) {
        let missing = width - row.chars().count();
        row.extend(core::iter::repeat_n('.', missing));
        for (sign, x) in row.chars().zip(0..).filter(|(sign, _)| *sign != '.') {
            cells.insert((x, y));
            let known = legend.iter().find(|(known, _)| known.chars().eq([sign]));
            match known {
                None if strange.contains(sign) => {}
                None => strange.push(sign),
                Some((_, key)) => match used.iter_mut().find(|(known, _)| known == key) {
                    Some((_, count)) => *count += 1,
                    None => used.push((key, 1)),
                },
            }
        }
    }
    if !strange.is_empty() {
        return Err(format!("символы без legend: {strange}"));
    }
    for (key, count) in used {
        let limit = blocks.iter().find(|(known, _)| known == key);
        let limit = limit.and_then(|&(_, limit)| limit);
        if let Some(limit) = limit.filter(|&limit| count > limit) {
            return Err(format!(
                "блока {key} в рисунке {count}, а есть только {limit} — рисуй из того, что есть"
            ));
        }
    }
    if cells.len() < LEAST as usize {
        let count = cells.len();
        return Err(format!("блоков {count} — нужно не меньше {LEAST}"));
    }
    match hanging(&cells, rows.len() as i32 - 1) {
        None => Err("нижняя строка пустая: постройка должна стоять на земле".into()),
        Some(0) => Ok(Plan {
            seq: plan.seq,
            name: plain(&plan.name, TITLE),
            rows,
            legend,
        }),
        Some(count) => Err(format!(
            "висит в воздухе блоков: {count} — каждый блок должен держаться за соседний или за землю"
        )),
    }
}

impl Keeper {
    /// Ждёт ли он рисунка.
    pub(super) fn is_waiting_for_plan(&self) -> bool {
        self.head.ask.is_some()
    }

    /// Номер просьбы, на которую он ждёт рисунка.
    pub fn asked(&self) -> Option<i64> {
        self.is_waiting_for_plan().then_some(self.head.seq)
    }

    /// Сколько построек он придумал за жизнь мира.
    pub fn invented(&self) -> i64 {
        self.head.count
    }

    /// Попросить рисунок (`_head_ask`).
    fn ask_for_plan(&mut self, ask: Ask) {
        self.head.seq += 1;
        self.head.plan = None;
        self.head.news.push(Idea::Asks(self.head.seq, ask.tries));
        self.head.ask = Some(ask);
    }
}

impl GameWorld {
    /// Рядом есть служба, которая придумывает соседу постройки: просить он будет её ([`GameWorld::keeper_ask`]).
    pub fn help_keeper(&mut self) {
        self.meet_keeper(|_, keeper, _| keeper.head.has_help = true);
    }

    /// Что ответили соседу. Опоздавший ответ — не его.
    pub fn answer_keeper(&mut self, plan: &Plan) {
        self.meet_keeper(|_, keeper, _| {
            let is_due = keeper.head.ask.is_some() && keeper.head.seq == plan.seq;
            keeper.head.plan = is_due.then(|| plan.clone());
        });
    }

    /// Что нового в его затеях с прошлого вопроса.
    pub fn take_keeper_ideas(&mut self) -> Vec<Idea> {
        let news = self.meet_keeper(|_, keeper, _| take(&mut keeper.head.news));
        news.unwrap_or_default()
    }

    fn meet_keeper<T>(
        &mut self,
        act: impl FnOnce(&mut Self, &mut Keeper, &Post) -> T,
    ) -> Option<T> {
        let i = self.keeper_post()?;
        self.with_keeper(i, act)
    }

    /// Чинить нечего или нечем — занимается своим: достроил — отдыхает, отдохнул — просит новый рисунок, пришёл рисунок —
    /// берётся строить (`_head_step`).
    pub(super) fn think_up(&mut self, keeper: &mut Keeper, post: &Post) {
        self.finish_works(keeper);
        let yards = &post.charter.yards;
        let is_alone = self.on_paper;
        if yards.count == 0 || keeper.is_inventing() || self.is_rested(keeper) {
            return;
        } else if keeper.is_waiting_for_plan() {
            return self.look_at_plan(keeper, post);
        } else if keeper.rest < yards.rest || !is_alone && !self.cats().any(|cat| !cat.is_dead()) {
            return;
        }
        let Some((site, area)) = self.pick_yard(keeper, post) else {
            if yards.columns.is_empty() {
                keeper.rest = (yards.rest - LOOKS).max(0.0);
            }
            return;
        };
        let blocks = self.keeper_blocks(keeper, post, site);
        let total: Option<u32> = blocks.iter().map(|&(_, count)| count).sum();
        if total.is_some_and(|total| total < LEAST * 2) {
            return;
        }
        let ask = Ask {
            site,
            area,
            tries: 0,
            error: String::new(),
            since: keeper.clock,
        };
        if keeper.head.has_help && !is_alone {
            keeper.ask_for_plan(ask);
        } else {
            self.invent_by_lot(keeper, post, ask);
        }
    }

    /// Куда строить новое: первая площадка, для которой нашлось место, а заняты все — та, где стоит его самая старая
    /// постройка. Её он перестроит на том же месте (`_head_pick_site`).
    fn pick_yard(&self, keeper: &Keeper, post: &Post) -> Option<(i64, Area)> {
        let taken: Vec<Area> = keeper.works.iter().map(|own| own.area).collect();
        let yards = &post.charter.yards;
        let is_empty = |site: &i64| keeper.works.iter().all(|own| own.site != *site);
        let mut sites = (0..yards.count).filter(is_empty);
        let new = if yards.columns.is_empty() {
            // Поляна у всех свободных номеров одна и та же.
            sites
                .next()
                .and_then(|site| Some((site, self.yard_for(post, site, &taken)?)))
        } else {
            sites.find_map(|site| Some((site, self.yard_for(post, site, &taken)?)))
        };
        new.or_else(|| {
            let oldest = keeper.works.iter().min_by_key(|own| own.number)?;
            Some((oldest.site, oldest.area))
        })
    }

    /// Его блоки и сколько каждых он пустит на постройку этой площадки: из сундука, из прежней постройки на ней и что
    /// накопает или нарубит сам. `None` — сколько угодно: ставится даром (`head_have`).
    fn keeper_blocks(
        &mut self,
        keeper: &mut Keeper,
        post: &Post,
        site: i64,
    ) -> Vec<(String, Option<u32>)> {
        let print = self.keeper_print(keeper, post);
        let mut stock = self.own_stock(keeper, post.cell);
        let old = keeper.works.iter().find(|own| own.site == site);
        for (cell, want) in old.iter().flat_map(|own| self.own_tiles(own)) {
            let is_there = self.cells.tile(cell.x, cell.y) == want.0;
            let item = print.cost(want);
            if is_there && item != Item::NONE {
                add(&mut stock, item, 1);
            }
        }
        let palette = post.charter.palette.iter();
        let blocks = palette.map(|&tile| {
            let count = match print.cost(tile) {
                Item::NONE => None,
                item => Some(count_of(&stock, item) + self.keeper_gathers(&print, post, item)),
            };
            (self.catalog.names().key(tile), count)
        });
        blocks.collect()
    }

    /// Чем должна быть каждая клетка его постройки, без повторов.
    pub(super) fn own_tiles(&self, own: &Own) -> Vec<(Cell, Tile)> {
        let cells = self.own_cells(own).into_iter();
        let cells: alloc::collections::BTreeMap<Cell, Want> = cells.collect();
        let tiles = cells.into_iter().filter_map(|(cell, want)| match want {
            Want::Tile(tile) => Some((cell, tile)),
            Want::Machine(_) => None,
        });
        tiles.collect()
    }

    /// Сколько такого он добудет сам.
    fn keeper_gathers(&self, print: &Print, post: &Post, item: Item) -> u32 {
        let dug = self.mine_count(print, post.cell, item, GATHERS as usize) as u32;
        let tree = self.tree_for(post.cell, &post.charter.name, item);
        let wood = tree.map_or(&[][..], |i| self.plants[i].kind.breed().wood);
        let wood = wood.iter().filter(|(known, _)| *known == item);
        let wood: u32 = wood.map(|(_, count)| count).sum();
        (dug + wood).min(GATHERS)
    }

    /// Пришёл ли ответ и годится ли рисунок. Не годится — просит заново и говорит, что не так, а потом отдыхает и просит
    /// уже другой (`_head_take`). Не ответили вовсе — собирает сам.
    fn look_at_plan(&mut self, keeper: &mut Keeper, post: &Post) {
        let plan = keeper.head.plan.take();
        let clock = keeper.clock;
        let is_late = |ask: &mut Ask| clock - ask.since >= PATIENCE;
        let ask = keeper
            .head
            .ask
            .take_if(|ask| plan.is_some() || is_late(ask));
        let Some(mut ask) = ask else {
            return;
        };
        let has_built = keeper.works.iter().any(|own| own.site == ask.site);
        if post.charter.yards.columns.is_empty() && !has_built {
            let taken: Vec<Area> = keeper.works.iter().map(|own| own.area).collect();
            if !self.is_glade_free(ask.area, post, &taken) {
                let Some(area) = self.glade_for(post, &taken) else {
                    keeper.rest = 0.0;
                    return;
                };
                ask.area = area;
            }
        }
        let Some(plan) = plan else {
            return self.invent_by_lot(keeper, post, ask);
        };
        let blocks = self.keeper_blocks(keeper, post, ask.site);
        match check(&plan, post.charter.yards.size, &blocks) {
            Ok(plan) => self.begin_own(keeper, post, &ask, plan),
            Err(why) => {
                keeper.head.news.push(Idea::Refuses(why.clone()));
                ask.tries += 1;
                if ask.tries > TRIES {
                    keeper.rest = 0.0;
                    return;
                }
                (ask.error, ask.since) = (why, keeper.clock);
                keeper.ask_for_plan(ask);
            }
        }
    }

    /// Собрать постройку по заготовке. Случай у всех миров один: он зависит от мира и от того, которая это постройка.
    fn invent_by_lot(&mut self, keeper: &mut Keeper, post: &Post, ask: Ask) {
        let blocks = self.keeper_blocks(keeper, post, ask.site);
        let seed = self.land.seed ^ ((keeper.head.count + 1) * 0x6d75_7221);
        let size = post.charter.yards.size;
        let plan = invent(&mut Rng::new(seed), size, &blocks, &keeper.head.names);
        let plan = plan.map(|plan| Plan {
            name: self.new_name(keeper, post, &plan.name),
            ..plan
        });
        match plan {
            Some(plan) => self.begin_own(keeper, post, &ask, plan),
            None => keeper.rest = 0.0,
        }
    }

    /// Название без повтора: «Мост», «Мост 2».
    fn new_name(&self, keeper: &Keeper, post: &Post, name: &str) -> String {
        let is_known = |name: &str| {
            let mut kept = post.town.builds.list.iter();
            keeper.head.names.iter().any(|known| known == name)
                || kept.any(|build| build.name == name)
        };
        let mut names = (2..).map(|number| format!("{name} {number}"));
        if is_known(name) {
            names.find(|name| !is_known(name)).unwrap_or_default()
        } else {
            name.into()
        }
    }

    /// Рисунок встаёт в эталон: дальше сосед строит его по блоку.
    fn begin_own(&mut self, keeper: &mut Keeper, post: &Post, ask: &Ask, plan: Plan) {
        let old = keeper.works.iter().position(|own| own.site == ask.site);
        let fill = match old {
            Some(i) => keeper.works[i].fill.clone(),
            None => self.yard_pits(ask.area),
        };
        let own = Own {
            site: ask.site,
            number: keeper.head.count,
            area: ask.area,
            fill,
            name: plan.name.clone(),
            rows: plan.rows,
            legend: plan.legend,
            is_busy: true,
            helpers: Vec::new(),
        };
        keeper
            .head
            .news
            .push(Idea::Begins(plan.name.clone(), own.size()));
        match old {
            Some(i) => keeper.works[i] = own,
            None => keeper.works.push(own),
        }
        let head = &mut keeper.head;
        head.count += 1;
        if !plan.name.is_empty() {
            head.names.push(plan.name);
            let extra = head.names.len().saturating_sub(NAMES);
            head.names.drain(..extra);
        }
        (keeper.rest, keeper.scan) = (0.0, 0.5);
        self.print = None;
        self.keeper_says(keeper, post, Case::Idea);
    }

    // ------------------------------------------------------------------ ПРОСЬБА

    /// Просьба соседа придумать постройку: её номер и всё, что надо знать тому, кто рисует (`KeeperHead.ask`). Ников и чата в
    /// ней нет, только число игроков. `None` — он ничего не просит.
    pub fn keeper_ask(&mut self) -> Option<(i64, Variant)> {
        // Спрашивает сервер, а гости об этом не знают. Мир от вопроса не меняется: эталон он сложит сам, своим ходом.
        let print = self.print.clone();
        let asked = self.meet_keeper(|world, keeper, post| {
            let ask = keeper.head.ask.clone()?;
            let file = world.describe_ask(&mut keeper.clone(), post, &ask);
            Some((keeper.head.seq, file))
        });
        self.print = print;
        asked.flatten()
    }

    fn describe_ask(&mut self, keeper: &mut Keeper, post: &Post, ask: &Ask) -> Variant {
        let charter = post.charter;
        let mut file = Variant::Nil;
        file.set("v", 1);
        file.set("seq", keeper.head.seq);
        file.set("t", self.unix);
        file.set("kind", "build");
        let mut world = Variant::Nil;
        world.set("title", self.host_title().unwrap_or_default());
        world.set("biome", self.land.biome.id());
        world.set("day", self.clock.day);
        let players = self.cats().filter(|cat| !cat.is_dead()).count();
        world.set("players", players as i64);
        world.set("free", self.free_spots(post.cell));
        file.set("world", world);
        let mut who = Variant::Nil;
        who.set("name", charter.name.as_str());
        who.set("prompt", charter.prompt.as_str());
        file.set("keeper", who);
        let mut site = Variant::Nil;
        site.set("w", charter.yards.size.0);
        site.set("h", charter.yards.size.1);
        file.set("site", site);
        let blocks = self.keeper_blocks(keeper, post, ask.site);
        let blocks = blocks.iter().zip(&charter.palette);
        let blocks = blocks.map(|((key, count), &tile)| {
            let mut block = Variant::Nil;
            block.set("key", key.as_str());
            block.set("name", self.catalog.tile_name(tile));
            block.set("have", count.map_or(-1, i64::from));
            block
        });
        file.set("palette", blocks.collect::<Variant>());
        file.set("examples", self.examples(post));
        let kept = post.town.builds.list.iter();
        let kept = kept.filter(|build| charter.holds(&build.name));
        let kept = kept.map(|build| build.name.as_str());
        let built: Vec<&str> = kept
            .chain(keeper.head.names.iter().map(String::as_str))
            .collect();
        let extra = built.len().saturating_sub(NAMES);
        file.set("built", built[extra..].iter().copied().collect::<Variant>());
        if !ask.error.is_empty() {
            file.set("error", ask.error.as_str());
        }
        file
    }

    /// Постройки файла, которые нарисованы одними его блоками и помещаются на площадке: по ним видно, как рисовать.
    fn examples(&self, post: &Post) -> Variant {
        const SIGNS: &str = "ABCDEFGHIJ";
        let (wide, tall) = post.charter.yards.size;
        let palette = &post.charter.palette;
        let builds = post.town.builds.list.iter();
        let builds = builds.filter(|build| post.charter.holds(&build.name));
        let drawn = builds.filter_map(|build| {
            let sign = |dot: &Dot| match dot {
                Dot::Tile(tile) if *tile == Tile::AIR.0 => Some('.'),
                Dot::Tile(tile) => {
                    let number = palette.iter().position(|known| known.0 == *tile)?;
                    SIGNS.chars().nth(number)
                }
                _ => None,
            };
            let row = |row: &Vec<Dot>| row.iter().map(sign).collect::<Option<String>>();
            let rows: Vec<String> = build.rows.iter().map(row).collect::<Option<_>>()?;
            let fits = rows.len() <= tall as usize
                && rows.iter().all(|row| row.chars().count() <= wide as usize);
            let mut legend = Variant::Nil;
            for (sign, &tile) in SIGNS.chars().zip(palette) {
                if rows.iter().any(|row| row.contains(sign)) {
                    let name = self.catalog.names().key(tile);
                    legend.set(&sign.to_string(), name.as_str());
                }
            }
            let mut example = Variant::Nil;
            example.set("name", build.name.as_str());
            example.set("rows", rows.iter().map(String::as_str).collect::<Variant>());
            example.set("legend", legend);
            fits.then_some(example)
        });
        drawn.take(EXAMPLES).collect()
    }
}
