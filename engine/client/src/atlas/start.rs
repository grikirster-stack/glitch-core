//! Где начать новый мир: в крае Мурры или в «Звёздном саду» — мире, который построил автор файла (docs/world-packs.md).
use super::Map;
use crate::{
    title::{land_key, land_name},
    tr::Lang,
};
use mur_glitch_core::{
    catalog::Catalog,
    globe,
    terrain::{Biome, Terrain},
    world::{GameWorld, Player, WorldFile},
};

const GARDEN: &str = include_str!("../../../../worlds/star_garden.json");
/// Так сад назвал автор. По названию его узнаём и среди миров игрока.
const TITLE: &str = "Звёздный сад";

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) enum Start {
    Land(Biome),
    Garden,
}

impl Default for Start {
    fn default() -> Self {
        Self::Land(Biome::Meadow)
    }
}

impl From<Biome> for Start {
    fn from(land: Biome) -> Self {
        Self::Land(land)
    }
}

/// Копию файла мир носит в сохранении, а под Windows те же строки в нём кончаются иначе.
fn garden() -> WorldFile {
    let text = GARDEN.replace("\r\n", "\n");
    WorldFile::read(&text).expect("файл сада лежит в самой игре")
}

impl Start {
    /// С чего начинали этот мир.
    pub fn of(world: &GameWorld) -> Self {
        if world.host_title() == Some(TITLE) {
            Self::Garden
        } else {
            Self::Land(world.land.biome)
        }
    }

    /// Место в списке: сначала края Мурры, за ними сад.
    pub fn number(self) -> usize {
        match self {
            Self::Land(land) => land as usize,
            Self::Garden => Biome::ALL.len(),
        }
    }

    /// Сосед по списку. За последним снова первый.
    pub fn turn(self, step: i32) -> Self {
        let count = Biome::ALL.len() as i32 + 1;
        let next = (self.number() as i32 + step).rem_euclid(count) as usize;
        Biome::ALL
            .get(next)
            .map_or(Self::Garden, |&land| land.into())
    }

    /// Как место зовётся в каталоге: «Мурград», «Звёздный сад».
    pub fn key(self) -> String {
        match self {
            Self::Land(land) => land_key(land),
            Self::Garden => TITLE.into(),
        }
    }

    /// И на экране. По-русски — прописными.
    pub fn name(self, lang: Lang) -> String {
        match self {
            Self::Land(land) => land_name(lang, land),
            Self::Garden if lang == Lang::default() => lang.shout(TITLE),
            Self::Garden => lang.text(TITLE).into(),
        }
    }

    /// Где тут история: коротко — для меню и пошире — для карты. «Кто стучит?» начинается только в Мурграде, и выбрать
    /// другой край, не зная об этом, — обидно.
    pub fn tale(self) -> [&'static str; 2] {
        match self {
            Self::Land(Biome::Meadow) => ["история здесь", "История начинается здесь"],
            Self::Land(_) => ["история в Мурграде", "История ждёт в Мурграде"],
            Self::Garden => ["своя история", "У сада своя история"],
        }
    }

    /// Цвет и значок 7 × 7, как у [`globe::emblem`]. У сада — розовая планета с кольцом.
    pub fn emblem(self) -> (u32, &'static str) {
        match self {
            Self::Land(land) => globe::emblem(land),
            Self::Garden => (
                0xF4A6C8,
                "..###.* .#*#### .####*# .##**## ##*###. *.###.. .......",
            ),
        }
    }

    /// Новый мир с этим номером. Сад и среди миров игрока зовётся садом, а не лугом, на котором он вырос.
    pub fn found(self, seed: i64, player: Player) -> GameWorld {
        match self {
            Self::Land(land) => GameWorld::new(seed, land, player),
            Self::Garden => {
                let mut world = garden().found(seed, player);
                world.title = TITLE.into();
                world
            }
        }
    }

    /// Его карта, пока в нём никого нет. У сада на ней уже стоит всё, что построил автор.
    pub(super) fn map(self, seed: i64) -> Map {
        match self {
            Self::Land(land) => {
                let ground = Terrain::generate(seed, land);
                Map::new(self, ground, &Catalog::new(land), None)
            }
            Self::Garden => {
                let garden = garden().land(seed);
                let catalog = garden.catalog();
                let ground = Terrain {
                    seed,
                    biome: garden.biome,
                    tiles: garden.tiles,
                    surface: garden.surface,
                    tree_spots: garden.tree_spots,
                    rng_state: 0,
                };
                Map::new(self, ground, &catalog, garden.dome)
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use mur_glitch_core::{catalog::Tile, skills::Skills};

    const PLAYER: Player = Player {
        hotbar: 10,
        skills: Skills(0),
        auto_step: false,
    };

    #[test]
    fn nine_places_go_round_and_each_has_its_own_name() {
        let mut here = Start::default();
        let mut seen = Vec::new();
        for number in 0..9 {
            assert_eq!(here.number(), number);
            seen.push((here.key(), here.emblem()));
            assert_eq!(here.turn(1).turn(-1), here);
            here = here.turn(1);
        }
        assert_eq!(here, Start::default());
        assert_eq!((&*seen[0].0, &*seen[8].0), ("Мурград", "Звёздный сад"));
        for (i, (name, mark)) in seen.iter().enumerate() {
            let rows: Vec<_> = mark.1.split(' ').map(str::len).collect();
            assert_eq!(rows, [7; 7], "{name}");
            let mut others = seen[i + 1..].iter();
            assert!(others.all(|(other, sign)| other != name && sign != mark));
        }
    }

    #[test]
    fn the_garden_is_known_by_the_title_its_author_gave() {
        assert_eq!(garden().title, TITLE);
        let world = Start::Garden.found(7, PLAYER);
        assert_eq!((&*world.title, Start::of(&world)), (TITLE, Start::Garden));
        let meadow = Start::default().found(7, PLAYER);
        assert_eq!(Start::of(&meadow), Biome::Meadow.into());
    }

    /// Дом-голова, арки и бассейн на карте свои по цвету, а небо над ними — небо сада.
    #[test]
    fn the_map_shows_what_the_author_built() {
        let [garden, meadow] = [Start::Garden, Start::default()].map(|start| start.map(31337));
        let own = |map: &Map| {
            let slots = Tile::CUSTOM_0.0..=Tile::CUSTOM_7.0;
            let tiles = map.land.tiles.iter();
            tiles.filter(|&id| slots.contains(id)).count()
        };
        assert!(own(&garden) > 1000 && own(&meadow) == 0);
        assert_eq!(garden.inks[usize::from(Tile::CUSTOM_0.0)], 0xF4A6C8);
        assert_eq!(garden.sky, [0x3A3A8A, 0xB890E0]);
        assert_ne!(meadow.sky, garden.sky);
    }
}
