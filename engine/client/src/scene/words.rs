//! Слова, которыми мир отвечает игроку. Строка длиннее 45 букв переносится. `touch` — играют
//! пальцами: кнопки там называются иначе.
pub(super) mod balls;
pub(super) mod birds;
pub(super) mod blast;
pub(super) mod cable;
mod crew;
mod farm;
pub(super) mod flasks;
pub(super) mod fountain;
mod kitchen;
#[cfg(test)]
mod languages;
pub(super) mod potions;
pub(super) mod rainbow;
pub(super) mod rocket;
pub(super) mod ski;
pub(super) mod wings;

use mur_glitch_core::{
    beams::{Device, BLUE, GREEN, RED},
    body::center,
    catalog::{
        balance::{BLINK_TICKS, DELAY_TICKS, LOGIC_HZ},
        Item, Machine,
    },
    inventory::Inventory,
    paws::Refusal,
    scheme::PAGES,
    world::{
        rental_limit_words, Barren, Clock, Console, Deed, Denial, FarmEvent, GameWorld, Plight,
        Reply, Taken, Target, Tended, Work, Worm,
    },
    worldgen::{Cell, PlantKind},
};

/// Садовница подарила росток света.
const LIGHT_BUD: &str =
    "Мятка дарит росток света! Посади его и посвети лучом: какого цвета луч — такого будет цветок";
pub(super) const FAR_DOOR: &str = "Подойди к двери — и войдёшь";

/// Тень гонится за котиком: чем отбиться.
pub(super) fn warning(touch: bool) -> &'static str {
    if touch {
        "Тень рядом! Тап по ней - бить лапой"
    } else {
        "Тень рядом! ЛКМ по ней - бить лапой"
    }
}

/// Котик засыпает на ходу, а потом — просто устал.
pub(super) const SLEEPY: &str = "Котик засыпает на ходу! Скорее на лежанку";
pub(super) const TIRED: &str = "Котик устал: пора на лежанку";
/// Первый раз лёг в сумерках или ночью.
pub(super) const NIGHT_SLEEP: &str =
    "Ночь не проспать: время идёт как шло. Лежанка снимает усталость и лечит";

/// Дом того, у кого стоит Радужное ядро, — у ядра.
pub(super) const BY_CORE: &str = "Котик проснулся у ядра. Мешок с вещами ждёт там, где он прилёг";

/// Что случилось с самим котиком. О гибели говорит экран передышки.
pub(super) fn plight(plight: Plight, touch: bool) -> Option<&'static str> {
    Some(match plight {
        Plight::Tired => "Котик устал и зевает. Пора на лежанку, а вишня чуть-чуть бодрит",
        Plight::Drowsy => "Котик засыпает на ходу! Ещё чуть-чуть — и уснёт прямо тут",
        Plight::Collapsed => "Котик свалился с ног и уснул. На лежанке спать быстрее и безопаснее",
        Plight::Slept if touch => "Мур-р… Котик уснул на лежанке. Проснуться — прыжок",
        Plight::Slept => "Мур-р… Котик уснул на лежанке. Проснуться — пробел",
        Plight::Fresh => "Котик ещё бодрый, спать не хочется. Приходи, когда устанет!",
        Plight::Rested => "Котик выспался — бодрый и весёлый!",
        Plight::Groggy => "Котик проснулся, но не выспался. На лежанке сон быстрее",
        Plight::Roused => "Котик проснулся раньше времени",
        Plight::Sound => "Котик крепко спит… Проснётся, когда чуть отдохнёт",
        Plight::Startled => "Ай! Котика разбудили",
        Plight::Spared => "Девять жизней! Котик устоял. До рассвета подарок отдыхает",
        Plight::Cradled => "Котёнок подхватил тебя у самой земли! В новом мире не пропадают",
        Plight::Caught => "Звезда подхватила котика! На звёздах не пропадают",
        Plight::Home => "Котик проснулся в лагере. Мешок с вещами ждёт там, где он прилёг",
        Plight::Fell => return None,
    })
}

/// Время суток (`Game.phase_name`). На иных звёздах солнце не двигается.
pub(super) fn hour(clock: &Clock) -> &'static str {
    match clock.sun() {
        _ if clock.held.is_some() && clock.is_night() => "всегда ночь",
        ..0.3 if clock.held.is_some() => "всегда утро",
        _ if clock.held.is_some() => "всегда день",
        _ if clock.is_night() => "ночь",
        _ if clock.is_dusk() => "сумерки",
        ..0.3 => "утро",
        ..0.55 => "день",
        _ => "вечер",
    }
}

/// То же в новом мире котёнка: солнце там ходит, только когда об этом попросят цветок.
pub(super) fn cradle_hour(clock: &Clock) -> &'static str {
    match clock.sun() {
        _ if clock.is_night() => "вечер",
        ..0.3 => "утро",
        ..0.55 => "день",
        _ => "сумерки",
    }
}

/// В новом мире не раскопать ни поляну, ни имена, ни деревца с лианами.
pub(super) const KEPT: &str = "Это пусть останется: копай чуть в стороне!";

/// Почему у лап ничего не вышло.
pub(super) fn refusal(why: Refusal) -> &'static str {
    match why {
        Refusal::Far => "Далеко",
        Refusal::Busy => "Занято",
        Refusal::Hero => "Тут стоит котик: отойди на шаг",
        Refusal::Guarded => "Это фундамент Мурграда, копать нельзя",
        Refusal::Yard => "Здесь хозяйство соседа по ярмарке",
        Refusal::NoVent => "Решётку ставят на вентиляцию",
        Refusal::NotSnow => {
            "Шейпер лепит только снег: снежный блок, горку, полублок (снег копают в краю «Снег»)"
        }
        Refusal::NotWater => "Наведи на воду",
        Refusal::Lava => {
            "Лаву ведром не зачерпнуть: горячо! Её остужает вода — вылей на лаву полное ведро"
        }
        Refusal::Shallow => "Воды тут на донышке",
        Refusal::NoRoom => "Сюда воду не вылить: клетка занята",
        Refusal::Full => "Котик сыт, здоровье полное",
        // Чей это пруд, говорит мир.
        Refusal::Blocked | Refusal::Pond => "",
    }
}

/// Почему постройка или растение не дались в лапы.
pub(super) fn denial(world: &GameWorld, why: Denial, held: Item) -> String {
    match why {
        Denial::Barred(owner) => return world.barred_words(owner),
        Denial::Settings(owner) => return world.settings_words(owner),
        Denial::Blast(haven) => return blast::refusal(world, haven),
        Denial::Busy => "Сюда нельзя поставить",
        Denial::Wet => "В воде и в лаве постройка не стоит",
        Denial::RentalLimit(cap) => rental_limit_words(cap),
        Denial::Cramped if held == Item::STATUE => {
            "Памятнику нужно место: клетка и ещё три над ней — пустые"
        }
        Denial::Cramped if held == Item::PYLON => {
            "Опоре нужно место: клетка и ещё две над ней — пустые"
        }
        Denial::Cramped if held == Item::GOAL => {
            "Воротам нужно место: клетка и ещё две над ней — пустые"
        }
        Denial::Cramped if held == Item::HOOP => {
            "Кольцу нужно место: клетка и три над ней — пустые, и сбоку наверху свободно"
        }
        Denial::Cramped if matches!(held, Item::SKI_RENTAL | Item::SCOREBOARD) => {
            "Тут тесно: нужна клетка и пустое место над ней"
        }
        Denial::Cramped => "Тут тесно: нужно пустое место",
        Denial::Soil => "Росток света сажают на траву или землю",
        Denial::Permanent => "Это постройка базы, её не трогают",
        Denial::Kept => "Это штука соседа, её можно только крутить",
        Denial::NotEmpty => "Сундук не пуст: вынь из него всё — тогда заберёшь",
        Denial::Shared => "Доска порта общая, её не забрать",
        Denial::Foreign => "Это хозяйство другого котика, его не забрать",
        Denial::Inhabited(name) => {
            let name = Worm::name_of(name);
            return format!(
                "В норе живёт {name}. Позови его в другую нору — тогда эту можно забрать"
            );
        }
        Denial::Post => match world.charter() {
            Some(charter) => return format!("Это табличка: тут живёт {}", charter.name),
            None => "Эту табличку не забрать",
        },
        Denial::Soiled => birds::SOILED,
        Denial::Fused => blast::BURNS,
        Denial::Barren(why) => barren(why),
        Denial::Anchor => "Дерево держит лиану, его не рубят",
        Denial::Orchard => "Это сад соседей по ярмарке",
        Denial::Fixed(PlantKind::Cow) => "Коровку не обижают: подои её",
        Denial::Fixed(PlantKind::Boletus) => "Грибницу не рубят: собери боровики",
        Denial::Fixed(_) => "Гнездо не трогают: возьми яйца",
    }
    .into()
}

/// Почему семечко здесь не посадить.
fn barren(why: Barren) -> &'static str {
    match why {
        Barren::Filled => "Сажают в пустую клетку над землёй",
        Barren::NoSand => "Пальма растёт только на песке",
        Barren::NoSoil => "Сажают на траву или землю",
        Barren::Covered => "Над ростком нужно место",
        Barren::Taken => "Тут уже растёт, посади рядом",
        Barren::Close => "Слишком близко к другому растению",
        Barren::Crowded => "Дереву тесно: оставь клетку до соседа",
        Barren::Fountain => "Тут фонтан, посади в стороне",
    }
}

/// Плашка жителя.
pub(super) fn talk(name: &str) -> String {
    format!("{name}. E - поговорить")
}

/// На почте Снега ждёт письмо, и тот, кому оно.
pub(super) fn take_letter(name: &str) -> String {
    format!("{name}. E - взять письмо")
}

pub(super) fn give_letter(name: &str) -> String {
    format!("{name}. E - отдать письмо")
}

/// В вечер друзей клавиша E у печки поднимает котика к ним на крышу.
pub(super) fn climb(name: &str) -> String {
    format!("{name}. E - залезть на крышу к друзьям")
}

/// Он уже там.
pub(super) fn on_the_roof(touch: bool) -> &'static str {
    if touch {
        "E - поговорить, прыжок - слезть"
    } else {
        "E - поговорить, пробел - слезть"
    }
}

/// Что вышло, когда растение срубили или посадили. `tip` — про ателье ещё не говорили, и нашивка здесь
/// поможет: если её нет, скажем, где её вышить. Второе — сказали ли.
pub(super) fn tended(world: &GameWorld, tended: Tended, tip: bool) -> (String, bool) {
    match tended {
        Tended::Felled { plant: number, .. } => match world.plants[number].kind {
            PlantKind::Wheat => ("Колоски срезаны. Посади колосок".into(), false),
            kind => (
                format!("Срублено: {}. Посади семечко", world.plant_name(kind)),
                false,
            ),
        },
        Tended::Sown { plant, seed } => sown(world.plants[plant].kind, seed, world.sower.dna, tip),
    }
}

/// Нитки палитры ателье по номеру (`Atelier.PALETTE_NAMES`).
const THREADS: [&str; 16] = [
    "ластик",
    "белый",
    "чёрный",
    "серый",
    "красный",
    "оранжевый",
    "жёлтый",
    "салатовый",
    "зелёный",
    "бирюзовый",
    "голубой",
    "синий",
    "фиолетовый",
    "розовый",
    "коричневый",
    "персиковый",
];

/// ДНК словами — цвета нашивки по убыванию: «красный, жёлтый и белый» (`Dna.words_pack`).
fn colors(dna: i64) -> String {
    let mut names: Vec<&str> = Vec::new();
    for thread in mur_glitch_core::dna::threads(dna) {
        let name = THREADS[thread % THREADS.len()];
        if !names.contains(&name) {
            names.push(name);
        }
    }
    match names[..] {
        [a, b] => format!("{a} и {b}"),
        [a, b, c] => format!("{a}, {b} и {c}"),
        _ => names.concat(),
    }
}

/// Что сказать посадившему семечко `seed`, из которого растёт `grows` (`_seed_note` из player.gd): край растит
/// своё — что вырастет; дерево взяло ДНК — её цвета; нашивки нет — один раз за игру, где её вышить. Второе —
/// сказано ли про ателье.
fn sown(grows: PlantKind, seed: PlantKind, dna: i64, tip: bool) -> (String, bool) {
    if grows != seed {
        let local = match grows {
            PlantKind::Spruce => "Посажено! В этом краю растут ёлочки — вырастет ёлочка.",
            PlantKind::Mushroom => {
                "Посажено! В этом краю вместо деревьев грибы — вырастет гигантский гриб."
            }
            _ => "Посажено! В этом краю растут пальмы — вырастет пальма.",
        };
        return match dna {
            0 => (local.into(), false),
            dna => (
                format!("{local} Росток взял твою ДНК — {}.", colors(dna)),
                false,
            ),
        };
    }
    let line = match (seed, dna) {
        (PlantKind::Wheat, _) => "Посажено! Скоро тут вырастут колоски.".into(),
        (seed, _) if !seed.takes_dna() => "Посажено! Росток вырастет в дерево.".into(),
        (_, 0) if tip => {
            let line = "Посажено! Вышей нашивку в ателье (главное меню) — деревья будут расти по твоей ДНК.";
            return (line.into(), true);
        }
        (_, 0) => "Посажено! Росток вырастет в дерево.".into(),
        (_, dna) => format!(
            "Посажено! Росток взял твою ДНК — {}: вырастет по твоей нашивке.",
            colors(dna)
        ),
    };
    (line, false)
}

/// Рюкзак полон, а вещь рядом лежит. Ей срока нет, а место добавит навык, если он ещё не выучен.
pub(super) fn crammed(world: &GameWorld) -> String {
    let more = if world.bag.open() < Inventory::SIZE {
        " или выучи «Большой рюкзак» (пауза → «Навыки котика»)"
    } else {
        ""
    };
    format!("Рюкзак полон: что не влезло, подождёт на земле. Сложи лишнее в сундук{more}.")
}

pub(super) fn taken(world: &GameWorld, taken: Taken) -> String {
    let mut name = world.catalog.item_name(taken.item).to_owned();
    if taken.count > 1 {
        // Выросшая копилка возвращается вместе с теми, что в неё вложили.
        name += &format!(" ×{}", taken.count);
    }
    let lens = if taken.lens { " и линза" } else { "" };
    if taken.dropped {
        format!("Рюкзак полон: {name}{lens} у ног")
    } else {
        format!("Забрано: {name}{lens}")
    }
}

/// Что сделает клавиша E. Разобрать постройку проще клавишей X, поэтому об этом молчим.
pub(super) fn deed(world: &GameWorld, target: Target) -> Option<&'static str> {
    let kind = |i: usize| world.buildings[i].kind;
    match target.deed {
        Deed::Bell => Some("позвонить в колокольчик"),
        Deed::Grave if has_flower(world) => Some("положить цветок"),
        Deed::Grave => Some("прочитать"),
        Deed::Open if world.building_at(target.cell).map(kind) == Some(Machine::CatBed) => {
            Some("поспать")
        }
        Deed::Open if world.neuron(target.cell).is_some() => Some("веса"),
        Deed::Open if console(world, target.cell).is_some() => {
            Some(console(world, target.cell)?.plate().1)
        }
        Deed::Open if world.display(target.cell).is_some() => Some("написать"),
        Deed::Door | Deed::Open => Some("открыть"),
        Deed::Repair => Some("чинить"),
        Deed::Read => Some("прочитать (держи)"),
        Deed::Launch => rainbow::deed(world),
        Deed::Collect => Some("собрать"),
        Deed::Load | Deed::Use => {
            let i = world.building_at(target.cell)?;
            let building = &world.buildings[i];
            match (target.deed, &building.work) {
                (Deed::Load, Work::Press(_)) => Some("положить волокно"),
                (Deed::Load, _) => Some("положить"),
                (_, Work::Oven(_) | Work::Cauldron(_)) => kitchen::deed(world, building),
                (_, Work::Burner(burner)) => {
                    let feeds = burner.burns(world.bag.selected_stack().item);
                    let kindles = burner.is_out() && world.bag.count_of(Item::COAL) > 0;
                    match (feeds, burner.is_out()) {
                        (true, false) => Some("подбросить"),
                        _ if feeds || kindles => Some("растопить"),
                        _ => None,
                    }
                }
                _ if building.kind == Machine::Pylon => cable::deed(world, target.cell),
                _ => farm::deed(world, i),
            }
        }
        Deed::Visit => crew::deed(world, world.building_at(target.cell)?),
        // У растения, мячика, жителя, радистов, домика у лагеря, котёнка звезды и гостя с неё, тех, кто ждёт в новом мире,
        // Большого Мура, червя, гондолы, проката, фонтана, комнаты, лапы из озера, светящейся земли и станции главы свои
        // подсказки.
        Deed::Operate(_)
        | Deed::Paw
        | Deed::Knock
        | Deed::Pick
        | Deed::Ball
        | Deed::Giant
        | Deed::Neighbour
        | Deed::Aerial
        | Deed::Lodge
        | Deed::Postbox
        | Deed::Clues
        | Deed::Pal
        | Deed::Host
        | Deed::Guest
        | Deed::Talk
        | Deed::Treat
        | Deed::Ride
        | Deed::Rent
        | Deed::Statue
        | Deed::Fountain
        | Deed::Dismantle => None,
        // Дела во дворе соседа по ярмарке: про них говорит `neighbor_words`.
        Deed::Heist | Deed::Scheme => None,
        Deed::Enter | Deed::Leave | Deed::Handle(_) => None,
    }
}

/// Держат ли у этой вещи E, а не нажимают разок.
pub(super) fn is_held(world: &GameWorld, deed: Deed) -> bool {
    match deed {
        Deed::Launch => world.core_waits(),
        Deed::Read | Deed::Repair => true,
        _ => false,
    }
}

/// Цветок в лапе: у могилки его кладут, а не читают надпись.
pub(super) fn has_flower(world: &GameWorld) -> bool {
    world.bag.selected_stack().item == Item::FLOWER
}

/// Могилка в лапах: как её поставить.
pub(super) fn carried(touch: bool) -> &'static str {
    if touch {
        "Могилка в лапах: тап по земле — поставить"
    } else {
        "Могилка в лапах: X по земле — поставить"
    }
}

/// Что котику делать у постройки соседа по ярмарке: снять рыбку с копилки или подсмотреть схему.
pub(super) fn neighbor_words(world: &GameWorld, target: Target) -> Option<String> {
    match target.deed {
        Deed::Heist if world.is_heist_red(target.cell) => Some("Замок горит — замри!".into()),
        Deed::Heist => Some("E - снять рыбку, пока замок погас".into()),
        Deed::Scheme => {
            let title = PAGES[world.neighbor_scheme(target.cell)?].title;
            Some(format!("E - подсмотреть схему «{title}»"))
        }
        _ => None,
    }
}

/// Как у постройки дела. `None` — рассказать ей нечего.
pub(super) fn status(world: &GameWorld, cell: Cell) -> Option<String> {
    let i = world.building_at(cell)?;
    if world.is_foreign_chest(i) {
        let (state, hint) = if world.has_signs(i) {
            ("Замок", "угадай три значка")
        } else {
            ("Заперт", "чужой сундук")
        };
        // Хозяина давно нет: скоро сундук станет общим, и это важнее.
        return Some(match world.lapse_hint(i) {
            Some(soon) => format!("{state}, {soon}"),
            None => format!("{state}: {hint}"),
        });
    }
    match world.buildings[i].kind {
        Machine::Pylon => return cable::status(world, cell),
        Machine::Neuron => {
            let state = if world.neuron(cell)?.firing {
                "ГОРИТ"
            } else {
                "не горит"
            };
            return Some(format!("Нейрон {state}"));
        }
        Machine::Clockwork => return Some(world.console(i)?.plate().0),
        Machine::Scoreboard => return Some(ski::status(world)),
        Machine::RainbowCore => return Some(rainbow::status(world)),
        Machine::Storage => {
            let (done, all) = (world.cargo_done(), world.voyage.cargo.len());
            // У порта билет на готовый рейс, а не стройка.
            return Some(match world.is_port() && world.voyage.board == Some(cell) {
                true if world.is_ticket_free() => "Порт: куда летит котолёт".into(),
                true => format!("Порт: билет на котолёт {done}/{all}"),
                false => format!("Склад: груз для котолёта {done}/{all}"),
            });
        }
        _ => (),
    }
    if let Work::Burner(burner) = &world.buildings[i].work {
        return burner.is_out().then(|| "Горелка ждёт топлива".into());
    }
    let farm = farm::status(world, i).or_else(|| crew::status(world, i));
    let farm = farm.or_else(|| super::echo::piano(world, i));
    farm.or_else(|| kitchen::status(world, &world.buildings[i]))
}

/// Что делает правая кнопка мыши у постройки, если об этом стоит напомнить.
pub(super) fn turn(world: &GameWorld, cell: Cell) -> Option<&'static str> {
    let i = world.building_at(cell)?;
    match world.buildings[i].kind {
        Machine::Neuron => return Some("ПКМ - повернуть"),
        Machine::Piano => return Some("ПКМ - другая нота"),
        _ => (),
    }
    let is_free = world.workplace(i)?.worker.is_none();
    (world.buildings[i].kind == Machine::Cart && is_free).then_some("ПКМ - повернуть")
}

/// Видно ли постройку отсюда. Когда играют вместе, строка о чужом станке за тридевять земель ни к чему.
fn is_near(world: &GameWorld, Cell { x, y }: Cell) -> bool {
    const REACH: f64 = 640.;
    world.players() == 1 || center((x, y)).distance_to(world.hero.position) <= REACH
}

/// Что постройка сделала сама.
pub(super) fn event(world: &GameWorld, event: FarmEvent) -> Option<String> {
    match event {
        FarmEvent::Press(cell, state) => is_near(world, cell).then(|| farm::pressed(state).into()),
        FarmEvent::Salute(_) => None,
        FarmEvent::Brewed(brewed) => kitchen::brewed(world, brewed),
    }
}

/// Что вышло от клавиши E. Пусто — видно и без слов. `turn` — какой по счёту это рассказ:
/// котёл каждый раз говорит следующую строку.
pub(super) fn reply(world: &GameWorld, reply: Reply, turn: usize, touch: bool) -> String {
    let building = |cell| world.building_at(cell).map(|i| &world.buildings[i]);
    let nick = |grave: usize| &world.graves[grave].nick;
    match reply {
        // Надпись длинная, вторую половину скажут следом.
        Reply::Epitaph(i) => world.graves[i].epitaph()[..2].join(". "),
        Reply::Flowered(i) => format!("Цветок лёг на могилку {}. Мур!", nick(i)),
        Reply::Overgrown(i) => format!("На могилке {} уже полно цветов", nick(i)),
        Reply::Lifted(i) if touch => {
            format!("Могилка {} в лапах: тап по земле — поставить", nick(i))
        }
        Reply::Lifted(i) => format!("Могилка {} в лапах: X у земли — поставить", nick(i)),
        Reply::Settled(i) => format!("Могилка {} встала на новое место", nick(i)),
        Reply::Mourned => "Это могилка другого котика: в игре по сети переносят только свою".into(),
        Reply::Groundless => "Сюда могилку не поставить: нужна свободная клетка над землёй".into(),
        Reply::Distant => refusal(Refusal::Far).into(),
        Reply::Switched(cell) => switched(world, cell).unwrap_or_default(),
        Reply::Status(cell) => {
            let story = building(cell).and_then(|building| kitchen::story(world, building, turn));
            story.or_else(|| status(world, cell)).unwrap_or_default()
        }
        Reply::Blocked(_) => refusal(Refusal::Hero).into(),
        Reply::Dim => rainbow::help(world),
        Reply::Counting => "Отсчёт уже идёт".into(),
        Reply::Loaded(cell) => match building(cell).map(|building| &building.work) {
            Some(Work::Cauldron(cauldron)) => kitchen::added(world, cauldron),
            Some(Work::Oven(_)) => "Припасы в печке".into(),
            Some(Work::Pharos(_)) => "Линза вставлена".into(),
            Some(Work::Press(_)) => "Волокно в прессе".into(),
            _ => "Топливо загружено".into(),
        },
        Reply::Stocked(cell, returned) => match building(cell).map(|building| &building.work) {
            Some(Work::Oven(oven)) => kitchen::stocked(world, oven, returned),
            _ => String::new(),
        },
        Reply::Lacking(cell) => match building(cell).map(|building| &building.work) {
            Some(Work::Oven(oven)) => kitchen::lacking(world, oven),
            _ => String::new(),
        },
        Reply::Returned(gift) => {
            let name = world.catalog.item_name(gift);
            format!("Из котла снова в рюкзаке: {name}")
        }
        Reply::Repeated(_) => "Такой дар в котле уже есть. Нужны разные".into(),
        Reply::Collected(stack) => {
            let name = world.catalog.item_name(stack.item);
            format!("Забрано: {name} ×{}", stack.count)
        }
        // Вся очередь о цветке собирается в Scene::news.
        Reply::Plucked(_) => String::new(),
        Reply::Tied(true) => "Раздатчик с цветком дарит вещи любому".into(),
        Reply::Tied(false) => "Цветок с раздатчика снят".into(),
        Reply::Untied(owner) => match world.nick_by(owner) {
            "" => "Это чужой раздатчик: дарить из него или нет, решает хозяин.".into(),
            name => {
                format!("Это раздатчик котика {name}: дарить из него или нет, решает он.")
            }
        },
        Reply::Fused(cell) => {
            let charge = world.building_at(cell).and_then(|i| world.charge_at(i));
            charge.map(blast::lit).unwrap_or_default()
        }
        Reply::Snuffed(_) => blast::SNUFFED.into(),
        Reply::Trap => "Этот фитиль зажёг луч хозяина: потушить его может только хозяин.".into(),
        Reply::Unsafe(haven) => blast::refusal(world, haven),
        Reply::Full(cell) => match building(cell).map(|building| building.kind) {
            Some(Machine::Oven) => "Печка полна: всё испечётся по очереди".into(),
            _ => "Топка полна".into(),
        },
        Reply::Unfit(cell) => match building(cell).map(|building| building.kind) {
            Some(Machine::Cauldron) => kitchen::refused(world),
            _ => "Горелка жжёт уголь, медную руду, кристаллы".into(),
        },
        Reply::Repaired(cell) => building(cell).map_or(String::new(), |building| {
            format!("Ремонт: {:.0} из {:.0}", building.hp, building.max_hp)
        }),
        // Если ответит окно, надпись у героя не нужна.
        Reply::Foreign(cell) if opens(world, cell) => String::new(),
        Reply::Taken(_) | Reply::Caught(true) => String::new(),
        Reply::Caught(false) => "Рюкзак полон".into(),
        Reply::Picked(kind, picked) => world.harvest_words(kind, picked),
        Reply::Rental(outcome) => world.rental_words(outcome),
        Reply::Statue(i, outcome) => world.statue_words(i, outcome),
        Reply::Fountain(wish) => fountain::reply(world, wish),
        // Ответ жителя — в облачке над ним, а что было в терминале, скажет сам мир.
        Reply::Talked(talk) => talk.gift.map_or("", |_| LIGHT_BUD).into(),
        Reply::Read(..)
        | Reply::Rang(_)
        | Reply::Neighbour
        | Reply::Station(_)
        | Reply::Sings
        | Reply::Clues
        | Reply::Postbox => String::new(),
        Reply::Foreign(_) => "Это пока не работает".into(),
    }
}

fn opens(world: &GameWorld, cell: Cell) -> bool {
    chest_at(world, cell)
        || world.is_keeper_post(cell)
        || takes_sample(world, cell)
        || board_at(world, cell)
        || world.neuron(cell).is_some()
        || world.display(cell).is_some()
        || console(world, cell).is_some()
        || world.neighbor_scheme(cell).is_some()
}

/// Пульт заводного котика в этой клетке.
pub(super) fn console(world: &GameWorld, cell: Cell) -> Option<&Console> {
    world.console(world.building_at(cell)?)
}

/// Стоит ли в клетке постройка с ячейками.
pub(super) fn chest_at(world: &GameWorld, cell: Cell) -> bool {
    let building = world.building_at(cell).map(|i| &world.buildings[i]);
    building.is_some_and(|building| building.chest.is_some())
}

/// Открывает ли E в этой клетке список образцов: тележка там или верстак.
pub(super) fn takes_sample(world: &GameWorld, cell: Cell) -> bool {
    let i = world.building_at(cell);
    i.is_some_and(|i| matches!(world.buildings[i].kind, Machine::Cart | Machine::Bench))
}

/// Стоит ли в клетке доска склада.
pub(super) fn board_at(world: &GameWorld, cell: Cell) -> bool {
    let i = world.building_at(cell);
    i.is_some_and(|i| world.buildings[i].kind == Machine::Storage)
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
        (Work::Barrel(barrel), _) => {
            format!("Ведро воды набрано, осталось {}", barrel.buckets())
        }
        (Work::Siren(_), _) => "Сирена гудит".into(),
        (Work::FlowerLamp(_), _) => farm::status(world, i)?,
        (Work::Sensor(_), _) => {
            let modes = [
                "днём",
                "ночью",
                "при враге",
                "когда ящик полон",
                "при чужом",
                "когда пусто",
                "когда двор отстаёт в гонке",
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
        (_, Device::Delay(_)) => format!("Задержка {} с", fraction(seconds(&DELAY_TICKS))),
        (_, Device::Blinker { .. }) => {
            let half = fraction(seconds(&BLINK_TICKS));
            format!("Мигалка: {half} с горит, {half} с нет")
        }
        _ => return None,
    })
}

/// Секунды с одной цифрой после запятой, как их пишут по-русски: «0,5». Перевод поставит знак своего языка.
fn fraction(seconds: f64) -> String {
    crate::tr::Lang::default().decimal(&format!("{seconds:.1}"))
}

pub(crate) fn color(mask: u8) -> &'static str {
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

#[cfg(test)]
mod tests {
    use super::*;
    use crate::tr::Lang;

    /// Посадил семечко: край со своим деревом растит его, у дерева цвета нашивки, а без нашивки — один раз
    /// подсказка про ателье. И всё это на любом языке.
    #[test]
    fn a_seed_tells_what_will_grow_from_it() {
        use PlantKind::{Apple, Spruce, Wheat};
        let mut patch = [0; 56];
        patch[..20].fill(4);
        patch[20..30].fill(6);
        patch[30..33].fill(1);
        let dna = mur_glitch_core::dna::of(&patch, 0);
        assert_eq!(colors(dna), "красный, жёлтый и белый");
        let cases = [
            (sown(Spruce, Apple, 0, true), "Посажено! В этом краю растут ёлочки — вырастет ёлочка."),
            (
                sown(Spruce, Apple, dna, true),
                "Посажено! В этом краю растут ёлочки — вырастет ёлочка. Росток взял твою ДНК — красный, жёлтый и белый.",
            ),
            (sown(Wheat, Wheat, dna, true), "Посажено! Скоро тут вырастут колоски."),
            (sown(Apple, Apple, 0, false), "Посажено! Росток вырастет в дерево."),
            (
                sown(Apple, Apple, dna, true),
                "Посажено! Росток взял твою ДНК — красный, жёлтый и белый: вырастет по твоей нашивке.",
            ),
        ];
        for ((line, tipped), want) in &cases {
            assert_eq!((line.as_str(), *tipped), (*want, false));
        }
        let (tip, tipped) = sown(Apple, Apple, 0, true);
        assert!(tipped && tip.contains("ателье"));
        let russian = |words: &str| words.chars().any(|ch| matches!(ch, 'А'..='я' | 'Ё' | 'ё'));
        for code in ["en", "es", "pt", "id", "tr"] {
            let lang = Lang::from_code(code);
            for line in cases.iter().map(|((line, _), _)| line).chain([&tip]) {
                let shown = lang.say(line);
                assert!(
                    shown.as_deref().is_some_and(|shown| !russian(shown)),
                    "{code}: {line} → {shown:?}"
                );
            }
        }
    }
}
