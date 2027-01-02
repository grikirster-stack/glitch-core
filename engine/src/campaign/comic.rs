//! Картинки перед главой: что случилось и куда идём (docs/adr/0039-answer-me.md, пятьдесят седьмой проход). Их поймёт и тот, кто не
//! читает, а слов под каждой — одна строка. Тайну главы они не выдают: кто мигает и кто стучит, узнают в самой главе.
//!
//! Такие же три стоят перед самым первым миром игрока: днём тут строят, а вечером стучат из-под земли.
//!
//! Рисуют их теми же котиками и тем же реквизитом, что и главы, только вдвое крупнее.

mod diary;
mod guess;
mod letter;
mod scrap;

pub use guess::GUESS;
pub use scrap::{Scrap, SCRAP};

use super::{
    sketch::{Pen, AMBER, GLASS, INK, WOOD, WOOD_DARK},
    Chapter, Station, TRIO,
};
use crate::{
    canvas::Canvas,
    cat::{self, patch::Embroidery, Look, Mood, Outfit, Pose, Stance},
    catalog::Rgba,
    globe::{self, FUR},
    lore::Page,
    math::{round, sin, sqrt, Vec2},
    sound::Sound,
    telescope::curl,
    terrain::Biome,
    world::{look_of, Heading},
};
use alloc::rc::Rc;
use core::f64::consts::FRAC_PI_2;

/// Сколько картинок перед главой и какого они размера.
pub const FRAMES: usize = 3;
pub const SIZE: (i32, i32) = (194, 114);
/// Тот же рисунок точка в точку: на листке письма и на странице журнала.
pub const SMALL: (i32, i32) = (97, 57);
/// Во сколько раз рисунок крупнее мира и сколько в нём точек до увеличения.
const ZOOM: f32 = 2.0;
const WIDE: f64 = 97.0;
const TALL: f64 = 57.0;
/// Земля под лапками и сколько от середины котика до них.
const GROUND: f64 = 50.0;
const PAWS: f64 = 11.0;

const fn c(rgb: u32) -> Rgba {
    Rgba::opaque(rgb)
}

const NIGHT: [Rgba; 4] = [c(0x0E1730), c(0x14213F), c(0x1C2D52), c(0x263C66)];
const EVENING: [Rgba; 4] = [c(0x4A3F6B), c(0x7A5480), c(0xB9737C), c(0xE8A77C)];
const FROST: [Rgba; 4] = [c(0x1B2A48), c(0x25395C), c(0x314A70), c(0x3F5B82)];
const DAY: [Rgba; 4] = [c(0xD3A9A4), c(0xDBB6A6), c(0xE3C3A9), c(0xEACFAE)];
const SNOW: Rgba = c(0xEEF3F7);
const SNOW_SHADE: Rgba = c(0xB9C9DA);
const WALL: Rgba = c(0x8A5A44);
const SEAM: Rgba = c(0x6B4434);
const COLD: Rgba = c(0x3D4F66);
const WARM: Rgba = c(0xFFCF6E);
const FRAME: Rgba = c(0x2E2A33);
const WHITE: Rgba = c(0xFFFFFF);
const COAL: Rgba = c(0x2B2830);
const EARTH: Rgba = c(0x2A222B);
const LIGHT: Rgba = c(0xFFF3C4);
/// Сердечко над тем, с кем дружат.
const HEART: Rgba = c(0xFF7A95);
/// Звёзды ночного неба.
const STARS: [(f64, f64); 14] = [
    (5.0, 6.0),
    (14.0, 17.0),
    (22.0, 4.0),
    (31.0, 12.0),
    (39.0, 24.0),
    (44.0, 5.0),
    (53.0, 15.0),
    (61.0, 8.0),
    (68.0, 21.0),
    (74.0, 4.0),
    (81.0, 13.0),
    (88.0, 25.0),
    (92.0, 7.0),
    (9.0, 28.0),
];

/// На этой секунде картинка показывает всё, что хотела: её видит тот, кто просил меньше мерцания.
pub const STILL: f64 = 3.5;

/// Кто смотрит: его котик есть и на картинках.
pub type Viewer<'a> = (Look, Option<Embroidery<'a>>);

/// Звук картинки: через сколько секунд он раздаётся, громкость и высота.
pub type Note = (f64, Sound, f32, f64);

/// Стук снизу в лад с дугами: два коротких и длинный.
const KNOCKS: [Note; 3] = [
    (0.0, Sound::KnockDeep, -8.0, 1.0),
    (0.5, Sound::KnockDeep, -8.0, 1.0),
    (1.0, Sound::KnockDeep, -6.0, 0.84),
];
const PAGES: [[Note; 1]; FRAMES] = [
    [(0.0, Sound::Pickup, -14.0, 1.0)],
    [(0.0, Sound::Pickup, -14.0, 1.12)],
    [(0.0, Sound::Pickup, -14.0, 1.26)],
];

/// Перед чем стоят картинки.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Comic {
    /// Глава «Первого рейса».
    Flight(Chapter),
    /// Свободная игра: её история начинается вечером.
    Knock,
    /// Письма сложены и говорят, кто стучит.
    Answer,
    /// Письмо Первой семёрки: по картинке на кусочек. `land` — чьё оно, считая от Снега, `home` — сид дома: по нему у
    /// семёрки её шёрстка.
    Letter { land: u8, home: i64 },
    /// Прожиты все семь писем: семеро улетели, нашли и ждут. Картинки — из самих писем.
    Seven { home: i64 },
}

/// Какими картинками писем рассказано про всех семерых: чьё письмо и который кусочек.
const SEVEN: [(u8, usize); FRAMES] = [(0, 0), (6, 1), (6, 2)];

/// Что слышно, когда появляется эта картинка.
pub fn notes(comic: Comic, frame: usize) -> &'static [Note] {
    match (comic, frame) {
        (Comic::Letter { land, .. }, _) => letter::notes(land, frame),
        (Comic::Seven { .. }, _) => {
            let (land, part) = SEVEN[frame.min(FRAMES - 1)];
            letter::notes(land, part)
        }
        (Comic::Flight(Chapter::Cargo), 0) => &[(0.1, Sound::CatMeow, -14.0, 1.25)],
        (Comic::Flight(Chapter::Launch), 1) => &[(0.0, Sound::DoppelWhisper, -12.0, 1.0)],
        (Comic::Flight(Chapter::Launch), 2) => &[(0.0, Sound::Power, -14.0, 1.0)],
        (Comic::Flight(Chapter::Snow | Chapter::Mine) | Comic::Knock, 1) => &KNOCKS,
        (Comic::Knock, 0) => &[(0.0, Sound::Place, -14.0, 1.0)],
        (Comic::Knock, _) => &[(0.1, Sound::CatMeow, -14.0, 1.5)],
        (Comic::Answer, 0) => &[(0.0, Sound::KnockPurr, -6.0, 1.0)],
        (Comic::Answer, 1) => &[(0.1, Sound::CatMeow, -14.0, 1.25)],
        (Comic::Answer, _) => &KNOCKS,
        _ => page(frame),
    }
}

/// Что написано под картинками.
pub fn words(comic: Comic) -> [&'static str; FRAMES] {
    let chapter = match comic {
        Comic::Flight(chapter) => chapter,
        Comic::Knock => {
            return [
                "Мурра — планета котиков. Копай, строй, дружи!",
                "А вечером, когда всё стихнет: тук, тук, ту-у-ук",
                "Кто-то стучит из-под земли. Ответишь ему?",
            ]
        }
        Comic::Answer => {
            return [
                "Мурра — кошка! Спит клубком среди звёзд",
                "Она такая большая, что мы живём у неё на спине",
                "А в серединке спит её котёнок. Это он стучит!",
            ]
        }
        Comic::Letter { land, .. } => {
            return letter::WORDS[usize::from(land) % letter::WORDS.len()]
        }
        Comic::Seven { .. } => {
            return [
                "Семеро улетели искать, кто стучит из-под земли",
                "И нашли! В серединке Мурры спит её котёнок",
                "А это место — твоё. Ждём тебя на краю карты!",
            ]
        }
    };
    match chapter {
        Chapter::Postcard => [
            "Ночью на скатерти у Бабушки заплясал огонёк",
            "Мигнёт — и погаснет. Кто-то светит в окно!",
            "Кто это? Поможет большой телескоп",
        ],
        Chapter::Radio => [
            "Уголёк с друзьями мигает нам из Снега: помогите!",
            "А у нас погасли обе лампы. Ответить нечем",
            "Поймай луч зеркалом — и нас увидят",
        ],
        Chapter::Cargo => [
            "«Нас трое. Нам холодно. Маяк погас»",
            "Им нужны уголь и линза. Вези их на санях!",
            "А третий ящик — на твой выбор",
        ],
        Chapter::Launch => [
            "Груз на борту. Сегодня летим в Снег!",
            "Но в темноте к котолёту идут тени",
            "Зажги шесть цветных дуг — и бак будет полон",
        ],
        Chapter::Snow => [
            "Вот и Снег! А в окнах почты темно",
            "Следы ведут в лес, а под крыльцом кто-то стучит",
            "Найди всех троих и приведи к тёплой печке",
        ],
        Chapter::Mine => [
            "Печка греет, маяк светит, все трое дома",
            "А под полом опять: тук, тук, ту-у-ук",
            "Там старая шахта. Кто в ней не спит?",
        ],
        // У писем картинки свои: [`Comic::Letter`].
        _ => [""; FRAMES],
    }
}

/// Нарисовать картинку `frame`: её левый верхний угол — в начале координат. `time` — сколько секунд на неё смотрят.
pub fn draw(canvas: &mut Canvas, comic: Comic, frame: usize, you: Viewer<'_>, time: f64) {
    canvas.enlarged(ZOOM, |canvas| draw_small(canvas, comic, frame, you, time));
}

/// То же вдвое мельче: размером [`SMALL`].
pub fn draw_small(canvas: &mut Canvas, comic: Comic, frame: usize, you: Viewer<'_>, time: f64) {
    let pen = Pen(canvas);
    let mut shot = Shot { pen, you, time };
    match comic {
        Comic::Flight(chapter) => shot.draw(chapter, frame),
        Comic::Knock => shot.draw_home(frame),
        Comic::Answer => shot.draw_answer(frame),
        Comic::Letter { land, home } => shot.draw_letter(land, home, frame),
        Comic::Seven { home } => {
            let (land, part) = SEVEN[frame.min(FRAMES - 1)];
            shot.draw_letter(land, home, part);
        }
    }
}

/// Картинка страницы журнала — кусочка письма или главы дневника — размером [`SMALL`]. `home` — сид дома. Крупнее вдвое её
/// рисует [`draw_large_page`].
pub fn draw_page(canvas: &mut Canvas, page: Page, home: i64, you: Viewer<'_>, time: f64) {
    let pen = Pen(canvas);
    let mut shot = Shot { pen, you, time };
    match page {
        Page::Letter { land, part } => shot.draw_letter(land, home, part.into()),
        Page::Chapter(chapter) => shot.draw_diary(chapter, home),
    }
}

/// Она же размером [`SIZE`].
pub fn draw_large_page(canvas: &mut Canvas, page: Page, home: i64, you: Viewer<'_>, time: f64) {
    canvas.enlarged(ZOOM, |canvas| draw_page(canvas, page, home, you, time));
}

/// Версия жителя, кто стучит, размером [`GUESS`]: `npc` — его номер в деревне, `look` — он сам.
pub fn draw_guess(canvas: &mut Canvas, npc: usize, look: Look, home: i64, time: f64) {
    let (pen, you) = (Pen(canvas), (look, None));
    Shot { pen, you, time }.draw_guess(npc, look, home);
}

/// Листочек с запиской размером [`SCRAP`]. Кто на нём, решает сид дома.
pub fn draw_scrap(canvas: &mut Canvas, scrap: Scrap, home: i64, you: Viewer<'_>, time: f64) {
    canvas.enlarged(ZOOM, |canvas| {
        let pen = Pen(canvas);
        Shot { pen, you, time }.draw_scrap(scrap, home);
    });
}

/// Что слышно, пока на неё смотрят. Пусто — она молчит.
pub fn page_notes(page: Page) -> &'static [Note] {
    match page {
        Page::Letter { land, part } => letter::sounds(land, part.into()),
        Page::Chapter(chapter) => diary::notes(chapter),
    }
}

/// Что в истории дальше: картинка её части на ночном небе, а нет у неё своей — знак вопроса.
pub fn draw_next(canvas: &mut Canvas, heading: Option<Heading>, time: f64) {
    canvas.enlarged(ZOOM, |canvas| {
        let you = (Look(0), None);
        let pen = Pen(canvas);
        Shot { pen, you, time }.next(heading);
    });
}

/// Звук страницы, у которой нет своего.
pub fn page(frame: usize) -> &'static [Note] {
    &PAGES[frame.min(FRAMES - 1)]
}

/// Мигает ли огонёк: три короткие вспышки и пауза.
fn blinks(time: f64) -> bool {
    let beat = time % 2.4;
    beat < 1.5 && beat % 0.5 < 0.28
}

struct Shot<'a, 'b> {
    pen: Pen<'a>,
    you: Viewer<'b>,
    time: f64,
}

impl Shot<'_, '_> {
    fn draw(&mut self, chapter: Chapter, frame: usize) {
        match (chapter, frame) {
            (Chapter::Postcard, 0) => self.tablecloth(),
            (Chapter::Postcard, 1) => self.window(),
            (Chapter::Postcard, _) => self.observatory(),
            (Chapter::Radio, 0) => self.torch(),
            (Chapter::Radio, 1) => self.dark_lamps(),
            (Chapter::Radio, _) => self.mirror(),
            (Chapter::Cargo, 0) => self.cold_post(),
            (Chapter::Cargo, 1) => self.sled(),
            (Chapter::Cargo, _) => self.hold(),
            (Chapter::Launch, 0) => self.ready(),
            (Chapter::Launch, 1) => self.shades(),
            (Chapter::Launch, _) => self.arcs(),
            (Chapter::Snow, 0) => self.landing(),
            (Chapter::Snow, 1) => self.prints(),
            (Chapter::Snow, _) => self.empty_places(),
            (Chapter::Mine, 0) => self.warm_post(),
            (Chapter::Mine, 1) => self.under_the_floor(),
            (Chapter::Mine, _) => self.shaft(),
            _ => {}
        }
    }

    fn draw_home(&mut self, frame: usize) {
        match frame {
            0 => self.yard(false),
            1 => self.yard(true),
            _ => self.deep(),
        }
    }

    fn draw_answer(&mut self, frame: usize) {
        match frame {
            0 => self.curled(),
            1 => self.on_her_back(),
            _ => self.kitten(),
        }
    }

    // ---------------------------------------------------------------- РЕКВИЗИТ

    /// Небо четырьмя полосами, книзу светлее.
    fn sky(&mut self, tones: [Rgba; 4]) {
        for (i, tone) in tones.into_iter().enumerate() {
            let high = [0.0, 16.0, 29.0, 40.0][i];
            self.pen.rect((0.0, high, WIDE, TALL - high), tone);
        }
    }

    fn stars(&mut self) {
        for (i, (x, y)) in STARS.into_iter().enumerate() {
            let light = 0.55 + 0.4 * sin(self.time * 1.3 + i as f64 * 1.9);
            self.pen.rect((x, y, 1.0, 1.0), WHITE.alpha(light));
        }
    }

    /// Снег падает до этой высоты и чуть уходит вбок.
    fn snowfall(&mut self, low: f64) {
        for i in 0..26 {
            let i = f64::from(i);
            let speed = 5.0 + i % 4.0 * 1.6;
            let y = (i * 13.7 + self.time * speed) % low;
            let x = (i * 29.3 + self.time * 1.5 + sin(self.time + i) * 2.0) % WIDE;
            self.pen.rect((x, y, 1.0, 1.0), SNOW.alpha(0.85));
        }
    }

    /// Земля до низа картинки со светлой кромкой.
    fn ground(&mut self, high: f64, soil: Rgba, edge: Rgba) {
        self.pen.rect((0.0, high, WIDE, TALL - high), soil);
        self.pen.rect((0.0, high, WIDE, 2.0), edge);
    }

    /// Круг из рядов точек, как у всех рисунков мира.
    fn ball(&mut self, (x, y): (f64, f64), radius: f64, ink: Rgba) {
        let half = radius as i32;
        for row in -half..half {
            let down = f64::from(row) + 0.5;
            let wide = f64::from(round(sqrt(radius * radius - down * down)));
            let row = f64::from(row);
            self.pen.rect((x - wide, y + row, wide * 2.0, 1.0), ink);
        }
    }

    /// Мягкий свет вокруг точки.
    fn glow(&mut self, at: (f64, f64), radius: f64, ink: Rgba, light: f64) {
        for share in [1.0, 0.7, 0.42] {
            self.ball(at, radius * share, ink.alpha(light * 0.4));
        }
    }

    /// Сердечко десять на восемь: `x` — середина, `y` — верх. `grown` — на сколько точек раздалось. Растёт ромбом, и выемка сверху
    /// видна и у контура.
    fn heart(&mut self, (x, y): (f64, f64), grown: i32, ink: Rgba) {
        for aside in -grown..=grown {
            let more = f64::from(grown - aside.abs());
            for (left, down, wide, tall) in [
                (-4.0, 0.0, 2.0, 2.0),
                (2.0, 0.0, 2.0, 2.0),
                (-5.0, 1.0, 4.0, 3.0),
                (1.0, 1.0, 4.0, 3.0),
                (-5.0, 2.0, 10.0, 2.0),
                (-4.0, 4.0, 8.0, 1.0),
                (-3.0, 5.0, 6.0, 1.0),
                (-2.0, 6.0, 4.0, 1.0),
                (-1.0, 7.0, 2.0, 1.0),
            ] {
                let left = x + left + f64::from(aside);
                self.pen
                    .rect((left, y + down - more, wide, tall + 2.0 * more), ink);
            }
        }
    }

    /// Горка или ёлка: ряды от вершины вниз.
    fn peak(&mut self, (x, high): (f64, f64), (half, tall): (f64, f64), ink: Rgba) {
        for row in 0..tall as i32 {
            let row = f64::from(row);
            let wide = f64::from(round(half * (row + 1.0) / tall)).max(1.0);
            self.pen.rect((x - wide, high + row, wide * 2.0, 1.0), ink);
        }
    }

    fn fir(&mut self, x: f64, low: f64, tall: f64) {
        self.pen.rect((x - 1.0, low - 4.0, 2.0, 4.0), WOOD_DARK);
        let step = (tall - 4.0) / 3.0;
        for tier in [2.0, 1.0, 0.0] {
            let high = low - tall + step * tier;
            let half = 4.0 + tier * 2.5;
            self.peak((x, high), (half, step + 3.0), c(0x1F4A45));
            self.peak((x, high), (half * 0.5, (step + 3.0) * 0.5), SNOW_SHADE);
        }
    }

    fn boards(&mut self, (x, y, wide, tall): (f64, f64, f64, f64), ink: Rgba, seam: Rgba) {
        self.pen.rect((x, y, wide, tall), ink);
        let mut row = y + 7.0;
        while row < y + tall {
            self.pen.rect((x, row, wide, 1.0), seam);
            row += 7.0;
        }
    }

    /// Окно с переплётом.
    fn pane(&mut self, (x, y, wide, tall): (f64, f64, f64, f64), glass: Rgba) {
        self.pen
            .rect((x - 1.0, y - 1.0, wide + 2.0, tall + 2.0), FRAME);
        self.pen.rect((x, y, wide, tall), glass);
        let (across, down) = (x + (wide / 2.0).trunc(), y + (tall / 2.0).trunc());
        self.pen.rect((across, y, 1.0, tall), FRAME);
        self.pen.rect((x, down, wide, 1.0), FRAME);
    }

    fn cat(&mut self, look: Look, (x, low): (f64, f64), way: i32, outfit: &Outfit) {
        let pose = stands(way, self.time + x);
        self.pen.0.aside(Vec2::new(x, low - PAWS), |canvas| {
            cat::draw(canvas, look, &pose, &Mood::default(), outfit);
        });
    }

    fn own(&mut self, (x, low): (f64, f64), pose: &Pose, outfit: &Outfit) {
        let (look, sewn) = self.you;
        self.pen.0.aside(Vec2::new(x, low - PAWS), |canvas| {
            cat::draw_stitched(canvas, look, pose, &Mood::default(), outfit, sewn);
        });
    }

    fn actor(&mut self, station: Station, at: (f64, f64), way: i32, outfit: &Outfit) {
        if let Some(look) = look_of(station) {
            self.cat(look, at, way, outfit);
        }
    }

    /// Фигурка котика из одного цвета: ушки, голова и спинка.
    fn figure(&mut self, (x, low): (f64, f64), ink: Rgba, edge: Rgba) {
        let parts = [
            (x - 7.0, low - 23.0, 14.0, 10.0),
            (x - 7.0, low - 26.0, 4.0, 4.0),
            (x + 3.0, low - 26.0, 4.0, 4.0),
            (x - 6.0, low - 13.0, 12.0, 13.0),
        ];
        for (x, y, wide, tall) in parts {
            self.pen
                .rect((x - 1.0, y - 1.0, wide + 2.0, tall + 2.0), edge);
        }
        for part in parts {
            self.pen.rect(part, ink);
        }
    }

    /// Котик со спины: смотрит туда же, куда и мы.
    fn back(&mut self, fur: Rgba, (x, low): (f64, f64)) {
        let dark = fur.darkened(0.25);
        self.figure((x, low), fur, OUTLINE);
        self.pen.rect((x - 6.0, low - 13.0, 12.0, 1.0), dark);
        self.pen.rect((x - 6.0, low - 25.0, 2.0, 2.0), dark);
        self.pen.rect((x + 4.0, low - 25.0, 2.0, 2.0), dark);
    }

    /// Тень: ушки торчком, глаза светятся, а снизу она тает клочьями. `is_shut` — моргнула.
    fn shade(&mut self, (x, low): (f64, f64), is_shut: bool) {
        const INSIDE: Rgba = c(0x221C38);
        const EDGE: Rgba = c(0x453A6B);
        let parts = [
            (x - 8.0, low - 21.0, 16.0, 9.0),
            (x - 8.0, low - 24.0, 4.0, 3.0),
            (x - 8.0, low - 26.0, 2.0, 2.0),
            (x + 4.0, low - 24.0, 4.0, 3.0),
            (x + 6.0, low - 26.0, 2.0, 2.0),
            (x - 6.0, low - 12.0, 12.0, 8.0),
        ];
        for (x, y, wide, tall) in parts {
            self.pen
                .rect((x - 1.0, y - 1.0, wide + 2.0, tall + 2.0), EDGE);
        }
        for part in parts {
            self.pen.rect(part, INSIDE);
        }
        for i in 0..4 {
            let i = f64::from(i);
            let long = 3.0 + f64::from(round(1.5 * sin(self.time * 4.0 + i * 1.7)));
            self.pen
                .rect((x - 6.0 + i * 3.0, low - 4.0, 2.0, long), INSIDE);
        }
        for (eye, pupil) in [(-6.0, 2.0), (2.0, 2.0)] {
            if is_shut {
                self.pen.rect((x + eye, low - 17.0, 4.0, 1.0), LIGHT);
                continue;
            }
            self.pen.rect((x + eye, low - 19.0, 4.0, 4.0), LIGHT);
            self.pen
                .rect((x + eye + pupil, low - 18.0, 2.0, 3.0), c(0x140F20));
        }
    }

    /// Котолёт: сопло, рыжий бак с иллюминатором и красный нос с ушками.
    fn rocket(&mut self, x: f64, low: f64) {
        const HULL: Rgba = c(0xE8863C);
        const SHADE: Rgba = c(0xB85F2C);
        const RED: Rgba = c(0xD2433A);
        let parts = [
            ((x - 9.0, low - 30.0, 18.0, 24.0), HULL),
            ((x - 7.0, low - 37.0, 14.0, 7.0), RED),
            ((x - 7.0, low - 40.0, 3.0, 3.0), RED),
            ((x + 4.0, low - 40.0, 3.0, 3.0), RED),
            ((x - 14.0, low - 16.0, 5.0, 12.0), RED),
            ((x + 9.0, low - 16.0, 5.0, 12.0), RED),
            ((x - 5.0, low - 6.0, 10.0, 4.0), c(0x6E7684)),
        ];
        for ((x, y, wide, tall), _) in parts {
            self.pen
                .rect((x - 1.0, y - 1.0, wide + 2.0, tall + 2.0), OUTLINE);
        }
        for (part, ink) in parts {
            self.pen.rect(part, ink);
        }
        self.pen.rect((x + 5.0, low - 30.0, 4.0, 24.0), SHADE);
        self.pen.rect((x - 9.0, low - 13.0, 18.0, 1.0), SHADE);
        self.ball((x, low - 21.0), 6.0, OUTLINE);
        self.ball((x, low - 21.0), 5.0, c(0x2F6E9E));
        self.pen.rect((x - 3.0, low - 24.0, 2.0, 2.0), WHITE);
        self.pen.rect((x - 1.0, low - 20.0, 4.0, 2.0), c(0x6FCF97));
        // Флажок на носу.
        self.pen.rect((x, low - 46.0, 1.0, 9.0), OUTLINE);
        self.pen.rect((x + 1.0, low - 46.0, 5.0, 4.0), c(0x58B368));
    }

    fn crate_of(&mut self, (x, low): (f64, f64), what: Load) {
        let (left, high) = (x - 8.0, low - 14.0);
        self.pen.rect((left - 1.0, high - 1.0, 18.0, 16.0), OUTLINE);
        self.pen.rect((left, high, 16.0, 14.0), WOOD);
        self.pen.rect((left, high, 16.0, 2.0), c(0xCB9C78));
        self.pen.rect((left, low - 2.0, 16.0, 2.0), WOOD_DARK);
        match what {
            Load::Coal => {
                for (right, down) in [(3.0, 6.0), (8.0, 5.0), (6.0, 8.0)] {
                    self.pen.rect((left + right, high + down, 5.0, 4.0), COAL);
                    self.pen
                        .rect((left + right + 1.0, high + down, 2.0, 1.0), c(0x5A5666));
                }
            }
            Load::Lens => {
                self.ball((x, high + 7.0), 5.0, INK);
                self.ball((x, high + 7.0), 4.0, GLASS);
                self.pen.rect((x - 2.0, high + 4.0, 2.0, 2.0), WHITE);
            }
            Load::Choice => {
                self.pen.rect((x - 1.0, high, 2.0, 14.0), c(0xF08A3C));
                self.question((x, high - 3.0), AMBER);
            }
        }
    }

    /// Знак вопроса: `x` — его середина, `low` — точка под ним. Он чуть качается.
    fn question(&mut self, (x, low): (f64, f64), ink: Rgba) {
        let low = low + f64::from(round(sin(self.time * 3.0)));
        let marks = [
            (-3.0, -10.0, 6.0, 2.0),
            (2.0, -9.0, 2.0, 4.0),
            (-3.0, -9.0, 2.0, 2.0),
            (-1.0, -5.0, 3.0, 2.0),
            (-1.0, -1.0, 2.0, 2.0),
        ];
        for (right, down, wide, tall) in marks {
            self.pen.rect(
                (x + right - 1.0, low + down - 1.0, wide + 2.0, tall + 2.0),
                OUTLINE,
            );
        }
        for (right, down, wide, tall) in marks {
            self.pen.rect((x + right, low + down, wide, tall), ink);
        }
    }

    /// Печка: холодная или с огнём за дверцей.
    fn stove(&mut self, x: f64, low: f64, is_lit: bool) {
        const IRON: Rgba = c(0x5A5566);
        if is_lit {
            let light = 0.5 + 0.08 * sin(self.time * 5.0);
            self.glow((x, low - 8.0), 26.0, c(0xFFB35C), light);
        }
        self.pen.rect((x - 3.0, 0.0, 6.0, low - 18.0), OUTLINE);
        self.pen.rect((x - 2.0, 0.0, 4.0, low - 18.0), IRON);
        self.pen.rect((x - 12.0, low - 19.0, 24.0, 18.0), OUTLINE);
        self.pen.rect((x - 11.0, low - 18.0, 22.0, 16.0), INK);
        self.pen.rect((x - 12.0, low - 19.0, 24.0, 3.0), IRON);
        self.pen.rect((x - 9.0, low - 2.0, 3.0, 2.0), OUTLINE);
        self.pen.rect((x + 6.0, low - 2.0, 3.0, 2.0), OUTLINE);
        let door = (x - 6.0, low - 13.0, 12.0, 8.0);
        if !is_lit {
            self.pen.rect(door, c(0x1E1B22));
            return;
        }
        self.pen.rect(door, c(0xE0662E));
        for i in 0..4 {
            let i = f64::from(i);
            let high = 3.0 + f64::from(round(1.5 + 1.5 * sin(self.time * 7.0 + i * 2.1)));
            let left = x - 6.0 + i * 3.0;
            self.pen
                .rect((left, low - 5.0 - high, 3.0, high), c(0xFFC24D));
        }
    }

    // ---------------------------------------------------------------- ГЛАВА 1

    /// Ночь, стол у окна, и по скатерти пляшет белый огонёк.
    fn tablecloth(&mut self) {
        self.boards((0.0, 0.0, WIDE, TALL), c(0x4D3832), c(0x412E2A));
        self.pen.rect((0.0, GROUND, WIDE, TALL), c(0x33231F));
        self.pen.rect((8.0, 7.0, 30.0, 26.0), WOOD_DARK);
        self.pane((10.0, 9.0, 26.0, 22.0), NIGHT[1]);
        for (x, y) in [(14.0, 13.0), (28.0, 12.0), (19.0, 25.0), (32.0, 24.0)] {
            self.pen.rect((x, y, 1.0, 1.0), WHITE);
        }
        self.actor(Station::Table, (74.0, GROUND), -1, &Outfit::default());
        let spot = 62.0 + 8.0 * sin(self.time * 1.7);
        let beam = [
            (25.0, 14.0),
            (spot + 5.0, 37.0),
            (spot - 5.0, 37.0),
            (25.0, 18.0),
        ];
        self.pen.shape(&beam, WHITE.alpha(0.16));
        // Скатерть в клетку.
        self.pen.rect((45.0, 35.0, 44.0, 20.0), OUTLINE);
        self.pen.rect((46.0, 36.0, 42.0, 4.0), c(0xF6EEE2));
        for column in 0..7 {
            for row in 0..3 {
                let ink = if (column + row) % 2 == 0 {
                    c(0xC9504A)
                } else {
                    c(0xF1E4D6)
                };
                let (x, y) = (f64::from(column) * 6.0, f64::from(row) * 5.0);
                self.pen.rect((46.0 + x, 40.0 + y, 6.0, 5.0), ink);
            }
        }
        self.glow((spot, 38.0), 9.0, LIGHT, 0.5);
        self.pen.rect((spot - 4.0, 37.0, 8.0, 2.0), WHITE);
        self.pen.rect((spot - 2.0, 36.0, 4.0, 4.0), WHITE);
    }

    /// Бабушка и ты у окна, а далеко за горами мигает свет.
    fn window(&mut self) {
        self.boards((0.0, 0.0, WIDE, TALL), c(0x4D3832), c(0x412E2A));
        self.pen.rect((6.0, 1.0, 85.0, 45.0), WOOD_DARK);
        self.pen.rect((8.0, 3.0, 81.0, 40.0), NIGHT[1]);
        self.pen.rect((8.0, 20.0, 81.0, 23.0), NIGHT[2]);
        for (x, y) in STARS {
            if (10.0..87.0).contains(&x) && (5.0..22.0).contains(&y) {
                let light = 0.55 + 0.4 * sin(self.time * 1.3 + x);
                self.pen.rect((x, y, 1.0, 1.0), WHITE.alpha(light));
            }
        }
        for (x, high, half) in [(20.0, 27.0, 18.0), (72.0, 25.0, 22.0), (46.0, 31.0, 17.0)] {
            self.peak((x, high), (half, 43.0 - high), c(0x22365C));
            self.peak((x, high), (half * 0.28, 4.0), c(0x8FA6C4));
        }
        if blinks(self.time) {
            self.glow((58.0, 26.0), 9.0, LIGHT, 0.55);
            self.pen.rect((54.0, 26.0, 9.0, 1.0), LIGHT);
            self.pen.rect((58.0, 22.0, 1.0, 9.0), LIGHT);
            self.pen.rect((57.0, 25.0, 3.0, 3.0), WHITE);
        } else {
            self.pen.rect((58.0, 26.0, 1.0, 1.0), c(0x6C7FA0));
        }
        self.pen.rect((47.0, 3.0, 2.0, 40.0), WOOD_DARK);
        self.pen.rect((4.0, 44.0, 89.0, 4.0), WOOD);
        self.pen.rect((4.0, 47.0, 89.0, 1.0), WOOD_DARK);
        if let Some(elder) = look_of(Station::Table) {
            self.back(elder.fur(), (31.0, 62.0));
        }
        self.back(self.you.0.fur(), (66.0, 64.0));
    }

    /// Островок с обсерваторией: телескоп глядит туда, откуда светят.
    fn observatory(&mut self) {
        self.sky(NIGHT);
        self.stars();
        if blinks(self.time) {
            self.glow((90.0, 33.0), 6.0, LIGHT, 0.6);
            self.pen.rect((89.0, 32.0, 2.0, 2.0), WHITE);
        }
        self.ground(53.0, c(0x3A2C30), c(0x57754C));
        // Островок.
        for (left, high, wide) in [(27.0, 36.0, 48.0), (31.0, 40.0, 40.0), (40.0, 44.0, 22.0)] {
            self.pen.rect((left, high, wide, 4.0), c(0x6E4F48));
        }
        self.pen.rect((26.0, 34.0, 50.0, 3.0), c(0x6FA05A));
        // Башня, купол и телескоп в его щели.
        self.boards((40.0, 22.0, 26.0, 12.0), c(0x5B4A55), c(0x483A45));
        self.pen.rect((50.0, 25.0, 6.0, 9.0), c(0x33496B));
        self.pen.rect((43.0, 26.0, 4.0, 4.0), WARM);
        self.pen.rect((59.0, 26.0, 4.0, 4.0), WARM);
        for row in 0..11 {
            let down = 11.0 - f64::from(row);
            let wide = f64::from(round(sqrt(144.0 - down * down)));
            let y = 11.0 + f64::from(row);
            self.pen
                .rect((53.0 - wide, y, wide * 2.0, 1.0), c(0x8D7FC0));
        }
        self.pen.rect((54.0, 10.0, 4.0, 12.0), c(0x2C2540));
        self.pen.line((54.0, 17.0), (70.0, 7.0), 5.0, OUTLINE);
        self.pen.line((54.0, 17.0), (69.0, 7.6), 3.0, c(0xE9DFC8));
        self.pen.line((66.0, 9.5), (69.5, 7.3), 4.0, AMBER);
        // По лиане сюда и забираются.
        let mut row = 38.0;
        while row < 53.0 {
            let side = if row as i32 % 4 == 0 { 1.0 } else { -2.0 };
            self.pen.rect((31.0, row, 1.0, 2.0), c(0x4F8A4C));
            self.pen.rect((31.0 + side, row, 2.0, 1.0), c(0x8CCB6A));
            row += 2.0;
        }
        self.own((18.0, 54.0), &stands(1, self.time), &Outfit::default());
    }

    // ---------------------------------------------------------------- ГЛАВА 2

    /// Трое у почты Снега, и Уголёк мигает фонариком.
    fn torch(&mut self) {
        self.sky(FROST);
        self.peak((20.0, 24.0), (26.0, 30.0), c(0x2A3E62));
        self.peak((60.0, 28.0), (30.0, 26.0), c(0x2F456B));
        self.ground(GROUND, SNOW, WHITE);
        let winter = Outfit::of(Biome::Snow);
        for (station, x) in [
            (Station::Tisha, 22.0),
            (Station::Iva, 41.0),
            (Station::Ember, 61.0),
        ] {
            self.actor(station, (x, GROUND + 1.0), 1, &winter);
        }
        let lamp = (76.0, 38.0);
        if blinks(self.time) {
            self.pen.shape(
                &[(78.0, 37.0), (WIDE, 24.0), (WIDE, 50.0), (78.0, 41.0)],
                LIGHT.alpha(0.45),
            );
            self.glow(lamp, 9.0, LIGHT, 0.7);
        }
        self.pen.rect((72.0, 40.0, 4.0, 2.0), OUTLINE);
        self.pen.rect((73.0, 34.0, 7.0, 9.0), OUTLINE);
        self.pen.rect(
            (74.0, 35.0, 5.0, 7.0),
            if blinks(self.time) { WHITE } else { COLD },
        );
        self.snowfall(TALL);
    }

    /// Крыша нашей почты: обе лампы темны, и Рыжик не знает почему.
    fn dark_lamps(&mut self) {
        self.sky(EVENING);
        self.boards((8.0, 38.0, 81.0, 19.0), WALL, SEAM);
        self.pen.rect((5.0, 35.0, 87.0, 4.0), c(0x5A4F56));
        for x in [20.0, 77.0] {
            self.pen.rect((x - 1.0, 21.0, 2.0, 14.0), FRAME);
            self.pen.rect((x - 6.0, 9.0, 12.0, 13.0), OUTLINE);
            self.pen.rect((x - 5.0, 10.0, 10.0, 11.0), COLD);
            self.pen.rect((x - 5.0, 10.0, 3.0, 4.0), c(0x5C708C));
            self.pen.rect((x - 7.0, 6.0, 14.0, 3.0), FRAME);
            self.pen.rect((x - 3.0, 4.0, 6.0, 2.0), FRAME);
        }
        self.actor(Station::Ryzh, (48.0, 36.0), -1, &Outfit::default());
        self.question((62.0, 20.0), AMBER);
    }

    /// Луч сбоку, зеркало поворачивает его вверх — и лампа горит.
    fn mirror(&mut self) {
        self.sky(EVENING);
        self.ground(GROUND, c(0x8A6050), c(0xB98A55));
        let (x, y) = (52.0, 36.0);
        self.glow((x, 9.0), 17.0, LIGHT, 0.8);
        for beam in [(0.0, y - 2.0, x, 4.0), (x - 2.0, 14.0, 4.0, y - 14.0)] {
            let (left, high, across, down) = beam;
            self.pen.rect(
                (left - 1.0, high - 1.0, across + 2.0, down + 2.0),
                LIGHT.alpha(0.3),
            );
            self.pen.rect(beam, LIGHT);
        }
        // По лучу бежит свет.
        for i in 0..4 {
            let way = (self.time * 30.0 + f64::from(i) * 18.0) % 72.0;
            if way < x {
                self.pen.rect((way, y - 1.0, 5.0, 2.0), WHITE);
            } else {
                self.pen
                    .rect((x - 1.0, y - (way - x) - 4.0, 2.0, 4.0), WHITE);
            }
        }
        self.pen
            .line((x - 8.0, y + 8.0), (x + 8.0, y - 8.0), 6.0, OUTLINE);
        self.pen
            .line((x - 7.0, y + 7.0), (x + 7.0, y - 7.0), 4.0, c(0xBFE3EE));
        self.pen
            .line((x - 5.0, y + 4.0), (x + 4.0, y - 5.0), 1.0, WHITE);
        self.pen.rect((x - 1.0, y + 9.0, 2.0, 6.0), FRAME);
        self.pen.rect((x - 7.0, 3.0, 14.0, 12.0), OUTLINE);
        self.pen.rect((x - 6.0, 4.0, 12.0, 10.0), WHITE);
        self.pen.rect((x - 8.0, 0.0, 16.0, 3.0), FRAME);
        let pose = Pose {
            work: true,
            ..stands(-1, self.time)
        };
        self.own((76.0, GROUND + 1.0), &pose, &Outfit::default());
    }

    // ---------------------------------------------------------------- ГЛАВА 3

    /// Холодная почта: печка пуста, и трое жмутся друг к другу.
    fn cold_post(&mut self) {
        self.boards((0.0, 0.0, WIDE, TALL), c(0x53505F), c(0x474452));
        self.pen.rect((0.0, GROUND, WIDE, TALL), c(0x393643));
        self.pen.rect((68.0, 6.0, 24.0, 22.0), c(0x3D3A48));
        self.pane((70.0, 8.0, 20.0, 18.0), FROST[2]);
        for i in 0..7 {
            let i = f64::from(i);
            let y = (i * 5.3 + self.time * 6.0) % 18.0;
            self.pen
                .rect((70.0 + (i * 7.7) % 19.0, 8.0 + y, 1.0, 1.0), SNOW);
        }
        self.pen.rect((68.0, 27.0, 24.0, 2.0), SNOW);
        self.stove(17.0, GROUND, false);
        let winter = Outfit::of(Biome::Snow);
        let crowd = [
            (Station::Tisha, 42.0, 1),
            (Station::Ember, 66.0, -1),
            (Station::Iva, 54.0, 1),
        ];
        for (i, (station, x, way)) in crowd.into_iter().enumerate() {
            let shiver = f64::from(round(sin(self.time * 23.0 + i as f64 * 2.0) * 0.6));
            self.actor(station, (x + shiver, GROUND + 1.0), way, &winter);
            // Пар изо рта.
            let puff = (self.time * 0.5 + i as f64 * 0.3) % 1.0;
            let at = (x + f64::from(way) * (10.0 + puff * 3.0), 34.0 - puff * 7.0);
            self.ball(at, 2.0 + puff * 2.0, SNOW.alpha(0.5 * (1.0 - puff)));
        }
        self.pen
            .rect((0.0, 0.0, WIDE, TALL), c(0x3A5C9A).alpha(0.18));
    }

    /// Сани с углём и линзой, а тянешь их ты.
    fn sled(&mut self) {
        self.sky(DAY);
        let roll = self.time * 9.0;
        for i in 0..4 {
            let x = WIDE + 20.0 - (roll * 0.3 + f64::from(i) * 36.0) % 140.0;
            self.ball((x, 47.0), 13.0, c(0xBE8F96));
        }
        self.ground(GROUND, c(0x8A6050), c(0xB98A55));
        for i in 0..8 {
            let x = WIDE - (roll + f64::from(i) * 14.0) % (WIDE + 10.0);
            self.pen.rect((x, 54.0, 4.0, 1.0), c(0x6E4A3E));
        }
        let hop = f64::from(round(sin(roll * 0.5) * 0.6));
        self.crate_of((20.0, 45.0 + hop), Load::Coal);
        self.crate_of((39.0, 45.0 + hop), Load::Lens);
        self.pen.rect((8.0, 45.0 + hop, 44.0, 3.0), OUTLINE);
        self.pen.rect((9.0, 45.0 + hop, 42.0, 2.0), WOOD);
        self.pen.rect((9.0, 49.0, 42.0, 2.0), OUTLINE);
        self.pen.line((51.0, 50.0), (56.0, 45.0), 2.0, OUTLINE);
        self.pen.line((54.0, 45.0), (72.0, 41.0), 1.0, c(0xE9DFC8));
        let pose = Pose {
            walk: roll * 0.35,
            speed: 0.6,
            ..stands(1, self.time)
        };
        self.own((78.0, GROUND + 1.0), &pose, &Outfit::default());
    }

    /// Трюм котолёта: два ящика стоят, а третий — какой выберешь.
    fn hold(&mut self) {
        self.sky(DAY);
        self.ground(GROUND, c(0x8A6050), c(0xB98A55));
        self.pen.rect((8.0, 9.0, 81.0, 43.0), OUTLINE);
        self.pen.rect((9.0, 10.0, 79.0, 41.0), c(0xE8863C));
        self.pen.rect((9.0, 47.0, 79.0, 4.0), c(0xB85F2C));
        self.pen.rect((14.0, 15.0, 69.0, 31.0), OUTLINE);
        self.pen.rect((15.0, 16.0, 67.0, 29.0), c(0x3B3547));
        self.pen.rect((15.0, 42.0, 67.0, 3.0), c(0x6E7684));
        for x in [11.0, 84.0] {
            for y in [13.0, 29.0, 45.0] {
                self.pen.rect((x, y, 2.0, 2.0), c(0xFFC28A));
            }
        }
        self.crate_of((27.0, 42.0), Load::Coal);
        self.crate_of((48.0, 42.0), Load::Lens);
        self.crate_of((70.0, 42.0), Load::Choice);
    }

    // ---------------------------------------------------------------- ГЛАВА 4

    /// Вечер на площадке: котолёт готов, ящики уже внутри.
    fn ready(&mut self) {
        self.sky(EVENING);
        for x in [6.0, 84.0] {
            self.ball((x, 47.0), 12.0, c(0x8C5C78));
        }
        self.pen.rect((0.0, GROUND, WIDE, TALL), c(0x6B5A62));
        self.pen.rect((0.0, GROUND, WIDE, 2.0), c(0xD8B98A));
        self.pen.rect((0.0, 54.0, WIDE, 1.0), c(0x54464D));
        self.rocket(56.0, GROUND + 1.0);
        for x in [33.0, 79.0] {
            self.glow((x, 43.0), 9.0, WARM, 0.6);
            self.pen.rect((x - 2.0, 40.0, 4.0, 10.0), OUTLINE);
            self.pen.rect((x - 1.0, 41.0, 2.0, 5.0), WARM);
        }
        self.own(
            (19.0, GROUND + 1.0),
            &stands(1, self.time),
            &Outfit::default(),
        );
    }

    /// Темно. Светло только у котолёта, а из темноты глядят глаза.
    fn shades(&mut self) {
        self.pen.rect((0.0, 0.0, WIDE, TALL), c(0x0B0D18));
        self.glow((76.0, 34.0), 34.0, c(0xFFC36B), 0.5);
        self.pen.rect((0.0, GROUND, WIDE, TALL), c(0x17151F));
        self.pen.rect((52.0, GROUND, 45.0, 2.0), c(0x8C7A62));
        self.rocket(77.0, GROUND + 1.0);
        for (i, (x, up)) in [(11.0, 0.0), (31.0, 7.0), (50.0, 1.0)]
            .into_iter()
            .enumerate()
        {
            let i = i as f64;
            let x = x + f64::from(round(2.0 * sin(self.time * 0.8 + i * 1.7)));
            let low = GROUND - up + f64::from(round(1.4 * sin(self.time * 1.6 + i * 2.0)));
            let is_shut = (self.time + i * 1.3) % 3.1 < 0.14;
            self.shade((x, low), is_shut);
        }
    }

    /// Шесть цветных дуг тянутся к баку, и он наполняется.
    fn arcs(&mut self) {
        const COLORS: [Rgba; 6] = [
            c(0xFF5A5A),
            c(0xFFD24A),
            c(0x6BE07A),
            c(0x5CE0E6),
            c(0x5C8BFF),
            c(0xD873F0),
        ];
        self.sky(NIGHT);
        self.stars();
        self.pen.rect((0.0, GROUND, WIDE, TALL), c(0x4A4150));
        self.pen.rect((0.0, GROUND, WIDE, 2.0), c(0x8C7A62));
        for (i, color) in COLORS.into_iter().enumerate() {
            let is_left = i < 3;
            let far = 14.0 + 9.0 * (i % 3) as f64;
            let way = if is_left { -1.0 } else { 1.0 };
            let foot = 46.0 + way * (18.0 + far * 0.75);
            self.pen.rect((foot - 2.0, 45.0, 4.0, 5.0), FRAME);
            // Дуга: от горелки вверх и к котолёту.
            for step in 0..18 {
                let share = f64::from(step) / 17.0;
                let x = foot + (46.0 + way * 8.0 - foot) * share;
                let y = 44.0 - far * 4.0 * share * (1.0 - share) - share * 12.0;
                let lit = 0.55 + 0.45 * sin(self.time * 5.0 - share * 9.0 + i as f64);
                self.pen
                    .rect((x - 1.0, y - 1.0, 3.0, 3.0), color.alpha(0.35));
                self.pen.rect((x, y, 2.0, 2.0), color.alpha(lit));
            }
        }
        self.rocket(46.0, GROUND + 1.0);
        // Сколько уже налито.
        let full = (self.time / 4.0).min(1.0) * 30.0;
        let full = f64::from(round(full));
        self.pen.rect((88.0, 12.0, 6.0, 34.0), OUTLINE);
        self.pen.rect((89.0, 13.0, 4.0, 32.0), c(0x2F2A3A));
        self.pen
            .rect((89.0, 44.0 - full, 4.0, full + 1.0), c(0x8BF0C0));
    }

    // ---------------------------------------------------------------- ГЛАВА 5

    /// Котолёт сел у почты Снега, а окна у неё тёмные.
    fn landing(&mut self) {
        self.sky(FROST);
        self.peak((80.0, 14.0), (34.0, 40.0), c(0x2A3E62));
        self.ground(GROUND, SNOW, WHITE);
        self.boards((52.0, 26.0, 42.0, 25.0), WALL, SEAM);
        for (left, high, wide) in [(50.0, 23.0, 47.0), (54.0, 19.0, 43.0), (58.0, 15.0, 39.0)] {
            self.pen.rect((left, high, wide, 4.0), c(0x5B3A4A));
        }
        self.pen.rect((58.0, 13.0, 39.0, 3.0), SNOW);
        self.pen.rect((49.0, 25.0, 48.0, 2.0), SNOW);
        for x in [57.0, 79.0] {
            self.pane((x, 31.0, 10.0, 9.0), COLD);
            self.pen.rect((x - 1.0, 41.0, 12.0, 2.0), SNOW);
        }
        self.pen.rect((70.0, 36.0, 7.0, 14.0), FRAME);
        self.rocket(19.0, GROUND + 1.0);
        let winter = Outfit::of(Biome::Snow);
        self.own((42.0, GROUND + 1.0), &stands(1, self.time), &winter);
        self.question((42.0, 17.0), AMBER);
        self.snowfall(TALL);
    }

    /// Следы уходят в ельник, а под крыльцом стучат.
    fn prints(&mut self) {
        self.sky(FROST);
        for (x, tall) in [(60.0, 30.0), (76.0, 38.0), (92.0, 33.0), (84.0, 24.0)] {
            self.fir(x, 44.0, tall);
        }
        self.pen.rect((0.0, 42.0, WIDE, TALL), SNOW);
        self.pen.rect((0.0, 42.0, WIDE, 1.0), WHITE);
        // Крыльцо, а под ним дуги стука.
        self.boards((0.0, 12.0, 24.0, 24.0), WALL, SEAM);
        self.pen.rect((8.0, 18.0, 9.0, 18.0), FRAME);
        self.pen.rect((0.0, 35.0, 32.0, 4.0), OUTLINE);
        self.pen.rect((0.0, 36.0, 32.0, 2.0), WOOD);
        for x in [4.0, 27.0] {
            self.pen.rect((x, 39.0, 3.0, 7.0), WOOD_DARK);
        }
        self.pen.rect((8.0, 39.0, 18.0, 7.0), c(0x3E4F66));
        self.knocks((17.0, 47.0), 4.0, c(0xE0822E));
        // Следы появляются по одному.
        let seen = (self.time * 2.2) as i32 % 12;
        for i in 0..8.min(seen + 1) {
            let i = f64::from(i);
            let (x, y) = (36.0 + i * 6.5, 53.0 - i * 1.1 - (i % 2.0) * 2.0);
            self.pen.rect((x, y, 3.0, 2.0), c(0x7E97B4));
            self.pen.rect((x, y - 2.0, 1.0, 1.0), c(0x7E97B4));
            self.pen.rect((x + 2.0, y - 2.0, 1.0, 1.0), c(0x7E97B4));
        }
        self.snowfall(TALL);
    }

    /// Дуги стука одна за другой расходятся вверх: две короткие и длинная.
    fn knocks(&mut self, (x, low): (f64, f64), first: f64, ink: Rgba) {
        let beat = self.time % 2.8;
        for (i, from) in [0.0, 0.5, 1.0].into_iter().enumerate() {
            let age = beat - from;
            let long = if i == 2 { 1.2 } else { 0.6 };
            if !(0.0..long).contains(&age) {
                continue;
            }
            let share = age / long;
            let radius = first + 9.0 * share + if i == 2 { 2.0 } else { 0.0 };
            let ink = ink.alpha(1.0 - share * 0.8);
            for step in -6..=6 {
                let turn = f64::from(step) * 0.2;
                let (right, up) = (sin(turn) * radius, sin(turn + FRAC_PI_2) * radius);
                let (x, y) = (round(x + right), round(low - up));
                self.pen.rect((x.into(), y.into(), 2.0, 2.0), ink);
            }
        }
    }

    /// Печка горит, а места рядом с ней пустые: троих ещё надо найти.
    fn empty_places(&mut self) {
        self.boards((0.0, 0.0, WIDE, TALL), c(0x6E4A3C), c(0x5C3D32));
        self.pen.rect((0.0, GROUND, WIDE, TALL), c(0x452E28));
        self.stove(17.0, GROUND, true);
        for i in 0..TRIO.len() {
            let x = 44.0 + 19.0 * i as f64;
            self.figure((x, GROUND + 1.0), c(0x472F28), c(0x3A2520));
            self.question((x, GROUND - 7.0), AMBER);
        }
    }

    // ---------------------------------------------------------------- ГЛАВА 6

    /// Все дома, печка горит, а за окном ходит луч маяка.
    fn warm_post(&mut self) {
        self.boards((0.0, 0.0, WIDE, TALL), c(0x7A5040), c(0x664235));
        self.pen.rect((0.0, GROUND, WIDE, TALL), c(0x4E332B));
        self.pen.rect((66.0, 5.0, 26.0, 22.0), WOOD_DARK);
        self.pane((68.0, 7.0, 22.0, 18.0), NIGHT[2]);
        let way = sin(self.time * 0.9);
        let beam = 79.0 + way * 9.0;
        self.pen
            .rect((beam - 3.0, 7.0, 6.0, 18.0), LIGHT.alpha(0.45));
        self.pen.rect((66.0, 26.0, 26.0, 2.0), WOOD);
        self.stove(15.0, GROUND, true);
        let winter = Outfit::of(Biome::Snow);
        for (i, station) in TRIO.into_iter().enumerate() {
            let x = 52.0 + 17.0 * i as f64;
            self.actor(station, (x, GROUND + 1.0), -1, &winter);
        }
        self.own((36.0, GROUND + 1.0), &stands(-1, self.time), &winter);
    }

    /// Пол почты, а под ним темно — и оттуда стучат.
    fn under_the_floor(&mut self) {
        self.boards((0.0, 0.0, WIDE, 30.0), c(0x7A5040), c(0x664235));
        let winter = Outfit::of(Biome::Snow);
        self.actor(Station::Tisha, (34.0, 27.0), 1, &winter);
        self.own((62.0, 27.0), &stands(-1, self.time), &winter);
        self.pen.rect((0.0, 26.0, WIDE, TALL), EARTH);
        self.pen.rect((0.0, 26.0, WIDE, 4.0), OUTLINE);
        self.pen.rect((0.0, 26.0, WIDE, 3.0), WOOD);
        let mut x = 11.0;
        while x < WIDE {
            self.pen.rect((x, 26.0, 1.0, 3.0), WOOD_DARK);
            x += 17.0;
        }
        for (x, y, wide) in [
            (7.0, 36.0, 7.0),
            (22.0, 48.0, 9.0),
            (76.0, 39.0, 8.0),
            (88.0, 50.0, 6.0),
            (14.0, 53.0, 4.0),
            (69.0, 52.0, 5.0),
        ] {
            self.pen.rect((x, y, wide, 3.0), c(0x453A46));
            self.pen.rect((x, y, wide, 1.0), c(0x5A4D5B));
        }
        self.glow((48.0, 60.0), 17.0, c(0xFFB06A), 0.45);
        self.knocks((48.0, 58.0), 9.0, AMBER);
    }

    /// Шахта: лестница уходит в темноту, а на самом дне тепло.
    fn shaft(&mut self) {
        self.sky(FROST);
        self.pen.rect((0.0, 30.0, WIDE, TALL), EARTH);
        self.pen.rect((0.0, 28.0, WIDE, 3.0), SNOW);
        for (x, y, wide) in [
            (6.0, 38.0, 8.0),
            (20.0, 49.0, 10.0),
            (80.0, 40.0, 9.0),
            (88.0, 51.0, 7.0),
            (10.0, 54.0, 5.0),
        ] {
            self.pen.rect((x, y, wide, 3.0), c(0x453A46));
            self.pen.rect((x, y, wide, 1.0), c(0x5A4D5B));
        }
        self.pen.rect((44.0, 27.0, 26.0, TALL), c(0x120E16));
        let breath = 0.5 + 0.16 * sin(self.time * 1.5);
        self.glow((57.0, 58.0), 15.0, c(0xFFA45C), breath);
        for x in [42.0, 69.0] {
            self.pen.rect((x, 24.0, 3.0, TALL), OUTLINE);
            self.pen.rect((x, 24.0, 2.0, TALL), WOOD);
        }
        self.pen.rect((40.0, 22.0, 34.0, 4.0), OUTLINE);
        self.pen.rect((41.0, 23.0, 32.0, 2.0), WOOD);
        // Верёвочная лестница.
        for x in [52.0, 61.0] {
            self.pen.rect((x, 25.0, 1.0, 26.0), c(0xC9A66B));
        }
        let mut rung = 29.0;
        while rung < 50.0 {
            self.pen.rect((52.0, rung, 10.0, 1.0), c(0xC9A66B));
            rung += 5.0;
        }
        let winter = Outfit::of(Biome::Snow);
        self.own((25.0, 29.0), &stands(1, self.time), &winter);
        self.question((84.0, 20.0), AMBER);
        self.snowfall(28.0);
    }

    // ---------------------------------------------------------------- СВОБОДНАЯ ИГРА

    /// Большое дерево, под ним колокольчик, а рядом котик строит дом. Вечером то же место тихое, и снизу стучат.
    fn yard(&mut self, is_evening: bool) {
        const CROWN: [((f64, f64), f64); 4] = [
            ((66.0, 17.0), 12.0),
            ((88.0, 17.0), 12.0),
            ((77.0, 9.0), 14.0),
            ((77.0, 20.0), 13.0),
        ];
        let (leaf, shade, bark) = if is_evening {
            (c(0x3C5A4E), c(0x2E4741), c(0x55403C))
        } else {
            (c(0x6FA854), c(0x538A48), WOOD_DARK)
        };
        if is_evening {
            self.sky([c(0x2B2748), c(0x4A3F6B), c(0x7A5480), c(0xB9737C)]);
            self.stars();
        } else {
            self.sky(DAY);
            self.ball((13.0, 11.0), 6.0, c(0xFFF0C0));
            for (x, radius) in [(8.0, 15.0), (36.0, 12.0), (58.0, 16.0)] {
                self.ball((x, 50.0), radius, c(0xBE8F96));
            }
        }
        if is_evening {
            self.ground(GROUND, c(0x4B3640), c(0x5E6B4E));
        } else {
            self.ground(GROUND, c(0x8A6050), c(0x86A955));
        }
        // Большое дерево и его колокольчик.
        self.pen.rect((73.0, 20.0, 8.0, 31.0), bark);
        self.pen.rect((70.0, 47.0, 14.0, 4.0), bark);
        for (at, radius) in CROWN {
            self.ball((at.0, at.1 + 2.0), radius, shade);
        }
        for (at, radius) in CROWN {
            self.ball((at.0 - 1.0, at.1 - 1.0), radius - 2.0, leaf);
        }
        let swing = if is_evening {
            f64::from(round(1.6 * sin(self.time * 6.0)))
        } else {
            0.0
        };
        self.pen.rect((60.0, 28.0, 1.0, 4.0), OUTLINE);
        self.bell((60.0 + swing, 32.0));
        // Дом: стены уже стоят, крышу котик докладывает.
        self.boards((9.0, 31.0, 24.0, 19.0), WALL, SEAM);
        for (left, high, wide) in [(7.0, 28.0, 28.0), (11.0, 24.0, 20.0)] {
            self.pen.rect((left, high, wide, 4.0), c(0x9E5A52));
            self.pen.rect((left, high, wide, 1.0), c(0xC07A6A));
        }
        let glass = if is_evening { WARM } else { GLASS };
        if is_evening {
            self.glow((20.0, 38.0), 15.0, WARM, 0.6);
        }
        self.pane((16.0, 34.0, 8.0, 8.0), glass);
        let pose = Pose {
            work: !is_evening,
            ..stands(if is_evening { 1 } else { -1 }, self.time)
        };
        if is_evening {
            // Стучат из-под корней.
            self.glow((58.0, 60.0), 13.0, c(0xFFB06A), 0.55);
            self.knocks((58.0, 58.0), 5.0, AMBER);
            self.own((40.0, GROUND + 1.0), &pose, &Outfit::default());
            return;
        }
        // Блок в лапах то ложится на крышу, то нет.
        let high = 19.0 + f64::from(round(sin(self.time * 3.0)));
        self.pen.rect((25.0, high, 7.0, 6.0), OUTLINE);
        self.pen.rect((26.0, high + 1.0, 5.0, 4.0), c(0x9E5A52));
        self.pen.rect((26.0, high + 1.0, 5.0, 1.0), c(0xC07A6A));
        self.own((43.0, GROUND + 1.0), &pose, &Outfit::default());
        self.actor(Station::Table, (89.0, GROUND + 1.0), -1, &Outfit::default());
    }

    /// Золотой колокольчик: `at` — за что он подвешен.
    fn bell(&mut self, (x, high): (f64, f64)) {
        const GOLD: Rgba = c(0xFFC94D);
        for (left, down, wide, tall) in [(-2.0, 0.0, 5.0, 3.0), (-3.0, 3.0, 7.0, 3.0)] {
            self.pen.rect(
                (x + left - 1.0, high + down - 1.0, wide + 2.0, tall + 2.0),
                OUTLINE,
            );
        }
        self.pen.rect((x - 2.0, high, 5.0, 3.0), GOLD);
        self.pen.rect((x - 3.0, high + 3.0, 7.0, 3.0), GOLD);
        self.pen.rect((x - 1.0, high + 1.0, 1.0, 3.0), LIGHT);
        self.pen.rect((x, high + 6.0, 1.0, 2.0), OUTLINE);
    }

    /// Ночь. Котик слушает, а глубоко под корнями кто-то стучит: там тепло.
    fn deep(&mut self) {
        const GRASS: f64 = 31.0;
        self.pen.rect((0.0, 0.0, WIDE, GRASS), NIGHT[0]);
        self.pen.rect((0.0, 15.0, WIDE, GRASS - 15.0), NIGHT[1]);
        self.stars();
        self.pen.rect((0.0, GRASS, WIDE, TALL), EARTH);
        self.pen.rect((0.0, GRASS, WIDE, 2.0), c(0x4C6B4A));
        for (x, y, wide) in [
            (6.0, 36.0, 8.0),
            (19.0, 46.0, 9.0),
            (37.0, 37.0, 6.0),
            (88.0, 39.0, 7.0),
            (8.0, 53.0, 6.0),
            (82.0, 52.0, 8.0),
        ] {
            self.pen.rect((x, y, wide, 3.0), c(0x453A46));
            self.pen.rect((x, y, wide, 1.0), c(0x5A4D5B));
        }
        let breath = 0.5 + 0.14 * sin(self.time * 1.6);
        self.glow((55.0, 62.0), 20.0, c(0xFFB06A), breath);
        // Ствол Большого дерева и его корни: они ведут к свету.
        const BARK: Rgba = c(0x55403C);
        self.pen.rect((72.0, 0.0, 10.0, GRASS + 2.0), BARK);
        self.pen.rect((69.0, GRASS - 3.0, 16.0, 5.0), BARK);
        for root in [
            [(75.0, 30.0), (70.0, 37.0), (65.0, 41.0), (62.0, 48.0)],
            [(79.0, 30.0), (81.0, 38.0), (77.0, 45.0), (78.0, 52.0)],
            [(72.0, 30.0), (62.0, 34.0), (54.0, 37.0), (51.0, 43.0)],
        ] {
            self.pen.path(&root, 2.0, c(0x6B4A3A));
        }
        self.knocks((55.0, 61.0), 9.0, AMBER);
        self.own(
            (31.0, GRASS + 1.0),
            &stands(1, self.time),
            &Outfit::default(),
        );
        self.question((48.0, 22.0), AMBER);
    }

    fn next(&mut self, heading: Option<Heading>) {
        self.sky(NIGHT);
        self.stars();
        self.glow(
            (48.5, 28.5),
            27.0,
            LIGHT,
            0.34 + 0.06 * sin(self.time * 1.5),
        );
        let bob = f64::from(round(sin(self.time * 2.0)));
        if let Some(heading) = heading {
            return heading.draw(self.pen.0, Vec2::new(24.0, 4.0 + bob), 3.0);
        }
        let time = self.time;
        self.pen.0.aside(Vec2::new(48.0, 42.0), |canvas| {
            canvas.enlarged(3.0, |canvas| {
                let you = (Look(0), None);
                let pen = Pen(canvas);
                Shot { pen, you, time }.question((0.0, 0.0), AMBER);
            });
        });
    }

    // ---------------------------------------------------------------- ВОТ КТО СТУЧИТ

    /// На сколько спящая кошка приподнялась на вдохе.
    fn breath(&self) -> f64 {
        round(0.5 - 0.5 * sin(self.time * 1.5 + FRAC_PI_2)).into()
    }

    /// Мурра среди звёзд — такая же, какой её видно в телескоп.
    fn curled(&mut self) {
        self.pen.rect((0.0, 0.0, WIDE, TALL), c(0x0B0D1E));
        self.stars();
        for (x, y) in [(6.0, 41.0), (17.0, 50.0), (80.0, 44.0), (90.0, 53.0)] {
            self.pen.rect((x, y, 1.0, 1.0), WHITE.alpha(0.6));
        }
        self.glow((46.0, 32.0), 25.0, FUR[2], 0.4);
        let murra = Rc::new(globe::paint_murra(18));
        let breath = self.breath();
        curl(self.pen.0, &murra, Vec2::new(46.0, 32.0), 1.0, breath);
        // Сопит во сне.
        for i in 0..3 {
            let share = (self.time * 0.3 + f64::from(i) / 3.0) % 1.0;
            let (x, y) = (70.0 + 13.0 * share, 19.0 - 15.0 * share);
            let (x, y) = (f64::from(round(x)), f64::from(round(y)));
            let ink = LIGHT.alpha(1.0 - share);
            self.pen.rect((x, y, 4.0, 1.0), ink);
            self.pen.rect((x + 2.0, y + 1.0, 1.0, 1.0), ink);
            self.pen.rect((x + 1.0, y + 2.0, 1.0, 1.0), ink);
            self.pen.rect((x, y + 3.0, 4.0, 1.0), ink);
        }
    }

    /// Её спина — целые холмы: на них дерево, домик и мы. А по краям видно ушко и хвост.
    fn on_her_back(&mut self) {
        self.sky(DAY);
        let rise = self.breath();
        // Ушко изредка вздрагивает: приснилось что-то.
        let twitch = if self.time % 2.6 > 2.3 { 3.0 } else { 0.0 };
        let (ear, inside) = ((10.0 - twitch, 12.0), (12.0 - twitch, 23.0));
        self.pen.shape(&[(0.0, 62.0), ear, (31.0, 60.0)], FUR[0]);
        self.pen.shape(&[(2.0, 62.0), ear, (28.0, 60.0)], FUR[1]);
        self.pen
            .shape(&[(8.0, 62.0), inside, (23.0, 60.0)], c(0xE79AA8));
        // Хвост в полоску, кончик у него светлый.
        for i in 0..22 {
            let share = f64::from(i) / 21.0;
            let (x, y) = (96.0 - 15.0 * share * share, 54.0 - 40.0 * share);
            let ink = match i {
                18.. => c(0xDDEFE2),
                _ if i / 3 % 2 == 0 => FUR[1],
                _ => c(0x1F4F4E),
            };
            self.ball((f64::from(round(x)), f64::from(round(y)) - rise), 5.0, ink);
        }
        self.ball((48.0, 127.0 - rise), 90.0, FUR[1]);
        self.ball((48.0, 129.0 - rise), 90.0, FUR[2]);
        for i in 0..34 {
            let i = f64::from(i);
            let (x, y) = (8.0 + (i * 29.0) % 80.0, 44.0 + (i * 5.0) % 13.0);
            let ink = FUR[[0, 3][i as usize % 2]];
            self.pen.rect((x, y - rise, 2.0, 1.0), ink);
            self.pen.rect((x + 2.0, y - rise + 1.0, 1.0, 1.0), ink);
        }
        // Домик и дерево.
        self.boards((29.0, 28.0 - rise, 15.0, 13.0), WALL, SEAM);
        self.pen.rect((27.0, 24.0 - rise, 19.0, 4.0), c(0x9E5A52));
        self.pen.rect((30.0, 21.0 - rise, 13.0, 3.0), c(0x9E5A52));
        self.pane((33.0, 31.0 - rise, 6.0, 6.0), WARM);
        self.pen.rect((74.0, 30.0 - rise, 3.0, 13.0), WOOD_DARK);
        self.ball((75.0, 26.0 - rise), 8.0, c(0x538A48));
        self.ball((74.0, 25.0 - rise), 6.0, c(0x6FA854));
        self.own(
            (57.0, 39.0 - rise),
            &stands(1, self.time),
            &Outfit::default(),
        );
    }

    /// В самой серединке, в тепле, спит клубком котёнок. И стучит во сне.
    fn kitten(&mut self) {
        self.pen.rect((0.0, 0.0, WIDE, TALL), FUR[0].darkened(0.5));
        for (radius, dark) in [(47.0, 0.42), (40.0, 0.32), (33.0, 0.22), (26.0, 0.1)] {
            self.ball((48.0, 31.0), radius, FUR[0].darkened(dark));
        }
        let rings = [(21.0, 0x8A5A2E), (19.0, 0xC4843A), (17.0, 0xEDB45A)];
        for (radius, ink) in rings {
            self.ball((48.0, 32.0), radius, c(ink));
        }
        let warm = 0.5 + 0.5 * sin(self.time * 1.5);
        self.ball((48.0, 32.0), 14.0, c(0xFFE29A).alpha(0.4 + 0.3 * warm));
        self.knocks((48.0, 32.0), 21.0, LIGHT);
        let kitten = Rc::new(globe::paint_star(10, c(0xFFF0B8)));
        let breath = self.breath();
        curl(self.pen.0, &kitten, Vec2::new(48.0, 33.0), 1.0, breath);
    }
}

/// Контур всего реквизита, как у котиков.
const OUTLINE: Rgba = c(0x2A1E24);

/// Что в ящике.
#[derive(Clone, Copy)]
enum Load {
    Coal,
    Lens,
    /// Какой выберешь.
    Choice,
}

/// Котик стоит и дышит.
fn stands(way: i32, breath: f64) -> Pose {
    Pose {
        facing: way,
        walk: 0.0,
        breath,
        speed: 0.0,
        air: false,
        work: false,
        crouch: false,
        stance: Stance::Free,
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::pixels::Image;
    use alloc::{collections::BTreeSet, vec::Vec};

    fn frames() -> impl Iterator<Item = (Comic, usize)> {
        let all = Chapter::ALL.into_iter().map(Comic::Flight);
        let all = all.chain([Comic::Knock, Comic::Answer]);
        let letters = (0..7).map(|land| Comic::Letter { land, home: 31337 });
        let all = all.chain(letters);
        all.flat_map(|comic| (0..FRAMES).map(move |frame| (comic, frame)))
    }

    fn image(comic: Comic, frame: usize, time: f64) -> Vec<[u8; 4]> {
        let mut canvas = Canvas::default();
        draw(&mut canvas, comic, frame, (Look(4214), None), time);
        let mut image = Image::new(SIZE.0, SIZE.1);
        image.play(&canvas.list, 0);
        image.pixels
    }

    /// Рисунок закрывает всё своё место, не стоит столбом и не похож на остальные.
    #[test]
    fn every_picture_fills_its_frame_and_moves() {
        let mut seen = BTreeSet::new();
        for (comic, frame) in frames() {
            let early = image(comic, frame, 0.4);
            let is_solid = early.iter().all(|[.., light]| *light == 255);
            assert!(is_solid, "{comic:?} {frame}: дыра");
            let later = image(comic, frame, 2.2);
            assert!(early != later, "{comic:?} {frame}: стоит");
            assert!(seen.insert(early), "{comic:?} {frame}: уже была");
        }
    }

    /// У каждой страницы журнала своя картинка, и она тоже закрывает всё своё место и не стоит. А крупная — та же самая.
    #[test]
    fn every_page_has_its_own_picture() {
        let image = |page: Page, time: f64, is_large: bool| {
            let mut canvas = Canvas::default();
            let (size, draw) = if is_large {
                (
                    SIZE,
                    draw_large_page as fn(&mut Canvas, Page, i64, Viewer<'_>, f64),
                )
            } else {
                (SMALL, draw_page as _)
            };
            draw(&mut canvas, page, 31337, (Look(4214), None), time);
            let mut image = Image::new(size.0, size.1);
            image.play(&canvas.list, 0);
            image.pixels
        };
        let mut seen = BTreeSet::new();
        for page in Page::all() {
            let early = image(page, 0.4, true);
            assert!(
                early.iter().all(|[.., light]| *light == 255),
                "{page:?}: дыра"
            );
            assert!(early != image(page, 2.2, true), "{page:?}: стоит");
            let small = image(page, 0.4, false);
            assert!(
                small.iter().all(|[.., light]| *light == 255),
                "{page:?}: дыра"
            );
            assert!(seen.insert(early), "{page:?}: уже была");
        }
        assert_eq!(seen.len(), usize::from(Page::COUNT));
    }

    /// Строки короткие, а тайны не выдают: кто мигает и кто стучит, узнают в самой игре.
    #[test]
    fn the_words_are_short_and_keep_the_secret() {
        let seven = (0..FRAMES).map(|frame| (Comic::Seven { home: 31337 }, frame));
        for (comic, frame) in frames().chain(seven) {
            let words = words(comic)[frame];
            assert!(words.chars().count() <= 50, "{words}");
            for secret in ["фонарщик", "сердц", "спит планета", "Мурра стучит"]
            {
                assert!(!words.contains(secret), "{words}");
            }
        }
    }

    /// Кто просил меньше мерцания, видит каждый огонёк зажжённым.
    #[test]
    fn the_still_picture_is_lit() {
        assert!(blinks(STILL) && !blinks(2.0));
    }
}
