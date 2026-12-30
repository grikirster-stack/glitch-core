//! Сверка горных коз и странных существ со свежей выгрузкой tools/strange_reference.gd: те же миры и тот же
//! котик, а козы скачут, пыхтуны вылезают, надувашки растут и плывут кадр за кадром. Сходятся числа, звуки,
//! случай и рисунок.
mod common;

use common::Recording;
use mur_glitch_core::{
    canvas::Canvas,
    goats::Goats,
    godot::Variant,
    legacy_save::LegacySave,
    math::Vec2,
    skills::Skills,
    strange::Strange,
    world::{GameWorld, Player},
};

const DRAW_EVERY: usize = 9;
/// Первый мир получает этот случай, каждый следующий — на единицу больше.
const LUCK: i64 = 700;

fn main() {
    let mut recording = Recording::open();
    // Лежачую надувашку Godot поворачивает своим синусом.
    recording.slack = 2e-3;
    let (scenes, steps) = (recording.u16().into(), recording.u16().into());
    let (mut commands, mut goat_steps, mut being_steps, mut bleats) = (0, 0, 0, 0);
    for scene in 0..scenes {
        let mut world = open(&recording.variant());
        let mut strange = Strange::new(LUCK + scene as i64);
        let mut goats = Goats::new(&world);
        for step in 0..steps {
            let what = format!("мир {scene}, {}, кадр {step}", world.land.biome.id());
            let hero = Vec2::new(recording.f64(), recording.f64());
            world.hero.position = hero;
            for _ in 0..recording.u8() {
                obey(&mut world, &mut strange, &recording.variant());
            }
            let dt = recording.f64();
            strange.step(&world, Some(hero), dt);
            let cues = goats.step(&world, Some(hero), dt);

            let herd = usize::from(recording.u16());
            assert_eq!(herd, goats.list.len(), "{what}, коз");
            for goat in &goats.list {
                same(&mut recording, goat.numbers(), &what);
            }
            let luck = i64::from_le_bytes(recording.bytes());
            assert_eq!(luck, goats.luck(), "{what}, случай коз");
            assert_eq!(usize::from(recording.u8()), cues.len(), "{what}, «Мее-у!»");
            let count = usize::from(recording.u16());
            assert_eq!(count, strange.beings.len(), "{what}, существ");
            for being in &strange.beings {
                same(&mut recording, being.numbers(), &what);
            }
            let luck = (i64::from_le_bytes(recording.bytes()), recording.f64());
            assert_eq!(luck, strange.luck(), "{what}, случай существ");
            (goat_steps, being_steps) = (goat_steps + herd, being_steps + count);
            bleats += cues.len();
            if step % DRAW_EVERY == scene % DRAW_EVERY {
                commands += draw(&mut recording, &goats, &strange, &what);
            }
        }
    }
    recording.finish();
    println!(
        "Козы и странные существа Godot и Rust совпали: миров {scenes} по {steps} кадров, ходов коз \
         {goat_steps}, заблеяли {bleats} раз, ходов существ {being_steps}, команд рисунка {commands}"
    );
}

fn open(file: &Variant) -> GameWorld {
    let save = LegacySave::read(file.as_bytes().unwrap()).expect("файл читается");
    let player = Player {
        hotbar: 10,
        skills: Skills::default(),
        auto_step: false,
    };
    let mut world = GameWorld::open(save, player).expect("мир открывается");
    world.bell_only = true;
    world.clock.time = 0.3;
    world.hero.indoors = false;
    world
}

/// Что инструмент сделал с миром перед кадром, `_orders` в нём.
fn obey(world: &mut GameWorld, strange: &mut Strange, order: &Variant) {
    let order = order.as_array().unwrap();
    let int = |i: usize| order[i].as_int().unwrap() as i32;
    match order[0].as_str().unwrap() {
        "clock" => world.clock.time = order[1].as_float().unwrap(),
        "inside" => world.hero.indoors = order[1] == true.into(),
        "tile" => world.set_tile(int(1), int(2), int(3) as u8),
        "hurry" => strange.hurry(),
        name => panic!("что такое {name}"),
    }
}

fn same<const N: usize>(recording: &mut Recording, ours: [f64; N], what: &str) {
    let theirs = std::array::from_fn(|_| recording.f64());
    assert_eq!(theirs, ours, "{what}");
}

/// Козы, те, кто ещё в земле, и остальные — три рисунка.
fn draw(recording: &mut Recording, goats: &Goats, strange: &Strange, what: &str) -> usize {
    let mut canvas = Canvas::default();
    for goat in &goats.list {
        canvas.move_to(goat.at());
        goat.draw(&mut canvas);
    }
    let herd = recording.check(&canvas, format!("{what}, козы"));
    canvas.clear();
    strange.draw_under(&mut canvas);
    let under = recording.check(&canvas, format!("{what}, в земле"));
    canvas.clear();
    strange.draw(&mut canvas);
    herd + under + recording.check(&canvas, format!("{what}, существа"))
}
