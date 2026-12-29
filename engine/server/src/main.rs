//! `mur-server`: поднять мир, играть его шестьдесят раз в секунду и вовремя записывать (docs/server.md).

use mur_glitch_core::{
    skills::Skills,
    world::{GameWorld, Player, Purse},
};
use mur_glitch_net::{Host, Udp};
use mur_server::{
    locks, moderation, refusal, signals, trial, Bans, Flags, Hall, Moderation, News, Pulse, Sight,
    Vault, HELP,
};
use std::{
    hash::{BuildHasher, RandomState},
    path::{Path, PathBuf},
    process::ExitCode,
    time::{Duration, Instant, SystemTime, UNIX_EPOCH},
};

/// Котик из файла мира ничего не умеет: на сервере он только сторож.
const WARDEN: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};
const STEP: Duration = Duration::from_nanos(1_000_000_000 / 60);
/// Пока никого нет, сеть слушаем реже.
const NAP: Duration = Duration::from_millis(50);
/// Отстали на столько — догонять уже незачем.
const LATE: Duration = Duration::from_millis(250);
/// Столько игроки читают, что сервер выключают.
const NOTICE: Duration = Duration::from_secs(3);
/// Так часто смотрим, не закрыл ли владелец кому-нибудь вход.
const BANS: Duration = Duration::from_secs(5);
const STOP: &str = "server_stop";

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

/// Мир сервера: свой, а если его ещё нет — из `--load` или новый. С ним — с какого часа он ждёт.
fn raise(flags: &Flags, vault: &Vault, now: i64) -> Result<(GameWorld, i64), String> {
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
    let (mut world, since) = match saved {
        Some(((save, since), path)) => {
            println!("СЕРВЕР: продолжаю мир из {}", path.display());
            let info = save.summary();
            if info.creative || info.offline_friend_map || !info.daily_key.is_empty() {
                return Err(show(
                    path,
                    "сервер пока открывает только обычный мир".into(),
                ));
            }
            let world = GameWorld::open(save, WARDEN);
            let world = world.map_err(|error| show(path, refusal(error).into()))?;
            if world.is_story() {
                return Err(show(
                    path,
                    "на выделенном сервере главы кампании пока недоступны".into(),
                ));
            }
            if let Some(name) = world.keeper() {
                println!(
                    "СЕРВЕР: сосед {name} в этой версии ещё не живёт, стоят его табличка и сундук"
                );
            }
            (world, since)
        }
        None => {
            let seed = flags.seed.unwrap_or_else(|| (lot() >> 33) as i64);
            println!("СЕРВЕР: новый мир, сид {seed}");
            (GameWorld::new(seed, flags.biome, WARDEN), now)
        }
    };
    world.unix = now;
    world.title.clone_from(&flags.title);
    // Кошелька у сторожа нет, а номер игры нужен всем: по нему рыбок не платят дважды.
    world.take_purse(Purse::default(), (lot() >> 1) as i64);
    if let Some(rule) = flags.fair.filter(|_| is_new) {
        world.set_fair_rule(rule);
    }
    world.set_rental_rules(flags.rentals, flags.rent_minutes);
    world.open_to_guests(flags.chat);
    Ok((world, since))
}

fn lot() -> u64 {
    RandomState::new().hash_one(())
}

fn main() -> ExitCode {
    let args: Vec<String> = std::env::args().skip(1).collect();
    if args.iter().any(|arg| arg == "--help" || arg == "-h") {
        println!("{HELP}");
        return ExitCode::SUCCESS;
    }
    if let Some(place) = args.iter().find_map(|arg| arg.strip_prefix("--visit=")) {
        return visit(place);
    }
    match run(args) {
        Ok(()) => ExitCode::SUCCESS,
        Err(why) => {
            eprintln!("СЕРВЕР: не поднялся. {why}");
            ExitCode::from(2)
        }
    }
}

/// Проба: пускает ли мир гостей и сходится ли у них с сервером.
fn visit(place: &str) -> ExitCode {
    match trial::visit(place) {
        Ok(stay) => {
            let world = stay.world / 1024;
            println!("ПРОБА: гостя пустили, мир пришёл ({world} КБ), двенадцать секунд сыграны");
            if stay.repairs > 0 {
                let times = stay.repairs;
                println!("ПРОБА: мир гостя расходился с сервером, раз: {times}. Это ошибка в игре");
            }
            ExitCode::SUCCESS
        }
        Err(why) => {
            eprintln!("ПРОБА: {place} — {why}");
            ExitCode::FAILURE
        }
    }
}

fn run(args: Vec<String>) -> Result<(), String> {
    let flags = Flags::read(args.into_iter(), &home())?;
    let started = SystemTime::now();
    let wire = Udp::bind(flags.bind, flags.port);
    let wire = wire.map_err(|error| format!("порт {}: {error}", flags.port))?;
    let port = wire.port();
    let mut vault = Vault::new(&flags.folder, &flags.title)
        .map_err(|why| format!("не могу занять папку {}: {why}", flags.folder.display()))?;
    let (world, since) = raise(&flags, &vault, unix(started))?;
    // Ни нехватка порта, ни неподходящий файл для импорта не отодвигают рабочий мир.
    if flags.is_new && vault.path().exists() {
        let aside = vault
            .set_aside(unix(started))
            .map_err(|error| error.to_string())?;
        println!("СЕРВЕР: прежний мир отложен в {}", aside.display());
    }
    let mut host = Host::serve(Box::new(wire), &flags.title, flags.room);
    if flags.internet {
        host.open_worldwide();
    }
    let room = host.room();
    let mut hall = Hall::new(world, host, since);
    // Без замков котика откроет тот, кто первым придёт с его номером: испорченный файл не пропускаем.
    let locks_path = locks::path(vault.path());
    let known =
        locks::read(&locks_path).map_err(|why| format!("{}: {why}", locks_path.display()))?;
    if let Some(known) = known {
        hall.set_locks(known);
    }
    // Не переписывать продолженный мир, пока никто не играл. Новый или импортированный пишем до READY.
    if !vault.path().exists() {
        let first = vault.save(hall.save(), unix(started));
        first.and_then(|()| vault.finish()).map_err(|error| {
            let path = vault.path().display();
            format!("не могу записать {path}: {error}")
        })?;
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
        println!(
            "СЕРВЕР: окно разговора для модератора — {}",
            opened.folder().display()
        );
        // Дальше свой текст идёт в ход только через него.
        hall.keep_text();
        watch = Some(opened);
    }
    // Запрет входа — решение владельца, и чат тут ни при чём: он действует в любом мире.
    let mut bans = Bans::open(common).map_err(|error| format!("список запретов входа: {error}"))?;
    bans.reload(unix(started));
    hall.bar(bans.door());
    println!(
        "СЕРВЕР: запреты входа — {} (действует {})",
        bans.path().display(),
        bans.len()
    );
    signals::watch();
    let stop = flags.folder.join(STOP);
    println!("СЕРВЕР: мир — {}", vault.path().display());
    println!(
        "СЕРВЕР: остановить с сохранением — Ctrl+C или свежий файл {}",
        stop.display()
    );
    println!("СЕРВЕР: {}", doorway(&flags));
    println!(
        "СЕРВЕР: «{}» ждёт игроков на порту {} (мест {room})",
        flags.title, port
    );
    live(
        &flags,
        &mut hall,
        &mut vault,
        watch.as_mut(),
        &mut bans,
        room,
        &stop,
        started,
    );
    hall.close();
    vault
        .finish()
        .map_err(|error| format!("мир не записался: {error}"))?;
    println!("СЕРВЕР: мир записан, выхожу");
    Ok(())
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

/// Просят ли остановиться: система или файл, созданный после запуска. Старый файл новый сервер не гасит.
fn must_stop(stop: &Path, started: SystemTime) -> bool {
    let touched = stop.metadata().and_then(|file| file.modified());
    signals::asked() || touched.is_ok_and(|touched| touched > started)
}

fn live(
    flags: &Flags,
    hall: &mut Hall,
    vault: &mut Vault,
    mut watch: Option<&mut Moderation>,
    bans: &mut Bans,
    room: usize,
    stop: &Path,
    started: SystemTime,
) {
    let mut pulse = Pulse::default();
    // Часы системы переводят, а реплика ждёт цензора по этим.
    let uptime = Instant::now();
    let mut line = Instant::now();
    let mut last = Instant::now();
    let mut due = Instant::now();
    let mut leaves: Option<Instant> = None;
    let mut checked = Instant::now();
    let locks_path = locks::path(vault.path());
    let mut ticks: u32 = 0;
    loop {
        let began = Instant::now();
        let now = unix(SystemTime::now());
        let clock = uptime.elapsed().as_secs_f64();
        let was_asleep = hall.is_asleep();
        let news = hall.step(now);
        for news in &news {
            match news {
                News::Joined(nick, peer, players) => {
                    println!("СЕРВЕР: вошёл {nick} (пир {peer}), игроков {players}")
                }
                News::Left(nick, peer, players) => {
                    println!("СЕРВЕР: вышел {nick} (пир {peer}), игроков {players}")
                }
                News::Woke { slept, lived } => println!(
                    "СЕРВЕР: мир спал {} мин, из них прожил {:.0}",
                    slept / 60,
                    lived / 60.
                ),
                News::Slept => println!("СЕРВЕР: никого нет, мир стоит до первого котика"),
                News::Save(why) => record(hall, vault, why, now),
                News::Heard(..) | News::Asks(..) => (),
                // Слов в журнале нет, как и у реплик: они в файле жалоб рядом с окном разговора.
                News::Report(complaint) => println!(
                    "ЖАЛОБА: {} жалуется на игрока {} — {}",
                    complaint.from_nick,
                    complaint.on_nick,
                    complaint.reason.words()
                ),
            }
        }
        if let Some(watch) = watch.as_deref_mut() {
            let journal = hall.consult(watch, &news, now, clock);
            journal.iter().for_each(|line| println!("{line}"));
        }
        if let Some(locks) = hall.take_locks() {
            if let Err(error) = locks::write(&locks_path, &locks) {
                println!("СЕРВЕР: замки котиков не записались: {error}");
            }
        }
        if checked.elapsed() >= BANS {
            checked = Instant::now();
            if bans.reload(now) {
                println!("СЕРВЕР: запретов входа теперь {}", bans.len());
                for (uid, nick) in hall.bar(bans.door()) {
                    let tag = bans.tag(uid);
                    println!("МОДЕРАЦИЯ: вход закрыт владельцем сервера — игрок {nick} (метка {tag}) отключён");
                }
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
            let world = hall.world();
            let sight = Sight {
                players: hall.players(),
                room,
                phantoms: world.phantoms.len(),
                machines: world.buildings.len(),
                day: world.clock.day,
            };
            println!(
                "{}",
                pulse.line(line.elapsed(), hall.traffic().sent, &sight)
            );
            line = Instant::now();
        }

        ticks = ticks.wrapping_add(1);
        if leaves.is_none() && ticks.is_multiple_of(20) && must_stop(stop, started) {
            println!("СЕРВЕР: просят остановиться");
            hall.warn("Сервер перезапускается. Заходи снова через минутку!");
            let wait = if hall.players() > 0 {
                NOTICE
            } else {
                Duration::ZERO
            };
            leaves = Some(Instant::now() + wait);
        }
        if leaves.is_some_and(|leaves| Instant::now() >= leaves) {
            if !hall.is_asleep() || hall.is_dirty() {
                record(hall, vault, "остановка", now);
            }
            return;
        }

        due += if hall.is_asleep() { NAP } else { STEP };
        let now = Instant::now();
        if now < due {
            std::thread::sleep(due - now);
        } else if now - due > LATE {
            due = now;
        }
    }
}

fn record(hall: &mut Hall, vault: &mut Vault, why: &str, now: i64) {
    match vault.save(hall.save(), now) {
        Ok(()) => println!("СЕРВЕР: пишу мир — {why}"),
        // Место на диске могло и освободиться, поэтому пробуем снова.
        Err(error) => {
            println!("СЕРВЕР: прошлая запись мира не удалась: {error}. Пишу ещё раз — {why}")
        }
    }
}
