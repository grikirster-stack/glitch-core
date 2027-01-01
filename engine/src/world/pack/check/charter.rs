//! Устав соседа мира (раздел `keeper`): что он держит, чем чинит, что говорит и что строит сам
//! (`WorldPack._parse_keeper`, `_parse_head`, `_parse_patches`, `_parse_port`).

use super::{
    super::{cut, Names, Variant},
    builds::Known,
    is_object, number, Review,
};
use crate::{
    atelier::guides,
    catalog::{Item, Tile},
    keeper::{
        Case, AREAS, AREA_CELLS, LETTERS, NAME, NICK, PALETTE, PATCHES, PHRASES, PROMPT, REST,
        SITE, SITES, SITE_GAP, STOCK, TALE, THING, TICKET, USUAL_SITE,
    },
    worldgen::town,
};
use alloc::{format, string::String, vec::Vec};

/// Дальше стольких столбцов от лагеря соседа не селят.
const FAR: (f64, f64) = (-300., 300.);
/// Клеток в нашивке: рядов и знаков в ряду.
const PATCH: (usize, usize) = (7, 8);
const PORT: [&str; 4] = ["x", "at", "board", "ticket"];

/// Чем плох рисунок нашивки рядами.
fn patch_flaw(rows: &[Variant]) -> Option<String> {
    let (tall, wide) = PATCH;
    if rows.len() != tall {
        return Some(format!("нужно {tall} рядов"));
    }
    for (row, number) in rows.iter().zip(1..) {
        let row = row.as_str().unwrap_or_default();
        if row.chars().count() != wide {
            return Some(format!("в ряду {number} нужно {wide} знаков"));
        }
        let is_thread =
            |sign: &char| matches!(sign.to_ascii_lowercase(), '.' | '1'..='9' | 'a'..='f');
        if let Some(sign) = row.chars().find(|sign| !is_thread(sign)) {
            return Some(format!(
                "знак «{sign}» в ряду {number}: точка — пусто, цвет — цифра 1…f"
            ));
        }
    }
    None
}

impl Review {
    pub(super) fn read_charter(&mut self, keeper: &Variant, builds: &[Known], names: Names) {
        if !is_object(keeper) {
            return;
        } else if cut(keeper.text("name", ""), NAME).is_empty() {
            return self.wrong("keeper: нужно имя хранителя — name");
        }
        self.read_number(keeper, "pace", (0.25, 4.), "keeper");
        self.read_number(keeper, "carry", (1., 24.), "keeper");
        self.read_stock(keeper.list("stock"), names);
        self.read_number(keeper, "kit", (0., 99.), "keeper");
        if keeper.get("supply").is_some() {
            self.mended(
                "keeper.supply больше не работает: бесплатного подвоза нет — блоки сосед добывает сам или ждёт, пока \
                 их принесут; уберите ключ",
            );
        }
        let is_named = |key| keeper.get(key).is_some_and(|part| *part != Variant::Nil);
        if is_named("look") && keeper.list("look").len() != 4 {
            self.mended(
                "keeper.look: нужно четыре числа [окрас, голова, одёжка, за спиной] — взят вид по умолчанию",
            );
        }
        self.read_number(keeper, "x", FAR, "keeper");
        self.read_cell(keeper, "at", "keeper");
        let mut keeps = self.read_held(keeper, "keeps", builds);
        let areas = self.read_areas(keeper.list("areas"));
        let library = self.read_held(keeper, "library", builds);
        if !keeps.is_empty() {
            keeps.extend(library);
        }
        self.read_number(keeper, "library_days", (1., 30.), "keeper");
        let has_port = self.read_port(keeper.get("port"), names);
        self.read_patches(keeper);
        self.read_head(keeper, builds, &keeps, names);
        if keeps.is_empty() && areas == 0 && builds.is_empty() && !has_port {
            self.mended(
                "keeper: держать нечего — в файле нет ни построек (structures), ни областей (keeper.areas), ни порта \
                 (keeper.port)",
            );
        }
        self.read_phrases(keeper.get("phrases"));
        if keeper.list("tale").len() > TALE {
            self.mended(format!(
                "keeper.tale: не больше {TALE} строчек — лишние пропущены"
            ));
        }
    }

    /// Точная клетка `[x, y]`.
    fn read_cell(&mut self, part: &Variant, key: &str, place: &str) {
        let is_cell = |cell: &Variant| cell.as_array().is_some_and(|sides| sides.len() == 2);
        let saved = part.get(key).filter(|cell| **cell != Variant::Nil);
        if saved.is_some_and(|cell| !is_cell(cell)) {
            self.mended(format!("{place}.{key}: нужна клетка [x, y] — пропущено"));
        }
    }

    /// Запас сундука. Кроме обычных вещей годятся и блоки, которых в рюкзаке не бывает, но из таких же клеток они падают.
    fn read_stock(&mut self, list: &[Variant], names: Names) {
        let mut known = 0;
        for line in list {
            let [name, count] = line.as_array().unwrap_or_default() else {
                self.wrong("keeper.stock: элемент — [\"ПРЕДМЕТ\", сколько]");
                continue;
            };
            if known == STOCK {
                self.wrong(format!("keeper.stock: не больше {STOCK} строк"));
                break;
            }
            let name = name.as_str().unwrap_or_default();
            if names.item(name).or_else(|| Item::dropped(name)).is_none() {
                self.wrong(format!("keeper.stock: «{name}» — нет такого предмета"));
                continue;
            } else if number(count).is_none() {
                self.wrong(format!("keeper.stock: «{name}» — сколько: нужно число"));
                continue;
            }
            known += 1;
        }
    }

    /// Постройки, которые он держит или соберёт сам: только те, что есть в этом же файле.
    fn read_held(&mut self, keeper: &Variant, key: &str, builds: &[Known]) -> Vec<String> {
        let mut held: Vec<String> = Vec::new();
        for name in keeper.list(key) {
            let name = cut(name.as_str().unwrap_or_default(), town::NAME);
            if !builds.iter().any(|build| build.name == name) {
                let known: Vec<&str> = builds.iter().map(|build| &*build.name).collect();
                let known = if known.is_empty() {
                    "ни одной".into()
                } else {
                    known.join(", ")
                };
                self.wrong(format!(
                    "keeper.{key}: «{name}» — нет такой постройки в structures (есть: {known})"
                ));
            } else if !held.contains(&name) {
                held.push(name);
            }
        }
        held
    }

    /// Ответ — сколько областей ему держать.
    fn read_areas(&mut self, list: &[Variant]) -> usize {
        let (mut known, mut cells) = (0, 0);
        for saved in list {
            if known == AREAS {
                self.mended(format!(
                    "keeper.areas: не больше {AREAS} — лишние пропущены"
                ));
                break;
            }
            let sides = saved.list("rect").iter().map(Variant::as_int);
            let sides: Vec<i64> = sides.collect::<Option<_>>().unwrap_or_default();
            let [x, y, wide, tall] = sides[..] else {
                self.wrong(
                    "keeper.areas: область — {\"name\": …, \"rect\": [x, y, ширина, высота]}",
                );
                continue;
            };
            if x < 0 || y < 0 || wide < 1 || tall < 1 {
                let unnamed = format!("область {}", known + 1);
                let name = cut(saved.text("name", &unnamed), town::NAME);
                self.wrong(format!(
                    "keeper.areas «{name}»: клетки и размеры — не меньше нуля, ширина и высота — от 1"
                ));
                continue;
            }
            cells += wide.saturating_mul(tall);
            if cells > AREA_CELLS.into() {
                self.wrong(format!(
                    "keeper.areas: в областях больше {AREA_CELLS} клеток — хранителю столько не удержать"
                ));
                break;
            }
            known += 1;
        }
        known
    }

    /// Порт котолётов. Ответ — есть ли он.
    fn read_port(&mut self, port: Option<&Variant>, names: Names) -> bool {
        let Some(port) = port.filter(|port| **port != Variant::Nil) else {
            return false;
        };
        let Some(keys) = port.as_dictionary() else {
            self.wrong("keeper.port: нужен объект {}");
            return false;
        };
        self.read_number(port, "x", FAR, "keeper.port");
        self.read_cell(port, "at", "keeper.port");
        self.read_cell(port, "board", "keeper.port");
        match port.get("ticket") {
            Some(Variant::Array(ticket)) => {
                self.read_items(ticket, TICKET, names, "keeper.port.ticket");
            }
            Some(_) => self.wrong(
                "keeper.port.ticket: нужен список [[\"ПРЕДМЕТ\", сколько], …] (пустой — рейс бесплатный)",
            ),
            None => (),
        }
        for (key, _) in &keys.0 {
            let key = key.as_str().unwrap_or_default();
            if !PORT.contains(&key) {
                self.mended(format!("keeper.port: неизвестный ключ «{key}» — пропущен"));
            }
        }
        true
    }

    /// Нашивки: имя схемы ателье или свой рисунок.
    fn read_patches(&mut self, keeper: &Variant) {
        let (tall, wide) = PATCH;
        let guides = guides::CHEST.map(|guide| guide.name);
        let mut known = 0;
        for (saved, number) in keeper.list("patches").iter().zip(1..) {
            if known == PATCHES {
                self.mended(format!(
                    "keeper.patches: не больше {PATCHES} — лишние пропущены"
                ));
                break;
            }
            if let Some(name) = saved.as_str() {
                if guides.contains(&&*name.trim().to_lowercase()) {
                    known += 1;
                } else {
                    let guides = guides.join(", ");
                    self.wrong(format!(
                        "keeper.patches: «{name}» — нет такой схемы ателье (есть: {guides})"
                    ));
                }
                continue;
            }
            let Some(rows) = saved.as_array() else {
                self.wrong(format!(
                    "keeper.patches: запись — имя схемы ателье или рисунок из {tall} рядов по {wide} знаков"
                ));
                continue;
            };
            if let Some(why) = patch_flaw(rows) {
                self.wrong(format!("keeper.patches: рисунок {number} — {why}"));
                continue;
            }
            let mut threads = rows.iter().filter_map(Variant::as_str);
            if threads.all(|row| row.chars().all(|sign| sign == '.')) {
                self.mended("keeper.patches: пустой рисунок пропущен");
            } else {
                known += 1;
            }
        }
    }

    /// Что он строит сам: характер, площадки и блоки для них.
    fn read_head(&mut self, keeper: &Variant, builds: &[Known], keeps: &[String], names: Names) {
        let prompt = keeper.text("prompt", "").trim();
        if keeper
            .get("prompt")
            .is_some_and(|text| text.as_str().is_none())
        {
            self.wrong("keeper.prompt: нужен текст — кто он и что любит строить");
        }
        if prompt.chars().count() > PROMPT {
            self.mended(format!("keeper.prompt: длиннее {PROMPT} знаков — обрезан"));
        }
        self.read_number(keeper, "rest", REST, "keeper");
        let wide = self.read_site(keeper);
        let has_blocks = self.read_palette(keeper, builds, keeps, names);
        let mut sites: Vec<i32> = Vec::new();
        if keeper
            .get("sites")
            .is_some_and(|sites| sites.as_array().is_none())
        {
            self.wrong("keeper.sites: нужен список колонок от центра мира — [100, 120]");
        }
        for saved in keeper.list("sites") {
            if sites.len() == SITES {
                self.mended(format!(
                    "keeper.sites: не больше {SITES} площадок — лишние пропущены"
                ));
                break;
            }
            let Some(column) = number(saved) else {
                self.wrong(
                    "keeper.sites: площадка — число, колонка от центра мира (как x у построек)",
                );
                continue;
            };
            let (column, apart) = (column.clamp(FAR.0, FAR.1) as i32, wide + SITE_GAP);
            if sites.iter().any(|other| (other - column).abs() < apart) {
                self.wrong(format!(
                    "keeper.sites: площадка {column} наезжает на соседнюю — между серединами нужно не меньше {apart} \
                     колонок"
                ));
                continue;
            }
            sites.push(column);
        }
        let mut has_sites = !sites.is_empty();
        if let Some(count) = keeper.get("auto_sites") {
            let fits = |count: &f64| (1.0..=SITES as f64).contains(count) && count % 1.0 == 0.0;
            if keeper.get("sites").is_some() {
                self.wrong("keeper: задайте либо sites, либо auto_sites");
            } else if number(count).filter(fits).is_none() {
                self.wrong(format!(
                    "keeper.auto_sites: нужно целое число от 1 до {SITES}"
                ));
            } else {
                has_sites = true;
            }
        }
        if has_sites && !has_blocks {
            self.wrong("keeper.sites: строить не из чего — назовите блоки в keeper.palette");
        }
        if has_sites && prompt.is_empty() {
            self.mended("keeper.prompt пуст: свои постройки он будет придумывать без характера");
        }
    }

    /// Ответ — ширина его площадки.
    fn read_site(&mut self, keeper: &Variant) -> i32 {
        let usual = USUAL_SITE;
        let Some(saved) = keeper.get("site").filter(|site| **site != Variant::Nil) else {
            return usual.0;
        };
        let sides = saved.as_array().unwrap_or_default().iter().map(number);
        let sides: Vec<f64> = sides.collect::<Option<_>>().unwrap_or_default();
        let [wide, tall] = sides[..] else {
            self.mended(format!(
                "keeper.site: нужно [ширина, высота] — взято {}×{}",
                usual.0, usual.1
            ));
            return usual.0;
        };
        let asked = [wide, tall].map(|side| side as i32);
        let [(narrow, widest), (low, highest)] = SITE;
        let fits = [asked[0].clamp(narrow, widest), asked[1].clamp(low, highest)];
        if asked != fits {
            let [wide, tall] = fits;
            self.mended(format!(
                "keeper.site: площадка — от {narrow}×{low} до {widest}×{highest}, взято {wide}×{tall}"
            ));
        }
        fits[0]
    }

    /// Есть ли ему из чего строить своё: из названного, а не названо — из блоков построек, которые он держит.
    fn read_palette(
        &mut self,
        keeper: &Variant,
        builds: &[Known],
        keeps: &[String],
        names: Names,
    ) -> bool {
        let is_block = |tile: Tile| tile != Tile::AIR && !tile.is_liquid();
        if keeper.get("palette").is_none() {
            let is_kept = |build: &&Known| keeps.is_empty() || keeps.contains(&build.name);
            let kept = builds.iter().filter(is_kept);
            return kept
                .flat_map(|build| build.blocks.iter())
                .any(|&tile| is_block(tile));
        }
        let mut palette: Vec<Tile> = Vec::new();
        for saved in keeper.list("palette") {
            if palette.len() == PALETTE {
                self.mended(format!(
                    "keeper.palette: не больше {PALETTE} блоков — лишние пропущены"
                ));
                break;
            }
            let key = saved.as_str().unwrap_or_default().trim();
            match names.tile(key).filter(|&tile| is_block(tile)) {
                Some(tile) if palette.contains(&tile) => (),
                Some(tile) => palette.push(tile),
                None => self.wrong(format!(
                    "keeper.palette: «{key}» — нет такого блока (жидкости и воздух не годятся)"
                )),
            }
        }
        !palette.is_empty()
    }

    fn read_phrases(&mut self, phrases: Option<&Variant>) {
        let cases = phrases.and_then(Variant::as_dictionary);
        for (case, lines) in cases.map_or(&[][..], |cases| &cases.0) {
            let case = case.as_str().unwrap_or_default();
            let known = Case::ALL.map(Case::key);
            if !known.contains(&case) {
                let known = known.join(", ");
                self.mended(format!(
                    "keeper.phrases: «{case}» — нет такого случая (есть: {known})"
                ));
                continue;
            }
            let lines = lines.as_array().unwrap_or_default().iter();
            let lines = lines.map(|line| cut(line.as_str().unwrap_or_default(), LETTERS));
            for line in lines.filter(|line| !line.is_empty()).take(PHRASES) {
                let rest = line.replace(NICK, "").replace(THING, "");
                if rest.contains(['{', '}']) {
                    self.mended(format!(
                        "keeper.phrases.{case}: во фразе «{line}» из вставок работают только {NICK} — имя того, к кому \
                         он обращается, — и {THING} — что он строит"
                    ));
                }
            }
        }
    }
}
