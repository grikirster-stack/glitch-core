//! Склянки на крыльце и возвращение Пушка по tools/yard_spell_reference.gd.
use mur_glitch_core::{
    beast::Beast,
    body::center,
    catalog::Form,
    godot::Variant,
    math::Vec2,
    skills::Skills,
    terrain::Biome,
    world::{GameWorld, Player},
    yard,
};

const PLAYER: Player = Player {
    hotbar: 6,
    skills: Skills(0),
    auto_step: false,
};

// Номера зелий PotionMix, начиная с единицы.
const FORMS: [Form; 8] = [
    Form::Mouse,
    Form::Salamander,
    Form::Penguin,
    Form::Mole,
    Form::Snail,
    Form::Ball,
    Form::Squirrel,
    Form::Lizard,
];

fn main() {
    let default = concat!(env!("CARGO_MANIFEST_DIR"), "/target/yard_spell.bin");
    let path = std::env::args().nth(1).unwrap_or_else(|| default.into());
    let bytes = std::fs::read(path).expect("Сначала запустите tools/yard_spell_reference.gd");
    let data = Variant::decode(&bytes).expect("Не удалось прочитать эталон");
    let steps = data.as_array().unwrap();
    let Some(&Variant::Vector2i([x, y])) = steps.first().and_then(|s| s.get("camp")) else {
        panic!("Нет лагеря");
    };
    // У настоящего двора крыльцо на том же месте относительно лагеря.
    let mut w = GameWorld::new(31337, Biome::Meadow, PLAYER);
    let camp = w.land.camp;
    let shift = center((camp.x, camp.y)) - center((x, y));
    let mut used = [false; FORMS.len()];
    let (mut frames, mut flasks, mut hits, mut mixes, mut talks) = (0, 0, 0, 0, 0);
    let (mut hidden_end, mut visible_end) = (false, false);
    for (i, step) in steps.iter().enumerate() {
        let (name, args) = step.list("op").split_first().unwrap();
        let op = name.as_str().unwrap();
        let at = format!("Шаг {i}, {op} {args:?}");
        let (mut aimed, mut hit) = (false, 0);
        match (op, args) {
            ("tick", [Variant::Int(n), Variant::Bool(stands), hero]) => {
                w.land.has_yard = *stands;
                w.hero.position = point(hero) + shift;
                let was = w.neighbour.spell.is_some();
                for _ in 0..*n {
                    w.move_neighbour();
                }
                frames += *n;
                if was && w.neighbour.spell.is_none() {
                    hidden_end |= !*stands;
                    visible_end |= *stands;
                }
            }
            ("splash", [p, Variant::Int(kind), Variant::Int(flask)]) => {
                let p = point(p) + shift;
                let index = (*kind - 1) as usize;
                used[index] = true;
                aimed = w.is_cat_aimed(p);
                hit = w.bewitch(p, FORMS[index], (*flask).try_into().unwrap());
                flasks += 1;
                hits += hit;
                if hit == 1 && w.neighbour.spell.is_some_and(|s| s.head.is_some()) {
                    mixes += 1;
                }
            }
            ("say", [text]) => {
                assert!(w.neighbour.spell.is_some(), "{at}");
                let expected = text.as_str().unwrap();
                assert_eq!(w.press_neighbour().as_deref(), Some(expected), "{at}");
                talks += 1;
            }
            _ => panic!("Неизвестное действие, {at}"),
        }
        let n = &w.neighbour;
        for (key, value) in [
            ("camp", Variant::Vector2i([x, y])),
            ("pos", (n.pos - shift).into()),
            ("visible", yard::visible(&w).into()),
            ("awake", n.awake.into()),
            ("facing", n.facing.into()),
            ("show_name", n.show_name.into()),
            ("say", n.say.as_str().into()),
            ("aimed", aimed.into()),
            ("hit", Variant::Int(hit as i64)),
        ] {
            assert_eq!(step.get(key), Some(&value), "{at}, {key}");
        }
        for (key, value) in [("breath", n.breath), ("say_t", n.say_t)] {
            let expected = step.float(key, f64::NAN);
            assert!(
                (value - expected).abs() < 1e-12,
                "{at}, {key} — {value} вместо {expected}"
            );
        }
        check_spell(&w, step, &at);
    }
    assert!(used.into_iter().all(|v| v), "Нужны все восемь зелий");
    assert_eq!((flasks, hits, mixes, talks), (17, 12, 7, 1));
    assert!(hidden_end && visible_end && w.neighbour.spell.is_none());
    println!("Чары на Пушке совпали — кадров {frames}, склянок {flasks}, попаданий {hits}, смесей {mixes}");
}

fn check_spell(w: &GameWorld, step: &Variant, at: &str) {
    let Some(Variant::PackedFloat64Array(expected)) = step.get("spell") else {
        panic!("{at}, нет чисел чар");
    };
    let n = &w.neighbour;
    let doll = if let Some(spell) = n.spell {
        let numbers = spell.numbers();
        assert_eq!(numbers.len(), expected.len(), "{at}, длина чар");
        for (j, (a, b)) in numbers.into_iter().zip(expected).enumerate() {
            assert!((a - *b).abs() < 1e-12, "{at}, spell[{j}] — {a} вместо {b}");
        }
        let (beast, pos) = Beast::enchanted(spell, Vec2::default(), n.facing, 0., n.breath);
        // Мигать котиком можно перед концом чар, но не сразу после попадания.
        if step.int("hit", 0) > 0 {
            assert!(beast.is_some(), "{at}, нет зверька после попадания");
        }
        if let Some(b) = beast {
            assert_eq!((b.body, b.head), (spell.body, spell.head), "{at}");
            assert_eq!(
                (b.facing, b.walk, b.breath),
                (n.facing, None, n.breath),
                "{at}"
            );
        }
        pos
    } else {
        assert!(expected.is_empty(), "{at}, чары пропали раньше времени");
        Vec2::default()
    };
    assert_eq!(doll, point(step.get("doll").unwrap()), "{at}, кукла");
}

fn point(v: &Variant) -> Vec2 {
    let &Variant::Vector2([x, y]) = v else {
        panic!("Не точка: {v:?}");
    };
    Vec2 { x, y }
}
