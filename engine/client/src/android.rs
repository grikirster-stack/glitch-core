//! Адаптер Android. Все вызовы приходят с потока интерфейса одной Activity.
use super::{App, HEIGHT, WIDTH};
use std::cell::RefCell;
use std::ffi::c_void;
use std::path::Path;
use std::ptr::null_mut;

type Java = *mut c_void;
extern "C" {
    fn mur_copy_path(env: Java, path: Java, buf: *mut u8, capacity: i32) -> i32;
    fn mur_text(env: Java, text: *const u16, len: i32) -> Java;
    fn mur_pixels(env: Java, dst: Java, pixels: *const u32, len: i32);
}

struct Session {
    app: App,
    pixels: Vec<u32>,
}

thread_local! {
    static SESSION: RefCell<Option<Session>> = const { RefCell::new(None) };
}

fn text(env: Java, message: &str) -> Java {
    let utf16: Vec<_> = message.encode_utf16().collect();
    // JVM сразу копирует переданные кодовые единицы в локальную строку.
    unsafe { mur_text(env, utf16.as_ptr(), utf16.len() as i32) }
}

#[no_mangle]
extern "system" fn Java_com_glitchcore_episode_Episode_open(
    env: Java,
    _: Java,
    path: Java,
) -> Java {
    let mut buf = [0; 4096];
    // Java передаёт массив байтов UTF-8. C проверяет размер до копирования.
    let len = unsafe { mur_copy_path(env, path, buf.as_mut_ptr(), buf.len() as i32) };
    if len < 0 {
        return null_mut(); // Исключение уже поднято в JVM.
    }
    if len == 0 {
        return text(env, "Некорректный путь к сохранению");
    }
    let Ok(dir) = std::str::from_utf8(&buf[..len as usize]) else {
        return text(env, "Некорректная кодировка пути");
    };
    match App::open(Path::new(dir)) {
        Ok(app) => {
            SESSION.set(Some(Session {
                app,
                pixels: vec![0; WIDTH * HEIGHT],
            }));
            null_mut()
        }
        Err(e) => text(env, &format!("Не удалось открыть эпизод. {e}")),
    }
}

#[no_mangle]
extern "system" fn Java_com_glitchcore_episode_Episode_frame(
    env: Java,
    _: Java,
    elapsed_ms: i32,
    pixels: Java,
) {
    SESSION.with_borrow_mut(|current| {
        if let Some(session) = current {
            session.app.advance(elapsed_ms.max(0) as u32);
            session.app.render(&mut session.pixels);
            let data = &session.pixels;
            // JNI копирует весь кадр сразу и проверяет границы массива назначения.
            unsafe { mur_pixels(env, pixels, data.as_ptr(), data.len() as i32) };
        }
    });
}

#[no_mangle]
extern "system" fn Java_com_glitchcore_episode_Episode_pointer(
    _: Java,
    _: Java,
    id: i32,
    x: i32,
    y: i32,
    down: u8,
) {
    SESSION.with_borrow_mut(|current| {
        if let Some(session) = current {
            session.app.pointer(id, x, y, down != 0);
        }
    });
}

#[no_mangle]
extern "system" fn Java_com_glitchcore_episode_Episode_pause(env: Java, _: Java) -> Java {
    SESSION.with_borrow_mut(|current| match current {
        Some(session) => match session.app.pause() {
            Ok(()) => null_mut(),
            Err(e) => text(env, &format!("Не удалось сохранить эпизод. {e}")),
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
