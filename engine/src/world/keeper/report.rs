//! Сосед в сводке мира для автора файла (`PackReport.keeper_stats`, `head_stats`, `port_stats`): где он поселился, хватит ли
//! его запаса на одну полную починку, что он накопает сам, где порт и где встанут его площадки.

use super::{
    count_of,
    rules::{Print, Want},
    yard::Trouble,
    Keeper, Post,
};
use crate::{
    catalog::{Item, Machine as Kind, Names},
    godot::{Dictionary, Variant},
    world::GameWorld,
    worldgen::{Area, CAMP},
};
use alloc::{collections::BTreeSet, string::String, vec::Vec};

const HOMELESS: &str = "посту и сундуку не нашлось двух свободных клеток на ровном месте";
const NO_PAD: &str = "площадке не нашлось ровного сухого места — задайте keeper.port.at";
const NO_GLADE: &str = "нет свободной поляны у поста";
const OUTSIDE: &str = "не помещается в мире";

/// Словарь из этих полей.
pub(in crate::world) fn table<const N: usize>(fields: [(&str, Variant); N]) -> Variant {
    let fields = fields.map(|(name, value)| (Variant::String(name.into()), value));
    Variant::Dictionary(Dictionary(fields.into()))
}

/// Место в сводке: столбцы в ней считают от лагеря, как в файле мира.
pub(in crate::world) fn place(Area { x, y, w, h }: Area) -> Variant {
    [x - CAMP, y, w, h].into_iter().collect()
}

fn words(words: impl Into<String>) -> Variant {
    Variant::String(words.into())
}

fn keys(items: impl IntoIterator<Item = Item>) -> Variant {
    items.into_iter().map(|item| words(item.key())).collect()
}

/// Чем ставят всё, что на этом рисунке, и сколько в нём машин.
fn needs(print: &Print) -> (BTreeSet<Item>, i64) {
    let (mut items, mut machines) = (BTreeSet::new(), 0);
    for &want in print.cells.values() {
        match want {
            Want::Tile(tile) => _ = items.insert(print.cost(tile)),
            Want::Machine(number) => {
                let kind = print.machines[number].0;
                items.extend(kind.item());
                // Огонькам ночью нужен уголь.
                items.extend((kind == Kind::Ember).then_some(Item::COAL));
                machines += 1;
            }
        }
    }
    items.remove(&Item::NONE);
    (items, machines)
}

impl GameWorld {
    /// Кто держит мир и как он устроился. Пусто — никто.
    pub(in crate::world) fn keeper_report(&mut self) -> Variant {
        let Some(charter) = self.charter() else {
            return table([]);
        };
        let name = words(&*charter.name);
        let Some(post) = self.keeper_post() else {
            return table([
                ("name", name),
                ("placed", false.into()),
                ("why", words(HOMELESS)),
            ]);
        };
        let report = self.with_keeper(post, |world, keeper, post| world.describe(keeper, post));
        report.unwrap_or(table([]))
    }

    fn describe(&mut self, keeper: &mut Keeper, post: &Post) -> Variant {
        let (charter, cell) = (post.charter, post.cell);
        let print = self.keeper_print(keeper, post);
        let (mut need, machines) = needs(&print);
        // Постройки «на вырост» он соберёт потом, но запас нужен и на них.
        let library = charter.library.iter().map(|name| {
            let mut later = Print::blank(&self.catalog);
            let builds = post.town.builds.list.iter().zip(&post.town.stood);
            for (build, stood) in builds.filter(|(build, _)| build.name == *name) {
                if let Some(area) = stood {
                    later.put_build(build, *area);
                }
            }
            let (items, machines) = needs(&later);
            need.extend(items);
            table([
                ("name", words(&**name)),
                ("placed", (!later.cells.is_empty()).into()),
                ("cells", (later.cells.len() as i64).into()),
                ("machines", machines.into()),
            ])
        });
        let library: Variant = library.collect();
        let stock = self.keeper_stock(cell);
        let blocks = need.len() as i64;
        need.retain(|&item| count_of(&stock, item) == 0);
        let (gathers, short): (Vec<Item>, Vec<Item>) = need
            .into_iter()
            .partition(|&item| self.can_gather(&print, post, item));
        let mut mine = table([]);
        for (item, count) in self.mine_stock(&print, cell) {
            mine.set(item.key(), i64::from(count));
        }
        let mut report = table([
            ("name", words(&*charter.name)),
            ("placed", true.into()),
            ("post", [cell.x - CAMP, cell.y].into_iter().collect()),
            ("cells", (print.cells.len() as i64).into()),
            ("blocks", blocks.into()),
            ("mine", mine),
            // Блоки эталона, которых в сундуке нет: эти он починит, только если их принесут, а те добудет сам.
            ("not_in_stock", keys(short)),
            ("gathers", keys(gathers)),
            ("patches", (charter.patches.len() as i64).into()),
            ("machines", machines.into()),
        ]);
        if !charter.library.is_empty() {
            report.set("library", library);
            report.set("library_days", charter.library_days);
        }
        if charter.port.is_some() {
            report.set("port", self.port_report(post));
        }
        if charter.invents() {
            report.set("head", self.yards_report(post));
        }
        report
    }

    fn port_report(&self, post: &Post) -> Variant {
        let Some(at) = post.town.port else {
            return table([("placed", false.into()), ("why", words(NO_PAD))]);
        };
        let ticket = post
            .charter
            .port
            .as_ref()
            .and_then(|port| port.ticket.as_ref());
        // Не названный автором билет — четверть обычного груза туда.
        let ticket = ticket.map_or(words("default"), |ticket| {
            let line = |&(item, count): &(Item, u32)| -> Variant {
                [words(item.key()), i64::from(count).into()]
                    .into_iter()
                    .collect()
            };
            ticket.iter().map(line).collect()
        });
        table([
            ("placed", true.into()),
            ("rocket", [at.x - CAMP, at.y].into_iter().collect()),
            ("board", self.port_board().is_some().into()),
            ("ticket", ticket),
        ])
    }

    /// Площадки соседа по порядку: место, которое он займёт (`None` — негде), и что мешает на том, которое назвал файл.
    fn yard_plan(&self, post: &Post) -> Vec<(Option<Area>, Option<Area>, String)> {
        let yards = &post.charter.yards;
        let mut taken: Vec<Area> = Vec::new();
        let mut plan = Vec::new();
        for site in 0..yards.count {
            let found = self.yard_for(post, site, &taken);
            let column = yards.columns.get(site as usize);
            let named = column.and_then(|column| self.site_at(CAMP + column, yards.size));
            let why = match named {
                Some(area) => {
                    let trouble = self.yard_trouble(area, post, &taken, false);
                    trouble.map(Trouble::words).unwrap_or_default()
                }
                None if column.is_some() => OUTSIDE.into(),
                None if found.is_none() => NO_GLADE.into(),
                None => String::new(),
            };
            taken.extend(found);
            plan.push((found, named, why));
        }
        plan
    }

    fn yards_report(&self, post: &Post) -> Variant {
        let (charter, yards) = (post.charter, &post.charter.yards);
        let sites = self.yard_plan(post).into_iter().zip(0..);
        let sites = sites.map(|((found, named, why), site)| {
            let nowhere = Area {
                x: 0,
                y: 0,
                w: 0,
                h: 0,
            };
            let area = found.or(named).unwrap_or(nowhere);
            let middle = area.x + area.w / 2 - CAMP;
            let column = yards.columns.get(site).copied().unwrap_or(middle);
            table([
                ("x", i64::from(column).into()),
                ("ok", found.is_some().into()),
                ("why", words(why)),
                ("rect", place(area)),
            ])
        });
        let names = Names(&self.land.blocks);
        let palette = charter.palette.iter().map(|&tile| words(names.key(tile)));
        table([
            ("sites", sites.collect()),
            ("site", [yards.size.0, yards.size.1].into_iter().collect()),
            ("palette", palette.collect()),
            ("rest_min", (yards.rest / 60.0).into()),
            ("prompt", (!charter.prompt.is_empty()).into()),
        ])
    }

    /// Площадки для карты мира: где они встанут и какие занять нельзя.
    pub(in crate::world) fn keeper_yards(&mut self) -> Vec<(Area, bool)> {
        let Some(post) = self.keeper_post() else {
            return Vec::new();
        };
        let plan = self.with_keeper(post, |world, _, post| world.yard_plan(post));
        let sites = plan.unwrap_or_default().into_iter();
        sites
            .filter_map(|(found, named, _)| Some((found.or(named)?, found.is_some())))
            .collect()
    }
}
