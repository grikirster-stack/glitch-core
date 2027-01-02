//! Котик говорит, почему ему больно и почему нет: падение, мягкая посадка, лава, вода и батут (`_land`,
//! `_tick_lava`, `_tick_air`, `_tramp_end` и `_rubber_tip` из scripts/entities/player.gd). Сами числа
//! считает ядро, а здесь — что из этого сказать и как часто.
use super::Scene;
use mur_glitch_core::{
    catalog::balance::LAVA_WARN_GAP,
    hero::{Landing, Soft, MAX_AIR},
    world::work::words::plural,
};

/// Ниже стольких клеток прыжок с батута — не рекорд: подпрыгнул на месте.
const TRAMP_RECORD_MIN: i32 = 3;
/// Воздуха меньше стольких секунд — пора всплывать.
const AIR_WARN: f64 = 3.;

/// Что котик уже сказал.
#[derive(Default)]
pub(super) struct Hurts {
    /// Когда в последний раз было «Горячо!», секунды игры.
    lava_said: Option<f64>,
    /// О воздухе сказано. Снова скажем, когда он наберётся.
    air_warned: bool,
    /// Про батут сказано: он стоит у дома весь день, повторять незачем. И про узкий колодец — тоже.
    tip_told: bool,
    shaft_told: bool,
    /// Лучший прыжок на батуте из профиля и новый рекорд, который профиль ещё не записал.
    pub best: u16,
    pub record: Option<u16>,
}

/// Что сказать о падении.
fn landed(landing: Landing) -> String {
    match landing {
        Landing::Pads(tiles) => format!("Мягкие подушечки: с {tiles} клеток — и ни царапинки!"),
        Landing::Rubber(tiles) => format!("Резина мягкая — с {tiles} клеток, и ни царапинки!"),
        Landing::Softened(tiles, hurt, without) => {
            format!("Резина смягчила: с {tiles} клеток −{hurt} здоровья вместо −{without}")
        }
        Landing::Cap => "Шляпка гриба мягкая — и ни царапинки!".into(),
        Landing::Shaft(tiles) => {
            format!("Лапками по стенкам: с {tiles} клеток — и ни царапинки!")
        }
        Landing::Soft(Soft::Moss) => "Мох Мурграда мягкий — и ни царапинки!".into(),
        Landing::Soft(Soft::Leaves) => "Под Большим деревом мягко: листва — и ни царапинки!".into(),
        Landing::Soft(Soft::Drift) => "Под люком целый сугроб: плюх — и ни царапинки!".into(),
        Landing::Hurt(tiles, hurt) => {
            format!("Ой! Падение с высоты {tiles} клеток: −{hurt} здоровья")
        }
    }
}

/// Рекорд батута. `prev` — прежний лучший, ноль — рекорда ещё не было.
fn record(cells: i32, prev: u16, thin: bool) -> String {
    let how = format!(
        "{cells} {}",
        plural(cells.into(), ["клетка", "клетки", "клеток"])
    );
    let mut line = if prev > 0 {
        format!("Новый рекорд батута: {how}! Прошлый — {prev}.")
    } else {
        format!("Прыжок на батуте: {how} — это твой рекорд!")
    };
    if thin {
        line += " Чем толще резина, тем выше подбросит.";
    }
    line
}

impl Scene {
    /// Новый рекорд батута, который пора записать в профиль.
    pub(crate) fn take_jump_record(&mut self) -> Option<u16> {
        self.hurts.record.take()
    }

    /// Что случилось с телом котика за шаг и что он об этом скажет.
    pub(super) fn hear_hurts(&mut self) {
        let world = &self.world;
        let hero = &world.hero;
        let mut news = Vec::new();
        if let Some(landing) = hero.feats.landed {
            let slid = matches!(landing, Landing::Shaft(_));
            if !(slid && std::mem::replace(&mut self.hurts.shaft_told, true)) {
                news.push(landed(landing));
            }
        }
        // В мастерской лава не жжёт, а в лаве котик чувствует её жар раз в двадцать секунд.
        let now = world.clock.seconds;
        let calm = self
            .hurts
            .lava_said
            .is_some_and(|said| now - said < LAVA_WARN_GAP);
        if hero.feats.scorched && !world.is_workshop() && !calm {
            self.hurts.lava_said = Some(now);
            news.push(if world.traits.lava < 1. {
                "Огнеупорные усы: лава жжёт вдвое слабее. Но всё равно выпрыгивай!".into()
            } else {
                "Горячо! Выпрыгивай из лавы!".into()
            });
        }
        if hero.air < AIR_WARN
            && !hero.is_dead()
            && !std::mem::replace(&mut self.hurts.air_warned, true)
        {
            news.push("Котику нужен воздух — всплывай!".into());
        }
        if hero.air >= MAX_AIR * world.traits.air {
            self.hurts.air_warned = false;
        }
        if hero.feats.bounced.is_some() && !std::mem::replace(&mut self.hurts.tip_told, true) {
            news.push(if self.by_touch() {
                "Резина — батут! Держи прыжок, вниз — сесть".into()
            } else {
                "Резина — батут! Держи прыжок — выше, S — сесть".into()
            });
        }
        if let Some((cells, thin)) = hero.feats.tramp {
            let best = self.hurts.best;
            if cells >= TRAMP_RECORD_MIN && cells > i32::from(best) {
                news.push(record(cells, best, thin));
                let cells = cells.min(999) as u16;
                (self.hurts.best, self.hurts.record) = (cells, Some(cells));
            }
        }
        for line in news {
            self.say(&line);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::{
        super::tests::{live, terrace},
        *,
    };
    use crate::tr::Lang;
    use mur_glitch_core::math::Vec2;

    fn said(scene: &Scene) -> Vec<String> {
        scene
            .notes
            .notes()
            .iter()
            .map(|note| note.text.clone())
            .collect()
    }

    /// Каждая строка о теле котика находится в словаре на каждом языке, со всеми числами.
    #[test]
    fn every_word_about_the_body_is_translated() {
        let mut lines: Vec<String> = [
            Landing::Pads(9),
            Landing::Rubber(24),
            Landing::Softened(20, 12, 84),
            Landing::Cap,
            Landing::Shaft(34),
            Landing::Soft(Soft::Moss),
            Landing::Soft(Soft::Leaves),
            Landing::Soft(Soft::Drift),
            Landing::Hurt(12, 36),
        ]
        .map(landed)
        .into();
        lines.extend([
            record(5, 0, true),
            record(9, 6, false),
            record(21, 9, false),
        ]);
        lines.extend(
            [
                "Горячо! Выпрыгивай из лавы!",
                "Огнеупорные усы: лава жжёт вдвое слабее. Но всё равно выпрыгивай!",
                "Котику нужен воздух — всплывай!",
                "Резина — батут! Держи прыжок, вниз — сесть",
                "Резина — батут! Держи прыжок — выше, S — сесть",
            ]
            .map(String::from),
        );
        let russian = |words: &str| words.chars().any(|ch| matches!(ch, 'А'..='я' | 'Ё' | 'ё'));
        for code in ["en", "es", "pt", "id", "tr"] {
            let lang = Lang::from_code(code);
            for line in &lines {
                let shown = lang.say(line);
                assert!(
                    shown.as_deref().is_some_and(|shown| !russian(shown)),
                    "{code}: {line} → {shown:?}"
                );
            }
        }
        let en = Lang::from_code("en");
        assert_eq!(
            en.say(&record(9, 6, false)).as_deref(),
            Some("New trampoline record: 9 blocks! Previous: 6.")
        );
    }

    /// Котик падает с двенадцати клеток на сталь: лента говорит, сколько здоровья ушло, и на другом языке тоже.
    #[test]
    fn a_fall_is_told_in_the_feed_in_the_players_language() {
        for (code, words) in [
            ("ru", "Ой! Падение с высоты 12 клеток: −36 здоровья"),
            ("en", "Ouch! Fell 12 blocks: −36 health"),
        ] {
            let mut scene = terrace();
            scene.lang = Lang::from_code(code);
            scene
                .world
                .hero
                .teleport(Vec2::new(1608., f64::from(2 * 16 - 11)));
            live(&mut scene, 2.);
            assert!(
                said(&scene).iter().any(|line| line == words),
                "{code}: {:?}",
                said(&scene)
            );
        }
    }

    /// «Горячо!» — не чаще раза в двадцать секунд, о воздухе — раз, пока он не наберётся, о батуте — один
    /// раз за игру, а рекорд — только выше прежнего, и его ждёт профиль.
    #[test]
    fn hot_air_and_trampoline_words_do_not_repeat() {
        let mut scene = terrace();
        let before = said(&scene).len();
        let hear = |scene: &mut Scene, feats: mur_glitch_core::hero::Feats, air: f64| {
            scene.world.hero.feats = feats;
            scene.world.hero.air = air;
            scene.hear_hurts();
            said(scene).len() - before
        };
        let lava = mur_glitch_core::hero::Feats {
            scorched: true,
            ..Default::default()
        };
        assert_eq!(hear(&mut scene, lava, MAX_AIR), 1);
        assert_eq!(
            hear(&mut scene, lava, MAX_AIR),
            1,
            "двадцать секунд не прошло"
        );
        scene.world.clock.seconds += LAVA_WARN_GAP;
        assert_eq!(hear(&mut scene, lava, MAX_AIR), 2);
        let calm = Default::default();
        assert_eq!(hear(&mut scene, calm, 2.), 3);
        assert_eq!(hear(&mut scene, calm, 1.), 3, "о воздухе уже сказано");
        assert_eq!(hear(&mut scene, calm, MAX_AIR), 3);
        assert_eq!(hear(&mut scene, calm, 2.), 4, "воздух набрался — снова");
        let bounced = mur_glitch_core::hero::Feats {
            bounced: Some(0.5),
            ..Default::default()
        };
        assert_eq!(hear(&mut scene, bounced, MAX_AIR), 5);
        assert_eq!(hear(&mut scene, bounced, MAX_AIR), 5, "про батут один раз");
        let series = |cells, thin| mur_glitch_core::hero::Feats {
            tramp: Some((cells, thin)),
            ..Default::default()
        };
        assert_eq!(
            hear(&mut scene, series(2, true), MAX_AIR),
            5,
            "подпрыгнул на месте"
        );
        assert_eq!(hear(&mut scene, series(6, false), MAX_AIR), 6);
        assert_eq!(scene.take_jump_record(), Some(6));
        assert_eq!(scene.take_jump_record(), None);
        assert_eq!(
            hear(&mut scene, series(5, false), MAX_AIR),
            6,
            "не выше прежнего"
        );
        assert_eq!(hear(&mut scene, series(9, false), MAX_AIR), 7);
        let last = said(&scene).pop().unwrap();
        assert_eq!(last, "Новый рекорд батута: 9 клеток! Прошлый — 6.");
    }

    #[test]
    fn a_record_counts_cells_in_russian_and_tells_about_thin_rubber() {
        assert_eq!(
            record(5, 0, false),
            "Прыжок на батуте: 5 клеток — это твой рекорд!"
        );
        assert_eq!(
            record(22, 21, true),
            "Новый рекорд батута: 22 клетки! Прошлый — 21. Чем толще резина, тем выше подбросит."
        );
        assert_eq!(
            landed(Landing::Hurt(12, 36)),
            "Ой! Падение с высоты 12 клеток: −36 здоровья"
        );
    }
}
