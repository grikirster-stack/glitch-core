//! Сверка рисунка котика и его тени с Godot по свежей выгрузке tools/cat_reference.gd.
use mur_glitch_core::{
    body::Space,
    canvas::{Canvas, Draw, Rect},
    cat::{self, Look, Mood, Outfit, Pose},
    catalog::{Catalog, Rgba},
    math::Vec2,
    shadow,
    terrain::{Biome, HEIGHT, WIDTH},
};

struct Input<'a>(&'a [u8]);

impl Input<'_> {
    fn bytes<const N: usize>(&mut self) -> [u8; N] {
        let (head, tail) = self.0.split_first_chunk().expect("эталон оборван");
        self.0 = tail;
        *head
    }

    fn u8(&mut self) -> u8 {
        self.bytes::<1>()[0]
    }

    fn u16(&mut self) -> u16 {
        u16::from_le_bytes(self.bytes())
    }

    fn f32(&mut self) -> f32 {
        f32::from_le_bytes(self.bytes())
    }

    fn f64(&mut self) -> f64 {
        f64::from_le_bytes(self.bytes())
    }

    fn color(&mut self) -> Rgba {
        Rgba::rgb(self.f32(), self.f32(), self.f32())
    }

    /// Прямоугольники, которые нарисовала игра.
    fn canvas(&mut self) -> Canvas {
        let list = (0..self.u16()).map(|_| {
            let rect = Rect::new(self.f32(), self.f32(), self.f32(), self.f32());
            let color = Rgba {
                a: 0.,
                ..self.color()
            };
            Draw::Rect(
                rect,
                Rgba {
                    a: self.f32(),
                    ..color
                },
            )
        });
        let mut canvas = Canvas::default();
        canvas.list.extend(list);
        canvas
    }
}

fn same(actual: &Canvas, expected: &Canvas, what: impl std::fmt::Debug) {
    let (left, right) = (&actual.list, &expected.list);
    let differ = (0..left.len().max(right.len())).find(|&i| left.get(i) != right.get(i));
    if let Some(i) = differ {
        panic!(
            "{what:?}\nкоманда {i} из {}\n  Godot {:?}\n  Rust  {:?}",
            right.len(),
            right.get(i),
            left.get(i)
        );
    }
}

fn main() {
    let path = std::env::args_os().nth(1).expect("Укажите файл cat.bin");
    let data = std::fs::read(path).expect("Не удалось прочитать эталон");
    let mut input = Input(&data);
    let mut canvas = Canvas::default();
    let mut commands = 0;

    let cats = input.u16();
    for _ in 0..cats {
        let look = Look(input.u16());
        let facing = if input.u8() == 1 { 1 } else { -1 };
        let [walk, breath, speed, hurt, share] = std::array::from_fn(|_| input.f64());
        let [air, work, crouch, apron] = std::array::from_fn(|_| input.u8() == 1);
        let (tint, apron_color) = (input.color(), input.color());
        let impostor = [None, Some(false), Some(true)][usize::from(input.u8())];
        let pose = Pose {
            facing,
            walk,
            breath,
            speed,
            air,
            work,
            crouch,
        };
        let mood = Mood {
            hurt,
            tint: (share > 0.).then_some((tint, share)),
            impostor,
        };
        let biome = usize::from(input.u8());
        let outfit = Outfit {
            apron: apron.then_some(apron_color),
            ..match biome {
                0 => Outfit::default(),
                k => Outfit::of(Biome::ALL[k - 1]),
            }
        };
        canvas.clear();
        cat::draw(&mut canvas, look, &pose, &mood, &outfit);
        same(&canvas, &input.canvas(), (look, pose, mood, outfit));
        commands += canvas.list.len();
    }

    let catalog = Catalog::new(Biome::Snow);
    let tiles = input.bytes::<{ WIDTH * HEIGHT }>();
    let space = Space {
        catalog: &catalog,
        tiles: &tiles,
    };
    let (mut dropped, shadows) = (0, input.u16());
    for _ in 0..shadows {
        let feet = Vec2 {
            x: input.f32(),
            y: input.f32(),
        };
        let grounded = input.u8() == 1;
        let width = f64::from(input.f32());
        canvas.clear();
        shadow::draw(&mut canvas, &space, feet, grounded, width);
        same(&canvas, &input.canvas(), (feet, grounded, width));
        dropped += usize::from(!canvas.list.is_empty());
    }
    assert!(input.0.is_empty(), "в конце эталона остались данные");
    println!(
        "Godot и Rust совпали. Котиков {cats}, команд рисования {commands}, теней {shadows}, из них видно {dropped}"
    );
}
