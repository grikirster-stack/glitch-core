//! Сверка карточки «Сейчас» о хозяйстве со свежей выгрузкой tools/farm_goal_reference.gd. Сверка та же, что
//! в `verify_now`.
#[allow(dead_code)]
#[path = "verify_now.rs"]
mod now;

fn main() {
    now::check("farm_goal");
}
