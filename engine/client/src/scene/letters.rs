//! Письма и дневник там, где их читают (scripts/world/letter_marks.gd): конверты над терминалами
//! края, чьё письмо ещё не сложено, и листок над тем, который котик только что прочёл. Рисунок
//! конверта и слова листков — engine/src/letters.rs.
use super::{
    aloud::{seat_tone, TWIN},
    now::Area,
    Scene, STEP,
};
use crate::{render::Canvas, text};
use mur_glitch_core::{
    body::center,
    canvas::{self, Rect},
    letters::{self, Sheet},
    lore::Page,
    math::Vec2,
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
/// Букв в строке, если места вдоволь: крупных пальцу и обычных мыши. Меньше стольких не бывает.
const LETTERS: [usize; 2] = [46, 34];
const NARROW: usize = 18;
/// Рваный край: ширина зубчика, высота и шаг.
const TOOTH: (i32, i32) = (3, 2);
const TEETH: i32 = 6;
/// Голос читает листок дольше, чем глаза, но если он застрял, листок не висит дольше стольких секунд.
const HELD: f64 = 60.;
/// Конверт не выходит за клетку терминала дальше.
const REACH: f32 = 42.;
/// Табличка запаса пруда задевает конверт, если до её верха меньше стольких точек вбок и по высоте. Над ней он и прыгает.
const PLATE: (f64, f64) = (34., 16.);
const OVER: f64 = 2.;
/// Играют и те, кто ещё не читает. Подсказка одна на мир, вместе с первой же страницей.
const LISTEN: &str = "Хочешь послушать? Пауза → «Настройки» → «Вслух»";

const EDGE: u32 = 0x4a3524;
const TITLE: u32 = 0xa05a2c;
/// Чем пишут и на чём: семёрка — чернилами на бумаге, а двойник — тенью.
const PAPER: (u32, u32) = (0x33242e, 0xf6e9c8);
const SHADE: (u32, u32) = (0xe9ddfb, 0x3a2b4e);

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
}

/// Листок, разложенный по кадру.
struct Place {
    area: Area,
    big: i32,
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
        })
    }

    /// Дочитали: на том же месте следующий.
    fn turn(self) -> Option<Self> {
        Self::new(self.rest.collect(), self.at, self.tone)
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
            let tone = match page {
                Page::Letter { land, .. } => seat_tone(land.into()),
                Page::Chapter(_) => 0,
            };
            self.paper = Paper::new(sheets, at, tone);
            if diary.pages().count() == 1 && !self.reads_aloud {
                self.say(LISTEN);
            }
        }
        let Some(mut paper) = self.paper.take() else {
            return;
        };
        if !self.has_window() {
            paper.left -= STEP;
            paper.age += STEP;
            if self.aloud.holds_paper && paper.age < HELD {
                paper.left = paper.left.max(FADE);
            }
        }
        // Кому читают вслух, тот слушает и на ходу.
        let is_left = paper.at.distance_to(self.world.hero.position) > FAR;
        if is_left && !self.aloud.is_on {
            paper.rest = Vec::new().into_iter();
            paper.left = paper.left.min(FADE);
        }
        self.paper = if paper.left > 0. {
            Some(paper)
        } else {
            paper.turn()
        };
    }

    /// Что на листке, для чтения вслух: слова, тон автора и сколько секунд он висит.
    pub(super) fn paper_words(&self) -> Option<(String, i8, f64)> {
        let paper = self.paper.as_ref().filter(|paper| paper.age > 0.)?;
        let Sheet {
            title,
            text,
            is_twin,
        } = &paper.sheet;
        // «Письмо из края «Снег» · 1/3»: счёт кусочков голосу ни к чему.
        let title = title.split(" · ").next().unwrap_or_default();
        let words = [title, &self.labels().line(text)].join(" · ");
        Some((words, if *is_twin { TWIN } else { paper.tone }, paper.age))
    }

    /// Где висит листок. `None` — читать нечего, или его закрыло окно.
    pub(super) fn paper_area(&self) -> Option<Area> {
        let paper = self.paper.as_ref().filter(|_| !self.has_window())?;
        Some(self.place_paper(paper).area)
    }

    /// Листок встаёт над своим терминалом мимо полосок котика, миникарты и кнопок, а мышкой — и
    /// мимо карточки: пальцу буквы нужны крупные, и рядом с ней им тесно.
    fn place_paper(&self, paper: &Paper) -> Place {
        let big = if self.phone { 2 } else { 1 };
        let words = self.labels().line(&paper.sheet.text);
        let (middle, low) = self.onto((paper.at.x as i32, paper.at.y as i32));
        let north = self.shape.insets[1] + GAP;
        let mut blocks = vec![self.bars_area(), self.map_area()];
        blocks.extend(self.pad_areas().into_iter().chain(self.team_area()));
        blocks.extend(self.card_area().filter(|_| big == 1));
        let mut letters = LETTERS[big as usize - 1];
        loop {
            let wrap = |words, is_title| {
                let rows = text::wrap(words, letters).into_iter();
                rows.map(move |row| (row, is_title))
            };
            let title = wrap(&paper.sheet.title, true);
            let rows: Vec<_> = title.chain(wrap(&words, false)).collect();
            let wide = letters as i32 * text::width("О", big) + 2 * PAD.0;
            let tall = rows.len() as i32 * (7 * big + 4) - 4 + 2 * PAD.1;
            let y = (low - tall - TOOTH.1).max(north);
            let beside = |(from, to): (i32, i32)| (middle - wide / 2).min(to - wide).max(from);
            // Берём просвет, куда листок влезет, и ближний к терминалу. Тесно везде — самый широкий.
            let gaps = self.gaps(&blocks, (y, y + tall + TOOTH.1));
            let gap = gaps.into_iter().min_by_key(|&(from, to)| {
                let off = (beside((from, to)) + wide / 2 - middle).abs();
                ((wide + from - to).max(0), off)
            });
            let gap = gap.unwrap_or((0, self.shape.size.0));
            let fits = text::fit((gap.1 - gap.0 - 2 * PAD.0) / big).max(NARROW);
            if fits >= letters {
                let area = [beside(gap), y, wide, tall];
                return Place { area, big, rows };
            }
            // Уже — значит, выше, и рядом могут оказаться уже другие плашки.
            letters = fits;
        }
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
        let Place { area, big, rows } = self.place_paper(paper);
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
        for (row, (words, is_title)) in (0..).zip(&rows) {
            let line = y + PAD.1 + row * (7 * big + 4);
            let color = if *is_title { TITLE } else { ink };
            canvas.label(x + PAD.0, line, big, words, color);
        }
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
            let sheets: Vec<Sheet> = sheets.collect();
            let hero = scene.world.hero.position;
            let away = (-6..=6).flat_map(|x| (-4..=2).map(move |y| (x * 40, y * 30)));
            for ((right, down), sheet) in away.zip(sheets.iter().cycle()) {
                let at = hero.offset(right.into(), down.into());
                let paper = Paper::new(vec![sheet.clone()], at, 0).unwrap();
                let Place { area, big, rows } = scene.place_paper(&paper);
                let shape = scene.shape;
                let [west, north, east, _] = shape.insets;
                let [x, y, wide, _] = area;
                let inside = x >= west && y >= north && x + wide <= shape.size.0 - east;
                assert!(inside, "{shape:?}: {area:?}");
                let mut others = vec![scene.bars_area(), scene.map_area()];
                others.extend(scene.pad_areas());
                for other in others {
                    assert!(!crosses(area, other), "{shape:?}: {area:?} и {other:?}");
                }
                for (row, _) in rows {
                    assert!(text::width(&row, big) <= wide - 2 * PAD.0, "{row}");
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
}
