//! Повтор ярмарки соседей из tools/fair_reference.gd: рассветы, дворы, вражда, лазутчик и вылазка. Сверка та же, что в
//! `verify_play`.
#[allow(dead_code)]
#[path = "verify_play.rs"]
mod play;

fn main() {
    play::check("fair");
}
