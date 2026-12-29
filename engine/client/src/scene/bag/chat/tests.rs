//! Друзья разговаривают: с клавиатуры, пальцем и геймпадом.
use super::*;
use crate::{
    pad::Key,
    scene::party::tests::{said, Duo, Player, Served},
    Action, Button, Screen,
};
use mur_glitch_core::{chat::Line, world::Crossing};

fn type_line(player: &mut Player, line: &str) {
    line.chars().for_each(|letter| player.app.type_sign(letter));
}

/// Нажать кнопку окна пальцем или мышью.
fn tap(player: &mut Player, spot: Spot) {
    let scene = player.scene();
    let mut spots = scene.chat_spots().into_iter();
    let area = spots.find(|(known, _)| *known == spot).unwrap().1;
    let ((left, top), (x, y)) = (scene.shape.stage(), area.middle());
    player.app.pointer(0, left + x, top + y, true);
    player.app.pointer(0, left + x, top + y, false);
}

/// Необязательный кадр для документации — из штатного рендера. Без явного каталога тест не пишет файлы.
fn frame(player: &mut Player, label: &str) {
    let Some(folder) = std::env::var_os("MUR_CHAT_SHOTS") else {
        return;
    };
    player.scene().settle();
    let (w, h) = player.app.frame.size;
    let mut dots = vec![0; (w * h) as usize];
    player.app.render(&mut dots);
    let mut data = Vec::with_capacity(dots.len() * 3 + 8);
    data.extend((w as u32).to_le_bytes());
    data.extend((h as u32).to_le_bytes());
    for dot in dots {
        data.extend_from_slice(&dot.to_be_bytes()[1..]);
    }
    let path = std::path::Path::new(&folder).join(format!("{label}.rgb"));
    std::fs::write(path, data).unwrap();
}

fn history(player: &mut Player) -> Vec<String> {
    let party = player.scene().party.as_ref().unwrap();
    let history = party.talks.history.iter();
    history
        .map(|message| format!("{}: {}", message.nick, message.text))
        .collect()
}

#[test]
fn a_typed_line_reaches_the_friend_without_bad_words() {
    let mut duo = Duo::new("type");
    assert!(said(&mut duo.host, "T - сказать друзьям"));
    duo.host.press(Action::Chat);
    assert!(duo.host.app.writing_sign());
    type_line(&mut duo.host, "Ну ты и дебилл\u{8}!");
    duo.host.app.type_sign('\r');
    assert!(!duo.host.app.writing_sign());
    duo.live(24);
    let heard = "Мура: Ну ты и мяф!";
    assert_eq!(history(&mut duo.guest), [heard]);
    assert_eq!(history(&mut duo.host), [heard]);
    assert!(said(&mut duo.guest, heard) && !said(&mut duo.host, heard));
    assert!(said(&mut duo.host, "Грубые слова в чате"));

    // Облачко висит над Мурой у обоих, а потом гаснет.
    let bubbles = |player: &mut Player| player.scene().party.as_ref().unwrap().talks.count();
    assert_eq!([bubbles(&mut duo.host), bubbles(&mut duo.guest)], [1, 1]);
    duo.live(5 * 60);
    assert_eq!([bubbles(&mut duo.host), bubbles(&mut duo.guest)], [0, 0]);
    // Пустую строку не отправляем, а Esc закрывает окно.
    duo.host.press(Action::Enter);
    duo.host.app.type_sign('\r');
    duo.host.press(Action::Enter);
    duo.host.press(Action::Close);
    duo.live(24);
    assert!(!duo.host.app.writing_sign() && !duo.host.scene().has_window());
    assert_eq!(history(&mut duo.guest).len(), 1);
}

#[test]
fn fingers_and_a_gamepad_talk_too() {
    let mut duo = Duo::new("finger");
    (duo.guest.app.home, duo.guest.app.device) = (Device::Touch, Device::Touch);
    duo.guest.app.fit(Screen {
        size: (2400, 1080),
        dpi: 420,
        insets: [96, 0, 0, 0],
    });
    duo.guest.scene().play_with(Device::Touch);
    let key = duo.guest.scene().pad.key(Key::Chat);
    duo.guest.app.pointer(0, key.x, key.y, true);
    duo.guest.app.pointer(0, key.x, key.y, false);
    tap(&mut duo.guest, Spot::Field);
    for letter in "МУР. МЯУ".chars() {
        tap(&mut duo.guest, Spot::Key(letter));
    }
    tap(&mut duo.guest, Spot::Alphabet);
    tap(&mut duo.guest, Spot::Key('Q'));
    tap(&mut duo.guest, Spot::Erase);
    tap(&mut duo.guest, Spot::Send);
    duo.live(24);
    assert_eq!(history(&mut duo.host), ["Пушок: Мур. Мяу"]);

    // Геймпадом: пауза, «Друзья», и рамка сразу на фразах.
    duo.host.scene().open_chat();
    duo.host.app.push(Button::Down);
    duo.host.app.push(Button::Right);
    duo.host.app.push(Button::A);
    duo.live(24);
    assert_eq!(history(&mut duo.guest)[1], format!("Мура: {}", PHRASES[1]));
}

/// Русские буквы на клавишах — русскому игроку, латинские — всем остальным.
#[test]
fn the_keys_start_with_the_letters_of_the_player() {
    let mut duo = Duo::new("letters");
    (duo.guest.app.home, duo.guest.app.device) = (Device::Touch, Device::Touch);
    duo.guest.scene().play_with(Device::Touch);
    for (code, letter) in [("ru", 'А'), ("en", 'A'), ("tr", 'A')] {
        duo.guest.scene().lang = crate::tr::Lang::from_code(code);
        duo.guest.scene().open_chat();
        tap(&mut duo.guest, Spot::Field);
        let mut spots = duo.guest.scene().chat_spots().into_iter();
        assert!(spots.any(|(spot, _)| spot == Spot::Key(letter)), "{code}");
        duo.guest.scene().close_window();
    }
}

#[test]
fn a_muted_friend_is_silent_until_he_is_heard_again() {
    let mut duo = Duo::new("mute");
    let shout = |duo: &mut Duo| {
        duo.guest.press(Action::Chat);
        type_line(&mut duo.guest, "ау\r");
        duo.live(7 * 60);
        history(&mut duo.host).len()
    };
    assert_eq!(shout(&mut duo), 1);
    duo.host.press(Action::Chat);
    tap(&mut duo.host, Spot::Mute(0));
    let muted = duo.host.app.profile.muted.clone();
    assert_eq!(muted.values().collect::<Vec<_>>(), ["Пушок"]);
    assert_eq!(shout(&mut duo), 1);
    let (&uid, _) = muted.first_key_value().unwrap();
    // Прежнее его сообщение на месте, а «не слушать» рядом с ним уже ни к чему.
    let spots = duo.host.scene().chat_spots();
    assert!(!spots.iter().any(|(spot, _)| matches!(spot, Spot::Mute(_))));
    tap(&mut duo.host, Spot::Listen(uid));
    assert!(duo.host.app.profile.muted.is_empty());
    assert_eq!(shout(&mut duo), 2);
}

#[test]
fn a_report_goes_only_to_the_server_and_the_author_is_no_longer_heard() {
    let mut served = Served::new("report");
    let pushok = served.cats[1].scene().world.uid;
    let mura = served.cats[0].scene().world.uid;
    served.cats[1].press(Action::Chat);
    type_line(&mut served.cats[1], "скажи, где ты живёшь\r");
    served.live(24);
    let heard = history(&mut served.cats[0]);
    assert_eq!(heard.len(), 1);
    let words = heard[0].trim_start_matches("Пушок: ").to_owned();

    // Рядом с его сообщением — «не слушать» и «жалоба». Причины встают на место фраз.
    let cat = &mut served.cats[0];
    cat.press(Action::Chat);
    let spots = cat.scene().chat_spots();
    assert!(spots.iter().any(|(spot, _)| *spot == Spot::Mute(0)));
    tap(cat, Spot::Report(0));
    let spots = cat.scene().chat_spots();
    assert!(!spots
        .iter()
        .any(|(spot, _)| matches!(spot, Spot::Phrase(_))));
    assert!(spots.iter().any(|(spot, _)| *spot == Spot::Spare));
    tap(cat, Spot::Spare);
    assert!(cat
        .scene()
        .chat_spots()
        .iter()
        .any(|(spot, _)| *spot == Spot::Phrase(0)));
    tap(cat, Spot::Report(0));
    frame(cat, "chat-report");
    tap(cat, Spot::Reason(Reason::Personal));
    assert!(!cat.scene().has_window());
    assert!(said(cat, "Спасибо за помощь. Мы посмотрим"));
    let muted = cat.app.profile.muted.clone();
    assert_eq!(muted.values().collect::<Vec<_>>(), ["Пушок"]);
    served.live(24);
    let report = Report {
        on: pushok,
        reason: Reason::Personal,
        words,
    };
    assert_eq!(served.host.take_reports(), [(mura, report)]);
    // Пушок о жалобе ничего не узнал.
    assert!(!said(&mut served.cats[1], "Спасибо"));

    // На того же второй раз — спасибо, но первая жалоба уже записана.
    let cat = &mut served.cats[0];
    cat.press(Action::Chat);
    tap(cat, Spot::Report(0));
    tap(cat, Spot::Reason(Reason::Rude));
    served.live(24);
    assert!(served.host.take_reports().is_empty());

    // Дома жалобу некому передать: рядом взрослый, и кнопки нет.
    let mut duo = Duo::new("home-report");
    duo.guest.press(Action::Chat);
    type_line(&mut duo.guest, "ау\r");
    duo.live(24);
    duo.host.press(Action::Chat);
    let spots = duo.host.scene().chat_spots();
    assert!(spots.iter().any(|(spot, _)| *spot == Spot::Mute(0)));
    assert!(!spots
        .iter()
        .any(|(spot, _)| matches!(spot, Spot::Report(_))));
}

#[test]
fn the_neighbour_of_the_world_may_be_unheard_but_not_reported() {
    let mut served = Served::new("resident");
    let cat = &mut served.cats[0];
    let talks = &mut cat.scene().party.as_mut().unwrap().talks;
    talks.keep(Message::of_resident(-5, "Пончик".into(), "Мяу!".into()));
    cat.press(Action::Chat);
    let spots = cat.scene().chat_spots();
    assert!(!spots
        .iter()
        .any(|(spot, _)| matches!(spot, Spot::Report(_))));
    tap(cat, Spot::Mute(0));
    let muted = cat.app.profile.muted.clone();
    assert_eq!(
        muted.into_iter().collect::<Vec<_>>(),
        [(-5, "Пончик".into())]
    );
}

#[test]
fn what_the_server_let_through_is_heard_and_mended_wherever_it_is_still_seen() {
    let mut served = Served::new("censor");
    served.host.keep_text();
    let pushok = served.cats[1].scene().world.uid;
    served.cats[1].press(Action::Chat);
    type_line(&mut served.cats[1], "фу, отойди от нас\r");
    served.live(60);
    // Слова ушли серверу. Пока он не решил, их не видит никто.
    assert!(served.cats.iter_mut().all(|cat| history(cat).is_empty()));
    let lines = served.host.take_lines();
    assert_eq!(lines, [(pushok, Line::new("фу, отойди от нас"))]);

    let heard = Crossing::Say(pushok, 7, "фу, отойди от нас".into());
    served.host.cross(heard);
    served.live(24);
    let old = "Пушок: фу, отойди от нас";
    assert!(served.cats.iter_mut().all(|cat| history(cat) == [old]));
    assert!(said(&mut served.cats[0], old) && !said(&mut served.cats[1], old));

    // Цензор ответил позже: в окне, в облачке и в ленте на том же месте другие слова.
    served.host.cross(Crossing::Mend(7, "мур мрр фыр".into()));
    // Поправка к реплике, которой тут не слышали, ничего не меняет.
    served.host.cross(Crossing::Mend(9, "мяу".into()));
    served.host.cross(Crossing::Mend(0, "мяу".into()));
    served.live(24);
    let new = "Пушок: мур мрр фыр";
    for cat in &mut served.cats {
        assert_eq!(history(cat), [new]);
        let talks = &cat.scene().party.as_ref().unwrap().talks;
        assert_eq!(talks.over(pushok), Some("мур мрр фыр"));
    }
    assert!(said(&mut served.cats[0], new) && !said(&mut served.cats[0], old));

    // Сервер мог быть и чужим: грубое своя игра уберёт ещё раз.
    let rude = Crossing::Say(pushok, 8, "ну ты и дебил".into());
    served.host.cross(rude);
    served.live(24);
    let last = history(&mut served.cats[0]).pop().unwrap();
    assert!(
        last.starts_with("Пушок: ну ты и ") && !last.contains("дебил"),
        "{last}"
    );
}

#[test]
fn own_words_hang_over_the_cat_while_the_server_reads_them() {
    let mut served = Served::new("draft");
    served.host.keep_text();
    let mura = served.cats[0].scene().world.uid;
    let say = |served: &mut Served, words: &str| {
        served.cats[0].press(Action::Chat);
        type_line(&mut served.cats[0], words);
        served.cats[0].app.type_sign('\r');
    };
    let talks = |served: &mut Served, who: usize| {
        let talks = &served.cats[who].scene().party.as_ref().unwrap().talks;
        let drafts = talks.drafts().into_iter().map(String::from);
        (
            drafts.collect::<Vec<_>>(),
            talks.over(mura).map(String::from),
        )
    };
    // Сказал — и облачко уже над котиком, хотя сервер ещё думает. Друг пока ничего не видит.
    say(&mut served, "пойдём копать, дебил");
    let (drafts, _) = talks(&mut served, 0);
    assert!(drafts.len() == 1 && drafts[0].starts_with("пойдём копать, "));
    assert!(
        !drafts[0].contains("дебил"),
        "каким его услышат, таким и видно"
    );
    served.live(60);
    frame(&mut served.cats[0], "chat-draft");
    assert_eq!(talks(&mut served, 0), (drafts.clone(), None));
    assert_eq!(talks(&mut served, 1), (vec![], None));

    // Сервер пропустил: то же облачко, только уже для всех.
    served.host.cross(Crossing::Say(mura, 1, drafts[0].clone()));
    served.live(24);
    for who in 0..2 {
        assert_eq!(talks(&mut served, who), (vec![], Some(drafts[0].clone())));
    }

    // Две реплики подряд, и вторую сервер не принял: о ней сказано, и ждать нечего. Первая замурчала.
    say(&mut served, "раз");
    say(&mut served, "два");
    assert_eq!(talks(&mut served, 0).0, ["раз", "два"]);
    served
        .host
        .cross(Crossing::Tell(mura, Note::Fast.words().into()));
    served.live(24);
    assert_eq!(talks(&mut served, 0).0, ["раз"]);
    served.host.cross(Crossing::Say(mura, 2, "мур".into()));
    served.live(24);
    assert_eq!(talks(&mut served, 0), (vec![], Some("мур".into())));

    // Третью услышали, а вторую нет: до неё очередь уже не дойдёт.
    say(&mut served, "четыре");
    say(&mut served, "пять");
    served.host.cross(Crossing::Say(mura, 3, "пять".into()));
    served.live(24);
    assert_eq!(talks(&mut served, 0), (vec![], Some("пять".into())));

    // Ответа нет совсем — облачко не висит вечно.
    say(&mut served, "ау");
    served.live(13 * 60);
    assert_eq!(talks(&mut served, 0), (vec![], None));

    // Дома ответ приходит сразу, и черновика нет.
    let mut duo = Duo::new("home-draft");
    duo.guest.press(Action::Chat);
    type_line(&mut duo.guest, "ау\r");
    let talks = &duo.guest.scene().party.as_ref().unwrap().talks;
    assert!(talks.drafts().is_empty());
}

#[test]
fn a_resting_censor_puts_phrases_in_place_of_the_field() {
    let mut served = Served::new("rest");
    let cat = &mut served.cats[0];
    cat.press(Action::Chat);
    type_line(cat, "пойдём к");
    cat.scene().chat_panel.as_mut().unwrap().keys = Some(false);
    served.host.cross(Crossing::Rest(true));
    served.live(24);

    // Окно открыто, а строки и клавиш больше нет: на их месте — почему, и фразы.
    let cat = &mut served.cats[0];
    let has = |cat: &mut Player, spot: Spot| {
        let spots = cat.scene().chat_spots();
        spots.iter().any(|(known, _)| *known == spot)
    };
    assert!(!has(cat, Spot::Field) && !has(cat, Spot::Send) && !has(cat, Spot::Key('А')));
    assert!(has(cat, Spot::Phrase(0)));
    type_line(cat, "опать\r");
    assert!(cat.scene().is_chatting());
    let scene = cat.scene();
    let mut pixels = vec![0; 640 * 360];
    let words = text::shown(|| {
        let mut canvas = Canvas::new(&mut pixels, (640, 360));
        scene.draw_chat(&mut canvas, scene.chat_panel.as_ref().unwrap());
    });
    let rest = Note::Rest.words();
    assert!(words.iter().any(|shown| shown == rest));
    for plan in [&DESK, &THUMBS] {
        let wide = plan.send.0 + plan.send.2 - plan.field.0;
        assert!(text::width(rest, plan.big) <= wide);
    }
    frame(cat, "chat-rest");
    // Фразой сказать можно и сейчас.
    tap(cat, Spot::Phrase(0));
    served.live(24);
    assert_eq!(history(&mut served.cats[1]), ["Мура: Привет!"]);

    // Цензор вернулся: строка снова на месте.
    served.cats[0].press(Action::Chat);
    served.host.cross(Crossing::Rest(false));
    served.live(24);
    let cat = &mut served.cats[0];
    assert!(has(cat, Spot::Field) && has(cat, Spot::Send));
    type_line(cat, "ура\r");
    served.live(24);
    assert_eq!(history(&mut served.cats[1])[1], "Мура: ура");
}

#[test]
fn the_settings_only_cut_the_chat_down() {
    let mut duo = Duo::new("mode");
    duo.host.scene().chat = Mode::Phrases;
    duo.guest.press(Action::Chat);
    type_line(&mut duo.guest, "привет\r");
    duo.live(24);
    assert!(
        history(&mut duo.host).is_empty(),
        "свой текст Мура не видит"
    );
    duo.guest.scene().say_phrase(0);
    duo.live(24);
    assert_eq!(history(&mut duo.host), ["Пушок: Привет!"]);
    duo.host.press(Action::Chat);
    let spots = duo.host.scene().chat_spots();
    assert!(!spots.iter().any(|(spot, _)| *spot == Spot::Field));
    duo.host.press(Action::Close);

    duo.host.scene().chat = Mode::Off;
    duo.host.press(Action::Chat);
    assert!(!duo.host.scene().has_window());
    assert!(said(&mut duo.host, "Чат выключен в настройках игры"));
}

#[test]
fn every_button_has_room() {
    let mut duo = Duo::new("room");
    for line in [
        "очень длинное сообщение про то, как мы вчера копали уголь",
        "мур",
    ] {
        duo.guest.press(Action::Chat);
        type_line(&mut duo.guest, line);
        duo.guest.app.type_sign('\r');
        duo.live(3 * 60);
    }
    duo.host.press(Action::Chat);
    let scene = duo.host.scene();
    let mut pixels = vec![0; 640 * 360];
    let accused = Accused {
        uid: 100,
        nick: "Котик-Великолепн".into(),
        text: "мур".into(),
    };
    // Сначала дома, потом в мире сервера: там рядом с «не слушать» ещё и «жалоба».
    for served in [false, true] {
        if served {
            scene.world.open_to_guests(Mode::Text);
        }
        assert_eq!(scene.world.is_served(), served);
        for phone in [false, true] {
            scene.phone = phone;
            for unheard in [0, 1, 5] {
                scene.unheard = (0..unheard)
                    .map(|i| (100 + i, "Котик-Великолепн".into()))
                    .collect();
                let panels = [
                    (None, None),
                    (Some(false), None),
                    (Some(true), None),
                    (None, Some(accused.clone())),
                ];
                for (keys, accused) in panels {
                    let panel = scene.chat_panel.as_mut().unwrap();
                    (panel.keys, panel.accused) = (keys, accused);
                    let (plan, spots) = (scene.chat_plan(), scene.chat_spots());
                    let Area(x, y, wide, tall) = plan.frame;
                    for (i, &(spot, Area(u, v, w, h))) in spots.iter().enumerate() {
                        assert!(
                            u >= x && v >= y && u + w <= x + wide && v + h <= y + tall,
                            "{spot:?}"
                        );
                        for (other, area) in &spots[..i] {
                            let apart = area.0 + area.2 <= u
                                || u + w <= area.0
                                || area.1 + area.3 <= v
                                || v + h <= area.1;
                            assert!(apart, "{spot:?} на {other:?}");
                        }
                    }
                    let reports = spots
                        .iter()
                        .filter(|(spot, _)| matches!(spot, Spot::Report(_)));
                    assert_eq!(reports.count() > 0, served && keys.is_none());
                    let size = (640, 360);
                    let mut canvas = Canvas::new(&mut pixels, size);
                    scene.draw_chat(&mut canvas, scene.chat_panel.as_ref().unwrap());
                }
            }
        }
    }
    let labels = PHRASES
        .iter()
        .copied()
        .chain(Reason::ALL.map(Reason::label))
        .chain(["Не жаловаться"]);
    for (plan, label) in labels.flat_map(|label| [(&DESK, label), (&THUMBS, label)]) {
        let Area(.., wide, tall) = plan.phrase;
        let rows = wrap(label, text::fit((wide - 6) / plan.big));
        let fits = rows
            .iter()
            .all(|row| text::width(row, plan.big) <= wide - 6);
        assert!(
            fits && rows.len() as i32 * (7 * plan.big + 2) <= tall,
            "{label}"
        );
    }
    for plan in [&DESK, &THUMBS] {
        for (words, wide) in [("не слушать", plan.mute), ("жалоба", plan.report)] {
            assert!(text::width(words, plan.big) <= wide - 6, "{words}");
        }
    }
}

/// Окно чата — на языке игрока: готовые фразы, жалоба, набор пальцем и отдых цензора. Имена и сказанное остаются как
/// есть.
#[test]
fn the_window_speaks_every_language() {
    use crate::{
        scene::tests::{
            language::LANGUAGES,
            proof::{hush, seats, Proof},
        },
        tr::Lang,
    };
    let mut served = Served::new("tongues");
    served.cats[1].press(Action::Chat);
    type_line(&mut served.cats[1], "мур\r");
    served.live(24);
    let cat = &mut served.cats[0];
    cat.press(Action::Chat);
    let scene = cat.scene();
    let mut proof = Proof::typed("chat", &["Мура", "Пушок", "Мурград", "мур"]);
    let accused = Accused {
        uid: 100,
        nick: "Пушок".into(),
        text: "мур".into(),
    };
    for code in ["ru"].into_iter().chain(LANGUAGES) {
        for (screen, home, device) in seats() {
            scene.fit(screen.frame(), home);
            scene.play_with(device);
            scene.lang = Lang::from_code(code);
            hush(scene);
            for (keys, accused, muted, step) in [
                (None, None, 0, "open"),
                (Some(false), None, 0, "keys"),
                (Some(true), None, 1, "latin"),
                (None, Some(accused.clone()), 5, "report"),
            ] {
                let names = (0..muted).map(|i| (200 + i, "Splendid-Kitty-1".into()));
                scene.unheard = names.collect();
                let panel = scene.chat_panel.as_mut().unwrap();
                (panel.keys, panel.accused) = (keys, accused);
                proof.read(scene, step);
            }
            let panel = scene.chat_panel.as_mut().unwrap();
            (panel.keys, panel.accused) = (None, None);
        }
    }
    proof.done();
}
