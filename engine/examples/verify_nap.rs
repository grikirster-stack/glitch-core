//! Сверка рисунка котика со всем, что при нём, ночных птиц, клякс «Плюха» и зверей из котла с Godot по
//! свежей выгрузке tools/nap_reference.gd.
mod common;

use common::Recording;
use mur_glitch_core::{
    beast::{Beast, Stance},
    bird::{self, Plumage},
    canvas::Canvas,
    cat::{self, Look, Mood, Outfit, Pose},
    catalog::{
        balance::{BALL_CAT_BOUNCE_MAX, CLAW_PICKS},
        Catalog, Form, Item, Rgba,
    },
    dig::Dig,
    elytra::Elytra,
    hero::{ball::SQUASH, Feats, Hero, Side},
    math::Vec2,
    nap::{self, Doze, Kit},
    props::{Flashlight, Held, Net},
    reactions::Reactions,
    skis::{Ride, Stand},
    splash::{draw_blob, Blot},
    terrain::Biome,
};

/// Углы повёрнутого рисунка считаются с точностью f32.
const SLACK: f32 = 0.0001;
/// Звери в порядке `PotionMix`.
const FORMS: [Form; 8] = [
    Form::Mouse,
    Form::Salamander,
    Form::Penguin,
    Form::Mole,
    Form::Snail,
    Form::Ball,
    Form::Squirrel,
    Form::Lizard,
];

fn main() {
    let mut recording = Recording::open();
    recording.slack = SLACK;
    let mut canvas = Canvas::default();
    let catalog = Catalog::new(Biome::Snow);
    let (mut commands, mut rides, mut flights, mut digs) = (0, 0, 0, 0);
    let mut reactions = Reactions::default();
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
        let [floats, work, crouch, deep, dives] = recording.bytes().map(|flag| flag == 1);
        let daylight = if deep {
            recording.f64();
            0.0
        } else {
            recording.f64()
        };
        let light = Flashlight::of(&hero, held, daylight, recording.color());
        let net = net.map(Held::Net);
        live(&mut reactions, &mut recording, on_ground);
        let dig = read_dig(&mut recording, &catalog);
        digs += usize::from(dig.is_some());
        let lamp = recording.u8();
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
            work,
            crouch,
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
            held: net.or(light.map(Held::Flashlight)),
            floats,
            dives,
            reactions: Some(reactions),
            digs: dig.is_some(),
        };
        nap::draw(&mut canvas, Vec2::default(), (&doze, &kit), look, drawing);
        if let Some(dig) = dig {
            let paw = cat::paw(&pose);
            Dig { paw, ..dig }.draw(&mut canvas);
        }
        if lamp > 0 {
            nap::draw_lamp(
                &mut canvas,
                Vec2::default(),
                (&doze, &ride),
                &pose,
                lamp == 2,
            );
        }
        commands += recording.check(&canvas, (doze, stand, kit, look, drawing));
    }
    let birds = check_birds(&mut recording);
    let blots = check_blots(&mut recording);
    let beasts = check_beasts(&mut recording, &catalog);
    recording.finish();
    println!(
        "Godot и Rust совпали. Котиков {count}, из них едут {rides}, с элитрами {flights}, копают \
         {digs}, птиц {birds}, клякс {blots}, зверей из котла {beasts}, команд рисования {commands}"
    );
}

/// Такты из жизни котика: по ним отсчитываются реакции.
fn live(reactions: &mut Reactions, recording: &mut Recording, on_ground: bool) {
    let [swims, ticks] = recording.bytes();
    let mut hero = Hero::new(Vec2::default());
    hero.on_ground = on_ground;
    for _ in 0..ticks {
        let act = recording.u8();
        let [x, y] = std::array::from_fn(|_| recording.f32());
        hero.feats = Feats {
            pulsed: act == 1,
            struck: act == 2,
            sang: act == 3,
            fished: act == 4,
            cheered: act == 5,
            startled: act == 6,
            reached: (7..=14).contains(&act).then_some(Vec2 { x, y }),
            ..Feats::default()
        };
        reactions.step(&hero, swims == 1, false, recording.f64());
    }
}

/// Клетка под лапой. Саму лапку знает поза.
fn read_dig(recording: &mut Recording, catalog: &Catalog) -> Option<Dig> {
    let done = recording.f64();
    let tier = usize::from(recording.u8()).checked_sub(1);
    let [x, y] = std::array::from_fn(|_| recording.f32());
    (done > 0.).then(|| Dig {
        paw: Vec2::default(),
        cell: Vec2 { x, y },
        done,
        pick: tier.map(|i| catalog.item(CLAW_PICKS[i].0).color),
    })
}

fn check_beasts(recording: &mut Recording, catalog: &Catalog) -> u16 {
    let count = recording.u16();
    let mut canvas = Canvas::default();
    for _ in 0..count {
        let [kind, head, side] = recording.bytes();
        let look = Look(recording.u16());
        let [right, on_ground, hurt, calm, rides, wet, clings, sunk] =
            recording.bytes().map(|flag| flag == 1);
        let [across, rise, walk, breath, roar, squash, turn] =
            std::array::from_fn(|_| recording.f64());
        let body = FORMS[usize::from(kind) - 1];
        let speed = across.abs();
        let stance = match body {
            Form::Penguin if rides || wet && speed > 30. => Stance::Slides,
            Form::Lizard if sunk => Stance::Sinks,
            Form::Squirrel if clings => Stance::Climbs,
            Form::Squirrel if !on_ground => Stance::Leaps,
            Form::Snail => match i32::from(side) - 1 {
                0 => Stance::Stands,
                2 => Stance::Clings(Side::Ceiling, rise <= 0.),
                wall => Stance::Clings(Side::Wall(wall), rise <= 0.),
            },
            Form::Ball => Stance::Rolls {
                squash: squash / SQUASH,
                stretch: if on_ground {
                    0.
                } else {
                    (rise.abs() / BALL_CAT_BOUNCE_MAX).min(1.)
                },
                turn,
            },
            _ => Stance::Stands,
        };
        let speed = if stance == Stance::Sinks {
            Vec2::new(across, rise).length()
        } else {
            speed
        };
        let beast = Beast {
            body,
            head: (head > 0).then(|| FORMS[usize::from(head) - 1]),
            facing: if right { 1 } else { -1 },
            walk: (speed > 12.).then_some(walk),
            breath,
            hurt,
            roar,
            calm,
            stance,
        };
        let dig = read_dig(recording, catalog);
        let wide = beast.shadow().unwrap_or(0.);
        assert!((wide - recording.f64()).abs() < SLACK.into(), "{beast:?}");
        canvas.clear();
        beast.draw(&mut canvas, Vec2::default(), look);
        if let (Some(paw), Some(dig)) = (beast.paw(), dig) {
            Dig { paw, ..dig }.draw(&mut canvas);
        }
        recording.check(&canvas, (beast, look, dig));
    }
    count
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
