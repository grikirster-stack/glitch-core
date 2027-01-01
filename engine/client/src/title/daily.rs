//! «Мир дня» в главном меню (ADR-023): у сегодняшней даты свой мир, один на всех котиков. Кнопка начинает его
//! или продолжает начатый, а строки под ней говорят, какое сегодня задание и чем кончилось вчера.
use super::{centered, panel, shade, Rect, BORDER, GOLD, LIGHT, MINT, TEXT};
use crate::{render::Canvas, text, tr::Lang, worlds, App};
use mur_glitch_core::{
    daily::{Date, Task},
    legacy_save::Summary,
    terrain::Biome,
    world::GameWorld,
};
use std::path::PathBuf;

const SUN: [u8; 7] = [8, 34, 28, 93, 28, 34, 8];

/// Что меню знает о мире этого дня.
pub(super) struct Card {
    date: Date,
    /// Какой это мир в списке игрока. `None` — сегодня его ещё не начинали.
    number: Option<usize>,
    progress: Option<(i64, bool)>,
    task: &'static str,
    yesterday: Option<(i64, bool)>,
}

/// Мир этого дня среди миров игрока. Другой мир с таким же названием не в счёт.
fn find(date: Date, own: &[PathBuf]) -> Option<(usize, Summary)> {
    let title = date.title();
    let mut worlds = worlds::titled(own, &title);
    worlds.find(|(_, world)| world.home_seed == date.number() && !world.creative)
}

impl Card {
    pub fn new(date: Date, own: &[PathBuf]) -> Self {
        let (number, world) = find(date, own).unzip();
        let progress = world.as_ref().map(|w| (w.day, w.daily_done));
        // У начатого мира задание могло быть другим — берём сохранённое.
        let kept = world.as_ref().and_then(|w| Task::by_key(&w.daily_key));
        let task = kept.unwrap_or(date.task()).text;
        let yesterday = find(date.yesterday(), own).map(|(_, w)| (w.day, w.daily_done));
        Self {
            date,
            number,
            progress,
            task,
            yesterday,
        }
    }

    /// Файл мира не перечитываем, даже если только что выбрали другой язык.
    pub(super) fn lines(&self, lang: Lang) -> Vec<(String, u32)> {
        let about = match self.progress {
            Some((day, _)) => lang.fill(
                "Уже начат: продолжишь с дня {day}",
                &[("day", &day.to_string())],
            ),
            None if self.date.land() == Biome::Meadow => lang.fill(
                "Сегодня у всех котиков мир {n}",
                &[("n", &self.date.number().to_string())],
            ),
            None => lang.fill(
                "Суббота: у всех край «{land}»",
                &[("land", &super::land_name(lang, self.date.land()))],
            ),
        };
        let title = if self.progress.is_some_and(|(_, done)| done) {
            "Задание дня выполнено:"
        } else {
            "Задание дня:"
        };
        let mut lines = vec![
            (about, LIGHT),
            (lang.text(title).into(), GOLD),
            (lang.text(self.task).into(), GOLD),
        ];
        if let Some((day, done)) = self.yesterday {
            let key = if done {
                "Вчера: день {day}, задание выполнено"
            } else {
                "Вчера: день {day}"
            };
            lines.push((lang.fill(key, &[("day", &day.to_string())]), LIGHT));
        }
        lines
    }

    /// Солнце выделяет мир дня, а рамка и нажатие такие же, как у соседних кнопок.
    pub fn draw(&self, c: &mut Canvas<'_>, rect: Rect, selected: bool, pressed: bool) {
        panel(
            c,
            rect,
            if selected { MINT } else { BORDER },
            shade(selected, pressed),
        );
        let (x, y, w, h) = rect;
        c.symbol(x + 9, y + 6, 2, &SUN, 7, GOLD);
        let date = self.date.label();
        let (day, month) = date.split_once(' ').unwrap_or((&date, ""));
        let date = c.lang.fill(
            "{day} {month}",
            &[("day", day), ("month", c.lang.text(month))],
        );
        let label = c.lang.fill("Мир дня · {date}", &[("date", &date)]);
        centered(c, x + w / 2 + 9, y + (h - 7) / 2, 1, &label, TEXT);
        for (row, (line, color)) in (0..).zip(self.lines(c.lang)) {
            // Длинное задание на чужом языке не залезет на соседние кнопки.
            let line = text::cut(&line, text::fit(w));
            centered(c, x + w / 2, y + h + 5 + row * 10, 1, &line, color);
        }
    }
}

impl App {
    /// На сколько секунд местные часы впереди гринвичских: мир дня меняется в полночь игрока.
    pub fn set_zone(&mut self, seconds: i64) {
        self.zone = seconds;
    }

    pub(crate) fn today(&self) -> Date {
        Date::of_clock(worlds::unix_now() + self.zone)
    }

    /// Миры на диске стали другими.
    pub(crate) fn refresh_daily(&mut self) {
        let today = self.today();
        if let Some(menu) = &mut self.menu {
            menu.daily = Card::new(today, &self.own);
        }
    }

    /// Меню могло простоять открытым через полночь.
    pub(super) fn check_midnight(&mut self) {
        let today = self.today();
        let card = self.menu.as_ref().map(|menu| &menu.daily);
        if card.is_some_and(|card| card.date != today) {
            self.refresh_daily();
        }
    }

    /// Продолжить сегодняшний мир или начать его.
    pub(super) fn enter_today(&mut self) {
        self.find_worlds();
        let Some(menu) = &self.menu else { return };
        let Card { date, number, .. } = menu.daily;
        if !number.is_some_and(|number| self.reopen(number)) {
            let player = worlds::player(&self.profile, self.home);
            self.begin(GameWorld::of_day(date, player), None);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{
        scene::Trip,
        text,
        title::languages::{drawn, russian, LANGUAGES},
        Device,
    };
    use mur_glitch_core::{
        daily::{Goal, TASKS},
        math::Vec2,
        skills::Skills,
        world::{save::encode, Input, Player},
        worldgen::{house::Kind, Lot},
    };
    use std::fs;

    const PLAYER: Player = Player {
        hotbar: 10,
        skills: Skills(0),
        auto_step: false,
    };

    fn date(number: i64) -> Date {
        Date::of_world(number).unwrap()
    }

    fn words(card: &Card) -> Vec<String> {
        card.lines(Lang::default())
            .into_iter()
            .map(|(line, _)| line)
            .collect()
    }

    /// По дню на каждое задание. Тени ходят ночью, к ним — и час.
    const DAYS: [(i64, f64); 12] = [
        (20261215, 0.8),
        (20261216, 0.3),
        (20261217, 0.3),
        (20261218, 0.3),
        (20261230, 0.3),
        (20261220, 0.8),
        (20261221, 0.3),
        (20261222, 0.3),
        (20261223, 0.3),
        (20261224, 0.3),
        (20261225, 0.3),
        (20270102, 0.3),
    ];

    /// Мир дня с первой же секунды говорит о своём задании, и на любом языке. Днём о ночном — чего ждать.
    #[test]
    fn the_card_speaks_of_the_task_in_every_language() {
        let mut goals = Vec::new();
        let mornings = DAYS.map(|(number, _)| (number, 0.3));
        for (number, hour) in DAYS.into_iter().chain(mornings) {
            goals.push(date(number).task().goal);
            let mut world = GameWorld::of_day(date(number), PLAYER);
            world.give_kit();
            world.clock.time = hour;
            for _ in 0..30 {
                world.play(Input::default());
            }
            let card = world.now(false).expect("карточка есть");
            assert_eq!(card.title, "Задание дня", "{number}: {card:?}");
            for code in LANGUAGES {
                for words in [&card.title, &card.text, &card.detail] {
                    let shown = Lang::from_code(code).say(words);
                    let is_told = shown.as_ref().is_some_and(|shown| !russian(shown));
                    assert!(is_told, "{number}, {code}: {words} → {shown:?}");
                }
            }
        }
        for task in &TASKS {
            assert!(goals.contains(&task.goal), "{:?}", task.goal);
        }
    }

    /// Задание дня в ленте — последнее слово, и длинные рассказы его не заслоняют. А о самой Мурре говорят один раз.
    #[test]
    fn the_task_has_the_last_word_and_murra_is_introduced_once() {
        let mut trip = Trip::new("daily-words", Device::Keys);
        trip.app.enter_today();
        trip.live(3.);
        let shown = drawn(&trip.app);
        let is_shown = shown.iter().any(|line| line.starts_with("Задание дня: "));
        assert!(is_shown, "{shown:?}");
        assert!(trip.said("Мурра, планета котиков"));

        // В этом мире что-то сделали, и он записан.
        trip.scene().touched = true;
        trip.app.leave();
        let world = GameWorld::of_day(date(20261217), PLAYER);
        trip.app.begin(world, None);
        trip.live(1.);
        assert!(trip.said("Задание дня: ") && !trip.said("Мурра, планета котиков"));
    }

    /// Котик уже у цели: у двери, в комнате, у шахты или рядом с тенью.
    fn arrive(trip: &mut Trip, goal: Goal) {
        let door = |world: &GameWorld, is_wanted: &dyn Fn(&Lot) -> bool| {
            let mut houses = world.land.houses.iter();
            let lot = houses.find(|lot| is_wanted(lot)).unwrap();
            let x = f64::from(lot.cell.x * 16) + lot.house.door + 11.;
            Vec2::new(x, f64::from(lot.cell.y * 16 - 12))
        };
        let world = trip.scene().world_mut_for_tests();
        let at = match goal {
            Goal::Roof => door(world, &|lot| lot.house.kind == Kind::Hero),
            Goal::Scope => door(world, &|lot| lot.house.kind == Kind::Stars),
            Goal::Secret => door(world, &|lot| lot.house.kind == Kind::Smith),
            Goal::Kitten => {
                let x = world.kitten.as_ref().unwrap().body.position.x();
                let wide = |lot: &Lot| f64::from(lot.house.cols * 16);
                let left = |lot: &Lot| f64::from(lot.cell.x * 16);
                door(world, &|lot| {
                    (left(lot)..left(lot) + wide(lot)).contains(&x)
                })
            }
            _ => match world.now(false).and_then(|card| card.at) {
                Some(at) => at,
                None => world.hero.position,
            },
        };
        world.hero.teleport(at);
        trip.live(1.);
        if matches!(goal, Goal::Scope | Goal::Secret) {
            trip.press(crate::Action::Use);
            trip.live(22.);
        }
        for _ in 0..60 {
            let is_dark = goal == Goal::Shades;
            if !is_dark || !trip.scene().world_mut_for_tests().phantoms.is_empty() {
                break;
            }
            trip.live(1.);
        }
    }

    /// Она же глазами игрока, а по-русски — и у самой цели: `MUR_FRAMES=папка cargo test frames_of_the_day -- --ignored`.
    #[test]
    #[ignore = "пишет кадры на диск для глаз человека"]
    fn frames_of_the_day() {
        let folder = std::path::PathBuf::from(std::env::var("MUR_FRAMES").expect("MUR_FRAMES"));
        fs::create_dir_all(&folder).unwrap();
        let save = |app: &App, name: &str| {
            let (wide, tall) = app.frame.size;
            let mut dots = vec![0u32; (wide * tall) as usize];
            app.render(&mut dots);
            let bytes: Vec<u8> = dots.iter().flat_map(|dot| dot.to_le_bytes()).collect();
            fs::write(folder.join(format!("{name}-{wide}x{tall}.bgra")), bytes).unwrap();
        };
        for code in ["ru"].into_iter().chain(LANGUAGES) {
            for home in [Device::Keys, Device::Touch] {
                for (number, hour) in DAYS {
                    let goal = date(number).task().goal;
                    let name = format!("{code}-{home:?}-{goal:?}");
                    let mut trip = Trip::new(&format!("day-{name}"), home);
                    trip.app.profile.language = code.into();
                    let player = worlds::player(&trip.app.profile, home);
                    let mut world = GameWorld::of_day(date(number), player);
                    world.clock.time = hour;
                    trip.app.begin(world, None);
                    trip.live(if goal == Goal::Shades { 12. } else { 6. });
                    save(&trip.app, &name);
                    if code == "ru" {
                        arrive(&mut trip, goal);
                        save(&trip.app, &format!("{name}-there"));
                    }
                }
            }
        }
    }

    #[test]
    fn every_line_fits_beside_the_cat() {
        // За два месяца встречаются все задания и все края.
        for day in 0..60 {
            let card = Card::new(Date::of_clock((20_802 + day) * 86_400), &[]);
            let lines = card.lines(Lang::default());
            assert_eq!(lines.len(), 3);
            for (line, _) in &lines {
                assert!(text::width(line, 1) <= 228, "{line}");
            }
        }
        let card = Card::new(date(20270102), &[]);
        let city = [
            "Суббота: у всех край «ГОРОД КОТИКОВ»",
            "Задание дня:",
            "выполни поручение города",
        ];
        assert_eq!(words(&card), city);
    }

    #[test]
    fn a_card_remembers_today_and_yesterday() {
        let own = std::env::temp_dir().join(format!("mur-daily-card-{}", std::process::id()));
        fs::create_dir_all(&own).unwrap();
        let write = |number: i64, day: i64, is_done: bool| {
            let mut world = GameWorld::of_day(date(number), PLAYER);
            world.clock.day = day;
            let mut file = world.save();
            let game = file.get_mut("game").unwrap();
            game.set("daily_done", is_done);
            let path = worlds::target(&own, None, &world);
            fs::write(&path, encode(&file)).unwrap();
            path
        };
        write(20261227, 12, true);
        let today = write(20261228, 3, false);
        let files = worlds::list(&own, None);
        let card = Card::new(date(20261228), &files);
        let lines = [
            "Уже начат: продолжишь с дня 3",
            "Задание дня:",
            "выполни задание жителя Мурграда",
            "Вчера: день 12, задание выполнено",
        ];
        assert_eq!(words(&card), lines);
        assert_eq!(card.number.map(|number| &files[number]), Some(&today));

        // Наступило завтра: сегодняшний мир стал вчерашним, и за невыполненное не корят.
        let card = Card::new(date(20261229), &files);
        let lines = [
            "Сегодня у всех котиков мир 20261229",
            "Задание дня:",
            "посади три семечка",
            "Вчера: день 3",
        ];
        assert_eq!(
            (words(&card), card.number),
            (lines.map(String::from).to_vec(), None)
        );

        // Один и тот же мир могли скопировать, а выполненное задание видно сразу.
        let copy = write(20261228, 4, true);
        assert_eq!(copy.file_name().unwrap(), "s_Мир_дня_28_12_2026_2.mgw");
        fs::remove_file(today).unwrap();
        let card = Card::new(date(20261228), &worlds::list(&own, None));
        assert_eq!(
            words(&card)[..2],
            ["Уже начат: продолжишь с дня 4", "Задание дня выполнено:"]
        );
        fs::remove_dir_all(own).unwrap();
    }
}
