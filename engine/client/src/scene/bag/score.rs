//! «Моя песня»: имена, записанные нотами (docs/adr/0039-answer-me.md, сорок первый проход). Тут песню можно послушать, когда
//! захочется, и отправить другу — звуком, без игры. Открывают её со страницы «История» журнала. Лист рисует
//! [`mur_glitch_core::echo::staff`], а звучит та же песня, что и сама по себе: [`crate::scene::tune`].
#[cfg(test)]
mod tests;

use super::{
    draw::{CELL, DIM, EDGE, PAPER, TEXT, TITLE},
    press,
    steer::nearest,
    Area, Scene, TOLD,
};
use crate::{
    render::Canvas,
    scene::echo::NOTES,
    screen::{Device, STAGE},
    text, title,
};
use mur_glitch_core::{
    canvas,
    echo::{
        song::{SCALE, SYLLABLES},
        staff::{head, Staff},
        tone,
    },
    math::Vec2,
    sound::tune::{Tune, WHOLE},
    world::tune::{Choir, Sung},
};

const OWN: &str = "Моя песня";
const COMMON: &str = "Наша песня";
const STARS: &str = "Песня звёзд";
const CRADLE: &str = "Песня нового мира";
const LISTEN: &str = "Послушать";
const STOP: &str = "Остановить";
const SEND: &str = "Отправить другу";
const WRITES: &str = "Записываю…";
/// Чем кончилась отправка.
const COPIED: &str = "Песня скопирована. Вставь её в чат другу или в папку: Ctrl+V";
const FAILED: &str = "Не получилось. Попробуй ещё раз";
const MUTED: &str = "Звук выключен. Включить его можно на паузе";

/// Бумага и чернила.
const LEAF: u32 = 0xf6e9c8;
const RIM: u32 = 0xa08c78;
const INK: u32 = 0x33242e;
const PALE: u32 = 0x8a7565;
/// Поля листа, высота ключа внизу и место под кружок рядом со слогом.
const MARGIN: (i32, i32) = (10, 6);
const KEY: i32 = 46;
const DOT: i32 = 15;

/// Раскладка окна в обычном кадре. В широком оно стоит посередине.
struct Plan {
    big: i32,
    frame: Area,
    close: Area,
    head: (i32, i32),
    /// Листать песни, а между стрелками — которая это.
    back: Area,
    next: Area,
    leaf: Area,
    listen: Area,
    send: Area,
}

/// Окно на весь экран телефона.
static THUMBS: Plan = Plan {
    big: 2,
    frame: Area(0, 0, STAGE.size.0, STAGE.size.1),
    close: Area(542, 4, 90, 34),
    head: (8, 14),
    back: Area(360, 4, 40, 34),
    next: Area(494, 4, 40, 34),
    leaf: Area(6, 46, 628, 262),
    listen: Area(6, 316, 308, 38),
    send: Area(326, 316, 308, 38),
};

/// Окно под мышь.
static DESK: Plan = Plan {
    big: 1,
    frame: Area(54, 8, 532, 344),
    close: Area(563, 14, 15, 15),
    head: (62, 18),
    back: Area(414, 14, 15, 15),
    next: Area(494, 14, 15, 15),
    leaf: Area(62, 36, 516, 262),
    listen: Area(62, 306, 252, 22),
    send: Area(326, 306, 252, 22),
};

/// Что нажимают в окне.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
enum Spot {
    Listen,
    Send,
    /// Прежняя песня и следующая.
    Turn(i32),
    Close,
}

/// Песня, которую просят записать: она сама и имя файла.
pub(crate) struct Record {
    pub tune: Tune,
    pub name: String,
}

/// Окно, пока оно открыто.
pub(in crate::scene) struct Score {
    /// Которая из песен этого края.
    page: usize,
    /// Песню попросили записать. Забирает её [`App`](crate::App), и пока он пишет, кнопка ждёт.
    record: Option<Record>,
    is_writing: bool,
    /// Чем кончилась отправка и сколько секунд этому ещё висеть.
    told: Option<(&'static str, f64)>,
}

impl Scene {
    fn score_plan(&self) -> &'static Plan {
        if self.phone {
            &THUMBS
        } else {
            &DESK
        }
    }

    /// Есть ли что показать: в этом краю поют хотя бы одно имя.
    pub(super) fn has_score(&self) -> bool {
        !self.songs().is_empty()
    }

    pub(in crate::scene) fn open_score(&mut self) {
        self.close_window();
        self.end_touch();
        self.score = Some(Score {
            page: 0,
            record: None,
            is_writing: false,
            told: None,
        });
        self.chirp(1.1);
    }

    /// Ответ на отправку гаснет, а петь стало не о ком — закрывается и окно.
    pub(crate) fn step_score(&mut self, seconds: f64) {
        let count = self.score.as_ref().map(|_| self.songs().len());
        let Some(score) = &mut self.score else {
            return;
        };
        match count {
            Some(count) if count > 0 => score.page = score.page.min(count - 1),
            _ => return self.score = None,
        }
        if let Some((_, left)) = &mut score.told {
            *left -= seconds;
        }
        score.told.take_if(|(_, left)| *left <= 0.);
    }

    /// Песня, которую пора записать.
    pub(crate) fn take_record(&mut self) -> Option<Record> {
        let score = self.score.as_mut()?;
        let record = score.record.take()?;
        score.is_writing = true;
        Some(record)
    }

    /// Песню записали и отправили, или не вышло. На телефоне дальше спрашивает он сам.
    pub(crate) fn record_sent(&mut self, done: bool) {
        let is_phone = self.phone;
        if let Some(score) = &mut self.score {
            score.is_writing = false;
            score.told = match done {
                true if is_phone => None,
                true => Some((COPIED, 2. * TOLD)),
                false => Some((FAILED, TOLD)),
            };
        }
    }

    /// Песня на открытой странице.
    fn score_choir(&self, score: &Score) -> Choir {
        let mut songs = self.songs();
        songs.truncate(score.page + 1);
        songs.pop().unwrap_or_default()
    }

    fn score_title(&self, choir: &Choir) -> &'static str {
        match choir.first() {
            Some((Sung::Star(_), _)) => STARS,
            Some((Sung::Isle(_), _)) => CRADLE,
            _ if self.party.is_some() => COMMON,
            _ => OWN,
        }
    }

    fn score_spots(&self) -> Vec<(Spot, Area)> {
        let plan = self.score_plan();
        let mut spots = vec![(Spot::Listen, plan.listen), (Spot::Send, plan.send)];
        if self.songs().len() > 1 {
            spots.extend([(Spot::Turn(-1), plan.back), (Spot::Turn(1), plan.next)]);
        }
        spots.push((Spot::Close, plan.close));
        spots
    }

    pub(super) fn score_under(&self) -> Option<press::Button> {
        press::button_at(self.cursor(), self.score_spots())
    }

    pub(super) fn press_score(&mut self) {
        let at = self.cursor();
        let mut spots = self.score_spots().into_iter();
        let spot = spots.find(|(_, area)| area.holds(at)).map(|(spot, _)| spot);
        let is_outside = !self.phone && !self.score_plan().frame.holds(at);
        match spot {
            Some(Spot::Listen) => self.listen_score(),
            Some(Spot::Send) => self.send_score(),
            Some(Spot::Turn(step)) => self.turn_score(step),
            Some(Spot::Close) => self.score = None,
            None if is_outside => self.score = None,
            None => {}
        }
    }

    /// Песня звучит сразу, а звучит уже — смолкает. Звук выключен — об этом скажут.
    fn listen_score(&mut self) {
        let page = self.score.as_ref().map_or(0, |score| score.page);
        if let Some(score) = self.score.as_mut().filter(|_| self.sound == 0) {
            score.told = Some((MUTED, TOLD));
            return;
        }
        if self.music.sings_song(page) {
            self.music.stop();
        } else {
            self.sing_now(page);
        }
    }

    fn send_score(&mut self) {
        let Some(score) = self.score.as_ref().filter(|score| !score.is_writing) else {
            return;
        };
        let choir = self.score_choir(score);
        let names: Vec<_> = choir.iter().map(|(_, name)| name.clone()).collect();
        let title = self.lang.text(self.score_title(&choir));
        let record = Tune::of(&names, self.world.tune_mood(), 0).map(|tune| Record {
            tune,
            name: format!("{} - {title}", self.lang.text("Мур-Глитч")),
        });
        if let Some(score) = &mut self.score {
            (score.record, score.told) = (record, None);
        }
        self.chirp(1.2);
    }

    fn turn_score(&mut self, step: i32) {
        let count = self.songs().len().max(1) as i32;
        if let Some(score) = &mut self.score {
            score.page = (score.page as i32 + step).rem_euclid(count) as usize;
            self.chirp(1.2);
        }
    }

    pub(super) fn steer_score(&mut self, way: (i32, i32)) {
        let spots = self.score_spots();
        let at = self.cursor();
        let now = spots.iter().find(|(_, area)| area.holds(at));
        let Some(&(_, from)) = now.filter(|_| self.window.steered) else {
            return self.point_to(self.score_plan().listen);
        };
        if let Some((_, area)) = nearest(from, way, spots.into_iter()) {
            self.point_to(area);
        }
    }

    // ---------------------------------------------------------------- РИСУНОК

    pub(super) fn draw_score(&self, canvas: &mut Canvas, score: &Score) {
        let plan = self.score_plan();
        let choir = self.score_choir(score);
        let Area(x, y, wide, tall) = plan.frame;
        title::panel(canvas, (x, y, wide, tall), EDGE, PAPER);
        let count = self.songs().len();
        let room = if count > 1 { plan.back.0 } else { plan.close.0 } - plan.head.0 - 8;
        match score.told {
            Some((told, _)) => {
                let (size, rows) = text::settle(&self.tell(told), 1, (room, 20));
                canvas.rows((plan.head.0, plan.head.1 - 4), size, &rows, title::GOLD);
            }
            None => canvas.say(plan.head, plan.big, room, self.score_title(&choir), TITLE),
        }
        let push = |canvas: &mut Canvas, area: Area, words: &str, live: bool| {
            let words = self.lang.text(words);
            self.draw_push(canvas, (area, plan.big), words, (CELL, EDGE), live);
        };
        push(
            canvas,
            plan.close,
            if self.phone { "Закрыть" } else { "×" },
            true,
        );
        if count > 1 {
            push(canvas, plan.back, "←", true);
            push(canvas, plan.next, "→", true);
            let left = plan.back.0 + plan.back.2;
            let between = Area(left, plan.back.1, plan.next.0 - left, plan.back.3);
            let words = format!("{}/{count}", score.page + 1);
            canvas.centred(between, plan.big, &words, TEXT);
        }
        let sings = self.music.sings_song(score.page);
        push(canvas, plan.listen, if sings { STOP } else { LISTEN }, true);
        let words = if score.is_writing { WRITES } else { SEND };
        push(canvas, plan.send, words, !score.is_writing);
        self.draw_song(canvas, plan, &choir);
        if !self.phone {
            let way = self.tell(match self.device {
                Device::Gamepad => "Крестовина - выбрать. A - нажать. B - закрыть",
                _ => "Чем выше голос, тем выше нота. E - закрыть",
            });
            canvas.label(plan.head.0, y + tall - 14, 1, &way, DIM);
        }
    }

    /// Лист: ноты, над тактом — что так зовут, под нотами — слоги. Пока имён меньше семи, видно, сколько ещё тут места.
    fn draw_song(&self, canvas: &mut Canvas, plan: &Plan, choir: &Choir) {
        let Area(x, y, wide, tall) = plan.leaf;
        title::panel(canvas, (x, y, wide, tall), RIM, LEAF);
        let (side, top) = MARGIN;
        let room = (f64::from(wide - 2 * side), f64::from(tall - 2 * top));
        let staff = Staff::new(choir.len().max(WHOLE), room);
        let names: Vec<_> = choir.iter().map(|(_, name)| name.clone()).collect();
        let sung = self.music.syllable();
        let sung = sung.and_then(|(who, syllable, loud)| {
            let bar = choir.iter().position(|(own, _)| *own == who)?;
            Some((bar, syllable, loud))
        });
        let corner = (x + side, y + top);
        let mut sketch = canvas::Canvas::default();
        sketch.aside(Vec2::new(corner.0.into(), corner.1.into()), |sketch| {
            staff.draw(sketch, &names, sung, self.less_glitch);
        });
        canvas.sketch(&sketch.list);
        let size = if staff.rows() < 3 { plan.big } else { 1 };
        if staff.tall() as i32 + KEY <= tall - 2 * top {
            self.draw_song_key(canvas, plan);
        }
        // Размер песни — три четверти, как у колыбельной.
        for (row, digit) in ["3", "4"].into_iter().enumerate() {
            canvas.label(
                corner.0 + 28,
                corner.1 + 25 + 16 * row as i32,
                2,
                digit,
                INK,
            );
        }
        for (i, (who, name)) in choir.iter().enumerate().take(Staff::MOST) {
            let bar = staff.bar(i);
            let words = self.lang.shown(&self.singer(*who)).into_owned();
            let left = corner.0 + bar.x as i32 + 6;
            let high = corner.1 + bar.y as i32 + 5 - 2 * size;
            canvas.say((left, high), size, bar.w as i32 - 10, &words, PALE);
            for (n, syllable) in name.syllables().into_iter().enumerate() {
                let shown = self.lang.shown(&syllable).into_owned();
                let at = staff.note(i, name, n);
                let middle = corner.0 + at.x as i32;
                let low = corner.1 + staff.words(i) as i32;
                canvas.label(
                    middle - text::width(&shown, size) / 2,
                    low,
                    size,
                    &shown,
                    INK,
                );
            }
        }
    }

    /// Ключ к нотам: каким цветом какой слог и какая это нота мяу-пианино. По нему песню можно и сыграть.
    fn draw_song_key(&self, canvas: &mut Canvas, plan: &Plan) {
        let Area(x, y, wide, tall) = plan.leaf;
        let (side, size) = (MARGIN.0, plan.big);
        let top = y + tall - KEY;
        canvas.rect(x + side, top, wide - 2 * side, 1, RIM);
        let cell = (wide - 2 * side) / SYLLABLES.len() as i32;
        let mut sketch = canvas::Canvas::default();
        for (step, syllable) in SYLLABLES.into_iter().enumerate() {
            let middle = x + side + cell * step as i32 + cell / 2;
            let words = self.lang.shown(syllable).into_owned();
            let left = middle - (DOT + text::width(&words, size)) / 2;
            let row = top + 8;
            let at = Vec2::new((left + 5).into(), (row + 7 * size / 2).into());
            head(&mut sketch, at, tone(SCALE[step]));
            canvas.label(left + DOT, row, size, &words, INK);
            let note = self.lang.text(NOTES[step]);
            let low = row + 7 * size + 5;
            canvas.label(middle - text::width(note, size) / 2, low, size, note, PALE);
        }
        canvas.sketch(&sketch.list);
    }

    /// Кого так зовут: место за озером, островок или звезда.
    fn singer(&self, who: Sung) -> String {
        match who {
            Sung::Far(shape) => shape.name().into(),
            Sung::Isle(isle) => {
                let cradle = self.world.cradle.as_ref();
                let place = cradle.and_then(|cradle| cradle.places().get(isle));
                place.map_or_else(String::new, |place| place.model.name().into())
            }
            // Звезду зовут только по имени, а оно и так под нотами.
            Sung::Star(_) => String::new(),
        }
    }
}
