//! Повтор ночи из tools/ninja_reference.gd: отряд за отрядом, звёздочки, дым и рассвет. Миры записаны
//! так же, как в `verify_phantom`, и сверка та же.
#[allow(dead_code)]
#[path = "verify_phantom.rs"]
mod night;

fn main() {
    night::check("ninja", |_, _| Vec::new());
}
