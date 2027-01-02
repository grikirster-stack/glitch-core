//! Карточка «Сейчас»: одно дело, ради чего оно и дорога к нему. Цель в кадре обводит мигающая
//! рамка, к далёкой ведёт стрелка у края, а нажатие на карточку показывает цель камерой или
//! открывает нужный рецепт (scripts/ui/hud.gd). Что на ней, решает engine/src/world/now.rs.
use super::{
    hud::{CHOSEN, LINE, PLATE_HI, VEIL},
    Scene, STEP,
};
use crate::{
    pad::Key,
    render::{blend, Canvas},
    screen::Device,
    text, title,
};
use mur_glitch_core::{
    art::SIZE,
    body::cell_of,
    canvas::{self, Rect},
    catalog::Item,
    math::Vec2,
    world::{Card, Command, Help, Picto, Slot, Token, WORKSHOP_DONE},
};

/// Карточка смотрит, что изменилось, раз в столько секунд.
const PERIOD: f64 = 0.25;
/// Камера показывает цель столько секунд.
const LOOK: f64 = 2.;
/// Настолько за секунду успокаивается колокольчик.
const CALM: f64 = 1.2;
/// Счёт и ради чего всё.
const LIFE: u32 = title::MINT;
/// Полоски бака и щита, пока котолёт заправляется.
const TANK: u32 = 0xf2994a;
pub(super) const SHIELD: u32 = 0x66d9ff;
/// Высота карточки, поле с картинкой слева и сколько ещё занимают полоски.
const TALL: i32 = 26;
const ICON: i32 = 28;
const BARS: i32 = 10;
/// Подсказка главы под карточкой: высота строки, букв в ней и цвет.
const HINT: i32 = 10;
const HINT_LETTERS: usize = 36;
const HINT_INK: u32 = 0xe7c574;
/// Столько точек от края кадра до середины стрелки и сколько у неё в высоту.
const EDGE: i32 = 18;
const SIGN: i32 = 20;
/// Под карточкой, которая зовёт на доску хозяйства, вместо цели — как её открыть.
const DESK: &str = "Нажми [J] или на карточку";
/// Вещь для дела лежит в рюкзаке: как достать её одним нажатием.
const TAKE: &str = "Нажми на карточку — возьмёшь в лапу";
/// Рамка на цели стоит, пока клетка не ближе стольких точек к краю.
const INSIDE: i32 = 8;
/// Кнопка помощи световой мастерской у правого края карточки: «?» её включает, «×» сворачивает
/// (`HUD._guide_help` и `_guide_hide`). Её ширина под мышь и под палец.
const TAB: [i32; 2] = [16, 26];
/// Занято — стрелка отходит на столько точек и пробует столько раз.
const NUDGE: i32 = 6;
const TRIES: i32 = 24;
/// Каждая точка к середине кадра так же плоха, как поворот на столько градусов мимо цели. Ближе `CLEAR` к середине
/// стрелка не подходит: там котик.
const NEARER: f64 = 0.5;
const CLEAR: f64 = 58.;

/// Левый верхний угол, ширина и высота в кадре.
pub(super) type Area = [i32; 4];

pub(super) fn holds([x, y, wide, tall]: Area, (u, v): (i32, i32)) -> bool {
    (x..x + wide).contains(&u) && (y..y + tall).contains(&v)
}

pub(super) fn grow([x, y, wide, tall]: Area, by: i32) -> Area {
    [x - by, y - by, wide + 2 * by, tall + 2 * by]
}

fn rect(area: Area) -> Rect {
    let [x, y, wide, tall] = area.map(|side| side as f32);
    Rect::new(x, y, wide, tall)
}

pub(super) fn crosses([x, y, wide, tall]: Area, [u, v, across, down]: Area) -> bool {
    x < u + across && u < x + wide && y < v + down && v < y + tall
}

#[derive(Default)]
pub(super) struct Now {
    pub card: Option<Card>,
    /// Через сколько секунд смотреть снова.
    wait: f64,
    /// Что показывает камера и сколько ещё секунд.
    look: Option<(Vec2, f64)>,
    /// С какими целями рюкзак уже открывали.
    pub led: Vec<Item>,
    /// Вещь для дела уже в лапе.
    is_ready: bool,
    /// Колокольчик качается после звонка, от 1 до 0.
    pub swing: f64,
}

/// Стрелка к цели: где она стоит, в какую сторону ведёт и сколько до цели шагов.
struct Way {
    area: Area,
    side: Vec2,
    steps: String,
}

impl Now {
    /// Дело могло смениться: посмотреть сразу.
    pub fn look_again(&mut self) {
        self.wait = 0.;
    }

    /// Минуту держаться карточки, которую дал тест.
    #[cfg(test)]
    pub fn look_later(&mut self) {
        self.wait = 60.;
    }
}

impl Scene {
    pub(super) fn step_now(&mut self) {
        self.now.wait -= STEP;
        self.now.swing = (self.now.swing - CALM * STEP).max(0.);
        if self.now.wait <= 0. {
            self.now.wait = PERIOD;
            if self.world.note_calls(PERIOD, self.journal.is_some()) {
                self.now.swing = 1.;
                self.cues.append(&mut self.world.ear.cues);
            }
            let touch = self.by_touch();
            match self.world.note_guide(touch) {
                Some(WORKSHOP_DONE) => self.celebrate(WORKSHOP_DONE),
                Some(words) => self.say(words),
                None => {}
            }
            self.now.card = self.world.now(touch);
            self.ready_paw();
            if self.world.take_fair_call() {
                self.ask(Command::HearFair { read: false });
            }
        }
        // Окно и ушиб возвращают камеру к котику.
        let calm = !self.has_window() && self.flash < 1.;
        let look = self.now.look.map(|(at, left)| (at, left - STEP));
        self.now.look = look.filter(|&(_, left)| calm && left > 0.);
    }

    /// Вещь, которой не хватает лапе для дела на карточке: она лежит в рюкзаке.
    pub(super) fn needed(&self) -> Option<Item> {
        let item = self.now.card.as_ref()?.paw?;
        (self.world.bag.selected_stack().item != item).then_some(item)
    }

    /// Вещь для дела только что легла в лапу: сама, как росток снизу, из сундука или с нажатия на карточку. На телефоне
    /// лапа сразу готова её ставить, а с тем, что не ставят, — нажимать, как после выбора ячейки. Дальше решает игрок.
    fn ready_paw(&mut self) {
        let asks = self
            .now
            .card
            .as_ref()
            .is_some_and(|card| card.paw.is_some());
        let is_ready = asks && self.needed().is_none();
        let was_ready = std::mem::replace(&mut self.now.is_ready, is_ready);
        if is_ready && !was_ready && self.by_touch() {
            self.suit_tool();
        }
    }

    /// Куда смотрит камера: на котика или на цель, которую просили показать.
    pub(super) fn focus(&self) -> Vec2 {
        let shown = self.now.look.map(|(at, _)| at);
        let shown = shown.or_else(|| self.shown_whole());
        shown.unwrap_or(self.world.hero.position)
    }

    /// Слова игры написаны для мыши. Пальцем и курками делают то же самое иначе.
    fn device_swaps(&self) -> &'static [(&'static str, &'static str)] {
        match self.device {
            Device::Keys => &[],
            Device::Touch => &[
                (
                    "Щёлкай по горелке правой кнопкой мыши",
                    "Тапай горелку в режиме «строить»",
                ),
                ("Щёлкни по зеркалу правой кнопкой мыши", "Тапни зеркало"),
                ("Щёлкай по ней", "Тапай по ней"),
                ("Импульс (Q)", "Кнопка «импульс»"),
                ("держи W", "веди джойстик вверх"),
                ("Открой рюкзак (Tab)", "Открой рюкзак"),
            ],
            Device::Gamepad => &[
                ("Открой рецепт на карточке", "Back - открыть рецепт"),
                ("Открой схему на карточке", "Back - открыть схему"),
                ("Нажми на карточку", "Нажми Back"),
                (
                    "Щёлкни рамку правой кнопкой мыши",
                    "Наведи на рамку и жми LT",
                ),
                ("левую кнопку мыши", "RT"),
                ("правой кнопкой мыши", "LT"),
                ("Правая кнопка мыши", "LT"),
                ("Щёлкай по ней — бей лапой", "Бей лапой: RT"),
                ("Открой рюкзак (Tab)", "Открой рюкзак (Y)"),
            ],
        }
    }

    /// Русская строка с подписями кнопок этого устройства.
    pub(super) fn retell(&self, words: &str) -> String {
        let line = self.labels().line(&words.replace("[E]", "E"));
        let told = self.device_swaps().iter();
        told.fold(line, |line, (mouse, own)| line.replace(mouse, own))
    }

    /// Строка мира на языке игрока: целиком, по шаблону, по которому её собрало ядро, или по
    /// предложениям. `None` — игрок говорит по-русски или перевода нет.
    pub(super) fn translated(&self, words: &str) -> Option<String> {
        self.lang.say(words)
    }

    /// Слова игры на языке игрока и с подписями его кнопок. Чего нет в словаре — по-русски, как было.
    pub(super) fn tell(&self, words: &str) -> String {
        let Some(shown) = self.translated(words) else {
            return self.retell(words);
        };
        let lang = self.lang;
        let line = self
            .labels()
            .line_in(lang, words, &shown.replace("[E]", "E"));
        let is_russian = |words: &str| words.chars().any(|ch| matches!(ch, 'А'..='я' | 'Ё' | 'ё'));
        let told = self.device_swaps().iter();
        let told = told.map(|&(mouse, own)| (lang.text(mouse), lang.text(own)));
        let told = told.filter(|(mouse, own)| !is_russian(mouse) && !is_russian(own));
        told.fold(line, |line, (mouse, own)| line.replace(mouse, own))
    }

    /// В главе и на уроке световой мастерской подсказка всегда стоит под самой карточкой: над быстрым рядом её
    /// заслоняла бы плашка любой вещи по дороге.
    fn teaches(&self) -> bool {
        self.world.is_story() || self.world.help() == Help::Shown
    }

    /// Как сделать то, о чём карточка. Главное в этой строке — первое, и что не влезло,
    /// пропадает справа.
    pub(super) fn advice(&self) -> Option<String> {
        let card = self.now.card.as_ref().filter(|_| !self.teaches())?;
        let mut words = if card.title == "Кто отзовётся?" {
            self.seven_advice(&card.detail)
        } else if card.title == "Точка сбора" {
            self.seven_news(&card.detail)
                .unwrap_or_else(|| self.tell(&card.detail))
        } else {
            self.tell(&card.detail)
        };
        if self.needed().is_some() {
            words = [self.tell(TAKE), words].join(" · ");
        }
        let (room, rows) = match self.device {
            Device::Touch => (self.pad.belt.len() as i32 - 22, 2),
            Device::Keys | Device::Gamepad => (self.shape.size.0 - 40, 1),
        };
        while text::wrap(&words, text::fit(room)).len() > rows {
            let Some(end) = words.rfind(" · ") else {
                break;
            };
            words.truncate(end);
        }
        (!words.is_empty()).then_some(words)
    }

    // ------------------------------------------------------------------ КАРТОЧКА

    /// Обе строки карточки. Половину кадра она не займёт.
    pub(super) fn card_words(&self) -> Option<[String; 2]> {
        let card = self.now.card.as_ref()?;
        let room = self.shape.size.0 / 2 - self.shape.insets[0] - 6 - ICON - self.tab_wide();
        let caption = if card.desk.is_some() {
            self.tell(DESK)
        } else {
            self.card_caption(card)
        };
        let lines = [self.tell(&card.text), caption];
        Some(lines.map(|line| text::cut(&line, text::fit(room))))
    }

    /// Счёт и ради чего дело: «Груз 3/7 · Котолёт → «Снег»».
    fn card_caption(&self, card: &Card) -> String {
        let shown = |words: &str| self.translated(words).unwrap_or_else(|| words.into());
        let count = match card.need {
            0 | 1 => String::new(),
            need => format!("{} {}/{need}", shown(card.counter), card.have),
        };
        let parts = [count.trim().to_owned(), shown(&card.title)];
        let parts = parts.into_iter().filter(|part| !part.is_empty());
        parts.collect::<Vec<_>>().join(" · ")
    }

    /// Подсказка главы или урока, строками.
    pub(super) fn hint_rows(&self) -> Vec<String> {
        let card = self.now.card.as_ref().filter(|_| self.teaches());
        card.map_or(Vec::new(), |card| {
            text::wrap(&self.tell(&card.detail), HINT_LETTERS)
        })
    }

    /// Карточка стоит под полосками котика.
    pub(super) fn card_area(&self) -> Option<Area> {
        let wide = self.card_words()?.map(|line| text::width(&line, 1));
        let hint = self.hint_rows();
        let hinted = hint.iter().map(|row| text::width(row, 1)).max();
        let [left, top, ..] = self.shape.insets;
        let low = match () {
            // Полосок в письме нет: карточка встаёт на их место.
            () if self.world.is_letter() => 6,
            () if self.world.fatigue_on() => 62,
            () => 48,
        };
        let bars = if self.world.voyage.siege.fuels {
            BARS
        } else {
            0
        };
        let wide = (ICON + wide[0].max(wide[1]) + 4).max(hinted.unwrap_or(0) + 8);
        let wide = wide + self.tab_wide();
        let rows = hint.len() as i32;
        let hinted = if rows > 0 { rows * HINT + 3 } else { 0 };
        Some([left + 6, top + low, wide, TALL + bars + hinted])
    }

    pub(super) fn draw_now(&self, canvas: &mut Canvas) {
        let (Some(area), Some(words)) = (self.card_area(), self.card_words()) else {
            return;
        };
        // Крупный листок письма на телефоне ложится поверх карточки: пока его читают, её половинки не видно.
        if self.paper_area().is_some_and(|paper| crosses(area, paper)) {
            return;
        }
        let [x, y, wide, tall] = area;
        canvas.fill(rect(area), VEIL, (0, 0));
        canvas.border(x, y, wide, tall, title::BORDER);
        canvas.rect(x + 3, y + 3, 20, 20, PLATE_HI);
        match self.token() {
            Some(token) => self.draw_token(canvas, token, (x + 5, y + 5), 1),
            None => canvas.label(x + 8, y + 6, 2, "!", LIFE),
        }
        let [text, caption] = &words;
        // Одна строка встаёт посередине.
        let first = y + if caption.is_empty() { 10 } else { 5 };
        canvas.label(x + ICON, first, 1, text, LINE);
        canvas.label(x + ICON, y + 15, 1, caption, LIFE);
        let voyage = &self.world.voyage;
        let rocket = voyage.rocket.as_ref().filter(|_| voyage.siege.fuels);
        let bars = rocket.map(|rocket| [(rocket.fuel, TANK), (rocket.hp / 100., SHIELD)]);
        let mut under = y + TALL;
        for (row, (share, ink)) in (0..).zip(bars.into_iter().flatten()) {
            let (top, room) = (y + TALL + row * 4, wide - 6);
            canvas.rect(x + 3, top, room, 3, blend(0, LINE, 60));
            canvas.rect(x + 3, top, (share * f64::from(room)) as i32, 3, ink);
            under = y + TALL + BARS;
        }
        for (row, words) in (0..).zip(self.hint_rows()) {
            canvas.label(x + 5, under + row * HINT, 1, &words, HINT_INK);
        }
        self.draw_help(canvas);
    }

    // ------------------------------------------------------------------ ПОМОЩЬ

    /// Какую кнопку помощи световой мастерской поставить на карточку. `None` — учить нечему.
    fn help_tab(&self) -> Option<Help> {
        let help = self.world.help();
        (self.now.card.is_some() && help != Help::None).then_some(help)
    }

    fn tab_wide(&self) -> i32 {
        match self.help_tab() {
            Some(_) => TAB[usize::from(self.by_touch())],
            None => 0,
        }
    }

    /// Кнопка помощи у правого края карточки.
    pub(crate) fn help_area(&self) -> Option<Area> {
        self.help_tab()?;
        let ([x, y, wide, _], tab) = (self.card_area()?, self.tab_wide());
        Some([x + wide - tab, y, tab, TALL])
    }

    /// Нажали на «?» или «×» карточки: помощь включается или сворачивается, и карточка сразу о другом.
    /// `false` — мимо кнопки.
    pub fn press_help(&mut self, at: (i32, i32)) -> bool {
        let (Some(help), Some(area)) = (self.help_tab(), self.help_area()) else {
            return false;
        };
        // Палец промахивается вверх, вниз и вправо, а левее кнопки — уже сама карточка.
        let slop = if self.by_touch() { 6 } else { 0 };
        let hit = holds(grow(area, slop), at) && at.0 >= area[0];
        if hit {
            self.world.show_help(help == Help::Folded);
            self.now.card = self.world.now(self.by_touch());
        }
        hit
    }

    fn draw_help(&self, canvas: &mut Canvas) {
        let (Some(help), Some([x, y, wide, tall])) = (self.help_tab(), self.help_area()) else {
            return;
        };
        canvas.rect(x, y + 3, 1, tall - 6, title::BORDER);
        let (glyph, ink) = match help {
            Help::Shown => ("×", LINE),
            _ => ("?", LIFE),
        };
        let left = x + (wide - text::width(glyph, 2)) / 2 + 1;
        canvas.label(left, y + (tall - 14) / 2, 2, glyph, ink);
    }

    /// Нажали на карточку. `false` — мимо неё.
    pub fn press_card(&mut self, at: (i32, i32)) -> bool {
        let slop = if self.by_touch() { 6 } else { 0 };
        let hit = self
            .card_area()
            .is_some_and(|area| holds(grow(area, slop), at));
        if hit {
            self.read_card_again();
            self.follow_card();
        }
        hit
    }

    /// Показать, что нужно карточке: рецепт в рюкзаке, страницу тетради схем, строку на доске хозяйства или место,
    /// куда идти. Идти некуда, а зовёт она к истории — её страницу в журнале: там сказано подробнее. А нет и её —
    /// ответит лента: подсказку над быстрым рядом могла заслонить плашка. Просит карточка поставить вещь, которая
    /// лежит в рюкзаке, — котик берёт её в лапу, и место, если его видно, камера не двигает.
    pub fn follow_card(&mut self) {
        if !self.is_up() {
            return;
        }
        // Рюкзак полон, а нужное лежит на земле: лишнее, которое назвала карточка, котик бросает сам.
        let crammed = self
            .now
            .card
            .as_ref()
            .is_some_and(|card| card.spare.is_some());
        if let Some((slot, stack)) = self.world.spare().filter(|_| crammed) {
            self.ask(Command::ThrowFrom(Slot::Bag(slot), stack.count));
            return self.now.look_again();
        }
        let taken = self.needed();
        if let Some(item) = taken {
            self.ask(Command::Grab(item));
            let name = self.world.catalog.item_name(item).to_owned();
            self.say(&name);
        }
        let Some(card) = self.now.card.as_ref() else {
            return;
        };
        let is_seen = card.at.is_some_and(|at| self.seen_at(at).is_some());
        if taken.is_some() && is_seen {
            return;
        }
        if let Some(item) = card.make {
            self.open_recipe(item);
        } else if let Some(page) = card.scheme {
            self.open_scheme_page(page);
        } else if let Some(desk) = card.desk {
            self.open_desk(desk);
        } else if let Some(at) = card.at.filter(|_| self.indoors.is_none()) {
            self.now.look = Some((at, LOOK));
        } else if self.is_tale(&card.title) {
            self.open_tale();
        } else if let Some(words) = self.advice().filter(|_| taken.is_none()) {
            self.notify_shown(&words, None);
        }
    }

    /// Зовёт ли карточка с таким заголовком к истории.
    fn is_tale(&self, title: &str) -> bool {
        let acts = self.world.story_page();
        acts.iter().any(|act| act.title == title)
    }

    // ------------------------------------------------------------------ ДОРОГА

    /// Цель карточки. Из окна к ней не ведут, а из комнаты — к вещи этой же комнаты, к карте в кабине или к красной кнопке, или к
    /// двери, если дело ждёт на улице: раньше рамка в гостях пропадала, и зашедший по ошибке искал выход сам.
    pub(super) fn goal(&self) -> Option<Vec2> {
        let at = self.now.card.as_ref()?.at.filter(|_| !self.has_window())?;
        match self.indoors {
            Some(_) => self.world.goal_inside(at),
            None => Some(at),
        }
    }

    /// Где в кадре клетка с этой точкой мира. `None` — она у самого края, за ним, под вырезом или под кнопкой пульта.
    pub(super) fn seen_at(&self, at: Vec2) -> Option<(i32, i32)> {
        let (x, y) = self.place_of(cell_of(at));
        let side = self.grown(SIZE);
        let (wide, tall) = self.shape.size;
        let [west, north, east, south] = self.shape.insets.map(|side| side + INSIDE);
        let across = (west..=wide - east - side).contains(&x);
        let down = (north..=tall - south - side).contains(&y);
        let covered = || {
            let area = [x, y, side, side];
            self.by_touch() && !self.pad.leaves(area, |key| self.has_key(key))
        };
        (across && down && !covered()).then_some((x, y))
    }

    /// Что обводят рамкой: в кабине — саму красную кнопку или экран карты, а не пол, где у них стоит котик.
    pub(super) fn framed(&self) -> Option<Vec2> {
        let at = self.goal()?;
        let room = self.world.room().filter(|_| self.indoors.is_some());
        let thing = room.and_then(|room| room.thing_at(at));
        Some(at.offset(0., -thing.map_or(0., |thing| thing.kind.up())))
    }

    /// Рамка на клетке цели или стрелка к ней.
    pub(super) fn draw_way(&self, canvas: &mut Canvas) {
        let Some(at) = self.framed() else {
            return;
        };
        if let Some((x, y)) = self.seen_at(at) {
            if (self.world.clock.seconds * 4.) as i64 % 2 == 0 {
                let side = self.grown(SIZE);
                canvas.frame(x - 1, y - 1, side + 2, CHOSEN);
                canvas.frame(x - 2, y - 2, side + 4, CHOSEN);
            }
        } else if let Some(way) = self.way(at) {
            self.draw_sign(canvas, &way);
        }
    }

    fn way(&self, at: Vec2) -> Option<Way> {
        let (from, to) = (cell_of(self.world.hero.position), cell_of(at));
        let steps = ((from.0 - to.0).abs() + (from.1 - to.1).abs()).to_string();
        let pictured = if self.token().is_some() { 26 } else { 8 };
        let across = text::width(&steps, 1) + pictured;
        let (area, side) = self.sign_place(at, (across, SIGN), None)?;
        Some(Way { area, side, steps })
    }

    /// Где стоит стрелка карточки, если она сейчас видна.
    pub(super) fn card_way(&self) -> Option<Area> {
        let at = self.goal().filter(|&at| self.seen_at(at).is_none())?;
        self.way(at).map(|way| way.area)
    }

    /// Место для стрелки у края кадра в той стороне, где эта точка мира, и сама сторона. Плашек,
    /// кнопок и занятого места `taken` стрелка не закрывает.
    pub(super) fn sign_place(
        &self,
        at: Vec2,
        (across, down): (i32, i32),
        taken: Option<Area>,
    ) -> Option<(Area, Vec2)> {
        let (wide, tall) = self.shape.size;
        let middle = Vec2::new((wide / 2).into(), (tall / 2).into());
        let away = (at - self.under((0, 0))) * self.scale() - middle;
        if away.length() < 1. {
            return None;
        }
        let side = away / away.length();
        // Точка у края кадра в той стороне, где цель.
        let reach = |half: f64, part: f64| (half - f64::from(EDGE)) / part.abs().max(0.001);
        let reach = reach(middle.x(), side.x()).min(reach(middle.y(), side.y()));
        let tip = middle + side * reach;
        let [low_x, low_y, high_x, high_y] = self.shape.insets;
        let fit = |at: f64, size: i32, low: i32, high: i32| {
            (at.round() as i32 - size / 2).clamp(low + 4, high - 4 - size)
        };
        let area = [
            fit(tip.x(), across, low_x, wide - high_x),
            fit(tip.y(), down, low_y, tall - high_y),
            across,
            down,
        ];
        let mut panels = self.panels();
        panels.extend(taken);
        // Какие кнопки на экране, одинаково для всех мест, которые примерим.
        let keys = Key::ALL.map(|key| (key, self.by_touch() && self.has_key(key)));
        let busy = |area: Area| {
            let near = grow(area, 2);
            let clear = !panels.iter().any(|&panel| crosses(near, panel));
            !clear || self.by_touch() && !self.pad.leaves(near, |key| keys.contains(&(key, true)))
        };
        let area = settle(area, side, self.shape.insets, self.shape.size, busy);
        Some((area, side))
    }

    /// Картинка дела, если она у него есть.
    fn token(&self) -> Option<Token> {
        self.now.card.as_ref().and_then(Card::token)
    }

    /// Она сама: левым верхним углом сюда, клетка — `side` точек. Такая же стоит у этого дела в журнале.
    pub(super) fn draw_token(
        &self,
        canvas: &mut Canvas,
        token: Token,
        (x, y): (i32, i32),
        side: i32,
    ) {
        let (corner, scale) = (Vec2::new(x.into(), y.into()), side as f32);
        let mut sketch = canvas::Canvas::default();
        match token {
            Token::Item(item) => {
                return self.draw_icon(canvas, item, (x, y), Picto::CELLS * side);
            }
            Token::Letter(envelope) => sketch.aside(corner, |sketch| {
                sketch.enlarged(scale, |sketch| envelope.icon(sketch));
            }),
            Token::Picto(picto) => picto.draw(&mut sketch, corner, scale),
        }
        canvas.sketch(&sketch.list);
    }

    /// Картинка цели, сколько до неё шагов, и носик с её стороны.
    fn draw_sign(&self, canvas: &mut Canvas, way: &Way) {
        let [x, y, wide, tall] = way.area;
        let nose = |from: i32, size: i32, side: f64| {
            let half = f64::from(size) / 2.;
            (f64::from(from) + half + side * (half + 1.)).round() as i32 - 2
        };
        let (u, v) = (nose(x, wide, way.side.x()), nose(y, tall, way.side.y()));
        canvas.fill(rect(way.area), VEIL, (0, 0));
        canvas.border(x, y, wide, tall, CHOSEN);
        canvas.rect(u, v, 4, 4, CHOSEN);
        let token = self.token();
        if let Some(token) = token {
            self.draw_token(canvas, token, (x + 3, y + 2), 1);
        }
        let left = x + if token.is_some() { 22 } else { 5 };
        canvas.label(left, y + 7, 1, &way.steps, LINE);
    }
}

/// Где встать стрелке к цели в стороне `side`. Плашек и кнопок она не закрывает: ищет место вдоль бокового края и по дороге
/// к середине кадра и встаёт там, откуда меньше обманет, в какой стороне цель. В Godot (`_arrow_place`) цель над самой
/// головой уводила её к левому краю — и туда же шёл игрок.
fn settle(
    area: Area,
    side: Vec2,
    [left, top, right, bottom]: [i32; 4],
    (wide, tall): (i32, i32),
    busy: impl Fn(Area) -> bool,
) -> Area {
    if !busy(area) {
        return area;
    }
    let [x, y, across, down] = area;
    let from_middle = |[x, y, ..]: Area| {
        let at = |from: i32, size: i32, whole: i32| f64::from(from * 2 + size - whole) / 2.;
        Vec2::new(at(x, across, wide), at(y, down, tall))
    };
    // На сколько градусов это место в стороне от цели.
    let turn = |area: Area| {
        let at = from_middle(area);
        let way = (at.x() * side.x() + at.y() * side.y()) / at.length().max(1.);
        way.clamp(-1., 1.).acos().to_degrees()
    };
    let edge = if side.x() <= 0. {
        left + 4
    } else {
        wide - right - 4 - across
    };
    let rows = (top + 4..=tall - bottom - 4 - down).step_by(NUDGE as usize);
    let beside = rows
        .map(|y| [edge, y, across, down])
        .map(|area| (area, turn(area)));
    // Ближе к середине — ближе к котику: там стрелка мешает смотреть под лапы.
    let inwards = (1..=2 * TRIES).map(|step| {
        let back = |from: i32, side: f64| from - (side * f64::from(step * NUDGE)).round() as i32;
        let area = [back(x, side.x()), back(y, side.y()), across, down];
        (area, turn(area) + f64::from(step * NUDGE) * NEARER)
    });
    let inwards = inwards.take_while(|(area, _)| from_middle(*area).length() >= CLEAR);
    let free = beside.chain(inwards).filter(|(area, _)| !busy(*area));
    let best = free.min_by(|(_, a), (_, b)| a.total_cmp(b));
    best.map_or(area, |(area, _)| area)
}

#[cfg(test)]
pub(super) mod tests {
    use super::{
        super::{
            letters,
            tests::{live, terrace},
            Tool,
        },
        *,
    };
    use crate::{screen::Screen, Action};
    use mur_glitch_core::{
        body::center, craft::Line, drops::Drop, inventory::Stack, terrain::Biome, world::KnockStage,
    };

    pub(in crate::scene) fn task(at: Option<Vec2>) -> Card {
        Card {
            text: "Неси груз на склад".into(),
            title: "Котолёт → «Костяной край»".into(),
            detail: "Открой доску · Медный слиток ×12 · Бревно ×30 · Стекло ×8".into(),
            counter: "Груз",
            have: 3,
            need: 7,
            icon: Item::STORAGE,
            letter: None,
            picto: None,
            at,
            make: None,
            paw: None,
            send: false,
            aim: None,
            desk: None,
            scheme: None,
            spare: None,
        }
    }

    /// Монитор, телефоны с вырезом и без, мелкие и плотные, планшет.
    pub(in crate::scene) fn screens() -> Vec<Scene> {
        let phones = [
            ((2400, 1080), 420, [96, 0, 0, 0]),
            ((2400, 1080), 420, [0, 0, 96, 0]),
            ((1920, 1080), 480, [0; 4]),
            ((1280, 720), 320, [0; 4]),
            ((3088, 1440), 640, [0, 0, 120, 60]),
            ((2048, 1536), 264, [0; 4]),
        ];
        let phones = phones.map(|(size, dpi, insets)| Screen { size, dpi, insets });
        let phones = phones.into_iter().map(|screen| (screen, Device::Touch));
        let all = [(Screen::default(), Device::Keys)]
            .into_iter()
            .chain(phones);
        let fitted = all.map(|(screen, device)| {
            let mut scene = terrace();
            scene.fit(screen.frame(), device);
            scene
        });
        fitted.collect()
    }

    #[test]
    fn card_leaves_the_map_the_clock_and_every_key_alone() {
        for mut scene in screens() {
            scene.now.card = Some(task(None));
            let area = scene.card_area().unwrap();
            let shape = scene.shape;
            assert!(!crosses(area, scene.map_area()), "{shape:?}: карта");
            assert!(
                scene.pad.leaves(area, |_| true),
                "{shape:?}: пульт, {area:?}"
            );
            let bottom = area[1] + area[3];
            assert!(area[0] + area[2] <= shape.size.0 / 2 && bottom < shape.size.1 / 2);

            // На плашке — начало того, как это сделать, но не весь список.
            let (lines, is_button) = scene.plate_words().unwrap();
            assert!(lines[0].starts_with("Открой доску") && !is_button);
            let (plate, rows) = scene.plate().unwrap();
            assert!(rows.len() <= 2 && plate[0] >= 0, "{shape:?}: {rows:?}");
        }
    }

    /// «?» у правого края карточки включает помощь световой мастерской, «×» на том же месте её
    /// сворачивает. Кнопка не задевает ни карту, ни пульт, и левее неё — уже сама карточка.
    #[test]
    fn the_question_mark_on_the_card_turns_the_workshop_help_on_and_off() {
        for mut scene in screens() {
            live(&mut scene, 0.3);
            let shape = scene.shape;
            assert_eq!(scene.world.help(), Help::Folded, "{shape:?}");
            let [x, y, wide, tall] = scene.help_area().unwrap();
            let card = scene.card_area().unwrap();
            assert_eq!(
                x + wide,
                card[0] + card[2],
                "{shape:?}: у правого края карточки"
            );
            assert!(
                !crosses([x, y, wide, tall], scene.map_area()),
                "{shape:?}: карта"
            );
            assert!(
                scene.pad.leaves([x, y, wide, tall], |_| true),
                "{shape:?}: пульт"
            );
            assert!(!scene.press_help((x - 2, y + tall / 2)), "левее — карточка");
            assert!(scene.press_help((x + wide / 2, y + tall / 2)));
            assert_eq!(scene.world.help(), Help::Shown);
            let guide = scene.now.card.clone().unwrap();
            assert_eq!(guide.title, "Световая мастерская", "{shape:?}");
            assert!(scene.card_words().unwrap()[1].starts_with("Шаг "));
            // Как сделать шаг, написано под карточкой: над быстрым рядом слова заслоняла плашка терминала.
            assert!(!scene.hint_rows().is_empty() && scene.advice().is_none());
            let card = scene.card_area().unwrap();
            assert!(scene.pad.leaves(card, |_| true), "{shape:?}: {card:?}");
            let [x, y, wide, tall] = scene.help_area().unwrap();
            assert!(scene.press_help((x + wide - 1, y + tall / 2)));
            assert_eq!(scene.world.help(), Help::Folded);
            let usual = scene.now.card.as_ref().unwrap();
            assert_ne!(usual.title, "Световая мастерская");
        }
    }

    /// Всё, что может сказать помощь световой мастерской, есть на каждом языке игры.
    #[test]
    fn the_workshop_help_speaks_every_language() {
        let said = [
            "Тапни рамку — котик поставит сам",
            "Щёлкни рамку правой кнопкой мыши",
            "Сделай панель",
            "Поставь панель у лагеря",
            "Сделай дверь",
            "Поставь дверь",
            "Сделай споровую грядку",
            "Открой рецепт на карточке",
            "Поставь грядку",
            "Подведи белый луч",
            "Нет белого луча",
            "Ночь: свет гаснет",
            "Луч перекрыт: стена (12, 34)",
            "Выход полон — забери",
            "Почини камнем или хламом",
            "Сделай коллектор",
            "Поставь коллектор у грядки",
            "На уровне грядки, под открытым небом",
            "Над грядкой, под открытым небом",
            "Почини коллектор",
            "Открой небо над коллектором",
            "Убери крышу над коллектором",
            "Поставь коллектор на уровне грядки",
            "Оставь прямой проход для луча",
            "Поверни коллектор к грядке",
            "Тапай коллектор, пока луч не ляжет на грядку",
            "Правая кнопка мыши по коллектору",
            "Проверь путь от коллектора до грядки",
            "Дождись первого волокна",
            "Грядка растёт под белым лучом",
            "Забери волокно",
            "Забери волокно: [E] у грядки",
            "Тапни грядку — волокно ляжет в рюкзак",
            "Поверни грядку",
            "Выход упёрся в стену. Тапай грядку, пока он не освободится",
            "Выход упёрся в стену. Щёлкай грядку правой кнопкой мыши, пока он не освободится",
            "Сделай сундук",
            "Поставь сундук у выхода",
            "Поставь панели над грядкой",
            "Панели: 2 из 6. Над коллектором — небо",
            "Захлопни дверь",
            "Открытая дверь тени не держит",
            "Закрой комнату дверью",
            WORKSHOP_DONE,
            "Почини после налёта",
            "Почини участок: дождись суток",
            "Почини: камень или хлам на устройство",
            "Световая мастерская",
            "Шаг",
            "Подсказка свёрнута, стройка подождёт. Вернуть — «?» у цели.",
        ];
        speaks_every_language(&said);
    }

    /// Где копать камень и песок и куда сложить лишнее, понимают и те, кто не читает по-русски.
    #[test]
    fn the_card_tells_where_to_dig_in_every_language() {
        speaks_every_language(&[
            "Копай, где рамка · Красная дуга: её луч зажигает дуги ядра",
            "Иди по стрелке и копай",
            "Песок 0/24 · Песок под травой — иди по стрелке · собрано 4/7",
            "Песок прямо под тобой — копай вниз",
            "Освободи место в рюкзаке",
            "Рюкзак полон: сложи лишнее в этот сундук",
            "Рюкзак полон: сложи лишнее в сундук · кнопка «Сложить всё»",
        ]);
    }

    /// Отсчёт идёт, а котик уже в кабине: карточка никуда не ведёт, и это понятно всем.
    #[test]
    fn the_card_counts_down_in_every_language() {
        speaks_every_language(&["Отсчёт: 7…", "Держись крепче — летим!"]);
    }

    #[test]
    fn the_card_bakes_pies_in_every_language() {
        speaks_every_language(&[
            "Собери припасы · Вишнёвый пирог",
            "Печка: колосок 0/3 · Срезать колоски · Бабушка Мурлыка · Поручения 1/5",
            "Печка: глина 0/8 · Копай: глина, лишайник, лишайниковая кочка · Бабушка Мурлыка · Поручения 1/5",
            "Сделай лапками: печка ×1 · Бабушка Мурлыка · Поручения 1/5",
            "Поставь печку у базы",
            "Печёт пироги, хлеб, печенье и блинчики — что в лапе, то и печёт. E — в печку",
            "Почини печку",
            "Почини камнем или хламом",
            "Положи припасы в печку",
            "Всё нужное само уйдёт из рюкзака",
            "Печка печёт — подожди",
            "Готовое ляжет в сундук у печки или рядом",
            "Возьми из сундука · Вишнёвый пирог",
            "Колосок 7/9 · Колоски ещё зреют · Подожди рядом · Бабушка Мурлыка · Поручения 1/5",
            "Пыхтуны ещё не снесли яйцо · Подожди рядом",
            "Плоды ещё зреют · Подожди рядом",
            "Сок ещё набегает · Подожди рядом",
            "Коровка ещё не нагуляла молока · Подожди рядом",
            "Грибы ещё не выросли · Подожди рядом",
        ]);
    }

    /// Каждый шаг к заданию мира дня: первые слова сверяет title/daily.rs, а тут остальные.
    #[test]
    fn the_card_leads_to_the_task_of_the_day_in_every_language() {
        speaks_every_language(&[
            "Задание дня",
            "Дождись рассвета",
            "Сюда тени не войдут",
            "Держись у огня",
            "Тени боятся света",
            "Посади семечко",
            "Где рамка, там оно взойдёт",
            "Вверх по лиане · Прыгай и держи W: окно, скат, труба",
            "Скоро придут тени",
            "Встреть их у лагеря",
            "Выйди к теням",
            "Они бродят снаружи",
            "Рассей тень",
            "Щёлкай по ней — бей лапой",
            "Дождись теней у лагеря",
            "Они придут сами",
            "Забери котёнка",
            "Он ждёт там, где слез",
            "Отнеси котёнка домой",
            "Хозяин ждёт у дома",
            "Ступеньками: так легче вернуться",
            "Сперва вбок, по стрелке: там безопасно",
            "Угости Большого Мура",
            "Он сердится: дай ему вишню или яблоко",
            "Найди секретик в комнате",
            "Он блестит: подойди и нажми E",
            "Песок 0/14 · Песок под травой — иди по стрелке · Для стола с печатью в ратуше",
            "Отнеси в ратушу · Стекло ×9",
            "Отдай у стола с печатью",
        ]);
    }

    /// W и E называют так, как они зовутся на этом устройстве.
    #[test]
    fn the_task_of_the_day_names_the_keys_of_the_device() {
        let mut scene = screens().pop().unwrap();
        assert_eq!(
            scene.tell("Прыгай и держи W: окно, скат, труба"),
            "Прыгай и веди джойстик вверх: окно, скат, труба"
        );
        assert_eq!(
            scene.tell("Щёлкай по ней — бей лапой"),
            "Тапай по ней — бей лапой"
        );
        scene.device = Device::Gamepad;
        assert_eq!(
            scene.tell("Он блестит: подойди и нажми E"),
            "Он блестит: подойди и нажми X"
        );
        assert_eq!(scene.tell("Щёлкай по ней — бей лапой"), "Бей лапой: RT");
    }

    /// Полный рюкзак, край без деревьев и ядро, у которого не встать второй горелке.
    #[test]
    fn the_card_gets_out_of_tight_places_in_every_language() {
        speaks_every_language(&[
            "Нажми на карточку — котик бросит лишнее: Камень ×7",
            "Перенеси ядро",
            "Жёлтая дуга: рядом тесно для горелки — забери ядро и поставь, где свободно",
            "Дерево ещё растёт · Подожди рядом",
            "Деревьев не осталось · Посади семечко",
            "Посади семечко",
            "Деревьев не осталось: из него вырастет новое",
            "Вниз по лиане · Деревьев не осталось · Новые взойдут на рассвете",
        ]);
    }

    fn speaks_every_language(said: &[&str]) {
        let russian = |words: &str| words.chars().any(|ch| matches!(ch, 'А'..='я' | 'Ё' | 'ё'));
        for code in ["en", "es", "pt", "id", "tr"] {
            let lang = crate::tr::Lang::from_code(code);
            for words in said {
                let shown = lang.say(words);
                assert!(
                    shown.as_deref().is_some_and(|shown| !russian(shown)),
                    "{code}: {words} → {shown:?}"
                );
            }
        }
    }

    #[test]
    fn arrow_stays_at_the_edge_and_covers_nothing() {
        for mut scene in screens() {
            scene.now.card = Some(task(None));
            for turn in 0..48 {
                let (up, along) = (f64::from(turn) / 48. * std::f64::consts::TAU).sin_cos();
                let at = scene.world.hero.position.offset(along * 3000., up * 3000.);
                let Way { area, steps, .. } = scene.way(at).unwrap();
                let shape = scene.shape;
                let clear = !scene.panels().iter().any(|&panel| crosses(area, panel));
                assert!(clear, "{shape:?}, поворот {turn}: {area:?}");
                let own = |key| scene.has_key(key);
                assert!(
                    !scene.by_touch() || scene.pad.leaves(area, own),
                    "{shape:?} {turn}"
                );
                let [x, y, wide, tall] = area;
                assert!(x >= 0 && y >= 0 && x + wide <= shape.size.0 && y + tall <= shape.size.1);
                let far = steps.parse::<i32>().unwrap();
                assert!((187..=266).contains(&far), "{far}");
            }
        }
    }

    /// Цель над самой головой или прямо под лапами: стрелка встаёт над котиком или под ним. У бокового края она звала бы
    /// не туда.
    #[test]
    fn a_goal_overhead_gets_its_arrow_overhead() {
        for mut scene in screens() {
            scene.now.card = Some(task(None));
            let (hero, shape) = (scene.world.hero.position, scene.shape);
            for down in [-1., 1.] {
                let at = hero.offset(20., down * 3000.);
                let Way { area, .. } = scene.way(at).unwrap();
                let [x, y, wide, tall] = area;
                let aside = x + wide / 2 - shape.size.0 / 2;
                let away = f64::from(y + tall / 2 - shape.size.1 / 2) * down;
                assert!(aside.abs() < 12 && away >= 40., "{shape:?}: {area:?}");
            }
        }
    }

    #[test]
    fn goal_under_the_notch_gets_an_arrow() {
        for scene in screens() {
            let (corner, (wide, tall)) = (scene.corner(), scene.shape.size);
            let point = |x: i32, y: i32| Vec2::new((corner.0 + x).into(), (corner.1 + y).into());
            let [west, _, east, _] = scene.shape.insets;
            assert!(scene.seen_at(point(wide / 2, tall / 2)).is_some());
            for x in [west + 4, wide - east - 4] {
                assert_eq!(scene.seen_at(point(x, tall / 2)), None, "{:?}", scene.shape);
            }
        }
    }

    #[test]
    fn pressing_the_card_shows_the_goal_and_the_camera_comes_back() {
        let mut scene = terrace();
        let hero = scene.world.hero.position;
        scene.now.card = Some(task(Some(hero.offset(900., 0.))));
        scene.now.wait = 60.;
        assert!(!scene.press_card((320, 180)), "мимо карточки");
        let [x, y, ..] = scene.card_area().unwrap();
        let home = scene.camera.0;
        assert!(scene.press_card((x + 9, y + 9)));
        live(&mut scene, 1.5);
        assert!(scene.camera.0 - home > 800., "камера ушла к цели");
        assert_eq!(scene.world.hero.position.x, hero.x, "а котик стоит");
        live(&mut scene, 2.);
        assert!((scene.camera.0 - home).abs() < 2.);

        // Открыли окно — камера сразу идёт обратно.
        scene.press_card((x + 9, y + 9));
        scene.choose(Action::Bag);
        live(&mut scene, 0.1);
        assert!(scene.now.look.is_none());
    }

    /// Росток лежит в глубине рюкзака. Нажали на карточку — он в лапе, и палец сразу готов сажать. Захотел копать —
    /// копает: карточка не спорит. А место рядом, и камера остаётся на котике.
    #[test]
    fn pressing_the_card_puts_the_thing_in_the_paw() {
        for device in [Device::Keys, Device::Touch] {
            let mut scene = terrace();
            let screen = Screen {
                size: (2400, 1080),
                dpi: 420,
                insets: [0; 4],
            };
            scene.fit(screen.frame(), device);
            let deep = scene.world.bag.open() - 1;
            scene.world.bag.slots[0] = Stack::new(Item::STONE, 5);
            scene.world.bag.slots[deep] = Stack::new(Item::LIGHT_BUD, 1);
            scene.world.bag.selected = 0;
            scene.world.knock.stage = KnockStage::Done;
            live(&mut scene, 0.3);
            let card = scene.now.card.clone().unwrap();
            assert_eq!(card.text, "Посади росток света");
            assert!(scene.advice().unwrap().starts_with(TAKE), "{device:?}");
            assert!(scene.tool == Tool::Dig);

            let near = scene.world.hero.position.offset(32., 0.);
            scene.now.card = Some(Card {
                at: Some(near),
                ..card
            });
            scene.follow_card();
            assert_eq!(scene.world.bag.selected_stack().item, Item::LIGHT_BUD);
            assert!(scene.now.look.is_none(), "место и так видно");
            assert!(!scene.advice().unwrap().contains(TAKE));
            live(&mut scene, 0.3);
            assert_eq!(scene.tool == Tool::Build, device == Device::Touch);

            scene.tool = Tool::Dig;
            live(&mut scene, 0.6);
            assert!(scene.tool == Tool::Dig, "{device:?}");

            // Вещь уже в лапе — карточка, как и раньше, показывает место.
            scene.follow_card();
            assert!(scene.now.look.is_some());
        }
    }

    /// Рюкзак полон, а брёвна лежат рядом: карточка называет лишнее, и нажатие на неё само его бросает.
    #[test]
    fn pressing_a_crammed_card_throws_the_spare_away() {
        for device in [Device::Keys, Device::Touch, Device::Gamepad] {
            let mut scene = terrace();
            scene.fit(
                Screen {
                    size: (1280, 720),
                    dpi: 96,
                    insets: [0; 4],
                }
                .frame(),
                device,
            );
            scene.world.bag.slots.fill(Stack::new(Item::COOKIE, 99));
            scene.world.bag.slots[4] = Stack::new(Item::CLAY, 99);
            scene.world.bag.slots[5] = Stack::new(Item::CLAY, 7);
            let logs = scene.world.hero.position.offset(40., 0.);
            let logs = Drop::new(Stack::new(Item::LOG, 3), logs);
            scene.world.drops.restore(logs);
            live(&mut scene, 0.3);
            let card = scene.now.card.clone().unwrap();
            assert_eq!(card.text, "Освободи место в рюкзаке");
            let how = scene.advice().unwrap();
            assert!(
                how.ends_with("котик бросит лишнее: Глина ×7"),
                "{device:?}: {how}"
            );
            assert_eq!(how.contains("Back"), device == Device::Gamepad);
            scene.follow_card();
            live(&mut scene, 1.5);
            let count = |item| scene.world.bag.count_of(item);
            assert_eq!((count(Item::CLAY), count(Item::LOG)), (99, 3), "{device:?}");
        }
    }

    /// У вишни стоит житель, а карточка зовёт за вишнями: E трясёт дерево. Без карточки или с мышью на самом жителе — разговор.
    #[test]
    fn the_key_shakes_the_tree_the_card_asks_for() {
        use crate::{Action, Press};
        use mur_glitch_core::{world::Deed, worldgen::PlantKind};

        let mut scene = terrace();
        let paws = scene.world.hero.position;
        let root = paws.offset(12., 11.);
        let is_ripe = |plant: &&mut mur_glitch_core::world::Plant| {
            plant.kind == PlantKind::Sakura && plant.fruit > 0 && !plant.anchor
        };
        let sakura = scene.world.plants.iter_mut().find(is_ripe).unwrap();
        sakura.root = root;
        scene.world.villagers[0].body.at = paws.offset(-4., 0.);
        scene.fit(scene.shape, Device::Touch);
        scene.now.look_later();
        scene.now.card = None;
        let deed = |scene: &Scene| scene.target().map(|target| target.deed);
        assert_eq!(deed(&scene), Some(Deed::Talk), "карточка о другом");
        let card = Card {
            text: "Собери припасы · Вишня".into(),
            icon: Item::CHERRY,
            detail: "Потряси сакуру".into(),
            ..task(Some(root.offset(0., -10.)))
        };
        scene.now.card = Some(card);
        assert_eq!(deed(&scene), Some(Deed::Pick));
        assert!(scene.pickable().is_some() && scene.companion().is_none());
        for _ in 0..90 {
            scene.now.look_later();
            scene.step(|action| action == Action::Use, Press::default());
        }
        assert!(
            scene.world.bag.count_of(Item::CHERRY) > 0,
            "вишни в рюкзаке"
        );
    }

    /// Ради брёвен дерево рубят: у ствола E остаётся жителю.
    #[test]
    fn the_key_leaves_the_villager_alone_when_the_card_wants_wood() {
        let scene = terrace();
        let mut plants = scene.world.plants.iter();
        let is_ripe = |plant: &&mur_glitch_core::world::Plant| plant.fruit > 0;
        let trunk = plants.find(is_ripe).unwrap().root.offset(0., -10.);
        let card = Card {
            text: "Собери груз · Бревно".into(),
            icon: Item::LOG,
            detail: "Сруби дерево и подбери брёвна".into(),
            ..task(Some(trunk))
        };
        assert_eq!(scene.world.asked_fruit(&card), None);
        let raw = Card {
            icon: Item::STALL,
            detail: "Бревно 2/6 · Сруби дерево".into(),
            ..card
        };
        assert_eq!(scene.world.asked_fruit(&raw), None);
    }

    /// Правая кнопка мыши в рамке карточки сама берёт в лапу вещь, о которой та просит, а мимо рамки ставит то, что в лапе.
    #[test]
    fn a_right_click_in_the_frame_takes_the_thing_itself() {
        let mut scene = terrace();
        let deep = scene.world.bag.open() - 1;
        scene.world.bag.slots[0] = Stack::new(Item::STONE, 5);
        scene.world.bag.slots[deep] = Stack::new(Item::CHEST, 1);
        scene.world.bag.selected = 0;
        let near = center(cell_of(scene.world.hero.position.offset(32., 0.)));
        scene.now.card = Some(Card {
            text: "Поставь сундук у доски".into(),
            paw: Some(Item::CHEST),
            ..task(Some(near))
        });
        scene.now.wait = 60.;
        let beside = scene.seen_at(near.offset(-64., 0.)).unwrap();
        assert!(!scene.click((beside.0 + 4, beside.1 + 4), true));
        assert_eq!(scene.world.bag.selected_stack().item, Item::STONE);
        let frame = scene.seen_at(near).unwrap();
        assert!(
            !scene.click((frame.0 + 4, frame.1 + 4), true),
            "дальше — дело лап"
        );
        assert_eq!(scene.world.bag.selected_stack().item, Item::CHEST);
    }

    /// Уголь не ставят: лёг он в лапу — палец уже не строит, и тап по горелке её топит, а не поворачивает.
    #[test]
    fn coal_in_the_paw_leaves_the_finger_free_to_press() {
        let mut scene = screens().pop().unwrap();
        assert!(scene.by_touch());
        scene.world.bag.slots[0] = Stack::new(Item::COAL, 3);
        scene.world.bag.slots[1] = Stack::EMPTY;
        scene.now.card = Some(Card {
            paw: Some(Item::COAL),
            ..task(None)
        });
        (scene.tool, scene.world.bag.selected) = (Tool::Build, 1);
        scene.ready_paw();
        assert!(scene.tool == Tool::Build);
        scene.world.bag.selected = 0;
        scene.ready_paw();
        assert!(scene.tool == Tool::Dig);
    }

    /// Карточка зовёт к истории, а идти пока некуда: нажали — открылась её страница в журнале.
    #[test]
    fn a_story_card_with_nowhere_to_go_opens_the_journal() {
        let mut scene = terrace();
        scene.now.card = Some(task(None));
        scene.follow_card();
        assert!(!scene.has_window(), "этот груз не об истории");
        // Идти некуда — нажатие всё равно не пропадает: лента повторяет, как это сделать.
        let mut notes = scene.notes.notes().iter();
        assert!(notes.any(|note| note.original().starts_with("Открой доску")));
        scene.now.card = Some(Card {
            title: "Кто стучит?".into(),
            ..task(None)
        });
        scene.follow_card();
        assert!(scene.journal.is_some());
    }

    #[test]
    fn a_recipe_card_opens_the_bag_on_that_recipe() {
        let mut scene = terrace();
        scene.world.give_kit();
        let board = Item::STORAGE;
        for item in [
            Item::LOG,
            Item::COPPER_INGOT,
            Item::STONE,
            Item::CLAY,
            Item::COAL,
        ] {
            scene
                .world
                .bag
                .add(&scene.world.catalog, Stack::new(item, 9));
        }
        scene.world.voyage.visited = Biome::ALL[..2].to_vec();
        scene.world.set_course(Biome::Snow);
        live(&mut scene, 0.3);
        let card = scene.now.card.clone().unwrap();
        assert_eq!(
            (card.text.as_str(), card.make),
            ("Сделай доску склада", Some(board))
        );
        assert_eq!(scene.goals(), [board]);
        scene.follow_card();
        assert!(scene.has_window());
        let first = |scene: &Scene| scene.listed()[0].output(&scene.world.catalog).0;
        assert_eq!(first(&scene), board, "рецепт цели — первый в списке");
        let line = scene.listed()[0];
        assert!(matches!(line, Line::Recipe(_)));

        // Сделали доску — карточка зовёт её ставить, а рецепт больше не цель.
        scene.world.craft(line).unwrap();
        live(&mut scene, 0.3);
        assert_eq!(scene.now.card.clone().unwrap().text, "Поставь доску склада");
        assert!(scene.goals().is_empty());
        scene.close_window();
        scene.open_window(None);
        assert_ne!(first(&scene), board);
    }

    #[test]
    fn statue_card_leads_from_the_recipe_to_the_placed_pedestal() {
        use mur_glitch_core::{world::Purse, worldgen::Cell};

        let press = |scene: &mut Scene| {
            let [x, y, w, h] = scene.card_area().unwrap();
            assert!(scene.press_card((x + w / 2, y + h / 2)));
        };
        for device in [Device::Keys, Device::Touch] {
            let mut scene = terrace();
            scene.fit(scene.shape, device);
            let world = &mut scene.world;
            let purse = Purse {
                fish: Some(80),
                ..Purse::default()
            };
            world.take_purse(purse, 7);
            world.clock.time = 0.3;
            for (item, count) in [(Item::STONE, 8), (Item::COPPER_INGOT, 2)] {
                world.bag.add(&world.catalog, Stack::new(item, count));
            }
            // Днём через минуту карточка сама предлагает потратить рыбок.
            live(&mut scene, 0.3);
            scene.world.clock.seconds += 61.;
            live(&mut scene, 0.3);
            assert_eq!(
                scene.card_words().unwrap(),
                ["Сделай памятник", "Рыбок хватает на памятник"]
            );
            assert_eq!(scene.goals(), [Item::STATUE]);
            assert_eq!(scene.advice().unwrap(), "Открой рецепт на карточке");
            scene.play_with(Device::Gamepad);
            assert_eq!(scene.advice().unwrap(), "Back - открыть рецепт");
            scene.play_with(device);
            press(&mut scene);
            assert!(scene.has_window());
            assert_eq!(
                scene.listed()[0].output(&scene.world.catalog).0,
                Item::STATUE
            );

            // Точка первой строки в обоих окнах. Палец ещё может начать прокрутку.
            let (left, top) = scene.shape.stage();
            scene.press_window((left + 350, top + 92), false, false);
            if scene.by_touch() {
                assert_eq!(scene.world.bag.count_of(Item::STATUE), 0);
                scene.release_window();
            }
            assert_eq!(scene.world.bag.count_of(Item::STATUE), 1);
            scene.close_window();
            live(&mut scene, 0.3);
            assert_eq!(scene.card_words().unwrap()[0], "Поставь памятник у базы");
            assert!(scene.goals().is_empty());

            // Отошли от постамента. Стрелка ведёт к нему, не к базе и не к новому рецепту.
            let cell = Cell { x: 102, y: 13 };
            scene.world.bag.hold(Item::STATUE);
            scene.world.build_held(cell).unwrap();
            scene.world.hero.position = center((66, 13)).offset(0., -3.);
            live(&mut scene, 1.);
            let at = center((cell.x, cell.y));
            assert_eq!(
                scene.card_words().unwrap(),
                ["Отлей памятник", "Памятник тебе"]
            );
            assert_eq!(scene.now.card.as_ref().unwrap().icon, Item::STATUE);
            assert_eq!(scene.goal(), Some(at));
            assert!(scene.goals().is_empty());
            assert!(scene.card_way().is_some());
            press(&mut scene);
            assert!(!scene.has_window());
            assert_eq!(scene.focus(), at);
            live(&mut scene, 1.);
            assert!(scene.seen_at(at).is_some());
            assert!(scene.card_way().is_none());
        }
    }

    #[test]
    fn a_letter_card_and_its_arrow_carry_an_envelope() {
        // Печать на конверте — девять точек.
        const SEAL: u32 = 0xffe0483e;
        for mut scene in screens() {
            let cell = letters::tests::terminal(&mut scene, 60);
            let world = &mut scene.world;
            world.land.biome = Biome::Snow;
            world.voyage.visited = vec![Biome::Meadow, Biome::Snow];
            world.clock.time = 0.3;
            live(&mut scene, 0.3);
            assert!(!scene
                .now
                .card
                .as_ref()
                .is_some_and(|card| card.letter.is_some()));
            scene.world.clock.seconds += 61.;
            live(&mut scene, 0.3);
            let card = scene.now.card.as_ref().unwrap();
            assert!(card.letter.is_some() && card.icon == Item::NONE);
            assert_eq!(card.text, "Прочитай терминал");
            assert_eq!(scene.card_caption(card), "0/3 · Письмо из Снега");

            let dots = scene.shot();
            let wide = scene.shape.size.0;
            let seals = |[x, y, across, down]: Area| {
                let rows = (y..y + down).flat_map(|v| (x..x + across).map(move |u| (u, v)));
                let seal = |&(u, v): &(i32, i32)| dots[(v * wide + u) as usize] == SEAL;
                rows.filter(seal).count()
            };
            let [x, y, ..] = scene.card_area().unwrap();
            assert_eq!(seals([x + 5, y + 5, SIZE, SIZE]), 9, "{:?}", scene.shape);
            let arrow = scene.card_way().expect("терминал за краем кадра");
            assert_eq!(seals(arrow), 9, "{:?}", scene.shape);

            // Нажали на карточку — камера у терминала.
            assert!(scene.press_card((x + 9, y + 9)));
            assert_eq!(scene.focus(), center((cell.x, cell.y)));
        }
    }

    /// У дела истории — своя картинка, а не гирлянда, что в Godot одна на всех: и на карточке, и на стрелке к цели.
    #[test]
    fn a_story_card_and_its_arrow_carry_a_bell() {
        const GOLD: u32 = 0xffffc94d;
        for mut scene in screens() {
            let far = scene.world.hero.position.offset(900., 0.);
            scene.now.card = Some(Card {
                icon: Item::GARLAND,
                picto: Some(Picto::Bell),
                ..task(Some(far))
            });
            scene.now.look_later();
            let dots = scene.shot();
            let wide = scene.shape.size.0;
            let gold = |[x, y, across, down]: Area| {
                let rows = (y..y + down).flat_map(|v| (x..x + across).map(move |u| (u, v)));
                rows.filter(|&(u, v)| dots[(v * wide + u) as usize] == GOLD)
                    .count()
            };
            let [x, y, ..] = scene.card_area().unwrap();
            let on_card = gold([x + 5, y + 5, SIZE, SIZE]);
            assert!(on_card > 40, "{:?}: {on_card}", scene.shape);
            let arrow = scene.card_way().expect("колокольчик за краем кадра");
            assert_eq!(gold(arrow), on_card, "{:?}", scene.shape);
        }
    }

    /// Дела истории для глаз человека: `MUR_FRAMES=папка cargo test frames_of_deeds -- --ignored`.
    #[test]
    #[ignore = "пишет кадры на диск для глаз человека"]
    fn frames_of_deeds() {
        let folder = std::path::PathBuf::from(std::env::var("MUR_FRAMES").expect("MUR_FRAMES"));
        std::fs::create_dir_all(&folder).unwrap();
        let deeds = [
            (Picto::Bell, "Ответь на стук", "Кто стучит?"),
            (Picto::Knock, "Постучи лапой", "Мир, который поёт"),
            (Picto::Terminal, "Прочитай терминал", "Кто стучит?"),
            (Picto::Friend, "Спроси, кто стучит", "Кто стучит?"),
            (
                Picto::Telescope,
                "Загляни в телескоп Звёздочки",
                "Точка сбора",
            ),
            (Picto::Rocket, "Открой карту в котолёте", "Новый мир"),
            (Picto::Theater, "Посмотри сказку в театре", "Звёзды стучат"),
            (Picto::Song, "Скажи хору одно слово", "Луминара"),
            (Picto::Moon, "Дождись ночи", "Задание дня"),
            (Picto::Up, "Залезь к нему", "Звёзды стучат"),
        ];
        for (screen, mut scene) in ["pc", "phone"].into_iter().zip(screens()) {
            for (i, (picto, text, title)) in deeds.into_iter().enumerate() {
                let far = scene.world.hero.position.offset(900., -60.);
                scene.now.card = Some(Card {
                    text: text.into(),
                    title: title.into(),
                    detail: String::new(),
                    need: 1,
                    icon: Item::GARLAND,
                    picto: Some(picto),
                    ..task(Some(far))
                });
                scene.now.look_later();
                let dots = scene.shot().into_iter();
                let bytes: Vec<u8> = dots.flat_map(|dot| dot.to_le_bytes()).collect();
                let (wide, tall) = scene.shape.size;
                let file = format!("deed-{screen}-{i}-{wide}x{tall}.bgra");
                std::fs::write(folder.join(file), bytes).unwrap();
            }
        }
    }

    #[test]
    fn words_fit_whatever_is_in_the_paws() {
        let mut scene = terrace();
        let mut said = |device, words: &str| {
            scene.device = device;
            scene.retell(words)
        };
        let turn = "Щёлкай по горелке правой кнопкой мыши, пока луч не попадёт в ядро";
        assert_eq!(said(Device::Keys, turn), turn);
        assert_eq!(
            said(Device::Touch, turn),
            "Тапай горелку в режиме «строить», пока луч не попадёт в ядро"
        );
        assert_eq!(
            said(Device::Gamepad, "Зажми левую кнопку мыши на стволе"),
            "Зажми RT на стволе"
        );
        assert_eq!(
            said(Device::Gamepad, "Забери волокно: [E] у грядки"),
            "Забери волокно: X у грядки"
        );
        assert_eq!(text::cut("Забери свой мешок", 9), "Забери с…");
    }
}
