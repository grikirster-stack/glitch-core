//! Световая мастерская: кнопка «?» у цели включает помощь шаг за шагом — каркас из панелей, дверь,
//! споровая грядка, белый луч, первое волокно, сундук у выхода и закрытая комната (`HUD._note_guide_facts`,
//! `_fill_guide` и `_guide_at` из scripts/ui/hud.gd). Пока помощь включена, карточка «Сейчас» — её.
//!
//! Шаг простоял [`KEEP`] секунд игры — помощь сворачивается сама. Запись игры 23.12.2026: ребёнок задел
//! «?», и «Поставь панель у лагеря» провисела тридцать шесть минут.
//!
//! Помощь — память экрана, как HUD в Godot: свою у каждого котика ведёт [`GameWorld::note_guide`], а мир от
//! неё не меняется и сам её не записывает: у друга в сетевой игре экран свой, а мир у обоих один до бита.
//! Перед записью на диск её дописывает [`GameWorld::save_screen`]: защёлку шагов, первый белый луч на
//! грядке, первое волокно с неё и включена ли помощь. Шаги считают по миру, а защёлка не возвращает к пройденному:
//! снятая дверь каркас заново не просит.

use super::{middle, Card, Focus};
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
/// вместе (`_guide_nearest_tile`).
const AROUND: i32 = 18;
/// Грядка для шагов — ближе стольких клеток от дома по обеим осям вместе (`_guide_bed`).
const BED: i32 = 48;
/// Комната вокруг грядки: столько клеток в каждую сторону, в них дверь и хотя бы столько панелей.
const ROOM: i32 = 4;
const WALLS: usize = 6;
const TITLE: &str = "Световая мастерская";
const FOLDED: &str = "Подсказка свёрнута, стройка подождёт. Вернуть — «?» у цели.";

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
    line: &'static str,
    plate: String,
    at: Vec2,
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
    /// секунды, и когда помощь свёрнута, тоже. `touch` — играют пальцами. `Some` — помощь простояла на
    /// одном шаге [`KEEP`] секунд и свернулась сама: эти слова — игроку.
    pub fn note_guide(&mut self, touch: bool) -> Option<&'static str> {
        self.focus.touch = touch;
        let step = self.guide_step(touch);
        self.focus.guide.step = step;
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
        let icon = match step.number {
            3 | 5 => Item::SPORE_BED,
            4 => Item::COLLECTOR,
            6 => Item::CHEST,
            2 | 7 => Item::DOOR,
            _ => Item::PANEL,
        };
        let mut card = Card::new(step.line, icon, Some(step.at))
            .told(step.plate.as_str())
            .titled(TITLE);
        if step.number <= STEPS {
            card.counter = "Шаг";
            card = card.counted(step.number.into(), STEPS.into());
        }
        // «Сделай коллектор»: нажатие на карточку открывает рецепт (`_card_recipe`).
        card.make = step.line.starts_with("Сделай").then_some(icon);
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
        if latch <= 7 && !self.room_closed(work) {
            return 7;
        }
        DONE
    }

    /// Слова шага и куда идти (`_fill_guide`, `_guide_first_beam`, `_guide_at`).
    fn fill_step(&self, number: u8, home: Cell, beds: Beds, touch: bool) -> Step {
        let place = if touch { "тап" } else { "ПКМ" };
        let take = if touch { "тап [E]" } else { "[E]" };
        let paused = beds.busy().map(|i| self.bed_pause(i)).unwrap_or_default();
        let or_paused = |plate: String| {
            if paused.is_empty() {
                plate
            } else {
                paused.clone()
            }
        };
        let tray = beds
            .near
            .and_then(|i| self.bed(i))
            .map_or(0, |bed| bed.tray);
        let mut collector = None;
        let (line, plate) = match number {
            1 => (
                "Поставь панель у лагеря",
                format!("Выбери панель для стены · {place} у лагеря"),
            ),
            2 => (
                "Поставь дверь",
                format!("Выбери дверь · {place} рядом с панелью"),
            ),
            3 if self.bag.count_of(Item::SPORE_BED) == 0 => {
                ("Сделай споровую грядку", "Открой рецепт на карточке".into())
            }
            3 => ("Поставь грядку", format!("Выбери грядку · {place} у стены")),
            4 => {
                let lead = beds.near.and_then(|bed| self.lead_beam(bed));
                match lead.filter(|_| paused == "Нет белого луча") {
                    Some(lead) => {
                        collector = lead.at.map(|i| middle(self.buildings[i].cell));
                        let line = Some(lead.line).filter(|line| !line.is_empty());
                        (line.unwrap_or("Подведи белый луч"), lead.plate.into())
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
                let plate = if tray > 0 {
                    format!("Забери волокно: {take} у грядки")
                } else {
                    "Грядка растёт под белым лучом".into()
                };
                (line, or_paused(plate))
            }
            6 => (
                "Поставь сундук у выхода",
                or_paused("Поставь сундук у выхода грядки".into()),
            ),
            7 => (
                "Закрой комнату дверью",
                "Закрой комнату дверью: панели и дверь".into(),
            ),
            _ => {
                let plate = match self.raid.harm() {
                    Some(Harm::Section) => "Почини участок: дождись суток",
                    _ => "Почини: камень или хлам на устройство",
                };
                ("Почини после налёта", plate.into())
            }
        };
        let bed = beds.near.map(|i| middle(self.buildings[i].cell));
        let panel = self.nearest_tile(home, &[Tile::ROOM_PANEL]);
        let at = match (number, collector, bed) {
            (1, ..) => middle(home),
            (4, Some(collector), _) => collector,
            (4..=6, _, Some(bed)) => bed,
            _ => middle(panel.unwrap_or(home)),
        };
        Step {
            number,
            line,
            plate,
            at,
        }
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

    /// У выхода грядки стоит сундук, а не где-то у лагеря.
    fn chest_at_out(&self, bed: usize) -> bool {
        let out = next_to(self.buildings[bed].cell, self.beams.placed()[bed].dir);
        let chest = self.building_at(out);
        chest.is_some_and(|i| self.buildings[i].kind == Kind::Chest)
    }

    /// Вокруг грядки закрытая дверь и панели, а не одна панель в стороне.
    fn room_closed(&self, bed: usize) -> bool {
        let Cell { x, y } = self.buildings[bed].cell;
        let mut panels = 0;
        let mut door = false;
        for v in y - ROOM..=y + ROOM {
            for u in x - ROOM..=x + ROOM {
                match Tile(self.cells.tile(u, v)) {
                    Tile::ROOM_PANEL => panels += 1,
                    Tile::DOOR => door = true,
                    _ => {}
                }
            }
        }
        door && panels >= WALLS
    }
}
