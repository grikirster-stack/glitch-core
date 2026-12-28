use super::*;
use mur_glitch_core::{
    catalog::balance::NIGHT_END,
    world::recap::{Marks, Report},
};

#[test]
fn dawn_in_an_open_world_and_a_pause_do_not_spend_the_reading_time_twice() {
    let mut scene = terrace();
    scene.world.take_purse(
        Purse {
            fish: Some(0),
            ..Default::default()
        },
        42,
    );
    scene.world.clock.time = NIGHT_END - 0.000001;
    let day = scene.world.clock.day;
    scene.step(|_| false, Press::default());
    let report = scene.world.day_report().unwrap();
    assert_eq!(report.day, day);
    assert!(scene
        .notes
        .notes()
        .iter()
        .any(|note| note.text == format!("День {}. Тени стали хитрее.", day + 1)));
    assert_eq!((report.bonus, report.counts.fish), (3, 3));
    assert_eq!(scene.world.purse.fish, Some(3));
    assert!(scene.recap_area().is_some());
    scene.age_recap(8.);
    scene.open_pause();
    assert!(scene.recap_area().is_none());
    scene.age_recap(30.);
    scene.step_back();
    assert!(scene.recap_area().is_some());
    scene.age_recap(4.);
    assert!(scene.recap_area().is_none());
    assert_eq!(scene.world.purse.fish, Some(3));
}

#[test]
fn the_close_button_and_the_whole_sheet_keep_taps_out_of_the_world() {
    let mut scene = terrace();
    let report = Report {
        day: 12,
        bonus: 3,
        counts: Marks {
            fish: 55,
            mined: 148,
            ore: 33,
            placed: 22,
            kills: 5,
            crafted: 23,
            explored: 4900,
        },
    };
    for (device, size, insets) in [
        (Device::Keys, (640, 360), [0; 4]),
        (Device::Touch, (800, 360), [42, 0, 20, 7]),
        (Device::Touch, (640, 640), [0, 38, 0, 23]),
    ] {
        scene.fit(
            Frame {
                size,
                insets,
                ..STAGE
            },
            device,
        );
        scene.recap.begin(report, -19);
        let area @ [x, y, w, h] = scene.recap_area().unwrap();
        assert!(x >= insets[0] && y >= insets[1] && x + w <= size.0 - insets[2]);
        assert!(y + h <= size.1 / 2 - 22, "{area:?}");
        assert!(scene
            .panels()
            .iter()
            .all(|other| !now::crosses(area, *other)));
        assert!(!scene.press_recap((x, y + h + 1), true));
        assert!(scene.press_recap((x + 4, y + 12), true));
        assert!(scene.press_recap((x + w - 16, y + 16), false));
        assert!(scene.recap_area().is_some());
        assert!(scene.press_recap((x + w - 16, y + 16), true));
        assert!(scene.recap_area().is_none());
    }
}
