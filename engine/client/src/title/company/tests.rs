use super::*;
use crate::{scene::Trip, text, title::languages::LANGUAGES, worlds, Device};
use mur_glitch_core::{
    chat::Mode,
    terrain::Biome,
    world::{GameWorld, Input},
};
use mur_glitch_net::{
    ether::{Air, Ether},
    Host, Next,
};

fn company(seen: &[(&str, u8)]) -> Company {
    Company {
        seen: seen
            .iter()
            .map(|&(title, count)| (title.into(), count))
            .collect(),
        wait: ASK,
        ..Company::default()
    }
}

/// Пушок играет в Мурграде, а Мура только открыла игру: меню говорит ей об этом само. Он вышел — и оно замолкает.
#[test]
fn the_menu_tells_that_a_friend_plays_in_our_world() {
    let ether = Ether::new(Air::default());
    let at = Ether::address(1);
    let mut host = Host::serve(ether.wire(1), "Мурград", 8);
    let mut friend = Trip::new("company-friend", Device::Keys);
    let warden = worlds::player(&friend.app.profile, Device::Keys);
    let mut world = GameWorld::new(31337, Biome::Meadow, warden);
    world.open_to_guests(Mode::Text);
    friend.app.knock_over(ether.wire(2), at);
    let mut live = |friend: &mut Trip, steps: u32, company: &mut Company| {
        for _ in 0..steps {
            host.step(Input::default(), Vec::new(), 0);
            while let Some(Next::Turn(turn)) = host.due() {
                world.take_turn(&turn);
                world.share_turn();
                host.played(&mut world);
            }
            friend.app.advance(17);
            company.advance(17, Path::new("нет такой папки"));
            ether.tick();
        }
    };
    let ask = |number| Company {
        asking: Some(Worlds::over(ether.wire(number), at)),
        ..company(&[])
    };
    live(&mut friend, 90, &mut company(&[]));
    assert!(friend.app.scene.is_some(), "Пушок в Мурграде");
    let mut menu = ask(3);
    assert_eq!(menu.words(Lang::default()), None);
    live(&mut friend, 10, &mut menu);
    let words = menu.words(Lang::default()).unwrap();
    assert_eq!(words, "Сейчас играют: Мурград — 1. Заходи и ты!");
    assert!(menu.asking.is_none() && menu.players() == 1);

    friend.app.leave();
    let mut menu = ask(4);
    live(&mut friend, 30, &mut menu);
    assert_eq!(menu.words(Lang::default()), None);
}

/// Кто правил игры по сети не читал, у того меню никуда не ходит. Прочитал — спрашивает раз в полминуты.
#[test]
fn only_those_who_read_the_rules_ask() {
    let mut trip = Trip::new("company-rules", Device::Keys);
    let waits = |trip: &Trip| trip.app.menu.as_ref().unwrap().company.wait;
    trip.app.advance(17);
    assert_eq!(waits(&trip), 0);
    trip.app.learn_rules();
    trip.app.advance(17);
    assert_eq!(waits(&trip), ASK);
    trip.app.advance(200);
    assert_eq!(waits(&trip), ASK - 200);
    // Ушёл в мир — вернётся и спросит снова.
    trip.app.menu.as_mut().unwrap().rest();
    assert_eq!(waits(&trip), 0);
}

/// Строка влезает под название на любом языке, а число — в угол кнопки.
#[test]
fn many_friends_still_fit_on_the_screen() {
    let all = ["Мурград", "Космосклон", "Резиновый лес", "Заводной двор"];
    let crowd = company(&all.map(|title| (title, 40)));
    for code in ["ru"].into_iter().chain(LANGUAGES) {
        let lang = Lang::from_code(code);
        let words = crowd.words(lang).unwrap();
        assert!(text::width(&words, 1) <= ROOM, "{words}");
        assert_eq!(code == "ru", words.contains("Заходи"), "{words}");
        let one = company(&[("Мурград", 2)]).words(lang).unwrap();
        assert!(one.contains(" — 2"), "{one}");
    }
    for (players, is_drawn) in [(0, false), (160, true)] {
        let mut dots = vec![0; 640 * 360];
        badge(
            &mut Canvas::new(&mut dots, (640, 360)),
            (325, 318, 94, 28),
            players,
        );
        assert_eq!(dots.iter().any(|dot| dot & 0xff_ffff == GOLD), is_drawn);
    }
    // Внутри то же число стоит на «Наших мирах».
    let mut trip = Trip::new("company-badge", Device::Keys);
    trip.app.learn_rules();
    trip.app.menu.as_mut().unwrap().company = crowd;
    trip.app.open_lobby(None);
    let lobby = trip.app.menu.as_ref().unwrap().lobby.as_ref();
    assert_eq!(lobby.unwrap().crowd, 160);
}
