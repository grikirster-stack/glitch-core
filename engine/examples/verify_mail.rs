//! Повтор двора с почтой из tools/mail_reference.gd: ракета, заказы, письма, ящик и котик. Сверка та же,
//! что в `verify_play`.
#[allow(dead_code)]
#[path = "verify_play.rs"]
mod play;

fn main() {
    play::check("mail");
}
