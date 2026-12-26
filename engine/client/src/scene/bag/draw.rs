//! Как выглядит окно рюкзака. Цвета и слова — scripts/ui/inventory_panel.gd.
use super::{Area, Finger, Scene, Spot, FLASH, FRAME, PLAN};
use crate::{
    render::{blend, Canvas},
    text::{self, wrap},
    PHONE,
};
use mur_glitch_core::{
    art::SIZE,
    canvas::Rect,
    catalog::{balance::BLUEPRINT_ORDER, Item, Machine, Section},
    craft::Line,
    inventory::Moved,
    world::{Notice, Side, Slot},
};

const TITLE: u32 = 0xd9edff;
pub(super) const HEAD: u32 = 0xb3e6ff;
const TEXT: u32 = 0xebf2ff;
const DIM: u32 = 0x9eabc2;
const STORY: u32 = 0xf7ebc2;
const GOOD: u32 = 0x73f28c;
const BAD: u32 = 0xff8073;
const LACK: u32 = 0xff9966;
const WARN: u32 = 0xffb859;
const CHEST: u32 = 0xffcc66;
const HELD: u32 = 0xffe680;
const PAPER: u32 = 0x0f121a;
const CELL: u32 = 0x212630;
const EDGE: u32 = 0x5a86b5;
/// Мир за окном гаснет.
const DUSK: [u8; 4] = [0x05, 0x08, 0x0d, 0x99];

/// Под палец буквы и значки вдвое крупнее.
pub(in crate::scene) const BIG: i32 = if PHONE { 2 } else { 1 };
const ICON: i32 = SIZE * BIG;
/// Высота букв.
pub(in crate::scene) const TALL: i32 = 7 * BIG;

impl Scene {
    pub(in crate::scene) fn draw_window(&self, canvas: &mut Canvas) {
        if self.board.is_some() {
            return self.draw_board(canvas);
        }
        let whole = Rect::new(0., 0., FRAME.0 as f32, FRAME.1 as f32);
        canvas.fill(whole, DUSK, (0, 0));
        let Area(x, y, wide, tall) = PLAN.frame;
        canvas.rect(x, y, wide, tall, PAPER);
        canvas.border(x, y, wide, tall, EDGE);
        canvas.label(x + 8, y + 10, BIG, "Рюкзак и крафт", TITLE);
        self.draw_captions(canvas);
        for (spot, area) in self.spots() {
            let hot = !PHONE && area.holds(self.pointer);
            match spot {
                Spot::Cell(slot) => self.draw_cell(canvas, slot, area, hot),
                Spot::Line(row) => {
                    if let Some(line) = self.line(row) {
                        self.draw_line(canvas, line, area, hot);
                    }
                }
                Spot::Section(section) => self.draw_section(canvas, section, area, hot),
                _ => self.draw_button(canvas, spot, area, hot),
            }
        }
        self.draw_foot(canvas);
        self.draw_hand(canvas);
        if self.world.hand.is_empty() {
            let spot = self.window.shown;
            let spot = spot.or_else(|| self.spot(self.pointer).filter(|_| !PHONE));
            if let Some(spot) = spot {
                self.draw_tip(canvas, &self.tip(spot));
            }
        }
    }

    /// Подписи над сетками и списком.
    fn draw_captions(&self, canvas: &mut Canvas) {
        let (world, window) = (&self.world, &self.window);
        let over = |canvas: &mut Canvas, Area(x, y, ..): Area, words: &str, color| {
            canvas.label(x, y - TALL - 2, BIG, words, color);
        };
        let row = if PHONE {
            "Быстрый ряд"
        } else {
            "Верхний ряд - быстрый, клавиши 1-0"
        };
        over(canvas, PLAN.bag(world.bag.hotbar(), 0), row, DIM);
        let opened = world.opened().map(|i| &world.buildings[i]);
        if let Some(building) = opened {
            let mut words = match building.kind {
                Machine::OrderBox => "Ящик заказа".to_owned(),
                Machine::RequestBox => "Ящик червя".to_owned(),
                _ => {
                    let mut ruins = world.land.ruins.iter();
                    let ruin = ruins.position(|ruin| ruin.chest == building.cell);
                    let name = ruin.map(|i| &world.land.lore.ruins[i]);
                    name.map_or("Сундук".into(), |name| format!("Тайник «{name}»"))
                }
            };
            if building.chest.as_ref().is_some_and(|chest| chest.locked) {
                words += " с замочком";
            }
            over(canvas, PLAN.chest(0), &words, CHEST);
        } else if !PHONE {
            let Area(x, y, ..) = PLAN.chest(0);
            over(
                canvas,
                PLAN.chest(0),
                "Сундук не открыт",
                blend(PAPER, CHEST, 180),
            );
            let hint = "Подойди к сундуку или тайнику руины и нажми E - его ячейки появятся \
                        здесь. Shift+ЛКМ перекладывает стопку между сундуком и рюкзаком.";
            canvas.rows(x, y + 6, &wrap(hint, 36), DIM);
        }
        let Area(x, y, ..) = PLAN.line;
        if PHONE && opened.is_some() {
            let words = "Чтобы мастерить, закрой сундук и открой рюкзак.";
            canvas.rows(x, 214, &wrap(words, 32), DIM);
            return;
        }
        let listed = window.listed(world).len();
        let head = if world.is_workshop() {
            "Мастерская"
        } else {
            "Рецепты"
        };
        let sections = window.book.sections(&world.catalog);
        let hot = sections.iter().enumerate();
        let hot = hot.filter(|&(i, _)| !PHONE && PLAN.section(i).holds(self.pointer));
        let named = hot.map(|(_, &(section, count))| (section, count)).next();
        let (section, count) = named.unwrap_or((window.section, listed));
        let name = section.map_or("всё", |section| section.def().name);
        if PHONE {
            // Наверху места нет: раздел назовёт строка под списком.
            canvas.label(
                x,
                y + 6 * PLAN.step + 2,
                1,
                &format!("{head}: {name}, {count}"),
                HEAD,
            );
        } else {
            canvas.label(x, 24, 1, &format!("{head}: {name}, {count}"), HEAD);
            let way = "Наведи - что нужно. Клик - сделать.";
            canvas.label(x, 34, 1, way, DIM);
        }
        if listed == 0 {
            let words = "Пока пусто. Накопай камень и глину - тут появится рецепт горелки. Каждая \
                         новая находка открывает новый рецепт.";
            let columns = PLAN.line.2 / text::width("О", BIG);
            canvas.rows(x, y + 4, &wrap(words, columns as usize), DIM);
        }
        if !world.is_workshop() {
            let known = world.known();
            let have = BLUEPRINT_ORDER
                .iter()
                .filter(|&&item| known.has_blueprint(item));
            let plans = format!("Чертежи: {} из {}", have.count(), BLUEPRINT_ORDER.len());
            let right = x + PLAN.line.2 - text::width(&plans, 1);
            let under = y + PLAN.lines as i32 * PLAN.step + 2;
            canvas.label(right, under, 1, &plans, HEAD);
        }
        if listed > PLAN.lines {
            // Полоска прокрутки справа от строк.
            let tall = PLAN.lines as i32 * PLAN.step - 2;
            let part = |n: usize| tall * n as i32 / listed as i32;
            let first = window.first.min(listed - PLAN.lines);
            let left = x + PLAN.line.2 + 2;
            canvas.rect(left, y, 2, tall, CELL);
            canvas.rect(left, y + part(first), 2, part(PLAN.lines).max(4), DIM);
        }
    }

    fn draw_cell(&self, canvas: &mut Canvas, slot: Slot, area: Area, hot: bool) {
        let world = &self.world;
        let Area(x, y, wide, tall) = area;
        let edge = blend(CELL, 0xffffff, if hot { 130 } else { 46 });
        canvas.rect(x, y, wide, tall, CELL);
        canvas.border(x, y, wide, tall, edge);
        let stack = match slot {
            Slot::Bag(i) => world.bag.slots[i],
            Slot::Chest(i) => {
                let opened = world.opened().map(|i| &world.buildings[i]);
                let chest = opened.and_then(|building| building.chest.as_ref());
                chest.map_or_else(Default::default, |chest| chest.slots[i])
            }
        };
        if let Slot::Bag(i) = slot {
            if i < world.bag.hotbar() {
                canvas.rect(x, y, wide, 1, HEAD);
                if !PHONE && stack.is_empty() {
                    let digit = ((i + 1) % 10).to_string();
                    canvas.label(x + 2, y + 3, 1, &digit, blend(CELL, HEAD, 120));
                }
            }
            if !world.bag.is_open(i) {
                // Замочек: сюда не кладут.
                canvas.fill(area.rect(), [5, 5, 10, 150], (0, 0));
                let (u, v) = (x + wide / 2, y + tall / 2);
                canvas.border(u - 2, v - 4, 5, 5, DIM);
                canvas.rect(u - 3, v - 1, 7, 5, DIM);
            }
        }
        if !stack.is_empty() {
            let at = (x + (wide - ICON) / 2, y + (tall - ICON) / 2);
            self.draw_icon(canvas, stack.item, at, ICON);
            canvas.count(stack.count, area);
            if stack.dna != 0 {
                // Семечко помнит своё дерево.
                canvas.rect(x + wide - 4, y + 2, 2, 2, GOOD);
            }
        }
    }

    fn draw_line(&self, canvas: &mut Canvas, line: Line, area: Area, hot: bool) {
        let catalog = &self.world.catalog;
        let Area(x, y, wide, tall) = area;
        let (item, count) = line.output(catalog);
        let needs = self.needs(line);
        let ready = needs.iter().all(|&(_, need, have)| have >= need);
        let paper = blend(0x171c24, 0xffffff, if hot { 14 } else { 0 });
        let edge = blend(
            paper,
            if ready { GOOD } else { 0xffffff },
            if ready { 150 } else { 40 },
        );
        canvas.rect(x, y, wide, tall, paper);
        canvas.border(x, y, wide, tall, edge);
        let flash = self.window.flash.filter(|&(pressed, ..)| pressed == line);
        if let Some((_, done, left)) = flash {
            let ink = if done { GOOD } else { BAD };
            let [_, r, g, b] = ink.to_be_bytes();
            let share = (90. * left / FLASH) as u8;
            canvas.fill(area.rect(), [r, g, b, share], (0, 0));
        }
        let middle = y + (tall - ICON) / 2;
        self.draw_icon(canvas, item, (x + 3, middle), ICON);
        // Чего нужно — справа: значок и сколько есть из скольких.
        let mut right = x + wide - 3;
        for &(input, need, have) in needs.iter().rev() {
            let enough = have >= need;
            let words = if enough {
                need.to_string()
            } else {
                format!("{have}/{need}")
            };
            let color = if enough { GOOD } else { BAD };
            let room = text::width(&words, 1);
            if PHONE {
                // Значок крупный, числа ложатся прямо на него.
                right -= ICON;
                self.draw_icon(canvas, input, (right, middle), ICON);
                canvas.outlined(right + ICON - room, y + tall - 9, &words, color);
            } else {
                right -= room;
                canvas.label(right, y + tall / 2 - 3, 1, &words, color);
                right -= ICON + 1;
                self.draw_icon(canvas, input, (right, middle), ICON);
            }
            right -= 4;
        }
        let name = catalog.item_name(item);
        let name = if count > 1 {
            format!("{name} ×{count}")
        } else {
            name.to_owned()
        };
        let left = x + ICON + 6;
        let color = if ready { TEXT } else { DIM };
        canvas.label(left, y + (tall - TALL) / 2, BIG, &name, color);
    }

    /// Что нужно на строку списка, сколько и сколько есть.
    fn needs(&self, line: Line) -> Vec<(Item, u32, u32)> {
        let Line::Recipe(number) = line else {
            return Vec::new();
        };
        let bag = &self.world.bag;
        let inputs = self.world.catalog.recipes()[number].inputs().iter();
        let needs = inputs.map(|&(item, need)| (item, need.into(), bag.count_of(item)));
        needs.collect()
    }

    fn draw_section(&self, canvas: &mut Canvas, section: Option<Section>, area: Area, hot: bool) {
        let Area(x, y, wide, tall) = area;
        let on = self.window.section == section;
        let paper = if on { 0x293d57 } else { 0x1a1f29 };
        canvas.rect(
            x,
            y,
            wide,
            tall,
            blend(paper, 0xffffff, if hot { 15 } else { 0 }),
        );
        let edge = if on {
            0x66ccff
        } else {
            blend(paper, 0xffffff, 51)
        };
        canvas.border(x, y, wide, tall, edge);
        match section {
            Some(section) => {
                let at = (x + (wide - ICON) / 2, y + (tall - ICON) / 2);
                self.draw_icon(canvas, section.def().icon, at, ICON);
            }
            None => canvas.centred(area, "всё", if on { TEXT } else { DIM }),
        }
    }

    fn draw_button(&self, canvas: &mut Canvas, spot: Spot, area: Area, hot: bool) {
        let world = &self.world;
        let opened = world.opened().map(|i| &world.buildings[i]);
        let chest = opened.and_then(|building| building.chest.as_ref());
        let past = &world.bag.slots[world.bag.hotbar()..];
        let packed = past
            .iter()
            .any(|stack| !stack.is_empty() && !stack.item.is_rented());
        let stored = chest.is_some_and(|chest| chest.slots.iter().any(|s| !s.is_empty()));
        let locked = chest.is_some_and(|chest| chest.locked);
        let finger = self.window.finger;
        let (words, live) = match spot {
            Spot::Take => ("Забрать всё", stored),
            Spot::Put => ("Сложить всё", packed),
            Spot::Sort if PHONE => ("Разложить", packed),
            Spot::Sort => ("Разложить по сундукам", packed),
            Spot::Lock if locked => ("Снять замочек", true),
            Spot::Lock => ("Замочек", true),
            Spot::Send => ("Груз на склад", self.closes_line().is_some()),
            Spot::Shift => ("Переложить", finger == Finger::Move),
            Spot::Look if !world.hand.is_empty() => ("Бросить", true),
            Spot::Look => ("Осмотр", finger == Finger::Look),
            _ if PHONE => ("Закрыть", true),
            _ => ("×", true),
        };
        let Area(x, y, wide, tall) = area;
        // Жёлтая — отсюда закрывается целая строка груза.
        let gold = spot == Spot::Send && self.closes_line() == Some(true);
        let paper = match (live, hot) {
            _ if gold => 0x5c4419,
            (true, true) => 0x244257,
            (true, false) => 0x1c2e3d,
            (false, _) => 0x1a1c24,
        };
        canvas.rect(x, y, wide, tall, paper);
        canvas.border(
            x,
            y,
            wide,
            tall,
            blend(paper, if live { 0x73ccff } else { 0xffffff }, 100),
        );
        canvas.centred(area, words, if live { TEXT } else { DIM });
    }

    /// Уедет ли из открытого сундука хоть что-то на склад и закроется ли этим целая строка.
    fn closes_line(&self) -> Option<bool> {
        let opened = self.world.opened()?;
        let empty = self.world.packed_words(Some(opened)).is_empty();
        (!empty).then(|| self.world.closes_cargo(opened))
    }

    /// Ответ окна и подсказка, что сейчас можно сделать.
    fn draw_foot(&self, canvas: &mut Canvas) {
        let Area(x, y, wide, tall) = PLAN.frame;
        let (told, tone, left) = &self.window.told;
        let told = (*left > 0.).then_some(told);
        if let Some(told) = told.filter(|_| !PHONE) {
            canvas.label(x + 8, y + tall - 26, 1, told, *tone);
        }
        let world = &self.world;
        let hand = world.hand;
        let (words, color) = if !hand.is_empty() {
            let name = world.catalog.item_name(hand.item);
            let way = if PHONE {
                "Тап по ячейке - положить"
            } else {
                "ЛКМ - положить. ПКМ - одну. Q или клик мимо окна - бросить"
            };
            (format!("В лапе: {name} ×{}. {way}", hand.count), HELD)
        } else if PHONE {
            let way = match self.window.finger {
                Finger::Take => "Тап - взять в лапу. Осмотр - что это",
                Finger::Move => "Тап по ячейке переложит всю стопку",
                Finger::Look => "Тап по ячейке или рецепту покажет, что это",
            };
            (way.into(), DIM)
        } else {
            let way =
                "ЛКМ - взять. ПКМ - половину. Shift+ЛКМ - переложить. Q - бросить. E - закрыть";
            (way.into(), DIM)
        };
        if PHONE {
            // Крупной строке нужно всё место внизу, и ответ важнее подсказки.
            let (words, color) = told.map_or((&words, color), |told| (told, *tone));
            let columns = (wide - 16) / text::width("О", BIG);
            canvas.rows(x + 8, y + tall - 38, &wrap(words, columns as usize), color);
        } else {
            canvas.label(x + 8, y + tall - 13, 1, &words, color);
        }
    }

    /// Стопка под курсором.
    fn draw_hand(&self, canvas: &mut Canvas) {
        let hand = self.world.hand;
        if hand.is_empty() {
            return;
        }
        let (x, y) = (self.pointer.0 - 4, self.pointer.1 - 4);
        let side = ICON + 6;
        canvas.rect(x, y, side, side, CELL);
        canvas.border(x, y, side, side, HELD);
        self.draw_icon(canvas, hand.item, (x + 3, y + 3), ICON);
        canvas.count(hand.count, Area(x, y, side, side));
    }

    /// Строки подсказки о том, на что показывают.
    fn tip(&self, spot: Spot) -> Vec<(String, u32)> {
        let world = &self.world;
        let catalog = &world.catalog;
        let mut lines = Vec::new();
        let mut say = |words: &str, color| lines.push((words.to_owned(), color));
        match spot {
            Spot::Cell(slot) => {
                let opened = world.opened().map(|i| &world.buildings[i]);
                let chest = opened.and_then(|building| building.chest.as_ref());
                let (stack, way) = match (slot, chest) {
                    (Slot::Chest(i), chest) => {
                        let slots = chest.map_or(&[][..], |chest| &chest.slots);
                        let stack = slots.get(i).copied().unwrap_or_default();
                        (stack, "Shift+ЛКМ - забрать стопку в рюкзак")
                    }
                    (Slot::Bag(i), Some(_)) => {
                        (world.bag.slots[i], "Shift+ЛКМ - положить стопку в сундук")
                    }
                    (Slot::Bag(i), None) if i < world.bag.hotbar() => {
                        (world.bag.slots[i], "Shift+ЛКМ - убрать в рюкзак")
                    }
                    (Slot::Bag(i), None) => {
                        (world.bag.slots[i], "Shift+ЛКМ - переложить в быстрый ряд")
                    }
                };
                if stack.is_empty() {
                    let shut = matches!(slot, Slot::Bag(i) if !world.bag.is_open(i));
                    if shut {
                        say("Заперто. Ячейки откроет навык «Большой рюкзак»", TEXT);
                    }
                    return lines;
                }
                let name = catalog.item_name(stack.item);
                say(&format!("{name} ×{}", stack.count), TEXT);
                if stack.dna != 0 {
                    let words = "Помнит дерево, с которого упало. Посадишь - вырастет помесь \
                                 этого дерева и тебя.";
                    say(words, GOOD);
                }
                let note = stack.item.note();
                say(note.about, STORY);
                if !note.source.is_empty() {
                    say(&format!("Где взять: {}", note.source), DIM);
                }
                say(&world.goal_words(&self.window.book, stack.item), HEAD);
                if !PHONE {
                    say(way, DIM);
                }
            }
            Spot::Line(row) => {
                let Some(line) = self.line(row) else {
                    return lines;
                };
                let (item, count) = line.output(catalog);
                say(&format!("{} ×{count}", catalog.item_name(item)), TEXT);
                say(item.note().about, STORY);
                let known = world.known();
                let mut ready = true;
                for (input, need, have) in self.needs(line) {
                    let name = catalog.item_name(input);
                    let enough = have >= need;
                    let color = if enough { GOOD } else { BAD };
                    say(&format!("{name} - есть {have}, нужно {need}"), color);
                    if !enough {
                        ready = false;
                        say(&catalog.how_to_get(input, &known), DIM);
                    }
                }
                let click = if PHONE {
                    "Тап без осмотра"
                } else {
                    "Клик"
                };
                if matches!(line, Line::Free(_)) {
                    say(&format!("{click} - стопка сразу в рюкзаке"), GOOD);
                } else if ready {
                    say(&format!("{click} - сделать, сразу в рюкзак"), GOOD);
                }
            }
            Spot::Section(section) => match section {
                Some(section) => {
                    say(section.def().name, TEXT);
                    say(section.def().about, DIM);
                }
                None => say("Все подряд", TEXT),
            },
            Spot::Take => say("Переложить всё из сундука в рюкзак, что влезет", TEXT),
            Spot::Put => say(
                "Переложить рюкзак в сундук. Верхний ряд останется при тебе",
                TEXT,
            ),
            Spot::Sort => {
                let words = "Вещи рюкзака уйдут в свои сундуки рядом: туда, где такие уже \
                             лежат, и в ящик заказа";
                say(words, TEXT);
            }
            Spot::Lock => {
                let words = "С замочком работники, прилавок и ракета этот сундук не трогают";
                say(words, TEXT);
            }
            Spot::Send => {
                say(
                    "Недостающий груз котолёта уедет на склад прямо отсюда",
                    TEXT,
                );
                say(&world.packed_words(world.opened()), GOOD);
            }
            Spot::Close | Spot::Look | Spot::Shift | Spot::Outside => {}
        }
        lines.retain(|(words, _)| !words.is_empty());
        lines
    }

    fn draw_tip(&self, canvas: &mut Canvas, lines: &[(String, u32)]) {
        const COLUMNS: usize = if PHONE { 32 } else { 40 };
        const ROW: i32 = TALL + 3;
        let rows: Vec<_> = lines
            .iter()
            .flat_map(|(words, color)| wrap(words, COLUMNS).into_iter().map(|row| (row, *color)))
            .collect();
        if rows.is_empty() {
            return;
        }
        let wide = rows.iter().map(|(row, _)| text::width(row, BIG)).max();
        let (wide, tall) = (wide.unwrap_or(0) + 9, rows.len() as i32 * ROW + 6);
        let (u, v) = self.pointer;
        let x = (u + 10).min(FRAME.0 - wide - 3).max(3);
        let under = v + 12 + tall < FRAME.1;
        let y = if under { v + 12 } else { v - tall - 6 }.max(3);
        canvas.rect(x, y, wide, tall, 0x0a0d14);
        canvas.border(x, y, wide, tall, 0x5ba3c9);
        for (i, (row, color)) in rows.iter().enumerate() {
            canvas.label(x + 5, y + 4 + i as i32 * ROW, BIG, row, *color);
        }
    }
}

impl Canvas<'_> {
    /// Строки одна под другой.
    pub(in crate::scene) fn rows(&mut self, x: i32, y: i32, rows: &[String], color: u32) {
        for (i, row) in rows.iter().enumerate() {
            self.label(x, y + i as i32 * (TALL + 4), BIG, row, color);
        }
    }

    pub(in crate::scene) fn centred(
        &mut self,
        Area(x, y, wide, tall): Area,
        words: &str,
        color: u32,
    ) {
        let left = x + (wide - text::width(words, BIG) + BIG) / 2;
        self.label(left, y + (tall - TALL) / 2, BIG, words, color);
    }

    /// Сколько вещей в ячейке — в её правом нижнем углу. Об одной молчим.
    fn count(&mut self, count: u32, Area(x, y, wide, tall): Area) {
        if count > 1 {
            let count = count.to_string();
            let left = x + wide - text::width(&count, 1) - 1;
            self.outlined(left, y + tall - 9, &count, TEXT);
        }
    }
}

/// Каким цветом окно отвечает.
pub(super) fn tone(notice: Notice) -> u32 {
    let sum = |moved: Moved| match moved {
        Moved { left: 1.., .. } => WARN,
        Moved { count: 0, .. } => DIM,
        _ => GOOD,
    };
    match notice {
        Notice::Shut | Notice::Rented | Notice::Sorted(None) => WARN,
        Notice::Grabbed(_, 0) | Notice::Moved(_, 0, _) => BAD,
        Notice::Emptied(moved) | Notice::Filled(moved) => sum(moved),
        Notice::Sorted(Some(moved)) if moved.count > 0 => GOOD,
        Notice::Sorted(Some(moved)) => sum(moved),
        Notice::Thrown(..) | Notice::Returned(_) => TEXT,
        Notice::Made(_, _, Side::Ground) | Notice::Given { full: true, .. } => WARN,
        Notice::Lack(_) => LACK,
        _ => GOOD,
    }
}
