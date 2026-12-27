//! Ночные птицы и перо (`Bird.FEATHER_DROP`, `Player.FEATHER_GO`, `HUD.HINT_BIRD` и соседние строки).
use crate::screen::Device;
use mur_glitch_core::{bird, hero::Plume, terrain::Biome};

pub(in crate::scene) const FLOCK: &str =
    "Прилетели ночные птицы. Сбей одну — упадёт перо, а то и элитры!";
pub(in crate::scene) const WINGS: &str = "С птицы упали элитры!";
pub(in crate::scene) const FEATHER: &str = "С птицы упало перо!";
pub(in crate::scene) const ALBUM: &str =
    "Птичий альбом собран: в нём птицы всех краёв Мурры! Салют!";

/// Клякса «Плюха» (`SignalLamp.SPLASH_HINT` и `Player._use_bucket`).
pub(in crate::scene) const SOILED: &str = "Плюх на лампе — смой его водой из ведра";
pub(in crate::scene) const RINSED: &str = "Вода смыла плюх!";

/// Как взмахнуть пером, которое лежит в рюкзаке.
pub(in crate::scene) fn how(touch: bool) -> &'static str {
    if touch {
        "Возьми перо в лапу и тапни в режиме «строить» — полетишь"
    } else {
        "Возьми перо в лапу и нажми ПКМ — полетишь"
    }
}

pub(in crate::scene) fn netted(land: Biome) -> String {
    let name = bird::name(land);
    format!("В сачке — {name}! Посмотрели и отпустили: на память осталось перо")
}

pub(in crate::scene) fn plume(plume: Plume, device: Device) -> &'static str {
    match plume {
        Plume::Waved => match device {
            Device::Touch => "Ты птичка! Лети джойстиком, пока перо светится",
            Device::Keys => "Ты птичка! Лети, пока перо светится: WASD",
            Device::Gamepad => "Ты птичка! Лети стиком, пока перо светится",
        },
        Plume::Spent => "Перо погасло — ты снова котик",
        Plume::Floats => "Перо погасло — ты снова котик. Пёрышко опустит мягко",
    }
}

/// Что делают пером и сачком, пока они в лапе.
pub(in crate::scene) fn wave(touch: bool) -> &'static str {
    if touch {
        "Тапни — взмахнуть пером, полетишь птичкой"
    } else {
        "ПКМ — взмахнуть пером, полетишь птичкой"
    }
}

pub(in crate::scene) fn net(touch: bool) -> &'static str {
    if touch {
        "Тапни птицу — поймать её сачком"
    } else {
        "ЛКМ по ночной птице — поймать её сачком"
    }
}
