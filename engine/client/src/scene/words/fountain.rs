//! Слова у фонтана желаний Мурграда: что сделает E и чем ответили вода и крылатая кошка
//! (`HINT_FOUNTAIN` из scripts/ui/hud.gd и `_fountain_interact` из scripts/entities/player.gd).
use mur_glitch_core::{
    catalog::balance::FOUNTAIN_DRINK_HEAL,
    world::{FountainReply, GameWorld, Present},
};

/// Плашка у чаши. С цветком в лапе котик не пьёт, а загадывает желание.
pub(in crate::scene) fn hint(has_flower: bool, touch: bool) -> &'static str {
    match (has_flower, touch) {
        (true, false) => "E - бросить цветок в фонтан и загадать желание",
        (true, true) => "E - бросить цветок: желание",
        (false, false) => "E - попить из фонтана · с цветком в руке — желание",
        (false, true) => "E - попить · с цветком — желание",
    }
}

pub(super) fn reply(world: &GameWorld, wish: FountainReply) -> String {
    let present = match wish {
        FountainReply::Drank => {
            return format!(
                "Котик попил из фонтана — свежо! Бодрость и +{FOUNTAIN_DRINK_HEAL} здоровья. С цветком в \
                 руке — загадай желание"
            );
        }
        FountainReply::Splashed => {
            return "Котик сунул лапку в воду — брызги! Брр, мокро. Попить снова можно завтра"
                .into();
        }
        FountainReply::Waits => {
            return "Сегодня желание уже загадано. Крылатая кошка ждёт тебя завтра!".into();
        }
        FountainReply::Granted(present) => present,
    };
    let what = match present {
        Present::Fish(count) => format!("рыбки ×{count}"),
        Present::Thing(item, count) => format!("{} ×{count}", world.catalog.item_name(item)),
    };
    if present.is_big() {
        format!("Радуга! Крылатая кошка расправила крылья — желание сбылось: {what}!")
    } else {
        format!("Цветок поплыл по воде… Крылатая кошка подмигнула: {what}. Желание сбудется!")
    }
}
