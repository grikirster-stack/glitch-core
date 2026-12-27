use super::*;
use std::{
    fs,
    time::{SystemTime, UNIX_EPOCH},
};

const AT: Cell = Cell { x: 102, y: 13 };

fn check(app: &App, statue: Option<(u8, i32)>, fish: i64) {
    let world = app.scene.as_ref().unwrap().world();
    let figure = world.building_at(AT).map(|i| world.statue(i).unwrap());
    assert_eq!(figure.map(|s| (s.level, s.paid)), statue);
    assert_eq!(world.purse.fish, Some(fish));
}

#[test]
fn failed_wallet_write_blocks_both_casting_and_refund_in_the_world_file() {
    let stamp = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap()
        .as_nanos();
    let dir = std::env::temp_dir().join(format!("mur-statue-{}-{stamp}", std::process::id()));
    let mut app = App::open(&dir).unwrap().with_device(Device::Keys);
    let mut scene = terrace();
    let purse = Purse {
        fish: Some(50),
        ..Purse::default()
    };
    scene.world.take_purse(purse, 7);
    scene.world.build(Machine::Statue, AT).unwrap();
    app.file = worlds::target(&app.worlds, None, &scene.world);
    app.first_write = true;
    app.scene = Some(Box::new(scene));
    app.quick_save();
    let path = app.file.clone();
    let blocked = app.worlds.join("purse.tmp");
    let balance = |app: &App| worlds::purse(&app.worlds, &app.profile).fish;
    assert_eq!(balance(&app), Some(50));

    for (action, before, after, statue) in [
        (Action::Use, 50, 10, Some((1, 40))),
        (Action::Take, 10, 50, None),
    ] {
        let saved = fs::read(&path).unwrap();
        // Каталог на месте временного файла мешает записи даже под администратором.
        fs::create_dir(&blocked).unwrap();
        let (left, top) = app.scene.as_ref().unwrap().corner();
        app.hover(AT.x * SIZE + 8 - left, AT.y * SIZE + 8 - top);
        app.key(action, true);
        app.advance(17);
        app.key(action, false);
        check(&app, statue, after);
        app.quick_save();
        assert_eq!(balance(&app), Some(before));
        assert!(fs::read(&path).unwrap() == saved, "мир опередил кошелёк");

        fs::remove_dir(&blocked).unwrap();
        app.quick_save();
        assert_eq!(balance(&app), Some(after));
        drop(app);
        app = App::open(&dir)
            .unwrap()
            .with_device(Device::Keys)
            .at_last_world();
        app.key(Action::Enter, true);
        app.key(Action::Enter, false);
        assert_eq!(app.file, path);
        check(&app, statue, after);
    }
    let purse = worlds::purse(&app.worlds, &app.profile);
    let receipt = purse.paid.iter().find(|(key, _)| key.contains("_statue_"));
    assert_eq!(receipt.map(|(_, total)| *total), Some(40));
    drop(app);
    fs::remove_dir_all(dir).unwrap();
}
