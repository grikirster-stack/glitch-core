//! Карточка Volcano.card и первое посещение в tools/crater_goal_reference.gd.
//! При загрузке и откате кошелёк с распиской остаётся у игрока.
use mur_glitch_core::{
    catalog::Tile,
    godot::Variant,
    legacy_save::LegacySave,
    math::Vec2,
    skills::Skills,
    terrain::Biome,
    world::{Card, GameWorld, Pace, Player, Purse},
    worldgen::Cell,
};
use std::collections::BTreeSet;

const PLAYER: Player = Player {
    hotbar: 6,
    skills: Skills(0),
    auto_step: false,
};

fn main() {
    let default = concat!(env!("CARGO_MANIFEST_DIR"), "/target/crater_goal.bin");
    let path = std::env::args().nth(1).unwrap_or_else(|| default.into());
    let bytes = std::fs::read(path).expect("Сначала запустите tools/crater_goal_reference.gd");
    let dump = Variant::decode(&bytes).expect("Не удалось прочитать эталон");
    let mut seeds = BTreeSet::new();
    let mut count = 0;
    for case in dump.as_array().unwrap() {
        let seed = case.int("seed", 0);
        assert!(seeds.insert(seed), "Повтор сида {seed}");
        let mut w = GameWorld::new(seed, Biome::Hell, PLAYER);
        w.clock.day = 1;
        let purse = Purse {
            fish: Some(0),
            ..Purse::default()
        };
        w.take_purse(purse, seed);
        // На горе уже побывали два других героя. Их записи переживают и наш подъём, и откат.
        let mut before = w.save();
        before.get_mut("game").unwrap().set(
            "volcano_seen",
            Variant::Array(vec![17.into(), (seed + 20).into()]),
        );
        let purse = w.purse;
        w = GameWorld::open(
            LegacySave {
                data: before.clone(),
            },
            PLAYER,
        )
        .unwrap();
        w.take_purse(purse, seed);
        let mut cards = BTreeSet::new();
        let mut actions = BTreeSet::new();
        for (i, step) in case.list("steps").iter().enumerate() {
            let op = step.text("op", "");
            let at = format!("Сид {seed}, шаг {i}, {op}");
            actions.insert(op);
            if matches!(op, "open" | "reopen" | "rollback") {
                let data = if op == "rollback" {
                    before.clone()
                } else {
                    w.save()
                };
                let purse = std::mem::take(&mut w.purse);
                w = GameWorld::open(LegacySave { data }, PLAYER).unwrap();
                w.take_purse(purse, seed);
            } else {
                walk(&mut w, op, step);
            }
            let phase = w.eruption.phase as i64;
            assert_eq!(step.int("phase", -1), phase, "{at}, фаза");
            let alive = Variant::Bool(w.eruption.alive);
            assert_eq!(step.get("alive"), Some(&alive), "{at}, гора");
            let visited = w.volcano_visited();
            if matches!(op, "open" | "reopen" | "rollback") {
                let saved = w.save();
                let seen = saved.get("game").unwrap().list("volcano_seen");
                assert_eq!(seen, step.list("seen"), "{at}, все гости");
            }
            assert_eq!(
                step.get("visited"),
                Some(&Variant::Bool(visited)),
                "{at}, подъём"
            );
            assert_eq!(w.purse.fish, Some(step.int("fish", -1)), "{at}, рыбки");
            let card = w.volcano_card();
            if card.is_some() {
                cards.insert(phase);
            }
            check(card, step.get("card").unwrap(), &at);
            match op {
                "early" => assert!(!visited && w.purse.fish == Some(0), "{at}"),
                "edge" | "back" | "open" | "again" | "reopen" => {
                    assert!(visited && w.purse.fish == Some(5), "{at}");
                }
                "rollback" => assert!(!visited && w.purse.fish == Some(5), "{at}"),
                "broken" => assert!(!visited && !w.eruption.alive, "{at}"),
                _ => {}
            }
            count += 1;
        }
        assert_eq!(
            cards,
            BTreeSet::from([0, 1, 2]),
            "Сид {seed}, фазы карточки"
        );
        for op in [
            "workshop", "early", "edge", "back", "open", "rollback", "again", "reopen", "broken",
        ] {
            assert!(actions.contains(op), "Сид {seed}, нет шага {op}");
        }
        assert_eq!(w.purse.paid.get(&format!("volcano_{seed}_0")), Some(&1));
    }
    assert!(seeds.len() >= 2, "Мало вулканов");
    println!(
        "Карточки и награды за подъём совпали — сидов {}, шагов {count}",
        seeds.len()
    );
}

fn walk(w: &mut GameWorld, op: &str, step: &Variant) {
    let v = w.land.volcano.unwrap();
    w.clock.pace = if op == "workshop" {
        Pace::Workshop
    } else {
        Pace::Game
    };
    match op {
        "blast" => w.volcano_blast(Cell { x: v.x, y: v.peak }, 4, false),
        "broken" => {
            for x in v.x - 12..=v.x + 12 {
                for y in v.peak..v.peak + 9 {
                    w.set_tile(x, y, Tile::AIR.0);
                }
            }
        }
        "walk" | "workshop" | "early" | "edge" | "back" | "again" => {}
        _ => panic!("Неизвестный шаг {op}"),
    }
    let Some(&Variant::Vector2([x, y])) = step.get("at") else {
        panic!("Нет места героя");
    };
    w.hero.teleport(Vec2 { x, y });
    w.step_volcano(step.get("dt").unwrap().as_float().unwrap(), false);
}

fn check(card: Option<Card>, saved: &Variant, at: &str) {
    let fields = saved.as_dictionary().unwrap();
    let Some(card) = card else {
        assert!(fields.0.is_empty(), "{at}, пропала карточка {saved:?}");
        return;
    };
    for (key, value) in [
        ("text", Variant::String(card.text)),
        ("title", Variant::String(card.title)),
        ("detail", Variant::String(card.detail)),
        ("icon", card.icon.0.into()),
        ("have", card.have.into()),
        ("need", card.need.into()),
        ("at", card.at.unwrap().into()),
    ] {
        assert_eq!(fields.get(key), Some(&value), "{at}, {key}");
    }
}
