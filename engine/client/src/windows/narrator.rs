//! Голос Windows — SAPI 5: он есть в каждой системе, а русская Ирина стоит вместе с русским языком.

use super::{wide, Handle};
use mur_episode::narrator::{
    voice::{Speaker, Voice},
    Report, Speech,
};
use std::{
    ffi::c_void,
    mem::transmute_copy,
    ptr::{null, null_mut},
};

#[repr(C)]
struct Guid(u32, u16, u16, [u8; 8]);

/// Голос и список голосов: класс и таблица функций, `sapi.h`.
const VOICE: [Guid; 2] = [
    Guid(
        0x9674_9377,
        0x3391,
        0x11D2,
        [0x9E, 0xE3, 0x00, 0xC0, 0x4F, 0x79, 0x73, 0x96],
    ),
    Guid(
        0x6C44_DF74,
        0x72B9,
        0x4992,
        [0xA1, 0xEC, 0xEF, 0x99, 0x6E, 0x04, 0x22, 0xD4],
    ),
];
const SHELF: [Guid; 2] = [
    Guid(
        0xA910_187F,
        0x0C7A,
        0x45AC,
        [0x92, 0xCC, 0x59, 0xED, 0xAF, 0xB7, 0x7B, 0x53],
    ),
    Guid(
        0x2D3D_3845,
        0x39AF,
        0x4850,
        [0xBB, 0xF9, 0x40, 0xB4, 0x97, 0x80, 0x01, 0x1D],
    ),
];
/// Где Windows держит голоса: прежние и те, что ставят вместе с языком в «Параметрах».
const SHELVES: [&str; 2] = [
    r"HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Speech\Voices",
    r"HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Speech_OneCore\Voices",
];

/// Места функций в таблицах.
const RELEASE: usize = 2;
const NEXT: usize = 3;
const SET_ID: usize = 15;
const ENUM_TOKENS: usize = 18;
const SET_VOICE: usize = 18;
const SPEAK: usize = 20;
const SET_VOLUME: usize = 30;
const WAIT_UNTIL_DONE: usize = 32;

#[link(name = "ole32")]
extern "system" {
    fn CoInitializeEx(reserved: Handle, kind: u32) -> i32;
    fn CoCreateInstance(
        class: *const Guid,
        outer: Handle,
        context: u32,
        kind: *const Guid,
        object: *mut Handle,
    ) -> i32;
}

/// Объект COM: указатель на указатель на таблицу функций.
struct Object(Handle);

impl Object {
    unsafe fn new([class, kind]: &[Guid; 2]) -> Option<Self> {
        const ANY_SERVER: u32 = 1 | 4;
        let mut object = null_mut();
        let is_made = CoCreateInstance(class, null_mut(), ANY_SERVER, kind, &mut object) >= 0;
        (is_made && !object.is_null()).then_some(Self(object))
    }

    /// Функция под этим номером. Какой у неё вид, знает тот, кто зовёт.
    unsafe fn method<F: Copy>(&self, number: usize) -> F {
        let table = *self.0.cast::<*const *const c_void>();
        transmute_copy(&*table.add(number))
    }
}

impl Drop for Object {
    fn drop(&mut self) {
        unsafe {
            let release: extern "system" fn(Handle) -> u32 = self.method(RELEASE);
            release(self.0);
        }
    }
}

/// Голос на этом языке.
unsafe fn find(lang: &str) -> Option<Object> {
    let codes: &[&str] = match lang {
        "ru" => &["419"],
        "en" => &["409", "809"],
        "es" => &["C0A", "80A", "40A"],
        "pt" => &["416", "816"],
        "id" => &["421"],
        "tr" => &["41F"],
        _ => &[],
    };
    SHELVES.iter().find_map(|place| {
        let shelf = Object::new(&SHELF)?;
        let set: extern "system" fn(Handle, *const u16, i32) -> i32 = shelf.method(SET_ID);
        if set(shelf.0, wide(place).as_ptr(), 0) < 0 {
            return None;
        }
        codes.iter().find_map(|code| {
            type List = extern "system" fn(Handle, *const u16, *const u16, *mut Handle) -> i32;
            let list: List = shelf.method(ENUM_TOKENS);
            let (wanted, mut found) = (wide(&format!("Language={code}")), null_mut());
            if list(shelf.0, wanted.as_ptr(), null(), &mut found) < 0 || found.is_null() {
                return None;
            }
            let found = Object(found);
            let next: extern "system" fn(Handle, u32, *mut Handle, *mut u32) -> i32 =
                found.method(NEXT);
            let mut token = null_mut();
            next(found.0, 1, &mut token, null_mut());
            (!token.is_null()).then(|| Object(token))
        })
    })
}

/// Тот же текст, но на столько выше. Знаки разметки — не часть слов.
fn markup(text: &str, tone: i8) -> String {
    let text = text.replace('&', "&amp;").replace('<', "&lt;");
    format!("<pitch absmiddle=\"{tone}\">{text}</pitch>")
}

struct Sapi {
    voice: Object,
    /// На каком языке голос говорит сейчас. Пусто — такого языка у него нет.
    lang: &'static str,
}

impl Sapi {
    fn new() -> Option<Self> {
        unsafe {
            // Поток голоса живёт до конца игры, и закрывать за собой ему нечего.
            CoInitializeEx(null_mut(), 0);
            let voice = Object::new(&VOICE)?;
            Some(Self { voice, lang: "" })
        }
    }

    unsafe fn order(&self, text: &str, flags: u32) {
        const ASYNC: u32 = 1;
        let say: extern "system" fn(Handle, *const u16, u32, *mut u32) -> i32 =
            self.voice.method(SPEAK);
        // Колонок нет — слова пропадут, и голос сразу свободен.
        say(self.voice.0, wide(text).as_ptr(), flags | ASYNC, null_mut());
    }

    unsafe fn learn(&mut self, lang: &'static str) {
        let set: extern "system" fn(Handle, Handle) -> i32 = self.voice.method(SET_VOICE);
        let is_set = find(lang).is_some_and(|token| set(self.voice.0, token.0) >= 0);
        self.lang = if is_set { lang } else { "" };
    }
}

impl Speaker for Sapi {
    fn say(&mut self, speech: &Speech) {
        const IS_XML: u32 = 8;
        unsafe {
            if self.lang != speech.lang {
                self.learn(speech.lang);
            }
            if self.lang.is_empty() {
                return;
            }
            let set: extern "system" fn(Handle, u16) -> i32 = self.voice.method(SET_VOLUME);
            set(self.voice.0, speech.loud.into());
            self.order(&markup(&speech.text, speech.tone), IS_XML);
        }
    }

    fn hush(&mut self) {
        const PURGE: u32 = 2;
        unsafe { self.order("", PURGE) };
    }

    fn report(&mut self) -> Report {
        let wait: extern "system" fn(Handle, u32) -> i32 =
            unsafe { self.voice.method(WAIT_UNTIL_DONE) };
        Report {
            // Ноль — договорил, единица — ещё говорит.
            is_busy: wait(self.voice.0, 0) == 1,
            is_missing: self.lang.is_empty(),
        }
    }
}

pub fn start() -> Voice {
    Voice::start(Sapi::new)
}

#[cfg(test)]
mod tests {
    use super::*;
    use mur_episode::narrator::Order;
    use std::{
        sync::mpsc,
        thread,
        time::{Duration, Instant},
    };

    /// Память, в которую говорит голос: на сборочной машине колонок нет. И договаривает он так быстрее обычного.
    struct Tape(Object);

    // Память одна на все потоки: COM у нас без «квартир».
    unsafe impl Send for Tape {}

    impl Tape {
        unsafe fn new(voice: &Object) -> Self {
            const SET_OUTPUT: usize = 13;
            const MEMORY: [Guid; 2] = [
                Guid(
                    0x5FB7_EF7D,
                    0xDFF4,
                    0x468A,
                    [0xB6, 0xB7, 0x2F, 0xCB, 0xD1, 0x88, 0xF9, 0x94],
                ),
                Guid(0xC, 0, 0, [0xC0, 0, 0, 0, 0, 0, 0, 0x46]),
            ];
            let memory = Object::new(&MEMORY).unwrap();
            let set: extern "system" fn(Handle, Handle, i32) -> i32 = voice.method(SET_OUTPUT);
            assert!(set(voice.0, memory.0, 1) >= 0);
            Self(memory)
        }

        /// Сколько звука уже сказано, в байтах.
        fn len(&self) -> u64 {
            const STAT: usize = 12;
            const WITHOUT_NAME: u32 = 1;
            const SIZE: usize = 2;
            let mut about = [0_u64; 10];
            let stat: extern "system" fn(Handle, *mut u64, u32) -> i32 =
                unsafe { self.0.method(STAT) };
            assert!(stat(self.0 .0, about.as_mut_ptr(), WITHOUT_NAME) >= 0);
            about[SIZE]
        }
    }

    fn count(to: usize) -> String {
        (1..=to).map(|i| format!("Мяу {i}. ")).collect()
    }

    fn say(voice: &Voice, text: &str, lang: &'static str) {
        voice.obey(Order::Say(Speech {
            text: text.into(),
            lang,
            tone: 5,
            loud: 0,
        }));
    }

    /// Ждёт этого: на занятом компьютере одна только подготовка голоса занимает полминуты.
    fn until(is_so: impl Fn() -> bool) {
        let from = Instant::now();
        while !is_so() {
            assert!(from.elapsed() < Duration::from_secs(180), "голос застыл");
            thread::sleep(Duration::from_millis(5));
        }
    }

    /// Голос настоящий. Какие языки он знает, решает система: на сборочной машине русского может и не быть.
    /// Меряется не время, а сказанное: машина бывает занята.
    #[test]
    fn the_voice_of_windows_speaks_waits_and_falls_silent() {
        let (give, take) = mpsc::channel();
        let voice = Voice::start(move || {
            let sapi = Sapi::new()?;
            give.send(unsafe { Tape::new(&sapi.voice) }).unwrap();
            Some(sapi)
        });
        let tape = take.recv().unwrap();
        assert_eq!(voice.report(), Report::default());
        // Сколько звука добавила эта просьба. `None` — такого языка голос не знает.
        let spoken = |text: &str, lang| {
            let before = tape.len();
            say(&voice, text, lang);
            until(|| !voice.report().is_busy);
            (!voice.report().is_missing).then(|| tape.len() - before)
        };
        assert_eq!(spoken("nuqneH", "tlh"), None);
        let known = ["ru", "en"]
            .into_iter()
            .find_map(|lang| Some((lang, spoken("7 & 5 <", lang)?)));
        println!("голос: {known:?}");
        let Some((lang, short)) = known else { return };
        let long = spoken(&count(40), lang).unwrap();
        println!("{short} байт, {long} байт");
        assert!(short > 0 && long > short * 5);

        let before = tape.len();
        say(&voice, &count(4000), lang);
        until(|| tape.len() > before);
        assert!(voice.report().is_busy);
        voice.obey(Order::Hush);
        until(|| !voice.report().is_busy);
        let said = tape.len() - before;
        println!("замолк на {said} байтах");
        assert!(said < long * 50, "на полуслове");
    }

    #[test]
    fn signs_of_markup_are_not_words() {
        assert_eq!(
            markup("5 < 7 & мяу", -3),
            "<pitch absmiddle=\"-3\">5 &lt; 7 &amp; мяу</pitch>"
        );
    }
}
