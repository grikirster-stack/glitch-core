//! Профиль и баланс после каждого вызова из tools/atelier_shop_reference.gd.
use mur_glitch_core::{
    atelier::{
        shop::{shine_of_color, shine_price, Purchase},
        Atelier,
    },
    godot::{ConfigFile, Variant},
};

fn colors(shine: u8) -> i64 {
    (1..=15)
        .filter(|&c| shine & (1 << (shine_of_color(c) - 1)) != 0)
        .map(|c| 1_i64 << c)
        .sum()
}

fn main() {
    let path = std::env::args()
        .nth(1)
        .unwrap_or_else(|| format!("{}/target/atelier_shop.bin", env!("CARGO_MANIFEST_DIR")));
    let data = Variant::decode(&std::fs::read(path).unwrap()).unwrap();
    let groups: Vec<_> = (0..16)
        .map(|c| Variant::Int(i64::from(shine_of_color(c))))
        .collect();
    assert_eq!(groups, data.list("shine_of_color"));
    let all: i64 = (0..5).map(|n| shine_price((1 << n) - 1)).sum();
    assert_eq!(all, data.int("shine_price_all", -1));
    let cases = data.list("cases");
    assert!(!cases.is_empty());
    let mut count = 0;
    let mut purchases = 0;
    for case in cases {
        let initial = case.get("initial").unwrap();
        let mut cfg = ConfigFile::default();
        for (k, v) in &initial.as_dictionary().unwrap().0 {
            let key = k.as_str().unwrap();
            if key != "fish" {
                cfg.set("atelier", key, v.clone());
            }
        }
        let mut state = Atelier::read(&cfg);
        let mut shine = initial.int("shine", 0) as u8 & 31;
        let mut fish = initial.int("fish", 0);
        let steps = case.list("steps");
        assert!(!steps.is_empty());
        for step in steps {
            let op = step.list("op");
            let what = match op[0].as_str().unwrap() {
                "outfit" => Purchase::Outfit,
                "spool" => Purchase::Spool,
                "shine" => Purchase::Shine(op[1].as_int().unwrap().try_into().unwrap()),
                _ => panic!("Неизвестный шаг {op:?}"),
            };
            let result = state.buy(what, &mut shine, &mut fish);
            count += 1;
            purchases += usize::from(result.is_ok());
            assert_eq!(
                result.err().unwrap_or_default(),
                step.text("note", "?"),
                "шаг {count}"
            );
            for (field, got) in [
                ("fish", fish),
                ("spools", state.spools()),
                ("price", state.spool_price()),
                ("total", state.threads()),
                ("cap", state.cap()),
                ("outfits", state.outfits() as i64),
                ("outfit", state.outfit() as i64),
                ("outfit_price", state.outfit_price()),
                ("shine", i64::from(shine)),
                ("shine_price", shine_price(shine)),
                ("shiny_colors", colors(shine)),
            ] {
                assert_eq!(got, step.int(field, -1), "шаг {count} {field}");
            }
            assert_eq!(state.threads() < state.cap(), step.flag("can_buy", false));
            state.write(&mut cfg);
            assert_eq!(cfg.get("atelier", "wardrobe"), step.get("wardrobe"));
        }
    }
    println!(
        "Профилей {}, шагов {count}, покупок {purchases}, отказов {}",
        cases.len(),
        count - purchases
    );
}
