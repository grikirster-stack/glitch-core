//! Повтор ночи на двоих из tools/mates_reference.gd: котики ходят, копают и отбиваются вместе. Миры записаны
//! так же, как в `verify_phantom`, и сверка та же.
#[allow(dead_code)]
#[path = "verify_phantom.rs"]
mod phantom;

fn main() {
    phantom::check("mates", |_, _| Vec::new());
}
