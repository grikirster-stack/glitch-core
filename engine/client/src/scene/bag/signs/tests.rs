//! Замок со значками с обеих сторон: хозяйка его вешает и снимает, гость угадывает.
use super::*;
use crate::{
    scene::{tests::terrace, words::status},
    screen::Device,
    tr::Lang,
};
use mur_glitch_core::{
    body::{cell_of, center},
    catalog::{Item, Machine, Tile},
    chat::Mode,
    inventory::Stack,
    math::Vec2,
    world::{Notice, Turn, STEP},
};

const LANGUAGES: [&str; 5] = ["en", "es", "pt", "id", "tr"];
const SECRET: Signs = [Sign::Star, Sign::Paw, Sign::Moon];

fn is_russian(words: &str) -> bool {
    words
        .chars()
        .any(|letter| matches!(letter, 'А'..='я' | 'Ё' | 'ё'))
}

/// Мура и Пушок в мире на сервере у Муриного сундука. Ход у Муры.
fn beside_a_chest(device: Device) -> (Scene, Cell) {
    let mut scene = terrace();
    match device {
        Device::Touch => scene.fit(scene.shape, Device::Touch),
        other => scene.play_with(other),
    }
    let place = scene.world.hero.position;
    let guest = scene.world.guest();
    scene.world.open_to_guests(Mode::Text);
    for (uid, nick) in [(7, "Mura"), (8, "Pushok")] {
        let mut guest = guest.clone();
        guest.uid = uid;
        guest.sower.nick = nick.into();
        let who = scene.world.join(guest);
        scene.world.pass_turn(who);
        scene
            .world
            .hero
            .teleport(place + Vec2::new(16. * who as f64, 0.));
    }
    scene.world.pass_turn(0);
    let (x, y) = cell_of(place);
    let cell = Cell { x: x + 3, y };
    assert_eq!(scene.world.cells.tile(x, y), Tile::AIR.0);
    scene.world.build(Machine::Chest, cell).unwrap();
    let i = scene.world.building_at(cell).unwrap();
    let chest = scene.world.buildings[i].chest.as_mut().unwrap();
    chest.slots[0] = Stack::new(Item::COAL, 12);
    chest.slots[1] = Stack::new(Item::APPLE, 3);
    scene.open_window(Some(cell));
    (scene, cell)
}

/// Теперь у сундука этот котик.
fn swap_paws(scene: &mut Scene, who: usize, cell: Cell) {
    scene.close_window();
    scene.world.pass_turn(who);
    scene.open_window(Some(cell));
}

fn area(scene: &Scene, spot: Spot) -> Option<Area> {
    let mut spots = scene.spots().into_iter();
    spots
        .find(|&(known, _)| known == spot)
        .map(|(_, area)| area)
}

fn press(scene: &mut Scene, spot: Spot) {
    let Area(x, y, wide, tall) = area(scene, spot).unwrap_or_else(|| panic!("нет {spot:?}"));
    let (left, top) = scene.shape.stage();
    let at = (left + x + wide / 2, top + y + tall / 2);
    assert_eq!(scene.press_window(at, false, false), None);
}

/// Набрать значки, нажимая на каждый по кругу.
fn choose(scene: &mut Scene, signs: Signs) {
    for (n, sign) in signs.into_iter().enumerate() {
        for _ in 0..4 {
            if scene.window.signs.signs[n] != sign {
                press(scene, Spot::Sign(n));
            }
        }
        assert_eq!(scene.window.signs.signs[n], sign);
    }
}

fn wait(scene: &mut Scene, seconds: f64) {
    for _ in 0..(seconds / STEP).round() as usize {
        scene.world.play_turn(&[]);
        scene.world.pass_turn(1);
        scene.step_window();
    }
}

/// Необязательный кадр для документации.
fn frame(scene: &mut Scene, label: &str) {
    let Some(folder) = std::env::var_os("MUR_SIGN_SHOTS") else {
        return;
    };
    let (wide, tall) = scene.shape.size;
    let mut data = Vec::new();
    data.extend((wide as u32).to_le_bytes());
    data.extend((tall as u32).to_le_bytes());
    for dot in scene.shot() {
        data.extend_from_slice(&dot.to_be_bytes()[1..]);
    }
    std::fs::write(
        std::path::Path::new(&folder).join(format!("{label}.rgb")),
        data,
    )
    .unwrap();
}

#[test]
fn a_mistress_shuts_her_chest_and_a_guest_guesses_the_signs() {
    for device in [Device::Keys, Device::Touch] {
        let (mut scene, cell) = beside_a_chest(device);
        // Замка ещё нет: рядом с меткой базы кнопка «Значки».
        assert!(area(&scene, Spot::Lock).is_some() && area(&scene, Spot::Mark).is_some());
        press(&mut scene, Spot::Signs);
        assert!(area(&scene, Spot::Mark).is_none() && area(&scene, Spot::Lock).is_none());
        choose(&mut scene, SECRET);
        frame(&mut scene, &format!("{device:?}-hang"));
        press(&mut scene, Spot::HangSigns);
        assert_eq!(scene.world.known_signs(), Some(SECRET));
        assert!(!scene.shows_signs());
        frame(&mut scene, &format!("{device:?}-hung"));

        // Гость видит те же места пустыми и не знает, что под ними.
        swap_paws(&mut scene, 1, cell);
        assert!(scene.shows_signs() && scene.world.known_signs().is_none());
        assert_eq!(scene.window.signs.signs, [Sign::Paw; 3]);
        press(&mut scene, Spot::TrySigns);
        assert_eq!(scene.window.told.0, LockNews::Wrong.words());
        assert_eq!(scene.signs_deed(Spot::TrySigns), "Уже было");
        frame(&mut scene, &format!("{device:?}-guess"));
        choose(&mut scene, SECRET);
        // Замок ещё щёлкает, и кнопка молчит.
        press(&mut scene, Spot::TrySigns);
        assert!(scene.world.must_guess());
        wait(&mut scene, 1.2);
        press(&mut scene, Spot::TrySigns);
        assert_eq!(scene.window.told.0, LockNews::Right.words());
        assert!(!scene.shows_signs() && area(&scene, Spot::Signs).is_none());
        press(&mut scene, Spot::Take);
        let i = scene.world.building_at(cell).unwrap();
        let chest = scene.world.buildings[i].chest.as_ref().unwrap();
        assert!(chest.slots.iter().all(Stack::is_empty));

        // Хозяйка видит, кто угадал, и снимает замок той же кнопкой.
        swap_paws(&mut scene, 0, cell);
        let tip = scene.signs_tip(Spot::Signs);
        assert!(tip[0].0.contains("звезда, лапка, луна") && tip[1].0.contains("Pushok"));
        press(&mut scene, Spot::Signs);
        assert_eq!(scene.window.signs.signs, SECRET);
        assert_eq!(scene.signs_deed(Spot::HangSigns), "Снять замок");
        press(&mut scene, Spot::KeepSigns);
        assert_eq!(scene.world.known_signs(), Some(SECRET));
        press(&mut scene, Spot::Signs);
        press(&mut scene, Spot::HangSigns);
        assert_eq!(scene.world.known_signs(), None);
        assert_eq!(scene.window.told.0, LockNews::Removed.words());
    }
}

#[test]
fn every_button_has_room_and_none_lies_on_another() {
    let crosses =
        |a: Area, b: Area| a.0 < b.0 + b.2 && b.0 < a.0 + a.2 && a.1 < b.1 + b.3 && b.1 < a.1 + a.3;
    for device in [Device::Keys, Device::Touch] {
        let (mut scene, cell) = beside_a_chest(device);
        let check = |scene: &Scene| {
            let (spots, frame) = (scene.spots(), scene.plan().frame);
            for (n, &(spot, area)) in spots.iter().enumerate() {
                let Area(x, y, wide, tall) = area;
                let fits = frame.holds((x, y)) && frame.holds((x + wide - 1, y + tall - 1));
                assert!(fits, "{device:?} {spot:?}");
                let clash = spots[n + 1..]
                    .iter()
                    .find(|(_, other)| crosses(area, *other));
                assert!(clash.is_none(), "{device:?} {spot:?} и {clash:?}");
            }
        };
        check(&scene);
        press(&mut scene, Spot::Signs);
        check(&scene);
        press(&mut scene, Spot::HangSigns);
        check(&scene);
        swap_paws(&mut scene, 1, cell);
        check(&scene);
        for code in ["ru"].into_iter().chain(LANGUAGES) {
            let lang = Lang::from_code(code);
            for (words, spot) in [
                ("Открыть", Spot::TrySigns),
                ("Уже было", Spot::TrySigns),
                ("Запереть", Spot::HangSigns),
                ("Снять замок", Spot::HangSigns),
                ("Значки", Spot::Signs),
            ] {
                let wide = match spot {
                    Spot::TrySigns => area(&scene, spot).unwrap().2,
                    Spot::HangSigns if device == Device::Touch => 118,
                    Spot::HangSigns => 76,
                    _ => scene.beside_mark(scene.plan().mark).1 .2,
                };
                let words = lang.text(words);
                assert!(
                    text::width(words, 1) <= wide - 4,
                    "{device:?} {code}: {words}"
                );
            }
        }
    }
}

#[test]
fn everything_about_a_padlock_is_said_in_every_language() {
    let (mut scene, cell) = beside_a_chest(Device::Keys);
    let news = [
        LockNews::Hung,
        LockNews::Removed,
        LockNews::Right,
        LockNews::Wrong,
        LockNews::Slow,
        LockNews::Free,
        LockNews::Fixed,
        LockNews::Foreign,
    ];
    let mut said: Vec<String> = news.map(|news| news.words().into()).into();
    said.extend(Sign::ALL.map(|sign| sign.name().into()));
    said.extend(["Открыть", "Уже было", "Запереть", "Снять замок", "Значки"].map(Into::into));
    said.append(&mut scene.world.said);
    said.extend(
        scene
            .signs_tip(Spot::Signs)
            .into_iter()
            .map(|(words, _)| words),
    );
    press(&mut scene, Spot::Signs);
    choose(&mut scene, SECRET);
    said.extend(
        scene
            .signs_tip(Spot::Sign(0))
            .into_iter()
            .map(|(words, _)| words),
    );
    press(&mut scene, Spot::HangSigns);
    said.push(scene.world.barred_words(7));
    said.push(scene.world.barred_words(99));
    said.push(scene.world.settings_words(7));
    said.push(scene.world.settings_words(99));
    swap_paws(&mut scene, 1, cell);
    said.extend(
        scene
            .signs_tip(Spot::TrySigns)
            .into_iter()
            .map(|(words, _)| words),
    );
    said.push(Notice::Locked.words(&scene.world));
    said.extend(["замок: угадай три значка", "Замок: угадай три значка"].map(Into::into));
    said.push("Угадай три значка - и сундук откроется. Положить можно и так".into());
    wait(&mut scene, 1.2);
    choose(&mut scene, SECRET);
    press(&mut scene, Spot::TrySigns);
    scene.world.pass_turn(0);
    said.append(&mut scene.world.said);
    for what in ["Раздатчик", "Горелка"] {
        let about = [
            "на сундуке рядом замок, из него не берёт. Угадай значки — и возьмёт.",
            "сундук рядом чужой — из него не берёт.",
            "сундук котика Mura чужой — из него не берёт.",
            "сундук рядом заперт, пока его хозяина нет в мире, — из него не берёт.",
            "сундук котика Mura заперт, пока его нет в мире, — из него не берёт.",
        ];
        said.extend(about.map(|about| format!("{what}: {about}")));
    }
    said.extend(
        [
            "Эта вещь ждёт хозяина: взять её может только он.",
            "Эта вещь — из хозяйства котика Mura: она ждёт его, взять её может только он.",
            "Этот пруд доступен только хозяину и его друзьям.",
            "Пруд котика Mura доступен только хозяину и его друзьям.",
            "Удочка занята: рыбачит другой котик.",
        ]
        .map(Into::into),
    );
    said.push("Рядом постройки котика Mura: здесь взрывать нельзя.".into());
    said.push("Кто-то угадал значки твоего сундука! Смени их в его окне.".into());
    // Подсказка с заметками друзей собрана уже на языке игрока.
    for code in LANGUAGES {
        let lang = Lang::from_code(code);
        for words in &said {
            let shown = lang.say(words);
            let is_shown = shown.as_deref().is_some_and(|shown| !is_russian(shown));
            assert!(is_shown, "{code}: {words} → {shown:?}");
        }
        scene.lang = lang;
        scene.close_window();
        scene.open_window(Some(cell));
        for (words, _) in scene.signs_tip(Spot::Signs) {
            assert!(!is_russian(&words), "{code}: {words}");
        }
    }
}

/// Хозяйка давно не заходила: скоро её сундуки станут общими, и гость узнаёт об этом с плашки, из окна и из отказов.
#[test]
fn a_guest_reads_when_a_forgotten_chest_becomes_everyones() {
    for device in [Device::Keys, Device::Touch] {
        let (mut scene, cell) = beside_a_chest(device);
        press(&mut scene, Spot::Signs);
        choose(&mut scene, SECRET);
        press(&mut scene, Spot::HangSigns);
        scene.close_window();
        let boxed = Cell {
            x: cell.x + 2,
            y: cell.y,
        };
        let world = &mut scene.world;
        world.build(Machine::RequestBox, boxed).unwrap();
        world.unix = 1_900_000_000;
        world.part(7);
        world.pass_turn(0);
        world.unix += 97 * 86_400;
        let mut said = vec![
            world.barred_words(7),
            world.settings_words(7),
            "Это чужая постройка: забрать её может только хозяин. Через 9 дней она станет общей.".into(),
            "Хозяина этого ящика сейчас нет в мире: настройки менять нельзя. Через 1 день он станет общим.".into(),
            "Хозяина этого сундука сейчас нет в мире: положить можно, взять — нет. Через 1 день он станет общим.".into(),
            "Это сундук котика Mura: положить можно, взять — нет.".into(),
            "На сундуке замок: угадай три значка — и он откроется. Через 9 дней он станет общим.".into(),
        ];
        for (cell, plate, hint) in [
            (
                cell,
                "Замок, через 3 дня станет общим",
                "Угадай три значка - и сундук откроется · через 3 дня станет общим",
            ),
            (
                boxed,
                "Заперт, через 3 дня станет общим",
                "Сундук заперт: положить можно, взять - нет · через 3 дня станет общим",
            ),
        ] {
            assert_eq!(status(&scene.world, cell).as_deref(), Some(plate));
            scene.open_window(Some(cell));
            assert_eq!(scene.hint().0, hint);
            scene.pointer = (0, 0);
            frame(&mut scene, &format!("{device:?}-forgotten-{}", cell.x));
            let denied = Notice::Locked.words(&scene.world);
            assert!(
                denied.ends_with(" Через 3 дня он станет общим."),
                "{denied}"
            );
            said.extend([plate.into(), hint.into(), denied]);
        }

        // Срок вышел: сундук открыт, а об общем хозяйстве сказано вслух.
        scene.close_window();
        let unix = scene.world.unix + 4 * 86_400;
        let turn = Turn {
            unix,
            ..Turn::default()
        };
        scene.world.unix = unix;
        scene.world.sweep_farms();
        scene.world.take_turn(&turn);
        let i = scene.world.building_at(cell).unwrap();
        assert!(!scene.world.is_foreign_chest(i));
        let news = "Хозяйство котика Mura стало общим: его можно разобрать и построить своё.";
        assert!(scene.world.said.iter().any(|words| words == news));
        said.push(news.into());
        said.push(
            "Давно оставленное хозяйство стало общим: его можно разобрать и построить своё.".into(),
        );
        said.push("Замок, через 1 день станет общим".into());
        for code in LANGUAGES {
            let lang = Lang::from_code(code);
            for words in &said {
                let shown = lang.say(words);
                let is_shown = shown.as_deref().is_some_and(|shown| !is_russian(shown));
                assert!(is_shown, "{code}: {words} → {shown:?}");
            }
        }
    }
    let one = |code| Lang::from_code(code).say("Замок, через 1 день станет общим");
    assert_eq!(
        one("id").unwrap(),
        "Terkunci, jadi milik bersama dalam 1 hari"
    );
}

/// Раздатчик Муры бросил яблоко, пока её не было. Гость видит на нём замочек, а сама она — нет.
#[test]
fn a_thing_that_waits_for_its_owner_wears_a_lock() {
    let (mut scene, cell) = beside_a_chest(Device::Keys);
    scene.close_window();
    let spot = center((cell.x + 2, cell.y));
    let world = &mut scene.world;
    world.drops.spill(Stack::new(Item::APPLE, 3), spot, true);
    world.drops.list[0].kept_for = 7;
    wait(&mut scene, 1.5);
    let mut changes = |who: usize| {
        scene.world.pass_turn(who);
        let [waits, common] = [7, 0].map(|owner| {
            scene.world.drops.list[0].kept_for = owner;
            frame(&mut scene, &format!("waits-{owner}-{who}"));
            scene.shot()
        });
        let dots = waits.iter().zip(&common);
        dots.filter(|(waits, common)| waits != common).count()
    };
    let (own, foreign) = (changes(0), changes(1));
    assert_eq!(own, 0);
    assert!((20..=60).contains(&foreign), "{foreign}");
}
