//! Свободная игра на языке игрока: плашки у дерева, сундука, лежанки и терминала, усталость, тень и
//! ответы мира на то, что не вышло.
use super::*;
use crate::{scene::letters::tests::terminal, tr::Lang};
use mur_glitch_core::{
    catalog::balance::FATIGUE_EXHAUSTED,
    paws::Refusal,
    world::{Barren, Denial, Haven, Plight, Renewal},
    worldgen::PlantKind,
};

pub(in crate::scene) const LANGUAGES: [&str; 5] = ["en", "es", "pt", "id", "tr"];

pub(in crate::scene) fn is_russian(words: &str) -> bool {
    words
        .chars()
        .any(|letter| matches!(letter, 'А'..='я' | 'Ё' | 'ё'))
}

/// Площадка с котиком на этом языке и в руках у игрока это устройство.
fn terrace_in(code: &str, device: Device) -> Scene {
    let mut scene = terrace();
    match device {
        Device::Touch => scene.fit(scene.shape, Device::Touch),
        other => scene.play_with(other),
    }
    scene.lang = Lang::from_code(code);
    scene
}

fn plate(scene: &Scene) -> String {
    let lines = scene.plate().map(|(_, lines)| lines.join(" "));
    lines.unwrap_or_default()
}

/// Дерево с плодами в шаге справа.
fn tree(scene: &mut Scene, kind: PlantKind) {
    let root = scene.world.hero.position.offset(24., 11.);
    let plant = &mut scene.world.plants[0];
    plant.root = root;
    plant.kind = kind;
    plant.fruit = 2;
    plant.anchor = false;
}

/// Постройка в двух клетках справа.
fn build(scene: &mut Scene, kind: Machine) {
    let (x, y) = cell_of(scene.world.hero.position);
    scene.world.build(kind, Cell { x: x + 2, y }).unwrap();
    live(scene, 0.1);
}

#[test]
fn the_first_plates_of_free_play_speak_the_players_language() {
    let places: [(&str, fn(&mut Scene)); 6] = [
        ("яблоня", |scene| tree(scene, PlantKind::Apple)),
        ("ель", |scene| {
            scene.world.land.biome = Biome::Forest;
            tree(scene, PlantKind::Spruce);
        }),
        ("сундук", |scene| build(scene, Machine::Chest)),
        ("лежанка", |scene| build(scene, Machine::CatBed)),
        ("терминал", |scene| {
            terminal(scene, 2);
        }),
        ("усталость", |scene| {
            scene.world.hero.fatigue = FATIGUE_EXHAUSTED
        }),
    ];
    for device in [Device::Keys, Device::Gamepad, Device::Touch] {
        for (place, set) in places {
            let mut russian = terrace_in("ru", device);
            set(&mut russian);
            let said = plate(&russian);
            assert!(is_russian(&said), "{place}, {device:?}: {said}");
            for code in LANGUAGES {
                let mut scene = terrace_in(code, device);
                set(&mut scene);
                let shown = plate(&scene);
                assert!(
                    !shown.is_empty() && !is_russian(&shown),
                    "{place}, {device:?}, {code}: {said} → {shown}"
                );
            }
        }
    }
}

/// Плашка каждой постройки, которую ставит игрок, — на его языке.
#[test]
fn the_plate_of_every_building_speaks_every_language() {
    let (mut left, mut read) = (Vec::new(), 0);
    for kind in Item::collection().iter().filter_map(|item| item.machine()) {
        for device in [Device::Keys, Device::Touch] {
            let mut scene = terrace_in("ru", device);
            let (x, y) = cell_of(scene.world.hero.position);
            // Росток света сажают только на траву, а его слова — в проверке фермы.
            if scene.world.build(kind, Cell { x: x + 2, y }).is_err() {
                continue;
            }
            live(&mut scene, 0.1);
            let said = plate(&scene);
            read += usize::from(is_russian(&said));
            for code in LANGUAGES {
                scene.lang = Lang::from_code(code);
                let shown = plate(&scene);
                if is_russian(&shown) {
                    left.push(format!("{code}: {said} → {shown}"));
                }
            }
        }
    }
    assert!(read > 100, "прочитано плашек: {read}");
    assert!(left.is_empty(), "{}", left.join("\n"));
}

/// Старый мир достроился, когда его открыли. Игра говорит об этом один раз.
#[test]
fn an_older_world_tells_once_what_has_grown_in_it() {
    let news = [Renewal::Village, Renewal::City, Renewal::Cableway];
    for code in ["ru"].into_iter().chain(LANGUAGES) {
        let mut scene = terrace_in(code, Device::Keys);
        scene.world.renewals = news.into();
        scene.remind();
        let notes = scene.notes.notes().iter();
        let mut said: Vec<String> = notes.map(|note| note.original().to_owned()).collect();
        // Длинная новость занимает в ленте несколько записей.
        said.dedup();
        for (line, news) in said.iter().zip(news) {
            if code == "ru" {
                assert_eq!(line, news.words());
            } else {
                assert!(!is_russian(line), "{code}: {line}");
            }
        }
        scene.notes.clear();
        scene.remind();
        assert_eq!(
            scene.notes.notes()[0].original(),
            said[news.len()],
            "{code}"
        );
    }
}

#[test]
fn what_the_world_answers_a_kitty_is_said_in_every_language() {
    let plights = [
        Plight::Tired,
        Plight::Drowsy,
        Plight::Collapsed,
        Plight::Slept,
        Plight::Fresh,
        Plight::Rested,
        Plight::Groggy,
        Plight::Roused,
        Plight::Sound,
        Plight::Startled,
        Plight::Spared,
        Plight::Caught,
        Plight::Cradled,
        Plight::Home,
        Plight::HomeSafe,
    ];
    let mut said: Vec<String> = Vec::new();
    for touch in [false, true] {
        said.extend(
            plights
                .iter()
                .filter_map(|&plight| words::plight(plight, touch))
                .map(Into::into),
        );
        said.push(words::warning(touch).into());
        said.push(words::carried(touch).into());
    }
    let others = [
        words::SLEEPY,
        words::TIRED,
        words::NIGHT_SLEEP,
        words::BY_CORE,
    ];
    said.extend(others.map(Into::into));
    let refusals = [
        Refusal::Far,
        Refusal::Busy,
        Refusal::Hero,
        Refusal::Guarded,
        Refusal::Yard,
        Refusal::NoVent,
        Refusal::NotSnow,
        Refusal::NotWater,
        Refusal::Lava,
        Refusal::Shallow,
        Refusal::NoRoom,
        Refusal::Full,
    ];
    said.extend(refusals.map(|why| words::refusal(why).to_owned()));
    let barren = [
        Barren::Filled,
        Barren::NoSand,
        Barren::NoSoil,
        Barren::Covered,
        Barren::Taken,
        Barren::Close,
        Barren::Crowded,
        Barren::Fountain,
    ];
    let denials = barren.map(Denial::Barren).into_iter().chain([
        Denial::Busy,
        Denial::Wet,
        Denial::Cramped,
        Denial::Soil,
        Denial::Permanent,
        Denial::Kept,
        Denial::NotEmpty,
        Denial::Shared,
        Denial::Foreign,
        Denial::Post,
        Denial::Anchor,
        Denial::Orchard,
        Denial::Fixed(PlantKind::Cow),
        Denial::Fixed(PlantKind::Boletus),
        Denial::Fixed(PlantKind::Apple),
    ]);
    // Друга с номером 0 зовут латиницей, чтобы в переводе не осталось русских букв, а пятого никто не знает.
    let mut world = terrace().world;
    world.sower.nick = "Tim".into();
    let farm = |uid| {
        let blast = Denial::Blast(Haven::Farm(uid));
        [Denial::Barred(uid), Denial::Settings(uid), blast]
    };
    let denials = denials.chain(farm(0)).chain(farm(5));
    said.extend(denials.map(|why| words::denial(&world, why, Item::APPLE)));
    // Там, где нет ниндзя, котики приходят работать сами.
    said.push(
        "Утром заглянул котик: «Мур! Ищу работу». В рецептах появились корзина и тележка: поставь — и завтра он \
         останется."
            .into(),
    );
    said.extend(
        [
            "Рецепт откроет котик, который заглянет к тебе на рассвете",
            "Рабочее место: котик трясёт деревья и носит плоды в сундук",
            // Песня семёрки у ядра кончилась.
            "Ниндзя послушал семёрку — и вспомнил своё имя!",
            "Ниндзя послушали семёрку — и вспомнили свои имена!",
        ]
        .map(String::from),
    );
    for code in LANGUAGES {
        let lang = Lang::from_code(code);
        for words in &said {
            let shown = lang.say(words);
            let is_shown = shown.as_deref().is_some_and(|shown| !is_russian(shown));
            assert!(is_shown, "{code}: {words} → {shown:?}");
        }
    }
}
