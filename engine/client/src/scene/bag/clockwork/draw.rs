//! Как выглядит окно пульта. Цвета и слова — scripts/ui/clockwork_panel.gd и лицо карты из
//! scripts/world/clockwork_cards.gd.
use super::{
    super::{
        draw::{DIM, HELD},
        Area,
    },
    layout::{Key, Layout, Sheet},
    ClockworkPanel, Over, Scene,
};
use crate::{
    atlas::ink,
    render::{blend, Canvas},
    screen::Device,
    text::{self, cut, wrap},
};
use mur_glitch_core::{
    catalog::Item,
    clockwork::{
        art::{self, INK, STUCK},
        cards::Card,
        Cmd, Tape, FEWEST, LONG,
    },
    world::{Console, Phase},
};

const PAPER: u32 = 0x12141c;
const EDGE: u32 = 0x9e85e6;
const TEXT: u32 = 0xf5edd9;
const BUTTON: u32 = 0x2e2e38;
/// Клетка ленты с командой и пустая.
const SLOT: u32 = 0x24363b;
const BLANK: u32 = 0x1c1f26;
/// Выполняемая клетка, «пуск», «стоп», что включено и выбрано, ответ окна и отказ котика.
const NOW: u32 = 0xe3b340;
const GO: u32 = 0x388c4d;
const STOP: u32 = 0x9e3833;
const ON: u32 = 0x80e6d1;
const NOTE: u32 = 0xffd98c;
const FAIL: u32 = 0xff8c73;
/// Бумага карты и таблички образца, её край, дырочка и место под дырочку.
const CARD: u32 = 0xf0e4c8;
const CARD_EDGE: u32 = 0xb8a67e;
const HOLE: u32 = 0x2a2630;
const GUIDE: u32 = 0xd9cba6;
/// Окно под открытым списком гаснет.
const DUSK: [u8; 4] = [0x05, 0x08, 0x0d, 0xb8];

const ASK: &str = "Что брать из сундука? Покажи котику вещь из рюкзака";
const ASK_EMPTY: &str = "В рюкзаке пусто: показать нечего. Положи туда вещь — и покажи её котику";
const NO_CARDS: [&str; 2] = [
    "Своих карт пока нет. «Записать ленту» — и лента этого пульта ляжет на карту. Карта остаётся с тобой в \
     любом мире.",
    "В этом мире карт пока нет. Свою карту сюда отправляет кнопка «В мир» — её увидят все, кто здесь играет.",
];
const PICK_CARD: &str = "Нажми на карту — увидишь, что на ней.";

impl Scene {
    pub(in crate::scene::bag) fn draw_clockwork(
        &self,
        canvas: &mut Canvas,
        panel: &ClockworkPanel,
    ) {
        let Some(console) = self.console(panel.cell) else {
            return;
        };
        let layout = Layout::new(self.shape);
        let Area(x, y, w, h) = layout.frame;
        canvas.rect(x, y, w, h, PAPER);
        canvas.border(x, y, w, h, EDGE);
        let title = if layout.tall {
            "Пульт — лента заводного котика"
        } else {
            "Заводной котик"
        };
        canvas.label(x + 13, y + 14, 2, title, TEXT);
        let is_top = panel.over == Over::Nothing;
        for &(key, area) in &layout.keys {
            match key {
                Key::Slot(i) => draw_slot(canvas, area, console, i),
                _ => self.draw_console_key(canvas, area, key, console, layout.tall),
            }
            self.light_up(canvas, area, is_top);
        }
        draw_caret(canvas, &layout, panel.caret);
        let story = console.story(&self.world.catalog, panel.caret);
        let color = if console.why().is_some() { FAIL } else { TEXT };
        tell(
            canvas,
            (x + 10, layout.status.0),
            w - 20,
            layout.status.1,
            &story,
            color,
        );
        tell(
            canvas,
            (x + 10, layout.note.0),
            w - 20,
            layout.note.1,
            &panel.note,
            NOTE,
        );
        let way = match self.device {
            Device::Keys => self.labels().line("ЛКМ по кнопкам    E / Esc — закрыть"),
            Device::Gamepad => {
                "Крестовина — выбрать    A — нажать    X — курсор перед клеткой    B — закрыть"
                    .into()
            }
            Device::Touch => "Тап по кнопкам    × — закрыть".into(),
        };
        canvas.label(x + 12, y + h - 11, 1, &way, DIM);
        if is_top {
            return;
        }
        canvas.part((x, y), (w, h)).veil(DUSK);
        match panel.over {
            Over::Things => {
                let things = self.world.console_choices(console);
                self.draw_samples(canvas, &layout, &things, console.want);
            }
            Over::Cards { world, chosen } => {
                self.draw_deck(canvas, &layout, world, chosen, &panel.note);
            }
            Over::Nothing => {}
        }
    }

    /// Что под мышью или в рамке. `is_top` — нажимают ли сейчас именно эти кнопки.
    fn light_up(&self, canvas: &mut Canvas, area: Area, is_top: bool) {
        if !is_top || !self.is_hot() || !area.holds(self.pointer) {
            return;
        }
        let Area(x, y, w, h) = area;
        canvas.border(x, y, w, h, HELD);
        if self.window.steered {
            canvas.steered(area);
        }
    }

    fn draw_console_key(
        &self,
        canvas: &mut Canvas,
        area: Area,
        key: Key,
        console: &Console,
        tall: bool,
    ) {
        let runs = console.phase == Phase::Runs;
        match key {
            Key::Close => button(canvas, area, 2, "×", PLAIN),
            Key::Cmd(cmd) => draw_cmd(canvas, area, cmd, tall),
            Key::Erase => button(canvas, area, 1 + i32::from(tall), "убрать", PLAIN),
            Key::Clear => button(canvas, area, 1 + i32::from(tall), "очистить", PLAIN),
            Key::Run => {
                let x = signed(canvas, area, "пуск", GO);
                let middle = area.middle().1;
                for i in 0..12 {
                    let half = 8 - i * 8 / 12;
                    canvas.rect(x + i, middle - half, 1, 2 * half, 0xffffff);
                }
            }
            Key::Stop => {
                let x = signed(canvas, area, "стоп", if runs { STOP } else { BUTTON });
                canvas.rect(x, area.middle().1 - 6, 12, 12, 0xffffff);
            }
            Key::Slow => {
                let colors = if console.slow { LIT } else { PLAIN };
                button(canvas, area, 2, "медленно", colors);
                if console.slow {
                    let Area(x, y, w, h) = area;
                    canvas.border(x + 1, y + 1, w - 2, h - 2, ON);
                }
            }
            Key::Home => button(canvas, area, 2, "на место", PLAIN),
            Key::Things => self.draw_want(canvas, area, console.want),
            Key::Cards => {
                let Area(x, y, w, h) = area;
                canvas.rect(x, y, w, h, BUTTON);
                canvas.border(x, y, w, h, EDGE);
                let word = text::width("карты", 2);
                let left = x + (w - word - 34) / 2;
                draw_face(
                    canvas,
                    Area(left, y + (h - 20) / 2, 28, 20),
                    &console.tape,
                    false,
                );
                canvas.label(left + 34, y + (h - 14) / 2, 2, "карты", TEXT);
            }
            _ => {}
        }
    }

    /// Кнопка «берёт»: образец значком и словом.
    fn draw_want(&self, canvas: &mut Canvas, Area(x, y, w, h): Area, want: Item) {
        let is_shown = want != Item::NONE;
        canvas.rect(x, y, w, h, BUTTON);
        canvas.border(x, y, w, h, if is_shown { ON } else { EDGE });
        let mut left = x + 8;
        let name = if is_shown {
            // Значок — на светлой бумажке: тёмный уголь на тёмной кнопке не разглядеть.
            let top = y + (h - 16) / 2;
            canvas.rect(left - 2, top - 2, 20, 20, CARD);
            self.draw_icon(canvas, want, (left, top), 16);
            left += 24;
            self.world.catalog.item_name(want)
        } else {
            "любое"
        };
        let words = format!("берёт: {name}");
        let room = x + w - left - 4;
        let size = 1 + i32::from(text::width(&words, 2) <= room);
        let words = cut(&words, text::fit(room / size));
        canvas.label(left, y + (h - 7 * size) / 2, size, &words, TEXT);
    }

    /// Вещи из рюкзака поверх окна. Показанная котику — в светлой рамке.
    fn draw_samples(&self, canvas: &mut Canvas, layout: &Layout, things: &[Item], want: Item) {
        let sheet = layout.things(things);
        let (x, w) = open_sheet(canvas, &sheet);
        let ask = if things.len() > 1 { ASK } else { ASK_EMPTY };
        tell(
            canvas,
            (x + 10, sheet.story.0),
            w - 20,
            sheet.story.1,
            ask,
            TEXT,
        );
        for &(key, area) in &sheet.keys {
            let Key::Thing(item) = key else {
                continue;
            };
            let Area(x, y, w, h) = area;
            canvas.rect(x, y, w, h, BUTTON);
            canvas.border(x, y, w, h, EDGE);
            if item == want {
                canvas.border(x, y, w, h, ON);
                canvas.border(x + 1, y + 1, w - 2, h - 2, ON);
            }
            let (left, top) = (x + (w - 32) / 2, y + 5);
            let name = if item == Item::NONE {
                // Три разные вещи разом: что лежит первым, то и возьмёт.
                canvas.rect(left, top + 22, 10, 10, 0x3a3340);
                canvas.rect(left + 11, top + 10, 10, 10, 0xc89260);
                canvas.rect(left + 22, top + 22, 10, 10, 0xe0483e);
                "любое".to_owned()
            } else {
                self.draw_icon(canvas, item, (left, top), 32);
                self.world.catalog.item_name(item).to_lowercase()
            };
            let (size, most) = if layout.tall { (2, 2) } else { (1, 3) };
            let step = 7 * size + 2;
            let mut rows = wrap(&name, text::fit(w / size));
            rows.truncate(most);
            for (i, row) in (0..).zip(&rows) {
                let place = Area(x, y + 41 + i * step, w, 7 * size);
                canvas.centred(place, size, &cut(row, text::fit(w / size)), TEXT);
            }
            self.light_up(canvas, area, true);
        }
    }

    /// Перфокарты поверх окна. Ответ окна встаёт на место рассказа о карте.
    fn draw_deck(
        &self,
        canvas: &mut Canvas,
        layout: &Layout,
        world: bool,
        chosen: Option<usize>,
        note: &str,
    ) {
        let cards = self.deck(world);
        let sheet = layout.deck(cards.len());
        let (x, w) = open_sheet(canvas, &sheet);
        canvas.label(x + 12, sheet.frame.1 + 12, 2, "Перфокарты", TEXT);
        let chosen = chosen.filter(|&i| i < cards.len());
        // Без выбранной карты её дела не нажимаются, а карты этого мира не стирают.
        let deed = |colors: Colors, is_open: bool| if is_open { colors } else { IDLE };
        let tab = |is_open: bool| if is_open { LIT } else { PLAIN };
        let has_card = chosen.is_some();
        for &(key, area) in &sheet.keys {
            let (words, colors) = match key {
                Key::Card(i) => {
                    let title = cards[i].title(i + 1);
                    let is_lit = chosen == Some(i);
                    draw_card(canvas, area, &cards[i], &title, is_lit, layout.tall);
                    self.light_up(canvas, area, true);
                    continue;
                }
                Key::Fold => ("×", PLAIN),
                Key::Mine => ("мои", tab(!world)),
                Key::World => ("этого мира", tab(world)),
                Key::Save => ("записать ленту", PLAIN),
                Key::Paste => ("вставить код", PLAIN),
                Key::Load => ("на ленту", deed(GREEN, has_card)),
                Key::Share if world => ("взять себе", deed(PLAIN, has_card)),
                Key::Share => ("в мир", deed(PLAIN, has_card)),
                Key::Code => ("код", deed(PLAIN, has_card)),
                Key::Delete => ("стереть", deed(PLAIN, has_card && !world)),
                _ => continue,
            };
            button(canvas, area, 2, words, colors);
            self.light_up(canvas, area, true);
        }
        let info = match chosen {
            _ if !note.is_empty() => note.to_owned(),
            Some(i) => {
                let Card { tape, by, .. } = &cards[i];
                let by = if by.is_empty() {
                    String::new()
                } else {
                    format!(" · {by}")
                };
                format!("{}{by}: {}", cards[i].title(i + 1), tape.text())
            }
            None if cards.is_empty() => NO_CARDS[usize::from(world)].to_owned(),
            None => PICK_CARD.to_owned(),
        };
        let color = if note.is_empty() { TEXT } else { NOTE };
        tell(
            canvas,
            (x + 10, sheet.story.0),
            w - 20,
            sheet.story.1,
            &info,
            color,
        );
    }
}

/// Рамка списка. Ответ — её левый край и ширина.
fn open_sheet(canvas: &mut Canvas, sheet: &Sheet) -> (i32, i32) {
    let Area(x, y, w, h) = sheet.frame;
    canvas.rect(x, y, w, h, PAPER);
    canvas.border(x, y, w, h, ON);
    (x, w)
}

/// Слова в столько строк. Не влезли — мелкими буквами, а там уже сколько есть места.
fn tell(canvas: &mut Canvas, at: (i32, i32), wide: i32, most: i32, words: &str, color: u32) {
    let rows = wrap(words, text::fit(wide / 2));
    if rows.len() as i32 <= most {
        return canvas.rows((at.0, at.1), 2, &rows, color);
    }
    let mut rows = wrap(words, text::fit(wide));
    rows.truncate((most * 18 / 11) as usize);
    canvas.rows((at.0, at.1), 1, &rows, color);
}

/// Кнопка: заливка, рамка и слово.
type Colors = [u32; 3];
const PLAIN: Colors = [BUTTON, EDGE, TEXT];
const LIT: Colors = [BUTTON, ON, TEXT];
const GREEN: Colors = [GO, EDGE, TEXT];
/// Сейчас она ничего не сделает.
const IDLE: Colors = [0x1f2029, 0x4c4470, DIM];

fn button(canvas: &mut Canvas, area: Area, size: i32, words: &str, [fill, edge, ink]: Colors) {
    let Area(x, y, w, h) = area;
    canvas.rect(x, y, w, h, fill);
    canvas.border(x, y, w, h, edge);
    canvas.centred(area, size, words, ink);
}

/// Кнопка со значком 12 × 12 слева от слова. Ответ — где он начинается.
fn signed(canvas: &mut Canvas, Area(x, y, w, h): Area, words: &str, fill: u32) -> i32 {
    canvas.rect(x, y, w, h, fill);
    canvas.border(x, y, w, h, blend(fill, 0xffffff, 115));
    let left = x + (w - text::width(words, 2) - 16) / 2;
    canvas.label(left + 18, y + (h - 14) / 2, 2, words, 0xffffff);
    left
}

/// Точки рисунка квадратами со стороной `dot`.
fn stamp(
    canvas: &mut Canvas,
    (x, y): (i32, i32),
    dot: i32,
    dots: impl Iterator<Item = (i32, i32)>,
    color: u32,
) {
    for (right, down) in dots {
        canvas.rect(x + right * dot, y + down * dot, dot, dot, color);
    }
}

/// Значок команды посередине, а у «повтори» — число кругов.
fn mark(canvas: &mut Canvas, (x, top): (i32, i32), dot: i32, cmd: Cmd, rounds: u8, color: u32) {
    if let Cmd::Repeat(_) = cmd {
        stamp(
            canvas,
            (x - 7 * dot / 2, top),
            dot,
            art::times(rounds),
            color,
        );
    } else {
        stamp(canvas, (x - 5 * dot / 2, top), dot, art::glyph(cmd), color);
    }
}

fn draw_cmd(canvas: &mut Canvas, area: Area, cmd: Cmd, tall: bool) {
    let Area(x, y, w, h) = area;
    let fill = art::button(cmd).map_or(BUTTON, |fill| blend(ink(fill), 0, 77));
    canvas.rect(x, y, w, h, fill);
    canvas.border(x, y, w, h, EDGE);
    let (top, size, word) = if tall { (4, 2, 28) } else { (7, 1, h - 13) };
    mark(canvas, (area.middle().0, y + top), 4, cmd, FEWEST, ink(INK));
    canvas.centred(Area(x, y + word, w, 7 * size), size, cmd.word(), TEXT);
}

/// Клетка ленты: команда значком, блок цветом, выполняемая в рамке, отказ красным.
fn draw_slot(canvas: &mut Canvas, area: Area, console: &Console, i: usize) {
    let Area(x, y, w, h) = area;
    let tape = &console.tape;
    let Some(cmd) = tape.get(i) else {
        canvas.rect(x, y, w, h, BLANK);
        return canvas.border(x, y, w, h, blend(BLANK, DIM, 90));
    };
    let is_now = console.now == Some(i);
    let failed = is_now && console.why().is_some();
    let blocks = tape.blocks();
    let fill = art::fill(tape, &blocks, i).map_or(SLOT, ink);
    let fill = if failed { ink(STUCK) } else { fill };
    canvas.rect(x, y, w, h, fill);
    let band = (h / 12).max(3);
    let [outer, inner] = art::bands(tape, &blocks, i);
    if let Some(color) = outer {
        canvas.rect(x, y + h - band, w, band, ink(color));
    }
    if let Some(color) = inner {
        canvas.rect(x, y, w, band, ink(color));
    }
    canvas.border(x, y, w, h, blend(fill, DIM, 153));
    let is_repeat = matches!(cmd, Cmd::Repeat(_));
    let dot = if is_repeat { (w - 8) / 7 } else { (w - 14) / 5 };
    let rounds = console.rounds_shown(i).unwrap_or(FEWEST);
    let color = if failed { 0xffffff } else { ink(INK) };
    mark(
        canvas,
        (x + w / 2, y + (h - 5 * dot) / 2),
        dot,
        cmd,
        rounds,
        color,
    );
    if is_now && console.phase == Phase::Runs {
        for grow in 0..3 {
            canvas.border(x - grow, y - grow, w + 2 * grow, h + 2 * grow, NOW);
        }
    }
}

/// Черта перед клеткой, в которую встанет новая команда. За последней — у её правого края.
fn draw_caret(canvas: &mut Canvas, layout: &Layout, caret: usize) {
    let slot = Key::Slot(caret.min(LONG - 1));
    let slot = layout.keys.iter().find(|(key, _)| *key == slot);
    if let Some(&(_, Area(x, y, w, h))) = slot {
        let left = if caret < LONG { x - 4 } else { x + w + 1 };
        canvas.rect(left, y - 2, 3, h + 4, 0xffffff);
    }
}

/// Карта и её имя под ней.
fn draw_card(canvas: &mut Canvas, area: Area, card: &Card, title: &str, is_lit: bool, tall: bool) {
    let Area(x, y, w, h) = area;
    let size = 1 + i32::from(tall);
    let word = 7 * size;
    draw_face(canvas, Area(x, y, w, h - word - 4), &card.tape, is_lit);
    let words = cut(title, text::fit(w / size));
    let color = if is_lit { TEXT } else { DIM };
    canvas.centred(Area(x, y + h - word, w, word), size, &words, color);
}

/// Лицо карты: бумага со срезанным уголком, по верху клетки ленты цветами своих блоков, ниже по колонке
/// дырочек на клетку — биты её байта, младший внизу.
fn draw_face(canvas: &mut Canvas, Area(x, y, w, h): Area, tape: &Tape, is_lit: bool) {
    let corner = w.min(h) / 5;
    for row in 0..h {
        let from = (corner - row).max(0);
        canvas.rect(x + from, y + row, w - from, 1, CARD);
    }
    let (edge, thick) = if is_lit { (ON, 2) } else { (CARD_EDGE, 1) };
    canvas.rect(x + corner, y, w - corner, thick, edge);
    canvas.rect(x, y + h - thick, w, thick, edge);
    canvas.rect(x, y + corner, thick, h - corner, edge);
    canvas.rect(x + w - thick, y, thick, h, edge);
    for i in 0..corner {
        canvas.rect(x + corner - 1 - i, y + i, thick, 1, edge);
    }
    let (pad, gap) = if h < 30 { (2, 1) } else { (4, 2) };
    let long = LONG as i32;
    let step = (w - 2 * pad) / long;
    let band = (h * 4 / 25).max(3);
    let tall = (h - 2 * pad - band - gap) / 8;
    let left = x + (w - step * long) / 2;
    let top = y + pad + band + gap;
    let (blocks, bytes) = (tape.blocks(), tape.bytes());
    for i in 0..tape.len() {
        let u = left + i as i32 * step;
        let [outer, inner] = art::bands(tape, &blocks, i);
        let color = art::fill(tape, &blocks, i).or(inner).or(outer);
        if u - x >= corner {
            canvas.rect(u, y + pad, (step - 1).max(1), band, color.map_or(HOLE, ink));
        }
        // На кнопке карта мелкая, и дырочки на ней сливаются без просветов.
        let inset = i32::from(step > 2);
        let (wide, deep) = ((step - 2 * inset).max(1), (tall - 2 * inset).max(1));
        for bit in 0..8 {
            let v = top + (7 - bit) * tall + inset;
            if bytes[i] >> bit & 1 == 1 {
                canvas.rect(u + inset, v, wide, deep, HOLE);
            } else if inset > 0 {
                canvas.rect(u + inset + wide / 2, v + deep / 2, 1, 1, GUIDE);
            }
        }
    }
}
