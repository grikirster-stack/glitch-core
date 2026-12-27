//! Повтор взрывов из tools/blast_reference.gd: фитили, цепочки, что выбило и что уцелело, куда бросило
//! котика. Сверка та же, что в `verify_play`.
#[allow(dead_code)]
#[path = "verify_play.rs"]
mod play;

fn main() {
    play::check("blast");
}
