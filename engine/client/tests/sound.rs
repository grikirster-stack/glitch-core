//! Звук клиента: что котик сделал, то и слышно в динамиках.
use mur_episode::{
    audio::{Speaker, Voice, BLOCK},
    Action, App,
};
use mur_glitch_core::{math::Vec2, sound::mixer::Hum};
use std::fs;

/// Самый громкий отсчёт за столько порций.
fn loudest(speaker: &mut Speaker, blocks: usize) -> u16 {
    let samples = (0..blocks).flat_map(|_| {
        let mut block = [0; BLOCK];
        assert!(speaker.fill(&mut block), "игра ещё открыта");
        block
    });
    samples.map(i16::unsigned_abs).max().unwrap()
}

/// Прожить полсекунды и сказать, какой отсчёт вышел самым громким.
fn listen(app: &mut App, speaker: &mut Speaker) -> u16 {
    let tenths = (0..5).map(|_| {
        app.advance(100);
        loudest(speaker, 9)
    });
    tenths.max().unwrap()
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

#[test]
fn a_vent_hums_until_told_to_stop() {
    let mut voice = Voice::default();
    let mut speaker = voice.speaker();
    let at = Vec2::new(500., 300.);
    voice.listen(at, 640.);
    voice.hum(vec![Hum {
        id: 1,
        at,
        volume: -14.,
    }]);
    assert!(loudest(&mut speaker, 40) > 100);
    voice.hum(Vec::new());
    loudest(&mut speaker, 2);
    assert_eq!(loudest(&mut speaker, 40), 0);
}
