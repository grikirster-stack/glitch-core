//! Что доска склада говорит игроку, слово в слово как scripts/world/voyage.gd
//! и scripts/ui/storage_panel.gd.

use super::{
    siege::{FILL, RANKS},
    Answer, GameWorld, Voyage, VoyageEvent, STORE, TASKS,
};
use crate::{catalog::Item, terrain::Biome};
use alloc::{format, string::String, vec::Vec};

/// Имя края на доске и на карте и что там есть (`Biomes.NAMES`, `BLURBS`).
pub(in crate::world) fn land(land: Biome) -> [&'static str; 2] {
    match land {
        Biome::Meadow => ["Мурград", "луга, сакуры и Мурград"],
        Biome::Snow => ["Снег", "снег, лёд и ёлочки, котики в ушанках и варежках"],
        Biome::Mushroom => ["Грибной лес", "грибы выше домиков и светлячки"],
        Biome::City => [
            "Город котиков",
            "кварталы в четыре этажа, ратуша с часами и пекарня",
        ],
        Biome::Mountains => ["Горы", "высокие горы и пещеры с рудой"],
        Biome::Hell => ["Адский край", "лава, жар и огненные котики"],
        Biome::Forest => ["Ёлочный лес", "густой ельник, мох и грибы под ёлками"],
        Biome::Bones => [
            "Костяной край",
            "столовые горы уступами и древние кости в обрывах",
        ],
    }
}

impl GameWorld {
    /// «Уголь ×20, Камень ×40».
    fn parcel_words(&self, parts: &[(Item, u32)]) -> String {
        let words = parts.iter().map(|&(item, count)| {
            let name = self.catalog.item_name(item);
            format!("{name} ×{count}")
        });
        words.collect::<Vec<_>>().join(", ")
    }

    /// Что уехало бы на склад из рюкзака и этого сундука. Названий в строку влезает два.
    pub fn packed_words(&self, chest: Option<usize>) -> String {
        let packed = self.packed_cargo(chest).into_iter().take(2);
        let packed: Vec<_> = packed.map(|(item, count, _)| (item, count)).collect();
        self.parcel_words(&packed)
    }

    /// Весь список груза: «бревно 12/30, камень 80/80».
    fn cargo_words(&self) -> String {
        let words = self.voyage.cargo.iter().map(|line| {
            let name = self.catalog.item_name(line.item).to_lowercase();
            format!("{name} {}/{}", line.have.min(line.need), line.need)
        });
        words.collect::<Vec<_>>().join(", ")
    }

    /// Сколько строк списка уже собрано.
    pub fn cargo_done(&self) -> usize {
        let lines = self.voyage.cargo.iter();
        lines.filter(|line| line.have >= line.need).count()
    }

    /// Куда летим: заголовок между стрелками и что там.
    pub fn course_words(&self) -> [String; 2] {
        let Some(to) = self.destination() else {
            return ["Лететь пока некуда".into(), String::new()];
        };
        let [name, blurb] = land(to);
        let known = if self.voyage.visited.contains(&to) {
            "Маршрут открыт. "
        } else {
            ""
        };
        [format!("Летим в «{name}»"), format!("{known}Там: {blurb}.")]
    }

    /// Большая кнопка: надпись, подсказка над ней и можно ли нажать.
    pub fn board_button(&self) -> (&'static str, String, bool) {
        let voyage = &self.voyage;
        if self.is_loaded() {
            let full = voyage
                .rocket
                .as_ref()
                .is_some_and(|rocket| rocket.fuel >= 1.0);
            let hint = if full {
                "Бак полон. Все, кто летит, — в кабину, и красная кнопка."
            } else {
                "Заправь котолёт (Радужное ядро рядом), потом все на борт — и красная кнопка."
            };
            return ("ГРУЗ В ТРЮМЕ", hint.into(), false);
        }
        let caption = if voyage.rocket.is_some() {
            "ЗАГРУЗИТЬ КОТОЛЁТ!"
        } else {
            "ПОСТРОИТЬ КОТОЛЁТ!"
        };
        let ready = voyage.ready;
        if self.store_chests().is_empty() {
            let hint = "Поставь сундуки рядом с доской — это и есть склад.";
            return (caption, hint.into(), ready);
        }
        let packed = self.packed_words(None);
        if !packed.is_empty() {
            let hint = format!("Из рюкзака на склад: {packed}");
            return ("СЛОЖИТЬ ГРУЗ!", hint, true);
        }
        let hint =
            format!("Клади груз в сундуки рядом с доской (до {STORE} клеток). Носите вместе!");
        (caption, hint, ready)
    }
}

impl Voyage {
    /// «крепость 45 — Каменный замок».
    pub(in crate::world) fn fort_words(&self) -> String {
        let rank = RANKS[self.siege.rank].name;
        format!("крепость {} — {rank}", self.siege.fort)
    }
}

impl VoyageEvent {
    pub fn words(self, world: &GameWorld) -> String {
        match self {
            Self::Ready(true) => {
                "Груз готов! Подойди к доске склада — [E] и «Загрузить котолёт».".into()
            }
            Self::Ready(false) => {
                "Груз готов! Подойди к доске склада — [E] и «Построить котолёт».".into()
            }
            Self::Enough(item, done) => {
                let name = world.catalog.item_name(item);
                let all = world.voyage.cargo.len();
                format!("{name} — на груз хватит! Собрано {done} из {all}")
            }
            Self::Built => {
                "Котолёт собран! Для заправки зажги дуги Радужного ядра рядом с ним.".into()
            }
            Self::Loaded(to) => {
                let [name, _] = land(to);
                format!("Груз в трюме котолёта! Летим в «{name}».")
            }
            Self::LastNight => {
                let rank = RANKS[world.voyage.siege.rank].name;
                format!(
                    "Последняя ночь! Котолёт заправляется {FILL:.0} с, и тени бегут к нему: \
                     «Не улетай!» Крепость «{rank}» держит их!"
                )
            }
            Self::Paused(true) => "Заправка на паузе: тени точат котолёт — прогони их!".into(),
            Self::Paused(false) => "Заправка на паузе: у ядра погасли дуги!".into(),
            Self::Resumed => "Заправка снова идёт!".into(),
            Self::Raid { last: true } => "Последняя волна! Продержись до полного бака!".into(),
            Self::Raid { last: false } => "Тени снова бегут к котолёту — встречай!".into(),
            Self::Full => "Бак полон! Все на борт — и красная кнопка!".into(),
        }
    }
}

impl Answer {
    pub fn words(&self, world: &GameWorld) -> String {
        match self {
            Self::NoBoard => "Нужна доска склада.".into(),
            Self::NoChests => "Поставь сундуки рядом с доской — это и есть склад.".into(),
            Self::NoSource => "Рядом нет своего сундука.".into(),
            Self::Far => "Подойди к доске склада.".into(),
            Self::Crammed => "Сундуки склада полны — поставь ещё один рядом с доской.".into(),
            Self::Nothing => "В рюкзаке нет груза из списка.".into(),
            Self::Stored { parts, full: true } => format!(
                "Сложено: {}. Больше не влезло — поставь ещё сундук у доски.",
                world.parcel_words(parts)
            ),
            Self::Stored { parts, full: false } => format!(
                "Сложено на склад: {}. Груз {}/{}.",
                world.parcel_words(parts),
                world.cargo_done(),
                world.voyage.cargo.len()
            ),
            Self::Packed => "Котолёт загружен — садись в него!".into(),
            Self::NoRoute => "Сначала открой маршрут в другой край.".into(),
            Self::Short => format!("Груза не хватает: {}.", world.cargo_words()),
            Self::NoPad => {
                "Нужна ровная площадка рядом со складом: 3 клетки земли и небо над ними.".into()
            }
            &Self::Shut(to) => {
                let voyage = &world.voyage;
                let why = if to == world.land.biome {
                    "мы здесь".into()
                } else if super::next(voyage.frontier()) == Some(to) {
                    let done = voyage.helped.min(TASKS);
                    format!("помоги котикам этого края: заданий {done}/{TASKS}")
                } else {
                    "сначала открой края по порядку".into()
                };
                format!("Туда пока нельзя: {why}.")
            }
            Self::Spent => "Посылка за эту смену уже пришла. Следующая — после рассвета".into(),
            Self::Poor { price, have } => format!(
                "Не хватает рыбок: нужно {price}, а у тебя {have}. Рыбки дают котики за задания, \
                 рыбалка и рассветы"
            ),
            Self::Unsold => "Посылка не вышла — рыбки вернулись".into(),
            &Self::Parcel {
                item,
                count,
                spilled,
            } => {
                let parcel = world.parcel_words(&[(item, count)]);
                if spilled {
                    format!("Посылка пришла: {parcel}. В сундуки влезло не всё — остальное у тебя")
                } else {
                    let (done, all) = (world.cargo_done(), world.voyage.cargo.len());
                    format!("Посылка пришла на склад: {parcel}. Груз {done}/{all}.")
                }
            }
            &Self::Course(to) => {
                let [name, _] = land(to);
                format!("Летим в «{name}»! Груз: {}.", world.cargo_words())
            }
        }
    }
}
