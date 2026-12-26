//! Повтор рыбалки из tools/fish_reference.gd: котик, удочки, озёра и пруды. Сверка та же, что в
//! `verify_play`, а перед ней — правила запаса.
#[allow(dead_code)]
#[path = "verify_play.rs"]
mod play;

use mur_glitch_core::{
    godot::Variant,
    world::fish::{bite_time, buckets_short, worker_trip},
};

fn main() {
    let default = concat!(env!("CARGO_MANIFEST_DIR"), "/target/fish.bin");
    let path = std::env::args().nth(1).unwrap_or(default.into());
    let file = std::fs::read(path).expect("Выгрузки нет, сначала tools/fish_reference.gd");
    let dump = Variant::decode(&file).expect("Выгрузка не читается");
    let rules = dump.get("rules").expect("в выгрузке нет правил");
    let Some(Variant::PackedFloat64Array(trips)) = rules.get("trips") else {
        panic!("в выгрузке нет ходок");
    };
    let trips = trips.as_chunks().0;
    for &[fish, luck, trip, bite] in trips {
        let rust = [worker_trip(fish), bite_time(fish, luck)];
        assert_eq!([trip, bite], rust, "рыбы {fish}, случай {luck}");
    }
    let Some(Variant::PackedInt32Array(buckets)) = rules.get("buckets") else {
        panic!("в выгрузке нет вёдер");
    };
    for (cap, &godot) in (0..).zip(buckets) {
        assert_eq!(godot, buckets_short(cap), "пруд на {cap} рыб");
    }
    println!(
        "Правила запаса — {} сверок",
        trips.len() * 2 + buckets.len()
    );
    play::check("fish");
}
