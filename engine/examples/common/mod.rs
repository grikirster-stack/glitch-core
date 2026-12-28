//! Чтение записей engine/tools/draw_recorder.gd: картинки и команды рисования игры.
// Каждая проверка берёт отсюда своё.
#![allow(dead_code)]

use mur_glitch_core::{
    canvas::{Canvas, Draw, Rect},
    catalog::Rgba,
    godot::Variant,
    math::Vec2,
    pixels::Image,
};
use std::{fmt::Debug, rc::Rc};

pub struct Recording {
    data: Vec<u8>,
    at: usize,
    pub images: Vec<Rc<Image>>,
    /// На столько точек могут разойтись углы повёрнутых фигур, точки дуги и места искр: синус у Godot
    /// свой.
    pub slack: f32,
}

impl Recording {
    /// Файл — первый аргумент проверки.
    pub fn open() -> Self {
        let path = std::env::args_os().nth(1).expect("Укажите файл эталона");
        Self::read(std::fs::read(path).expect("Не удалось прочитать эталон"))
    }

    /// Запись внутри другой выгрузки (`pack` в инструменте).
    pub fn read(data: Vec<u8>) -> Self {
        let mut recording = Self {
            data,
            at: 0,
            images: Vec::new(),
            slack: 0.,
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

    pub fn i32(&mut self) -> i32 {
        i32::from_le_bytes(self.bytes())
    }

    pub fn f32(&mut self) -> f32 {
        f32::from_le_bytes(self.bytes())
    }

    pub fn f64(&mut self) -> f64 {
        f64::from_le_bytes(self.bytes())
    }

    /// `put_utf8_string`: длина и байты.
    pub fn text(&mut self) -> String {
        String::from_utf8(self.block().to_vec()).unwrap()
    }

    /// `put_var`: длина и байты.
    pub fn variant(&mut self) -> Variant {
        Variant::decode(self.block()).unwrap()
    }

    fn block(&mut self) -> &[u8] {
        let length = u32::from_le_bytes(self.bytes()) as usize;
        self.at += length;
        &self.data[self.at - length..self.at]
    }

    pub fn color(&mut self) -> Rgba {
        let [r, g, b, a] = std::array::from_fn(|_| self.f32());
        Rgba { r, g, b, a }
    }

    fn point(&mut self) -> Vec2 {
        let [x, y] = std::array::from_fn(|_| self.f32());
        Vec2 { x, y }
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
                1 => {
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
                2 => Draw::Line {
                    from: self.point(),
                    to: self.point(),
                    width: self.f32(),
                    color: self.color(),
                },
                3 => Draw::Circle {
                    center: self.point(),
                    radius: self.f32(),
                    color: self.color(),
                },
                4 => Draw::Triangle(std::array::from_fn(|_| self.point()), self.color()),
                5 => {
                    let count = self.u16();
                    let points = (0..count).map(|_| self.point()).collect();
                    Draw::Blob(points, self.color())
                }
                6 => {
                    let number = usize::from(self.u16());
                    Draw::Turned {
                        image: self.images[number].clone(),
                        corners: std::array::from_fn(|_| self.point()),
                        from: self.rect(),
                        tint: self.color(),
                    }
                }
                7 => Draw::Cone(std::array::from_fn(|_| self.point()), self.color()),
                other => panic!("незнакомая команда {other}"),
            });
            let ours = actual.list.get(i);
            let slack = f64::from(self.slack);
            let are_near = |theirs: &[Vec2], ours: &[Vec2]| {
                let mut gaps = theirs.iter().zip(ours).map(|(a, b)| a.distance_to(*b));
                theirs.len() == ours.len() && gaps.all(|gap| gap <= slack)
            };
            let is_near = match (&expected, ours) {
                (Some(Draw::Triangle(theirs, ink)), Some(Draw::Triangle(ours, color)))
                | (Some(Draw::Cone(theirs, ink)), Some(Draw::Cone(ours, color))) => {
                    ink == color && are_near(theirs, ours)
                }
                (Some(Draw::Blob(theirs, ink)), Some(Draw::Blob(ours, color))) => {
                    ink == color && are_near(theirs, ours)
                }
                (Some(theirs @ Draw::Turned { corners, .. }), Some(ours @ Draw::Turned { .. })) => {
                    let mut moved = ours.clone();
                    if let Draw::Turned { corners: ours, .. } = &mut moved {
                        if are_near(corners, ours) {
                            *ours = *corners;
                        }
                    }
                    *theirs == moved
                }
                (Some(theirs @ Draw::Picture { to, .. }), Some(ours @ Draw::Picture { .. })) => {
                    let corners = |rect: Rect| {
                        let (x, y) = (rect.right(), rect.bottom());
                        [
                            Vec2 {
                                x: rect.x,
                                y: rect.y,
                            },
                            Vec2 { x, y },
                        ]
                    };
                    let mut moved = ours.clone();
                    if let Draw::Picture { to: ours, .. } = &mut moved {
                        if are_near(&corners(*to), &corners(*ours)) {
                            *ours = *to;
                        }
                    }
                    *theirs == moved
                }
                (
                    Some(
                        theirs @ Draw::Line {
                            from,
                            to,
                            width: thick,
                            ..
                        },
                    ),
                    Some(ours @ Draw::Line { .. }),
                ) => {
                    let mut moved = ours.clone();
                    if let Draw::Line {
                        from: a,
                        to: b,
                        width,
                        ..
                    } = &mut moved
                    {
                        let is_close = a.distance_to(*from).max(b.distance_to(*to)) <= slack;
                        if is_close && (*width - thick).abs() <= self.slack {
                            (*a, *b, *width) = (*from, *to, *thick);
                        }
                    }
                    *theirs == moved
                }
                (
                    Some(Draw::Circle {
                        center,
                        radius,
                        color,
                    }),
                    Some(Draw::Circle {
                        center: at,
                        radius: r,
                        color: ink,
                    }),
                ) => {
                    let is_near = center.distance_to(*at) <= slack;
                    color == ink && is_near && (radius - r).abs() <= self.slack
                }
                (Some(Draw::Rect(theirs, ink)), Some(Draw::Rect(ours, color))) => {
                    let corner = |rect: &Rect| Vec2 {
                        x: rect.x,
                        y: rect.y,
                    };
                    let is_near = |a: f32, b: f32| (a - b).abs() <= self.slack;
                    let is_same = is_near(ours.w, theirs.w) && is_near(ours.h, theirs.h);
                    let is_same = is_same && color == ink;
                    is_same && corner(theirs).distance_to(corner(ours)) <= slack
                }
                _ => false,
            };
            if expected.as_ref() != ours && !is_near {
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
                let mut words = format!(
                    "{what:?}\nкоманда {i} из {count}\n  Godot {}\n  Rust  {}",
                    short(expected.as_ref()),
                    short(ours)
                );
                if let (
                    Some(Draw::Picture { image: a, .. }),
                    Some(Draw::Picture { image: b, .. }),
                ) = (&expected, ours)
                {
                    let gap = a.pixels.iter().zip(&b.pixels).position(|(a, b)| a != b);
                    if let Some(gap) = gap.filter(|_| a.width == b.width) {
                        let (x, y) = (gap as i32 % a.width, gap as i32 / a.width);
                        words += &format!(
                            "\n  точка {x}, {y}: {:?} и {:?}",
                            a.pixels[gap], b.pixels[gap]
                        );
                    }
                }
                panic!("{words}");
            }
        }
        count
    }

    /// Всё ли уже прочитали.
    pub fn is_over(&self) -> bool {
        self.at == self.data.len()
    }

    pub fn finish(self) {
        assert_eq!(self.at, self.data.len(), "в конце эталона остались данные");
    }
}
