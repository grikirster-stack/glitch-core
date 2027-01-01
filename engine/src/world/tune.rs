//! Музыка имён (docs/adr/0039-answer-me.md, сороковой проход): кого в этом краю поют и можно ли петь сейчас. Ноты из имён
//! складывает [`crate::sound::tune`], а когда песне начаться, решает экран. Она у каждого своя: мира не трогает и по сети не
//! ходит. На Godot музыки нет, и сверки с ним включают [`GameWorld::bell_only`].

use super::GameWorld;
use crate::{
    body::center,
    echo::song::{Shape, Song},
    math::Vec2,
    sound::tune::{Mood, Name},
    terrain::Biome,
    worldgen::Cell,
};
use alloc::vec::Vec;

/// Ближе стольких точек тень, ниндзя или дикий червь — и песня смолкает: тишина предупредит раньше, чем их видно.
const NEAR: f64 = 420.0;
/// Во сколько раз ночная песня медленнее дневной.
const SLEEPY: f64 = 1.16;

/// Где светится нотка имени: на столько точек выше лапок, а у таблички — правее и выше, чтобы сосед её не закрывал.
const CROWN: f64 = -30.0;
const SIGN: (f64, f64) = (20.0, -16.0);

/// Кого поют. По этому экран знает, что засветить.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Sung {
    /// Место за озером: его видно на горизонте.
    Far(Shape),
    /// Островок нового мира.
    Isle(usize),
    /// Друг со звезды: его колокольчик висит на Большом дереве.
    Star(usize),
    /// Мир, у которого уже есть имя: которые это два-три слога.
    World(usize),
    /// Сосед, который его держит.
    Keeper,
    /// Котик с этим номером профиля: он постучал, и мир запомнил его ник.
    Cat(i64),
}

/// Имена одной песни по порядку.
pub type Choir = Vec<(Sung, Name)>;

impl GameWorld {
    /// Песни этого края: о местах за озером и о звёздах, а в новом мире — обо всём, что стоит на островках. Мир, у которого
    /// есть имя и сосед, сперва поёт своё. `own` — роща гостя, если своей у этого мира нет. Пусто — петь тут не о ком, и мир
    /// молчит.
    pub fn songbook(&self, own: Option<&Song>) -> Vec<Choir> {
        let book = if let Some(cradle) = &self.cradle {
            let isles = cradle.places().iter().enumerate();
            let isles = isles.filter_map(|(i, place)| {
                let name = Name::sung(&place.notes)?;
                Some((Sung::Isle(i), name))
            });
            [isles.collect(), Vec::new(), Vec::new()]
        } else {
            let places = self.far_grove().or(own).map(far_choir);
            let places = places.unwrap_or_default();
            [self.world_choir(), places, self.star_choir()]
        };
        book.into_iter().filter(|choir| !choir.is_empty()).collect()
    }

    /// Песня мира, у которого уже есть имя: он сам, сосед и все, кто стучал у таблички ([`super::knock`]). Новый гость
    /// постучал — и в ней стало одним именем больше.
    fn world_choir(&self) -> Choir {
        let Some(charter) = self.charter().filter(|_| self.sings_name()) else {
            return Vec::new();
        };
        let title = Name::called(self.host_title().unwrap_or_default());
        let title = title.into_iter().enumerate();
        let title = title.map(|(i, name)| (Sung::World(i), name));
        // Ник бывает и длинным, но на каждого — один такт: имён больше, чем места.
        let first = |who: Sung, nick: &str| Some((who, Name::called(nick).into_iter().next()?));
        let cats = self.sung_guests();
        let cats = cats.filter_map(|(uid, nick)| first(Sung::Cat(uid), nick));
        let keeper = first(Sung::Keeper, &charter.name);
        title.chain(keeper).chain(cats).collect()
    }

    /// Где светится нотка, когда это имя поют в песне мира: над соседом и над котиком, который сейчас здесь, а за остальных и за
    /// сам мир — у таблички. `None` — у этого имени свой свет.
    pub fn sung_above(&self, who: Sung) -> Option<Vec2> {
        let sign = || {
            let Cell { x, y } = self.keeper_cell()?;
            Some(center((x, y)).offset(SIGN.0, SIGN.1))
        };
        match who {
            Sung::World(_) => sign(),
            Sung::Keeper => Some(self.keeper_stance()?.at.offset(0.0, CROWN)),
            Sung::Cat(uid) => match self.seat_of(uid) {
                Some(seat) => Some(self.cat(seat).position.offset(0.0, CROWN)),
                None => sign(),
            },
            _ => None,
        }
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
