//! Живые кнопки атласа. Где что стоит, знает только рисунок страницы, поэтому он и запоминает кнопки, а нажатая
//! светится поверх готовой страницы — так же, как в окнах игры.
use super::Pointer;
use crate::{render::Canvas, title::Rect};
use std::cell::RefCell;

/// За столько миллисекунд отпущенная кнопка гаснет.
const FADES: u32 = 350;

#[derive(Default)]
pub(crate) struct Lights {
    /// Кнопки последнего кадра, верхние — последние.
    drawn: RefCell<Vec<Rect>>,
    pressed: Option<Pressed>,
}

#[derive(Clone, Copy)]
struct Pressed {
    at: (i32, i32),
    /// Кнопка под этой точкой. У клавиш с буквами своя разметка, и здесь их нет.
    area: Option<Rect>,
    /// Сколько миллисекунд назад палец убрали.
    age: u32,
}

impl Pointer<'_> {
    pub(crate) fn over(self, rect: impl Into<Rect>) -> bool {
        let rect = rect.into();
        self.lights.drawn.borrow_mut().push(rect);
        self.at.is_some_and(|at| holds(rect, at))
    }

    /// Страница закрыла всё, что нарисовано под ней.
    pub(super) fn cover(self) {
        self.lights.drawn.borrow_mut().clear();
    }
}

pub(super) fn holds((x, y, wide, tall): Rect, (u, v): (i32, i32)) -> bool {
    (x..x + wide).contains(&u) && (y..y + tall).contains(&v)
}

impl Lights {
    /// Верхняя кнопка последнего кадра в этой точке страницы.
    pub fn button(&self, at: (i32, i32)) -> Option<Rect> {
        let drawn = self.drawn.borrow();
        drawn.iter().rev().copied().find(|&area| holds(area, at))
    }

    /// Нажали мышью или пальцем в этой точке страницы.
    pub fn press(&mut self, at: (i32, i32)) {
        let area = self.button(at);
        self.pressed = Some(Pressed { at, area, age: 0 });
    }

    /// Прошло столько миллисекунд. `is_held` — палец ещё на экране.
    pub fn step(&mut self, elapsed: u32, is_held: bool) {
        self.pressed.take_if(|pressed| {
            if !is_held {
                pressed.age += elapsed;
            }
            pressed.age >= FADES
        });
    }

    /// Страница закрылась: светиться больше нечему.
    pub fn put_out(&mut self) {
        self.pressed = None;
    }

    /// Точка, в которую нажали, пока она светится.
    pub(super) fn at(&self) -> Option<(i32, i32)> {
        self.pressed.map(|pressed| pressed.at)
    }

    /// Начать страницу заново: свои кнопки она сейчас назовёт сама.
    pub fn forget(&self) {
        self.drawn.borrow_mut().clear();
    }

    /// Зажечь нажатую. Её место могла занять другая страница, тогда светиться нечему.
    pub fn draw(&self, canvas: &mut Canvas<'_>) {
        let Some(Pressed {
            area: Some(area),
            age,
            ..
        }) = self.pressed
        else {
            return;
        };
        if self.drawn.borrow().contains(&area) {
            canvas.shine(area, 1. - age as f32 / FADES as f32);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{atlas::key_area, Action, App, Device, HEIGHT, WIDTH};

    /// Край кнопки и её угол, куда рисунок не заходит.
    fn seen(app: &App, (x, y, wide, tall): Rect) -> [u32; 2] {
        let mut dots = vec![0; WIDTH * HEIGHT];
        app.render(&mut dots);
        let dot = |x: i32, y: i32| dots[y as usize * WIDTH + x as usize];
        [dot(x + wide / 2, y + tall - 1), dot(x + 4, y + tall - 4)]
    }

    #[test]
    fn a_key_of_the_world_page_shines_under_the_finger_and_then_fades() {
        let dir = std::env::temp_dir().join(format!("mur-lights-{}", std::process::id()));
        let mut app = App::open(&dir).unwrap().with_device(Device::Touch);
        app.key(Action::Atlas, true);
        app.key(Action::Atlas, false);
        let next = key_area(98, 325);
        for area in [next, super::super::PLAY] {
            let at = (area.0 + area.2 / 2, area.1 + area.3 / 2);
            let before = seen(&app, area);
            app.pointer(0, at.0, at.1, true);
            let held = seen(&app, area);
            assert!(held[0] != before[0] && held[1] != before[1]);
            app.advance(1000);
            assert_eq!(seen(&app, area), held, "палец ещё на кнопке");
            if area != next {
                break;
            }
            app.pointer(0, at.0, at.1, false);
            app.advance(FADES / 2);
            let fading = seen(&app, area);
            assert!(fading[0] != held[0] && fading[0] != before[0]);
            app.advance(FADES);
            assert_eq!(seen(&app, area), before);
        }
        // «Играть» отпустили мимо: в мир не зашли, и кнопка погасла.
        app.pointer(0, 320, 180, false);
        app.advance(FADES);
        assert!(app.page.is_some() && app.lights.pressed.is_none());

        // Нажатая открыла другую страницу: её места там нет, и светиться нечему.
        let marks = (super::super::marks::LEFT, 36, 84, 46);
        app.pointer(0, marks.0 + 40, 60, true);
        assert!(app.marks.open() && app.lights.pressed.unwrap().area == Some(marks));
        let shown = seen(&app, marks);
        app.lights.put_out();
        assert_eq!(seen(&app, marks), shown);
        std::fs::remove_dir_all(dir).unwrap();
    }
}
