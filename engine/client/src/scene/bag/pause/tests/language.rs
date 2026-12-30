//! Пауза на каждом языке: страницы переведены целиком, влезают в кадр и слушаются рамки. Ответы на
//! нажатия и строки ленты о навыках и подарках — тоже на языке игрока.
use super::*;
use crate::{render::Canvas, tr::Lang};

const LANGUAGES: [&str; 5] = ["en", "es", "pt", "id", "tr"];

/// Обещание листка в меню: перечисление через запятую, где в одной из частей своя запятая, и просьба.
const PROMISE: &str = "Пока тебя нет, мир не замрёт: подрастут саженцы (24), созреют плоды, наберётся вода в \
    бочках, подрастут ростки света, пока в горелке есть топливо. Росток света в темноте: посвети на него \
    горелкой — и он будет расти без тебя.";

pub(super) fn russian(line: &str) -> bool {
    line.chars()
        .any(|letter| matches!(letter, 'А'..='я' | 'Ё' | 'ё'))
}

/// Надписи паузы так, как их рисуют.
fn drawn(scene: &Scene) -> Vec<String> {
    let (wide, tall) = STAGE.size;
    let mut pixels = vec![0; (wide * tall) as usize];
    let mut canvas = Canvas::new(&mut pixels, STAGE.size);
    canvas.lang = scene.lang;
    text::shown(|| scene.draw_pause(&mut canvas))
}

/// Страница переведена, влезает в кадр и до каждой кнопки доходит рамка. Подписям, которым тесно под
/// пальцем, можно быть мельче: так их и рисуют.
pub(super) fn speaks(scene: &mut Scene, code: &str) -> Sheet {
    let sheet = scene.pause_sheet();
    let big = scene.sizes().big;
    check_small(&sheet, big, 1);
    reach(scene, &sheet);
    let Area(_, _, wide, _) = sheet.frame.unwrap();
    let fits = |size: i32| text::width(sheet.title, size) <= wide - SIDE;
    assert!(fits(big + 1) || fits(big), "{code}: {}", sheet.title);
    let left: Vec<_> = drawn(scene)
        .into_iter()
        .filter(|line| russian(line))
        .collect();
    assert!(left.is_empty(), "{code} {:?}: {left:?}", sheet.title);
    sheet
}

#[test]
fn every_page_speaks_the_players_language_and_still_fits() {
    let places = [
        (Device::Keys, Device::Keys),
        (Device::Touch, Device::Touch),
        (Device::Keys, Device::Gamepad),
    ];
    for code in LANGUAGES {
        for (home, device) in places {
            let mut scene = terrace();
            scene.lang = Lang::from_code(code);
            scene.world.purse.fish = Some(99_999);
            scene.world.gifts.waits = true;
            for &perk in &Perk::ALL[..3] {
                scene.world.gifts.worn.set(perk, true);
            }
            scene.fit(shape(home), home);
            scene.play_with(device);
            scene.open_pause();
            scene.pause.as_mut().unwrap().promise = PROMISE.into();
            let mut pages = vec![Page::Menu, Page::Rules, Page::Exit, Page::Paid, Page::Purse];
            pages.extend([Page::Result, Page::Close]);
            let mut i = 0;
            while i < pages.len() {
                scene.turn_pause(pages[i]);
                let sheet = speaks(&mut scene, code);
                for (button, ..) in &sheet.buttons {
                    if let Button::Turn(next) = button {
                        if !pages.contains(next) {
                            pages.push(*next);
                        }
                    }
                }
                i += 1;
            }
            assert!(pages.contains(&Page::Gift) && pages.contains(&Page::Settings));
            // Подарок взят: страница о том, когда придёт следующий.
            scene.world.gifts.waits = false;
            scene.turn_pause(Page::Gift);
            speaks(&mut scene, code);
            // Мир записан, и это сказано на самой кнопке.
            scene.turn_pause(Page::Menu);
            scene.saved();
            speaks(&mut scene, code);
            // Котик вернулся: что выросло без него.
            scene.resume();
            let back = scene.world.come_back(2880., false).unwrap();
            let question = "Позвать тебя, когда Росинка вернётся из рейсов?".to_owned();
            for question in [None, Some(question)] {
                let count = 1 + usize::from(question.is_some());
                scene.greet(&back, question);
                assert_eq!(
                    scene.pause.as_ref().map(|pause| pause.page),
                    Some(Page::Home)
                );
                assert_eq!(speaks(&mut scene, code).buttons.len(), count);
                scene.resume();
            }
        }
    }
}

#[test]
fn friends_far_away_read_the_way_in_their_language() {
    for code in LANGUAGES {
        for (home, device) in [(Device::Keys, Device::Keys), (Device::Touch, Device::Touch)] {
            let mut scene = terrace();
            scene.lang = Lang::from_code(code);
            scene.fit(shape(home), home);
            scene.play_with(device);
            scene.invite(Ether::new(Air::default()).wire(1), PORT);
            scene.pretend_friends(&["Pushok", "Snezhok"]);
            scene.open_pause();
            for passage in [
                Passage::Asking,
                Passage::Open(gate()),
                Passage::Shut(Trouble::Silent),
                Passage::Shut(Trouble::Refused),
                Passage::Shut(Trouble::Shared),
            ] {
                scene.open_door(|_| Door::known(passage));
                for page in [Page::Friends, Page::Far, Page::Manual, Page::Settings] {
                    scene.turn_pause(page);
                    speaks(&mut scene, code);
                }
            }
            // Письмо другу — тоже на языке игрока, и код в нём находится.
            scene.open_door(|_| Door::known(Passage::Open(gate())));
            scene.turn_pause(Page::Far);
            let Some(Wish::Share(letter)) = scene.share_code() else {
                panic!("{code}: кода нет");
            };
            assert!(
                !russian(&letter) && Invite::find(&letter).is_some(),
                "{code}: {letter}"
            );
        }
    }
}

#[test]
fn answers_and_news_about_keys_skills_and_gifts_are_translated() {
    let warnings = [
        "Котик отдыхает",
        "Игра сохранена",
        "Не удалось сохранить. Повтори запись",
        "Сети нет. Проверь Wi-Fi",
        "Ошибка записи. Попробуй ещё раз",
        "Мир друга хранит он сам",
        "Не удалось записать итог главы",
        "Кошелёк не записался. Повтори попытку",
        "Журнал изменился или недоступен",
        "Мир закрыт для друзей",
        "Не записалось: мало места",
        "Не удалось открыть сохранение",
        "Мир изменился или не записался. Попробуй ещё раз",
        "Адреса тут нет. Это четыре числа, например 93.184.216.34",
        "Это домашний адрес, а нужен внешний",
        "Скопировано. Вставь это в письмо другу",
        "Не скопировалось. Нажми ещё раз",
        "Всё начнётся сначала. Точно? Нажми ещё раз",
    ];
    for code in LANGUAGES {
        let mut scene = terrace();
        scene.lang = Lang::from_code(code);
        scene.open_pause();
        for words in warnings {
            scene.warn(words);
            let told = scene.in_lang(&scene.pause.as_ref().unwrap().told.0);
            assert!(!russian(&told), "{code}: {words} → {told}");
        }
        // Клавиши: ждём новую, ставим свободную, меняем местами и не берём занятую паузой.
        scene.turn_pause(Page::Keys);
        let press = |scene: &mut Scene, key: &str| {
            let sheet = scene.pause_sheet();
            let place = sheet.buttons.iter().find(|button| button.2 == key);
            scene.point_to(place.expect("такая клавиша есть").1);
            assert_eq!(scene.press_pause(), None);
        };
        press(&mut scene, "E");
        let told = |scene: &Scene| scene.in_lang(&scene.pause.as_ref().unwrap().told.0);
        assert!(
            !told(&scene).is_empty() && !russian(&told(&scene)),
            "{code}: {}",
            told(&scene)
        );
        assert!(scene.take_key(b'R').is_some());
        assert!(
            !russian(&told(&scene)) && told(&scene).contains('R'),
            "{code}: {}",
            told(&scene)
        );
        // Клавиши запоминает игра, а сцена здесь их прежние: E занята действием рядом, и они меняются.
        press(&mut scene, "Q");
        assert!(scene.take_key(b'E').is_some());
        assert!(
            !russian(&told(&scene)) && told(&scene).contains('Q') && told(&scene).contains('E'),
            "{code}: {}",
            told(&scene)
        );
        press(&mut scene, "Q");
        assert_eq!(scene.take_key(b'\t'), None);
        assert!(!russian(&told(&scene)), "{code}: {}", told(&scene));
        let left: Vec<_> = drawn(&scene)
            .into_iter()
            .filter(|line| russian(line))
            .collect();
        assert!(left.is_empty(), "{code}: {left:?}");

        // Навык выучен или нет — ответ на языке игрока.
        scene.world.purse.fish = Some(57);
        scene.turn_pause(Page::Skills(0));
        for skill in [Skill::Bag, Skill::Run, Skill::Worms, Skill::Dig] {
            let _ = scene.learn(skill);
            assert!(
                !russian(&told(&scene)),
                "{code} {skill:?}: {}",
                told(&scene)
            );
        }
        // Лента: рыбок хватает, подарок ждёт, кончился и уступил место.
        scene.resume();
        let feed = |scene: &Scene, what: &str| {
            let notes = scene.notes.notes();
            let mut said = notes.iter().map(|note| note.text.as_str());
            let left: Vec<_> = said.clone().filter(|line| russian(line)).collect();
            assert!(
                said.next().is_some() && left.is_empty(),
                "{code} {what}: {left:?}"
            );
        };
        scene.world.purse.fish = Some(999);
        scene.world.clock.day = 5;
        scene.hint_skill();
        feed(&scene, "навык");
        let gifts = [
            GiftNews::Waits,
            GiftNews::Last(Perk::Eyes),
            GiftNews::Gone(Perk::Pads),
        ];
        scene.world.gifts.waits = true;
        scene.world.gift_news.extend(gifts);
        scene.hear_gifts();
        feed(&scene, "подарки");
        scene.tell_gift(Perk::Spring, Some(Perk::Magnet));
        feed(&scene, "подарок взят");
    }
}

/// Кадры паузы на каждом языке для вычитки: `MUR_FRAMES=папка cargo test pause_frames -- --ignored`.
/// В папке появятся `<язык>-<устройство>-<страница>-<ширина>x<высота>.bgra`.
#[test]
#[ignore = "пишет кадры на диск для глаз человека"]
fn pause_frames_for_proofreading() {
    let folder = std::path::PathBuf::from(std::env::var("MUR_FRAMES").expect("MUR_FRAMES"));
    std::fs::create_dir_all(&folder).unwrap();
    for code in ["ru"].into_iter().chain(LANGUAGES) {
        for home in [Device::Keys, Device::Touch] {
            let mut player = Player::start(&format!("frames-{code}-{home:?}"), home);
            player.app.profile.language = code.into();
            let scene = player.scene();
            scene.lang = Lang::from_code(code);
            scene.world.purse.fish = Some(57);
            scene.world.gifts.waits = true;
            scene.open_pause();
            scene.pause.as_mut().unwrap().promise = PROMISE.into();
            let pages = [
                ("menu", Page::Menu),
                ("settings", Page::Settings),
                ("help", Page::Help(0)),
                ("keys", Page::Keys),
                ("skills", Page::Skills(0)),
                ("gift", Page::Gift),
                ("rules", Page::Rules),
                ("exit", Page::Exit),
            ];
            for (name, page) in pages {
                if page == Page::Keys && home != Device::Keys {
                    continue;
                }
                player.scene().turn_pause(page);
                let (wide, tall) = player.app.frame.size;
                let mut pixels = vec![0u32; (wide * tall) as usize];
                player.app.render(&mut pixels);
                let bytes: Vec<u8> = pixels.iter().flat_map(|dot| dot.to_le_bytes()).collect();
                let file = format!("{code}-{home:?}-{name}-{wide}x{tall}.bgra");
                std::fs::write(folder.join(file), bytes).unwrap();
            }
        }
    }
}
