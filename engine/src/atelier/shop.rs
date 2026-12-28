//! Покупки ателье из scripts/core/atelier.gd. Открытый наряд остаётся пустым до примерки.
use super::{Atelier, OUTFITS};
use alloc::{format, string::String};

const PRICES: [i64; OUTFITS] = [0, 100, 200];
const SHINE: [u8; 16] = [0, 2, 2, 2, 3, 1, 1, 4, 4, 4, 5, 5, 5, 3, 1, 3];
const NAMES: [&str; 5] = [
    "Золотая",
    "Серебряная",
    "Рубиновая",
    "Изумрудная",
    "Сапфировая",
];

/// Порядковый номер блестящей нитки. У ластика своей нитки нет.
pub fn shine_of_color(color: u8) -> u8 {
    SHINE.get(usize::from(color)).copied().unwrap_or(0)
}

pub fn name(kind: u8) -> Option<&'static str> {
    NAMES.get(usize::from(kind.checked_sub(1)?)).copied()
}

pub fn shine_price(shine: u8) -> i64 {
    match (shine & 31).count_ones() {
        5 => 0,
        n => 50 + 25 * i64::from(n),
    }
}

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Purchase {
    Spool,
    Outfit,
    Shine(u8),
}

impl Atelier {
    pub fn cap(&self) -> i64 {
        (self.outfits() * self.chest().len() + self.hat().len()) as i64
    }

    pub fn spool_price(&self) -> i64 {
        10_i64.saturating_add(5_i64.saturating_mul(self.spools))
    }

    pub fn outfit_price(&self) -> i64 {
        PRICES.get(self.opened).copied().unwrap_or(0)
    }

    /// Покупки в общем кошельке дополняют открытое в прежней игре.
    pub fn unlock(&mut self, spools: i64, outfits: usize) {
        self.spools = self.spools.max(spools);
        self.opened = self.opened.max(outfits.min(OUTFITS));
    }

    pub fn price(&self, purchase: Purchase, shine: u8) -> Result<i64, String> {
        match purchase {
            Purchase::Spool if self.threads() < self.cap() => Ok(self.spool_price()),
            Purchase::Spool if self.opened == 1 => Err("Ниток хватает на рисунок и шапку".into()),
            Purchase::Spool => Err("Ниток хватает на все наряды и шапку".into()),
            Purchase::Outfit if self.opened == OUTFITS => Err("Все наряды уже твои".into()),
            Purchase::Outfit => Ok(self.outfit_price()),
            Purchase::Shine(kind) => {
                let title = name(kind).ok_or("Такой блестящей нитки нет")?;
                if shine & (1 << (kind - 1)) != 0 {
                    return Err(format!("{title} нитка у тебя уже есть"));
                }
                Ok(shine_price(shine))
            }
        }
    }

    /// При отказе и баланс, и гардероб остаются прежними.
    pub fn buy(
        &mut self,
        purchase: Purchase,
        shine: &mut u8,
        fish: &mut i64,
    ) -> Result<(), String> {
        let price = self.price(purchase, *shine)?;
        if *fish < price {
            return Err(format!("Нужно {price} рыбок, а у тебя {fish}"));
        }
        *fish -= price;
        match purchase {
            Purchase::Spool => self.spools += 1,
            Purchase::Outfit => self.opened += 1,
            Purchase::Shine(kind) => *shine = (*shine & 31) | (1 << (kind - 1)),
        }
        Ok(())
    }
}
