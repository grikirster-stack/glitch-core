//! Проверка файла мира для его автора (docs/world-packs.md): об ошибке он узнаёт словами — где она и что там должно быть.
use mur_glitch_core::{
    godot::{Dictionary, Variant},
    skills::Skills,
    world::{Player, Review, WorldFile},
};

const PLAYER: Player = Player {
    hotbar: 10,
    skills: Skills(0),
    auto_step: false,
};

const OURS: [(&str, &str); 6] = [
    ("Мурград", include_str!("../../worlds/murgrad.json")),
    (
        "Резиновый лес",
        include_str!("../../worlds/rubber_forest.json"),
    ),
    (
        "Заводной двор",
        include_str!("../../worlds/clockwork_yard.json"),
    ),
    (
        "Поляна соседа",
        include_str!("../../worlds/keeper_glade.json"),
    ),
    ("Космосклон", include_str!("../../worlds/kosmosklon.json")),
    (
        "Звёздный сад",
        include_str!("../../worlds/star_garden.json"),
    ),
];

/// Отзыв о файле, в котором кроме названия есть только это.
fn review(part: &str) -> Review {
    let comma = if part.is_empty() { "" } else { "," };
    Review::of(&format!(
        r#"{{"format":"glitch-world/1","title":"Проба"{comma}{part}}}"#
    ))
}

#[test]
fn our_worlds_are_fine() {
    for (name, text) in OURS {
        let review = Review::of(text);
        assert_eq!(review, Review::default(), "{name}");
    }
    assert!(review("").is_fine());
}

#[test]
fn a_broken_file_names_the_line() {
    let review = Review::of(
        "{\n  \"title\": \"Мяу\",\n  \"world\": {\n    \"hills\": 1\n    \"caves\": 2\n  }\n}",
    );
    let [error] = &review.errors[..] else {
        panic!("{:?}", review.errors);
    };
    assert!(error.starts_with("JSON: строка 5: "), "{error}");
    let errors = |text: &str| Review::of(text).errors;
    assert_eq!(errors("[]"), ["корень файла — не объект {}"]);
    assert_eq!(errors(&" ".repeat(48_001)), ["файл больше 48000 байт"]);
    assert_eq!(
        errors("{}"),
        [
            "format: нужен «glitch-world/1»",
            "нужно название мира: title"
        ]
    );
}

/// Раздел файла и что о нём скажут: ошибки, а за ними поправки.
const MISTAKES: &[(&str, &[&str], &[&str])] = &[
    (
        r#""world":{"biome":"moon","hills":9,"tunnels":"много","ores":{"coal":-1},"plants":{"kinds":["роза"]},"weather":"rain","seed":1.5}"#,
        &[],
        &[
            "world.biome «moon»: можно meadow, snow, mushroom, city, mountains, hell, forest, bones — взят meadow",
            "world.hills = 9: можно 0..3 — поправлено",
            "world.tunnels: нужно число",
            "world.ores.coal = -1: можно 0..3 — поправлено",
            "world.plants.kinds: «роза» — нет такого (есть sakura, apple, bush, palm, spruce, mushroom, rubber, wheat, nest, cow, boletus)",
            "world.weather «rain»: можно auto, none, snow, spores — погода края",
            "world.seed: нужно целое число 0…2147483647 — сид будет случайным",
        ],
    ),
    (
        r##""world":{"sky":{"day":["#FFFFFF","белый"],"dusk":["#FFFFFF","#000000"]}}"##,
        &[],
        &[
            "world.sky.day: нужно два цвета \"#RRGGBB\"",
            "world.sky: нужны day, dusk и night — небо по биому",
        ],
    ),
    (
        r##""blocks":[{"key":"ice","colors":["#FFFFFF"],"pattern":"клетка","hard":9,"gen":{"where":"луна","chance":1}},{"key":"лёд","colors":["#FFFFFF"]},{"key":"snow","colors":["белый"]}]"##,
        &[
            "blocks[1]: нужен key (латиница, цифры, _)",
            "blocks «snow»: colors — 1–3 цвета \"#RRGGBB\" (основа, тень, блик)",
        ],
        &[
            "blocks «ice»: pattern «клетка» — нет такого (есть plain, bricks, stone, planks, crystal, metal, glow, dots, stripes, tiles), взят plain",
            "blocks «ice»: gen.where «луна» — можно none, surface, ground, cave, deep",
            "blocks.ice.hard = 9: можно 0.2..6 — поправлено",
            "blocks.ice.chance = 1: можно 0..0.3 — поправлено",
        ],
    ),
    (
        r#""rules":{"gravity":0,"starter_kit":[["ЛАМПА",1],["LAMP"],["STONE","пять"]],"starter_extra":[["custom:ice",1]]}"#,
        &[
            "rules.starter_kit: «ЛАМПА» — нет такого предмета",
            "rules.starter_kit: элемент — [\"ПРЕДМЕТ\", сколько]",
            "rules.starter_kit: «STONE» — сколько: нужно число",
            "rules.starter_extra: «custom:ice» — нет такого предмета",
        ],
        &["rules.gravity = 0: можно 0.3..2 — поправлено"],
    ),
    (
        r#""recipes":[1,{"out":"ЛАМПА"},{"out":"LAMP","in":[["ЧУЖОЕ",1]]},{"out":"LAMP"}]"#,
        &[
            "recipes: рецепт — {\"out\": \"ПРЕДМЕТ\", \"in\": [[\"ПРЕДМЕТ\", сколько], …]}",
            "recipes: out «ЛАМПА» — нет такого предмета",
            "recipes «LAMP».in: «ЧУЖОЕ» — нет такого предмета",
            "recipes «LAMP»: in — список [[\"ПРЕДМЕТ\", сколько], …]",
            "recipes «LAMP»: in — список [[\"ПРЕДМЕТ\", сколько], …]",
        ],
        &[],
    ),
    (
        r#""npcs":[{"i":6},{"i":2,"quests":[["ЧУЖОЕ",1]]}]"#,
        &[
            "npcs: i — номер жителя 0..5",
            "npcs[2].quests: «ЧУЖОЕ» — нет такого предмета",
        ],
        &[],
    ),
    (
        r#""structures":[{"rows":[]},{"name":"Дом","rows":["a?!a"],"legend":{"a":"STONE"}},{"name":"Маяк","rows":["a"],"legend":{"a":"STONE","b":"СЫР","cc":"STONE"},"place":"луна","ball":"СЫР"}]"#,
        &[
            "structures «постройка 1»: rows — 1..40 строк",
            "structures «Дом»: символы без legend: ?!",
            "structures «Маяк»: legend «b» = «СЫР» — нет такого блока",
            "structures «Маяк»: в legend ключ «cc» — один символ",
            "structures «Маяк»: ball — мяч площадки: BALL, BASKETBALL",
        ],
        &["structures «Маяк»: place «луна» — можно ground, sky, underground"],
    ),
    (
        r#""structures":[{"name":"Пульт","rows":["abcde"],"legend":{"a":{"item":"CLOCKWORK","state":{"tape":"шаг прыг"}},"b":{"item":"CLOCKWORK","state":{"tape":"повтори 3 шаг"}},"c":{"item":"CLOCKWORK","state":{"want":"ЧУЖОЕ"}},"d":{"item":"EMBER","state":{"kind":"Lamp"}},"e":{"item":"EMBER","state":5}}}]"#,
        &[
            "structures «Пульт»: legend «a» — лента: нет команды «прыг» (есть: шаг, кругом, жди, вверх, вниз, возьми, положи, повтори N, пока, если, иначе, конец, покрась, поставь, копай, пни, рой)",
            "structures «Пульт»: legend «b» — лента: нет «конец» (клетка 1)",
            "structures «Пульт»: legend «c» — образец груза: нет предмета «ЧУЖОЕ»",
            "structures «Пульт»: legend «d» — ключ состояния «kind» не годится",
            "structures «Пульт»: legend «e» — state: нужен объект {ключ: значение}",
            "structures «Пульт»: символы без legend: abcde",
        ],
        &[],
    ),
    (
        r#""keeper":{"look":[1,2],"at":5}"#,
        &["keeper: нужно имя хранителя — name"],
        &[],
    ),
    (
        r#""keeper":{"name":"Мур","supply":1,"look":[1,2],"at":5,"stock":[["ЧУЖОЕ",1]],"keeps":["Нет такой"],"areas":[{"rect":[1,2]},{"rect":[0,0,0,1]},{"rect":[0,0,100,41]}],"port":{"ticket":5,"where":1},"patches":["сердечко","кит",["........"]],"phrases":{"hello":["Привет, {имя}!"],"bye":["Пока"]}}"#,
        &[
            "keeper.stock: «ЧУЖОЕ» — нет такого предмета",
            "keeper.keeps: «Нет такой» — нет такой постройки в structures (есть: ни одной)",
            "keeper.areas: область — {\"name\": …, \"rect\": [x, y, ширина, высота]}",
            "keeper.areas «область 1»: клетки и размеры — не меньше нуля, ширина и высота — от 1",
            "keeper.areas: в областях больше 4000 клеток — хранителю столько не удержать",
            "keeper.port.ticket: нужен список [[\"ПРЕДМЕТ\", сколько], …] (пустой — рейс бесплатный)",
            "keeper.patches: «кит» — нет такой схемы ателье (есть: сердечко, звезда, цветок, рыбка, лапка, радуга, молния, котик, улыбка)",
            "keeper.patches: рисунок 3 — нужно 7 рядов",
        ],
        &[
            "keeper.supply больше не работает: бесплатного подвоза нет — блоки сосед добывает сам или ждёт, пока их принесут; уберите ключ",
            "keeper.look: нужно четыре числа [окрас, голова, одёжка, за спиной] — взят вид по умолчанию",
            "keeper.at: нужна клетка [x, y] — пропущено",
            "keeper.port: неизвестный ключ «where» — пропущен",
            "keeper.phrases.hello: во фразе «Привет, {имя}!» из вставок работают только {nick} — имя того, к кому он обращается, — и {thing} — что он строит",
            "keeper.phrases: «bye» — нет такого случая (есть: hello, fix, tidy, done, wait, patch, new, fuel, idea, dig, mine, sow, farm)",
        ],
    ),
    (
        r#""keeper":{"name":"Мур","prompt":5,"site":[99,1],"sites":[100,105,"дом"],"palette":["ВОДА","WATER"],"auto_sites":2}"#,
        &[
            "keeper.prompt: нужен текст — кто он и что любит строить",
            "keeper.palette: «ВОДА» — нет такого блока (жидкости и воздух не годятся)",
            "keeper.palette: «WATER» — нет такого блока (жидкости и воздух не годятся)",
            "keeper.sites: площадка 105 наезжает на соседнюю — между серединами нужно не меньше 26 колонок",
            "keeper.sites: площадка — число, колонка от центра мира (как x у построек)",
            "keeper: задайте либо sites, либо auto_sites",
            "keeper.sites: строить не из чего — назовите блоки в keeper.palette",
        ],
        &[
            "keeper.site: площадка — от 6×4 до 24×16, взято 24×4",
            "keeper.prompt пуст: свои постройки он будет придумывать без характера",
            "keeper: держать нечего — в файле нет ни построек (structures), ни областей (keeper.areas), ни порта (keeper.port)",
        ],
    ),
    (
        r#""cards":[{"name":"Танец"},{"tape":"шаг"},{"name":"Прыжок","tape":"прыг"},{"name":"Сон","tape":""}]"#,
        &[
            "cards[0]: карта — {\"name\": название, \"tape\": \"шаг шаг кругом\"}",
            "cards[0]: у карты нет названия (name)",
            "cards[0] «Прыжок» — лента: нет команды «прыг» (есть: шаг, кругом, жди, вверх, вниз, возьми, положи, повтори N, пока, если, иначе, конец, покрась, поставь, копай, пни, рой)",
            "cards[0] «Сон» — лента: клеток 0, а нужно от 1 до 16",
        ],
        &[],
    ),
    (
        r#""карта":1,"world":[],"npcs":{}"#,
        &["world: нужен объект {}", "npcs: нужен список []"],
        &["неизвестный раздел «карта» — пропущен"],
    ),
];

#[test]
fn every_mistake_is_named() {
    for (part, errors, warnings) in MISTAKES {
        let review = review(part);
        assert_eq!(review.errors, *errors, "{part}");
        assert_eq!(review.warnings, *warnings, "{part}");
    }
}

/// Все места дерева. Из длинного списка хватает двух первых записей.
fn places(tree: &Variant, at: &mut Vec<usize>, found: &mut Vec<Vec<usize>>) {
    found.push(at.clone());
    let parts: Vec<&Variant> = match tree {
        Variant::Array(list) => list.iter().take(2).collect(),
        Variant::Dictionary(Dictionary(fields)) => fields.iter().map(|(_, part)| part).collect(),
        _ => return,
    };
    for (part, i) in parts.into_iter().zip(0..) {
        at.push(i);
        places(part, at, found);
        at.pop();
    }
}

/// Место словами: `structures.0.legend.a`.
fn path(tree: &Variant, at: &[usize]) -> String {
    let mut tree = tree;
    let names = at.iter().map(|&i| match tree {
        Variant::Array(list) => {
            tree = &list[i];
            i.to_string()
        }
        Variant::Dictionary(Dictionary(fields)) => {
            tree = &fields[i].1;
            fields[i].0.as_str().unwrap_or("?").into()
        }
        _ => "?".into(),
    });
    names.collect::<Vec<String>>().join(".")
}

fn part<'a>(tree: &'a mut Variant, at: &[usize]) -> &'a mut Variant {
    at.iter().fold(tree, |tree, &i| match tree {
        Variant::Array(list) => &mut list[i],
        Variant::Dictionary(Dictionary(fields)) => &mut fields[i].1,
        _ => panic!("такого места нет"),
    })
}

/// Что ни испорти в файле — либо мир всё равно строится, либо автору сказано почему.
#[test]
fn a_world_that_cannot_be_built_always_says_why() {
    let odd = [
        Variant::Nil,
        Variant::Bool(true),
        Variant::Int(-7),
        Variant::Float(1e12),
        Variant::String("?".into()),
        Variant::Array(Vec::new()),
        Variant::Array(vec![Variant::Int(1)]),
        Variant::Dictionary(Dictionary(Vec::new())),
    ];
    let (mut refused, mut silent) = (0, Vec::new());
    for (name, text) in [OURS[2], OURS[4], OURS[5]] {
        let tree = Variant::from_json(text).unwrap();
        let mut found = Vec::new();
        places(&tree, &mut Vec::new(), &mut found);
        for at in found {
            for odd in &odd {
                let mut tree = tree.clone();
                *part(&mut tree, &at) = odd.clone();
                let text = tree.to_json();
                let review = Review::of(&text);
                let is_built = WorldFile::read(&text).is_some();
                refused += usize::from(!is_built);
                let unknown = |error: &String| error.contains("проверка не знает");
                if !is_built && review.is_fine() || review.errors.iter().any(unknown) {
                    silent.push(format!("{name}, {} = {odd:?}", path(&tree, &at)));
                }
            }
        }
    }
    assert!(silent.is_empty(), "{:#?}", silent);
    assert!(refused > 500, "{refused}");
}

/// Поле сводки по пути: `keeper.mine.STONE`.
fn field<'a>(report: &'a Variant, path: &str) -> &'a Variant {
    path.split('.').fold(report, |part, name| {
        let next = match part {
            Variant::Array(list) => name.parse().ok().and_then(|i: usize| list.get(i)),
            _ => part.get(name),
        };
        next.unwrap_or_else(|| panic!("нет {path}"))
    })
}

#[test]
fn the_report_tells_what_came_out() {
    let file = WorldFile::read(OURS[0].1).unwrap();
    let mut world = file.found(31337, PLAYER);
    let report = file.report(&mut world);
    let number = |path| field(&report, path).as_int().unwrap();
    assert_eq!(number("surface.sea_level"), 52);
    assert!(number("surface.min") < number("surface.avg"));
    assert!(number("surface.avg") < number("surface.max"));
    assert!(number("tiles.COAL_ORE") > 1000 && number("lakes") > 0);
    assert_eq!(
        field(&report, "villagers.1").as_str(),
        Some("Рыжик-кузнец (кузнец)")
    );
    // Лагерь — двадцать столбцов в обе стороны.
    assert_eq!(
        field(&report, "keepout.0"),
        &[-20, 20].into_iter().collect::<Variant>()
    );
    for build in report.list("structures") {
        assert!(build.flag("ok", false), "{build:?}");
    }
    let keeper = report.get("keeper").unwrap();
    assert_eq!(keeper.text("name", ""), "Пончик");
    assert!(number("keeper.mine.STONE") > 50 && number("keeper.cells") > 50);
    assert_eq!(keeper.list("library").len(), 5);
    assert_eq!(
        field(&report, "keeper.port.ticket.0.0").as_str(),
        Some("LOG")
    );
    assert_eq!(keeper.list("not_in_stock"), []);
    // Соседа нет — и рассказывать о нём нечего.
    let garden = WorldFile::read(OURS[5].1).unwrap();
    let mut world = garden.found(31337, PLAYER);
    let report = garden.report(&mut world);
    assert_eq!(
        field(&report, "keeper"),
        &Variant::Dictionary(Dictionary(Vec::new()))
    );
    assert!(field(&report, "custom_blocks.moon").as_int().unwrap() > 0);
    assert_eq!(
        field(&report, "villagers.0").as_str(),
        Some("Настоятельница Мурлыка (старшая монахиня)")
    );
}

const HILLS: &str = r#"{"format":"glitch-world/1","title":"Горки","world":{"seed":5},"structures":[
    {"name":"Горка","x":0,"rows":["a"],"legend":{"a":"STONE"}},
    {"name":"Туча","x":60,"place":"sky","depth":60,"rows":["a"],"legend":{"a":"GLASS"}}],
    "keeper":{"name":"Мур","stock":[["STONE",5]],"palette":["STONE"],"sites":[0,200]}}"#;

#[test]
fn a_build_that_moved_or_did_not_fit_says_why() {
    let file = WorldFile::read(HILLS).unwrap();
    let mut world = file.found(5, PLAYER);
    let report = file.report(&mut world);
    let [hill, cloud] = report.list("structures") else {
        panic!("две постройки");
    };
    assert!(hill.flag("ok", false) && !cloud.flag("ok", true));
    let why = "сдвинута на 20 от лагеря, деревни или другой постройки";
    assert_eq!(hill.text("why", ""), why);
    assert_eq!(cloud.text("why", ""), "по высоте не влезает");
    let sites = field(&report, "keeper.head.sites").as_array().unwrap();
    let [camp, meadow] = sites else {
        panic!("две площадки");
    };
    // Восьми столбцов в сторону от лагеря не хватит.
    assert!(!camp.flag("ok", true) && meadow.flag("ok", false));
    assert_eq!(camp.text("why", ""), "тут лагерь или деревня");
}

#[test]
fn the_map_shows_the_camp_the_builds_and_the_yards() {
    let file = WorldFile::read(HILLS).unwrap();
    let mut world = file.found(5, PLAYER);
    let map = file.picture(&mut world);
    assert_eq!((map.width, map.height), (1280, 360));
    let count = |ink: [u8; 4]| map.pixels.iter().filter(|dot| **dot == ink).count();
    let [camp, build, yard, absent] = [
        [255, 255, 255, 255],
        [255, 58, 106, 255],
        [58, 198, 255, 255],
        [255, 0, 0, 255],
    ]
    .map(count);
    // Метка лагеря, рамка вокруг одной клетки, голубая площадка и две красные рамки: туче и площадке в лагере негде встать.
    assert!((25..=30).contains(&camp), "{camp}");
    assert_eq!(build, 12);
    assert!(yard > 90 && absent > 90, "{yard} {absent}");
    assert!(file.map(&mut world).starts_with(b"\x89PNG"));
}
