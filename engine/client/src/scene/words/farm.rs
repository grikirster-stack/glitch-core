//! Что о себе рассказывают постройки хозяйства. Смысл — из `status_text` и `logic_hint` их
//! скриптов в scripts/machines.
use mur_glitch_core::{
    catalog::{
        balance::{BARREL_CAP, SIREN_RECHARGE, SPORE_BED_TRAY},
        Item,
    },
    world::{petal, GameWorld, PressState, Work, COLORS, RAINBOW},
};

/// Как дела у постройки. `None` — рассказать ей нечего.
pub(super) fn status(world: &GameWorld, i: usize) -> Option<String> {
    let building = &world.buildings[i];
    let percent = (building.progress * 100. + 0.0001) as i32;
    Some(match &building.work {
        Work::SporeBed(_) | Work::Press(_) | Work::Bud(_) if building.broken => {
            "Помято налётом: почини камнем".into()
        }
        Work::SporeBed(bed) if bed.tray >= SPORE_BED_TRAY => "Лоток грядки полон".into(),
        Work::SporeBed(bed) if !bed.lit => "Грядке нужен белый луч".into(),
        Work::SporeBed(_) => format!("Волокно растёт: {percent} %"),
        Work::Press(press) => match press.state() {
            PressState::Working => format!("Пресс работает: {percent} %"),
            state => pressed(state).into(),
        },
        Work::Barrel(barrel) if !barrel.open => "Бочке нужно открытое небо".into(),
        Work::Barrel(_) if world.rain() <= 0. => "В этом краю дождя нет".into(),
        Work::Barrel(barrel) => {
            format!("В бочке воды {} из {BARREL_CAP} вёдер", barrel.buckets())
        }
        Work::Siren(siren) if siren.is_ready() => "Сирена заряжена".into(),
        Work::Siren(siren) if siren.charging => {
            let left = (SIREN_RECHARGE - siren.charge).ceil();
            format!("Сирена заряжается: {left} с")
        }
        Work::Siren(_) => "Сирене нужен луч".into(),
        Work::Bud(bud) if bud.bloom != 0 => format!("Раскрылся {} цветок", color(bud.bloom)),
        Work::Bud(bud) if bud.lit != 0 => {
            let [_, beam] = COLORS[usize::from(bud.lit)];
            format!("Росток растёт под {beam} лучом: {percent} %")
        }
        Work::Bud(bud) if bud.grow > 0. => format!("Росток ждёт луч: {percent} %"),
        Work::Bud(_) => "Росток света ждёт луч".into(),
        Work::FlowerLamp(lamp) if lamp.petal != 0 => {
            format!("Фонарик светит: {}", color(lamp.petal))
        }
        Work::FlowerLamp(_) => "Фонарик пуст: вложи лепесток".into(),
        Work::Lamp(..) if world.is_lamp_soiled(building.cell) => super::birds::SOILED.into(),
        Work::Dispenser(dispenser) if dispenser.locked => "Сундук рядом чужой".into(),
        Work::Dispenser(dispenser) if dispenser.empty => "Сундук рядом пуст".into(),
        Work::Dispenser(dispenser) => match dispenser.waits {
            Some(item) => {
                let name = world.catalog.item_name(item);
                format!("Раздатчик ждёт: {name} у носика")
            }
            None if dispenser.gift => "Дарит вещь любому".into(),
            None => "Бросает вещь по лучу".into(),
        },
        Work::Charge(charge) => super::blast::status(charge),
        Work::Goal(score) => super::balls::goals(score),
        Work::Hoop(score) => super::balls::hits(score),
        _ => return None,
    })
}

/// Что с этой постройкой сделает клавиша E. `None` — только расскажет, как у неё дела.
pub(super) fn deed(world: &GameWorld, i: usize) -> Option<&'static str> {
    let held = world.bag.selected_stack().item;
    let has_petal = (1..=RAINBOW).any(|color| petal(color) == held);
    match &world.buildings[i].work {
        Work::Barrel(barrel) => (barrel.buckets() > 0).then_some("набрать ведро"),
        Work::Siren(siren) => siren.is_ready().then_some("включить"),
        Work::Bud(bud) => (bud.bloom != 0).then_some("сорвать лепестки"),
        Work::FlowerLamp(_) => has_petal.then_some("вложить лепесток"),
        Work::Dispenser(dispenser) => Some(match (held, dispenser.gift) {
            (Item::FLOWER, true) => "снять цветок",
            (Item::FLOWER, false) => "повязать цветок",
            _ => "повернуть",
        }),
        Work::Charge(charge) => Some(super::blast::deed(charge)),
        Work::Goal(_) | Work::Hoop(_) => Some("обнулить счёт"),
        Work::Piano(_) => Some("сыграть"),
        // Их включает луч или лапа сверху, а клавиша E с ними ничего не делает.
        Work::Lamp(..) | Work::Launcher(_) | Work::Plate(_) => None,
        _ => Some("нажать"),
    }
}

/// Чем занят пресс.
pub(super) fn pressed(state: PressState) -> &'static str {
    match state {
        PressState::Idle => "Пресс ждёт волокно",
        PressState::Working => "Пресс работает",
        PressState::Full => "Пресс: панели некуда класть",
        PressState::WrongSide => "Пресс: волокно не с той стороны",
    }
}

fn color(bloom: u8) -> &'static str {
    COLORS[usize::from(bloom)][0]
}
