//! Мир сломался у того, кто играет с друзьями: из игры не выходит ни хозяин, ни гость.
use super::*;

/// Столько шагов — и мир снова у всех.
const SOON: u32 = 150;
const STUMBLED: &str = "Игра споткнулась и тут же поднялась";

/// Мура с Пушком играют, и ошибка игру не закрывает.
fn fenced(name: &str) -> Duo {
    let mut duo = Duo::new(name);
    for player in [&mut duo.host, &mut duo.guest] {
        player.app.has_fence = true;
        // Меню читает профиль с диска, а в этой проверке он только в памяти.
        let nick = Variant::String(player.app.profile.nick.clone().unwrap());
        let worlds = &player.app.worlds;
        crate::worlds::set(worlds, "profile", "nick", nick).unwrap();
        crate::worlds::set(worlds, "net", "rules_seen", true.into()).unwrap();
    }
    duo.guest.hold(Action::Right, true);
    duo.live(60);
    duo.guest.hold(Action::Right, false);
    duo.live(60);
    duo
}

/// Оба снова в одном мире, каждый там же, где стоял, и никто за это время не выходил.
fn together(duo: &mut Duo, (host, guest): (f64, f64)) {
    assert!((duo.host.x() - host).abs() < 4. && (duo.guest.x() - guest).abs() < 4.);
    assert_eq!(duo.host.friends(), ["Пушок"]);
    assert_eq!(duo.guest.friends(), ["Мура"]);
    for player in [&mut duo.host, &mut duo.guest] {
        assert!(!said(player, "выходит из игры"));
    }
    // И мир у них один: идёт Пушок — видит это и Мура.
    duo.guest.hold(Action::Left, true);
    duo.live(30);
    duo.guest.hold(Action::Left, false);
    duo.live(60);
    let seen = duo.host.party().friends[0].hero.position.x();
    assert!(seen == duo.guest.x() && seen < guest - 30.);
    duo.live(700);
    assert_eq!(duo.repairs(), 0);
}

fn shown(player: &Player) -> Vec<String> {
    crate::text::shown(|| {
        let (wide, tall) = player.app.canvas();
        player.app.render(&mut vec![0; wide * tall]);
    })
}

/// Мир сломался только у гостя: хозяин присылает свой, и котик играет дальше.
#[test]
fn a_guest_whose_world_breaks_stays_in_the_game() {
    let mut duo = fenced("stumble-guest");
    let (host, guest) = (duo.host.x(), duo.guest.x());
    let bag = duo.guest.scene().world.bag.clone();
    duo.guest.scene().breaks.0 = true;
    duo.live(5);
    assert!(duo.guest.app.scene.is_none() && duo.guest.app.in_menu());
    let page = shown(&duo.guest);
    let words = "Мир споткнулся и поднимается";
    assert!(page.iter().any(|line| line.contains(words)), "{page:?}");
    assert_eq!(duo.host.friends(), ["Пушок"]);
    duo.live(SOON);
    assert!(said(&mut duo.guest, STUMBLED) && !said(&mut duo.host, STUMBLED));
    assert_eq!(duo.guest.scene().world.bag, bag);
    together(&mut duo, (host, guest));

    // Ломается снова и снова — дело не в мире: игра ждёт на странице «Играть вместе».
    for is_waiting in [true, false] {
        duo.guest.scene().breaks.0 = true;
        duo.live(SOON);
        assert_eq!(duo.guest.app.scene.is_some(), is_waiting);
    }
    let page = shown(&duo.guest);
    let words = "Игра споткнулась. Зайди снова";
    assert!(page.iter().any(|line| line.contains(words)), "{page:?}");
    assert!(said(&mut duo.host, "Пушок выходит из игры"));
    duo.guest
        .app
        .knock_over(duo.ether.wire(5), Ether::address(1));
    duo.live(90);
    assert_eq!(duo.host.friends(), ["Пушок"]);
    assert_eq!(duo.guest.scene().world.bag, bag);
}

/// Мир сломался у хозяина. Он поднимает его и раздаёт заново, а друг этого почти не замечает.
#[test]
fn a_host_whose_world_breaks_keeps_his_friends() {
    let mut duo = fenced("stumble-host");
    let (host, guest) = (duo.host.x(), duo.guest.x());
    for _ in 0..2 {
        duo.host.scene().breaks.0 = true;
        duo.live(5);
        assert!(duo.host.scene().is_shared() && duo.guest.app.scene.is_some());
        duo.live(SOON);
        assert!(said(&mut duo.host, STUMBLED) && said(&mut duo.guest, STUMBLED));
    }
    together(&mut duo, (host, guest));

    // Не помогает — мир берут из файла и открывают снова. Прежняя игра кончилась, и друг узнаёт это сразу.
    duo.host.app.save_world();
    duo.host.app.settle();
    duo.host.scene().breaks.0 = true;
    duo.live(5);
    assert!(duo.host.scene().is_shared() && duo.host.friends().is_empty());
    duo.live(5);
    assert!(duo.guest.app.scene.is_none() && duo.guest.app.in_menu());
}

/// Обычно ошибка — в самом ходе, а он у всех один, и мир ломается у всех разом.
#[test]
fn a_world_that_breaks_for_everyone_comes_back_for_everyone() {
    let mut duo = fenced("stumble-both");
    let (host, guest) = (duo.host.x(), duo.guest.x());
    let bags = [&mut duo.host, &mut duo.guest].map(|cat| cat.scene().world.bag.clone());
    // У гостя тот же ход сыгран чуть позже.
    duo.host.scene().breaks.0 = true;
    duo.live(3);
    duo.guest.scene().breaks.0 = true;
    duo.live(SOON);
    let kept = [&mut duo.host, &mut duo.guest].map(|cat| cat.scene().world.bag.clone());
    assert_eq!(kept, bags);
    together(&mut duo, (host, guest));
}

/// В мире на сервере — так же: край он поднимает сам (engine/server/src/hall/fence.rs), а игра ждёт его на месте.
#[test]
fn a_guest_of_a_server_stays_too() {
    let mut served = Served::new("stumble-served");
    for cat in &mut served.cats {
        cat.app.has_fence = true;
    }
    let at = served.cats[1].x();
    served.cats[1].scene().breaks.0 = true;
    served.live(5);
    assert!(served.cats[1].app.scene.is_none());
    served.live(SOON);
    assert!((served.cats[1].x() - at).abs() < 4.);
    assert_eq!(served.cats[0].friends(), ["Пушок"]);
    served.live(700);
    assert_eq!(served.host.repairs(), 0);
}

/// Передумали ждать: хозяин узнаёт об этом сразу, а не через десять секунд тишины.
#[test]
fn a_guest_who_does_not_wait_says_goodbye() {
    let mut duo = fenced("stumble-bye");
    duo.guest.scene().breaks.0 = true;
    duo.live(2);
    assert!(duo.guest.app.scene.is_none());
    assert!(duo.guest.app.back());
    duo.live(10);
    assert!(duo.host.friends().is_empty());
}
