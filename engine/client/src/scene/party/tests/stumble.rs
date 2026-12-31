//! Мир сломался у того, кто играет с друзьями: игра не закрывается ни у хозяина, ни у гостя.
use super::*;

/// Гость попадает на страницу «Играть вместе», а его котик ждёт у хозяина там же, где стоял.
#[test]
fn a_guest_whose_world_breaks_can_come_back() {
    let mut duo = Duo::new("stumble-guest");
    duo.guest.app.has_fence = true;
    duo.guest.hold(Action::Right, true);
    duo.live(60);
    duo.guest.hold(Action::Right, false);
    duo.live(60);
    let (at, bag) = (duo.guest.x(), duo.guest.scene().world.bag.clone());
    duo.guest.scene().breaks.0 = true;
    duo.live(5);
    assert!(duo.guest.app.scene.is_none() && duo.guest.app.in_menu());
    let shown = crate::text::shown(|| {
        let (wide, tall) = duo.guest.app.canvas();
        duo.guest.app.render(&mut vec![0; wide * tall]);
    });
    let words = "Игра споткнулась. Зайди снова";
    assert!(shown.iter().any(|line| line.contains(words)), "{shown:?}");
    duo.live(5);
    assert!(said(&mut duo.host, "Пушок выходит из игры"));

    // Ник в этой проверке только в памяти, а меню читает профиль с диска.
    duo.guest.app.profile.nick = Some("Пушок".into());
    duo.guest
        .app
        .knock_over(duo.ether.wire(5), Ether::address(1));
    duo.live(90);
    assert!((duo.guest.x() - at).abs() < 4.);
    assert_eq!(duo.guest.scene().world.bag, bag);
    assert_eq!(duo.host.friends(), ["Пушок"]);
    assert_eq!(duo.repairs(), 0);
}

/// Хозяин играет дальше, и мир его снова открыт. Гость узнаёт сразу, что прежняя игра кончилась.
#[test]
fn a_host_whose_world_breaks_opens_it_again() {
    let mut duo = Duo::new("stumble-host");
    duo.host.app.has_fence = true;
    let at = duo.host.x();
    duo.host.scene().breaks.0 = true;
    duo.live(5);
    assert!(said(&mut duo.host, "Игра споткнулась и тут же поднялась"));
    assert!((duo.host.x() - at).abs() < 4. && duo.host.scene().is_shared());
    assert!(duo.host.friends().is_empty());
    duo.live(5);
    assert!(duo.guest.app.scene.is_none() && duo.guest.app.in_menu());
}
