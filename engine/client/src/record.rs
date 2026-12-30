//! «Запись прогона» на диске (scripts/core/playtest_files.gd). Взрослый включает её на листе «Взрослым», и дальше у
//! каждого входа в мир свой файл. Что в нём написано, решает ядро ([`Record`]), а здесь — когда писать и куда. Запись
//! остаётся на устройстве: игра никуда её не отправляет.
use crate::{problem, scene::Scene, screen::Device, worlds, App};
use mur_glitch_core::{
    daily::Date,
    world::{Chart, GameWorld, Record},
};
use std::{
    fs::{self, File},
    io::{self, Seek, SeekFrom, Write},
    path::{Path, PathBuf},
};

/// Папка записей рядом с мирами.
const FOLDER: &str = "playtest";
/// Через столько шагов новые строки ложатся на диск. Новостей нет — реже обновляем одну сводку.
const SOON: u32 = 60;
const LATER: u32 = 60 * SOON;
/// Под этой строкой начинается таблица событий.
const RULE: &str = "|---|---|\n";
/// Столько знаков записи уходит в письмо: длиннее телефон не передаст.
const LETTER: usize = 60_000;
/// Как читать карты пути: они лежат рядом с записью, а под сводкой — ссылки на них.
const PATH: &str = "\n## Путь\n\n\
    От синего в начале к красному в конце. Зелёный квадрат — откуда вышел, жёлтый — где строил, \
    красный крестик — где погиб. В тёмных местах ещё не был.\n";

/// Прогон, который сейчас пишется.
pub(crate) struct Diary {
    record: Record,
    folder: PathBuf,
    name: String,
    /// Появляется вместе с первыми строками: миру, где не пробыли и секунды, файл не нужен.
    file: Option<File>,
    /// Чего на диске ещё нет: сперва шапка, потом строки событий.
    rows: String,
    /// Где в файле кончаются строки. Дальше — сводка, её каждый раз пишем заново.
    end: u64,
    /// Сколько шагов диск не трогали.
    stale: u32,
    /// Когда игру свернули, секунды Unix.
    left: Option<i64>,
    /// Сколько секунд игру не трогали на прошлом шаге.
    still: f64,
    /// Рисовать ли карты пути. С телефона уходит один текст, там они ни к чему.
    has_maps: bool,
    /// Как быстро рисовались кадры. Считают их с запуска игры.
    speed: String,
    /// Ссылки на карты, которые уже нарисованы.
    path: String,
}

impl Diary {
    fn new(record: Record, folder: PathBuf, stamp: &str, head: String, has_maps: bool) -> Self {
        Self {
            record,
            folder,
            name: stamp.replace(' ', "_").replace(':', "-"),
            file: None,
            rows: head,
            end: 0,
            stale: 0,
            left: None,
            still: 0.,
            has_maps,
            speed: String::new(),
            path: String::new(),
        }
    }

    /// Прошёл шаг, а игру не трогали уже `still` секунд. На паузе мир стоит, и время прогона тоже.
    fn step(&mut self, scene: &mut Scene, still: f64) {
        // Мир с друзьями идёт и за свёрнутым окном: что игрок вернулся, там говорит только нажатие.
        let is_touched = still <= 0. || still < self.still;
        self.still = still;
        if is_touched || !scene.is_shared() {
            self.come_back();
        }
        if !scene.is_still() {
            scene.keep_record(&mut self.record, still);
            self.take_lines();
        } else if self.rows.is_empty() {
            return;
        }
        self.stale += 1;
        let due = if self.rows.is_empty() { LATER } else { SOON };
        if self.stale >= due {
            self.store(scene.world(), false);
        }
    }

    fn take_lines(&mut self) {
        for line in self.record.take_lines() {
            self.rows += &line;
            self.rows.push('\n');
        }
    }

    /// Игру свернули. Второй раз подряд — всё ещё то же отсутствие.
    fn leave(&mut self) {
        if self.left.is_none() {
            self.left = Some(worlds::unix_now());
            self.still = 0.;
            self.record.leave();
            self.take_lines();
        }
    }

    fn come_back(&mut self) {
        if let Some(left) = self.left.take() {
            // Часы могли перевести назад.
            let gone = (worlds::unix_now() - left).max(0);
            self.record.come_back(gone as f64);
            self.take_lines();
        }
    }

    /// Прогон кончился, и вот почему.
    fn finish(mut self, words: &str, world: &GameWorld) {
        self.come_back();
        self.record.finish(words);
        self.take_lines();
        if self.file.is_some() {
            self.store(world, true);
        }
    }

    /// Не вышло — строки подождут следующего раза, а игре диск не помеха.
    fn store(&mut self, world: &GameWorld, draws: bool) {
        self.stale = 0;
        let _ = self.write(world, draws && self.has_maps);
    }

    /// Дописать новые строки, а под ними — сводку, скорость и ссылки на карты.
    fn write(&mut self, world: &GameWorld, draws: bool) -> io::Result<()> {
        let file = match &mut self.file {
            Some(file) => file,
            None => self.file.insert(create(&self.folder, &mut self.name)?),
        };
        if draws {
            self.path = draw(&self.record.charts(world), &self.folder, &self.name);
        }
        let summary = self.record.summary(world);
        file.seek(SeekFrom::Start(self.end))?;
        let tail = [self.speed.as_str(), &self.path].concat();
        file.write_all(format!("{}\n{summary}\n{tail}", self.rows).as_bytes())?;
        // Прежняя сводка могла быть длиннее.
        let end = file.stream_position()?;
        file.set_len(end)?;
        self.end += self.rows.len() as u64;
        self.rows.clear();
        Ok(())
    }
}

/// Файл нового прогона. Два начались в одну секунду — у второго в имени ещё и номер.
fn create(folder: &Path, name: &mut String) -> io::Result<File> {
    fs::create_dir_all(folder)?;
    let stamp = name.clone();
    let mut number = 1;
    loop {
        let file = folder.join(format!("{name}.md"));
        match File::options().write(true).create_new(true).open(file) {
            Err(error) if error.kind() == io::ErrorKind::AlreadyExists => {
                number += 1;
                *name = format!("{stamp}_{number}");
            }
            other => return other,
        }
    }
}

/// Положить карты рядом с записью `name` и вернуть её раздел о них. Не записалась — нет и ссылки.
fn draw(charts: &[Chart], folder: &Path, name: &str) -> String {
    let mut words = String::new();
    for (Chart { place, file }, number) in charts.iter().zip(1..) {
        let map = match number {
            1 => format!("{name}_map.png"),
            _ => format!("{name}_map_{number}.png"),
        };
        if fs::write(folder.join(&map), file).is_ok() {
            words += &format!("\n**{place}**\n\n![{place}]({map})\n");
        }
    }
    if !words.is_empty() {
        words.insert_str(0, PATH);
    }
    words
}

/// Имя последней записи: оно начинается со времени, и последняя по алфавиту — самая новая.
fn latest(folder: &Path) -> Option<String> {
    let files = fs::read_dir(folder).ok()?.flatten();
    let names = files.filter_map(|file| file.file_name().into_string().ok());
    let is_record = |name: &String| {
        name.starts_with(|first: char| first.is_ascii_digit()) && name.ends_with(".md")
    };
    names.filter(is_record).max()
}

/// Запись целиком, а слишком длинная — без начала таблицы: сводка в конце, и застревают чаще ближе к нему.
fn letter(words: String) -> String {
    let more = words.chars().count().saturating_sub(LETTER);
    let Some((head, rows)) = words.split_once(RULE).filter(|_| more > 0) else {
        return words;
    };
    let cut = rows
        .char_indices()
        .nth(more)
        .map_or(rows.len(), |(at, _)| at);
    let rest = rows[cut..].split_once('\n').map_or("", |(_, rest)| rest);
    format!("{head}{RULE}| … | начало не поместилось |\n{rest}")
}

/// «2026-12-29 15:42:10», если на часах игрока столько секунд Unix.
fn stamp(now: i64) -> String {
    let (date, time) = (Date::of_clock(now).number(), now.rem_euclid(86_400));
    let (year, month, day) = (date / 10_000, date / 100 % 100, date % 100);
    let (hour, minute, second) = (time / 3600, time / 60 % 60, time % 60);
    format!("{year}-{month:02}-{day:02} {hour:02}:{minute:02}:{second:02}")
}

/// Что показывает лист «Запись прогона».
#[derive(Default)]
pub(crate) struct Records {
    pub is_on: bool,
    /// Имя последней записи.
    pub last: Option<String>,
    /// На телефоне в папку игры заглядывает только она сама: запись оттуда отправляют.
    pub is_phone: bool,
}

impl App {
    fn records_folder(&self) -> PathBuf {
        self.data_folder().join(FOLDER)
    }

    pub(crate) fn records(&self) -> Records {
        Records {
            is_on: self.profile.playtest,
            last: latest(&self.records_folder()),
            is_phone: self.home == Device::Touch,
        }
    }

    /// Показать взрослому записи: на компьютере — открыть их папку, с телефона — отправить последнюю.
    /// `false` — она не прочиталась. Открылась ли папка, скажет ответ системы.
    pub(crate) fn show_records(&mut self) -> bool {
        let folder = self.records_folder();
        if self.home != Device::Touch {
            self.folder = Some(folder.to_string_lossy().into_owned());
            return true;
        }
        let words = latest(&folder).and_then(|last| fs::read_to_string(folder.join(last)).ok());
        self.letter = words.map(letter);
        self.letter.is_some()
    }

    /// Мир сделал шаг. С первого и начинается запись, если взрослый её включил.
    pub(crate) fn keep_diary(&mut self, scene: &mut Scene) {
        if !self.profile.playtest || !scene.has_local_hero() {
            return;
        }
        if self.diary.is_none() {
            self.diary = Some(self.begin_diary(scene));
        }
        if let Some(diary) = &mut self.diary {
            diary.step(scene, f64::from(self.quiet) / 1000.);
        }
    }

    /// Шапка говорит, что за сборка и мир и чем играют. Ника и адресов в записи нет.
    fn begin_diary(&self, scene: &mut Scene) -> Diary {
        let world = scene.world();
        let [place, mode] = Record::head(world);
        let net = match (scene.is_visiting(), scene.is_shared()) {
            (true, _) if world.is_served() => "; сеть: сервер",
            (true, _) => "; сеть: игра друга",
            (false, true) => "; сеть: открыт друзьям",
            (false, false) => "",
        };
        let tale = Record::tale(world).map(|tale| format!("- история: {tale}\n"));
        let hands = self.hands();
        let (stamp, (wide, tall)) = (stamp(worlds::unix_now() + self.zone), self.frame.size);
        let head = [
            format!("# Прогон {stamp}\n\n"),
            format!("- игра: {}; {place}\n", problem::version()),
            format!("- режим: {mode}{net}\n"),
            format!("- на чём играют: {}\n", problem::machine()),
            format!("- экран: кадр {wide}×{tall}; играет {hands}\n"),
            tale.unwrap_or_default(),
            "- ниже — что происходило по минутам, в конце — сводка\n\n".into(),
            format!("| время | событие |\n{RULE}"),
        ];
        let record = Record::new(scene.map_to_save());
        let has_maps = self.home != Device::Touch;
        Diary::new(
            record,
            self.records_folder(),
            &stamp,
            head.concat(),
            has_maps,
        )
    }

    /// Окно ушло из-под рук или игру закрывают. `is_hidden` — игрок её больше не видит. Дальше систему могут
    /// и выключить, так что пишем сразу.
    pub(crate) fn rest_diary(&mut self, is_hidden: bool) {
        let speed = self.speed();
        if let (Some(diary), Some(scene)) = (&mut self.diary, &self.scene) {
            diary.speed = speed;
            if is_hidden {
                diary.leave();
            }
            diary.store(scene.world(), is_hidden);
        }
    }

    /// Мир закрывается: последняя строка и сводка.
    pub(crate) fn close_diary(&mut self, words: &str) {
        let speed = self.speed();
        if let (Some(mut diary), Some(scene)) = (self.diary.take(), &self.scene) {
            diary.speed = speed;
            diary.finish(words, scene.world());
        }
    }

    /// Раздел записи о том, как быстро рисовались кадры.
    fn speed(&self) -> String {
        match &self.meter.borrow().summary()[..] {
            [] => String::new(),
            [head, rows @ ..] => format!("\n{head}\n\n- {}\n", rows.join("\n- ")),
        }
    }
}

#[cfg(test)]
mod tests;
