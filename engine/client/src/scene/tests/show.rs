use super::*;
use mur_glitch_core::atelier::show;
use std::fs;
use std::hash::{BuildHasher, RandomState};

fn step(scene: &mut Scene, npc: usize) {
    for _ in 0..20 {
        scene.world.hero.position = scene.world.villagers[npc].body.at.offset(-26., 0.);
        scene.world.hero.velocity = Vec2::default();
        scene.step(|_| false, Press::default());
    }
}

#[test]
fn villagers_look_at_the_chest_once_a_day_and_the_praise_stays_local() {
    let mut scene = terrace();
    scene.hat_patch = Some([4; 32]);
    step(&mut scene, 0);
    let npc = |s: &Scene| s.world.villagers[0].body.speech.is_some();
    assert!(!npc(&scene));
    let mut cells = [0; 56];
    cells[..5].fill(4);
    scene.chest_patch = Some(cells);
    step(&mut scene, 0);
    assert!(scene
        .show
        .speech(0, &scene.world.villagers[0].body)
        .is_none());
    cells[5] = 4;
    scene.chest_patch = Some(cells);
    step(&mut scene, 0);
    assert_eq!(
        scene
            .show
            .speech(0, &scene.world.villagers[0].body)
            .unwrap()
            .text,
        show::praise(0)
    );
    assert!(!npc(&scene));
    assert_eq!(scene.notes.notes().last().unwrap().ink, Some(0xffd9f2));
    scene.arrive();
    step(&mut scene, 0);
    assert!(scene
        .show
        .speech(0, &scene.world.villagers[0].body)
        .is_none());
    scene.world.clock.day += 1;
    step(&mut scene, 0);
    assert!(scene
        .show
        .speech(0, &scene.world.villagers[0].body)
        .is_some());
}

#[test]
fn the_final_viewer_opens_a_pattern_once_and_a_locked_file_can_be_retried() {
    let dir = std::env::temp_dir().join(format!(
        "mur-show-day-{:016x}",
        RandomState::new().hash_one(std::process::id())
    ));
    let mut app = App::open(&dir).unwrap();
    let mut scene = terrace();
    scene.chest_patch = Some([5; 56]);
    let own = dir.join("worlds");
    let file = own.join("show.cfg");
    fs::create_dir_all(&file).unwrap();
    step(&mut scene, 0);
    app.finish_show(&mut scene);
    assert_eq!(app.pending_show.thanks, 1);
    fs::remove_dir(&file).unwrap();
    app.retry_show();
    assert_eq!(app.pending_show.thanks, 0);
    let viewers = scene.world.villagers.len();
    let fanfares = |s: &Scene| {
        s.cues
            .iter()
            .filter(|cue| cue.sound == Sound::Fanfare)
            .count()
    };
    for day in 1..=2 {
        scene.world.clock.day = day;
        scene.cues.clear();
        for npc in 0..viewers {
            step(&mut scene, npc);
            app.finish_show(&mut scene);
        }
        let (_, score, _) = worlds::atelier::for_editor(&own, None).unwrap();
        assert_eq!(score.thanks, day * viewers as i64);
        assert_eq!(score.guides.biomes().collect::<Vec<_>>(), ["meadow"]);
        assert_eq!(fanfares(&scene), usize::from(day == 1));
        assert_eq!(scene.notes.notes().last().unwrap().ink, Some(0xffe699));
    }
    fs::remove_dir_all(dir).unwrap();
}
