//! Налёт теней на базу и метка базы (ADR-006 § 4, `НАЛЁТ` в scripts/autoload/threat.gd). Раз за ночь
//! тень идёт ломать постройку у метки. О ней говорят заранее, свет её не гонит, а грызёт она
//! несколько секунд: успел рассеять или прогнать — всё цело, и защитнику награда.

pub(super) mod ground;

use super::{phantom::Phantom, Building, GameWorld, Work, STEP};
use crate::{
    body::center,
    catalog::{
        balance::{
            RAID_CONTACT_MAX, RAID_DEFENDER_R, RAID_GIVE_UP, RAID_SCRAP, RAID_SECTION_RESTORE,
            RAID_STALL_GIVE_UP, RAID_WARN_LEAD, VENT_TELEGRAPH,
        },
        Item, Machine as Kind, Tile,
    },
    godot::{Dictionary, Variant},
    hero::Hero,
    inventory::Stack,
    math::Vec2,
    night::{is_quiet, Shadow},
    sound::Sound,
    state::State,
    terrain::WIDTH,
    worldgen::Cell,
};
use alloc::{format, string::String, vec::Vec};
use ground::Ground;

/// База — постройки не дальше стольких клеток от метки.
const BASE: i32 = 18;
/// Панели ближе стольких клеток вбок и по высоте прикрывают постройку: вместо неё выпадет одна из них.
const COVER: (i32, i32) = (8, 6);
/// Столько секунд на плашке итог и ещё столько — что делать дальше.
const SHOWN: f64 = 8.0;
/// На столько пикселей тень должна подойти, чтобы не считалась застрявшей.
const PROGRESS: f64 = 8.0;
/// Совету после налёта хватит грядки ближе стольких клеток от дома хозяина.
const GARDEN: i32 = 48;
/// Панель не дальше стольких клеток от постройки хозяина — это его комната.
const YARD: i32 = 18;
const GNAWS: &str = "Тень грызёт постройку — прогони её!";
/// Чем чинят помятое. Так же говорит карточка «Сейчас».
pub(super) const MEND_WITH: &str = "Возьми в лапу камень или хлам";
const NOWHERE: Cell = Cell { x: -1, y: -1 };

#[derive(Clone, Copy, Debug, Default, Eq, PartialEq, State)]
pub enum Stage {
    #[default]
    Quiet,
    /// Тень скоро выйдет.
    Warned,
    /// Тень идёт к постройке или уже грызёт её.
    On,
    /// Налёт кончился, на плашке его итог.
    Over,
}

/// Что сломал налёт: участок стены или постройку.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub(super) enum Harm {
    Section,
    Device,
}

impl Harm {
    const ALL: [Self; 2] = [Self::Section, Self::Device];

    const fn id(self) -> &'static str {
        match self {
            Self::Section => "section",
            Self::Device => "device",
        }
    }
}

/// С какой стороны от постройки выйдет тень.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
enum Side {
    East,
    West,
    South,
    North,
}

impl Side {
    const ALL: [Self; 4] = [Self::East, Self::West, Self::South, Self::North];

    /// Восток и запад важнее высоты.
    fn of(cell: Cell, from: Cell) -> Self {
        let (x, y) = (cell.x - from.x, cell.y - from.y);
        match (x.abs() >= y.abs(), x >= 0, y >= 0) {
            (true, true, _) => Self::East,
            (true, false, _) => Self::West,
            (false, _, true) => Self::South,
            (false, _, false) => Self::North,
        }
    }

    /// «Налёт с востока». Так же сторона названа в файле.
    const fn word(self) -> &'static str {
        match self {
            Self::East => "востока",
            Self::West => "запада",
            Self::South => "юга",
            Self::North => "севера",
        }
    }
}

#[derive(Clone, Debug, Default, PartialEq, State)]
pub struct Raid {
    pub stage: Stage,
    /// Постройка, к которой идёт тень.
    pub target: Option<Cell>,
    /// Который это налёт и за какой уже наградили.
    pub(super) number: i64,
    rewarded: i64,
    /// Смена, с налётом которой уже решено.
    last: i64,
    /// Откуда выйдет тень. `None` — подойти неоткуда.
    entrance: Option<Cell>,
    side: Option<Side>,
    /// Откуда приходил прошлый налёт.
    checked: Option<Cell>,
    /// Сколько секунд этой стадии осталось.
    left: f64,
    /// Тень дошла и грызёт.
    gnaws: bool,
    harm: Option<Harm>,
    /// Помятая постройка: где и какая. Итог зовёт её по имени, даже если её уже унесли.
    pub(super) broke: Option<(Cell, Kind)>,
    /// Участок стены, который встанет сам, и через сколько секунд.
    section: Option<(Cell, f64)>,
    /// Сколько секунд тень не подходит ближе и сколько пикселей ей оставалось.
    stall: f64,
    best: Option<f64>,
    /// Сундук, который игрок сделал меткой базы.
    mark: Option<Cell>,
    /// Метка, с которой налёт начался: перенос посреди него тень не сбивает.
    anchor: Option<Cell>,
    /// Совет после итога и до какой секунды игры он на плашке.
    note: String,
    note_till: f64,
    /// Итог ещё на плашке, и совет меняется вместе с базой. Прочитанный из файла остаётся как был.
    advises: bool,
}

impl Raid {
    /// `night` — раздел ночи, часть налёта игра пишет туда.
    pub(super) fn read(game: &Variant, night: &Variant) -> Self {
        let cell = |file: &Variant, key| file.get(key).and_then(super::cell);
        let stage = match game.int("raid_phase", 0) {
            1 => Stage::Warned,
            2 => Stage::On,
            3 => Stage::Over,
            _ => Stage::Quiet,
        };
        // Прежние файлы смену налёта не помнили.
        let day = match stage {
            Stage::Quiet => 0,
            _ => night.int("night_day", 0),
        };
        let (side, harm) = (night.text("raid_side", ""), game.text("raid_damage", ""));
        let section = cell(night, "raid_section");
        let section = section.map(|cell| (cell, night.float("raid_section_t", 0.0)));
        let mark = cell(game, "base_mark").filter(|_| game.flag("base_mark_set", false));
        Self {
            stage,
            target: cell(game, "raid_target"),
            number: game.int("raid_number", 0),
            rewarded: game.int("raid_reward_id", 0),
            last: night.int("last_raid_day", day),
            entrance: cell(night, "raid_entrance"),
            side: Side::ALL.into_iter().find(|known| known.word() == side),
            checked: cell(game, "raid_checked"),
            left: game.float("raid_remain", 0.0),
            gnaws: false,
            harm: Harm::ALL.into_iter().find(|known| known.id() == harm),
            broke: None,
            section: section.filter(|&(_, left)| left > 0.0),
            stall: 0.0,
            best: None,
            mark,
            anchor: cell(game, "base_mark_wave"),
            note: game.text("raid_note", "").into(),
            note_till: 0.0,
            advises: false,
        }
    }

    fn save(&self, game: &mut Variant, night: &mut Variant) {
        let cell = |cell: Option<Cell>| cell.unwrap_or(NOWHERE);
        game.set("base_mark", cell(self.mark));
        game.set("base_mark_set", self.mark.is_some());
        game.set("base_mark_pending", NOWHERE);
        game.set("base_mark_wave", cell(self.anchor));
        game.set("raid_active", self.stage == Stage::On);
        game.set("raid_phase", self.stage as i64);
        game.set("raid_number", self.number);
        game.set("raid_target", cell(self.target));
        game.set("raid_reward_id", self.rewarded);
        game.set("raid_remain", self.left);
        game.set("raid_checked", cell(self.checked));
        game.set("raid_damage", self.harm.map_or("", Harm::id));
        let (section, left) = self.section.unwrap_or((NOWHERE, 0.0));
        night.set("raid_entrance", cell(self.entrance));
        night.set("last_raid_day", self.last);
        night.set("raid_side", self.side.map_or("", Side::word));
        night.set("raid_section", section);
        night.set("raid_section_t", left);
    }

    /// Что сломал последний налёт. `None` — чинить нечего.
    pub(super) fn harm(&self) -> Option<Harm> {
        self.harm
    }

    /// Ночи сброшены (`Threat.reset`), а счёт налётов и метка базы остаются.
    pub(super) fn forget_night(&mut self) {
        self.last = 0;
        (self.gnaws, self.broke) = (false, None);
        (self.entrance, self.side, self.section) = (None, None, None);
        self.start_afresh();
    }

    /// Ничего не идёт, и чинить нечего.
    pub(super) fn is_idle(&self) -> bool {
        self.stage == Stage::Quiet && self.section.is_none()
    }

    fn start_afresh(&mut self) {
        (self.stall, self.best) = (0.0, None);
    }

    /// Осталось тени `left` пикселей. `true` — она стоит уже слишком долго.
    fn is_stuck(&mut self, left: f64) -> bool {
        // Первая секунда — на поиск дороги, отсчёт идёт от того, что осталось к её концу.
        let best = *self.best.get_or_insert_with(|| {
            self.stall = -1.0;
            left
        });
        if self.stall < 0.0 {
            self.best = Some(left);
        } else if left < best - PROGRESS {
            (self.stall, self.best) = (0.0, Some(left));
            return false;
        }
        self.stall += STEP;
        self.stall >= RAID_STALL_GIVE_UP
    }
}

/// К какой постройке идти и откуда выйти.
#[derive(Clone, Copy)]
struct Plan {
    target: Cell,
    entrance: Option<Cell>,
}

fn middle(cell: Cell) -> Vec2 {
    center((cell.x, cell.y))
}

fn away(a: Cell, b: Cell) -> i32 {
    (a.x - b.x).abs() + (a.y - b.y).abs()
}

impl GameWorld {
    // ------------------------------------------------------------------ МЕТКА БАЗЫ

    /// Сундук, который сделали меткой базы.
    pub fn marked_chest(&self) -> Option<Cell> {
        self.raid.mark.filter(|&cell| {
            let chest = self.building_at(cell);
            chest.is_some_and(|i| self.buildings[i].chest.is_some())
        })
    }

    /// Метка базы: сундук, а пока его нет — лагерь.
    pub fn base_mark(&self) -> Cell {
        self.marked_chest().unwrap_or(self.land.camp)
    }

    /// Сделать меткой базы сундук в этой клетке. Можно ли, уже проверили.
    pub(super) fn move_mark(&mut self, cell: Cell) {
        self.raid.mark = Some(cell);
        if self.raid.stage != Stage::On {
            self.raid.anchor = Some(cell);
        }
    }

    // ------------------------------------------------------------------ ХОД НАЛЁТА

    /// Земля вокруг базы глазами тени: откуда она выйдет и какой дорогой дойдёт.
    pub fn raid_ground(&self) -> Ground<'_> {
        Ground::new(&self.paths, self.cells.tiles())
    }

    /// Шаг налёта. Тени этого шага уже вышли, а ночь ещё не началась и не кончилась.
    pub(super) fn run_raid(&mut self) {
        self.mend_section();
        self.raid.left = (self.raid.left - STEP).max(0.0);
        let is_over = self.raid.left <= 0.0;
        match self.raid.stage {
            Stage::Quiet => self.plan_raid(),
            Stage::Warned if is_over => self.send_raider(),
            Stage::On => self.lead_raid(),
            Stage::Over if is_over => self.end_raid(),
            Stage::Warned | Stage::Over => {}
        }
    }

    /// Объявить налёт, если ночь идёт, а его ещё не было. Первые ночи обходятся без него.
    fn plan_raid(&mut self) {
        let day = self.clock.day;
        let holds = self.rainbow.hold.is_some();
        let is_night = self.night.active && self.clock.is_night() && self.danger() > 0.0;
        if !is_night || is_quiet(day as i32, holds) || day == self.raid.last {
            return;
        }
        if self.has_ruin() || self.is_choir_night() {
            // Починка посреди ночи не зовёт теней сразу же, они придут не раньше следующей. А в ночь, когда зовёт хор, они
            // слушают его.
            self.raid.last = day;
            return;
        }
        let Some(plan) = self.choose_prey() else {
            return;
        };
        let raid = &mut self.raid;
        raid.stage = Stage::Warned;
        raid.last = day;
        raid.number += 1;
        raid.left = RAID_WARN_LEAD;
        (raid.harm, raid.broke) = (None, None);
        raid.gnaws = false;
        raid.start_afresh();
        self.aim_raid(plan);
        if let Some(words) = self.raid_words() {
            self.tell_all(&words);
        }
    }

    fn aim_raid(&mut self, Plan { target, entrance }: Plan) {
        self.raid.target = Some(target);
        self.raid.entrance = entrance;
        self.raid.side = entrance.map(|cell| Side::of(cell, target));
    }

    /// Предупреждение кончилось, тень выходит. За это время хозяин мог запереть дверь, пробить стену
    /// или убрать постройку, поэтому дорога проверяется заново.
    fn send_raider(&mut self) {
        let standing = self.raid.target.filter(|&cell| self.has_building(cell));
        let plan = match standing {
            Some(target) => {
                let (was, checked) = (self.raid.entrance, self.raid.checked);
                let entrance = self.raid_ground().again(was, target, checked);
                Some(Plan { target, entrance })
            }
            None => self.choose_prey(),
        };
        let Some(plan) = plan else {
            return self.finish_raid(false);
        };
        self.aim_raid(plan);
        self.raid.stage = Stage::On;
        self.raid.anchor = Some(self.raid.mark.unwrap_or(self.land.camp));
        self.raid.start_afresh();
        self.raid.left = RAID_GIVE_UP;
        if let Some(entrance) = plan.entrance {
            self.raid.checked = Some(entrance);
            self.raid.left = RAID_CONTACT_MAX;
            self.night.warn_raid(entrance, VENT_TELEGRAPH);
            self.steam(entrance, Shadow::Echo);
        }
    }

    fn lead_raid(&mut self) {
        let standing = self.raid.target.filter(|&cell| self.has_building(cell));
        let Some(target) = standing.or_else(|| self.turn_raid()) else {
            return self.finish_raid(false);
        };
        let at = middle(target);
        for shade in self.phantoms.iter_mut().filter(|shade| shade.is_raider()) {
            shade.keep_course(at);
        }
        let raider = self.phantoms.iter().find(|shade| shade.is_raider());
        let is_gone = raider.is_none() && !self.night.awaits_raider();
        let is_stuck = match raider {
            Some(shade) if shade.is_gnawing() => {
                self.raid.stall = 0.0;
                false
            }
            Some(shade) => self.raid.is_stuck(shade.way_left(at)),
            None => false,
        };
        if is_gone && self.raid.entrance.is_some() || is_stuck || self.raid.left <= 0.0 {
            self.finish_raid(false);
        }
    }

    /// Постройку унесли посреди налёта: тень поворачивает к следующей. `None` — идти больше не к чему.
    fn turn_raid(&mut self) -> Option<Cell> {
        self.raid.gnaws = false;
        let Plan { target, .. } = self.choose_prey()?;
        self.raid.target = Some(target);
        self.raid.start_afresh();
        for shade in self.phantoms.iter_mut().filter(|shade| shade.is_raider()) {
            shade.turn_to(middle(target));
        }
        Some(target)
    }

    /// Налёт кончился. `resolved` — тень рассеяли или она своё сделала, иначе она так и не дошла.
    fn finish_raid(&mut self, resolved: bool) {
        if !resolved {
            self.phantoms.retain(|shade| !shade.is_raider());
            if let Some(place) = self.night.call_off_raid() {
                self.ears().for_each(|ear| ear.hush(place));
            }
        }
        // Прогнали, когда она уже грызла, — тоже отбили.
        let is_won = self.raid.harm.is_none() && (resolved || self.raid.gnaws);
        if is_won && self.raid.rewarded != self.raid.number {
            self.raid.rewarded = self.raid.number;
            self.reward_defender();
        }
        self.raid.stage = Stage::Over;
        self.raid.advises = true;
        self.raid.left = SHOWN;
        self.raid.anchor = self.raid.mark;
        self.tell_all(&self.raid_outcome());
        let kind = if self.raid.harm.is_some() {
            "hit"
        } else {
            "raid"
        };
        self.note(kind, "", 1);
    }

    /// Награда тому, кто ближе всех к постройке: он и отбивал. Двор отстоял себя сам — награды нет, но и
    /// чинить нечего.
    fn reward_defender(&mut self) {
        let Some(at) = self.raid.target.map(middle) else {
            return;
        };
        let who = self.cat_near(at, Hero::is_outside).unwrap_or(0);
        if self.cat(who).position.distance_to(at) > f64::from(RAID_DEFENDER_R * 16) {
            return;
        }
        self.as_cat(who, |world| {
            let scrap = Stack::new(Item::SCRAP, RAID_SCRAP as u32);
            let left = world.bag.add(&world.catalog, scrap);
            if !left.is_empty() {
                // Рюкзак полон — награда ждёт у лап.
                world.drops.toss(left, world.hero.position);
            }
            world.pay_raid(world.raid.number);
        });
    }

    fn end_raid(&mut self) {
        let note = self.raid_note();
        let raid = &mut self.raid;
        raid.stage = Stage::Quiet;
        (raid.advises, raid.gnaws) = (false, false);
        (raid.note, raid.note_till) = (note, self.clock.seconds + SHOWN);
        (raid.target, raid.entrance) = (None, None);
        (raid.side, raid.harm) = (None, None);
    }

    /// Тень налёта рассеяли.
    pub(super) fn repel_raid(&mut self) {
        if self.raid.stage == Stage::On {
            self.finish_raid(true);
        }
    }

    // ------------------------------------------------------------------ ЦЕЛЬ

    /// Передышка: у метки стоит постройка, которую тени уже сломали и никто не починил. Второй раз
    /// ломать нечего, а хозяин мог уйти далеко.
    fn has_ruin(&self) -> bool {
        let anchor = self.raid_anchor();
        let mut ruins = self.buildings.iter().filter(|building| building.broken);
        ruins.any(|ruin| away(ruin.cell, anchor) <= BASE && !self.is_off_limits(ruin.cell))
    }

    fn raid_anchor(&self) -> Cell {
        let anchor = self.raid.anchor.filter(|_| self.raid.stage == Stage::On);
        anchor.unwrap_or_else(|| self.base_mark())
    }

    fn has_building(&self, cell: Cell) -> bool {
        self.building_at(cell).is_some()
    }

    /// Сосед по миру чинит своё сам, постройку друга, который вышел из игры, отстоять некому, а тайник — не
    /// база: такие налёт не трогает.
    pub(super) fn is_off_limits(&self, cell: Cell) -> bool {
        self.building_at(cell).is_some_and(|i| {
            let building = &self.buildings[i];
            building.kind == Kind::KeeperPost
                || self.is_neighbors(building)
                || self.is_deserted(i)
                || self.is_treasure(cell)
        })
    }

    /// Что тень может сломать у метки, по очереди: тёмная живая грядка, потом что ближе. Горящую
    /// грядку ночью сторожит её луч.
    fn raid_goals(&self) -> Vec<Cell> {
        let anchor = self.raid_anchor();
        let mut goals = Vec::new();
        for building in &self.buildings {
            let far = away(building.cell, anchor);
            if far > BASE || building.broken || self.is_off_limits(building.cell) {
                continue;
            }
            let is_ripe = match &building.work {
                Work::SporeBed(bed) if bed.lit => continue,
                Work::SporeBed(_) => building.hp > 0.0,
                _ => false,
            };
            goals.push((!is_ripe, far, goals.len(), building.cell));
        }
        goals.sort_unstable();
        goals.into_iter().map(|(.., cell)| cell).collect()
    }

    /// Первая постройка, до которой тень дойдёт снаружи: одна запертая грядка не сторожит то, что
    /// стоит во дворе. Заперто всё — место у наружной стены.
    fn choose_prey(&self) -> Option<Plan> {
        let goals = self.raid_goals();
        let &first = goals.first()?;
        let (mut ground, checked) = (self.raid_ground(), self.raid.checked);
        let open = goals.into_iter().find_map(|target| {
            let entrance = Some(ground.entrance(target, checked)?);
            Some(Plan { target, entrance })
        });
        Some(open.unwrap_or_else(|| Plan {
            target: first,
            entrance: ground.at_wall(first, checked),
        }))
    }

    // ------------------------------------------------------------------ УДАР

    /// Тень дошла: до поломки ещё есть время.
    pub(super) fn hear_gnawing(&mut self) {
        if self.raid.stage == Stage::On {
            self.raid.gnaws = true;
            self.tell_all(GNAWS);
        }
    }

    /// Постройка хрустит под зубами.
    pub(super) fn crunch(&mut self, cell: Cell) {
        self.hear_at(cell, Sound::Hit, -8.0, 0.6);
    }

    /// Постройка, которую сейчас грызут, и насколько она вздрагивает: единица — только что хрустнула.
    pub fn gnawed(&self) -> Option<(Cell, f64)> {
        let shade = self.phantoms.iter().find(|shade| shade.is_gnawing())?;
        Some((self.raid.target?, shade.shiver()))
    }

    /// Тень догрызла. Где рядом панели, выпадает участок стены, где их нет — встаёт постройка.
    pub(super) fn break_prey(&mut self, at: Cell) {
        if self.raid.stage != Stage::On || self.raid.harm.is_some() {
            return;
        }
        if let Some(cell) = self.panel_near(at) {
            self.raid.section = Some((cell, RAID_SECTION_RESTORE));
            self.set_tile(cell.x, cell.y, Tile::AIR.0);
            self.raid.harm = Some(Harm::Section);
        } else if let Some(i) = self.building_at(at).or_else(|| self.prey_beside(at)) {
            self.halt(i);
            // Цель унесли, помята соседка: и метка на карте, и слова теперь о ней.
            let Building { kind, cell, .. } = self.buildings[i];
            (self.raid.target, self.raid.broke) = (Some(cell), Some((cell, kind)));
            self.raid.harm = Some(Harm::Device);
        } else {
            return;
        }
        self.finish_raid(true);
    }

    fn panel_near(&self, at: Cell) -> Option<Cell> {
        let (wide, tall) = COVER;
        let rows = at.y - tall..=at.y + tall;
        let cells = rows.flat_map(|y| (at.x - wide..=at.x + wide).map(move |x| Cell { x, y }));
        let panels = cells.filter(|&Cell { x, y }| self.space().tile(x, y) == Tile::ROOM_PANEL);
        panels.min_by_key(|&cell| away(cell, at))
    }

    fn prey_beside(&self, at: Cell) -> Option<usize> {
        let whole = |&i: &usize| {
            let building = &self.buildings[i];
            !building.broken && !self.is_off_limits(building.cell)
        };
        let far = |&i: &usize| away(self.buildings[i].cell, at);
        let near = (0..self.buildings.len()).filter(whole);
        near.filter(|i| far(i) <= BASE).min_by_key(far)
    }

    /// Выбитый участок стены встаёт сам, если на его месте ничего не построили.
    fn mend_section(&mut self) {
        let Some((cell, left)) = &mut self.raid.section else {
            return;
        };
        *left -= STEP;
        if *left > 0.0 {
            return;
        }
        let Cell { x, y } = *cell;
        self.raid.section = None;
        if self.space().tile(x, y) == Tile::AIR {
            self.set_tile(x, y, Tile::ROOM_PANEL.0);
        }
    }

    // ------------------------------------------------------------------ СЛОВА

    /// Строка о налёте для плашки: откуда ждать, что делать и чем кончилось. Помятое починили или
    /// унесли — она молчит.
    pub fn raid_words(&self) -> Option<String> {
        let raid = &self.raid;
        match raid.stage {
            Stage::On if raid.gnaws => Some(GNAWS.into()),
            Stage::Warned | Stage::On => {
                let prey = self.prey_name().unwrap_or_else(|| "база".into());
                Some(format!("{}, цель — {prey}", self.raid_side()))
            }
            _ if self.is_raid_mended() => None,
            Stage::Over => Some(self.raid_outcome()),
            Stage::Quiet => (self.clock.seconds < raid.note_till).then(|| raid.note.clone()),
        }
    }

    fn raid_side(&self) -> String {
        let side = self.raid.side.map_or("неясной стороны", Side::word);
        format!("Налёт с {side}")
    }

    /// Имя постройки посреди строки: «сундук», «споровая грядка».
    pub(super) fn name_of(&self, kind: Kind) -> Option<String> {
        Some(self.catalog.item_name(kind.item()?).to_lowercase())
    }

    /// К какой постройке идёт тень. `None` — её уже унесли.
    fn prey_name(&self) -> Option<String> {
        let prey = self.building_at(self.raid.target?)?;
        self.name_of(self.buildings[prey].kind)
    }

    /// Что помято. В файле этого нет: после загрузки имя подскажет то, что стоит на месте цели.
    fn broken_name(&self) -> Option<String> {
        let known = self.raid.broke.and_then(|(_, kind)| self.name_of(kind));
        known.or_else(|| self.prey_name())
    }

    /// Помятое этим налётом уже починили или унесли.
    fn is_raid_mended(&self) -> bool {
        self.raid.broke.is_some_and(|(cell, _)| {
            let ruin = self.building_at(cell);
            ruin.is_none_or(|i| !self.buildings[i].broken)
        })
    }

    pub(super) fn raid_outcome(&self) -> String {
        let (raid, side) = (&self.raid, self.raid_side());
        match raid.harm {
            Some(Harm::Section) => side + ": участок встанет за сутки",
            Some(Harm::Device) => match self.broken_name() {
                Some(name) => format!("{side}. Почини: {name}"),
                None => side + ": чини камнем или хламом",
            },
            None if raid.rewarded == raid.number => side + " отбит",
            None => side + " не дошёл",
        }
    }

    /// Что на плашке после итога: сам он там уже был, остаётся совет.
    fn raid_note(&self) -> String {
        if self.raid.advises {
            self.raid_advice()
        } else {
            self.raid.note.clone()
        }
    }

    /// Где хозяин живёт: у метки базы. Сундук он не отметил, а в лагере стен нет — у первой панели рядом
    /// с его постройкой (`HUD._guide_home`). Здесь же строят и по помощи световой мастерской.
    pub(super) fn raid_home(&self) -> Cell {
        let mark = self.base_mark();
        let panels = self.cells.tiles().iter().enumerate();
        let panels = panels.filter(|&(_, &tile)| tile == Tile::ROOM_PANEL.0);
        let mut panels = panels.map(|(i, _)| Cell {
            x: (i % WIDTH) as i32,
            y: (i / WIDTH) as i32,
        });
        let beside = |a: Cell, b: Cell| (a.x - b.x).abs().max((a.y - b.y).abs()) <= YARD;
        let is_built = |panel| beside(panel, mark) && away(panel, mark) < 2 * YARD;
        if self.raid.mark.is_some() || panels.clone().any(is_built) {
            return mark;
        }
        let own = (0..self.buildings.len()).filter(|&i| self.owner(i) == Some(self.uid));
        let own: Vec<_> = own.map(|i| self.buildings[i].cell).collect();
        let home = panels.find(|&panel| own.iter().any(|&cell| beside(panel, cell)));
        home.unwrap_or(mark)
    }

    /// Что делать дальше: починить помятое, а если всё цело — одно дело и одно на замену.
    fn raid_advice(&self) -> String {
        let home = self.raid_home();
        let is_bed = |kind, cell| kind == Kind::SporeBed && away(cell, home) < GARDEN;
        let words = match self.raid.harm {
            Some(Harm::Device) => match self.broken_name() {
                Some(name) => return format!("Почини: {name}. {MEND_WITH}"),
                None => MEND_WITH,
            },
            Some(Harm::Section) => "Дальше: дождись суток. Или закрой вторую дверь.",
            None if self.buildings.iter().any(|b| is_bed(b.kind, b.cell)) => {
                "Дальше: закрой комнату дверью. Или поставь сундук у выхода."
            }
            None => "Дальше: поставь грядку. Или закрой комнату.",
        };
        words.into()
    }

    // ------------------------------------------------------------------ ФАЙЛ

    /// Налёт и метка базы для файла. Часть игра держит в своём разделе, часть — в разделе ночи.
    pub fn save_raid(&self, game: &mut Variant, night: &mut Variant) {
        self.raid.save(game, night);
        game.set("raid_note", self.raid_note().as_str());
        night.set("raid_unit", self.save_raider());
    }

    /// Тень налёта: где она и сколько уже грызла или через сколько секунд выйдет.
    fn save_raider(&self) -> Variant {
        let mut unit = Variant::Dictionary(Dictionary::default());
        let exit = self.night.pending.iter().find(|exit| exit.raid);
        if let Some(shade) = self.phantoms.iter().find(|shade| shade.is_raider()) {
            unit.set("pos", shade.position);
            unit.set("hp", shade.hp);
            unit.set("gnaw", shade.gnawed());
        } else if let Some(exit) = exit {
            unit.set("delay", exit.seconds);
        }
        unit
    }

    /// Вернуть тень налёта на место. `night` — раздел ночи.
    pub(super) fn restore_raider(&mut self, night: &Variant) {
        let (Stage::On, Some(entrance)) = (self.raid.stage, self.raid.entrance) else {
            return;
        };
        let unit = night.get("raid_unit");
        let number = |key| {
            unit.and_then(|unit| unit.get(key))
                .and_then(Variant::as_float)
        };
        let is_old = unit.is_none() && self.night.strike_echo();
        if let Some(seconds) = number("delay").or(is_old.then_some(VENT_TELEGRAPH)) {
            self.night.warn_raid(entrance, seconds);
            self.ears().for_each(|ear| ear.warn(entrance));
        } else if let Some(at) = unit.and_then(|unit| super::point(unit, "pos")) {
            let mut shade = self.rouse_raider(at);
            shade.hp = number("hp").unwrap_or(shade.hp);
            shade.gnaw_on(number("gnaw").unwrap_or(0.0));
            self.phantoms.push(shade);
        }
    }

    /// Тень налёта вышла в этой точке.
    pub(super) fn rouse_raider(&mut self, at: Vec2) -> Phantom {
        let target = self.raid.target.map_or(at, middle);
        let shade = Phantom::raider(at, target, &mut self.threat.dice);
        self.enroll(shade)
    }
}
