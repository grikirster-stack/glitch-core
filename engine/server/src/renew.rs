//! Сервер обновляется вслед за игрой: с другой версией она в мир не войдёт, а дома следить за этим некому. О новой он узнаёт
//! там же, где игра ([`mur_renew::channel`]), и меняется, только пока в мире никого.
//!
//! [`scout`] качает новую программу и даёт ей сыграть на копии мира. Справилась — [`Renewal`] ставит её на место прежней, а
//! [`heir`] отдаёт ей мир. Не поднялась с настоящим — на место возвращается прежняя.

mod heir;
mod scout;

pub use heir::{give_back, hand_over, Note};
pub use scout::Shell;

use crate::{vault::keep_before_renewal, Flags, Hall};
use mur_renew::Place;
use scout::{Answer, Envoy, Scout};
use std::{
    path::{Path, PathBuf},
    sync::{
        mpsc::{channel, Receiver},
        Arc,
    },
    thread::JoinHandle,
};

/// Раз в столько секунд спрашиваем сами, как и игра в главном меню. Не вышло — скорее, но каждый раз вдвое позже.
const AGAIN: f64 = 3600.;
const RETRY: f64 = 300.;
/// Постучалась игра с другой версией — спрашиваем сразу, но не чаще.
const CALLED: f64 = 60.;
/// Тем, кто играет, о новой версии говорим не чаще.
const TOLD: f64 = 600.;

/// Кто-то обновил игру и войти уже не может, а сервер ждёт, пока выйдут остальные. Игра знает эти слова на всех языках
/// (engine/client/i18n/world.tsv).
const NOTICE: &str =
    "Вышла новая версия игры! Выйдите все в меню и обновите её, а сервер обновится сам";

pub struct Renewal {
    place: Place,
    version: String,
    world: PathBuf,
    envoy: Arc<dyn Envoy>,
    job: Option<JoinHandle<Answer>>,
    /// Что рассказал посланец по дороге.
    journal: Receiver<String>,
    /// Когда спрашиваем снова, когда спросили и когда сказали тем, кто играет: часы сервера.
    due: f64,
    asked: f64,
    told: f64,
    /// Сколько раз подряд не вышло.
    fails: i32,
    /// Стучалась игра с другой версией.
    is_called: bool,
    /// Эта версия с копией мира справилась. Через час проверим её снова: могла выйти и следующая.
    ready: Option<(String, f64)>,
    /// А эта — нет: ждём следующую.
    bad: Option<String>,
    is_done: bool,
}

impl Renewal {
    /// Мир поднялся. В ответе — что сказать об этом в журнале. `None` — новую версию сервер себе не ставит.
    pub fn open(
        flags: &Flags,
        args: &[String],
        world: &Path,
        shell: Shell,
        place: Option<Place>,
    ) -> (Option<Self>, Vec<String>) {
        let mut lines = Vec::new();
        let mut bad = None;
        if let Some(place) = &place {
            match Note::read(place) {
                Some(Note::Fresh) => lines.push("ОБНОВЛЕНИЕ: сервер обновился".into()),
                Some(Note::Failed(version)) => {
                    lines.push(format!(
                        "ОБНОВЛЕНИЕ: версия {version} не поднялась, мир снова держит прежняя"
                    ));
                    place.discard();
                    bad = Some(version);
                }
                None => (),
            }
            Note::erase(place);
            place.tidy();
        }
        let version = &flags.version;
        // У домашней сборки номера нет, и менять её не на что.
        if version.is_empty() {
            return (None, lines);
        }
        let (place, words) = match place {
            _ if !flags.renews => (None, "новую ставьте сами: --update=off"),
            _ if shell.build().is_empty() => {
                (None, "для этой системы сервер в выпусках не лежит")
            }
            None => (
                None,
                "открыта прямо из архива. Извлеките её в свою папку — и будет обновляться сама",
            ),
            Some(place) if is_in_kit(place.program()) => (None, "новую ставит набор tools/server"),
            Some(place) if !place.is_writable() => (
                None,
                "новую ставьте сами: в папку с программой нельзя писать",
            ),
            place => (
                place,
                "новую поставлю сам, когда в мире никого (не надо — --update=off)",
            ),
        };
        lines.push(format!("СЕРВЕР: версия {version}, {words}"));
        let Some(place) = place else {
            return (None, lines);
        };
        let (journal, inbox) = channel();
        let scout = Scout {
            place: place.clone(),
            shell,
            version: version.clone(),
            channel: flags.channel.clone(),
            world: world.into(),
            args: args.into(),
            journal,
            is_playing: false.into(),
            is_over: false.into(),
        };
        let mut own = Self::new(place, version, world, Arc::new(scout), inbox);
        own.bad = bad;
        (Some(own), lines)
    }

    fn new(
        place: Place,
        version: &str,
        world: &Path,
        envoy: Arc<dyn Envoy>,
        journal: Receiver<String>,
    ) -> Self {
        Self {
            place,
            version: version.into(),
            world: world.into(),
            envoy,
            job: None,
            journal,
            due: 0.,
            asked: f64::NEG_INFINITY,
            told: f64::NEG_INFINITY,
            fails: 0,
            is_called: false,
            ready: None,
            bad: None,
            is_done: false,
        }
    }

    /// Новая программа уже на месте: пора отдать ей мир.
    pub fn is_done(&self) -> bool {
        self.is_done
    }

    /// Прошёл шаг, на часах сервера `clock`. `is_free` — в мире никого и всё записано. В ответе — строки журнала.
    pub fn step(&mut self, hall: &mut Hall, is_free: bool, clock: f64) -> Vec<String> {
        let (lines, tells) = self.think(is_free, hall.take_misfit(), clock);
        if tells {
            hall.announce(NOTICE);
        }
        let lines = lines.into_iter();
        lines.map(|line| format!("ОБНОВЛЕНИЕ: {line}")).collect()
    }

    /// То же без мира: строки журнала и надо ли сказать о новой версии тем, кто играет.
    fn think(&mut self, is_free: bool, is_called: bool, clock: f64) -> (Vec<String>, bool) {
        self.is_called |= is_called;
        let mut tells = false;
        let job = self.job.take_if(|job| job.is_finished());
        let mut lines: Vec<String> = self.journal.try_iter().collect();
        if let Some(job) = job {
            let broken = || Answer::Silent("поход за новой версией сорвался, повторю позже".into());
            let answer = job.join().unwrap_or_else(|_| broken());
            tells = matches!(answer, Answer::Out(_));
            lines.extend(self.hear(answer, clock));
        }
        if self.is_done || self.job.is_some() {
            return (lines, tells);
        }
        if self.ready.as_ref().is_some_and(|(_, until)| clock > *until) {
            (self.ready, self.due) = (None, clock);
        }
        if let Some((version, _)) = self.ready.take_if(|_| is_free) {
            lines.push(self.settle(version));
        } else if self.ready.is_none() {
            let is_soon = self.is_called && clock >= self.asked + CALLED;
            let is_due = if is_free {
                is_soon || clock >= self.due
            } else {
                // Кто играет, тому новая версия не мешает. А вот тому, кто с ней пришёл, без неё не войти.
                is_soon && clock >= self.told + TOLD
            };
            if is_due {
                (self.asked, self.is_called) = (clock, false);
                let (envoy, bad) = (self.envoy.clone(), self.bad.clone());
                self.job = Some(std::thread::spawn(move || {
                    envoy.go(is_free, bad.as_deref())
                }));
            }
        }
        (lines, tells)
    }

    /// Посланец вернулся.
    fn hear(&mut self, answer: Answer, clock: f64) -> Option<String> {
        let fails = match answer {
            Answer::Silent(_) => self.fails + 1,
            _ => 0,
        };
        let is_first = self.fails == 0;
        self.fails = fails;
        self.due = clock + AGAIN;
        match answer {
            Answer::Silent(why) => {
                self.due = clock + (RETRY * 2f64.powi(fails - 1)).min(AGAIN);
                is_first.then_some(why)
            }
            Answer::Newest => None,
            Answer::Out(version) => {
                // Последний выйдет — сразу и пойдём.
                (self.told, self.due) = (clock, clock);
                Some(format!(
                    "вышла версия {version}, поставлю её, когда все выйдут"
                ))
            }
            Answer::Ready(version) => {
                self.ready = Some((version, clock + AGAIN));
                None
            }
            Answer::Failed(version, why) => {
                self.place.discard();
                let line = format!(
                    "версия {version} не подошла: {why}. Остаюсь на {}",
                    self.version
                );
                self.bad = Some(version);
                Some(line)
            }
        }
    }

    /// Поставить новую программу на место этой. Мир сперва отложим: после новой версии прежняя его уже не откроет.
    fn settle(&mut self, version: String) -> String {
        let kept = keep_before_renewal(&self.world);
        let noted = kept.and_then(|()| Note::write(&self.place, &version));
        match noted.and_then(|()| self.place.swap()) {
            Ok(()) => {
                self.is_done = true;
                format!("{version} справилась с копией мира, отдаю ей настоящий")
            }
            Err(error) => {
                Note::erase(&self.place);
                self.place.discard();
                let line = format!(
                    "версия {version} на место не встала: {error}. Остаюсь на {}",
                    self.version
                );
                self.bad = Some(version);
                line
            }
        }
    }
}

impl Drop for Renewal {
    /// Проба без присмотра играла бы и дальше.
    fn drop(&mut self) {
        if let Some(job) = self.job.take() {
            if self.envoy.stop() {
                let _ = job.join();
            }
        }
    }
}

/// Набор для наших миров держит сборки в `releases/<версия>` и меняет их сам (tools/server/rust_worlds.py).
fn is_in_kit(program: &Path) -> bool {
    let shelf = program.ancestors().nth(2);
    shelf.is_some_and(|shelf| shelf.ends_with("releases"))
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::{
        collections::VecDeque,
        fs,
        sync::{mpsc::Sender, Mutex},
    };

    /// Посланец, который приносит заготовленные ответы и помнит, за чем его посылали.
    struct Known {
        answers: Mutex<VecDeque<Answer>>,
        errands: Mutex<Vec<(bool, Option<String>)>>,
    }

    impl Envoy for Known {
        fn go(&self, brings: bool, bad: Option<&str>) -> Answer {
            let errand = (brings, bad.map(String::from));
            self.errands.lock().unwrap().push(errand);
            self.answers.lock().unwrap().pop_front().unwrap()
        }
    }

    /// Сервер с программой и миром в своей папке.
    struct Home {
        folder: PathBuf,
        renewal: Renewal,
        envoy: Arc<Known>,
        _journal: Sender<String>,
    }

    impl Home {
        fn new(name: &str, answers: impl IntoIterator<Item = Answer>) -> Self {
            let folder = std::env::temp_dir().join(format!("mur-{name}-{}", std::process::id()));
            let _ = fs::remove_dir_all(&folder);
            fs::create_dir_all(&folder).unwrap();
            let (program, world) = (folder.join("mur-server.exe"), folder.join("Дом.mgw"));
            fs::write(&program, "прежняя").unwrap();
            fs::write(&world, "мир").unwrap();
            let envoy = Arc::new(Known {
                answers: Mutex::new(answers.into_iter().collect()),
                errands: Mutex::default(),
            });
            let (journal, inbox) = channel();
            let place = Place::at(program);
            Self {
                renewal: Renewal::new(place, "0.94.14", &world, envoy.clone(), inbox),
                folder,
                envoy,
                _journal: journal,
            }
        }

        /// Прошло время до `clock`, и посланец, если ушёл, вернулся.
        fn step(&mut self, is_free: bool, is_called: bool, clock: f64) -> (Vec<String>, bool) {
            let (mut lines, mut tells) = self.renewal.think(is_free, is_called, clock);
            while let Some(job) = &self.renewal.job {
                if job.is_finished() {
                    let (more, also) = self.renewal.think(is_free, false, clock);
                    lines.extend(more);
                    tells |= also;
                }
            }
            (lines, tells)
        }

        /// За чем посылали с прошлого раза.
        fn errands(&self) -> Vec<(bool, Option<String>)> {
            std::mem::take(&mut self.envoy.errands.lock().unwrap())
        }

        fn read(&self, name: &str) -> Option<String> {
            fs::read_to_string(self.folder.join(name)).ok()
        }
    }

    impl Drop for Home {
        fn drop(&mut self) {
            let _ = fs::remove_dir_all(&self.folder);
        }
    }

    const NEXT: &str = "0.94.15";

    fn bring(brings: bool) -> (bool, Option<String>) {
        (brings, None)
    }

    #[test]
    fn a_new_version_takes_the_world_while_nobody_plays() {
        let answers = [Answer::Newest, Answer::Ready(NEXT.into())];
        let mut home = Home::new("renewal", answers);
        assert_eq!(home.step(true, false, 0.), (vec![], false));
        assert_eq!(home.errands(), [bring(true)]);
        // До следующего часа сервер ни о чём не спрашивает.
        home.step(true, false, AGAIN - 1.);
        assert_eq!(home.errands(), []);
        fs::write(home.renewal.place.fresh(), "новая").unwrap();
        let (lines, _) = home.step(true, false, AGAIN);
        assert_eq!(home.errands(), [bring(true)]);
        assert_eq!(
            lines,
            ["0.94.15 справилась с копией мира, отдаю ей настоящий"]
        );
        assert!(home.renewal.is_done());
        assert_eq!(home.read("mur-server.exe").as_deref(), Some("новая"));
        let old = if cfg!(windows) {
            "mur-server.old.exe"
        } else {
            "mur-server.exe.old"
        };
        assert_eq!(home.read(old).as_deref(), Some("прежняя"));
        assert_eq!(Note::read(&home.renewal.place), Some(Note::Fresh));
        let copy = home.read("Дом.history/Дом-до-обновления.mgw");
        assert_eq!(copy.as_deref(), Some("мир"));
        // Больше ему делать нечего.
        home.step(true, true, 9. * AGAIN);
        assert_eq!(home.errands(), []);
    }

    #[test]
    fn who_plays_is_not_disturbed_until_a_newer_game_knocks() {
        let out = || Answer::Out(NEXT.into());
        let answers = [Answer::Newest, out(), out(), Answer::Ready(NEXT.into())];
        let mut home = Home::new("busy", answers);
        home.step(true, false, 0.);
        // Играют третий час, и сервер молчит.
        home.step(false, false, 3. * AGAIN);
        assert_eq!(home.errands(), [bring(true)]);
        // Постучался котик, который обновил игру.
        let now = 3. * AGAIN;
        let told = "вышла версия 0.94.15, поставлю её, когда все выйдут".to_string();
        assert_eq!(home.step(false, true, now), (vec![told], true));
        assert_eq!(home.errands(), [bring(false)]);
        // Он стучится и стучится, но одно и то же подряд не говорим.
        for wait in [1., 30., 300., 599.] {
            assert_eq!(home.step(false, true, now + wait), (vec![], false));
        }
        assert_eq!(home.errands(), []);
        assert!(home.step(false, false, now + TOLD).1);
        assert_eq!(home.errands(), [bring(false)]);
        // Последний вышел — ставим сразу, часа не ждём.
        fs::write(home.renewal.place.fresh(), "новая").unwrap();
        home.step(true, false, now + TOLD + 1.);
        assert_eq!(home.errands(), [bring(true)]);
        assert!(home.renewal.is_done());
    }

    #[test]
    fn a_program_that_was_checked_waits_for_the_last_cat_but_not_forever() {
        let ready = || Answer::Ready(NEXT.into());
        let mut home = Home::new("waits", [ready(), ready()]);
        fs::write(home.renewal.place.fresh(), "новая").unwrap();
        // Пока она играла на копии, в мир вошли.
        home.renewal.think(true, false, 0.);
        while !home.renewal.job.as_ref().unwrap().is_finished() {}
        assert_eq!(home.step(false, false, 5.), (vec![], false));
        assert!(!home.renewal.is_done());
        // Играли долго: за это время могла выйти ещё одна.
        home.step(false, false, 2. * AGAIN);
        assert_eq!(home.errands(), [bring(true)]);
        home.step(true, false, 2. * AGAIN + 1.);
        assert_eq!(home.errands(), [bring(true)]);
        assert!(home.renewal.is_done());
    }

    #[test]
    fn a_version_that_failed_is_not_tried_again() {
        let failed = Answer::Failed(NEXT.into(), "не поднялся. Файл повреждён".into());
        let ready = Answer::Ready("0.94.16".into());
        let mut home = Home::new("failed", [failed, Answer::Newest, ready]);
        fs::write(home.renewal.place.fresh(), "новая").unwrap();
        let (lines, _) = home.step(true, false, 0.);
        let why = "версия 0.94.15 не подошла: не поднялся. Файл повреждён. Остаюсь на 0.94.14";
        assert_eq!(lines, [why]);
        assert!(!home.renewal.place.fresh().exists());
        home.step(true, false, AGAIN);
        let errands = [bring(true), (true, Some(NEXT.into()))];
        assert_eq!(home.errands(), errands);
        // Программы на месте нет: унёс антивирус.
        let (lines, _) = home.step(true, false, 2. * AGAIN);
        assert!(lines[0].starts_with("версия 0.94.16 на место не встала: "));
        assert!(!home.renewal.is_done());
        assert_eq!(home.read("mur-server.exe").as_deref(), Some("прежняя"));
        assert_eq!(Note::read(&home.renewal.place), None);
    }

    #[test]
    fn silence_is_told_once_and_asked_about_less_and_less_often() {
        let silent = || Answer::Silent("GitHub не отвечает, спрошу позже".into());
        let answers = (0..6).map(|_| silent()).chain([Answer::Newest, silent()]);
        let mut home = Home::new("silent", answers);
        let mut clock = 0.;
        assert_eq!(home.step(true, false, clock).0.len(), 1);
        for wait in [1., 2., 4., 8., 12.] {
            home.step(true, false, clock + wait * RETRY - 1.);
            assert_eq!(home.errands().len(), 1, "ждём {wait}");
            clock += wait * RETRY;
            assert_eq!(home.step(true, false, clock), (vec![], false));
        }
        // Ответил, а потом замолчал снова: об этом скажем ещё раз.
        clock += AGAIN;
        home.step(true, false, clock);
        assert_eq!(home.step(true, false, clock + AGAIN).0.len(), 1);
        assert_eq!(home.errands().len(), 3);
    }

    #[test]
    fn a_knock_is_heard_at_once_but_not_every_second() {
        let answers = (0..3).map(|_| Answer::Newest);
        let mut home = Home::new("knock", answers);
        home.step(true, false, 0.);
        home.step(true, true, 5.);
        assert_eq!(home.errands().len(), 1);
        // Стук не забыт: минута прошла, и сервер спросил.
        home.step(true, false, CALLED);
        assert_eq!(home.errands().len(), 1);
        home.step(true, false, 2. * CALLED);
        home.step(true, true, 3. * CALLED);
        assert_eq!(home.errands().len(), 1);
    }

    #[test]
    fn the_game_knows_the_words_of_the_server() {
        let table = include_str!("../../client/i18n/world.tsv");
        for words in [NOTICE, crate::RAISED, crate::STUMBLED] {
            let mut rows = table.lines().map(|row| row.split('\t'));
            assert!(rows.any(|mut row| row.next() == Some(words)), "{words}");
        }
        let words = format!("msgid \"{}\"", crate::LEAVES);
        assert!(include_str!("../../../i18n/en.po").contains(&words));
    }

    #[test]
    fn a_server_says_who_changes_its_version() {
        let folder = std::env::temp_dir().join(format!("mur-says-{}", std::process::id()));
        let shelf = folder.join("releases/v0.94.14");
        fs::create_dir_all(&shelf).unwrap();
        let world = folder.join("Дом.mgw");
        let say = |line: &str, program: Option<&Path>| {
            let args: Vec<String> = line.split_whitespace().map(String::from).collect();
            let mut flags = Flags::read(args.iter().cloned(), &folder).unwrap();
            // У сборки из выпуска номер уже есть, а `--version` она не поймёт.
            flags.version = "0.94.14".into();
            let place = program.map(|program| Place::at(program.into()));
            let (renewal, lines) = Renewal::open(&flags, &args, &world, Shell::Own, place);
            (renewal.is_some(), lines.concat())
        };
        let program = folder.join("mur-server.exe");
        let (is_own, line) = say("", Some(&program));
        assert_eq!(is_own, !Shell::Own.build().is_empty());
        assert!(line.starts_with("СЕРВЕР: версия 0.94.14, "), "{line}");
        if is_own {
            for (line, program, words) in [
                (
                    "--update=off",
                    Some(&*program),
                    "ставьте сами: --update=off",
                ),
                ("", None, "прямо из архива"),
                ("", Some(&*shelf.join("mur-server")), "набор tools/server"),
                ("", Some(&*folder.join("нет/mur-server")), "нельзя писать"),
            ] {
                let (is_own, said) = say(line, program);
                assert!(!is_own && said.contains(words), "{said}");
            }
        }
        fs::remove_dir_all(folder).unwrap();
    }
}
