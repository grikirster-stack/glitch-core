use mur_glitch_core::{
    atelier::{
        Atelier,
        Canvas::{Chest, Hat},
    },
    godot::{ConfigFile, Variant},
};

fn open(text: &str) -> Atelier {
    Atelier::read(&ConfigFile::parse(format!("[atelier]\n{text}").as_bytes()).unwrap())
}

#[test]
fn the_gift_is_shared_by_the_hat_and_all_three_outfits() {
    let mut shop = open("outfits=3");
    assert_eq!(shop.threads(), 8);
    for slot in 0..3 {
        shop.wear(slot);
        assert!(shop.paint(Chest, slot, 4).unwrap());
    }
    for i in 0..5 {
        assert!(shop.paint(Hat, i, 15).unwrap());
    }
    assert_eq!((shop.here(Chest), shop.here(Hat), shop.free()), (1, 5, 0));
    assert_eq!(
        shop.paint(Chest, 1, 4),
        Err("Нитки кончились: нужна катушка")
    );
    assert_eq!(shop.paint(Chest, 2, 4), Ok(false));
    assert_eq!(shop.paint(Chest, 2, 1), Ok(true));
    assert!(shop.paint(Hat, 0, 0).unwrap());
    assert!(shop.paint(Chest, 55, 7).unwrap());
    assert!(!shop.wear(3));
    shop.clear(Chest);
    assert_eq!(shop.free(), 2);
    assert_eq!(shop.hat()[4], 15);
    assert!(shop.wear(1));
    assert_eq!(shop.chest()[1], 4);
    assert_eq!(
        shop,
        Atelier::read(&ConfigFile::parse(shop.text().as_bytes()).unwrap())
    );
}

#[test]
fn the_worn_slot_follows_chest_even_after_erasing_it_in_an_older_version() {
    let mut shop = open(&format!(
        "outfits=2\noutfit=1\nwardrobe=[\"{}\",\"{}\"]\nchest=\"\"\nhat=\"bad\"",
        "A".repeat(56),
        "1".repeat(56)
    ));
    assert_eq!(shop.chest(), &[0; 56]);
    assert_eq!(shop.free(), 0);
    assert!(shop.wear(0));
    assert_eq!(shop.chest(), &[10; 56]);
    assert!(shop.paint(Chest, 0, 9).unwrap());
    assert_eq!(shop.paint(Chest, 56, 1), Err("Мимо холста"));
    assert_eq!(shop.paint(Hat, 32, 1), Err("Мимо холста"));
    assert_eq!(shop.paint(Hat, 31, 16), Err("Мимо холста"));
    shop.clear(Chest);
    assert_eq!(shop.free(), 8);
}

#[test]
fn later_unlocks_add_new_slots_without_replacing_a_drawing() {
    let mut own = open("outfits=true\nspools=1.5");
    assert_eq!((own.outfits(), own.spools()), (1, 0));
    own.paint(Chest, 0, 5).unwrap();
    own.paint(Hat, 11, 7).unwrap();
    let old = open(&format!(
        "outfits=4\noutfit=8\nspools=9\nchest=\"{}\"",
        "e".repeat(56)
    ));
    own.keep_unlocks(&old);
    assert_eq!((own.outfits(), own.outfit(), own.threads()), (3, 0, 80));
    assert_eq!(own.chest()[0], 5);
    assert!(own.wear(2));
    assert_eq!(own.chest(), &[14; 56]);
    assert_eq!(own.hat()[11], 7);
    let mut cfg = ConfigFile::default();
    cfg.set("atelier", "light", Variant::Int(123));
    own.write(&mut cfg);
    assert_eq!(cfg.get("atelier", "light"), Some(&Variant::Int(123)));
    assert_eq!(Atelier::read(&cfg), own);
}
