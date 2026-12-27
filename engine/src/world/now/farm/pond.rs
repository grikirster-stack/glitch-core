//! Свой пруд пуст (`FarmGoal._pond_step` из scripts/world/farm_goal.gd): рыба сама в нём не заведётся.
//! Есть две рыбки в копилке или в кошельке — выпустить их у удочки, а нет — ведро, вода, рыбка из озера
//! в ведре и обратно, и так дважды.

use super::{
    super::{middle, Card},
    build::READY,
    Step,
};
use crate::{
    catalog::{balance::FISH_MIN, Item},
    world::GameWorld,
    worldgen::Cell,
};

/// Ступени дороги к малькам. Сырья на ведро и на удочку всегда меньше, чем стоит готовая удочка.
const ROD: i32 = 500;
const ROD_STANDS: i32 = 600;
const BUCKET: i32 = READY;
const WATER: i32 = 2000;
const FRY: i32 = 3000;
const RELEASED: i32 = 10_000;

impl GameWorld {
    /// Шаг к малькам для пруда у этой удочки. `None` — рыбы взять негде.
    pub(super) fn pond_step(&self, i: usize) -> Option<Step> {
        const ENOUGH: &str = "Двух хватит — дальше рыба разведётся сама";
        let rod = self.rod(i)?;
        let here = self.buildings[i].cell;
        let pond = Cell {
            x: here.x + rod.water.0,
            y: here.y + rod.water.1,
        };
        let done = rod.fish * RELEASED;
        let count = |item| self.bag.count_of(item);
        let step = |text, icon, cell, more, detail| {
            let card = Card::new(text, icon, Some(middle(cell))).told(detail);
            Some(Step::new(card.titled("Пруд ждёт мальков"), done + more))
        };
        // О рыбках — со счётом: сколько их уже в пруду.
        let fry = |text, cell, more, detail| {
            let step: Option<Step> = step(text, Item::BUCKET_FISH, cell, more, detail);
            step.map(|step| Step {
                card: step.card.counted(rod.fish as u32, FISH_MIN as u32),
                ..step
            })
        };
        if count(Item::BUCKET_FISH) > 0 {
            return fry("Выпусти рыбку в пруд", pond, FRY, ENOUGH);
        } else if rod.fish < 1 && self.has_fry(i) {
            return fry("Выпусти двух рыбок у удочки", here, FRY, ENOUGH);
        }
        let other = self.rod_for_fry(i).map(|n| self.buildings[n].cell);
        let shore = other.or_else(|| self.fish_lake(pond))?;
        // Рюкзак полон — ведро или удочка упали под ноги.
        for item in [
            Item::BUCKET_FISH,
            Item::BUCKET_WATER,
            Item::BUCKET,
            Item::WORK_ROD,
        ] {
            let has = count(item) > 0 || item == Item::WORK_ROD && other.is_some();
            if let Some(lost) = self.lost(item).filter(|_| !has) {
                return Some(Step::new(lost.titled("Пруд ждёт мальков"), done));
            }
        }
        let make = |item, more| {
            let Step { card, done: parts } = self.make_thing(item)?;
            let step = Step::new(card, done + more + parts);
            Some(step.toward(item, "Пруд ждёт мальков"))
        };
        if count(Item::BUCKET_WATER) > 0 {
            if other.is_some() {
                let how = "Ведро воды — в лапу, потом закинь удочку";
                fry("Поймай рыбку в ведро", shore, WATER + ROD_STANDS, how)
            } else if count(Item::WORK_ROD) > 0 {
                let why = "Там есть рыба — поймай двух для своего пруда";
                step(
                    "Поставь удочку у озера",
                    Item::WORK_ROD,
                    shore,
                    WATER + ROD,
                    why,
                )
            } else {
                make(Item::WORK_ROD, WATER)
            }
        } else if count(Item::BUCKET) > 0 {
            let why = "В ведре с водой рыбка доедет до пруда";
            step(
                "Зачерпни ведро воды",
                Item::BUCKET_WATER,
                shore,
                BUCKET,
                why,
            )
        } else {
            make(Item::BUCKET, 0)
        }
    }
}
