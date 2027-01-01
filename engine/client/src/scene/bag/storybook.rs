//! «Моя сказка» (docs/adr/0039-answer-me.md, сорок восьмой проход): семь строчек, и к каждой выбирают картинку стрелками или
//! касанием. Готовую сказку показывают в театре у Большого дерева или отправляют другу: семь кадров с подписями. Открывают
//! окно с доски улик, а картинки и слова — в [`mur_glitch_core::theater::OwnTale`].
#[cfg(test)]
mod tests;

use super::{
    draw::{CELL, DIM, EDGE, PAPER, TEXT},
    press,
    sending::{Parcel, Photo, Sending, SEND, WRITES},
    steer::nearest,
    Area, Scene, Wish,
};
use crate::{
    leaflet::{INK, LEAF, PALE, RIM},
    render::Canvas,
    screen::{Device, STAGE},
    text, title,
};
use mur_glitch_core::{
    afar::ROUND,
    canvas,
    godot::Variant,
    math::Vec2,
    theater::{snapshot, OwnTale, Show, SNAPSHOT},
    world::Command,
};

const NAME: &str = "Моя сказка";
/// Кнопка на доске улик: так её называет и Кир.
pub(super) const INVITE: &str = "Сочини свою";
const SHOW: &str = "Показать в театре";
const LUCKY: &str = "Наугад";
const COPIED: &str = "Сказка скопирована. Вставь её в чат другу или в папку: Ctrl+V";

/// Сцена в точках.
const SCENE: (i32, i32) = (SNAPSHOT.0 as i32, SNAPSHOT.1 as i32);
const WOOD: u32 = 0xb07a48;

/// Листок для друга: по два кадра в ряду, под каждым — слова, а восьмой — кто его прислал. Чат открывают с телефона, и
/// высокий листок там виден крупнее широкого.
const COLUMNS: i32 = 2;
const LARGER: i32 = 3;
const PITCH: (i32, i32) = (140, 126);
const MARGIN: (i32, i32) = (8, 44);
const SHEET: (i32, i32) = (MARGIN.0 + COLUMNS * PITCH.0, MARGIN.1 + 4 * PITCH.1);
const ZOOM: usize = 4;

/// В какую секунду картинку снимают: сердечки ещё не растаяли, а на четвёртой глаз ещё не подмигнул.
fn still(step: usize) -> f64 {
    if step == 3 {
        0.4
    } else {
        1.
    }
}

/// Раскладка окна в обычном кадре. В широком оно стоит посередине.
struct Plan {
    big: i32,
    frame: Area,
    close: Area,
    head: (i32, i32),
    lucky: Area,
    /// Сцена выбранной строчки: угол и во сколько раз она крупнее. По бокам — стрелки.
    stage: (i32, i32),
    larger: i32,
    back: Area,
    next: Area,
    words: Area,
    /// Все семь кадров: первый, шаг и во сколько раз они крупнее.
    strip: (i32, i32),
    step: i32,
    small: i32,
    show: Area,
    send: Area,
}

/// Окно на весь экран телефона.
static THUMBS: Plan = Plan {
    big: 2,
    frame: Area(0, 0, STAGE.size.0, STAGE.size.1),
    close: Area(542, 4, 90, 34),
    head: (8, 14),
    lucky: Area(412, 4, 122, 34),
    stage: (188, 45),
    larger: 6,
    back: Area(128, 42, 52, 162),
    next: Area(460, 42, 52, 162),
    words: Area(8, 208, 624, 38),
    strip: (5, 252),
    step: 90,
    small: 2,
    show: Area(8, 312, 308, 42),
    send: Area(324, 312, 308, 42),
};

/// Окно под мышь.
static DESK: Plan = Plan {
    big: 1,
    frame: Area(54, 8, 532, 344),
    close: Area(563, 14, 15, 15),
    head: (62, 18),
    lucky: Area(470, 14, 84, 15),
    stage: (166, 38),
    larger: 7,
    back: Area(126, 35, 32, 188),
    next: Area(482, 35, 32, 188),
    words: Area(62, 228, 516, 34),
    strip: (118, 268),
    step: 60,
    small: 1,
    show: Area(62, 302, 250, 22),
    send: Area(328, 302, 250, 22),
};

/// Что нажимают в окне.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
enum Spot {
    /// Кадр ленты.
    Step(usize),
    /// Другая картинка этой строчки. Следующую даёт и касание самой сцены.
    Turn(i32),
    Stage,
    Lucky,
    Show,
    Send,
    Close,
}

/// Окно, пока оно открыто.
pub(in crate::scene) struct Storybook {
    /// Которую строчку сейчас выбирают.
    step: usize,
    /// Часы антенны в ту секунду, когда картинка сменилась: куклы играют её сначала.
    since: f64,
    pub(super) sending: Sending,
}

impl Plan {
    /// Сцена вместе со стрелками по бокам не сливается: кайма у неё своя.
    fn scene(&self) -> Area {
        let (x, y) = self.stage;
        Area(x, y, SCENE.0 * self.larger, SCENE.1 * self.larger)
    }

    fn photo(&self, step: usize) -> Area {
        let (x, y) = self.strip;
        let left = x + step as i32 * self.step;
        Area(left, y, SCENE.0 * self.small, SCENE.1 * self.small)
    }
}

impl Scene {
    fn storybook_plan(&self) -> &'static Plan {
        if self.phone {
            &THUMBS
        } else {
            &DESK
        }
    }

    pub(in crate::scene) fn open_storybook(&mut self) {
        self.close_window();
        self.end_touch();
        self.storybook = Some(Storybook {
            step: 0,
            since: self.world.aerial.time,
            sending: Sending::new(COPIED),
        });
        self.chirp(1.1);
    }

    fn storybook_spots(&self) -> Vec<(Spot, Area)> {
        let plan = self.storybook_plan();
        let steps = (0..ROUND).map(|step| (Spot::Step(step), plan.photo(step)));
        let mut spots = vec![
            (Spot::Stage, plan.scene()),
            (Spot::Turn(-1), plan.back),
            (Spot::Turn(1), plan.next),
            (Spot::Show, plan.show),
            (Spot::Send, plan.send),
            (Spot::Lucky, plan.lucky),
            (Spot::Close, plan.close),
        ];
        spots.extend(steps);
        spots
    }

    pub(super) fn storybook_under(&self) -> Option<press::Button> {
        press::button_at(self.cursor(), self.storybook_spots())
    }

    /// Ответ — просьба запомнить сказку в профиле.
    pub(super) fn press_storybook(&mut self) -> Option<Wish> {
        let at = self.cursor();
        let mut spots = self.storybook_spots().into_iter();
        let spot = spots.find(|(_, area)| area.holds(at)).map(|(spot, _)| spot);
        let is_outside = !self.phone && !self.storybook_plan().frame.holds(at);
        match spot {
            Some(Spot::Step(step)) => self.choose_step(step),
            Some(Spot::Turn(by)) => return self.change_picture(by),
            Some(Spot::Stage) => return self.change_picture(1),
            Some(Spot::Lucky) => {
                let salt = self.world.aerial.time.to_bits() ^ self.own_tale.number() as u64;
                return self.keep_tale(OwnTale::shuffled(salt));
            }
            Some(Spot::Show) => self.show_tale(),
            Some(Spot::Send) => self.send_tale(),
            Some(Spot::Close) => self.storybook = None,
            None if is_outside => self.storybook = None,
            None => {}
        }
        None
    }

    fn choose_step(&mut self, step: usize) {
        if let Some(book) = &mut self.storybook {
            (book.step, book.since) = (step, self.world.aerial.time);
        }
        self.chirp(1.2);
    }

    fn change_picture(&mut self, by: i32) -> Option<Wish> {
        let step = self.storybook.as_ref()?.step;
        self.keep_tale(self.own_tale.turned(step, by))
    }

    fn keep_tale(&mut self, tale: OwnTale) -> Option<Wish> {
        self.own_tale = tale;
        let book = self.storybook.as_mut()?;
        book.since = self.world.aerial.time;
        book.sending.told = None;
        self.chirp(1.2);
        Some(Wish::Set("story", "tale", Variant::Int(tale.number())))
    }

    /// Театр тут же, рядом с доской. А не может — окно скажет почему.
    fn show_tale(&mut self) {
        self.chirp(1.2);
        match self.world.replay_hitch() {
            Some(hitch) => {
                if let Some(book) = &mut self.storybook {
                    book.sending.tell(hitch);
                }
            }
            None => {
                self.storybook = None;
                self.ask(Command::TellTale(self.own_tale));
            }
        }
    }

    fn send_tale(&mut self) {
        let is_free = |book: &&mut Storybook| !book.sending.is_writing;
        if self.storybook.as_mut().filter(is_free).is_none() {
            return;
        }
        let mut dots = vec![0; (SHEET.0 * SHEET.1) as usize];
        let mut canvas = Canvas::new(&mut dots, SHEET);
        canvas.lang = self.lang;
        self.draw_comic(&mut canvas);
        let (brand, name) = (self.lang.text("Мур-Глитч"), self.lang.text(NAME));
        let parcel = Parcel::Card {
            photo: Photo {
                dots,
                wide: SHEET.0 as usize,
                zoom: ZOOM,
            },
            name: format!("{brand} - {name}"),
        };
        if let Some(book) = &mut self.storybook {
            book.sending.ask(Some(parcel));
        }
        self.chirp(1.2);
    }

    /// Рамка на шаг. Кадр ленты под рамкой сразу и выбран.
    pub(super) fn steer_storybook(&mut self, way: (i32, i32)) {
        let Some(book) = &self.storybook else {
            return;
        };
        let (plan, spots) = (self.storybook_plan(), self.storybook_spots());
        let at = self.cursor();
        let now = spots.iter().find(|(_, area)| area.holds(at));
        let Some(&(_, from)) = now.filter(|_| self.window.steered) else {
            return self.point_to(plan.photo(book.step));
        };
        // Сцена под рамкой — то же, что стрелка вправо: на ней не останавливаемся.
        let spots = spots.into_iter().filter(|(spot, _)| *spot != Spot::Stage);
        if let Some((spot, area)) = nearest(from, way, spots) {
            self.point_to(area);
            if let Spot::Step(step) = spot {
                self.choose_step(step);
            }
        }
    }

    /// Открытая страница для чтения вслух: которая строчка и какая у неё картинка.
    pub(in crate::scene) fn storybook_place(&self) -> Option<(usize, usize)> {
        let step = self.storybook.as_ref()?.step;
        Some((step, self.own_tale.pick(step)))
    }

    pub(in crate::scene) fn storybook_words(&self) -> String {
        let step = self.storybook.as_ref().map_or(0, |book| book.step);
        self.tell(self.own_tale.line(step))
    }

    // ---------------------------------------------------------------- РИСУНОК

    /// Кадр сказки: угол, крупность и сколько секунд его играют.
    fn draw_shot(&self, canvas: &mut Canvas, (x, y): (i32, i32), step: usize, at: (i32, f64)) {
        let (larger, time) = at;
        let time = if self.less_glitch { still(step) } else { time };
        let mut sketch = canvas::Canvas::default();
        sketch.aside(Vec2::new(x.into(), y.into()), |sketch| {
            let line = (Show::Own(self.own_tale), step);
            snapshot(sketch, line, larger as f32, time, self.look.fur());
        });
        canvas.sketch(&sketch.list);
    }

    pub(super) fn draw_storybook(&self, canvas: &mut Canvas, book: &Storybook) {
        let plan = self.storybook_plan();
        let Area(x, y, wide, tall) = plan.frame;
        title::panel(canvas, (x, y, wide, tall), EDGE, PAPER);
        let room = plan.lucky.0 - plan.head.0 - 8;
        match book.sending.told {
            Some((told, _)) => {
                let (size, rows) = text::settle(&self.tell(told), 1, (room, 24));
                canvas.rows((plan.head.0, plan.head.1 - 6), size, &rows, title::GOLD);
            }
            None => canvas.say(
                plan.head,
                plan.big,
                room,
                self.own_tale.title(),
                title::GOLD,
            ),
        }
        let push = |canvas: &mut Canvas, area: Area, words: &str, paper, live: bool| {
            let words = self.lang.text(words);
            self.draw_push(canvas, (area, plan.big), words, paper, live);
        };
        let plain = (CELL, EDGE);
        let cross = if self.phone { "Закрыть" } else { "×" };
        push(canvas, plan.close, cross, plain, true);
        push(canvas, plan.lucky, LUCKY, plain, true);
        for (area, arrow) in [(plan.back, "←"), (plan.next, "→")] {
            self.draw_push(canvas, (area, 2 * plan.big), arrow, plain, true);
        }

        let scene = plan.scene();
        edged(canvas, scene, WOOD, 3);
        let age = self.world.aerial.time - book.since;
        self.draw_shot(canvas, plan.stage, book.step, (plan.larger, age));
        let count = OwnTale::choices(book.step);
        let gap = 4 * plan.big;
        for i in 0..count {
            // Точка на картинку: сколько их и которая выбрана.
            let left = scene.0 + scene.2 - 4 - (count - i) as i32 * gap;
            let is_chosen = i == self.own_tale.pick(book.step);
            let color = if is_chosen { title::GOLD } else { EDGE };
            canvas.rect(left, scene.1 + 4, gap - 2, gap - 2, color);
        }

        let line = self.tell(self.own_tale.line(book.step));
        let Area(left, top, across, down) = plan.words;
        let (size, rows) = text::settle(&line, 2, (across, down));
        let step = 7 * size + 4;
        let first = top + (down - rows.len() as i32 * step) / 2;
        for (row, words) in (0..).zip(&rows) {
            canvas.centred(
                Area(left, first + row * step, across, step),
                size,
                words,
                TEXT,
            );
        }

        for step in 0..ROUND {
            let photo = plan.photo(step);
            let is_chosen = step == book.step;
            let color = if is_chosen { title::GOLD } else { EDGE };
            edged(canvas, photo, color, 1);
            let time = if is_chosen { age } else { still(step) };
            self.draw_shot(canvas, (photo.0, photo.1), step, (plan.small, time));
        }

        push(canvas, plan.show, SHOW, (title::CHOSEN, title::MINT), true);
        let is_free = !book.sending.is_writing;
        let words = if is_free { SEND } else { WRITES };
        push(canvas, plan.send, words, plain, is_free);
        if self.window.steered {
            let (at, spots) = (self.cursor(), self.storybook_spots());
            if let Some((_, area)) = spots.into_iter().find(|(_, area)| area.holds(at)) {
                canvas.steered(area);
            }
        }
        if !self.phone {
            let way = self.tell(match self.device {
                Device::Gamepad => "Крестовина - выбрать. A - нажать. B - закрыть",
                _ => "ЛКМ по сцене - другая картинка. E - закрыть",
            });
            canvas.label(plan.head.0, y + tall - 14, 1, &way, DIM);
        }
    }

    /// Листок для друга: вся сказка по кадрам. Он же ляжет в файл.
    fn draw_comic(&self, canvas: &mut Canvas) {
        let (wide, tall) = SHEET;
        canvas.rect(0, 0, wide, tall, RIM);
        canvas.rect(1, 1, wide - 2, tall - 2, LEAF);
        let (left, head) = MARGIN;
        let title = self.tell(self.own_tale.title());
        let (size, rows) = text::settle(&title, 2, (wide - 2 * left, head - 8));
        let high = rows.len() as i32 * (7 * size + 4) - 4;
        canvas.rows((left, (head - high) / 2), size, &rows, INK);
        let photo = (SCENE.0 * LARGER, SCENE.1 * LARGER);
        let corner = |cell: i32| {
            let (column, row) = (cell % COLUMNS, cell / COLUMNS);
            (left + column * PITCH.0, MARGIN.1 + row * PITCH.1)
        };
        for step in 0..ROUND {
            let (x, y) = corner(step as i32);
            edged(canvas, Area(x, y, photo.0, photo.1), INK, 1);
            self.draw_shot(canvas, (x, y), step, (LARGER, still(step)));
            let words = self.tell(self.own_tale.line(step));
            let room = (photo.0, PITCH.1 - photo.1 - 8);
            let (size, rows) = text::settle(&words, 1, room);
            canvas.rows((x, y + photo.1 + 5), size, &rows, INK);
        }
        let (x, y) = corner(ROUND as i32);
        let middle = x + photo.0 / 2;
        let sewn = Some(self.own_sewn().embroidery());
        title::kitty(canvas, (middle, y + photo.1 / 2), self.look, sewn);
        for (row, words, ink) in [(0, NAME, INK), (1, "Мур-Глитч", PALE)] {
            let place = Area(x, y + photo.1 / 2 + 24 + row * 12, photo.0, 9);
            canvas.centred(place, 1, self.lang.text(words), ink);
        }
    }
}

/// Рамка вокруг этого места.
fn edged(canvas: &mut Canvas, Area(x, y, wide, tall): Area, color: u32, thick: i32) {
    let (across, down) = (wide + 2 * thick, tall + 2 * thick);
    canvas.rect(x - thick, y - thick, across, down, color);
}
