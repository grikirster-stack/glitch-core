//! Запись соседа в файле мира — поля его таблички, те же, что пишет Godot (`KeeperPost.save_state`, `load_state`). Голоса и
//! дороги в ней нет: мир открыли — сосед дома и здоровается заново, а то, что нёс, относит в сундук.

use super::{
    add,
    alone::Alone,
    chest::{owe, Book, JUNK},
    gel::MOST,
    head::{plain, Ask, Head, NAMES, TITLE, TRIES},
    rules::MINES,
    shelf::{NAMED, PLAQUES},
    Counts, Duty, Keeper, Library, Own, Sewing, Tally, CELLS, STITCH,
};
use crate::{
    base64,
    catalog::{balance::GEL_GROW, Item, Tile},
    chat::clean,
    godot::{Dictionary, Variant},
    math::floor,
    terrain::{HEIGHT, WIDTH},
    world::{index, inside, item, place},
    worldgen::{Area, Cell},
};
use alloc::{
    string::{String, ToString},
    vec::Vec,
};

/// Площадка его постройки и яма под ней не больше стольких клеток, а что не так с рисунком — стольких букв.
const SITE: (i64, i64) = (24, 16);
const PIT: i64 = 4;
const ERROR: usize = 200;
/// Букв в нике.
const NICK: usize = 16;
/// За столько секунд он доносит домой то, с чем его застали.
const HOMEWARD: f64 = 0.2;

// ---------------------------------------------------------------------- ЧИСЛА И СПИСКИ

fn fields(saved: Option<&Variant>) -> &[(Variant, Variant)] {
    let fields = saved.and_then(Variant::as_dictionary);
    fields.map_or(&[], |fields| &fields.0)
}

/// Пустого словаря в записи нет.
fn dictionary(fields: impl Iterator<Item = (Variant, Variant)>) -> Option<Variant> {
    let fields: Vec<(Variant, Variant)> = fields.collect();
    (!fields.is_empty()).then_some(Variant::Dictionary(Dictionary(fields)))
}

/// Ровно столько чисел, каждое не меньше нуля. Записано иначе — одни нули.
fn numbers<const N: usize>(saved: Option<&Variant>) -> [i64; N] {
    let list = saved.and_then(Variant::as_array).unwrap_or_default();
    match <&[Variant; N]>::try_from(list) {
        Ok(list) => list.each_ref().map(|n| n.as_int().unwrap_or(0).max(0)),
        Err(_) => [0; N],
    }
}

/// Вещи и сколько их (`MachineBase.load_counts`).
fn counts(saved: Option<&Variant>) -> Counts {
    let mut counts = Counts::new();
    for (id, count) in fields(saved) {
        let item = id.as_int().map_or(Item::NONE, item);
        let count = count.as_int().and_then(|count| u32::try_from(count).ok());
        if let Some(count @ 1..) = count.filter(|_| item != Item::NONE) {
            add(&mut counts, item, count);
        }
    }
    counts
}

fn save_counts(counts: &[(Item, u32)]) -> Option<Variant> {
    let fields = counts.iter();
    dictionary(fields.map(|&(item, count)| (item.0.into(), count.into())))
}

/// Имена и число при каждом.
fn named(saved: Option<&Variant>) -> Vec<(String, i64)> {
    let fields = fields(saved).iter();
    let fields = fields.filter_map(|(name, count)| Some((name.as_str()?.into(), count.as_int()?)));
    fields.collect()
}

fn save_named(list: &[(String, i64)]) -> Option<Variant> {
    let fields = list.iter();
    dictionary(fields.map(|(name, count)| (name.as_str().into(), (*count).into())))
}

fn book(saved: Option<&Variant>) -> Book {
    let owner = |(uid, goods): &(Variant, Variant)| {
        let goods = counts(Some(goods));
        (!goods.is_empty()).then_some((uid.as_int()?, goods))
    };
    fields(saved).iter().filter_map(owner).collect()
}

fn save_book(book: &Book) -> Option<Variant> {
    let owners = book.iter();
    dictionary(owners.filter_map(|(uid, goods)| Some(((*uid).into(), save_counts(goods)?))))
}

/// Ники таблички: через тот же фильтр, что и чат, без пустых и повторов (`_clean_nicks`).
fn nicks(saved: Option<&Variant>) -> Vec<String> {
    let saved = saved.and_then(Variant::as_array).unwrap_or_default();
    let mut nicks: Vec<String> = Vec::new();
    for nick in saved.iter().filter_map(Variant::as_str) {
        let nick = clean(nick, NICK).text;
        if !nick.is_empty() && !nicks.contains(&nick) && nicks.len() < NAMED {
            nicks.push(nick);
        }
    }
    nicks
}

fn save_nicks(nicks: &[String]) -> Variant {
    nicks.iter().map(String::as_str).collect()
}

// ---------------------------------------------------------------------- СВОИ ПОСТРОЙКИ

/// Площадка из записи (`work_rect`). `None` — записана не так.
fn site_area(saved: &Variant) -> Option<Area> {
    let [x, y, w, h] = numbers(saved.get("rect"));
    let is_inside = (1..=SITE.0).contains(&w)
        && (1..=SITE.1).contains(&h)
        && inside(x, y).is_some()
        && inside(x + w - 1, y + h - 1).is_some();
    is_inside.then_some(Area {
        x: x as i32,
        y: y as i32,
        w: w as i32,
        h: h as i32,
    })
}

fn save_area(Area { x, y, w, h }: Area) -> Variant {
    Variant::from_iter([x, y, w, h])
}

impl Own {
    /// `None` — записано не так: постройка остаётся в мире, но он её больше не держит.
    fn read(site: &Variant, saved: &Variant) -> Option<Self> {
        let site: i64 = site.as_str()?.parse().ok()?;
        let area = site_area(saved)?;
        let row = |row: &Variant| -> String {
            let row = row.as_str().unwrap_or_default().chars();
            row.take(SITE.0 as usize).collect()
        };
        let rows: Vec<String> = saved.list("rows").iter().map(row).collect();
        if site < 0 || rows.is_empty() || rows.len() > area.h as usize {
            return None;
        }
        let sign = |(sign, block): &(Variant, Variant)| {
            Some((sign.as_str()?.into(), block.as_str()?.into()))
        };
        let pits = saved.list("fill").iter().map(|pit| numbers(Some(pit)));
        let pits = pits.map(|[x, depth]| (x as i32, depth.min(PIT) as i32));
        Some(Self {
            site,
            number: saved.int("n", 0).max(0),
            area,
            fill: pits.collect(),
            name: plain(saved.text("name", ""), TITLE),
            rows,
            legend: fields(saved.get("legend"))
                .iter()
                .filter_map(sign)
                .collect(),
            is_busy: saved.flag("busy", false),
            helpers: nicks(saved.get("helpers")),
        })
    }

    fn save(&self) -> Variant {
        let mut file = Variant::Nil;
        file.set("rect", save_area(self.area));
        let pits = self.fill.iter();
        let pits = pits.map(|&(x, depth)| Variant::from_iter([x, depth]));
        file.set("fill", pits.collect::<Variant>());
        file.set("name", self.name.as_str());
        file.set("rows", save_nicks(&self.rows));
        let signs = self.legend.iter();
        let signs = signs.map(|(sign, block)| (sign.as_str().into(), block.as_str().into()));
        file.set("legend", Variant::Dictionary(Dictionary(signs.collect())));
        file.set("n", self.number);
        file.set("busy", self.is_busy);
        let helpers = (!self.helpers.is_empty()).then(|| save_nicks(&self.helpers));
        file.set_or_drop("helpers", helpers);
        file
    }
}

impl Head {
    fn read(saved: &Variant) -> Self {
        let names = saved.list("names").iter().filter_map(Variant::as_str);
        let names = names.map(|name| plain(name, TITLE)).take(NAMES);
        let ask = saved.get("wait").and_then(|wait| {
            let site = wait.int("site", -1);
            Some(Ask {
                site: Some(site).filter(|&site| site >= 0)?,
                area: site_area(wait)?,
                tries: wait.int("tries", 0).clamp(0, TRIES),
                error: plain(wait.text("error", ""), ERROR),
                since: 0.0,
            })
        });
        Self {
            seq: saved.int("seq", 0).max(0),
            count: saved.int("n", 0).max(0),
            names: names.collect(),
            ask,
            ..Self::default()
        }
    }
}

// ---------------------------------------------------------------------- СОСЕД

impl Keeper {
    pub(in crate::world) fn read(saved: &Variant) -> Self {
        let number = |key| saved.int(key, 0).max(0);
        let part = |key| saved.get(key).unwrap_or(&Variant::Nil);
        let (gel, head, owes) = (part("gel"), part("head"), part("owes"));
        let [dug, chopped] = numbers(saved.get("got"));
        let [sown, grown] = numbers(gel.get("n"));
        let [drawing, done, sewn] = numbers(saved.get("patch"));
        let [begun, last, builds] = numbers(saved.get("lib"));
        let shot = |shot: &str| base64::decode(shot).unwrap_or_default();
        let shots = saved.list("areas").iter();
        let shots = shots.map(|saved| shot(saved.as_str().unwrap_or_default()));
        let works = fields(head.get("works")).iter();
        let plaques = fields(saved.get("plaques")).iter();
        let plaques = plaques.filter_map(|(build, helpers)| {
            let (build, helpers) = (build.as_str()?, nicks(Some(helpers)));
            (!build.is_empty() && !helpers.is_empty()).then(|| (build.into(), helpers))
        });
        let help = named(saved.get("bhelp")).into_iter();
        let help = help.map(|(nick, count)| (clean(&nick, NICK).text, count));
        let mut keeper = Self {
            tally: Tally {
                fixed: number("fixed"),
                tidied: number("tidied"),
                trips: number("trips"),
                fed: number("fed"),
                dug,
                chopped,
                sown,
                grown,
            },
            mines: saved.int("mines", 1).clamp(1, MINES.into()) as i32,
            kit: number("kit"),
            kit_left: counts(saved.get("kitl")),
            balls: named(saved.get("balls")),
            area_shots: shots.collect(),
            port_shot: shot(saved.text("port", "")),
            sewing: Sewing {
                number: drawing as usize,
                done: done.min(CELLS),
                day: sewn,
                wait: STITCH,
            },
            library: Library {
                begun: begun as usize,
                day: last,
                is_busy: builds != 0,
            },
            works: works
                .filter_map(|(site, work)| Own::read(site, work))
                .collect(),
            alone: Alone::read(saved.list("alone")),
            head: Head::read(head),
            rest: head.float("rest", 0.0).max(0.0),
            finds: counts(saved.get("bag")),
            back: book(owes.get("back")),
            lent: book(owes.get("lent")),
            plaques: plaques.take(PLAQUES).collect(),
            build_help: help
                .filter(|(nick, count)| !nick.is_empty() && *count > 0)
                .collect(),
            ..Self::default()
        };
        keeper.read_gel(gel);
        // Срок «выставить ненужное» в файл не идёт: он начинается заново.
        keeper.junk = (!keeper.lent.is_empty()).then_some(JUNK);
        if !keeper.finds.is_empty() {
            keeper.duty = Duty::Returns;
            (keeper.span, keeper.timer) = (HOMEWARD, HOMEWARD);
        }
        keeper
    }

    pub(in crate::world) fn save(&self, file: &mut Variant) {
        let Tally {
            fixed,
            tidied,
            trips,
            fed,
            dug,
            chopped,
            ..
        } = self.tally;
        for (key, count) in [("fixed", fixed), ("tidied", tidied), ("trips", trips)] {
            file.set(key, count);
        }
        file.set_or_drop("fed", Some(fed).filter(|&fed| fed != 0));
        let has_got = dug != 0 || chopped != 0;
        file.set_or_drop("got", has_got.then(|| Variant::from_iter([dug, chopped])));
        file.set_or_drop("mines", Some(self.mines).filter(|&mines| mines > 1));
        file.set_or_drop("gel", self.save_gel());
        file.set_or_drop("kit", Some(self.kit).filter(|&kit| kit != 0));
        file.set_or_drop("kitl", save_counts(&self.kit_left));
        file.set_or_drop("balls", save_named(&self.balls));
        let Sewing {
            number, done, day, ..
        } = self.sewing;
        let has_sewn = number != 0 || done != 0;
        let sewing = [number as i64, done, day];
        file.set_or_drop("patch", has_sewn.then(|| Variant::from_iter(sewing)));
        let Library {
            begun,
            day,
            is_busy,
        } = self.library;
        let has_built = begun != 0 || day != 0;
        let library = [begun as i64, day, is_busy.into()];
        file.set_or_drop("lib", has_built.then(|| Variant::from_iter(library)));
        file.set_or_drop("alone", self.alone.save(is_busy));
        file.set_or_drop("head", self.save_head());
        let has_shots = !self.area_shots.is_empty();
        let shots = self.area_shots.iter().map(|shot| base64::encode(shot));
        let shots = shots.map(|shot| Variant::from(shot.as_str()));
        file.set_or_drop("areas", has_shots.then(|| shots.collect::<Variant>()));
        let has_shot = !self.port_shot.is_empty();
        let shot = has_shot.then(|| base64::encode(&self.port_shot));
        file.set_or_drop("port", shot.as_deref());
        self.save_goods(file);
        let plaques = self.plaques.iter();
        let plaques = plaques.map(|(build, nicks)| (build.as_str().into(), save_nicks(nicks)));
        file.set_or_drop("plaques", dictionary(plaques));
        file.set_or_drop("bhelp", save_named(&self.build_help));
    }

    /// Свои постройки, что он просил придумать и чего ждёт (`_head_save`). `None` — писать нечего.
    fn save_head(&self) -> Option<Variant> {
        let head = &self.head;
        if self.works.is_empty() && head.seq == 0 && head.names.is_empty() {
            return None;
        }
        let mut file = Variant::Nil;
        for (key, number) in [
            ("seq", head.seq),
            ("n", head.count),
            ("rest", self.rest as i64),
        ] {
            file.set(key, number);
        }
        file.set("names", save_nicks(&head.names));
        let works = self.works.iter();
        let works = works.map(|own| (own.site.to_string().as_str().into(), own.save()));
        file.set("works", Variant::Dictionary(Dictionary(works.collect())));
        if let Some(ask) = &head.ask {
            let mut wait = Variant::Nil;
            wait.set("site", ask.site);
            wait.set("rect", save_area(ask.area));
            wait.set("tries", ask.tries);
            wait.set("error", ask.error.as_str());
            file.set("wait", wait);
        }
        Some(file)
    }

    /// Что у него в сумке и чьё это. Блоки игроков, которые он несёт домой, — уже в счёте: после загрузки они лягут в сундук
    /// вместе с сумкой.
    fn save_goods(&self, file: &mut Variant) {
        let (mut bag, mut back) = (self.bag.clone(), self.back.clone());
        for &(item, count) in &self.finds {
            add(&mut bag, item, count);
        }
        for (uid, goods) in &self.finds_of {
            for &(item, count) in goods {
                add(&mut bag, item, count);
                owe(&mut back, *uid, item, count);
            }
        }
        file.set_or_drop("bag", save_counts(&bag));
        let mut owes = Variant::Nil;
        owes.set_or_drop("back", save_book(&back));
        owes.set_or_drop("lent", save_book(&self.lent));
        file.set_or_drop("owes", Some(owes).filter(|owes| *owes != Variant::Nil));
    }

    fn save_gel(&self) -> Option<Variant> {
        let Tally { sown, grown, .. } = self.tally;
        if self.dug.is_empty() && self.gel.is_empty() && (sown, grown) == (0, 0) {
            return None;
        }
        let mut file = Variant::Nil;
        file.set("n", Variant::from_iter([sown, grown]));
        if !self.dug.is_empty() {
            let dug = self.dug.iter();
            let dug = dug.map(|&(cell, tile)| index(cell) as i32 * 256 + i32::from(tile));
            let dug: Vec<u8> = dug.flat_map(i32::to_le_bytes).collect();
            file.set("dug", base64::encode(&dug).as_str());
        }
        if !self.gel.is_empty() {
            let grows = self.gel.iter().map(|&(Cell { x, y }, due)| {
                let left = -floor(self.clock - due);
                Variant::from_iter([x, y, left.max(0)])
            });
            file.set("grow", grows.collect::<Variant>());
        }
        Some(file)
    }

    fn read_gel(&mut self, saved: &Variant) {
        let dug = base64::decode(saved.text("dug", "")).unwrap_or_default();
        let (dug, odd) = dug.as_chunks();
        for &bytes in dug.iter().filter(|_| odd.is_empty()) {
            let word = i32::from_le_bytes(bytes);
            let (cell, tile) = (word >> 8, word as u8);
            let is_known = (0..(WIDTH * HEIGHT) as i32).contains(&cell)
                && (1..Tile::COUNT).contains(&tile.into());
            if is_known && self.dug.len() < MOST {
                self.note_dug(place(cell as usize), tile);
            }
        }
        for row in saved.list("grow") {
            let Some([x, y, left]) = row.as_array() else {
                continue;
            };
            let cell = x.as_int().zip(y.as_int());
            if let Some(cell) = cell.and_then(|(x, y)| inside(x, y)) {
                let left = left.as_float().unwrap_or(0.0).clamp(0.0, GEL_GROW);
                self.gel.retain(|&(known, _)| known != cell);
                self.gel.push((cell, left));
            }
        }
    }
}
