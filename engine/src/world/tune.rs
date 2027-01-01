//! Музыка имён (docs/adr/0039-answer-me.md, сороковой проход): кого в этом краю поют и можно ли петь сейчас. Ноты из имён
//! складывает [`crate::sound::tune`], а когда песне начаться, решает экран. Она у каждого своя: мира не трогает и по сети не
//! ходит. На Godot музыки нет, и сверки с ним включают [`GameWorld::bell_only`].

use super::GameWorld;
use crate::{
    echo::song::{Shape, Song},
    math::Vec2,
    sound::tune::{Mood, Name},
    terrain::Biome,
};
use alloc::vec::Vec;

/// Ближе стольких точек тень, ниндзя или дикий червь — и песня смолкает: тишина предупредит раньше, чем их видно.
const NEAR: f64 = 420.0;
/// Во сколько раз ночная песня медленнее дневной.
const SLEEPY: f64 = 1.16;

/// Кого поют. По этому экран знает, что засветить.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Sung {
    /// Место за озером: его видно на горизонте.
    Far(Shape),
    /// Островок нового мира.
    Isle(usize),
    /// Друг со звезды: его колокольчик висит на Большом дереве.
    Star(usize),
}

/// Имена одной песни по порядку.
pub type Choir = Vec<(Sung, Name)>;

impl GameWorld {
    /// Песни этого края: о местах за озером и о звёздах, а в новом мире — обо всём, что стоит на островках. `own` — роща
    /// гостя, если своей у этого мира нет. Пусто — петь тут не о ком, и мир молчит.
    pub fn songbook(&self, own: Option<&Song>) -> Vec<Choir> {
        let book = if let Some(cradle) = &self.cradle {
            let isles = cradle.places().iter().enumerate();
            let isles = isles.filter_map(|(i, place)| {
                let name = Name::sung(&place.notes)?;
                Some((Sung::Isle(i), name))
            });
            [isles.collect(), Vec::new()]
        } else {
            let places = self.far_grove().or(own).map(far_choir);
            [places.unwrap_or_default(), self.star_choir()]
        };
        book.into_iter().filter(|choir| !choir.is_empty()).collect()
    }

    /// Друзья со звёзд. Дома поют тех, чей колокольчик на дереве, а на самой звезде первым — того, кто на ней живёт. Пока с
    /// ним не подружились, там тихо: его ищут на слух.
    fn star_choir(&self) -> Choir {
        let round = self.afar.round().iter().copied();
        let here = self.star_name();
        let is_friend =
            self.carried_bell().is_some() || here.is_some_and(|name| self.afar.knows(name));
        let names: Vec<_> = match here {
            Some(name) if is_friend => {
                let others = round.filter(|&other| other != name);
                [name].into_iter().chain(others).collect()
            }
            None if self.has_prologue() => round.collect(),
            _ => Vec::new(),
        };
        let sing = |(i, name): (usize, crate::afar::Name)| {
            let rhythm = self.temper_of(name).rhythm();
            Some((Sung::Star(i), Name::knocked(name.notes(), rhythm)?))
        };
        names.into_iter().enumerate().filter_map(sing).collect()
    }

    /// Какой быть песне в этом краю и в этот час: у каждого края свой шаг, ночью он сонный, а в Адском и в Костяном — ещё
    /// и задумчивый.
    pub fn tune_mood(&self) -> Mood {
        let is_night = self.clock.is_dusk() || self.clock.is_night();
        let biome = self.land.biome;
        let beat = match biome {
            _ if self.is_beyond() => 0.70,
            Biome::Meadow => 0.72,
            Biome::Snow => 0.80,
            Biome::Mushroom => 0.76,
            Biome::City => 0.66,
            Biome::Mountains => 0.78,
            Biome::Hell => 0.80,
            Biome::Forest => 0.74,
            Biome::Bones => 0.84,
        };
        Mood {
            beat: if is_night { beat * SLEEPY } else { beat },
            is_minor: !self.is_beyond() && matches!(biome, Biome::Hell | Biome::Bones),
            // На звёздах Мурру не слышно, а в новом мире мурлычет сам котёнок.
            is_night: is_night && (self.has_saga() || self.is_cradle()),
        }
    }

    /// Можно ли сейчас петь: некого слушать, рядом ни тени, а котик не в беде.
    pub fn welcomes_music(&self) -> bool {
        !self.bell_only
            && !self.is_listening()
            && self.is_peaceful()
            && !self.hero.is_dead()
            && !self.has_foe_near()
    }

    /// Кто-то стучит, зовёт, поёт или даёт представление: котик слушает.
    pub fn is_listening(&self) -> bool {
        self.knock.is_ringing()
            || self.song_at().is_some()
            || self.afar.horn.is_on()
            || self.afar.theater.is_on()
            || self.singer.is_busy()
            || self.cradle.as_ref().is_some_and(|cradle| cradle.is_busy())
    }

    /// Рядом тень, ниндзя или дикий червь: котику не до песен и не до чтения.
    pub fn has_foe_near(&self) -> bool {
        self.is_foe_by(self.hero.position)
    }

    /// То же рядом с этой точкой: у каждого котика она своя.
    pub(super) fn is_foe_by(&self, place: Vec2) -> bool {
        let shades = self.phantoms.iter().map(|shade| shade.position);
        let ninjas = self.ninjas.iter().map(|ninja| ninja.position);
        let worms = self.wilds.iter().map(|worm| worm.position);
        let mut foes = shades.chain(ninjas).chain(worms);
        foes.any(|at| at.distance_to(place) < NEAR)
    }
}

/// Роща и всё, что выросло вокруг неё, в том порядке, в каком давали имена. Имён нет — и петь некого.
pub fn far_choir(song: &Song) -> Choir {
    let grove = (Shape::Grove, song.tune(song.color));
    let words = song
        .words
        .iter()
        .map(|word| (word.shape, word.notes.clone()));
    let all = [grove].into_iter().chain(words);
    all.filter_map(|(shape, notes)| Some((Sung::Far(shape), Name::sung(&notes)?)))
        .collect()
}
