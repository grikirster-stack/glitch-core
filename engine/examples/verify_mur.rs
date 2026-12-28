//! Повтор игры из tools/mur_reference.gd: котик бьёт, гладит и угощает Большого Мура, прячется от него и играет с ним в
//! мячик. Комнаты записаны так же, как в `verify_toy`, и сверка та же, а ещё — сам Мур в числах и его слова.
#[allow(dead_code)]
#[path = "verify_play.rs"]
mod play;

fn main() {
    play::check("mur");
}
