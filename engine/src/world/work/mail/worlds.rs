//! Почта между мирами созвездия (`Mail.world_order`, `barter` и `receive_back` из scripts/world/mail.gd, ADR-009 § 7).
//! Соседи других миров ждут того, чего им самим не добыть, и один заказ дня на доске — от них. Ракета берёт его как
//! остальные, но посылка улетает на самом деле: в тот мир её относит сервер. Часть цены сосед того мира платит своим
//! излишком, и эта плата прилетает так же.

use super::{
    super::{words::fishes, GameWorld},
    dawn::Dawn,
    growth, Mail, Parcel, PAY,
};
use crate::{
    catalog::Item,
    hash,
    inventory::Stack,
    math::{ceil, floor, round},
    rng::Rng,
    sound::Sound,
    state::State,
    terrain::Biome,
    world::{
        building::is_fair_neighbor,
        voyage::post::{lot, Barter, Load, Pay},
        Port, Sister, WorldId,
    },
};
use alloc::{format, string::String, vec::Vec};

/// Вещей одного вида в почтовом ящике и новостей для хозяина — не больше.
pub(super) const INBOX: u32 = 999;
const NEWS: usize = 4;
/// Такую долю цены сосед другого мира платит излишком, если целым числом вещей её можно набрать с такой точностью.
const SHARE: f64 = 0.5;
const SLACK: f64 = 0.25;

/// Кому посылка: краю Мурры или соседу другого мира.
#[derive(Clone, Copy, Debug, Eq, PartialEq, State)]
pub enum Address {
    Land(Biome),
    World(WorldId),
}

impl Address {
    pub(super) fn read(id: &str) -> Option<Self> {
        match Port::read(id)? {
            Port::Land(land) => Some(Self::Land(land)),
            Port::World(id) => Some(Self::World(id)),
            Port::Cradle | Port::Star(_) | Port::Home => None,
        }
    }

    /// Как его называет файл.
    pub(super) fn id(self) -> String {
        match self {
            Self::Land(land) => Port::Land(land).id(),
            Self::World(id) => Port::World(id).id(),
        }
    }
}

/// Чем сосед другого мира расплатится вместо половины этих рыбок: первым из излишков, которого на столько хватит.
fn barter(gives: &[(Item, u32)], item: Item, price: i32) -> Option<Barter> {
    let fish = floor(f64::from(price) * SHARE);
    let mut gives = gives.iter().filter(|&&(give, _)| give != item);
    gives.find_map(|&(item, spare)| {
        let exact = f64::from(lot(item)?) * f64::from(fish) / PAY;
        let count = round(exact);
        let is_fair = count >= 1 && (f64::from(count) - exact).abs() <= exact * SLACK;
        let count = count as u32;
        (is_fair && count <= spare).then_some(Barter { item, count, fish })
    })
}

impl Mail {
    /// Заказ дня от соседа другого мира (`Mail.world_order`). `None` — там спят или ничего не ждут, а вещи из `taken` на
    /// доске уже есть. Просят не больше, чем не хватает, а платят за то, что привезут.
    pub(super) fn world_parcel(
        &self,
        sisters: &[Sister],
        seed: i64,
        taken: &[Item],
    ) -> Option<Parcel> {
        let awake = sisters.iter().filter(|sister| sister.rests.is_none());
        let asks = awake.flat_map(|sister| {
            let asks = sister.trade.asks.iter();
            asks.filter_map(move |&(item, asked)| Some((sister, item, asked, lot(item)?)))
        });
        let asks: Vec<_> = asks.filter(|(_, item, ..)| !taken.contains(item)).collect();
        if asks.is_empty() {
            return None;
        }
        let seed = hash::list([hash::int(seed), hash::text("world")]);
        let (sister, item, asked, lot) = asks[Rng::new(seed.into()).pick(asks.len())];
        let to = Address::World(sister.id);
        let growth = growth(self.trust(to).unwrap_or(0));
        let most = ceil(f64::from(lot) * growth) as u32;
        let count = asked.clamp(1, most);
        let share = f64::from(count) / f64::from(most);
        let price = round(f64::from(floor(PAY * growth)) * share).max(1);
        let barter = barter(&sister.trade.gives, item, price);
        Some(Parcel {
            to,
            item,
            count,
            price: price - barter.map_or(0, |barter| barter.fish),
            barter,
        })
    }

    fn add_news(&mut self, words: String) {
        self.news.push(words);
        let old = self.news.len().saturating_sub(NEWS);
        self.news.drain(..old);
    }
}

impl GameWorld {
    /// Посылки другим мирам — в дорогу. Нет больше такого мира рядом — доплатить некому, и всю цену привезёт ракета.
    pub(super) fn post_parcels(&mut self, owner: i64, nick: &str, dawn: &Dawn) {
        for parcel in &dawn.sent {
            let Address::World(to) = parcel.to else {
                continue;
            };
            if self.sister(to).is_some() {
                // У соседа по ярмарке почтового ящика нет.
                let back = parcel.barter.filter(|_| !is_fair_neighbor(owner));
                let load = Load::Parcel {
                    nick: nick.into(),
                    goods: (parcel.item, parcel.count),
                    back: back.map(|barter| (owner, barter)),
                };
                self.outbox.push((to, load));
            } else if let Some(barter) = parcel.barter {
                let mail = self.mail_mut(owner);
                mail.due = (mail.due + barter.fish).min(999);
            }
        }
    }

    /// Сосед другого мира доплатил за посылку (`Mail.receive_back`). Вещи ждут, пока площадка хозяина разложит их по
    /// сундукам, а рыбки идут сразу в ящик.
    pub(in crate::world) fn take_payment(&mut self, owner: i64, title: &str, pay: Pay) {
        match pay {
            Pay::Goods(item, count) if lot(item).is_some() && count > 0 => {
                let words = format!(
                    "Мир «{title}» доплатил за посылку: {}. Ищи у почтовой площадки.",
                    self.order_words(item, count)
                );
                let mail = self.mail_mut(owner);
                mail.add_news(words);
                match mail.inbox.iter_mut().find(|(known, _)| *known == item) {
                    Some((_, held)) => *held = (*held + count).min(INBOX),
                    None => mail.inbox.push((item, count.min(INBOX))),
                }
            }
            Pay::Fish(fish) if fish > 0 => {
                let words = format!(
                    "Мир «{title}» доплатил за посылку рыбками: {} — излишка у соседа не нашлось.",
                    fishes(fish)
                );
                let mail = self.mail_mut(owner);
                mail.add_news(words);
                mail.bartered = mail.bartered.saturating_add(fish);
                self.fill_till(owner);
            }
            _ => {}
        }
    }

    /// Вещи из ящика — в сундуки у площадки, а чему нет места — рядом с ракетой. Хозяин в игре — сказать ему, откуда они.
    pub(super) fn unload_inbox(&mut self, i: usize, owner: i64, chests: &[usize]) {
        let inbox = core::mem::take(&mut self.mail_mut(owner).inbox);
        let cell = self.buildings[i].cell;
        if !inbox.is_empty() {
            self.hear_at(cell, Sound::Coin, -8., 1.2);
        }
        for (item, count) in inbox {
            let left = self.stow_into(chests.into(), Stack::new(item, count));
            if !left.is_empty() {
                let at = crate::body::center((cell.x, cell.y)).offset(0., -8.);
                self.spill(left, at, false);
            }
        }
        if self.seat_of(owner).is_some() {
            for words in core::mem::take(&mut self.mail_mut(owner).news) {
                self.tell(Some(owner), words);
            }
        }
    }
}
