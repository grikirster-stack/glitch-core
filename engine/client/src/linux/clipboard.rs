//! Буфер обмена: туда уходят код и файл мира для друга, оттуда приходит письмо с кодом. В X11 хранилища нет: пока игра
//! открыта, она сама отдаёт скопированное каждому, кто вставляет.
use super::x11::{Display, Id, Request, ATOM, STRING};
use std::{io, os::unix::ffi::OsStrExt, path::Path};

/// Письмо с кодом длиннее не бывает, а скопировать могли и целую книгу.
const LONGEST: usize = 40_000;

pub struct Clipboard {
    selection: Id,
    utf8: Id,
    targets: Id,
    /// Сюда чужая программа кладёт то, что скопировали у неё.
    place: Id,
    words: Id,
    files: Id,
    /// Так файлы копируют и вставляют «Файлы» GNOME и их родня.
    marked_files: Id,
    /// Наше: в каком виде и байты.
    ours: Vec<(Id, Vec<u8>)>,
}

/// Путь к файлу ссылкой: всё, кроме простых знаков, — в процентах.
fn link(path: &Path) -> String {
    let mut link = String::from("file://");
    for &byte in path.as_os_str().as_bytes() {
        if byte.is_ascii_alphanumeric() || b"/-_.~".contains(&byte) {
            link.push(char::from(byte));
        } else {
            link += &format!("%{byte:02X}");
        }
    }
    link
}

impl Clipboard {
    pub fn new(display: &mut Display) -> io::Result<Self> {
        Ok(Self {
            selection: display.atom("CLIPBOARD")?,
            utf8: display.atom("UTF8_STRING")?,
            targets: display.atom("TARGETS")?,
            place: display.atom("MUR_GLITCH_PASTE")?,
            words: display.atom("text/plain;charset=utf-8")?,
            files: display.atom("text/uri-list")?,
            marked_files: display.atom("x-special/gnome-copied-files")?,
            ours: Vec::new(),
        })
    }

    /// Скопированные слова. Пусто, если там не слова.
    pub fn read(&self, display: &mut Display) -> io::Result<String> {
        let is_words = |(kind, _): &&(Id, Vec<u8>)| *kind == self.utf8;
        if !self.ours.is_empty() {
            let ours = self.ours.iter().find(is_words);
            return Ok(ours
                .map(|(_, bytes)| String::from_utf8_lossy(bytes).into())
                .unwrap_or_default());
        }
        for kind in [self.utf8, STRING] {
            if display.ask(self.selection, kind, self.place)? {
                let (got, bytes) = display.take(self.place, LONGEST)?;
                if got == self.utf8 {
                    return Ok(String::from_utf8_lossy(&bytes).into());
                }
                if got == STRING {
                    // Старые программы пишут латиницей, байт — буква.
                    return Ok(bytes.into_iter().map(char::from).collect());
                }
            }
        }
        Ok(String::new())
    }

    /// Скопировать слова. `false` — не вышло.
    pub fn write(&mut self, display: &mut Display, text: &str) -> io::Result<bool> {
        let bytes = text.as_bytes().to_vec();
        self.ours = vec![(self.utf8, bytes.clone()), (self.words, bytes)];
        self.own(display)
    }

    /// Скопировать файл, как это делает «Файлы».
    pub fn write_file(&mut self, display: &mut Display, path: &Path) -> io::Result<bool> {
        let link = link(path);
        self.ours = vec![
            (self.files, format!("{link}\r\n").into_bytes()),
            (self.marked_files, format!("copy\n{link}").into_bytes()),
            (self.utf8, path.as_os_str().as_bytes().to_vec()),
        ];
        self.own(display)
    }

    fn own(&mut self, display: &mut Display) -> io::Result<bool> {
        let done = display.own(self.selection)?;
        if !done {
            self.lose();
        }
        Ok(done)
    }

    /// Скопировали в другой программе: наше больше никому не нужно.
    pub fn lose(&mut self) {
        self.ours.clear();
    }

    /// Отдать скопированное тому, кто вставляет.
    pub fn give(&self, display: &mut Display, request: &Request) -> io::Result<()> {
        // Совсем старые программы не говорят, куда положить: тогда место зовётся так же, как вид.
        let property = if request.property == 0 {
            request.target
        } else {
            request.property
        };
        let ours = self.ours.iter().find(|(kind, _)| *kind == request.target);
        let done = if request.selection != self.selection {
            false
        } else if request.target == self.targets {
            let kinds = self.ours.iter().map(|(kind, _)| *kind);
            let kinds: Vec<Id> = [self.targets].into_iter().chain(kinds).collect();
            display.put_words(request.window, property, ATOM, &kinds)?;
            true
        } else if let Some((kind, bytes)) = ours {
            display.put(request.window, property, *kind, bytes)?;
            true
        } else {
            false
        };
        display.answer(request, if done { property } else { 0 })
    }
}

#[test]
fn a_path_becomes_a_link_other_programs_open() {
    let path = Path::new("/home/кот/Мой мир 1.mgw");
    assert_eq!(
        link(path),
        "file:///home/%D0%BA%D0%BE%D1%82/%D0%9C%D0%BE%D0%B9%20%D0%BC%D0%B8%D1%80%201.mgw"
    );
}
