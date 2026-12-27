//! Что говорят печка и котёл. Смысл — из строк их скриптов, scripts/machines/oven.gd и
//! cauldron.gd.
use mur_glitch_core::{
    brew::{self, GIFTS},
    catalog::{balance::OVEN_SETS, Item},
    inventory::Stack,
    terrain::Biome,
    world::{Brewed, Building, Cauldron, GameWorld, Oven, Work},
};

const BROKEN: &str = "Помято налётом: почини камнем";

/// Где взять то, чего не хватило на выпечку.
const PLACES: [(Item, &str); 7] = [
    (Item::FLOUR, "Мука из колосков, лапками"),
    (Item::EGG, "Яйца в гнёздах пыхтунов"),
    (Item::CHERRY, "Вишни на сакурах"),
    (Item::APPLE, "Яблоки на яблонях"),
    (Item::COCONUT, "Кокосы на пальмах"),
    (Item::MILK, "Молоко у коровки-котика"),
    (Item::COAL, "Уголь в земле"),
];

fn name(world: &GameWorld, item: Item) -> String {
    world.catalog.item_name(item).to_lowercase()
}

/// «мука, вишня ×2».
fn list(world: &GameWorld, stacks: impl Iterator<Item = Stack>) -> String {
    let line = |stack: Stack| match stack.count {
        1 => name(world, stack.item),
        count => format!("{} ×{count}", name(world, stack.item)),
    };
    stacks.map(line).collect::<Vec<_>>().join(", ")
}

fn gifts(world: &GameWorld, gifts: &[Item]) -> String {
    list(world, gifts.iter().map(|&gift| Stack::new(gift, 1)))
}

/// Как дела у печки или котла.
pub(super) fn status(world: &GameWorld, building: &Building) -> Option<String> {
    let percent = (building.progress * 100. + 0.5) as i32;
    match &building.work {
        Work::Oven(_) | Work::Cauldron(_) if building.broken => Some(BROKEN.into()),
        Work::Oven(oven) => Some(baking(world, oven, percent)),
        Work::Cauldron(_) if building.progress > 0. => Some(format!("Котёл варит: {percent} %")),
        Work::Cauldron(cauldron) => Some(waiting(world, cauldron)),
        _ => None,
    }
}

/// Печка рассказывает о выпечке, которую выбрала вещь в лапе.
fn baking(world: &GameWorld, oven: &Oven, percent: i32) -> String {
    let biome = world.land.biome;
    let (bake, _) = world.oven_lacks(oven);
    if oven.job.is_none() || bake != oven.bake {
        let parts = bake.parts(biome).into_iter();
        let parts = parts.map(|part| Stack::new(part.any[0], part.count));
        let bakes = world.catalog.item_name(bake.item());
        return format!("{bakes}: {}", list(world, parts));
    }
    let full = if oven.sets(biome) >= OVEN_SETS as u32 {
        ". Печка полна"
    } else {
        ""
    };
    let bakes = world.catalog.item_name(oven.inside.item());
    format!("{bakes}: {percent} %{full}")
}

/// Котёл, который не варит: что в нём лежит, а у пустого — что о рецепте уже известно.
fn waiting(world: &GameWorld, cauldron: &Cauldron) -> String {
    if !cauldron.pot.is_empty() {
        return format!("В котле: {}", gifts(world, &cauldron.pot));
    } else if world.secret.known {
        return format!("Рецепт края: {}", gifts(world, &world.recipe()));
    }
    match &cauldron.last {
        Some(last) => format!(
            "Верных {} из {GIFTS}: {}",
            last.hits,
            gifts(world, &last.pot)
        ),
        None => "Котёл ждёт три разных дара края".into(),
    }
}

/// Что сделает клавиша E.
pub(super) fn deed(world: &GameWorld, building: &Building) -> Option<&'static str> {
    let held = world.bag.selected_stack().item;
    match &building.work {
        _ if building.broken => None,
        Work::Oven(oven) => {
            let (bake, _) = world.oven_lacks(oven);
            let full = oven.sets(world.land.biome) >= OVEN_SETS as u32;
            match (bake == oven.bake, full, oven.job) {
                (true, true, _) => None,
                (true, _, Some(_)) => Some("заложить ещё"),
                _ => Some("заложить"),
            }
        }
        Work::Cauldron(cauldron) if cauldron.job.is_some() => None,
        Work::Cauldron(cauldron) if held == Item::NONE => {
            (!cauldron.pot.is_empty()).then_some("забрать последний дар")
        }
        Work::Cauldron(cauldron) => {
            let fits = world.is_gift(held) && !cauldron.pot.contains(&held);
            fits.then_some("положить дар")
        }
        _ => None,
    }
}

/// Котёл рассказывает о себе по E: рецепт или кладовая края, подсказка садовницы, а дальше
/// рецепты из книги. Каждое нажатие — следующая строка.
pub(super) fn story(world: &GameWorld, building: &Building, turn: usize) -> Option<String> {
    let Work::Cauldron(cauldron) = &building.work else {
        return None;
    };
    if building.broken || cauldron.job.is_some() || !cauldron.pot.is_empty() {
        return None;
    }
    let here = world.land.biome;
    let mut lines = vec![waiting(world, cauldron)];
    if !world.secret.known {
        lines.push(format!("Дары края: {}", gifts(world, &brew::larder(here))));
        if world.secret.hinted {
            let first = name(world, world.recipe()[0]);
            lines.push(format!("Садовница назвала один дар рецепта: {first}"));
        }
    }
    for land in Biome::ALL {
        if land != here && world.book.has(land) {
            let recipe = gifts(world, &world.land_recipe(land));
            lines.push(format!("Из книги рецептов, {}: {recipe}", land_name(land)));
        }
    }
    Some(lines.swap_remove(turn % lines.len()))
}

/// Печка приняла припасы.
pub(super) fn stocked(world: &GameWorld, oven: &Oven, returned: bool) -> String {
    let returned = if returned {
        ". Прежние припасы в рюкзаке"
    } else {
        ""
    };
    if oven.job == Some(0.) {
        let bakes = world.catalog.item_name(oven.inside.item());
        return format!("Заложено! {bakes} скоро будет готово{returned}");
    }
    let sets = oven.sets(world.land.biome);
    format!("Заложено! Закладок в запасе: {sets}{returned}")
}

/// Чего не хватает на выпечку и где это взять.
pub(super) fn lacking(world: &GameWorld, oven: &Oven) -> String {
    let (_, lack) = world.oven_lacks(oven);
    let place = lack.first().and_then(|stack| {
        let place = PLACES.iter().find(|(item, _)| *item == stack.item);
        place.map(|(_, place)| *place)
    });
    let lack = list(world, lack.into_iter());
    match place {
        Some(place) => format!("Не хватает: {lack}. {place}"),
        None => format!("Не хватает: {lack}"),
    }
}

/// Дар лёг в котёл.
pub(super) fn added(world: &GameWorld, cauldron: &Cauldron) -> String {
    if cauldron.job.is_some() {
        return "Котёл закипел! Сейчас узнаем, что вышло".into();
    }
    format!("В котле: {}. Нужны три", gifts(world, &cauldron.pot))
}

/// Почему котёл не берёт вещь.
pub(super) fn refused(world: &GameWorld) -> String {
    let held = world.bag.selected_stack().item;
    let grows = |land: &Biome| brew::larder(*land).contains(&held);
    match Biome::ALL.into_iter().find(grows) {
        Some(land) => format!("Это дар другого края: {}", land_name(land)),
        None => format!(
            "В котёл кладут: {}",
            gifts(world, &brew::larder(world.land.biome))
        ),
    }
}

/// Что вышло из варки.
pub(super) fn brewed(world: &GameWorld, brewed: Brewed) -> Option<String> {
    let potion = brewed
        .land
        .map(|land| world.catalog.item_name(brew::potion(land)));
    let is_own = brewed.cook == Some(world.uid);
    Some(match (potion, is_own) {
        (Some(potion), true) if brewed.first => format!("Рецепт края найден! Держи: {potion}"),
        (Some(_), false) if brewed.first => "Рецепт края найден! Его покажет котёл".into(),
        (Some(potion), true) => format!("Готово: {potion}"),
        (None, true) => match brewed.hits {
            0 => "Пуф! Бурда: ни одного верного дара",
            1 => "Пуф! Не то: верный дар только один",
            _ => "Пуф! Почти: верных два, замени один",
        }
        .into(),
        (_, false) => return None,
    })
}

fn land_name(land: Biome) -> &'static str {
    crate::atlas::name(land)
}
