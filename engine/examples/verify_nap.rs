//! Сверка рисунка котика со всем, что при нём, ночных птиц и клякс «Плюха» с Godot по свежей
//! выгрузке tools/nap_reference.gd.
mod common;

use common::Recording;
use mur_glitch_core::{
    bird::{self, Plumage},
    canvas::Canvas,
    cat::{Look, Mood, Outfit, Pose},
    catalog::{Catalog, Item, Rgba},
    elytra::Elytra,
    hero::Hero,
    math::Vec2,
    nap::{self, Doze, Kit},
    props::Net,
    skis::{Ride, Stand},
    splash::{draw_blob, Blot},
    terrain::Biome,
};

/// Углы повёрнутого рисунка считаются с точностью f32.
const SLACK: f32 = 0.0001;

fn main() {
    let mut recording = Recording::open();
    recording.slack = SLACK;
    let mut canvas = Canvas::default();
    let catalog = Catalog::new(Biome::Snow);
    let (mut commands, mut rides, mut flights) = (0, 0, 0);
    let count = recording.u16();
    for _ in 0..count {
        let outfit = Outfit::of(Biome::ALL[usize::from(recording.u8())]);
        let look = Look(recording.u16());
        let [right, tired, sleeps, air, on_ground] = std::array::from_fn(|_| recording.u8() == 1);
        let [walk, breath, speed, hurt, lie, roof, sink] = std::array::from_fn(|_| recording.f64());
        let gear = Item(recording.u16()).ski_gear();
        let down = i32::from(recording.u8()) - 1;
        let trick = recording.f64();
        let (wings, pitch) = (recording.u8(), recording.f64());
        let wings = match wings {
            0 => None,
            1 => Some(Elytra::Folded),
            _ => Some(Elytra::Open(pitch)),
        };
        flights += usize::from(wings.is_some());
        let mut hero = Hero::new(Vec2::default());
        let held = Item(recording.u16());
        hero.claws = recording.f64();
        let net = Net::of(&hero, held);
        let floats = recording.u8() == 1;
        let facing = if right { 1 } else { -1 };
        let stand = Stand {
            gear,
            facing,
            on_ground,
            down,
            roof: if on_ground { roof } else { 0.0 },
            sink: sink.round(),
            trick: (trick > 0.0).then_some(trick),
        };
        let ride = Ride::new(&stand, &catalog);
        rides += usize::from(gear.is_some() && lie == 0.0);
        let pose = Pose {
            facing,
            walk,
            breath,
            speed,
            air,
            work: false,
            crouch: false,
            stance: if lie > 0.0 {
                Default::default()
            } else {
                ride.stance
            },
        };
        let mood = Mood {
            hurt,
            ..Mood::default()
        };
        let doze = Doze { lie, sleeps, tired };
        let on_slope = ride.has_own_shadow() && lie == 0.0;
        let shadow = if on_slope { 0.0 } else { doze.shadow() };
        assert_eq!(shadow, f64::from(recording.f32()), "{doze:?} {stand:?}");
        canvas.clear();
        let drawing = (&pose, &mood, &outfit);
        let kit = Kit {
            ride,
            wings,
            net,
            floats,
        };
        nap::draw(&mut canvas, Vec2::default(), (&doze, &kit), look, drawing);
        commands += recording.check(&canvas, (doze, stand, kit, look, drawing));
    }
    let birds = check_birds(&mut recording);
    let blots = check_blots(&mut recording);
    recording.finish();
    println!(
        "Godot и Rust совпали. Котиков {count}, из них едут {rides}, с элитрами {flights}, птиц \
         {birds}, клякс {blots}, команд рисования {commands}"
    );
}

fn check_birds(recording: &mut Recording) -> u16 {
    let count = recording.u16();
    let mut canvas = Canvas::default();
    for _ in 0..count {
        let [land, kind, right, hurt, dives, zoom] = recording.bytes();
        let (land, coat) = (Biome::ALL[usize::from(land)], Look(recording.u16()).fur());
        let plumage = match kind {
            0 => Plumage::of(land),
            1 => Plumage::of_cat(land, coat),
            _ => Plumage::shade(land, Rgba::rgb(0., 0., 0.).alpha(0.55)),
        };
        let pose = bird::Pose {
            facing: if right == 1 { 1 } else { -1 },
            flap: recording.f64(),
            dives: dives == 1,
            hurt: hurt == 1,
        };
        let [x, y] = std::array::from_fn(|_| recording.f32());
        canvas.clear();
        plumage.draw(&mut canvas, Vec2 { x, y }, &pose, zoom.into());
        recording.check(&canvas, (land, plumage, pose, zoom));
    }
    count
}

fn check_blots(recording: &mut Recording) -> u16 {
    let count = recording.u16();
    let mut canvas = Canvas::default();
    for _ in 0..count {
        let on_ground = recording.u8() == 0;
        let number = recording.u16().into();
        let [angle, size, age] = std::array::from_fn(|_| recording.f64());
        let [drop, at, hit] = std::array::from_fn(|_| {
            let [x, y] = std::array::from_fn(|_| recording.f32());
            Vec2 { x, y }
        });
        let blot = Blot {
            at,
            angle,
            size,
            number,
            age,
            on_ground,
            hit,
        };
        canvas.clear();
        draw_blob(&mut canvas, drop);
        blot.draw(&mut canvas);
        recording.check(&canvas, blot);
    }
    count
}
