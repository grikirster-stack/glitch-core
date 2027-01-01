//! Адаптер Android. Вызовы приходят с потока интерфейса одной Activity, `sound` —
//! из потока звука, а перенос данных выполняется до создания игровой сессии.
use super::{
    audio::{Speaker, BLOCK},
    narrator::{Order, Report, Speech},
    App, Errand, Gamepad, Screen, HEIGHT, WIDTH,
};
use std::cell::RefCell;
use std::ffi::c_void;
use std::path::PathBuf;
use std::ptr::null_mut;
use std::sync::Mutex;

type Java = *mut c_void;
extern "C" {
    fn mur_size(env: Java, data: Java) -> i32;
    fn mur_copy_path(env: Java, path: Java, buf: *mut u8, capacity: i32) -> i32;
    fn mur_text(env: Java, text: *const u16, len: i32) -> Java;
    fn mur_pixels(env: Java, dst: Java, pixels: *const u32, len: i32);
    fn mur_lock(env: Java, image: Java, wide: u32, tall: u32, pitch: *mut u32) -> *mut u32;
    fn mur_unlock(env: Java, image: Java);
    fn mur_samples(env: Java, dst: Java, samples: *const i16, len: i32);
}

struct Session {
    app: App,
    pixels: Vec<u32>,
}

thread_local! {
    static SESSION: RefCell<Option<Session>> = const { RefCell::new(None) };
}

static SPEAKER: Mutex<Option<Speaker>> = Mutex::new(None);

fn text(env: Java, message: &str) -> Java {
    let utf16: Vec<_> = message.encode_utf16().collect();
    // JVM сразу копирует переданные кодовые единицы в локальную строку.
    unsafe { mur_text(env, utf16.as_ptr(), utf16.len() as i32) }
}

fn directory(env: Java, path: Java) -> Result<PathBuf, Java> {
    let mut buf = [0; 4096];
    // Java передаёт массив байтов UTF-8. C проверяет размер до копирования.
    let len = unsafe { mur_copy_path(env, path, buf.as_mut_ptr(), buf.len() as i32) };
    if len < 0 {
        return Err(null_mut()); // Исключение уже поднято в JVM.
    }
    let dir = std::str::from_utf8(&buf[..len as usize]).unwrap_or_default();
    if dir.is_empty() {
        return Err(text(env, "Некорректный путь к сохранению"));
    }
    Ok(PathBuf::from(dir))
}

#[no_mangle]
extern "system" fn Java_com_glitchcore_episode_Episode_prepare(
    env: Java,
    _: Java,
    path: Java,
) -> Java {
    let dir = match directory(env, path) {
        Ok(dir) => dir,
        Err(error) => return error,
    };
    match crate::worlds::upgrade::prepare(&dir) {
        Ok(()) => null_mut(),
        Err(e) => text(env, &e.to_string()),
    }
}

/// Язык телефона, «en-US». Java отдаёт его раньше, чем открывает игру.
#[no_mangle]
extern "system" fn Java_com_glitchcore_episode_Episode_locale(env: Java, _: Java, code: Java) {
    if let Some(code) = word(env, code) {
        crate::tr::set_system_language(&code);
    }
}

/// Какой это телефон: «Xiaomi 2201117TY, Android 13». Слова идут только в отчёт и запись прогона.
#[no_mangle]
extern "system" fn Java_com_glitchcore_episode_Episode_machine(env: Java, _: Java, name: Java) {
    if let Some(name) = word(env, name) {
        crate::problem::set_machine(&name);
    }
}

/// Короткое слово из Java.
fn word(env: Java, bytes: Java) -> Option<String> {
    let mut buf = [0; 256];
    let len = unsafe { mur_copy_path(env, bytes, buf.as_mut_ptr(), buf.len() as i32) };
    let word = std::str::from_utf8(&buf[..usize::try_from(len).ok()?]).ok()?;
    Some(word.to_owned())
}

/// Назваться другой версией и спрашивать о новой по своему адресу. Java зовёт это только в тестовой сборке, до того
/// как откроет игру.
#[no_mangle]
extern "system" fn Java_com_glitchcore_episode_Episode_pretend(
    env: Java,
    _: Java,
    version: Java,
    channel: Java,
) {
    if let (Some(version), Some(channel)) = (word(env, version), word(env, channel)) {
        crate::update::set_launch_version(&version);
        crate::update::set_launch_channel(&channel);
    }
}

/// Есть ли что переносить из версии на Godot.
#[no_mangle]
extern "system" fn Java_com_glitchcore_episode_Episode_moves(env: Java, _: Java, path: Java) -> u8 {
    directory(env, path)
        .is_ok_and(|dir| crate::worlds::upgrade::is_ahead(&dir))
        .into()
}

#[no_mangle]
extern "system" fn Java_com_glitchcore_episode_Episode_notice(
    env: Java,
    _: Java,
    pixels: Java,
    path: Java,
    failed: u8,
) {
    let Ok(dir) = directory(env, path) else {
        return;
    };
    let lang = crate::worlds::upgrade::language(&dir);
    let mut image = vec![0; WIDTH * HEIGHT];
    crate::worlds::upgrade::notice(&mut image, lang, failed != 0);
    unsafe { mur_pixels(env, pixels, image.as_ptr(), image.len() as i32) };
}

#[no_mangle]
extern "system" fn Java_com_glitchcore_episode_Episode_open(
    env: Java,
    _: Java,
    path: Java,
    upgrade: u8,
) -> Java {
    let dir = match directory(env, path) {
        Ok(dir) => dir,
        Err(error) => return error,
    };
    crate::problem::watch_crashes(&dir);
    let game = if upgrade != 0 {
        crate::worlds::upgrade::start(&dir).map(App::instead_of_godot)
    } else {
        App::game(&dir).map(App::at_menu)
    };
    match game.map(|app| app.with_fence().with_calls().with_own_updates()) {
        Ok(mut app) => {
            // Паника в потоке звука не должна запирать игру.
            *SPEAKER.lock().unwrap_or_else(|lost| lost.into_inner()) = Some(app.speaker());
            SESSION.set(Some(Session {
                app,
                pixels: vec![0; WIDTH * HEIGHT],
            }));
            null_mut()
        }
        Err(e) => text(env, &format!("Не удалось открыть игру. {e}")),
    }
}

/// Экран стал другим: повернули телефон или нашёлся вырез. Ответ — кадр под него: ширина
/// в старших битах, высота в младших.
#[no_mangle]
extern "system" fn Java_com_glitchcore_episode_Episode_resize(
    _: Java,
    _: Java,
    wide: i32,
    tall: i32,
    dpi: i32,
    left: i32,
    top: i32,
    right: i32,
    bottom: i32,
) -> i32 {
    SESSION.with_borrow_mut(|current| {
        let Some(session) = current else { return 0 };
        let (wide, tall) = session.app.fit(Screen {
            size: (wide, tall),
            dpi,
            insets: [left, top, right, bottom],
        });
        (wide << 16 | tall) as i32
    })
}

/// Где на экране кнопки пульта, для проверки на эмуляторе.
#[no_mangle]
extern "system" fn Java_com_glitchcore_episode_Episode_pad(env: Java, _: Java) -> Java {
    SESSION.with_borrow(|current| match current {
        Some(session) => text(env, &session.app.pad()),
        None => null_mut(),
    })
}

/// На сколько секунд часы телефона впереди гринвичских.
#[no_mangle]
extern "system" fn Java_com_glitchcore_episode_Episode_zone(_: Java, _: Java, seconds: i32) {
    SESSION.with_borrow_mut(|current| {
        if let Some(session) = current {
            session.app.set_zone(seconds.into());
        }
    });
}

/// Кнопка «Назад». Ноль — дальше некуда, игру пора свернуть.
#[no_mangle]
extern "system" fn Java_com_glitchcore_episode_Episode_back(_: Java, _: Java) -> u8 {
    SESSION.with_borrow_mut(|current| {
        let went = current.as_mut().is_some_and(|session| session.app.back());
        went.into()
    })
}

/// Прошло столько времени. Ответ — сколько точек в следующем рисунке: ширина в старших битах, высота в младших.
/// Издалека он подробнее кадра.
#[no_mangle]
extern "system" fn Java_com_glitchcore_episode_Episode_advance(
    _: Java,
    _: Java,
    elapsed_ms: i32,
) -> i32 {
    SESSION.with_borrow_mut(|current| {
        let Some(session) = current else { return 0 };
        session.app.advance(elapsed_ms.max(0) as u32);
        let (wide, tall) = session.app.canvas();
        (wide << 16 | tall) as i32
    })
}

/// Нарисовать кадр и положить его в картинку такого размера.
#[no_mangle]
extern "system" fn Java_com_glitchcore_episode_Episode_draw(env: Java, _: Java, image: Java) {
    SESSION.with_borrow_mut(|current| {
        let Some(session) = current else { return };
        let (wide, tall) = session.app.canvas();
        session.pixels.resize(wide * tall, 0);
        session.app.render(&mut session.pixels);
        let mut pitch = 0;
        let dots = unsafe { mur_lock(env, image, wide as u32, tall as u32, &mut pitch) };
        if dots.is_null() {
            return;
        }
        let pitch = pitch as usize;
        // C проверил размер картинки, и до `mur_unlock` её память никто не тронет.
        let dots = unsafe { std::slice::from_raw_parts_mut(dots, pitch * tall) };
        for (to, from) in dots
            .chunks_exact_mut(pitch)
            .zip(session.pixels.chunks_exact(wide))
        {
            for (to, from) in to.iter_mut().zip(from) {
                // Красный и синий у Android стоят наоборот. Кадр непрозрачен.
                *to = (from.swap_bytes() >> 8) | 0xff00_0000;
            }
        }
        unsafe { mur_unlock(env, image) };
    });
}

/// Следующая порция звука, левый и правый отсчёт по очереди.
#[no_mangle]
extern "system" fn Java_com_glitchcore_episode_Episode_sound(env: Java, _: Java, samples: Java) {
    let mut block = [0; BLOCK];
    if let Ok(mut speaker) = SPEAKER.lock() {
        if let Some(speaker) = &mut *speaker {
            speaker.fill(&mut block);
        }
    }
    unsafe { mur_samples(env, samples, block.as_ptr(), block.len() as i32) };
}

/// Ответ: нажал ли палец сейчас кнопку.
#[no_mangle]
extern "system" fn Java_com_glitchcore_episode_Episode_pointer(
    _: Java,
    _: Java,
    id: i32,
    x: i32,
    y: i32,
    down: u8,
    cancelled: u8,
) -> u8 {
    SESSION.with_borrow_mut(|current| {
        let Some(session) = current else {
            return 0;
        };
        if cancelled != 0 {
            session.app.cancel_pointer(id);
            return 0;
        }
        session.app.touch(id, x, y, down != 0).into()
    })
}

/// Геймпад тронули: стики вбок и вниз, левый и правый курок, кнопки битами `Button`.
#[no_mangle]
extern "system" fn Java_com_glitchcore_episode_Episode_gamepad(
    _: Java,
    _: Java,
    left_x: f32,
    left_y: f32,
    right_x: f32,
    right_y: f32,
    left_trigger: f32,
    right_trigger: f32,
    buttons: i32,
) {
    SESSION.with_borrow_mut(|current| {
        if let Some(session) = current {
            session.app.gamepad(Gamepad {
                left: [left_x, left_y],
                right: [right_x, right_y],
                triggers: [left_trigger, right_trigger],
                buttons: buttons as u16,
            });
        }
    });
}

/// Массив байтов Java целиком. `None` — исключение уже поднято в JVM.
fn bytes(env: Java, data: Java) -> Option<Vec<u8>> {
    let size = unsafe { mur_size(env, data) };
    let mut copy = vec![0; size.max(0) as usize];
    let copied = unsafe { mur_copy_path(env, data, copy.as_mut_ptr(), size) };
    (copied == size).then_some(copy)
}

#[no_mangle]
extern "system" fn Java_com_glitchcore_episode_Episode_receive(
    env: Java,
    _: Java,
    file: Java,
    name: Java,
) {
    let (Some(file), Some(name)) = (bytes(env, file), bytes(env, name)) else {
        return;
    };
    SESSION.with_borrow_mut(|current| {
        if let Some(session) = current {
            session.app.receive(&file, &String::from_utf8_lossy(&name));
        }
    });
}

#[no_mangle]
extern "system" fn Java_com_glitchcore_episode_Episode_asksFile(_: Java, _: Java) -> u8 {
    SESSION.with_borrow_mut(|current| {
        let asks = current
            .as_mut()
            .is_some_and(|session| session.app.asks_file());
        asks.into()
    })
}

#[no_mangle]
extern "system" fn Java_com_glitchcore_episode_Episode_asksQuit(_: Java, _: Java) -> u8 {
    SESSION.with_borrow_mut(|current| {
        u8::from(
            current
                .as_mut()
                .is_some_and(|session| session.app.asks_quit()),
        )
    })
}

#[no_mangle]
extern "system" fn Java_com_glitchcore_episode_Episode_asksPaste(_: Java, _: Java) -> u8 {
    SESSION.with_borrow_mut(|current| {
        let asks = current
            .as_mut()
            .is_some_and(|session| session.app.asks_paste());
        asks.into()
    })
}

#[no_mangle]
extern "system" fn Java_com_glitchcore_episode_Episode_paste(env: Java, _: Java, copied: Java) {
    let Some(copied) = bytes(env, copied) else {
        return;
    };
    SESSION.with_borrow_mut(|current| {
        if let Some(session) = current {
            session.app.paste(&String::from_utf8_lossy(&copied));
        }
    });
}

/// Слова, которые игрок хочет отправить другу. `null` — отправлять нечего.
#[no_mangle]
extern "system" fn Java_com_glitchcore_episode_Episode_asksShare(env: Java, _: Java) -> Java {
    let letter = SESSION.with_borrow_mut(|current| current.as_mut()?.app.asks_share());
    letter.map_or(null_mut(), |letter| text(env, &letter))
}

/// Имя файла мира, который игрок отправляет другу. Сам файл отдаёт Courier.java. `null` — отправлять нечего.
#[no_mangle]
extern "system" fn Java_com_glitchcore_episode_Episode_asksParcel(env: Java, _: Java) -> Java {
    let parcel = SESSION.with_borrow_mut(|current| current.as_mut()?.app.asks_parcel());
    let name = parcel.as_ref().and_then(|path| path.file_name()?.to_str());
    name.map_or(null_mut(), |name| text(env, name))
}

#[no_mangle]
extern "system" fn Java_com_glitchcore_episode_Episode_parcelSent(_: Java, _: Java, done: u8) {
    SESSION.with_borrow_mut(|current| {
        if let Some(session) = current {
            session.app.parcel_sent(done != 0);
        }
    });
}

/// Отчёт для вставки в форму, а не для системного окна «Поделиться».
#[no_mangle]
extern "system" fn Java_com_glitchcore_episode_Episode_asksReport(env: Java, _: Java) -> Java {
    let report = SESSION.with_borrow_mut(|current| current.as_mut()?.app.asks_report());
    report.map_or(null_mut(), |report| text(env, &report))
}

#[no_mangle]
extern "system" fn Java_com_glitchcore_episode_Episode_reported(_: Java, _: Java, done: u8) {
    SESSION.with_borrow_mut(|current| {
        if let Some(session) = current {
            session.app.reported(done != 0);
        }
    });
}

/// Адрес, по которому игра спрашивает о новой версии. `null` — спрашивать нечего.
#[no_mangle]
extern "system" fn Java_com_glitchcore_episode_Episode_asksWeb(env: Java, _: Java) -> Java {
    let address = SESSION.with_borrow_mut(|current| current.as_mut()?.app.asks_web());
    address.map_or(null_mut(), |address| text(env, address))
}

/// Ответ по этому адресу. Пусто — узнать не вышло.
#[no_mangle]
extern "system" fn Java_com_glitchcore_episode_Episode_webAnswered(env: Java, _: Java, body: Java) {
    let Some(body) = bytes(env, body) else {
        return;
    };
    SESSION.with_borrow_mut(|current| {
        if let Some(session) = current {
            session
                .app
                .web_answered((!body.is_empty()).then_some(&body[..]));
        }
    });
}

/// Ссылка для браузера. `null` — открывать нечего.
#[no_mangle]
extern "system" fn Java_com_glitchcore_episode_Episode_asksLink(env: Java, _: Java) -> Java {
    let link = SESSION.with_borrow_mut(|current| current.as_mut()?.app.asks_link());
    link.map_or(null_mut(), |link| text(env, &link))
}

#[no_mangle]
extern "system" fn Java_com_glitchcore_episode_Episode_linkOpened(_: Java, _: Java, done: u8) {
    SESSION.with_borrow_mut(|current| {
        if let Some(session) = current {
            session.app.link_opened(done != 0);
        }
    });
}

/// Новая версия, которую пора скачать: адрес, размер и SHA-256 — по строке. `null` — качать нечего.
#[no_mangle]
extern "system" fn Java_com_glitchcore_episode_Episode_asksPackage(env: Java, _: Java) -> Java {
    let package = SESSION.with_borrow_mut(|current| current.as_mut()?.app.asks_package());
    package.map_or(null_mut(), |package| {
        let (url, size, sum) = (&package.url, package.size, package.sum());
        text(env, &format!("{url}\n{size}\n{sum}"))
    })
}

#[no_mangle]
extern "system" fn Java_com_glitchcore_episode_Episode_packageArrived(
    _: Java,
    _: Java,
    bytes: i32,
) {
    SESSION.with_borrow_mut(|current| {
        if let Some(session) = current {
            session.app.package_arrived(bytes.max(0) as usize);
        }
    });
}

/// Скачана и проверена. `false` — не вышло: не скачалась, оказалась не той или не открылся установщик.
#[no_mangle]
extern "system" fn Java_com_glitchcore_episode_Episode_packageReady(_: Java, _: Java, done: u8) {
    SESSION.with_borrow_mut(|current| {
        if let Some(session) = current {
            session.app.package_ready(done != 0);
        }
    });
}

/// Нажали ли «Установить».
#[no_mangle]
extern "system" fn Java_com_glitchcore_episode_Episode_asksRestart(_: Java, _: Java) -> u8 {
    SESSION.with_borrow_mut(|current| {
        let asks = current
            .as_mut()
            .is_some_and(|session| session.app.asks_restart());
        asks.into()
    })
}

/// Игра снова на экране.
#[no_mangle]
extern "system" fn Java_com_glitchcore_episode_Episode_shown(_: Java, _: Java) {
    SESSION.with_borrow_mut(|current| {
        if let Some(session) = current {
            session.app.shown();
        }
    });
}

/// Что игра просит сделать с уведомлением: «ask», «hush» или «ring», а за ним по строке секунда Unix, название и
/// описание канала и сами слова. `null` — ничего.
#[no_mangle]
extern "system" fn Java_com_glitchcore_episode_Episode_asksBell(env: Java, _: Java) -> Java {
    let errand = SESSION.with_borrow_mut(|current| current.as_mut()?.app.asks_bell());
    match errand {
        None => null_mut(),
        Some(Errand::Ask) => text(env, "ask"),
        Some(Errand::Hush) => text(env, "hush"),
        Some(Errand::Ring { at, channel, words }) => {
            let [name, about] = channel;
            text(env, &format!("ring\n{at}\n{name}\n{about}\n{words}"))
        }
    }
}

/// Можно ли игре показывать уведомления.
#[no_mangle]
extern "system" fn Java_com_glitchcore_episode_Episode_bellAllowed(_: Java, _: Java, allowed: u8) {
    SESSION.with_borrow_mut(|current| {
        if let Some(session) = current {
            session.app.bell_allowed(allowed != 0);
        }
    });
}

/// Каким узором вздрогнуть мотору: миллисекунды и сила по очереди, через пробел. `null` — никаким.
#[no_mangle]
extern "system" fn Java_com_glitchcore_episode_Episode_asksBuzz(env: Java, _: Java) -> Java {
    let pulses = SESSION.with_borrow_mut(|current| current.as_mut()?.app.asks_buzz());
    pulses.map_or(null_mut(), |pulses| {
        let numbers = pulses.iter().map(|(ms, power)| format!("{ms} {power}"));
        text(env, &numbers.collect::<Vec<_>>().join(" "))
    })
}

/// Что сделать голосу телефона: «hush» — замолчать, «say» — сказать, а за ним по строке код языка, тон, громкость и
/// сами слова. `null` — ничего. Спрашивают, пока есть что.
#[no_mangle]
extern "system" fn Java_com_glitchcore_episode_Episode_asksVoice(env: Java, _: Java) -> Java {
    let order = SESSION.with_borrow_mut(|current| current.as_mut()?.app.asks_voice());
    match order {
        None => null_mut(),
        Some(Order::Hush) => text(env, "hush"),
        Some(Order::Say(Speech {
            text: words,
            lang,
            tone,
            loud,
        })) => text(env, &format!("say\n{lang}\n{tone}\n{loud}\n{words}")),
    }
}

/// Говорит ли голос сейчас и нашёлся ли в телефоне язык игрока.
#[no_mangle]
extern "system" fn Java_com_glitchcore_episode_Episode_hearVoice(
    _: Java,
    _: Java,
    busy: u8,
    missing: u8,
) {
    SESSION.with_borrow_mut(|current| {
        if let Some(session) = current {
            session.app.hear_voice(Report {
                is_busy: busy != 0,
                is_missing: missing != 0,
            });
        }
    });
}

#[no_mangle]
extern "system" fn Java_com_glitchcore_episode_Episode_pause(env: Java, _: Java) -> Java {
    SESSION.with_borrow_mut(|current| match current {
        Some(session) => match session.app.pause() {
            Ok(()) => null_mut(),
            Err(e) => text(env, &format!("Игра не записалась. {e}")),
        },
        None => text(env, "Сеанс игры не открыт"),
    })
}

#[no_mangle]
extern "system" fn Java_com_glitchcore_episode_Episode_summary(env: Java, _: Java) -> Java {
    SESSION.with_borrow(|current| match current {
        Some(session) => text(env, &session.app.summary()),
        None => null_mut(),
    })
}
