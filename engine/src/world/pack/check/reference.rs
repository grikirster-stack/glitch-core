//! Справка для автора и для модели, которая пишет файл мира (`PackReport.reference_data`): всё, на что в нём можно сослаться, —
//! вещи, блоки, жители, растения — и пределы. Числа берутся оттуда же, откуда их берёт сама игра.

use super::{
    super::{super::keeper::report::table, report::ROLES, WorldFile},
    builds::drawn_items,
    *,
};
use crate::{
    atelier::guides,
    cat::Look,
    catalog::{Catalog, Item, Place},
    clockwork::{FEWEST, MOST},
    keeper::{
        Case, AREAS, AREA_CELLS, NICK, PALETTE, PATCHES, PHRASES, PROMPT, REST, SITE, SITES, STOCK,
        TALE, THING, TICKET, USUAL_SITE,
    },
    worldgen::town::{BUILDS, MACHINES, TALL, WIDE},
};

fn words(words: impl Into<String>) -> Variant {
    Variant::String(words.into())
}

fn list(words: &[&str]) -> Variant {
    words.iter().copied().collect()
}

/// Пределы чисел раздела: `"0..3 (1)"`. В скобках — сколько там, где автор промолчал.
fn ranges(out: &mut Variant, ranges: &[(&str, (f64, f64))], usual: &[(&str, &str)]) {
    for (key, (least, most)) in ranges {
        let note = usual.iter().find(|(known, _)| known == key);
        let note = note.map_or("1", |(_, note)| note);
        out.set(key, words(format!("{least}..{most} ({note})")));
    }
}

fn items(catalog: &Catalog) -> Variant {
    let known = (1..Item::COUNT as u16).map(Item);
    let known = known.filter(|item| !item.is_legacy() && !item.is_own());
    let row = |item: Item| {
        let def = catalog.item(item);
        let kind = match def.place {
            Place::Tile(_) => "блок",
            Place::Machine(_) => "машина",
            _ if def.food > 0.0 => "еда",
            _ => "предмет",
        };
        table([
            ("key", item.key().into()),
            ("name", def.name.into()),
            ("stack", i64::from(def.stack).into()),
            ("kind", kind.into()),
        ])
    };
    known.map(row).collect()
}

fn tiles(catalog: &Catalog) -> Variant {
    let known = (1..Tile::COUNT as u8).map(Tile);
    let known = known.filter(|tile| Tile::from_key(tile.key()).is_some());
    let row = |tile: Tile| {
        let def = catalog.tile(tile);
        table([
            ("key", tile.key().into()),
            ("name", def.name.into()),
            ("solid", def.solid.into()),
            ("light", def.light.into()),
        ])
    };
    known.map(row).collect()
}

fn villagers() -> Variant {
    let parcels = |list: &[(Item, u32)]| -> Variant {
        let line = |&(item, count): &(Item, u32)| -> Variant {
            [words(item.key()), count.into()].into_iter().collect()
        };
        list.iter().map(line).collect()
    };
    let rows = NPCS.iter().zip(ROLES).zip(0..);
    let rows = rows.map(|((npc, role), number)| {
        let look = [0, 4, 8, 12].map(|shift| i32::from(npc.look >> shift & 15));
        table([
            ("i", Variant::Int(number)),
            ("name", npc.name.into()),
            ("role", role.into()),
            ("hello", npc.hello.into()),
            ("quests", parcels(&npc.quests)),
            ("rewards", parcels(&npc.rewards)),
            ("look", look.into_iter().collect()),
        ])
    });
    rows.collect()
}

fn keeper() -> Variant {
    let guides = guides::CHEST.map(|guide| guide.name).join(", ");
    let cases = Case::ALL.map(Case::key).join(", ");
    let [(narrow, wide), (low, high)] = SITE;
    let (usual_wide, usual_high) = USUAL_SITE;
    table([
        ("name", "имя соседа, до 24 знаков (обязательно)".into()),
        ("look", "[окрас 0..15, голова 4..7, одёжка 0..4, за спиной 0..3] — как у жителей".into()),
        ("x", "-300..300 от лагеря — где его табличка и сундук (нет — у первой его постройки)".into()),
        ("at", "[x, y] — точная клетка таблички: для мира, который живёт в сохранении".into()),
        ("keeps", "имена построек structures, которые он держит (пусто — все)".into()),
        ("library", "имена построек structures «на вырост»: сначала на их месте пустая площадка, он соберёт их сам по блоку, одну за другой".into()),
        ("library_days", "1..30 (3) — через сколько смен после прошлой постройки он берётся за следующую".into()),
        ("areas", words(format!("до {AREAS} областей {{name, rect: [x, y, ширина, высота]}} в клетках мира, вместе не больше {AREA_CELLS} клеток: держит такими, какими застал"))),
        ("pace", "0.25..4 (1) — блоков в секунду".into()),
        ("carry", "1..24 (8) — блоков за ходку".into()),
        ("stock", words(format!("[[\"ПРЕДМЕТ\", n], …] — стартовый запас его сундука, до {STOCK} строк. Выдаётся один раз: дальше камень и глину он копает в шахте под табличкой, за брёвнами рубит деревья, а чего так не добыть (резина, стекло, машины), ждёт от игроков"))),
        ("kit", "0..99 (0) — номер запаса: вырос — сундук в мире, который уже живёт, получает stock ещё раз".into()),
        ("phrases", words(format!("{{случай: [до {PHRASES} фраз]}}; случаи: {cases}; {NICK} во фразе — имя того, к кому он обращается, {THING} — что он строит (случай new)"))),
        ("tale", words(format!("до {TALE} строчек: как он отозвался на стук и дал миру имя. Их он рассказывает гостю у таблички; под первую стучит лапой «тук, тук, ту-у-ук», под последнюю мир поёт своё имя (title) по слогам"))),
        ("patches", words(format!("нашивки на грудке, которые он вышивает одну за другой, до {PATCHES}: имя схемы ателье ({guides}) или свой рисунок — 7 рядов по 8 знаков, точка — пусто, цвет — цифра палитры 1…f; нет ключа — все схемы ателье по очереди, [] — без нашивки"))),
        ("prompt", words(format!("его характер и что он любит строить, до {PROMPT} знаков: читает только служба головы на сервере, в игре этого текста нет"))),
        ("sites", words(format!("площадки для его собственных построек: до {SITES} колонок от лагеря (-300..300) — середины площадок. Чужое на площадке он убирает в сундук"))),
        ("auto_sites", words(format!("вместо sites — сколько полян у таблички сосед выберет сам (1..{SITES}). Без обоих ключей своего не строит"))),
        ("site", words(format!("[ширина {narrow}..{wide}, высота {low}..{high}] площадки ({usual_wide}×{usual_high})"))),
        ("palette", words(format!("блоки, из которых он строит своё, до {PALETTE} ключей; нет ключа — блоки его построек structures"))),
        ("rest", words(format!("{}..{} (10) — минут отдыха между своими постройками", REST.0, REST.1))),
        ("port", table([
            ("x", "-300..300 от лагеря — где площадка с котолётом (нет — правее таблички)".into()),
            ("at", "[x, y] — точная клетка котолёта: для мира, который живёт в сохранении".into()),
            ("board", "[x, y] — точная клетка доски склада (сундук встанет справа); нет — рядом с котолётом".into()),
            ("ticket", words(format!("[[\"ПРЕДМЕТ\", n], …] — билет рейса, до {TICKET} строк; нет ключа — четверть обычного груза, [] — рейсы даром"))),
        ])),
    ])
}

impl WorldFile {
    /// Справка по всем разделам файла.
    pub fn reference() -> Variant {
        let catalog = Catalog::new(Biome::Meadow);
        let mut land = table([("biome", list(&Biome::ALL.map(Biome::id)))]);
        let height = "44; море на 52 — ниже 50 будет больше воды и островов";
        let usual = [
            ("height", height),
            ("tunnels", "4"),
            ("trees", "1, свечники луга"),
        ];
        ranges(&mut land, &LAND, &usual);
        land.set("ores", words(format!("{}: 0..3 (1)", ORES.join(", "))));
        land.set("plants.kinds", list(&PLANTS));
        land.set("plants.density", "0..3 (1)");
        land.set("weather", list(&WEATHERS));
        land.set(
            "sky",
            "{day:[верх,горизонт], dusk:[…], night:[…], far:[дальний,ближний]} — цвета #RRGGBB",
        );
        land.set("seed", "0…2147483647 — сид генератора: подберите под свои постройки (--pack-check --seed=N покажет, не «сдвинута» ли постройка деревней); нет ключа — случайный; флаг --seed= главнее");
        let mut laws = table([]);
        let usual = [
            ("day_length", "1 = 240 с"),
            ("fatigue", "1; 0 — без усталости и сна"),
        ];
        ranges(&mut laws, &LAWS, &usual);
        laws.set("phantoms", "true/false");
        laws.set("mobs", list(&["ninja", "worm", "birds", "giant"]));
        laws.set("gifts", "true/false (true; false — подарков рассвета нет)");
        laws.set("starter_kit", "[[\"ПРЕДМЕТ\", n], …] — вместо обычного");
        laws.set("starter_extra", "[[\"ПРЕДМЕТ\", n], …] — в добавку");
        let machines: Vec<&str> = drawn_items().map(Item::key).collect();
        let tape = Cmd::known();
        let [coats, heads, wears, packs] = Look::NAMES.map(list);
        table([
            ("format", FORMAT.into()),
            ("world", land),
            ("rules", laws),
            ("blocks", table([
                ("max", i64::from(Tile::CUSTOM_SLOTS).into()),
                ("patterns", list(&Pattern::NAMES)),
                ("gen.where", list(&SPOTS)),
                ("fields", "key, name, colors[1..3], pattern, hard 0.2..6, light 0..1, solid, bouncy, slippery, gen{where, chance 0..0.3}".into()),
                ("ref", "в рецептах, наборах и постройках — \"custom:<key>\"".into()),
            ])),
            ("recipes", words(format!("[{{\"out\": \"ПРЕДМЕТ\", \"count\": 1, \"in\": [[\"ПРЕДМЕТ\", n], …]}}] — до {RECIPES}, в каждом до {} разных вещей", Recipe::MAX_INPUTS))),
            ("structures", table([
                ("max", (BUILDS as i64).into()),
                ("size", words(format!("до {WIDE}×{TALL}"))),
                ("place", list(&["ground", "sky", "underground"])),
                ("x", "-300..300 от лагеря (|x| < 20 + ширина/2 — нельзя)".into()),
                ("ball", "\"BALL\" или \"BASKETBALL\" — мяч площадки: раз в смену, когда рядом игрок, а мяча нет, сосед выкатывает его из своего сундука (мячи — в keeper.stock)".into()),
                ("ground", "высота земли под постройкой (клетка травы, 1..160) — для мира из прежней записи, где земля не та, что у генератора; нет ключа — берётся земля генератора".into()),
                ("legend", "символ → блок | \"chest\" | \"keep\" | машина {\"item\": КЛЮЧ, \"dir\": 0..7, \"state\": {…}}; пробел — не трогать, точка — воздух".into()),
                ("machines", table([
                    ("items", list(&machines)),
                    ("max", (MACHINES as i64).into()),
                    ("dir", "поворот: огонёк — куда светит (0 вправо, 1 вниз, 2 влево, 3 вверх); мигалка, задержка — номер такта; пианино — нота 0..7; пульт — 0: котик справа и смотрит вправо, 1: слева; ворота и кольцо — 0: открыты вправо, 1: влево".into()),
                    ("state", words(format!("настройки машины: огонёк — color 1, 2 или 4 (красный, зелёный, синий); пульт — tape: \"шаг шаг кругом жди\" (до {LONG} клеток: {tape}; блок кончается словом «конец»: \"повтори 3 шаг конец\", \"пока шаг конец\", \"если кругом иначе шаг конец\"; N — от {FEWEST} до {MOST}), slow: true/false, want: \"COAL\" — образец груза: «возьми» берёт только такие вещи; экран — dots: [восемь чисел 0..255, строки точек сверху вниз], color 1..7: рисуй поверх, сосед рисунок не возвращает"))),
                    ("floor", "под заводным котиком нужен твёрдый блок: под машинами рисуйте ряд пола".into()),
                    ("tape", "лента пульта должна кончаться там, где началась, — у пульта и лицом в ту же сторону: иначе сосед будет возвращать котика".into()),
                ])),
            ])),
            ("cards", table([
                ("max", (cards::HOSTED as i64).into()),
                ("fields", words(format!("name — название, до {} знаков (его видят дети); tape — лента словами, как у пульта: \"повтори 6 если вверх иначе шаг конец конец\"", cards::NAME))),
                ("by", "автор карты — сосед мира (keeper.name), а нет соседа — author файла".into()),
            ])),
            ("keeper", keeper()),
            ("npcs", villagers()),
            ("avatar", table([
                ("coat 0..15", coats),
                ("head 4..7", heads),
                ("acc 0..4", wears),
                ("pack 0..3", packs),
            ])),
            ("lore", table([
                ("intro", words(format!("до {INTRO} строк"))),
                ("chapters", words(format!("до {CHAPTERS} глав {{title, text}} — журнал терминалов (2 у лагеря, 7 в руинах)"))),
            ])),
            ("items", items(&catalog)),
            ("tiles", tiles(&catalog)),
        ])
    }
}
