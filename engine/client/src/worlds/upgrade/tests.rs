use super::*;
use crate::{
    screen::Device,
    worlds::{self, Wallet},
};
use mur_glitch_core::{campaign::Chapter, godot::Variant};
use std::hash::{BuildHasher, RandomState};

const WORLD: &[u8] = include_bytes!("../../../../../tools/fixtures/saves/v0.93.4.sav");
const OLD: &[u8] = include_bytes!("../../../../../tools/fixtures/saves/v0.60.0.sav");
const CAT: &str = r#"[profile]
uid=253
nick="Василиса"
cats=1
look=8
[skills]
levels=9
[wallet]
fish=125
map_7=31
[paid]
dawn_7_0=10
[shop]
owned=PackedStringArray("amber")
[campaign]
done=PackedStringArray("postcard")
stars={"postcard": 3}
[atelier]
light=4
[ui]
language="en"
"#;

fn files() -> PathBuf {
    let n = RandomState::new().hash_one(std::process::id());
    let root = std::env::temp_dir().join(format!("mur-upgrade-{n:016x}"));
    fs::create_dir(&root).unwrap();
    root
}

#[test]
fn the_upgrade_keeps_worlds_parks_stars_and_the_time_away() {
    let dir = files();
    let own = dir.join("worlds");
    fs::write(dir.join("save_1.sav"), WORLD).unwrap();
    fs::write(dir.join("save_1@snow.sav"), OLD).unwrap();
    fs::write(dir.join("save_s_Сад.sav"), OLD).unwrap();
    fs::write(dir.join("save_2~t12.sav"), WORLD).unwrap();
    fs::write(dir.join("save_3.sav.tmp"), b"GCSV").unwrap();
    fs::write(dir.join("save_1@city.sav.tmp"), b"GCSV").unwrap();
    fs::write(
        dir.join("saves.cfg"),
        "[saves]\nfav=PackedStringArray(\"1\")\n",
    )
    .unwrap();
    let stamp = dir
        .join("save_1.sav")
        .metadata()
        .unwrap()
        .modified()
        .unwrap();
    prepare(&dir).unwrap();
    let mut list = worlds::list(&own, None);
    list.sort();
    let first = own.join("1.mgw");
    assert_eq!(list, [first.clone(), own.join("s_Сад.mgw")]);
    let saved = save::decode(&fs::read(&first).unwrap()).unwrap();
    let parks = saved.data.get("parks").unwrap();
    assert_eq!(parks.get("snow").and_then(Variant::as_bytes), Some(OLD));
    assert_eq!(first.metadata().unwrap().modified().unwrap(), stamp);
    assert!(Favorites::read(&own, None).has(&first));
    let player = worlds::player(&start(&dir).unwrap().profile, Device::Touch);
    worlds::open(&first, player).unwrap();
    fs::remove_file(&first).unwrap();
    prepare(&dir).unwrap();
    assert!(!first.exists());
    assert_eq!(fs::read(dir.join("save_1.sav")).unwrap(), WORLD);
    assert_eq!(fs::read(dir.join("save_1@snow.sav")).unwrap(), OLD);
    fs::remove_dir_all(dir).unwrap();
}

#[test]
fn one_wallet_after_a_purchase_and_two_restarts() {
    let dir = files();
    fs::write(dir.join("profile.cfg"), CAT).unwrap();
    prepare(&dir).unwrap();
    let app = start(&dir).unwrap();
    let cat = &app.profile;
    assert_eq!(cat.nick.as_deref(), Some("Василиса"));
    assert_eq!(
        (cat.uid, cat.skills, cat.light_threads, cat.look),
        (253, 9, 4, 8)
    );
    assert_eq!(cat.owned, ["amber"]);
    assert_eq!(cat.language, "en");
    assert!(cat.has_passed(Chapter::Postcard));
    assert_eq!(cat.laurels()[0], 3);
    let mut wallet = Wallet::default();
    let mut purse = wallet.open(&app.worlds, cat);
    assert_eq!(purse.fish, Some(125));
    assert_eq!(purse.maps["map_7"], 31);
    assert_eq!(purse.paid["dawn_7_0"], 10);
    purse.fish = Some(115);
    purse.paid.insert("dawn_7_0".into(), 11);
    wallet.save(&app.worlds, cat, &purse).unwrap();
    worlds::set(&app.worlds, "profile", "nick", "Вася".into()).unwrap();
    for _ in 0..2 {
        prepare(&dir).unwrap();
        let again = start(&dir).unwrap();
        assert_eq!(again.profile.nick.as_deref(), Some("Вася"));
        assert_eq!(worlds::purse(&again.worlds, &again.profile), purse);
    }
    assert_eq!(fs::read_to_string(dir.join("profile.cfg")).unwrap(), CAT);
    // Основа кошелька испортилась или пропала — берём её заново, и рыбки сходятся.
    let copy = base(&app.worlds).join("profile.cfg");
    for damage in [Some(&b""[..]), Some(b"[wallet]\nfish=1"), None] {
        fs::remove_file(&copy).unwrap();
        if let Some(bytes) = damage {
            fs::write(&copy, bytes).unwrap();
        }
        prepare(&dir).unwrap();
        assert_eq!(fs::read_to_string(&copy).unwrap(), CAT);
        let again = start(&dir).unwrap();
        assert_eq!(worlds::purse(&again.worlds, &again.profile), purse);
    }
    // Нет уже и профиля старой игры — играем с тем, что есть.
    fs::remove_file(dir.join("profile.cfg")).unwrap();
    prepare(&dir).unwrap();
    assert_eq!(fs::read_to_string(&copy).unwrap(), CAT);
    fs::remove_dir_all(dir).unwrap();
}

#[test]
fn retry_does_not_publish_a_half_import_or_overwrite_an_existing_folder() {
    let dir = files();
    let own = dir.join("worlds");
    fs::write(dir.join("save_1.sav"), WORLD).unwrap();
    // Копию положить некуда: на этом месте чужой файл.
    fs::write(dir.join(STAGE), b"").unwrap();
    assert!(prepare(&dir).is_err());
    assert!(!own.exists());
    fs::remove_file(dir.join(STAGE)).unwrap();
    fs::write(dir.join("profile.cfg"), "[profile]\nlook=\"").unwrap();
    fs::write(dir.join("profile.cfg.tmp"), CAT).unwrap();
    fs::create_dir(dir.join(STAGE)).unwrap();
    fs::write(dir.join(STAGE).join("partial"), b"broken").unwrap();
    prepare(&dir).unwrap();
    assert_eq!(start(&dir).unwrap().profile.fish, 125);
    assert!(!own.join("partial").exists());
    assert!(own.join("1.mgw").is_file());
    assert!(dir.join("profile.cfg.tmp").is_file());
    fs::remove_file(own.join(MARK)).unwrap();
    assert!(prepare(&dir).is_err());
    assert!(own.join("1.mgw").is_file());
    fs::remove_dir_all(dir).unwrap();
}

#[test]
fn a_damaged_file_does_not_lock_the_player_out() {
    let dir = files();
    let own = dir.join("worlds");
    // Целый мир, мир с битым краем, битый мир с целым черновиком и мир, от которого ничего не осталось.
    fs::write(dir.join("save_1.sav"), WORLD).unwrap();
    fs::write(dir.join("save_2.sav"), WORLD).unwrap();
    fs::write(dir.join("save_2@snow.sav"), b"GCSV").unwrap();
    fs::write(dir.join("save_2@city.sav"), OLD).unwrap();
    fs::write(dir.join("save_3.sav"), b"GCSV").unwrap();
    fs::write(dir.join("save_3.sav.tmp"), WORLD).unwrap();
    fs::write(dir.join("save_s_Сад.sav"), &WORLD[..WORLD.len() / 2]).unwrap();
    fs::write(dir.join("auto_s_Сад.d1.gcpk"), b"GCPK").unwrap();
    fs::write(dir.join("sketches.cfg"), b"[").unwrap();
    // Профиль оборвался посреди строки: имя уцелело, рыбки — нет.
    let torn = CAT.split("fish=").next().unwrap().to_owned() + "fi";
    fs::write(dir.join("profile.cfg"), &torn).unwrap();

    for _ in 0..2 {
        prepare(&dir).unwrap();
        let mut app = start(&dir).unwrap();
        assert_eq!(app.profile.nick.as_deref(), Some("Василиса"));
        assert_eq!(app.profile.fish, 0);
        assert_eq!(app.own.len(), 4);
        let player = worlds::player(&app.profile, Device::Touch);
        for slot in ["1", "2", "3"] {
            worlds::open(&own.join(slot).with_extension("mgw"), player).unwrap();
        }
        // Битый мир стоит в атласе и говорит, что с ним. Играть он не мешает.
        let lost = base(&own).join("save_s_Сад.sav");
        assert!(app.own.contains(&lost));
        assert_eq!(worlds::open(&lost, player).err(), Some("Файл повреждён"));
        app.key(crate::Action::Enter, true);
        assert!(app.summary().contains("world="), "{}", app.summary());
    }
    let second = save::decode(&fs::read(own.join("2.mgw")).unwrap()).unwrap();
    let parks = second.data.get("parks").unwrap();
    assert!(parks.get("snow").is_none());
    assert_eq!(parks.get("city").and_then(Variant::as_bytes), Some(OLD));
    // Исходники целы: чего не прочли сегодня, прочтёт следующая версия.
    assert_eq!(fs::read_to_string(dir.join("profile.cfg")).unwrap(), torn);
    assert_eq!(fs::read(dir.join("save_2@snow.sav")).unwrap(), b"GCSV");
    fs::remove_dir_all(dir).unwrap();
}

/// Экран видят один раз, на языке старой игры, и слова в нём помещаются.
#[test]
fn the_player_reads_about_the_move_once_and_in_his_language() {
    let dir = files();
    assert!(!is_ahead(&dir), "новому игроку переезжать неоткуда");
    fs::write(dir.join("profile.cfg"), CAT).unwrap();
    assert!(is_ahead(&dir));
    assert_eq!(language(&dir), Lang::from_code("en"));
    prepare(&dir).unwrap();
    assert!(!is_ahead(&dir), "переехали");
    assert_eq!(start(&dir).unwrap().profile.language, "en");
    fs::remove_dir_all(dir).unwrap();

    let dir = files();
    fs::write(dir.join("save_1.sav"), WORLD).unwrap();
    assert!(is_ahead(&dir), "миры без профиля");
    assert_eq!(language(&dir), Lang::default());
    fs::remove_dir_all(dir).unwrap();

    for code in ["ru", "en", "es", "pt", "id", "tr"] {
        let lang = Lang::from_code(code);
        for failed in [false, true] {
            for ((key, size), most) in words(failed)
                .into_iter()
                .zip([3, 2, 2, 2])
                .zip([620, 500, 500, 620])
            {
                let words = lang.text(key);
                assert!(code == "ru" || words != key, "{code}: {key}");
                assert!(crate::text::width(words, size) <= most, "{code}: {words}");
            }
        }
    }
}

#[test]
fn the_upgrade_screen_uses_the_menu_palette() {
    let mut image = vec![0; 640 * 360];
    for failed in [false, true] {
        notice(&mut image, Lang::default(), failed);
        for color in [
            crate::title::BACKGROUND,
            crate::title::BORDER,
            crate::title::MINT,
            crate::title::GOLD,
        ] {
            assert!(image.contains(&(color | 0xff000000)));
        }
    }
}

#[test]
fn the_complete_godot_profile_survives_the_switch() {
    // Настоящий ConfigFile из tools/save_reference.gd, включая сложные типы.
    let bytes = include_bytes!("../../../../tests/profile.cfg");
    let config = ConfigFile::parse(bytes).unwrap();
    let dir = files();
    fs::write(dir.join("profile.cfg"), bytes).unwrap();
    prepare(&dir).unwrap();
    let app = start(&dir).unwrap();
    assert_eq!(
        app.profile,
        mur_glitch_core::profile::Profile::read(&config)
    );
    assert_eq!(
        fs::read(base(&app.worlds).join("profile.cfg")).unwrap(),
        bytes
    );
    fs::remove_dir_all(dir).unwrap();
}
