//! Слова, которыми мир отвечает игроку. Длиннее 45 букв не влезет между кнопками.
use mur_glitch_core::{
    beams::{Device, BLUE, GREEN, RED},
    catalog::{
        balance::{BLINK_TICKS, DELAY_TICKS, LOGIC_HZ},
        Machine,
    },
    paws::Refusal,
    world::{Deed, Denial, GameWorld, Reply, Taken, Work},
    worldgen::Cell,
};

/// Почему у лап ничего не вышло.
pub(super) fn refusal(why: Refusal) -> &'static str {
    match why {
        Refusal::Far => "Далеко",
        Refusal::Busy => "Занято",
        Refusal::Hero => "Пересекается с героем",
        Refusal::Guarded => "Это фундамент Мурграда, копать нельзя",
        Refusal::NoVent => "Решётку ставят на вентиляцию",
        Refusal::NotSnow => "Шейпер лепит только снег",
        Refusal::NotWater => "Наведи на воду",
        Refusal::Lava => "Лаву не зачерпнуть: горячо!",
        Refusal::Shallow => "Воды тут на донышке",
        Refusal::NoRoom => "Сюда воду не вылить: клетка занята",
        Refusal::Full => "Котик сыт, здоровье полное",
        Refusal::Blocked => "",
    }
}

/// Почему постройка не встала, не повернулась или не далась в лапы.
pub(super) fn denial(why: Denial) -> &'static str {
    match why {
        Denial::Busy => "Сюда нельзя поставить",
        Denial::Wet => "В воде и в лаве постройка не стоит",
        Denial::Cramped => "Тут тесно: нужно пустое место",
        Denial::Soil => "Росток света сажают на траву или землю",
        Denial::Permanent => "Это постройка базы, её не трогают",
        Denial::Kept => "Это штука соседа, её можно только крутить",
        Denial::NotEmpty => "Сундук не пуст",
        Denial::Shared => "Доска порта общая, её не забрать",
        Denial::Unready => "Эта постройка пока не работает",
    }
}

pub(super) fn taken(world: &GameWorld, taken: Taken) -> String {
    let name = world.catalog.item_name(taken.item);
    let lens = if taken.lens { " и линза" } else { "" };
    if taken.dropped {
        format!("Рюкзак полон: {name}{lens} у ног")
    } else {
        format!("Забрано: {name}{lens}")
    }
}

/// Что сделает клавиша E. Разобрать постройку проще клавишей X, поэтому об этом молчим.
pub(super) fn deed(deed: Deed) -> Option<&'static str> {
    match deed {
        Deed::Door | Deed::Open => Some("открыть"),
        Deed::Repair => Some("чинить"),
        Deed::Use => Some("нажать"),
        Deed::Dismantle => None,
    }
}

/// Что вышло от клавиши E. Пусто — видно и без слов.
pub(super) fn reply(world: &GameWorld, reply: Reply) -> String {
    match reply {
        Reply::Switched(cell) => switched(world, cell).unwrap_or_default(),
        Reply::Blocked(_) => refusal(Refusal::Hero).into(),
        Reply::Loaded(cell) => {
            let kind = world.building_at(cell).map(|i| world.buildings[i].kind);
            let lens = kind == Some(Machine::Pharos);
            let words = if lens {
                "Линза вставлена"
            } else {
                "Топливо загружено"
            };
            words.into()
        }
        Reply::Full(_) => "Топка полна".into(),
        Reply::Unfit(_) => "Горелка жжёт уголь, медную руду, кристаллы".into(),
        Reply::Repaired(cell) => {
            let building = world.building_at(cell).map(|i| &world.buildings[i]);
            building.map_or(String::new(), |building| {
                format!("Ремонт: {:.0} из {:.0}", building.hp, building.max_hp)
            })
        }
        // Сундук открывает окно, слова ему не нужны.
        Reply::Foreign(cell) if chest_at(world, cell) => String::new(),
        Reply::Taken(_) => String::new(),
        Reply::Foreign(_) => "Это пока не работает".into(),
    }
}

/// Стоит ли в клетке постройка с ячейками.
pub(super) fn chest_at(world: &GameWorld, cell: Cell) -> bool {
    let building = world.building_at(cell).map(|i| &world.buildings[i]);
    building.is_some_and(|building| building.chest.is_some())
}

/// Как постройка настроена теперь.
fn switched(world: &GameWorld, cell: Cell) -> Option<String> {
    let i = world.building_at(cell)?;
    let placed = &world.beams.placed()[i];
    let dir = usize::from(placed.dir);
    let seconds = |ticks: &[i32]| f64::from(ticks[dir % ticks.len()]) / f64::from(LOGIC_HZ);
    let choose = |on, yes: &str, no: &str| if on { yes } else { no }.to_owned();
    Some(match (&world.buildings[i].work, &placed.device) {
        (Work::Burner(burner), _) => {
            choose(burner.enabled, "Горелка включена", "Горелка выключена")
        }
        (Work::Pharos(pharos), _) => {
            choose(pharos.lamp_off, "Прожектор погашен", "Прожектор горит")
        }
        (Work::Sensor(_), _) => {
            let modes = [
                "днём",
                "ночью",
                "при враге",
                "когда ящик полон",
                "при чужом",
                "когда пусто",
            ];
            format!("Датчик пускает луч {}", modes.get(dir)?)
        }
        (_, Device::Accumulator(store)) => {
            choose(store.giving, "Накопитель отдаёт", "Накопитель копит")
        }
        (_, Device::Ember { color: light, .. }) => format!("Огонёк: {} луч", color(*light)),
        (_, Device::Glass { filter, .. }) => format!("Стекло пропускает {} луч", color(*filter)),
        (_, Device::Shutter { yes, .. }) => choose(
            *yes,
            "Луч в бок открывает заслонку",
            "Луч в бок закрывает заслонку",
        ),
        (_, Device::Mirror { split }) => choose(
            *split,
            "Зеркало раздваивает луч",
            "Зеркало поворачивает весь луч",
        ),
        (_, Device::Delay(_)) => format!("Задержка {:.1} с", seconds(&DELAY_TICKS)),
        (_, Device::Blinker { .. }) => {
            let half = seconds(&BLINK_TICKS);
            format!("Мигалка: {half:.1} с горит, {half:.1} с нет")
        }
        _ => return None,
    })
}

fn color(mask: u8) -> &'static str {
    const YELLOW: u8 = RED | GREEN;
    const MAGENTA: u8 = RED | BLUE;
    const CYAN: u8 = GREEN | BLUE;
    match mask {
        RED => "красный",
        GREEN => "зелёный",
        BLUE => "синий",
        YELLOW => "жёлтый",
        MAGENTA => "пурпурный",
        CYAN => "голубой",
        _ => "белый",
    }
}
