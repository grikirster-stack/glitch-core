//! Секретные рецепты зелий (ADR-029): какие дары кладут в котёл в каждом краю и из каких трёх
//! выходит его зелье. Правила — scripts/core/brew.gd, книга рецептов — scripts/core/recipe_album.gd.

use crate::{catalog::Item, hash, rng::Rng, terrain::Biome};
use alloc::vec::Vec;

/// Даров в рецепте и в котле.
pub const GIFTS: usize = 3;
const SALT: i64 = 0x4252_4557;
/// Жители, у кого на полке может стоять книжка с рецептом, по номерам `quests::NPCS`.
const LIBRARIANS: [usize; 5] = [0, 1, 2, 4, 5];
const BOOK_SALT: i64 = 0x424F_4F4B;

/// В каких краях котик уже сварил зелье по секретному рецепту. По биту на край, в порядке
/// [`Biome::ALL`].
#[derive(Clone, Copy, Debug, Default, Eq, PartialEq)]
pub struct Book(pub u8);

impl Book {
    pub fn has(self, biome: Biome) -> bool {
        self.0 & 1 << biome as u8 != 0
    }

    pub fn note(&mut self, biome: Biome) {
        self.0 |= 1 << biome as u8;
    }
}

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
    let mut gifts = larder(biome);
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
