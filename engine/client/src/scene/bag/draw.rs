//! Как выглядит окно рюкзака. Цвета и слова — scripts/ui/inventory_panel.gd.
use super::{board, Area, Finger, Scene, Spot, FLASH};
use crate::{
    render::{blend, Canvas},
    scene::light::Light,
    screen::{Device, STAGE},
    text::{self, wrap},
    title,
};
use mur_glitch_core::{
    catalog::{balance::BLUEPRINT_ORDER, Item, Machine, Section},
    craft::Line,
    inventory::Moved,
    world::{work::Orders, LockNews, Marking, Notice, Side, Slot},
};

pub(super) use crate::title::{
    BACKGROUND as PAPER, BORDER as EDGE, INK as CELL, LIGHT as DIM, MINT as TITLE, TEXT,
};
pub(super) const HEAD: u32 = 0xb3e6ff;
pub(super) const STORY: u32 = 0xf7ebc2;
pub(super) const GOOD: u32 = 0x73f28c;
const BAD: u32 = 0xff8073;
const LACK: u32 = 0xff9966;
pub(super) const WARN: u32 = 0xffb859;
pub(super) const CHEST: u32 = 0xffcc66;
pub(super) const HELD: u32 = 0xffe680;
/// Мир за окном гаснет.
const DUSK: [u8; 4] = [0x05, 0x08, 0x0d, 0x99];
/// Вещь в чужом сундуке притушена, а замок на ней стальной.
const SHADE: [u8; 4] = [0x08, 0x0a, 0x12, 0x6b];
const STEEL: u32 = 0x8fa6c4;
/// А своё в сундуке соседа мира — в зелёной рамке.
const OWN: u32 = 0x8ceb99;

/// Лапка на своей вещи в сундуке соседа мира.
fn draw_paw(canvas: &mut Canvas, (x, y): (i32, i32), big: i32) {
    let mut part = |u: i32, v: i32, wide: i32, tall: i32, color: u32| {
        canvas.rect(x + u * big, y + v * big, wide * big, tall * big, color);
    };
    part(-1, -1, 11, 10, PAPER);
    part(2, 4, 5, 4, OWN);
    for (u, v) in [(0, 2), (3, 0), (6, 0), (8, 2)] {
        part(u, v, 2, 2, OWN);
    }
}

/// Замочек на ячейке чужого сундука.
fn draw_lock(canvas: &mut Canvas, (x, y): (i32, i32), big: i32) {
    let mut part = |u: i32, v: i32, wide: i32, tall: i32, color: u32| {
        canvas.rect(x + u * big, y + v * big, wide * big, tall * big, color);
    };
    part(-1, -1, 7, 8, PAPER);
    part(1, 0, 3, 1, STEEL);
    part(1, 1, 1, 1, STEEL);
    part(3, 1, 1, 1, STEEL);
    part(0, 2, 5, 4, STEEL);
    part(2, 3, 1, 2, PAPER);
}

impl Scene {
    pub(in crate::scene) fn draw_window(&self, canvas: &mut Canvas, light: &mut Light) {
        let is_bag = self.draw_open(canvas, light);
        // Окошко имени стоит поверх окна и нажатую клавишу рисует само.
        if !self.is_naming() {
            self.draw_pressed(canvas);
        }
        if !is_bag {
            return;
        }
        self.draw_hand(canvas);
        if self.world.hand.is_empty() {
            let hovered = || self.spot().filter(|_| self.is_hot());
            if let Some(spot) = self.window.shown.or_else(hovered) {
                self.draw_tip(canvas, &self.tip(spot));
            }
        }
    }

    /// Нарисовать верхнее окно. Ответ — рюкзак ли это: поверх него ещё стопка в лапе и подсказка.
    fn draw_open(&self, canvas: &mut Canvas, light: &mut Light) -> bool {
        let finale = self.story.finale.as_ref().filter(|_| !self.is_paused());
        if let Some(finale) = finale {
            self.draw_finale(canvas, light, finale);
            return false;
        }
        if self.strip_top().is_some() {
            // Полоса станции мир не гасит: котик стоит прямо над ней.
        } else if self.phone {
            let (wide, tall) = canvas.size;
            canvas.rect(0, 0, wide, tall, PAPER);
        } else {
            canvas.veil(DUSK);
        }
        let mut stage = canvas.part(self.shape.stage(), STAGE.size);
        if self.display.is_some() {
            self.draw_display(canvas);
        } else if let Some(panel) = &self.neuron {
            self.draw_neuron(canvas, panel);
        } else if let Some(panel) = &self.clockwork {
            self.draw_clockwork(canvas, panel);
        } else if let Some(book) = &self.schemes {
            self.draw_schemes(canvas, book);
        } else if let Some(panel) = &self.chat_panel {
            self.draw_chat(&mut stage, panel);
        } else if let Some(station) = &self.station {
            self.draw_station(&mut stage, light, station);
        } else if let Some(logbook) = &self.logbook {
            self.draw_logbook(&mut stage, logbook);
        } else if let Some(sample) = &self.sample {
            self.draw_sample(&mut stage, sample);
        } else if let Some(board) = &self.board {
            self.draw_board(&mut stage, board);
        } else if let Some(clues) = &self.clues {
            self.draw_clues(&mut stage, clues);
        } else if let Some(score) = &self.score {
            self.draw_score(&mut stage, score);
        } else if let Some(card) = &self.postcard {
            self.draw_postcard(&mut stage, card);
        } else if let Some(book) = &self.storybook {
            self.draw_storybook(&mut stage, book);
        } else if let Some(chant) = &self.chant {
            self.draw_chant(canvas, light, chant);
        } else if self.at_meeting() {
            self.draw_meeting(canvas, light);
        } else if let Some(lookout) = &self.lookout {
            if lookout.is_answering() {
                self.draw_answers(canvas, light, lookout);
            } else {
                self.draw_telescope(&mut stage, light, lookout);
            }
        } else if let Some(journal) = &self.journal {
            self.draw_journal(&mut stage, journal);
        } else if self.is_paused() {
            self.draw_pause(&mut stage);
        } else {
            self.draw_panel(&mut stage);
            return true;
        }
        false
    }

    /// Видно ли, на что показывают: пальцем не наводят, а рамка геймпада появится с первым шагом.
    pub(super) fn is_hot(&self) -> bool {
        self.window.steered || self.device == Device::Keys
    }

    /// Общая подсветка списка в журнале и тетради схем. При движении
    /// указателя выбранная строка сохраняет метку слева.
    pub(super) fn draw_list_row(
        &self,
        canvas: &mut Canvas,
        Area(x, y, wide, tall): Area,
        selected: bool,
        hot: bool,
    ) {
        if selected {
            canvas.rect(x, y, wide, tall, title::CHOSEN);
            canvas.rect(x, y, if self.phone { 4 } else { 2 }, tall, title::MINT);
        } else if hot {
            canvas.rect(x, y, wide, tall, title::shade(true, false));
        } else if self.phone {
            canvas.rect(x, y, wide, tall, CELL);
        }
    }

    pub(super) fn draw_panel(&self, canvas: &mut Canvas) {
        let plan = self.plan();
        let Area(x, y, wide, tall) = plan.frame;
        crate::title::panel(canvas, (x, y, wide, tall), EDGE, PAPER);
        let head = self.lang.text("Рюкзак и крафт");
        // На телефоне справа от заголовка дуги ядра: длинный перевод пишем мельче.
        let room = super::progress::PHONE_ARCS - 8 - x;
        let big = if self.phone && text::width(head, plan.big) > room {
            1
        } else {
            plan.big
        };
        canvas.label(x + 8, y + 10 + (plan.big - big) * 3, big, head, TITLE);
        self.draw_captions(canvas);
        let request = self
            .opened_request()
            .and_then(|b| self.world.request_box(b.cell));
        if let Some(b) = request {
            self.draw_request_caption(canvas, b);
        }
        let mouse = self.cursor();
        for (spot, area) in self.spots() {
            let hot = self.is_hot() && area.holds(mouse);
            match spot {
                Spot::Cell(slot) => self.draw_cell(canvas, slot, area, hot),
                Spot::Line(row) => {
                    if let Some(line) = self.line(row) {
                        self.draw_line(canvas, line, area, hot);
                    }
                }
                Spot::Section(section) => self.draw_section(canvas, section, area, hot),
                Spot::Order(row) => self.draw_order(canvas, row, area, hot),
                Spot::Cargo(k) => {
                    if let Some(b) = request {
                        self.draw_request_cargo(canvas, b, k, area, hot)
                    }
                }
                Spot::Signs
                | Spot::Sign(_)
                | Spot::TrySigns
                | Spot::HangSigns
                | Spot::KeepSigns => self.draw_signs_spot(canvas, spot, area, hot),
                _ => self.draw_button(canvas, spot, area, hot),
            }
            if hot && self.window.steered {
                canvas.steered(area);
            }
        }
        self.draw_progress(canvas);
        self.draw_foot(canvas);
    }

    /// Подписи над сетками и списком.
    fn draw_captions(&self, canvas: &mut Canvas) {
        let (world, window, plan) = (&self.world, &self.window, self.plan());
        let phone = self.phone;
        let over = |canvas: &mut Canvas, Area(x, y, ..): Area, words: &str, color| {
            canvas.label(x, y - plan.tall() - 2, plan.big, words, color);
        };
        let row = match self.device {
            _ if phone => "Быстрый ряд",
            Device::Gamepad => "Верхний ряд - быстрый, LB и RB",
            _ => "Верхний ряд - быстрый, клавиши 1-0",
        };
        over(
            canvas,
            plan.bag(world.bag.hotbar(), 0),
            self.lang.text(row),
            DIM,
        );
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
            let mut words = self.lang.shown(&words).into_owned();
            if world.opens_foreign() {
                let room = if phone { 392 } else { 222 };
                let [locked, short] = if world.opens_keeper_chest() {
                    let locked = [
                        " · положить можно, взять — только своё",
                        " · взять — только своё",
                    ];
                    locked.map(|locked| self.lang.text(locked).to_owned())
                } else {
                    let locked = if world.must_guess() {
                        "замок: угадай три значка"
                    } else {
                        "заперт: чужой сундук"
                    };
                    [locked, "заперт"].map(|locked| format!(" · {}", self.lang.text(locked)))
                };
                let whole = format!("{words}{locked}");
                words = if text::width(&whole, plan.big) <= room {
                    whole
                } else {
                    words + &short
                };
            }
            over(canvas, plan.chest(0), &words, CHEST);
        } else if !phone {
            let area @ Area(x, y, ..) = plan.chest(0);
            let color = blend(PAPER, CHEST, 180);
            if window.waits {
                over(canvas, area, self.lang.text("Открываем сундук…"), color);
            } else {
                over(canvas, area, self.lang.text("Сундук не открыт"), color);
                let hint = "Подойди к сундуку или тайнику руины и нажми E - его ячейки появятся \
                            здесь. Shift+ЛКМ перекладывает стопку между сундуком и рюкзаком.";
                let hint = self.tell(hint);
                canvas.rows((x, y + 6), plan.big, &wrap(&hint, 36), DIM);
            }
        }
        let boxed = self.opened_box().is_some();
        if boxed {
            self.draw_orders(canvas);
        }
        let Area(x, y, ..) = plan.line;
        if phone && opened.is_some() {
            // У ящика заказа тут его строки.
            if !boxed && self.opened_request().is_none() {
                let words = self
                    .lang
                    .shown("Чтобы мастерить, закрой сундук и открой рюкзак.");
                canvas.rows((x, 246), plan.big, &wrap(&words, 32), DIM);
            }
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
        let hot = hot.filter(|&(i, _)| self.is_hot() && plan.section(i).holds(self.cursor()));
        let named = hot.map(|(_, &(section, count))| (section, count)).next();
        let (section, count) = named.unwrap_or((window.section, listed));
        let name = section.map_or("всё", |section| section.def().name);
        let (head, name) = (self.lang.text(head), self.lang.text(name));
        let head = format!("{head}: {name}, {count}");
        if phone {
            // Наверху места нет: раздел назовёт строка под списком.
            canvas.label(x, y + 6 * plan.step + 2, 1, &head, HEAD);
        } else {
            canvas.label(x, 24, 1, &head, HEAD);
            let way = if self.device == Device::Gamepad {
                "Крестовина - выбрать. A - сделать."
            } else {
                "Наведи - что нужно. Клик - сделать."
            };
            canvas.label(x, 34, 1, &self.lang.shown(way), DIM);
        }
        if listed == 0 {
            let words = "Пока пусто. Накопай камень и глину - тут появится рецепт горелки. Каждая \
                         новая находка открывает новый рецепт.";
            let words = self.lang.shown(words);
            let columns = plan.line.2 / text::width("О", plan.big);
            let rows = wrap(&words, columns as usize);
            canvas.rows((x, y + 4), plan.big, &rows, DIM);
        }
        if !world.is_workshop() {
            let known = world.known();
            let have = BLUEPRINT_ORDER
                .iter()
                .filter(|&&item| known.has_blueprint(item));
            let (have, all) = (have.count().to_string(), BLUEPRINT_ORDER.len().to_string());
            let plans = self.lang.fill(
                "Чертежи: {have} из {all}",
                &[("have", &have), ("all", &all)],
            );
            let right = x + plan.line.2 - text::width(&plans, 1);
            let under = y + plan.lines as i32 * plan.step + 2;
            canvas.label(right, under, 1, &plans, HEAD);
        }
        if listed > plan.lines {
            // Полоска прокрутки справа от строк.
            let tall = plan.lines as i32 * plan.step - 2;
            let part = |n: usize| tall * n as i32 / listed as i32;
            let first = window.first.min(listed - plan.lines);
            let left = x + plan.line.2 + 2;
            canvas.rect(left, y, 2, tall, CELL);
            canvas.rect(left, y + part(first), 2, part(plan.lines).max(4), DIM);
        }
    }

    fn draw_cell(&self, canvas: &mut Canvas, slot: Slot, area: Area, hot: bool) {
        let world = &self.world;
        let Area(x, y, wide, tall) = area;
        title::control(canvas, (x, y, wide, tall), hot);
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
                if !self.phone && self.device == Device::Keys && stack.is_empty() {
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
            let icon = self.plan().icon();
            let at = (x + (wide - icon) / 2, y + (tall - icon) / 2);
            self.draw_icon(canvas, stack.item, at, icon);
            canvas.count(stack.count, area);
            if stack.dna != 0 {
                // Семечко помнит своё дерево.
                canvas.rect(x + wide - 4, y + 2, 2, 2, GOOD);
            }
            if matches!(slot, Slot::Chest(_)) && world.opens_foreign() {
                let own = self.own_in(slot);
                if own > 0 {
                    // Своё в сундуке соседа вернёт кнопка: на нём лапка, а не замочек.
                    canvas.border(x + 1, y + 1, wide - 2, tall - 2, OWN);
                    draw_paw(canvas, (x + 3, y + 3), self.plan().big);
                    if own < stack.count {
                        let (left, top) = (x + 5 + 11 * self.plan().big, y + 3);
                        canvas.outlined(left, top, &own.to_string(), OWN);
                    }
                } else {
                    // Вещь видна, но не твоя. В пустую ячейку положить можно, и замочка на ней нет.
                    canvas.fill(Area(x + 1, y + 1, wide - 2, tall - 2).rect(), SHADE, (0, 0));
                    draw_lock(canvas, (x + 3, y + 3), self.plan().big);
                }
            }
        }
    }

    /// Сколько своих вещей в этой ячейке сундука соседа мира.
    fn own_in(&self, slot: Slot) -> u32 {
        match slot {
            Slot::Chest(i) => self.world.own_in_slots()[i],
            Slot::Bag(_) => 0,
        }
    }

    fn draw_line(&self, canvas: &mut Canvas, line: Line, area: Area, hot: bool) {
        let (catalog, plan) = (&self.world.catalog, self.plan());
        let icon = plan.icon();
        let Area(x, y, wide, tall) = area;
        let (item, count) = line.output(catalog);
        let needs = self.needs(line);
        let ready = needs.iter().all(|&(_, need, have)| have >= need);
        let paper = title::shade(hot, false);
        let edge = if hot {
            title::MINT
        } else if ready {
            blend(paper, GOOD, 150)
        } else {
            EDGE
        };
        // Рецепт, о котором просит карточка «Сейчас»: тёплая рамка и полоска у значка.
        let is_goal = self.goals().contains(&item) && !matches!(line, Line::Free(_));
        let (paper, edge) = if is_goal {
            (blend(paper, CHEST, 26), blend(paper, CHEST, 205))
        } else {
            (paper, edge)
        };
        title::panel(canvas, (x, y, wide, tall), edge, paper);
        if is_goal {
            canvas.rect(x, y, 2 * plan.big, tall, CHEST);
        }
        let flash = self.window.flash.filter(|&(pressed, ..)| pressed == line);
        if let Some((_, done, left)) = flash {
            let ink = if done { GOOD } else { BAD };
            let [_, r, g, b] = ink.to_be_bytes();
            let share = (90. * (left / FLASH).min(1.)) as u8;
            canvas.fill(area.rect(), [r, g, b, share], (0, 0));
        }
        let middle = y + (tall - icon) / 2;
        self.draw_icon(canvas, item, (x + 3, middle), icon);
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
            if self.phone {
                // Значок крупный, числа ложатся прямо на него.
                right -= icon;
                self.draw_icon(canvas, input, (right, middle), icon);
                canvas.outlined(right + icon - room, y + tall - 9, &words, color);
            } else {
                right -= room;
                canvas.label(right, y + tall / 2 - 3, 1, &words, color);
                right -= icon + 1;
                self.draw_icon(canvas, input, (right, middle), icon);
            }
            right -= 4;
        }
        let name = self.lang.text(catalog.item_name(item));
        let name = if count > 1 {
            format!("{name} ×{count}")
        } else {
            name.to_owned()
        };
        let left = x + icon + 6;
        let color = if ready { TEXT } else { DIM };
        let low = y + (tall - plan.tall()) / 2;
        canvas.label(left, low, plan.big, &name, color);
        let after = left + text::width(&name, plan.big) + 6;
        let goal = self.lang.text("цель");
        if is_goal && after + text::width(goal, 1) <= right {
            canvas.label(after, low + plan.tall() - 7, 1, goal, CHEST);
        }
    }

    /// Что нужно на строку списка, сколько и сколько есть.
    pub(super) fn needs(&self, line: Line) -> Vec<(Item, u32, u32)> {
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
        title::toggle(canvas, (x, y, wide, tall), on, hot);
        match section {
            Some(section) => {
                let icon = self.plan().icon();
                let at = (x + (wide - icon) / 2, y + (tall - icon) / 2);
                self.draw_icon(canvas, section.def().icon, at, icon);
            }
            None => {
                let color = if on { TEXT } else { DIM };
                let words = self.lang.text("всё");
                // Длинное слово перевода пишем мельче, чтобы осталось на кнопке.
                let big = self.plan().big;
                let big = if text::width(words, big) <= wide - 2 {
                    big
                } else {
                    1
                };
                canvas.centred(area, big, words, color);
            }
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
        let (phone, order) = (self.phone, self.order(self.window.row));
        let Area(x, y, wide, tall) = area;
        let big = self.plan().big;
        let fits = |words: &str, big: i32| text::width(words, big) <= wide - 4;
        let marking = world.marking().unwrap_or(Marking::Camp);
        let (words, live) = match spot {
            Spot::Take if world.opens_keeper_chest() => {
                ("Забрать своё", !world.own_in_keeper_chest().is_empty())
            }
            Spot::Take => ("Забрать всё", stored && !world.opens_foreign()),
            Spot::Put => ("Сложить всё", packed),
            Spot::Sort if phone => ("Разложить", packed),
            Spot::Sort => ("Разложить по сундукам", packed),
            Spot::Lock if locked => ("Снять замочек", true),
            Spot::Lock => ("Замочек", true),
            Spot::Send => ("Груз на склад", self.closes_line().is_some()),
            Spot::Mark if fits(marking.words(), big) => {
                (marking.words(), marking == Marking::Ready)
            }
            Spot::Mark => (marking.brief(), marking == Marking::Ready),
            Spot::Less => ("-", order.is_some() || self.can_step_keep(false)),
            Spot::More => (
                "+",
                order.is_some_and(|order| order.count < Orders::MOST) || self.can_step_keep(true),
            ),
            Spot::Shift => ("Переложить", finger == Finger::Move),
            Spot::Look if !world.hand.is_empty() => ("Бросить", true),
            Spot::Look => ("Осмотр", finger == Finger::Look),
            _ if phone => ("Закрыть", true),
            _ => ("×", true),
        };
        let words = &self.lang.shown(words);
        // Жёлтая — отсюда закрывается целая строка груза. Или рюкзак полон, и карточка звала сложить лишнее.
        let gold = match spot {
            Spot::Send => self.closes_line() == Some(true),
            Spot::Put => packed && world.bag.is_full(),
            _ => false,
        };
        if gold {
            title::panel(canvas, (x, y, wide, tall), title::GOLD, 0x5c4419);
        } else if live {
            title::control(canvas, (x, y, wide, tall), hot);
        } else {
            title::panel(canvas, (x, y, wide, tall), EDGE, PAPER);
        }
        let color = if live { TEXT } else { DIM };
        canvas.centred(area, if fits(words, big) { big } else { 1 }, words, color);
    }

    /// Кнопка своего цвета: бумага и рамка. Под мышью она светлее, а мёртвая не отзывается.
    pub(super) fn draw_push(
        &self,
        canvas: &mut Canvas,
        (area, big): (Area, i32),
        words: &str,
        (paper, edge): (u32, u32),
        live: bool,
    ) {
        let Area(x, y, wide, tall) = area;
        let hot = self.is_hot() && area.holds(self.cursor());
        let (paper, edge) = if hot && live {
            let fill = if paper == CELL {
                title::shade(true, false)
            } else {
                blend(paper, 0xffffff, 30)
            };
            (fill, title::MINT)
        } else {
            (paper, edge)
        };
        title::panel(canvas, (x, y, wide, tall), edge, paper);
        canvas.centred(area, big, words, if live { TEXT } else { DIM });
        if hot && self.window.steered {
            canvas.steered(area);
        }
    }

    /// Уедет ли из открытого сундука хоть что-то на склад и закроется ли этим целая строка.
    fn closes_line(&self) -> Option<bool> {
        let opened = self.world.opened()?;
        let empty = self.world.packed_words(Some(opened)).is_empty();
        (!empty).then(|| self.world.closes_cargo(opened))
    }

    /// Что сейчас можно сделать.
    pub(super) fn hint(&self) -> (String, u32) {
        let world = &self.world;
        let hand = world.hand;
        if !hand.is_empty() {
            let name = world.catalog.item_name(hand.item);
            let way = match self.device {
                Device::Touch => "Тап по ячейке - положить",
                Device::Gamepad => "A - положить. X - одну",
                Device::Keys => "ЛКМ - положить. ПКМ - одну. Q или клик мимо окна - бросить",
            };
            return (format!("В лапе: {name} ×{}. {way}", hand.count), HELD);
        }
        if let Some(soon) = world.opened().and_then(|chest| world.lapse_hint(chest)) {
            let words = if world.must_guess() {
                "Угадай три значка - и сундук откроется"
            } else {
                "Сундук заперт: положить можно, взять - нет"
            };
            return (format!("{words} · {soon}"), DIM);
        }
        let words = if world.must_guess() {
            "Угадай три значка - и сундук откроется. Положить можно и так"
        } else if world.opens_keeper_chest() {
            "Сундук соседа: положить можно, взять — только своё"
        } else if world.opens_foreign() {
            "Сундук заперт: положить можно, взять - нет"
        } else {
            match (self.device, self.window.finger) {
                (Device::Touch, Finger::Take) => "Тап - взять в лапу. Осмотр - что это",
                (Device::Touch, Finger::Move) => "Тап по ячейке переложит всю стопку",
                (Device::Touch, Finger::Look) => "Тап по ячейке или рецепту покажет, что это",
                (Device::Gamepad, _) => self.steered_words(),
                (Device::Keys, _) => {
                    "ЛКМ - взять. ПКМ - половину. Shift+ЛКМ - переложить. Q - бросить. E - закрыть"
                }
            }
        };
        (words.into(), DIM)
    }

    /// Ответ окна и подсказка, что сейчас можно сделать.
    fn draw_foot(&self, canvas: &mut Canvas) {
        let (plan, phone) = (self.plan(), self.phone);
        let Area(x, y, wide, tall) = plan.frame;
        let (told, tone, left) = &self.window.told;
        let told = (*left > 0.).then(|| self.lang.shown(told));
        let letters = (wide - 16) / text::width("О", plan.big);
        if let Some(told) = told.as_deref().filter(|_| !phone) {
            let rows = wrap(told, letters as usize);
            for (row, words) in (0..2).zip(&rows) {
                canvas.label(x + 8, y + tall - 26 + row * 13, 1, words, *tone);
            }
            if rows.len() > 1 {
                // Длинный ответ важнее подсказки под ним.
                return;
            }
        }
        let (words, color) = self.hint();
        if phone {
            // Крупной строке нужно всё место внизу, и ответ важнее подсказки.
            let words = self.lang.shown(&words);
            let (words, color) = told
                .as_deref()
                .map_or((&words[..], color), |told| (told, *tone));
            let rows = wrap(words, letters as usize);
            canvas.rows((x + 8, y + tall - 38), plan.big, &rows, color);
        } else {
            // Слова для геймпада уже называют его кнопки.
            let words = match self.device {
                Device::Keys => self.tell(&words),
                _ => self.lang.shown(&words).into_owned(),
            };
            canvas.label(x + 8, y + tall - 13, 1, &words, color);
        }
    }

    /// Что делают кнопки геймпада там, где стоит рамка.
    fn steered_words(&self) -> &'static str {
        match self.spot().filter(|_| self.window.steered) {
            Some(Spot::Cell(_)) => "A - взять. X - половину. Y - переложить. B - закрыть",
            Some(Spot::Line(_)) => "A - сделать. LB и RB - раздел. B - закрыть",
            Some(_) => "A - нажать. Крестовина - дальше. B - закрыть",
            None => "Крестовина - ячейка или рецепт. LB и RB - раздел. B - закрыть",
        }
    }

    /// Стопка под курсором, а у рамки — сбоку: ячейку под ней видно.
    fn draw_hand(&self, canvas: &mut Canvas) {
        let hand = self.world.hand;
        if hand.is_empty() {
            return;
        }
        let shift = if self.window.steered { 6 } else { -4 };
        let (x, y) = (self.pointer.0 + shift, self.pointer.1 + shift);
        let icon = self.plan().icon();
        let side = icon + 6;
        canvas.rect(x, y, side, side, CELL);
        canvas.border(x, y, side, side, HELD);
        self.draw_icon(canvas, hand.item, (x + 3, y + 3), icon);
        canvas.count(hand.count, Area(x, y, side, side));
    }

    /// Строки подсказки о том, на что показывают.
    pub(super) fn tip(&self, spot: Spot) -> Vec<(String, u32)> {
        let world = &self.world;
        let catalog = &world.catalog;
        let mut lines = Vec::new();
        let mut say = |words: &str, color| lines.push((self.tell(words), color));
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
                say(catalog.about(stack.item), STORY);
                if !note.source.is_empty() {
                    say(&format!("Где взять: {}", note.source), DIM);
                }
                say(&world.goal_words(&self.window.book, stack.item), HEAD);
                if !note.steps.is_empty() {
                    say("Как пользоваться - в журнале, вкладка «Находки»", DIM);
                }
                let own = self.own_in(slot);
                if own > 0 {
                    let words = format!("Твоё: {own} шт. Вернёт кнопка «Забрать своё».");
                    say(&words, OWN);
                } else if matches!(slot, Slot::Chest(_)) && world.opens_foreign() {
                    say(&Notice::Locked.words(world), WARN); // Как взять, не говорим.
                } else if self.device != Device::Touch {
                    say(way, DIM);
                }
            }
            Spot::Line(row) => {
                let Some(line) = self.line(row) else {
                    return lines;
                };
                let (item, count) = line.output(catalog);
                say(&format!("{} ×{count}", catalog.item_name(item)), TEXT);
                if self.goals().contains(&item) {
                    say("Это твоя цель сейчас", CHEST);
                }
                say(catalog.about(item), STORY);
                if let Some(hint) = world.unlock_hint(item) {
                    say(&hint, HEAD);
                }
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
                let click = match self.device {
                    Device::Touch => "Тап без осмотра",
                    Device::Keys if !self.window.steered => "Клик",
                    _ => "Enter",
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
            Spot::Take if world.opens_keeper_chest() => {
                let words = "Забрать своё: положенное тобой, пока сосед не пустил это в дело, и твои блоки, \
                             которые он снял со своих построек.";
                say(words, TEXT);
            }
            Spot::Take if world.opens_foreign() => say(&Notice::Locked.words(world), WARN),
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
            Spot::Mark => {
                let marking = world.marking().filter(|&marking| marking != Marking::Ready);
                say(marking.map_or("", Marking::words), TEXT);
                say(
                    "Ночью тени идут в налёт на постройки у метки базы. Пока её нет, метка - лагерь",
                    DIM,
                );
            }
            Spot::Cargo(k) => {
                for (words, color) in self.cargo_tip(k) {
                    say(&words, color);
                }
            }
            Spot::Order(row) => {
                for (words, color) in self.order_tip(row) {
                    say(&words, color);
                }
            }
            Spot::Less | Spot::More => {
                for (words, color) in self.step_tip(spot == Spot::More) {
                    say(&words, color);
                }
            }
            Spot::Send => {
                let packed = world.packed_words(world.opened());
                if packed.is_empty() {
                    say(board::SENT, TEXT);
                } else {
                    say("Недостающий груз котолёта уедет на склад сам:", TEXT);
                    say(&packed, GOOD);
                }
            }
            Spot::Signs | Spot::Sign(_) | Spot::TrySigns | Spot::HangSigns | Spot::KeepSigns => {
                for (words, color) in self.signs_tip(spot) {
                    say(&words, color);
                }
            }
            Spot::Close | Spot::Look | Spot::Shift | Spot::Outside => {}
        }
        lines.retain(|(words, _)| !words.is_empty());
        lines
    }

    fn draw_tip(&self, canvas: &mut Canvas, lines: &[(String, u32)]) {
        let plan = self.plan();
        let columns = if plan.big > 1 { 32 } else { 40 };
        let step = plan.tall() + 3;
        let rows: Vec<_> = lines
            .iter()
            .flat_map(|(words, color)| wrap(words, columns).into_iter().map(|row| (row, *color)))
            .collect();
        if rows.is_empty() {
            return;
        }
        let wide = rows.iter().map(|(row, _)| text::width(row, plan.big));
        let wide = wide.max().unwrap_or(0) + 9;
        let tall = rows.len() as i32 * step + 6;
        let (u, v) = self.pointer;
        let x = (u + 10).min(canvas.size.0 - wide - 3).max(3);
        let under = v + 12 + tall < canvas.size.1;
        let y = if under { v + 12 } else { v - tall - 6 }.max(3);
        title::panel(canvas, (x, y, wide, tall), EDGE, PAPER);
        for (i, (row, color)) in rows.iter().enumerate() {
            canvas.label(x + 5, y + 4 + i as i32 * step, plan.big, row, *color);
        }
    }
}

impl Canvas<'_> {
    /// Рамка, которую ведут стрелками и крестовиной.
    pub(super) fn steered(&mut self, Area(x, y, wide, tall): Area) {
        for grow in [1, 2] {
            self.border(x - grow, y - grow, wide + 2 * grow, tall + 2 * grow, HELD);
        }
    }

    /// Строки одна под другой.
    pub(crate) fn rows(&mut self, (x, y): (i32, i32), big: i32, rows: &[String], color: u32) {
        for (i, row) in rows.iter().enumerate() {
            self.label(x, y + i as i32 * (7 * big + 4), big, row, color);
        }
    }

    pub(super) fn centred(
        &mut self,
        Area(x, y, wide, tall): Area,
        big: i32,
        words: &str,
        color: u32,
    ) {
        let left = x + (wide - text::width(words, big) + big) / 2;
        self.label(left, y + (tall - 7 * big) / 2, big, words, color);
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
        Notice::Shut | Notice::Rented | Notice::Locked => WARN,
        Notice::Signs(news)
            if !matches!(news, LockNews::Hung | LockNews::Removed | LockNews::Right) =>
        {
            WARN
        }
        Notice::Sorted(None) | Notice::Unmarked(_) => WARN,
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
