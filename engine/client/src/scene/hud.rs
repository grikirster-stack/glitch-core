//! Поверх мира: быстрый ряд, здоровье, воздух, прицел, плашка постройки или растения и строка,
//! которая отвечает игроку.
//! Сигнальные цвета из scripts/ui/hud.gd, фон и буквы общие с меню.
use super::{
    crew,
    now::{holds, Area},
    words, Scene,
};
use crate::{
    render::{blend, Canvas},
    screen::Device,
    text, title,
};
use mur_glitch_core::{
    art::SIZE,
    body::{cell_of, center},
    canvas::Rect,
    catalog::{
        balance::{FATIGUE_EXHAUSTED, FATIGUE_TIRED},
        Item, Machine,
    },
    hero::MAX_AIR,
    inventory::Stack,
    math::Vec2,
    night::Shadow,
    paws,
    world::{Deed, Denial, Omen, Phantom, Reply, Target},
    worldgen::{Cell, PlantKind},
};

pub(super) use crate::title::{BACKGROUND as PLATE, INK as PLATE_HI, TEXT as LINE};
pub(super) const CHOSEN: u32 = 0xfff1a8;
pub(super) const HEALTH: u32 = 0xe8743b;
const AIR: u32 = 0x5fc8f0;
const HAZARD: u32 = 0xe3b341;
pub(super) const DANGER: u32 = 0xf0306a;
/// Высота строки ответа вместе с полями.
const LINE_TALL: i32 = 13;
/// Плашка чуть прозрачна.
pub(super) const VEIL: [u8; 4] = {
    let [_, r, g, b] = PLATE.to_be_bytes();
    [r, g, b, 0xd1]
};
/// Заряд импульса.
const CHARGE: [u8; 4] = [0x7f, 0xe6, 0xd2, 0x8c];
/// Полоска дня под часами.
const STRIP: i32 = 72;
/// Нижняя кромка часов относительно верхнего поля экрана.
pub(super) const DAY_BOTTOM: i32 = 23;
/// Ближе стольких точек тень, которая гонится за котиком, уже опасна.
pub(super) const HUNTED: f64 = 160.;

/// Сторона буквы над целью вместе с полями.
const KEY: i32 = 17;
/// На столько точек кадра буква выше того, над чем стоит.
const KEY_UP: i32 = 15;
/// На столько точек ушки котика выше его середины.
const EARS: i32 = 18;

impl Scene {
    /// Точка на часах вверху.
    pub fn on_clock(&self, (x, y): (i32, i32)) -> bool {
        let top = self.shape.insets[1];
        let middle = self.shape.size.0 / 2;
        (top + 4..top + DAY_BOTTOM).contains(&y) && (x - middle).abs() <= STRIP / 2 + 5
    }

    /// Ячейка быстрого ряда: левый верхний угол и сторона. На телефоне ряд стоит между
    /// джойстиком и кнопками, и ячейки в нём под палец.
    fn slot(&self, number: usize) -> (i32, i32, i32) {
        let count = self.world.bag.hotbar() as i32;
        let side = match self.device {
            Device::Touch => (self.pad.belt.len() as i32 / count).clamp(20, 42),
            _ if count > 6 => 27,
            _ => 42,
        };
        let left = self.belt_middle() - count * side / 2;
        let low = self.shape.size.1 - self.shape.insets[3];
        (left + number as i32 * side, low - side - 4, side)
    }

    /// Середина быстрого ряда. Под ней стоят и плашки над ним.
    fn belt_middle(&self) -> i32 {
        match self.device {
            Device::Touch => (self.pad.belt.start + self.pad.belt.end) / 2,
            Device::Keys | Device::Gamepad => self.shape.size.0 / 2,
        }
    }

    pub(super) fn slot_at(&self, (x, y): (i32, i32)) -> Option<usize> {
        (0..self.world.bag.hotbar()).find(|&number| {
            let (left, top, side) = self.slot(number);
            (left..left + side).contains(&x) && (top..top + side).contains(&y)
        })
    }

    /// Рядом тень, которая гонится за котиком: чем от неё отбиться. Пока она не ударила, клавиша
    /// E важнее, а двойника не выдаём — узнать его должен сам игрок.
    pub(super) fn warning(&self) -> Option<String> {
        let hero = self.world.hero.position;
        let near = |shade: &&Phantom| shade.position.distance_to(hero) <= HUNTED;
        let hunters = self.world.phantoms.iter().filter(|shade| shade.hunts());
        let mut hunters = hunters.filter(near);
        let shown = if self.bitten > 0. {
            hunters.next().is_some()
        } else {
            let idle = self.target().is_none_or(|target| target.deed == Deed::Pick);
            idle && hunters.any(|shade| shade.kind != Shadow::Doppel)
        };
        shown.then(|| words::warning(self.by_touch()).to_owned())
    }

    /// Что говорит плашка: о тени рядом, о жителе, о постройке, на которую показывают, о растении
    /// рядом, о том, как лезть дальше, или о том, что котику пора спать. А когда сказать нечего —
    /// как сделать дело с карточки «Сейчас». `true` — на телефоне это ещё и кнопка.
    pub(super) fn plate_words(&self) -> Option<(Vec<String>, bool)> {
        if !self.is_up() {
            return None;
        }
        let advice = || Some((vec![self.advice()?], false));
        if self.indoors.is_some() {
            let words = self.room_words().or_else(|| self.talk_words());
            return words.map(|words| (vec![words], true)).or_else(advice);
        }
        if let Some(light) = self.probe() {
            return Some((vec![super::probe::hint(light)], false));
        }
        if let Some(words) = self.stop_words() {
            return Some((vec![words], true));
        }
        let hint = |words: &str| Some((vec![words.to_owned()], false));
        if let Some(words) = self.feather_words().or_else(|| self.pawless_words()) {
            return hint(&words);
        }
        if let Some(words) = self.prank_words() {
            return hint(&words);
        }
        if let Some((words, is_button)) = self.paw_words() {
            return Some((vec![words], is_button));
        }
        if let Some(words) = self.catch_words() {
            return Some((vec![words.to_owned()], true));
        }
        if let Some(words) = self.dive_words() {
            return hint(&words);
        }
        if let Some(words) = self.roof_words() {
            // С ракетой в лапе на крыше ещё и салютуют. На телефоне об этом говорит кнопка «ракета».
            let rocket = self.wing_words().filter(|_| !self.by_touch());
            let lines = rocket.into_iter().chain([words]);
            return Some((lines.map(str::to_owned).collect(), true));
        }
        if let Some(words) = self.wing_words() {
            return hint(words);
        }
        if let Some(words) = self.warning() {
            return hint(&words);
        }
        let fatigue = self.world.hero.fatigue;
        let bed = |cell| {
            let building = self.world.building_at(cell);
            building.is_some_and(|i| self.world.buildings[i].kind == Machine::CatBed)
        };
        if fatigue >= FATIGUE_EXHAUSTED && !self.target().is_some_and(|target| bed(target.cell)) {
            return hint(words::SLEEPY);
        }
        if let Some((words, is_button)) = self.cabin_words() {
            return Some((vec![words.to_owned()], is_button));
        }
        if let Some(words) = self.room_words() {
            return Some((vec![words], true));
        }
        if self.world.carried_grave().is_some() {
            return hint(words::carried(self.by_touch()));
        }
        if let Some(words) = self.ride_words(true) {
            return hint(words);
        }
        if let Some(words) = self.escape_words() {
            return hint(words);
        }
        // Своя постройка и дверь под E важнее ниндзя, а растение подождёт.
        let idle = self.target().is_none_or(|target| target.deed == Deed::Pick);
        let spelled = self.parry_words().filter(|_| idle);
        if let (Some(words), None) = (spelled, self.pointed()) {
            return hint(words);
        }
        // Заколдованному важнее всего расколдоваться, но постройка под прицелом говорит о себе.
        let curse = self.curse_words().filter(|_| !self.points_at_target());
        if let Some(words) = curse {
            return hint(&words);
        }
        // Снизу стучат и ждут ответа или под колокольчиком подарок: E сейчас истории, что бы ни лежало в лапе.
        if let Some((words, is_button)) = self.knock_words().filter(|_| self.world.knock_waits()) {
            return Some((vec![words], is_button));
        }
        // В стороне от колокольчика плашка подсказывает действие предмета в лапе.
        if self.target().is_some_and(|t| t.deed == Deed::Bell) && !self.points_at_target() {
            let hand = self.world.bag.selected_stack();
            if !hand.is_empty() && self.world.catalog.item(hand.item).food > 0. {
                return hint(if self.by_touch() {
                    "Тапни — съесть"
                } else {
                    "ПКМ — съесть"
                });
            }
            if !hand.is_empty() && PlantKind::from_seed(hand.item).is_some() {
                return hint(if self.by_touch() {
                    "Тапни по земле — посадить семечко"
                } else {
                    "ПКМ — посадить семечко (трава, земля; пальма — песок)"
                });
            }
            if let Some(words) = self.thread_hint().filter(|_| !self.lacks_petals()) {
                return hint(&words);
            }
        }
        let talk = self.talk_words().or_else(|| self.aerial_words());
        let talk = talk.or_else(|| self.lodge_words());
        let talk = talk.or_else(|| self.pal_words());
        let talk = talk.or_else(|| self.host_words());
        let talk = talk.or_else(|| self.treat_words());
        let lines = match (talk, self.subject()) {
            (Some(words), _) => Some(vec![words]),
            (None, Some(i)) => self.building_words(i),
            (None, None) => {
                let words = self.giant_words().or_else(|| self.take_ball_words());
                let words = words.or_else(|| self.plant_words());
                let words = words
                    .or_else(|| self.grave_words())
                    .or_else(|| self.fountain_words())
                    .or_else(|| self.terminal_words())
                    .or_else(|| self.bell_words());
                words.map(|words| vec![words])
            }
        };
        match lines {
            // Нажать плашку раньше поклёвки — смотать леску.
            Some(lines) => {
                let waits = self.subject().and_then(|i| self.cast(i));
                Some((lines, waits != Some(true)))
            }
            None => {
                if let Some(words) = self.ghost_words() {
                    return hint(&words);
                }
                // На санках «вниз» — тормоз, и как спрыгнуть с крыши, говорить незачем.
                let rides = self.world.hero.gear.is_some();
                let climb = self.climb_words().filter(|_| !rides);
                let held = || self.throw_words().or_else(|| self.throw_ball_words());
                let held = || held().or_else(|| self.plumage_words());
                let held = || held().or_else(|| self.bucket_words());
                if let Some(words) = climb.or_else(held) {
                    return hint(words);
                }
                let potion = || self.drink_words().or_else(|| self.beast_words());
                if let Some(words) = self.flask_words().or_else(potion) {
                    return hint(&words);
                }
                if let Some(words) = self.thread_hint().filter(|_| !self.lacks_petals()) {
                    return hint(&words);
                }
                // На стук уже ответили, а земля светится до рассвета там, где котик живёт: о ней — после дел.
                if let Some((words, is_button)) = self.knock_words() {
                    return Some((vec![words], is_button));
                }
                let tired = (fatigue >= FATIGUE_TIRED).then_some(words::TIRED);
                let words = tired.or_else(|| self.ride_words(false));
                let words = words.and_then(hint).or_else(advice);
                let words = words.or_else(|| hint(&self.thread_hint()?));
                // Гость ходит хвостиком весь день, и буква E стоит у его лапок: плашка о нём — когда больше не о чем.
                words.or_else(|| Some((vec![self.guest_words()?], true)))
            }
        }
    }

    /// Плашка над быстрым рядом: место в кадре и строки.
    pub(super) fn plate(&self) -> Option<([i32; 4], Vec<String>)> {
        let (lines, is_button) = self.plate_words()?;
        let (row, letters) = match self.device {
            // Кнопка — под палец. Длинная строка ложится в две: по бокам джойстик и кнопки.
            Device::Touch => {
                let row = if is_button { 22 } else { 13 };
                (row, text::fit(self.pad.belt.len() as i32 - 22))
            }
            Device::Keys | Device::Gamepad => (13, usize::MAX),
        };
        let labels = self.labels();
        // Перевод — по русской строке: клавиши в нём подписывают так же, как в ней.
        let lines = lines.iter().flat_map(|line| {
            let line = match self.translated(line) {
                Some(shown) => labels.line_in(self.lang, line, &shown),
                None => labels.line(line),
            };
            text::wrap(&line, letters)
        });
        let lines: Vec<_> = lines.collect();
        let (_, top, _) = self.slot(0);
        let wide = lines.iter().map(|line| text::width(line, 1)).max()? + row;
        let tall = row * lines.len() as i32;
        let sings =
            self.by_touch() && is_button && self.target().is_some_and(|t| t.deed == Deed::Paw);
        let tall = if sings { tall.max(36) } else { tall };
        let left = self.belt_middle() - wide / 2;
        // Рисунок и нажатие сдвигаются вместе, когда лента занимает несколько строк.
        let shift = LINE_TALL * self.lines.lines.len().saturating_sub(1) as i32;
        Some(([left, top - 17 - tall - shift, wide, tall], lines))
    }

    /// Постройка под прицелом. Для проката, памятника, заряда и таблички соседа ещё показываем, что сделает E рядом.
    fn subject(&self) -> Option<usize> {
        self.pointed().or_else(|| {
            let target = self.target()?;
            let i = self.world.building_at(target.cell)?;
            let speaks = matches!(
                target.deed,
                Deed::Rent | Deed::Statue | Deed::Heist | Deed::Scheme
            );
            let speaks = speaks || self.world.charge_at(i).is_some();
            let speaks = speaks || self.world.is_keeper_post(target.cell);
            (self.by_touch() || speaks).then_some(i)
        })
    }

    /// Что заберёт кнопка «забрать»: постройка с плашки или могилка рядом. Ответ — куда тянется
    /// лапа.
    pub(super) fn takeable(&self) -> Option<Vec2> {
        let world = &self.world;
        let is_busy = world.hero.ride.is_some() || world.carried_grave().is_some();
        let is_busy = is_busy || world.hero.is_shaped();
        if !self.is_up() || is_busy || self.catch_words().is_some() {
            return None;
        }
        if self.room_words().is_some() || self.stop_words().is_some() {
            return None; // Плашка говорит о двери, о вещи в комнате или о станции.
        }
        if self.target().is_some_and(|target| target.deed == Deed::Paw) {
            return None; // Плашка поёт: постройку под лапой не забираем.
        }
        if let Some(i) = self.subject() {
            let Cell { x, y } = world.buildings[i].cell;
            return self.is_takeable(i).then(|| center((x, y)));
        }
        let target = self.target().filter(|target| target.deed == Deed::Grave)?;
        let is_movable = self.is_movable(world.grave_near(world.hero.position)?);
        is_movable.then(|| center((target.cell.x, target.cell.y)))
    }

    /// Предложить ли взять могилку в лапы. Когда в лапе цветок, предлагаем положить его.
    fn is_movable(&self, grave: usize) -> bool {
        !words::has_flower(&self.world) && self.world.may_move_grave(grave)
    }

    /// Готовое ядро держат, чтобы запустить сигнал, за поплавком следят, у прилавка ждёт покупатель,
    /// а с почты забирают рыбок: кнопка «забрать» их не снимет.
    fn is_takeable(&self, i: usize) -> bool {
        let rainbow = &self.world.rainbow;
        let core = self.world.buildings[i].kind == Machine::RainbowCore;
        let launches = core && (rainbow.hold.is_some() || rainbow.next_arc().is_none());
        let stall = self.world.stall(i);
        let serves = stall.is_some_and(|stall| stall.waiting().is_some())
            || self
                .world
                .mail_pad(i)
                .is_some_and(|pad| pad.has_fish(self.world.uid));
        self.world.can_take(i) && !launches && !serves && self.cast(i).is_none()
    }

    /// Название постройки и клавиши. Хозяйству есть что рассказать, у него для клавиш своя строка.
    /// На телефоне плашка сама — кнопка «забрать», и слово это стоит первым.
    fn building_words(&self, i: usize) -> Option<Vec<String>> {
        let building = &self.world.buildings[i];
        if self.world.is_keeper_post(building.cell) {
            return Some(vec![self.world.keeper_plate()?]);
        }
        let target = self.target().filter(|target| target.cell == building.cell);
        if let Some(line) = target.and_then(|target| words::neighbor_words(&self.world, target)) {
            return Some(vec![line]);
        }
        if target.is_some_and(|t| t.deed == Deed::Statue) {
            let hint = self.world.statue_hint(i).replace("[E] —", "E -");
            let line = if !self.is_takeable(i) {
                hint
            } else if self.by_touch() {
                format!("Забрать памятник · {hint}")
            } else {
                format!("{hint} · X - забрать")
            };
            return Some(vec![line]);
        }
        if let Some(hint) = self.pet_words(i).filter(|_| target.is_some()) {
            return Some(vec![hint]);
        }
        if building.kind == Machine::RequestBox && target.is_some_and(|t| t.deed == Deed::Open) {
            let b = self.world.request_box(building.cell)?;
            let take = self.is_takeable(i);
            let mut lines = Vec::new();
            if self.by_touch() {
                if take {
                    lines.push("Забрать ящик червя".into());
                }
                lines.push(b.touch_hint(&self.world.catalog).replace("[E] —", "E -"));
            } else {
                let mut hint = b.chest_hint(&self.world.catalog).replace("[E] —", "E -");
                if take {
                    hint.push_str(" · X - забрать");
                }
                lines.push(hint);
            }
            return Some(lines);
        }
        if target.is_some_and(|t| t.deed == Deed::Rent) {
            // _touch_hint оставляет до « · » действие плашки. За снаряжением — кнопка E.
            if self.by_touch() && self.is_takeable(i) {
                return Some(vec!["Забрать прокат".into()]);
            }
            let hint = self.world.rental_hint(i, self.by_touch());
            return Some(vec![hint.replace("[E] —", "E -").replace("ПКМ —", "ПКМ -")]);
        }
        let name = self.world.catalog.item_name(building.kind.item()?);
        let status = words::status(&self.world, building.cell);
        let deed = target.and_then(|target| words::deed(&self.world, target));
        // Семёрка отвечает: новый сигнал подождёт, и забирать ядро незачем.
        if building.kind == Machine::RainbowCore && self.world.rainbow.concert.is_some() {
            return status.map(|words| vec![words]);
        }
        if self.by_touch()
            && target.is_some_and(|t| t.deed == Deed::Launch)
            && self.world.rainbow.hold.is_none()
            && self.world.rainbow.next_arc().is_none()
        {
            return Some(vec![
                self.lang.text("Радужное ядро: горят все дуги").into(),
                self.lang.text("Держи палец на ядре 3 с").into(),
            ]);
        }
        let deed = deed.map(|deed| format!("E - {deed}"));
        // Пока её чинят, забирать и крутить незачем: палец на плашке держит E.
        let mends = target.is_some_and(|target| target.deed == Deed::Repair);
        let keys = |words: Vec<Option<String>>, comma: &str| {
            let words: Vec<_> = words.into_iter().flatten().collect();
            (!words.is_empty()).then(|| words.join(comma))
        };
        let keys = match self.device {
            Device::Touch if self.is_takeable(i) && !mends => {
                let take = format!("Забрать: {name}");
                let line = keys(vec![Some(take), deed], ". ");
                return Some(status.into_iter().chain(line).collect());
            }
            Device::Touch => {
                let chest = building.chest.as_ref();
                let chest = chest.filter(|_| !building.permanent && !mends);
                let full = chest.map(|_| "Пустой можно забрать".to_owned());
                keys(vec![deed, full], ". ")
            }
            Device::Keys | Device::Gamepad => {
                let turn = words::turn(&self.world, building.cell).filter(|_| !mends);
                let turn = turn.map(str::to_owned);
                let stays = building.permanent || self.world.is_lamp_soiled(building.cell);
                let stays = stays || self.world.is_fused(i);
                // Червя из дома не выгоняют.
                let home = self.world.burrow(i);
                let stays = stays || home.is_some_and(|home| home.worm.is_some());
                let stays = stays || self.world.yard_at(building.cell).is_some();
                let take = (!stays).then(|| "X - забрать".to_owned());
                keys(vec![deed, turn, take], ", ")
            }
        };
        match status {
            Some(status) => Some([status].into_iter().chain(keys).collect()),
            None => Some(vec![format!("{name}. {}", keys?)]),
        }
    }

    /// Нора и кормушка под клавишей E сами говорят, что она сделает.
    fn pet_words(&self, i: usize) -> Option<String> {
        let hint = self.world.pet_hint(i)?.replace("[E] —", "E -");
        let what = if self.world.burrow(i).is_some() {
            "нору"
        } else {
            "кормушку"
        };
        Some(if !self.is_takeable(i) {
            hint
        } else if self.by_touch() {
            format!("Забрать {what} · {hint}")
        } else {
            format!("{hint} · X - забрать")
        })
    }

    fn plant_words(&self) -> Option<String> {
        let hint = self.world.plant_hint(self.pickable()?, self.by_touch());
        Some(hint.replace("[E] —", "E -").replace("ЛКМ —", "ЛКМ -"))
    }

    fn grave_words(&self) -> Option<String> {
        let target = self.target().filter(|target| target.deed == Deed::Grave)?;
        let grave = self.world.grave_near(self.world.hero.position)?;
        let nick = &self.world.graves[grave].nick;
        let deed = words::deed(&self.world, target)?;
        Some(match self.device {
            _ if !self.is_movable(grave) => format!("Могилка {nick}. E - {deed}"),
            Device::Touch => format!("Забрать: могилка {nick}. E - {deed}"),
            _ => format!("Могилка {nick}. E - {deed}, X - перенести"),
        })
    }

    fn fountain_words(&self) -> Option<String> {
        self.target()
            .filter(|target| target.deed == Deed::Fountain)?;
        let has_flower = words::has_flower(&self.world);
        Some(words::fountain::hint(has_flower, self.by_touch()).to_owned())
    }

    fn bell_words(&self) -> Option<String> {
        let target = self.target().filter(|target| target.deed == Deed::Bell)?;
        if let Some((words, _)) = self.knock_words() {
            return Some(words);
        }
        let deed = words::deed(&self.world, target)?;
        Some(format!("E - {deed}"))
    }

    fn terminal_words(&self) -> Option<String> {
        let target = self.target().filter(|target| target.deed == Deed::Read)?;
        let deed = words::deed(&self.world, target)?;
        Some(format!("Терминал. E - {deed}"))
    }

    /// Палец на плашке постройки, жителя, растения, могилки или терминала. Остальные подсказки —
    /// не кнопки.
    pub(super) fn on_plate(&self, at: (i32, i32)) -> bool {
        let button = self.plate_words().is_some_and(|(_, button)| button);
        let plate = self.plate().filter(|_| button);
        plate.is_some_and(|(area, _)| holds(area, at))
    }

    /// Палец на панелях вверху: на полосках котика или на миникарте.
    pub(super) fn covers(&self, at: (i32, i32)) -> bool {
        [self.bars_area(), self.map_area()]
            .iter()
            .any(|&area| holds(area, at))
    }

    pub(super) fn bars_area(&self) -> Area {
        let [left, top, ..] = self.shape.insets;
        [left + 6, top + 6, 96, 58]
    }

    /// Плашка часов посередине вверху.
    pub(super) fn clock_area(&self) -> Area {
        let wide = text::width(&self.day_label(), 1).max(STRIP) + 10;
        let left = self.shape.size.0 / 2 - wide / 2;
        [left, self.shape.insets[1] + 4, wide, 19]
    }

    pub(super) fn map_area(&self) -> Area {
        super::minimap::area(self.shape, self.by_touch())
    }

    /// Все плашки поверх мира: стрелка к цели их обходит.
    pub(super) fn panels(&self) -> Vec<Area> {
        let (middle, top) = (self.shape.size.0 / 2, self.shape.insets[1]);
        let under = |wide: i32, from: i32, tall: i32| [middle - wide / 2, top + from, wide, tall];
        let mut panels = vec![self.clock_area()];
        if !self.world.is_letter() {
            panels.extend([self.bars_area(), self.map_area()]);
        }
        panels.extend(self.bell_area().into_iter().chain(self.team_area()));
        if self.world.clock.is_dusk() && !self.world.is_night_calm() {
            panels.push(under(120, 25, 15));
        }
        if self.world.rainbow.hold.is_some() {
            panels.push(under(132, 44, 21));
        }
        let gifts = self.gift_strip().map(|(x, y, wide)| [x, y, wide, 22]);
        let [plate, raid] = [self.plate(), self.raid_plate()].map(|plate| Some(plate?.0));
        panels.extend(self.card_area().into_iter().chain(gifts));
        panels.extend(plate.into_iter().chain(raid));
        panels.extend(self.heading_area());
        let (left, low, side) = self.slot(0);
        if !self.world.is_letter() {
            panels.push([left, low, side * self.world.bag.hotbar() as i32, side]);
        }
        for (up, line) in (1..).zip(&self.lines.lines) {
            let wide = text::width(&line.text, 1) + 8;
            let y = low - 4 - LINE_TALL * up;
            panels.push([self.belt_middle() - wide / 2, y, wide, LINE_TALL]);
        }
        panels
    }

    /// За один шаг могут прийти сразу несколько новостей, например победа и полный рюкзак.
    pub(super) fn news(&self) -> Vec<String> {
        let world = &self.world;
        let mut news = Vec::new();
        let mut add = |line: String| {
            if !line.is_empty() && !news.contains(&line) {
                news.push(line);
            }
        };
        if let Some(words) = self.ninja_news() {
            add(words);
        }
        for words in self.bird_news() {
            add(words);
        }
        for words in self.potion_news() {
            add(words);
        }
        if world
            .omens
            .iter()
            .any(|e| matches!(*e, Omen::Dispelled { credit, .. } if world.is_own(credit)))
        {
            add("Тень рассеяна! Хорошая работа".into());
        }
        if let Some(tended) = world.tended {
            // Про ателье — один раз за игру. В мире на несколько котиков нашивка не поможет: молчим.
            let tip = self.seed_tip.get() && !self.is_shared();
            let (line, tipped) = words::tended(world, tended, tip);
            if tipped {
                self.seed_tip.set(false);
            }
            add(line);
        }
        if let Some(tiles) = world.hero.feats.cushioned {
            add(words::blast::cushioned(tiles));
        }
        if let Some(taken) = world.taken {
            add(words::taken(world, taken));
        }
        match world.reply {
            Some(Reply::Plucked(flower)) => {
                let mut lines = flower.news(&world.catalog, self.sewn.light);
                if flower.first_rocket {
                    self.rocket_lesson(&mut lines);
                }
                for line in lines {
                    add(line);
                }
            }
            Some(reply) => add(words::reply(world, reply, self.asked, self.by_touch())),
            None => {}
        }
        if let Some(why) = world.denied {
            let pointed = self.pointed();
            let statue = pointed.and_then(|i| world.statue(i));
            let is_hoop = pointed.is_some_and(|i| world.buildings[i].kind == Machine::Hoop);
            if let (Denial::Foreign, Some(s)) = (why, statue) {
                add(format!("Это памятник котика {}", s.name()));
            } else if is_hoop && why == Denial::Cramped {
                add(words::balls::STUCK.into());
            } else {
                add(words::denial(world, why, world.bag.selected_stack().item));
            }
        }
        if world.is_crammed() {
            add(words::crammed(world));
        }
        for words in world.events.iter().filter_map(|&e| words::event(world, e)) {
            add(words);
        }
        for event in &world.paws.events {
            let words = match *event {
                paws::Event::Refused {
                    cell: (x, y),
                    why: paws::Refusal::Pond,
                } => {
                    add(world.foreign_pond_words(Cell { x, y }));
                    None
                }
                paws::Event::Refused {
                    why: paws::Refusal::Guarded,
                    ..
                } if world.is_cradle() => Some(words::KEPT),
                paws::Event::Refused { why, .. } => {
                    let has_flask = world.bag.selected_stack().item == Item::FLASK;
                    Some(if has_flask {
                        words::flasks::refusal(why)
                    } else {
                        words::refusal(why)
                    })
                }
                paws::Event::Turned { cell: (x, y) } if world.denied.is_none() => {
                    for line in world.request_turned_note(Cell { x, y }) {
                        add(line);
                    }
                    None
                }
                paws::Event::Rinsed { .. } => Some(words::birds::RINSED),
                paws::Event::Foreign {
                    item: Item::LIGHT_BUD,
                    ..
                } => (world.denied.is_none()).then_some("Посажено! Направь на росток луч"),
                paws::Event::Foreign {
                    item: Item::DYNAMITE | Item::ATOM_BOMB,
                    cell: (x, y),
                } if world.denied.is_none() => {
                    let target = Target {
                        cell: Cell { x, y },
                        deed: Deed::Use,
                    };
                    let near = world.target(target.cell) == Some(target);
                    Some(words::blast::placed(near))
                }
                // Остальное скажет тот, чьё это дело. А уголь и кирку никуда не поставить, и говорить тут не о чем.
                _ => None,
            };
            if let Some(words) = words {
                add(words.into());
            }
        }
        news
    }

    pub(super) fn draw_hud(&self, canvas: &mut Canvas) {
        if self.flash > 0. {
            // Ушиб: весь кадр краснеет и отходит.
            let [_, r, g, b] = DANGER.to_be_bytes();
            canvas.veil([r, g, b, (self.flash * 64.) as u8]);
        }
        self.draw_dream(canvas);
        // В гондоле лапы заняты, а из комнаты до мира не дотянуться.
        if self.indoors.is_some() {
            if self.device != Device::Touch && !self.has_window() {
                self.draw_cross(canvas);
            }
        } else if self.is_up() && self.world.hero.ride.is_none() {
            match self.device {
                Device::Touch => self.draw_reach(canvas),
                Device::Keys | Device::Gamepad => self.draw_aim(canvas),
            }
            self.draw_target(canvas);
            self.draw_liana_key(canvas);
        }
        // Спящему идти некуда, а рамка цели легла бы поверх сна.
        if self.world.hero.nap.is_none() {
            self.draw_way(canvas);
        }
        // Раньше плашек: тень под словами их не гасит.
        self.draw_heading(canvas);
        // Письмо — это сцена. Ни сил, ни карты, ни вещей в ней не нужно: только карточка и слова.
        let is_letter = self.world.is_letter();
        if !is_letter {
            self.draw_life(canvas);
        }
        self.draw_gifts(canvas);
        self.draw_day(canvas);
        self.draw_bell(canvas);
        self.draw_countdown(canvas);
        self.draw_now(canvas);
        let friends = self.beacons();
        if !is_letter {
            super::minimap::draw(
                canvas,
                &self.world,
                &self.minimap,
                &friends,
                self.map_area(),
            );
        }
        self.draw_team(canvas);
        self.draw_raid(canvas);
        self.draw_alarm(canvas);
        for number in 0..self.world.bag.hotbar() {
            if !is_letter {
                self.draw_slot(canvas, number);
            }
        }
        if let Some(([x, y, wide, tall], lines)) = self.plate() {
            let area = Rect::new(x as f32, y as f32, wide as f32, tall as f32);
            canvas.fill(area, VEIL, (0, 0));
            let row = tall / lines.len() as i32;
            for (i, line) in (0..).zip(&lines) {
                let left = x + (wide - text::width(line, 1)) / 2;
                canvas.label(left, y + i * row + row / 2 - 3, 1, line, CHOSEN);
            }
        }
        self.draw_notes(canvas);
        self.draw_waiting(canvas);
        self.draw_paper(canvas);
        self.draw_discovery(canvas);
        self.draw_recap(canvas);
    }

    pub(super) fn draw_notes(&self, canvas: &mut Canvas) {
        let (_, top, _) = self.slot(0);
        self.draw_notes_at(canvas, self.belt_middle(), top);
    }

    pub(super) fn draw_notes_at(&self, canvas: &mut Canvas, middle: i32, top: i32) {
        for (up, line) in (1..).zip(&self.lines.lines) {
            let width = text::width(&line.text, 1);
            let (x, y) = (middle - width / 2, top - 1 - LINE_TALL * up);
            let plate = Rect::new((x - 4) as f32, (y - 3) as f32, (width + 7) as f32, 13.);
            let note = &self.notes.notes()[line.source];
            let step = note.fade();
            let alpha = step * (255 / mur_glitch_core::notes::FADE_STEPS);
            let mut background = VEIL;
            background[3] = (u16::from(VEIL[3]) * u16::from(alpha) / 255) as u8;
            canvas.fill(plate, background, (0, 0));
            canvas.fading_label(x, y, &line.text, note.ink.unwrap_or(LINE), alpha);
        }
    }

    /// Рамка у первой преграды на пути лапы. Крест остаётся на нажатой клетке,
    /// даже если лапа до неё не достаёт и рамки нет.
    pub(super) fn draw_aim(&self, canvas: &mut Canvas) {
        if self.has_window() {
            return;
        }
        let paws = &self.world.paws;
        let plant = self.world.chop_target(self.aimed());
        if let Some(plant) = plant {
            let (x, y) = cell_of(self.world.plants[plant].root);
            // На ПК у ствола остаётся ход рубки, рамкой отмечена цель луча.
            self.progress(canvas, (x, y - 1), paws.progress, 2);
        }
        if let Some(cell) = paws.aim {
            // В `_draw_cross_layer` рамка в две точки экрана, а в кадре это одна. Сколько раскопано,
            // видно в самом мире, по полосе под лучом.
            let (x, y) = self.place_of(cell);
            canvas.frame(x, y, self.grown(SIZE), HAZARD);
        }
        self.draw_cross(canvas);
    }

    /// Над чем стоит буква E: цель и место буквы в кадре.
    pub(super) fn marked(&self) -> Option<(Target, (i32, i32))> {
        if self.probe().is_some() || self.catch_words().is_some() {
            return None;
        }
        let target = self.target().filter(|target| match target.deed {
            Deed::Dismantle => self.world.key.progress() > 0.,
            Deed::Launch => self.world.core_waits(),
            // О гондоле, дверце котолёта, вещах в комнате и лапе из озера говорит плашка.
            Deed::Ride | Deed::Enter | Deed::Leave | Deed::Handle(_) | Deed::Paw => false,
            _ => true,
        })?;
        let Cell { x, y } = target.cell;
        let half = SIZE / 2;
        let place = if target.deed == Deed::Neighbour {
            let x = (self.world.neighbour.pos.x() - f64::from(half)).round() as i32;
            self.key_place((x + half, (y + 1) * SIZE))
        } else if let Some(at) = self.clues_aimed() {
            self.key_place((at.x as i32, at.y as i32))
        } else if let Some(at) = self
            .radist_aimed()
            .or_else(|| self.lodger_aimed())
            .or_else(|| self.pal_aimed())
            .or_else(|| self.host_aimed())
            .or_else(|| self.guest_aimed())
        {
            self.key_place((at.x as i32, (y + 1) * SIZE))
        } else if let Some(giant) = self.giant_aimed() {
            // Как у жителей: над головой имя, а буква под лапами.
            self.key_place((giant.x as i32, giant.y as i32 + 21))
        } else if let Some(ball) = self.near_ball() {
            // Мячик катится, и буква едет над ним.
            let at = self.world.balls.list[ball].position.rounded();
            self.key_above((at.x as i32, at.y as i32 - 9))
        } else if let Some((at, up)) = self.over_guest() {
            self.key_above((at.x as i32, at.y as i32 - up + KEY_UP))
        } else if let Some(npc) = self.companion() {
            // Над головой у жителя имя и метка, буква встаёт под лапками.
            let x = (self.world.villagers[npc].body.at.x() - f64::from(half)).round() as i32;
            self.key_place((x + half, (y + 1) * SIZE))
        } else {
            // Клетка растения — земля под ним, а буква встаёт у ствола. Табличек она не
            // закрывает: они в мире и растут вместе с ним, а сама буква — нет.
            let up = i32::from(target.deed == Deed::Pick);
            let (x, y) = self.over_ears((x * SIZE + half, (y - up) * SIZE));
            let grown = self.scale() as f32;
            let (side, low) = (11. / grown, y as f32 - (KEY_UP - 3) as f32 / grown);
            let key = Rect::new(x as f32 - 5. / grown, low, side, side);
            let lift = crew::lift(key, &self.tags, f32::MAX) as i32;
            self.key_above((x, y - lift))
        };
        Some((target, place))
    }

    /// Котик стоит на самой цели: буква встаёт над ушками, а не на мордочке. `at` — над чем она стояла бы без него. Пока над
    /// ним висит заглавие, там место занято.
    fn over_ears(&self, at: (i32, i32)) -> (i32, i32) {
        let cat = self.world.hero.position.rounded();
        let (x, y) = (cat.x as i32, cat.y as i32);
        let is_here = (x - at.0).abs() < SIZE && (y - at.1).abs() <= SIZE;
        if is_here && self.heading.is_away() {
            (at.0, at.1.min(y - EARS))
        } else {
            at
        }
    }

    /// Место клавиши под этой точкой мира.
    pub(super) fn key_place(&self, at: (i32, i32)) -> (i32, i32) {
        let (x, y) = self.onto(at);
        (x - SIZE / 2, y)
    }

    /// Место клавиши над этой точкой мира.
    fn key_above(&self, at: (i32, i32)) -> (i32, i32) {
        let (x, y) = self.key_place(at);
        (x, y - KEY_UP)
    }

    /// Буква E над тем, что она откроет или переключит. У клавиши, которую держат, чтобы
    /// разобрать постройку, — ещё и сколько осталось.
    fn draw_target(&self, canvas: &mut Canvas) {
        let Some((Target { cell, deed }, place)) = self.marked() else {
            return;
        };
        // За тёплой стенкой стучат, и на ней проступают круги: рамка с буквой заслонила бы самое главное.
        if deed == Deed::Knock && self.world.is_story() && self.world.knock.is_shown() {
            return;
        }
        let walks = matches!(
            deed,
            Deed::Talk
                | Deed::Neighbour
                | Deed::Aerial
                | Deed::Lodge
                | Deed::Clues
                | Deed::Pal
                | Deed::Host
                | Deed::Guest
                | Deed::Ball
                | Deed::Giant
                | Deed::Treat
        );
        // Земля светится под самим котиком: рамка обвела бы его, а не свет.
        let is_under = deed == Deed::Knock && cell_of(self.world.hero.position) == (cell.x, cell.y);
        if !walks && !is_under {
            let y = cell.y - i32::from(deed == Deed::Pick);
            let at = self.mark(canvas, (cell.x, y), LINE, self.world.key.progress());
            if deed == Deed::Open && !self.has_window() {
                if let Some(peek) = self.world.chest_peek(cell) {
                    self.draw_peek(canvas, &peek, at, place.1);
                }
            }
        }
        // Сердечку и «ШШ!» над табличкой червя буква уступает место.
        let home = self
            .world
            .building_at(cell)
            .and_then(|i| self.world.burrow(i));
        if !home.is_some_and(|home| home.hug.max(home.hiss) > 0.) {
            self.draw_key(canvas, place, "E");
        }
    }

    /// Палец на букве E или чуть мимо неё.
    pub(super) fn on_key(&self, (u, v): (i32, i32)) -> bool {
        const SLOP: i32 = 6;
        self.marked().is_some_and(|(_, (x, y))| {
            (x - SLOP..x + KEY + SLOP).contains(&u) && (y - SLOP..y + KEY + SLOP).contains(&v)
        })
    }

    /// Клавиша посередине клетки кадра.
    pub(super) fn draw_key(&self, canvas: &mut Canvas, (x, y): (i32, i32), key: &'static str) {
        canvas.rect(x + 3, y + 3, 11, 11, PLATE);
        canvas.frame(x + 3, y + 3, 11, LINE);
        canvas.label(x + 6, y + 5, 1, self.labels().key(key), CHOSEN);
    }

    /// Общая рамка действий и сенсорного прицела.
    pub(super) fn mark(
        &self,
        canvas: &mut Canvas,
        cell: paws::Cell,
        color: u32,
        done: f64,
    ) -> (i32, i32) {
        let (x, y) = self.progress(canvas, cell, done, 2);
        canvas.frame(x, y, self.grown(SIZE), color);
        (x, y)
    }

    /// Где в кадре левый верхний угол клетки мира.
    pub(super) fn place_of(&self, cell: paws::Cell) -> (i32, i32) {
        self.onto((cell.0 * SIZE, cell.1 * SIZE))
    }

    /// Доля сделанного в клетке мира. Возвращает, где клетка в кадре.
    fn progress(&self, canvas: &mut Canvas, cell: paws::Cell, done: f64, inset: i32) -> (i32, i32) {
        let (x, y) = self.place_of(cell);
        if done > 0. {
            let side = self.grown(SIZE);
            let width = side - 2 * inset;
            let done = (f64::from(width) * done.min(1.)).round() as i32;
            canvas.rect(x + inset, y + side - inset - 3, width, 3, PLATE);
            canvas.rect(x + inset, y + side - inset - 3, done, 3, CHOSEN);
        }
        (x, y)
    }

    fn draw_life(&self, canvas: &mut Canvas) {
        let (hero, traits) = (&self.world.hero, &self.world.traits);
        let [left, top, ..] = self.shape.insets;
        let (x, y) = (left + 8, top + 8);
        let (wide, tall) = (92, 11);
        let part = |now: f64, most: f64| ((now / most).clamp(0., 1.) * f64::from(wide)) as i32;
        let veil = |canvas: &mut Canvas, y: i32, tall: f32| {
            canvas.fill(Rect::new((x - 2) as f32, y as f32, 96., tall), VEIL, (0, 0));
        };
        veil(canvas, y - 2, 15.);
        canvas.rect(x, y, wide, tall, PLATE_HI);
        canvas.rect(x, y, part(hero.hp, traits.max_hp), tall, HEALTH);
        let (now, most) = (hero.hp.max(0.).ceil(), traits.max_hp);
        let life = if self.lang == Default::default() {
            format!("{now:.0} из {most:.0}")
        } else {
            let (now, most) = (format!("{now:.0}"), format!("{most:.0}"));
            self.lang
                .fill("{now} из {all}", &[("now", &now), ("all", &most)])
        };
        let middle = |words: &str| x + (wide - text::width(words, 1)) / 2;
        canvas.outlined(middle(&life), y + 2, &life, LINE);
        // Заряд импульса, как полоска под здоровьем в игре.
        veil(canvas, y + 14, 13.);
        let charged = part(self.world.charge(), 1.) as f32;
        let bar = Rect::new(x as f32, (y + 16) as f32, charged, 9.);
        canvas.fill(bar, CHARGE, (0, 0));
        let pulse = self.lang.text(self.pulse_name());
        let pulse = match self.device {
            Device::Touch => pulse.to_owned(),
            _ => self.labels().line(&format!("Q - {pulse}")),
        };
        canvas.outlined(middle(&pulse), y + 17, &pulse, LINE);
        let mut low = y + 28;
        if self.world.fatigue_on() {
            veil(canvas, low, 13.);
            self.draw_fatigue(canvas, (x, low + 2), wide);
            low += 14;
        }
        let air = MAX_AIR * traits.air;
        if hero.air < air - 0.01 {
            veil(canvas, low, 8.);
            canvas.rect(x, low + 2, part(hero.air, air), 4, AIR);
        }
    }

    /// Который день и час, в сумерках — сколько до ночи, а ночью — уголки опасности по краям.
    fn draw_day(&self, canvas: &mut Canvas) {
        let clock = &self.world.clock;
        let game = !clock.pace.is_workshop();
        // Где бояться некого, ночь — просто темнота. Новенького не замечают: час до ночи ему считают, а пугать нечем.
        let is_scary = !self.world.is_night_calm();
        let dusk = clock.is_dusk() && is_scary;
        let night = clock.is_night() && is_scary && self.world.hero.quiet == 0;
        let words = self.day_label();
        if !game && !self.has_window() {
            self.draw_workshop_clock(canvas);
        }
        let (all, tall) = self.shape.size;
        let (middle, top) = (all / 2, self.shape.insets[1]);
        let wide = text::width(&words, 1);
        let room = wide.max(STRIP);
        let plate = Rect::new(
            (middle - room / 2 - 5) as f32,
            (top + 4) as f32,
            (room + 10) as f32,
            19.,
        );
        canvas.fill(plate, VEIL, (0, 0));
        let ink = if night { blend(DANGER, LINE, 90) } else { LINE };
        canvas.label(middle - wide / 2, top + 7, 1, &words, ink);
        let left = middle - STRIP / 2;
        let mark = left + (clock.sun() * f64::from(STRIP)) as i32;
        let sun = blend(PLATE_HI, HAZARD, 90 + (clock.daylight() * 166.) as i32);
        canvas.rect(left, top + 18, STRIP, 2, PLATE_HI);
        canvas.rect(mark - 2, top + 16, 5, 6, PLATE);
        canvas.rect(mark - 1, top + 17, 3, 4, if night { DANGER } else { sun });
        if dusk {
            let left = clock.until_night().ceil() as i32;
            let words = self
                .lang
                .fill("Ночь через {n} с", &[("n", &left.to_string())]);
            let wide = text::width(&words, 1);
            let (x, y) = (middle - wide / 2, top + 29);
            let plate = Rect::new((x - 6) as f32, (y - 4) as f32, (wide + 11) as f32, 15.);
            canvas.fill(plate, VEIL, (0, 0));
            canvas.border(x - 6, y - 4, wide + 11, 15, blend(PLATE, DANGER, 180));
            // Последние секунды мигают.
            let hot = left <= 5 && left % 2 == 1;
            let ink = blend(DANGER, LINE, if hot { 154 } else { 64 });
            canvas.label(x, y, 1, &words, ink);
        }
        if night {
            const LONG: i32 = 11;
            for (x, y) in [(2, 2), (all - 4, 2), (2, tall - 4), (all - 4, tall - 4)] {
                let (right, low) = (x > middle, y > middle);
                canvas.rect(if right { x - LONG + 2 } else { x }, y, LONG, 2, DANGER);
                canvas.rect(x, if low { y - LONG + 2 } else { y }, 2, LONG, DANGER);
            }
        }
    }

    fn draw_slot(&self, canvas: &mut Canvas, number: usize) {
        let bag = &self.world.bag;
        let (x, y, side) = self.slot(number);
        let chosen = bag.selected == number;
        let area = Rect::new(x as f32, y as f32, side as f32, side as f32);
        canvas.fill(area, VEIL, (0, 0));
        let edge = if chosen { CHOSEN } else { title::BORDER };
        canvas.frame(x, y, side, edge);
        if chosen {
            canvas.frame(x + 1, y + 1, side - 2, edge);
        }
        let stack = bag.slots[number];
        if !stack.is_empty() {
            let size = side / 20 * SIZE;
            let at = (x + (side - size) / 2, y + (side - size) / 2);
            self.draw_item(canvas, stack, at, size);
            self.draw_rental_clock(canvas, stack.item, (x, y, side));
        }
        if self.device == Device::Keys {
            let digit = ((number + 1) % 10).to_string();
            canvas.outlined(x + 3, y + 3, &digit, blend(PLATE, LINE, 170));
        }
    }

    pub(super) fn draw_icon(&self, canvas: &mut Canvas, item: Item, at: (i32, i32), size: i32) {
        self.draw_thing(canvas, item, at, size, None);
    }

    /// Значок вещи, а с цветом — только её силуэт.
    pub(super) fn draw_thing(
        &self,
        canvas: &mut Canvas,
        item: Item,
        (x, y): (i32, i32),
        size: i32,
        shade: Option<u32>,
    ) {
        let to = Rect::new(x as f32, y as f32, size as f32, size as f32);
        let whole = Rect::new(0., 0., SIZE as f32, SIZE as f32);
        let icon = self.gallery.album.icon(item);
        match shade {
            Some(color) => canvas.silhouette(icon, to, whole, color),
            None => canvas.picture(icon, to, whole, [255; 4], (0, 0)),
        }
    }

    /// Значок вещи и сколько её.
    pub(super) fn draw_item(
        &self,
        canvas: &mut Canvas,
        stack: Stack,
        (x, y): (i32, i32),
        size: i32,
    ) {
        self.draw_icon(canvas, stack.item, (x, y), size);
        if stack.count > 1 {
            let count = stack.count.to_string();
            let right = x + size + 4 - text::width(&count, 1);
            canvas.outlined(right, y + size - 5, &count, LINE);
        }
    }
}

impl Canvas<'_> {
    pub(super) fn frame(&mut self, x: i32, y: i32, side: i32, color: u32) {
        self.border(x, y, side, side, color);
    }

    /// Рамка в точку толщиной.
    pub(super) fn border(&mut self, x: i32, y: i32, w: i32, h: i32, color: u32) {
        self.rect(x, y, w, 1, color);
        self.rect(x, y + h - 1, w, 1, color);
        self.rect(x, y, 1, h, color);
        self.rect(x + w - 1, y, 1, h, color);
    }

    /// Мелкая надпись с тёмной каймой: читается на любом фоне.
    pub(super) fn outlined(&mut self, x: i32, y: i32, text: &str, color: u32) {
        for (dx, dy) in [(-1, 0), (1, 0), (0, -1), (0, 1)] {
            self.label(x + dx, y + dy, 1, text, PLATE);
        }
        self.label(x, y, 1, text, color);
    }
}

#[test]
fn a_cone_in_the_paw_turns_shaking_the_fir_into_feeding_the_squirrel() {
    use super::tests::{live, terrace};
    use mur_glitch_core::{terrain::Biome, worldgen::PlantKind};

    let mut scene = terrace();
    scene.world.land.biome = Biome::Forest;
    let tree = &mut scene.world.plants[1];
    tree.kind = PlantKind::Spruce;
    tree.root = scene.world.hero.position.offset(24., 11.);
    tree.fruit = 3;
    tree.anchor = false;
    let slot = scene.world.bag.selected;
    scene.world.bag.slots[slot] = Stack::EMPTY;
    let plate = |scene: &Scene| scene.plate().unwrap().1.join(" ");
    let shake = "E - потрясти ель · белка ждёт шишку";
    assert_eq!(plate(&scene), format!("{shake} · ЛКМ - срубить"));
    scene.world.plants[1].anchor = true;
    assert_eq!(plate(&scene), shake);
    scene.world.plants[1].fruit = 0;
    assert_eq!(plate(&scene), "Ель: плоды ещё зреют");

    scene.world.bag.slots[slot] = Stack::new(Item::SEED_SPRUCE, 2);
    assert_eq!(scene.keys.assign(b'E', b'R'), None);
    assert_eq!(plate(&scene), "R - угостить белку шишкой");
    scene.play_with(Device::Gamepad);
    assert_eq!(plate(&scene), "X - угостить белку шишкой");
    scene.fit(scene.shape, Device::Touch);
    for message in ["Белка взяла шишку", "Белка ещё грызёт"] {
        let ([x, y, w, h], lines) = scene.plate().unwrap();
        assert_eq!(lines.join(" "), "E - угостить белку шишкой");
        scene.put_finger(0, (x + w / 2, y + h / 2));
        scene.lift_finger(0);
        live(&mut scene, 0.1);
        assert!(scene
            .lines
            .lines
            .iter()
            .any(|line| line.text.starts_with(message)));
        assert_eq!(
            scene.world.bag.selected_stack(),
            Stack::new(Item::SEED_SPRUCE, 1)
        );
    }

    scene.world.plants[1].fruit = 3;
    scene.world.land.biome = Biome::Snow;
    assert_eq!(plate(&scene), "E - потрясти: Ёлочка");
    scene.world.land.biome = Biome::Forest;
    scene.world.bag.slots[slot] = Stack::EMPTY;
    assert_eq!(plate(&scene), "E - потрясти ель");
}

#[test]
fn keyboard_and_touch_show_what_to_pick_and_what_was_collected() {
    use super::{
        tests::{live, terrace},
        Press,
    };
    use crate::Action;
    use mur_glitch_core::worldgen::PlantKind;

    let mut scene = terrace();
    // Подсказки о первых находках не должны загородить ответ на сбор.
    scene.world.bag.seen.insert(Item::APPLE);
    scene.world.bag.seen.insert(Item::WHEAT);
    let plant = &mut scene.world.plants[0];
    plant.root = scene.world.hero.position.offset(24., 11.);
    plant.kind = PlantKind::Apple;
    plant.fruit = 2;
    plant.anchor = false;
    let plate = |scene: &Scene| scene.plate().unwrap().1.join(" ");
    scene.play_with(Device::Gamepad);
    assert_eq!(plate(&scene), "X - потрясти: Яблоня · RT - срубить");
    scene.play_with(Device::Keys);
    assert_eq!(plate(&scene), "E - потрясти: Яблоня · ЛКМ - срубить");
    scene.step(|action| action == Action::Use, Press::default());
    assert!(scene.visible_notes().any(|text| text == "Собрано: Яблоко"));
    assert_eq!(plate(&scene), "Яблоня: плоды ещё зреют · ЛКМ - срубить");
    live(&mut scene, 0.1);

    scene.world.plants[0].kind = PlantKind::Wheat;
    scene.world.plants[0].fruit = 3;
    scene.fit(scene.shape, Device::Touch);
    let ([x, y, w, h], lines) = scene.plate().unwrap();
    assert_eq!(lines.join(" "), "E - срезать колоски");
    scene.put_finger(0, (x + w / 2, y + h / 2));
    scene.lift_finger(0);
    live(&mut scene, 0.1);
    let collected = "Собрано: колосок × 3. Из трёх колосков выйдет мука";
    assert!(scene.visible_notes().any(|text| text == collected));
    assert_eq!(plate(&scene), "Колоски: колоски ещё зреют");
}
