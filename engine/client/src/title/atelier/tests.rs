use super::*;
use mur_glitch_core::atelier::gifts;
use std::{
    fs,
    hash::{BuildHasher, RandomState},
    path::PathBuf,
};

struct Run(PathBuf);
impl Run {
    fn new() -> Self {
        let id = RandomState::new().hash_one(std::process::id());
        let root = std::env::temp_dir().join(format!("mur-stitch-{id:016x}"));
        fs::create_dir(&root).unwrap();
        Self(root)
    }
    fn enter(&self) -> App {
        let mut app = App::game(&self.0).unwrap().at_menu();
        for down in [true, false] {
            app.pointer(0, 142, 125, down);
        }
        assert!(app.menu.as_ref().unwrap().atelier.is_some());
        app
    }
}
impl Drop for Run {
    fn drop(&mut self) {
        fs::remove_dir_all(&self.0).unwrap();
    }
}

fn ed(app: &App) -> &Editor {
    app.menu.as_ref().unwrap().atelier.as_ref().unwrap()
}

fn point(app: &mut App, id: i32, spot: Spot, down: bool) {
    let (x, y, w, h) = ed(app).rect(spot);
    app.pointer(id, x + w / 2, y + h / 2, down);
}

fn tap(app: &mut App, spot: Spot) {
    for down in [true, false] {
        point(app, 0, spot, down);
    }
}

fn key(app: &mut App, action: Action) {
    for down in [true, false] {
        app.key(action, down);
    }
}

/// Взять с листа узор с этим номером. Нулевой — «без точек».
fn choose(app: &mut App, tile: usize) {
    tap(app, Patterns);
    tap(app, Tile(tile));
    assert!(!ed(app).sheet);
}

#[test]
fn the_stroke_follows_only_its_finger_and_stops_at_the_edge() {
    let run = Run::new();
    let mut app = run.enter();
    point(&mut app, 3, Cell(0), true);
    point(&mut app, 3, Cell(4), true);
    tap(&mut app, Tab(Hat));
    tap(&mut app, Cell(5));
    assert_eq!(ed(&app).canvas, Chest);
    assert_eq!(&ed(&app).state.chest()[..6], &[4, 4, 4, 4, 4, 0]);
    assert!(!app.worlds.join("atelier.cfg").exists());
    app.pointer(3, -1, -1, true);
    point(&mut app, 3, Cell(55), true);
    point(&mut app, 3, Cell(55), false);
    assert_eq!(ed(&app).state.free(), 2);
    assert_eq!(run.enter().profile.chest.unwrap()[55], 4);
    for down in [true, false] {
        point(&mut app, crate::SECOND, Cell(4), down);
    }
    assert_eq!(ed(&app).state.free(), 3);
    tap(&mut app, Tab(Hat));
    tap(&mut app, Swatch(12));
    point(&mut app, 1, Cell(30), true);
    point(&mut app, 1, Cell(31), true);
    app.lost_focus().unwrap();
    let saved = run.enter();
    assert_eq!(&saved.profile.hat.unwrap()[30..], &[12, 12]);
    assert_eq!(saved.profile.chest.unwrap()[4], 0);
    assert_eq!(ed(&saved).state.free(), 1);
}

#[test]
fn a_double_press_clears_only_the_visible_canvas() {
    let run = Run::new();
    let mut app = run.enter();
    key(&mut app, Action::Right);
    key(&mut app, Action::Enter);
    assert_eq!(app.profile.chest.unwrap()[1], 4);
    tap(&mut app, Tab(Hat));
    tap(&mut app, Cell(9));
    tap(&mut app, Clear);
    assert!(ed(&app).confirm);
    tap(&mut app, Swatch(0));
    assert!(!ed(&app).confirm);
    tap(&mut app, Clear);
    assert!(app.profile.hat.is_some());
    tap(&mut app, Clear);
    assert!(app.profile.hat.is_none());
    assert!(app.back());
    assert!(app.in_menu() && app.menu.as_ref().unwrap().atelier.is_none());
    assert_eq!(run.enter().profile.chest.unwrap()[1], 4);
}

#[test]
fn failed_save_keeps_the_stroke_and_never_replaces_another_windows_work() {
    let run = Run::new();
    let mut app = run.enter();
    let file = app.worlds.join("atelier.cfg");
    fs::create_dir_all(&file).unwrap();
    tap(&mut app, Cell(25));
    assert!(ed(&app).failed);
    assert_eq!(ed(&app).state.chest()[25], 4);
    assert!(app.profile.chest.is_none());
    tap(&mut app, Clear);
    assert!(ed(&app).confirm);
    let mut pixels = vec![0; 640 * 360];
    for x in [60, 300] {
        app.hover(x, 320);
        app.render(&mut pixels);
        assert_eq!(pixels[308 * 640 + 28], 0xff000000 | crate::title::CONFIRM);
    }
    assert!(app.back());
    assert!(!ed(&app).confirm);
    assert_eq!(ed(&app).state.chest()[25], 4);
    tap(&mut app, Clear);
    fs::remove_dir(file).unwrap();
    tap(&mut app, Back);
    assert_eq!(app.profile.chest.unwrap()[25], 4);
    let mut a = run.enter();
    let mut b = run.enter();
    tap(&mut a, Cell(17));
    tap(&mut b, Cell(16));
    assert!(ed(&b).failed);
    tap(&mut b, Clear);
    tap(&mut b, Clear);
    assert_eq!(b.profile.chest.unwrap()[17], 4);
    assert_eq!(run.enter().profile.chest.unwrap()[16], 0);
}

#[test]
fn closing_the_window_or_receiving_a_file_preserves_a_failed_stitch() {
    let run = Run::new();
    let mut app = run.enter();
    let path = app.worlds.join("atelier.cfg");
    fs::create_dir_all(&path).unwrap();
    point(&mut app, 0, Cell(9), true);
    app.lost_focus().unwrap();
    assert!(app.stitch_failed());
    assert!(!app.close_requested().unwrap());
    app.receive(b"???", "Мир.mgw");
    assert!(app.stitch_failed());
    assert_eq!(ed(&app).state.chest()[9], 4);
    assert!(!app.asks_quit());
    fs::remove_dir(path).unwrap();
    assert!(app.close_requested().unwrap());
    assert_eq!(run.enter().profile.chest.unwrap()[9], 4);
}

#[test]
fn every_spot_is_reachable_with_the_d_pad() {
    let profile = Profile::read(&Default::default());
    let mut ed = Editor::new(
        Atelier::read(&Default::default()),
        &profile,
        WorldGuides::default(),
        0,
    );
    // Сам холст, потом лист: девять плиток, пятнадцать и полный.
    for (canvas, gifts) in [
        (Chest, None),
        (Hat, None),
        (Hat, Some(0)),
        (Chest, Some(0)),
        (Chest, Some(5)),
        (Chest, Some(gifts::MOST)),
    ] {
        ed.canvas = canvas;
        ed.sheet = gifts.is_some();
        ed.gifts = (1..=gifts.unwrap_or(0)).map(gift).collect();
        ed.focus = if ed.sheet { Tile(0) } else { Cell(0) };
        let mut found = vec![ed.focus];
        let mut i = 0;
        while i < found.len() {
            for (dx, dy) in [(0, 1), (0, -1), (1, 0), (-1, 0)] {
                ed.focus = found[i];
                ed.steer(dx, dy);
                if !found.contains(&ed.focus) {
                    found.push(ed.focus);
                }
            }
            i += 1;
        }
        let mut missing = ed.spots();
        missing.retain(|spot| !found.contains(spot));
        assert!(missing.is_empty(), "{canvas:?} {gifts:?}: {missing:?}");
    }
}

#[test]
fn the_armed_thread_survives_a_swatch_in_its_group_only() {
    let run = Run::new();
    let own = run.0.join("worlds");
    fs::create_dir_all(&own).unwrap();
    fs::write(own.join("settings.cfg"), "[wallet]\nfish=160\n").unwrap();
    let mut app = run.enter();
    tap(&mut app, Spool);
    assert_eq!((ed(&app).state.free(), ed(&app).fish), (16, 150));
    tap(&mut app, Shine);
    assert_eq!(ed(&app).armed, Some(Purchase::Shine(3)));
    tap(&mut app, Swatch(6));
    assert_eq!(ed(&app).armed, None);
    tap(&mut app, Shine);
    tap(&mut app, Swatch(14));
    assert_eq!(ed(&app).armed, Some(Purchase::Shine(1)));
    tap(&mut app, Shine);
    tap(&mut app, Shine);
    assert_eq!(app.profile.shiny_threads, 1);
    assert_eq!(ed(&app).fish, 100);
    tap(&mut app, Cell(9));
    tap(&mut app, Wear(1));
    assert_eq!(ed(&app).state.outfit(), 0);
    tap(&mut app, Wear(1));
    assert_eq!(ed(&app).state.outfit(), 1);
    assert_eq!(ed(&app).fish, 0);
    assert_eq!(app.profile.chest, None);
    tap(&mut app, Back);
    let mut reopened = run.enter();
    assert_eq!((ed(&reopened).fish, ed(&reopened).state.outfit()), (0, 1));
    tap(&mut reopened, Wear(0));
    assert_eq!(reopened.profile.chest.unwrap()[9], 14);
    tap(&mut reopened, Spool);
    assert_eq!(ed(&reopened).state.threads(), 16);
    assert_eq!(ed(&reopened).fish, 0);
}

#[test]
fn a_second_window_cannot_repeat_the_confirmed_purchase() {
    let run = Run::new();
    let own = run.0.join("worlds");
    fs::create_dir_all(&own).unwrap();
    fs::write(own.join("settings.cfg"), "[wallet]\nfish=500\n").unwrap();
    let mut a = run.enter();
    let mut b = run.enter();
    tap(&mut a, Wear(1));
    tap(&mut b, Wear(1));
    tap(&mut a, Wear(1));
    tap(&mut b, Wear(1));
    assert_eq!(ed(&b).state.outfits(), 1);
    assert!(ed(&b).note.contains("изменились"));
    let c = run.enter();
    assert_eq!((ed(&c).fish, ed(&c).state.outfits()), (400, 2));
}

#[test]
fn the_next_world_uses_the_balance_read_at_checkout() {
    let run = Run::new();
    let own = run.0.join("worlds");
    fs::create_dir_all(&own).unwrap();
    let cfg = own.join("settings.cfg");
    fs::write(&cfg, "[wallet]\nfish=100\n").unwrap();
    let mut app = run.enter();
    fs::write(&cfg, "[wallet]\nfish=20\n").unwrap();
    tap(&mut app, Spool);
    assert_eq!(ed(&app).fish, 10);
    tap(&mut app, Back);
    assert_eq!(crate::worlds::purse(&own, &app.profile).fish, Some(10));
}

#[test]
fn guides_are_hints_not_drawings() {
    let run = Run::new();
    let own = run.0.join("worlds");
    fs::create_dir_all(&own).unwrap();
    let text = "[atelier]\nspools=1\nworld_guides=[\"bones\", \"meadow\", \"bones\"]\n";
    fs::write(own.join("settings.cfg"), text).unwrap();
    let mut app = run.enter();
    let guide = |app: &App| ed(app).guide.as_ref().map(|hint| hint.name.unwrap());
    assert_eq!(guide(&app), None);
    tap(&mut app, Patterns);
    assert_eq!((ed(&app).focus, ed(&app).patterns().len()), (Tile(0), 11));
    tap(&mut app, Tile(1));
    assert_eq!(guide(&app), Some("сердечко"));
    assert_eq!(
        ed(&app).guide_note().as_deref(),
        Some("Вышивай по точкам: осталось 32.")
    );
    tap(&mut app, Tab(Chest));
    assert_eq!(guide(&app), Some("сердечко"));
    for (tile, name) in [
        (10, Some("домик")),
        (11, Some("косточка")),
        (0, None),
        (3, Some("цветок")),
    ] {
        choose(&mut app, tile);
        assert_eq!(guide(&app), name);
    }
    // Лист открывается на том узоре, что уже на ткани, а «Назад» телефона закрывает только его.
    tap(&mut app, Patterns);
    assert_eq!(ed(&app).focus, Tile(3));
    assert!(app.back() && !ed(&app).sheet);
    assert_eq!(guide(&app), Some("цветок"));
    tap(&mut app, Patterns);
    tap(&mut app, Tab(Hat));
    assert_eq!((guide(&app), ed(&app).sheet), (None, true));
    tap(&mut app, Leave);
    for (tile, name) in ["корона", "бантик", "колпак", "цветочек"]
        .iter()
        .enumerate()
    {
        choose(&mut app, tile + 1);
        assert_eq!(guide(&app), Some(*name));
    }
    assert_eq!(ed(&app).state.free(), 16);
    assert!(!own.join("atelier.cfg").exists());
    assert!(!own.join("purse.txt").exists());
    let cells = ed(&app).guide.as_ref().unwrap().cells.clone();
    tap(&mut app, Cell(3));
    assert_eq!(
        ed(&app).guide_note().as_deref(),
        Some("Вышивай по точкам: осталось 10.")
    );
    for (i, &color) in cells.iter().enumerate().filter(|(_, c)| **c > 0) {
        tap(&mut app, Swatch(color));
        tap(&mut app, Cell(i));
    }
    assert_eq!(
        ed(&app).guide_note().as_deref(),
        Some("Схема «цветочек» вышита!")
    );
    choose(&mut app, 0);
    assert_eq!(guide(&app), None);
    choose(&mut app, 2);
    tap(&mut app, Back);
    let reopened = run.enter();
    assert_eq!(guide(&reopened), None);
    assert_eq!(ed(&reopened).state.hat().as_slice(), cells);
    assert_eq!(fs::read_to_string(own.join("settings.cfg")).unwrap(), text);
}

#[test]
fn the_crew_keeps_its_own_outfit_while_the_player_changes_clothes() {
    let run = Run::new();
    let own = run.0.join("worlds");
    fs::create_dir_all(&own).unwrap();
    fs::write(own.join("settings.cfg"), "[atelier]\noutfits=2\n").unwrap();
    let mut a = run.enter();
    let mut b = run.enter();
    tap(&mut a, Crew);
    assert_eq!(ed(&a).crew, 1);
    assert!(ed(&a).note.contains("пустой"));
    tap(&mut b, Crew);
    assert_eq!(ed(&b).crew, 0);
    assert!(ed(&b).note.contains("Не удалось"));
    tap(&mut a, Cell(9));
    tap(&mut a, Wear(1));
    tap(&mut a, Cell(8));
    assert_eq!(a.profile.crew_patch.unwrap()[9], 4);
    assert_eq!(a.profile.chest.unwrap()[9], 0);
    tap(&mut a, Back);
    let mut opened = run.enter();
    assert_eq!(ed(&opened).crew, 1);
    assert_eq!(opened.profile.crew_patch.unwrap()[9], 4);
    tap(&mut opened, Crew);
    assert_eq!(opened.profile.crew_patch, opened.profile.chest);
    tap(&mut opened, Crew);
    assert!(opened.profile.crew_patch.is_none());
    assert_eq!(ed(&opened).state.free(), 6);
    assert!(!own.join("purse.txt").exists());
    assert_eq!(ed(&run.enter()).crew, 0);
}

#[test]
fn the_atelier_reads_the_viewer_count_and_the_new_pattern_together() {
    let run = Run::new();
    let own = run.0.join("worlds");
    fs::create_dir_all(&own).unwrap();
    fs::write(
        own.join("settings.cfg"),
        "[wallet]\nfish=80\n[atelier]\nthanks=2\n",
    )
    .unwrap();
    let mut gain = mur_glitch_core::atelier::show::Score::default();
    gain.add(6);
    gain.award("forest");
    crate::worlds::show::record(&own, None, gain).unwrap();
    let mut app = run.enter();
    assert_eq!(ed(&app).thanks, 8);
    choose(&mut app, 10);
    assert_eq!(ed(&app).guide.as_ref().unwrap().name, Some("ёлочка"));
}

/// Узор друга, у каждого номера свой.
fn gift(number: usize) -> Gift {
    let mut cells = [0; 56];
    (cells[number], cells[55]) = (7, 9);
    Gift::Chest(cells)
}

/// То, что друг получит от этого котика.
fn letter(app: &mut App) -> String {
    tap(app, Share);
    app.asks_share().expect("письмо другу")
}

#[test]
fn a_pattern_goes_to_a_friend_and_becomes_dots_there() {
    let (one, two) = (Run::new(), Run::new());
    let (mut mine, mut friend) = (one.enter(), two.enter());
    tap(&mut mine, Share);
    assert_eq!(mine.asks_share(), None);
    assert!(ed(&mine).note.contains("Сначала вышей"));
    for cell in [9, 10, 18] {
        tap(&mut mine, Cell(cell));
    }
    let words = letter(&mut mine);
    let (_, code) = words.split_once('\n').expect("код на своей строке");
    assert!(
        code.starts_with(gifts::PREFIX) && !code.contains(' '),
        "{code}"
    );
    mine.shared(true);
    assert!(ed(&mine).note.contains("Принять от друга"));
    mine.shared(false);
    assert_eq!(ed(&mine).note, "Не скопировалось. Нажми ещё раз");

    // У друга на ткани уже свой рисунок. Он остаётся, как был.
    tap(&mut friend, Swatch(6));
    tap(&mut friend, Cell(9));
    tap(&mut friend, Patterns);
    tap(&mut friend, Accept);
    assert!(friend.asks_paste() && !friend.asks_paste());
    friend.paste(&format!("Смотри!\n{words}"));
    let state = |app: &App| {
        let hint = ed(app).guide.as_ref().unwrap();
        (hint.name, hint.cells.clone(), ed(app).focus, ed(app).sheet)
    };
    let sent = ed(&mine).state.chest().to_vec();
    assert_eq!(state(&friend), (None, sent.clone(), Cell(9), false));
    assert_eq!(ed(&friend).note, "Узор друга на ткани. Вышивай по точкам!");
    assert_eq!(ed(&friend).state.free(), 7);
    assert_eq!(ed(&friend).state.chest()[9], 6);
    tap(&mut friend, Swatch(4));
    for (cell, left) in [(9, 2), (10, 1)] {
        tap(&mut friend, Cell(cell));
        let note = format!("Вышивай по точкам: осталось {left}.");
        assert_eq!(ed(&friend).guide_note(), Some(note));
    }
    tap(&mut friend, Cell(18));
    assert_eq!(
        ed(&friend).guide_note().as_deref(),
        Some("Узор друга вышит!")
    );
    tap(&mut friend, Back);

    // Узор ждёт на листе и завтра, а второй раз не ложится.
    let mut later = two.enter();
    choose(&mut later, 10);
    assert_eq!(state(&later).1, sent);
    later.paste(&words);
    assert_eq!(ed(&later).note, "Такой узор уже есть. Вышивай по точкам!");
    assert_eq!(ed(&later).gifts.len(), 1);
}

#[test]
fn a_hat_goes_to_the_hat_and_a_strange_message_changes_nothing() {
    let (one, two) = (Run::new(), Run::new());
    let (mut mine, mut friend) = (one.enter(), two.enter());
    tap(&mut mine, Tab(Hat));
    tap(&mut mine, Cell(31));
    let words = letter(&mut mine);
    choose(&mut friend, 1);
    let torn = &words[..words.len() - 30];
    for (text, note) in [
        ("", "Скопируй сообщение"),
        ("murschema1:H4sI", "Скопируй сообщение"),
        (torn, "Код узора оборван"),
    ] {
        friend.paste(text);
        assert!(ed(&friend).note.starts_with(note), "{}", ed(&friend).note);
        assert_eq!(ed(&friend).canvas, Chest);
        assert_eq!(ed(&friend).guide.as_ref().unwrap().name, Some("сердечко"));
    }
    assert!(!friend.worlds.join("settings.cfg").exists());
    friend.paste(&words);
    assert_eq!(ed(&friend).canvas, Hat);
    assert_eq!(ed(&friend).guide.as_ref().unwrap().cells[31], 4);
    assert_eq!(ed(&friend).focus, Cell(31));
    // Со страницы «Играть вместе» узор в ателье не попадает.
    tap(&mut friend, Back);
    friend.open_lobby(None);
    friend.paste(&format!("{words}{}", gift(3).code()));
    assert_eq!(ed(&two.enter()).gifts.len(), 1);
}

#[test]
fn a_full_sheet_asks_to_remove_one_and_keeps_the_rest() {
    let run = Run::new();
    let mut app = run.enter();
    let mut other = run.enter();
    for number in 1..=gifts::MOST {
        app.paste(&gift(number).code());
    }
    assert_eq!(ed(&app).gifts.len(), gifts::MOST);
    // В другом окне лист старый, но чужого он не теряет.
    other.paste(&gift(20).code());
    assert!(ed(&other).note.contains(&gifts::MOST.to_string()));
    assert_eq!(ed(&other).gifts, ed(&app).gifts);

    tap(&mut app, Patterns);
    assert_eq!(ed(&app).focus, Tile(9 + gifts::MOST));
    tap(&mut app, Forget);
    assert!(ed(&app).confirm);
    // Узор из игры не убирается, а вопрос остаётся.
    tap(&mut app, Tile(1));
    assert!(ed(&app).confirm && ed(&app).sheet);
    key(&mut app, Action::Close);
    assert!(!ed(&app).confirm && ed(&app).sheet);
    tap(&mut app, Forget);
    tap(&mut app, Tile(12));
    assert_eq!(ed(&app).gifts.len(), gifts::MOST - 1);
    assert!(!ed(&app).gifts.contains(&gift(3)) && !ed(&app).confirm);
    assert!(ed(&app).guide.is_some());
    // Тот, что лежал на ткани, уходит вместе с точками.
    tap(&mut app, Forget);
    tap(&mut app, Tile(8 + gifts::MOST));
    assert!(ed(&app).guide.is_none() && ed(&app).sheet);
    let left: Vec<_> = [1, 2, 4, 5, 6, 7, 8, 9, 10, 11].map(gift).into();
    assert_eq!(ed(&run.enter()).gifts, left);
}

#[test]
fn a_pattern_waits_when_it_cannot_be_written() {
    let run = Run::new();
    let mut app = run.enter();
    fs::create_dir_all(app.worlds.join("settings.cfg")).unwrap();
    app.paste(&gift(1).code());
    assert!(ed(&app).note.starts_with("Узор не записался"));
    assert!(ed(&app).gifts.is_empty() && ed(&app).guide.is_none());
}

/// Пройти по всему, что показывает ателье: холсты, палитра, «распороть?», лист «Узоры» и обмен с другом.
/// На каждом виде зовём `see`. Отсюда же берёт кадры `languages::frames_for_proofreading`.
pub(in crate::title) fn visit(app: &mut App, mut see: impl FnMut(&App, &str)) {
    see(app, "atelier");
    for i in 0..16 {
        tap(app, Swatch(i));
        see(app, "atelier-palette");
    }
    tap(app, Share);
    see(app, "atelier-nothing-to-send");
    tap(app, Cell(0));
    see(app, "atelier-stitch");
    tap(app, Tab(Hat));
    see(app, "atelier-hat");
    tap(app, Clear);
    see(app, "atelier-clear");
    tap(app, Patterns);
    see(app, "atelier-hat-patterns");
    tap(app, Tab(Chest));
    see(app, "atelier-patterns");
    tap(app, Tile(1));
    see(app, "atelier-dots");
    let words = letter(app);
    assert!(app.profile.language == "ru" || !crate::title::languages::russian(&words));
    see(app, "atelier-sent");
    app.shared(false);
    see(app, "atelier-not-sent");
    app.paste("");
    see(app, "atelier-no-message");
    app.paste(gifts::PREFIX);
    see(app, "atelier-torn");
    for name in ["atelier-gift", "atelier-same-gift"] {
        app.paste(&gift(1).code());
        see(app, name);
    }
    tap(app, Patterns);
    see(app, "atelier-friend-patterns");
    tap(app, Leave);
    for number in 2..=gifts::MOST + 1 {
        app.paste(&gift(number).code());
    }
    see(app, "atelier-full");
    tap(app, Patterns);
    see(app, "atelier-full-patterns");
    tap(app, Forget);
    see(app, "atelier-remove");
    tap(app, Tile(10));
    see(app, "atelier-removed");
}

#[test]
fn the_atelier_speaks_every_language() {
    use crate::title::languages::{drawn, russian, LANGUAGES};
    for code in LANGUAGES {
        let run = Run::new();
        let mut app = run.enter();
        app.profile.language = code.into();
        let mut left = std::collections::BTreeSet::new();
        visit(&mut app, |app, place| {
            for line in drawn(app).into_iter().filter(|line| russian(line)) {
                left.insert(format!("{place}: {line}"));
            }
        });
        assert!(left.is_empty(), "{code}: {left:#?}");
    }
}

#[test]
fn every_word_of_the_atelier_fits_in_every_language() {
    use crate::{text, title::languages::LANGUAGES, tr::Lang};
    let run = Run::new();
    let app = run.enter();
    for code in ["ru"].into_iter().chain(LANGUAGES) {
        let lang = Lang::from_code(code);
        for (spot, words) in [
            (Patterns, "Узоры"),
            (Share, "Отправить"),
            (Accept, "Принять от друга"),
            (Forget, "Убрать"),
            (Leave, "Назад"),
            (Clear, "Распороть всё"),
            (Clear, "Распороть шапку"),
            (Clear, "Без сохранения"),
            (Clear, "Точно?"),
            (Crew, "Хозяйству: нет"),
            (Crew, "Хозяйству: 1"),
            (Back, "Готово"),
            (Tab(Chest), "Грудка"),
            (Tab(Hat), "Шапка"),
            (Shine, "Блёстка  5/5"),
        ] {
            let (_, _, wide, _) = ed(&app).rect(spot);
            let words = lang.shown(words);
            assert!(text::width(&words, 1) <= wide - 4, "{code}: {words}");
        }
        use patterns::{COPIED, FULL, SENT, TIP};
        for note in [TIP, SENT, COPIED, FULL] {
            let lines = text::wrap(lang.text(note), 48);
            assert!(lines.len() <= 3, "{code}: {lines:#?}");
        }
    }
}

/// Кадры для README: `MUR_FRAMES=папка cargo test atelier_shots -- --ignored`.
#[test]
#[ignore = "пишет кадры на диск для глаз человека"]
fn atelier_shots() {
    // Котик, ракета и клубника.
    const FROM_FRIENDS: [&str; 3] = [
        "30000003330000333333333338333383333dd3330333333000333300",
        "00044000004114000019910000199100001111000411114004066040",
        "00088000048888404444444441444144444144440444444000044000",
    ];
    let folder = PathBuf::from(std::env::var("MUR_FRAMES").expect("MUR_FRAMES"));
    fs::create_dir_all(&folder).unwrap();
    let run = Run::new();
    let own = run.0.join("worlds");
    fs::create_dir_all(&own).unwrap();
    let text = "[wallet]\nfish=64\n[atelier]\nspools=4\noutfits=2\nshine=1\nworld_guides=[\"meadow\", \"forest\"]\n";
    fs::write(own.join("settings.cfg"), text).unwrap();
    let mut app = run.enter();
    let save = |app: &App, name: &str| {
        let mut pixels = vec![0u32; crate::WIDTH * crate::HEIGHT];
        app.render(&mut pixels);
        let bytes: Vec<u8> = pixels.iter().flat_map(|dot| dot.to_le_bytes()).collect();
        let name = format!("{name}-{}x{}.bgra", crate::WIDTH, crate::HEIGHT);
        fs::write(folder.join(name), bytes).unwrap();
    };
    choose(&mut app, 1);
    let heart = ed(&app).guide.as_ref().unwrap().cells.clone();
    let red = heart.iter().enumerate().filter(|(_, color)| **color != 0);
    for (cell, _) in red.take(19) {
        tap(&mut app, Cell(cell));
    }
    save(&app, "rust_atelier");
    for cells in FROM_FRIENDS {
        let cells = mur_glitch_core::dna::patch(cells).unwrap();
        app.paste(&Gift::Chest(cells).code());
    }
    save(&app, "rust_atelier_gift");
    tap(&mut app, Patterns);
    save(&app, "rust_atelier_patterns");
}
