//! Поднять мир, играть его шестьдесят раз в секунду и вовремя записывать (docs/server.md). Поднимает его и своя программа,
//! `mur-server`, и сама игра: `mur-glitch --server`.

use crate::{
    check::Question,
    crash, farms,
    links::{Links, Own},
    locks, moderation, refusal,
    renew::{give_back, Note, Shell},
    signals, trial, window, worlds, Bans, Desk, Diary, Doorman, Flags, Hall, Heads, Journal,
    Moderation, News, Office, Papers, Pulse, Renewal, Sight, Vault, HELP, LEAVES, STOP, WARDEN,
};
use mur_glitch_core::{
    terrain::Biome,
    world::{GameWorld, KeeperSolo, Purse, WorldFile, WorldId},
};
use mur_glitch_net::{own_address, spell, Host, Udp};
use mur_renew::Place;
use std::{
    hash::{BuildHasher, RandomState},
    io::{self, Write},
    mem::take,
    net::Ipv4Addr,
    panic::{catch_unwind, resume_unwind, AssertUnwindSafe},
    path::{Path, PathBuf},
    process::ExitCode,
    time::{Duration, Instant, SystemTime, UNIX_EPOCH},
};

const STEP: Duration = Duration::from_nanos(1_000_000_000 / 60);
/// Пока никого нет, сеть слушаем реже.
const NAP: Duration = Duration::from_millis(50);
/// Отстали на столько — догонять уже незачем.
const LATE: Duration = Duration::from_millis(250);
/// Столько игроки читают, что сервер выключают.
const NOTICE: Duration = Duration::from_secs(3);
const STACK: usize = 16 << 20;
/// Сколько раз за десять минут сервер, который сломался, поднимается сам, и сколько он перед этим ждёт.
const FALLS: usize = 3;
const SPAN: Duration = Duration::from_secs(10 * 60);
const PAUSE: Duration = Duration::from_secs(1);

/// Строка журнала, пока никто ещё не играет или уже никто: дальше его ведёт [`Journal`]. `println` уронил бы сервер, которому
/// некуда писать.
macro_rules! say {
    ($($words:tt)*) => {{
        let _ = writeln!(io::stdout(), $($words)*);
    }};
}

fn unix(time: SystemTime) -> i64 {
    let since = time.duration_since(UNIX_EPOCH);
    since.map_or(0, |since| since.as_secs() as i64)
}

/// Где лежат миры, если папку не назвали.
fn home() -> PathBuf {
    let from = |name: &str| std::env::var_os(name).filter(|path| !path.is_empty());
    let root = from("XDG_DATA_HOME").or(from("APPDATA")).map(PathBuf::from);
    let share = || from("HOME").map(|home| PathBuf::from(home).join(".local/share"));
    root.or_else(share).unwrap_or_default().join("mur-server")
}

/// Мир, с которого сервер начинает.
struct Raised {
    world: GameWorld,
    /// С какого часа он ждёт гостей.
    since: i64,
    /// Сроки хозяев сдвинулись, или чей-то вышел. Мир пишем сразу: после второй остановки подряд первой уже не узнать.
    is_changed: bool,
    /// Сколько секунд сервер стоял.
    stood: i64,
}

/// Мир сервера: свой, а если его ещё нет — из `--load` или новый. `file` — файл мира из `--world`: новый мир строится по
/// нему, а живому он заменяет прежнюю копию.
fn raise(
    flags: &Flags,
    file: Option<&WorldFile>,
    vault: &Vault,
    now: i64,
) -> Result<Raised, String> {
    let show = |path: &Path, why: String| format!("{}: {why}", path.display());
    let own = if flags.is_new {
        None
    } else {
        Vault::read(vault.path()).map_err(|why| show(vault.path(), why))?
    };
    let saved = match (own, &flags.load) {
        (Some(own), _) => Some((own, vault.path())),
        (None, Some(path)) => match Vault::read(path) {
            Ok(Some(world)) => Some((world, &**path)),
            Ok(None) => return Err(show(path, "такого файла нет".into())),
            Err(why) => return Err(show(path, why)),
        },
        (None, None) => None,
    };
    let is_new = saved.is_none();
    let is_moved = saved
        .as_ref()
        .is_some_and(|(_, path)| *path != vault.path());
    let (mut world, since, alive) = match saved {
        Some(((mut save, since), path)) => {
            say!("СЕРВЕР: продолжаю мир из {}", path.display());
            let info = save.summary();
            if info.creative || info.offline_friend_map || !info.daily_key.is_empty() {
                return Err(show(
                    path,
                    "сервер пока открывает только обычный мир".into(),
                ));
            }
            // Слова журнала — как у сервера на Godot: по ним в docs/constellation.md узнают, что правка дошла.
            match file.map(|file| file.refresh(&mut save)) {
                Some(Ok(true)) => {
                    say!("МИР: файл мира новее копии в сохранении — мир идёт по файлу")
                }
                Some(Err(why)) => say!(
                    "МИР: файл мира этому сохранению не подходит ({why}) — мир идёт по копии из сохранения"
                ),
                Some(Ok(false)) | None => (),
            }
            let world = GameWorld::open(save, WARDEN);
            let world = world.map_err(|error| show(path, refusal(error).into()))?;
            if world.is_story() {
                return Err(show(
                    path,
                    "на выделенном сервере главы кампании пока недоступны".into(),
                ));
            } else if world.is_beyond() && !flags.is_universe {
                let place = match world.is_star() {
                    true => "на звезде",
                    false => "в новом мире",
                };
                let why = format!(
                    "игра записана {place}, а сервер с одним краем оттуда не возит: уберите --universe=off, --links \
                     и --link-id"
                );
                return Err(show(path, why));
            }
            (world, since, vault.alive_at(path))
        }
        None => {
            // Сид, который назвал владелец, главнее того, что подобрал автор файла.
            let seed = flags.seed.or(file.and_then(|file| file.seed));
            let seed = seed.unwrap_or_else(|| (lot() >> 33) as i64);
            say!("СЕРВЕР: новый мир, сид {seed}");
            let world = match file {
                Some(file) => file.found(seed, WARDEN),
                None => GameWorld::new(seed, flags.biome.unwrap_or(Biome::Meadow), WARDEN),
            };
            (world, now, now)
        }
    };
    if let Some(charter) = world.charter() {
        say!("СЕРВЕР: мир держит сосед {}", charter.name);
    }
    world.unix = now;
    if is_moved {
        world.await_settler(since);
    }
    if world.awaits_settler() {
        say!("СЕРВЕР: рюкзак и двор из файла ждут хозяина мира — первого, кто войдёт и кого мир ещё не знает");
    }
    world.title.clone_from(&flags.title);
    // Кошелька у сторожа нет, а номер игры нужен всем: по нему рыбок не платят дважды.
    world.take_purse(Purse::default(), (lot() >> 1) as i64);
    if let Some(rule) = flags.fair.filter(|_| is_new) {
        world.set_fair_rule(rule);
    }
    world.set_rental_rules(flags.rentals, flags.rent_minutes);
    world.open_to_guests(flags.chat);
    let stood = if alive > 0 { now - alive } else { 0 };
    say!(
        "СЕРВЕР: заброшенная ферма — {}",
        farms::term(flags.farm_lapse)
    );
    let is_changed = settle_owners(&mut world, flags.farm_lapse, stood);
    Ok(Raised {
        world,
        since,
        is_changed,
        stood,
    })
}

/// Сроки хозяев после запуска. Пока сервер стоял, войти не мог никто, и эти секунды в срок не идут. `true` — мир от
/// этого изменился.
fn settle_owners(world: &mut GameWorld, days: i64, stood: i64) -> bool {
    world.set_farm_lapse(days);
    let is_shifted = world.excuse_absence(stood);
    if is_shifted {
        let stood = farms::stood(stood);
        say!("СЕРВЕР: сервер стоял {stood} — это время в срок хозяев не идёт");
    }
    world.sweep_farms();
    let freed = world.take_freed();
    for (who, count) in &freed {
        say!("СЕРВЕР: {}", farms::freed(who, *count, days));
    }
    is_shifted || !freed.is_empty()
}

fn lot() -> u64 {
    RandomState::new().hash_one(())
}

/// Чем кончилась работа сервера.
pub enum End {
    Over(ExitCode),
    /// На месте этой программы уже новая: пора отдать ей мир ([`hand_over`](crate::renew::hand_over)).
    Renewed(Place),
}

/// Работать сервером с такими флагами, пока не остановят. `shell` — чья это программа.
///
/// Генератор края вложен глубоко, а у программы в Windows стопки всего мегабайт. Поэтому работаем в своём потоке, где её
/// вдоволь.
pub fn serve(args: Vec<String>, shell: Shell) -> End {
    let own = args.clone();
    let work = std::thread::Builder::new()
        .name("server".into())
        .stack_size(STACK)
        .spawn(move || obey(own, shell));
    match work {
        // Поток не вернулся — о том, что случилось, он уже сказал.
        Ok(work) => work.join().unwrap_or(End::Over(ExitCode::from(101))),
        Err(_) => obey(args, shell),
    }
}

fn obey(args: Vec<String>, shell: Shell) -> End {
    if args.iter().any(|arg| arg == "--help" || arg == "-h") {
        say!("{HELP}");
        return End::Over(ExitCode::SUCCESS);
    }
    if let Some(place) = args.iter().find_map(|arg| arg.strip_prefix("--visit=")) {
        return End::Over(visit(place));
    }
    if let Some(code) = check(&args) {
        return End::Over(code);
    }
    crash::watch();
    let place = Place::find();
    let mut is_fresh = place.as_ref().and_then(Note::read) == Some(Note::Fresh);
    let work = |args, is_fresh: &mut bool| run(args, shell, place.clone(), is_fresh);
    let heir = match watch_over(args, &mut is_fresh, PAUSE, work) {
        Ok(is_renewed) => place.filter(|_| is_renewed),
        Err(why) => {
            eprintln!("СЕРВЕР: не поднялся. {why}");
            let back = place.filter(|place| is_fresh && give_back(place));
            if back.is_none() {
                window::wait_for_reader();
                return End::Over(ExitCode::from(2));
            }
            eprintln!("ОБНОВЛЕНИЕ: возвращаю прежнюю версию");
            back
        }
    };
    heir.map_or(End::Over(ExitCode::SUCCESS), End::Renewed)
}

/// Файл мира смотрит его автор: сам мир при этом не поднимаем.
fn check(args: &[String]) -> Option<ExitCode> {
    let answer = match Question::read(args).transpose()? {
        Ok(question) => question.answer((lot() >> 33) as i64),
        Err(why) => {
            eprintln!("МИР: {why}");
            return Some(ExitCode::from(2));
        }
    };
    answer.lines.iter().for_each(|line| say!("{line}"));
    Some(if answer.is_fine {
        ExitCode::SUCCESS
    } else {
        ExitCode::from(2)
    })
}

/// Проба: пускает ли мир гостей и сходится ли у них с сервером.
fn visit(place: &str) -> ExitCode {
    match trial::visit(place) {
        Ok(stay) => {
            let world = stay.world / 1024;
            say!("ПРОБА: гостя пустили, мир пришёл ({world} КБ), двенадцать секунд сыграны");
            if stay.repairs > 0 {
                let times = stay.repairs;
                say!("ПРОБА: мир гостя расходился с сервером, раз: {times}. Это ошибка в игре");
            }
            ExitCode::SUCCESS
        }
        Err(why) => {
            eprintln!("ПРОБА: {place} — {why}");
            ExitCode::FAILURE
        }
    }
}

/// Держать мир, а сломался сервер целиком — поднять его снова, с последней записи. Не помогло несколько раз подряд — выходим: дальше
/// нужен человек. Версию, которая упала, не успев подняться, меняем на прежнюю.
fn watch_over(
    mut args: Vec<String>,
    is_fresh: &mut bool,
    pause: Duration,
    mut run: impl FnMut(Vec<String>, &mut bool) -> Result<bool, String>,
) -> Result<bool, String> {
    let mut falls: Vec<Instant> = Vec::new();
    loop {
        let work = AssertUnwindSafe(|| run(args.clone(), is_fresh));
        let error = match catch_unwind(work) {
            Ok(done) => return done,
            Err(error) => error,
        };
        let note = crash::note(unix(SystemTime::now()));
        if let Some(path) = note {
            eprintln!("ОШИБКА: что случилось — {}", path.display());
        }
        if *is_fresh {
            return Err("эта версия сломалась, не успев подняться".into());
        }
        falls.retain(|fall| fall.elapsed() < SPAN);
        falls.push(Instant::now());
        if falls.len() > FALLS {
            resume_unwind(error);
        }
        // Мир уже есть, и второй раз начинать его заново нельзя.
        args.retain(|arg| arg != "--new-world");
        eprintln!("ОШИБКА: сервер сломался. Поднимаю мир снова, с последней записи");
        std::thread::sleep(pause);
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Держать мир, который ломается `times` раз подряд. В ответе — чем кончилось и с какими флагами его поднимали.
    fn keep(times: usize, is_fresh: bool) -> (Result<bool, String>, Vec<Vec<String>>) {
        let mut runs = Vec::new();
        let args = ["--name=Мурра", "--new-world"].map(String::from).to_vec();
        let work = |args, _: &mut bool| {
            runs.push(args);
            assert!(runs.len() > times, "проверка: сервер сломался нарочно");
            Ok(true)
        };
        let mut is_fresh = is_fresh;
        let end = watch_over(args, &mut is_fresh, Duration::ZERO, work);
        (end, runs)
    }

    #[test]
    fn a_broken_server_stands_up_again_and_never_starts_the_world_anew() {
        let (end, runs) = keep(FALLS, false);
        assert_eq!((end, runs.len()), (Ok(true), FALLS + 1));
        assert_eq!(runs[0].len(), 2);
        assert!(runs[1..].iter().all(|args| args == &["--name=Мурра"]));
        assert!(catch_unwind(|| keep(FALLS + 1, false)).is_err());
    }

    #[test]
    fn a_new_version_that_breaks_at_once_gives_the_place_back() {
        let (end, runs) = keep(1, true);
        assert!(end.is_err() && runs.len() == 1);
    }
}

/// Держать мир, пока не остановят. `true` — на место этой программы встала новая, и мир пора отдать ей. `is_fresh` — эта сама
/// только что встала на место прежней и ещё не поднималась.
fn run(
    args: Vec<String>,
    shell: Shell,
    place: Option<Place>,
    is_fresh: &mut bool,
) -> Result<bool, String> {
    let flags = Flags::read(args.iter().cloned(), &home())?;
    let started = SystemTime::now();
    let wire = Udp::bind(flags.bind, flags.port);
    let wire = wire.map_err(|error| match error.kind() {
        io::ErrorKind::AddrInUse => format!(
            "Порт {} занят: сервер, наверное, уже работает. Второму дайте другой порт: --server=24652",
            flags.port
        ),
        _ => format!("порт {}: {error}", flags.port),
    })?;
    let port = wire.port();
    let mut vault = Vault::new(&flags.folder, &flags.title)
        .map_err(|why| format!("не могу занять папку {}: {why}", flags.folder.display()))?;
    crash::beside(vault.path());
    let file = match &flags.world {
        Some(name) => {
            let (file, remarks) = worlds::read(name)?;
            remarks.iter().for_each(|line| say!("{line}"));
            say!("МИР: «{}» ({name})", file.title);
            Some(file)
        }
        None => None,
    };
    let Raised {
        world,
        since,
        mut is_changed,
        stood,
    } = raise(&flags, file.as_ref(), &vault, unix(started))?;
    // Ни нехватка порта, ни неподходящий файл для импорта не отодвигают рабочий мир.
    if flags.is_new && vault.path().exists() {
        let aside = vault
            .set_aside(unix(started))
            .map_err(|error| error.to_string())?;
        say!("СЕРВЕР: прежний мир отложен в {}", aside.display());
    }
    let mut host = Host::serve(Box::new(wire), &flags.title, flags.room);
    if flags.internet {
        host.open_worldwide();
    }
    if !flags.drawings {
        host.hide_drawings();
    }
    let room = host.room();
    let mut hall = Hall::new(world, host, since);
    if flags.is_universe {
        let lands = hall.open_universe()?;
        say!(
            "ВСЕЛЕННАЯ: края — «{}». Остальные откроет котолёт",
            lands.join("», «")
        );
        for land in hall.lands_mut() {
            is_changed |= settle_owners(land, flags.farm_lapse, stood);
        }
    } else {
        let closed = hall.closed_lands();
        if !closed.is_empty() {
            say!(
                "СЕРВЕР: в файле ждут ещё края — «{}». Туда возит сервер без --universe=off, --links и --link-id",
                closed.join("», «")
            );
        }
    }
    // Без замков котика откроет тот, кто первым придёт с его номером: испорченный файл не пропускаем.
    let locks_path = locks::path(vault.path());
    let known =
        locks::read(&locks_path).map_err(|why| format!("{}: {why}", locks_path.display()))?;
    if let Some(known) = known {
        hall.set_locks(known);
    }
    // Не переписывать продолженный мир, пока никто не играл. Новый или импортированный пишем до READY. А версия, которую
    // только что поставили, — после: не поднимется она, и мир должна открыть прежняя.
    let mut is_unwritten = is_changed || !vault.path().exists();
    let mut write_first = |hall: &mut Hall, vault: &mut Vault| {
        if !take(&mut is_unwritten) {
            return Ok(());
        }
        let first = vault.save(hall.save(), unix(started));
        first.and_then(|()| vault.finish()).map_err(|error| {
            let path = vault.path().display();
            format!("не могу записать {path}: {error}")
        })
    };
    if !*is_fresh {
        write_first(&mut hall, &mut vault)?;
    }
    // Модератор и запреты входа — в папке мира, а у нескольких серверов — в их общей.
    let common = flags.links.as_deref().unwrap_or(&flags.folder);
    let stem = vault.path().file_stem();
    let stem = stem.map(|stem| stem.to_string_lossy().into_owned());
    let name = flags.link_id.clone().or(stem).unwrap_or_default();
    // Свой текст судит служба рядом. Где говорят только фразами, судить нечего.
    let mut watch = None;
    if flags.moderator != moderation::Mode::Off && flags.chat == mur_glitch_core::chat::Mode::Text {
        let opened = Moderation::open(flags.moderator, common, &name, unix(started));
        let opened = opened.map_err(|error| format!("модератор: {error}"))?;
        let opened = opened.with_hold(flags.hold);
        say!(
            "СЕРВЕР: окно разговора для модератора — {}",
            opened.folder().display()
        );
        // Дальше свой текст идёт в ход только через него.
        hall.keep_text();
        watch = Some(opened);
    }
    let heads = Heads::new(common);
    let inventors = hall.open_heads(&name).join(", ");
    if !inventors.is_empty() {
        say!(
            "СЕРВЕР: {inventors} строит и своё — рисунки ждёт в {}, а нет их — по заготовкам",
            heads.folder().display()
        );
    }
    // Запрет входа — решение владельца, и чат тут ни при чём: он действует в любом мире.
    let mut bans = Bans::open(common).map_err(|error| format!("список запретов входа: {error}"))?;
    bans.reload(unix(started));
    hall.bar(bans.door());
    say!(
        "СЕРВЕР: запреты входа — {} (действует {})",
        bans.path().display(),
        bans.len()
    );
    let links = constellation(&flags, common, &hall, port, unix(started));
    if links.is_some() {
        hall.hold_door();
    }
    // Дневник — тоже для владельца: чем котики заняты в его мире.
    let diary = Diary::new(&flags.folder, &flags.title);
    if flags.diary {
        hall.keep_diaries();
        say!("СЕРВЕР: дневник сессий — {}", diary.path().display());
    }
    signals::watch();
    let stop = flags.folder.join(STOP);
    say!("СЕРВЕР: мир — {}", vault.path().display());
    say!(
        "СЕРВЕР: остановить с сохранением — Ctrl+C или свежий файл {}",
        stop.display()
    );
    say!("СЕРВЕР: {}", doorway(&flags));
    say!(
        "СЕРВЕР: «{}» ждёт игроков на порту {} (мест {room})",
        flags.title,
        port
    );
    let address = |own: Ipv4Addr| spell((own, port).into());
    if flags.bind.is_loopback() {
        say!(
            "СЕРВЕР: зайти можно только с этого компьютера — {}",
            address(flags.bind)
        );
    } else if let Some(own) = own_address() {
        say!(
            "СЕРВЕР: дома игра найдёт его сама: «Играть вместе». По адресу — {}",
            address(own)
        );
    }
    // Сломается край — поднимем его отсюда.
    let world = vault.path().to_owned();
    hall.keep_spare(move |land| Vault::spare(&world, land));
    let (mut renewal, lines) = Renewal::open(&flags, &args, vault.path(), shell, place);
    lines.iter().for_each(|line| say!("{line}"));
    *is_fresh = false;
    write_first(&mut hall, &mut vault)?;
    let papers = Papers {
        world: vault.path().into(),
        stop,
        started,
        watch,
        links,
        heads,
        bans,
        diary,
    };
    live(&flags, &mut hall, &mut vault, papers, renewal.as_mut())
        .map_err(|error| format!("мир не записался: {error}"))?;
    say!("СЕРВЕР: мир записан, выхожу");
    Ok(renewal.is_some_and(|renewal| renewal.is_done()))
}

/// Кого впускаем и чем они говорят. Свой текст незнакомых без модератора оставлять нельзя.
fn doorway(flags: &Flags) -> &'static str {
    use mur_glitch_core::chat::Mode;
    match flags.chat {
        _ if !flags.internet => "пускаю только свою сеть (из интернета — --internet)",
        Mode::Text if flags.moderator == moderation::Mode::Off => {
            "пускаю и из интернета, а свой текст незнакомых читает только фильтр слов. Включи модератора \
             (--moderator=act) или убери --chat=text"
        }
        Mode::Text => {
            "пускаю и из интернета. Свой текст незнакомых читает служба tools/server/moderator.py: пусть она работает"
        }
        _ => "пускаю и из интернета, своего текста в чате нет",
    }
}

/// Познакомить мир с соседними серверами. Без общей папки соседей у него нет.
fn constellation(flags: &Flags, common: &Path, hall: &Hall, port: u16, now: i64) -> Option<Links> {
    // Общая папка бывает и у вселенной: модератор и запреты входа.
    flags.links.as_ref().filter(|_| !flags.is_universe)?;
    let Some(id) = flags.link_id.as_deref().and_then(WorldId::named) else {
        say!("СОЗВЕЗДИЕ: рейсов к соседям не будет — дайте миру имя: --link-id=имя латиницей");
        return None;
    };
    let own = Own {
        id,
        name: flags.title.clone(),
        biome: hall.world().land.biome,
        port,
        hosts: flags.link_hosts.clone(),
        seats: flags.room,
    };
    let links = match Links::open(common, own, now) {
        Ok(links) => links,
        Err(why) => {
            say!("СОЗВЕЗДИЕ: рейсов к соседям не будет — {why}");
            return None;
        }
    };
    let folder = links.folder().display();
    say!(
        "СОЗВЕЗДИЕ: «{}» зовут {}, папка {folder}",
        flags.title,
        id.as_str()
    );
    let hosts = match flags.link_hosts.join(", ") {
        hosts if hosts.is_empty() => {
            format!("тот же компьютер, порт {port} (внешний — --link-addr)")
        }
        hosts => hosts,
    };
    say!("СОЗВЕЗДИЕ: адреса для игроков — {hosts}");
    let names = links.neighbours(now);
    let names: Vec<_> = names
        .iter()
        .map(|sister| format!("«{}»", sister.name))
        .collect();
    let names = match names.is_empty() {
        true => "пока никого".into(),
        false => names.join(", "),
    };
    say!("СОЗВЕЗДИЕ: соседи — {names}");
    Some(links)
}

/// Строка журнала о том, что случилось в мире. О словах котиков в нём нет ничего, даже в жалобе: они в файле жалоб рядом с
/// окном разговора.
fn tell(news: &News, hall: &Hall, flags: &Flags) -> Option<String> {
    Some(match news {
        News::Joined(nick, peer, players) => {
            format!("СЕРВЕР: вошёл {nick} (пир {peer}), игроков {players}")
        }
        News::Left(nick, peer, players) => {
            format!("СЕРВЕР: вышел {nick} (пир {peer}), игроков {players}")
        }
        News::Woke { slept, lived } => {
            let (slept, lived) = (slept / 60, lived / 60.);
            format!("СЕРВЕР: мир спал {slept} мин, из них прожил {lived:.0}")
        }
        News::Slept => "СЕРВЕР: никого нет, мир стоит до первого котика".into(),
        News::Report(complaint) => format!(
            "ЖАЛОБА: {} жалуется на игрока {} — {}",
            complaint.from_nick,
            complaint.on_nick,
            complaint.reason.words()
        ),
        News::Flew(_, nick, to, _) => {
            let there = hall.world().port_name((*to).into());
            format!("СОЗВЕЗДИЕ: {nick} летит в мир «{there}»")
        }
        News::Landed(_, nick, from) => {
            format!("СОЗВЕЗДИЕ: рейс из мира «{from}» — прилетел {nick}")
        }
        News::Opened(envelope) => format!("СОЗВЕЗДИЕ: {}", envelope.journal()?),
        News::Freed(who, count) => {
            format!("СЕРВЕР: {}", farms::freed(who, *count, flags.farm_lapse))
        }
        News::Settled(nick) => {
            format!("СЕРВЕР: вошёл хозяин мира, {nick}: рюкзак и двор из файла теперь за ним")
        }
        News::Universe(line) => format!("ВСЕЛЕННАЯ: {line}"),
        News::Fell(fall) => {
            let how = match fall.is_whole {
                true => " и тут же поднялся, ничего не пропало",
                false => ", и я поднял его из последней записи",
            };
            let (land, players) = (&fall.land, fall.players);
            format!("ОШИБКА: край «{land}» сломался{how}. Котиков в нём — {players}, играют дальше")
        }
        News::Alone(who, solo) => {
            let did = match solo {
                KeeperSolo::Built(thing) if thing.is_empty() => "построил новое".into(),
                KeeperSolo::Built(thing) => format!("построил «{thing}»"),
                KeeperSolo::Stuck(item, count) => {
                    let lacks = hall.world().catalog.item_name(*item);
                    format!("строит, но не хватает: {lacks} ×{count}")
                }
                KeeperSolo::Works | KeeperSolo::Idle => return None,
            };
            format!("СОСЕД: пока никого нет, {who} {did}")
        }
        News::Save(_) | News::Heard(..) | News::Asks(..) => return None,
        News::Posted(..) | News::Played(_) => return None,
    })
}

/// Играть, пока не попросят остановиться или не встанет на место новая версия, а тогда всё дописать. `Err` — мир не
/// записался.
fn live(
    flags: &Flags,
    hall: &mut Hall,
    vault: &mut Vault,
    papers: Papers,
    mut renewal: Option<&mut Renewal>,
) -> io::Result<()> {
    let journal = Journal::new(io::stdout());
    let mut office = Office::new(papers.links.is_some());
    let mut desk = Desk::new(papers, Papers::work);
    let mut pulse = Pulse::default();
    let mut doorman = Doorman::default();
    // Часы системы переводят, а реплика ждёт цензора по этим.
    let uptime = Instant::now();
    let mut line = Instant::now();
    let mut last = Instant::now();
    let mut due = Instant::now();
    let mut leaves: Option<Instant> = None;
    let (now, clock) = loop {
        let began = Instant::now();
        let now = unix(SystemTime::now());
        let clock = uptime.elapsed().as_secs_f64();
        let was_asleep = hall.is_asleep();
        let news = hall.step(now);
        journal.say(news.iter().filter_map(|news| tell(news, hall, flags)));
        journal.say(doorman.step(hall.take_rebuffs(), clock));
        office.step(hall, vault, &mut desk, news, now, clock);
        journal.say(office.journal.drain(..));
        if let Some(renewal) = &mut renewal {
            let is_free = leaves.is_none() && hall.is_asleep() && office.is_settled(hall);
            journal.say(renewal.step(hall, is_free, clock));
            if renewal.is_done() {
                leaves = Some(began);
            }
        }
        if hall.is_asleep() {
            pulse.rest(hall.traffic().sent);
            line = Instant::now();
        } else if !was_asleep && flags.report != 0 {
            pulse.note(began.elapsed(), began - last);
        }
        last = began;
        let period = Duration::from_secs(flags.report.into());
        if !period.is_zero() && line.elapsed() >= period {
            let count = |what: fn(&GameWorld) -> usize| hall.worlds().map(what).sum();
            let sight = Sight {
                players: hall.players(),
                room: flags.room,
                phantoms: count(|world| world.phantoms.len()),
                machines: count(|world| world.buildings.len()),
                day: hall.world().clock.day,
            };
            journal.say([pulse.line(line.elapsed(), hall.traffic().sent, &sight)]);
            line = Instant::now();
        }

        if leaves.is_none() && (signals::asked() || office.must_stop) {
            journal.say(["СЕРВЕР: просят остановиться".into()]);
            hall.warn(LEAVES);
            let wait = if hall.players() > 0 {
                NOTICE
            } else {
                Duration::ZERO
            };
            leaves = Some(Instant::now() + wait);
        }
        if leaves.is_some_and(|leaves| Instant::now() >= leaves) && office.is_settled(hall) {
            break (now, clock);
        }

        due += if hall.is_asleep() { NAP } else { STEP };
        let now = Instant::now();
        if now < due {
            std::thread::sleep(due - now);
        } else if now - due > LATE {
            due = now;
        }
    };
    journal.say(doorman.close(hall.take_rebuffs()));
    let (lines, saved) = office.close(hall, vault, desk, now, clock);
    journal.say(lines);
    saved
}
