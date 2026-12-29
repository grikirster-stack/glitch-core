//! Что доска склада говорит игроку, слово в слово как scripts/world/voyage.gd
//! и scripts/ui/storage_panel.gd.

use super::{
    siege::{FILL, RANKS},
    Answer, GameWorld, Hitch, Port, Voyage, VoyageEvent, STORE,
};
use crate::{
    catalog::Item,
    math::floor,
    room::Fixture,
    terrain::Biome,
    words::capital,
    world::{purse::LAP, work::words::plural},
};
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

impl Port {
    /// Как место зовётся: «Снег», «Мур-ви-лу».
    pub(in crate::world) fn name(self) -> String {
        match self {
            Self::Land(to) => land(to)[0].into(),
            Self::Star(name) => name.title(),
        }
    }

    /// Куда летим: «в «Снег»», «к звезде «Мур-ви-лу»».
    pub(in crate::world) fn way(self) -> String {
        match self {
            Self::Land(to) => format!("в «{}»", land(to)[0]),
            Self::Star(name) => format!("к звезде «{}»", name.title()),
        }
    }
}

/// Зачем котики этого края так одеты (`BiomeStyle.OUTFITS`). В Мурграде одёжка своя.
pub(super) fn outfit(land: Biome) -> Option<&'static str> {
    Some(match land {
        Biome::Meadow => return None,
        Biome::Snow => "В Снегу холодно — котики в ушанках, варежках и валенках!",
        Biome::Mushroom => "В Грибном лесу все носят грибные шляпки — от спор.",
        Biome::City => "В Городе котиков все ходят в кепках — так заведено у горожан.",
        Biome::Mountains => "В Горах тёмные пещеры — у котиков каски с фонариком.",
        Biome::Hell => "В Адском краю жарко и дымно — огнеупорный шлем и респиратор!",
        Biome::Forest => "В Ёлочном лесу котики в колпачках-ёлочках — среди елей их и не заметишь!",
        Biome::Bones => {
            "В Костяном краю ветер несёт песок — котики в респираторах и очках, как настоящие \
             раскопщики."
        }
    })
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
    pub(super) fn cargo_words(&self) -> String {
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
        let to = match self.course() {
            None => return ["Лететь пока некуда".into(), String::new()],
            Some(Port::Land(to)) => to,
            Some(to @ Port::Star(_)) => {
                let about = "Там кто-то стучит и ждёт гостей. Возьми гостинцы!";
                return [capital(&to.way()), about.into()];
            }
        };
        let [name, blurb] = land(to);
        if self.laps() {
            let about = format!(
                "Этот сервер живёт в одном краю: котолёт взлетит, облетит «{name}» и сядет на место. Летят те, \
                 кто в кабине."
            );
            return ["Облёт планеты".into(), about];
        }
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

    // ------------------------------------------------------------------ КАБИНА И ПОЛЁТ

    /// Что сделает E в кабине (`RocketCabin.hint_at`).
    pub(in crate::world) fn cabin_words(&self) -> Option<String> {
        let room = self.room()?;
        let at = self.hero.position;
        let left = self.voyage.countdown;
        if room.leads_out(at) {
            let words = match left {
                Some(_) => "[E] — выскочить (отсчёт остановится)",
                None => "[E] — выйти из котолёта",
            };
            return Some(words.into());
        }
        let to = self.course();
        Some(match room.thing_near(at)?.0.kind {
            Fixture::Seat => "[E] — сесть в кресло".into(),
            Fixture::Gauge => "[E] — посмотреть бак и крепость".into(),
            Fixture::Map => match to {
                Some(to) => {
                    let name = to.name();
                    format!("[E] — карта Мурры: куда летим (сейчас — «{name}»)")
                }
                None => "[E] — карта Мурры: куда летим".into(),
            },
            Fixture::Button => match (left, self.start_hitch()) {
                (Some(left), _) => format!("[E] — стоп! Отсчёт: {}", -floor(-left)),
                (None, Some(hitch)) => hitch.words(),
                (None, None) if self.laps() => "[E] — красная кнопка: облёт планеты!".into(),
                (None, None) => {
                    let way = to.map(Port::way).unwrap_or_default();
                    format!("[E] — красная кнопка: летим {way}!")
                }
            },
            _ => return None,
        })
    }

    /// «Бак: 45%. Трюм: груз для «Снег». Крепость: 12 — Палатка.»
    pub(in crate::world) fn gauge_words(&self) -> String {
        let voyage = &self.voyage;
        let hold = voyage.rocket.as_ref().and_then(|rocket| rocket.hold);
        let hold = hold.map_or("пусто".into(), |to| {
            format!("груз для «{}»", to.name())
        });
        let (fort, rank) = (voyage.siege.fort, RANKS[voyage.siege.rank].name);
        let fuel = (voyage.fuel() * 100.0) as i32;
        format!("Бак: {fuel}%. Трюм: {hold}. Крепость: {fort} — {rank}.")
    }

    /// Строка под звёздами, пока котолёт летит.
    pub fn flight_words(&self) -> String {
        if self.laps() {
            return format!("Облетаем «{}»…", land(self.land.biome)[0]);
        }
        let to = if self.voyage.swapped {
            Some(self.harbour())
        } else {
            self.course()
        };
        format!("Летим {}…", to.map(Port::way).unwrap_or_default())
    }
}

impl Hitch {
    pub fn words(self) -> String {
        match self {
            Self::Early => "Экипаж готовит площадку к рейсу.".into(),
            Self::Flies => "Летим!".into(),
            Self::Unbuilt => "Котолёт ещё собирается…".into(),
            Self::NoRoute => "Лететь пока некуда.".into(),
            Self::Covered => "Над котолётом нужно небо! Убери блоки над носом.".into(),
            Self::Empty(to) => format!(
                "Трюм пуст! Собери груз для «{}» на складе и загрузи котолёт у доски.",
                to.name()
            ),
            Self::Fueling(share) => format!("Бак заправляется: {share}%. Защищай котолёт!"),
            Self::Dry(have, need) => format!(
                "Бак пуст! Поставь Радужное ядро рядом с котолётом и зажги дуг: {have}/{need}."
            ),
            Self::Crew { on, all, nick } => {
                let who = if nick.is_empty() { "друга" } else { &nick };
                format!("На борту {on} из {all} — ждём: {who}.")
            }
            Self::Unladen => {
                "Трюм пуст! Собери груз для облёта на складе и загрузи котолёт у доски.".into()
            }
            Self::Vacant => "Садитесь в кабину — полетят те, кто на борту.".into(),
        }
    }
}

impl Voyage {
    /// «крепость 45 — Каменный замок».
    pub(in crate::world) fn fort_words(&self) -> String {
        let rank = RANKS[self.siege.rank].name;
        format!("крепость {} — {rank}", self.siege.fort)
    }
}

/// Кто слетал вокруг планеты.
pub(super) fn lap_words(crew: &str) -> String {
    let fish = plural(LAP.into(), ["рыбка", "рыбки", "рыбок"]);
    format!("Облёт закончен! На борту были: {crew}. Каждому — {LAP} {fish}.")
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
            Self::Built => {
                "Котолёт собран! Для заправки зажги дуги Радужного ядра рядом с ним.".into()
            }
            Self::Loaded(_) if world.laps() => {
                "Груз в трюме котолёта! Впереди облёт планеты.".into()
            }
            Self::Loaded(to) => format!("Груз в трюме котолёта! Летим {}.", to.way()),
            Self::LastNight => {
                let rank = RANKS[world.voyage.siege.rank].name;
                format!(
                    "Последняя ночь! Котолёт заправляется {FILL:.0} с, и тени бегут к нему: \
                     «Не улетай!» Крепость «{rank}» держит их!"
                )
            }
            Self::SendOff => "Заправка пошла! Тени вышли проводить котолёт: «Возвращайся!»".into(),
            Self::FirstNight => format!(
                "Заправка началась: {FILL:.0} секунд. Тени идут к котолёту — прогони их от корпуса!"
            ),
            Self::Paused(true) => "Заправка на паузе: тени точат котолёт — прогони их!".into(),
            Self::Paused(false) => "Заправка на паузе: у ядра погасли дуги!".into(),
            Self::Resumed => "Заправка снова идёт!".into(),
            Self::Raid { last: true } => "Последняя волна! Продержись до полного бака!".into(),
            Self::Raid { last: false } => "Тени снова бегут к котолёту — встречай!".into(),
            Self::Full => "Бак полон! Все на борт — и красная кнопка!".into(),
            Self::Count(_) if world.laps() => {
                "Облёт планеты! Кто в кабине — летит. 10… 9… 8…".into()
            }
            Self::Count(to) => format!("Летим {}! 10… 9… 8…", to.way()),
            Self::Stopped => "Отсчёт остановлен.".into(),
            Self::Bailed => "Отсчёт отменён: кто-то выскочил из котолёта.".into(),
            Self::Landed if world.laps() => {
                let [name, _] = land(world.land.biome);
                format!("Посадка! Облетели «{name}» — и снова дома.")
            }
            Self::Landed if world.is_star() => world.star_greeting(),
            Self::Landed => {
                let [name, blurb] = land(world.land.biome);
                format!("Посадка! Это «{name}»: {blurb}.")
            }
            Self::Dressed => outfit(world.land.biome).unwrap_or_default().into(),
            Self::Letter(land) => world.tales().letter_hint(land),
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
            Self::Counting => "Отсчёт уже идёт!".into(),
            Self::Short => format!("Груза не хватает: {}.", world.cargo_words()),
            Self::NoPad => {
                "Нужна ровная площадка рядом со складом: 3 клетки земли и небо над ними.".into()
            }
            &Self::Shut(to) => {
                format!("Туда пока нельзя: {}.", world.shut_port_words(to))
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
            Self::Course(_) if world.laps() => {
                format!("Облёт планеты! Груз: {}.", world.cargo_words())
            }
            Self::Course(to) => {
                format!("Летим {}! Груз: {}.", to.way(), world.cargo_words())
            }
        }
    }
}
