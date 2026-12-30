//! Что говорит почта: кому и откуда, письма краёв, подсказка у площадки и ответ на E.

use super::{
    dawn::{Dawn, Trouble},
    Address, Offer, Parcel, Service,
};
use crate::{
    catalog::{
        balance::{MAIL_FUEL, WORK_CHEST_CELLS},
        Item,
    },
    terrain::Biome,
    world::{
        voyage::{post::Barter, words::land},
        work::{words::fishes, GameWorld},
        WorldId,
    },
};
use alloc::{format, string::String, vec::Vec};
use core::cmp::Ordering;

/// Раньше за зелья край благодарил за мостик через ручей.
pub(super) const BREW_LETTER: &str =
    "Зелье попробовали всем двором: котята до рассвета играли в превращения. Спасибо!";

/// Кому заказ и откуда письмо.
fn names(land: Biome) -> [&'static str; 2] {
    match land {
        Biome::Meadow => ["Мурграду", "Мурграда"],
        Biome::Snow => ["Снегу", "Снега"],
        Biome::Mushroom => ["Грибному лесу", "Грибного леса"],
        Biome::City => ["Городу котиков", "Города котиков"],
        Biome::Mountains => ["Горам", "Гор"],
        Biome::Hell => ["Адскому краю", "Адского края"],
        Biome::Forest => ["Ёлочному лесу", "Ёлочного леса"],
        Biome::Bones => ["Костяному краю", "Костяного края"],
    }
}

/// Письмо края: они идут по кругу, по одному за рейс.
pub(super) fn letter(land: Biome, turn: i64) -> &'static str {
    let letters = match land {
        Biome::Meadow => [
            "Бабушка Мурлыка читает твои письма вслух у фонтана.",
            "Рыжик сковал подкову на удачу — пусть ракета летает ровно.",
            "Мятка сплела венок и повесила его на почтовый ящик.",
            "Звёздочка видела твою ракету в телескоп и загадала желание.",
        ],
        Biome::Snow => [
            "Спасибо! Печка тёплая, мурчим всей избушкой.",
            "Уголёк передаёт привет: он катается на санках с горки у курорта.",
            "У нас метель, а с твоей посылкой в домиках светло.",
            "Котята слепили снежного кота и назвали его в твою честь.",
        ],
        Biome::Mushroom => [
            "Из твоей посылки вышел мостик через ручей — приходи гулять!",
            "Сделали колокольчик: теперь слышно, когда суп готов.",
            "Грибы светятся ярче, когда мы поём. Проверено!",
            "Бабушка сварила суп на всех и велела кланяться.",
        ],
        Biome::City => [
            "Всё разошлось за утро: у пекарни очередь до самого фонтана!",
            "Пирог удался. Кусочек летит к тебе… ой, уже съели.",
            "На празднике твоё имя читали с трамвая.",
            "Теперь на каждом подоконнике что-то от тебя.",
        ],
        Biome::Mountains => [
            "Наверху растут одни ёлочки — твоя посылка спасла ужин!",
            "Кузня гудит: спасибо за припасы.",
            "С вершины видно твою ракету — машем ей лапой.",
            "Эхо в ущелье теперь мурлычет.",
        ],
        Biome::Hell => [
            "Развесили всё вдоль улицы — дым больше не страшен.",
            "Теперь видно лаву из окна и не жарко.",
            "Огненные котики говорят спасибо. Они, оказывается, вежливые.",
            "У нас тепло. Даже слишком. Присылай ещё!",
        ],
        Biome::Forest => [
            "Развесили фонари по тропинкам — под ёлками больше не страшно.",
            "Ели шумят тебе «спасибо» — мы проверили, так и шумят.",
            "Из твоей посылки вышли новые топоры — поленница до крыши!",
            "Собрали корзину боровиков и сварили суп за твоё здоровье.",
        ],
        Biome::Bones => [
            "Из твоих брёвен вышли подпорки — раскоп в обрыве больше не осыпается.",
            "С фонарями в пещере нашли ещё один позвонок. Скелет растёт!",
            "Ветер принёс песок прямо в почтовый ящик. Письмо, кажется, тоже чуть-чуть песочное.",
            "Котята построили из костей горку. Взрослые велели разобрать — это же находка!",
        ],
    };
    letters[turn.rem_euclid(letters.len() as i64) as usize]
}

/// Касса, по которой кошелёк узнаёт рыбок с почты.
pub(super) fn source(owner: i64) -> String {
    format!("mail_{owner}")
}

pub(super) fn taken(fish: i32) -> String {
    format!("Из почтового ящика — в кошелёк: {}.", fishes(fish))
}

/// Почему площадка не работает.
pub(super) fn closed(service: Service) -> &'static str {
    match service {
        Service::Spare => {
            "Работает только одна твоя почтовая площадка — та, что поставлена первой. Эта закрыта."
        }
        _ => "Площадка ничья. Сними её и поставь заново — тогда почта будет твоей.",
    }
}

impl GameWorld {
    /// Кому посылка и откуда письмо: «Снегу» и «Снега», «Миру «Космосклон»» и «мира «Космосклон»».
    pub(in crate::world::work) fn mail_names(&self, to: Address) -> [String; 2] {
        match to {
            Address::Land(land) => names(land).map(Into::into),
            Address::World(id) => {
                let name = self.port_name(id.into());
                [format!("Миру «{name}»"), format!("мира «{name}»")]
            }
        }
    }

    /// Как зовут соседа того мира. `None` — неизвестно.
    fn far_keeper(&self, id: WorldId) -> Option<&str> {
        let keeper = &*self.sister(id)?.trade.keeper;
        (!keeper.is_empty()).then_some(keeper)
    }

    /// Письмо соседа другого мира: они тоже идут по кругу.
    pub(super) fn world_letter(&self, id: WorldId, turn: i64) -> String {
        let keeper = self.far_keeper(id).unwrap_or("Сосед");
        match turn.rem_euclid(4) {
            0 => format!("{keeper}: спасибо! Посылка уже в деле."),
            1 => format!("{keeper} передаёт привет: всё пригодилось."),
            2 => format!("{keeper} говорит «Мяу!» — это значит «спасибо»."),
            _ => "Твоя посылка уже на месте — прилетай посмотреть!".into(),
        }
    }

    /// Что сказать хозяину на рассвете (`MailPad.dawn_text`).
    pub(super) fn dawn_words(&self, dawn: &Dawn) -> Option<String> {
        let mut said = Vec::new();
        if let Some(fish) = dawn.back {
            said.push(format!("Почтовая ракета вернулась: {}.", fishes(fish)));
        }
        if let Some((from, letter)) = &dawn.letter {
            let [_, from] = self.mail_names(*from);
            said.push(format!("Письмо из {from}: «{letter}»"));
        }
        if !dawn.sent.is_empty() {
            let sent = dawn.sent.iter().map(|parcel| {
                let order = self.order_words(parcel.item, parcel.count);
                let [to, _] = self.mail_names(parcel.to);
                format!("{to} — {order}")
            });
            let sent: Vec<String> = sent.collect();
            let sent = sent.join(", ");
            said.push(format!(
                "Ракета улетела: {sent}. Вернётся на рассвете с рыбками."
            ));
        }
        if !dawn.first.is_empty() {
            let lands = dawn.first.iter().map(|&first| {
                let [name, _] = land(first);
                name
            });
            let lands = lands.collect::<Vec<_>>().join(", ");
            said.push(format!(
                "Первая посылка: {lands}! Новая отметка в книге товаров."
            ));
        }
        if dawn.trouble == Some(Trouble::Full) || dawn.back.is_some() && dawn.is_full {
            said.push(
                "Почтовый ящик полон. Забери рыбок или освободи место в копилке рядом.".into(),
            );
        }
        if dawn.trouble == Some(Trouble::Fuel) {
            said.push(format!(
                "Ракета не улетела: на старт нужно {MAIL_FUEL} угля в сундуке у площадки."
            ));
        }
        (!said.is_empty()).then(|| said.join(" "))
    }

    /// Рассказ о почте номер `turn`: сначала заказы, каждый своими строками, потом про сундук и про то,
    /// как летает ракета.
    pub(super) fn mail_story(&self, i: usize, turn: usize) -> Vec<String> {
        let Some(pad) = self.mail_pad(i) else {
            return Vec::new();
        };
        let mut story: Vec<Vec<String>> = pad
            .board
            .iter()
            .map(|offer| self.tell_offer(offer))
            .collect();
        if pad.service == Service::NoChest {
            let words = "Поставь рядом с площадкой сундук: ракета берёт посылки из него.";
            story.push(Vec::from([words.into()]));
        }
        let mut flight = Vec::new();
        if pad.away {
            flight.push("Ракета в пути — вернётся на рассвете с рыбками и письмом.".into());
        }
        flight.push(format!(
            "Ракета улетает на рассвете и берёт из сундуков рядом заказанное и {MAIL_FUEL} угля на старт."
        ));
        story.push(flight);
        story.swap_remove(turn % story.len())
    }

    fn tell_offer(&self, offer: &Offer) -> Vec<String> {
        let Parcel { item, count, .. } = offer.parcel;
        let place = if offer.is_ready {
            "уже лежит в сундуке рядом".into()
        } else if offer.is_stored {
            format!(
                "есть в твоих сундуках, но дальше {WORK_CHEST_CELLS} клеток от площадки: донеси"
            )
        } else {
            String::from("положи в сундук рядом")
        };
        let [to, _] = self.mail_names(offer.parcel.to);
        let order = self.order_words(item, count);
        let pay = fishes(offer.parcel.price);
        let mut said = Vec::from([format!("{to} нужно: {order} — заплатят {pay}, {place}.")]);
        match offer.price {
            Ordering::Greater => said.push("Давно не возили — платят больше.".into()),
            Ordering::Less => said.push("Возили недавно — платят меньше.".into()),
            Ordering::Equal => {}
        }
        if super::is_potion(item) && !offer.is_ready {
            said.push("Зелье варят в котле: рецепт этого края уже найден.".into());
        }
        if let Address::World(id) = offer.parcel.to {
            let keeper = self.far_keeper(id);
            let keeper = keeper.map_or_else(String::new, |keeper| format!(" — {keeper}"));
            said.push(format!(
                "Это настоящий мир: посылку получит его сосед{keeper}."
            ));
        }
        if let Some(Barter { item, count, .. }) = offer.parcel.barter {
            let goods = self.order_words(item, count);
            said.push(format!("И ещё пришлют из его излишков: {goods}."));
        }
        if item == Item::COAL && !offer.is_ready {
            said.push(format!("Ракете на старт нужно ещё {MAIL_FUEL} угля."));
        }
        said
    }

    /// Одна строка о площадке.
    pub fn pad_hint(&self, i: usize) -> Option<String> {
        let pad = self.mail_pad(i)?;
        Some(match pad.service {
            Service::Nobody => "Площадка ничья: сними и поставь заново".into(),
            Service::Spare => "Площадка закрыта: работает другая твоя".into(),
            _ if pad.has_fish(self.uid) => format!("Забрать рыбки из ящика: {}", pad.till),
            Service::NoChest => "Поставь рядом сундук для посылок".into(),
            Service::Works if pad.away => "Ракета в пути, вернётся на рассвете".into(),
            Service::Works => "Почта: что просят другие края".into(),
        })
    }
}
