//! Секретные рецепты зелий (ADR-029): какие дары кладут в котёл в каждом краю и из каких трёх
//! выходит его зелье. Правила — scripts/core/brew.gd, книга рецептов — scripts/core/recipe_album.gd.

use crate::{catalog::Item, hash, rng::Rng, terrain::Biome, worldgen::PlantKind};
use alloc::vec::Vec;

/// Даров в рецепте и в котле.
pub const GIFTS: usize = 3;
const SALT: i64 = 0x4252_4557;
/// Жители, у кого на полке может стоять книжка с рецептом, по номерам `quests::NPCS`.
const LIBRARIANS: [usize; 5] = [0, 1, 2, 4, 5];
const BOOK_SALT: i64 = 0x424F_4F4B;

/// Дары края: то, что есть везде, и плоды его деревьев.
pub fn larder(biome: Biome) -> Vec<Item> {
    let fruits: &[Item] = match biome {
        Biome::Meadow | Biome::City => &[Item::APPLE, Item::CHERRY],
        Biome::Snow => &[Item::SEED_SPRUCE],
        Biome::Mountains => &[Item::APPLE, Item::SEED_SPRUCE],
        Biome::Forest => &[Item::SEED_SPRUCE, Item::MUSHROOM],
        Biome::Mushroom | Biome::Hell => &[Item::MUSHROOM],
        Biome::Bones => &[Item::COCONUT],
    };
    let common = [Item::FLOWER, Item::WHEAT, Item::EGG, Item::COAL];
    common.iter().chain(fruits).copied().collect()
}

/// Дары мира, в котором растёт только то, что назвал его файл. Меньше пяти не бывает: иначе рецепт угадывался бы сразу.
fn own_larder(wild: &[PlantKind]) -> Vec<Item> {
    const LEAST: usize = 5;
    let gift = |kind| match kind {
        PlantKind::Bush => Some(Item::FLOWER),
        PlantKind::Wheat => Some(Item::WHEAT),
        PlantKind::Nest => Some(Item::EGG),
        PlantKind::Apple => Some(Item::APPLE),
        PlantKind::Sakura => Some(Item::CHERRY),
        PlantKind::Spruce => Some(Item::SEED_SPRUCE),
        PlantKind::Mushroom | PlantKind::Boletus => Some(Item::MUSHROOM),
        PlantKind::Palm => Some(Item::COCONUT),
        PlantKind::Rubber | PlantKind::Cow => None,
    };
    let grows = |item: &Item| wild.iter().any(|&kind| gift(kind) == Some(*item));
    let fruits = [
        Item::APPLE,
        Item::CHERRY,
        Item::SEED_SPRUCE,
        Item::MUSHROOM,
        Item::COCONUT,
    ];
    let mut gifts: Vec<Item> = [Item::FLOWER, Item::WHEAT, Item::EGG].into();
    gifts.retain(grows);
    gifts.push(Item::COAL);
    gifts.extend(fruits.iter().filter(|item| grows(item)));
    let lack = LEAST.saturating_sub(gifts.len());
    gifts.extend([Item::CLAY, Item::SAND, Item::STONE].iter().take(lack));
    gifts
}

/// Кладовая мира: `wild` — свои растения из его файла, пусто — обычные для края.
pub fn larder_of(biome: Biome, wild: &[PlantKind]) -> Vec<Item> {
    if wild.is_empty() {
        larder(biome)
    } else {
        own_larder(wild)
    }
}

/// Кладут ли такое в котёл хоть в каком-нибудь краю. Глина, песок и камень бывают в кладовой
/// сервера, где растений мало.
pub fn is_gift(item: Item) -> bool {
    let known = |biome: &Biome| larder(*biome).contains(&item);
    matches!(item, Item::CLAY | Item::SAND | Item::STONE) || Biome::ALL.iter().any(known)
}

/// Зелье края.
pub fn potion(biome: Biome) -> Item {
    match biome {
        Biome::Meadow => Item::MOUSE_POTION,
        Biome::Snow => Item::ICE_POTION,
        Biome::Mushroom => Item::MUSHROOM_POTION,
        Biome::City => Item::CITY_POTION,
        Biome::Mountains => Item::MOUNTAIN_POTION,
        Biome::Hell => Item::FIRE_POTION,
        Biome::Forest => Item::FOREST_POTION,
        Biome::Bones => Item::SAND_POTION,
    }
}

/// Рецепт мира с этим сидом. Первый дар называет садовница, второй записан в старой книжке.
pub fn recipe(seed: i64, biome: Biome) -> [Item; GIFTS] {
    recipe_of(seed, biome, &[])
}

/// То же для мира, у которого свои растения.
pub fn recipe_of(seed: i64, biome: Biome, wild: &[PlantKind]) -> [Item; GIFTS] {
    let mut gifts = larder_of(biome, wild);
    Rng::new(mix(seed, biome)).shuffle(&mut gifts);
    [gifts[0], gifts[1], gifts[2]]
}

fn mix(seed: i64, biome: Biome) -> i64 {
    let land = i64::from(hash::text(biome.id())) * 19_349_663;
    (seed.wrapping_mul(73_856_093) ^ land ^ SALT) & i64::MAX
}

/// Кто из жителей хранит книжку со вторым даром рецепта.
pub(crate) fn librarian(seed: i64, biome: Biome) -> usize {
    let mut rng = Rng::new(mix(seed, biome) ^ BOOK_SALT);
    LIBRARIANS[rng.int(0, LIBRARIANS.len() as i32 - 1) as usize]
}

/// Сколько даров из котла входят в рецепт.
pub fn hits(recipe: &[Item; GIFTS], pot: &[Item]) -> usize {
    recipe.iter().filter(|gift| pot.contains(gift)).count()
}
