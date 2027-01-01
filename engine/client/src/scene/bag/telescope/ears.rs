//! Мурру в линзе можно почесать за ушком: она мурлычет во сне, а тот, кто стоит рядом с линзой, рассказывает. Где ушки и
//! как они шевелятся — в `engine/src/telescope/ears.rs`.
use super::{Guide, Heard, Lookout, Scene, NEWS};
use mur_glitch_core::{
    sound::{Cue, Sound},
    telescope::{
        ears::{Flick, PURRS},
        View,
    },
    world::STEP,
};

/// Об ушках говорят, когда про дорогу уже прочитали: через столько секунд.
const LATER: f64 = 5.;
/// Ответ на ушко висит столько секунд.
const TOLD: f64 = 5.;
/// Чаще она не мурлычет, как ни щекочи.
const TICKLISH: f64 = 0.7;

fn hint(guide: Guide) -> &'static str {
    match guide {
        Guide::Stargazer => "Видишь у Мурры ушки? Почеши её за ушком, только тихонько!",
        Guide::Computer => "Бип! Вижу два уха. Почеши любое: проверим, что будет.",
    }
}

fn answers(guide: Guide) -> [&'static str; 3] {
    match guide {
        Guide::Stargazer => [
            "Тс-с… Слышишь? Мурра мурлычет! Ей снится, что её чешут за ушком.",
            "Гляди, она улыбнулась во сне! Значит, ей хорошо.",
            "Мур-р… И у нас под лапками мурлычет. Это же она!",
        ],
        Guide::Computer => [
            "Бип! Планета мурлычет. Причина: ушко.",
            "Бип! Улыбка во сне. Записал в бортовой журнал.",
            "Бип! Чесать раз в день. Всей планете полезно.",
        ],
    }
}

/// Какое ушко почесали и сколько секунд назад.
#[derive(Default)]
pub(super) struct Ears(Option<(usize, f64)>);

impl Ears {
    pub fn step(&mut self) {
        if let Some((_, age)) = &mut self.0 {
            *age += STEP;
        }
        self.0 = self.0.filter(|&(_, age)| age < PURRS);
    }

    /// Чем она шевелит сейчас. С «Меньше глитча» во сне ушки стоят спокойно.
    pub fn flick(&self, time: f64, is_calm: bool) -> Option<Flick> {
        let petted = self.0.map(|(ear, age)| Flick {
            ear,
            age,
            is_petted: true,
        });
        petted.or_else(|| Flick::dreaming(time).filter(|_| !is_calm))
    }

    /// Почесали это ушко. `false` — она ещё мурлычет с прошлого раза.
    fn scratch(&mut self, ear: usize) -> bool {
        let is_ready = self.0.is_none_or(|(_, age)| age >= TICKLISH);
        if is_ready {
            self.0 = Some((ear, 0.));
        }
        is_ready
    }
}

impl Heard {
    /// Ушки видно, линза смотрит на Мурру, и всё важное уже сказано: один раз за игру.
    pub(super) fn ears(&mut self, view: &View, guide: Guide) -> Option<&'static str> {
        let is_seen = view.star.is_none() && view.news.is_cat && view.time > LATER;
        let is_new = is_seen && !std::mem::replace(&mut self.has_ears, true);
        is_new.then(|| hint(guide))
    }
}

impl Lookout {
    pub(super) fn hint_at_ears(&mut self, heard: &mut Heard, view: &View) {
        if self.awaits || self.told().is_some() {
            return;
        }
        if let Some(words) = heard.ears(view, self.guide) {
            self.tell(words.into(), NEWS);
        }
    }
}

impl Scene {
    pub(super) fn scratch_murra(&mut self, ear: usize) {
        let Some(lookout) = &mut self.lookout else {
            return;
        };
        if !lookout.ears.scratch(ear) {
            return;
        }
        let words = answers(lookout.guide);
        lookout.tell(words[self.heard.scratches % words.len()].into(), TOLD);
        // Сама нашла — подсказка ни к чему.
        (self.heard.has_ears, self.heard.scratches) = (true, self.heard.scratches + 1);
        self.cues.push(Cue {
            sound: Sound::KnockPurr,
            at: None,
            volume: -7.,
            pitch: 1.15.into(),
        });
    }
}

#[cfg(test)]
mod tests {
    use super::{
        super::tests::{by_the_map, check_page, every_page, press},
        *,
    };
    use crate::{scene::rocket::tests::live, Action};
    use mur_glitch_core::{
        godot::Variant,
        legacy_save::LegacySave,
        lore::{Page, PARTS},
        math::Vec2,
        skills::Skills,
        telescope::stars::{near, Near},
        terrain::Biome,
        world::{GameWorld, Player},
    };

    const PLAYER: Player = Player {
        hotbar: 10,
        skills: Skills(0),
        auto_step: false,
    };

    /// Котик у карты, а письма прочитаны: Мурра — кошка.
    fn by_the_lens() -> Scene {
        let mut scene = by_the_map(0.4);
        let pages = (0..7).flat_map(|land| (0..PARTS).map(move |part| Page::Letter { land, part }));
        let mut letters = Variant::Nil;
        letters.set("read_chapters", Variant::from_iter(pages.map(Page::number)));
        let mut data = scene.world.save();
        data.set("tech", letters);
        let read = GameWorld::open(LegacySave { data }, PLAYER).unwrap();
        scene.world.diary = read.diary;
        press(&mut scene, Action::Use);
        assert!(scene.lookout.is_some());
        scene
    }

    /// Точка линзы, где под пальцем это ушко.
    fn ear(scene: &Scene, ear: usize) -> (i32, i32) {
        let lookout = scene.lookout.as_ref().unwrap();
        let (lens, view) = (scene.tube().lens(), lookout.view(&scene.world));
        let around = (-142..=142).flat_map(|y| (-142..=142).map(move |x| (x, y)));
        let mut spots = around.map(|(x, y)| lens.center.offset(x.into(), y.into()));
        let is_ear = |at: &Vec2| near(lens, &view, *at) == Some(Near::Ear(ear));
        let at = spots.find(is_ear).expect("ушко видно");
        let (left, top) = scene.shape.stage();
        (left + at.x as i32 + 4, top + at.y as i32 + 4)
    }

    fn told(scene: &Scene) -> Option<&str> {
        scene.lookout.as_ref().unwrap().told()
    }

    /// Об ушках говорят один раз, а почесали — Мурра мурлычет, и слова каждый раз новые.
    #[test]
    fn she_purrs_when_scratched() {
        let mut scene = by_the_lens();
        live(&mut scene, NEWS + LATER);
        assert_eq!(told(&scene), Some(hint(Guide::Computer)));
        live(&mut scene, NEWS + LATER);
        assert_eq!(told(&scene), None);

        for (turn, words) in answers(Guide::Computer).into_iter().enumerate() {
            scene.cues.clear();
            let at = ear(&scene, turn % 2);
            assert_eq!(scene.press_window(at, false, false), None);
            assert_eq!(told(&scene), Some(words));
            let purrs = |scene: &Scene| {
                let is_purr = |cue: &&Cue| cue.sound == Sound::KnockPurr;
                scene.cues.iter().filter(is_purr).count()
            };
            assert_eq!(purrs(&scene), 1);
            // Второй раз подряд — всё ещё тот же ответ.
            assert_eq!(scene.press_window(at, false, false), None);
            assert_eq!((purrs(&scene), told(&scene)), (1, Some(words)));
            let lookout = scene.lookout.as_ref().unwrap();
            let flick = lookout.view(&scene.world).flick.unwrap();
            assert_eq!((flick.ear, flick.is_petted), (turn % 2, true));
            live(&mut scene, PURRS + 0.1);
        }
        assert_eq!(scene.heard.scratches, 3);
    }

    /// Сама нашла ушко — подсказывать уже нечего. А с «Меньше глитча» во сне они не дёргаются.
    #[test]
    fn who_found_the_ears_needs_no_hint() {
        let mut scene = by_the_lens();
        live(&mut scene, NEWS + 0.1);
        let at = ear(&scene, 0);
        scene.press_window(at, false, false);
        live(&mut scene, TOLD + LATER + 1.);
        assert_eq!(told(&scene), None);

        let ears = Ears::default();
        assert!(ears.flick(7.05, false).is_some());
        assert_eq!(ears.flick(7.05, true), None);
    }

    /// Слова у линзы влезают на любом языке, где бы ни стоял котик.
    #[test]
    fn words_about_ears_fit_beside_the_lens() {
        let world = by_the_map(0.4).world;
        for guide in [Guide::Stargazer, Guide::Computer] {
            for says in answers(guide).into_iter().chain([hint(guide)]) {
                for land in Biome::ALL {
                    for page in every_page() {
                        check_page(page, &world.sighting(land), says, false);
                    }
                }
            }
        }
    }
}
