//! Звук клиента: что котик сделал, то и слышно в динамиках.
use mur_episode::{
    audio::{Speaker, BLOCK},
    Action, App,
};
use std::fs;

/// Прожить полсекунды и сказать, какой отсчёт вышел самым громким.
fn listen(app: &mut App, speaker: &mut Speaker) -> u16 {
    let mut loudest = 0;
    for _ in 0..5 {
        app.advance(100);
        for _ in 0..9 {
            let mut block = [0; BLOCK];
            assert!(speaker.fill(&mut block), "игра ещё открыта");
            let most = block.iter().map(|sample| sample.unsigned_abs()).max();
            loudest = loudest.max(most.unwrap());
        }
    }
    loudest
}

fn enter_the_meadow(app: &mut App) {
    for action in [Action::Atlas, Action::Enter] {
        app.key(action, true);
        app.key(action, false);
    }
}

#[test]
fn a_digging_cat_is_heard_and_the_profile_can_mute_it() {
    let dir = std::env::temp_dir().join(format!("mur-sound-{}", std::process::id()));
    fs::create_dir(&dir).unwrap();
    let mut app = App::open(&dir).unwrap();
    let mut speaker = app.speaker();
    enter_the_meadow(&mut app);
    assert_eq!(listen(&mut app, &mut speaker), 0, "котик стоит");
    app.pointer(0, 320, 200, true);
    assert!(listen(&mut app, &mut speaker) > 100, "котик копает");
    app.pointer(0, 0, 0, false);
    listen(&mut app, &mut speaker);
    listen(&mut app, &mut speaker);
    assert_eq!(listen(&mut app, &mut speaker), 0, "котик перестал");
    drop(app);
    assert!(!speaker.fill(&mut [0; BLOCK]), "игру закрыли");

    let saves = dir.join("saves");
    fs::create_dir_all(saves.join("Мур-Глитч")).unwrap();
    let profile = saves.join("Мур-Глитч").join("profile.cfg");
    fs::write(profile, "[access]\n\nsound=0\n").unwrap();
    let mut app = App::open(&dir).unwrap().with_saves(saves);
    let mut speaker = app.speaker();
    enter_the_meadow(&mut app);
    app.pointer(0, 320, 200, true);
    assert_eq!(listen(&mut app, &mut speaker), 0, "звук выключен");
    fs::remove_dir_all(dir).unwrap();
}
