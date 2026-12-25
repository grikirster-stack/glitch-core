//! Чтение записей engine/tools/draw_recorder.gd: картинки и команды рисования игры.
use mur_glitch_core::{
    canvas::{Canvas, Draw, Rect},
    catalog::Rgba,
    pixels::Image,
};
use std::{fmt::Debug, rc::Rc};

pub struct Recording {
    data: Vec<u8>,
    at: usize,
    pub images: Vec<Rc<Image>>,
}

impl Recording {
    /// Файл — первый аргумент проверки.
    pub fn open() -> Self {
        let path = std::env::args_os().nth(1).expect("Укажите файл эталона");
        let data = std::fs::read(path).expect("Не удалось прочитать эталон");
        let mut recording = Self {
            data,
            at: 0,
            images: Vec::new(),
        };
        for _ in 0..recording.u16() {
            let (width, height) = (recording.u16().into(), recording.u16().into());
            let area = (width * height) as usize;
            let pixels = (0..area).map(|_| recording.bytes()).collect();
            recording.images.push(Rc::new(Image {
                width,
                height,
                pixels,
            }));
        }
        recording
    }

    pub fn bytes<const N: usize>(&mut self) -> [u8; N] {
        let next = self.at + N;
        let part = self.data.get(self.at..next).expect("эталон оборван");
        self.at = next;
        part.try_into().unwrap()
    }

    pub fn u8(&mut self) -> u8 {
        self.bytes::<1>()[0]
    }

    pub fn u16(&mut self) -> u16 {
        u16::from_le_bytes(self.bytes())
    }

    pub fn f32(&mut self) -> f32 {
        f32::from_le_bytes(self.bytes())
    }

    pub fn f64(&mut self) -> f64 {
        f64::from_le_bytes(self.bytes())
    }

    pub fn color(&mut self) -> Rgba {
        let [r, g, b, a] = std::array::from_fn(|_| self.f32());
        Rgba { r, g, b, a }
    }

    fn rect(&mut self) -> Rect {
        let [x, y, w, h] = std::array::from_fn(|_| self.f32());
        Rect::new(x, y, w, h)
    }

    /// Следующий рисунок игры сравнивает с нашим. Возвращает число команд.
    pub fn check(&mut self, actual: &Canvas, what: impl Debug) -> usize {
        let count = usize::from(self.u16());
        for i in 0..count.max(actual.list.len()) {
            let expected = (i < count).then(|| match self.u8() {
                0 => Draw::Rect(self.rect(), self.color()),
                _ => {
                    let number = usize::from(self.u16());
                    let image = self.images[number].clone();
                    let (to, from) = (self.rect(), self.rect());
                    Draw::Picture {
                        image,
                        to,
                        from,
                        tint: self.color(),
                    }
                }
            });
            let ours = actual.list.get(i);
            if expected.as_ref() != ours {
                let short = |draw: Option<&Draw>| match draw {
                    Some(Draw::Picture {
                        image,
                        to,
                        from,
                        tint,
                    }) => format!(
                        "картинка {}×{} из {from:?} в {to:?}, {tint:?}",
                        image.width, image.height
                    ),
                    draw => format!("{draw:?}"),
                };
                panic!(
                    "{what:?}\nкоманда {i} из {count}\n  Godot {}\n  Rust  {}",
                    short(expected.as_ref()),
                    short(ours)
                );
            }
        }
        count
    }

    pub fn finish(self) {
        assert_eq!(self.at, self.data.len(), "в конце эталона остались данные");
    }
}
