use mur_glitch_core::fog::{radius_at, Fog, Player, Rect, Sight};
use mur_glitch_core::terrain::{HEIGHT, WIDTH};

const EYES: u32 = 1 << 5;

#[test]
fn depth_uses_nearest_column_and_night_eyes_only_underground() {
    let mut surface = [40; WIDTH];
    surface[0] = 30;
    surface[WIDTH - 1] = 50;
    let map = Some(&surface);
    assert_eq!(radius_at(None, (1, 150), EYES), 16);
    assert_eq!(radius_at(map, (1, 43), EYES), 16);
    assert_eq!(radius_at(map, (1, 44), 1), 8);
    assert_eq!(radius_at(map, (1, 44), EYES | 1), 12);
    assert_eq!(radius_at(map, (-1, 34), 0), 8);
    assert_eq!(radius_at(map, (WIDTH as i32, 53), 0), 16);
}

#[test]
fn clipped_circle_reports_only_new_cells_in_row_order() {
    let mut fog = Fog::new();
    assert_eq!(fog.mask().len(), WIDTH * HEIGHT);
    let w = WIDTH as u32;
    let change = fog.reveal_around((0, 0), 2).unwrap();
    assert_eq!(
        change.indices,
        &[0, 1, 2, w, w + 1, w + 2, 2 * w, 2 * w + 1]
    );
    assert!(!fog.is_explored((-1, 1)));
    assert!(fog.reveal_around((0, 0), 2).is_none());
    let change = fog.reveal_around((1, 0), 2).unwrap();
    assert_eq!(change.indices, &[3, w + 3, 2 * w + 2]);
    assert_eq!(
        change.rect,
        Rect {
            x: 2,
            y: 0,
            width: 2,
            height: 3
        }
    );
    assert_eq!(fog.total(), 11);
}

#[test]
fn beacon_preserves_list_order_and_skips_duplicates_and_invalid_cells() {
    let mut fog = Fog::new();
    let cells = [(5, 1), (-1, 1), (5, 1), (WIDTH as i32, 0), (3, 0)];
    let change = fog.reveal_cells(&cells).unwrap();
    assert_eq!(change.indices, &[WIDTH as u32 + 5, 3]);
    assert!(fog.reveal_cells(&[]).is_none());
    assert!(fog.reveal_cells(&cells).is_none());
    assert_eq!(fog.total(), 2);
}

#[test]
fn flashlight_includes_origin_and_clips_by_angle_and_rounded_reach() {
    let mut fog = Fog::new();
    fog.reveal_cone((40, 100), 0).unwrap();
    for cell in [(40, 100), (50, 95), (54, 103)] {
        assert!(fog.is_explored(cell), "{cell:?}");
    }
    for cell in [(39, 100), (50, 94), (54, 104), (55, 100)] {
        assert!(!fog.is_explored(cell), "{cell:?}");
    }
}

#[test]
fn players_share_the_map_but_track_movement_and_turns_separately() {
    let mut fog = Fog::new();
    let surface = [40; WIDTH];
    let mut first = Sight::default();
    let mut second = Sight::default();
    let mut step = |sight: &mut Sight, x, facing, perks| {
        let player = Player {
            cell: (x, 100),
            perks,
            flashlight: true,
            facing,
        };
        let mut events = Vec::new();
        sight.tick(&mut fog, Some(&surface), player, |change| {
            events.push(change.rect);
        });
        events
    };
    // Сначала открывается луч, затем оставшаяся часть круга.
    let start = step(&mut first, 40, 1, 0);
    assert_eq!(start.len(), 2);
    assert_eq!(start[0].x, 40);
    assert_eq!(start[1].x, 32);
    assert!(step(&mut first, 40, 1, EYES).is_empty());
    let turn = step(&mut first, 40, -1, EYES);
    assert_eq!(turn.len(), 1);
    assert_eq!(turn[0].x, 26);
    // У второго героя это первый шаг, и «Ночные глаза» расширяют круг.
    let extra = step(&mut second, 40, -1, EYES);
    assert_eq!(extra.len(), 1);
    assert_eq!(extra[0].y, 88);
    assert!(fog.is_explored((26, 100)));
    assert!(fog.is_explored((54, 100)));
}
