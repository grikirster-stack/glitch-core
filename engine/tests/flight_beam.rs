use mur_glitch_core::flight_beam::{Layout, Panel};

const LAYOUTS: [(&str, Layout); 3] = [
    ("beam", Layout::Beam),
    ("beam_short", Layout::Short),
    ("beam_return", Layout::Return),
];

#[test]
fn all_paths_and_answers_match_godot() {
    let mut rows = include_str!("flight_beam.tsv").lines();
    for (name, layout) in LAYOUTS {
        for mask in 0..16 {
            let mut panel = Panel {
                mask,
                ..Panel::new(layout)
            };
            let path = panel
                .trace()
                .map(|(x, y)| format!("{x},{y}"))
                .collect::<Vec<_>>()
                .join(" ");
            let solved = panel.operate(4);
            let actual = format!("{name}\t{mask}\t{}\t{path}", u8::from(solved));
            let expected = rows.next().expect("В эталоне меньше 48 строк");
            assert_eq!(actual, expected, "{name}, маска {mask}");
            assert_eq!(panel.mask, mask);
            assert_eq!(panel.missed, !solved);
        }
    }
    assert_eq!(rows.next(), None, "В эталоне больше 48 строк");
}

#[test]
fn turning_a_mirror_only_changes_its_bit_and_clears_the_hint() {
    for (_, layout) in LAYOUTS {
        for mask in 0..16 {
            for button in 0..4 {
                let mut panel = Panel {
                    layout,
                    mask,
                    missed: true,
                };
                assert!(!panel.operate(button));
                assert_eq!(panel.mask, mask ^ (1 << button));
                assert!(!panel.missed);
                assert!(!panel.operate(button));
                assert_eq!(panel.mask, mask);
            }
        }
    }
}

#[test]
fn invalid_buttons_preserve_the_hint_until_the_next_move() {
    let mut panel = Panel::new(Layout::Beam);
    assert!(!panel.operate(4));
    assert!(panel.missed);
    let before = panel;
    for button in [-1, 5] {
        assert!(!panel.operate(button));
        assert_eq!(panel, before);
    }
    assert!(!panel.operate(0));
    assert!(!panel.missed);
    assert!(!panel.operate(1));
    assert!(panel.operate(4));
}
