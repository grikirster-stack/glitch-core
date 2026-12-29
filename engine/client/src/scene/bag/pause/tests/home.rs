//! Карточка «С возвращением!» и листок меню паузы: что выросло без котика и что вырастет, если уйти.
use super::*;
use mur_glitch_core::world::{GameWorld, Homecoming};
use std::{
    fs::File,
    time::{Duration, SystemTime},
};

const LONGEST: f64 = 2880.;
/// Всё, что пауза может пообещать и попросить разом.
const PROMISE: &str = "Пока тебя нет, мир не замрёт: котики поработают (рыбок хватит на 12 из 12 смен), \
    подрастут саженцы (24), созреют плоды, наберётся вода в бочках, прибавится рыбы в озёрах, вернётся \
    руда в шахтах, подрастут ростки света, пока в горелке есть топливо. Росток света в темноте: посвети на \
    него горелкой — и он будет расти без тебя.";

fn crowded(world: &mut GameWorld) -> Homecoming {
    let mut home = world.come_back(LONGEST, false).unwrap();
    home.news.truncate(1);
    let rows = [
        (
            Item::LAMP,
            "В сундуках прибавилось: светокристальная лампа × 120, красный светофильтр × 99, медный \
             слиток × 60, и ещё.",
        ),
        (Item::WORK_BASKET, "Котики (12) отработали смен: 131 из 144."),
        (Item::FISH_PAIL, "Копилка: улов рыбаков +112, зарплата −131."),
        (
            Item::FISH_PAIL,
            "В копилке кончились рыбки — положи ещё, и котики продолжат.",
        ),
        (Item::BURNER, "Росток света ждёт луч: в горелке кончилось топливо."),
        (
            Item::APPLE,
            "Созрело: шляпка гриба × 120, светокристалл × 112, семечко сакуры × 104, и ещё.",
        ),
        (Item::ORDER_BOX, "Заказы в ящиках набраны — котики ждут новых."),
        (Item::CLAW_PICK, "Эта строка на карточку уже не попадёт."),
    ];
    let rows = rows.map(|(icon, words)| News {
        words: words.into(),
        icon,
    });
    home.news.extend(rows);
    home
}

#[test]
fn the_card_says_what_grew_and_lets_the_cat_play() {
    let mut player = Player::start("home", Device::Keys);
    let home = player.scene().world.come_back(LONGEST, false).unwrap();
    player.scene().greet(&home, None);
    let before = player.seconds();
    player.live(8);
    assert_eq!(
        (player.page(), player.seconds()),
        (Some(Page::Home), before)
    );
    let sheet = player.scene().pause_sheet();
    assert_eq!(sheet.title, "С возвращением!");
    let lead = "Пока тебя не было, мир отдохнул. Дней прошло: 12.";
    assert_eq!(sheet.lead, lead);
    assert_eq!(sheet.news.len(), home.card().len() - 1);
    player.click("Играть");
    player.live(1);
    assert!(player.page().is_none() && player.seconds() > before);
    // Приветствие ждёт и в ленте. Рамка геймпада сразу стоит на кнопке.
    let hello = format!("С возвращением! {lead}");
    let notes = player.scene().notes.notes();
    assert!(notes.iter().any(|note| note.text == hello));
    player.scene().play_with(Device::Gamepad);
    player.scene().greet(&home, None);
    player.push(PadButton::A);
    assert_eq!(player.page(), None);
}

#[test]
fn a_question_leaves_the_news_about_the_farm_and_takes_an_answer() {
    const QUESTION: &str = "Позвать тебя, когда Бусинка вернётся из рейсов?";
    for device in [Device::Keys, Device::Touch] {
        let mut scene = terrace();
        scene.fit(shape(device), device);
        let home = crowded(&mut scene.world);
        for (answer, on) in [("Звать", true), ("Не звать", false)] {
            scene.greet(&home, Some(QUESTION.into()));
            let sheet = scene.pause_sheet();
            check(&sheet, scene.sizes().big);
            reach(&mut scene, &sheet);
            // Место последним строкам нашлось не всегда, а первые — о хозяйстве, и о нём вопрос.
            assert!((3..=7).contains(&sheet.news.len()), "{}", sheet.news.len());
            assert_eq!(sheet.news[0].1, Item::LAMP);
            assert_eq!(sheet.asks[0].2.join(" "), QUESTION);
            let button = sheet.buttons.iter().find(|(.., words)| words == answer);
            scene.point_to(button.unwrap().1);
            assert_eq!(scene.press_pause(), Some(Wish::Call(on)));
            assert!(!scene.is_paused());
        }
        // Esc и «Назад» — без ответа: игра спросит в следующий раз.
        scene.greet(&home, Some(QUESTION.into()));
        scene.turn_back();
        assert!(!scene.is_paused());
    }
}

#[test]
fn seven_long_rows_and_a_long_promise_fit_both_screens() {
    for device in [Device::Keys, Device::Touch] {
        let mut scene = terrace();
        scene.world.purse.fish = Some(99_999);
        scene.world.gifts.waits = true;
        scene.fit(shape(device), device);
        let home = crowded(&mut scene.world);
        scene.greet(&home, None);
        let sheet = scene.pause_sheet();
        assert_eq!(sheet.news.len(), 7);
        check(&sheet, scene.sizes().big);
        scene.resume();

        scene.open_pause();
        scene.pause.as_mut().unwrap().promise = PROMISE.into();
        for page in [Page::Settings, Page::Menu] {
            scene.turn_pause(page);
            let sheet = scene.pause_sheet();
            check(&sheet, scene.sizes().big);
            reach(&mut scene, &sheet);
            let leaf = sheet.aside.map(|(_, lines)| lines.join(" "));
            let words = PROMISE.split_whitespace().collect::<Vec<_>>().join(" ");
            assert_eq!(leaf, (page == Page::Menu).then_some(words));
        }
    }
}

#[test]
fn a_world_lives_while_its_file_lies() {
    let mut player = Player::start("lies", Device::Keys);
    player.app.scene = None;
    player.press(Action::Atlas);
    player.press(Action::Enter);
    player.scene().touched = true;
    player.press(Action::Atlas);
    let file = player.app.file.clone();
    for (minutes, page) in [(9, None), (60, Some(Page::Home))] {
        let time = SystemTime::now() - Duration::from_secs(60 * minutes);
        let disk = File::options().write(true).open(&file).unwrap();
        disk.set_modified(time).unwrap();
        drop(disk);
        player.press(Action::Enter);
        assert_eq!(player.page(), page, "{minutes} минут");
        assert!(player.scene().world.unix > 1_700_000_000);
        player.press(Action::Atlas);
    }
    // Ушёл — мир записан, и второй раз за тот же час он не растёт.
    player.press(Action::Enter);
    assert_eq!(player.page(), None);
}
