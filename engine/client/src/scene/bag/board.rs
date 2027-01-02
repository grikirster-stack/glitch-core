//! Окно доски склада: сколько груза собрано, куда летим и большая кнопка
//! (scripts/ui/storage_panel.gd). Правила и слова — engine/src/world/voyage.rs.
use super::{
    super::words::{board_at, rocket as words},
    draw::{self, DIM, PAPER, TEXT, WARN},
    press,
    steer::nearest,
    Area, Scene,
};
use crate::{
    atlas::ink,
    render::{blend, Canvas},
    screen::{Device, STAGE},
    text, title,
};
use mur_glitch_core::{
    art::SIZE,
    body::center,
    catalog::Item,
    echo::tone,
    globe::emblem,
    world::{Answer, Command, Line, Port, STEP},
    worldgen::Cell,
};

/// Дальше стольких точек от доски окно закрывается само.
const REACH: f64 = 90.;
/// Сколько секунд держится ответ доски.
const TOLD: f64 = 4.;
/// Кнопка только что сложила груз и сменила надпись: второй щелчок подряд построил бы котолёт.
const PAUSE: f64 = 0.7;
/// Столько секунд цена ждёт второго нажатия: первое только спрашивает.
const ASKED: f64 = 5.;

/// Кнопке «Груз на склад» больше нечего отправить.
pub(super) const SENT: &str = "Всё нужное складу отсюда уже уехало.";

const GOOD: u32 = 0x73e680;
const BAR: u32 = 0xf2bf4d;
const SHUT: u32 = 0x4d4d57;
const NOTE: u32 = 0xffd98c;
/// Подтверждение после первого нажатия и рыбка на ценнике.
const SURE: u32 = 0x33804a;
pub(super) const GOLD: u32 = 0xffb859;
pub(super) const FISH: [u8; 5] = [0b0111001, 0b1111111, 0b1111110, 0b1111111, 0b0111001];
/// Конверт: там, куда летим, ждут письма из почтовой сумки.
const LETTER: [u8; 5] = [0b1111111, 0b1100011, 0b1010101, 0b1001001, 0b1111111];
const MAIL: u32 = 0x7fb9ee;
/// Сердечко: там ждут привета, который везёт котик.
const HEART: [u8; 5] = [0b0110110, 0b1111111, 0b0111110, 0b0011100, 0b0001000];
const LOVE: u32 = 0xff6a6a;
/// Домик: рейс к себе домой.
const HOUSE: [u8; 7] = [
    0b0001000, 0b0011100, 0b0111110, 0b1111111, 0b0111110, 0b0110110, 0b0110110,
];

/// Раскладка окна в обычном кадре. В широком оно стоит посередине, как рюкзак.
struct Sheet {
    /// Сторона точки у открытки мира, куда летим.
    dot: i32,
    /// Во сколько раз крупнее буквы и значки.
    big: i32,
    frame: Area,
    close: Area,
    /// Первая строка груза, шаг строк и ширина ценника у её края.
    line: Area,
    step: i32,
    tag: i32,
    back: Area,
    next: Area,
    /// Что там, куда летим, и что ответила доска.
    story: (i32, i32),
    button: Area,
}

/// Окно на весь экран телефона.
static THUMBS: Sheet = Sheet {
    dot: 8,
    big: 2,
    frame: Area(0, 0, STAGE.size.0, STAGE.size.1),
    close: Area(542, 4, 90, 34),
    line: Area(8, 46, 372, 38),
    step: 41,
    tag: 64,
    back: Area(392, 46, 40, 40),
    next: Area(592, 46, 40, 40),
    story: (392, 96),
    button: Area(392, 304, 240, 44),
};

/// Окно под мышь.
static DESK: Sheet = Sheet {
    dot: 7,
    big: 1,
    frame: Area(54, 40, 532, 280),
    close: Area(563, 47, 15, 15),
    line: Area(64, 72, 290, 26),
    step: 29,
    tag: 38,
    back: Area(370, 72, 22, 22),
    next: Area(554, 72, 22, 22),
    story: (370, 104),
    button: Area(370, 268, 206, 28),
};

impl Sheet {
    /// Строка груза с этим номером, а у её правого края — ценник.
    fn line(&self, row: usize) -> Area {
        let Area(x, y, wide, tall) = self.line;
        Area(x, y + row as i32 * self.step, wide, tall)
    }

    fn tag(&self, row: usize) -> Area {
        let Area(x, y, wide, tall) = self.line(row);
        Area(x + wide - self.tag, y + 1, self.tag, tall - 3)
    }

    /// Где открытка мира: под списком из стольких строк, посередине того, что от столбца осталось.
    fn postcard(&self, rows: usize) -> Area {
        let Area(x, y, wide, _) = self.line(rows);
        let (across, down) = title::POSTCARD;
        let (across, down) = (across * self.dot, down * self.dot);
        let under = self.button.1 + self.button.3;
        Area(
            x + (wide - across) / 2,
            y + (under - y - down) / 2,
            across,
            down,
        )
    }

    /// Сколько точек по высоте у рассказа и подсказки над кнопкой.
    fn room(&self) -> i32 {
        self.button.1 - 6 - self.story.1
    }

    /// Рассказ о крае и подсказка под ним: размер букв и строки. Длинный перевод пишем мельче.
    fn tale(&self, blurb: &str, hint: &str) -> [Lines; 2] {
        let wide = self.button.2;
        let hint = text::settle(hint, self.big, (wide, self.room() / 2));
        let above = self.room() - high(&hint) - 4;
        [text::settle(blurb, self.big, (wide, above)), hint]
    }
}

/// Размер букв и строки.
type Lines = (i32, Vec<String>);

/// Сколько точек по высоте занимают строки.
fn high((size, rows): &Lines) -> i32 {
    (7 * size + 4) * rows.len() as i32
}

/// Окно, пока оно открыто.
#[derive(Default)]
pub(in crate::scene) struct Board {
    /// В обзоре скрытый котик у выбранной доски (Player.edit_use).
    editor_at: Option<Cell>,
    told: (String, f64),
    pause: f64,
    /// Какую вещь и за сколько рыбок уже спросили.
    asked: Option<(Item, u32)>,
}

impl Scene {
    fn desk(&self) -> &'static Sheet {
        if self.phone {
            &THUMBS
        } else {
            &DESK
        }
    }

    pub(in crate::scene) fn open_board(&mut self) {
        self.end_touch();
        self.board = Some(Board::default());
        self.chirp(1.1);
    }

    pub(in crate::scene) fn open_editor_board(&mut self, cell: Cell) {
        self.end_touch();
        // Доску могли только что поставить, до очередного пересчёта склада.
        self.world.count_cargo();
        self.board = Some(Board {
            editor_at: Some(cell),
            ..Board::default()
        });
        self.chirp(1.2);
    }

    /// Прошёл шаг мира. Отошёл от доски или её забрали — окно закрывается само.
    pub(in crate::scene) fn step_board(&mut self) {
        let Some(board) = &mut self.board else {
            return;
        };
        let hero = if let Some(Cell { x, y }) = board.editor_at {
            center((x, y))
        } else {
            self.world.hero.position
        };
        let near = |Cell { x, y }: Cell| center((x, y)).distance_to(hero) <= REACH;
        let active = self.world.voyage.board.filter(|&at| near(at));
        if !active.is_some_and(|at| board_at(&self.world, at)) {
            self.board = None;
            return;
        }
        board.told.1 -= STEP;
        board.pause -= STEP;
        if board.told.1 <= 0. {
            board.asked = None;
        }
    }

    /// Строка, на ценник которой показывают, вещь и сколько за неё просят.
    fn tag_at(&self, at: (i32, i32)) -> Option<(Item, u32)> {
        let lines = self.world.voyage.cargo.iter().enumerate();
        let mut tags = lines.filter(|&(row, _)| self.desk().tag(row).holds(at));
        let item = tags.next()?.1.item;
        Some((item, self.world.parcel_price(item)?))
    }

    pub(super) fn board_under(&self) -> Option<press::Button> {
        let (sheet, at) = (self.desk(), self.cursor());
        let buttons = [
            ("назад", sheet.back),
            ("дальше", sheet.next),
            ("дело", sheet.button),
        ];
        let tags = (0..self.world.voyage.cargo.len()).map(|row| (row, sheet.tag(row)));
        press::button_at(at, buttons).or_else(|| press::button_at(at, tags))
    }

    pub(super) fn press_board(&mut self) {
        let (sheet, at) = (self.desk(), self.cursor());
        let turns = [(sheet.back, -1), (sheet.next, 1)];
        let turn = turns.into_iter().find(|(area, _)| area.holds(at));
        let outside = !self.phone && !sheet.frame.holds(at);
        if sheet.close.holds(at) || outside {
            self.board = None;
        } else if let Some((_, step)) = turn {
            if let Some(to) = self.world.turn_course(step) {
                self.ask(Command::SetCourse(to));
            }
            self.chirp(1.2);
        } else if sheet.button.holds(at) {
            self.push_button();
        } else if let Some((item, price)) = self.tag_at(at) {
            self.push_tag(item, price);
        }
    }

    /// Ценник: первое нажатие спрашивает, второе подряд покупает. Цена сменилась — спросит снова.
    fn push_tag(&mut self, item: Item, price: u32) {
        let refusal = self.world.parcel_refusal(price);
        let Some(board) = &mut self.board else {
            return;
        };
        let sure = board.asked == Some((item, price));
        board.asked = None;
        if refusal.is_some() {
            self.tell_board(refusal);
        } else if sure {
            self.ask(Command::BuyCargo(item));
        } else {
            board.asked = Some((item, price));
            let name = self.world.catalog.item_name(item);
            let count = self.world.parcel_size(item);
            let words = words::parcel(name, count, price);
            board.told = (words, ASKED);
            self.chirp(1.2);
        }
    }

    /// Рамка на шаг: большая кнопка, стрелки над ней, крестик и ценники.
    pub(super) fn steer_board(&mut self, way: (i32, i32)) {
        let (sheet, at) = (self.desk(), self.cursor());
        let rows = self.world.voyage.cargo.iter().enumerate();
        let tags = rows.filter(|(_, line)| self.world.parcel_price(line.item).is_some());
        let tags = tags.map(|(row, _)| sheet.tag(row));
        let places = [sheet.button, sheet.back, sheet.next, sheet.close];
        let mut places: Vec<_> = places.into_iter().chain(tags).collect();
        if !self.window.steered {
            self.point_to(sheet.button);
            return;
        }
        // Купленный ценник пропадает, тогда рамка идёт с того места, где он был.
        let now = places.iter().find(|area| area.holds(at)).copied();
        let from = now.unwrap_or(Area(at.0, at.1, 1, 1));
        // Вверх и вниз — по своему столбцу: груз слева, а край и кнопка справа.
        let is_cargo = |area: &Area| area.0 < sheet.back.0;
        places.retain(|area| way.1 == 0 || is_cargo(area) == is_cargo(&from));
        let places = places.into_iter().map(|area| (area, area));
        if let Some((area, _)) = nearest(from, way, places) {
            self.point_to(area);
        }
    }

    /// Что на большой кнопке. В гости без правил игры по сети не летают: сперва она зовёт прочитать их.
    fn board_button(&self) -> (&'static str, String, bool) {
        if self.owes_rules() {
            let hint = "В «Наших мирах» играют и другие котики. Прежде чем лететь, прочти, как играть по сети.";
            return ("ПРОЧИТАТЬ ПРАВИЛА", hint.into(), true);
        }
        self.world.board_button()
    }

    /// Большая кнопка: сложить груз из рюкзака, а когда он собран — построить котолёт.
    fn push_button(&mut self) {
        if self.board.as_ref().is_none_or(|board| board.pause > 0.) {
            return;
        }
        if self.owes_rules() {
            return self.open_rules();
        }
        if self.world.packed_words(None).is_empty() {
            self.ask(Command::BuildRocket);
        } else {
            // Как в step_editing, подменяем положение только на время дела.
            // Прогулка и сдача из сундука проверяют настоящую дальность.
            let home = self.world.hero.position;
            if let Some(Cell { x, y }) = self.board.as_ref().and_then(|b| b.editor_at) {
                self.world.hero.position = center((x, y));
            }
            self.ask(Command::StoreCargo { sent: false });
            self.world.hero.position = home;
            if let Some(board) = &mut self.board {
                board.pause = PAUSE;
            }
        }
    }

    /// Склад ответил. `None` — вышло без слов.
    pub(in crate::scene) fn tell_store(&mut self, command: Command, answer: Option<Answer>) {
        if command == (Command::StoreCargo { sent: true }) {
            let words = answer.as_ref();
            let words = words.map_or(String::new(), |answer| answer.words(&self.world));
            self.window.told = (words, draw::GOOD, super::TOLD);
        } else if command == Command::BuildRocket && answer.is_none() {
            self.board = None;
        }
        self.tell_board(answer);
    }

    /// Показать ответ доски и рассказать, что случилось со складом.
    fn tell_board(&mut self, answer: Option<Answer>) {
        self.touched = true;
        if let (Some(board), Some(answer)) = (&mut self.board, answer) {
            board.told = (answer.words(&self.world), TOLD);
        }
        self.hear_store();
    }

    /// Отправить груз на склад из открытого сундука и рюкзака.
    pub(super) fn send_cargo(&mut self) {
        let packed = self.world.packed_words(self.world.opened());
        if packed.is_empty() {
            self.window.told = (SENT.into(), WARN, super::TOLD);
        } else {
            self.ask(Command::StoreCargo { sent: true });
        }
    }

    // ---------------------------------------------------------------- РИСУНОК

    pub(super) fn draw_board(&self, canvas: &mut Canvas, board: &Board) {
        let sheet = self.desk();
        let Area(x, y, wide, tall) = sheet.frame;
        title::panel(canvas, (x, y, wide, tall), title::BORDER, title::BACKGROUND);
        let (title, close) = match (self.phone, self.world.is_port()) {
            (true, false) => ("Склад", "Закрыть"),
            (true, true) => ("Рейсы", "Закрыть"),
            (false, false) => ("Склад - груз для котолёта", "×"),
            (false, true) => ("ПОРТ — билет на котолёт", "×"),
        };
        let room = sheet.close.0 - x - 16;
        canvas.say((x + 8, y + 10), sheet.big, room, title, title::MINT);
        self.draw_knob(canvas, sheet.close, close, true);
        self.draw_cargo(canvas, board);
        self.draw_port_card(canvas);
        self.draw_course(canvas, board);
        if !self.phone {
            let way = self.tell(match self.device {
                Device::Gamepad => "Крестовина - выбрать. A - нажать. B - закрыть",
                _ => "ЛКМ по стрелкам - куда летим. E - закрыть",
            });
            canvas.say((x + 8, y + tall - 13), 1, wide - 16, &way, DIM);
        }
    }

    /// Мир, куда лежит курс, — открыткой под списком: её узнает и тот, кто названия не прочёл. В углу — сколько там котиков. У дороги
    /// домой открытка своя.
    fn draw_port_card(&self, canvas: &mut Canvas) {
        let sheet = self.desk();
        let sister = match self.world.course() {
            Some(Port::World(id)) => self.world.sister(id),
            Some(Port::Home) => None,
            _ => return,
        };
        let Area(x, y, wide, tall) = sheet.postcard(self.world.voyage.cargo.len());
        let is_shut = self.world.shut_course().is_some();
        let world = sister.map(|sister| (sister.id.as_str(), sister.biome));
        title::postcard(canvas, (x, y), sheet.dot, world, is_shut);
        if let Some(sister) = sister {
            title::badge(canvas, (x, y, wide, tall), sister.players.into());
        }
    }

    /// Строки груза: картинка, имя, полоска и счёт. Собранная — зелёная, а у неполной ценник.
    fn draw_cargo(&self, canvas: &mut Canvas, board: &Board) {
        let (world, sheet) = (&self.world, self.desk());
        let (big, icon) = (sheet.big, SIZE * sheet.big);
        let loaded = world.is_loaded();
        let prices = world.voyage.cargo.iter();
        let prices: Vec<_> = prices.map(|line| world.parcel_price(line.item)).collect();
        // Пока продаётся хоть что-то, под ценники у всех строк отдано место.
        let shop = if prices.iter().any(Option::is_some) {
            sheet.tag + 6
        } else {
            0
        };
        for (row, &Line { item, need, have }) in world.voyage.cargo.iter().enumerate() {
            let Area(x, y, wide, tall) = sheet.line(row);
            let wide = wide - shop;
            // Груз уже в трюме: сундук к этому мигу пуст, и ноль сбил бы с толку.
            let have = if loaded { need } else { have.min(need) };
            let done = have == need;
            let ink = if done { GOOD } else { TEXT };
            let is_visit = matches!(world.course(), Some(Port::World(_))) && world.visits_worlds();
            let count = if loaded && is_visit {
                // Гостинец соседу едет не в трюме: там ждёт груз для края.
                self.lang.text("в кабине").into()
            } else if loaded {
                self.lang.text("в трюме").into()
            } else {
                format!("{have}/{need}")
            };
            self.draw_icon(canvas, item, (x, y + (tall - icon) / 2), icon);
            let (left, line) = (x + icon + 6, y + (tall - 7 * big) / 2 - 3);
            let right = x + wide - text::width(&count, big) + big;
            let room = right - left - 6;
            canvas.say((left, line), big, room, world.catalog.item_name(item), ink);
            canvas.label(right, line, big, &count, ink);
            let (under, long) = (y + tall - 5, wide - icon - 6);
            canvas.rect(left, under, long, 3, blend(PAPER, 0xffffff, 26));
            let share = long * have as i32 / need.max(1) as i32;
            canvas.rect(left, under, share, 3, if done { GOOD } else { BAR });
            if let Some(price) = prices[row] {
                let sure = board.asked == Some((item, price));
                self.draw_tag(canvas, sheet.tag(row), price, sure);
            }
        }
    }

    /// Ценник: сколько рыбок стоит недостающее. Сейчас не купить — он серый.
    fn draw_tag(&self, canvas: &mut Canvas, area: Area, price: u32, sure: bool) {
        let big = self.desk().big;
        let Area(x, y, wide, tall) = area;
        let live = self.world.parcel_refusal(price).is_none();
        let hot = self.is_hot() && area.holds(self.cursor());
        let rect = (x, y, wide, tall);
        if !live {
            title::panel(canvas, rect, title::BORDER, SHUT);
        } else if sure {
            title::panel(
                canvas,
                rect,
                if hot { title::MINT } else { title::BORDER },
                SURE,
            );
        } else {
            title::control(canvas, rect, hot);
        }
        let price = price.to_string();
        let (long, fish) = (text::width(&price, big), 7 * big);
        let left = x + (wide - long - fish) / 2;
        let ink = if live { TEXT } else { DIM };
        canvas.label(left, y + (tall - 7 * big) / 2, big, &price, ink);
        let top = y + (tall - 5 * big) / 2;
        canvas.symbol(
            left + long,
            top,
            big,
            &FISH,
            7,
            if live { GOLD } else { DIM },
        );
        if hot && self.window.steered {
            canvas.steered(area);
        }
    }

    /// Куда летим, что там и большая кнопка. Ответ доски важнее рассказа о крае.
    fn draw_course(&self, canvas: &mut Canvas, board: &Board) {
        let (world, sheet) = (&self.world, self.desk());
        let big = sheet.big;
        self.draw_knob(canvas, sheet.back, "←", true);
        self.draw_knob(canvas, sheet.next, "→", true);
        // Доска зовёт в край, а в «Наших мирах» уже играют: число на стрелке подскажет листать дальше.
        if world.visits_worlds() && !matches!(world.course(), Some(Port::World(_))) {
            let Area(x, y, wide, tall) = sheet.next;
            let players = world.sisters.iter().map(|sister| u32::from(sister.players));
            title::badge(canvas, (x, y, wide, tall), players.sum());
        }
        let [head, blurb] = world.course_words();
        let Area(left, y, side, tall) = sheet.back;
        let room = sheet.next.0 - left - side;
        let place = head.split_once(" «");
        let place = place.map(|(to, name)| (to, name.trim_end_matches('»')));
        let whole = self.lang.shown(&head);
        let (to, name) = match place {
            // Крупными буквами между стрелками помещается только название.
            Some((to, name)) if big > 1 => (self.lang.shown(to), Some(name)),
            // Мелкими обычно вся строка. Перевод длиннее русских слов: не вошёл — остаётся название.
            Some((_, name)) if text::squeeze(&whole, 1, room - 16).1 != whole => {
                (self.lang.shown(name), None)
            }
            _ => (whole, None),
        };
        let (_, to) = text::squeeze(&to, 1, room - 16);
        let start = left + side + (room - text::width(&to, 1) - 14) / 2;
        let first = y + if name.is_some() { 5 } else { tall / 2 - 3 };
        match world.course() {
            Some(Port::Land(land)) => canvas.rect(start, first - 2, 10, 10, emblem(land).0),
            // Звезда — крестик своего цвета.
            Some(Port::Star(name)) => {
                let color = ink(tone(name.notes()[0]));
                canvas.rect(start + 4, first - 2, 3, 11, color);
                canvas.rect(start, first + 2, 11, 3, color);
            }
            // Новый мир — кружок цвета посаженного в нём цветка.
            Some(Port::Cradle) => {
                let color = ink(tone(world.echo.song.gift));
                canvas.rect(start + 2, first - 2, 7, 11, color);
                canvas.rect(start, first, 11, 7, color);
            }
            // Соседний мир — цветом своего края, а пока туда не пускают — серым.
            Some(Port::World(id)) => {
                let sister = world.sister(id);
                let open = sister.filter(|_| world.shut_course().is_none());
                let color = open.map_or(SHUT, |sister| emblem(sister.biome).0);
                canvas.rect(start, first - 2, 10, 10, color);
            }
            // Свой дом — домик.
            Some(Port::Home) => canvas.symbol(start + 1, first, 1, &HOUSE, 7, GOLD),
            None => {}
        }
        canvas.label(start + 14, first, 1, &to, TEXT);
        let edge = start + 14 + text::width(&to, 1) + 4;
        let waits = match world.course() {
            Some(Port::Land(land)) if world.waits_for_letter(land).is_some() => {
                Some((LETTER, MAIL))
            }
            Some(Port::World(id)) if world.waits_for_greeting(id) => Some((HEART, LOVE)),
            _ => None,
        };
        if let Some((mark, color)) = waits.filter(|_| edge + 7 * big < left + side + room) {
            canvas.symbol(edge, first + 3 - 5 * big / 2, big, &mark, 7, color);
        }
        if let Some(name) = name {
            let name = self.lang.shown(name);
            let (size, name) = text::squeeze(&name, big, room - 2);
            let start = left + side + (room - text::width(&name, size)) / 2;
            canvas.label(start, first + 16, size, &name, TEXT);
        }

        let (caption, hint, live) = self.board_button();
        let (told, wait) = &board.told;
        let story = sheet.story;
        if *wait > 0. {
            let place = (sheet.button.2, sheet.room());
            let (size, rows) = text::settle(&self.tell(told), big, place);
            canvas.rows(story, size, &rows, NOTE);
        } else {
            let [blurb, hint] = sheet.tale(&self.tell(&blurb), &self.tell(&hint));
            canvas.rows(story, blurb.0, &blurb.1, DIM);
            let under = story.1 + sheet.room() - high(&hint);
            canvas.rows((story.0, under), hint.0, &hint.1, DIM);
        }
        let caption = self.lang.shown(caption);
        let (big, words) = text::squeeze(caption.trim_matches(['!', '¡']), big, sheet.button.2 - 4);
        // Груз собран — большая кнопка зовёт зелёным, как и всё главное.
        let colors = if live {
            (title::primary(false, false), title::MINT)
        } else {
            (SHUT, title::BORDER)
        };
        self.draw_push(canvas, (sheet.button, big), &words, colors, live);
    }

    /// Недоступное действие на доске показано серым.
    fn draw_knob(&self, canvas: &mut Canvas, area: Area, words: &str, live: bool) {
        let words = self.lang.shown(words);
        let (big, words) = text::squeeze(&words, self.desk().big, area.2 - 4);
        let colors = (if live { title::INK } else { SHUT }, title::BORDER);
        self.draw_push(canvas, (area, big), &words, colors, live);
    }
}

#[cfg(test)]
mod tests {
    use super::{
        super::super::{paint::Gallery, Press},
        *,
    };
    use crate::{tr::Lang, Action};
    use mur_glitch_core::{
        cat,
        catalog::{Item, Machine},
        inventory::Stack,
        legacy_save::LegacySave,
        paws::Hands,
        skills::Skills,
        terrain::Biome,
        world::{GameWorld, Input, Player},
    };
    use std::rc::Rc;

    const PLAYER: Player = Player {
        hotbar: 10,
        skills: Skills(0),
        auto_step: false,
    };
    /// Столбец доски. Сундук склада рядом, а обычный — поодаль.
    const HOME: i32 = 300;
    const FAR: i32 = HOME - 12;
    /// Самая длинная подсказка доски.
    const LOADED: &str =
        "Заправь котолёт (Радужное ядро рядом), потом все на борт — и красная кнопка.";

    /// Котик у постройки в столбце `at` на ровном дворе, курсор — на ней же.
    fn yard(at: i32) -> Scene {
        let mut world = GameWorld::new(31337, Biome::Meadow, PLAYER);
        let floor = i32::from(world.land.surface[HOME as usize]);
        for x in HOME - 20..=HOME + 20 {
            for y in 0..floor {
                world.set_tile(x, y, 0);
            }
            world.set_tile(x, floor, 1);
        }
        let row = floor - 1;
        let things = [
            (HOME, Machine::Storage),
            (HOME + 2, Machine::Chest),
            (FAR, Machine::Chest),
        ];
        for (x, kind) in things {
            world.build(kind, Cell { x, y: row }).unwrap();
        }
        let place = Some((at + 1, row));
        let mut scene = Scene::new(Rc::new(Gallery::new()), world, cat::Look(0), place);
        live(&mut scene, 0.6);
        point(&mut scene, at);
        scene
    }

    /// Навести курсор на постройку в этом столбце.
    fn point(scene: &mut Scene, x: i32) {
        let mut built = scene.world.buildings.iter();
        let Cell { x, y } = built.find(|building| building.cell.x == x).unwrap().cell;
        let (left, top) = scene.corner();
        scene.pointer = (x * SIZE + 8 - left, y * SIZE + 8 - top);
    }

    fn live(scene: &mut Scene, seconds: f64) {
        let press = Press {
            at: scene.pointer,
            ..Press::default()
        };
        for _ in 0..(seconds / STEP) as usize {
            scene.step(|_| false, press);
        }
    }

    /// Нажать и отпустить E.
    fn push(scene: &mut Scene) {
        let press = Press {
            at: scene.pointer,
            ..Press::default()
        };
        scene.step(|action| action == Action::Use, press);
        live(scene, 0.05);
    }

    fn click(scene: &mut Scene, Area(x, y, wide, tall): Area) {
        let (left, top) = scene.shape.stage();
        let at = (left + x + wide / 2, top + y + tall / 2);
        scene.press_window(at, false, false);
    }

    fn told(scene: &Scene) -> &str {
        &scene.board.as_ref().unwrap().told.0
    }

    #[test]
    fn board_opens_by_key_and_closes_when_the_cat_walks_away() {
        let mut scene = yard(HOME);
        let words = scene.plate_words().unwrap().0;
        assert_eq!(
            words,
            ["Склад: груз для котолёта 0/7", "E - открыть, X - забрать"]
        );
        push(&mut scene);
        assert!(scene.board.is_some() && !scene.window.open);
        // Доска открылась молча: окно говорит само за себя.
        let mut said = scene.notes.notes().iter().map(|note| note.original());
        assert!(!said.any(|words| words.contains("не работает")));
        scene.choose(Action::Use);
        assert!(!scene.has_window());

        live(&mut scene, 0.05);
        push(&mut scene);
        assert!(scene.has_window());
        scene.world.hero.position.x -= 2. * REACH as f32;
        live(&mut scene, 0.05);
        assert!(!scene.has_window(), "далеко от доски");

        // Доску разобрали — смотреть не на что.
        scene.world.hero.position.x += 2. * REACH as f32;
        point(&mut scene, HOME);
        push(&mut scene);
        assert!(scene.has_window());
        let Cell { x, y } = scene.world.voyage.board.unwrap();
        let hands = Hands {
            at: center((x, y)),
            ..Hands::default()
        };
        scene.world.play(Input {
            hands,
            take: true,
            ..Input::default()
        });
        live(&mut scene, 0.5);
        assert!(!scene.has_window());
    }

    #[test]
    fn button_stores_the_cargo_and_then_builds_the_rocket() {
        for device in [Device::Keys, Device::Touch] {
            let mut scene = yard(HOME);
            for line in scene.world.voyage.cargo.clone() {
                let cargo = Stack::new(line.item, line.need);
                let left = scene.world.bag.add(&scene.world.catalog, cargo);
                assert!(left.is_empty());
            }
            push(&mut scene);
            let shape = crate::screen::Frame {
                size: (800, 360),
                ..STAGE
            };
            scene.fit(shape, device);
            let button = scene.desk().button;
            click(&mut scene, button);
            let words = told(&scene);
            assert!(words.starts_with("Сложено на склад: Бревно ×30, "));
            assert!(words.ends_with(" Груз 7/7."), "{words}");
            // Второй щелчок подряд ничего не строит: надпись только что сменилась.
            click(&mut scene, button);
            assert!(scene.world.voyage.rocket.is_none() && scene.board.is_some());
            live(&mut scene, PAUSE + 0.1);
            click(&mut scene, button);
            assert!(scene.world.voyage.rocket.is_some() && scene.board.is_none());
            assert!(scene.touched);
            let ready = "Груз готов! Подойди к доске склада — E и «Построить котолёт».";
            let built = "Котолёт собран! Для заправки зажги дуги Радужного ядра рядом с ним.";
            scene.check_news(ready, built);

            // На площадке видны уже собранные ряды корпуса.
            let on_pad = |scene: &mut Scene| {
                use mur_glitch_core::canvas::Draw;
                scene.settle();
                scene.sketch.list.iter().any(|d| {
                    matches!(d, Draw::Picture { image, from, .. }
                        if image.width == 42 && image.height == 58 && from.h > 0.)
                })
            };
            assert!(on_pad(&mut scene), "котолёт не нарисован");
            let rocket = scene.world.voyage.rocket.take();
            assert!(!on_pad(&mut scene), "на пустой площадке остался котолёт");
            scene.world.voyage.rocket = rocket;
            scene.open_board();
            click(&mut scene, button);
            assert_eq!(told(&scene), "Котолёт загружен — садись в него!");
        }
    }

    #[test]
    fn arrows_choose_the_land_among_the_open_ones() {
        let mut scene = yard(HOME);
        scene.world.voyage.visited = vec![Biome::Meadow, Biome::Snow, Biome::Mushroom];
        live(&mut scene, 0.3);
        push(&mut scene);
        let mut seen = Vec::new();
        for _ in 0..2 {
            click(&mut scene, DESK.next);
            seen.push(scene.world.destination().unwrap());
            assert!(told(&scene).starts_with("Летим в «"), "{}", told(&scene));
        }
        assert_ne!(seen[0], seen[1]);
        click(&mut scene, DESK.back);
        assert_eq!(scene.world.destination(), Some(seen[0]));
        click(&mut scene, DESK.close);
        assert!(!scene.has_window());
    }

    #[test]
    fn price_tag_asks_before_it_buys() {
        for device in [Device::Keys, Device::Touch] {
            let mut scene = yard(HOME);
            scene.fit(STAGE, device);
            scene.world.purse.fish = Some(20);
            scene.open_board();
            // Первая строка — бревно, вторая — камень: на него рыбок не хватает.
            let [log, stone] = [0, 1].map(|row| scene.desk().tag(row));
            click(&mut scene, stone);
            assert!(told(&scene).starts_with("Не хватает рыбок: нужно 40, а у тебя 20."));
            click(&mut scene, log);
            assert_eq!(
                told(&scene),
                "Нажми ещё раз — придёт Бревно ×30 за 18 рыбок"
            );
            assert_eq!(scene.world.purse.fish, Some(20));
            // Передумал: через пять секунд цена спросит снова.
            live(&mut scene, ASKED + 0.1);
            click(&mut scene, log);
            assert_eq!(scene.world.purse.fish, Some(20));
            click(&mut scene, log);
            assert_eq!(scene.world.purse.fish, Some(2));
            let words = "Посылка пришла на склад: Бревно ×30. Груз 1/7.";
            assert_eq!(told(&scene), words);
            assert_eq!(scene.tag_at((log.0 + 1, log.1 + 1)), None);
        }
    }

    #[test]
    fn chest_sends_the_missing_cargo_home() {
        let mut scene = yard(FAR);
        push(&mut scene);
        let i = scene.world.opened().unwrap();
        live(&mut scene, 0.05);
        assert!(scene.window.open && !scene.window.sends, "везти нечего");
        let chest = scene.world.buildings[i].chest.as_mut().unwrap();
        chest.slots[0] = Stack::new(Item::LOG, 40);
        live(&mut scene, 0.05);
        assert!(scene.window.sends);
        let send = scene.plan().send;
        click(&mut scene, send);
        let words = "Сложено на склад: Бревно ×30. Груз 1/7.";
        assert_eq!(scene.window.told.0, words);
        let chest = scene.world.buildings[i].chest.as_ref().unwrap();
        assert_eq!(chest.slots[0].count, 10);
        // Кнопка остаётся на месте, но отсюда больше везти нечего.
        live(&mut scene, 0.05);
        click(&mut scene, send);
        assert_eq!(scene.window.told.0, SENT);
    }

    /// Рассказ о крае, подсказка над кнопкой и ответы не налезают друг на друга ни в одном краю.
    #[test]
    fn words_of_every_land_fit_the_board() {
        let mut world = yard(HOME).world;
        world.voyage.visited = Biome::ALL.to_vec();
        for here in [Biome::Meadow, Biome::Snow] {
            world.land.biome = here;
            for _ in 1..Biome::ALL.len() {
                let to = world.turn_course(1).unwrap();
                let answer = world.set_course(to).words(&world);
                let [head, blurb] = world.course_words();
                let name = head.trim_end_matches('»').rsplit('«').next().unwrap();
                // Подсказка бывает о рюкзаке и о заправке, а без груза — о сундуках.
                let empty = world.board_button().1;
                let line = world.voyage.cargo[0];
                world.bag.slots[0] = Stack::new(line.item, line.need);
                let packed = world.board_button().1;
                world.bag.slots[0] = Stack::default();
                for sheet in [&THUMBS, &DESK] {
                    let wide = match sheet.big {
                        1 => 14 + text::width(&head, 1),
                        big => text::width(name, big),
                    };
                    let between = sheet.next.0 - sheet.back.0 - sheet.back.2;
                    assert!(wide <= between, "{head}");
                    let lines = world.voyage.cargo.len() as i32;
                    let foot = sheet.frame.1 + sheet.frame.3;
                    assert!(sheet.line.1 + lines * sheet.step <= foot, "{head}");
                    let place = (sheet.button.2, sheet.room());
                    let (size, _) = text::settle(&answer, sheet.big, place);
                    assert_eq!(size, sheet.big, "{answer}");
                    for hint in [&empty, &packed, LOADED] {
                        let [blurb, hint] = sheet.tale(&blurb, hint);
                        assert_eq!([blurb.0, hint.0], [sheet.big; 2], "{head}");
                        assert!(high(&blurb) + high(&hint) <= sheet.room(), "{head}");
                    }
                    // По-русски рассказ всегда крупный, а перевод бывает и мельче, но виден весь.
                    for code in ["en", "es", "pt", "id", "tr"] {
                        let lang = Lang::from_code(code);
                        let whole = |lines: &Lines| {
                            let end = lines.1.last();
                            end.is_none_or(|row| !row.ends_with('…'))
                        };
                        for hint in [&empty, &packed, LOADED] {
                            let said = [blurb.as_str(), hint].map(|words| lang.say(words));
                            let [Some(blurb), Some(hint)] = said else {
                                panic!("{code}: {blurb} / {hint}");
                            };
                            let [blurb, hint] = sheet.tale(&blurb, &hint);
                            assert!(whole(&blurb) && whole(&hint), "{code}: {head}");
                            assert!(high(&blurb) + high(&hint) <= sheet.room(), "{code}");
                        }
                        let answer = lang.say(&answer).unwrap_or_else(|| panic!("{answer}"));
                        assert!(whole(&text::settle(&answer, sheet.big, place)), "{answer}");
                    }
                }
            }
        }
    }

    /// Доска склада на языке игрока: груз, края, ценники и все её ответы.
    #[test]
    fn the_board_speaks_every_language() {
        use crate::scene::tests::proof::{proofread, Proof};
        let begin = || {
            let mut scene = yard(HOME);
            scene.world.voyage.visited = Biome::ALL.to_vec();
            scene.world.purse.fish = Some(20);
            live(&mut scene, 0.3);
            scene
        };
        proofread(Proof::new("board"), begin, |scene, look| {
            scene.open_board();
            look(scene, "open");
            for land in 0..Biome::ALL.len() {
                let next = scene.desk().next;
                click(scene, next);
                look(scene, &format!("land{land}"));
                scene.board.as_mut().unwrap().told.1 = 0.;
                look(scene, &format!("tale{land}"));
            }
            let [log, stone] = [0, 1].map(|row| scene.desk().tag(row));
            for (tag, step) in [(stone, "dear"), (log, "asks"), (log, "bought")] {
                click(scene, tag);
                look(scene, step);
            }
            let button = scene.desk().button;
            click(scene, button);
            look(scene, "nothing");
            let line = scene.world.voyage.cargo[1];
            scene.world.bag.slots[0] = Stack::new(line.item, line.need);
            live(scene, PAUSE + 0.1);
            click(scene, button);
            look(scene, "stored");
            for line in &mut scene.world.voyage.cargo {
                line.have = line.need;
            }
            live(scene, 5.1);
            look(scene, "ready");
            click(scene, button);
            scene.open_board();
            look(scene, "built");
        });
    }

    /// У котика сумка с дальней почтой: доска говорит, в каком краю ждут письма, на любом языке.
    #[test]
    fn the_board_knows_where_letters_wait() {
        use crate::scene::tests::proof::{proofread, Proof};
        let begin = || {
            let mut scene = yard(HOME);
            let mut file = scene.world.save();
            // Опёнок своё письмо уже получил.
            file.get_mut("game").unwrap().set("far_mail", 0b11);
            scene.world = GameWorld::open(LegacySave { data: file }, PLAYER).unwrap();
            scene.world.voyage.visited = Biome::ALL.to_vec();
            live(&mut scene, 0.7);
            scene
        };
        proofread(Proof::new("board-mail"), begin, |scene, look| {
            scene.open_board();
            let mut waits = Vec::new();
            for _ in 0..Biome::ALL.len() - 1 {
                let next = scene.desk().next;
                click(scene, next);
                scene.board.as_mut().unwrap().told.1 = 0.;
                let Some(Port::Land(land)) = scene.world.course() else {
                    panic!("край выбран");
                };
                if scene.world.course_words()[1].contains("Письма ждёт") {
                    waits.push(land);
                }
                look(scene, land.id());
            }
            use Biome::{Bones, City, Forest, Hell, Mountains};
            let lands = [City, Mountains, Hell, Forest, Bones];
            assert!(waits.len() == lands.len() && lands.iter().all(|land| waits.contains(land)));
        });
    }

    /// Доска порта: билет, соседние миры и почему рейса нет. Имена миров придумали хозяева серверов.
    #[test]
    fn the_port_speaks_every_language() {
        use crate::scene::{
            party::tests::hop::{port, WORLDS},
            tests::proof::{proofread, Proof},
        };
        let gallery = Rc::new(Gallery::new());
        for (is_free, name) in [(false, "port"), (true, "free-port")] {
            let world = port(is_free).snapshot();
            let begin = || {
                let mut world = GameWorld::from_snapshot(&world).unwrap();
                world.pass_turn(0);
                assert!(world.is_port());
                Scene::new(gallery.clone(), world, cat::Look(0), None)
            };
            proofread(Proof::typed(name, &WORLDS), begin, |scene, look| {
                scene.open_board();
                look(scene, "open");
                for world in 0..WORLDS.len() {
                    let next = scene.desk().next;
                    click(scene, next);
                    look(scene, &format!("world{world}"));
                    scene.board.as_mut().unwrap().told.1 = 0.;
                    look(scene, &format!("tale{world}"));
                }
            });
        }
    }
}
