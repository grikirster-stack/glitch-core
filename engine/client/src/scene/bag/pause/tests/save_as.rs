//! «Сохранить как…» через меню паузы и обычный ввод с клавиатуры.
use super::{playing_map, Action, App, Button, Device, Page, Player};
use mur_glitch_core::world::save;
use std::{
    fs,
    path::{Path, PathBuf},
};

fn started(tag: &str) -> Player {
    let mut p = Player::start(tag, Device::Keys);
    p.app.scene = None;
    p.press(Action::Atlas);
    p.press(Action::Enter);
    p.app.quick_save();
    assert!(p.app.file.is_file());
    p
}

fn history(slot: &Path) -> PathBuf {
    slot.parent()
        .unwrap()
        .join("history")
        .join(slot.file_name().unwrap())
}

fn unchanged(path: &Path, expected: &[u8]) {
    assert!(fs::read(path).unwrap() == expected, "{}", path.display());
}

fn snapshot(p: &mut Player, title: &str, day: i64) -> Vec<u8> {
    let mut tree = p.scene().world.save();
    tree.set("title", title);
    tree.get_mut("game").unwrap().set("day_number", day);
    save::encode(&tree)
}

fn name(p: &mut Player, title: &str) {
    p.click("Сохранить как");
    assert!(p.app.naming());
    for ch in title.chars() {
        p.app.type_name(ch);
    }
}

fn check_slot(p: &mut Player, path: &Path, title: &str, day: i64) {
    assert_eq!(p.app.file, path);
    assert_eq!(p.scene().world.title, title);
    let saved = save::decode(&fs::read(path).unwrap()).unwrap();
    assert_eq!(saved.summary().title, title);
    assert_eq!(saved.summary().day, day);
}

#[test]
fn the_three_workshop_slots_are_not_save_as_destinations() {
    let mut p = playing_map("save-as-reserved", Device::Keys);
    let source = p.app.file.clone();
    let workshop = p.app.worlds.join("s_Мастерская_1.mgw");
    let original = fs::read(&workshop).unwrap();
    p.press(Action::Close);
    for title in ["Мастерская 1", "мастерская-2", "МАСТЕРСКАЯ_3"] {
        name(&mut p, title);
        p.press(Action::Enter);
        p.press(Action::Enter);
        assert!(p.app.naming());
        p.press(Action::Close);
        assert_eq!(p.app.file, source);
        unchanged(&workshop, &original);
        assert!(p.scene().map_start.as_ref().unwrap().trial);
    }
    let fresh = p.app.worlds.join("s_Мастерская_4.mgw");
    name(&mut p, "Мастерская 4");
    p.press(Action::Enter);
    assert_eq!(p.app.file, fresh);
    unchanged(&workshop, &original);
}

/// Клавиша имени светится под пальцем, а окошко с собой ничего не оставляет.
#[test]
fn the_keys_of_the_name_box_shine_under_a_finger() {
    let mut p = playing_map("save-as-shine", Device::Touch);
    p.press(Action::Close);
    p.click("Сохранить как");
    let tap = |p: &mut Player, key: &str| {
        let (wide, tall) = p.app.frame.size;
        let mut points = (0..tall * wide / 16).map(|i| (i * 4 % wide, i * 4 / wide * 4));
        let is_there = |&at: &(i32, i32)| {
            p.scene().pointer = at;
            p.scene().name_under().is_some_and(|(_, name)| name == key)
        };
        let (x, y) = points.find(is_there).unwrap();
        p.app.pointer(0, x, y, true);
        p.app.pointer(0, x, y, false);
    };
    tap(&mut p, "2 3");
    assert!(p.scene().pressed.is_some());
    p.live(2);
    assert!(p.app.naming() && p.scene().pressed.is_none());
    // «Назад» закрыло окошко: на паузе под ним этой клавиши нет.
    tap(&mut p, "4 0");
    assert!(!p.app.naming() && p.scene().pressed.is_none());
}

#[test]
fn imports_and_numbered_copies_skip_the_workshop() {
    let mut p = started("save-as-imports");
    let own = p.app.worlds.clone();
    let bytes = snapshot(&mut p, "Мастерская 1", 6);
    let player = crate::worlds::player(&p.app.profile, Device::Keys);
    let imported = crate::worlds::receive(&own, &bytes, "Мастерская 1.mgw", player).unwrap();
    assert_eq!(imported, own.join("s_Мастерская_1_2.mgw"));
    let plain = own.join("s_Мастерская.mgw");
    fs::write(&plain, &bytes).unwrap();
    let file = crate::worlds::create_copy(&plain, bytes).unwrap();
    assert_eq!(file.path(), own.join("s_Мастерская_4.mgw"));
    assert!(crate::worlds::workshop_slots(&own, None)
        .iter()
        .all(Option::is_none));
}

#[test]
fn a_new_name_rescues_a_stale_world_without_taking_the_other_windows_history() {
    let mut p = started("save-as-recover");
    let source = p.app.file.clone();
    let latest = snapshot(&mut p, "Другой мир", 12);
    fs::write(&source, &latest).unwrap();
    fs::create_dir_all(history(&source)).unwrap();
    fs::write(history(&source).join("e12.mgw"), &latest).unwrap();
    let occupied = p.app.worlds.join("s_Сосед.mgw");
    fs::write(&occupied, &latest).unwrap();
    p.scene().world.clock.day = 6;
    p.press(Action::Close);
    p.click("Сохранить");
    assert!(p.told().contains("Ошибка записи"));
    name(&mut p, "Сосед");
    p.press(Action::Enter);
    p.press(Action::Enter);
    assert_eq!(p.app.file, source);
    unchanged(&occupied, &latest);
    let fresh = p.app.worlds.join("s_Спасённый_мир.mgw");
    name(&mut p, "Спасённый мир");
    p.press(Action::Enter);
    check_slot(&mut p, &fresh, "Спасённый мир", 6);
    assert!(!history(&fresh).exists());
    unchanged(&source, &latest);
    unchanged(&history(&source).join("e12.mgw"), &latest);
}

#[test]
fn new_name_keeps_history_and_redirects_the_next_save() {
    let mut p = started("save-as");
    let source = p.app.file.clone();
    let before = fs::read(&source).unwrap();
    let target = p.app.worlds.join("s_Мой_сад.mgw");
    fs::create_dir_all(history(&source)).unwrap();
    let copies = [("e1.mgw", 1), ("d2.mgw", 2), ("u3.mgw", 3)].map(|(file, day)| {
        let bytes = snapshot(&mut p, "", day);
        fs::write(history(&source).join(file), &bytes).unwrap();
        (file, bytes)
    });
    p.scene().world.clock.day = 5;
    p.press(Action::Close);
    name(&mut p, "Мой сад");
    p.press(Action::Enter);
    check_slot(&mut p, &target, "Мой сад", 5);
    for (file, bytes) in copies {
        unchanged(&history(&target).join(file), &bytes);
        unchanged(&history(&source).join(file), &bytes);
    }
    assert_eq!(p.page(), Some(Page::Menu));
    p.press(Action::Close);
    p.scene().world.clock.day = 6;
    p.app.quick_save();
    check_slot(&mut p, &target, "Мой сад", 6);
    unchanged(&source, &before);
}

#[test]
fn cancel_and_failed_write_leave_the_active_world_alone() {
    let mut p = started("save-as-cancel");
    let source = p.app.file.clone();
    let before = fs::read(&source).unwrap();
    let title = p.scene().world.title.clone();
    let target = p.app.worlds.join("s_Пруд.mgw");
    p.scene().world.clock.day = 8;
    p.press(Action::Close);
    name(&mut p, "Пруд");
    p.press(Action::Close);
    assert_eq!(p.page(), Some(Page::Menu));
    assert!(!target.exists());
    assert_eq!(p.app.file, source);
    assert_eq!(p.scene().world.title, title);

    // Занятый каталог нельзя заменить файлом даже при повторном подтверждении.
    fs::create_dir(&target).unwrap();
    name(&mut p, "Пруд");
    p.press(Action::Enter);
    if p.app.naming() {
        p.press(Action::Enter);
    }
    assert!(target.is_dir());
    assert_eq!(p.app.file, source);
    assert_eq!(p.scene().world.title, title);
    assert_eq!(p.scene().world.clock.day, 8);
    unchanged(&source, &before);
}

#[test]
fn overwrite_confirmation_belongs_to_one_name() {
    let mut p = started("save-as-overwrite");
    let source = p.app.file.clone();
    let first = p.app.worlds.join("s_Пруд.mgw");
    let second = p.app.worlds.join("s_Пруды.mgw");
    let old = snapshot(&mut p, "Пруд", 4);
    let other = snapshot(&mut p, "Пруды", 7);
    fs::write(&first, &old).unwrap();
    fs::write(&second, &other).unwrap();
    fs::create_dir_all(history(&second)).unwrap();
    fs::write(history(&second).join("e7.mgw"), &other).unwrap();
    p.scene().world.clock.day = 9;
    p.press(Action::Close);
    name(&mut p, "Пруд");
    p.press(Action::Enter);
    assert!(p.app.naming());
    unchanged(&first, &old);
    p.app.type_name('ы');
    p.press(Action::Enter);
    assert_eq!(p.app.file, source);
    unchanged(&second, &other);
    p.press(Action::Enter);
    check_slot(&mut p, &second, "Пруды", 9);
    assert!(!history(&second).join("e7.mgw").exists());
    unchanged(&first, &old);
    let mut archives = fs::read_dir(&p.app.worlds)
        .unwrap()
        .flatten()
        .filter(|f| f.file_name().to_string_lossy().starts_with("save-as-"));
    let archive = archives.next().unwrap().path();
    unchanged(&archive.join("s_Пруды.mgw"), &other);
    unchanged(&archive.join("history/s_Пруды.mgw/e7.mgw"), &other);
    assert!(archives.next().is_none());
}

#[test]
fn another_window_saved_between_confirmations() {
    let mut p = started("save-as-race");
    let source = p.app.file.clone();
    let target = p.app.worlds.join("s_Сосед.mgw");
    let old = snapshot(&mut p, "Сосед", 5);
    fs::write(&target, &old).unwrap();
    let mut other = App::open(&p.dir).unwrap();
    other.find_worlds();
    let index = other.own.iter().position(|path| *path == target).unwrap();
    assert!(other.reopen(index));
    p.press(Action::Close);
    name(&mut p, "Сосед");
    p.press(Action::Enter);
    assert!(p.app.naming());

    other.scene.as_mut().unwrap().world.clock.day = 11;
    other.quick_save();
    let latest = fs::read(&target).unwrap();
    assert_eq!(save::decode(&latest).unwrap().summary().day, 11);
    p.press(Action::Enter);
    assert_eq!(p.app.file, source);
    unchanged(&target, &latest);
    unchanged(&history(&target).join("e5.mgw"), &old);
}

#[test]
fn named_trial_no_longer_returns_to_the_workshop() {
    let mut p = playing_map("save-as-trial", Device::Keys);
    let workshop = p.app.worlds.join("s_Мастерская_1.mgw");
    let trial = p.app.file.clone();
    let original = fs::read(&workshop).unwrap();
    let before = fs::read(&trial).unwrap();
    let target = p.app.worlds.join("s_Мой_мир.mgw");
    let can_return = |p: &mut Player| {
        p.scene()
            .pause_sheet()
            .buttons
            .iter()
            .any(|b| b.0 == Button::Return)
    };
    p.scene().world.clock.day = 3;
    p.press(Action::Close);
    assert!(can_return(&mut p));
    name(&mut p, "Мой мир");
    p.press(Action::Enter);
    check_slot(&mut p, &target, "Мой мир", 3);
    assert!(!can_return(&mut p));
    unchanged(&workshop, &original);
    unchanged(&trial, &before);
}

#[test]
fn the_same_name_saves_without_replacing_its_own_history() {
    let mut p = started("save-as-same");
    p.press(Action::Close);
    name(&mut p, "Сад");
    p.press(Action::Enter);
    let path = p.app.file.clone();
    let before = fs::read(&path).unwrap();
    let dir = history(&path);
    fs::create_dir_all(&dir).unwrap();
    fs::write(dir.join("e1.mgw"), &before).unwrap();
    p.scene().world.clock.day = 4;
    name(&mut p, "");
    p.press(Action::Enter);
    assert!(!p.app.naming());
    check_slot(&mut p, &path, "Сад", 4);
    unchanged(&dir.join("e1.mgw"), &before);
}

#[test]
fn the_pad_cannot_replace_a_save_while_enter_is_held() {
    let mut p = started("save-as-held");
    let path = p.app.worlds.join("s_Дача.mgw");
    let old = snapshot(&mut p, "Дача", 2);
    fs::write(&path, &old).unwrap();
    p.scene().world.clock.day = 9;
    p.press(Action::Close);
    name(&mut p, "Дача");
    p.app.key(Action::Enter, true);
    assert!(p.app.naming());
    p.push(crate::Button::Start);
    unchanged(&path, &old);
    assert!(p.app.naming());
    p.app.key(Action::Enter, false);
    p.push(crate::Button::Start);
    check_slot(&mut p, &path, "Дача", 9);
}

#[test]
fn only_titles_with_a_letter_or_digit_get_a_file_and_the_limit_counts_letters() {
    let mut p = started("save-as-clean");
    let original = p.app.file.clone();
    p.press(Action::Close);
    name(&mut p, "   ..//");
    p.press(Action::Enter);
    assert!(p.app.naming());
    assert_eq!(p.app.file, original);
    p.press(Action::Close);
    let title = "Ё".repeat(24);
    name(&mut p, &format!("{title}лишнее"));
    p.press(Action::Enter);
    let target = p.app.worlds.join(format!("s_{title}.mgw"));
    assert_eq!(p.app.file, target);
    assert_eq!(p.scene().world.title, title);
}
