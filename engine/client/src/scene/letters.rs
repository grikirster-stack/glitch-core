//! Письма и дневник там, где их читают (scripts/world/letter_marks.gd): конверты над терминалами
//! края, чьё письмо ещё не сложено, и листок над тем, который котик только что прочёл. Рисунок
//! конверта и слова листков — engine/src/letters.rs.
//!
//! У кусочка письма есть и картинка (docs/adr/0039-answer-me.md, шестьдесят пятый проход), у главы дневника — тоже (шестьдесят
//! седьмой): её поймёт и тот, кто ещё не читает. На мониторе она рядом со словами, а на телефоне — на своём листке, перед ними.
//! Записку показывает листочек с одним рисунком (семьдесят второй проход): слова к нему говорит лента.
//!
//! Справа у листка язычок с динамиком (семьдесят пятый проход): коснулся — и игра читает вслух.
//!
//! Таким же листком приходит и [открытка](card) от соседа из другого мира (семьдесят девятый проход).
mod card;

pub(super) use card::Mailbox;

use super::{
    aloud::{seat_tone, TWIN},
    now::{holds, Area},
    Scene, STEP,
};
use crate::{render::Canvas, screen::Device, text};
use mur_glitch_core::{
    body::center,
    campaign::comic::{self, Scrap, Viewer, SCRAP, SIZE, SMALL, STILL},
    canvas::{self, Rect},
    letters::{self, Sheet},
    lore::Page,
    math::Vec2,
    sound::Cue,
    terrain::Biome,
    world::{Reply, Told},
};
use std::vec::IntoIter;

/// Листок уходит, если от него отошли дальше стольких точек.
const FAR: f64 = 260.;
/// Секунд, за которые листок вырастает и гаснет: как облачко реплики.
const GROW: f64 = 0.2;
const FADE: f64 = 0.4;
/// Поля вокруг слов, до края кадра и до соседних плашек.
const PAD: (i32, i32) = (8, 7);
const GAP: i32 = 3;
/// Картинка в рамке — рядом со словами и на своём листке — и просвет между ней и словами.
pub(super) const PICTURE: (i32, i32) = (SMALL.0 + 2, SMALL.1 + 2);
pub(super) const LARGE: (i32, i32) = (SIZE.0 + 2, SIZE.1 + 2);
const ASIDE: i32 = 7;
/// Записок за один раз находят не больше стольких. Прибавилось больше — их принесли из другого края.
const FOUND: usize = 3;
/// Букв в строке, если места вдоволь: крупных пальцу и обычных мыши. Меньше стольких не бывает.
const LETTERS: [usize; 2] = [46, 34];
const NARROW: usize = 18;
/// Рваный край: ширина зубчика, высота и шаг.
const TOOTH: (i32, i32) = (3, 2);
const TEETH: i32 = 6;
/// Язычок с динамиком: сторона, на сколько он ниже верха листка и во сколько раз крупнее рисунок — под мышь и под палец. Столько секунд
/// динамик подпрыгивает: вот куда нажать.
const TAB: [i32; 2] = [20, 34];
const LOWER: i32 = 6;
const SPEAKER: [i32; 2] = [2, 3];
const HOPS: f64 = 2.5;
/// Голос читает листок дольше, чем глаза, но если он застрял, листок не висит дольше стольких секунд.
const HELD: f64 = 60.;
/// Конверт не выходит за клетку терминала дальше.
const REACH: f32 = 42.;
/// Табличка запаса пруда задевает конверт, если до её верха меньше стольких точек вбок и по высоте. Над ней он и прыгает.
const PLATE: (f64, f64) = (34., 16.);
const OVER: f64 = 2.;
/// Играют и те, кто ещё не читает. Подсказка одна на мир, вместе с первой же страницей. С геймпада до динамика не дотянуться.
const LISTEN: &str = "Хочешь послушать? Нажми на динамик у листка!";
const LISTEN_PAD: &str = "Хочешь послушать? Пауза → «Настройки» → «Вслух»";
/// Дочитали последний кусочек: письмо можно не только прочесть, но и прожить. С каждого письма зовут по разу.
const INVITE: &str = "Письмо сложено — войди в него! (J → «Письма»)";

const EDGE: u32 = 0x4a3524;
const TITLE: u32 = 0xa05a2c;
/// Чем пишут и на чём: семёрка — чернилами на бумаге, а двойник — тенью.
const PAPER: (u32, u32) = (0x33242e, 0xf6e9c8);
const SHADE: (u32, u32) = (0xe9ddfb, 0x3a2b4e);
/// Динамик, который читает.
const LOUD: u32 = 0x1f8a63;

/// Листок, который висит, и те, что покажут за ним.
pub(super) struct Paper {
    sheet: Sheet,
    rest: IntoIter<Sheet>,
    /// Низ листка, точка мира.
    at: Vec2,
    left: f64,
    age: f64,
    /// Тон того, кто его написал.
    tone: i8,
    /// Письмо этого края теперь сложено: дочитают — позовут в него войти.
    invites: Option<Biome>,
    /// Пока висела картинка, голос прочёл слова следующего листка.
    is_told: bool,
}

/// Листок, разложенный по кадру.
struct Place {
    area: Area,
    /// Сторона язычка с динамиком справа. У листочка записки его нет.
    tab: i32,
    big: i32,
    /// Где слова: правее картинки. Ей не хватило места — с самого края.
    left: i32,
    /// Какого размера картинка вместе с рамкой.
    picture: Option<(i32, i32)>,
    /// Строки. `true` — это ещё заголовок.
    rows: Vec<(String, bool)>,
}

impl Paper {
    fn new(sheets: Vec<Sheet>, at: Vec2, tone: i8) -> Option<Self> {
        let mut rest = sheets.into_iter();
        let sheet = rest.next()?;
        Some(Self {
            left: sheet.time(),
            sheet,
            rest,
            at,
            age: 0.,
            tone,
            invites: None,
            is_told: false,
        })
    }

    /// Дочитали: на том же месте следующий.
    fn turn(mut self) -> Option<Self> {
        if self.is_told {
            self.rest.next();
        }
        let next = Self::new(self.rest.collect(), self.at, self.tone)?;
        Some(Self {
            invites: self.invites,
            ..next
        })
    }

    /// На листке одна картинка, а слова к ней — на следующем.
    fn is_picture(&self) -> bool {
        let Sheet {
            drawn, card, text, ..
        } = &self.sheet;
        (drawn.is_some() || card.is_some()) && text.is_empty()
    }
}

impl Place {
    fn voice(&self) -> Option<Area> {
        let [x, y, wide, _] = self.area;
        (self.tab > 0).then_some([x + wide, y + LOWER, self.tab, self.tab])
    }
}

impl Scene {
    /// Конверты видно и ночью. Дома писем нет, зато лежит дневник: с первого стука конверт один — над
    /// терминалом лагеря, где про этот стук написано, а прочли его — над каждым, пока в журнале не все главы.
    pub(super) fn draw_letters(&self, sketch: &mut canvas::Canvas, frame: Rect) {
        let world = &self.world;
        let is_everywhere = world.next_letter().is_some() || world.diary_goes_on();
        let diary = world.diary_terminal();
        let terminals = world.land.terminals.iter();
        for terminal in terminals.filter(|t| is_everywhere || diary == Some(t.cell)) {
            let at = center((terminal.cell.x, terminal.cell.y));
            if frame.grow(REACH).contains(at.x, at.y) {
                sketch.move_to(at.offset(0., -self.envelope_lift(at)));
                letters::envelope(sketch, world.clock.seconds);
            }
        }
        self.draw_mail(sketch, frame);
        self.draw_addressee(sketch, frame);
        sketch.move_to(Vec2::default());
    }

    /// На сколько поднять конверт над этим терминалом: в лагере рядом пруд, и «3/3» на его табличке видно под конвертом.
    fn envelope_lift(&self, terminal: Vec2) -> f64 {
        let low = terminal.y() - letters::LIFT;
        let plates = self.world.critters.labels.iter().map(|label| label.at);
        let beside = plates.filter(|plate| {
            let (right, down) = (plate.x() - terminal.x(), plate.y() - low);
            right.abs() < PLATE.0 && down.abs() < PLATE.1
        });
        let lifts = beside.map(|plate| low - plate.y() + OVER);
        lifts.fold(0., f64::max)
    }

    /// Прочитали терминал — листок. Пока открыто окно, он ждёт, а ушли от него — остальное в
    /// журнале.
    pub(super) fn step_paper(&mut self) {
        if let Some(Reply::Read(cell, Told::Page(page))) = self.world.reply {
            let diary = &self.world.diary;
            let whole = matches!(page, Page::Letter { land, .. } if diary.is_whole(land));
            // Листки на языке игрока: ядро собирает тексты семёрки на нём, а заголовок переводит словарь.
            let tales = self.world.tales_in(self.lang.tongue());
            let mut sheets = letters::sheets(&tales, page, whole);
            for sheet in &mut sheets {
                sheet.title = self.lang.shown(&sheet.title).into_owned();
            }
            let at = letters::above(center((cell.x, cell.y)));
            let sheets = self.spread(sheets, at);
            let tone = match page {
                Page::Letter { land, .. } => seat_tone(land.into()),
                Page::Chapter(_) => 0,
            };
            // В общем мире остальных ждать не заставишь: туда в письмо входят только из меню.
            let land = match page {
                Page::Letter { land, .. } if whole && !self.is_shared() => Some(land),
                _ => None,
            };
            let land = land.and_then(|land| Biome::ALL.get(usize::from(land) + 1).copied());
            let invites = land.filter(|&land| !self.story.invited.has(land));
            self.paper = Paper::new(sheets, at, tone).map(|paper| Paper { invites, ..paper });
            if diary.pages().count() == 1 && !self.reads_aloud {
                let is_pad = self.device == Device::Gamepad;
                self.say(if is_pad { LISTEN_PAD } else { LISTEN });
            }
        }
        self.catch_scrap();
        let Some(mut paper) = self.paper.take() else {
            return;
        };
        if !self.has_window() {
            let before = paper.age;
            paper.left -= STEP;
            paper.age += STEP;
            self.cues.extend(self.hear_page(&paper, before));
            if self.aloud.holds_paper && paper.age < HELD {
                paper.left = paper.left.max(FADE);
                paper.is_told |= paper.is_picture();
            }
        }
        // Кому читают вслух, тот слушает и на ходу.
        let is_left = paper.at.distance_to(self.world.hero.position) > FAR;
        if is_left && !self.aloud.is_on {
            paper.rest = Vec::new().into_iter();
            paper.left = paper.left.min(FADE);
        }
        if paper.left > 0. {
            self.paper = Some(paper);
            return;
        }
        let invites = paper.invites;
        self.paper = paper.turn();
        if let Some(land) = invites.filter(|_| self.paper.is_none()) {
            self.story.invited.note(land);
            self.say(INVITE);
        }
    }

    /// Нашли записку — в шкатулке тени, у терминала или в небесном тайнике, — и листочек с её рисунком вылетает над
    /// котиком. Чужого листка он не закрывает.
    fn catch_scrap(&mut self) {
        let diary = &self.world.diary;
        let before = std::mem::replace(&mut self.read_notes, diary.saved_notes().count());
        let is_found = (before + 1..=before + FOUND).contains(&self.read_notes);
        if !is_found || self.paper.is_some() {
            return;
        }
        let tales = self.world.tales();
        let note = diary.saved_notes().next_back();
        let sheet = letters::scrap(note.and_then(|note| tales.note_gist(note)));
        let at = letters::above(self.world.hero.position);
        self.paper = Paper::new(vec![sheet], at, 0);
    }

    /// Что слышно с картинки на листке в этот шаг. Пока читают вслух, она молчит: голосу не мешает.
    fn hear_page(&self, paper: &Paper, before: f64) -> Vec<Cue> {
        let Some(page) = paper.sheet.drawn.filter(|_| !self.reads_aloud) else {
            return Vec::new();
        };
        let notes = comic::page_notes(page).iter();
        let due = notes.filter(|&&(at, ..)| (before..paper.age).contains(&at));
        let cues = due.map(|&(_, sound, volume, pitch)| Cue {
            sound,
            at: None,
            volume,
            pitch: pitch.into(),
        });
        cues.collect()
    }

    /// Нажали на динамик у листка: игра читает вслух или замолкает.
    pub fn press_voice(&mut self, at: (i32, i32)) -> bool {
        let paper = self.paper.as_ref().filter(|_| !self.has_window());
        let voice = paper.and_then(|paper| self.place_paper(paper).voice());
        if !voice.is_some_and(|area| holds(area, at)) {
            return false;
        }
        self.learnt = Some(self.flip_voice());
        self.chirp(1.2);
        true
    }

    /// Что на листке, для чтения вслух: слова, тон автора и сколько секунд он висит. Пока висит картинка, читают слова к ней.
    pub(super) fn paper_words(&self) -> Option<(String, i8, f64)> {
        let paper = self.paper.as_ref().filter(|paper| paper.age > 0.)?;
        let sheet = if paper.is_picture() {
            paper.rest.as_slice().first()?
        } else {
            &paper.sheet
        };
        let Sheet {
            title,
            text,
            is_twin,
            ..
        } = sheet;
        if text.is_empty() {
            return None;
        }
        // «Письмо из края «Снег» · 1/3»: счёт кусочков голосу ни к чему.
        let title = title.split(" · ").next().unwrap_or_default();
        let words = [title, &self.labels().line(text)].join(" · ");
        Some((words, if *is_twin { TWIN } else { paper.tone }, paper.age))
    }

    /// Где висит листок. `None` — читать нечего, или его закрыло окно.
    pub(super) fn paper_area(&self) -> Option<Area> {
        let paper = self.paper.as_ref().filter(|_| !self.has_window())?;
        let place = self.place_paper(paper);
        let [x, y, wide, tall] = place.area;
        Some([x, y, wide + place.tab, tall])
    }

    fn place_paper(&self, paper: &Paper) -> Place {
        self.place_sheet(&paper.sheet, paper.at)
    }

    /// Листок встаёт над своим терминалом мимо полосок котика, миникарты и кнопок, а мышкой — и
    /// мимо карточки: пальцу буквы нужны крупные, и рядом с ней им тесно.
    fn place_sheet(&self, sheet: &Sheet, at: Vec2) -> Place {
        let big = if self.phone { 2 } else { 1 };
        let words = self.labels().line(&sheet.text);
        let (middle, low) = self.onto((at.x as i32, at.y as i32));
        let north = self.shape.insets[1] + GAP;
        let mut blocks = vec![self.bars_area(), self.map_area()];
        blocks.extend(self.pad_areas().into_iter().chain(self.team_area()));
        blocks.extend(self.card_area().filter(|_| big == 1));
        let tab = sheet.scrap.map_or(TAB[big as usize - 1], |_| 0);
        // Берём просвет, куда листок влезет вместе с язычком, и ближний к терминалу. Тесно везде — самый широкий.
        let stand = |wide: i32, tall: i32| {
            let y = (low - tall - TOOTH.1).max(north);
            let full = wide + tab;
            let beside = |(from, to): (i32, i32)| (middle - wide / 2).min(to - full).max(from);
            let gaps = self.gaps(&blocks, (y, y + tall + TOOTH.1));
            let gap = gaps.into_iter().min_by_key(|&(from, to)| {
                let off = (beside((from, to)) + wide / 2 - middle).abs();
                ((full + from - to).max(0), off)
            });
            let gap = gap.unwrap_or((0, self.shape.size.0));
            ([beside(gap), y, wide, tall], gap.1 - gap.0 - tab)
        };
        if sheet.text.is_empty() {
            let picture = match (&sheet.card, sheet.scrap) {
                (Some(_), _) => card::LARGE,
                (_, Some(_)) => SCRAP,
                _ => LARGE,
            };
            let (area, _) = stand(picture.0 + 2 * PAD.0, picture.1 + 2 * PAD.1);
            let (left, rows) = (PAD.0, Vec::new());
            return Place {
                area,
                tab,
                big,
                left,
                rows,
                picture: Some(picture),
            };
        }
        let mut letters = LETTERS[big as usize - 1];
        let card = sheet.card.as_ref().map(|_| card::BESIDE);
        let mut picture = sheet.drawn.map(|_| PICTURE).or(card);
        loop {
            let wrap = |words, is_title| {
                let rows = text::wrap(words, letters).into_iter();
                rows.map(move |row| (row, is_title))
            };
            let title = wrap(&sheet.title, true);
            let rows: Vec<_> = title.chain(wrap(&words, false)).collect();
            let left = PAD.0 + picture.map_or(0, |(wide, _)| wide + ASIDE);
            let wide = letters as i32 * text::width("О", big) + left + PAD.0;
            let tall = rows.len() as i32 * (7 * big + 4) - 4;
            let tall = tall.max(picture.map_or(0, |(_, tall)| tall)) + 2 * PAD.1;
            let (area, gap) = stand(wide, tall);
            let fits = text::fit((gap - left - PAD.0) / big);
            if fits >= letters || letters == NARROW && picture.is_none() {
                return Place {
                    area,
                    tab,
                    big,
                    left,
                    rows,
                    picture,
                };
            }
            if fits < NARROW && picture.take().is_some() {
                // Слова важнее: без картинки им просторнее.
                letters = LETTERS[big as usize - 1];
                continue;
            }
            // Уже — значит, выше, и рядом могут оказаться уже другие плашки.
            letters = fits.max(NARROW);
        }
    }

    /// На телефоне картинке рядом с крупными буквами тесно, и она вышла бы мелкой. Там у неё свой листок, а слова — на
    /// следующем. Так же и там, где листок с ними двумя закрыл бы котика.
    fn spread(&self, mut sheets: Vec<Sheet>, at: Vec2) -> Vec<Sheet> {
        let place = self.place_sheet(&sheets[0], at);
        let [_, y, _, tall] = place.area;
        let (_, low) = self.onto((at.x as i32, at.y as i32));
        if self.phone || place.picture.is_none() || y + tall + TOOTH.1 > low {
            let picture = Sheet {
                drawn: sheets[0].drawn.take(),
                card: sheets[0].card.take(),
                ..Sheet::default()
            };
            let has_any = picture.drawn.is_some() || picture.card.is_some();
            sheets.splice(0..0, has_any.then_some(picture));
        }
        sheets
    }

    /// Просветы между плашками на этой высоте кадра: начало и конец каждого.
    fn gaps(&self, blocks: &[Area], (top, under): (i32, i32)) -> Vec<(i32, i32)> {
        let [west, _, east, _] = self.shape.insets.map(|side| side + GAP);
        let wide = self.shape.size.0;
        let blocks = blocks
            .iter()
            .filter(|[_, y, _, tall]| *y < under && y + tall > top);
        let blocks = blocks.map(|[x, _, wide, _]| (x - GAP, x + wide + GAP));
        let mut blocks: Vec<_> = blocks.chain([(wide - east, wide)]).collect();
        blocks.sort_unstable();
        let mut from = west;
        let gaps = blocks.into_iter().filter_map(|(start, end)| {
            let gap = (from, start);
            from = from.max(end);
            (gap.0 < gap.1).then_some(gap)
        });
        gaps.collect()
    }

    pub(super) fn draw_paper(&self, canvas: &mut Canvas) {
        let Some(paper) = self.paper.as_ref().filter(|_| !self.has_window()) else {
            return;
        };
        let place = self.place_paper(paper);
        let voice = place.voice();
        let Place {
            area,
            big,
            left,
            rows,
            picture,
            ..
        } = place;
        let [x, low, wide, full] = area;
        let grow = (paper.age / GROW).min(1.);
        let alpha = (paper.left / FADE).min(1.);
        // Листок вырастает снизу вверх.
        let tall = (f64::from(full) * grow.max(0.2)).round() as i32;
        let y = low + full - tall;
        let (ink, sheet) = if paper.sheet.is_twin { SHADE } else { PAPER };
        let mut fill = |x: i32, y: i32, wide: i32, tall: i32, color: u32| {
            let [_, r, g, b] = color.to_be_bytes();
            let area = Rect::new(x as f32, y as f32, wide as f32, tall as f32);
            canvas.fill(area, [r, g, b, (alpha * 255.) as u8], (0, 0));
        };
        fill(x - 1, y - 1, wide + 2, tall + 2, EDGE);
        fill(x, y, wide, tall, sheet);
        let under = y + tall;
        for tooth in 0..(wide - TOOTH.0) / TEETH {
            let left = x + TOOTH.0 / 2 + tooth * TEETH;
            fill(left - 1, under, TOOTH.0 + 2, TOOTH.1 + 1, EDGE);
            fill(left, under, TOOTH.0, TOOTH.1, sheet);
        }
        // Буквы гаснут раньше бумаги.
        if grow < 1. || alpha < 0.5 {
            return;
        }
        if let Some([x, y, side, _]) = voice {
            canvas.rect(x, y - 1, side + 1, side + 2, EDGE);
            canvas.rect(x - 1, y, side + 1, side, sheet);
            let is_calm = self.reads_aloud || self.less_glitch || paper.age > HOPS;
            let hop = if is_calm {
                0
            } else {
                (3. * (paper.age * 7.).sin().max(0.)).round() as i32
            };
            let place = ([x, y - hop, side, side], SPEAKER[big as usize - 1]);
            self.draw_voice_sign(canvas, place, [LOUD, ink]);
        }
        for (row, (words, is_title)) in (0..).zip(&rows) {
            let line = y + PAD.1 + row * (7 * big + 4);
            let color = if *is_title { TITLE } else { ink };
            canvas.label(x + left, line, big, words, color);
        }
        let Some(size) = picture else {
            return;
        };
        let (corner, rows) = ((x + PAD.0, y + PAD.1), (0, size.1));
        if let Some(scrap) = paper.sheet.scrap {
            self.draw_scrap(canvas, corner, scrap, rows, paper.age);
        } else if let Some(piece) = paper.sheet.drawn {
            self.draw_page(canvas, (corner, size), piece, rows, paper.age);
        } else if let Some((world, land)) = &paper.sheet.card {
            card::draw(canvas, corner, size, (world, *land));
        }
    }

    /// Рисунок записки размером [`SCRAP`]. Бумага под ним уже лежит. `rows` — какие его ряды видно.
    pub(super) fn draw_scrap(
        &self,
        canvas: &mut Canvas,
        (x, y): (i32, i32),
        scrap: Scrap,
        rows: (i32, i32),
        age: f64,
    ) {
        let rows = (rows.0.max(0), rows.1.min(SCRAP.1));
        let draw = |sketch: &mut _, you: Viewer<'_>, time| {
            comic::draw_scrap(sketch, scrap, self.world.home, you, time);
        };
        self.draw_strip(canvas, ((x, y), SCRAP.0), rows, age, draw);
    }

    /// Ряды рисунка, которые видно: весь он шириной `wide`, а угол его — в `x`, `y`.
    fn draw_strip(
        &self,
        canvas: &mut Canvas,
        ((x, y), wide): ((i32, i32), i32),
        (from, to): (i32, i32),
        age: f64,
        draw: impl FnOnce(&mut canvas::Canvas, Viewer<'_>, f64),
    ) {
        if from >= to {
            return;
        }
        let sewn = self.own_sewn();
        let you = (self.look, Some(sewn.embroidery()));
        let time = if self.less_glitch { STILL } else { age };
        let mut sketch = canvas::Canvas::default();
        sketch.aside(Vec2::new(0., (-from).into()), |sketch| {
            draw(sketch, you, time)
        });
        let mut view = canvas.part((x, y + from), (wide, to - from));
        view.sketch(&sketch.list);
    }

    /// Картинка страницы журнала в рамке: её левый верхний угол и размер, [`PICTURE`] или [`LARGE`]. `rows` — какие её ряды
    /// видно, `age` — сколько секунд на неё уже смотрят.
    pub(super) fn draw_page(
        &self,
        canvas: &mut Canvas,
        ((x, y), size): ((i32, i32), (i32, i32)),
        page: Page,
        rows: (i32, i32),
        age: f64,
    ) {
        let (from, to) = (rows.0.max(0), rows.1.min(size.1));
        if from >= to {
            return;
        }
        canvas.rect(x, y + from, size.0, to - from, EDGE);
        let rows = (from.max(1) - 1, to.min(size.1 - 1) - 1);
        let draw = if size == LARGE {
            comic::draw_large_page
        } else {
            comic::draw_page
        };
        let draw = |sketch: &mut _, you: Viewer<'_>, time| {
            draw(sketch, page, self.world.home, you, time);
        };
        self.draw_strip(canvas, ((x + 1, y + 1), size.0 - 2), rows, age, draw);
    }
}

#[cfg(test)]
pub(super) mod tests {
    use super::{
        super::{
            now::{crosses, tests::screens},
            tests::{live, terrace},
            Press,
        },
        *,
    };
    use crate::{scene::Trip, screen::Device, worlds, Action};
    use mur_glitch_core::{
        body::cell_of,
        canvas::Draw,
        catalog::Item,
        godot::Variant,
        inventory::Stack,
        legacy_save::LegacySave,
        lore::{LETTER_COUNT, PARTS},
        sound::Sound,
        terrain::Biome,
        world::{GameWorld, KnockStage},
        worldgen::{Cell, Terminal},
    };

    /// Единственный терминал края — столькими клетками правее котика.
    pub(in crate::scene) fn terminal(scene: &mut Scene, right: i32) -> Cell {
        let (x, y) = cell_of(scene.world.hero.position);
        let cell = Cell { x: x + right, y };
        let chapter = Some(0);
        scene.world.land.terminals = vec![Terminal { cell, chapter }];
        live(scene, 0.1);
        cell
    }

    pub(in crate::scene) fn read(scene: &mut Scene) {
        for _ in 0..138 {
            scene.step(|action| action == Action::Use, Press::default());
        }
        assert!(scene.world.land.terminals.is_empty());
    }

    #[test]
    fn a_read_page_hangs_over_its_terminal_sheet_by_sheet() {
        let mut scene = terrace();
        let cell = terminal(&mut scene, 2);
        let plate = scene.plate_words().unwrap().0;
        assert_eq!(plate, ["Терминал. E - прочитать (держи)"]);
        read(&mut scene);
        let page = Page::Chapter(0);
        let sheets = letters::sheets(&scene.world.tales(), page, false);
        assert!(sheets.len() > 1 && sheets[0].title.starts_with("Глава 1. "));

        // Под окном листок ждёт.
        scene.choose(Action::Bag);
        let left = |scene: &Scene| scene.paper.as_ref().map(|paper| paper.left);
        let before = left(&scene);
        live(&mut scene, 30.);
        assert_eq!(left(&scene), before);
        scene.close_window();

        let mut seen: Vec<Sheet> = Vec::new();
        while let Some(paper) = &scene.paper {
            assert_eq!(paper.at, letters::above(center((cell.x, cell.y))));
            if seen.last() != Some(&paper.sheet) {
                seen.push(paper.sheet.clone());
            }
            live(&mut scene, 0.1);
        }
        assert_eq!(seen, sheets);
    }

    #[test]
    fn the_rest_of_the_page_stays_in_the_journal_when_the_cat_leaves() {
        let mut scene = terrace();
        terminal(&mut scene, 2);
        read(&mut scene);
        assert!(scene.paper.as_ref().unwrap().rest.len() > 0);
        let hero = &mut scene.world.hero;
        hero.position = hero.position.offset(FAR + 60., 0.);
        live(&mut scene, 0.1);
        assert!(scene.paper.is_some(), "гаснет, а не пропадает");
        live(&mut scene, FADE);
        assert!(scene.paper.is_none());
    }

    #[test]
    fn a_sheet_covers_neither_the_bars_nor_the_map_nor_the_keys() {
        for mut scene in screens() {
            live(&mut scene, 0.3);
            let tales = scene.world.tales();
            let sheets = Page::all().flat_map(|page| letters::sheets(&tales, page, true));
            let pictures = (0..PARTS).map(|part| Sheet {
                drawn: Some(Page::Letter { land: 1, part }),
                ..Sheet::default()
            });
            let sheets = sheets.chain(pictures).chain([letters::scrap(None)]);
            let sheets: Vec<Sheet> = sheets.collect();
            let hero = scene.world.hero.position;
            let away = (-6..=6).flat_map(|x| (-4..=2).map(move |y| (x * 40, y * 30)));
            for ((right, down), sheet) in away.zip(sheets.iter().cycle()) {
                let at = hero.offset(right.into(), down.into());
                let paper = Paper::new(vec![sheet.clone()], at, 0).unwrap();
                let place = scene.place_paper(&paper);
                // Язычок с динамиком — у всех, кроме листочка записки: слов на нём нет.
                let voice = place.voice();
                assert_eq!(voice.is_none(), sheet.scrap.is_some());
                let Place {
                    area,
                    big,
                    left,
                    rows,
                    ..
                } = place;
                let shape = scene.shape;
                let [west, north, east, _] = shape.insets;
                let wide = area[2];
                let mut others = vec![scene.bars_area(), scene.map_area()];
                others.extend(scene.pad_areas());
                for part in [area].into_iter().chain(voice) {
                    let [x, y, wide, _] = part;
                    let inside = x >= west && y >= north && x + wide <= shape.size.0 - east;
                    assert!(inside, "{shape:?}: {part:?}");
                    for &other in &others {
                        assert!(!crosses(part, other), "{shape:?}: {part:?} и {other:?}");
                    }
                }
                for (row, _) in rows {
                    assert!(text::width(&row, big) <= wide - left - PAD.0, "{row}");
                }
            }
        }
    }

    #[test]
    fn envelopes_hop_where_a_letter_waits() {
        let mut scene = terrace();
        terminal(&mut scene, 2);
        scene.world.land.biome = Biome::Snow;
        let drawn = |scene: &mut Scene, visited: &[Biome]| {
            scene.world.voyage.visited = visited.to_vec();
            scene.settle();
            scene.sketch.list.len()
        };
        // Котик, который начал не с Мурграда, писем не находит.
        let without = drawn(&mut scene, &[Biome::Snow]);
        let with = drawn(&mut scene, &[Biome::Meadow, Biome::Snow]);
        // Край, бумага, пять пар точек клапана и печать.
        assert_eq!(with, without + 13);
        scene.world.land.terminals[0].cell.x += 60;
        assert!(drawn(&mut scene, &[Biome::Meadow, Biome::Snow]) < with);
    }

    /// Второй терминал лагеря стоит у самого пруда: конверт прыгает над табличкой «3/3», и сколько там рыбок, видно.
    #[test]
    fn an_envelope_hops_over_the_plate_of_the_pond() {
        for seed in [31337, 7, 99] {
            let mut trip = Trip::new(&format!("letters-pond-{seed}"), Device::Touch);
            let player = worlds::player(&trip.app.profile, Device::Touch);
            let mut world = GameWorld::new(seed, Biome::Meadow, player);
            world.knock.stage = KnockStage::Called;
            let desk = world.diary_terminal().expect("дневник ждёт");
            world.hero.teleport(center((desk.x, desk.y)));
            trip.app.start_world(world, None);
            trip.app.key(Action::Use, true);
            trip.live(3.);
            trip.app.key(Action::Use, false);

            let scene = trip.scene();
            let plates = scene.world.critters.labels.iter().map(|label| label.at);
            let plates: Vec<Vec2> = plates.collect();
            let terminals = scene.world.land.terminals.iter();
            let terminals = terminals.map(|it| center((it.cell.x, it.cell.y)));
            let beside = terminals.filter_map(|at| {
                let near = |plate: &&Vec2| plate.distance_to(at) < 40.;
                Some((at, plates.iter().find(near)?.y()))
            });
            let beside: Vec<_> = beside.collect();
            assert_eq!(beside.len(), 1, "{seed}: у пруда один терминал");
            let (at, plate) = beside[0];
            let mut sketch = canvas::Canvas::default();
            for tenth in 0..30 {
                scene.world.clock.seconds = f64::from(tenth) * 0.1;
                scene.draw_letters(&mut sketch, Rect::new(at.x - 1., at.y - 1., 2., 2.));
            }
            let bottoms = sketch.list.iter().map(|draw| draw.bounds());
            let bottoms = bottoms.filter(|place| (place.x - at.x).abs() < 16.);
            let bottom = bottoms.map(|place| place.bottom()).fold(0., f32::max);
            let gap = plate - f64::from(bottom);
            assert!((0.5..3.).contains(&gap), "{seed}: {gap}");
        }
    }

    /// У почты Снега конверт прыгает рядом с облачком Ивы: буквы ложатся поверх него.
    #[test]
    fn an_envelope_hides_no_words() {
        let mut trip = Trip::new("letters-words", Device::Touch);
        let player = worlds::player(&trip.app.profile, Device::Touch);
        let mut world = GameWorld::new(31337, Biome::Snow, player);
        world.voyage.visited = vec![Biome::Meadow, Biome::Snow];
        world.step();
        let stove = world.lodge.site.expect("почта стоит").hearth();
        world.hero.teleport(stove.offset(-40., -1.));
        trip.app.start_world(world, None);
        trip.live(0.7);
        let scene = trip.scene();
        let frame = scene.frame();
        let first = |draw: &dyn Fn(&mut canvas::Canvas)| {
            let mut sketch = canvas::Canvas::default();
            draw(&mut sketch);
            sketch.list.swap_remove(0)
        };
        let envelope = first(&|sketch| scene.draw_letters(sketch, frame));
        let bubble = first(&|sketch| scene.draw_lodge_speech(sketch, frame));
        let place = |draw: Draw| scene.sketch.list.iter().position(|it| *it == draw);
        let [envelope, bubble] = [envelope, bubble].map(|draw| place(draw).unwrap());
        assert!(envelope < bubble, "{envelope} и {bubble}");
    }

    /// Край, где лежит письмо, и его кусочек только что прочли.
    fn reading(name: &str, device: Device, land: Biome) -> Trip {
        let mut trip = Trip::new(name, device);
        let player = worlds::player(&trip.app.profile, device);
        let mut world = GameWorld::new(31337, land, player);
        world.clock.time = 0.4;
        world.voyage.visited = vec![Biome::Meadow, land];
        trip.app.start_world(world, None);
        live(trip.scene(), 0.5);
        terminal(trip.scene(), 2);
        read(trip.scene());
        live(trip.scene(), 1.);
        trip
    }

    /// Сложил письмо и дочитал листок — зовут в это письмо войти. Но только раз, а про кусочек и вовсе молчат.
    #[test]
    fn a_whole_letter_invites_to_step_in() {
        let mut trip = reading("letter-invite", Device::Keys, Biome::Snow);
        let invites = |trip: &mut Trip| {
            let (part, land) = (PARTS - 1, 0);
            let page = Told::Page(Page::Letter { land, part });
            let (x, y) = cell_of(trip.scene().world.hero.position);
            trip.scene().world.reply = Some(Reply::Read(Cell { x, y }, page));
            trip.scene().step_paper();
            trip.scene().world.reply = None;
            let mut is_invited = false;
            while trip.scene().paper.is_some() {
                assert!(!is_invited, "сперва дочитать");
                live(trip.scene(), 0.2);
                is_invited |= trip.said("войди в него");
            }
            is_invited
        };
        while trip.scene().paper.is_some() {
            live(trip.scene(), 0.2);
        }
        assert!(!trip.said("войди в него"), "прочли только кусочек");
        let mut data = trip.scene().world.save();
        let pieces = (0..PARTS).map(|part| Page::Letter { land: 0, part }.number());
        let tech = data.get_mut("tech").unwrap();
        tech.set("read_chapters", Variant::from_iter(pieces));
        let player = worlds::player(&trip.app.profile, trip.app.home);
        let world = GameWorld::open(LegacySave { data }, player).unwrap();
        trip.app.start_world(world, None);
        live(trip.scene(), 0.5);
        assert!(invites(&mut trip));
        live(trip.scene(), 12.);
        assert!(!invites(&mut trip), "второй раз не зовут");
    }

    /// Прочитали кусочек письма — на листке его картинка в рамке. Слова правее неё, а на телефоне — на следующем листке.
    #[test]
    fn a_piece_of_a_letter_comes_with_its_picture() {
        for (device, size) in [(Device::Keys, PICTURE), (Device::Touch, LARGE)] {
            let mut trip = reading("letter-picture", device, Biome::Snow);
            let scene = trip.scene();
            let paper = scene.paper.as_ref().unwrap();
            assert_eq!(paper.sheet.drawn, Some(Page::Letter { land: 0, part: 0 }));
            let Place { area, picture, .. } = scene.place_paper(paper);
            assert_eq!(picture, Some(size), "{device:?}");
            let [x, y, wide, tall] = area;
            let (across, down) = scene.shape.size;
            let mut dots = vec![0; (across * down) as usize];
            let mut canvas = Canvas::new(&mut dots, (across, down));
            scene.draw_paper(&mut canvas);
            let dot = |x: i32, y: i32| dots[(y * across + x) as usize] & 0xffffff;
            let (left, top) = (x + PAD.0, y + PAD.1);
            assert_eq!(dot(left, top), EDGE, "рамка");
            let inside = (1..size.1 - 1).flat_map(|row| (1..size.0 - 1).map(move |x| (x, row)));
            let drawn = inside.filter(|&(x, y)| dot(left + x, top + y) != PAPER.1);
            let all = (size.0 - 2) * (size.1 - 2);
            assert!(drawn.count() * 10 > all as usize * 9, "{device:?}");
            assert_eq!(dot(x + wide - 1, y + tall - 1), PAPER.1);

            // Вслух читают слова того же кусочка, хотя на телефоне они на следующем листке.
            let words = scene.world.tales().letter_part(0, 0);
            let heard = scene.paper_words().unwrap().0;
            assert!(heard.ends_with(&words), "{heard}");
            assert_eq!(
                scene.paper.as_ref().unwrap().sheet.text.is_empty(),
                scene.phone
            );
            live(scene, 5.);
            let paper = scene.paper.as_ref().expect("слова ещё висят");
            assert_eq!(paper.sheet.text, words);
        }
    }

    /// Где у листка язычок с динамиком, его середина.
    fn voice_at(trip: &mut Trip) -> (i32, i32) {
        let scene = trip.scene();
        let place = scene.place_paper(scene.paper.as_ref().expect("листок"));
        let [x, y, side, _] = place.voice().expect("язычок");
        (x + side / 2, y + side / 2)
    }

    fn touch(trip: &mut Trip, (x, y): (i32, i32)) {
        trip.app.pointer(0, x, y, true);
        trip.app.pointer(0, x, y, false);
        trip.live(0.05);
    }

    /// Динамик у листка включает чтение, и этот же листок сразу звучит. На телефоне голос читает, пока висит картинка, и второй раз
    /// тех же слов не повторяет. Нажали ещё раз — игра молчит. Мимо язычка касание уходит в мир.
    #[test]
    fn the_speaker_beside_a_sheet_turns_reading_on_and_off() {
        for device in [Device::Keys, Device::Touch] {
            let mut trip = reading(&format!("letter-voice-{device:?}"), device, Biome::Snow);
            assert!(!trip.app.profile.aloud && trip.said("Нажми на динамик"));
            let (x, y) = voice_at(&mut trip);
            touch(&mut trip, (x, y + 60));
            assert!(!trip.app.profile.aloud);
            touch(&mut trip, (x, y));
            assert!(trip.app.profile.aloud && trip.scene().reads_aloud);
            let heard = trip.listen().into_iter().map(|speech| speech.text);
            let heard: Vec<String> = heard.collect();
            assert_eq!(heard[0], "Мяу! Теперь я читаю вслух.");
            let own = heard.iter().filter(|line| line.contains("Мур из Снега!"));
            assert_eq!(own.count(), 1, "{heard:?}");

            let mut trip = reading(&format!("letter-hush-{device:?}"), device, Biome::Snow);
            trip.read_aloud();
            trip.live(0.1);
            let at = voice_at(&mut trip);
            touch(&mut trip, at);
            assert!(!trip.app.profile.aloud);
            assert_eq!(trip.listen(), []);
        }
    }

    /// На мониторе картинка лежит рядом со словами, а на телефоне — на своём листке, крупно. И котика под ними видно.
    #[test]
    fn the_picture_has_its_own_sheet_on_a_phone() {
        for mut scene in screens() {
            live(&mut scene, 0.3);
            let (tales, hero) = (scene.world.tales(), scene.world.hero.position);
            let at = letters::above(hero.offset(32., 0.));
            let (_, low) = scene.onto((at.x as i32, at.y as i32));
            for land in 0..LETTER_COUNT {
                let sheets = letters::sheets(&tales, Page::Letter { land, part: 0 }, false);
                let (words, piece) = (sheets[0].text.clone(), sheets[0].drawn);
                let sheets = scene.spread(sheets, at);
                let drawn = sheets.iter().filter_map(|sheet| sheet.drawn);
                assert_eq!(drawn.collect::<Vec<_>>(), Vec::from_iter(piece));
                assert_eq!(sheets.last().unwrap().text, words);
                let is_apart = sheets[0].text.is_empty();
                assert_eq!(is_apart, scene.phone, "{:?}", scene.shape);
                assert_eq!(sheets.len(), 1 + usize::from(is_apart));
                let place = scene.place_sheet(&sheets[0], at);
                let [_, y, _, tall] = place.area;
                let size = if is_apart { LARGE } else { PICTURE };
                assert_eq!(place.picture, Some(size), "{:?}", scene.shape);
                assert!(y + tall + TOOTH.1 <= low, "{:?}: {land}", scene.shape);
            }
        }
    }

    /// Котик подобрал столько шкатулок теней.
    fn pick_boxes(scene: &mut Scene, count: u32) {
        let world = &mut scene.world;
        let boxes = Stack::new(Item::BLACK_BOX, count);
        assert!(world.bag.add(&world.catalog, boxes).is_empty());
        live(scene, 2. * STEP);
    }

    /// Записка из шкатулки вылетает листочком со своим рисунком и сама уходит. Чужого листка она не закрывает, а целую пачку
    /// из другого края не показывают.
    #[test]
    fn a_found_note_flies_out_of_its_box() {
        for mut scene in screens() {
            live(&mut scene, 0.3);
            assert!(scene.paper.is_none());
            pick_boxes(&mut scene, 1);
            let paper = scene.paper.as_ref().expect("листочек");
            let note = scene.world.diary.saved_notes().next_back().unwrap();
            let gist = scene.world.tales().note_gist(note);
            assert!(gist.is_some());
            assert_eq!(paper.sheet.scrap, Some(Scrap::Note(gist)));
            let (_, low) = scene.onto((paper.at.x as i32, paper.at.y as i32));
            let Place { area, picture, .. } = scene.place_paper(paper);
            assert_eq!(picture, Some(SCRAP));
            assert!(area[1] + area[3] + TOOTH.1 <= low, "{:?}", scene.shape);
            assert!(scene.paper_words().is_none(), "слова уже сказала лента");
            live(&mut scene, 6.);
            assert!(scene.paper.is_none());
        }
        let mut scene = terrace();
        terminal(&mut scene, 2);
        read(&mut scene);
        let sheet = scene.paper.as_ref().unwrap().sheet.clone();
        assert!(sheet.drawn.is_some());
        pick_boxes(&mut scene, 1);
        assert_eq!(scene.paper.as_ref().unwrap().sheet, sheet);
        scene.paper = None;
        pick_boxes(&mut scene, 9);
        assert!(scene.paper.is_none(), "пачка");
    }

    /// Кадры для глаз человека: `MUR_FRAMES=папка cargo test frames_of_found_notes -- --ignored`.
    #[test]
    #[ignore = "пишет кадры на диск для глаз человека"]
    fn frames_of_found_notes() {
        let folder = std::path::PathBuf::from(std::env::var("MUR_FRAMES").expect("MUR_FRAMES"));
        for device in [Device::Keys, Device::Touch] {
            let mut trip = Trip::new("found-notes", device);
            let player = worlds::player(&trip.app.profile, device);
            let world = GameWorld::new(31337, Biome::Meadow, player);
            trip.app.start_world(world, None);
            live(trip.scene(), 0.5);
            for shot in 0..6 {
                trip.scene().paper = None;
                pick_boxes(trip.scene(), 1);
                live(trip.scene(), 2.);
                let (wide, tall) = trip.scene().shape.size;
                let dots = trip.scene().shot().into_iter();
                let bytes: Vec<u8> = dots.flat_map(u32::to_le_bytes).collect();
                let file = format!("note-{device:?}-{shot}-{wide}x{tall}.bgra");
                std::fs::write(folder.join(file), bytes).unwrap();
            }
        }
    }

    /// «Звоночки» — ключ ко всей истории, и на листке он ещё и звучит: два коротких, длинный, и то же в ответ. А кому читают
    /// вслух, тот слышит только голос.
    #[test]
    fn the_signal_rings_from_its_page() {
        for reads_aloud in [false, true] {
            let mut trip = Trip::new("signal-page", Device::Keys);
            let player = worlds::player(&trip.app.profile, trip.app.home);
            let mut world = GameWorld::new(31337, Biome::Meadow, player);
            world.clock.time = 0.4;
            // «Первая лежанка» уже прочитана, на очереди вторая глава.
            let mut data = world.save();
            let tech = data.get_mut("tech").unwrap();
            tech.set(
                "read_chapters",
                Variant::from_iter([Page::Chapter(0).number()]),
            );
            let world = GameWorld::open(LegacySave { data }, player).unwrap();
            trip.app.start_world(world, None);
            let scene = trip.scene();
            live(scene, 0.5);
            terminal(scene, 2);
            scene.reads_aloud = reads_aloud;
            read(scene);
            let sheet = &scene.paper.as_ref().unwrap().sheet;
            assert_eq!(sheet.drawn, Some(Page::Chapter(1)));
            let mut rings = Vec::new();
            for _ in 0..360 {
                scene.cues.clear();
                live(scene, STEP);
                let cues = scene.cues.iter().map(|cue| cue.sound);
                rings.extend(
                    cues.filter(|sound| matches!(sound, Sound::KnockDing | Sound::KnockDong)),
                );
            }
            let call = [Sound::KnockDing, Sound::KnockDing, Sound::KnockDong];
            let heard = if reads_aloud {
                vec![]
            } else {
                [call, call].concat()
            };
            assert_eq!(rings, heard, "вслух: {reads_aloud}");
        }
    }

    /// Кадры для глаз человека: `MUR_FRAMES=папка cargo test frames_of_letter_sheets -- --ignored`.
    #[test]
    #[ignore = "пишет кадры на диск для глаз человека"]
    fn frames_of_letter_sheets() {
        let folder = std::path::PathBuf::from(std::env::var("MUR_FRAMES").expect("MUR_FRAMES"));
        for device in [Device::Keys, Device::Touch] {
            for land in [Biome::Snow, Biome::Hell, Biome::Bones] {
                let mut trip = reading("letter-frames", device, land);
                live(trip.scene(), 2.);
                let (wide, tall) = trip.app.frame.size;
                let mut dots = vec![0u32; (wide * tall) as usize];
                trip.app.render(&mut dots);
                let bytes: Vec<u8> = dots.into_iter().flat_map(u32::to_le_bytes).collect();
                let file = format!("{device:?}-{land:?}-{wide}x{tall}.bgra");
                std::fs::write(folder.join(file), bytes).unwrap();
            }
        }
    }
}
