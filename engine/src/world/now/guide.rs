//! Световая мастерская: кнопка «?» у цели включает помощь шаг за шагом — каркас из панелей, дверь,
//! споровая грядка, белый луч, первое волокно, сундук у выхода и закрытая комната (`HUD._note_guide_facts`,
//! `_fill_guide` и `_guide_at` из scripts/ui/hud.gd). Пока помощь включена, карточка «Сейчас» — её.
//!
//! Шаг простоял [`KEEP`] секунд игры — помощь сворачивается сама. Запись игры 23.12.2026: ребёнок задел
//! «?», и «Поставь панель у лагеря» провисела тридцать шесть минут.
//!
//! Рамка каждого шага — на свободной клетке, где вещь и встанет, и вся мастерская помещается на пятачке у лагеря. В Godot
//! (`_guide_at`) рамка оставалась на уже поставленной панели или на самой грядке, ставить туда было некуда.
//!
//! Помощь — память экрана, как HUD в Godot: свою у каждого котика ведёт [`GameWorld::note_guide`], а мир от
//! неё не меняется и сам её не записывает: у друга в сетевой игре экран свой, а мир у обоих один до бита.
//! Перед записью на диск её дописывает [`GameWorld::save_screen`]: защёлку шагов, первый белый луч на
//! грядке, первое волокно с неё и включена ли помощь. Шаги считают по миру, а защёлка не возвращает к пройденному:
//! снятая дверь каркас заново не просит.

use super::{middle, spot::nearest, Card, Focus};
use crate::{
    catalog::{Item, Machine as Kind, Tile},
    godot::Variant,
    math::Vec2,
    world::{farm::next_to, raid::Harm, GameWorld},
    worldgen::Cell,
};
use alloc::{format, string::String};

/// Поля раздела игры.
const LATCH: &str = "guide_latch";
const SHOWN: &str = "workshop_help";
const LIT: &str = "guide_lit";
const FIBER: &str = "guide_fiber";

/// Последний шаг: закрыть комнату. Дальше учить нечему.
const STEPS: u8 = 7;
const DONE: u8 = STEPS + 1;
/// Комната готова, а налёт её помял.
const MEND: u8 = 9;
/// Столько секунд игры шаг стоит, прежде чем помощь свернётся сама (`GUIDE_KEEP_SEC`).
const KEEP: f64 = 300.0;
/// Панель и дверь ищут не дальше стольких клеток от дома по каждой оси и ближе вдвое большего по обеим
/// вместе (`_guide_nearest_tile`). В Godot было 18: ровного места под мастерскую так близко к указателю нет.
const AROUND: i32 = 30;
/// Грядка для шагов — ближе стольких клеток от дома по обеим осям вместе (`_guide_bed`).
const BED: i32 = 48;
/// Комната вокруг грядки: столько клеток в каждую сторону, в них дверь и хотя бы столько панелей.
const ROOM: i32 = 4;
const WALLS: usize = 6;
/// Мастерская просит столько клеток в ряд: дверь, грядка, сундук у её выхода и стена. Коллектор встаёт над грядкой.
const ROW: i32 = 4;
/// Крыша — на столько клеток выше пола комнаты: котик проходит под ней и по низкой стене.
const ROOF: i32 = 3;
/// Как поставить вещь, на которую показывает рамка. Пальцем хватает касания: котик сам берёт вещь в лапу.
pub(super) const BY_TAP: &str = "Тапни рамку — котик поставит сам";
pub(super) const BY_MOUSE: &str = "Щёлкни рамку правой кнопкой мыши";
/// Выход грядки упёрся в стену: её крутят, пока рядом с ним не станет пусто.
const TURN: &str = "Выход упёрся в стену. Тапай грядку, пока он не освободится";
/// Крутить постройку можно и «копая», и «строя»: в Godot совет слал искать кнопку «Строить».
const TURN_LAMP: &str = "Тапай коллектор, пока луч не ляжет на грядку";
const TURN_BY_MOUSE: &str =
    "Выход упёрся в стену. Щёлкай грядку правой кнопкой мыши, пока он не освободится";
const TITLE: &str = "Световая мастерская";
const FOLDED: &str = "Подсказка свёрнута, стройка подождёт. Вернуть — «?» у цели.";
/// Урок пройден до конца, и помощь всё это время была включена.
pub const WORKSHOP_DONE: &str = "Световая мастерская готова! Волокно само ложится в сундук";

/// Что показать рядом с карточкой «Сейчас».
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Help {
    /// Учить нечему: комната закрыта, идёт глава, котолёт взлетает или ядро удерживают.
    None,
    /// Помощь свёрнута: рядом с целью кнопка «?».
    Folded,
    /// Карточка — шаг помощи, и её можно свернуть.
    Shown,
}

/// Что помнит экран: до какого шага дошла помощь и включена ли она. Отдельно от мира: файл могут дописывать, когда сам
/// мир уже ушёл вперёд.
#[derive(Clone, Copy, Debug)]
pub struct ScreenNotes {
    latch: u8,
    lit: bool,
    fiber: bool,
    shown: bool,
}

impl ScreenNotes {
    /// Дописать это в файл мира. Нетронутую помощь новый мир не пишет.
    pub fn save(self, file: &mut Variant) {
        if file.get("game").is_none() {
            file.set("game", Variant::Nil);
        }
        let Some(game) = file.get_mut("game") else {
            return;
        };
        let mut set = |key: &str, value: Variant, is_blank: bool| {
            if !is_blank || game.get(key).is_some() {
                game.set(key, value);
            }
        };
        set(LATCH, self.latch.into(), self.latch == 0);
        set(FIBER, self.fiber.into(), !self.fiber);
        set(LIT, self.lit.into(), !self.lit);
        // Без этого поля начатую помощь мир включит сам — спрятанную надо записать.
        set(SHOWN, self.shown.into(), !self.shown && self.latch <= 1);
    }
}

/// Что помощь помнит.
#[derive(Debug, Default)]
pub(super) struct Memory {
    /// До какого шага дошли. Защёлка только растёт.
    latch: u8,
    /// Белый луч уже доходил до грядки, волокно с неё уже брали: погасший луч и пустой лоток шаг не
    /// откатывают.
    lit: bool,
    fiber: bool,
    /// Помощь включена.
    shown: bool,
    /// Шаг, которому есть чему учить. `None` — учить нечему.
    step: Option<Step>,
    /// С какой секунды игры стоит шаг и какими словами.
    stand: Option<(f64, &'static str)>,
}

impl Memory {
    /// Из раздела игры (`Game.load`). Прежние файлы включали помощь сами: начатую и не спрятанную
    /// продолжаем.
    fn read(game: &Variant) -> Self {
        let latch = game.int(LATCH, 0).clamp(0, DONE.into()) as u8;
        let started = latch > 1 && !game.flag("help_hidden", false);
        Self {
            latch,
            lit: game.flag(LIT, false),
            fiber: game.flag(FIBER, false),
            shown: game.flag(SHOWN, started),
            ..Self::default()
        }
    }
}

/// Шаг помощи: что сделать, как и куда идти.
#[derive(Clone, Debug)]
struct Step {
    number: u8,
    /// Рисунок на карточке. Её же ставят, если шаг просит поставить.
    icon: Item,
    line: &'static str,
    plate: String,
    at: Vec2,
}

/// Что уже стоит вокруг грядки.
#[derive(Default)]
struct Room {
    panels: usize,
    /// Дверь и закрыта ли она. Из двух — закрытая.
    door: Option<(Cell, bool)>,
}

impl Room {
    fn is_closed(&self) -> bool {
        self.panels >= WALLS && self.door.is_some_and(|(_, is_shut)| is_shut)
    }
}

/// Грядки, по которым считают шаги: ближняя к дому и та, что уже светилась или дала волокно.
#[derive(Clone, Copy)]
struct Beds {
    near: Option<usize>,
    work: Option<usize>,
}

impl Beds {
    /// Грядка, с которой уже работают, а нет такой — ближняя.
    fn busy(self) -> Option<usize> {
        self.work.or(self.near)
    }
}

fn away(a: Cell, b: Cell) -> i32 {
    (a.x - b.x).abs() + (a.y - b.y).abs()
}

impl GameWorld {
    /// Что показать рядом с карточкой «Сейчас». Смотрит [`GameWorld::note_guide`].
    pub fn help(&self) -> Help {
        let guide = &self.focus.guide;
        match guide.step {
            None => Help::None,
            Some(_) if guide.shown => Help::Shown,
            Some(_) => Help::Folded,
        }
    }

    /// Включить помощь («?» у цели) или свернуть её. Время на шаг идёт заново.
    pub fn show_help(&mut self, on: bool) {
        self.focus.guide.shown = on;
        self.focus.guide.stand = None;
    }

    /// Что уже сделано и чему учить дальше (`HUD._note_guide_facts`). Экран спрашивает это раз в четверть
    /// секунды, и когда помощь свёрнута, тоже. `touch` — играют пальцами. `Some` — слова игроку: урок пройден
    /// ([`WORKSHOP_DONE`]) или помощь простояла на одном шаге [`KEEP`] секунд и свернулась сама.
    pub fn note_guide(&mut self, touch: bool) -> Option<&'static str> {
        self.focus.touch = touch;
        let step = self.guide_step(touch);
        let guide = &mut self.focus.guide;
        let was_last = guide.step.as_ref().is_some_and(|step| step.number == STEPS);
        let is_done = guide.shown && was_last && step.is_none() && guide.latch >= DONE;
        guide.step = step;
        if is_done {
            return Some(WORKSHOP_DONE);
        }
        self.rest_guide()
    }

    /// Помощь из файла мира.
    pub(in crate::world) fn read_guide(&mut self, game: &Variant) {
        self.focus.guide = Memory::read(game);
    }

    /// Дописать в файл мира то, что помнит экран: на каком шаге помощь мастерской и включена ли она. Зовёт
    /// тот, кто кладёт файл на диск. В общем состоянии мира, например в записи края, из которого улетели, её
    /// быть не должно.
    pub fn save_screen(&self, file: &mut Variant) {
        self.screen_notes().save(file);
    }

    /// То же самое отдельно от мира.
    pub fn screen_notes(&self) -> ScreenNotes {
        let guide = &self.focus.guide;
        ScreenNotes {
            latch: guide.latch,
            lit: guide.lit,
            fiber: guide.fiber,
            shown: guide.shown,
        }
    }

    /// Котик улетел в другой край: до какого шага дошёл и включена ли помощь, летит с ним
    /// (`Voyage._keep_global`). Луч и волокно — дело грядок этого края.
    pub(in crate::world) fn carry_guide(&mut self, old: &Focus) {
        let guide = &mut self.focus.guide;
        (guide.latch, guide.shown) = (old.guide.latch, old.guide.shown);
        (guide.step, guide.stand) = (None, None);
    }

    /// Шаг помощи для карточки, если она включена.
    pub(super) fn guide_card(&self) -> Option<Card> {
        let guide = &self.focus.guide;
        let step = guide.step.as_ref().filter(|_| guide.shown)?;
        let icon = step.icon;
        let mut card = Card::new(step.line, icon, Some(step.at))
            .told(step.plate.as_str())
            .titled(TITLE);
        if step.number <= STEPS {
            card.counter = "Шаг";
            card = card.counted(step.number.into(), STEPS.into());
        }
        // «Сделай коллектор»: нажатие на карточку открывает рецепт (`_card_recipe`).
        card.make = step.line.starts_with("Сделай").then_some(icon);
        // Рамка шага уже стоит там, где нужно: двигать её к свободной клетке не надо.
        let puts = super::PUTS.iter().any(|word| step.line.starts_with(word));
        card.paw = puts.then_some(icon);
        Some(card)
    }

    /// Шаг стоит [`KEEP`] секунд игры: помощь сворачивается, и карточка возвращается к своему делу
    /// (`HUD._rest_guide`).
    fn rest_guide(&mut self) -> Option<&'static str> {
        let now = self.clock.seconds;
        let guide = &mut self.focus.guide;
        let line = match &guide.step {
            Some(step) if guide.shown => step.line,
            _ => {
                guide.stand = None;
                return None;
            }
        };
        match guide.stand {
            Some((since, said)) if said == line && since <= now => {
                if now - since < KEEP {
                    return None;
                }
                guide.shown = false;
                guide.stand = None;
                Some(FOLDED)
            }
            _ => {
                guide.stand = Some((now, line));
                None
            }
        }
    }

    /// Ближайший несделанный шаг, а после налёта — починка. `None` — учить нечему.
    fn guide_step(&mut self, touch: bool) -> Option<Step> {
        let voyage = &self.voyage;
        let flies = voyage.siege.fuels || voyage.countdown.is_some() || voyage.flight.is_some();
        if self.is_workshop() || self.is_story() || self.rainbow.hold.is_some() || flies {
            return None;
        }
        let home = self.raid_home();
        let beds = Beds {
            near: self.bed_near(home),
            work: self.bed_at_work(home),
        };
        if let Some(bed) = beds.busy().and_then(|i| self.bed(i)).copied() {
            let guide = &mut self.focus.guide;
            // Волокно растёт только под белым лучом: выросло хоть одно — луч уже был.
            guide.lit |= bed.lit || bed.made() > 0;
            // Волокно в рюкзаке шаг не закрывает: его могли принести с другой грядки.
            guide.fiber |= bed.made() > i64::from(bed.tray);
        }
        let mut number = self.fact_step(home, beds);
        let guide = &mut self.focus.guide;
        guide.latch = guide.latch.max(number);
        if self.raid.harm().is_some() && guide.latch >= DONE {
            number = MEND;
        }
        (number != DONE).then(|| self.fill_step(number, home, beds, touch))
    }

    /// Шаг по фактам мира, не по счётчику (`_guide_fact_step`).
    fn fact_step(&self, home: Cell, beds: Beds) -> u8 {
        let guide = &self.focus.guide;
        let latch = guide.latch;
        if latch <= 1 && self.nearest_tile(home, &[Tile::ROOM_PANEL]).is_none() {
            return 1;
        }
        if latch <= 2
            && self
                .nearest_tile(home, &[Tile::DOOR, Tile::DOOR_OPEN])
                .is_none()
        {
            return 2;
        }
        let Some(near) = beds.near else {
            return 3;
        };
        let lit = self.bed(near).is_some_and(|bed| bed.lit);
        if !guide.lit && !lit {
            return 4;
        }
        if !guide.fiber {
            return 5;
        }
        let work = beds.work.unwrap_or(near);
        if latch <= 6 && !self.chest_at_out(work) {
            return 6;
        }
        if latch <= 7 && !self.room_around(self.buildings[work].cell).is_closed() {
            return 7;
        }
        DONE
    }

    /// Слова шага и куда идти (`_fill_guide`, `_guide_first_beam`). Чего нет в рюкзаке, то сначала делают.
    fn fill_step(&self, number: u8, home: Cell, beds: Beds, touch: bool) -> Step {
        let put = if touch { BY_TAP } else { BY_MOUSE };
        let paused = beds.busy().map(|i| self.bed_pause(i)).unwrap_or_default();
        let or_paused = |plate: String| {
            if paused.is_empty() {
                plate
            } else {
                paused.clone()
            }
        };
        let lacks = |item| self.bag.count_of(item) == 0;
        let craft = |line| (line, String::from("Открой рецепт на карточке"));
        let near = beds.near.map(|i| self.buildings[i].cell);
        let work = beds.busy().map(|i| self.buildings[i].cell);
        let tray = beds.near.and_then(|i| self.bed(i));
        let tray = tray.map_or(0, |bed| bed.tray);
        let panel = self.nearest_tile(home, &[Tile::ROOM_PANEL]);
        let mut spot = None;
        let mut icon = match number {
            3 | 5 => Item::SPORE_BED,
            4 => Item::COLLECTOR,
            6 => Item::CHEST,
            2 | 7 => Item::DOOR,
            _ => Item::PANEL,
        };
        let (line, plate) = match number {
            1 => {
                spot = self.wall_site(home);
                if lacks(Item::PANEL) {
                    craft("Сделай панель")
                } else {
                    ("Поставь панель у лагеря", put.into())
                }
            }
            2 => {
                spot = panel.and_then(|panel| self.door_site(panel, home));
                if lacks(Item::DOOR) {
                    craft("Сделай дверь")
                } else {
                    ("Поставь дверь", put.into())
                }
            }
            3 => {
                let door = self.nearest_tile(home, &[Tile::DOOR, Tile::DOOR_OPEN]);
                spot = self.bed_site(panel.unwrap_or(home), door);
                if lacks(Item::SPORE_BED) {
                    craft("Сделай споровую грядку")
                } else {
                    ("Поставь грядку", put.into())
                }
            }
            4 => {
                let lead = beds.near.and_then(|bed| self.lead_beam(bed));
                match lead.filter(|_| paused == "Нет белого луча") {
                    Some(lead) => {
                        let lamp = lead.at.map(|i| self.buildings[i].cell);
                        let site = near.filter(|_| lamp.is_none());
                        let site = site.and_then(|bed| self.light_site(bed));
                        let is_over = site.zip(near).is_some_and(|(site, bed)| site.y < bed.y);
                        spot = lamp.or(site);
                        let line = Some(lead.line).filter(|line| !line.is_empty());
                        let plate = if is_over && !lacks(Item::COLLECTOR) {
                            "Над грядкой, под открытым небом"
                        } else if touch && lead.line == "Поверни коллектор к грядке"
                        {
                            TURN_LAMP
                        } else {
                            lead.plate
                        };
                        (line.unwrap_or("Подведи белый луч"), plate.into())
                    }
                    None => ("Подведи белый луч", paused.clone()),
                }
            }
            5 => {
                let line = if tray > 0 {
                    "Забери волокно"
                } else {
                    "Дождись первого волокна"
                };
                let plate = match tray {
                    0 => "Грядка растёт под белым лучом",
                    _ if touch => "Тапни грядку — волокно ляжет в рюкзак",
                    _ => "Забери волокно: [E] у грядки",
                };
                (line, or_paused(plate.into()))
            }
            6 => {
                let out = beds.busy().map(|bed| self.bed_out(bed));
                let is_free = |out: &Cell| self.is_free(*out, (0, 0));
                spot = out.filter(is_free);
                let sides = work.into_iter();
                let mut sides = sides.flat_map(|bed| (0..4).map(move |dir| next_to(bed, dir)));
                if spot.is_none() && sides.any(|side| is_free(&side)) {
                    (spot, icon) = (work, Item::SPORE_BED);
                    (
                        "Поверни грядку",
                        if touch { TURN } else { TURN_BY_MOUSE }.into(),
                    )
                } else if lacks(Item::CHEST) {
                    craft("Сделай сундук")
                } else {
                    ("Поставь сундук у выхода", or_paused(put.into()))
                }
            }
            7 => {
                let bed = work.unwrap_or(home);
                let room = self.room_around(bed);
                match room.door {
                    _ if room.panels < WALLS => {
                        icon = Item::PANEL;
                        spot = self.panel_site(bed);
                        if lacks(Item::PANEL) {
                            craft("Сделай панель")
                        } else {
                            let count = format!(
                                "Панели: {} из {WALLS}. Над коллектором — небо",
                                room.panels
                            );
                            ("Поставь панели над грядкой", count)
                        }
                    }
                    Some((door, false)) => {
                        spot = Some(door);
                        ("Захлопни дверь", "Открытая дверь тени не держит".into())
                    }
                    _ => {
                        spot = self.spot_by(bed, Item::DOOR);
                        if lacks(Item::DOOR) {
                            craft("Сделай дверь")
                        } else {
                            ("Закрой комнату дверью", put.into())
                        }
                    }
                }
            }
            _ => {
                let plate = match self.raid.harm() {
                    Some(Harm::Section) => "Почини участок: дождись суток",
                    _ => "Почини: камень или хлам на устройство",
                };
                ("Почини после налёта", plate.into())
            }
        };
        let old = match number {
            1 => None,
            4..=6 => near,
            _ => panel,
        };
        Step {
            number,
            icon,
            line,
            plate,
            at: middle(spot.or(old).unwrap_or(home)),
        }
    }

    // ------------------------------------------------------------------ МЕСТО

    /// Стена мастерской — дальний край ближайшего к лагерю ровного ряда, куда она войдёт вся: у грядки справа выход, а над
    /// ней открытое небо. Нет такого ряда — просто свободная клетка у лагеря.
    pub(super) fn wall_site(&self, home: Cell) -> Option<Cell> {
        let starts = (1..=AROUND - ROW).flat_map(|far| [far, -far]);
        let mut starts = starts.flat_map(|far| [0, -1, 1, -2, 2, -3, 3].map(|down| (far, down)));
        let row = starts.find_map(|(far, down)| {
            let side = far.signum();
            let cell = |step: i32| Cell {
                x: home.x + far + side * step,
                y: home.y + down,
            };
            // Сундук у выхода — правее грядки, с какой бы стороны ни стояла дверь.
            let bed = cell(if side > 0 { 1 } else { 2 });
            let is_wide = (0..ROW).all(|step| self.is_spot(cell(step), Item::PANEL));
            let is_lit = is_wide && self.is_free(bed, (0, -1)) && self.is_open(bed);
            is_lit.then(|| cell(ROW - 1))
        });
        row.or_else(|| self.spot_by(home, Item::PANEL))
    }

    /// Дверь — на другом краю того же ряда: между ней и панелью встанут грядка и сундук. Тесно — рядом с панелью.
    fn door_site(&self, panel: Cell, home: Cell) -> Option<Cell> {
        let toward = if home.x < panel.x { -1 } else { 1 };
        let mut sides = [toward, -toward].into_iter();
        let row = sides.find_map(|side| {
            let cell = |step: i32| Cell {
                x: panel.x + side * step,
                y: panel.y,
            };
            let is_wide = (1..ROW).all(|step| self.is_spot(cell(step), Item::DOOR));
            is_wide.then(|| cell(ROW - 1))
        });
        row.or_else(|| self.spot_by(panel, Item::DOOR))
    }

    /// Грядке мало своей клетки: справа от неё, у выхода, встанет сундук, а рядом или сверху — коллектор. Лучше всего —
    /// между дверью и панелью.
    pub(super) fn bed_site(&self, panel: Cell, door: Option<Cell>) -> Option<Cell> {
        let fits = |cell| {
            self.is_spot(cell, Item::SPORE_BED)
                && self.is_spot(next_to(cell, 0), Item::CHEST)
                && self.light_site(cell).is_some()
        };
        let door = door.filter(|door| door.y == panel.y);
        let inside = door.and_then(|door| {
            let between = door.x.min(panel.x) + 1..door.x.max(panel.x);
            let mut row = between.map(|x| Cell { x, y: panel.y });
            row.find(|&cell| fits(cell))
        });
        let near = inside.or_else(|| nearest(panel, fits));
        near.or_else(|| self.spot_by(panel, Item::SPORE_BED))
    }

    /// Откуда коллектору светить на грядку. Слева лучше: новый и так смотрит вправо. Тесно — над ней.
    pub(super) fn light_site(&self, bed: Cell) -> Option<Cell> {
        let cells = |way: (i32, i32)| {
            let cell = move |far: i32| Cell {
                x: bed.x + way.0 * far,
                y: bed.y + way.1 * far,
            };
            (1..=ROOM)
                .map(cell)
                .take_while(|&cell| self.is_free(cell, (0, 0)))
        };
        let mut left = cells((-1, 0)).filter(|&cell| self.is_spot(cell, Item::COLLECTOR));
        let mut over = cells((0, -1)).filter(|&cell| self.is_nobodys(cell));
        let left = left.find(|&cell| self.is_open(cell));
        left.or_else(|| over.find(|&cell| self.is_open(cell)))
    }

    /// Куда встанет следующая панель комнаты: крыша, под которой котик пройдёт, перешагнув и дверь, и низкую стену. Высокие
    /// стены у лагеря перегородили бы дорогу в Мурград. Над коллектором — небо.
    fn panel_site(&self, bed: Cell) -> Option<Cell> {
        let lamp = self.building_at(bed).and_then(|i| self.near_collector(i));
        let sky = lamp.map_or(bed.x, |i| self.buildings[i].cell.x);
        let rows = [ROOF, ROOF + 1].into_iter();
        let cells = rows.flat_map(|up| [2, 1, -1, 0, -2, 3, -3].map(|right| (right, up)));
        let mut cells = cells.map(|(right, up)| Cell {
            x: bed.x + right,
            y: bed.y - up,
        });
        cells.find(|&cell| cell.x != sky && self.is_free(cell, (0, 0)) && self.is_nobodys(cell))
    }

    /// Ближайшая к дому клетка с одной из этих плиток. Ровня — первая по строкам (`_guide_nearest_tile`).
    fn nearest_tile(&self, home: Cell, tiles: &[Tile]) -> Option<Cell> {
        let mut best = None;
        let mut least = 2 * AROUND;
        for y in home.y - AROUND..=home.y + AROUND {
            for x in home.x - AROUND..=home.x + AROUND {
                let cell = Cell { x, y };
                let tile = Tile(self.cells.tile(x, y));
                if away(cell, home) < least && tiles.contains(&tile) {
                    (best, least) = (Some(cell), away(cell, home));
                }
            }
        }
        best
    }

    /// Ближайшая к дому споровая грядка: дальняя шаг не закрывает (`_guide_bed`).
    fn bed_near(&self, home: Cell) -> Option<usize> {
        let beds = (0..self.buildings.len()).filter(|&i| self.bed(i).is_some());
        let away = |i: &usize| away(self.buildings[*i].cell, home);
        beds.filter(|i| away(i) < BED).min_by_key(away)
    }

    /// Ближайшая к дому грядка, которая уже светилась или дала волокно: сундук и комнату ищут у неё.
    fn bed_at_work(&self, home: Cell) -> Option<usize> {
        let works = |i: &usize| {
            let bed = self.bed(*i);
            bed.is_some_and(|bed| bed.lit || bed.made() > 0 || bed.tray > 0)
        };
        let beds = (0..self.buildings.len()).filter(works);
        beds.min_by_key(|&i| away(self.buildings[i].cell, home))
    }

    /// Почему грядка стоит (`BeamGoal.pause`). Пусто — растёт.
    fn bed_pause(&self, i: usize) -> String {
        let Some(bed) = self.bed(i) else {
            return String::new();
        };
        let words = if self.buildings[i].broken {
            "Почини камнем или хламом"
        } else if bed.is_full() {
            "Выход полон — забери"
        } else if bed.lit {
            ""
        } else if self.clock.is_night() {
            "Ночь: свет гаснет"
        } else if let Some(Cell { x, y }) = self.white_wall(self.buildings[i].cell) {
            return format!("Луч перекрыт: стена ({x}, {y})");
        } else {
            "Нет белого луча"
        };
        words.into()
    }

    /// Клетка у выхода грядки: туда падает волокно.
    fn bed_out(&self, bed: usize) -> Cell {
        next_to(self.buildings[bed].cell, self.beams.placed()[bed].dir)
    }

    /// У выхода грядки стоит сундук, а не где-то у лагеря.
    fn chest_at_out(&self, bed: usize) -> bool {
        let chest = self.building_at(self.bed_out(bed));
        chest.is_some_and(|i| self.buildings[i].kind == Kind::Chest)
    }

    /// Панели и дверь вокруг грядки, а не в стороне от неё.
    fn room_around(&self, Cell { x, y }: Cell) -> Room {
        let mut room = Room::default();
        for v in y - ROOM..=y + ROOM {
            for u in x - ROOM..=x + ROOM {
                let door = Cell { x: u, y: v };
                match Tile(self.cells.tile(u, v)) {
                    Tile::ROOM_PANEL => room.panels += 1,
                    Tile::DOOR => room.door = Some((door, true)),
                    Tile::DOOR_OPEN => room.door = room.door.or(Some((door, false))),
                    _ => {}
                }
            }
        }
        room
    }
}
