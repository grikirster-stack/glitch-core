//! Что доска склада говорит игроку, слово в слово как scripts/world/voyage.gd
//! и scripts/ui/storage_panel.gd.

use super::{
    siege::{FILL, RANKS},
    Answer, Bulletin, GameWorld, Hitch, Port, Shut, Sister, Voyage, VoyageEvent, STORE,
};
use crate::{
    catalog::Item,
    math::floor,
    room::Fixture,
    terrain::Biome,
    words::capital,
    world::{purse::LAP, work::words::plural, Deed},
};
use alloc::{format, string::String, vec::Vec};

/// Миров в книге миров — не больше.
const BOOK: usize = 4;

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
    /// Как место зовётся: «Снег», «Мур-ви-лу», «Космосклон».
    pub fn port_name(&self, to: Port) -> String {
        match to {
            Port::Land(to) => self.host_land(to).unwrap_or(land(to)[0]).into(),
            Port::Cradle => "Новый мир".into(),
            Port::Star(name) => name.title(),
            Port::World(id) => match self.sister(id) {
                Some(sister) => sister.name.clone(),
                None => id.as_str().into(),
            },
            Port::Home => "Дом".into(),
        }
    }

    /// Куда летим: «в «Снег»», «к звезде «Мур-ви-лу»», «в мир «Космосклон»».
    pub(in crate::world) fn port_way(&self, to: Port) -> String {
        let name = self.port_name(to);
        match to {
            Port::Land(_) => format!("в «{name}»"),
            Port::Cradle => "в новый мир".into(),
            Port::Star(_) => format!("к звезде «{name}»"),
            Port::World(_) => format!("в мир «{name}»"),
            Port::Home => "домой".into(),
        }
    }

    /// Что написано под стрелками доски о соседнем мире (`StoragePanel.world_blurb`).
    fn sister_words(&self) -> String {
        if let Some(why) = self.shut_course() {
            let why = why.words();
            return format!(
                "Соседний мир сейчас {why} — рейса пока нет. Выбери другой стрелками или загляни позже."
            );
        }
        let sister = match self.course() {
            Some(Port::World(id)) => self.sister(id),
            _ => None,
        };
        if let Some(sister) = sister.filter(|_| self.visits_worlds()) {
            return self.visit_words(sister);
        }
        let asks = sister.map_or(&[][..], |sister| &sister.trade.asks);
        if !asks.is_empty() {
            let asks = self.parcel_words(asks);
            return format!(
                "Летим в соседний мир. Там ждут: {asks} — это отправляют почтовой ракетой. Летят те, кто в кабине; \
                 рюкзак там свой."
            );
        }
        let blurb = sister.map_or("", |sister| land(sister.biome)[1]);
        format!("Летим в соседний мир. Там: {blurb}. Летят те, кто в кабине; рюкзак там свой.")
    }

    /// Что доска [дома](super::visit) говорит о мире, куда летают в гости: живой сосед манит сильнее лугов и сугробов, а его
    /// новая постройка — сильнее всего, кроме игры вместе.
    fn visit_words(&self, sister: &Sister) -> String {
        let keeper = &sister.trade.keeper;
        let why = match sister.players {
            0 => self.news_words(sister).unwrap_or_else(|| {
                if keeper.is_empty() {
                    format!("Там: {}.", land(sister.biome)[1])
                } else {
                    format!("Там живёт {keeper}.")
                }
            }),
            players => format!("Там сейчас играют: {players}."),
        };
        format!("Летим в гости! {why} Захвати гостинец: дом подождёт, а рюкзак там свой.")
    }

    /// Новость соседа того мира: что он построил или чего ему не хватает. `None` — новостей нет.
    fn news_words(&self, sister: &Sister) -> Option<String> {
        let Bulletin { thing, lacks } = &sister.news;
        if thing.is_empty() {
            return None;
        }
        Some(match *lacks {
            Some((item, count)) => {
                let lacks = self.parcel_words(&[(item, count)]);
                format!("Там строят «{thing}», а не хватает: {lacks}.")
            }
            None => format!("Там новая постройка: «{thing}»."),
        })
    }

    /// Книга миров: чего ждут соседи других миров, по строке на мир (`Voyage.book_rows`). Кто спит, тому сейчас ничего не
    /// послать.
    pub(in crate::world) fn far_asks(&self) -> Vec<String> {
        let waits = |sister: &&Sister| sister.rests.is_none() && !sister.trade.asks.is_empty();
        let worlds = self.sisters.iter().filter(waits).take(BOOK);
        let words = worlds.map(|sister| {
            let asks = self.parcel_words(&sister.trade.asks);
            format!("«{}» — {asks}", sister.name)
        });
        words.collect()
    }

    /// «Уголь ×20, Камень ×40».
    pub(in crate::world) fn parcel_words(&self, parts: &[(Item, u32)]) -> String {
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
            Some(to @ Port::Cradle) => {
                let about = "Там цветёт твой цветок и ждёт семёрка. Возьми гостинцы!";
                return [capital(&self.port_way(to)), about.into()];
            }
            Some(to @ Port::Star(_)) => {
                let about = "Там кто-то стучит и ждёт гостей. Возьми гостинцы!";
                return [capital(&self.port_way(to)), about.into()];
            }
            // Названия миров длинные, поэтому «Летим» уходит под стрелки.
            Some(to @ Port::World(_)) => {
                return [format!("«{}»", self.port_name(to)), self.sister_words()];
            }
            Some(Port::Home) => {
                let about = "Котолёт отвезёт домой: каждого — к себе. Твой двор ждёт там, где ты его оставил.";
                return ["Домой".into(), about.into()];
            }
        };
        let (name, [_, blurb]) = (self.port_name(to.into()), land(to));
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
        // Почтальон Снега везёт письма друзьям: подскажем, где их ещё ждут.
        let mail = self.waits_for_letter(to);
        let mail = mail.map_or(String::new(), |friend| format!("Письма ждёт {friend}! "));
        let about = format!("{known}{mail}Там: {blurb}.");
        [format!("Летим в «{name}»"), about]
    }

    /// Большая кнопка: надпись, подсказка над ней и можно ли нажать.
    pub fn board_button(&self) -> (&'static str, String, bool) {
        let voyage = &self.voyage;
        let is_port = self.is_port();
        if self.course() == Some(Port::Home) {
            let hint = "Садись в кабину — и красная кнопка.";
            return ("БИЛЕТ НЕ НУЖЕН", hint.into(), false);
        } else if self.is_loaded() && self.is_calling() {
            let hint = "Заправлять не надо: соседи посветят. Садись в кабину — и красная кнопка.";
            return ("ГОСТИНЕЦ В КАБИНЕ", hint.into(), false);
        } else if is_port && self.is_loaded() {
            let caption = if self.is_ticket_free() {
                "БИЛЕТ НЕ НУЖЕН"
            } else {
                "БИЛЕТ В ТРЮМЕ"
            };
            let hint = "Котолёт порта заправлен. Садись в кабину — и красная кнопка.";
            return (caption, hint.into(), false);
        } else if self.is_loaded() {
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
        let caption = if is_port {
            "ОТДАТЬ БИЛЕТ!"
        } else if voyage.rocket.is_some() {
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
        let hint = if is_port {
            "Билет — то, что в списке. Клади в сундук у доски: кто принёс, тот и везёт всех, кто в кабине."
                .into()
        } else if self.is_calling() {
            "Гостинец — то, что в списке. Клади его в сундук рядом с доской.".into()
        } else {
            format!("Клади груз в сундуки рядом с доской (до {STORE} клеток). Носите вместе!")
        };
        (caption, hint, ready)
    }

    // ------------------------------------------------------------------ КАБИНА И ПОЛЁТ

    /// Что сделает E в кабине (`RocketCabin.hint_at`). `shown` — что она сделает с тем, на что показывают мышью.
    pub(in crate::world) fn cabin_words(&self, shown: Option<Deed>) -> Option<String> {
        let room = self.room()?;
        let at = self.hero.position;
        let left = self.voyage.countdown;
        let leaves = || room.leads_out(at).then_some(Deed::Leave);
        let thing = match shown.or_else(leaves) {
            Some(Deed::Handle(thing)) => thing,
            Some(_) => {
                let words = match left {
                    Some(_) => "[E] — выскочить (отсчёт остановится)",
                    None => "[E] — выйти из котолёта",
                };
                return Some(words.into());
            }
            None => {
                let called = self.called_thing(room);
                called.or_else(|| room.thing_near(at))?.0
            }
        };
        let to = self.course();
        Some(match thing.kind {
            Fixture::Seat => "[E] — сесть в кресло".into(),
            Fixture::Gauge => "[E] — посмотреть бак и крепость".into(),
            Fixture::Hold => self.hold_words(),
            Fixture::Map => match to.map(|to| self.port_name(to)) {
                Some(name) if self.flies_out() => {
                    format!("[E] — другой мир (сейчас — «{name}»)")
                }
                Some(name) => format!("[E] — карта Мурры: куда летим (сейчас — «{name}»)"),
                None => "[E] — карта Мурры: куда летим".into(),
            },
            Fixture::Button => match (left, self.start_hitch()) {
                (Some(left), _) => format!("[E] — стоп! Отсчёт: {}", -floor(-left)),
                (None, Some(hitch)) => hitch.words(self),
                (None, None) if self.laps() => "[E] — красная кнопка: облёт планеты!".into(),
                (None, None) => {
                    let way = to.map(|to| self.port_way(to)).unwrap_or_default();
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
            format!("груз для «{}»", self.port_name(to))
        });
        let (fort, rank) = (voyage.siege.fort, RANKS[voyage.siege.rank].name);
        let fuel = (voyage.fuel() * 100.0) as i32;
        format!("Бак: {fuel}%. Трюм: {hold}. Крепость: {fort} — {rank}.")
    }

    /// Строка под звёздами, пока котолёт летит.
    pub fn flight_words(&self) -> String {
        if self.laps() {
            return format!("Облетаем «{}»…", self.port_name(self.land.biome.into()));
        }
        let to = if let Some(flown) = &self.flown {
            Some(flown.to)
        } else if self.voyage.swapped && !self.flies_out() {
            Some(self.harbour())
        } else {
            self.course()
        };
        format!(
            "Летим {}…",
            to.map(|to| self.port_way(to)).unwrap_or_default()
        )
    }
}

/// «Мир «Космосклон» сейчас спит».
fn shut_words(world: &GameWorld, to: Port, why: Shut) -> String {
    format!("Мир «{}» сейчас {}", world.port_name(to), why.words())
}

impl Hitch {
    pub fn words(self, world: &GameWorld) -> String {
        match self {
            Self::Early => "Экипаж готовит площадку к рейсу.".into(),
            Self::Flies => "Летим!".into(),
            Self::Unbuilt => "Котолёт ещё собирается…".into(),
            Self::NoRoute => "Лететь пока некуда.".into(),
            Self::Covered => "Над котолётом нужно небо! Убери блоки над носом.".into(),
            Self::Empty(to) => format!(
                "Трюм пуст! Собери груз для «{}» на складе и загрузи котолёт у доски.",
                world.port_name(to)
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
            Self::Vacant(false) => "Садитесь в кабину — полетят те, кто на борту.".into(),
            Self::Vacant(true) => "Садитесь в кабину — улетят те, кто на борту.".into(),
            Self::Ticket(to) => format!(
                "Нужен билет до мира «{}»: положи его в сундук у доски склада и загрузи котолёт.",
                world.port_name(to)
            ),
            Self::Treatless(to) => format!(
                "В мир «{}» летят с гостинцем: собери его у доски склада и загрузи котолёт.",
                world.port_name(to)
            ),
            Self::Shut(to, why) => format!("{} — рейса пока нет.", shut_words(world, to, why)),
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
            Self::Built if world.is_calling() => {
                "Котолёт собран, гостинец в кабине! Садись — и красная кнопка.".into()
            }
            Self::Built => {
                "Котолёт собран! Для заправки зажги дуги Радужного ядра рядом с ним.".into()
            }
            Self::Loaded(_) if world.laps() => {
                "Груз в трюме котолёта! Впереди облёт планеты.".into()
            }
            Self::Loaded(to) if world.is_calling() => format!(
                "Гостинец в кабине! Летим {}: садись — и красная кнопка.",
                world.port_way(to)
            ),
            Self::Loaded(to) if world.is_port() => format!(
                "Билет в трюме! Котолёт летит {}: садитесь в кабину — и красная кнопка.",
                world.port_way(to)
            ),
            Self::Loaded(to) => {
                format!("Груз в трюме котолёта! Летим {}.", world.port_way(to))
            }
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
            Self::Count(to) if world.takes_riders() => format!(
                "Рейс {}! Кто в кабине — летит. 10… 9… 8…",
                world.port_way(to)
            ),
            Self::Count(to) => format!("Летим {}! 10… 9… 8…", world.port_way(to)),
            Self::Turned(to, why) if world.visits_worlds() => format!(
                "{} — котолёт вернулся домой. Гостинец цел.",
                shut_words(world, to, why)
            ),
            Self::Turned(to, why) => format!(
                "{} — котолёт вернулся. Билет остался в трюме.",
                shut_words(world, to, why)
            ),
            Self::Stopped => "Отсчёт остановлен.".into(),
            Self::Bailed => "Отсчёт отменён: кто-то выскочил из котолёта.".into(),
            Self::Landed if world.laps() => {
                let name = world.port_name(world.land.biome.into());
                format!("Посадка! Облетели «{name}» — и снова дома.")
            }
            Self::Landed if world.is_star() => world.star_greeting(),
            Self::Landed if world.is_cradle() => world.cradle_greeting(),
            Self::Landed => {
                let here = world.land.biome;
                let (name, [_, blurb]) = (world.port_name(here.into()), land(here));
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
            &Self::Course(to @ Port::World(_)) => {
                let late = world.shut_course().map_or(String::new(), |why| {
                    format!(" Сейчас он {} — рейса пока нет.", why.words())
                });
                let ticket = match world.voyage.cargo.is_empty() {
                    true => "Билет не нужен.".into(),
                    false if world.visits_worlds() => {
                        format!("Гостинец: {}.", world.cargo_words())
                    }
                    false => format!("Билет: {}.", world.cargo_words()),
                };
                format!("Летим {}! {ticket}{late}", world.port_way(to))
            }
            Self::Course(Port::Home) => "Летим домой, каждый к себе! Билет не нужен.".into(),
            &Self::Course(to) => {
                let way = world.port_way(to);
                format!("Летим {way}! Груз: {}.", world.cargo_words())
            }
        }
    }
}
