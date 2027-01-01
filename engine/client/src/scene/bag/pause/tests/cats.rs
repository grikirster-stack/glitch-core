//! «Котики в игре» на сервере: по странице делят хозяйство, а ушедшего друга с неё убирают.
use super::{
    language::{russian, speaks},
    *,
};
use crate::tr::Lang;
use mur_glitch_core::{
    catalog::Machine,
    terrain::Biome,
    world::{FarFriend, Reply},
};

const OWN: i64 = 7;

/// Мура на сервере, и с ней столько гостей. Ники самые длинные, какие бывают.
fn hall(home: Device, device: Device, guests: i64) -> Scene {
    let others = (2..=guests).map(|n| format!("Kisulya-{n:07}"));
    let nicks: Vec<String> = ["Mura".into(), "Pushok".into()]
        .into_iter()
        .chain(others)
        .take(guests as usize + 1)
        .collect();
    hall_of(home, device, &nicks)
}

/// Котики с такими никами в мире на сервере. Ход у первого, пауза открыта.
fn hall_of(home: Device, device: Device, nicks: &[String]) -> Scene {
    let mut scene = terrace();
    scene.fit(shape(home), home);
    scene.play_with(device);
    let blank = scene.world.guest();
    scene.world.open_to_guests(Mode::Text);
    for (n, nick) in (0..).zip(nicks) {
        let mut guest = blank.clone();
        guest.uid = OWN + n;
        guest.sower.nick.clone_from(nick);
        guest.look = Some(n as u16 % 8);
        scene.world.join(guest);
    }
    scene.world.pass_turn(0);
    scene.open_pause();
    scene
}

/// Нажать кнопку с этими словами. Их может быть несколько: тогда первую.
fn click(scene: &mut Scene, words: &str) {
    let buttons = scene.pause_sheet().buttons;
    let found = buttons.iter().find(|(.., label)| label.starts_with(words));
    let area = found
        .unwrap_or_else(|| panic!("нет «{words}»: {buttons:?}"))
        .1;
    scene.point_to(area);
    assert_eq!(scene.press_pause(), None);
}

/// Вышить рисунок котику на этом месте.
fn sew(scene: &mut Scene, who: usize) {
    scene.world.pass_turn(who);
    scene.world.sewn.chest = Some([4; 56]);
    scene.world.pass_turn(0);
}

fn told(scene: &Scene) -> (&str, bool) {
    let (words, is_good) = &scene.pause.as_ref().unwrap().told;
    (words, *is_good)
}

fn names(scene: &Scene) -> Vec<String> {
    let cats = scene.pause_sheet().cats;
    cats.into_iter().map(|row| row.2).collect()
}

/// Необязательный кадр для документации.
fn frame(scene: &mut Scene, label: &str) {
    let Some(folder) = std::env::var_os("MUR_CATS_SHOTS") else {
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
fn a_kitty_shares_the_farm_right_from_the_pause() {
    let mut scene = hall(Device::Keys, Device::Keys, 1);
    let place = scene.world.hero.position;
    let (x, y) = mur_glitch_core::body::cell_of(place);
    let burner = mur_glitch_core::worldgen::Cell { x: x + 3, y };
    scene.world.build(Machine::Burner, burner).unwrap();
    let burner = scene.world.building_at(burner).unwrap();
    let can_take = |scene: &mut Scene| {
        scene.world.pass_turn(1);
        let can = scene.world.can_take(burner);
        scene.world.pass_turn(0);
        can
    };
    scene.turn_pause(Page::Cats(0));
    assert_eq!(names(&scene), ["Pushok"]);
    assert!(!can_take(&mut scene));
    click(&mut scene, "Делить хозяйство");
    let (words, is_good) = told(&scene);
    assert!(is_good && words.starts_with("Хозяйство общее с котиком Pushok"));
    assert!(can_take(&mut scene));

    // Друг вышел, но со страницы не пропал: передумать можно и без него.
    scene.world.part(OWN + 1);
    assert_eq!(names(&scene), ["Pushok · не в игре"]);
    click(&mut scene, "Не делить хозяйство");
    let over = "Хозяйство больше не общее с котиком Pushok.";
    assert_eq!(told(&scene), (over, true));
    assert_eq!(names(&scene), [""; 0]);
    scene.turn_pause(Page::Cats(0));
    let speech = scene.pause_sheet().speech;
    assert_eq!(speech[0].1, "Других котиков в игре пока нет.");
}

/// Во вселенной друг бывает и в другом краю: он в игре, и видно где. Хозяйство делят сразу на все края, и с ним тоже.
#[test]
fn a_kitty_in_another_land_is_on_the_page_too() {
    let mut scene = hall(Device::Keys, Device::Keys, 2);
    let farm = |scene: &Scene| {
        let buttons = scene.pause_sheet().buttons.into_iter();
        let farm = buttons.filter_map(|(button, _, words)| match button {
            Button::Farm { with, .. } => Some((with - OWN, words)),
            _ => None,
        });
        farm.collect::<Vec<_>>()
    };
    scene.turn_pause(Page::Cats(0));
    click(&mut scene, "Делить хозяйство");
    // Связь нужна кнопкам «Перекличка» и «Чат».
    scene.invite(Ether::new(Air::default()).wire(1), PORT);
    let far = |uid: i64, nick: &str, place: Biome| FarFriend {
        uid,
        nick: nick.into(),
        face: 3,
        place: place.into(),
    };
    scene.world.part(OWN + 1);
    scene.world.far_friends = vec![
        far(OWN + 1, "Pushok", Biome::Snow),
        far(OWN + 9, "Ryzhik", Biome::City),
    ];
    scene.pretend_friends(&["Kisulya"]);
    assert_eq!(
        names(&scene),
        ["Kisulya-0000002", "Pushok · Снег", "Ryzhik · Город котиков"]
    );
    assert_eq!(
        farm(&scene),
        [
            (2, "Делить хозяйство".into()),
            (1, "Не делить хозяйство".into()),
            (9, "Делить хозяйство".into())
        ]
    );
    scene.turn_pause(Page::Menu);
    let menu = scene.pause_sheet().buttons;
    assert!(menu.iter().any(|(.., words)| words == "Котики в игре: 3"));

    scene.turn_pause(Page::Cats(0));
    frame(&mut scene, "far-cats");
    // Рядом никого: позвать некого, а сказать есть кому.
    scene.world.part(OWN + 2);
    scene.pretend_friends(&[]);
    scene.turn_pause(Page::Cats(0));
    let has = |scene: &Scene, words: &str| {
        let buttons = scene.pause_sheet().buttons;
        buttons.iter().any(|(.., label)| label == words)
    };
    assert!(!has(&scene, "Перекличка") && has(&scene, "Чат"));
    scene.world.far_friends.clear();
    assert!(!has(&scene, "Чат"));
}

#[test]
fn a_drawing_of_one_kitty_can_be_hidden_and_shown_again() {
    let mut scene = hall(Device::Keys, Device::Keys, 2);
    scene.invite(Ether::new(Air::default()).wire(1), PORT);
    sew(&mut scene, 1);
    scene.turn_pause(Page::Cats(0));
    let eyes = |scene: &Scene| {
        let buttons = scene.pause_sheet().buttons.into_iter();
        let eyes = buttons.filter(|button| matches!(button.0, Button::Drawing(_)));
        eyes.collect::<Vec<_>>()
    };
    let press = |scene: &mut Scene, words: &str| {
        let [(Button::Drawing(uid), area, label)] = &eyes(scene)[..] else {
            panic!("рисунок только у Пушка");
        };
        assert_eq!((*uid, &**label), (OWN + 1, words));
        scene.point_to(*area);
        let wish = scene.press_pause();
        let Some(Wish::Set("access", "hidden", list)) = wish else {
            panic!("{wish:?}");
        };
        let list = list.as_dictionary().unwrap().0.clone();
        // Ответ профиля: он запомнил список и вернул его миру.
        scene.hidden = list
            .iter()
            .map(|(uid, nick)| (uid.as_int().unwrap(), nick.as_str().unwrap().into()))
            .collect();
    };
    assert!(scene.drawing_of(OWN + 1).is_some());
    press(&mut scene, "Скрыть рисунок");
    let hidden = "Рисунок котика Pushok скрыт — только у тебя на экране.";
    assert_eq!(told(&scene), (hidden, true));
    assert!(scene.drawing_of(OWN + 1).is_none());
    assert_eq!(scene.hidden[&(OWN + 1)], "Pushok");
    press(&mut scene, "Показать рисунок");
    assert_eq!(told(&scene), ("Рисунок котика Pushok снова виден.", true));
    assert!(scene.drawing_of(OWN + 1).is_some() && scene.hidden.is_empty());
    // Настройка прячет сразу все, и кнопок у котиков нет.
    scene.shows_drawings = false;
    assert!(scene.drawing_of(OWN + 1).is_none());
    assert!(eyes(&scene).is_empty());
}

#[test]
fn however_many_kitties_play_the_page_fits_and_turns() {
    for (home, device) in [
        (Device::Keys, Device::Keys),
        (Device::Keys, Device::Gamepad),
        (Device::Touch, Device::Touch),
    ] {
        for guests in [0, 1, 3, 12] {
            let mut scene = hall(home, device, guests);
            // Связь нужна кнопкам «Перекличка» и «Чат».
            scene.invite(Ether::new(Air::default()).wire(1), PORT);
            let company = ["Pushok"; 12];
            scene.pretend_friends(&company[..guests as usize]);
            for with in (1..=guests).step_by(2) {
                scene.ask(Command::ShareFarm {
                    with: OWN + with,
                    shares: true,
                });
            }
            for who in (1..=guests).step_by(3) {
                sew(&mut scene, who as usize);
                if who % 2 == 0 {
                    scene.hidden.insert(OWN + who, String::new());
                }
            }
            let menu = scene.pause_sheet().buttons;
            let page = Button::Turn(Page::Cats(0));
            let button = menu.iter().find(|button| button.0 == page).unwrap();
            // Одному не говорят, что играют друзья.
            let (count, lead) = match guests {
                0 => ("только ты".into(), "Мир общий и на паузе не стоит"),
                _ => (guests.to_string(), "Друзья играют, и мир не ждёт"),
            };
            assert_eq!(button.2, format!("Котики в игре: {count}"));
            assert_eq!(scene.pause_sheet().lead, lead);

            scene.turn_pause(Page::Cats(0));
            let mut seen = Vec::new();
            loop {
                let sheet = scene.pause_sheet();
                check_small(&sheet, scene.sizes().big, 1);
                reach(&mut scene, &sheet);
                seen.extend(names(&scene));
                let turn = sheet.buttons.iter().find_map(|(button, ..)| match button {
                    Button::Turn(page @ Page::Cats(1..)) => Some(*page),
                    _ => None,
                });
                let Some(next) = turn else { break };
                scene.turn_pause(next);
            }
            assert_eq!(seen.len(), guests as usize, "каждый по разу");
        }
    }
}

#[test]
fn the_page_and_its_answers_speak_the_players_language() {
    for code in ["en", "es", "pt", "id", "tr"] {
        for (home, device) in [(Device::Keys, Device::Keys), (Device::Touch, Device::Touch)] {
            let mut scene = hall(home, device, 3);
            scene.lang = Lang::from_code(code);
            speaks(&mut scene, code);
            scene.turn_pause(Page::Cats(0));
            speaks(&mut scene, code);
            for (n, shares) in [(1, true), (1, false), (2, true), (0, true), (50, true)] {
                let deed = Command::ShareFarm {
                    with: OWN + n,
                    shares,
                };
                scene.ask(deed);
                speaks(&mut scene, code);
            }
            scene.world.part(OWN + 2);
            speaks(&mut scene, code);
            sew(&mut scene, 1);
            for _ in 0..2 {
                speaks(&mut scene, code);
                let _ = scene.turn_eye(OWN + 1);
                scene.hidden = [(OWN + 1, "Pushok".into())].into();
            }
            speaks(&mut scene, code);
        }
    }
}

/// Что о чужом и общем хозяйстве говорит мир.
#[test]
fn neighbours_hear_about_farms_in_their_language() {
    let mut scene = hall(Device::Keys, Device::Keys, 1);
    let [own, nobody] = [OWN, 500];
    let replies = [Reply::Untied(own), Reply::Untied(nobody), Reply::Trap];
    let reply = |reply| crate::scene::words::reply(&scene.world, reply, 0, false);
    let mut said: Vec<String> = replies.map(reply).into();
    for shares in [true, false] {
        scene.ask(Command::ShareFarm {
            with: OWN + 1,
            shares,
        });
        scene.world.pass_turn(1);
        said.extend(scene.world.said.last().cloned());
        scene.world.pass_turn(0);
    }
    let homes = [
        Machine::Bench,
        Machine::Basket,
        Machine::Oven,
        Machine::WormBurrow,
    ];
    let others = [
        Machine::Chest,
        Machine::OrderBox,
        Machine::RequestBox,
        Machine::WormFeeder,
    ];
    let name = |kind: Machine| scene.world.catalog.item_name(kind.item().unwrap());
    for home in homes.map(name) {
        for other in others.map(|kind| name(kind).to_lowercase()) {
            said.push(format!(
                "{home} котика Mura работает только с его постройками, пока его нет в мире. Твоя постройка рядом \
                 ({other}) не в счёт."
            ));
            said.push(format!(
                "{home} работает только с постройками своего хозяина, пока его нет в мире. Твоя постройка рядом \
                 ({other}) не в счёт."
            ));
        }
    }
    for code in ["en", "es", "pt", "id", "tr"] {
        let lang = Lang::from_code(code);
        for words in &said {
            let shown = lang.say(words);
            let is_shown = shown.as_deref().is_some_and(|shown| !russian(shown));
            assert!(is_shown, "{code}: {words} → {shown:?}");
        }
    }
}

#[test]
fn frames_of_the_page_for_the_manual() {
    for (home, label) in [(Device::Keys, "Keys"), (Device::Touch, "Touch")] {
        let nicks = ["Мура", "Пушок", "Рыжик", "Уголёк", "Снежок"].map(String::from);
        let mut scene = hall_of(home, home, &nicks);
        sew(&mut scene, 1);
        scene.turn_pause(Page::Cats(0));
        click(&mut scene, "Делить хозяйство");
        frame(&mut scene, &format!("{label}-cats"));
    }
}
