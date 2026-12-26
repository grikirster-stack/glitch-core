//! Повтор игры из tools/rest_reference.gd: котик устаёт, спит, гибнет и просыпается дома. Комнаты
//! те же, что в `verify_play`, и сверка та же.
#[allow(dead_code)]
#[path = "verify_play.rs"]
mod play;

fn main() {
    play::check("rest");
}
