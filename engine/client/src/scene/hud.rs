//! Поверх мира: быстрый ряд, здоровье, воздух, прицел, плашка постройки или растения и строка,
//! которая отвечает игроку.
//! Цвета — из scripts/ui/hud.gd.
use super::{words, Scene, FRAME};
use crate::{
    render::{blend, Canvas},
    text, PHONE,
};
use mur_glitch_core::{
    art::SIZE,
    body::cell_of,
    canvas::Rect,
    catalog::{
        balance::{FATIGUE_EXHAUSTED, FATIGUE_TIRED},
        Item, Machine, Place, Throw,
    },
    drops,
    hero::MAX_AIR,
    inventory::Stack,
    night::Shadow,
    paws,
    world::{Building, Deed, Omen, Pace, Phantom, Target},
};

pub(super) const PLATE: u32 = 0x221a20;
pub(super) const PLATE_HI: u32 = 0x3a2e34;
pub(super) const LINE: u32 = 0xefe8d8;
const CHOSEN: u32 = 0xfff1a8;
pub(super) const HEALTH: u32 = 0xe8743b;
const AIR: u32 = 0x5fc8f0;
const HAZARD: u32 = 0xe3b341;
pub(super) const DANGER: u32 = 0xf0306a;
/// Высота строки ответа вместе с полями.
const LINE_TALL: i32 = 13;
/// Плашка чуть прозрачна.
pub(super) const VEIL: [u8; 4] = [0x22, 0x1a, 0x20, 0xd1];
/// Заряд импульса.
const CHARGE: [u8; 4] = [0x7f, 0xe6, 0xd2, 0x8c];
/// Полоска дня под часами.
const STRIP: i32 = 72;
/// Ближе стольких точек тень, которая гонится за котиком, уже опасна.
pub(super) const HUNTED: f64 = 160.;

/// Точка на часах вверху.
pub(crate) fn on_clock((x, y): (i32, i32)) -> bool {
    (4..23).contains(&y) && (x - FRAME.0 / 2).abs() <= STRIP / 2 + 5
}

impl Scene {
    /// Ячейка быстрого ряда: левый верхний угол и сторона. Шесть ячеек телефона — под палец.
    fn slot(&self, number: usize) -> (i32, i32, i32) {
        let count = self.world.bag.hotbar() as i32;
        let side = if count > 6 { 27 } else { 42 };
        let left = (FRAME.0 - count * side) / 2;
        (left + number as i32 * side, FRAME.1 - side - 4, side)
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
        shown.then(|| words::WARNING.to_owned())
    }

    /// Что говорит плашка: о тени рядом, о жителе, о постройке, на которую показывают, о растении
    /// рядом, о том, как лезть дальше, или о том, что котику пора спать. `true` — на телефоне это
    /// ещё и кнопка.
    pub(super) fn plate_words(&self) -> Option<(Vec<String>, bool)> {
        if !self.is_up() {
            return None;
        }
        let hint = |words: &str| Some((vec![words.to_owned()], false));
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
        if self.world.carried_grave().is_some() {
            return hint(words::CARRIED);
        }
        if let Some(words) = self.ride_words(true) {
            return hint(words);
        }
        // Своя постройка и дверь под E важнее ниндзя, а растение подождёт.
        let idle = self.target().is_none_or(|target| target.deed == Deed::Pick);
        let spelled = self.parry_words().filter(|_| idle);
        if let (Some(words), None) = (spelled, self.pointed()) {
            return hint(words);
        }
        let lines = match (self.talk_words(), self.pointed()) {
            (Some(words), _) => Some(vec![words]),
            (None, Some(building)) => self.building_words(building),
            (None, None) => {
                let words = self.plant_words().or_else(|| self.grave_words());
                words.map(|words| vec![words])
            }
        };
        match lines {
            Some(lines) => Some((lines, true)),
            None => {
                // На санках «вниз» — тормоз, и как спрыгнуть с крыши, говорить незачем.
                let rides = self.world.hero.gear.is_some();
                let climb = self.climb_words().filter(|_| !rides);
                let tired = (fatigue >= FATIGUE_TIRED).then_some(words::TIRED);
                let words = climb.or_else(|| self.throw_words()).or(tired);
                words.or_else(|| self.ride_words(false)).and_then(hint)
            }
        }
    }

    /// Плашка над быстрым рядом: место в кадре и строки.
    fn plate(&self) -> Option<([i32; 4], Vec<String>)> {
        let (lines, _) = self.plate_words()?;
        let row = if PHONE { 26 } else { 13 };
        let (_, top, _) = self.slot(0);
        let wide = lines.iter().map(|line| text::width(line, 1)).max()? + row;
        let tall = row * lines.len() as i32;
        // Рисунок и нажатие сдвигаются вместе, когда лента занимает несколько строк.
        let shift = LINE_TALL * self.lines.lines.len().saturating_sub(1) as i32;
        Some((
            [(FRAME.0 - wide) / 2, top - 17 - tall - shift, wide, tall],
            lines,
        ))
    }

    /// Название постройки и клавиши. Хозяйству есть что рассказать, у него для клавиш своя строка.
    fn building_words(&self, building: &Building) -> Option<Vec<String>> {
        let name = self.world.catalog.item_name(building.kind.item()?);
        let take = !building.permanent;
        if PHONE {
            let core = building.kind == Machine::RainbowCore;
            let status = words::status(&self.world, building.cell).filter(|_| core);
            let take = take.then(|| format!("Забрать: {name}"));
            let lines: Vec<_> = status.into_iter().chain(take).collect();
            return (!lines.is_empty()).then_some(lines);
        }
        let target = self.target().filter(|target| target.cell == building.cell);
        let deed = target.and_then(|target| words::deed(&self.world, target));
        let deed = deed.map(|deed| format!("E - {deed}"));
        let turn = words::turn(&self.world, building.cell).map(str::to_owned);
        let take = take.then(|| "X - забрать".to_owned());
        let keys: Vec<_> = [deed, turn, take].into_iter().flatten().collect();
        let keys = (!keys.is_empty()).then(|| keys.join(", "));
        match words::status(&self.world, building.cell) {
            Some(status) => Some([status].into_iter().chain(keys).collect()),
            None => Some(vec![format!("{name}. {}", keys?)]),
        }
    }

    fn plant_words(&self) -> Option<String> {
        let number = self.pickable()?;
        let (name, deed) = words::plant(&self.world, number);
        match (self.world.plants[number].fruit, PHONE) {
            (0, true) => None,
            (0, false) => Some(format!("{name}. Ещё зреет")),
            (_, true) => Some(format!("{name}: {deed}")),
            (_, false) => Some(format!("{name}. E - {deed}")),
        }
    }

    fn grave_words(&self) -> Option<String> {
        let target = self.target().filter(|target| target.deed == Deed::Grave)?;
        let grave = self.world.grave_near(self.world.hero.position)?;
        let nick = &self.world.graves[grave].nick;
        if PHONE {
            return Some(format!("Забрать: могилка {nick}"));
        }
        let deed = words::deed(&self.world, target)?;
        Some(if words::has_flower(&self.world) {
            format!("Могилка {nick}. E - {deed}")
        } else {
            format!("Могилка {nick}. E - {deed}, X - перенести")
        })
    }

    /// Палец на плашке постройки, жителя, растения или могилки. Остальные подсказки — не кнопки.
    pub(super) fn on_plate(&self, (u, v): (i32, i32)) -> bool {
        let button = self.plate_words().is_some_and(|(_, button)| button);
        let plate = self.plate().filter(|_| button);
        plate.is_some_and(|([x, y, wide, tall], _)| {
            (x..x + wide).contains(&u) && (y..y + tall).contains(&v)
        })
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
        if world
            .omens
            .iter()
            .any(|e| matches!(e, Omen::Dispelled { credit: true, .. }))
        {
            add("Тень рассеяна! Хорошая работа".into());
        }
        if let Some(tended) = world.tended {
            add(words::tended(world, tended));
        }
        if let Some(taken) = world.taken {
            add(words::taken(world, taken));
        }
        if let Some(reply) = world.reply {
            add(words::reply(world, reply, self.asked));
        }
        if let Some(why) = world.denied {
            add(words::denial(why).into());
        }
        if world
            .drops
            .events
            .iter()
            .any(|e| matches!(e, drops::Event::Full(_)))
        {
            add("Рюкзак полон".into());
        }
        for words in world.events.iter().filter_map(|&e| words::event(world, e)) {
            add(words);
        }
        for event in &world.paws.events {
            let words = match *event {
                paws::Event::Refused { why, .. } => Some(words::refusal(why)),
                paws::Event::Foreign { item, .. } if item == Item::LIGHT_BUD => {
                    Some("Посажено! Направь на росток луч")
                }
                paws::Event::Foreign { item, .. } => {
                    let place = world.catalog.item(item).place;
                    let works = matches!(
                        place,
                        Place::Machine(_) | Place::Gondola | Place::Throw(Throw::Star)
                    );
                    (!works).then_some("Это пока не работает")
                }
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
            let all = Rect::new(0., 0., FRAME.0 as f32, FRAME.1 as f32);
            let [_, r, g, b] = DANGER.to_be_bytes();
            canvas.fill(all, [r, g, b, (self.flash * 64.) as u8], (0, 0));
        }
        self.draw_dream(canvas);
        // В гондоле лапы заняты.
        if self.is_up() && self.world.hero.ride.is_none() {
            self.draw_aim(canvas);
            self.draw_target(canvas);
            self.draw_liana_key(canvas);
        }
        self.draw_life(canvas);
        self.draw_day(canvas);
        self.draw_countdown(canvas);
        super::minimap::draw(canvas, &self.world, &self.minimap, PHONE);
        for number in 0..self.world.bag.hotbar() {
            self.draw_slot(canvas, number);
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
        let (_, top, _) = self.slot(0);
        for (up, line) in (1..).zip(&self.lines.lines) {
            let width = text::width(&line.text, 1);
            let (x, y) = ((FRAME.0 - width) / 2, top - 1 - LINE_TALL * up);
            let plate = Rect::new((x - 4) as f32, (y - 3) as f32, (width + 7) as f32, 13.);
            let step = self.notes.notes()[line.source].fade();
            let alpha = step * (255 / mur_glitch_core::notes::FADE_STEPS);
            let mut background = VEIL;
            background[3] = (u16::from(VEIL[3]) * u16::from(alpha) / 255) as u8;
            canvas.fill(plate, background, (0, 0));
            canvas.fading_label(x, y, &line.text, LINE, alpha);
        }
    }

    /// Рамка у первой преграды на пути лапы. Крест остаётся на нажатой клетке,
    /// даже если лапа до неё не достаёт и рамки нет.
    pub(super) fn draw_aim(&self, canvas: &mut Canvas) {
        if self.has_window() {
            return;
        }
        let paws = &self.world.paws;
        let plant = self.world.chop_target(self.under(self.pointer));
        if let Some(plant) = plant {
            let (x, y) = cell_of(self.world.plants[plant].root);
            if PHONE {
                self.mark(canvas, (x, y - 1), HAZARD, paws.progress);
                return;
            }
            // На ПК у ствола остаётся ход рубки, рамкой отмечена цель луча.
            self.progress(canvas, (x, y - 1), paws.progress, 2);
        }
        if let Some(cell) = paws.aim {
            let done = if plant.is_none() && paws.target == paws.aim {
                paws.progress
            } else {
                0.
            };
            if PHONE {
                self.mark(canvas, cell, HAZARD, done);
                return;
            }
            // _draw_cross_layer: отступ в одну точку, толщина в две.
            let (x, y) = self.progress(canvas, cell, done, 3);
            canvas.frame(x + 1, y + 1, SIZE - 2, HAZARD);
            canvas.frame(x + 2, y + 2, SIZE - 4, HAZARD);
        }
        if !PHONE {
            self.draw_cross(canvas);
        }
    }

    /// Буква E над тем, что она откроет или переключит. У клавиши, которую держат, чтобы
    /// разобрать постройку, — ещё и сколько осталось.
    fn draw_target(&self, canvas: &mut Canvas) {
        let progress = self.world.key.progress();
        let target = self.target().filter(|_| !PHONE);
        let shown = target.filter(|target| match target.deed {
            Deed::Dismantle => progress > 0.,
            // О гондоле говорит плашка.
            deed => deed != Deed::Ride,
        });
        let Some(Target { cell, deed }) = shown else {
            return;
        };
        if let Some(npc) = self.companion() {
            // Над головой у жителя имя и метка, буква встаёт под лапками.
            let (left, top) = self.corner();
            let x = self.world.villagers[npc].body.at.x() - f64::from(SIZE / 2);
            let place = (x.round() as i32 - left, (cell.y + 1) * SIZE - top);
            self.draw_key(canvas, place, "E");
            return;
        }
        // Клетка растения — земля под ним, а буква встаёт у ствола.
        let y = cell.y - i32::from(deed == Deed::Pick);
        let (x, y) = self.mark(canvas, (cell.x, y), LINE, progress);
        self.draw_key(canvas, (x, y - 15), "E");
    }

    /// Клавиша посередине клетки кадра.
    pub(super) fn draw_key(&self, canvas: &mut Canvas, (x, y): (i32, i32), key: &str) {
        canvas.rect(x + 3, y + 3, 11, 11, PLATE);
        canvas.frame(x + 3, y + 3, 11, LINE);
        canvas.label(x + 6, y + 5, 1, key, CHOSEN);
    }

    fn mark(&self, canvas: &mut Canvas, cell: paws::Cell, color: u32, done: f64) -> (i32, i32) {
        let (x, y) = self.progress(canvas, cell, done, 2);
        canvas.frame(x, y, SIZE, color);
        (x, y)
    }

    /// Доля сделанного в клетке мира. Возвращает, где клетка в кадре.
    fn progress(&self, canvas: &mut Canvas, cell: paws::Cell, done: f64, inset: i32) -> (i32, i32) {
        let (left, top) = self.corner();
        let (x, y) = (cell.0 * SIZE - left, cell.1 * SIZE - top);
        if done > 0. {
            let width = SIZE - 2 * inset;
            let done = (f64::from(width) * done.min(1.)).round() as i32;
            canvas.rect(x + inset, y + SIZE - inset - 3, width, 3, PLATE);
            canvas.rect(x + inset, y + SIZE - inset - 3, done, 3, CHOSEN);
        }
        (x, y)
    }

    fn draw_life(&self, canvas: &mut Canvas) {
        let (hero, traits) = (&self.world.hero, &self.world.traits);
        let (wide, tall) = (92, 11);
        let part = |now: f64, most: f64| ((now / most).clamp(0., 1.) * f64::from(wide)) as i32;
        canvas.fill(Rect::new(6., 6., 96., 15.), VEIL, (0, 0));
        canvas.rect(8, 8, wide, tall, PLATE_HI);
        canvas.rect(8, 8, part(hero.hp, traits.max_hp), tall, HEALTH);
        let life = format!("{:.0} из {:.0}", hero.hp.max(0.).ceil(), traits.max_hp);
        let x = 8 + (wide - text::width(&life, 1)) / 2;
        canvas.outlined(x, 10, &life, LINE);
        // Заряд импульса, как полоска под здоровьем в игре.
        canvas.fill(Rect::new(6., 22., 96., 13.), VEIL, (0, 0));
        let charged = part(self.world.charge(), 1.) as f32;
        canvas.fill(Rect::new(8., 24., charged, 9.), CHARGE, (0, 0));
        let pulse = if PHONE {
            "Импульс"
        } else {
            "Q - импульс"
        };
        canvas.outlined(8 + (wide - text::width(pulse, 1)) / 2, 25, pulse, LINE);
        let mut low = 36;
        if self.world.tires {
            canvas.fill(Rect::new(6., low as f32, 96., 13.), VEIL, (0, 0));
            self.draw_fatigue(canvas, (8, low + 2), wide);
            low += 14;
        }
        let air = MAX_AIR * traits.air;
        if hero.air < air - 0.01 {
            canvas.fill(Rect::new(6., low as f32, 96., 8.), VEIL, (0, 0));
            canvas.rect(8, low + 2, part(hero.air, air), 4, AIR);
        }
    }

    /// Который день и час, в сумерках — сколько до ночи, а ночью — уголки опасности по краям.
    fn draw_day(&self, canvas: &mut Canvas) {
        let clock = &self.world.clock;
        // В мастерской ночь — просто темнота.
        let game = clock.pace == Pace::Game;
        let (night, dusk) = (clock.is_night() && game, clock.is_dusk() && game);
        let day = format!("День {}", clock.day);
        let words = match words::hour(clock) {
            "" => day,
            hour => format!("{day} - {hour}"),
        };
        let middle = FRAME.0 / 2;
        let wide = text::width(&words, 1);
        let plate = Rect::new((middle - wide.max(STRIP) / 2 - 5) as f32, 4., 0., 19.);
        let w = (wide.max(STRIP) + 10) as f32;
        canvas.fill(Rect { w, ..plate }, VEIL, (0, 0));
        let ink = if night { blend(DANGER, LINE, 90) } else { LINE };
        canvas.label(middle - wide / 2, 7, 1, &words, ink);
        let left = middle - STRIP / 2;
        let mark = left + (clock.time * f64::from(STRIP)) as i32;
        let sun = blend(PLATE_HI, HAZARD, 90 + (clock.daylight() * 166.) as i32);
        canvas.rect(left, 18, STRIP, 2, PLATE_HI);
        canvas.rect(mark - 2, 16, 5, 6, PLATE);
        canvas.rect(mark - 1, 17, 3, 4, if night { DANGER } else { sun });
        if dusk {
            let left = clock.until_night().ceil() as i32;
            let words = if PHONE {
                format!("Ночь {left} с")
            } else {
                format!("Ночь через {left} с")
            };
            let wide = text::width(&words, 1);
            let (x, y) = (middle - wide / 2, 29);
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
            for (x, y) in [
                (2, 2),
                (FRAME.0 - 4, 2),
                (2, FRAME.1 - 4),
                (FRAME.0 - 4, FRAME.1 - 4),
            ] {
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
        let edge = if chosen {
            CHOSEN
        } else {
            blend(PLATE, LINE, 56)
        };
        canvas.frame(x, y, side, edge);
        if chosen {
            canvas.frame(x + 1, y + 1, side - 2, edge);
        }
        let stack = bag.slots[number];
        if side < 40 {
            let digit = ((number + 1) % 10).to_string();
            canvas.label(x + 3, y + 3, 1, &digit, blend(PLATE, edge, 150));
        }
        if !stack.is_empty() {
            let size = side / 20 * SIZE;
            let at = (x + (side - size) / 2, y + (side - size) / 2);
            self.draw_item(canvas, stack, at, size);
        }
    }

    pub(super) fn draw_icon(&self, canvas: &mut Canvas, item: Item, (x, y): (i32, i32), size: i32) {
        let to = Rect::new(x as f32, y as f32, size as f32, size as f32);
        let whole = Rect::new(0., 0., SIZE as f32, SIZE as f32);
        let icon = self.gallery.album.icon(item);
        canvas.picture(icon, to, whole, [255; 4], (0, 0));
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
    fn frame(&mut self, x: i32, y: i32, side: i32, color: u32) {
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
