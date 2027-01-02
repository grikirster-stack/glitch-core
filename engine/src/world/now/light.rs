//! Лучи, без которых дело стоит: дуги Радужного ядра (scripts/world/arc_goal.gd) и белый луч
//! к споровой грядке (scripts/world/beam_goal.gd).

use super::{
    apart, cell_at,
    guide::{BY_MOUSE, BY_TAP},
    middle, Card,
};
use crate::{
    beams::{Break, BLUE, GREEN, RED, STEPS, WHITE},
    catalog::{
        balance::{BEAM_LEN, BEAM_LEN_WHITE, SPORE_BED_TRAY},
        Item, Machine as Kind, Tile,
    },
    math::Vec2,
    sort,
    terrain::{HEIGHT, WIDTH},
    world::{index, place, power::flame, Burner, GameWorld, SporeBed, Work, ARCS},
    worldgen::Cell,
};
use alloc::{format, string::String, vec::Vec};

/// Горелка дальше стольких клеток от ядра служит чему-то другому, если только не светит в него.
pub(super) const NEAR: i32 = 8;
/// Дальше стольких клеток от ядра карточка сундук не вспоминает.
const CHEST: i32 = 40;
/// Котик ниже ядра больше чем на столько клеток — он в шахте, и топливо просят сразу на все
/// дуги: иначе за кристаллом пришлось бы спускаться трижды.
const MINE: i32 = 12;
/// С этой дуги начинаются смеси: их зажигают двумя горелками сразу.
const MIXED: usize = 3;
/// Грядка не дальше стольких клеток от котика — рядом.
const BESIDE: i32 = 16;

/// Как дуга зовётся, какую зажечь и чем.
const NAMES: [[&str; 3]; ARCS.len()] = [
    ["Красная", "красную", "луч горелки с углём"],
    ["Зелёная", "зелёную", "луч горелки с медной рудой"],
    ["Синяя", "синюю", "луч горелки с кристаллом"],
    ["Жёлтая", "жёлтую", "смешай красный и зелёный"],
    ["Голубая", "голубую", "смешай зелёный и синий"],
    ["Пурпурная", "пурпурную", "смешай красный и синий"],
];

/// Топливо одного цвета. `mix` — сколько его нужно на смесь: первая горелка не должна догореть,
/// пока заряжают вторую.
struct Fuel {
    color: u8,
    item: Item,
    dig: &'static str,
    load: &'static str,
    mix: u32,
}

const FUELS: [Fuel; 3] = [
    Fuel {
        color: RED,
        item: Item::COAL,
        dig: "Накопай уголь",
        load: "Положи уголь в горелку",
        mix: 2,
    },
    Fuel {
        color: GREEN,
        item: Item::COPPER_ORE,
        dig: "Накопай медную руду",
        load: "Положи медную руду в горелку",
        mix: 3,
    },
    Fuel {
        color: BLUE,
        item: Item::CRYSTAL,
        dig: "Накопай кристалл в глубине",
        load: "Положи кристалл в горелку",
        mix: 1,
    },
];

impl Fuel {
    /// Сколько его просит эта дуга.
    fn need(&self, arc: usize) -> u32 {
        match ARCS[arc] & self.color {
            0 => 0,
            _ if arc < MIXED => 1,
            _ => self.mix,
        }
    }
}

/// Почему луч горелки идёт мимо цели.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub(super) enum Miss {
    /// Она не в ряд с ней.
    Row,
    /// Смотрит в другую сторону.
    Turn,
    /// На пути другая постройка.
    Building,
    /// На пути блоки, или до цели луч не достаёт.
    Blocks,
}

pub(super) const BEHIND: &str = "На пути луча другая постройка: поставь горелку с другой стороны";

impl Miss {
    /// Луч мимо ядра: что сделать с горелкой.
    fn words(self) -> [&'static str; 2] {
        match self {
            Self::Row => [
                "Переставь горелку",
                "Луч идёт прямо или наискосок — поставь её в один ряд с ядром",
            ],
            Self::Turn => [
                "Поверни горелку к ядру",
                "Щёлкай по горелке правой кнопкой мыши, пока луч не попадёт в ядро",
            ],
            Self::Building => ["Переставь горелку", BEHIND],
            Self::Blocks => [
                "Убери блоки перед лучом",
                "Между горелкой и ядром должно быть пусто",
            ],
        }
    }
}

/// «Зелёная дуга: …»
fn how(arc: usize, words: &str) -> String {
    let [name, ..] = NAMES[arc];
    format!("{name} дуга: {words}")
}

/// «красную» и чем её зажигают.
pub(super) fn arc_words(arc: usize) -> [&'static str; 2] {
    let [_, name, light] = NAMES[arc];
    [name, light]
}

impl GameWorld {
    pub(super) fn burner(&self, i: usize) -> Option<&Burner> {
        match &self.buildings[i].work {
            Work::Burner(burner) => Some(burner),
            _ => None,
        }
    }

    /// Чем горелка горит, а погасшая — чем заряжена.
    pub(super) fn color_in(&self, i: usize) -> u8 {
        let Some(burner) = self.burner(i) else {
            return 0;
        };
        if burner.left > 0.0 && burner.color != 0 {
            return burner.color;
        }
        burner.fuel.first().map_or(0, |stack| flame(stack.item))
    }

    /// Доходит ли луч горелки до ядра — прямо или через зеркала.
    fn hits_core(&self, core: Cell, i: usize) -> bool {
        let mut walls = self.beams.sources();
        walls.any(|(cell, sources)| cell == index(core) && sources.contains(&i))
    }

    /// Первая постройка на прямом пути луча: в кого смотрит носик, даже если горелка погасла
    /// (scripts/machines/burner.gd). `None` — раньше стена или луч туда не достаёт.
    fn aimed_at(&self, i: usize) -> Option<usize> {
        let (right, down) = STEPS[usize::from(self.beams.placed()[i].dir & 7)];
        let space = self.space();
        let solid = |x, y| space.def(x, y).solid;
        let Cell { mut x, mut y } = self.buildings[i].cell;
        for _ in 0..BEAM_LEN {
            if right != 0 && down != 0 && solid(x + right, y) && solid(x, y + down) {
                return None;
            }
            x += right;
            y += down;
            let ahead = self.building_at(Cell { x, y });
            if ahead.is_some() || solid(x, y) {
                return ahead;
            }
        }
        None
    }

    /// Росток света, которому служит горелка: на него смотрит носик или луч пришёл через зеркала
    /// (`LightBud.of`).
    pub(super) fn bud_of(&self, i: usize) -> Option<usize> {
        let is_bud = |&i: &usize| self.buildings[i].kind == Kind::LightBud;
        let ahead = self.aimed_at(i).filter(is_bud);
        ahead.or_else(|| {
            let hit = self.beams.sources();
            let hit = hit.filter(|(_, sources)| sources.contains(&i));
            hit.filter_map(|(cell, _)| self.building_at(place(cell)))
                .find(is_bud)
        })
    }

    /// Занята ли горелка дугами: они ещё нужны, а она светит в ядро или смотрит на него.
    pub(super) fn serves_core(&self, i: usize) -> bool {
        let core = self.rainbow.cell;
        let core = core.filter(|_| self.rainbow.next_arc().is_some());
        core.is_some_and(|core| {
            let ahead = self.aimed_at(i);
            self.hits_core(core, i) || ahead.is_some_and(|i| self.buildings[i].cell == core)
        })
    }

    /// Горелка стоит у ядра, и её можно переставить.
    fn is_by_core(&self, core: Cell, i: usize) -> bool {
        let building = &self.buildings[i];
        self.burner(i).is_some() && !building.permanent && apart(building.cell, core) <= NEAR
    }

    /// Горелки у ядра и те, что в него уже светят. Ближние первыми. Ту, что растит росток света,
    /// не зовём: без неё он останется в темноте.
    pub(super) fn arc_burners(&self, core: Cell) -> Vec<usize> {
        let far = |i: usize| apart(self.buildings[i].cell, core);
        let serves = |&i: &usize| {
            self.burner(i).is_some() && self.hits_core(core, i)
                || self.is_by_core(core, i) && self.bud_of(i).is_none()
        };
        let mut burners: Vec<usize> = (0..self.buildings.len()).filter(serves).collect();
        sort::sort_custom(&mut burners, |&a, &b| far(a) < far(b));
        burners
    }

    /// Следующее действие ради дуги: сделать горелку, поставить её у ядра, зарядить, включить,
    /// повернуть. `None` — сказать нечего: лучи уже в ядре.
    pub(super) fn arc_card(&self, core: Cell, arc: usize) -> Option<Card> {
        let card = |text, item, i: usize| {
            let at = middle(self.buildings[i].cell);
            self.count_arcs(Card::new(text, item, Some(at)))
        };
        let mask = ARCS[arc];
        let mut spare = self.arc_burners(core);
        let (mut used, mut missing) = (Vec::new(), Vec::new());
        for fuel in FUELS.iter().filter(|fuel| fuel.need(arc) > 0) {
            let fits = |&&i: &&usize| self.color_in(i) == fuel.color;
            let lit = spare
                .iter()
                .filter(fits)
                .find(|&&i| self.hits_core(core, i));
            match lit.or_else(|| spare.iter().find(fits)).copied() {
                Some(pick) => {
                    used.push(pick);
                    spare.retain(|&i| i != pick);
                }
                None => missing.push(fuel),
            }
        }
        if spare.len() < missing.len() {
            return Some(self.need_burner(core, arc, !used.is_empty()));
        }
        // Смеси нужны два огня сразу: сперва всё топливо в рюкзак, потом заряжать.
        let mut fuels = missing.iter();
        let fetch = fuels.find_map(|fuel| self.need_fuel(core, arc, fuel));
        if fetch.is_some() {
            return fetch;
        }
        if let Some(fuel) = missing.first() {
            // Первой — горелку, что светит в ядро другим цветом: лишний луч заодно погаснет.
            let lit = spare.iter().find(|&&i| self.hits_core(core, i));
            let &pick = lit.or(spare.first())?;
            let words = "возьми топливо в лапу и нажми E у горелки";
            return Some(card(fuel.load, fuel.item, pick).told(how(arc, words)));
        }
        let switch = how(arc, "нажми E у горелки пустой лапой");
        let off = |&&i: &&usize| self.burner(i).is_some_and(|burner| !burner.enabled);
        if let Some(&i) = used.iter().find(off) {
            return Some(card("Включи горелку", Item::BURNER, i).told(switch));
        }
        if let Some(&i) = used.iter().find(|&&i| !self.hits_core(core, i)) {
            let miss = self.miss(core, i)?;
            let cramped =
                matches!(miss, Miss::Row | Miss::Building).then(|| self.cramped_core(core, arc));
            if let Some(cramped) = cramped.flatten() {
                return Some(cramped);
            }
            let [text, detail] = miss.words();
            return Some(card(text, Item::BURNER, i).told(detail));
        }
        let alien = |&&i: &&usize| {
            let burner = self.burner(i).filter(|_| self.burns(i));
            burner.is_some_and(|burner| burner.color & mask == 0) && self.hits_core(core, i)
        };
        let &i = spare.iter().find(alien)?;
        Some(card("Выключи лишнюю горелку", Item::BURNER, i).told(switch))
    }

    /// Котик у ядра, и дело за горелкой: зарядить, включить, повернуть. Топлива в ней на считаные
    /// секунды, и никуда больше его в это время не зовут.
    pub(super) fn is_lighting(&self, core: Cell, card: &Card) -> bool {
        let place = card.at.and_then(|at| self.building_at(cell_at(at)));
        place.is_some_and(|i| self.burner(i).is_some()) && apart(self.here(), core) <= NEAR
    }

    /// Считать на карточке дуги.
    fn count_arcs(&self, card: Card) -> Card {
        let siege = &self.voyage.siege;
        card.counted(siege.arcs, siege.need)
    }

    /// Горелки не хватает: поставить готовую, поднять с земли, взять из сундука, сделать.
    fn need_burner(&self, core: Cell, arc: usize, second: bool) -> Card {
        let item = Item::BURNER;
        if self.bag.count_of(item) > 0 {
            if let Some(cramped) = self.cramped_core(core, arc) {
                return cramped;
            }
            let words = "рядом с ядром или в один ряд с ним";
            let card = Card::new("Поставь горелку у ядра", item, Some(middle(core)));
            return self.count_arcs(card.told(how(arc, words)));
        }
        let found = self.lost(item);
        if let Some(card) = found.or_else(|| self.arc_chest(core, arc, item)) {
            return self.count_arcs(card);
        }
        let grows = |i| {
            let is_free = self.is_by_core(core, i) && !self.hits_core(core, i);
            is_free && self.bud_of(i).is_some()
        };
        let why = if second || arc >= MIXED {
            "нужны две горелки — ядро смешает их лучи"
        } else if (0..self.buildings.len()).any(grows) {
            "горелка рядом растит росток — ядру нужна своя"
        } else {
            "её луч зажигает дуги ядра"
        };
        self.burner_card().told(how(arc, why))
    }

    /// Котик в шахте под ядром. Спустился — и копает, пока не поднимется выше половины этой глубины: на самом краю карточка звала то
    /// копать ещё, то нести единственную руду к горелке, и так с каждым прыжком.
    pub(super) fn is_below(&self, core: Cell) -> bool {
        let is_in_mine = self.focus.mines && !self.bell_only;
        let deep = if is_in_mine { MINE / 2 } else { MINE };
        self.here().y - core.y > deep
    }

    /// Топлива в рюкзаке мало: взять из сундука или накопать. `None` — хватает.
    fn need_fuel(&self, core: Cell, arc: usize, fuel: &Fuel) -> Option<Card> {
        let have = self.bag.count_of(fuel.item);
        let once = fuel.need(arc);
        let dark = (0..ARCS.len()).filter(|&arc| !self.rainbow.is_lit(arc));
        let need = if self.is_below(core) {
            dark.map(|arc| fuel.need(arc)).sum()
        } else {
            once
        };
        if have >= need {
            return None;
        }
        let chest = self.arc_chest(core, arc, fuel.item);
        if let Some(chest) = chest.filter(|_| have < once) {
            return Some(self.count_arcs(chest));
        }
        let card = Card::new(fuel.dig, fuel.item, self.ore_at(fuel.item));
        let card = card.told(how(arc, &self.ore_words(fuel.item)));
        Some(card.counted(have, need))
    }

    /// Вещь лежит в сундуке неподалёку от ядра.
    fn arc_chest(&self, core: Cell, arc: usize, item: Item) -> Option<Card> {
        let cell = self.buildings[self.chest_with(item, middle(core))?].cell;
        let text = format!("Возьми из сундука · {}", self.catalog.item_name(item));
        let card = Card::new(text, item, Some(middle(cell)));
        (apart(cell, core) <= CHEST).then(|| card.told(how(arc, NAMES[arc][2])))
    }

    /// Ещё одной горелке у ядра светить неоткуда: вокруг вода, постройки или стены. Есть место лучше — ядро переносят, а
    /// зажжённые дуги остаются. В Godot карточка звала переставлять горелку без конца.
    fn cramped_core(&self, core: Cell, arc: usize) -> Option<Card> {
        if self.bell_only || self.light_spot(core).is_some() {
            return None;
        }
        let item = Item::RAINBOW_CORE;
        let hatch = self.voyage.rocket.as_ref().map(|rocket| rocket.hatch())?;
        let better = self.spot_by(cell_at(hatch), item)?;
        let words = "рядом тесно для горелки — забери ядро и поставь, где свободно";
        let card = Card::new("Перенеси ядро", item, Some(middle(core))).told(how(arc, words));
        self.has_two_lights(better).then(|| self.count_arcs(card))
    }

    /// Почему луч горелки не попадает в клетку. `None` — путь чист.
    pub(super) fn miss(&self, goal: Cell, i: usize) -> Option<Miss> {
        let cell = self.buildings[i].cell;
        let (x, y) = (goal.x - cell.x, goal.y - cell.y);
        let dir = usize::from(self.beams.placed()[i].dir & 7);
        if x != 0 && y != 0 && x.abs() != y.abs() {
            return Some(Miss::Row);
        }
        if STEPS[dir] != (x.signum(), y.signum()) {
            return Some(Miss::Turn);
        }
        match self.aimed_at(i) {
            Some(ahead) if self.buildings[ahead].cell == goal => None,
            Some(_) => Some(Miss::Building),
            None => Some(Miss::Blocks),
        }
    }

    // ---------------------------------------------------------------- ГРЯДКА

    pub(super) fn bed(&self, i: usize) -> Option<&SporeBed> {
        match &self.buildings[i].work {
            Work::SporeBed(bed) => Some(bed),
            _ => None,
        }
    }

    /// Ближайшая к котику споровая грядка: волокно растёт только на ней.
    pub(super) fn near_bed(&self) -> Option<usize> {
        let from = self.hero.position;
        let away = |&i: &usize| middle(self.buildings[i].cell).distance_squared_to(from);
        let beds = (0..self.buildings.len()).filter(|&i| self.bed(i).is_some());
        beds.min_by(|a, b| away(a).total_cmp(&away(b)))
    }

    /// Ближайший к грядке коллектор, чей луч до неё достанет.
    pub(super) fn near_collector(&self, bed: usize) -> Option<usize> {
        let bed = self.buildings[bed].cell;
        let all = self.buildings.iter().enumerate();
        let away = all.filter(|(_, building)| building.kind == Kind::Collector);
        let away = away.map(|(i, building)| {
            let Cell { x, y } = building.cell;
            (i, (x - bed.x).abs() + (y - bed.y).abs())
        });
        let near = away.filter(|&(_, away)| away <= BEAM_LEN_WHITE);
        near.min_by_key(|&(_, away)| away).map(|(i, _)| i)
    }

    /// Стена на белом луче, который дошёл бы до грядки.
    pub(super) fn white_wall(&self, bed: Cell) -> Option<Cell> {
        let mut best = None;
        let mut least = (WIDTH + HEIGHT) as i32;
        let white = |point: &&Break| point.wall && point.color == WHITE;
        for point in self.beams.breaks().iter().filter(white) {
            let [x, y] = point.cell;
            let stands =
                self.space().def(x, y).solid || Tile(self.cells.tile(x, y)) == Tile::ROOM_PANEL;
            let (dx, dy) = (bed.x - x, bed.y - y);
            let away = dx.abs().max(dy.abs());
            let mut ways = point.reach.iter().zip(STEPS);
            let leads = ways.any(|(reach, (right, down))| {
                (dx, dy) == (right * away, down * away) && reach.is_some_and(|left| away <= left)
            });
            if stands && leads && away < least {
                (best, least) = (Some(Cell { x, y }), away);
            }
        }
        best
    }

    /// Грядка в темноте, а коллектора у неё нет.
    fn is_dark(&self, bed: usize) -> bool {
        self.bed(bed).is_some_and(|bed| !bed.lit && bed.tray == 0)
            && !self.buildings[bed].broken
            && self.near_collector(bed).is_none()
    }

    /// Грядка растит волокно сама: под лучом или до утра. Котик далеко — его не зовут, пока лоток не полон, а рядом ему есть что
    /// забрать уже с первым волокном.
    pub(super) fn is_bed_growing(&self) -> bool {
        let Some(i) = self.near_bed().filter(|_| !self.bell_only) else {
            return false;
        };
        let is_near = apart(self.here(), self.buildings[i].cell) <= BESIDE;
        let wanted = if is_near { 1 } else { SPORE_BED_TRAY };
        let grows = self.bed(i).is_some_and(|bed| bed.tray < wanted);
        let waits = self.clock.is_night() && self.near_collector(i).is_some();
        let is_lit = self.bed(i).is_some_and(|bed| bed.lit);
        grows && (is_lit || waits) && !self.buildings[i].broken
    }

    /// Волокно растёт только на грядке под белым лучом. Она или коллектор для неё уже в рюкзаке — рамка показывает,
    /// куда их поставить. В Godot карточка на этом замолкала: «Споровая грядка: под белым лучом растит волокно».
    pub(super) fn light_card(&self, item: Item) -> Option<Card> {
        if item != Item::SPORE_FIBER || self.bell_only {
            return None;
        }
        let bed = self.near_bed();
        let collector = bed.and_then(|bed| self.near_collector(bed));
        // Помятое тенями сперва чинят, и чем — видно на карточке. Раньше об этом говорила только строка под ней.
        for (place, text) in [(bed, "Почини грядку"), (collector, "Почини коллектор")]
        {
            let broken = place.filter(|&place| self.buildings[place].broken);
            if let Some(place) = broken {
                return self.patch_card(place, text);
            }
        }
        let (text, part, site) = match bed {
            None => {
                let home = self.raid_home();
                let wall = self.wall_site(home).unwrap_or(home);
                let site = self.bed_site(wall, None);
                ("Поставь грядку", Item::SPORE_BED, site)
            }
            Some(bed) if self.is_dark(bed) => {
                let site = self.light_site(self.buildings[bed].cell);
                ("Поставь коллектор у грядки", Item::COLLECTOR, site)
            }
            Some(_) => return None,
        };
        let how = if site.is_none() {
            "На уровне грядки, под открытым небом"
        } else if self.focus.touch {
            BY_TAP
        } else {
            BY_MOUSE
        };
        let card = Card {
            paw: Some(part),
            ..Card::new(text, part, site.map(middle)).told(how)
        };
        (self.bag.count_of(part) > 0).then_some(card)
    }

    /// Грядка в темноте, а коллектора нет ни у неё, ни в рюкзаке: сперва сделать его.
    pub(super) fn wants_collector(&self, bed: usize) -> bool {
        self.is_dark(bed)
            && self.bag.count_of(Item::COLLECTOR) == 0
            && self.known().has_blueprint(Item::COLLECTOR)
    }

    /// Что сделать, чтобы к грядке пришёл луч, как и у какой постройки (`BeamGoal.step`). `None` — нужен
    /// коллектор, а чертежа на него нет.
    pub(super) fn lead_beam(&self, bed: usize) -> Option<Lead> {
        let Some(i) = self.near_collector(bed) else {
            let (line, plate) = if self.bag.count_of(Item::COLLECTOR) > 0 {
                (
                    "Поставь коллектор у грядки",
                    "На уровне грядки, под открытым небом",
                )
            } else if self.known().has_blueprint(Item::COLLECTOR) {
                ("Сделай коллектор", "Открой рецепт на карточке")
            } else {
                return None;
            };
            return Some(Lead {
                line,
                plate,
                at: None,
            });
        };
        let (from, to) = (self.buildings[i].cell, self.buildings[bed].cell);
        let (x, y) = (to.x - from.x, to.y - from.y);
        let open = matches!(self.buildings[i].work, Work::Collector(sky) if sky.open);
        let dir = usize::from(self.beams.placed()[i].dir & 7);
        let (line, plate) = if self.buildings[i].broken {
            ("Почини коллектор", "Почини камнем или хламом")
        } else if !open {
            ("Открой небо над коллектором", "Убери крышу над коллектором")
        } else if x != 0 && y != 0 {
            (
                "Поставь коллектор на уровне грядки",
                "Оставь прямой проход для луча",
            )
        } else if STEPS[dir] == (x.signum(), y.signum()) {
            ("", "Проверь путь от коллектора до грядки")
        } else if self.focus.touch {
            (
                "Поверни коллектор к грядке",
                "«Строить» · тап по коллектору",
            )
        } else {
            (
                "Поверни коллектор к грядке",
                "Правая кнопка мыши по коллектору",
            )
        };
        Some(Lead {
            line,
            plate,
            at: Some(i),
        })
    }

    /// Почему на грядке не растёт волокно, что с этим сделать и куда идти.
    pub(super) fn bed_words(&self, i: usize) -> (String, Vec2) {
        let (building, at) = (&self.buildings[i], middle(self.buildings[i].cell));
        let bed = self.bed(i).copied().unwrap_or_default();
        if bed.tray > 0 {
            let key = if self.focus.touch {
                "тап [E]"
            } else {
                "[E]"
            };
            return (format!("Забери волокно: {key} у грядки"), at);
        }
        if bed.lit && !building.broken {
            let words = if self.bell_only {
                "Грядка растёт под белым лучом"
            } else {
                "Грядка растёт под белым лучом · Подожди рядом"
            };
            return (words.into(), at);
        }
        let todo = self.lead_beam(i);
        if todo.is_none() && !building.broken {
            let how = self.catalog.how_to_get(Item::COLLECTOR, &self.known());
            let name = self.catalog.item_name(Item::COLLECTOR);
            return (format!("{name}: {how} · Нет белого луча"), at);
        }
        let why = if building.broken {
            Some("почини камнем или хламом".into())
        } else if self.clock.is_night() {
            Some("ночь: свет гаснет".into())
        } else {
            let wall = self.white_wall(building.cell);
            wall.map(|Cell { x, y }| format!("луч перекрыт: стена ({x}, {y})"))
        };
        // Коллектора ещё нет — ставить его не мешают ни ночь, ни стена.
        let waits = building.broken || self.near_collector(i).is_some();
        if let (Some(why), true) = (why, waits) {
            let name = self.catalog.item_name(Item::SPORE_BED);
            return (format!("{name}: {why}"), at);
        }
        let lead = todo.unwrap_or_default();
        let to = lead.at.map(|to| middle(self.buildings[to].cell));
        (lead.words(), to.unwrap_or(at))
    }
}

/// Шаг к белому лучу: что сделать, как и у какой постройки. Пустое `line` — осталось проверить путь луча.
#[derive(Clone, Copy, Debug, Default)]
pub(super) struct Lead {
    pub(super) line: &'static str,
    pub(super) plate: &'static str,
    pub(super) at: Option<usize>,
}

impl Lead {
    /// Что и как одной строкой: «Поверни коллектор к грядке · Правая кнопка мыши по коллектору».
    fn words(&self) -> String {
        if self.line.is_empty() {
            self.plate.into()
        } else {
            format!("{} · {}", self.line, self.plate)
        }
    }
}
