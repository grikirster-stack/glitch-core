//! `mur-server`: поднять мир, играть его шестьдесят раз в секунду и вовремя записывать (docs/server.md).

use mur_glitch_core::{
    terrain::Biome,
    world::{GameWorld, Purse, WorldFile, WorldId},
};
use mur_glitch_net::{Host, Udp};
use mur_server::{
    check::Question,
    farms,
    links::{Beat, Envelope, Links, Own},
    locks, moderation, refusal, signals, trial, worlds, Bans, Diary, Flags, Hall, Moderation, News,
    Pulse, Sight, Vault, HELP, WARDEN,
};
use std::{
    hash::{BuildHasher, RandomState},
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
    let (mut world, since, alive) = match saved {
        Some(((mut save, since), path)) => {
            println!("СЕРВЕР: продолжаю мир из {}", path.display());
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
                    println!("МИР: файл мира новее копии в сохранении — мир идёт по файлу")
                }
                Some(Err(why)) => println!(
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
            } else if world.is_star() && !flags.is_universe {
                return Err(show(
                    path,
                    "игра записана на звезде, а отсюда домой улетают только с --universe".into(),
                ));
            }
            (world, since, vault.alive_at(path))
        }
        None => {
            // Сид, который назвал владелец, главнее того, что подобрал автор файла.
            let seed = flags.seed.or(file.and_then(|file| file.seed));
            let seed = seed.unwrap_or_else(|| (lot() >> 33) as i64);
            println!("СЕРВЕР: новый мир, сид {seed}");
            let world = match file {
                Some(file) => file.found(seed, WARDEN),
                None => GameWorld::new(seed, flags.biome.unwrap_or(Biome::Meadow), WARDEN),
            };
            (world, now, now)
        }
    };
    if let Some(charter) = world.charter() {
        println!("СЕРВЕР: мир держит сосед {}", charter.name);
    }
    world.unix = now;
    world.title.clone_from(&flags.title);
    // Кошелька у сторожа нет, а номер игры нужен всем: по нему рыбок не платят дважды.
    world.take_purse(Purse::default(), (lot() >> 1) as i64);
    if let Some(rule) = flags.fair.filter(|_| is_new) {
        world.set_fair_rule(rule);
    }
    world.set_rental_rules(flags.rentals, flags.rent_minutes);
    world.open_to_guests(flags.chat);
    let stood = if alive > 0 { now - alive } else { 0 };
    println!(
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
        println!("СЕРВЕР: сервер стоял {stood} — это время в срок хозяев не идёт");
    }
    world.sweep_farms();
    let freed = world.take_freed();
    for (who, count) in &freed {
        println!("СЕРВЕР: {}", farms::freed(who, *count, days));
    }
    is_shifted || !freed.is_empty()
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
    if let Some(code) = check(&args) {
        return code;
    }
    match run(args) {
        Ok(()) => ExitCode::SUCCESS,
        Err(why) => {
            eprintln!("СЕРВЕР: не поднялся. {why}");
            ExitCode::from(2)
        }
    }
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
    answer.lines.iter().for_each(|line| println!("{line}"));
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
    let file = match &flags.world {
        Some(name) => {
            let (file, remarks) = worlds::read(name)?;
            remarks.iter().for_each(|line| println!("{line}"));
            println!("МИР: «{}» ({name})", file.title);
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
        println!("СЕРВЕР: прежний мир отложен в {}", aside.display());
    }
    let mut host = Host::serve(Box::new(wire), &flags.title, flags.room);
    if !flags.drawings {
        host.hide_drawings();
    }
    let room = host.room();
    let mut hall = Hall::new(world, host, since);
    if flags.is_universe {
        let lands = hall.open_universe()?;
        println!("ВСЕЛЕННАЯ: края — «{}»", lands.join("», «"));
        for land in hall.lands_mut() {
            is_changed |= settle_owners(land, flags.farm_lapse, stood);
        }
    }
    // Без замков котика откроет тот, кто первым придёт с его номером: испорченный файл не пропускаем.
    let locks_path = locks::path(vault.path());
    let known =
        locks::read(&locks_path).map_err(|why| format!("{}: {why}", locks_path.display()))?;
    if let Some(known) = known {
        hall.set_locks(known);
    }
    // Не переписывать продолженный мир, пока никто не играл. Новый или импортированный пишем до READY.
    if is_changed || !vault.path().exists() {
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
    let inventors = hall.open_heads(common, &name).join(", ");
    if !inventors.is_empty() {
        let folder = common.join("keepers");
        println!(
            "СЕРВЕР: {inventors} строит и своё — рисунки ждёт в {}, а нет их — по заготовкам",
            folder.display()
        );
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
    let mut links = constellation(&flags, common, &hall, port, unix(started));
    if let Some(links) = &links {
        hall.meet(links.arrivals());
    }
    // Дневник — тоже для владельца: чем котики заняты в его мире.
    let diary = Diary::new(&flags.folder, &flags.title);
    if flags.diary {
        hall.keep_diaries();
        println!("СЕРВЕР: дневник сессий — {}", diary.path().display());
    }
    signals::watch();
    let stop = flags.folder.join(STOP);
    println!("СЕРВЕР: мир — {}", vault.path().display());
    println!(
        "СЕРВЕР: остановить с сохранением — Ctrl+C или свежий файл {}",
        stop.display()
    );
    println!(
        "СЕРВЕР: «{}» ждёт игроков на порту {} (мест {room})",
        flags.title, port
    );
    live(
        &flags,
        &mut hall,
        &mut vault,
        watch.as_mut(),
        links.as_mut(),
        &mut bans,
        &diary,
        room,
        &stop,
        started,
    );
    if let Some(links) = links {
        links.sleep();
    }
    for played in hall.end_sessions(unix(SystemTime::now())) {
        diary
            .write(&played)
            .iter()
            .for_each(|line| println!("{line}"));
    }
    hall.close();
    vault
        .finish()
        .map_err(|error| format!("мир не записался: {error}"))?;
    println!("СЕРВЕР: мир записан, выхожу");
    Ok(())
}

/// Познакомить мир с соседними серверами. Без общей папки соседей у него нет.
fn constellation(flags: &Flags, common: &Path, hall: &Hall, port: u16, now: i64) -> Option<Links> {
    // Общая папка бывает и у вселенной: модератор и запреты входа.
    flags.links.as_ref().filter(|_| !flags.is_universe)?;
    let Some(id) = flags.link_id.as_deref().and_then(WorldId::named) else {
        println!("СОЗВЕЗДИЕ: рейсов к соседям не будет — дайте миру имя: --link-id=имя латиницей");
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
            println!("СОЗВЕЗДИЕ: рейсов к соседям не будет — {why}");
            return None;
        }
    };
    let folder = links.folder().display();
    println!(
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
    println!("СОЗВЕЗДИЕ: адреса для игроков — {hosts}");
    let names = links.neighbours(now);
    let names: Vec<_> = names
        .iter()
        .map(|sister| format!("«{}»", sister.name))
        .collect();
    let names = match names.is_empty() {
        true => "пока никого".into(),
        false => names.join(", "),
    };
    println!("СОЗВЕЗДИЕ: соседи — {names}");
    Some(links)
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
    mut links: Option<&mut Links>,
    bans: &mut Bans,
    diary: &Diary,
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
    // Письма из других миров уже розданы, но мир с ними ещё пишется.
    let mut opened: Vec<Envelope> = Vec::new();
    loop {
        let began = Instant::now();
        let now = unix(SystemTime::now());
        let clock = uptime.elapsed().as_secs_f64();
        let was_asleep = hall.is_asleep();
        let news = hall.step(now);
        // Зачем писать мир на этом шаге.
        let mut why: Option<&str> = None;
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
                News::Save(reason) => why = Some(reason),
                News::Heard(..) | News::Asks(..) => (),
                // Слов в журнале нет, как и у реплик: они в файле жалоб рядом с окном разговора.
                News::Report(complaint) => println!(
                    "ЖАЛОБА: {} жалуется на игрока {} — {}",
                    complaint.from_nick,
                    complaint.on_nick,
                    complaint.reason.words()
                ),
                News::Flew(uid, nick, to, is_paid) => {
                    let there = hall.world().port_name((*to).into());
                    println!("СОЗВЕЗДИЕ: {nick} летит в мир «{there}»");
                    let flight = links.as_deref();
                    let flight = flight.map(|links| links.send(*uid, *to, *is_paid, now));
                    if let Some(Err(error)) = flight {
                        println!("СОЗВЕЗДИЕ: рейс не записался: {error}");
                    }
                }
                News::Posted(to, load) => {
                    let Some(links) = links.as_deref_mut() else {
                        continue;
                    };
                    // Это уже не в этом мире. Упади сервер до записи — было бы и здесь, и там.
                    match links.dispatch(*to, load, now) {
                        Ok(()) => why = Some("отправлено в другой мир"),
                        Err(error) => {
                            println!("СОЗВЕЗДИЕ: в другой мир не улетело: {error}");
                            hall.take_back(*to, load.clone());
                        }
                    }
                }
                News::Landed(nick, from) => {
                    println!("СОЗВЕЗДИЕ: рейс из мира «{from}» — прилетел {nick}")
                }
                News::Opened(envelope) => {
                    let line = envelope.journal();
                    line.iter().for_each(|line| println!("СОЗВЕЗДИЕ: {line}"));
                    why = Some("пришло из другого мира");
                    opened.push(envelope.clone());
                }
                News::Freed(who, count) => {
                    println!("СЕРВЕР: {}", farms::freed(who, *count, flags.farm_lapse))
                }
                News::Universe(line) => println!("ВСЕЛЕННАЯ: {line}"),
                News::Played(played) => diary
                    .write(played)
                    .iter()
                    .for_each(|line| println!("{line}")),
            }
        }
        if let Some(why) = why {
            record(hall, vault, why, now);
        }
        if let Some(watch) = watch.as_deref_mut() {
            let journal = hall.consult(watch, &news, now, clock);
            journal.iter().for_each(|line| println!("{line}"));
        }
        let journal = hall.consult_heads(now, clock);
        journal.iter().for_each(|line| println!("{line}"));
        if let Some(locks) = hall.take_locks() {
            if let Err(error) = locks::write(&locks_path, &locks) {
                println!("СЕРВЕР: замки котиков не записались: {error}");
            }
        }
        if let Some(links) = links.as_deref_mut() {
            if links.is_due(clock) {
                let (home, trade) = (hall.at_home(), hall.trade());
                let Beat { sisters, envelopes } = links.step(&home, trade, now, clock);
                hall.show_worlds(sisters);
                let envelopes = envelopes.into_iter();
                envelopes.for_each(|envelope| hall.deliver(envelope));
            }
            // Мир с письмами записан — записи о них больше не нужны.
            let written = if opened.is_empty() {
                None
            } else {
                vault.written()
            };
            match written {
                Some(Ok(())) => opened.drain(..).for_each(|envelope| links.done(&envelope)),
                // Записи остаются: после перезапуска они найдутся.
                Some(Err(error)) => {
                    println!("СЕРВЕР: мир с письмами не записался: {error}");
                    opened.clear();
                }
                None => {}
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
            let count = |what: fn(&GameWorld) -> usize| hall.worlds().map(what).sum();
            let sight = Sight {
                players: hall.players(),
                room,
                phantoms: count(|world| world.phantoms.len()),
                machines: count(|world| world.buildings.len()),
                day: hall.world().clock.day,
            };
            println!(
                "{}",
                pulse.line(line.elapsed(), hall.traffic().sent, &sight)
            );
            line = Instant::now();
        }

        vault.beat(now, false);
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
            vault.beat(now, true);
            if let Some(links) = links.filter(|_| !opened.is_empty() && vault.finish().is_ok()) {
                opened.iter().for_each(|envelope| links.done(envelope));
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
